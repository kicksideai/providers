// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { describe, expect, it, vi, beforeEach } from 'vitest'
import { flushPromises, mount } from '@vue/test-utils'

const api = vi.hoisted(() => ({ get: vi.fn(), put: vi.fn(), defaults: { baseURL: 'https://kickside.example.test/' } }))
vi.mock('@wippy-fe/proxy', () => ({ api }))

import SalesforceSetup from './SalesforceSetup.vue'

const settings = (address: string, held: boolean) => ({ data: { success: true, settings: [
  { key: 'org_address', value: address },
  { key: 'client_id', has_value: held },
  { key: 'client_secret', has_value: held },
] } })

async function page(address = '', held = false) {
  api.get.mockResolvedValue(settings(address, held))
  const wrapper = mount(SalesforceSetup)
  await flushPromises()
  return wrapper
}

beforeEach(() => { api.get.mockReset(); api.put.mockReset() })

describe('Salesforce setup', () => {
  it('shows eight steps and the callback address of this installation', async () => {
    const wrapper = await page()
    expect(wrapper.findAll('.sf-steps > li')).toHaveLength(8)
    expect(wrapper.text()).toContain('https://kickside.example.test/api/public/oauth/callback')
    expect(wrapper.text()).toContain('API Enabled')
  })

  it('saves the host of a pasted address with the key and secret', async () => {
    const wrapper = await page()
    api.put.mockResolvedValue({ data: { success: true } })
    await wrapper.find('[name=org_address]').setValue(' https://Acme.my.salesforce.com/lightning/page ')
    await wrapper.find('[name=client_id]').setValue('key')
    await wrapper.find('[name=client_secret]').setValue('secret')
    await wrapper.find('form').trigger('submit')
    await flushPromises()
    expect(api.put).toHaveBeenCalledWith('/api/v1/settings', { values: [
      { namespace: 'kickside.salesforce.oauth', key: 'org_address', value: 'acme.my.salesforce.com' },
      { namespace: 'kickside.salesforce.oauth', key: 'client_id', value: 'key' },
      { namespace: 'kickside.salesforce.oauth', key: 'client_secret', value: 'secret' },
    ] })
  })

  it('keeps a stored secret that is left empty', async () => {
    const wrapper = await page('acme.my.salesforce.com', true)
    expect(wrapper.find('button[type=submit]').attributes('disabled')).toBeDefined()
    await wrapper.find('[name=org_address]').setValue('other.my.salesforce.com')
    api.put.mockResolvedValue({ data: { success: true } })
    await wrapper.find('form').trigger('submit')
    await flushPromises()
    expect(api.put.mock.calls[0][1].values).toHaveLength(1)
  })

  it('shows why the address is refused', async () => {
    const wrapper = await page()
    api.put.mockRejectedValue({ response: { data: { message: 'Enter your My Domain address, such as acme.my.salesforce.com.' } } })
    await wrapper.find('[name=org_address]').setValue('login.example.com')
    await wrapper.find('form').trigger('submit')
    await flushPromises()
    expect(wrapper.find('[role=alert]').text()).toContain('Enter your My Domain address')
  })
})
