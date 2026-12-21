// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest'
import { flushPromises, mount } from '@vue/test-utils'
import { defineComponent } from 'vue'
import { useIngest } from './useIngest'

const handlers: Array<(m: any) => void> = []
let apiRoutes: Record<string, any> = {}

function matchRoute(url: string) {
  for (const key of Object.keys(apiRoutes)) {
    if (url.includes(key)) return apiRoutes[key]
  }
  return { success: true }
}

const proxy = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  on: vi.fn(),
}))

vi.mock('@wippy-fe/proxy', () => ({
  api: { get: proxy.get, post: proxy.post },
  on: proxy.on,
  host: { toast: vi.fn(), handleError: vi.fn() },
}))

function host(onDone = () => {}) {
  let ig: ReturnType<typeof useIngest>
  const Comp = defineComponent({
    setup(_, { expose }) {
      ig = useIngest(() => 'kb1', onDone)
      expose(ig as any)
      return () => null
    },
  })
  const w = mount(Comp)
  return { w, ig: ig! }
}

const emit = (msg: any) => {
  for (const cb of [...handlers]) cb(msg)
}
const uploadToken = (uuid: string) => ({ success: true, upload_token: 't', upload_id: uuid })
const uploadMessage = (uuid: string, status: string, error?: string) => ({
  topic: `upload:${uuid}`,
  data: {
    uuid, status, mime_type: 'text/plain', size: 1,
    created_at: '2026-01-01T00:00:00Z', updated_at: '2026-01-01T00:01:00Z',
    meta: { filename: 'file.txt' }, ...(error ? { error } : {}),
  },
})

describe('useIngest', () => {
  beforeEach(() => {
    handlers.length = 0
    apiRoutes = {}
    vi.clearAllMocks()
    proxy.get.mockImplementation((url: string) => Promise.resolve({ data: matchRoute(url) }))
    proxy.post.mockImplementation((url: string) => Promise.resolve({ data: matchRoute(url) }))
    proxy.on.mockImplementation((_topic: string, cb: (m: any) => void) => {
      handlers.push(cb)
      return () => {
        const i = handlers.indexOf(cb)
        if (i >= 0) handlers.splice(i, 1)
      }
    })
  })
  afterEach(() => { vi.useRealTimers() })

  it('ingestText posts and shows a success message', async () => {
    apiRoutes = { '/ingest': { success: true, external_id: 'text-1' } }
    const { w, ig } = host()
    await ig.ingestText('hello world', 'Note', 'text/markdown')
    await flushPromises()
    expect(ig.busy.value).toBe(false)
    expect(ig.okMsg.value).toContain('Added')
    w.unmount()
  })

  it('ingestText surfaces a server error', async () => {
    apiRoutes = { '/ingest': { success: false, error: 'bad content' } }
    const { w, ig } = host()
    await ig.ingestText('x', '', 'text/plain')
    await flushPromises()
    expect(ig.errMsg.value).toBe('bad content')
    expect(ig.busy.value).toBe(false)
    w.unmount()
  })

  it('ignores empty content and missing kb', async () => {
    const { w, ig } = host()
    await ig.ingestText('   ', '', 'text/plain')
    expect(ig.busy.value).toBe(false)
    expect(ig.errMsg.value).toBe('')
    w.unmount()
  })

  it('uploadFile queues then completes via a realtime message', async () => {
    apiRoutes = {
      '/upload-token': uploadToken('u9'),
      '/api/v1/uploads': { success: true, uuid: 'u9', component_id: 'uploads-u1' },
    }
    let done = 0
    const { w, ig } = host(() => { done++ })
    await ig.uploadFile(new File(['x'], 'f.txt', { type: 'text/plain' }))
    await flushPromises()
    expect(ig.busy.value).toBe(true)
    emit(uploadMessage('u9', 'completed'))
    await flushPromises()
    expect(ig.busy.value).toBe(false)
    expect(done).toBe(1)
    w.unmount()
  })

  it('settles an upload that completed before realtime arrives', async () => {
    apiRoutes = {
      '/upload-token': uploadToken('u-fast'),
      '/api/v1/uploads/u-fast': { success: true, upload: { uuid: 'u-fast', status: 'completed' } },
      '/api/v1/uploads': { success: true, uuid: 'u-fast', component_id: 'uploads-u1' },
    }
    const { w, ig } = host()
    await ig.uploadFile(new File(['x'], 'fast.txt', { type: 'text/plain' }))
    await flushPromises()
    await flushPromises()
    expect(ig.busy.value).toBe(false)
    expect(ig.okMsg.value).toContain('Added')
    w.unmount()
  })

  it('tracks upload completion when the response has no component id', async () => {
    apiRoutes = {
      '/upload-token': uploadToken('u-no-topic'),
      '/api/v1/uploads': { success: true, uuid: 'u-no-topic' },
    }
    const { w, ig } = host()
    await ig.uploadFile(new File(['x'], 'file.txt', { type: 'text/plain' }))
    await flushPromises()
    expect(proxy.on).toHaveBeenCalledWith('@message', expect.any(Function))
    expect(ig.busy.value).toBe(true)
    emit(uploadMessage('u-no-topic', 'completed'))
    await flushPromises()
    expect(ig.busy.value).toBe(false)
    w.unmount()
  })

  it.each(['completed', 'error'])('settles delayed %s after the final status read', async (status) => {
    vi.useFakeTimers()
    apiRoutes = {
      '/upload-token': uploadToken('u-delayed'),
      '/api/v1/uploads/u-delayed': { success: true, upload: { uuid: 'u-delayed', status: 'processing' } },
      '/api/v1/uploads': { success: true, uuid: 'u-delayed', component_id: 'uploads-u1' },
    }
    const done = vi.fn()
    const { w, ig } = host(done)
    try {
      ig.uploadFile(new File(['x'], 'delayed.txt', { type: 'text/plain' }))
      await flushPromises()
      await vi.advanceTimersByTimeAsync(30000)
      const reads = vi.mocked(proxy.get).mock.calls.length
      expect(ig.items.value[0].status).toBe('processing')
      expect(ig.busy.value).toBe(true)
      emit(uploadMessage('u-delayed', status, status === 'error' ? 'Conversion failed' : undefined))
      await flushPromises()
      expect(ig.items.value[0].status).toBe(status === 'completed' ? 'done' : 'error')
      expect(ig.busy.value).toBe(false)
      expect(proxy.get).toHaveBeenCalledTimes(reads)
      expect(done).toHaveBeenCalledTimes(status === 'completed' ? 1 : 0)
      if (status === 'error') expect(ig.items.value[0].error).toBe('Conversion failed')
      emit(uploadMessage('u-delayed', status))
      emit(uploadMessage('u-delayed', 'processing'))
      expect(ig.busy.value).toBe(false)
      expect(done).toHaveBeenCalledTimes(status === 'completed' ? 1 : 0)
    } finally { w.unmount() }
  })

  it('settles only the matching upload in a batch and unbinds on unmount', async () => {
    proxy.post.mockResolvedValueOnce({ data: uploadToken('first') })
      .mockResolvedValueOnce({ data: uploadToken('second') })
      .mockResolvedValueOnce({ data: { success: true, uuid: 'first', component_id: 'uploads-u1' } })
      .mockResolvedValueOnce({ data: { success: true, uuid: 'second', component_id: 'uploads-u1' } })
    const done = vi.fn()
    const { w, ig } = host(done)
    try {
      ig.uploadFiles([new File(['a'], 'a.txt'), new File(['b'], 'b.txt')])
      await flushPromises()
      expect(ig.items.value.map(i => i.uuid)).toEqual(['first', 'second'])
      emit({ ...uploadMessage('first', 'completed'), topic: 'upload:other' })
      emit({ ...uploadMessage('other', 'completed'), topic: 'upload:first' })
      emit(uploadMessage('other', 'completed'))
      expect(ig.items.value.map(i => i.status)).toEqual(['processing', 'processing'])
      emit(uploadMessage('first', 'completed'))
      expect(ig.items.value.map(i => i.status)).toEqual(['done', 'processing'])
      expect(ig.busy.value).toBe(true)
      emit(uploadMessage('second', 'error', 'Conversion failed'))
      expect(ig.items.value.map(i => i.status)).toEqual(['done', 'error'])
      expect(ig.busy.value).toBe(false)
      expect(done).toHaveBeenCalledTimes(1)
    } finally { w.unmount() }
    expect(handlers).toHaveLength(0)
  })

  it('rejects unsupported files before requesting an upload token', async () => {
    const { w, ig } = host()
    await ig.uploadFile(new File(['x'], 'photo.png', { type: 'image/png' }))
    await flushPromises()
    expect(ig.busy.value).toBe(false)
    expect(ig.errMsg.value).toContain('not supported')
    expect(proxy.post).not.toHaveBeenCalledWith('/api/v1/knowledge/kb1/upload-token')
    w.unmount()
  })

  it('reports a KB embedding failure while the upload waits for its own completion', async () => {
    apiRoutes = {
      '/upload-token': uploadToken('u1'),
      '/api/v1/uploads': { success: true, uuid: 'u1', component_id: 'uploads-u1' },
    }
    const { w, ig } = host()
    await ig.uploadFile(new File(['x'], 'f.txt'))
    await flushPromises()
    emit({
      topic: 'component.kb1',
      data: {
        event: 'component.meta.changed',
        component_id: 'kb1',
        meta: { status: 'error', last_error: 'embed boom' },
      },
    })
    await flushPromises()
    expect(ig.errMsg.value).toBe('embed boom')
    expect(ig.busy.value).toBe(true)
    emit(uploadMessage('u1', 'completed'))
    await flushPromises()
    expect(ig.busy.value).toBe(false)
    w.unmount()
  })
})
