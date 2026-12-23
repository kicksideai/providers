// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Rust yrs WebAssembly component (wasm32-wasip2) for KB10 live collaborative
// documents. Wire-compatible with browser Yjs 13.6 (v1 lib0 binary updates).

#[cfg(target_arch = "wasm32")]
wit_bindgen::generate!({
    world: "engine",
    path: "wit",
});

mod markdown;

use yrs::updates::decoder::Decode;
use yrs::updates::encoder::Encode;
use yrs::{
    diff_updates_v1, encode_state_vector_from_update_v1, merge_updates_v1, Doc, GetString,
    Options, ReadTxn, StateVector, Text, Transact, Update,
};

const TEXT_ROOT: &str = "content";
const HARD_MAX_DELTA_BYTES: usize = 256 * 1024;
const HARD_MAX_SNAPSHOT_BYTES: usize = 4 * 1024 * 1024;
const HARD_MAX_BLOCKS: usize = 65_536;

// Error codes matching Lua wrapper classification:
// 1 = invalid input / malformed Yjs v1 update
// 2 = payload or block limit exceeded
// 3 = internal merge/encoding failure
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EngineError {
    pub code: u8,
    pub message: String,
}

impl EngineError {
    fn invalid(msg: impl Into<String>) -> Self {
        Self { code: 1, message: msg.into() }
    }
    fn too_large(msg: impl Into<String>) -> Self {
        Self { code: 2, message: msg.into() }
    }
    fn internal(msg: impl Into<String>) -> Self {
        Self { code: 3, message: msg.into() }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Summary {
    pub bytes: u32,
    pub block_count: u32,
    pub delete_count: u32,
}

// O(|delta|) hot path: decodes ONLY the incoming delta bytes and validates
// structural integrity and hard resource caps. Never loads the document state.
pub fn validate_update_core(
    delta: &[u8],
    max_bytes: u32,
    max_blocks: u32,
) -> Result<Summary, EngineError> {
    if delta.is_empty() {
        return Err(EngineError::invalid("CRDT update cannot be empty"));
    }
    let effective_max_bytes = (max_bytes as usize).min(HARD_MAX_DELTA_BYTES);
    if effective_max_bytes == 0 || delta.len() > effective_max_bytes {
        return Err(EngineError::too_large(format!(
            "CRDT update size {} exceeds limit {}",
            delta.len(),
            effective_max_bytes
        )));
    }
    let effective_max_blocks = (max_blocks as usize).min(HARD_MAX_BLOCKS);
    let update = Update::decode_v1(delta)
        .map_err(|e| EngineError::invalid(format!("malformed Yjs v1 update: {e}")))?;

    let upper = update.state_vector();
    let lower = update.state_vector_lower();
    let mut block_count: usize = 0;
    for (client_id, end_clock) in upper.iter() {
        let start_clock = lower.get(client_id);
        let span = (*end_clock).saturating_sub(start_clock) as usize;
        block_count = block_count.saturating_add(span);
        if block_count > effective_max_blocks {
            return Err(EngineError::too_large(format!(
                "CRDT update op count {} exceeds limit {}",
                block_count, effective_max_blocks
            )));
        }
    }
    let delete_count = update.delete_set().len();
    if delete_count > effective_max_blocks {
        return Err(EngineError::too_large(format!(
            "CRDT update delete count {} exceeds limit {}",
            delete_count, effective_max_blocks
        )));
    }
    Ok(Summary {
        bytes: delta.len() as u32,
        block_count: block_count as u32,
        delete_count: delete_count as u32,
    })
}

pub fn unpack_framed_updates(packed: &[u8]) -> Result<Vec<&[u8]>, EngineError> {
    let mut out = Vec::new();
    let mut pos: usize = 0;
    while pos < packed.len() {
        if packed.len() - pos < 4 {
            return Err(EngineError::invalid("truncated update length header in packed updates"));
        }
        let len = u32::from_le_bytes([
            packed[pos],
            packed[pos + 1],
            packed[pos + 2],
            packed[pos + 3],
        ]) as usize;
        pos += 4;
        if packed.len() - pos < len {
            return Err(EngineError::invalid("truncated update frame in packed updates"));
        }
        if len > 0 {
            out.push(&packed[pos..pos + len]);
        }
        pos += len;
    }
    Ok(out)
}

pub fn merge_packed_updates_core(
    packed: &[u8],
    max_output_bytes: u32,
) -> Result<Vec<u8>, EngineError> {
    let limit = (max_output_bytes as usize).min(HARD_MAX_SNAPSHOT_BYTES);
    if limit == 0 {
        return Err(EngineError::invalid("max_output_bytes must be > 0"));
    }
    let slices = unpack_framed_updates(packed)?;
    if slices.is_empty() {
        return Ok(Vec::new());
    }
    let merged = merge_updates_v1(&slices)
        .map_err(|e| EngineError::invalid(format!("failed to merge Yjs updates: {e}")))?;
    if merged.len() > limit {
        return Err(EngineError::too_large(format!(
            "compacted CRDT state {} exceeds limit {}",
            merged.len(),
            limit
        )));
    }
    Ok(merged)
}

pub fn merge_updates_core(
    updates: &[Vec<u8>],
    max_output_bytes: u32,
) -> Result<Vec<u8>, EngineError> {
    let limit = (max_output_bytes as usize).min(HARD_MAX_SNAPSHOT_BYTES);
    if limit == 0 {
        return Err(EngineError::invalid("max_output_bytes must be > 0"));
    }
    let non_empty: Vec<&[u8]> = updates
        .iter()
        .map(|u| u.as_slice())
        .filter(|s| !s.is_empty())
        .collect();
    if non_empty.is_empty() {
        return Ok(Vec::new());
    }
    let merged = merge_updates_v1(&non_empty)
        .map_err(|e| EngineError::invalid(format!("failed to merge Yjs updates: {e}")))?;
    if merged.len() > limit {
        return Err(EngineError::too_large(format!(
            "compacted CRDT state {} exceeds limit {}",
            merged.len(),
            limit
        )));
    }
    Ok(merged)
}

pub fn state_vector_core(state: &[u8]) -> Result<Vec<u8>, EngineError> {
    if state.is_empty() {
        return Ok(StateVector::default().encode_v1());
    }
    encode_state_vector_from_update_v1(state)
        .map_err(|e| EngineError::invalid(format!("failed to compute state vector: {e}")))
}

pub fn diff_state_core(state: &[u8], client_sv: &[u8]) -> Result<Vec<u8>, EngineError> {
    if state.is_empty() {
        return Ok(Vec::new());
    }
    let sv = if client_sv.is_empty() {
        StateVector::default().encode_v1()
    } else {
        client_sv.to_vec()
    };
    diff_updates_v1(state, &sv)
        .map_err(|e| EngineError::invalid(format!("failed to diff CRDT state: {e}")))
}

fn doc_with_client(client_id: u64) -> Doc {
    let mut opts = Options::default();
    opts.client_id = if client_id == 0 { 1 } else { client_id };
    Doc::with_options(opts)
}

pub fn seed_text_core(text: &str, client_id: u64) -> Result<Vec<u8>, EngineError> {
    if text.len() > HARD_MAX_SNAPSHOT_BYTES {
        return Err(EngineError::too_large("seed text exceeds maximum document size"));
    }
    let doc = doc_with_client(client_id);
    let ytext = doc.get_or_insert_text(TEXT_ROOT);
    let mut txn = doc.transact_mut();
    if !text.is_empty() {
        ytext.insert(&mut txn, 0, text);
    }
    Ok(txn.encode_state_as_update_v1(&StateVector::default()))
}

// Compute a minimal single-span UTF-16 prefix/suffix diff between current Y.Text
// content and `new_text`, applying only the changed range so concurrent human
// edits outside the modified region merge conflict-free.
pub fn apply_text_edit_core(
    state: &[u8],
    new_text: &str,
    client_id: u64,
) -> Result<Vec<u8>, EngineError> {
    if new_text.len() > HARD_MAX_SNAPSHOT_BYTES {
        return Err(EngineError::too_large("edited text exceeds maximum document size"));
    }
    let doc = doc_with_client(client_id);
    if !state.is_empty() {
        let update = Update::decode_v1(state)
            .map_err(|e| EngineError::invalid(format!("malformed base state: {e}")))?;
        let mut txn = doc.transact_mut();
        txn.apply_update(update)
            .map_err(|e| EngineError::internal(format!("apply base state failed: {e}")))?;
    }
    let ytext = doc.get_or_insert_text(TEXT_ROOT);
    let before_sv = doc.transact().state_vector();
    let old_text = {
        let txn = doc.transact();
        ytext.get_string(&txn)
    };
    if old_text == new_text {
        return Ok(Vec::new());
    }

    // Compare by UTF-8 chars while tracking UTF-16 code-unit offsets (yrs default).
    let old_chars: Vec<char> = old_text.chars().collect();
    let new_chars: Vec<char> = new_text.chars().collect();
    let mut prefix = 0usize;
    let min_len = old_chars.len().min(new_chars.len());
    while prefix < min_len && old_chars[prefix] == new_chars[prefix] {
        prefix += 1;
    }
    let mut suffix = 0usize;
    while suffix < (min_len - prefix)
        && old_chars[old_chars.len() - 1 - suffix] == new_chars[new_chars.len() - 1 - suffix]
    {
        suffix += 1;
    }

    let utf16_start: u32 = old_chars[..prefix].iter().map(|c| c.len_utf16() as u32).sum();
    let delete_utf16: u32 = old_chars[prefix..old_chars.len() - suffix]
        .iter()
        .map(|c| c.len_utf16() as u32)
        .sum();
    let inserted: String = new_chars[prefix..new_chars.len() - suffix].iter().collect();

    let mut txn = doc.transact_mut();
    if delete_utf16 > 0 {
        ytext.remove_range(&mut txn, utf16_start, delete_utf16);
    }
    if !inserted.is_empty() {
        ytext.insert(&mut txn, utf16_start, &inserted);
    }
    Ok(txn.encode_state_as_update_v1(&before_sv))
}

pub fn read_text_core(state: &[u8]) -> Result<String, EngineError> {
    if state.is_empty() {
        return Ok(String::new());
    }
    let doc = Doc::new();
    let update = Update::decode_v1(state)
        .map_err(|e| EngineError::invalid(format!("malformed CRDT state: {e}")))?;
    {
        let mut txn = doc.transact_mut();
        txn.apply_update(update)
            .map_err(|e| EngineError::internal(format!("apply state failed: {e}")))?;
    }
    let ytext = doc.get_or_insert_text(TEXT_ROOT);
    let txn = doc.transact();
    Ok(ytext.get_string(&txn))
}

pub fn read_markdown_core(state: &[u8]) -> Result<String, EngineError> {
    if state.is_empty() {
        return Ok(String::new());
    }
    let doc = Doc::new();
    let update = Update::decode_v1(state)
        .map_err(|e| EngineError::invalid(format!("malformed CRDT state: {e}")))?;
    {
        let mut txn = doc.transact_mut();
        txn.apply_update(update)
            .map_err(|e| EngineError::internal(format!("apply state failed: {e}")))?;
    }
    Ok(markdown::doc_to_markdown(&doc))
}

#[cfg(target_arch = "wasm32")]
struct Component;

#[cfg(target_arch = "wasm32")]
impl From<EngineError> for YrsError {
    fn from(e: EngineError) -> Self {
        YrsError {
            code: e.code,
            message: e.message,
        }
    }
}

#[cfg(target_arch = "wasm32")]
impl Guest for Component {
    fn validate_update(
        delta: Vec<u8>,
        limits: ValidationLimits,
    ) -> Result<UpdateSummary, YrsError> {
        let s = validate_update_core(&delta, limits.max_bytes, limits.max_blocks)?;
        Ok(UpdateSummary {
            bytes: s.bytes,
            block_count: s.block_count,
            delete_count: s.delete_count,
        })
    }

    fn merge_updates(
        packed_updates: Vec<u8>,
        max_output_bytes: u32,
    ) -> Result<Vec<u8>, YrsError> {
        merge_packed_updates_core(&packed_updates, max_output_bytes).map_err(Into::into)
    }

    fn state_vector(state: Vec<u8>) -> Result<Vec<u8>, YrsError> {
        state_vector_core(&state).map_err(Into::into)
    }

    fn diff_state(state: Vec<u8>, client_sv: Vec<u8>) -> Result<Vec<u8>, YrsError> {
        diff_state_core(&state, &client_sv).map_err(Into::into)
    }

    fn seed_text(text: String, client_id: u64) -> Result<Vec<u8>, YrsError> {
        seed_text_core(&text, client_id).map_err(Into::into)
    }

    fn apply_text_edit(
        state: Vec<u8>,
        new_text: String,
        client_id: u64,
    ) -> Result<Vec<u8>, YrsError> {
        apply_text_edit_core(&state, &new_text, client_id).map_err(Into::into)
    }

    fn read_text(state: Vec<u8>) -> Result<String, YrsError> {
        read_text_core(&state).map_err(Into::into)
    }

    fn read_markdown(state: Vec<u8>) -> Result<String, YrsError> {
        read_markdown_core(&state).map_err(Into::into)
    }
}

#[cfg(target_arch = "wasm32")]
export!(Component);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn concurrent_human_and_agent_edits_converge() {
        let base = seed_text_core("# Plan\n\nAlpha paragraph.\n\nBeta paragraph.\n", 1).unwrap();
        let human_delta = apply_text_edit_core(
            &base,
            "# Plan\n\nAlpha paragraph with human edit.\n\nBeta paragraph.\n",
            101,
        )
        .unwrap();
        let agent_delta = apply_text_edit_core(
            &base,
            "# Plan\n\nAlpha paragraph.\n\nBeta paragraph rewritten by agent.\n",
            202,
        )
        .unwrap();

        let summary = validate_update_core(&human_delta, 65_536, 4096).unwrap();
        assert!(summary.bytes > 0 && summary.block_count > 0);

        let merged_ab = merge_updates_core(
            &[base.clone(), human_delta.clone(), agent_delta.clone()],
            1024 * 1024,
        )
        .unwrap();
        let merged_ba = merge_updates_core(&[base, agent_delta, human_delta], 1024 * 1024).unwrap();
        let text_ab = read_text_core(&merged_ab).unwrap();
        let text_ba = read_text_core(&merged_ba).unwrap();
        assert_eq!(text_ab, text_ba);
        assert!(text_ab.contains("human edit"));
        assert!(text_ab.contains("rewritten by agent"));
    }

    #[test]
    fn rejects_corrupt_and_oversized_updates() {
        assert_eq!(validate_update_core(&[], 1024, 100).unwrap_err().code, 1);
        assert_eq!(
            validate_update_core(&[0xff, 0xff, 0xff, 0xff], 1024, 100)
                .unwrap_err()
                .code,
            1
        );
        let big = seed_text_core(&"a".repeat(2048), 1).unwrap();
        assert_eq!(validate_update_core(&big, 512, 100).unwrap_err().code, 2);
    }

    #[test]
    fn reconnect_diff_sends_only_missing_updates() {
        let s1 = seed_text_core("Hello world", 1).unwrap();
        let sv1 = state_vector_core(&s1).unwrap();
        let d2 = apply_text_edit_core(&s1, "Hello collaborative world!", 2).unwrap();
        let s2 = merge_updates_core(&[s1.clone(), d2], 1024 * 1024).unwrap();
        let diff = diff_state_core(&s2, &sv1).unwrap();
        assert!(!diff.is_empty());
        let caught_up = merge_updates_core(&[s1, diff], 1024 * 1024).unwrap();
        assert_eq!(read_text_core(&caught_up).unwrap(), "Hello collaborative world!");
    }

    #[test]
    fn packed_framed_merge_handles_valid_and_rejects_truncated() {
        let base = seed_text_core("Hello", 1).unwrap();
        let d1 = apply_text_edit_core(&base, "Hello Rust", 2).unwrap();
        let mut packed = Vec::new();
        for u in [&base, &d1] {
            packed.extend_from_slice(&(u.len() as u32).to_le_bytes());
            packed.extend_from_slice(u);
        }
        let merged = merge_packed_updates_core(&packed, 1024 * 1024).unwrap();
        assert_eq!(read_text_core(&merged).unwrap(), "Hello Rust");
        assert_eq!(merge_packed_updates_core(&[1, 0, 0], 1024).unwrap_err().code, 1);
        assert_eq!(merge_packed_updates_core(&[10, 0, 0, 0, 1, 2], 1024).unwrap_err().code, 1);
    }

    #[test]
    fn read_markdown_serializes_all_tiptap_nodes_and_wikilinks() {
        use std::collections::HashMap;
        use std::sync::Arc;
        use yrs::{Any, Xml, XmlElementPrelim, XmlFragment, XmlTextPrelim};

        let doc = Doc::new();
        let frag = doc.get_or_insert_xml_fragment("default");
        let bytes = {
            let mut txn = doc.transact_mut();

            // Heading 1
            let h1 = frag.push_back(&mut txn, XmlElementPrelim::empty("heading"));
            h1.insert_attribute(&mut txn, "level", "1");
            let h1_t = h1.push_back(&mut txn, XmlTextPrelim::new(""));
            h1_t.insert(&mut txn, 0, "Architecture Guide");

            // Paragraph with marks + link + wikiLink atoms
            let p = frag.push_back(&mut txn, XmlElementPrelim::empty("paragraph"));
            let pt = p.push_back(&mut txn, XmlTextPrelim::new(""));
            pt.insert(&mut txn, 0, "Plain ");
            let mut bold = HashMap::new();
            bold.insert(Arc::from("bold"), Any::Bool(true));
            pt.insert_with_attributes(&mut txn, 6, "bold", bold);
            pt.insert(&mut txn, 10, " and ");
            let mut italic = HashMap::new();
            italic.insert(Arc::from("italic"), Any::Bool(true));
            pt.insert_with_attributes(&mut txn, 15, "italic", italic);
            pt.insert(&mut txn, 21, " and ");
            let mut code = HashMap::new();
            code.insert(Arc::from("code"), Any::Bool(true));
            pt.insert_with_attributes(&mut txn, 26, "fn()", code);
            pt.insert(&mut txn, 30, " see ");
            let mut link_inner = HashMap::new();
            link_inner.insert("href".to_string(), Any::String(Arc::from("https://example.com")));
            let mut link = HashMap::new();
            link.insert(Arc::from("link"), Any::Map(Arc::new(link_inner)));
            pt.insert_with_attributes(&mut txn, 35, "docs", link);
            pt.insert(&mut txn, 39, " and ");

            let wl = p.push_back(&mut txn, XmlElementPrelim::empty("wikiLink"));
            wl.insert_attribute(&mut txn, "nodeId", "01950000-0000-7000-8000-000000000001");
            wl.insert_attribute(&mut txn, "sectionSlug", "pricing-tiers");
            wl.insert_attribute(&mut txn, "label", "Pricing");

            // Task list
            let tl = frag.push_back(&mut txn, XmlElementPrelim::empty("taskList"));
            let ti1 = tl.push_back(&mut txn, XmlElementPrelim::empty("taskItem"));
            ti1.insert_attribute(&mut txn, "checked", "true");
            let ti1_p = ti1.push_back(&mut txn, XmlElementPrelim::empty("paragraph"));
            let ti1_t = ti1_p.push_back(&mut txn, XmlTextPrelim::new(""));
            ti1_t.insert(&mut txn, 0, "Done task");
            let ti2 = tl.push_back(&mut txn, XmlElementPrelim::empty("taskItem"));
            ti2.insert_attribute(&mut txn, "checked", "false");
            let ti2_p = ti2.push_back(&mut txn, XmlElementPrelim::empty("paragraph"));
            let ti2_t = ti2_p.push_back(&mut txn, XmlTextPrelim::new(""));
            ti2_t.insert(&mut txn, 0, "Open task");

            // Bullet list + ordered list
            let bl = frag.push_back(&mut txn, XmlElementPrelim::empty("bulletList"));
            let bi = bl.push_back(&mut txn, XmlElementPrelim::empty("listItem"));
            let bip = bi.push_back(&mut txn, XmlElementPrelim::empty("paragraph"));
            let bit = bip.push_back(&mut txn, XmlTextPrelim::new(""));
            bit.insert(&mut txn, 0, "Bullet one");

            let ol = frag.push_back(&mut txn, XmlElementPrelim::empty("orderedList"));
            let oi = ol.push_back(&mut txn, XmlElementPrelim::empty("listItem"));
            let oip = oi.push_back(&mut txn, XmlElementPrelim::empty("paragraph"));
            let oit = oip.push_back(&mut txn, XmlTextPrelim::new(""));
            oit.insert(&mut txn, 0, "Step one");

            // Blockquote
            let bq = frag.push_back(&mut txn, XmlElementPrelim::empty("blockquote"));
            let bqp = bq.push_back(&mut txn, XmlElementPrelim::empty("paragraph"));
            let bqt = bqp.push_back(&mut txn, XmlTextPrelim::new(""));
            bqt.insert(&mut txn, 0, "Quoted guidance");

            // Code block
            let cb = frag.push_back(&mut txn, XmlElementPrelim::empty("codeBlock"));
            cb.insert_attribute(&mut txn, "language", "lua");
            let cbt = cb.push_back(&mut txn, XmlTextPrelim::new(""));
            cbt.insert(&mut txn, 0, "return 42");

            // Table
            let tbl = frag.push_back(&mut txn, XmlElementPrelim::empty("table"));
            let r1 = tbl.push_back(&mut txn, XmlElementPrelim::empty("tableRow"));
            for h in ["Service", "Fee"] {
                let th = r1.push_back(&mut txn, XmlElementPrelim::empty("tableHeader"));
                let thp = th.push_back(&mut txn, XmlElementPrelim::empty("paragraph"));
                let tht = thp.push_back(&mut txn, XmlTextPrelim::new(""));
                tht.insert(&mut txn, 0, h);
            }
            let r2 = tbl.push_back(&mut txn, XmlElementPrelim::empty("tableRow"));
            for c in ["Hosting", "1,200 | USD"] {
                let td = r2.push_back(&mut txn, XmlElementPrelim::empty("tableCell"));
                let tdp = td.push_back(&mut txn, XmlElementPrelim::empty("paragraph"));
                let tdt = tdp.push_back(&mut txn, XmlTextPrelim::new(""));
                tdt.insert(&mut txn, 0, c);
            }

            // Horizontal rule + Verbatim
            frag.push_back(&mut txn, XmlElementPrelim::empty("horizontalRule"));
            let vb = frag.push_back(&mut txn, XmlElementPrelim::empty("verbatim"));
            vb.insert_attribute(&mut txn, "src", "<!-- page: 2 -->");

            txn.encode_state_as_update_v1(&StateVector::default())
        };

        let md = read_markdown_core(&bytes).unwrap();
        assert!(md.contains("# Architecture Guide"), "got:\n{md}");
        assert!(md.contains("Plain **bold** and *italic* and `fn()` see [docs](https://example.com) and [[node:01950000-0000-7000-8000-000000000001#pricing-tiers|Pricing]]"), "got:\n{md}");
        assert!(md.contains("- [x] Done task\n- [ ] Open task"), "got:\n{md}");
        assert!(md.contains("- Bullet one"), "got:\n{md}");
        assert!(md.contains("1. Step one"), "got:\n{md}");
        assert!(md.contains("> Quoted guidance"), "got:\n{md}");
        assert!(md.contains("```lua\nreturn 42\n```"), "got:\n{md}");
        assert!(md.contains("| Service | Fee |\n| --- | --- |\n| Hosting | 1,200 \\| USD |"), "got:\n{md}");
        assert!(md.contains("---"), "got:\n{md}");
        assert!(md.contains("<!-- page: 2 -->"), "got:\n{md}");
    }

    #[test]
    fn read_markdown_handles_real_browser_yjs_xml_fragment_and_legacy_text_fallback() {
        // Real yjs@13 binary update populating Y.XmlFragment("default") with <paragraph>Tiptap live content</paragraph>
        let real_yjs: Vec<u8> = vec![
            0x01, 0x03, 0x01, 0x00, 0x07, 0x01, 0x07, b'd', b'e', b'f', b'a', b'u', b'l', b't',
            0x03, 0x09, b'p', b'a', b'r', b'a', b'g', b'r', b'a', b'p', b'h',
            0x07, 0x00, 0x01, 0x00, 0x06, 0x04, 0x00, 0x01, 0x01, 0x13,
            b'T', b'i', b'p', b't', b'a', b'p', b' ', b'l', b'i', b'v', b'e', b' ', b'c', b'o', b'n', b't', b'e', b'n', b't',
            0x00,
        ];
        assert_eq!(read_markdown_core(&real_yjs).unwrap(), "Tiptap live content");
        assert_eq!(read_text_core(&real_yjs).unwrap(), "");

        let legacy = seed_text_core("# Legacy\n\nStill works.", 1).unwrap();
        assert_eq!(read_markdown_core(&legacy).unwrap(), "# Legacy\n\nStill works.");
        assert_eq!(read_markdown_core(&[]).unwrap(), "");
    }
}
