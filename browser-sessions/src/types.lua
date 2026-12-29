-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The shapes that the libraries of the module share.
local M = {}

-- Address is the browser that a name or an id means. It has no id while only its sign-in is known.
type Address = { id: string?, owner: string, name: string }

type Step = { id: string, title: string, on: boolean, pages: { string }, buttons: { string }, check: string? }

type Check = { id: string, title: string }

-- Config is what a browser has in its settings. Days without a value follow the settings of the app.
-- Opening says how the pages of a browser open. An empty value is the usual way.
type Opening = { screen: string, theme: string, locale: string, timezone: string, note: string, sites: { string } }
type Config = { start_url: string, history_days: integer?, sign_in_days: integer?, keep_sign_in: boolean?, ask_in_inbox: boolean, steps: { Step }, opening: Opening }

-- Limits has the settings of the app: how long things stay, and how many there can be.
type Limits = { keep_sign_ins: boolean, sign_in_days: integer, history_days: integer, history_pages: integer, history_steps: integer, history_megabytes: integer, browsers_per_person: integer }

type Session = { name: string, version: string, sealed: string?, bytes: integer, cookies: integer, origins: integer, saved_at: integer, expires_at: integer, last_used_at: integer? }

type BrowserRow = { component_id: string, owner_id: string, name: string }

-- Kept is the time of the history: a run that started after since, or that has its own later end, stays.
type Kept = { since: integer, now: integer }

-- Shown is the last step of a browser that has a picture. Its text is encrypted.
type Shown = { actor: string, page_id: string, step: integer, sealed: string }

-- BrowserState is a browser with its sign-in, when it has one, its last run and its icon.
type BrowserState = { row: BrowserRow, session: Session?, last_run_at: integer?, icon: string?, shown: Shown? }

type Run = { page_id: string, actor: string, browser_id: string?, browser_owner: string?, browser_name: string?, started_at: integer, last_at: integer, steps: integer, ended: boolean, result: string?, source: string?, first: string?, icon: string?, picture: integer? }

type RunStep = { step: integer, at: integer, sealed: string, has_picture: boolean }

-- Wait is a step of a flow that goes on when a request to a person ends. Steps are the ones that the flow still has to do on the page.
type Wait = { dataflow_id: string, signal_id: string, page_id: string, handoff_id: string, steps: { any }?, ends: integer }

-- Request is a request to a person as the database keeps it. ends is the time when nobody waits for it any more.
type Request = { actor: string, handoff_id: string, page_id: string, browser_id: string?, dataflow_id: string?, signal_id: string?, ends: integer }

-- Page is what the module knows of an open page.
type Page = { actor: string, owner: string?, browser_id: string?, name: string?, handoff_id: string?, deleted: boolean?, wait: Wait? }

-- Browser is what a person or an agent sees.
type Browser = {
    browser_id: string, name: string, session: string, title: string, site: string,
    owner: boolean, owner_id: string?, can_use: boolean, can_manage: boolean, can_delete: boolean,
    icon: string?, preview: { run_id: string, step: integer, url: string, title: string }?,
    signed_in: boolean, saved_at: string?, expires_at: string?, last_used_at: string?,
    start_url: string?, ask_in_inbox: boolean?, history_days: integer?, sign_in_days: integer?, keep_sign_in: string?, steps: { Step }?, checks: { Check }?,
    screen: string?, theme: string?, locale: string?, timezone: string?, note: string?, sites: { string }?,
}

return M
