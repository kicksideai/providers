// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// The settings of a browser as a form has them, and what the server gets of them.
import type { Browser, BrowserInput, ProtectedStep } from './types.ts'

// -1 leaves the days to the settings of the app.
export const AS_APP = -1
// The choice of a list that leaves a value to the app or to the website. The server has an empty text for it.
export const USUAL = 'usual'

export interface Fields {
  title: string
  start_url: string
  // With limited, the browser shows only the websites of sites.
  limited: boolean
  sites: string[]
  steps: ProtectedStep[]
  note: string
  sign_in_days: number
  keep_sign_in: string
  history_days: number
  ask_in_inbox: boolean
  screen: string
  theme: string
  locale: string
  timezone: string
}

export const filled = (list: string[]) => list.map((line) => line.trim()).filter(Boolean)

export function fieldsOf(b: Partial<Browser>): Fields {
  return {
    title: b.title ?? '', start_url: b.start_url ?? '', limited: !!b.sites?.length, sites: b.sites ?? [], steps: b.steps ?? [], note: b.note ?? '',
    sign_in_days: b.sign_in_days ?? AS_APP, keep_sign_in: b.keep_sign_in || USUAL, history_days: b.history_days ?? AS_APP, ask_in_inbox: b.ask_in_inbox !== false,
    screen: b.screen || USUAL, theme: b.theme || USUAL, locale: b.locale || USUAL, timezone: b.timezone || USUAL,
  }
}

const chosen = (value: string) => (value === USUAL ? '' : value)

export function inputOf({ limited, ...f }: Fields): BrowserInput {
  return {
    ...f, title: f.title.trim(), start_url: f.start_url.trim(), note: f.note.trim(), sites: limited ? filled(f.sites) : [],
    keep_sign_in: chosen(f.keep_sign_in), screen: chosen(f.screen), theme: chosen(f.theme), locale: chosen(f.locale), timezone: chosen(f.timezone),
    steps: f.steps.map((s) => ({ ...s, pages: filled(s.pages), buttons: filled(s.buttons) })),
  }
}

// changes has only what the person changed, so the rest keeps what another person or an agent set in the meantime.
export function changes(before: Fields, now: Fields): BrowserInput {
  const old = inputOf(before) as Record<string, unknown>
  return Object.fromEntries(Object.entries(inputOf(now)).filter(([field, value]) => JSON.stringify(value) !== JSON.stringify(old[field])))
}

// A browser that shows only some websites needs at least one.
export const complete = (f: Fields) => !f.limited || filled(f.sites).length > 0

// missing tells what the form still needs before it can be saved. A new browser gets the name of its website.
export function missing(f: Fields, adding = false): string {
  if (adding && !f.start_url.trim()) return ''
  if (!adding && !f.title.trim()) return 'Give the browser a name.'
  if (!complete(f)) return 'Add a website, or let agents open any website.'
  if (f.steps.some((s) => !s.title.trim())) return 'Give each step a name.'
  const empty = f.steps.find((s) => !filled(s.pages).length && !filled(s.buttons).length)
  return empty ? `Name the buttons or the pages of “${empty.title.trim()}”.` : ''
}

// siteOf gives the website of an address that a person typed: shop.example for https://www.shop.example/cart.
export function siteOf(address: string): string {
  const text = address.trim()
  if (!text) return ''
  try {
    return new URL(/^[a-z][\w+.-]*:\/\//i.test(text) ? text : `https://${text}`).host.replace(/^www\./, '')
  } catch {
    return ''
  }
}
