// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { expect, test } from 'vitest'
import { formatRoute, parseRoute } from './route.ts'

test('each address is one place, and the other way round', () => {
  for (const path of ['', 'history', 'b1', 'b1/settings', 'run/r1', 'request/h1']) expect(formatRoute(parseRoute(path))).toBe(path)
  expect(parseRoute('/b1/?tab=1')).toEqual({ at: 'browser', id: 'b1' })
})
