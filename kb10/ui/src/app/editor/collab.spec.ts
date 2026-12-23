// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { describe, expect, it } from 'vitest'
import * as Y from 'yjs'
import { Awareness, encodeAwarenessUpdate, applyAwarenessUpdate } from 'y-protocols/awareness'
import { seedXmlFragment, readMarkdownFromDoc, applyMarkdownToDoc } from './convert'
import { diffWords, renderVisualDiffHtml, renderSuggestionSnippetHtml } from './inlineDiff'

describe('real-time Y.XmlFragment convergence, awareness carets, and visual inline diff', () => {
  it('converges two concurrent offline editors modifying different paragraphs with zero loss', () => {
    const baseMd = [
      '# Service agreement',
      '',
      '## Payment',
      '',
      'Invoices are due within 14 days.',
      '',
      '## Term',
      '',
      'The agreement runs for twelve months.',
    ].join('\n')

    const seed = seedXmlFragment(baseMd, 1)

    const docA = new Y.Doc()
    docA.clientID = 101
    Y.applyUpdate(docA, seed)

    const docB = new Y.Doc()
    docB.clientID = 202
    Y.applyUpdate(docB, seed)

    // Capture incremental deltas from both clients editing concurrently while offline.
    const updatesA: Uint8Array[] = []
    const updatesB: Uint8Array[] = []
    docA.on('update', (u) => updatesA.push(u))
    docB.on('update', (u) => updatesB.push(u))

    // Editor A edits Payment section
    applyMarkdownToDoc(docA, baseMd.replace('14 days', '30 days'), 'local')
    // Editor B edits Term section concurrently from the exact same base state
    applyMarkdownToDoc(docB, baseMd.replace('twelve months', 'twenty-four months'), 'local')

    // Reconnect: exchange deltas in opposite orders and assert exact convergence
    for (const u of updatesB) Y.applyUpdate(docA, u)
    for (const u of updatesA) Y.applyUpdate(docB, u)

    const finalA = readMarkdownFromDoc(docA, baseMd)
    const finalB = readMarkdownFromDoc(docB, baseMd)

    expect(finalA).toBe(finalB)
    expect(finalA).toContain('30 days')
    expect(finalA).toContain('twenty-four months')

    docA.destroy()
    docB.destroy()
  })

  it('exchanges collaborator awareness state (name + color + cursor) via y-protocols', () => {
    const docA = new Y.Doc()
    const docB = new Y.Doc()
    const awA = new Awareness(docA)
    const awB = new Awareness(docB)

    awA.setLocalStateField('user', { name: 'Ann Weber', color: '#2563eb' })
    const encoded = encodeAwarenessUpdate(awA, [docA.clientID])
    applyAwarenessUpdate(awB, encoded, 'server')

    const states = awB.getStates()
    expect(states.get(docA.clientID)).toMatchObject({
      user: { name: 'Ann Weber', color: '#2563eb' },
    })

    awA.destroy()
    awB.destroy()
    docA.destroy()
    docB.destroy()
  })

  it('renders clean word-level <del>/<ins> visual diff and strictly escapes HTML', () => {
    const spans = diffWords('Invoices are due within 14 days.', 'Invoices are due within 30 days.')
    expect(spans.some((s) => s.kind === 'del' && s.text.includes('14'))).toBe(true)
    expect(spans.some((s) => s.kind === 'ins' && s.text.includes('30'))).toBe(true)

    const html = renderVisualDiffHtml(
      '# Contract\n\nInvoices are due within 14 days.\n\n<script>alert(1)</script>',
      '# Contract\n\nInvoices are due within 30 days.\n\nSafe text.',
    )
    expect(html).toContain('<h1>Contract</h1>')
    expect(html).toContain('<del>14</del>')
    expect(html).toContain('<ins>30</ins>')
    expect(html).not.toContain('<script>')
    expect(html).toContain('&lt;script&gt;')

    const snippet = renderSuggestionSnippetHtml(
      'The agreement runs for twelve months.',
      'The agreement runs for twenty-four months.',
    )
    expect(snippet).toContain('<del>twelve</del>')
    expect(snippet).toContain('<ins>twenty-four</ins>')
  })

  it('migrates a legacy Y.Text("content") snapshot seamlessly to Tiptap Y.XmlFragment', () => {
    const legacy = new Y.Doc()
    legacy.clientID = 1
    legacy.getText('content').insert(0, '# Recovered\n\nRecovered live note.')
    const legacySnapshot = Y.encodeStateAsUpdate(legacy)

    const client = new Y.Doc()
    Y.applyUpdate(client, legacySnapshot, 'server')
    expect(client.getXmlFragment('default').length).toBe(0)
    expect(client.getText('content').toString()).toContain('Recovered live note.')

    const migratedSeed = seedXmlFragment(client.getText('content').toString(), 2)
    Y.applyUpdate(client, migratedSeed, 'seed')
    expect(client.getXmlFragment('default').length).toBeGreaterThan(0)
    expect(readMarkdownFromDoc(client)).toContain('Recovered live note.')

    legacy.destroy()
    client.destroy()
  })

  it('unescapes CommonMark punctuation escapes and renders lists/checklists/code cleanly in visual History Diff', () => {
    const before = [
      '# Plan',
      '',
      'Line with \\[ALPHA-1\\] tag.',
      '',
      '- [ ] Check gauges',
      '- [x] Verify seals',
    ].join('\n')
    const after = [
      '# Plan',
      '',
      'Line with \\[ALPHA-2\\] tag.',
      '',
      '- [x] Check gauges',
      '- [x] Verify seals',
      '',
      '```ts',
      'const ok = true',
      '```',
    ].join('\n')

    const html = renderVisualDiffHtml(before, after)
    expect(html).not.toContain('\\[')
    expect(html).not.toContain('\\]')
    expect(html).toContain('[ALPHA-1]')
    expect(html).toContain('[ALPHA-2]')
    expect(html).toContain('<pre><code>')
    expect(html).toContain('const ok = true')
  })

  it('renders edited Markdown pipe tables as real HTML tables with per-cell <del>/<ins> diff', () => {
    const before = [
      '## Who decides',
      '',
      '| Discount | Decides |',
      '| --- | --- |',
      '| Up to 15 % | Account manager |',
      '| Above | Management |',
    ].join('\n')
    const after = [
      '## Who decides',
      '',
      '| Discount | Decides |',
      '| --- | --- |',
      '| Up to 10 % | Account manager |',
      '| Up to 20 % | Head of sales |',
      '| Above | Management |',
    ].join('\n')

    const html = renderVisualDiffHtml(before, after)
    expect(html).toContain('<table><thead><tr><th>Discount</th><th>Decides</th></tr></thead>')
    expect(html).toContain('<del>15</del>')
    expect(html).toContain('<ins>10</ins>')
    expect(html).toContain('<td><ins>Up to 20 %</ins></td><td><ins>Head of sales</ins></td>')
    expect(html).not.toContain('| --- |')
  })
})
