// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, mount } from '@vue/test-utils'
import PrimeVue from 'primevue/config'
import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { ref } from 'vue'

const { api, heard, navigate, props, seenByHost } = vi.hoisted(() => ({
  api: { get: vi.fn(), post: vi.fn(), patch: vi.fn(), delete: vi.fn() },
  heard: new Set<readonly [string, () => void]>(),
  navigate: vi.fn(),
  props: { value: {} as Record<string, string> },
  seenByHost: { ref: undefined as { value: boolean | null } | undefined },
}))
vi.mock('@wippy-fe/proxy', () => ({
  api,
  loadByTagName: vi.fn(async () => undefined),
  on: (topic: string, tell: () => void) => { heard.add([topic, tell] as const); return () => { for (const one of heard) if (one[1] === tell) heard.delete(one) } },
}))
let hostProps: { value: Record<string, string> }
vi.mock('@wippy-fe/webcomponent-vue', () => ({ useProps: () => (hostProps = ref(props.value)), useEvents: () => navigate, useHostVisibilityRefresh: () => undefined, useHostVisibility: () => seenByHost.ref }))

import Browser from './app/browser.vue'

class Observer { observe() {} disconnect() {} unobserve() {} }
vi.stubGlobal('ResizeObserver', Observer)
// Everything is in view.
class InView extends Observer {
  constructor(private tell: (entries: { isIntersecting: boolean }[]) => void) { super() }
  observe() { this.tell([{ isIntersecting: true }]) }
}
vi.stubGlobal('IntersectionObserver', InView)
vi.stubGlobal('matchMedia', () => ({ matches: false, addEventListener() {}, removeEventListener() {} }))

const V1 = '/api/v1'
const soon = new Date(Date.now() + 600_000).toISOString()
const agent = { page_id: 'p1', handoff_id: 'h1', reason: 'challenge', message: 'Please help', expires_at: soon, session: 'shop.example', own: false }
const shop = { browser_id: 'b1', name: 'Shop', session: 'Shop', title: 'Shop', site: 'shop.example', owner: true, can_use: true, can_manage: true, can_delete: true, signed_in: true, saved_at: soon, expires_at: soon }
type Answer = (body: Record<string, unknown>) => unknown
// The answers of the server, by method and address.
let answers: Record<string, Answer>
let calls: { to: string, body: Record<string, unknown> }[]
let requests: object[]
let browsers: object[]
let runs: object[]
let wrapper: ReturnType<typeof mount> | undefined

const refuse = (message: string, code: string, reason = '') => { throw { response: { data: { error: message, code, reason } } } }
const sent = (to: string) => calls.filter((c) => c.to === to).map((c) => c.body)
const button = (name: string) => wrapper!.findAll('button').find((b) => b.text() === name || b.attributes('aria-label') === name)!

function answer(method: string) {
  return async (url: string, body?: Record<string, unknown>) => {
    const to = `${method} ${url.replace(V1, '')}`
    const given = (method === 'GET' ? (body as { params?: Record<string, unknown> } | undefined)?.params : body) ?? {}
    calls.push({ to, body: given })
    return { data: await answers[to]?.(given) ?? {} }
  }
}

beforeEach(() => {
  seenByHost.ref = ref<boolean | null>(null)
  props.value = {}
  requests = [agent]
  browsers = [shop]
  runs = []
  calls = []
  navigate.mockClear()
  answers = {
    'GET /browsers': () => ({ browsers }),
    'GET /browser-defaults': () => ({ defaults: { steps: [{ id: 'order', title: 'Place an order or pay', on: true, pages: ['checkout'], buttons: ['pay now'] }], checks: [], history_days: 7, sign_in_days: 30, keep_sign_ins: true } }),
    'GET /browser-requests': () => ({ requests }),
    'GET /browser-runs': () => ({ runs }),
    'GET /browsers/b1': () => ({ browser: { ...shop, start_url: 'https://shop.example', history_days: 7, sign_in_days: -1, ask_in_inbox: true } }),
    'GET /browser-requests/h1/view': () => ({ tab: 0, tabs: [{ tab: 0, url: 'https://shop.example', title: 'Shop' }], picture: 'AA==', mime: 'image/jpeg', width: 1280, height: 720 }),
  }
  api.get.mockImplementation(answer('GET'))
  api.post.mockImplementation(answer('POST'))
  api.patch.mockImplementation(answer('PATCH'))
  api.delete.mockImplementation(answer('DELETE'))
})
afterEach(() => { wrapper?.unmount(); document.body.innerHTML = '' })

// A part of the page loads when it is first shown.
async function settle() {
  for (let i = 0; i < 5; i++) {
    await flushPromises()
    await vi.dynamicImportSettled()
  }
}
async function show(given: Record<string, string> = {}) {
  props.value = given
  wrapper = mount(Browser, { global: { plugins: [PrimeVue], stubs: { Icon: true, teleport: true, transition: true } }, attachTo: document.body })
  await settle()
}
const field = (label: string) => wrapper!.findAll('.kx-formfield').find((l) => l.find('.kx-formfield-label').text().replace(' (optional)', '') === label)!.find<HTMLInputElement | HTMLTextAreaElement>('input, textarea')
async function press(name: string) {
  await button(name).trigger('click')
  await settle()
}
// The menu of a browser, and the question before something is deleted or shared.
async function pick(name: string) {
  await wrapper!.findAll('[role=menuitem]').find((i) => i.text() === name)!.trigger('click')
  await settle()
}
// Each part of the page that listens hears a change.
const tell = (topic: string) => { for (const [one, hear] of [...heard]) if (one === topic) hear() }
const dialog = () => wrapper!.find('[role=alertdialog]')
async function reply(name: string) {
  await dialog().findAll('button').find((b) => b.text() === name)!.trigger('click')
  await settle()
}

test('a first browser is made and opens its sign-in at once, and a refusal is told', async () => {
  requests = []
  browsers = []
  answers['POST /browsers'] = () => {
    browsers = [shop]
    return { browser: { ...shop, start_url: 'https://shop.example' } }
  }
  answers['POST /browser-requests'] = () => refuse('Not ready', 'not_ready', 'installing')
  await show()
  expect(wrapper!.text()).toContain('Make your first browser')
  await press('New browser')
  await wrapper!.find('form input').setValue('https://www.shop.example/login')
  await wrapper!.find('form').trigger('submit')
  await settle()
  expect(sent('POST /browsers')).toEqual([{ start_url: 'https://www.shop.example/login' }])
  expect(sent('POST /browser-requests')).toEqual([{ browser_id: 'b1' }])
  expect(wrapper!.find('h1').text()).toBe('Shop')
  expect(wrapper!.find('.kx-notice').text()).toContain('being installed')
})

test('what waits for the person stands first, then the browsers with their state', async () => {
  requests = [{ ...agent, title: 'Shop', browser_id: 'b1' }]
  browsers = [shop, { ...shop, browser_id: 'b2', title: 'Other', signed_in: false, owner: false }]
  await show()
  expect(wrapper!.find('.bs-need').text()).toContain('Shop: Please help')
  expect(wrapper!.findAll('.bs-state').map((t) => t.text())).toEqual(['Waits for you', 'Not signed in'])
  await wrapper!.find('.bs-need button').trigger('click')
  expect(navigate).toHaveBeenLastCalledWith('navigate', { path: 'request/h1' })
})

test('the browsers are searched and filtered', async () => {
  browsers = [shop, { ...shop, browser_id: 'b2', title: 'Bank', site: 'bank.example', signed_in: false, owner: false }]
  await show()
  const listed = () => wrapper!.findAll('.bs-item strong').map((t) => t.text())
  await wrapper!.find('input[type=search]').setValue('bank.ex')
  expect(listed()).toEqual(['Bank'])
  await wrapper!.find('input[type=search]').setValue('nothing')
  expect(wrapper!.text()).toContain('No browser matches')
  await press('Clear filters')
  expect(listed()).toEqual(['Shop', 'Bank'])
  wrapper!.findComponent({ name: 'Select' }).vm.$emit('update:modelValue', 'shared')
  await settle()
  expect(listed()).toEqual(['Bank'])
})

test('each place of the page has its address', async () => {
  requests = []
  runs = [{ page_id: 'r1', started_at: soon, last_at: soon, steps: 1, url: 'https://shop.example', title: 'Order', ended: true, session: 'Shop' }]
  await show({ route: 'b1/settings' })
  expect(wrapper!.find('h1').text()).toBe('Shop')
  expect(wrapper!.find('.bs-settings').exists()).toBe(true)
  await wrapper!.findAll('[role=tab]')[0].trigger('click')
  expect(navigate).toHaveBeenLastCalledWith('navigate', { path: 'b1' })
  await press('Back')
  expect(navigate).toHaveBeenLastCalledWith('navigate', { path: '' })
  await wrapper!.findAll('[role=radio]')[1].trigger('click')
  await settle()
  expect(navigate).toHaveBeenLastCalledWith('navigate', { path: 'history' })
  await wrapper!.find('.bs-run').trigger('click')
  expect(navigate).toHaveBeenLastCalledWith('navigate', { path: 'run/r1' })
  wrapper!.unmount()
  await show({ route: 'gone' })
  expect(wrapper!.text()).toContain('This browser is not there')
  wrapper!.unmount()
  await show({ route: 'request/gone' })
  expect(wrapper!.text()).toContain('This page no longer waits for you')
})

test('a change on the server is shown at once', async () => {
  requests = []
  await show()
  expect(wrapper!.find('.bs-need').exists()).toBe(false)
  requests = [agent]
  tell('kickside.browser_sessions.changed')
  await new Promise((resolve) => setTimeout(resolve, 350))
  await settle()
  expect(wrapper!.find('.bs-need').text()).toContain('Please help')
})

test('the history stands by browser, and a browser shows its own with the person who used it', async () => {
  requests = []
  const run = { page_id: 'r1', started_at: soon, last_at: soon, steps: 1, url: 'https://shop.example', title: 'Order', ended: true, actor: 'u2', session: 'Shop' }
  runs = [run, { ...run, page_id: 'r2', title: 'News', actor: undefined, session: undefined }]
  answers['POST /principals/resolve'] = () => ({ principals: [{ id: 'u2', type: 'user', label: 'Bob' }] })
  await show({ route: 'history' })
  expect(wrapper!.findAll('.bs-group h2').map((h) => h.text())).toEqual(['SShop1', 'Without a browser1'])
  runs = Array.from({ length: 8 }, (_, i) => ({ ...run, page_id: `r${i}` }))
  wrapper!.unmount()
  await show({ route: 'history' })
  expect(wrapper!.findAll('.bs-run')).toHaveLength(6)
  await press('Show all 8')
  expect(wrapper!.findAll('.bs-run')).toHaveLength(8)
  wrapper!.unmount()
  await show({ route: 'b1' })
  expect(sent('GET /browser-runs').at(-1)).toEqual({ browser_id: 'b1', limit: 200 })
  expect(wrapper!.find('.bs-run').text()).toContain('Bob')
})

test('sharing says first that the sign-in is shared too', async () => {
  requests = []
  await show({ componentId: 'b1' })
  await press('Share')
  expect(dialog().text()).toContain('signed in as you on shop.example')
  await reply('Cancel')
  expect(wrapper!.find('kickside-share').exists()).toBe(false)
  await press('Share')
  await reply('Choose people')
  expect(JSON.parse(wrapper!.find('kickside-share').attributes('config')!)).toMatchObject({ resource_id: 'b1', share_url: '/api/v1/component-access/share/b1' })
})

test('a person who may only look cannot open, share or change a browser', async () => {
  requests = []
  browsers = [{ ...shop, owner: false, can_use: false, can_manage: false, can_delete: false }]
  await show({ route: 'b1/settings' })
  expect(wrapper!.text()).toContain('Shared with you to view.')
  expect(wrapper!.findAll('button').map((b) => b.attributes('aria-label') || b.text())).toEqual(['Back'])
})

test('a browser is deleted, and its sign-in too, only after a question', async () => {
  requests = []
  answers['DELETE /browsers/b1'] = () => { browsers = []; return {} }
  await show()
  await press('Actions for Shop')
  expect(wrapper!.findAll('[role=menuitem]').map((i) => i.text())).toEqual(['Open', 'Sign in again', 'Share', 'Settings', 'Delete sign-in', 'Delete browser'])
  await pick('Delete sign-in')
  expect(sent('DELETE /browsers/b1/sign-in')).toEqual([])
  await reply('Delete sign-in')
  expect(sent('DELETE /browsers/b1/sign-in')).toHaveLength(1)
  await press('Actions for Shop')
  await pick('Delete browser')
  await reply('Delete browser')
  expect(sent('DELETE /browsers/b1')).toHaveLength(1)
  expect(wrapper!.text()).toContain('Make your first browser')
})

test('the settings of a browser are saved', async () => {
  requests = []
  answers['PATCH /browsers/b1'] = (body) => ({ browser: { ...shop, ...body } })
  await show({ route: 'b1/settings' })
  expect(button('Save').attributes('disabled')).toBeDefined()
  const lists = wrapper!.findAllComponents({ name: 'Select' })
  expect(lists[0].props('options')[0].label).toBe('App default (Keep up to date)')
  lists[0].vm.$emit('update:modelValue', 'off')
  lists[2].vm.$emit('update:modelValue', 30)
  await wrapper!.find('[role=switch][aria-label="Send a card to the inbox when a page needs me"]').trigger('click')
  await wrapper!.find('.bs-settings').trigger('submit')
  await settle()
  expect(sent('PATCH /browsers/b1')).toEqual([{ keep_sign_in: 'off', history_days: 30, ask_in_inbox: false }])
})

test('the page shows its site and the words of the agent, and takes keys and text', async () => {
  await show()
  await press('Open')
  expect(wrapper!.text()).toContain('https://shop.example')
  expect(wrapper!.text()).toContain('The agent says Please help')
  // Without this, a click on the picture takes the focus away from the text field.
  const click = new MouseEvent('mousedown', { bubbles: true, cancelable: true })
  wrapper!.find('img').element.dispatchEvent(click)
  expect(click.defaultPrevented).toBe(true)
  const field = wrapper!.find('textarea')
  await field.setValue('secret')
  await field.trigger('keydown', { key: 'Enter' })
  await settle()
  expect(sent('POST /browser-requests/h1/input').map(({ kind, text, key }) => [kind, text ?? key])).toEqual([['type', 'secret'], ['key', 'Enter']])
  expect((field.element as HTMLTextAreaElement).value).toBe('')
})

test('a run says why its page ended', async () => {
  const reasons = { idle: 'Closed after a time without use', time_limit: 'Closed at the end of its time', service_stop: 'Ended with a stop of the app', lost: 'Ended with a sudden stop of the app', browser_exited: 'The page ended' }
  answers['GET /browser-runs/r1'] = () => ({ can_delete: true, steps: Object.keys(reasons).map((name, i) => ({ step: i + 1, at: soon, kind: 'close', name, ok: true, has_picture: false })) })
  await show({ route: 'run/r1' })
  expect(wrapper!.findAll('.br-text').map((s) => s.text())).toEqual(Object.values(reasons))
})

test('a person sees what an agent did, step by step, and can delete it', async () => {
  requests = []
  runs = [{ page_id: 'r1', started_at: soon, last_at: soon, steps: 3, url: 'https://shop.example/', title: 'Shop', ended: true, session: 'Shop' }]
  answers['GET /browser-runs/r1'] = () => ({ can_delete: true, steps: [
    { step: 1, at: soon, kind: 'open', ok: true, url: 'https://shop.example/?q=1', has_picture: true },
    { step: 2, at: soon, kind: 'tool', name: 'browser_type', detail: '{"text":"toner"}', ok: true, has_picture: true },
    { step: 3, at: soon, kind: 'close', ok: true, has_picture: false },
  ] })
  for (const step of [1, 2]) answers[`GET /browser-runs/r1/pictures/${step}`] = () => ({ picture: `P${step}`, mime: 'image/jpeg' })
  await show({ route: 'history' })
  expect(wrapper!.text()).toContain('3 steps')
  await wrapper!.find('.bs-run').trigger('click')
  await settle()
  expect(wrapper!.findAll('.br-text').map((s) => s.text())).toEqual(['Opened shop.example', 'Typed “toner”', 'Closed the page'])
  expect(wrapper!.find('img').attributes('src')).toContain('P1')
  await press('Next')
  await press('Next')
  expect(wrapper!.find('img').attributes('src')).toContain('P2')
  await press('Delete')
  await reply('Delete')
  expect(sent('DELETE /browser-runs/r1')).toHaveLength(1)
  expect(wrapper!.find('.bs-group').exists()).toBe(true)
})

test('the part that asks for a human stands alone, until the person wants the whole page', async () => {
  answers['GET /browser-requests/h1/view'] = () => ({ tab: 0, tabs: [{ tab: 0, url: 'https://shop.example', title: 'Check' }], picture: 'AA==', mime: 'image/jpeg', width: 1000, height: 500, focus: { x: 100, y: 50, width: 200, height: 100 } })
  await show()
  await press('Open')
  const style = wrapper!.find('img').attributes('style')
  expect(style).toContain('width: 500%')
  expect(style).toContain('left: -50%')
  expect(style).toContain('top: -50%')
  answers['GET /browser-requests/h1/view'] = () => ({ tab: 0, tabs: [{ tab: 0, url: 'https://shop.example', title: 'Check' }], picture: 'AA==', mime: 'image/jpeg', width: 1000, height: 500 })
  await new Promise((resolve) => setTimeout(resolve, 700))
  await settle()
  expect(wrapper!.text()).toContain('The check is gone')
  answers['GET /browser-requests/h1/view'] = () => ({ tab: 0, tabs: [{ tab: 0, url: 'https://shop.example', title: 'Check' }], picture: 'AA==', mime: 'image/jpeg', width: 1000, height: 500, focus: { x: 100, y: 50, width: 200, height: 100 } })
  await new Promise((resolve) => setTimeout(resolve, 700))
  await settle()
  await press('Whole page')
  expect(wrapper!.find('img').attributes('style') || '').not.toContain('500%')
  expect(button('Only the check')).toBeTruthy()
})

test('a website that does not open is told in plain words', async () => {
  answers['POST /browser-requests'] = () => { throw { response: { data: { code: 'load_failed', error: 'the server answered with status 502' } } } }
  requests = []
  await show({ route: 'b1' })
  await press('Open')
  expect(wrapper!.find('.kx-notice').text()).toBe('The website did not open. Check the address, or try again later. (the server answered with status 502)')
})

test('a person gets more time when they ask for it', async () => {
  answers['POST /browser-requests/h1/extend'] = () => ({ expires_at: new Date(Date.now() + 1_800_000).toISOString() })
  await show()
  await press('Open')
  expect(wrapper!.text()).toContain('10 min left')
  await press('More time')
  expect(sent('POST /browser-requests/h1/extend')).toEqual([{ page_id: 'p1' }])
  expect(wrapper!.text()).toContain('30 min left')
})

test('a sign-in that cannot be saved stays with the person, who can finish without it', async () => {
  answers['POST /browser-requests/h1/finish'] = (body) => body.save_session ? refuse('A newer session has this name.', 'busy') : {}
  await show()
  await press('Open')
  await press('Done')
  expect(wrapper!.text()).toContain('The sign-in was not saved: A newer session has this name.')
  requests = []
  await press('Finish without saving')
  expect(sent('POST /browser-requests/h1/finish').map((b) => [b.outcome, b.save_session])).toEqual([['done', true], ['done', false]])
  expect(wrapper!.find('.bs-item').exists()).toBe(true)
})

test('a card shows only its page, and says when that is over', async () => {
  const card = { dataMeta: JSON.stringify({ page_id: 'p1', handoff_id: 'h1', expires_at: soon }) }
  await show(card)
  expect(wrapper!.text()).toContain('Please help')
  expect(wrapper!.text()).not.toContain('Browsers')
  answers['GET /browser-requests/h1/view'] = () => refuse('gone', 'not_found')
  wrapper!.unmount()
  requests = []
  await show(card)
  expect(wrapper!.text()).toBe('This page no longer waits for you.')
  expect(sent('POST /browser-requests/h1/tidy')).toEqual([{ page_id: 'p1' }])
})

test('a card that an automation brought to somebody else says so', async () => {
  const card = { dataMeta: JSON.stringify({ page_id: 'p1', handoff_id: 'h9', expires_at: soon, person: 'u1', browser_id: 'b1' }) }
  answers['POST /browser-requests/h9/tidy'] = () => ({ over: false, other: true })
  await show(card)
  expect(wrapper!.text()).toBe('This page waits for another person.')
  expect(sent('POST /browser-requests/h9/tidy')).toEqual([{ page_id: 'p1', person: 'u1', browser_id: 'b1' }])
})

test('a browser shows its icon, its last page and where it is, without the parameters', async () => {
  browsers = [
    { ...shop, icon: 'data:image/png;base64,AA==', preview: { run_id: 'look', step: 4, url: 'https://www.shop.example/orders/12?ref=nav#top', title: 'Your orders' } },
    { ...shop, browser_id: 'b2', title: 'Bank', site: 'bank.example' },
  ]
  answers['GET /browser-runs/look/pictures/4'] = () => ({ picture: 'BB==', mime: 'image/jpeg' })
  await show()
  const [first, second] = wrapper!.findAll('.bs-item')
  expect(first.find('.bs-icon img').attributes('src')).toBe('data:image/png;base64,AA==')
  expect(first.find('.bs-preview img').attributes('src')).toBe('data:image/jpeg;base64,BB==')
  expect(first.find('.bs-last').text()).toBe('shop.example/orders/12')
  expect([second.find('.bs-icon').text(), second.find('.bs-last').text(), second.find('.bs-preview img').exists()]).toEqual(['B', 'bank.example', false])
})

test('a person signs in again, and the old sign-in is not deleted before', async () => {
  requests = []
  answers['POST /browser-requests'] = () => {
    requests = [{ ...agent, own: true, reason: 'sign_in' }]
    return { request: requests[0] }
  }
  await show()
  await press('Actions for Shop')
  await pick('Sign in again')
  expect(sent('POST /browser-requests')).toEqual([{ browser_id: 'b1', fresh: true }])
  expect(calls.some((c) => c.to.startsWith('DELETE'))).toBe(false)
  expect(wrapper!.find('.bv').exists()).toBe(true)
})

const order = { title: 'Place an order', control: 'Place your order', url: 'https://shop.example/checkout', show: [{ label: 'Total', text: '$45.10' }] }

test('a step that waits shows what it costs, and the yes and the no of the person end it without saving the sign-in', async () => {
  for (const [text, outcome] of [['Confirm', 'done'], ['Decline', 'cancelled']] as const) {
    requests = [{ ...agent, reason: 'approval', message: 'Is this the right card?', step: order }]
    answers['POST /browser-requests/h1/finish'] = () => ({ outcome })
    await show()
    expect(wrapper!.find('.bs-needs').text()).toContain('Confirm: Place an order')
    expect(wrapper!.find('.bs-needs').text()).toContain('Total: $45.10')
    await wrapper!.find('.bs-needs button').trigger('click')
    await settle()
    const step = wrapper!.find('.bv-step').text()
    for (const part of ['Is this the right card?', '$45.10', 'Nothing is pressed until you confirm']) expect(step).toContain(part)
    expect(button('Done')).toBeUndefined()
    await press(text)
    expect(sent('POST /browser-requests/h1/finish').at(-1)).toMatchObject({ outcome, save_session: false })
    wrapper!.unmount()
  }
})

test('the owner changes the steps that wait for them', async () => {
  requests = []
  const kept = { id: 'order', title: 'Place an order', on: true, pages: ['checkout'], buttons: ['place order'] }
  answers['GET /browsers/b1'] = () => ({ browser: { ...shop, start_url: '', steps: [kept] } })
  answers['GET /browser-defaults'] = () => ({ defaults: { steps: [], checks: [{ id: 'm:card', title: 'Card of the company' }], history_days: 7, sign_in_days: 30, keep_sign_ins: true } })
  answers['PATCH /browsers/b1'] = (body) => ({ browser: { ...shop, start_url: '', steps: body.steps } })
  await show({ route: 'b1' })
  await wrapper!.findAll('[role=tab]').find((t) => t.text() === 'Settings')!.trigger('click')
  await settle()
  expect(wrapper!.find('.bs-step').text()).toContain('Buttons: place order on pages with checkout')
  await press('Change Place an order')
  wrapper!.findAllComponents({ name: 'Select' }).find((c) => (c.element as Element).closest('.bs-step-form'))!.vm.$emit('update:modelValue', 'm:card')
  await settle()
  await press('Add a step')
  const added = wrapper!.findAll('.bs-step')[1]
  await added.find('input[type=text]').setValue('Send money')
  const pages = added.findAll('textarea')[1]
  await pages.setValue('/transfer\n\n /pay ')
  expect(wrapper!.find('button[type=submit]').attributes('disabled')).toBeUndefined()
  await wrapper!.find('form').trigger('submit')
  await settle()
  expect(sent('PATCH /browsers/b1')[0].steps).toEqual([{ ...kept, check: 'm:card' }, { id: '', title: 'Send money', on: true, pages: ['/transfer', '/pay'], buttons: [] }])
})

const wait = async (ms: number) => { await new Promise((resolve) => setTimeout(resolve, ms)); await settle() }

test('the history of another person names them, and only who may delete it sees the button', async () => {
  requests = []
  answers['POST /principals/resolve'] = () => ({ principals: [{ id: 'u2', label: 'Bob' }] })
  answers['GET /browser-runs/r1'] = () => ({ can_delete: false, actor: 'u2', steps: [
    { step: 1, at: soon, kind: 'open', ok: true, url: 'https://shop.example/', has_picture: false },
    { step: 2, at: soon, kind: 'handoff', ok: true, detail: 'Is this right?', has_picture: false },
    { step: 3, at: soon, kind: 'handoff_ended', name: 'done', detail: 'pressed', ok: true, has_picture: false },
  ] })
  await show({ route: 'run/r1' })
  expect(wrapper!.findAll('.br-text').slice(1).map((s) => s.text())).toEqual(['Asked Bob: Is this right?', 'Bob confirmed, and it was done'])
  expect(button('Delete')).toBeUndefined()
})

test('a run that waits for a person goes on, however long that takes', async () => {
  requests = []
  const old = new Date(Date.now() - 45 * 60_000).toISOString()
  answers['GET /browser-runs/r1'] = () => ({ steps: [{ step: 1, at: old, kind: 'open', ok: true, has_picture: false }, { step: 2, at: old, kind: 'handoff', ok: true, has_picture: false }] })
  await show({ route: 'run/r1' })
  expect(wrapper!.text()).toContain('Going on now')
})

test('a run whose page waits for the person goes on in the lists too', async () => {
  const old = new Date(Date.now() - 45 * 60_000).toISOString()
  runs = [{ page_id: 'p1', started_at: old, last_at: old, steps: 2, url: 'https://shop.example/', title: 'Shop', ended: false, session: 'Shop' }]
  await show({ route: 'history' })
  expect(wrapper!.find('.bs-run').text()).toContain('Going on now')
})

test('back from a run leads to where the person came from', async () => {
  requests = []
  runs = [{ page_id: 'r1', started_at: soon, last_at: soon, steps: 1, url: 'https://shop.example/', title: 'Shop', ended: true, session: 'Shop' }]
  answers['GET /browser-runs/r1'] = () => ({ steps: [{ step: 1, at: soon, kind: 'open', ok: true, has_picture: false }] })
  await show({ route: 'b1' })
  await wrapper!.find('.bs-run').trigger('click')
  await settle()
  await press('Back')
  expect(navigate.mock.calls.at(-1)).toEqual(['navigate', { path: 'b1' }])
})

test('an input that the page refused stays told after the next picture', async () => {
  answers['POST /browser-requests/h1/input'] = () => refuse('The page is busy.', 'busy')
  await show()
  await press('Open')
  await wrapper!.find('textarea').setValue('a')
  await wait(700)
  expect(sent('GET /browser-requests/h1/view').length).toBeGreaterThan(1)
  expect(wrapper!.text()).toContain('The page is busy.')
})

test('a page that ends by itself says so', async () => {
  await show()
  await press('Open')
  answers['GET /browser-requests/h1/view'] = () => refuse('gone', 'not_found')
  requests = []
  await wait(700)
  expect(wrapper!.find('.bv').exists()).toBe(false)
  expect(wrapper!.find('.kx-notice').text()).toContain('This page has ended')
})

test('a page whose browser is not shared any longer closes', async () => {
  await show()
  await press('Open')
  answers['GET /browser-requests/h1/view'] = () => refuse('The sign-in of this page was taken back.', 'denied', 'session_over')
  requests = []
  await wait(700)
  expect(wrapper!.find('.bv').exists()).toBe(false)
  expect(wrapper!.find('.kx-notice').text()).toContain('This page has ended')
})

test('a sign-in that changed elsewhere is explained, and is not tried again', async () => {
  answers['POST /browser-requests/h1/finish'] = () => refuse('The session store refused the session.', 'busy', 'stale_session')
  await show()
  await press('Open')
  await press('Done')
  expect(wrapper!.text()).toContain('was changed or deleted after this page opened')
  expect(button('Try again')).toBeUndefined()
  expect(button('Finish without saving')).toBeTruthy()
})

test('a yes that did not arrive is told, and nothing speaks of a sign-in', async () => {
  requests = [{ ...agent, reason: 'approval', step: { title: 'Place an order', control: 'Place your order', url: 'https://shop.example/checkout', show: [] } }]
  answers['POST /browser-requests/h1/finish'] = () => refuse('The browser did not answer.', 'internal')
  await show()
  await wrapper!.find('.bs-needs button').trigger('click')
  await settle()
  await press('Confirm')
  expect(wrapper!.text()).toContain('The browser did not answer.')
  expect(wrapper!.text()).not.toContain('sign-in was not saved')
  expect(button('Finish without saving')).toBeUndefined()
})

test('a page that nobody sees asks for no pictures', async () => {
  await show()
  await press('Open')
  seenByHost.ref!.value = false
  await wait(600)
  const before = sent('GET /browser-requests/h1/view').length
  await wait(700)
  expect(sent('GET /browser-requests/h1/view')).toHaveLength(before)
  seenByHost.ref!.value = true
  await settle()
  expect(sent('GET /browser-requests/h1/view').length).toBeGreaterThan(before)
})

test('two presses make one browser', async () => {
  requests = []
  browsers = []
  answers['POST /browsers'] = () => ({ browser: { ...shop, start_url: '' } })
  await show()
  await press('New browser')
  await wrapper!.find('form input').setValue('shop.example')
  void wrapper!.find('form').trigger('submit')
  void wrapper!.find('form').trigger('submit')
  await settle()
  expect(sent('POST /browsers')).toHaveLength(1)
})

test('a new browser takes its rules at once, and is made without a sign-in, too', async () => {
  requests = []
  browsers = []
  answers['POST /browsers'] = () => ({ browser: { ...shop, start_url: 'https://shop.example' } })
  await show()
  await press('New browser')
  await field('Website').setValue('https://www.shop.example/login')
  expect(wrapper!.find('.bs-step').exists()).toBe(false)
  await press('More settings')
  await wrapper!.find('[aria-label="Ask before: Place an order or pay"] [role=switch]').trigger('click')
  await press('Only these')
  expect((field('Websites').element as HTMLTextAreaElement).value).toBe('shop.example')
  await field('Website').setValue('other.example')
  expect((field('Websites').element as HTMLTextAreaElement).value).toBe('other.example')
  await field('Websites').setValue('')
  expect(button('Create only').attributes('disabled')).toBeDefined()
  expect(wrapper!.find('.bs-problem').text()).toContain('Add a website')
  await field('Websites').setValue('other.example\n\n google.com ')
  await field('Notes for agents').setValue('My size is M.')
  await press('Create only')
  expect(sent('POST /browsers')).toEqual([{
    start_url: 'other.example', sites: ['other.example', 'google.com'], note: 'My size is M.',
    steps: [{ id: 'order', title: 'Place an order or pay', on: false, pages: ['checkout'], buttons: ['pay now'] }],
  }])
  expect(sent('POST /browser-requests')).toEqual([])
})

test('what the person changes while the settings are saved stays', async () => {
  requests = []
  let done: (body: unknown) => void = () => {}
  answers['PATCH /browsers/b1'] = () => new Promise((resolve) => { done = resolve })
  await show({ route: 'b1/settings' })
  await field('Name').setValue('My shop')
  await wrapper!.find('.bs-settings').trigger('submit')
  await field('Notes for agents').setValue('My size is M.')
  done({ browser: { ...shop, title: 'My shop', start_url: 'https://shop.example', history_days: 7 } })
  await settle()
  expect(field('Name').element.value).toBe('My shop')
  expect(field('Notes for agents').element.value).toBe('My size is M.')
  await wrapper!.find('.bs-settings').trigger('submit')
  await settle()
  expect(sent('PATCH /browsers/b1')[1]).toEqual({ note: 'My size is M.' })
})

test('a late answer of a form that was closed changes nothing in the next one', async () => {
  requests = []
  const late: ((body: unknown) => void)[] = []
  const usual = { steps: [{ id: 'order', title: 'Place an order or pay', on: true, pages: ['checkout'], buttons: ['pay now'] }], checks: [], history_days: 7, sign_in_days: 30, keep_sign_ins: true }
  answers['GET /browser-defaults'] = () => new Promise((resolve) => late.push(resolve))
  await show()
  await press('New browser')
  await wrapper!.find('.kx-drawer [aria-label="Close"]').trigger('click')
  await press('New browser')
  late[1]({ defaults: usual })
  await settle()
  await press('More settings')
  await press('Add a step')
  expect(wrapper!.findAll('.bs-step')).toHaveLength(2)
  late[0]({ defaults: usual })
  await settle()
  expect(wrapper!.findAll('.bs-step')).toHaveLength(2)
})

test('a dialog of the page is answered once', async () => {
  answers['GET /browser-requests/h1/view'] = () => ({ tab: 0, tabs: [{ tab: 0, url: 'https://shop.example', title: 'Shop' }], dialog: { type: 'alert', message: 'Hello' } })
  await show()
  await press('Open')
  void wrapper!.find('.bv-dialog').trigger('submit')
  void wrapper!.find('.bv-dialog').trigger('submit')
  await settle()
  expect(sent('POST /browser-requests/h1/input')).toHaveLength(1)
})

test('a browser goes back to each website, and shows a language that an agent set', async () => {
  requests = []
  answers['GET /browsers/b1'] = () => ({ browser: { ...shop, start_url: 'https://shop.example', sites: ['shop.example'], locale: 'cy-GB', screen: 'phone' } })
  answers['PATCH /browsers/b1'] = (body) => ({ browser: { ...shop, ...body } })
  await show({ route: 'b1/settings' })
  expect(wrapper!.text()).toContain('Welsh')
  expect(wrapper!.text()).toContain('Phone, 390 × 844')
  expect(wrapper!.text()).toContain('Website default')
  await press('Any website')
  await wrapper!.find('.bs-settings').trigger('submit')
  await settle()
  expect(sent('PATCH /browsers/b1')).toEqual([{ sites: [] }])
})

test('a browser that a person may only see has no menu', async () => {
  requests = []
  browsers = [{ ...shop, owner: false, can_use: false, can_manage: false, can_delete: false }]
  await show()
  expect(button('Actions for Shop')).toBeUndefined()
})

test('a person who shares the browser of somebody else reads whose sign-in it is', async () => {
  requests = []
  browsers = [{ ...shop, owner: false }]
  await show({ route: 'b1' })
  await press('Share')
  expect(dialog().text()).toContain('signed in as its owner on shop.example')
})

test('the Share window that did not load can be closed and opened again', async () => {
  const { loadByTagName } = await import('@wippy-fe/proxy')
  requests = []
  vi.mocked(loadByTagName).mockRejectedValueOnce(new Error('offline'))
  await show({ route: 'b1' })
  await press('Share')
  await reply('Choose people')
  expect(wrapper!.text()).toContain('The Share window did not load')
  await press('Dismiss')
  expect(wrapper!.text()).not.toContain('The Share window did not load')
  await press('Share')
  await reply('Choose people')
  expect(wrapper!.find('kickside-share').exists()).toBe(true)
})

test('the settings send only what the person changed', async () => {
  requests = []
  answers['PATCH /browsers/b1'] = (body) => ({ browser: { ...shop, ...body } })
  await show({ route: 'b1/settings' })
  await field('Name').setValue('My shop')
  await wrapper!.find('.bs-settings').trigger('submit')
  await settle()
  expect(sent('PATCH /browsers/b1')).toEqual([{ title: 'My shop' }])
})

test('a history that could not be read again says so, and a long one shows its older pages', async () => {
  requests = []
  runs = Array.from({ length: 200 }, (_, i) => ({ page_id: `r${i}`, started_at: soon, last_at: soon, steps: 1, url: 'https://shop.example/', title: 'Shop', ended: true, session: 'Shop' }))
  const all = runs
  answers['GET /browser-runs'] = (query) => (query.before ? { runs: all.slice(100) } : { runs: all.slice(0, 100), next: 'r99' })
  await show({ route: 'b1' })
  const rows = () => wrapper!.findAll('.bs-run').length
  const first = rows()
  await button('Show older pages').trigger('click')
  await settle()
  expect(sent('GET /browser-runs').at(-1)).toEqual({ browser_id: 'b1', limit: 200, before: 'r99' })
  expect(rows()).toBe(first + 100)
  expect(wrapper!.text()).not.toContain('Show older pages')
  answers['GET /browser-runs'] = () => refuse('The database did not answer.', 'not_ready')
  tell('kickside.browser_sessions.changed')
  await wait(400)
  expect(wrapper!.text()).toContain('The database did not answer.')
})

test('a picture that fails while the person gives the page back does not say that the page has ended', async () => {
  for (const [name, outcome] of [['Done', 'done'], ['Cancel', 'cancelled']]) {
    requests = [{ ...agent, title: 'Shop', browser_id: 'b1' }]
    let fail = () => {}
    let finished = () => {}
    await show({ route: 'request/h1' })
    answers['GET /browser-requests/h1/view'] = () => new Promise((_, reject) => { fail = () => reject({ response: { data: { error: 'Gone', code: 'not_found' } } }) })
    answers['POST /browser-requests/h1/finish'] = () => new Promise((resolve) => { finished = () => { requests = []; resolve({}) } })
    await vi.waitFor(() => expect(sent('GET /browser-requests/h1/view').length).toBeGreaterThan(1))
    await press(name)
    fail()
    await settle()
    finished()
    await settle()
    expect(sent('POST /browser-requests/h1/finish').at(-1)!.outcome).toBe(outcome)
    expect(wrapper!.text()).not.toContain('has ended')
    expect(wrapper!.find('h1').text()).toBe('Shop')
    wrapper!.unmount()
    calls = []
    answers['GET /browser-requests/h1/view'] = () => ({ tab: 0, tabs: [], picture: 'AA==', mime: 'image/jpeg', width: 1280, height: 720 })
  }
})

test('a picture that did not load is told at its step only', async () => {
  runs = [{ run_id: 'r1', title: 'Shop', url: 'https://shop.example', steps: 2, last_at: soon, ended: true }]
  answers['GET /browser-runs/lost'] = () => ({ steps: [{ step: 1, kind: 'open', ok: true, at: soon, has_picture: true, url: 'https://shop.example' }, { step: 2, kind: 'close', ok: true, at: soon, has_picture: true, url: 'https://shop.example' }] })
  answers['GET /browser-runs/lost/pictures/1'] = () => refuse('The picture is not there', 'not_found')
  answers['GET /browser-runs/lost/pictures/2'] = () => ({ picture: 'AA==', mime: 'image/jpeg' })
  await show({ route: 'run/lost' })
  expect(wrapper!.text()).toContain('The picture is not there')
  await press('Next')
  expect(wrapper!.text()).not.toContain('The picture is not there')
})

test('a click lands on the point of the page, and a second finger does nothing', async () => {
  await show({ route: 'request/h1' })
  const img = wrapper!.find('img').element as HTMLElement
  Object.assign(img, { setPointerCapture: () => undefined, getBoundingClientRect: () => ({ left: 0, top: 0, width: 640, height: 360 }) })
  const point = async (type: string, x: number, y: number, isPrimary: boolean) => {
    img.dispatchEvent(Object.assign(new MouseEvent(type, { clientX: x, clientY: y, button: 0, bubbles: true }), { pointerType: 'touch', isPrimary }))
    await settle()
  }
  await point('pointerdown', 320, 180, true)
  await point('pointerdown', 10, 10, false)
  await point('pointerup', 10, 10, false)
  expect(sent('POST /browser-requests/h1/input')).toEqual([])
  await point('pointerup', 320, 180, true)
  expect(sent('POST /browser-requests/h1/input')).toEqual([{ page_id: 'p1', tab: 0, kind: 'click', x: 640, y: 360, button: 'left', count: 1 }])
})

test('the history of a deleted browser is no filter any more', async () => {
  requests = []
  const news = { ...shop, browser_id: 'b2', name: 'News', session: 'News', title: 'News' }
  browsers = [shop, news]
  runs = [{ page_id: 'r1', started_at: soon, last_at: soon, steps: 1, url: 'https://shop.example', title: 'Order', ended: true, session: 'Shop' }]
  await show({ route: 'history' })
  wrapper!.findComponent({ name: 'Select' }).vm.$emit('update:modelValue', 'News')
  await settle()
  expect(wrapper!.findAll('.bs-run')).toHaveLength(0)
  browsers = [shop]
  tell('kickside.browser_sessions.changed')
  await vi.waitFor(() => expect(wrapper!.findAll('.bs-run')).toHaveLength(1), 5000)
})

test('the buttons and the fields of the page are there by name, for a person who does not see the picture', async () => {
  let controls: object[] = [{ ref: 'e1', role: 'textbox', name: 'E-mail', filled: false }, { ref: 'e2', role: 'checkbox', name: 'Stay signed in', checked: true }, { ref: 'e3', role: 'button', name: '' }, { ref: 'e4', role: 'button', name: 'Pay', disabled: true }]
  answers['GET /browser-requests/h1/controls'] = () => ({ controls, more: false })
  await show({ route: 'request/h1' })
  expect(sent('GET /browser-requests/h1/controls')).toEqual([])
  await press('Buttons and fields')
  await vi.waitFor(() => expect(wrapper!.findAll('.bv-control')).toHaveLength(4))
  expect(sent('GET /browser-requests/h1/controls')).toEqual([{ page_id: 'p1', tab: 0 }])
  expect(wrapper!.findAll('.bv-control').map((c) => c.text())).toEqual(['E-mail field', 'Stay signed in checkbox, on', 'No name', 'Pay'])
  expect(wrapper!.findAll('.bv-control')[3].attributes('disabled')).toBeDefined()
  expect(wrapper!.find('.bv-list [role=status]').text()).toBe('4 buttons and fields')
  controls = [{ ref: 'e1', role: 'textbox', name: 'E-mail', filled: true }]
  await wrapper!.findAll('.bv-control')[0].trigger('click')
  await settle()
  expect(sent('POST /browser-requests/h1/input')).toEqual([{ page_id: 'p1', tab: 0, kind: 'press', ref: 'e1' }])
  expect(document.activeElement?.getAttribute('aria-label')).toContain('E-mail. Type here.')
  // The list follows the page after a press, and says so.
  await vi.waitFor(() => expect(wrapper!.find('.bv-list [role=status]').text()).toBe('1 button or field'), 3000)
  expect(wrapper!.find('.bv-control').text()).toBe('E-mail field, filled')
})

test('the person chooses from the open list of the page, and a press beside it only closes it', async () => {
  const plain = answers['GET /browser-requests/h1/view'] as () => object
  let open = true
  answers['GET /browser-requests/h1/view'] = () => ({ ...plain(), ...(open ? { choice: { id: 1, more: false, box: { x: 20, y: 10, width: 120, height: 30 }, options: [{ index: 0, name: 'Austria', selected: true }, { index: 1, name: 'Belgium', disabled: true }, { index: 3, name: 'Canada' }] } } : {}) })
  answers['POST /browser-requests/h1/input'] = (body: unknown) => {
    open = (body as { kind: string }).kind !== 'choose'
    return {}
  }
  const list = () => wrapper!.find<HTMLSelectElement>('.bv-choice')
  const last = () => (sent('POST /browser-requests/h1/input') as object[]).at(-1)
  await show({ route: 'request/h1' })
  await vi.waitFor(() => expect(list().exists()).toBe(true))
  expect(list().findAll('option').map((o) => [o.text(), o.attributes('disabled') !== undefined])).toEqual([['Austria', false], ['Belgium', true], ['Canada', false]])
  expect(list().element.selectedIndex).toBe(0)
  // The arrows walk, Enter chooses.
  await list().trigger('keydown', { key: 'ArrowDown' })
  await list().setValue(3)
  expect(sent('POST /browser-requests/h1/input')).toEqual([])
  await list().trigger('keydown', { key: 'Enter' })
  await settle()
  expect(last()).toEqual({ page_id: 'p1', tab: 0, kind: 'choose', index: 3 })
  expect(list().exists()).toBe(false)
  open = true
  await vi.waitFor(() => expect(list().exists()).toBe(true), 3000)
  await list().setValue(3)
  await settle()
  expect(sent('POST /browser-requests/h1/input')).toHaveLength(2)
  open = true
  await vi.waitFor(() => expect(list().exists()).toBe(true), 3000)
  await list().trigger('keydown', { key: 'Escape' })
  await settle()
  expect(last()).toEqual({ page_id: 'p1', tab: 0, kind: 'choose' })
})

test('the person chooses a date with the calendar of their own device', async () => {
  const plain = answers['GET /browser-requests/h1/view'] as () => object
  let open = true
  answers['GET /browser-requests/h1/view'] = () => ({ ...plain(), ...(open ? { choice: { id: 1, box: { x: 20, y: 10, width: 120, height: 30 }, field: { type: 'date', value: '2026-05-01', min: '2026-01-01' } } } : {}) })
  answers['POST /browser-requests/h1/input'] = (body: unknown) => {
    open = (body as { kind: string }).kind !== 'choose'
    return {}
  }
  const field = () => wrapper!.find<HTMLInputElement>('.bv-field input')
  const last = () => (sent('POST /browser-requests/h1/input') as object[]).at(-1)
  await show({ route: 'request/h1' })
  await vi.waitFor(() => expect(field().exists()).toBe(true))
  expect([field().attributes('type'), field().attributes('min'), field().attributes('aria-label'), field().element.value]).toEqual(['date', '2026-01-01', 'Date', '2026-05-01'])
  await field().setValue('2026-12-31')
  await wrapper!.find('.bv-field').trigger('submit')
  await settle()
  expect(last()).toEqual({ page_id: 'p1', tab: 0, kind: 'choose', value: '2026-12-31' })
  expect(field().exists()).toBe(false)
  open = true
  await vi.waitFor(() => expect(field().exists()).toBe(true), 3000)
  await field().trigger('keydown', { key: 'Escape' })
  await settle()
  expect(last()).toEqual({ page_id: 'p1', tab: 0, kind: 'choose' })
})

test('the person gives a file of their device to the page, in parts', async () => {
  const plain = answers['GET /browser-requests/h1/view'] as () => object
  let open = true
  answers['GET /browser-requests/h1/view'] = () => ({ ...plain(), ...(open ? { choice: { id: 1, file: { multiple: false, accept: '.pdf' } } } : {}) })
  answers['POST /browser-requests/h1/attach'] = (body: unknown) => ({ bytes: (body as { offset: number }).offset })
  answers['POST /browser-requests/h1/input'] = () => {
    open = false
    return {}
  }
  await show({ route: 'request/h1' })
  const input = () => wrapper!.find<HTMLInputElement>('.bv-files input')
  const pick = async (file: File) => {
    Object.defineProperty(input().element, 'files', { value: [file], configurable: true })
    await input().trigger('change')
  }
  await vi.waitFor(() => expect(input().exists()).toBe(true))
  expect(input().attributes('accept')).toBe('.pdf')
  const button = () => wrapper!.find('.bv-files button[type=submit]')
  expect(button().attributes('disabled')).toBeDefined()
  await pick(new File([new Uint8Array(21 * 1024 * 1024)], 'huge.pdf'))
  expect(wrapper!.find('.bv-files').text()).toContain('at most 20 MB')
  expect(button().attributes('disabled')).toBeDefined()
  await pick(new File(['a'.repeat(1024 * 1024), 'end'], 'bill.pdf', { type: 'application/pdf' }))
  await wrapper!.find('.bv-files').trigger('submit')
  await vi.waitFor(() => expect(sent('POST /browser-requests/h1/input')).toEqual([{ page_id: 'p1', tab: 0, kind: 'choose', attached: true }]), 3000)
  const parts = sent('POST /browser-requests/h1/attach') as { file: string, mime: string, data: string, offset: number, selection: string }[]
  expect(new Set(parts.map((p) => p.selection)).size).toBe(1)
  expect(parts.map((p) => [p.file, p.mime, p.offset, atob(p.data).length])).toEqual([['bill.pdf', 'application/pdf', 0, 1024 * 1024], ['bill.pdf', 'application/pdf', 1024 * 1024, 3]])
})

test('a page to sign in has its links in the list', async () => {
  answers['GET /browser-requests/h1/controls'] = () => ({ controls: [{ ref: 'e1', role: 'button', name: 'Sign in' }, { ref: 'e2', role: 'link', name: 'Forgot your password?' }], more: false })
  await show({ route: 'request/h1' })
  await press('Buttons and fields')
  await vi.waitFor(() => expect(wrapper!.find('.bv-list [role=status]').text()).toBe('2 buttons, fields and links'))
  expect(wrapper!.findAll('.bv-control').map((c) => c.text())).toEqual(['Sign in', 'Forgot your password? link'])
  await wrapper!.findAll('.bv-control')[1].trigger('click')
  await settle()
  expect(sent('POST /browser-requests/h1/input')).toEqual([{ page_id: 'p1', tab: 0, kind: 'press', ref: 'e2' }])
})

test('an open choice keeps its files when its place moves, and the keyboard leaves a page whose sign-in is stale', async () => {
  const plain = answers['GET /browser-requests/h1/view'] as () => object
  let y = 10
  answers['GET /browser-requests/h1/view'] = () => ({ ...plain(), choice: { id: 4, box: { x: 20, y, width: 120, height: 30 }, file: { multiple: false } } })
  await show({ route: 'request/h1' })
  await vi.waitFor(() => expect(wrapper!.find('.bv-files input').exists()).toBe(true))
  const first = wrapper!.find('.bv-files').element
  y = 60
  await vi.waitFor(() => expect(sent('GET /browser-requests/h1/view').length).toBeGreaterThan(2), 5000)
  expect(wrapper!.find('.bv-files').element).toBe(first)
  const left = vi.spyOn(wrapper!.find('.bv-bar button').element as HTMLElement, 'focus')
  await wrapper!.find('.bv-keys').trigger('keydown', { key: 'F6' })
  expect(left).toHaveBeenCalled()
})

test('the person reads what became of their answer, on the page and on a card', async () => {
  requests = [{ ...agent, browser_id: 'b1', reason: 'approval', message: '', step: order }]
  await show({ route: 'request/h1' })
  // The app gives the address back.
  navigate.mockImplementation((_, { path }) => { hostProps.value = { route: path } })
  await press('Confirm')
  navigate.mockReset()
  expect(wrapper!.find('.kx-notice.success').text()).toContain('Confirmed.')
  wrapper!.unmount()
  await show({ dataMeta: JSON.stringify(agent) })
  await press('Decline')
  expect(wrapper!.text()).toContain('Declined. Nothing was done.')
  wrapper!.unmount()
  requests = []
  for (const [outcome, says] of [['done', 'You answered this already.'], ['expired', 'The time for this is over.'], [undefined, 'no longer waits for you']]) {
    answers['POST /browser-requests/h1/tidy'] = () => ({ over: true, outcome })
    await show({ dataMeta: JSON.stringify(agent) })
    expect(wrapper!.text()).toContain(says)
    wrapper!.unmount()
  }
})

test('an own sign-in says what to do, and what was saved', async () => {
  requests = [{ ...agent, browser_id: 'b1', own: true, message: '' }]
  await show({ route: 'request/h1' })
  expect(wrapper!.text()).toContain('press Done when the website knows you')
  await press('Page before')
  expect(sent('POST /browser-requests/h1/input').at(-1)).toMatchObject({ kind: 'back' })
  await press('Done')
  expect(wrapper!.find('.kx-notice.success').text()).toContain('The sign-in is saved.')
})

test('a page that a workflow waits for has no way to get more time', async () => {
  requests = [{ ...agent, can_extend: false }]
  await show({ route: 'request/h1' })
  expect(button('Done')).toBeDefined()
  expect(button('More time')).toBeUndefined()
})

test('settings that are not saved are kept until the person says so', async () => {
  requests = []
  await show({ route: 'b1/settings' })
  await field('Name').setValue('')
  expect(wrapper!.find('.bs-settings footer').text()).toContain('Give the browser a name.')
  expect(button('Save').attributes('disabled')).toBeDefined()
  await field('Name').setValue('My shop')
  await press('Back')
  expect(dialog().text()).toContain('is not saved')
  await reply('Cancel')
  expect((field('Name').element as HTMLInputElement).value).toBe('My shop')
  await press('Discard')
  expect((field('Name').element as HTMLInputElement).value).toBe('Shop')
  await field('Name').setValue('My shop')
  await press('Back')
  await reply('Leave')
  expect(wrapper!.find('.bs-table').exists()).toBe(true)
  await press('Actions for Shop')
  await pick('Settings')
  await press('Back')
  expect(dialog().exists()).toBe(false)
})

test('settings that are saved say so, and a protected step that was removed comes back', async () => {
  requests = []
  answers['PATCH /browsers/b1'] = (body) => ({ browser: { ...shop, ...body } })
  await show({ route: 'b1/settings' })
  await press('Bring back “Place an order or pay”')
  await wrapper!.find('.bs-settings').trigger('submit')
  await settle()
  expect(sent('PATCH /browsers/b1')[0].steps).toHaveLength(1)
  expect(wrapper!.find('.bs-settings footer').text()).toContain('Saved')
})

test('the history says how a run went, and the name of a browser finds its runs', async () => {
  requests = []
  const run = { started_at: soon, last_at: soon, steps: 2, url: 'https://shop.example/', title: 'Order', ended: true, session: 'Shop' }
  runs = [{ ...run, page_id: 'r1', result: 'refused', source: 'workflow' }, { ...run, page_id: 'r2', result: 'failed' }, { ...run, page_id: 'r3' }]
  await show({ route: 'history' })
  expect(wrapper!.findAll('.bs-run').map((r) => r.find('.kx-pill').exists() && r.find('.kx-pill').text())).toEqual(['Not confirmed', 'Ended with a problem', false])
  expect(wrapper!.find('.bs-run').text()).toContain('Workflow')
  expect(wrapper!.text()).toContain('Kept for 7 days')
  await wrapper!.find('.bs-search input').setValue('shop')
  await settle()
  expect(wrapper!.findAll('.bs-run')).toHaveLength(3)
  wrapper!.findComponent({ name: 'Select' }).vm.$emit('update:modelValue', 'Shop')
  await settle()
  expect(sent('GET /browser-runs').at(-1)).toMatchObject({ browser_id: 'b1' })
})

test('a step without a picture says which page it shows', async () => {
  requests = []
  const one = { at: '2026-01-01T00:00:00Z', kind: 'tool', name: 'browser_snapshot', ok: true }
  answers['GET /browser-runs/r1'] = () => ({ steps: [{ ...one, step: 1, has_picture: true }, { ...one, step: 2, has_picture: false }] })
  answers['GET /browser-runs/r1/pictures/1'] = () => ({ picture: 'AA==', mime: 'image/jpeg' })
  await show({ route: 'run/r1' })
  expect(wrapper!.text()).not.toContain('This step has no picture')
  await press('Next')
  expect(wrapper!.text()).toContain('This step has no picture. This is the page after step 1.')
  await press('Enlarge')
  expect(wrapper!.find('.bv-frame.is-large').exists()).toBe(true)
})

test('the page says who shares a browser, and with how many it is shared', async () => {
  requests = []
  answers['POST /principals/resolve'] = () => ({ principals: [{ id: 'ann', label: 'Ann' }] })
  answers['GET /component-access/grants/b1'] = () => ({ owner: 'me', access: [{ subject_id: 'me', owner: true }, { subject_id: 'ann' }, { subject_id: 'team', subject_type: 'group' }] })
  await show({ route: 'b1' })
  expect(button('Shared with 2')).toBeDefined()
  wrapper!.unmount()
  browsers = [{ ...shop, owner: false, owner_id: 'ann', can_manage: false }]
  await show({ route: 'b1' })
  expect(wrapper!.text()).toContain('Shared by Ann. Your agents can use it.')
})

test('a finger on the page opens no keyboard, and the button does', async () => {
  vi.stubGlobal('matchMedia', () => ({ matches: true, addEventListener() {}, removeEventListener() {} }))
  await show({ route: 'request/h1' })
  vi.stubGlobal('matchMedia', () => ({ matches: false, addEventListener() {}, removeEventListener() {} }))
  const picture = wrapper!.find<HTMLImageElement>('.bv-picture')
  picture.element.getBoundingClientRect = () => ({ left: 0, top: 0, width: 1280, height: 720 }) as DOMRect
  picture.element.setPointerCapture = () => {}
  picture.element.dispatchEvent(Object.assign(new MouseEvent('pointerdown', { bubbles: true, clientX: 5, clientY: 5 }), { isPrimary: true, pointerType: 'touch', pointerId: 1 }))
  await settle()
  expect(document.activeElement).not.toBe(wrapper!.find('.bv-keys').element)
  await press('Keyboard')
  expect(document.activeElement).toBe(wrapper!.find('.bv-keys').element)
})

test('the keyboard reaches each button of a new browser, and comes back after Escape', async () => {
  await show()
  const opener = button('New browser')
  opener.element.focus()
  await press('New browser')
  await wrapper!.find('input[placeholder="shop.example"]').setValue('shop.example')
  await settle()
  const active = () => wrapper!.findAll('button, input').find((e) => e.element === document.activeElement)
  const reached: string[] = []
  for (let i = 0; i < 8; i++) {
    await active()!.trigger('keydown', { key: 'Tab' })
    reached.push(active()!.text())
  }
  // The panel gives the keyboard to each of its buttons, and a hidden one would keep it.
  expect(wrapper!.find('.kx-drawer button[hidden]').exists()).toBe(false)
  expect(reached).toContain('Create only')
  expect(reached).toContain('Create and sign in')
  await active()!.trigger('keydown', { key: 'Escape' })
  await settle()
  expect(document.activeElement).toBe(opener.element)
})
