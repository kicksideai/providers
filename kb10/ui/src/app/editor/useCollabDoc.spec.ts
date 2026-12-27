// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { useCollabDoc, resolveApiUrl } from './useCollabDoc'

const proxy = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  put: vi.fn(),
  on: vi.fn(),
  config: { env: { APP_API_URL: '' } },
}))

vi.mock('@wippy-fe/proxy', () => ({
  api: {
    get: proxy.get,
    post: proxy.post,
    put: proxy.put,
  },
  config: proxy.config,
  on: proxy.on,
}))

const originalFetch = globalThis.fetch

beforeEach(() => {
  vi.clearAllMocks()
  proxy.config.env.APP_API_URL = ''
  proxy.on.mockReturnValue(vi.fn())
  proxy.post.mockImplementation(async (url: string) => {
    if (url.endsWith('/live/join')) {
      return {
        data: {
          success: true,
          store_id: 'kb',
          node_id: 'doc',
          seeded: false,
          content: '# Hello\n\nInitial text.',
          head_seq: 0,
          settled_version: 1,
          editors: [],
        },
      }
    }
    return { data: { success: true, seq: 1 } }
  })
  localStorage.clear()
})

afterEach(() => {
  globalThis.fetch = originalFetch
  localStorage.clear()
})

describe('useCollabDoc pagehide URL resolution', () => {
  it('resolves keepalive pagehide URLs against APP_API_URL with trailing slashes trimmed', async () => {
    proxy.config.env.APP_API_URL = 'https://api.kickside.test///'
    localStorage.setItem('@wippy_token_info', JSON.stringify({ token: 'tok-123' }))
    const fetchMock = vi.fn<typeof fetch>(async () => new Response(null, { status: 200 }))
    globalThis.fetch = fetchMock

    const collab = useCollabDoc({
      kbId: () => 'kb/1',
      nodeId: () => 'doc#2',
      canWrite: () => true,
      debounceMs: 60_000,
      settleIdleMs: 60_000,
      catchupMs: 0,
    })

    try {
      await collab.join('# Hello\n\nInitial text.', 1)
      // Trigger a local Yjs edit so pendingDeltas and dirtySinceSettle are both populated
      collab.replaceContent('# Hello\n\nUpdated text.')

      window.dispatchEvent(new Event('pagehide'))

      const expectedPrefix = 'https://api.kickside.test/api/v1/kb10/kb%2F1/documents/doc%232/live'
      expect(fetchMock).toHaveBeenCalledTimes(3)
      expect(fetchMock.mock.calls.map(([url]) => url)).toEqual([
        `${expectedPrefix}/updates`,
        `${expectedPrefix}/settle`,
        `${expectedPrefix}/leave`,
      ])
      for (const [, init] of fetchMock.mock.calls) {
        expect(init).toMatchObject({
          method: 'POST',
          keepalive: true,
          headers: expect.objectContaining({
            'Content-Type': 'application/json',
            Authorization: 'Bearer tok-123',
          }),
        })
      }
    } finally {
      await collab.dispose(false)
    }
  })

  it('falls back to relative /api/v1/... URLs when APP_API_URL is unset', async () => {
    proxy.config.env.APP_API_URL = ''
    const fetchMock = vi.fn<typeof fetch>(async () => new Response(null, { status: 200 }))
    globalThis.fetch = fetchMock

    const collab = useCollabDoc({
      kbId: () => 'kb-1',
      nodeId: () => 'doc-1',
      canWrite: () => true,
      debounceMs: 60_000,
      settleIdleMs: 60_000,
      catchupMs: 0,
    })

    try {
      await collab.join('# Hello', 1)
      window.dispatchEvent(new Event('pagehide'))

      expect(fetchMock).toHaveBeenCalledTimes(1)
      expect(fetchMock.mock.calls[0][0]).toBe('/api/v1/kb10/kb-1/documents/doc-1/live/leave')
    } finally {
      await collab.dispose(false)
    }
  })

  it('preserves base path segments in APP_API_URL', () => {
    proxy.config.env.APP_API_URL = 'https://host.example/subpath/'
    expect(resolveApiUrl('/api/v1/kb10/k/documents/d/live/leave')).toBe(
      'https://host.example/subpath/api/v1/kb10/k/documents/d/live/leave',
    )
  })
})
