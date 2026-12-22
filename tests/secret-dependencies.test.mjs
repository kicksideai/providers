// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Credential declarations require the runtime APIs that consume them.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { parse } from 'yaml'

const ROOT = fileURLToPath(new URL('..', import.meta.url))
const FLOORS = { 'kickside/component': [0, 3, 23], 'kickside/contract': [0, 3, 8] }
const TOKEN_CLIENTS = new Set(['airtable', 'box', 'dropbox', 'linear', 'notion'])

const atLeast = (actual, minimum) => {
  for (let i = 0; i < Math.min(actual.length, minimum.length); i++) {
    if (actual[i] !== minimum[i]) return actual[i] > minimum[i]
  }
  return actual.length >= minimum.length
}

test('declared credentials require compatible runtime dependencies', () => {
  const problems = []
  for (const module of readdirSync(ROOT).sort()) {
    const source = join(ROOT, module, 'src')
    const manifest = join(source, '_index.yaml')
    if (module.startsWith('.') || !existsSync(manifest)) continue
    const declares = readdirSync(source, { recursive: true })
      .some((path) => path.endsWith('.yaml') && readFileSync(join(source, path), 'utf8').includes('secret_fields:'))
    if (!declares) continue
    const { entries } = parse(readFileSync(manifest, 'utf8'), { version: '1.1' })
    const dependencies = new Map(entries.filter((entry) => entry.kind === 'ns.dependency')
      .map((entry) => [entry.component, entry.version ?? '*']))
    const required = { ...FLOORS, 'kickside/connection': TOKEN_CLIENTS.has(module) ? [0, 5, 9] : [0, 1, 8] }
    for (const [dependency, floor] of Object.entries(required)) {
      const constraint = dependencies.get(dependency)
      const version = constraint?.startsWith('>=') ? constraint.slice(2).split('.').map(Number) : null
      if (!version || version.some(Number.isNaN) || !atLeast(version, floor)) {
        problems.push(`${module} ${dependency}: ${constraint} is below ${floor.join('.')}`)
      }
    }
  }
  assert.deepEqual(problems, [])
})
