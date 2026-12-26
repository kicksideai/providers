// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Rules of this repository. The rules that every repository keeps are in kicksideai/.github, actions/repo-rules.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { existsSync, readFileSync, readdirSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { parse } from 'yaml'
import { checkRepoModuleReadmes, validateModuleReadme } from './module-readmes.mjs'

const url = path => new URL(`../${path}`, import.meta.url)
const read = path => readFileSync(url(path), 'utf8')
const load = path => parse(read(path), { version: '1.1', maxAliasCount: -1 })
const files = (directory, suffix) => readdirSync(url(directory), { recursive: true })
  .filter(name => name.endsWith(suffix)).map(name => `${directory}/${name.replaceAll('\\', '/')}`).sort()
const modules = Object.values(JSON.parse(read('.github/modules.json')).modules).map(module => module.path).sort()

test('the root Makefile lists every module', () => {
  const listed = read('Makefile').match(/^MODULES\s*:=\s*(.+)$/m)[1].trim().split(/\s+/).sort()
  assert.deepEqual(listed, modules)
})

test('a module Makefile builds what the module embeds and never publishes', () => {
  const problems = []
  for (const module of modules) {
    if (!existsSync(url(`${module}/Makefile`))) {
      problems.push(`${module}: no Makefile`)
      continue
    }
    const makefile = read(`${module}/Makefile`).replace(/\\\n/g, ' ')
    for (const duplicate of ['TYPE', 'VIS', 'EMBED']) {
      if (new RegExp(`^${duplicate}\\s*:?=`, 'm').test(makefile)) problems.push(`${module}/Makefile: ${duplicate} repeats wippy.yaml`)
    }
    if (load(`${module}/wippy.yaml`).embed?.length && !/^build:(?!=)/m.test(makefile)) problems.push(`${module}/Makefile: no build target`)
    for (const recipe of makefile.split('\n').filter(line => line.startsWith('\t'))) {
      for (const command of recipe.split(/;|&&|\|\|/)) {
        if (/(?:\bwippy|\$[({]WIPPY[)}]"?)\s+publish\b/.test(command) && !command.includes('--dry-run')) {
          problems.push(`${module}/Makefile: publishes: ${command.trim()}`)
        }
      }
    }
  }
  assert.deepEqual(problems, [])
})

// Lua source without its comments and strings.
const code = source => source.replace(/--\[(=*)\[[\s\S]*?\]\1\]|--[^\n]*|\[(=*)\[[\s\S]*?\]\2\]|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'/g,
  match => match.replace(/[^\n]/g, ' '))

test('HubSpot sources are typed, at most 600 lines a file, and carry no tests', () => {
  const problems = []
  const sources = files('hubspot/src', '.lua')
  assert.ok(sources.length > 0)
  for (const path of sources) {
    const source = read(path)
    if (path.endsWith('_test.lua')) problems.push(`${path}: a test belongs in the harness`)
    const length = source.replace(/\n$/, '').split('\n').length
    if (length > 600) problems.push(`${path}: ${length} lines`)
    for (const [index, line] of code(source).split('\n').entries()) {
      if (/\bany\b/.test(line)) problems.push(`${path}:${index + 1}: any; narrow from unknown`)
    }
  }
  for (const path of files('hubspot/src', '.yaml')) {
    if (/\btype:\s*test\b/.test(read(path))) problems.push(`${path}: a published entry is a test`)
  }
  assert.deepEqual(problems, [])
})

test('module README guard rejects missing, traversing, empty, or dev-stub Hub READMEs', () => {
  assert.ok(validateModuleReadme({ modulePath: 'demo', definitionFile: 'demo/src/_index.yaml', readmeDecl: undefined, readmeFile: 'demo/src/README.md', readmeContent: '# Demo\n' + 'x'.repeat(100) }).length > 0)
  assert.ok(validateModuleReadme({ modulePath: 'demo', definitionFile: 'demo/src/_index.yaml', readmeDecl: 'file://../README.md', readmeFile: 'demo/src/README.md', readmeContent: '# Demo\n' + 'x'.repeat(100) }).length > 0)
  assert.ok(validateModuleReadme({ modulePath: 'demo', definitionFile: 'demo/src/_index.yaml', readmeDecl: 'file://README.md', readmeFile: 'demo/src/README.md', readmeContent: null }).length > 0)
  assert.ok(validateModuleReadme({ modulePath: 'demo', definitionFile: 'demo/src/_index.yaml', readmeDecl: 'file://README.md', readmeFile: 'demo/src/README.md', readmeContent: '# Demo source\n\nSee the package README for installation and usage across hosts.' }).length > 0)
  assert.deepEqual(validateModuleReadme({ modulePath: 'demo', definitionFile: 'demo/src/_index.yaml', readmeDecl: 'file://README.md', readmeFile: 'demo/src/README.md', readmeContent: '# kickside/demo\n\nUser-facing overview of what this module provides and how to install it.' }), [])
})

test('every published module declares and ships a non-empty user-facing Hub README', () => {
  const root = fileURLToPath(new URL('..', import.meta.url))
  const findings = checkRepoModuleReadmes(root, { parseYaml: text => parse(text, { version: '1.1', maxAliasCount: -1 }) })
  assert.deepEqual(findings, [])
})

test('published provider icons use offline-bundled tabler glyphs only', () => {
  const problems = []
  for (const module of modules) {
    if (!existsSync(url(`${module}/src`))) continue
    for (const path of files(`${module}/src`, '.yaml')) {
      const content = read(path)
      for (const m of content.matchAll(/^\s*icon:\s*['"]?([a-zA-Z0-9_-]+:[a-zA-Z0-9_-]+)['"]?/gm)) {
        if (!m[1].startsWith('tabler:')) problems.push(`${path}: non-tabler icon ${m[1]}`)
      }
    }
  }
  assert.deepEqual(problems, [])
})

test('connection credential_schema fields use only types rendered by CredentialFieldRow', () => {
  const allowed = new Set(['text', 'url', 'email', 'password', 'number', 'select', 'checkbox', 'textarea'])
  const problems = []
  for (const module of modules) {
    if (!existsSync(url(`${module}/src`))) continue
    for (const path of files(`${module}/src`, '.yaml')) {
      const doc = load(path)
      for (const entry of doc?.entries ?? []) {
        const fields = entry?.meta?.credential_schema?.fields
        if (!Array.isArray(fields)) continue
        for (const field of fields) {
          if (field?.type && !allowed.has(field.type)) {
            problems.push(`${path}: field ${field.key} has unsupported type ${field.type}`)
          }
        }
      }
    }
  }
  assert.deepEqual(problems, [])
})

test('ns.requirement defaults targeting app:* match canonical KickSide host entries', () => {
  const allowedByKind = {
    'http.router': new Set(['app:api', 'app:api.public', 'app:api.views', 'app:web']),
    'http.service': new Set(['app:gateway']),
    'process.host': new Set(['app:processes']),
    'db.sql': new Set(['app:db']),
  }
  const problems = []
  for (const module of modules) {
    if (!existsSync(url(`${module}/src`))) continue
    for (const path of files(`${module}/src`, '.yaml')) {
      const doc = load(path)
      for (const entry of doc?.entries ?? []) {
        if (entry?.kind !== 'ns.requirement') continue
        const def = entry?.default
        if (typeof def !== 'string' || !def.startsWith('app:')) continue
        const valueKind = entry?.meta?.value_kind
        const allowed = valueKind ? allowedByKind[valueKind] : null
        if (allowed && !allowed.has(def)) {
          problems.push(`${path}: requirement ${entry.name} (${valueKind}) has invalid default ${def}; expected one of ${[...allowed].join(', ')}`)
        }
      }
    }
  }
  assert.deepEqual(problems, [])
})

test('non-requirement entries in published provider modules do not hardcode app:* targets', () => {
  const problems = []
  const appRef = /^app(\.[a-z0-9_-]+)?:/i
  const walk = (value, trail, report) => {
    if (typeof value === 'string') {
      if (appRef.test(value)) report(`${trail} = ${value}`)
      return
    }
    if (!value || typeof value !== 'object') return
    if (Array.isArray(value)) {
      value.forEach((item, index) => walk(item, `${trail}[${index}]`, report))
      return
    }
    for (const [key, child] of Object.entries(value)) {
      if (key === 'comment' || key === 'description') continue
      walk(child, `${trail}.${key}`, report)
    }
  }
  for (const module of modules) {
    if (!existsSync(url(`${module}/src`))) continue
    for (const path of files(`${module}/src`, '.yaml')) {
      const doc = load(path)
      for (const entry of doc?.entries ?? []) {
        if (entry?.kind === 'ns.requirement') continue
        walk(entry, `${path}:${entry?.name ?? '<unnamed>'}`, msg => problems.push(msg))
      }
    }
  }
  assert.deepEqual(problems, [])
})

test('modules with UI or static assets exclude source maps and commit no .map files', () => {
  const problems = []
  for (const module of modules) {
    const manifest = read(`${module}/wippy.yaml`)
    const hasUiOrStatic = existsSync(url(`${module}/static`)) || existsSync(url(`${module}/ui`))
    if (hasUiOrStatic && !/\.map/.test(manifest)) {
      problems.push(`${module}/wippy.yaml: missing *.map exclude for module with static/ui assets`)
    }
    if (existsSync(url(`${module}/static`))) {
      for (const mapFile of files(`${module}/static`, '.map')) {
        problems.push(`${mapFile}: source map must not be committed under static/`)
      }
    }
  }
  assert.deepEqual(problems, [])
})

test('published Lua sources avoid bare :retryable() truthiness checks', () => {
  const problems = []
  const bareNot = /\bnot\s+[A-Za-z_][A-Za-z0-9_.]*:retryable\s*\(\s*\)/
  const bareIf = /\b(?:if|elseif)\s+[^=\n]*:retryable\s*\(\s*\)\s*(?:then|and|or)\b/
  for (const module of modules) {
    if (!existsSync(url(`${module}/src`))) continue
    for (const path of files(`${module}/src`, '.lua')) {
      for (const [index, line] of code(read(path)).split('\n').entries()) {
        if (bareNot.test(line) || bareIf.test(line)) {
          problems.push(`${path}:${index + 1}: bare :retryable() truthiness check; compare explicitly against true/false`)
        }
      }
    }
  }
  assert.deepEqual(problems, [])
})

test('resource ns.requirement entries declare meta.value_kind', () => {
  const resourcePath = /(?:\.meta\.server|\.meta\.router|\.host|\.meta\.target_db|\.storage|\.lifecycle\.depends_on \+=|\.groups \+=)$/
  const problems = []
  for (const module of modules) {
    if (!existsSync(url(`${module}/src`))) continue
    for (const path of files(`${module}/src`, '.yaml')) {
      const doc = load(path)
      for (const entry of doc?.entries ?? []) {
        if (entry?.kind !== 'ns.requirement') continue
        const targets = Array.isArray(entry.targets) ? entry.targets : []
        const isResource = targets.some(t => typeof t?.path === 'string' && resourcePath.test(t.path))
        if (isResource && !entry?.meta?.value_kind) {
          problems.push(`${path}:${entry.name}: resource ns.requirement must declare meta.value_kind`)
        }
      }
    }
  }
  assert.deepEqual(problems, [])
})

test('internal persist and repository libraries declare meta.private: true', () => {
  const problems = []
  for (const module of modules) {
    if (!existsSync(url(`${module}/src`))) continue
    for (const path of files(`${module}/src`, '.yaml')) {
      if (!/\/(?:persist|repository|storage)\/[^/]+\.ya?ml$/.test(path)) continue
      const doc = load(path)
      for (const entry of doc?.entries ?? []) {
        if (entry?.kind !== 'library.lua') continue
        if (entry?.meta?.private !== true) {
          problems.push(`${path}:${entry.name}: internal persist/repository library must declare meta.private: true`)
        }
      }
    }
  }
  assert.deepEqual(problems, [])
})

test('secret and OAuth env.variable entries declare meta.private: true', () => {
  const secretName = /(?:secret|password|token|api_?key|private_?key|credential)/i
  const problems = []
  for (const module of modules) {
    if (!existsSync(url(`${module}/src`))) continue
    for (const path of files(`${module}/src`, '.yaml')) {
      const doc = load(path)
      for (const entry of doc?.entries ?? []) {
        if (entry?.kind !== 'env.variable') continue
        const label = `${entry.name ?? ''} ${entry.variable ?? ''}`
        if (secretName.test(label) && entry?.meta?.private !== true) {
          problems.push(`${path}:${entry.name}: secret/OAuth env.variable must declare meta.private: true`)
        }
      }
    }
  }
  assert.deepEqual(problems, [])
})
