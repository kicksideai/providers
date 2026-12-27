// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { defineComponent, ref } from 'vue'
import { flushPromises, mount, shallowMount } from '@vue/test-utils'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import KbDocument from './KbDocument.vue'
import KbWiki from './KbWiki.vue'
import { useIngest } from './useIngest'
import { useKbBrowse } from './useKbBrowse'
import { useKbSearch } from './useKbSearch'
import { useMaintenance } from './useMaintenance'

const RAW_ID = 'a/b?c#d'
const ENCODED_ID = 'a%2Fb%3Fc%23d'
const RAW_NODE = 'doc/1?x#y'
const ENCODED_NODE = 'doc%2F1%3Fx%23y'

const proxy = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  patch: vi.fn(),
  delete: vi.fn(),
  on: vi.fn(),
  handleError: vi.fn(),
  props: null as { value: { config: { kb_id: string; route?: string; view?: 'wiki' | 'graph' } } } | null,
}))

vi.mock('@wippy-fe/proxy', () => ({
  api: {
    get: proxy.get,
    post: proxy.post,
    patch: proxy.patch,
    delete: proxy.delete,
  },
  on: proxy.on,
  host: { handleError: proxy.handleError },
  config: { env: { APP_API_URL: '' } },
  loadByTagName: vi.fn(async () => {}),
}))

vi.mock('@iconify/vue', () => ({ Icon: { render: () => null } }))

vi.mock('@wippy-fe/webcomponent-vue', () => ({
  useProps: () => proxy.props!,
  useEvents: () => vi.fn(),
}))

function allRequestUrls(): string[] {
  return [
    ...proxy.get.mock.calls.map(([u]) => String(u)),
    ...proxy.post.mock.calls.map(([u]) => String(u)),
    ...proxy.patch.mock.calls.map(([u]) => String(u)),
    ...proxy.delete.mock.calls.map(([u]) => String(u)),
  ]
}

beforeEach(() => {
  vi.clearAllMocks()
  proxy.on.mockReturnValue(vi.fn())
  proxy.props = ref({ config: { kb_id: RAW_ID, route: RAW_NODE, view: 'wiki' } })
  proxy.get.mockResolvedValue({ data: { success: true, nodes: [], folders: [], total: 0 } })
  proxy.post.mockResolvedValue({ data: { success: true, results: [] } })
  proxy.patch.mockResolvedValue({ data: { success: true } })
  proxy.delete.mockResolvedValue({ data: { success: true } })
})

afterEach(() => {
  for (const url of allRequestUrls()) {
    expect(url).not.toContain(RAW_ID)
    expect(url).not.toContain(RAW_NODE)
  }
})

describe('kb10 path parameter percent-encoding', () => {
  it('encodes kbId and route nodeId in KbDocument deep-link fetch', async () => {
    proxy.get.mockImplementation(async (url: string) => {
      if (url.startsWith('/api/v1/knowledge/')) return { data: { success: true, id: RAW_ID, access_level: 15 } }
      if (url.endsWith('/folders')) return { data: { success: true, folders: [] } }
      if (url.includes('node_id=')) return { data: { success: true, node: { id: RAW_NODE, node_type: 'document', metadata: { title: 'Deep' } } } }
      return { data: { success: true, nodes: [], total: 0 } }
    })

    const wrapper = shallowMount(KbDocument)
    try {
      await flushPromises()
      expect(proxy.get).toHaveBeenCalledWith(
        `/api/v1/kb10/${ENCODED_ID}/browse?node_id=${ENCODED_NODE}`,
      )
    } finally {
      wrapper.unmount()
    }
  })

  it('encodes kbId in KbWiki graph, fallback wiki/tree, and retryEnrichment requests', async () => {
    proxy.get.mockImplementation(async (url: string) => {
      if (url.includes('/graph')) {
        return {
          data: {
            success: true,
            nodes: [],
            edges: [],
            enrichment: { error: 'agent failed' },
          },
        }
      }
      if (url.includes('/wiki/tree')) {
        return { data: { success: true, pages: [], topics: [], top_sections: [], total_links: 0 } }
      }
      return { data: { success: true } }
    })

    const wrapper = shallowMount(KbWiki, { global: { stubs: { KbNotice: false } } })
    try {
      await flushPromises()
      expect(proxy.get).toHaveBeenCalledWith(
        `/api/v1/kb10/${ENCODED_ID}/graph?include_indexing=true&include_sections=true&include_tree=true`,
      )
      expect(proxy.get).toHaveBeenCalledWith(`/api/v1/kb10/${ENCODED_ID}/wiki/tree`)

      await wrapper.get('button.kx-notice-action').trigger('click')
      await flushPromises()
      expect(proxy.post).toHaveBeenCalledWith(`/api/v1/kb10/${ENCODED_ID}/enrichment`)
    } finally {
      wrapper.unmount()
    }
  })

  it('encodes kbId in useIngest ingestExistingUploads, ingestText, and createDocument', async () => {
    let ingest!: ReturnType<typeof useIngest>
    const Host = defineComponent({
      setup() {
        ingest = useIngest(() => RAW_ID, () => {})
        return () => null
      },
    })
    const wrapper = mount(Host)
    try {
      await ingest.ingestExistingUploads([{ uuid: 'u-1', name: 'doc.pdf' }])
      await ingest.ingestText('hello world', 'Note', 'text/markdown')
      await ingest.createDocument('New Doc', '# Body')

      expect(proxy.post).toHaveBeenCalledWith(
        `/api/v1/knowledge/${ENCODED_ID}/ingest-upload`,
        expect.objectContaining({ upload_ids: ['u-1'] }),
        undefined,
      )
      expect(proxy.post).toHaveBeenCalledWith(
        `/api/v1/knowledge/${ENCODED_ID}/ingest`,
        expect.objectContaining({ content: 'hello world' }),
      )
      expect(proxy.post).toHaveBeenCalledWith(
        `/api/v1/kb10/${ENCODED_ID}/documents`,
        expect.objectContaining({ title: 'New Doc' }),
      )
    } finally {
      wrapper.unmount()
    }
  })

  it('encodes kbId in useKbBrowse load and remove', async () => {
    let browse!: ReturnType<typeof useKbBrowse>
    const Host = defineComponent({
      setup() {
        browse = useKbBrowse(() => RAW_ID)
        return () => null
      },
    })
    const wrapper = mount(Host)
    try {
      await flushPromises()
      await browse.remove({ id: 'n-1', node_type: 'document', metadata: {} })

      expect(proxy.get).toHaveBeenCalledWith(
        `/api/v1/kb10/${ENCODED_ID}/browse?node_type=document&limit=50&offset=0`,
      )
      expect(proxy.delete).toHaveBeenCalledWith(
        `/api/v1/knowledge/${ENCODED_ID}/content`,
        expect.any(Object),
      )
    } finally {
      wrapper.unmount()
    }
  })

  it('encodes kbId in useKbSearch run and ask', async () => {
    let search!: ReturnType<typeof useKbSearch>
    const Host = defineComponent({
      setup() {
        search = useKbSearch(() => RAW_ID)
        return () => null
      },
    })
    const wrapper = mount(Host)
    try {
      search.query.value = 'pricing rules'
      await search.run(10)
      await search.ask(5)

      expect(proxy.get).toHaveBeenCalledWith(
        `/api/v1/kb10/${ENCODED_ID}/search?q=pricing%20rules&limit=10`,
      )
      expect(proxy.post).toHaveBeenCalledWith(
        `/api/v1/knowledge/${ENCODED_ID}/ask`,
        { query: 'pricing rules', limit: 5 },
      )
    } finally {
      wrapper.unmount()
    }
  })

  it('encodes kbId in useMaintenance poll and start', async () => {
    proxy.get.mockResolvedValue({ data: { success: true, resummarize: null, reembed: null } })
    let maint!: ReturnType<typeof useMaintenance>
    const Host = defineComponent({
      setup() {
        maint = useMaintenance(() => RAW_ID)
        return () => null
      },
    })
    const wrapper = mount(Host)
    try {
      await flushPromises()
      await maint.start('resummarize')
      await flushPromises()

      expect(proxy.get).toHaveBeenCalledWith(`/api/v1/kb10/${ENCODED_ID}/maintenance`)
      expect(proxy.post).toHaveBeenCalledWith(`/api/v1/kb10/${ENCODED_ID}/resummarize`)
    } finally {
      wrapper.unmount()
    }
  })
})
