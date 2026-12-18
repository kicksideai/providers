// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, expect, it, vi } from 'vitest'
import PickerBody from './PickerBody.vue'

const proxy = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn() }))
vi.mock('@wippy-fe/proxy', () => ({ api: { get: proxy.get, post: proxy.post } }))

beforeEach(() => {
  vi.clearAllMocks()
  proxy.get.mockResolvedValue({ data: { connections: [{ component_id: 'c1', name: 'Team site' }] } })
  proxy.post.mockResolvedValue({ data: { resources: [
    { type: 'jira_project', key: 'NW', name: 'Northwind Orders', id: '1' },
    { type: 'confluence_space', key: 'HB', name: 'Handbook', id: '2' },
  ] } })
})

for (const [kind, noun, key, resource] of [['jira', 'project', 'project_key', 'NW'], ['confluence', 'space', 'space_key', 'HB']] as const) {
  it(`${kind}: the optional limit is worded in plain language and publishes the connection and the ${noun}`, async () => {
    const wrapper = mount(PickerBody, { props: { kind, config: null } })
    await flushPromises()
    await wrapper.findAll('select')[0].setValue('c1')
    await flushPromises()
    expect(wrapper.text()).toContain(`optional — limit this capability to one ${noun}`)
    const options = wrapper.findAll('select')[1].findAll('option').map(option => option.attributes('value'))
    expect(options).toEqual(['', resource])
    await wrapper.findAll('select')[1].setValue(resource)
    await wrapper.findAll('select')[1].setValue('')
    expect(wrapper.emitted('change')).toEqual([
      [{ connection_id: 'c1' }],
      [{ connection_id: 'c1', [key]: resource }],
      [{ connection_id: 'c1' }],
    ])
  })

  it(`${kind}: a saved configuration is restored into both selects`, async () => {
    const wrapper = mount(PickerBody, { props: { kind, config: { connection_id: 'c1', [key]: resource } } })
    await flushPromises()
    const selects = wrapper.findAll('select')
    expect((selects[0].element as HTMLSelectElement).value).toBe('c1')
    expect((selects[1].element as HTMLSelectElement).value).toBe(resource)
  })
}
