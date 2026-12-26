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

function isAsciiWs(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\r' || ch === '\n' || ch === '\f' || ch === '\v'
}

function skipAsciiWs(s: string, pos: number): number {
  while (pos < s.length && isAsciiWs(s[pos])) pos++
  return pos
}

function findClosingBracket(s: string, openPos: number): number {
  let depth = 1
  let i = openPos + 1
  while (i < s.length) {
    const ch = s[i]
    if (ch === '\\') {
      i += 2
    } else if (ch === '[') {
      depth++
      i++
    } else if (ch === ']') {
      depth--
      if (depth === 0) return i
      i++
    } else {
      i++
    }
  }
  return -1
}

function matchTitleAndClose(s: string, startPos: number): { closeParen: number; titleRaw: string } | null {
  const opener = s[startPos]
  const closer = opener === '(' ? ')' : opener
  let i = startPos + 1
  while (i < s.length) {
    const ch = s[i]
    if (ch === '\\') {
      i += 2
    } else if (ch === closer) {
      const after = skipAsciiWs(s, i + 1)
      if (after < s.length && s[after] === ')') {
        return { closeParen: after, titleRaw: s.slice(startPos, i + 1) }
      }
      return null
    } else {
      i++
    }
  }
  return null
}

function parseLinkTarget(s: string, startPos: number): { dest: string; titleRaw: string | null; closeParen: number } | null {
  const len = s.length
  const p = skipAsciiWs(s, startPos)
  if (p >= len) return null

  if (s[p] === '<') {
    let k = p + 1
    while (k < len) {
      const ch = s[k]
      if (ch === '\\') {
        k += 2
      } else if (ch === '>') {
        const q = skipAsciiWs(s, k + 1)
        if (q < len && s[q] === ')') {
          return { dest: s.slice(p + 1, k), titleRaw: null, closeParen: q }
        }
        if (q < len && (s[q] === '"' || s[q] === "'" || s[q] === '(')) {
          const title = matchTitleAndClose(s, q)
          if (title) {
            return { dest: s.slice(p + 1, k), titleRaw: title.titleRaw, closeParen: title.closeParen }
          }
        }
        // Unescaped '>' inside an angle destination (e.g. <data:image/svg+xml,<svg/>>):
        // fall through to balanced-paren scan so the full payload is inspected.
        break
      } else {
        k++
      }
    }
  }

  let depth = 0
  let k = p
  while (k < len) {
    const ch = s[k]
    if (ch === '\\') {
      k += 2
    } else if (ch === '(') {
      depth++
      k++
    } else if (ch === ')') {
      if (depth === 0) {
        return { dest: s.slice(p, k).trim(), titleRaw: null, closeParen: k }
      }
      depth--
      k++
    } else if (depth === 0 && isAsciiWs(ch)) {
      const q = skipAsciiWs(s, k)
      if (q < len && s[q] === ')') {
        return { dest: s.slice(p, k).trim(), titleRaw: null, closeParen: q }
      }
      if (q < len && (s[q] === '"' || s[q] === "'" || s[q] === '(')) {
        const title = matchTitleAndClose(s, q)
        if (title) {
          return { dest: s.slice(p, k).trim(), titleRaw: title.titleRaw, closeParen: title.closeParen }
        }
      }
      // Embedded whitespace not followed by a valid title: keep scanning so
      // obfuscated schemes like "java\tscript:alert(1)" are never truncated.
      k = q
    } else {
      k++
    }
  }
  return null
}

function sanitizeMarkdownAndHtml(segment: string): string {
  let out = ''
  let plain = ''
  const flushPlain = () => {
    if (!plain) return
    out += sanitizeHtmlSegment(plain)
    plain = ''
  }

  let i = 0
  const len = segment.length
  while (i < len) {
    const isImage = segment[i] === '!' && segment[i + 1] === '['
    const isLink = !isImage && segment[i] === '['
    if (!isImage && !isLink) {
      plain += segment[i++]
      continue
    }
    const bracketOpen = isImage ? i + 1 : i
    const bracketClose = findClosingBracket(segment, bracketOpen)
    if (bracketClose < 0 || segment[bracketClose + 1] !== '(') {
      plain += segment[i++]
      continue
    }
    const parsed = parseLinkTarget(segment, bracketClose + 2)
    if (!parsed) {
      plain += segment[i++]
      continue
    }
    flushPlain()
    const rawLabel = segment.slice(bracketOpen + 1, bracketClose)
    const cleanLabel = sanitizeHtmlSegment(rawLabel)
    if (isImage) {
      if (!isSafeImageUrl(parsed.dest)) {
        out += cleanLabel ? `[blocked image: ${cleanLabel}]` : ''
      } else {
        let destPart = segment.slice(bracketClose + 2, parsed.closeParen)
        if (parsed.titleRaw) {
          const cleanTitle = sanitizeHtmlSegment(parsed.titleRaw)
          const tIdx = destPart.lastIndexOf(parsed.titleRaw)
          if (tIdx >= 0) {
            destPart = destPart.slice(0, tIdx) + cleanTitle + destPart.slice(tIdx + parsed.titleRaw.length)
          }
        }
        out += `![${cleanLabel}](${destPart})`
      }
    } else {
      if (!isSafeLinkUrl(parsed.dest)) {
        out += cleanLabel
      } else {
        let destPart = segment.slice(bracketClose + 2, parsed.closeParen)
        if (parsed.titleRaw) {
          const cleanTitle = sanitizeHtmlSegment(parsed.titleRaw)
          const tIdx = destPart.lastIndexOf(parsed.titleRaw)
          if (tIdx >= 0) {
            destPart = destPart.slice(0, tIdx) + cleanTitle + destPart.slice(tIdx + parsed.titleRaw.length)
          }
        }
        out += `[${cleanLabel}](${destPart})`
      }
    }
    i = parsed.closeParen + 1
  }
  flushPlain()
  return out
}

function sanitizeInlineBlock(block: string): string {
  let out = ''
  let i = 0
  const len = block.length
  while (i < len) {
    const tick = block.indexOf('`', i)
    if (tick < 0) {
      out += sanitizeMarkdownAndHtml(block.slice(i))
      break
    }
    if (tick > i) {
      out += sanitizeMarkdownAndHtml(block.slice(i, tick))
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
