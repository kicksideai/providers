// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { expect, test } from 'vitest'
import { startOf } from './start.ts'

// page draws a white page of 100 x 20 points with dark stripes, as text is, from one column to another.
const page = (...stripes: [number, number][]) => {
  const data = new Uint8ClampedArray(100 * 20 * 4).fill(255)
  for (const [from, to] of stripes) for (let y = 0; y < 20; y++) for (let x = from; x < to; x += 2) data.fill(0, (y * 100 + x) * 4, (y * 100 + x) * 4 + 3)
  return { data, width: 100, height: 20 }
}

test('an enlarged page starts in its middle', () => {
  expect(startOf(page(), 0.3)).toBeCloseTo(0.35)
  expect(startOf(page([40, 60]), 0.3)).toBeCloseTo(0.35)
  expect(startOf(page([0, 100]), 0.3)).toBeCloseTo(0.35)
})

test('it starts at its content when the middle is empty', () => {
  expect(startOf(page([2, 20]), 0.3)).toBeLessThanOrEqual(0.02)
  expect(startOf(page([2, 20], [80, 98]), 0.3)).toBeLessThanOrEqual(0.02)
  const right = startOf(page([78, 96]), 0.3)
  expect(right).toBeGreaterThanOrEqual(0.66)
  expect(right).toBeLessThanOrEqual(0.7)
})

test('a page that fits starts at its left', () => {
  expect(startOf(page([2, 20]), 1)).toBe(0)
})
