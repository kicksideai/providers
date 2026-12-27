// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, shallowMount } from '@vue/test-utils'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { ref } from 'vue'
import KbDocument from './KbDocument.vue'
import NodeMenu from './NodeMenu.vue'
import EmptyState from './EmptyState.vue'
import KbButton from './shared/KbButton.vue'

const proxy = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  patch: vi.fn(),
  delete: vi.fn(),
  navigate: vi.fn(),
  config: null as { value: { config: { kb_id: string; route?: string } } } | null,
}))

vi.mock('@wippy-fe/proxy', () => ({
  api: {
    get: proxy.get,
    post: proxy.post,
    patch: proxy.patch,
    delete: proxy.delete,
  },
  on: () => () => {},
  loadByTagName: vi.fn(async () => {}),
  host: { handleError: vi.fn() },
}))

vi.mock('@iconify/vue', () => ({ Icon: { render: () => null } }))

vi.mock('@wippy-fe/webcomponent-vue', () => ({
  useProps: () => proxy.config!,
  useEvents: () => proxy.navigate,
}))

type NodeProcess = {
  on?: (event: string, listener: (reason: unknown) => void) => void
  off?: (event: string, listener: (reason: unknown) => void) => void
}

let unhandledRejections: unknown[] = []
const onUnhandled = (reason: unknown) => {
  unhandledRejections.push(reason)
}
const onWindowUnhandled = (event: PromiseRejectionEvent) => {
  unhandledRejections.push(event.reason)
}

const defaultFolders = [{ id: 'f-1', name: 'Specs', document_count: 1 }]
const defaultDocs = [{ id: 'doc-1', node_type: 'document', metadata: { title: 'Architecture' } }]

function setupDefaultGets(overrides?: {
  folders?: () => Promise<any>
  browse?: () => Promise<any>
  routeNode?: () => Promise<any>
}) {
  proxy.get.mockImplementation(async (url: string) => {
    if (url === '/api/v1/knowledge/kb') {
      return { data: { success: true, id: 'kb', access_level: 15 } }
    }
    if (url.endsWith('/folders')) {
      return overrides?.folders
        ? overrides.folders()
        : { data: { success: true, folders: defaultFolders } }
    }
    if (url.includes('node_id=')) {
      return overrides?.routeNode
        ? overrides.routeNode()
        : { data: { success: true, node: defaultDocs[0] } }
    }
    return overrides?.browse
      ? overrides.browse()
      : { data: { success: true, nodes: defaultDocs, total: defaultDocs.length } }
  })
}

beforeEach(() => {
  vi.clearAllMocks()
  unhandledRejections = []
  ;(globalThis as { process?: NodeProcess }).process?.on?.('unhandledRejection', onUnhandled)
  window.addEventListener('unhandledrejection', onWindowUnhandled)
  proxy.config = ref({ config: { kb_id: 'kb' } })
  setupDefaultGets()
})

afterEach(async () => {
  await flushPromises()
  ;(globalThis as { process?: NodeProcess }).process?.off?.('unhandledRejection', onUnhandled)
  window.removeEventListener('unhandledrejection', onWindowUnhandled)
  expect(unhandledRejections).toEqual([])
})

describe('KbDocument error surfacing', () => {
  it('surfaces createFolder API rejection in UI without an unhandled rejection', async () => {
    proxy.post.mockRejectedValueOnce({ response: { data: { error: 'Folder name already exists' } } })
    const wrapper = shallowMount(KbDocument, {
      global: { stubs: { KbShell: false, RailHeader: false, IconButton: false, KbNotice: false } },
    })
    try {
      await flushPromises()
      await wrapper.get('button[aria-label="New folder"]').trigger('click')
      await wrapper.get('input[aria-label="New folder name"]').setValue('Specs')
      await wrapper.get('form.kd-new-folder').trigger('submit')
      await flushPromises()

      const alerts = wrapper.findAll('[role="alert"]').map((el) => el.text())
      expect(alerts).toContain('Folder name already exists')
      // Submit button is re-enabled after failure (folderBusy reset)
      const createBtn = wrapper.get('button[aria-label="Create folder"]')
      expect(createBtn.attributes('disabled')).toBeUndefined()
    } finally {
      wrapper.unmount()
    }
  })

  it('surfaces deleteFolder API rejection in UI instead of silently ignoring', async () => {
    proxy.delete.mockRejectedValueOnce({ response: { data: { error: 'Cannot delete non-empty folder' } } })
    const wrapper = shallowMount(KbDocument, {
      global: { stubs: { KbShell: false, IconButton: false, KbNotice: false } },
    })
    try {
      await flushPromises()
      await wrapper.get('button[aria-label="More for Specs"]').trigger('click')
      wrapper.getComponent(NodeMenu).vm.$emit('pick', 'delete-folder')
      await flushPromises()

      const alerts = wrapper.findAll('[role="alert"]').map((el) => el.text())
      expect(alerts).toContain('Cannot delete non-empty folder')
    } finally {
      wrapper.unmount()
    }
  })

  it('surfaces patchDocOrg API rejection in UI instead of silently ignoring', async () => {
    proxy.patch.mockRejectedValueOnce({ response: { data: { error: 'Permission denied moving document' } } })
    const wrapper = shallowMount(KbDocument, {
      global: { stubs: { KbShell: false, IconButton: false, KbNotice: false } },
    })
    try {
      await flushPromises()
      await wrapper.get('button[aria-label="More for Architecture"]').trigger('click')
      wrapper.getComponent(NodeMenu).vm.$emit('pick', 'trash')
      await flushPromises()

      const alerts = wrapper.findAll('[role="alert"]').map((el) => el.text())
      expect(alerts).toContain('Permission denied moving document')
    } finally {
      wrapper.unmount()
    }
  })

  it('surfaces loadFolders API rejection in UI instead of masking it as an empty folder list', async () => {
    setupDefaultGets({
      folders: () => Promise.reject({ response: { data: { error: 'Folder service unavailable' } } }),
    })
    const wrapper = shallowMount(KbDocument, {
      global: { stubs: { KbShell: false, KbNotice: false } },
    })
    try {
      await flushPromises()
      const alerts = wrapper.findAll('[role="alert"]').map((el) => el.text())
      expect(alerts).toContain('Folder service unavailable')
    } finally {
      wrapper.unmount()
    }
  })

  it('surfaces deep-link route fetch rejection and does not mask it as empty state', async () => {
    proxy.config = ref({ config: { kb_id: 'kb', route: 'missing-doc' } })
    setupDefaultGets({
      browse: async () => ({ data: { success: true, nodes: [], total: 0 } }),
      folders: async () => ({ data: { success: true, folders: [] } }),
      routeNode: () => Promise.reject({ response: { data: { error: 'Document link expired' } } }),
    })
    const wrapper = shallowMount(KbDocument, {
      global: { stubs: { KbShell: false, KbNotice: false, EmptyState: false } },
    })
    try {
      await flushPromises()
      const alerts = wrapper.findAll('[role="alert"]').map((el) => el.text())
      expect(alerts).toContain('Document link expired')
      expect(wrapper.findComponent(EmptyState).exists()).toBe(false)
    } finally {
      wrapper.unmount()
    }
  })

  it('surfaces createBlankDocument API rejection without an unhandled rejection', async () => {
    proxy.post.mockRejectedValueOnce({ response: { data: { error: 'Storage quota reached' } } })
    const wrapper = shallowMount(KbDocument, {
      global: { stubs: { KbShell: false, KbButton: false, KbNotice: false } },
    })
    try {
      await flushPromises()
      const newBtn = wrapper.findAllComponents(KbButton).find((b) => b.text().trim() === 'New')!
      await newBtn.trigger('click')
      await flushPromises()

      const alerts = wrapper.findAll('[role="alert"]').map((el) => el.text())
      expect(alerts).toContain('Storage quota reached')
    } finally {
      wrapper.unmount()
    }
  })
})
