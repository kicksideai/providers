// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { expect, test } from 'vitest'
import { callsOf, stepTitle } from './text.ts'
import type { Step } from './types.ts'

const step = (part: Partial<Step>): Step => ({ step: 1, at: '2026-01-01T00:00:00Z', kind: 'steps', ok: true, has_picture: false, ...part })

test('a list of steps says what it did', () => {
  const s = step({ detail: JSON.stringify([{ fn: 'Page.click', args: ['#go'] }, { tool: 'browser_type', args: { text: 'toner' } }, { fn: 'Page.title' }]) })
  expect(stepTitle(s)).toBe('Clicked “#go”, and 2 more')
  expect(callsOf(s)).toEqual(['Clicked “#go”', 'Typed “toner”', 'Read the title'])
})

test('a list that was cut, and one that is no list, still have a title', () => {
  for (const detail of ['[{"fn":"Page.cl...', '{}', undefined]) expect(stepTitle(step({ detail }))).toBe('Did several steps')
})

test('a function is told in words, and an unknown one with its name', () => {
  expect(stepTitle(step({ kind: 'call', name: 'Page.goto', detail: '{"args":["https://shop.example/a?b=1"]}' }))).toBe('Went to shop.example/a')
  expect(stepTitle(step({ kind: 'call', name: 'Locator.count', detail: '{"target":"h1"}' }))).toBe('Locator.count')
  expect(stepTitle(step({ kind: 'tool', name: 'browser_snapshot' }))).toBe('Read the page')
})
