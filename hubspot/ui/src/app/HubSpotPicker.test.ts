// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// @vitest-environment happy-dom
import PrimeVue from 'primevue/config'
import { createApp, h, nextTick, ref } from 'vue'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { api } from '@wippy-fe/proxy'
import HubSpotPicker from './HubSpotPicker.vue'

const pickerProps = ref<{ config?: { connection_id?: string; object_type?: string } | null }>({})
const emit = vi.fn()

vi.mock('@wippy-fe/webcomponent-vue', () => ({
  useProps: () => pickerProps,
  useEvents: () => emit,
}))

vi.mock('@wippy-fe/proxy', () => ({
  api: { get: vi.fn(), post: vi.fn() },
  loadByTagName: vi.fn().mockResolvedValue(undefined),
}))

interface Deferred {
  answer: (data: unknown) => void
  fail: (error: unknown) => void
}

const frame = () => new Promise(resolve => requestAnimationFrame(() => resolve(undefined)))
const settle = async () => {
  await new Promise(resolve => setTimeout(resolve, 0))
  await frame()
  await frame()
  for (let turn = 0; turn < 20; turn++) {
    await nextTick()
    await Promise.resolve()
  }
}

let close = () => {}
afterEach(() => {
  close()
  close = () => {}
  vi.clearAllMocks()
  pickerProps.value = {}
})

async function mountPicker(config: { connection_id?: string; object_type?: string }) {
  const reads: Deferred[] = []
  vi.mocked(api.get).mockResolvedValue({
    data: { connections: [{ component_id: 'conn-1', name: 'Acme HubSpot', provider: 'hubspot' }] },
  } as never)
  vi.mocked(api.post).mockImplementation(
    () =>
      new Promise((resolve, reject) => {
        reads.push({
          answer: data => resolve({ data } as never),
          fail: error => reject(error),
        })
      }) as never,
  )
  pickerProps.value = { config }
  const root = document.createElement('div')
  document.body.append(root)
  const app = createApp({ render: () => h(HubSpotPicker) }).use(PrimeVue)
  app.mount(root)
  close = () => {
    app.unmount()
    root.remove()
  }
  await settle()
  return {
    reads,
    click: () => root.querySelector<HTMLElement>('[role=combobox][aria-label="CRM object"]')!.click(),
    triggerText: () => root.querySelector('.p-select')?.textContent?.trim() ?? '',
    overlay: () => document.querySelector<HTMLElement>('.p-select-overlay'),
    overlayText: () => document.querySelector('.p-select-overlay')?.textContent ?? '',
  }
}

describe('HubSpotPicker CRM object list', () => {
  it('opens at the first click and closes at the second while loading, keeping the chosen value visible and showing rows when they arrive', async () => {
    const picker = await mountPicker({ connection_id: 'conn-1', object_type: 'contacts' })
    expect(picker.reads).toHaveLength(1)
    expect(picker.triggerText()).toContain('contacts')

    picker.click()
    await settle()
    expect(picker.overlay()).not.toBeNull()
    expect(picker.overlayText()).toContain('Loading CRM objects…')
    expect(picker.overlayText()).not.toContain('No CRM objects.')
    expect(picker.triggerText()).toContain('contacts')

    picker.click()
    await settle()
    expect(picker.overlay()).toBeNull()
    expect(picker.triggerText()).toContain('contacts')

    picker.click()
    await settle()
    expect(picker.overlay()).not.toBeNull()
    expect(picker.overlayText()).toContain('Loading CRM objects…')

    picker.reads[0]!.answer({
      resources: [
        { type: 'hubspot_object', id: 'contacts', name: 'Contacts' },
        { type: 'hubspot_object', id: 'deals', name: 'Deals' },
      ],
    })
    await settle()
    expect(picker.overlayText()).toContain('Contacts')
    expect(picker.overlayText()).toContain('Deals')
    expect(picker.overlayText()).not.toContain('Loading CRM objects…')
    expect(picker.triggerText()).toContain('Contacts')
  })

  it('shows the failure reason and retries on a failed load while keeping the chosen value', async () => {
    const picker = await mountPicker({ connection_id: 'conn-1', object_type: 'contacts' })
    picker.click()
    await settle()
    expect(picker.overlay()).not.toBeNull()

    picker.reads[0]!.answer({ success: false, error: 'Token expired' })
    await settle()
    expect(picker.overlayText()).toContain('HubSpot object discovery failed: Token expired')
    expect(picker.overlayText()).not.toContain('Loading CRM objects…')
    expect(picker.overlayText()).not.toContain('No CRM objects.')
    expect(picker.triggerText()).toContain('contacts')

    const retry = [...document.querySelectorAll<HTMLElement>('.p-select-overlay button')].find(
      node => node.textContent?.trim() === 'Retry',
    )
    expect(retry).toBeDefined()
    retry!.click()
    await settle()
    expect(picker.reads).toHaveLength(2)
    expect(picker.overlay()).not.toBeNull()
    expect(picker.overlayText()).toContain('Loading CRM objects…')

    picker.reads[1]!.answer({
      resources: [{ type: 'hubspot_object', id: 'contacts', name: 'Contacts' }],
    })
    await settle()
    expect(picker.overlayText()).toContain('Contacts')
    expect(picker.triggerText()).toContain('Contacts')
  })

  it('shows no objects only after an answer without rows', async () => {
    const picker = await mountPicker({ connection_id: 'conn-1', object_type: 'contacts' })
    picker.click()
    await settle()
    expect(picker.overlayText()).toContain('Loading CRM objects…')
    expect(picker.overlayText()).not.toContain('No CRM objects.')

    picker.reads[0]!.answer({ resources: [] })
    await settle()
    expect(picker.overlayText()).toContain('No CRM objects.')
    expect(picker.overlayText()).not.toContain('Loading CRM objects…')
    expect(picker.triggerText()).toContain('contacts')
  })
})
