#!/usr/bin/env node
// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs'
import { basename, dirname, join, resolve } from 'node:path'
import { isDeepStrictEqual } from 'node:util'
import { parse } from 'yaml'

const HELPER_CALL = /\b(\w+)\.(\w+)\(/g

const read = (path) => readFileSync(path, 'utf8')
const load = (text) => parse(text, { version: '1.1' })
const escape = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
const isMap = (value) => value !== null && typeof value === 'object' && !Array.isArray(value)

class Failure extends Error {}
const fail = (message) => { throw new Failure(message) }

function exportedFunctions(source) {
  const definitions = [...source.matchAll(/^function M\.(\w+)\(/gm)]
  return new Map(definitions.map((definition, index) =>
    [definition[1], source.slice(definition.index, definitions[index + 1]?.index ?? source.length)]))
}

function codes(source) {
  const classified = source.matchAll(/\.failure\(errors\.\w+,\s*"([a-z_]+)"/g)
  const details = source.matchAll(/(?:details\s*=\s*\{|error_envelope\.wrap\([^\n]*\{)\s*code\s*=\s*"([a-z_]+)"/g)
  return [...classified, ...details].map((match) => match[1])
}

function driverCodes(source, mail) {
  const libraries = new Map([
    ['delivery', exportedFunctions(read(join(mail, 'driver/http.lua')))],
    ['settings', exportedFunctions(read(join(mail, 'driver/config.lua')))],
    ['config', exportedFunctions(read(join(mail, 'domain/config.lua')))],
  ])
  // The driver config library exports config.setup_error as `missing`.
  libraries.get('settings').set('missing', libraries.get('config').get('setup_error'))
  const intercepted = [...source.matchAll(
    /if response\.status_code == (\d+) then return nil, delivery\.authorization_refused\(\1,/g)]
  let status = libraries.get('delivery').get('status_error')
  for (const [, value] of intercepted) {
    status = status.replace(new RegExp(`^    if status == ${value} then\\n[\\s\\S]*?^    end\\n`, 'gm'), '')
  }
  libraries.get('delivery').set('status_error', status)

  const expected = new Set()
  const seen = new Set()
  const pending = [[null, source]]
  while (pending.length) {
    const [owner, code] = pending.pop()
    for (const item of codes(code)) expected.add(item)
    for (const [, alias, name] of code.matchAll(HELPER_CALL)) {
      const library = alias === 'M' ? owner : alias
      const key = `${library}.${name}`
      if (!libraries.get(library)?.has(name) || seen.has(key)) continue
      seen.add(key)
      pending.push([library, libraries.get(library).get(name)])
    }
  }
  return expected
}

function checkErrorTable(module, mail) {
  const name = basename(module)
  const source = read(join(module, 'src/transport', `${name.replace(/^mail-/, '')}.lua`))
  const expected = driverCodes(source, mail)
  const readme = read(join(module, 'src/README.md'))
  const table = readme.split('## Error codes')[1].split('```text\n')[1].split('```')[0]
  const rows = [...table.matchAll(/^([a-z][a-z_]+)\s/gm)].map((match) => match[1])
  const listed = new Set(rows)
  const missing = [...expected].filter((code) => !listed.has(code)).sort()
  const extra = [...listed].filter((code) => !expected.has(code)).sort()
  if (missing.length || extra.length || rows.length !== listed.size) {
    fail(`${name}: missing ${JSON.stringify(missing)}, extra ${JSON.stringify(extra)}, duplicate rows ${rows.length - listed.size}`)
  }
  console.log(`${name}: documents all ${expected.size} emitted error codes`)
}

function matchesDeclaration(snippet, declaration) {
  if (isMap(snippet)) {
    return isMap(declaration) && Object.entries(snippet)
      .every(([key, value]) => Object.hasOwn(declaration, key) && matchesDeclaration(value, declaration[key]))
  }
  return isDeepStrictEqual(snippet, declaration)
}

function guideLink(guide, target) {
  const published = 'https://github.com/kicksideai/components/blob/main/mail/'
  if (target.startsWith(published)) return resolve(dirname(guide), '..', target.slice(published.length))
  if (target.includes('://')) return null
  return resolve(dirname(guide), target)
}

function checkGuide(guide) {
  const source = read(guide)
  const manifestLink = source.match(/\[wippy\.yaml\]\(([^)]+)\)/)
  const manifest = manifestLink && guideLink(guide, manifestLink[1])
  if (!manifest) fail(`${guide}: missing example manifest link`)
  const example = dirname(manifest)
  const links = new Set([...source.matchAll(/\]\(([^)\n]+)\)/g)].map((match) => guideLink(guide, match[1])))
  const required = ['wippy.yaml', 'src/_index.yaml', 'src/security/_index.yaml', 'src/settings/_index.yaml',
    'src/settings/validate.lua', 'src/transport/_index.yaml', 'src/transport/relay.lua']
  for (const name of required) {
    const path = join(example, name)
    if (!links.has(path) || !existsSync(path) || !statSync(path).isFile()) {
      fail(`${guide}: missing example link or file ${name}`)
    }
  }

  const entries = new Map(readdirSync(join(example, 'src'), { recursive: true })
    .filter((path) => /(^|\/)_index\.yaml$/.test(path))
    .flatMap((path) => load(read(join(example, 'src', path))).entries)
    .map((entry) => [entry.name, entry]))
  const shown = new Set()
  for (const [, block] of source.matchAll(/```yaml\n([\s\S]*?)```/g)) {
    for (const snippet of load(block)) {
      shown.add(snippet.name)
      const { meta = {}, ...fields } = snippet
      // Explanatory metadata may use different wording in the guide.
      for (const [key, value] of Object.entries(meta)) {
        if (key !== 'comment' && key !== 'description') (fields.meta ??= {})[key] = value
      }
      if (!matchesDeclaration(fields, entries.get(snippet.name))) {
        fail(`${guide}: example declaration ${snippet.name} differs from the package`)
      }
    }
  }

  const missing = ['transport_open', 'endpoints', 'api_base_url'].filter((name) => !shown.has(name)).sort()
  if (missing.length) fail(`${guide}: missing example declarations ${JSON.stringify(missing)}`)

  const adapter = read(join(example, 'src/transport/relay.lua'))
  const calls = new Set([...adapter.matchAll(HELPER_CALL)].map(([, alias, name]) => `${alias}.${name}`))
  for (const call of [...calls].sort()) {
    const [alias, name] = call.split('.')
    if ((alias === 'config' || alias === 'delivery') && !new RegExp(`\\b${escape(name)}\\(`).test(source)) {
      fail(`${guide}: undocumented example helper ${alias}.${name}`)
    }
  }
  console.log(`${basename(guide)}: links and declarations agree with the example package`)
}

try {
  const module = resolve(process.argv[2])
  const mail = process.argv[3] ? resolve(process.argv[3]) : join(dirname(dirname(module)), 'components/mail')
  checkErrorTable(module, join(mail, 'src'))
  checkGuide(join(mail, 'docs/DRIVERS.md'))
} catch (error) {
  if (!(error instanceof Failure)) throw error
  console.error(error.message)
  process.exitCode = 1
}
