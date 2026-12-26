// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { ref } from 'vue'
import {
  clearWikiCache,
  fetchConnections,
  fetchDocumentBundle,
  getCachedConnections,
  getCachedDocument,
  invalidateDocument,
  invalidateKbCache,
  prefetchDocument,
} from './wikiCache'
import WikiGraphView from './WikiGraphView.vue'
import type { GraphConcept, GraphEdge, WikiTreeResponse } from '../types'

const proxy = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  patch: vi.fn(),
  del: vi.fn(),
  on: vi.fn(),
  config: null as { value: { config: { kb_id: string; route?: string; view?: 'wiki' | 'graph' } } } | null,
}))

vi.mock('@wippy-fe/proxy', () => ({
  api: {
    get: proxy.get,
    post: proxy.post,
    patch: proxy.patch,
    delete: proxy.del,
  },
  on: proxy.on,
  host: { toast: vi.fn(), handleError: vi.fn() },
  loadByTagName: vi.fn(async () => {}),
}))
vi.mock('@iconify/vue', () => ({ Icon: { render: () => null } }))
vi.mock('@wippy-fe/webcomponent-vue', () => ({
  useProps: () => proxy.config!,
  useEvents: () => vi.fn(),
}))

const { default: KbWiki } = await import('../KbWiki.vue')

const TiptapStub = {
  name: 'TiptapDocWorkspace',
  props: ['kbId', 'node', 'backLabel', 'scrollToSection', 'wikiMode', 'breadcrumbs', 'topics', 'hasRightRail', 'showMobileNav', 'showBack', 'canWrite', 'libraryOrg', 'wikiPages'],
  emits: ['back', 'select-topic', 'updated', 'delete-permanent', 'open-wiki-link', 'headings-change', 'active-heading', 'create-subpage', 'open-crumb', 'open-mobile-nav'],
  template: `
    <div class="tiptap-stub" :data-node-id="node?.id" :data-scroll-section="scrollToSection" :data-back-label="backLabel">
      <button class="stub-back" @click="$emit('back')">{{ backLabel }}</button>
      <slot name="bar-extra" />
      <slot name="right-rail" />
    </div>
  `,
}

const graphConcepts: GraphConcept[] = [
  { id: 't-comm', node_type: 'concept', label: 'Commercial', description: 'Pricing and sales rules.' },
  {
    id: 'p-pricing',
    node_type: 'document',
    label: 'Pricing',
    description: 'Tiers and enterprise plans.',
    headings: [
      { slug: 'tiers', title: 'Pricing Tiers', level: 2 },
      { slug: 'enterprise', title: 'Enterprise', level: 2 },
    ],
    topics: [{ id: 't-comm', label: 'Commercial' }],
    incoming_links: 0,
    outgoing_links: 1,
  },
  {
    id: 'p-discounts',
    node_type: 'document',
    label: 'Discount Policy',
    description: 'Approval matrix for off-list discounts.',
    headings: [{ slug: 'who-decides', title: 'Who Decides', level: 2 }],
    topics: [{ id: 't-comm', label: 'Commercial' }],
    incoming_links: 1,
    outgoing_links: 0,
  },
  {
    id: 'sec:p-discounts#who-decides',
    node_type: 'section',
    label: 'Who Decides',
    page_id: 'p-discounts',
    page_title: 'Discount Policy',
    section_slug: 'who-decides',
  },
]

const graphEdges: GraphEdge[] = [
  { id: 'c1', from_node_id: 'p-pricing', to_node_id: 't-comm', edge_type: 'categorized_as' },
  { id: 'c2', from_node_id: 'p-discounts', to_node_id: 't-comm', edge_type: 'categorized_as' },
  { id: 'h1', from_node_id: 'p-discounts', to_node_id: 'sec:p-discounts#who-decides', edge_type: 'has_section' },
  {
    id: 's1',
    from_node_id: 'p-pricing',
    to_node_id: 'sec:p-discounts#who-decides',
    from_label: 'Pricing',
    to_label: 'Who Decides',
    edge_type: 'section_link',
    context_snippet: 'See Who Decides before offering >10%.',
  },
]

const inlineTree: WikiTreeResponse = {
  home: null,
  description: 'Commercial handbook',
  pages: [
    {
      id: 'p-pricing',
      title: 'Pricing',
      parent_page_id: null,
      position: 0,
      is_home: false,
      pinned: true,
      excerpt: 'Tiers and enterprise plans.',
      headings: [
        { slug: 'tiers', title: 'Pricing Tiers', level: 2 },
        { slug: 'enterprise', title: 'Enterprise', level: 2 },
      ],
      topics: [{ id: 't-comm', label: 'Commercial' }],
      incoming_links: 0,
      outgoing_links: 1,
    },
    {
      id: 'p-discounts',
      title: 'Discount Policy',
      parent_page_id: null,
      position: 1,
      is_home: false,
      pinned: false,
      excerpt: 'Approval matrix for off-list discounts.',
      headings: [{ slug: 'who-decides', title: 'Who Decides', level: 2 }],
      topics: [{ id: 't-comm', label: 'Commercial' }],
      incoming_links: 1,
      outgoing_links: 0,
    },
  ],
  topics: [{ id: 't-comm', label: 'Commercial', description: 'Pricing and sales rules.', count: 2 }],
  top_sections: [
    { page_id: 'p-discounts', page_title: 'Discount Policy', section_slug: 'who-decides', section_title: 'Who Decides', link_count: 1 },
  ],
  total_links: 1,
}

beforeEach(() => {
  vi.clearAllMocks()
  clearWikiCache()
  localStorage.clear()
  proxy.on.mockReturnValue(vi.fn())
  proxy.config = ref({ config: { kb_id: 'kb-1', view: 'graph' } })
  proxy.get.mockImplementation(async (url: string) => {
    if (url.includes('/graph?')) {
      return {
        data: {
          success: true,
          nodes: graphConcepts,
          edges: graphEdges,
          wiki_tree: inlineTree,
        },
      }
    }
    if (url.startsWith('/api/v1/knowledge/')) {
      return { data: { success: true, access_level: 15 } }
    }
    if (url.endsWith('/documents/p-pricing')) {
      return {
        data: {
          success: true,
          document: { id: 'p-pricing', title: 'Pricing', content: '# Pricing\n\n## Pricing Tiers\n\nStarter and Enterprise.', version: 1, metadata: { title: 'Pricing' } },
        },
      }
    }
    if (url.endsWith('/documents/p-discounts')) {
      return {
        data: {
          success: true,
          document: { id: 'p-discounts', title: 'Discount Policy', content: '# Discount Policy\n\n## Who Decides\n\nVP Sales.', version: 2, metadata: { title: 'Discount Policy' } },
        },
      }
    }
    if (url.endsWith('/suggestions')) return { data: { success: true, suggestions: [] } }
    if (url.endsWith('/comments')) return { data: { success: true, comments: [] } }
    if (url.endsWith('/connections')) {
      return {
        data: {
          success: true,
          incoming: [],
          outgoing: [],
          topics: [{ id: 't-comm', label: 'Commercial' }],
          local_graph: { center_id: 'p-pricing', neighbors: [{ id: 'p-discounts', title: 'Discount Policy', direction: 'out' }] },
        },
      }
    }
    return { data: { success: true } }
  })
})

describe('wikiCache SWR & deduplication', () => {
  it('deduplicates concurrent prefetch + open calls and invalidates cleanly', async () => {
    prefetchDocument('kb-1', 'p-pricing')
    const bundle = await fetchDocumentBundle('kb-1', 'p-pricing')
    expect(bundle.document?.title).toBe('Pricing')

    // Second read hits cache with zero extra GETs
    const cached = await fetchDocumentBundle('kb-1', 'p-pricing')
    expect(cached.document?.id).toBe('p-pricing')
    const docCalls = proxy.get.mock.calls.filter((call) => String(call[0]).endsWith('/documents/p-pricing'))
    expect(docCalls).toHaveLength(1)

    invalidateDocument('kb-1', 'p-pricing')
    expect(getCachedDocument('kb-1', 'p-pricing')).toBeNull()

    await fetchConnections('kb-1', 'p-pricing')
    expect(getCachedConnections('kb-1', 'p-pricing')?.local_graph.neighbors).toHaveLength(1)
    invalidateKbCache('kb-1')
    expect(getCachedConnections('kb-1', 'p-pricing')).toBeNull()
  })
})

describe('WikiGraphView rich preview & keyboard continuity', () => {
  it('shows clickable # Sections on a Page node and emits open-page with sectionSlug', async () => {
    const wrapper = mount(WikiGraphView, {
      props: {
        kbId: 'kb-1',
        concepts: graphConcepts,
        edges: graphEdges,
        selectedId: 'p-pricing',
        active: true,
        loading: false,
      },
    })

    try {
      await flushPromises()
      const chips = wrapper.findAll('.wkg-prev-sec-chip')
      expect(chips).toHaveLength(2)
      expect(chips[0].text()).toContain('Pricing Tiers')

      await chips[1].trigger('click')
      expect(wrapper.emitted('open-page')?.[0]?.[0]).toEqual({
        pageId: 'p-pricing',
        sectionSlug: 'enterprise',
      })
    } finally {
      wrapper.unmount()
    }
  })

  it('shows Topic pages + Browse CTA and opens selected node on Enter key', async () => {
    const wrapper = mount(WikiGraphView, {
      props: {
        kbId: 'kb-1',
        concepts: graphConcepts,
        edges: graphEdges,
        selectedId: 't-comm',
        active: true,
        loading: false,
      },
    })

    try {
      await flushPromises()
      expect(wrapper.text()).toContain('Browse 2 pages')
      expect(wrapper.text()).toContain('Discount Policy')
      expect(wrapper.text()).toContain('Pricing')

      window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter' }))
      await flushPromises()
      expect(wrapper.emitted('open-topic')?.[0]).toEqual(['t-comm'])
    } finally {
      wrapper.unmount()
    }
  })
})

describe('KbWiki single-roundtrip + seamless Graph <-> Document round-trip', () => {
  it('loads graph + wiki_tree in 1 HTTP call and preserves Graph without refetching across round-trips', async () => {
    const wrapper = mount(KbWiki, {
      global: {
        stubs: {
          TiptapDocWorkspace: TiptapStub,
          AddPanel: { template: '<div />' },
          KbSearch: { template: '<div />' },
        },
      },
    })

    try {
      await flushPromises()
      const graphCalls = () => proxy.get.mock.calls.filter((call) => String(call[0]).includes('/graph?'))
      const treeCalls = () => proxy.get.mock.calls.filter((call) => String(call[0]).includes('/wiki/tree'))
      expect(graphCalls()).toHaveLength(1)
      expect(treeCalls()).toHaveLength(0)

      // Apply a filter in Graph before opening a page
      const graphView = wrapper.findComponent(WikiGraphView)
      expect(graphView.exists()).toBe(true)
      await graphView.get('.wkg-search-input').setValue('Pricing')
      expect((graphView.get('.wkg-search-input').element as HTMLInputElement).value).toBe('Pricing')

      // Open a section directly from the Graph
      graphView.vm.$emit('open-page', { pageId: 'p-discounts', sectionSlug: 'who-decides' })
      await flushPromises()

      // Document opens with contextual "Back to Graph" and section scroll target
      const editor = wrapper.get('.tiptap-stub')
      expect(editor.attributes('data-node-id')).toBe('p-discounts')
      expect(editor.attributes('data-scroll-section')).toBe('who-decides')
      expect(editor.attributes('data-back-label')).toBe('Back to Graph')

      // Click "Back to Graph" in the Document header bar
      await wrapper.get('[data-testid="doc-show-in-graph"]').trigger('click')
      await flushPromises()

      // Graph stayed mounted (zero unmount/re-layout) and made ZERO extra /graph refetches!
      expect(graphCalls()).toHaveLength(1)
      expect(graphView.props('active')).toBe(true)
      expect(graphView.props('selectedId')).toBe('sec:p-discounts#who-decides')
      expect(graphView.props('focusNonce')).toBeGreaterThan(0)
    } finally {
      wrapper.unmount()
    }
  })
})
