// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// The input of the person, in its order. One input is on its way at a time. Moves that wait become one move with the way of the hand and its
// time, so a drag on the page goes as the person made it. Scrolls and text that wait become one, too.
import type { Input } from './types.ts'

// The most that the server takes in one input.
const MOST_TEXT = 4096
const MOST_SCROLL = 10_000
const MOST_POINTS = 400
const MOST_MS = 2000
// A click goes after at most this much of the way of the mouse before it. A drag keeps its whole way.
const LEAD_MS = 200

function lately(input: Input): Input {
  if (input.kind !== 'move' || !input.path) return input
  const from = input.path.at(-1)!.ms - LEAD_MS
  const path = input.path.filter((p) => p.ms >= from)
  return { ...input, path: path.map((p) => ({ ...p, ms: p.ms - path[0].ms })) }
}

const small = (n: number) => Math.abs(n) <= MOST_SCROLL

// One input that waits, for the tab whose picture the person saw.
interface Waiting { input: Input, tab?: number }

export class InputQueue {
  // The time of the first point of the last move that waits.
  private from = 0
  private waiting: Waiting[] = []
  private running = false
  private held = false
  private ends: Array<(arrived: boolean) => void> = []

  // send takes one input to the server. idle runs when the queue is empty. failed gets the error, and the inputs that wait are dropped:
  // they were meant for a page that did not get the one before them.
  constructor(private send: (input: Input, tab?: number) => Promise<unknown>, private idle: () => void, private failed: (cause: unknown) => void) {}

  get busy() {
    return this.running
  }

  add(input: Input, tab?: number) {
    if (input.kind === 'type' && input.text.length > MOST_TEXT) {
      // A character of two units stays whole.
      const cut = /[\uD800-\uDBFF]/.test(input.text[MOST_TEXT - 1]) ? MOST_TEXT - 1 : MOST_TEXT
      this.add({ kind: 'type', text: input.text.slice(0, cut) }, tab)
      this.add({ kind: 'type', text: input.text.slice(cut) }, tab)
      return
    }
    const before = this.waiting.at(-1)
    const last = before?.tab === tab ? before?.input : undefined
    const now = performance.now()
    const replace = (one: Input) => { this.waiting[this.waiting.length - 1] = { input: one, tab } }
    if (last?.kind === 'move' && input.kind === 'move' && (last.path?.length ?? 0) < MOST_POINTS && now - this.from < MOST_MS) {
      const path = last.path ?? [{ x: last.x, y: last.y, ms: 0 }]
      replace({ ...input, path: [...path, { x: input.x, y: input.y, ms: Math.round(now - this.from) }] })
    }
    else if (last?.kind === 'scroll' && input.kind === 'scroll' && small(last.dx + input.dx) && small(last.dy + input.dy)) replace({ kind: 'scroll', dx: last.dx + input.dx, dy: last.dy + input.dy })
    else if (last?.kind === 'type' && input.kind === 'type' && last.text.length + input.text.length <= MOST_TEXT) replace({ kind: 'type', text: last.text + input.text })
    else {
      if (input.kind === 'down') this.held = true
      if (input.kind === 'up') this.held = false
      if (input.kind === 'move') this.from = now
      else if (last && !this.held && input.kind !== 'up') replace(lately(last))
      this.waiting.push({ input, tab })
    }
    if (!this.running) void this.run()
  }

  clear() {
    this.waiting = []
  }

  // settled waits until no input is on its way. It is false when one of them did not arrive.
  settled(): Promise<boolean> {
    return this.running ? new Promise((resolve) => this.ends.push(resolve)) : Promise.resolve(true)
  }

  private async run() {
    this.running = true
    let arrived = true
    try {
      for (let next = this.waiting.shift(); next; next = this.waiting.shift()) await this.send(next.input, next.tab)
    } catch (cause) {
      arrived = false
      this.waiting = []
      this.failed(cause)
    }
    this.running = false
    for (const end of this.ends.splice(0)) end(arrived)
    this.idle()
  }
}
