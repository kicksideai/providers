// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { afterEach, beforeEach, expect, test, vi } from 'vitest'

vi.mock('@wippy-fe/proxy', () => ({ api: {} }))

import { keyOf } from './keys.ts'
import { Pointer, place } from './pointer.ts'
import { InputQueue } from './queue.ts'
import { ServerError } from './api.ts'
import { explain } from './text.ts'
import type { Input } from './types.ts'

beforeEach(() => { vi.useFakeTimers() })
afterEach(() => { vi.useRealTimers() })

const press = (key: string, more = {}) => ({ key, ctrlKey: false, metaKey: false, altKey: false, shiftKey: false, isComposing: false, ...more })

test('a point of the picture is a point of the page', () => {
  const rect = { left: 10, top: 20, width: 640, height: 360 }
  const size = { width: 1280, height: 720 }
  expect(place({ x: 330, y: 200 }, rect, size)).toEqual({ x: 640, y: 360 })
  expect(place({ x: 650, y: 380 }, rect, size)).toEqual({ x: 1279, y: 719 })
  expect(place({ x: 5, y: 200 }, rect, size)).toBeNull()
})

test('a click, a hold, a drag and a finger that scrolls', () => {
  const got: Input[] = []
  const p = new Pointer((one) => got.push(one))
  const take = () => got.splice(0)
  p.down({ x: 5, y: 5 }, 0)
  p.move({ x: 6, y: 6 }, false)
  p.up(2)
  expect(take()).toEqual([{ kind: 'click', x: 5, y: 5, button: 'left', count: 2 }])
  p.down({ x: 5, y: 5 }, 0)
  vi.advanceTimersByTime(300)
  expect(take()).toEqual([{ kind: 'move', x: 5, y: 5 }, { kind: 'down', button: 'left' }])
  p.up(1)
  expect(take()).toEqual([{ kind: 'up', button: 'left' }])
  p.down({ x: 5, y: 5 }, 0)
  p.move({ x: 50, y: 5 }, false)
  p.cancel()
  expect(take()).toEqual([{ kind: 'move', x: 5, y: 5 }, { kind: 'down', button: 'left' }, { kind: 'move', x: 50, y: 5 }, { kind: 'up', button: 'left' }])
  p.down({ x: 5, y: 50 }, 0)
  p.move({ x: 5, y: 20 }, true)
  vi.advanceTimersByTime(300)
  p.up(1)
  expect(take()).toEqual([{ kind: 'scroll', dx: 0, dy: 30 }])
})

test('keys of the page, and letters that the text field takes', () => {
  expect(keyOf(press('Enter'))).toBe('Enter')
  expect(keyOf(press('Tab', { shiftKey: true }))).toBe('Shift+Tab')
  expect(keyOf(press('A', { metaKey: true }))).toBe('ControlOrMeta+a')
  expect(keyOf(press(' '))).toBe('Space')
  for (const own of [press('a'), press('é'), press('v', { ctrlKey: true }), press('F6'), press('Unidentified'), press('Enter', { isComposing: true })]) expect(keyOf(own)).toBeNull()
})

test('input goes one after the other, waiting text becomes one, and a failure drops the rest', async () => {
  const sent: Input[] = []
  const go: Array<(ok: boolean) => void> = []
  const idle = vi.fn()
  const failed = vi.fn()
  const q = new InputQueue((one) => { sent.push(one); return new Promise<void>((resolve, reject) => go.push((ok) => ok ? resolve() : reject(new Error('no')))) }, idle, failed)
  q.add({ kind: 'type', text: 'a' })
  for (const text of ['b', 'c']) q.add({ kind: 'type', text })
  q.add({ kind: 'key', key: 'Enter' })
  expect(sent).toEqual([{ kind: 'type', text: 'a' }])
  go[0](true)
  await vi.advanceTimersByTimeAsync(0)
  expect(sent[1]).toEqual({ kind: 'type', text: 'bc' })
  go[1](false)
  await vi.advanceTimersByTimeAsync(0)
  expect([sent.length, failed.mock.calls.length, idle.mock.calls.length, q.busy]).toEqual([2, 1, 1, false])
})

test('a limit is told as what it counts', () => {
  const told = (limit: string) => explain(new ServerError('No room for one more session.', 'busy', '', limit))
  expect(told('user')).toMatch('You already have a page open')
  expect(told('total')).toMatch('All browser pages are in use')
  expect(told('browser')).toMatch('All browser pages are in use')
  expect(told('sessions')).toBe('No room for one more session.')
})

test('moves that wait keep the way of the hand and its time', async () => {
  const sent: Input[] = []
  let go = () => {}
  const q = new InputQueue((one) => { sent.push(one); return new Promise<void>((resolve) => { go = resolve }) }, vi.fn(), vi.fn())
  q.add({ kind: 'down', button: 'left' })
  for (const x of [1, 2, 3]) {
    q.add({ kind: 'move', x, y: 0 })
    vi.advanceTimersByTime(16)
  }
  q.add({ kind: 'up', button: 'left' })
  go()
  await vi.advanceTimersByTimeAsync(0)
  expect(sent[1]).toEqual({ kind: 'move', x: 3, y: 0, path: [{ x: 1, y: 0, ms: 0 }, { x: 2, y: 0, ms: 16 }, { x: 3, y: 0, ms: 32 }] })
})

test('a click does not wait for a long way of the mouse before it', async () => {
  const sent: Input[] = []
  let go = () => {}
  const q = new InputQueue((one) => { sent.push(one); return new Promise<void>((resolve) => { go = resolve }) }, vi.fn(), vi.fn())
  q.add({ kind: 'move', x: 0, y: 0 })
  for (let x = 1; x <= 100; x += 1) {
    vi.advanceTimersByTime(16)
    q.add({ kind: 'move', x, y: 0 })
  }
  q.add({ kind: 'click', x: 100, y: 0, button: 'left', count: 1 })
  go()
  await vi.advanceTimersByTimeAsync(0)
  const path = (sent[1] as { path: { x: number, ms: number }[] }).path
  expect(path[0].ms).toBe(0)
  expect(path.at(-1)).toEqual({ x: 100, y: 0, ms: path.at(-1)!.ms })
  expect(path.at(-1)!.ms).toBeLessThanOrEqual(200)
})

test('a long text and a long scroll go in parts that the server takes', async () => {
  const got: Input[] = []
  let go = () => {}
  const queue = new InputQueue((one) => new Promise<void>((resolve) => { got.push(one); go = resolve }), () => {}, () => {})
  queue.add({ kind: 'type', text: 'x'.repeat(9000) })
  for (let i = 0; i < 30; i++) queue.add({ kind: 'scroll', dx: 0, dy: 1000 })
  for (let i = 0; i < 12; i++) { go(); await vi.advanceTimersByTimeAsync(0) }
  expect(got.filter((i) => i.kind === 'type').map((i) => (i as { text: string }).text.length)).toEqual([4096, 4096, 808])
  const scrolls = got.filter((i) => i.kind === 'scroll').map((i) => (i as { dy: number }).dy)
  expect(scrolls.reduce((a, b) => a + b, 0)).toBe(30_000)
  expect(Math.max(...scrolls)).toBeLessThanOrEqual(10_000)
})

test('an input goes to the tab that the person saw, and never joins one for another tab', async () => {
  const sent: Array<[Input, number | undefined]> = []
  const go: Array<() => void> = []
  const q = new InputQueue((one, tab) => { sent.push([one, tab]); return new Promise<void>((resolve) => go.push(resolve)) }, vi.fn(), vi.fn())
  q.add({ kind: 'type', text: 'a' }, 0)
  q.add({ kind: 'type', text: 'b' }, 0)
  q.add({ kind: 'type', text: 'c' }, 1)
  go[0]()
  await vi.advanceTimersByTimeAsync(0)
  go[1]()
  await vi.advanceTimersByTimeAsync(0)
  expect(sent).toEqual([[{ kind: 'type', text: 'a' }, 0], [{ kind: 'type', text: 'b' }, 0], [{ kind: 'type', text: 'c' }, 1]])
})

test('the end of the inputs is known, and whether all of them arrived', async () => {
  const go: Array<(ok: boolean) => void> = []
  const q = new InputQueue(() => new Promise<void>((resolve, reject) => go.push((ok) => ok ? resolve() : reject(new Error('no')))), vi.fn(), vi.fn())
  await expect(q.settled()).resolves.toBe(true)
  const told = vi.fn()
  q.add({ kind: 'type', text: 'a' })
  q.add({ kind: 'key', key: 'Enter' })
  void q.settled().then(told)
  go[0](true)
  await vi.advanceTimersByTimeAsync(0)
  expect(told).not.toHaveBeenCalled()
  go[1](true)
  await vi.advanceTimersByTimeAsync(0)
  expect(told).toHaveBeenCalledWith(true)
  q.add({ kind: 'key', key: 'Tab' })
  const lost = q.settled()
  go[2](false)
  await expect(lost).resolves.toBe(false)
})

test('a long text is never cut inside a character', async () => {
  const got: string[] = []
  const queue = new InputQueue(async (one) => { got.push((one as { text: string }).text) }, () => {}, () => {})
  const text = `${'x'.repeat(4095)}😀${'y'.repeat(4095)}😀`
  queue.add({ kind: 'type', text })
  await vi.advanceTimersByTimeAsync(0)
  expect(got.join('')).toBe(text)
  expect(got.every((part) => !!encodeURIComponent(part) && part.length <= 4096)).toBe(true)
})

test('a new press ends the one before it, whose end was lost', () => {
  const got: Input[] = []
  const p = new Pointer((one) => got.push(one))
  p.down({ x: 5, y: 5 }, 0)
  vi.advanceTimersByTime(300)
  p.down({ x: 50, y: 5 }, 0)
  p.up(1)
  expect(got).toEqual([{ kind: 'move', x: 5, y: 5 }, { kind: 'down', button: 'left' }, { kind: 'up', button: 'left' }, { kind: 'click', x: 50, y: 5, button: 'left', count: 1 }])
})
