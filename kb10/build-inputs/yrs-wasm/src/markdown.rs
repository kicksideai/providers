// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Deterministic Tiptap 3 Y.XmlFragment("default") -> CommonMark / GFM Markdown
// serializer for server-side idle settle, post-crash reconciliation, and live
// agent document reads. Supports all kb10 Tiptap schema nodes including
// WikiLink atoms ([[node:<uuid>#<slug>|Label]]) and locked Verbatim blocks.

use yrs::types::text::YChange;
use yrs::types::Attrs;
use yrs::{
    Any, Doc, GetString, Out, ReadTxn, Text, Transact, Xml, XmlElementRef, XmlFragment,
    XmlNode, XmlTextRef,
};

pub const XML_ROOT: &str = "default";
const TEXT_ROOT: &str = "content";
const MAX_DEPTH: usize = 32;

/// Serialize a decoded `yrs::Doc` into Markdown:
/// 1. If `Y.XmlFragment("default")` is non-empty, walk the ProseMirror/Tiptap
///    XML tree and render CommonMark/GFM Markdown.
/// 2. Otherwise fall back to legacy `Y.Text("content")`.
pub fn doc_to_markdown(doc: &Doc) -> String {
    let frag = doc.get_or_insert_xml_fragment(XML_ROOT);
    let txn = doc.transact();
    if frag.len(&txn) > 0 {
        let mut blocks = Vec::new();
        for child in frag.children(&txn) {
            if let Some(rendered) = render_block(&txn, child, 0) {
                blocks.push(rendered);
            }
        }
        return blocks.join("\n\n");
    }
    drop(txn);
    let ytext = doc.get_or_insert_text(TEXT_ROOT);
    let txn = doc.transact();
    ytext.get_string(&txn)
}

fn attr_str<T: ReadTxn>(txn: &T, el: &XmlElementRef, key: &str) -> Option<String> {
    el.get_attribute(txn, key)
}

fn attr_bool<T: ReadTxn>(txn: &T, el: &XmlElementRef, key: &str) -> bool {
    match el.get_attribute(txn, key) {
        Some(v) => matches!(v.trim().to_ascii_lowercase().as_str(), "true" | "1" | "yes"),
        None => false,
    }
}

fn attr_usize<T: ReadTxn>(txn: &T, el: &XmlElementRef, key: &str, default: usize) -> usize {
    el.get_attribute(txn, key)
        .and_then(|s| s.trim().parse::<usize>().ok())
        .unwrap_or(default)
}

fn render_block<T: ReadTxn>(txn: &T, node: XmlNode, depth: usize) -> Option<String> {
    if depth > MAX_DEPTH {
        return None;
    }
    match node {
        XmlNode::Element(el) => render_block_element(txn, &el, depth),
        XmlNode::Text(txt) => {
            let s = render_xml_text(txn, &txt, depth);
            if s.is_empty() { None } else { Some(s) }
        }
        XmlNode::Fragment(f) => {
            let mut parts = Vec::new();
            for c in f.children(txn) {
                if let Some(r) = render_block(txn, c, depth + 1) {
                    parts.push(r);
                }
            }
            if parts.is_empty() { None } else { Some(parts.join("\n\n")) }
        }
    }
}

fn render_block_element<T: ReadTxn>(
    txn: &T,
    el: &XmlElementRef,
    depth: usize,
) -> Option<String> {
    match el.tag().as_ref() {
        "paragraph" => Some(render_inline_children(txn, el, depth)),
        "heading" => {
            let level = attr_usize(txn, el, "level", 1).clamp(1, 6);
            let inner = render_inline_children(txn, el, depth);
            Some(format!("{} {}", "#".repeat(level), inner.trim_end()))
        }
        "horizontalRule" => Some("---".to_string()),
        "verbatim" => {
            let src = attr_str(txn, el, "src").unwrap_or_default();
            Some(src)
        }
        "codeBlock" => {
            let lang = attr_str(txn, el, "language")
                .or_else(|| attr_str(txn, el, "lang"))
                .unwrap_or_default();
            let raw = collect_plain_text(txn, el);
            let fence = choose_code_fence(&raw);
            let lang_clean = lang.trim();
            if raw.is_empty() {
                Some(format!("{fence}{lang_clean}\n{fence}"))
            } else if raw.ends_with('\n') {
                Some(format!("{fence}{lang_clean}\n{raw}{fence}"))
            } else {
                Some(format!("{fence}{lang_clean}\n{raw}\n{fence}"))
            }
        }
        "blockquote" => {
            let mut inner_blocks = Vec::new();
            for c in el.children(txn) {
                if let Some(b) = render_block(txn, c, depth + 1) {
                    inner_blocks.push(b);
                }
            }
            let joined = inner_blocks.join("\n\n");
            let quoted = joined
                .split('\n')
                .map(|line| {
                    if line.is_empty() {
                        ">".to_string()
                    } else {
                        format!("> {line}")
                    }
                })
                .collect::<Vec<_>>()
                .join("\n");
            Some(quoted)
        }
        "bulletList" => Some(render_list(txn, el, ListKind::Bullet, depth)),
        "orderedList" => {
            let start = attr_usize(txn, el, "start", 1).max(1);
            Some(render_list(txn, el, ListKind::Ordered(start), depth))
        }
        "taskList" => Some(render_list(txn, el, ListKind::Task, depth)),
        "table" => render_table(txn, el, depth),
        "image" => Some(render_image(txn, el)),
        "wikiLink" => Some(render_wiki_link(txn, el)),
        "hardBreak" => Some("  \n".to_string()),
        _ => {
            // Preserve unknown custom block children so no user text is lost.
            let mut parts = Vec::new();
            for c in el.children(txn) {
                if let Some(b) = render_block(txn, c, depth + 1) {
                    parts.push(b);
                }
            }
            if parts.is_empty() {
                None
            } else {
                Some(parts.join("\n\n"))
            }
        }
    }
}

#[derive(Clone, Copy)]
enum ListKind {
    Bullet,
    Ordered(usize),
    Task,
}

fn render_list<T: ReadTxn>(
    txn: &T,
    el: &XmlElementRef,
    kind: ListKind,
    depth: usize,
) -> String {
    let mut lines = Vec::new();
    let mut idx = match kind {
        ListKind::Ordered(start) => start,
        _ => 1,
    };
    for child in el.children(txn) {
        let item = match child {
            XmlNode::Element(e) => e,
            _ => continue,
        };
        let marker = match kind {
            ListKind::Bullet => "- ".to_string(),
            ListKind::Ordered(_) => {
                let m = format!("{idx}. ");
                idx += 1;
                m
            }
            ListKind::Task => {
                if attr_bool(txn, &item, "checked") {
                    "- [x] ".to_string()
                } else {
                    "- [ ] ".to_string()
                }
            }
        };
        let indent = " ".repeat(marker.len());
        let mut item_blocks = Vec::new();
        for c in item.children(txn) {
            if let Some(b) = render_block(txn, c, depth + 1) {
                item_blocks.push(b);
            }
        }
        if item_blocks.is_empty() {
            lines.push(marker.trim_end().to_string());
            continue;
        }
        let mut rendered_item = String::new();
        for (bi, block) in item_blocks.iter().enumerate() {
            if bi == 0 {
                for (li, line) in block.split('\n').enumerate() {
                    if li == 0 {
                        rendered_item.push_str(&marker);
                        rendered_item.push_str(line);
                    } else {
                        rendered_item.push('\n');
                        if !line.is_empty() {
                            rendered_item.push_str(&indent);
                            rendered_item.push_str(line);
                        }
                    }
                }
            } else {
                // Nested list attaches directly on next line; extra paragraph uses blank line.
                let is_nested_list = block.starts_with("- ")
                    || block.starts_with("- [")
                    || block.chars().next().map(|c| c.is_ascii_digit()).unwrap_or(false)
                        && block.contains(". ");
                if is_nested_list {
                    rendered_item.push('\n');
                } else {
                    rendered_item.push_str("\n\n");
                }
                for (li, line) in block.split('\n').enumerate() {
                    if li > 0 {
                        rendered_item.push('\n');
                    }
                    if !line.is_empty() {
                        rendered_item.push_str(&indent);
                        rendered_item.push_str(line);
                    }
                }
            }
        }
        lines.push(rendered_item);
    }
    lines.join("\n")
}

fn render_table<T: ReadTxn>(txn: &T, table: &XmlElementRef, depth: usize) -> Option<String> {
    let mut rows: Vec<Vec<String>> = Vec::new();
    for child in table.children(txn) {
        let row_el = match child {
            XmlNode::Element(e) if e.tag().as_ref() == "tableRow" => e,
            _ => continue,
        };
        let mut cells = Vec::new();
        for cell_node in row_el.children(txn) {
            let cell_el = match cell_node {
                XmlNode::Element(e) => e,
                _ => continue,
            };
            let mut parts = Vec::new();
            for c in cell_el.children(txn) {
                if let Some(b) = render_block(txn, c, depth + 1) {
                    let trimmed = b.trim().to_string();
                    if !trimmed.is_empty() {
                        parts.push(trimmed);
                    }
                }
            }
            let text = parts
                .join("<br>")
                .replace('\n', "<br>")
                .replace('|', "\\|");
            cells.push(text);
        }
        if !cells.is_empty() {
            rows.push(cells);
        }
    }
    if rows.is_empty() {
        return None;
    }
    let col_count = rows.iter().map(|r| r.len()).max().unwrap_or(0);
    if col_count == 0 {
        return None;
    }
    let fmt_row = |r: &[String]| -> String {
        let mut out = String::from("|");
        for i in 0..col_count {
            let cell = r.get(i).map(|s| s.as_str()).unwrap_or("");
            out.push(' ');
            out.push_str(cell);
            out.push_str(" |");
        }
        out
    };
    let mut out = Vec::with_capacity(rows.len() + 1);
    out.push(fmt_row(&rows[0]));
    let sep: Vec<String> = (0..col_count).map(|_| "---".to_string()).collect();
    out.push(fmt_row(&sep));
    for r in rows.iter().skip(1) {
        out.push(fmt_row(r));
    }
    Some(out.join("\n"))
}

fn render_inline_children<T: ReadTxn>(txn: &T, el: &XmlElementRef, depth: usize) -> String {
    let mut out = String::new();
    for child in el.children(txn) {
        match child {
            XmlNode::Text(txt) => out.push_str(&render_xml_text(txn, &txt, depth)),
            XmlNode::Element(child_el) => out.push_str(&render_inline_element(txn, &child_el, depth + 1)),
            XmlNode::Fragment(f) => {
                for sub in f.children(txn) {
                    if let Some(b) = render_block(txn, sub, depth + 1) {
                        out.push_str(&b);
                    }
                }
            }
        }
    }
    out
}

fn render_inline_element<T: ReadTxn>(txn: &T, el: &XmlElementRef, depth: usize) -> String {
    if depth > MAX_DEPTH {
        return String::new();
    }
    match el.tag().as_ref() {
        "hardBreak" => "  \n".to_string(),
        "image" => render_image(txn, el),
        "wikiLink" => render_wiki_link(txn, el),
        _ => render_inline_children(txn, el, depth),
    }
}

fn render_image<T: ReadTxn>(txn: &T, el: &XmlElementRef) -> String {
    let src = attr_str(txn, el, "src").unwrap_or_default();
    let alt = attr_str(txn, el, "alt").unwrap_or_default();
    let title = attr_str(txn, el, "title").unwrap_or_default();
    if title.is_empty() {
        format!("![{alt}]({src})")
    } else {
        let escaped_title = title.replace('"', "\\\"");
        format!("![{alt}]({src} \"{escaped_title}\")")
    }
}

fn render_wiki_link<T: ReadTxn>(txn: &T, el: &XmlElementRef) -> String {
    let id = attr_str(txn, el, "nodeId").unwrap_or_default();
    let sec = attr_str(txn, el, "sectionSlug").unwrap_or_default();
    let label = attr_str(txn, el, "label").unwrap_or_default();
    let display = if label.is_empty() { id.clone() } else { label };
    if id.is_empty() {
        return display;
    }
    if sec.is_empty() {
        format!("[[node:{id}|{display}]]")
    } else {
        format!("[[node:{id}#{sec}|{display}]]")
    }
}

fn render_xml_text<T: ReadTxn>(txn: &T, txt: &XmlTextRef, depth: usize) -> String {
    let diffs = txt.diff(txn, YChange::identity);
    let mut out = String::new();
    for d in diffs {
        let chunk = match d.insert {
            Out::Any(Any::String(s)) => apply_marks(&s, d.attributes.as_deref()),
            Out::YXmlElement(el) => {
                let inner = render_inline_element(txn, &el, depth + 1);
                apply_marks(&inner, d.attributes.as_deref())
            }
            _ => String::new(),
        };
        out.push_str(&chunk);
    }
    out
}

fn has_mark(attrs: &Attrs, name: &str) -> bool {
    match attrs.get(name) {
        None | Some(Any::Null) | Some(Any::Undefined) | Some(Any::Bool(false)) => false,
        Some(_) => true,
    }
}

fn apply_marks(text: &str, attrs_opt: Option<&Attrs>) -> String {
    if text.is_empty() {
        return String::new();
    }
    let attrs = match attrs_opt {
        Some(a) if !a.is_empty() => a,
        _ => return text.to_string(),
    };

    // Keep leading/trailing whitespace outside emphasis markers so Markdown parses cleanly.
    let leading_len = text.len() - text.trim_start().len();
    let trailing_len = text.len() - text.trim_end().len();
    if leading_len + trailing_len >= text.len() {
        return text.to_string();
    }
    let lead = &text[..leading_len];
    let trail = &text[text.len() - trailing_len..];
    let core = &text[leading_len..text.len() - trailing_len];

    let mut s = if has_mark(attrs, "code") {
        wrap_inline_code(core)
    } else {
        core.to_string()
    };

    if has_mark(attrs, "bold") || has_mark(attrs, "strong") {
        s = format!("**{s}**");
    }
    if has_mark(attrs, "italic") || has_mark(attrs, "em") {
        s = format!("*{s}*");
    }
    if has_mark(attrs, "strike") {
        s = format!("~~{s}~~");
    }
    if let Some(Any::Map(link_map)) = attrs.get("link") {
        if let Some(Any::String(href)) = link_map.get("href") {
            let title = match link_map.get("title") {
                Some(Any::String(t)) if !t.is_empty() => Some(t.as_ref()),
                _ => None,
            };
            s = match title {
                Some(t) => format!("[{s}]({href} \"{}\")", t.replace('"', "\\\"")),
                None => format!("[{s}]({href})"),
            };
        }
    }
    format!("{lead}{s}{trail}")
}

fn wrap_inline_code(core: &str) -> String {
    let mut max_run = 0usize;
    let mut run = 0usize;
    for ch in core.chars() {
        if ch == '`' {
            run += 1;
            if run > max_run {
                max_run = run;
            }
        } else {
            run = 0;
        }
    }
    let ticks = "`".repeat(max_run + 1);
    if core.starts_with('`') || core.ends_with('`') {
        format!("{ticks} {core} {ticks}")
    } else {
        format!("{ticks}{core}{ticks}")
    }
}

fn choose_code_fence(raw: &str) -> String {
    let mut max_ticks = 2usize;
    for line in raw.lines() {
        let trimmed = line.trim_start();
        if trimmed.starts_with("```") {
            let count = trimmed.chars().take_while(|&c| c == '`').count();
            if count > max_ticks {
                max_ticks = count;
            }
        }
    }
    "`".repeat(max_ticks + 1)
}

fn collect_plain_text<T: ReadTxn>(txn: &T, el: &XmlElementRef) -> String {
    let mut out = String::new();
    for child in el.children(txn) {
        match child {
            XmlNode::Text(t) => out.push_str(&t.get_string(txn)),
            XmlNode::Element(e) => {
                if e.tag().as_ref() == "hardBreak" {
                    out.push('\n');
                } else {
                    out.push_str(&collect_plain_text(txn, &e));
                }
            }
            XmlNode::Fragment(_) => {}
        }
    }
    out
}
