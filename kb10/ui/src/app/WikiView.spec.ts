// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import WikiView from './WikiView.vue'

const proxy = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  del: vi.fn(),
}))

vi.mock('@wippy-fe/proxy', () => ({
  api: {
    get: proxy.get,
    post: proxy.post,
    delete: proxy.del,
  },
  host: { toast: vi.fn(), handleError: vi.fn() },
  loadByTagName: vi.fn(async () => {}),
}))
vi.mock('@iconify/vue', () => ({ Icon: { render: () => null } }))

const TiptapStub = {
  name: 'TiptapDocWorkspace',
  props: ['kbId', 'node', 'canWrite', 'libraryOrg', 'showBack', 'backLabel', 'topics', 'relativePath'],
  emits: ['back', 'select-topic', 'updated', 'delete-permanent'],
  template: `<div class="tiptap-stub" :data-node-id="node?.id" :data-title="node?.metadata?.title || ''"><button class="stub-back" @click="$emit('back')">Back</button></div>`,
}

const concepts = [
  { id: '01950000-0000-7000-8000-000000000001', label: 'Sales wiki', is_root: true },
  { id: '01950000-0000-7000-8000-000000000002', label: 'Pricing', document_count: 1 },
  { id: '01950000-0000-7000-8000-000000000003', label: 'Renewals', document_count: 0 },
  { id: '01950000-0000-7000-8000-000000000004', label: 'Discount rules', node_type: 'document' },
]

const edges = [
  { id: 'e1', edge_type: 'subtopic_of', from_node_id: concepts[1].id, to_node_id: concepts[0].id },
  { id: 'e2', edge_type: 'subtopic_of', from_node_id: concepts[2].id, to_node_id: concepts[0].id },
  { id: 'e3', edge_type: 'categorized_as', from_node_id: concepts[3].id, to_node_id: concepts[1].id },
]

beforeEach(() => {
  vi.clearAllMocks()
  proxy.get.mockImplementation(async (url: string) => {
    if (url.includes('/api/v1/knowledge/kb')) {
      return { data: { success: true, access_level: 15 } }
    }
    if (url.includes(`node_id=${concepts[3].id}`)) {
      return {
        data: {
          success: true,
          node: {
            id: concepts[3].id,
            content: '# Discount rules\n\nA discount above 10% needs approval.',
            metadata: { title: 'Discount rules' },
          },
        },
      }
    }
    return { data: { success: true, nodes: [] } }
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
            concept_id: body.concept_id,
            metadata: { title: body.title },
          },
        },
      }
    }
    return { data: { success: true } }
  })
})

describe('WikiView', () => {
  it('renders Topics RailHeader with Overview + topics and creates a visual page straight into Tiptap', async () => {
    const wrapper = mount(WikiView, {
      props: {
        kbId: 'kb',
        concepts,
        edges,
        selectedId: concepts[1].id,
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
      // Crisp RailHeader replaces legacy .kb-railtop
      expect(wrapper.find('.kb-railtop').exists()).toBe(false)
      expect(wrapper.get('.kx-railhead-title').text()).toBe('Topics')

      // Rail shows Overview + top-level topics, with Pricing active
      const railLabels = wrapper.findAll('.wn-wiki-item').map((el) => el.text().trim())
      expect(railLabels).toEqual(['Overview', 'Pricing', 'Renewals'])
      const activeItem = wrapper.get('.wn-wiki-item.on')
      expect(activeItem.text()).toContain('Pricing')

      // Single-doc topic Pricing opens directly into TiptapDocWorkspace
      expect(wrapper.get('.tiptap-stub').attributes('data-node-id')).toBe(concepts[3].id)

      // Clicking "+ New page" in RailHeader creates a page attached to Pricing and opens Tiptap
      const newPageBtn = wrapper.get('button[aria-label="New page"]')
      await newPageBtn.trigger('click')
      await flushPromises()

      expect(proxy.post).toHaveBeenCalledWith(
        '/api/v1/kb10/kb/documents',
        expect.objectContaining({
          title: 'Untitled page',
          concept_id: concepts[1].id,
        }),
      )
      expect(wrapper.get('.tiptap-stub').attributes('data-node-id')).toBe('01950000-0000-7000-8000-000000000099')
    } finally {
      wrapper.unmount()
    }
  })
})
