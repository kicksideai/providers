// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { describe, expect, it } from 'vitest'
import { contextualPrefixCoverage } from './docMeta'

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
