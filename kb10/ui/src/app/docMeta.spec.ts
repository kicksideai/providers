// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { describe, expect, it } from 'vitest'
import { chunkCount, contextualPrefixCoverage, docBadge, docIcon, fullDate, relativeTime } from './docMeta'

const doc = (fields: Record<string, unknown>) => ({ id: 'doc', ...fields })
const node = (metadata: Record<string, unknown>) => ({ id: 'doc', metadata })

describe('contextualPrefixCoverage', () => {
  it('keeps producer-supplied prefix coverage even with no model configured', () => {
    expect(contextualPrefixCoverage(node({
      contextual_prefix_chunks: 2,
      contextual_prefix_total_chunks: 5,
      chunk_enrichment_model: '',
    }))).toEqual({ prefixed: 2, total: 5 })
  })

  it('distinguishes a recorded zero from legacy metadata', () => {
    expect(contextualPrefixCoverage(node({
      contextual_prefix_chunks: 0,
      contextual_prefix_total_chunks: 5,
    }))).toEqual({ prefixed: 0, total: 5 })
    expect(contextualPrefixCoverage(node({}))).toBeNull()
  })

  it('rejects stale or malformed coverage rather than overstating it', () => {
    expect(contextualPrefixCoverage(node({
      contextual_prefix_chunks: 6,
      contextual_prefix_total_chunks: 5,
    }))).toBeNull()
  })
})

describe('docBadge', () => {
  it('maps known content types', () => {
    expect(docBadge(doc({ content_type: 'application/pdf' }))).toBe('PDF')
    expect(docBadge(doc({ content_type: 'text/markdown' }))).toBe('MD')
  })
  it('derives a badge from a filename extension', () => {
    expect(docBadge(doc({ metadata: { filename: 'report.xlsx' } }))).toBe('XLSX')
    expect(docBadge(doc({ metadata: { filename: 'data.weird' } }))).toBe('WEIRD')
  })
  it('falls back to URL / IMG / DOC', () => {
    expect(docBadge(doc({ metadata: { source_url: 'http://x/y' } }))).toBe('URL')
    expect(docBadge(doc({ content_type: 'image/png' }))).toBe('IMG')
    expect(docBadge(doc({}))).toBe('DOC')
  })
})

describe('docIcon', () => {
  it('prefers source_url globe, then content-type icons', () => {
    expect(docIcon(doc({ metadata: { source_url: 'x' } }))).toBe('tabler:world')
    expect(docIcon(doc({ content_type: 'application/pdf' }))).toBe('tabler:file-type-pdf')
    expect(docIcon(doc({ content_type: 'text/csv' }))).toBe('tabler:table')
    expect(docIcon(doc({ content_type: 'image/jpeg' }))).toBe('tabler:photo')
    expect(docIcon(doc({}))).toBe('tabler:file-text')
  })
})

describe('relativeTime', () => {
  it('returns empty for missing / invalid', () => {
    expect(relativeTime(undefined)).toBe('')
    expect(relativeTime('nope')).toBe('')
  })
  it('buckets recent times', () => {
    const now = Date.now()
    expect(relativeTime(new Date(now - 5000).toISOString())).toBe('just now')
    expect(relativeTime(new Date(now - 5 * 60_000).toISOString())).toBe('5m ago')
    expect(relativeTime(new Date(now - 3 * 3600_000).toISOString())).toBe('3h ago')
    expect(relativeTime(new Date(now - 2 * 86400_000).toISOString())).toBe('2d ago')
  })
})

describe('fullDate', () => {
  it('returns empty for missing / invalid, formats otherwise', () => {
    expect(fullDate(undefined)).toBe('')
    expect(fullDate('nope')).toBe('')
    expect(fullDate('2026-01-02T03:04:00Z').length).toBeGreaterThan(0)
  })
})

describe('chunkCount', () => {
  it('reads metadata.chunk_count or null', () => {
    expect(chunkCount(doc({ metadata: { chunk_count: 12 } }))).toBe(12)
    expect(chunkCount(doc({ metadata: {} }))).toBeNull()
    expect(chunkCount(doc({}))).toBeNull()
  })
})
