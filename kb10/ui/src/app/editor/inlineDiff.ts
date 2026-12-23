// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Visual word-level inline diff (<del> / <ins>) for Document History & Suggestions.
// Strictly escapes all HTML entities so untrusted document text can never inject markup.

function escapeHtml(text: string): string {
  return text
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;')
}

function tokenizeWords(line: string): string[] {
  return line.match(/\S+|\s+/g) || []
}

interface DiffSpan {
  kind: 'same' | 'del' | 'ins'
  text: string
}

// Compute word-level LCS diff between two lines (bounded to prevent O(N^2) blowups).
export function diffWords(oldLine: string, newLine: string): DiffSpan[] {
  if (oldLine === newLine) return [{ kind: 'same', text: newLine }]
  const a = tokenizeWords(oldLine)
  const b = tokenizeWords(newLine)
  if (a.length * b.length > 60_000) {
    return [
      ...(oldLine ? [{ kind: 'del' as const, text: oldLine }] : []),
      ...(newLine ? [{ kind: 'ins' as const, text: newLine }] : []),
    ]
  }
  const m = a.length
  const n = b.length
  const dp: Uint16Array[] = Array.from({ length: m + 1 }, () => new Uint16Array(n + 1))
  for (let i = m - 1; i >= 0; i--) {
    for (let j = n - 1; j >= 0; j--) {
      dp[i][j] = a[i] === b[j] ? dp[i + 1][j + 1] + 1 : Math.max(dp[i + 1][j], dp[i][j + 1])
    }
  }
  const raw: DiffSpan[] = []
  let i = 0
  let j = 0
  while (i < m && j < n) {
    if (a[i] === b[j]) {
      raw.push({ kind: 'same', text: a[i] })
      i++
      j++
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      raw.push({ kind: 'del', text: a[i++] })
    } else {
      raw.push({ kind: 'ins', text: b[j++] })
    }
  }
  while (i < m) raw.push({ kind: 'del', text: a[i++] })
  while (j < n) raw.push({ kind: 'ins', text: b[j++] })

  // Coalesce adjacent spans of the same kind for clean <del>/<ins> pills.
  const out: DiffSpan[] = []
  for (const s of raw) {
    const prev = out[out.length - 1]
    if (prev && prev.kind === s.kind) prev.text += s.text
    else out.push({ ...s })
  }
  return out
}

// Sentence-aware word diff: keeps related sentences word-diffed cleanly while
// rendering completely rewritten sentences as clean <del>old</del> <ins>new</ins>
// blocks instead of interleaving coincidental stopwords ("the", "in").
function splitSentences(text: string): string[] {
  return text.split(/(?<=[.!?])\s+/).filter(Boolean)
}

function diffSentencePair(oldSentence: string, newSentence: string): DiffSpan[] {
  if (oldSentence === newSentence) return [{ kind: 'same', text: newSentence }]
  const raw = diffWords(oldSentence, newSentence)
  let sameWords = 0
  let totalWords = 0
  for (const s of raw) {
    const words = s.text.trim().split(/\s+/).filter(Boolean).length
    totalWords += words
    if (s.kind === 'same') sameWords += words
  }
  if (totalWords > 0 && sameWords / totalWords < 0.45) {
    return [
      { kind: 'del', text: oldSentence },
      { kind: 'same', text: ' ' },
      { kind: 'ins', text: newSentence },
    ]
  }
  return raw
}

function diffParagraphText(oldText: string, newText: string): DiffSpan[] {
  const a = splitSentences(oldText)
  const b = splitSentences(newText)
  if (a.length <= 1 && b.length <= 1) return diffSentencePair(oldText, newText)

  const out: DiffSpan[] = []
  const maxLen = Math.max(a.length, b.length)
  for (let idx = 0; idx < maxLen; idx++) {
    if (idx > 0) out.push({ kind: 'same', text: ' ' })
    const sA = a[idx]
    const sB = b[idx]
    if (sA && sB) out.push(...diffSentencePair(sA, sB))
    else if (sA) out.push({ kind: 'del', text: sA })
    else if (sB) out.push({ kind: 'ins', text: sB })
  }
  return out
}

function renderInlineSpans(spans: DiffSpan[]): string {
  return spans
    .map((s) => {
      const esc = escapeHtml(s.text)
      if (s.kind === 'del') return `<del>${esc}</del>`
      if (s.kind === 'ins') return `<ins>${esc}</ins>`
      return esc
    })
    .join('')
}

function stripHeading(line: string): { level: number; text: string } | null {
  const m = /^(#{1,4})\s+(.*)$/.exec(line)
  if (!m) return null
  return { level: m[1].length, text: m[2] }
}

function renderBlockHtml(line: string, diffHtml?: string): string {
  const h = stripHeading(line)
  if (h) {
    const tag = `h${Math.min(h.level, 3)}`
    return `<${tag}>${diffHtml ?? escapeHtml(h.text)}</${tag}>`
  }
  const bq = /^>\s?(.*)$/.exec(line)
  if (bq) return `<blockquote><p>${diffHtml ?? escapeHtml(bq[1])}</p></blockquote>`
  const li = /^[-*+]\s+(.*)$/.exec(line)
  if (li) return `<ul><li>${diffHtml ?? escapeHtml(li[1])}</li></ul>`
  return `<p>${diffHtml ?? escapeHtml(line)}</p>`
}

function parseTable(block: string): string[][] | null {
  const lines = block.trim().split('\n').map((l) => l.trim()).filter(Boolean)
  if (lines.length < 2 || !lines[0].includes('|') || !/^\|?[\s:|-]+\|?$/.test(lines[1])) return null
  const splitRow = (row: string) =>
    row.replace(/^\|/, '').replace(/\|$/, '').split('|').map((c) => c.trim())
  return [splitRow(lines[0]), ...lines.slice(2).map(splitRow)]
}

function renderTableHtml(rows: string[][]): string {
  if (!rows.length) return ''
  const head = rows[0].map((c) => `<th>${escapeHtml(c)}</th>`).join('')
  const body = rows
    .slice(1)
    .map((r) => `<tr>${r.map((c) => `<td>${escapeHtml(c)}</td>`).join('')}</tr>`)
    .join('')
  return `<table><thead><tr>${head}</tr></thead><tbody>${body}</tbody></table>`
}

function splitParagraphs(md: string): string[] {
  return (md || '')
    .replace(/\r\n/g, '\n')
    .split(/\n{2,}/)
    .map((b) => b.trim())
    .filter(Boolean)
}

// Produce visual prose HTML with <del> and <ins> inline highlights comparing
// `beforeMd` -> `afterMd` (rendered inside `.prose`).
export function renderVisualDiffHtml(beforeMd: string, afterMd: string): string {
  const a = splitParagraphs(beforeMd)
  const b = splitParagraphs(afterMd)

  // Block-level LCS alignment so unchanged headings/tables/paragraphs stay aligned.
  const m = a.length
  const n = b.length
  const dp: Uint16Array[] = Array.from({ length: m + 1 }, () => new Uint16Array(n + 1))
  for (let i = m - 1; i >= 0; i--) {
    for (let j = n - 1; j >= 0; j--) {
      dp[i][j] = a[i] === b[j] ? dp[i + 1][j + 1] + 1 : Math.max(dp[i + 1][j], dp[i][j + 1])
    }
  }

  const out: string[] = []
  let i = 0
  let j = 0
  while (i < m || j < n) {
    if (i < m && j < n && a[i] === b[j]) {
      const tbl = parseTable(a[i])
      out.push(tbl ? renderTableHtml(tbl) : renderBlockHtml(a[i]))
      i++
      j++
      continue
    }
    const delBlocks: string[] = []
    const insBlocks: string[] = []
    while (i < m && (j >= n || dp[i + 1][j] >= dp[i][j + 1]) && (j >= n || a[i] !== b[j])) {
      delBlocks.push(a[i++])
    }
    while (j < n && (i >= m || dp[i][j + 1] > dp[i + 1][j]) && (i >= m || a[i] !== b[j])) {
      insBlocks.push(b[j++])
    }

    const pairs = Math.min(delBlocks.length, insBlocks.length)
    for (let k = 0; k < pairs; k++) {
      const oldH = stripHeading(delBlocks[k])
      const newH = stripHeading(insBlocks[k])
      const oldText = oldH ? oldH.text : delBlocks[k]
      const newText = newH ? newH.text : insBlocks[k]
      const inline = renderInlineSpans(diffParagraphText(oldText, newText))
      out.push(renderBlockHtml(insBlocks[k], inline))
    }
    for (let k = pairs; k < delBlocks.length; k++) {
      const h = stripHeading(delBlocks[k])
      const txt = h ? h.text : delBlocks[k]
      out.push(renderBlockHtml(delBlocks[k], `<del>${escapeHtml(txt)}</del>`))
    }
    for (let k = pairs; k < insBlocks.length; k++) {
      const h = stripHeading(insBlocks[k])
      const txt = h ? h.text : insBlocks[k]
      out.push(renderBlockHtml(insBlocks[k], `<ins>${escapeHtml(txt)}</ins>`))
    }
  }
  return out.join('\n')
}

// Short snippet showing the changed words between two texts (for Suggestion cards).
export function renderSuggestionSnippetHtml(currentMd: string, proposedMd: string): string {
  const a = splitParagraphs(currentMd)
  const b = splitParagraphs(proposedMd)
  const maxLen = Math.max(a.length, b.length)
  for (let i = 0; i < maxLen; i++) {
    if ((a[i] || '') !== (b[i] || '')) {
      const spans = diffWords(a[i] || '', b[i] || '')
      return renderInlineSpans(spans).slice(0, 600)
    }
  }
  return ''
}
