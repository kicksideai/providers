// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import WikiView from './WikiView.vue'
import type { WikiTreeResponse } from './types'

const proxy = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  patch: vi.fn(),
  del: vi.fn(),
}))

vi.mock('@wippy-fe/proxy', () => ({
  api: {
    get: proxy.get,
    post: proxy.post,
    patch: proxy.patch,
    delete: proxy.del,
  },
  host: { toast: vi.fn(), handleError: vi.fn() },
  loadByTagName: vi.fn(async () => {}),
}))
vi.mock('@iconify/vue', () => ({ Icon: { render: () => null } }))

const TiptapStub = {
  name: 'TiptapDocWorkspace',
  props: [
    'kbId', 'node', 'canWrite', 'libraryOrg', 'wikiMode', 'wikiPages',
    'scrollToSection', 'breadcrumbs', 'hasRightRail', 'showMobileNav',
    'showBack', 'backLabel', 'topics',
  ],
  emits: ['back', 'select-topic', 'updated', 'delete-permanent', 'open-wiki-link', 'headings-change', 'active-heading', 'create-subpage'],
  template: `
    <div class="tiptap-stub" :data-node-id="node?.id" :data-wiki-mode="String(wikiMode)">
      <button class="stub-back" @click="$emit('back')">Back</button>
      <slot name="bar-extra" />
      <slot name="right-rail" />
    </div>
  `,
}

const concepts = [
  { id: '01950000-0000-7000-8000-000000000001', label: 'Sales wiki', is_root: true },
  { id: '01950000-0000-7000-8000-000000000002', label: 'Pricing', document_count: 1 },
  { id: '01950000-0000-7000-8000-000000000004', label: 'Discount rules', node_type: 'document' },
]

const edges = [
  { id: 'e1', edge_type: 'subtopic_of', from_node_id: concepts[1].id, to_node_id: concepts[0].id },
  { id: 'e3', edge_type: 'categorized_as', from_node_id: concepts[2].id, to_node_id: concepts[1].id },
]

const wikiTree: WikiTreeResponse = {
  home: null,
  description: 'Sales team handbook',
  pages: [
    {
      id: concepts[2].id,
      title: 'Discount rules',
      parent_page_id: null,
      position: 0,
      icon: '',
      is_home: false,
      pinned: true,
      excerpt: 'Discounts above 10% require VP approval.',
      headings: [{ slug: 'who-decides', title: 'Who decides', level: 2 }],
      topics: [{ id: concepts[1].id, label: 'Pricing' }],
      incoming_links: 2,
      outgoing_links: 1,
      metadata: { title: 'Discount rules' },
    },
  ],
  topics: [{ id: concepts[1].id, label: 'Pricing', count: 1 }],
  top_sections: [
    {
      page_id: concepts[2].id,
      page_title: 'Discount rules',
      section_slug: 'who-decides',
      section_title: 'Who decides',
      link_count: 2,
    },
  ],
  total_links: 2,
}

beforeEach(() => {
  vi.clearAllMocks()
  proxy.get.mockImplementation(async (url: string) => {
    if (url.includes('/api/v1/knowledge/kb')) {
      return { data: { success: true, access_level: 15 } }
    }
    if (url.includes('/connections')) {
      return {
        data: {
          success: true,
          incoming: [],
          outgoing: [],
          topics: [{ id: concepts[1].id, label: 'Pricing' }],
          local_graph: { center_id: concepts[2].id, neighbors: [] },
        },
      }
    }
    return { data: { success: true, items: [], nodes: [] } }
  })
  proxy.post.mockImplementation(async (url: string, body: any) => {
    if (url.endsWith('/documents')) {
      return {
        data: {
          success: true,
          document: {
            id: '01950000-0000-7000-8000-000000000099',
            title: body.title,
            content: body.content,
            content_type: 'text/markdown',
            parent_page_id: body.parent_page_id,
            metadata: { title: body.title },
          },
        },
      }
    }
    return { data: { success: true } }
  })
  proxy.patch.mockResolvedValue({ data: { success: true } })
})

describe('WikiView (page-first overhaul)', () => {
  it('renders page-first Wiki rail with Home, nested Pages, Topics, Wiki Home view, and direct + New page creation', async () => {
    const wrapper = mount(WikiView, {
      props: {
        kbId: 'kb',
        concepts,
        edges,
        wikiTree,
        selectedId: '',
        loading: false,
      },
      global: {
        stubs: {
          TiptapDocWorkspace: TiptapStub,
          AddPanel: { template: '<div class="add-panel-stub" />' },
          KbSearch: { template: '<div class="kb-search-stub" />' },
        },
      },
    })

    try {
      await flushPromises()
      expect(wrapper.get('.kx-railhead-title').text()).toBe('Wiki')
      expect(wrapper.text()).toContain('Most connected sections')
      expect(wrapper.text()).toContain('Who decides')
      expect(wrapper.text()).toContain('Discount rules')
      expect(wrapper.text()).toContain('Pricing')

      // Clicking "+ New page" creates a page straight into TiptapDocWorkspace
      const newPageBtn = wrapper.get('button[aria-label="New page"]')
      await newPageBtn.trigger('click')
      await flushPromises()

      expect(proxy.post).toHaveBeenCalledWith(
        '/api/v1/kb10/kb/documents',
        expect.objectContaining({ title: 'Untitled page' }),
      )
      expect(wrapper.get('.tiptap-stub').attributes('data-node-id')).toBe('01950000-0000-7000-8000-000000000099')
      expect(wrapper.get('.tiptap-stub').attributes('data-wiki-mode')).toBe('true')
    } finally {
      wrapper.unmount()
    }
  })

  it('opens a selected page directly in Tiptap alongside WikiRightRail', async () => {
    const wrapper = mount(WikiView, {
      props: {
        kbId: 'kb',
        concepts,
        edges,
        wikiTree,
        selectedId: concepts[2].id,
        loading: false,
      },
      global: {
        stubs: {
          TiptapDocWorkspace: TiptapStub,
          AddPanel: { template: '<div class="add-panel-stub" />' },
          KbSearch: { template: '<div class="kb-search-stub" />' },
        },
      },
    })

    try {
      await flushPromises()
      expect(wrapper.get('.tiptap-stub').attributes('data-node-id')).toBe(concepts[2].id)
      expect(wrapper.find('.wkr-rail').exists()).toBe(true)
      expect(wrapper.text()).toContain('On this page')
      expect(wrapper.text()).toContain('Who decides')
      expect(wrapper.text()).toContain('Local graph')
    } finally {
      wrapper.unmount()
    }
  })
})
