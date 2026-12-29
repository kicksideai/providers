// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// How a control of the page is told to the person.
import type { Control } from './types.ts'

const FIELDS = new Set(['combobox', 'searchbox', 'spinbutton', 'textbox'])
const KINDS: Record<string, string> = {
  checkbox: 'checkbox', combobox: 'list', link: 'link', listbox: 'list', menuitem: 'menu', menuitemcheckbox: 'menu', menuitemradio: 'menu', radio: 'choice',
  searchbox: 'field', slider: 'slider', spinbutton: 'field', switch: 'switch', tab: 'tab', textbox: 'field',
}

export const isField = (c: Control) => FIELDS.has(c.role)
export const nameOf = (c: Control) => c.name || 'No name'

// aboutOf gives the kind and the state of a control. A plain button has none.
export function aboutOf(c: Control): string {
  const on = c.checked || c.selected
  const can = ['checkbox', 'menuitemcheckbox', 'menuitemradio', 'radio', 'switch'].includes(c.role)
  return [KINDS[c.role], on ? 'on' : can && 'off', c.expanded && 'open', c.filled && 'filled'].filter(Boolean).join(', ')
}
