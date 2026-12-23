// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, shallowMount } from '@vue/test-utils'
import { beforeEach, expect, it, vi } from 'vitest'
import KbDocument from './KbDocument.vue'
import NodeMenu from './NodeMenu.vue'
import KbConfirm from './shared/KbConfirm.vue'
import IconButton from './shared/IconButton.vue'

const proxy = vi.hoisted(() => ({ get: vi.fn(), detail: vi.fn(), remove: vi.fn(), navigate: vi.fn() }))
vi.mock('@wippy-fe/proxy', () => ({
  api: {
    get: (url: string) => {
      if (url === '/api/v1/knowledge/kb') return proxy.detail(url)
      if (url.endsWith('/folders')) return Promise.resolve({ data: { success: true, folders: [] } })
      return proxy.get(url)
    },
    delete: proxy.remove,
  },
  on: () => () => {},
  loadByTagName: vi.fn(async () => {}),
  host: { handleError: vi.fn() },
}))
vi.mock('@wippy-fe/webcomponent-vue', async () => {
  const { ref } = await import('vue')
  return {
    useProps: () => ref({ config: { kb_id: 'kb' } }),
    useEvents: () => proxy.navigate,
  }
})

beforeEach(() => {
  vi.clearAllMocks()
  const nodes = ['first', 'second'].map((id) => ({ id, node_type: 'document', metadata: { title: id } }))
  proxy.get.mockResolvedValue({ data: { success: true, nodes, total: nodes.length } })
  proxy.detail.mockResolvedValue({ data: { success: true, id: 'kb', access_level: 15 } })
})

it('shows the stored path on the matching document row', async () => {
  const nodes = [
    { id: 'nested', node_type: 'document', metadata: { title: 'Spec', relative_path: 'Design/Spec.txt' } },
    { id: 'direct', node_type: 'document', metadata: { title: 'Spec' } },
  ]
  proxy.get.mockResolvedValue({ data: { success: true, nodes, total: nodes.length } })
  const wrapper = shallowMount(KbDocument, { global: { stubs: { KbShell: false } } })
  try {
    await flushPromises()
    const rows = wrapper.findAll('.doc-row.doc-row-clickable')
    expect(rows).toHaveLength(2)
    expect(rows[0].get('[title="Design/Spec.txt"]').text()).toBe('Design/Spec.txt')
    expect(rows[1].text()).not.toContain('Design/Spec.txt')
  } finally {
    wrapper.unmount()
  }
})

it.each([
  { target: 'second', accepted: true, routes: ['second', ''] },
  { target: 'first', accepted: true, routes: ['second'] },
  { target: 'second', accepted: false, routes: ['second'] },
])('updates the current document route after deleting $target with accepted=$accepted', async ({ target, accepted, routes }) => {
  proxy.remove.mockResolvedValue({ data: { success: accepted } })
  const EditorStub = { name: 'TiptapDocWorkspace', template: '<div data-stub="editor" />', emits: ['delete-permanent'] }
  const wrapper = shallowMount(KbDocument, {
    global: { stubs: { KbShell: false, IconButton: false, TiptapDocWorkspace: EditorStub } },
  })
  try {
    await flushPromises()
    // Open second document first so it is the routed document
    await wrapper.findAll('.doc-row.doc-row-clickable')[1].trigger('click')
    expect(proxy.navigate).toHaveBeenCalledWith('navigate', 'second')
    if (target === 'second') {
      wrapper.getComponent(EditorStub).vm.$emit('delete-permanent', { id: 'second', node_type: 'document', metadata: { title: 'second' } })
      await flushPromises()
    } else {
      const w2 = shallowMount(KbDocument, { global: { stubs: { KbShell: false, IconButton: false } } })
      await flushPromises()
      const btn = w2.findAll('button').find((b) => b.attributes('aria-label') === 'More for first')!
      await btn.trigger('click')
      await flushPromises()
      w2.getComponent(NodeMenu).vm.$emit('pick', 'delete')
      await flushPromises()
      w2.getComponent(KbConfirm).vm.$emit('confirm')
      await flushPromises()
      w2.unmount()
      expect(proxy.remove).toHaveBeenCalledOnce()
      expect(proxy.navigate.mock.calls).toEqual(routes.map((route) => ['navigate', route]))
      return
    }
    wrapper.getComponent(KbConfirm).vm.$emit('confirm')
    await flushPromises()
    expect(proxy.remove).toHaveBeenCalledOnce()
    expect(proxy.navigate.mock.calls).toEqual(routes.map((route) => ['navigate', route]))
  } finally {
    wrapper.unmount()
  }
})

it('identifies a rejected source and shows its indexing error when opened', async () => {
  const metadata = {
    title: 'Indexing failed',
    source_title: 'Policy archive.txt',
    status: 'failed',
    error: 'document content too large: source exceeds the configured limit',
  }
  const nodes = [{ id: 'failed-source', node_type: 'document', metadata }]
  proxy.get.mockResolvedValue({ data: { success: true, nodes, total: 1 } })
  const wrapper = shallowMount(KbDocument, { global: { stubs: { KbShell: false } } })
  try {
    await flushPromises()
    await wrapper.get('.doc-row.doc-row-clickable').trigger('click')
    await flushPromises()
    expect(wrapper.get('h2').text()).toBe('Policy archive.txt')
    expect(wrapper.get('[role="status"]').text()).toBe('Indexing failed: ' + metadata.error)
  } finally {
    wrapper.unmount()
  }
})
