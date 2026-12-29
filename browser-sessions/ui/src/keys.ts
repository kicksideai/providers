// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// The key of the page for a key of the person, or null when the text field handles it: a letter, a paste or a composed character.
export interface Press { key: string, ctrlKey: boolean, metaKey: boolean, altKey: boolean, shiftKey: boolean, isComposing: boolean }

const NAMED = /^(Enter|Tab|Escape|Backspace|Delete|Insert|Home|End|PageUp|PageDown|Arrow(Up|Down|Left|Right)|F([1-57-9]|1[0-2]))$/

export function keyOf(e: Press): string | null {
  if (e.isComposing) return null
  const command = e.ctrlKey || e.metaKey
  if (NAMED.test(e.key)) return `${command ? 'ControlOrMeta+' : ''}${e.altKey ? 'Alt+' : ''}${e.shiftKey ? 'Shift+' : ''}${e.key}`
  // A checkbox or a button of the page needs the key itself. A text field gets the space from it, too.
  if (e.key === ' ' && !command && !e.altKey) return 'Space'
  // The clipboard of the person is not the one of the page, so a paste comes as text.
  if (command && !e.altKey && /^[a-z]$/i.test(e.key) && e.key.toLowerCase() !== 'v') return `ControlOrMeta+${e.shiftKey ? 'Shift+' : ''}${e.key.toLowerCase()}`
  return null
}
