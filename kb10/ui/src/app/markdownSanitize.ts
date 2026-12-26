// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Client-side Markdown & URI allowlist sanitizer mirroring
// kb10/src/engine/live/markdown_sanitize.lua. Decodes HTML entities and strips
// control chars before scheme validation, and uses a deterministic character
// tokenizer (never single-pass regex blacklists) to remove all non-allowlisted
// raw HTML outside code fences and inline code spans.

const SAFE_LINK_SCHEMES = new Set(['http:', 'https:', 'mailto:'])
const SAFE_DATA_IMAGE_RE = /^data:image\/(png|jpeg|jpg|gif|webp);base64,[a-z0-9+/=\s]+$/i

const DROP_BODY_TAGS = new Set([
  'script', 'style', 'iframe', 'object', 'embed',
  'svg', 'math', 'template', 'textarea', 'title', 'noscript',
])

const NAMED_ENTITIES: Record<string, string> = {
  colon: ':',
  tab: '\t',
  newline: '\n',
  sol: '/',
  bsol: '\\',
  amp: '&',
  lt: '<',
  gt: '>',
  quot: '"',
  apos: "'",
}

function decodeHtmlEntities(value: string): string {
  return value
    .replace(/&#x([0-9a-f]+);?/gi, (_m, hex: string) => {
      const n = Number.parseInt(hex, 16)
      return Number.isFinite(n) && n >= 0 && n <= 127 ? String.fromCharCode(n) : ''
    })
    .replace(/&#(\d+);?/g, (_m, dec: string) => {
      const n = Number.parseInt(dec, 10)
      return Number.isFinite(n) && n >= 0 && n <= 127 ? String.fromCharCode(n) : ''
    })
    .replace(/&([a-z]+);/gi, (m, name: string) => NAMED_ENTITIES[name.toLowerCase()] ?? m)
}

function stripControlAndSpace(value: string): string {
  let out = ''
  for (let i = 0; i < value.length; i++) {
    const code = value.charCodeAt(i)
    if (code > 0x20 && code !== 0x7f) out += value[i]
  }
  return out
}

function normalizeUrlTarget(raw: string): string {
  let s = raw.trim()
  if (s.startsWith('<') && s.endsWith('>')) s = s.slice(1, -1).trim()
  return s
}

function isProtocolRelativeOrBackslash(raw: string): boolean {
  const cleaned = stripControlAndSpace(decodeHtmlEntities(raw))
  return cleaned.startsWith('//') || cleaned.startsWith('/\\') || cleaned.startsWith('\\')
}

export function isSafeLinkUrl(raw: string): boolean {
  const normalized = normalizeUrlTarget(raw)
  if (!normalized) return false
  if (isProtocolRelativeOrBackslash(normalized)) return false
  const cleaned = stripControlAndSpace(decodeHtmlEntities(normalized))
  if (!cleaned) return false
  if (cleaned.startsWith('#') || (cleaned.startsWith('/') && !cleaned.startsWith('//'))) return true
  const schemeMatch = cleaned.match(/^([a-z][a-z0-9+.-]*:)/i)
  if (!schemeMatch) return true
  return SAFE_LINK_SCHEMES.has(schemeMatch[1].toLowerCase())
}

export function isSafeImageUrl(raw: string): boolean {
  const normalized = normalizeUrlTarget(raw)
  if (!normalized) return false
  if (isProtocolRelativeOrBackslash(normalized)) return false
  const cleaned = stripControlAndSpace(decodeHtmlEntities(normalized))
  if (!cleaned) return false
  if (cleaned.startsWith('/') && !cleaned.startsWith('//')) return true
  if (cleaned.toLowerCase().startsWith('data:')) return SAFE_DATA_IMAGE_RE.test(cleaned)
  const schemeMatch = cleaned.match(/^([a-z][a-z0-9+.-]*:)/i)
  if (!schemeMatch) return true
  const scheme = schemeMatch[1].toLowerCase()
  return scheme === 'http:' || scheme === 'https:'
}

function isSafeAutolink(inner: string): boolean {
  if (!inner || /[\s"'<>]/.test(inner)) return false
  const cleaned = stripControlAndSpace(decodeHtmlEntities(inner))
  const schemeMatch = cleaned.match(/^([a-z][a-z0-9+.-]*:)/i)
  if (!schemeMatch || !SAFE_LINK_SCHEMES.has(schemeMatch[1].toLowerCase())) return false
  return isSafeLinkUrl(inner)
}

function isSafeVoidTag(inner: string): boolean {
  const lowered = inner.trim().toLowerCase()
  return lowered === 'br' || lowered === 'br/' || lowered === 'br /'
    || lowered === 'hr' || lowered === 'hr/' || lowered === 'hr /'
}

function findTagEnd(text: string, start: number): number {
  let quote = ''
  for (let i = start + 1; i < text.length; i++) {
    const ch = text[i]
    if (quote) {
      if (ch === quote) quote = ''
    } else if (ch === '"' || ch === "'") {
      quote = ch
    } else if (ch === '>') {
      return i
    } else if (ch === '<') {
      return -1
    }
  }
  return -1
}

function stripRawHtmlOnce(segment: string): string {
  let out = ''
  let i = 0
  const len = segment.length
  while (i < len) {
    const lt = segment.indexOf('<', i)
    if (lt < 0) {
      out += segment.slice(i)
      break
    }
    if (lt > i) out += segment.slice(i, lt)
    const nextCh = segment[lt + 1] || ''
    if (!nextCh || !/^[a-z/!?]$/i.test(nextCh)) {
      out += '<'
      i = lt + 1
    } else if (segment.startsWith('<!--', lt)) {
      const close = segment.indexOf('-->', lt + 4)
      i = close >= 0 ? close + 3 : len
    } else if (nextCh === '!' || nextCh === '?') {
      const close = segment.indexOf('>', lt + 2)
      i = close >= 0 ? close + 1 : len
    } else {
      const gt = findTagEnd(segment, lt)
      if (gt < 0) {
        out += '&lt;'
        i = lt + 1
      } else {
        const inner = segment.slice(lt + 1, gt)
        if (isSafeAutolink(inner) || isSafeVoidTag(inner)) {
          out += segment.slice(lt, gt + 1)
          i = gt + 1
        } else {
          const isClosing = inner.startsWith('/')
          const nameMatch = (isClosing ? inner.slice(1) : inner).match(/^\s*([a-z][a-z0-9:-]*)/i)
          const tagName = nameMatch ? nameMatch[1].toLowerCase() : ''
          const selfClosing = /\/\s*$/.test(inner)
          if (!isClosing && !selfClosing && DROP_BODY_TAGS.has(tagName)) {
            let searchPos = gt + 1
            let matchedEnd = -1
            while (searchPos < len) {
              const closeLt = segment.indexOf('</', searchPos)
              if (closeLt < 0) break
              const closeGt = segment.indexOf('>', closeLt + 2)
              if (closeGt < 0) break
              const closeName = segment.slice(closeLt + 2, closeGt).trim().toLowerCase()
              if (closeName === tagName) {
                matchedEnd = closeGt + 1
                break
              }
              searchPos = closeLt + 2
            }
            i = matchedEnd >= 0 ? matchedEnd : len
          } else {
            i = gt + 1
          }
        }
      }
    }
  }
  return out
}

function sanitizeHtmlSegment(segment: string): string {
  let cur = segment
  for (let pass = 0; pass < 6; pass++) {
    const next = stripRawHtmlOnce(cur)
    if (next === cur) break
    cur = next
  }
  return cur
}

function sanitizeMarkdownLinks(segment: string): string {
  let out = segment.replace(/!\[([^\]]*)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (_m, alt: string, url: string, title?: string) => {
    if (!isSafeImageUrl(url)) return alt ? `[blocked image: ${alt}]` : ''
    return title ? `![${alt}](${url} "${title}")` : `![${alt}](${url})`
  })
  out = out.replace(/(^|[^!])\[([^\]]+)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (_m, lead: string, label: string, url: string, title?: string) => {
    if (!isSafeLinkUrl(url)) return `${lead}${label}`
    return title ? `${lead}[${label}](${url} "${title}")` : `${lead}[${label}](${url})`
  })
  return out
}

function sanitizeInlineBlock(block: string): string {
  let out = ''
  let i = 0
  const len = block.length
  while (i < len) {
    const tick = block.indexOf('`', i)
    if (tick < 0) {
      out += sanitizeHtmlSegment(sanitizeMarkdownLinks(block.slice(i)))
      break
    }
    if (tick > i) {
      out += sanitizeHtmlSegment(sanitizeMarkdownLinks(block.slice(i, tick)))
    }
    let runEnd = tick
    while (runEnd < len && block[runEnd] === '`') runEnd++
    const ticks = block.slice(tick, runEnd)
    const close = block.indexOf(ticks, runEnd)
    if (close >= 0) {
      out += block.slice(tick, close + ticks.length)
      i = close + ticks.length
    } else {
      out += ticks
      i = runEnd
    }
  }
  return out
}

export function sanitizeMarkdown(input: string): string {
  if (!input) return ''
  const lines = input.replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n')
  const out: string[] = []
  let plain: string[] = []
  let fenced = false
  let fenceChar = ''

  const flushPlain = () => {
    if (!plain.length) return
    out.push(sanitizeInlineBlock(plain.join('\n')))
    plain = []
  }

  for (const line of lines) {
    const fenceMatch = line.match(/^\s*(```+|~~~+)/)
    if (fenceMatch) {
      const ch = fenceMatch[1][0]
      if (!fenced) {
        flushPlain()
        fenced = true
        fenceChar = ch
        out.push(line)
      } else if (ch === fenceChar) {
        fenced = false
        fenceChar = ''
        out.push(line)
      } else {
        out.push(line)
      }
    } else if (fenced) {
      out.push(line)
    } else {
      plain.push(line)
    }
  }
  flushPlain()
  return out.join('\n')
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
