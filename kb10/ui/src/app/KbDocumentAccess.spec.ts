// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, shallowMount } from '@vue/test-utils'
import { beforeEach, expect, it, vi } from 'vitest'
import KbDocument from './KbDocument.vue'
import IconButton from './shared/IconButton.vue'
import KbButton from './shared/KbButton.vue'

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
    if (url.endsWith('/folders')) return { data: { success: true, folders: [] } }
    return { data: { success: true, nodes, total: nodes.length } }
  })
}

async function mountLibrary() {
  const wrapper = shallowMount(KbDocument, {
    global: { stubs: { KbShell: false, RailHeader: false, KbButton: false } },
  })
  await flushPromises()
  const iconLabels = wrapper.findAllComponents(IconButton).map((b) => b.props('label'))
  const buttonTexts = wrapper.findAllComponents(KbButton).map((b) => b.text().trim())
  return { wrapper, iconLabels, buttonTexts }
}

beforeEach(() => { vi.clearAllMocks() })

it('offers no write actions (New folder, Upload, New) to a member with read access', async () => {
  serve({ success: true, id: 'kb', access_level: 1 })
  const { wrapper, iconLabels, buttonTexts } = await mountLibrary()
  try {
    expect(proxy.get).toHaveBeenCalledWith('/api/v1/knowledge/kb')
    expect(iconLabels).not.toContain('New folder')
    expect(buttonTexts).not.toContain('Upload')
    expect(buttonTexts).not.toContain('New')
  } finally {
    wrapper.unmount()
  }
})

it.each([2, 3, 15])('offers New folder, Upload, and New to a caller with access level %i', async (access_level) => {
  serve({ success: true, id: 'kb', access_level })
  const { wrapper, iconLabels, buttonTexts } = await mountLibrary()
  try {
    expect(iconLabels).toContain('New folder')
    expect(buttonTexts).toContain('Upload')
    expect(buttonTexts).toContain('New')
  } finally {
    wrapper.unmount()
  }
})

it('shows the access read failure and offers no write actions', async () => {
  serve({ success: false, error: 'knowledge base not found' })
  const wrapper = shallowMount(KbDocument, {
    global: { stubs: { KbShell: false, RailHeader: false, KbNotice: false, KbButton: false } },
  })
  try {
    await flushPromises()
    const iconLabels = wrapper.findAllComponents(IconButton).map((b) => b.props('label'))
    const buttonTexts = wrapper.findAllComponents(KbButton).map((b) => b.text().trim())
    expect(iconLabels).not.toContain('New folder')
    expect(buttonTexts).not.toContain('Upload')
    expect(buttonTexts).not.toContain('New')
    expect(wrapper.text()).toContain('knowledge base not found')
  } finally {
    wrapper.unmount()
  }
})
