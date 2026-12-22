#!/usr/bin/env node
// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Find modules that declare a binding for the public Mail transport contract.
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import { parse } from 'yaml'

function isMailDriver(module) {
  const source = join(module, 'src')
  if (!existsSync(source)) return false
  const indexes = readdirSync(source, { recursive: true }).filter((name) => /(^|\/)_index\.yaml$/.test(name)).sort()
  for (const index of indexes) {
    const { entries } = parse(readFileSync(join(source, index), 'utf8'), { version: '1.1' })
    for (const entry of entries) {
      if (entry.kind === 'contract.binding'
        && (entry.contracts ?? []).some((binding) => binding.contract === 'kickside.mail:transport')) return true
    }
  }
  return false
}

for (const module of process.argv.slice(2)) {
  if (isMailDriver(module)) console.log(module.replace(/(?<=.)\/+$/, ''))
}
