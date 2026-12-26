// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { describe, expect, it } from 'vitest'
import { isSafeImageUrl, isSafeLinkUrl, sanitizeMarkdown } from './markdownSanitize'

describe('markdownSanitize allowlist guard', () => {
  it('blocks entity-obfuscated, control-char, and protocol-relative URIs', () => {
    expect(isSafeLinkUrl('https://example.com/docs')).toBe(true)
    expect(isSafeLinkUrl('mailto:team@example.com')).toBe(true)
    expect(isSafeLinkUrl('/relative/path#sec')).toBe(true)
    expect(isSafeLinkUrl('#anchor')).toBe(true)

    expect(isSafeLinkUrl('javascript:alert(1)')).toBe(false)
    expect(isSafeLinkUrl('java&#x09;script:alert(1)')).toBe(false)
    expect(isSafeLinkUrl('&#106;avascript&#58;alert(1)')).toBe(false)
    expect(isSafeLinkUrl('java&colon;alert(1)')).toBe(false)
    expect(isSafeLinkUrl('vbscript:msgbox(1)')).toBe(false)
    expect(isSafeLinkUrl('//evil.example/phish')).toBe(false)
    expect(isSafeLinkUrl('/\\evil.example/phish')).toBe(false)

    expect(isSafeImageUrl('/api/v1/uploads/123')).toBe(true)
    expect(isSafeImageUrl('https://cdn.example.com/pic.png')).toBe(true)
    expect(isSafeImageUrl('data:image/svg+xml,<svg onload=alert(1)>')).toBe(false)
    expect(isSafeImageUrl('&#106;avascript:alert(1)')).toBe(false)
  })

  it('strips dangerous tags, event handlers, nested tag reconstructions, and unclosed tags', () => {
    const adversarial = [
      'Safe prose: 2 < 5 and x > 1.',
      '<script>alert(1)</script>',
      '<scr<script>ipt>alert(2)</scr</script>ipt>',
      '<img src=x onerror=alert(3)>',
      '<svg onload=alert(4)><circle r=1/></svg>',
      '<details open ontoggle=alert(5)>Visible summary</details>',
      '<a href="javascript:alert(6)">Click me</a>',
      '<iframe srcdoc="<script>alert(7)</script>"></iframe>',
      '<img src=x onerror=alert(8)',
      'Link [bad](&#106;avascript:alert(9)) and [good](https://example.com)',
      'Autolink <https://example.com/safe> and break<br/>kept.',
      'Inline `<script>inline_code_kept()</script>` preserved.',
      '```html',
      '<script>fenced_code_kept()</script>',
      '```',
    ].join('\n')

    const clean = sanitizeMarkdown(adversarial)
    expect(clean).toContain('2 < 5 and x > 1.')
    expect(clean).toContain('Visible summary')
    expect(clean).toContain('Click me')
    expect(clean).toContain('[good](https://example.com)')
    expect(clean).toContain('<https://example.com/safe>')
    expect(clean).toContain('<br/>')
    expect(clean).toContain('`<script>inline_code_kept()</script>`')
    expect(clean).toContain('<script>fenced_code_kept()</script>')

    expect(clean).not.toContain('alert(1)')
    expect(clean).not.toContain('alert(2)')
    expect(clean).not.toContain('onerror=alert(3)')
    expect(clean).not.toContain('onload=alert(4)')
    expect(clean).not.toContain('ontoggle=alert(5)')
    expect(clean).not.toContain('javascript:alert(6)')
    expect(clean).not.toContain('alert(7)')
    expect(clean).not.toContain('<img')
    expect(clean).not.toContain('<svg')
    expect(clean).not.toContain('<details')
    expect(clean).not.toContain('<iframe')
    expect(clean).not.toContain('&#106;avascript')
  })

  it('blocks Markdown link/image destination parser bypasses while keeping balanced parens and titles', () => {
    const bypasses = [
      '[x](java\tscript:alert(1))',
      '[x](java\nscript:alert(1))',
      '[x](java\r\nscript:alert(1))',
      '[x]( javascript:alert(1))',
      '[x](<java\tscript:alert(1)>)',
      '[x](< javascript:alert(1)>)',
      '[x](&#x6a;avascript:alert(1))',
      '[x](java&#x09;script:alert(1) "title")',
      '![x](<data:image/svg+xml,<svg onload=alert(1)>>)',
      '![x]( java\tscript:alert(1))',
    ]
    for (const payload of bypasses) {
      const clean = sanitizeMarkdown(payload)
      expect(clean, `bypass survived for ${JSON.stringify(payload)}`).not.toContain('alert(1)')
    }
    expect(sanitizeMarkdown('[x](java\tscript:alert(1))')).toBe('x')
    expect(sanitizeMarkdown('[x]( javascript:alert(1))')).toBe('x')
    expect(sanitizeMarkdown('[x](<java\tscript:alert(1)>)')).toBe('x')
    expect(sanitizeMarkdown('[x](&#x6a;avascript:alert(1))')).toBe('x')

    const safeWiki = '[wiki](https://en.wikipedia.org/wiki/Foo_(bar) "Foo (bar)")'
    expect(sanitizeMarkdown(safeWiki)).toBe(safeWiki)
    const safeAngle = '[space](<https://example.com/a b> "Title")'
    expect(sanitizeMarkdown(safeAngle)).toBe(safeAngle)
  })
})
