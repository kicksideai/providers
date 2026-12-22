// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Client-side Markdown & URI sanitizer mirroring kb10/src/live/markdown_sanitize.lua.
// Blocks XSS vectors (javascript:, vbscript:, data:text/html, data:image/svg+xml,
// raw script/iframe/object/embed/svg tags, and inline event handlers).

const SAFE_LINK_SCHEMES = new Set(['http:', 'https:', 'mailto:'])
const SAFE_DATA_IMAGE_RE = /^data:image\/(png|jpeg|jpg|gif|webp);base64,[a-z0-9+/=\s]+$/i

function stripControlChars(value: string): string {
  let out = ''
  for (let i = 0; i < value.length; i++) {
    const code = value.charCodeAt(i)
    if (code >= 0x20 && code !== 0x7f) out += value[i]
  }
  return out.trim()
}

export function isSafeLinkUrl(raw: string): boolean {
  const cleaned = stripControlChars(raw)
  if (!cleaned) return false
  if (cleaned.startsWith('#') || (cleaned.startsWith('/') && !cleaned.startsWith('//'))) return true
  const schemeMatch = cleaned.match(/^([a-z][a-z0-9+.-]*:)/i)
  if (!schemeMatch) return !cleaned.startsWith('//')
  return SAFE_LINK_SCHEMES.has(schemeMatch[1].toLowerCase())
}

export function isSafeImageUrl(raw: string): boolean {
  const cleaned = stripControlChars(raw)
  if (!cleaned) return false
  if (cleaned.startsWith('/') && !cleaned.startsWith('//')) return true
  if (cleaned.toLowerCase().startsWith('data:')) return SAFE_DATA_IMAGE_RE.test(cleaned)
  const schemeMatch = cleaned.match(/^([a-z][a-z0-9+.-]*:)/i)
  if (!schemeMatch) return !cleaned.startsWith('//')
  const scheme = schemeMatch[1].toLowerCase()
  return scheme === 'http:' || scheme === 'https:'
}

export function sanitizeMarkdown(input: string): string {
  if (!input) return ''
  let out = input.replace(/\r\n/g, '\n').replace(/\r/g, '\n')
  // Strip dangerous HTML container blocks and standalone tags.
  out = out.replace(/<\s*(script|iframe|object|embed|style|svg|math|form|base|meta|link)\b[^>]*>[\s\S]*?<\s*\/\s*\1\s*>/gi, '')
  out = out.replace(/<\s*\/?\s*(script|iframe|object|embed|style|svg|math|form|base|meta|link)\b[^>]*\/?>/gi, '')
  // Strip inline HTML event handlers (onclick=, onerror=, etc.).
  out = out.replace(/(<[a-z][^>]*?)\s+on[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, '$1')
  // Sanitize Markdown images ![alt](url)
  out = out.replace(/!\[([^\]]*)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (_m, alt: string, url: string, title?: string) => {
    if (!isSafeImageUrl(url)) return alt ? `[blocked image: ${alt}]` : ''
    return title ? `![${alt}](${url} "${title}")` : `![${alt}](${url})`
  })
  // Sanitize Markdown links [label](url)
  out = out.replace(/(^|[^!])\[([^\]]+)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (_m, lead: string, label: string, url: string, title?: string) => {
    if (!isSafeLinkUrl(url)) return `${lead}${label}`
    return title ? `${lead}[${label}](${url} "${title}")` : `${lead}[${label}](${url})`
  })
  return out
}

export interface DiffLine {
  kind: 'same' | 'add' | 'del'
  text: string
}

// Bounded line-level LCS diff for comparing document versions cleanly.
export function diffLines(before: string, after: string): DiffLine[] {
  const a = (before || '').split('\n')
  const b = (after || '').split('\n')
  // Guard quadratic memory for very large docs: fall back to prefix/suffix diff.
  if (a.length * b.length > 160000) {
    let prefix = 0
    const minLen = Math.min(a.length, b.length)
    while (prefix < minLen && a[prefix] === b[prefix]) prefix++
    let suffix = 0
    while (suffix < minLen - prefix && a[a.length - 1 - suffix] === b[b.length - 1 - suffix]) suffix++
    const out: DiffLine[] = []
    for (let i = 0; i < prefix; i++) out.push({ kind: 'same', text: a[i] })
    for (let i = prefix; i < a.length - suffix; i++) out.push({ kind: 'del', text: a[i] })
    for (let i = prefix; i < b.length - suffix; i++) out.push({ kind: 'add', text: b[i] })
    for (let i = a.length - suffix; i < a.length; i++) out.push({ kind: 'same', text: a[i] })
    return out
  }

  const m = a.length
  const n = b.length
  const dp: Uint16Array[] = Array.from({ length: m + 1 }, () => new Uint16Array(n + 1))
  for (let i = m - 1; i >= 0; i--) {
    for (let j = n - 1; j >= 0; j--) {
      dp[i][j] = a[i] === b[j] ? dp[i + 1][j + 1] + 1 : Math.max(dp[i + 1][j], dp[i][j + 1])
    }
  }
  const out: DiffLine[] = []
  let i = 0
  let j = 0
  while (i < m && j < n) {
    if (a[i] === b[j]) {
      out.push({ kind: 'same', text: a[i] })
      i++
      j++
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      out.push({ kind: 'del', text: a[i++] })
    } else {
      out.push({ kind: 'add', text: b[j++] })
    }
  }
  while (i < m) out.push({ kind: 'del', text: a[i++] })
  while (j < n) out.push({ kind: 'add', text: b[j++] })
  return out
}
