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

test('all secret settings declare read_access: admin', () => {
  const problems = []
  for (const module of readdirSync(ROOT).sort()) {
    const source = join(ROOT, module, 'src')
    if (module.startsWith('.') || !existsSync(source)) continue
    for (const path of readdirSync(source, { recursive: true })) {
      if (!path.endsWith('.yaml')) continue
      const parsed = parse(readFileSync(join(source, path), 'utf8'), { version: '1.1' })
      for (const entry of parsed?.entries ?? []) {
        if (entry?.meta?.type === 'kickside.settings:definition' && entry?.value_type === 'secret') {
          if (entry.read_access !== 'admin') {
            problems.push(`${module}/src/${path}: ${entry.name} (${entry.namespace}:${entry.key}) missing read_access: admin`)
          }
        }
      }
    }
  }
  assert.deepEqual(problems, [])
})

test('custom-view connection bindings declare secret_fields for password/secret credential fields', () => {
  const problems = []
  for (const module of readdirSync(ROOT).sort()) {
    const source = join(ROOT, module, 'src')
    if (module.startsWith('.') || !existsSync(source)) continue
    for (const path of readdirSync(source, { recursive: true })) {
      if (!path.endsWith('.yaml')) continue
      const parsed = parse(readFileSync(join(source, path), 'utf8'), { version: '1.1' })
      for (const entry of parsed?.entries ?? []) {
        if (entry?.kind !== 'contract.binding') continue
        const meta = entry.meta ?? {}
        const classes = typeof meta.class === 'string' ? [meta.class] : (Array.isArray(meta.class) ? meta.class : [])
        if (!classes.includes('connection')) continue
        const fields = Array.isArray(meta.credential_schema?.fields) ? meta.credential_schema.fields : []
        const secretPaths = new Set((Array.isArray(meta.secret_fields) ? meta.secret_fields : [])
          .filter(f => f?.type === 'string' && Array.isArray(f.path) && f.path.length === 1)
          .map(f => f.path[0]))
        for (const field of fields) {
          if ((field?.type === 'password' || field?.secret === true) && typeof field.key === 'string' && !secretPaths.has(field.key)) {
            problems.push(`${module}/src/${path}: ${entry.name} field ${field.key} missing from secret_fields`)
          }
        }
      }
    }
  }
  assert.deepEqual(problems, [])
})

test('every mcp-client runnable entry importing http_client or oauth service attaches deny_private_egress', () => {
  const source = join(ROOT, 'mcp-client', 'src')
  const problems = []
  const HTTP_IMPORTS = new Set(['kickside.mcp_client:http_client', 'kickside.mcp_client.oauth:service'])
  const DENY_POLICY = 'kickside.mcp_client.security:deny_private_egress'
  for (const path of readdirSync(source, { recursive: true })) {
    if (!path.endsWith('.yaml')) continue
    const parsed = parse(readFileSync(join(source, path), 'utf8'), { version: '1.1' })
    for (const entry of parsed?.entries ?? []) {
      if (entry?.kind !== 'function.lua' && entry?.kind !== 'process.lua') continue
      const mods = Array.isArray(entry.modules) ? entry.modules : []
      const imports = entry.imports && typeof entry.imports === 'object' ? Object.values(entry.imports) : []
      const usesHttp = mods.includes('http_client') || imports.some(v => HTTP_IMPORTS.has(v))
      if (!usesHttp) continue
      const policies = Array.isArray(entry.security?.policies) ? entry.security.policies : []
      if (!policies.includes(DENY_POLICY)) {
        problems.push(`mcp-client/src/${path}: ${entry.name} (${entry.kind}) imports HTTP egress without ${DENY_POLICY}`)
      }
    }
  }
  assert.deepEqual(problems, [])
})
