// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, shallowMount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import WikiReader from './WikiReader.vue'
import type { GraphConcept } from './types'

const proxy = vi.hoisted(() => ({ get: vi.fn() }))
vi.mock('@wippy-fe/proxy', () => ({
  api: { get: proxy.get },
  loadByTagName: vi.fn(async () => {}),
}))

const TiptapStub = {
  name: 'TiptapDocWorkspace',
  props: ['kbId', 'node', 'canWrite', 'libraryOrg', 'showBack', 'backLabel', 'topics', 'relativePath'],
  emits: ['back', 'select-topic', 'updated', 'delete-permanent'],
  template: `<div class="tiptap-stub" :data-node-id="node?.id" :data-back-label="backLabel" :data-relative-path="relativePath"><button class="stub-back" @click="$emit('back')">Back</button></div>`,
}

beforeEach(() => {
  vi.clearAllMocks()
})

describe('WikiReader', () => {
  it('renders a Library-style table for multi-doc topics with paths, badges, and opens full-surface Tiptap on click', async () => {
    const root = { id: 'root', label: 'Wiki', is_root: true }
    const concept = { id: 'topic', label: 'Pricing' }
    const documents = [
      {
        id: 'design',
        metadata: { title: 'Discount rules', filename: 'Spec.txt', relative_path: 'Design/Spec.txt' },
        last_editor_name: 'Ann Weber',
        last_editor_kind: 'human',
        active_editors: 3,
        pending_suggestions: 2,
        updated_at: new Date().toISOString(),
      },
      {
        id: 'review',
        metadata: { title: 'Approval matrix', filename: 'Spec.txt', relative_path: 'Review/Spec.txt' },
        last_editor_name: 'Pricing agent',
        last_editor_kind: 'agent',
        updated_at: new Date().toISOString(),
      },
      {
        id: 'legacy',
        metadata: { title: 'Legacy tiers', filename: 'Legacy.txt' },
      },
    ]
    proxy.get.mockImplementation(async (url: string) => {
      const doc = documents.find(({ id }) => url.endsWith('node_id=' + id))
      return {
        data: doc
          ? { success: true, node: { ...doc, content: '# Spec' } }
          : { success: true, nodes: [] },
      }
    })

    const wrapper = shallowMount(WikiReader, {
      props: {
        kbId: 'kb',
        concept,
        edges: [
          { id: 'e-root', edge_type: 'subtopic_of', from_node_id: concept.id, to_node_id: root.id },
          ...documents.map(({ id }) => ({ id, edge_type: 'categorized_as', from_node_id: id, to_node_id: concept.id })),
        ],
        conceptsById: new Map<string, GraphConcept>([[root.id, root], [concept.id, concept]]),
        canWrite: true,
      },
      global: { stubs: { TiptapDocWorkspace: TiptapStub, StatusPill: false } },
    })

    try {
      await flushPromises()
      // Legacy Rendered | Chunks tabs and Read/Collapse accordions are gone
      expect(wrapper.find('.wr-doc-toggle').exists()).toBe(false)
      expect(wrapper.find('.tb').exists()).toBe(false)

      const rows = wrapper.findAll('[data-testid="wiki-page-row"]')
      expect(rows).toHaveLength(3)
      expect(rows[0].get('.doc-row-path').text()).toBe('Design/Spec.txt')
      expect(rows[0].get('.doc-row-path').attributes('title')).toBe('Design/Spec.txt')
      expect(rows[0].text()).toContain('3 editing')
      expect(rows[0].text()).toContain('2 new')
      expect(rows[0].text()).toContain('Ann Weber')
      expect(rows[1].get('.doc-row-path').text()).toBe('Review/Spec.txt')
      expect(rows[1].text()).toContain('Pricing agent')
      expect(rows[2].find('.doc-row-path').exists()).toBe(false)

      // Click first page -> opens full-surface TiptapDocWorkspace with Back to Pricing
      await rows[0].trigger('click')
      await flushPromises()
      const editor = wrapper.get('.tiptap-stub')
      expect(editor.attributes('data-node-id')).toBe('design')
      expect(editor.attributes('data-back-label')).toBe('Back to Pricing')
      expect(editor.attributes('data-relative-path')).toBe('Design/Spec.txt')

      // Clicking Back returns directly to the multi-doc table
      await editor.get('.stub-back').trigger('click')
      await flushPromises()
      expect(wrapper.findAll('[data-testid="wiki-page-row"]')).toHaveLength(3)
    } finally {
      wrapper.unmount()
    }
  })

  it.each([
    ['Nested/Only path.md', 'Nested/Only path.md'],
    ['', ''],
    ['  ', ''],
    [42, ''],
  ])('opens a single document straight into Tiptap and passes normalized relative_path (%s)', async (relativePath, expected) => {
    proxy.get.mockImplementation(async (url: string) => ({
      data: url.endsWith('node_id=doc')
        ? { success: true, node: { id: 'doc', content: '# Only path', metadata: { title: 'Only path', relative_path: relativePath } } }
        : { success: true, nodes: [] },
    }))
    const wrapper = shallowMount(WikiReader, {
      props: {
        kbId: 'kb',
        concept: { id: 'doc', node_type: 'document', label: 'Only path' },
        edges: [],
        conceptsById: new Map(),
        canWrite: true,
      },
      global: { stubs: { TiptapDocWorkspace: TiptapStub } },
    })

    try {
      await flushPromises()
      expect(wrapper.find('.wr-doc-toggle').exists()).toBe(false)
      const editor = wrapper.get('.tiptap-stub')
      expect(editor.attributes('data-node-id')).toBe('doc')
      expect(editor.attributes('data-relative-path')).toBe(expected)
    } finally {
      wrapper.unmount()
    }
  })

  it('renders Topic Overview cards for category nodes with subtopics', async () => {
    const root = { id: 'root', label: 'Sales wiki', is_root: true, description: 'Team playbook and policies.' }
    const pricing = { id: 'pricing', label: 'Pricing', description: 'Discount rules and approvals.', document_count: 3 }
    const renewals = { id: 'renewals', label: 'Renewals', description: 'Annual renewal terms.', document_count: 1 }

    const wrapper = shallowMount(WikiReader, {
      props: {
        kbId: 'kb',
        concept: root,
        edges: [
          { id: 'e1', edge_type: 'subtopic_of', from_node_id: pricing.id, to_node_id: root.id },
          { id: 'e2', edge_type: 'subtopic_of', from_node_id: renewals.id, to_node_id: root.id },
        ],
        conceptsById: new Map<string, GraphConcept>([[root.id, root], [pricing.id, pricing], [renewals.id, renewals]]),
        canWrite: true,
      },
    })

    try {
      await flushPromises()
      const cards = wrapper.findAll('.wr-card')
      expect(cards).toHaveLength(2)
      expect(cards[0].text()).toContain('Pricing')
      expect(cards[0].text()).toContain('3 pages')
      expect(cards[1].text()).toContain('Renewals')
      expect(cards[1].text()).toContain('1 page')

      await cards[0].trigger('click')
      expect(wrapper.emitted('navigate')?.[0]?.[0]).toEqual(pricing)
    } finally {
      wrapper.unmount()
    }
  })
})
