// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import type { KxMenuItem } from '@kickside/ui-kit/KxContextMenu.vue'
import type { Action, Browser } from './types.ts'

// What the person may do with a browser. The menu of a row and the menu of the browser itself are the same.
export function menuOf(b: Browser, act: (what: Action) => void): KxMenuItem[] {
  const item = (what: Action, label: string, danger = false): KxMenuItem => ({ label, danger, action: () => act(what) })
  return [
    ...(b.can_use && !b.waiting && b.site ? [item('open', b.signed_in ? 'Open' : 'Sign in')] : []),
    ...(b.can_use && !b.waiting && b.site && b.signed_in ? [item('sign-in-again', 'Sign in again')] : []),
    ...(b.can_manage ? [item('share', 'Share'), item('settings', 'Settings')] : []),
    ...(b.can_manage && b.signed_in ? [item('sign-out', 'Delete sign-in', true)] : []),
    ...(b.can_delete ? [item('delete', 'Delete browser', true)] : []),
  ]
}
