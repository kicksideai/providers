// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, shallowMount } from '@vue/test-utils'
import { beforeEach, expect, it, vi } from 'vitest'
import KbDocument from './KbDocument.vue'
import IconButton from './shared/IconButton.vue'

const proxy = vi.hoisted(() => ({ get: vi.fn(), handleError: vi.fn() }))
vi.mock('@wippy-fe/proxy', () => ({
  api: { get: proxy.get },
  on: () => () => {},
  loadByTagName: vi.fn(async () => {}),
  host: { handleError: proxy.handleError },
}))
vi.mock('@wippy-fe/webcomponent-vue', async () => {
  const { ref } = await import('vue')
  return { useProps: () => ref({ config: { kb_id: 'kb' } }), useEvents: () => vi.fn() }
})

const nodes = [{ id: 'handbook', node_type: 'document', metadata: { title: 'Handbook' } }]

function serve(detail: unknown) {
  proxy.get.mockImplementation(async (url: string) => {
    if (url === '/api/v1/knowledge/kb') return { data: detail }
    return { data: { success: true, nodes, total: nodes.length } }
  })
}

async function actionLabels() {
  const wrapper = shallowMount(KbDocument, { global: { stubs: { KbShell: false, RailHeader: false } } })
  await flushPromises()
  const labels = wrapper.findAllComponents(IconButton).map(button => button.props('label'))
  return { wrapper, labels }
}

beforeEach(() => { vi.clearAllMocks() })

it('offers no Add document and no document Delete to a member with read access', async () => {
  serve({ success: true, id: 'kb', access_level: 1 })
  const { wrapper, labels } = await actionLabels()
  try {
    expect(proxy.get).toHaveBeenCalledWith('/api/v1/knowledge/kb')
    expect(labels).toContain('Search')
    expect(labels).not.toContain('Add document')
    expect(labels).not.toContain('Delete Handbook')
  } finally {
    wrapper.unmount()
  }
})

it.each([2, 3, 15])('offers Add document and document Delete to a caller with access level %i', async (access_level) => {
  serve({ success: true, id: 'kb', access_level })
  const { wrapper, labels } = await actionLabels()
  try {
    expect(labels).toContain('Add document')
    expect(labels).toContain('Delete Handbook')
  } finally {
    wrapper.unmount()
  }
})

it('shows the access read failure and offers no write actions', async () => {
  serve({ success: false, error: 'knowledge base not found' })
  const wrapper = shallowMount(KbDocument, { global: { stubs: { KbShell: false, RailHeader: false, KbNotice: false } } })
  try {
    await flushPromises()
    const labels = wrapper.findAllComponents(IconButton).map(button => button.props('label'))
    expect(labels).not.toContain('Add document')
    expect(labels).not.toContain('Delete Handbook')
    expect(wrapper.text()).toContain('knowledge base not found')
  } finally {
    wrapper.unmount()
  }
})
