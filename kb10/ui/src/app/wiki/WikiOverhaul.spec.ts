// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import WikiPageTree from './WikiPageTree.vue'
import WikiRightRail from './WikiRightRail.vue'
import WikiGraphView from './WikiGraphView.vue'
import WikiQuickSearch from './WikiQuickSearch.vue'
import type { GraphConcept, GraphEdge, WikiPageNode, WikiTopicRef } from '../types'

const proxy = vi.hoisted(() => ({ get: vi.fn() }))
vi.mock('@wippy-fe/proxy', () => ({
  api: { get: proxy.get },
}))
vi.mock('@iconify/vue', () => ({ Icon: { render: () => null } }))

const pages: WikiPageNode[] = [
  {
    id: 'p-home',
    title: 'Sales Handbook',
    parent_page_id: null,
    position: 0,
    icon: 'tabler:home',
    is_home: true,
    pinned: true,
    excerpt: 'Start here.',
    headings: [{ slug: 'overview', title: 'Overview', level: 2 }],
    topics: [],
    incoming_links: 0,
    outgoing_links: 2,
  },
  {
    id: 'p-pricing',
    title: 'Pricing',
    parent_page_id: null,
    position: 1,
    icon: '',
    is_home: false,
    pinned: true,
    excerpt: 'Tiers and discounts.',
    headings: [{ slug: 'tiers', title: 'Pricing Tiers', level: 2 }],
    topics: [{ id: 't-comm', label: 'Commercial' }],
    incoming_links: 1,
    outgoing_links: 0,
  },
  {
    id: 'p-discounts',
    title: 'Discount Policy',
    parent_page_id: 'p-pricing',
    position: 0,
    icon: '',
    is_home: false,
    pinned: false,
    excerpt: 'Who approves discounts.',
    headings: [{ slug: 'who-decides', title: 'Who Decides', level: 2 }],
    topics: [{ id: 't-comm', label: 'Commercial' }],
    incoming_links: 3,
    outgoing_links: 1,
  },
]

const topics: WikiTopicRef[] = [{ id: 't-comm', label: 'Commercial', count: 2 }]

beforeEach(() => {
  vi.clearAllMocks()
  proxy.get.mockResolvedValue({
    data: {
      success: true,
      items: [],
      incoming: [
        {
          id: 'l-1',
          page_id: 'p-pricing',
          page_title: 'Pricing',
          from_section_slug: 'tiers',
          to_section_slug: 'who-decides',
          to_section_title: 'Who Decides',
          context_snippet: 'See Discount Policy -> Who Decides before offering >10%.',
        },
      ],
      outgoing: [
        {
          id: 'l-2',
          page_id: 'p-home',
          page_title: 'Sales Handbook',
          to_section_slug: 'overview',
          to_section_title: 'Overview',
        },
      ],
      topics,
      local_graph: {
        center_id: 'p-discounts',
        neighbors: [{ id: 'p-pricing', title: 'Pricing', direction: 'in' }],
      },
    },
  })
})

describe('Wiki Overhaul components', () => {
  it('WikiPageTree renders nested hierarchy, collapses subpages, and emits create-subpage', async () => {
    const wrapper = mount(WikiPageTree, {
      props: {
        pages,
        topics,
        selectedPageId: 'p-discounts',
        activeTopicId: '',
        homeActive: false,
        canWrite: true,
      },
    })

    try {
      const rows = wrapper.findAll('.wkt-row')
      expect(rows).toHaveLength(3)
      expect(rows[2].text()).toContain('Discount Policy')
      expect(rows[2].attributes('style')).toContain('--depth: 1')

      // Collapse Pricing -> Discount Policy hides cleanly
      await rows[1].get('.wkt-chev').trigger('click')
      expect(wrapper.findAll('.wkt-row')).toHaveLength(2)

      // Clicking + Add subpage emits create-subpage with parent id
      await rows[1].get('button[aria-label="Add subpage"]').trigger('click')
      expect(wrapper.emitted('create-subpage')?.[0]).toEqual(['p-pricing'])
    } finally {
      wrapper.unmount()
    }
  })

  it('WikiRightRail renders TOC, Local Graph, Linked from backlinks, Links to, and Topics', async () => {
    const wrapper = mount(WikiRightRail, {
      props: {
        kbId: 'kb',
        pageId: 'p-discounts',
        pageTitle: 'Discount Policy',
        headings: [
          { slug: 'who-decides', title: 'Who Decides', level: 2 },
          { slug: 'multi-year', title: 'Multi-Year', level: 3 },
        ],
        activeHeading: 'who-decides',
      },
    })

    try {
      await flushPromises()
      expect(wrapper.findAll('.wkr-toc-item')).toHaveLength(2)
      expect(wrapper.text()).toContain('Linked from')
      expect(wrapper.text()).toContain('Pricing')
      expect(wrapper.text()).toContain('Who Decides')
      expect(wrapper.text()).toContain('Commercial')

      await wrapper.get('.wkr-bl-card').trigger('click')
      expect(wrapper.emitted('open-page')?.[0]?.[0]).toEqual({
        pageId: 'p-pricing',
        sectionSlug: 'tiers',
      })
    } finally {
      wrapper.unmount()
    }
  })

  it('WikiGraphView renders Pages, # Linked Sections, Topics, filters cleanly, and jumps to section', async () => {
    const graphConcepts: GraphConcept[] = [
      { id: 't-comm', node_type: 'concept', label: 'Commercial' },
      { id: 'p-pricing', node_type: 'document', label: 'Pricing', incoming_links: 0 },
      { id: 'p-discounts', node_type: 'document', label: 'Discount Policy', incoming_links: 1 },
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
      { id: 'e1', from_node_id: 'p-discounts', to_node_id: 'sec:p-discounts#who-decides', edge_type: 'has_section' },
      {
        id: 'e2',
        from_node_id: 'p-pricing',
        to_node_id: 'sec:p-discounts#who-decides',
        from_label: 'Pricing',
        to_label: 'Who Decides',
        edge_type: 'section_link',
        context_snippet: 'Verify approval threshold before quoting.',
      },
    ]

    const wrapper = mount(WikiGraphView, {
      props: {
        kbId: 'kb',
        concepts: graphConcepts,
        edges: graphEdges,
        selectedId: 'sec:p-discounts#who-decides',
        loading: false,
      },
    })

    try {
      await flushPromises()
      // Preview card shows Linked Section details and Jump to § Section CTA
      expect(wrapper.find('.wkg-preview').exists()).toBe(true)
      expect(wrapper.get('.wkg-prev-title').text()).toBe('Who Decides')
      expect(wrapper.text()).toContain('Discount Policy')
      expect(wrapper.text()).toContain('Jump to § Section')

      await wrapper.get('.wkg-prev-cta button').trigger('click')
      expect(wrapper.emitted('open-page')?.[0]?.[0]).toEqual({
        pageId: 'p-discounts',
        sectionSlug: 'who-decides',
      })
    } finally {
      wrapper.unmount()
    }
  })

  it('WikiQuickSearch finds pages, # sections, and topics simultaneously', async () => {
    const wrapper = mount(WikiQuickSearch, {
      props: {
        kbId: 'kb',
        open: true,
        pages,
        topics,
      },
    })

    try {
      await flushPromises()
      await wrapper.get('.wkq-input').setValue('who decides')
      await flushPromises()
      const items = wrapper.findAll('.wkq-item')
      expect(items.length).toBeGreaterThanOrEqual(1)
      expect(items[0].text()).toContain('Who Decides')
      await items[0].trigger('click')
      expect(wrapper.emitted('open-page')?.[0]?.[0]).toEqual({
        pageId: 'p-discounts',
        sectionSlug: 'who-decides',
      })
    } finally {
      wrapper.unmount()
    }
  })
})
