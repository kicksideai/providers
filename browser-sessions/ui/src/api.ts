// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// The functions of the server. Each failure has the message of the server and its code.
import { api } from '@wippy-fe/proxy'
import { errMsg } from '@kickside/ui-kit/errMsg'
import type { Browser, BrowserInput, Control, Defaults, Handoff, Input, Run, Step, View } from './types.ts'

const BROWSERS = '/api/v1/browsers'
const RUNS = '/api/v1/browser-runs'
const REQUESTS = '/api/v1/browser-requests'

export class ServerError extends Error {
  constructor(message: string, readonly code: string, readonly reason: string, readonly limit = '') {
    super(message)
  }
}

interface Failure { code?: string, reason?: string, limit?: string }

async function call<T>(send: Promise<{ data: unknown }>): Promise<T> {
  try {
    return (await send).data as T
  } catch (cause) {
    const response = (cause as { response?: { data?: Failure } })?.response
    const data = response?.data
    throw new ServerError(response ? errMsg(cause, 'The server did not answer.') : 'The server did not answer.', data?.code || 'offline', data?.reason || '', data?.limit || '')
  }
}

const get = <T>(path: string, params?: object) => call<T>(api.get(path, { params }))
const post = <T>(path: string, body: object) => call<T>(api.post(path, body))
const remove = <T>(path: string) => call<T>(api.delete(path))
const act = <T>(h: Handoff, what: string, body: object = {}) => post<T>(`${REQUESTS}/${h.handoff_id}/${what}`, { page_id: h.page_id, ...body })

export const listBrowsers = async () => (await get<{ browsers: Browser[] }>(BROWSERS)).browsers
export const getBrowser = async (id: string) => (await get<{ browser: Browser }>(`${BROWSERS}/${id}`)).browser
export const getDefaults = async () => (await get<{ defaults: Defaults }>('/api/v1/browser-defaults')).defaults
export const createBrowser = async (one: BrowserInput) => (await post<{ browser: Browser }>(BROWSERS, one)).browser
export const updateBrowser = async (id: string, one: BrowserInput) => (await call<{ browser: Browser }>(api.patch(`${BROWSERS}/${id}`, one))).browser
export const deleteBrowser = (id: string) => remove<object>(`${BROWSERS}/${id}`)
export const signOut = (id: string) => remove<{ deleted: boolean }>(`${BROWSERS}/${id}/sign-in`)

export const listRequests = async () => (await get<{ requests: Handoff[] }>(REQUESTS)).requests
// With fresh, the website does not know the person yet. The old sign-in stays until the new one is saved.
export const start = async (browser_id: string, fresh = false) => (await post<{ request: Handoff }>(REQUESTS, { browser_id, fresh: fresh || undefined })).request
export const view = (h: Handoff, tab?: number) => get<View>(`${REQUESTS}/${h.handoff_id}/view`, { page_id: h.page_id, tab })
export const listControls = (h: Handoff, tab?: number) => get<{ controls: Control[], more: boolean }>(`${REQUESTS}/${h.handoff_id}/controls`, { page_id: h.page_id, tab })
export const input = (h: Handoff, one: Input, tab?: number) => act<object>(h, 'input', { tab, ...one })
// One part of a file has at most this many bytes.
const PART = 1024 * 1024
const base64 = (part: Blob) => new Promise<string>((resolve, reject) => {
  const reader = new FileReader()
  reader.onload = () => resolve(String(reader.result).replace(/^[^,]*,?/, ''))
  reader.onerror = () => reject(new Error('The file cannot be read.'))
  reader.readAsDataURL(part)
})
export async function attach(h: Handoff, file: File, selection: string, told: (bytes: number) => void) {
  for (let offset = 0; offset === 0 || offset < file.size; offset += PART) {
    const data = await base64(file.slice(offset, offset + PART))
    told((await act<{ bytes: number }>(h, 'attach', { file: file.name, mime: file.type.split(';')[0] || undefined, data, offset, selection })).bytes)
  }
}
export const extend = (h: Handoff) => act<{ expires_at: string }>(h, 'extend')
export const finish = (h: Handoff, outcome: 'done' | 'cancelled', save: boolean) => act<{ session?: string }>(h, 'finish', { outcome, save_session: save })
export const tidy = (h: Handoff) => act<{ over: boolean, other?: boolean, outcome?: string }>(h, 'tidy', { person: h.person, browser_id: h.browser_id })

// The icons are by site.
export const MOST_RUNS = 200
export const listRuns = (browser_id?: string, before?: string) => get<{ runs: Run[], icons?: Record<string, string>, next?: string }>(RUNS, { browser_id, limit: MOST_RUNS, before })
// actor is there for the run of another person.
export const runSteps = (id: string) => get<{ steps: Step[], can_delete?: boolean, actor?: string }>(`${RUNS}/${id}`)
export const runPicture = async (id: string, step: number) => {
  const p = await get<{ picture: string, mime: string }>(`${RUNS}/${id}/pictures/${step}`)
  return `data:${p.mime};base64,${p.picture}`
}
export const deleteRun = (id: string) => remove<{ deleted: boolean }>(`${RUNS}/${id}`)

// sharedWith counts the people and the groups who have access beside the owner. A server that does not answer costs only the number.
export async function sharedWith(id: string): Promise<number> {
  try {
    const { data } = await api.get(`/api/v1/component-access/grants/${id}`) as { data: { access?: { subject_id: string, owner?: boolean }[], owner?: string } }
    return (data.access || []).filter((one) => !one.owner && one.subject_id !== data.owner).length
  } catch {
    return 0
  }
}

// names finds the names of people in the directory of the app. A person whom nobody finds has none.
export async function names(ids: string[]): Promise<Record<string, string>> {
  try {
    const { data } = await api.post('/api/v1/principals/resolve', { refs: ids.map((id) => ({ type: 'user', id })) }) as { data: { principals?: { id: string, label: string }[] } }
    return Object.fromEntries((data.principals || []).map((p) => [p.id, p.label]))
  } catch {
    return {}
  }
}
