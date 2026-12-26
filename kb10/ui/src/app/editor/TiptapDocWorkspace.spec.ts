// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import TiptapDocWorkspace from './TiptapDocWorkspace.vue'
import { seedXmlFragment, LARGE_DOC_READONLY_BYTES } from './convert'
import { bytesToBase64 } from './useCollabDoc'
import { invalidateDocument } from '../wiki/wikiCache'

const proxy = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  put: vi.fn(),
  patch: vi.fn(),
  on: vi.fn(),
}))

vi.mock('@wippy-fe/proxy', () => ({
  api: {
    get: proxy.get,
    post: proxy.post,
    put: proxy.put,
    patch: proxy.patch,
  },
  on: proxy.on,
  loadByTagName: vi.fn(async () => {}),
}))
vi.mock('@iconify/vue', () => ({ Icon: { render: () => null } }))

const DOC_ID = '01950000-0000-7000-8000-000000000001'
const BASE_MD = '# Service agreement\n\nInvoices are due within 14 days.\n\nThe agreement runs for twelve months.'

beforeEach(() => {
  vi.clearAllMocks()
  invalidateDocument('kb', DOC_ID)
  proxy.on.mockReturnValue(vi.fn())
  const seeded = bytesToBase64(seedXmlFragment(BASE_MD, 1))
  proxy.get.mockImplementation(async (url: string) => {
    if (url.endsWith(`/documents/${DOC_ID}`)) {
      return {
        data: {
          success: true,
          document: {
            id: DOC_ID,
            title: 'Service agreement',
            content: BASE_MD,
            content_type: 'text/markdown',
            version: 2,
            metadata: { title: 'Service agreement' },
          },
        },
      }
    }
    if (url.endsWith('/suggestions')) {
      return {
        data: {
          success: true,
          suggestions: [
            {
              id: '01950000-0000-7000-8000-000000000099',
              node_id: DOC_ID,
              author_name: 'Contract agent',
              author_kind: 'agent',
              summary: 'Set the term to twenty-four months.',
              base_version: 2,
              proposed_content: BASE_MD.replace('twelve', 'twenty-four'),
              status: 'pending',
              created_at: new Date().toISOString(),
            },
          ],
        },
      }
    }
    if (url.endsWith('/comments')) {
      return {
        data: {
          success: true,
          comments: [
            {
              id: '01950000-0000-7000-8000-000000000088',
              node_id: DOC_ID,
              author_name: 'Ben Ortiz',
              author_kind: 'human',
              body: 'Is the interest rate agreed with finance?',
              resolved: false,
              created_at: new Date().toISOString(),
            },
          ],
        },
      }
    }
    if (url.includes('/versions?version=')) {
      return {
        data: {
          success: true,
          version: {
            id: 'v1',
            version: 1,
            title: 'Service agreement',
            content: '# Service agreement\n\nInvoices are due within 7 days.',
            content_type: 'text/markdown',
            author_kind: 'human',
            created_at: new Date().toISOString(),
          },
        },
      }
    }
    if (url.includes('/versions')) {
      return {
        data: {
          success: true,
          versions: [
            { id: 'v2', version: 2, title: 'Service agreement', author_kind: 'agent', created_at: new Date().toISOString() },
            { id: 'v1', version: 1, title: 'Service agreement', author_kind: 'human', created_at: new Date().toISOString() },
          ],
        },
      }
    }
    return { data: { success: true, updates: [], head_seq: 0 } }
  })
  proxy.post.mockImplementation(async (url: string, body: any) => {
    if (url.endsWith('/live/join')) {
      return {
        data: {
          success: true,
          store_id: 'kb',
          node_id: DOC_ID,
          seeded: true,
          snapshot_b64: seeded,
          updates: [],
          head_seq: 1,
          settled_version: 2,
          editors: [
            { actor_id: 'ann', name: 'Ann Weber', color: '#2563eb', kind: 'human' },
            { actor_id: 'bot', name: 'Contract agent', color: '#9333ea', kind: 'agent' },
          ],
        },
      }
    }
    if (url.endsWith('/live/settle')) {
      return { data: { success: true, version: 3, title: body?.title || 'Service agreement', content: body?.content || BASE_MD, head_seq: 2 } }
    }
    if (url.endsWith('/resolve')) {
      return { data: { success: true, suggestion: { id: '01950000-0000-7000-8000-000000000099', status: body?.decision === 'accept' ? 'accepted' : 'declined' } } }
    }
    if (url.endsWith('/comments')) {
      return { data: { success: true, comment: { id: 'c2', node_id: DOC_ID, author_name: 'You', author_kind: 'human', body: body.body, resolved: false, created_at: new Date().toISOString() } } }
    }
    return { data: { success: true, seq: 2 } }
  })
})

describe('TiptapDocWorkspace', () => {
  it('renders Tiptap visual editor directly with live collaborator faces, suggestions, and comments', async () => {
    const wrapper = mount(TiptapDocWorkspace, {
      props: {
        kbId: 'kb',
        node: { id: DOC_ID, node_type: 'document', metadata: { title: 'Service agreement' } },
        canWrite: true,
      },
    })
    try {
      await flushPromises()
      expect(wrapper.find('.ProseMirror').exists()).toBe(true)
      expect(wrapper.find('.doc-tools').exists()).toBe(true)
      expect(wrapper.findAll('.doc-face')).toHaveLength(2)
      expect(wrapper.findAll('[data-testid="suggestion-card"]')).toHaveLength(1)
      expect(wrapper.findAll('[data-testid="comment-card"]')).toHaveLength(1)
      expect(wrapper.text()).toContain('Contract agent')
      expect(wrapper.text()).toContain('Ben Ortiz')

      // Accept the agent suggestion -> updates live doc, settles, and removes pending card
      const acceptBtn = wrapper.findAll('[data-testid="suggestion-card"] button').find((b) => b.text().includes('Accept'))!
      await acceptBtn.trigger('click')
      await flushPromises()
      expect(wrapper.findAll('[data-testid="suggestion-card"]')).toHaveLength(0)
      expect(proxy.post).toHaveBeenCalledWith(
        expect.stringContaining('/suggestions/01950000-0000-7000-8000-000000000099/resolve'),
        expect.objectContaining({ decision: 'accept' }),
      )

      // Open Version history right after accepting a suggestion -> DocHistoryView mounts cleanly
      const histBtn = wrapper.get('button[aria-label="Version history"]')
      await histBtn.trigger('click')
      await flushPromises()
      expect(wrapper.find('.doc-versions').exists()).toBe(true)
    } finally {
      wrapper.unmount()
    }
  })

  it('opens read-only guard for documents larger than 300 KB without mounting Tiptap', async () => {
    const huge = '# Huge\n\n' + 'x'.repeat(LARGE_DOC_READONLY_BYTES + 1024)
    proxy.get.mockImplementation(async (url: string) => {
      if (url.endsWith(`/documents/${DOC_ID}`)) {
        return { data: { success: true, document: { id: DOC_ID, title: 'Huge', content: huge, version: 1, metadata: {} } } }
      }
      return { data: { success: true, suggestions: [], comments: [] } }
    })
    const wrapper = mount(TiptapDocWorkspace, {
      props: {
        kbId: 'kb',
        node: { id: DOC_ID, node_type: 'document', metadata: { title: 'Huge' } },
        canWrite: true,
      },
    })
    try {
      await flushPromises()
      expect(wrapper.find('.ProseMirror').exists()).toBe(false)
      expect(wrapper.find('.doc-tools').exists()).toBe(false)
      expect(wrapper.text()).toContain('>300 KB')
    } finally {
      wrapper.unmount()
    }
  })

  it('leaves the live room when deactivated and skips /live/leave on unmount after KB deletion', async () => {
    const wrapper = mount(TiptapDocWorkspace, {
      props: {
        kbId: 'kb',
        node: { id: DOC_ID, node_type: 'document', metadata: { title: 'Service agreement' } },
        canWrite: true,
        active: true,
        kbDeleted: false,
      },
    })
    await flushPromises()
    proxy.post.mockClear()

    // Switching to Graph hides WikiView via v-show (active -> false) and must leave the live room immediately.
    await wrapper.setProps({ active: false })
    await flushPromises()
    const leaveCalls = proxy.post.mock.calls.filter(([url]: any[]) => String(url).endsWith('/live/leave'))
    expect(leaveCalls).toHaveLength(1)

    // Unmounting afterwards (e.g. after KB deletion) must not issue a second /live/leave request.
    proxy.post.mockClear()
    wrapper.unmount()
    await flushPromises()
    expect(proxy.post.mock.calls.filter(([url]: any[]) => String(url).endsWith('/live/leave'))).toHaveLength(0)

    // Deleting the KB while active must also suppress /live/leave on unmount.
    const activeWrapper = mount(TiptapDocWorkspace, {
      props: {
        kbId: 'kb',
        node: { id: DOC_ID, node_type: 'document', metadata: { title: 'Service agreement' } },
        canWrite: true,
        active: true,
        kbDeleted: false,
      },
    })
    await flushPromises()
    proxy.post.mockClear()
    await activeWrapper.setProps({ kbDeleted: true })
    activeWrapper.unmount()
    await flushPromises()
    expect(proxy.post.mock.calls.filter(([url]: any[]) => String(url).endsWith('/live/leave'))).toHaveLength(0)
  })
})
