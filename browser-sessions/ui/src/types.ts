// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
export interface ComponentProps {
  route?: string
  dataMeta?: string
  componentId?: string
  content?: string
}

export type ComponentEvents = { navigate: { path: string } }

// What a person does with a browser from its menu.
export type Action = 'open' | 'sign-in-again' | 'share' | 'settings' | 'sign-out' | 'delete'

export type Reason = 'challenge' | 'sign_in' | 'approval' | 'other'

// A step that waits for the yes of the person, with what the page says about it.
export interface WaitingStep {
  title: string
  control: string
  url: string
  show: { label: string, text: string }[]
}

export interface ProtectedStep {
  id: string
  title: string
  on: boolean
  pages: string[]
  buttons: string[]
  check?: string
}

export interface Check { id: string, title: string }

export interface Handoff {
  page_id: string
  handoff_id: string
  reason: Reason
  message: string
  expires_at: string
  session?: string
  own: boolean
  title?: string
  browser_id?: string
  person?: string
  step?: WaitingStep
  // False when a workflow waits for the page. A workflow has its own time.
  can_extend?: boolean
}

// What became of a request: the answer of the person, or the end of its page without one.
export type End = 'confirmed' | 'declined' | 'done' | 'saved' | 'cancelled' | 'ended'

export interface Browser {
  browser_id: string
  name: string
  // The value that an agent gives to open a page in this browser.
  session: string
  title: string
  site: string
  // A picture as a data address, when the site has one.
  icon?: string
  // The last page that an agent saw in it, as a step of its run.
  preview?: { run_id: string, step: number, url: string, title: string }
  owner: boolean
  // The owner, for the others.
  owner_id?: string
  can_use: boolean
  can_manage: boolean
  can_delete: boolean
  signed_in: boolean
  waiting?: boolean
  saved_at?: string
  expires_at?: string
  last_used_at?: string
  start_url?: string
  history_days?: number
  sign_in_days?: number
  keep_sign_in?: string
  ask_in_inbox?: boolean
  steps?: ProtectedStep[]
  checks?: Check[]
  // How its pages open. An empty value is the usual way, and without sites it shows each website.
  screen?: string
  theme?: string
  locale?: string
  timezone?: string
  sites?: string[]
  note?: string
}

export type BrowserInput = Partial<Pick<Browser, 'title' | 'start_url' | 'history_days' | 'sign_in_days' | 'keep_sign_in' | 'ask_in_inbox' | 'steps' | 'screen' | 'theme' | 'locale' | 'timezone' | 'sites' | 'note'>>

// What a new browser starts with, and the days of the settings of the app.
export interface Defaults { steps: ProtectedStep[], checks: Check[], history_days: number, sign_in_days: number, keep_sign_ins: boolean }

export interface Run {
  page_id: string
  started_at: string
  last_at: string
  steps: number
  url: string
  title: string
  ended: boolean
  // What opened its page, when the app knows it.
  source?: 'chat' | 'workflow'
  // What went wrong, when something did.
  result?: 'failed' | 'refused' | 'cancelled' | 'expired'
  // Its last step that has a picture.
  picture?: number
  session?: string
  actor?: string
}

export interface Step {
  step: number
  at: string
  kind: 'open' | 'tool' | 'call' | 'steps' | 'handoff' | 'handoff_ended' | 'close'
  name?: string
  detail?: string
  ok: boolean
  error?: string
  url?: string
  title?: string
  has_picture: boolean
}

export interface Box {
  x: number
  y: number
  width: number
  height: number
}

export interface Tab {
  tab: number
  url: string
  title: string
}

export interface Dialog {
  type: string
  message: string
}

export interface ChoiceOption {
  index: number
  name: string
  selected?: boolean
  disabled?: boolean
}

// The values have the form of an HTML field, for example 2026-12-31.
export interface ChoiceField {
  type: string
  value: string
  min?: string
  max?: string
  step?: string
}

export interface ChoiceFile {
  multiple: boolean
  accept?: string
}

// An open list of the page, an open field such as a date, or files that the page asks for. A field for files can have no place.
export interface Choice {
  id: number
  box?: Box
  file?: ChoiceFile
  options?: ChoiceOption[]
  field?: ChoiceField
}

export interface View {
  message?: string
  step?: WaitingStep
  expires_at?: string
  tab: number
  tabs: Tab[]
  picture?: string
  mime?: string
  width?: number
  height?: number
  dialog?: Dialog
  choice?: Choice
  focus?: Box
}

// A button or a field of the page, by its name. A field says only whether something stands in it.
export interface Control {
  ref: string
  role: string
  name: string
  checked?: boolean
  disabled?: boolean
  expanded?: boolean
  selected?: boolean
  filled?: boolean
}

export type Input =
  | { kind: 'click', x: number, y: number, button: string, count: number }
  | { kind: 'move', x: number, y: number, path?: { x: number, y: number, ms: number }[] }
  | { kind: 'down' | 'up', button: string }
  | { kind: 'scroll', dx: number, dy: number }
  | { kind: 'type', text: string }
  | { kind: 'key', key: string }
  | { kind: 'press', ref: string }
  | { kind: 'choose', index?: number, value?: string, attached?: true }
  | { kind: 'dialog', accept: boolean, text?: string }
  | { kind: 'back' }
