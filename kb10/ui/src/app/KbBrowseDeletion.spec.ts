// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, shallowMount } from '@vue/test-utils'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { ref } from 'vue'
import RailItem from './shared/RailItem.vue'

const proxy = vi.hoisted(() => ({
  get: vi.fn(),
  detail: vi.fn(),
  on: vi.fn(),
  handleError: vi.fn(),
  config: null as { value: { config: { kb_id: string; view?: 'wiki' | 'graph' } } } | null,
}))
vi.mock('@wippy-fe/proxy', () => ({
  api: {
    get: (url: string) => {
      if (url.startsWith('/api/v1/knowledge/')) return proxy.detail(url)
      if (url.endsWith('/folders')) return Promise.resolve({ data: { success: true, folders: [] } })
      if (url.endsWith('/wiki/tree')) return Promise.resolve({ data: { success: true, pages: [], topics: [], top_sections: [], total_links: 0 } })
      return proxy.get(url)
    },
  },
  on: proxy.on,
  host: { handleError: proxy.handleError },
  loadByTagName: vi.fn(async () => {}),
}))
vi.mock('@iconify/vue', () => ({ Icon: { render: () => null } }))
vi.mock('@wippy-fe/webcomponent-vue', () => ({
  useProps: () => proxy.config!,
  useEvents: () => vi.fn(),
}))

const { default: KbDocument } = await import('./KbDocument.vue')
const { default: KbWiki } = await import('./KbWiki.vue')

beforeEach(() => {
  vi.useFakeTimers()
  vi.clearAllMocks()
  proxy.config = ref({ config: { kb_id: 'kb', view: 'wiki' } })
  proxy.get.mockResolvedValue({ data: { success: true, nodes: [], total: 0 } })
  proxy.detail.mockResolvedValue({ data: { success: true, id: 'kb', access_level: 15 } })
  proxy.on.mockReturnValue(vi.fn())
})

afterEach(() => vi.useRealTimers())

it.each([
  { event: 'component.deleting', message: { event: 'component.deleting', component_id: 'kb', deletion_job_id: 'job-1' } },
  { event: 'component.deleted', message: { event: 'component.deleted', component_id: 'kb' } },
  { event: 'wrapped component.deleting', message: { topic: 'component.kb', data: { event: 'component.deleting' } } },
])('cancels pending and subsequent document browse refreshes on $event', async ({ message }) => {
  const wrapper = shallowMount(KbDocument, { global: { stubs: { KbShell: false, RailItem: false } } })
  try {
    await flushPromises()
    expect(proxy.get).toHaveBeenCalledExactlyOnceWith('/api/v1/kb10/kb/browse?scope=documents&limit=50&offset=0&include_indexing=true')
    const send = proxy.on.mock.calls[0][1] as (msg: unknown) => void

    send({ event: 'component.meta.changed', component_id: 'kb', meta: { status: 'syncing' } })
    send(message)
    await vi.advanceTimersByTimeAsync(1000)
    await flushPromises()
    expect(proxy.get).toHaveBeenCalledTimes(1)

    send({ event: 'component.meta.changed', component_id: 'kb', meta: { document_count: 0 } })
    const failItem = wrapper.findAllComponents(RailItem).find((r) => r.props('label') === 'Indexing failures')!
    await failItem.trigger('click')
    await vi.advanceTimersByTimeAsync(1000)
    await flushPromises()
    expect(proxy.get).toHaveBeenCalledTimes(1)
  } finally {
    wrapper.unmount()
  }
})

it('ignores deletion events for other components', async () => {
  const wrapper = shallowMount(KbDocument)
  try {
    await flushPromises()
    expect(proxy.get).toHaveBeenCalledTimes(1)
    const send = proxy.on.mock.calls[0][1] as (msg: unknown) => void

    send({ event: 'component.deleting', component_id: 'other-kb', deletion_job_id: 'job-2' })
    send({ event: 'component.deleted', component_id: 'other-kb' })
    send({ event: 'component.meta.changed', component_id: 'kb', meta: { document_count: 1 } })
    await vi.advanceTimersByTimeAsync(400)
    await flushPromises()
    expect(proxy.get).toHaveBeenCalledTimes(2)
  } finally {
    wrapper.unmount()
  }
})

it('discards an in-flight browse failure after deletion begins', async () => {
  const wrapper = shallowMount(KbDocument, { global: { stubs: { KbNotice: false } } })
  try {
    await flushPromises()
    const send = proxy.on.mock.calls[0][1] as (msg: unknown) => void
    let rejectRead!: (err: unknown) => void
    proxy.get.mockReturnValueOnce(new Promise((_resolve, reject) => { rejectRead = reject }))

    send({ event: 'component.meta.changed', component_id: 'kb', meta: { status: 'syncing' } })
    await vi.advanceTimersByTimeAsync(400)
    expect(proxy.get).toHaveBeenCalledTimes(2)

    send({ event: 'component.deleting', component_id: 'kb', deletion_job_id: 'job-1' })
    rejectRead({ response: { status: 404, data: { error: 'knowledge base not found' } } })
    await flushPromises()

    expect(proxy.handleError).not.toHaveBeenCalled()
    expect(wrapper.text()).not.toContain('knowledge base not found')
  } finally {
    wrapper.unmount()
  }
})

it('cancels pending and subsequent wiki graph refreshes when deletion starts', async () => {
  const wrapper = shallowMount(KbWiki)
  try {
    await flushPromises()
    expect(proxy.get).toHaveBeenCalledExactlyOnceWith('/api/v1/kb10/kb/graph?include_indexing=true&include_sections=true&include_tree=true')
    const send = proxy.on.mock.calls[0][1] as (msg: unknown) => void

    send({ event: 'component.meta.changed', component_id: 'kb', meta: { status: 'syncing' } })
    send({ event: 'component.deleting', component_id: 'kb', deletion_job_id: 'job-1' })
    await vi.advanceTimersByTimeAsync(1000)
    await flushPromises()
    expect(proxy.get).toHaveBeenCalledTimes(1)

    send({ event: 'component.meta.changed', component_id: 'kb', meta: { concept_count: 0 } })
    await vi.advanceTimersByTimeAsync(1000)
    await flushPromises()
    expect(proxy.get).toHaveBeenCalledTimes(1)
  } finally {
    wrapper.unmount()
  }
})

it('resumes loading and refreshes after switching from a deleted knowledge base to another', async () => {
  const wrapper = shallowMount(KbDocument)
  try {
    await flushPromises()
    expect(proxy.get).toHaveBeenCalledTimes(1)
    const firstSend = proxy.on.mock.calls[0][1] as (msg: unknown) => void
    firstSend({ event: 'component.deleting', component_id: 'kb', deletion_job_id: 'job-1' })

    proxy.detail.mockResolvedValue({ data: { success: true, id: 'kb-2', access_level: 15 } })
    proxy.config!.value = { config: { kb_id: 'kb-2' } }
    await flushPromises()
    expect(proxy.get).toHaveBeenCalledTimes(2)
    expect(proxy.get).toHaveBeenLastCalledWith('/api/v1/kb10/kb-2/browse?scope=documents&limit=50&offset=0&include_indexing=true')

    const secondSend = proxy.on.mock.calls[1][1] as (msg: unknown) => void
    secondSend({ event: 'component.meta.changed', component_id: 'kb-2', meta: { document_count: 1 } })
    await vi.advanceTimersByTimeAsync(400)
    await flushPromises()
    expect(proxy.get).toHaveBeenCalledTimes(3)
  } finally {
    wrapper.unmount()
  }
})
