// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Turns the pointer of the person into input for the page. A short press is a click. A longer press or a drag holds the button, so a slider
// and "press and hold" work. A finger that moves at once scrolls.
import type { Input } from './types.ts'

const HOLD_MS = 250
const MOVED = 6
const BUTTONS = ['left', 'middle', 'right']

export interface Point { x: number, y: number }
export interface Rect { left: number, top: number, width: number, height: number }

// place is the point of the page under a point of the screen, or null outside the picture.
export function place(client: Point, rect: Rect, size: { width: number, height: number }): Point | null {
  if (!rect.width || !rect.height) return null
  const x = (client.x - rect.left) / rect.width
  const y = (client.y - rect.top) / rect.height
  if (x < 0 || y < 0 || x > 1 || y > 1) return null
  return { x: Math.min(Math.round(x * size.width), size.width - 1), y: Math.min(Math.round(y * size.height), size.height - 1) }
}

export class Pointer {
  private from: Point | null = null
  private last: Point = { x: 0, y: 0 }
  private state: 'up' | 'pressed' | 'held' | 'scrolling' = 'up'
  private button = 'left'
  private timer: ReturnType<typeof setTimeout> | undefined

  constructor(private add: (input: Input) => void) {}

  // The end of the press before can be lost, for example when the picture goes away under it. A new press ends it.
  down(at: Point, button: number) {
    this.cancel()
    this.from = at
    this.last = at
    this.button = BUTTONS[button] ?? 'left'
    this.state = 'pressed'
    this.timer = setTimeout(() => this.hold(), HOLD_MS)
  }

  private hold() {
    clearTimeout(this.timer)
    if (this.state !== 'pressed' || !this.from) return
    this.state = 'held'
    this.add({ kind: 'move', ...this.from })
    this.add({ kind: 'down', button: this.button })
  }

  move(at: Point, touch: boolean) {
    if (this.state === 'up') {
      if (!touch) this.add({ kind: 'move', ...at })
      return
    }
    if (this.state === 'pressed') {
      if (Math.hypot(at.x - this.last.x, at.y - this.last.y) < MOVED) return
      if (touch) {
        clearTimeout(this.timer)
        this.state = 'scrolling'
      } else this.hold()
    }
    if (this.state === 'scrolling') this.add({ kind: 'scroll', dx: this.last.x - at.x, dy: this.last.y - at.y })
    else this.add({ kind: 'move', ...at })
    this.last = at
  }

  up(count: number) {
    clearTimeout(this.timer)
    if (this.state === 'pressed' && this.from) this.add({ kind: 'click', ...this.from, button: this.button, count: Math.min(Math.max(count, 1), 3) })
    if (this.state === 'held') this.add({ kind: 'up', button: this.button })
    this.state = 'up'
  }

  // The browser of the person took the pointer over, for example to move the enlarged picture.
  cancel() {
    clearTimeout(this.timer)
    if (this.state === 'held') this.add({ kind: 'up', button: this.button })
    this.state = 'up'
  }
}
