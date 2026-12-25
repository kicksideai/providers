// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { ref } from 'vue'

const postMock = vi.fn()
const emitMock = vi.fn()

vi.mock('@wippy-fe/proxy', () => ({
  api: { post: (...args: unknown[]) => postMock(...args) },
}))

vi.mock('@wippy-fe/webcomponent-vue', () => ({
  useProps: () => ref({ componentId: '', initialName: '' }),
  useEvents: () => emitMock,
}))

import Connect from './Connect.vue'

const VALID_KUBECONFIG = `
apiVersion: v1
kind: Config
current-context: prod
clusters:
  - name: prod-k3s
    cluster:
      server: https://10.0.0.5:6443
contexts:
  - name: prod
    context:
      cluster: prod-k3s
      user: sa
      namespace: apps
users:
  - name: sa
    user:
      token: sa-token-test-123
`

describe('Connect.vue', () => {
  beforeEach(() => {
    postMock.mockReset()
    emitMock.mockReset()
  })

  it('defaults to Paste Kubeconfig with Advanced collapsed and parses valid kubeconfig', async () => {
    const wrapper = mount(Connect)
    expect(wrapper.find('.advanced-body').exists()).toBe(false)

    await wrapper.find('textarea').setValue(VALID_KUBECONFIG)
    expect(wrapper.find('.summary-pill').text()).toContain('prod-k3s')
    expect(wrapper.find('.summary-pill').text()).toContain('https://10.0.0.5:6443')
    expect(wrapper.find('.summary-pill').text()).toContain('apps')
  })

  it('toggles Advanced settings and shows amber caution when Skip TLS is enabled', async () => {
    const wrapper = mount(Connect)
    await wrapper.find('.advanced-toggle').trigger('click')
    expect(wrapper.find('.advanced-body').exists()).toBe(true)

    const checkbox = wrapper.find('.toggle-row input[type="checkbox"]')
    await checkbox.setValue(true)
    expect(wrapper.text()).toContain('TLS verification disabled')
  })

  it('rejects plain HTTP URLs in Manual mode and tests valid HTTPS connections', async () => {
    const wrapper = mount(Connect)
    const tabs = wrapper.findAll('.mode-tab')
    await tabs[1].trigger('click')

    await wrapper.find('input[type="url"]').setValue('http://10.0.0.1:6443')
    await wrapper.find('input[type="password"]').setValue('tok-abc')
    await wrapper.find('button.secondary').trigger('click')
    expect(wrapper.find('.banner.error').text()).toContain('https://')
    expect(postMock).not.toHaveBeenCalled()

    postMock.mockResolvedValueOnce({
      data: {
        success: true,
        version: 'v1.31.4+k3s1',
        namespace_count: 5,
        sample_namespaces: ['default', 'prod'],
      },
    })
    await wrapper.find('input[type="url"]').setValue('https://10.0.0.1:6443')
    await wrapper.find('button.secondary').trigger('click')
    await vi.waitFor(() => {
      expect(wrapper.find('.banner.success').exists()).toBe(true)
    })
    expect(wrapper.find('.banner.success').text()).toContain('v1.31.4+k3s1')
    expect(wrapper.find('.banner.success').text()).toContain('5 accessible namespaces')
  })

  it('saves via /api/v1/connections and emits connection-saved', async () => {
    postMock.mockResolvedValueOnce({
      data: { success: true, component_id: 'conn-k8s-1' },
    })
    const wrapper = mount(Connect)
    await wrapper.find('textarea').setValue(VALID_KUBECONFIG)
    await wrapper.find('form').trigger('submit')
    await vi.waitFor(() => {
      expect(emitMock).toHaveBeenCalledWith('connection-saved', { success: true, component_id: 'conn-k8s-1' })
    })
    expect(postMock).toHaveBeenCalledWith('/api/v1/connections', expect.objectContaining({
      impl_id: 'kickside.kubernetes.connection:connection',
      validate: true,
    }))
  })
})
