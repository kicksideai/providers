// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, expect, it, vi, describe } from 'vitest'
import DocEditor from './DocEditor.vue'
import DocReader from './DocReader.vue'
import DocVersions from './DocVersions.vue'
import { sanitizeMarkdown, isSafeLinkUrl, isSafeImageUrl, diffLines } from './markdownSanitize'

const proxy = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  put: vi.fn(),
  handleError: vi.fn(),
}))

vi.mock('@wippy-fe/proxy', () => ({
  api: { get: proxy.get, post: proxy.post, put: proxy.put },
  on: () => () => {},
  loadByTagName: vi.fn(async () => {}),
  host: { handleError: proxy.handleError },
}))

beforeEach(() => {
  vi.clearAllMocks()
  proxy.post.mockResolvedValue({ data: { success: true, settled_version: 1 } })
})

describe('markdownSanitize', () => {
  it('blocks javascript:, data:text/html, and SVG XSS vectors while preserving safe links', () => {
    expect(isSafeLinkUrl('https://kickside.ai/docs')).toBe(true)
    expect(isSafeLinkUrl('mailto:team@kickside.ai')).toBe(true)
    expect(isSafeLinkUrl('#section-2')).toBe(true)
    expect(isSafeLinkUrl('javascript:alert(1)')).toBe(false)
    expect(isSafeLinkUrl('  JaVaScRiPt:\talert(1)')).toBe(false)
    expect(isSafeLinkUrl('data:text/html,<script>alert(1)</script>')).toBe(false)
    expect(isSafeImageUrl('data:image/svg+xml,<svg onload=alert(1)>')).toBe(false)
    expect(isSafeImageUrl('data:image/png;base64,iVBORw0KGgo=')).toBe(true)

    const dirty = [
      '# Title',
      '<script>alert("xss")</script>',
      '[click](javascript:alert(1))',
      '![bad](data:image/svg+xml,<svg/>)',
      '[safe](https://kickside.ai)',
      '<a href="https://kickside.ai" onclick="alert(1)">ok</a>',
    ].join('\n')
    const clean = sanitizeMarkdown(dirty)
    expect(clean).not.toContain('<script')
    expect(clean).not.toContain('javascript:')
    expect(clean).not.toContain('data:image/svg+xml')
    expect(clean).not.toContain('onclick=')
    expect(clean).toContain('[safe](https://kickside.ai)')
  })

  it('computes clean line diffs between versions', () => {
    const diff = diffLines('alpha\nbeta\ngamma', 'alpha\nbeta-edited\ngamma')
    expect(diff).toEqual([
      { kind: 'same', text: 'alpha' },
      { kind: 'del', text: 'beta' },
      { kind: 'add', text: 'beta-edited' },
      { kind: 'same', text: 'gamma' },
    ])
  })
})

describe('DocEditor', () => {
  it('saves sanitized Markdown with expected_version CAS and emits saved event', async () => {
    proxy.put.mockResolvedValueOnce({
      data: {
        success: true,
        document: { id: 'doc-1', title: 'Updated Guide', content: '# Updated\n\nSafe text', version: 2 },
      },
    })
    const wrapper = mount(DocEditor, {
      props: {
        kbId: 'kb-1',
        nodeId: 'doc-1',
        initialTitle: 'Guide',
        initialContent: '# Old',
        initialVersion: 1,
      },
    })
    await flushPromises()
    await wrapper.find('input.de-title').setValue('Updated Guide')
    await wrapper.find('textarea.de-input').setValue('# Updated\n\n<script>alert(1)</script>Safe text')
    await wrapper.find('button:has-text("Save"), .de-foot-actions button:last-child').trigger('click')
    await flushPromises()

    expect(proxy.put).toHaveBeenCalledWith('/api/v1/kb10/kb-1/documents/doc-1', {
      title: 'Updated Guide',
      content: '# Updated\n\nSafe text',
      expected_version: 1,
    })
    expect(wrapper.emitted('saved')?.[0]?.[0]).toMatchObject({ version: 2, title: 'Updated Guide' })
    wrapper.unmount()
  })

  it('surfaces HTTP 409 CAS conflict cleanly without losing user draft', async () => {
    proxy.put.mockRejectedValueOnce({
      response: { status: 409, data: { error: 'version conflict', current_version: 3 } },
    })
    const wrapper = mount(DocEditor, {
      props: {
        kbId: 'kb-1',
        nodeId: 'doc-1',
        initialTitle: 'Guide',
        initialContent: '# v1',
        initialVersion: 1,
      },
    })
    await flushPromises()
    await wrapper.find('textarea.de-input').setValue('# My local edits')
    await wrapper.find('.de-foot-actions button:last-child').trigger('click')
    await flushPromises()

    expect(wrapper.find('.de-conflict').exists()).toBe(true)
    expect(wrapper.text()).toContain('Version conflict detected')
    expect((wrapper.find('textarea.de-input').element as HTMLTextAreaElement).value).toBe('# My local edits')
    wrapper.unmount()
  })
})

describe('DocReader & DocVersions ACL and View Original preservation', () => {
  it('hides Edit action for read-only users and preserves View Original when writable', async () => {
    proxy.get.mockImplementation(async (url: string) => {
      if (url.includes('node_id=')) {
        return {
          data: {
            success: true,
            node: {
              id: 'doc-pdf',
              content: '# Extracted PDF Markdown',
              content_type: 'text/markdown',
              metadata: {
                title: 'Quarterly Report',
                version: 2,
                upload_id: 'up-123',
                original_mime_type: 'application/pdf',
                filename: 'q4.pdf',
              },
            },
          },
        }
      }
      return { data: { success: true, nodes: [], total: 0 } }
    })

    const node = {
      id: 'doc-pdf',
      node_type: 'document',
      content_type: 'text/markdown',
      metadata: {
        title: 'Quarterly Report',
        version: 2,
        upload_id: 'up-123',
        original_mime_type: 'application/pdf',
        filename: 'q4.pdf',
      },
    }

    const ro = mount(DocReader, { props: { kbId: 'kb-1', node, canWrite: false } })
    await flushPromises()
    expect(ro.text()).not.toContain('Edit')
    expect(ro.text()).toContain('View original')
    ro.unmount()

    const rw = mount(DocReader, { props: { kbId: 'kb-1', node, canWrite: true } })
    await flushPromises()
    expect(rw.text()).toContain('Edit')
    expect(rw.text()).toContain('View original')
    expect(rw.text()).toContain('v2')
    rw.unmount()
  })

  it('lists versions and restores an older snapshot via CAS restore API', async () => {
    proxy.get.mockImplementation(async (url: string) => {
      if (url.includes('version=1')) {
        return { data: { success: true, version: { version: 1, title: 'v1', content: 'First draft', content_hash: 'aaaa111' } } }
      }
      if (url.includes('version=2')) {
        return { data: { success: true, version: { version: 2, title: 'v2', content: 'Second draft', content_hash: 'bbbb222' } } }
      }
      return {
        data: {
          success: true,
          versions: [
            { version: 2, title: 'v2', content_hash: 'bbbb222', author_kind: 'human', byte_size: 12 },
            { version: 1, title: 'v1', content_hash: 'aaaa111', author_kind: 'agent', byte_size: 11 },
          ],
        },
      }
    })
    proxy.post.mockResolvedValueOnce({
      data: { success: true, document: { id: 'doc-1', title: 'v1', content: 'First draft', version: 3 } },
    })

    const wrapper = mount(DocVersions, {
      props: { kbId: 'kb-1', nodeId: 'doc-1', currentVersion: 2, currentContent: 'Second draft', canWrite: true },
    })
    await flushPromises()
    const items = wrapper.findAll('button.dv-item')
    expect(items.length).toBe(2)
    await items[1].trigger('click')
    await flushPromises()

    const restoreBtn = wrapper.findAll('button').find(b => b.text().includes('Restore v1'))
    expect(restoreBtn).toBeTruthy()
    await restoreBtn!.trigger('click')
    await flushPromises()

    expect(proxy.post).toHaveBeenCalledWith('/api/v1/kb10/kb-1/documents/doc-1/restore', {
      version: 1,
      expected_version: 2,
    })
    expect(wrapper.emitted('restored')?.[0]?.[0]).toMatchObject({ version: 3, content: 'First draft' })
    wrapper.unmount()
  })
})
