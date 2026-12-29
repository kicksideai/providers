// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import type { ServerError } from './api.ts'
import type { Browser, End, Handoff, Reason, Run, Step } from './types.ts'

const TITLES: Record<Reason, string> = {
  challenge: 'A website asks for a person',
  sign_in: 'Sign in',
  approval: 'Your approval is needed',
  other: 'An agent needs you',
}

// The words of a page often have the label, too, such as "Total" in "Total: $45.10".
const shownOf = (one: { label: string, text: string }) => (one.text.toLowerCase().includes(one.label.toLowerCase()) ? one.text : `${one.label}: ${one.text}`)

// What the page says about a step stands beside its title.
export function saidOf(h: Handoff) {
  if (!h.step) return h.message
  const wants = h.step.control ? `The agent wants to press “${h.step.control}”` : 'The agent wants to send a request'
  return h.step.show.map(shownOf).join(', ') || wants
}
export const titleOf = (h: Handoff) => (h.step ? `Confirm: ${h.step.title}` : h.own ? `Sign in to ${h.title || h.session || 'a website'}` : TITLES[h.reason] ?? TITLES.other)

// What became of a request, for the person who answered it. own is for a page that the person opened.
export function endOf(end: End, own = false): string {
  if (end === 'confirmed') return 'Confirmed. The agent goes on.'
  if (end === 'declined') return 'Declined. Nothing was done.'
  if (end === 'saved') return own ? 'The sign-in is saved. Ask for what you need in a chat, and an agent uses this browser.' : 'The sign-in is saved, and the agent goes on.'
  if (end === 'done') return own ? 'The page is closed. No sign-in was saved.' : 'Thank you. The agent goes on.'
  if (end === 'cancelled') return own ? 'The page is closed. No sign-in was saved.' : 'Cancelled. The agent was told that you did not do it.'
  return 'This page has ended. Open the browser again if you still need it.'
}

// The end of a request that this card did not see: answered at another device, or over.
const GONE: Record<string, string> = { done: 'You answered this already.', cancelled: 'You declined this already.', expired: 'The time for this is over. The agent was told that nobody answered.', page_ended: 'The page was closed before anybody answered.' }
export const goneOf = (outcome: string | undefined) => GONE[outcome || ''] ?? 'This page no longer waits for you.'

// How a run went, when something went wrong.
const RESULTS: Record<string, { severity: 'danger' | 'warn', label: string }> = {
  failed: { severity: 'danger', label: 'Ended with a problem' }, refused: { severity: 'warn', label: 'Not confirmed' },
  cancelled: { severity: 'warn', label: 'Cancelled' }, expired: { severity: 'warn', label: 'Nobody answered' },
}
export const resultOf = (r: Run) => RESULTS[r.result || '']

// The time that is left, in words.
export function left(expires: string, now: number): string {
  const seconds = Math.max(0, Math.round((Date.parse(expires) - now) / 1000))
  if (seconds < 60) return `${seconds} s left`
  return `${Math.ceil(seconds / 60)} min left`
}

export const day = (iso: string) => new Date(iso).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' })

export const time = (iso: string) => new Date(iso).toLocaleString(undefined, { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' })

// The site and the path of an address, without its parameters.
export const place = (url: string | undefined) => (url || '').replace(/^https?:\/\/(www\.)?/, '').replace(/[?#].*$/, '').replace(/\/$/, '')

export const siteOf = (url: string) => place(url).split('/')[0]

const TOOLS: Record<string, (a: Record<string, unknown>) => string> = {
  browser_snapshot: () => 'Read the page',
  browser_navigate: (a) => `Went to ${place(String(a.url || ''))}`,
  browser_navigate_back: () => 'Went back',
  browser_click: (a) => `Clicked ${element(a)}`,
  browser_type: (a) => `Typed “${String(a.text ?? '')}”`,
  browser_press_key: (a) => `Pressed ${String(a.key ?? 'a key')}`,
  browser_select_option: (a) => `Chose ${[a.values].flat().join(', ') || 'an option'}`,
  browser_hover: (a) => `Pointed at ${element(a)}`,
  browser_wait_for: () => 'Waited for the page',
  browser_take_screenshot: () => 'Took a picture',
}

// The functions of the browser that say what they do. The others show their own name.
const first = (args: unknown[]) => `“${String(args[0] ?? '')}”`
const FUNCTIONS: Record<string, (args: unknown[]) => string> = {
  goto: (args) => `Went to ${place(String(args[0] ?? ''))}`,
  click: (args) => (args.length && typeof args[0] === 'string' ? `Clicked ${first(args)}` : 'Clicked on the page'),
  fill: (args) => `Filled in ${first(args)}`,
  press: (args) => `Pressed ${String(args[1] ?? args[0] ?? 'a key')}`,
  title: () => 'Read the title', url: () => 'Read the address', innerText: () => 'Read the text', textContent: () => 'Read the text', content: () => 'Read the page',
  screenshot: () => 'Took a picture', reload: () => 'Loaded the page again', goBack: () => 'Went back',
}

// One call of a tool or of a function, in words.
function callTitle(name: string, input: unknown): string {
  if (name.includes('.')) return FUNCTIONS[name.split('.').at(-1) ?? '']?.(Array.isArray(input) ? input : []) ?? name
  return TOOLS[name]?.((input ?? {}) as Record<string, unknown>) ?? (name || 'A step').replace(/^browser_/, '').replace(/_/g, ' ')
}

function parsed(text: string | undefined): unknown {
  try {
    return JSON.parse(text || 'null')
  } catch {
    // A long input is cut, so it is no JSON any more.
    return null
  }
}

// The calls of a step that did several at once, in words. A list that was too long to keep has none.
export function callsOf(s: Step): string[] {
  const list = s.kind === 'steps' ? parsed(s.detail) : null
  if (!Array.isArray(list)) return []
  return list.map((one: { tool?: string, fn?: string, args?: unknown }) => callTitle(one.tool || one.fn || '', one.args))
}

function element(a: Record<string, unknown>): string {
  const first = [a.selectors].flat()[0] as { role?: string, text?: string } | undefined
  const name = a.element || first?.text || first?.role
  return name ? `“${String(name)}”` : 'on the page'
}

// What became of a step that waited for the yes of the person.
const ANSWERS: Record<string, (who: string) => string> = { pressed: (who) => `${who} confirmed, and it was done`, allowed: (who) => `${who} confirmed it for one time`, by_person: (who) => `${who} did it by hand`, refused: (who) => `${who} did not confirm`, gone: (who) => `${who} confirmed, but the button was gone` }

const ENDS: Record<string, (who: string) => string> = { done: (who) => `${who} gave the page back`, cancelled: (who) => `${who} cancelled`, expired: () => 'Nobody took the page in time' }

// Why a page ended that nobody closed. Any other reason is a failure of its browser.
const CLOSES: Record<string, string> = { idle: 'Closed after a time without use', time_limit: 'Closed at the end of its time', service_stop: 'Ended with a stop of the app', lost: 'Ended with a sudden stop of the app', closed: 'Closed the page' }

// What a step did, in words. A step that has no words yet shows its own name. who is the name of another person whose run it is.
export function stepTitle(s: Step, who = ''): string {
  const person = who || 'You'
  if (s.kind === 'open') return `Opened ${place(s.url || s.detail)}`
  if (s.kind === 'close') return CLOSES[s.name || ''] ?? (s.name ? 'The page ended' : 'Closed the page')
  if (s.kind === 'handoff_ended' && s.detail && ANSWERS[s.detail]) return ANSWERS[s.detail](person)
  if (s.kind === 'handoff') return `Asked ${who || 'you'}${s.detail ? `: ${s.detail}` : ' for help'}`
  if (s.kind === 'handoff_ended') return ENDS[s.name || '']?.(person) ?? 'The page ended'
  if (s.kind === 'steps') {
    const calls = callsOf(s)
    return calls.length ? `${calls[0]}${calls.length > 1 ? `, and ${calls.length - 1} more` : ''}` : 'Did several steps'
  }
  const input = parsed(s.detail)
  return callTitle(s.name || '', s.kind === 'call' ? (input as { args?: unknown } | null)?.args : input)
}

export function stateOf(b: Browser): { severity: 'warn' | 'success' | 'secondary', label: string } {
  if (b.waiting) return { severity: 'warn', label: 'Waits for you' }
  return b.signed_in ? { severity: 'success', label: 'Signed in' } : { severity: 'secondary', label: 'Not signed in' }
}

// A run without an end goes on. One that had no step for a long time was cut off, for example by a restart. A run that waits for a person has none, either.
const CUT_OFF_MS = 10 * 60_000
export const goesOn = (r: Pick<Run, 'ended' | 'last_at'>, waits = false) => !r.ended && (waits || Date.now() - Date.parse(r.last_at) < CUT_OFF_MS)

const relative = new Intl.RelativeTimeFormat(undefined, { numeric: 'auto' })

// The time since a moment, in words.
export function ago(iso: string, now: number): string {
  const seconds = Math.min(0, Math.round((Date.parse(iso) - now) / 1000))
  if (seconds > -60) return 'just now'
  if (seconds > -3600) return relative.format(Math.round(seconds / 60), 'minute')
  if (seconds > -86400) return relative.format(Math.round(seconds / 3600), 'hour')
  return relative.format(Math.round(seconds / 86400), 'day')
}

// The handoff of an inbox card, from the metadata of the card.
export function ofCard(meta: string | undefined): Handoff | null {
  if (!meta) return null
  try {
    const m = JSON.parse(meta) as Partial<Handoff>
    if (typeof m.page_id !== 'string' || typeof m.handoff_id !== 'string' || typeof m.expires_at !== 'string') return null
    return { page_id: m.page_id, handoff_id: m.handoff_id, expires_at: m.expires_at, reason: 'other', message: '', own: false, person: m.person, browser_id: m.browser_id }
  } catch {
    return null
  }
}

// The limits that count open pages: all of them, or those of one browser.
const PLACES = new Set(['total', 'browser', 'containers'])

// What a refusal of the browser means for the person. The other messages of the server stay as they are.
export function explain(e: ServerError): string {
  if (e.reason === 'installing') return 'The browser is being installed. This takes a few minutes the first time. Try again soon.'
  if (e.reason === 'stale_session') return 'The sign-in of this browser was changed or deleted after this page opened. Finish without saving, and sign in again if you need to.'
  if (e.reason === 'session_in_use') return 'This sign-in is in use now, by an agent or by a person who shares it. Try again when they are done.'
  if (e.limit === 'user') return 'You already have a page open. Give it back or wait until your agent is done, then try again.'
  if (PLACES.has(e.limit)) return 'All browser pages are in use. Try again in a few minutes.'
  if (e.code === 'host_not_allowed') return 'This website is not allowed yet. An administrator adds it under System, Settings, Browsers, in Allowed pages.'
  if (e.code === 'turned_off') return 'No browser is turned on. An administrator turns one on under System, Settings, Browsers.'
  if (e.code === 'load_failed') return `The website did not open. Check the address, or try again later. (${e.message})`
  return e.message
}
