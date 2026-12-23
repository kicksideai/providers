// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { describe, expect, it } from 'vitest'
import * as Y from 'yjs'
import {
  blocks,
  norm,
  toDoc,
  toMarkdown,
  seedXmlFragment,
  readMarkdownFromDoc,
  sanitizeUrl,
} from './convert'

describe('lossless block-by-block Markdown <-> Tiptap converter', () => {
  const FIXTURES: Record<string, string> = {
    headings_and_prose: [
      '# Service agreement',
      '',
      'This agreement covers **hosting**, *support*, ~~legacy fees~~, and `SLA` reports.',
      '',
      '## Payment',
      '',
      'Invoices are due within 30 days. See [billing policy](https://example.com/billing).',
    ].join('\n'),

    gfm_table: [
      '# Pricing',
      '',
      '| Service | Monthly fee | Currency |',
      '| --- | --- | --- |',
      '| Hosting | 1,200 | USD |',
      '| Support | 800 | USD |',
    ].join('\n'),

    task_checklist: [
      '## Renewal checklist',
      '',
      '- [x] Confirm SLA metrics',
      '- [ ] Review pricing annex',
      '- [ ] Sign renewal order',
    ].join('\n'),

    code_and_quote: [
      '> Important legal notice for all enterprise accounts.',
      '',
      '```ts',
      'export const timeoutMs = 30000',
      '```',
    ].join('\n'),

    verbatim_and_page_markers: [
      '<!-- page: 1 -->',
      '',
      '# Extracted Contract',
      '',
      '<div class="custom-stamp">Confidential Annex</div>',
      '',
      'Standard editable paragraph below the locked block.',
    ].join('\n'),

    wiki_section_links: [
      '# Enterprise Playbook',
      '',
      '## Negotiation',
      '',
      'Before offering a discount, verify [[node:01950000-0000-7000-8000-000000000010#who-decides|Discount Policy -> Who Decides]] and [[node:01950000-0000-7000-8000-000000000011|Pricing Tiers]].',
    ].join('\n'),
  }

  it('parses inline [[node:<uuid>#<slug>|Label]] tokens into editable wikiLink nodes and serializes back losslessly', () => {
    const md = 'Check [[node:01950000-0000-7000-8000-000000000010#who-decides|Discount Policy -> Who Decides]] today.'
    const doc = toDoc(md)
    const para = doc.content?.[0]
    expect(para?.type).toBe('paragraph')
    const linkNode = para?.content?.find((n) => n.type === 'wikiLink')
    expect(linkNode).toBeTruthy()
    expect(linkNode?.attrs).toEqual({
      nodeId: '01950000-0000-7000-8000-000000000010',
      sectionSlug: 'who-decides',
      label: 'Discount Policy -> Who Decides',
    })
    expect(toMarkdown(doc, '')).toBe(md)
  })

  it.each(Object.entries(FIXTURES))('round-trips %s with zero semantic loss', (_name, md) => {
    const doc = toDoc(md)
    const out = toMarkdown(doc, md)
    expect(norm(out)).toBe(norm(md))
    // Untouched document preserves exact bytes!
    expect(out.trim()).toBe(md.trim())
  })

  it('preserves untouched block bytes when only one paragraph is edited', () => {
    const original = [
      '# Framework Contract',
      '',
      '<!-- page: 1 -->',
      '',
      '| Item | Fee |',
      '| :--- | ---: |',
      '| Hosting | 1200 |',
      '',
      'Invoices are due within 14 days.',
    ].join('\n')

    const doc = toDoc(original)
    const lastIdx = doc.content!.length - 1
    doc.content![lastIdx] = {
      type: 'paragraph',
      content: [{ type: 'text', text: 'Invoices are due within 30 days.' }],
    }
    const saved = toMarkdown(doc, original)
    // Untouched table alignment & page marker keep exact original bytes!
    expect(saved).toContain('<!-- page: 1 -->')
    expect(saved).toContain('| :--- | ---: |')
    expect(saved).toContain('Invoices are due within 30 days.')
    expect(saved).not.toContain('within 14 days')
  })

  it('locks raw HTML and link definitions as verbatim nodes so nothing is dropped', () => {
    const md = '<!-- page: 2 -->\n\nParagraph text.\n\n[ref]: https://example.com "Title"\n'
    const parsed = blocks(md)
    const verbatimBlocks = parsed.filter((b) => b.node.type === 'verbatim')
    expect(verbatimBlocks.length).toBeGreaterThanOrEqual(2)
    expect(toMarkdown(toDoc(md), md)).toContain('<!-- page: 2 -->')
    expect(toMarkdown(toDoc(md), md)).toContain('[ref]: https://example.com "Title"')
  })

  it('deterministically seeds Y.XmlFragment with clientID = 1 and reads back identically', () => {
    const md = FIXTURES.gfm_table
    const seedA = seedXmlFragment(md, 1)
    const seedB = seedXmlFragment(md, 1)
    expect(seedA).toEqual(seedB)

    const ydoc = new Y.Doc()
    Y.applyUpdate(ydoc, seedA)
    const roundtripped = readMarkdownFromDoc(ydoc, md)
    expect(norm(roundtripped)).toBe(norm(md))
    ydoc.destroy()
  })

  it('rejects dangerous XSS URL schemes while permitting safe links and relative paths', () => {
    expect(sanitizeUrl('javascript:alert(1)')).toBeNull()
    expect(sanitizeUrl('JAVASCRIPT:void(0)')).toBeNull()
    expect(sanitizeUrl('vbscript:msgbox(1)')).toBeNull()
    expect(sanitizeUrl('data:text/html,<script>alert(1)</script>')).toBeNull()
    expect(sanitizeUrl('data:image/svg+xml;base64,PHN2Zz4=', true)).toBeNull()
    expect(sanitizeUrl('https://kickside.ai/docs')).toBe('https://kickside.ai/docs')
    expect(sanitizeUrl('mailto:legal@example.com')).toBe('mailto:legal@example.com')
    expect(sanitizeUrl('/api/v1/kb10/file')).toBe('/api/v1/kb10/file')
    expect(sanitizeUrl('data:image/png;base64,iVBORw0KGgo=', true)).toBe('data:image/png;base64,iVBORw0KGgo=')
  })
})
