// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { expect, it } from 'vitest'

// The theme pairs each primary fill with its contrast ink per theme (dark ink on the light dark-theme
// primary); a module that redeclares the ink puts white on that fill at 3.0:1.
it('the stylesheets take the theme primary contrast colour instead of redeclaring it', () => {
  for (const file of ['styles.css']) {
    const css = readFileSync(resolve(__dirname, file), 'utf8')
    expect(css, file).not.toMatch(/--p-primary-contrast-color\s*:/)
  }
})
