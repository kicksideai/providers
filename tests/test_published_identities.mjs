// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const BASELINE = JSON.parse(
  fs.readFileSync(path.join(ROOT, 'tests', 'published_provider_registry.json'), 'utf8'),
)

function walkIndexFiles(dir, out = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name)
    if (entry.isDirectory()) {
      if (entry.name === 'node_modules' || entry.name === '.wippy') continue
      walkIndexFiles(full, out)
    } else if (entry.name === '_index.yaml') {
      out.push(full)
    }
  }
  return out
}

function unquote(value) {
  const trimmed = value.trim()
  if (trimmed.length >= 2 && ((trimmed[0] === '"' && trimmed.at(-1) === '"') || (trimmed[0] === "'" && trimmed.at(-1) === "'"))) {
    return trimmed.slice(1, -1)
  }
  return trimmed
}

function parseIndexEntries(text) {
  const lines = text.split(/\r?\n/)
  let namespace = null
  for (const line of lines) {
    const m = /^namespace:\s*(\S+)\s*$/.exec(line)
    if (m) {
      namespace = unquote(m[1])
      break
    }
  }
  if (!namespace) return []

  const results = []
  let inEntries = false
  let itemIndent = -1
  let curName = null
  let curKind = null
  const flush = () => {
    if (curName && curKind) results.push([`${namespace}:${curName}`, curKind])
    curName = null
    curKind = null
  }

  for (const line of lines) {
    if (/^entries:\s*$/.test(line)) {
      inEntries = true
      continue
    }
    if (!inEntries) continue
    if (/^[A-Za-z_]/.test(line)) {
      flush()
      break
    }
    if (line.trim() === '' || line.trimStart().startsWith('#')) continue

    const mItem = /^(\s*)-\s*name:\s*([^#]+)$/.exec(line)
    if (mItem && (itemIndent === -1 || mItem[1].length <= itemIndent)) {
      flush()
      itemIndent = mItem[1].length
      curName = unquote(mItem[2])
      continue
    }
    if (curName && curKind === null) {
      const mKind = /^(\s*)kind:\s*([^#]+)$/.exec(line)
      if (mKind && mKind[1].length > itemIndent && mKind[1].length <= itemIndent + 4) {
        curKind = unquote(mKind[2])
      }
    }
  }
  flush()
  return results
}

const active = new Map()
for (const entry of fs.readdirSync(ROOT, { withFileTypes: true })) {
  if (!entry.isDirectory() || entry.name.startsWith('.') || entry.name === 'tests') continue
  const srcDir = path.join(ROOT, entry.name, 'src')
  if (!fs.existsSync(srcDir) || !fs.statSync(srcDir).isDirectory()) continue
  for (const indexFile of walkIndexFiles(srcDir)) {
    for (const [id, kind] of parseIndexEntries(fs.readFileSync(indexFile, 'utf8'))) {
      active.set(id, kind)
    }
  }
}

const changes = []
for (const entry of BASELINE) {
  const actual = active.get(entry.id)
  if (actual !== entry.kind) {
    changes.push({ id: entry.id, expected: entry.kind, actual: actual ?? null })
  }
}

if (changes.length > 0) {
  console.error('Published provider identities changed or disappeared:')
  for (const c of changes) {
    console.error(`  ${c.id}: expected ${c.expected}, got ${c.actual}`)
  }
  process.exit(1)
}
console.log(`Published provider identities verified (${BASELINE.length} entries)`)
