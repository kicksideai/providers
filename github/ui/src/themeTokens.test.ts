// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
/// <reference types="node" />
import { readFileSync } from 'node:fs'
import { expect, it } from 'vitest'

const styles = readFileSync(new URL('./styles.css', import.meta.url), 'utf8')

// The theme pairs each primary fill with its contrast ink per theme (dark ink on the light dark-theme
// primary); a module that redeclares the ink puts white on that fill at 3.0:1.
it('the stylesheet takes the theme primary contrast colour instead of redeclaring it', () => {
  expect(styles.length).toBeGreaterThan(0)
  expect(styles).not.toMatch(/--p-primary-contrast-color\s*:/)
})
