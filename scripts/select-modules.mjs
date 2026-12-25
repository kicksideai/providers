#!/usr/bin/env node
// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Dependency-aware CI module selector for pull requests.
// Computes the transitive reverse-dependency closure within the repository so
// regular PRs only test affected modules (and their in-repo consumers), while
// main pushes, release PRs, dispatches, and repo-wide edits run the full matrix.

import { execFileSync } from 'node:child_process'
import { appendFileSync, existsSync, readdirSync, readFileSync } from 'node:fs'
import { posix as pathPosix, resolve as pathResolve, relative as pathRelative } from 'node:path'
import { fileURLToPath } from 'node:url'
import { parse as parseYaml } from 'yaml'

const MODULES_CONFIG = '.github/modules.json'
const MATRIX_CONFIG = '.github/module-matrix.json'
const MAKEFILE_PATH = 'Makefile'
const RELEASE_METADATA_FILES = new Set([
  'release-please-config.json',
  '.release-please-manifest.json',
])

function stableStringify(value) {
  if (value === null || typeof value !== 'object') return JSON.stringify(value)
  if (Array.isArray(value)) return `[${value.map(stableStringify).join(',')}]`
  const keys = Object.keys(value).sort()
  return `{${keys.map((k) => `${JSON.stringify(k)}:${stableStringify(value[k])}`).join(',')}}`
}

function parseJsonSafe(text) {
  if (typeof text !== 'string') return null
  try {
    return JSON.parse(text)
  } catch {
    return null
  }
}

/**
 * Returns the set of module keys added or modified in `.github/modules.json`,
 * or null if non-module fields changed, a module was removed, or JSON cannot be compared.
 */
export function diffModulesJson(baseText, headText, knownModules) {
  const baseObj = parseJsonSafe(baseText)
  const headObj = parseJsonSafe(headText)
  if (!baseObj || !headObj || typeof baseObj !== 'object' || typeof headObj !== 'object') return null
  if (Array.isArray(baseObj) || Array.isArray(headObj)) return null

  const baseTopKeys = Object.keys(baseObj).filter((k) => k !== 'modules').sort()
  const headTopKeys = Object.keys(headObj).filter((k) => k !== 'modules').sort()
  if (stableStringify(baseTopKeys) !== stableStringify(headTopKeys)) return null
  for (const k of baseTopKeys) {
    if (stableStringify(baseObj[k]) !== stableStringify(headObj[k])) return null
  }

  const baseMods = baseObj.modules
  const headMods = headObj.modules
  if (!baseMods || !headMods || typeof baseMods !== 'object' || typeof headMods !== 'object') return null
  if (Array.isArray(baseMods) || Array.isArray(headMods)) return null

  const changed = new Set()
  const allKeys = new Set([...Object.keys(baseMods), ...Object.keys(headMods)])
  for (const key of allKeys) {
    const inBase = Object.hasOwn(baseMods, key)
    const inHead = Object.hasOwn(headMods, key)
    if (inBase && !inHead) return null
    if (!inBase || stableStringify(baseMods[key]) !== stableStringify(headMods[key])) {
      if (knownModules && !knownModules.has(key)) return null
      changed.add(key)
    }
  }
  return changed
}

/**
 * Returns the set of module keys whose rows were added or modified in `.github/module-matrix.json`,
 * or null if non-include fields changed, a row lacks a module name, a module was removed, or JSON cannot be compared.
 */
export function diffModuleMatrixJson(baseText, headText, knownModules) {
  const baseObj = parseJsonSafe(baseText)
  const headObj = parseJsonSafe(headText)
  if (!baseObj || !headObj || typeof baseObj !== 'object' || typeof headObj !== 'object') return null
  if (Array.isArray(baseObj) || Array.isArray(headObj)) return null

  const baseTopKeys = Object.keys(baseObj).filter((k) => k !== 'include').sort()
  const headTopKeys = Object.keys(headObj).filter((k) => k !== 'include').sort()
  if (stableStringify(baseTopKeys) !== stableStringify(headTopKeys)) return null
  for (const k of baseTopKeys) {
    if (stableStringify(baseObj[k]) !== stableStringify(headObj[k])) return null
  }

  if (!Array.isArray(baseObj.include) || !Array.isArray(headObj.include)) return null

  const groupRows = (rows) => {
    const map = new Map()
    for (const row of rows) {
      if (!row || typeof row !== 'object' || typeof row.module !== 'string' || !row.module) return null
      if (!map.has(row.module)) map.set(row.module, [])
      map.get(row.module).push(row)
    }
    return map
  }

  const baseByMod = groupRows(baseObj.include)
  const headByMod = groupRows(headObj.include)
  if (!baseByMod || !headByMod) return null

  const changed = new Set()
  const allKeys = new Set([...baseByMod.keys(), ...headByMod.keys()])
  for (const key of allKeys) {
    const inBase = baseByMod.has(key)
    const inHead = baseByMod.has(key) && headByMod.has(key) ? true : headByMod.has(key)
    if (inBase && !inHead) return null
    const baseCanonical = stableStringify((baseByMod.get(key) ?? []).map(stableStringify).sort())
    const headCanonical = stableStringify((headByMod.get(key) ?? []).map(stableStringify).sort())
    if (!inBase || baseCanonical !== headCanonical) {
      if (knownModules && !knownModules.has(key)) return null
      changed.add(key)
    }
  }
  return changed
}

/**
 * If Makefile changed ONLY by adding module names to the `MODULES := ...` line,
 * returns the set of added module names. Otherwise returns null (full matrix).
 */
export function diffMakefileModules(baseText, headText, knownModules) {
  if (typeof baseText !== 'string' || typeof headText !== 'string') return null
  const splitLines = (text) => text.replaceAll('\r\n', '\n').split('\n')
  const baseLines = splitLines(baseText)
  const headLines = splitLines(headText)
  if (baseLines.length !== headLines.length) return null

  const modulesLineRe = /^MODULES\s*:?=\s*(.*)$/
  let baseTokens = null
  let headTokens = null

  for (let i = 0; i < baseLines.length; i += 1) {
    const b = baseLines[i]
    const h = headLines[i]
    const bm = b.match(modulesLineRe)
    const hm = h.match(modulesLineRe)
    if (bm && hm) {
      if (baseTokens !== null) return null
      baseTokens = new Set(bm[1].trim().split(/\s+/).filter(Boolean))
      headTokens = new Set(hm[1].trim().split(/\s+/).filter(Boolean))
    } else if (b !== h) {
      return null
    }
  }

  if (!baseTokens || !headTokens) return null
  for (const mod of baseTokens) {
    if (!headTokens.has(mod)) return null
  }
  const added = new Set()
  for (const mod of headTokens) {
    if (!baseTokens.has(mod)) {
      if (knownModules && !knownModules.has(mod)) return null
      added.add(mod)
    }
  }
  return added
}

function normalizePath(value) {
  return String(value ?? '').replaceAll('\\', '/').replace(/^\.\//, '').replace(/\/+$/, '')
}

function readYamlSafe(filePath) {
  if (!existsSync(filePath)) return null
  try {
    return parseYaml(readFileSync(filePath, 'utf8'), { version: '1.1', maxAliasCount: -1 })
  } catch {
    return null
  }
}

function walkFiles(dirPath, predicate, out = []) {
  if (!existsSync(dirPath)) return out
  for (const entry of readdirSync(dirPath, { withFileTypes: true })) {
    if (entry.name === 'node_modules' || entry.name === '.wippy' || entry.name === '.git' || entry.name === 'dist') {
      continue
    }
    const full = pathResolve(dirPath, entry.name)
    if (entry.isDirectory()) {
      walkFiles(full, predicate, out)
    } else if (predicate(entry.name, full)) {
      out.push(full)
    }
  }
  return out
}

/**
 * Loads module declarations from `.github/modules.json` and builds lookup maps:
 * - `modules`: Map<moduleKey, { key, path, identity }>
 * - `identityToKey`: Map<"org/mod", moduleKey>
 * - `pathsByLengthDesc`: Array<{ key, path }>
 */
export function loadModules(repoRoot) {
  const raw = JSON.parse(readFileSync(pathResolve(repoRoot, MODULES_CONFIG), 'utf8'))
  const modules = new Map()
  const identityToKey = new Map()

  for (const [key, spec] of Object.entries(raw.modules ?? {})) {
    const modPath = normalizePath(spec.path ?? key)
    const manifest = readYamlSafe(pathResolve(repoRoot, modPath, 'wippy.yaml'))
    const org = manifest?.organization ?? spec.organization ?? ''
    const modName = manifest?.module ?? spec.module ?? key
    const identity = org && modName ? `${org}/${modName}` : ''
    modules.set(key, { key, path: modPath, identity })
    if (identity) identityToKey.set(identity, key)
  }

  const pathsByLengthDesc = [...modules.values()]
    .sort((a, b) => b.path.length - a.path.length || a.key.localeCompare(b.key))

  return { modules, identityToKey, pathsByLengthDesc }
}

export function loadMatrix(repoRoot) {
  const raw = JSON.parse(readFileSync(pathResolve(repoRoot, MATRIX_CONFIG), 'utf8'))
  if (!raw || !Array.isArray(raw.include)) {
    throw new Error(`${MATRIX_CONFIG} must contain an "include" array`)
  }
  return raw
}

/**
 * Resolves which declared module owns a repository-relative file path, or null.
 */
export function ownerOfPath(filePath, pathsByLengthDesc) {
  const normalized = normalizePath(filePath)
  for (const mod of pathsByLengthDesc) {
    if (normalized === mod.path || normalized.startsWith(`${mod.path}/`)) {
      return mod.key
    }
  }
  return null
}

/**
 * Returns true for paths inside a module that only affect that module's own tests
 * (changes here do not need to fan out to downstream in-repo consumers).
 */
export function isModuleTestOnlyPath(relInsideModule) {
  const parts = normalizePath(relInsideModule).split('/').filter(Boolean)
  if (parts.length === 0) return false
  if (parts[0] === 'test' || parts[0] === 'tests' || parts[0] === '__tests__' || parts[0].startsWith('test-')) {
    return true
  }
  const file = parts[parts.length - 1]
  if (file.startsWith('vitest.config.') || file.endsWith('_test.lua') || file.endsWith('.spec.ts') || file.endsWith('.spec.tsx')) {
    return true
  }
  return parts.slice(0, -1).some((part) => part === 'test' || part === 'tests' || part === '__tests__')
}

/**
 * Returns true for pure documentation files that cannot affect build, lint, or tests.
 * Note: `src/README.md` inside a module is NOT treated as doc-only because Wippy
 * `ns.definition` entries embed `readme: file://README.md` and validate it on lint.
 */
export function isDocOnlyPath(filePath, modules, pathsByLengthDesc) {
  const normalized = normalizePath(filePath)
  const owner = ownerOfPath(normalized, pathsByLengthDesc)
  if (!owner) {
    const base = pathPosix.basename(normalized).toLowerCase()
    if (normalized.startsWith('docs/')) return true
    if (!normalized.includes('/') && (base.endsWith('.md') || base === 'license' || base === 'notice' || base === '.gitignore')) {
      return true
    }
    return false
  }
  const mod = modules.get(owner)
  const inside = normalized.slice(mod.path.length + 1)
  if (!inside.includes('/') && inside.toLowerCase().endsWith('.md')) {
    return true
  }
  return false
}

/**
 * Builds the intra-repo reverse-dependency graph:
 * - `srcConsumers`: Map<depKey, Set<consumerKey>> from `src/**\/*.yaml` `ns.dependency`
 *   entries and module-level `wippy.yaml` dependencies.
 * - `harnessConsumers`: Map<depKey, Set<consumerKey>> from `test/**\/_index.yaml`,
 *   `test/.wippy.yaml` workspace replacements, and `test/wippy.lock` modules.
 */
export function buildDependencyGraph(repoRoot, loadedModules) {
  const { modules, identityToKey, pathsByLengthDesc } = loadedModules
  const srcConsumers = new Map()
  const harnessConsumers = new Map()
  for (const key of modules.keys()) {
    srcConsumers.set(key, new Set())
    harnessConsumers.set(key, new Set())
  }

  const recordDep = (targetMap, consumerKey, depKey) => {
    if (!depKey || depKey === consumerKey) return
    if (!targetMap.has(depKey)) targetMap.set(depKey, new Set())
    targetMap.get(depKey).add(consumerKey)
  }

  const resolveReplacementTarget = (baseDir, targetPath) => {
    if (typeof targetPath !== 'string' || !targetPath) return null
    const abs = pathResolve(baseDir, targetPath)
    const rel = normalizePath(pathRelative(repoRoot, abs))
    if (!rel || rel.startsWith('..')) return null
    return ownerOfPath(rel, pathsByLengthDesc)
  }

  const scanYamlIndex = (filePath, consumerKey, targetMap) => {
    const doc = readYamlSafe(filePath)
    if (!doc || !Array.isArray(doc.entries)) return
    for (const entry of doc.entries) {
      if (entry && entry.kind === 'ns.dependency' && typeof entry.component === 'string') {
        const depKey = identityToKey.get(entry.component)
        if (depKey) recordDep(targetMap, consumerKey, depKey)
      }
    }
  }

  for (const mod of modules.values()) {
    const modRoot = pathResolve(repoRoot, mod.path)

    // 1. Source dependencies: src/**/*.yaml ns.dependency declarations.
    for (const yamlFile of walkFiles(pathResolve(modRoot, 'src'), (name) => name.endsWith('.yaml') || name.endsWith('.yml'))) {
      scanYamlIndex(yamlFile, mod.key, srcConsumers)
    }

    // 2. Test harness dependencies: test/**/*.yaml ns.dependency, .wippy.yaml replacements, wippy.lock.
    const testDir = pathResolve(modRoot, 'test')
    if (existsSync(testDir)) {
      for (const yamlFile of walkFiles(testDir, (name) => name === '_index.yaml' || name === '_index.yml')) {
        scanYamlIndex(yamlFile, mod.key, harnessConsumers)
      }

      const harnessConfig = readYamlSafe(pathResolve(testDir, '.wippy.yaml'))
      const replacements = harnessConfig?.workspace?.replacements
      if (replacements && typeof replacements === 'object') {
        for (const [compId, targetPath] of Object.entries(replacements)) {
          const depById = identityToKey.get(compId)
          const depByPath = resolveReplacementTarget(testDir, targetPath)
          recordDep(harnessConsumers, mod.key, depById ?? depByPath)
        }
      }

      const lockDoc = readYamlSafe(pathResolve(testDir, 'wippy.lock'))
      if (lockDoc && Array.isArray(lockDoc.modules)) {
        for (const lockMod of lockDoc.modules) {
          if (lockMod && typeof lockMod.name === 'string') {
            const depKey = identityToKey.get(lockMod.name)
            if (depKey) recordDep(harnessConsumers, mod.key, depKey)
          }
        }
      }
    }
  }

  return { srcConsumers, harnessConsumers }
}

/**
 * Computes the transitive reverse-dependency closure for a set of source-changed
 * modules plus any test-only changed modules.
 */
export function computeAffectedModules(sourceChanged, testOnlyChanged, graph) {
  const srcClosure = new Set(sourceChanged)
  const queue = [...sourceChanged]

  while (queue.length > 0) {
    const current = queue.shift()
    const consumers = graph.srcConsumers.get(current)
    if (!consumers) continue
    for (const consumer of consumers) {
      if (!srcClosure.has(consumer)) {
        srcClosure.add(consumer)
        queue.push(consumer)
      }
    }
  }

  const selected = new Set([...srcClosure, ...testOnlyChanged])
  for (const mod of srcClosure) {
    const testConsumers = graph.harnessConsumers.get(mod)
    if (!testConsumers) continue
    for (const consumer of testConsumers) {
      selected.add(consumer)
    }
  }

  return [...selected].sort()
}

function parseLabels(raw) {
  if (Array.isArray(raw)) return raw.map(String)
  if (typeof raw !== 'string' || !raw.trim()) return []
  try {
    const parsed = JSON.parse(raw)
    return Array.isArray(parsed) ? parsed.map(String) : []
  } catch {
    return raw.split(',').map((item) => item.trim()).filter(Boolean)
  }
}

/**
 * Core deterministic selection function (pure given loaded graph + matrix + context).
 */
export function selectModules({
  eventName,
  headRef = '',
  refName = '',
  labels = [],
  changedFiles = null,
  loadedModules,
  graph,
  fullMatrix,
  readBaseFile = null,
  readHeadFile = null,
}) {
  const allModules = [...loadedModules.modules.keys()].sort()
  const labelList = parseLabels(labels)

  const stripCommands = (rows) => rows.map(({ commands: _omitted, ...meta }) => meta)

  const makeFull = (reason) => ({
    full: true,
    reason,
    modules: allModules,
    matrix: { include: stripCommands(fullMatrix.include) },
    has_modules: fullMatrix.include.length > 0,
  })

  if (eventName !== 'pull_request') {
    return makeFull(`event "${eventName || 'unknown'}" runs full matrix`)
  }
  if (headRef.startsWith('release-please--') || refName.startsWith('release-please--')) {
    return makeFull('release-please pull request runs full matrix')
  }
  if (labelList.includes('release')) {
    return makeFull('pull request labeled "release" runs full matrix')
  }
  if (!Array.isArray(changedFiles)) {
    return makeFull('changed file list unavailable; falling back to full matrix')
  }

  const sourceChanged = new Set()
  const testOnlyChanged = new Set()
  const repoWideTriggers = []

  const readPair = (file) => {
    if (typeof readBaseFile !== 'function' || typeof readHeadFile !== 'function') return [null, null]
    return [readBaseFile(file), readHeadFile(file)]
  }

  for (const rawFile of changedFiles) {
    const file = normalizePath(rawFile)
    if (!file) continue
    if (RELEASE_METADATA_FILES.has(file)) {
      continue
    }
    if (file === MODULES_CONFIG) {
      const [baseText, headText] = readPair(file)
      const diffMods = diffModulesJson(baseText, headText, loadedModules.modules)
      if (!diffMods) {
        repoWideTriggers.push(file)
      } else {
        for (const mod of diffMods) sourceChanged.add(mod)
      }
      continue
    }
    if (file === MATRIX_CONFIG) {
      const [baseText, headText] = readPair(file)
      const diffMods = diffModuleMatrixJson(baseText, headText, loadedModules.modules)
      if (!diffMods) {
        repoWideTriggers.push(file)
      } else {
        for (const mod of diffMods) sourceChanged.add(mod)
      }
      continue
    }
    if (file === MAKEFILE_PATH) {
      const [baseText, headText] = readPair(file)
      const addedMods = diffMakefileModules(baseText, headText, loadedModules.modules)
      if (!addedMods) {
        repoWideTriggers.push(file)
      } else {
        for (const mod of addedMods) sourceChanged.add(mod)
      }
      continue
    }
    if (isDocOnlyPath(file, loadedModules.modules, loadedModules.pathsByLengthDesc)) {
      continue
    }
    const owner = ownerOfPath(file, loadedModules.pathsByLengthDesc)
    if (!owner) {
      repoWideTriggers.push(file)
      continue
    }
    const mod = loadedModules.modules.get(owner)
    const inside = file.slice(mod.path.length + 1)
    if (isModuleTestOnlyPath(inside)) {
      testOnlyChanged.add(owner)
    } else {
      sourceChanged.add(owner)
    }
  }

  if (repoWideTriggers.length > 0) {
    return makeFull(`repo-wide/shared file changed (${repoWideTriggers.slice(0, 3).join(', ')})`)
  }

  if (sourceChanged.size === 0 && testOnlyChanged.size === 0) {
    return {
      full: false,
      reason: 'docs-only or non-module change (no module gates required)',
      modules: [],
      matrix: { include: [] },
      has_modules: false,
    }
  }

  const selected = computeAffectedModules(sourceChanged, testOnlyChanged, graph)
  const selectedSet = new Set(selected)
  const filteredInclude = stripCommands(fullMatrix.include.filter((row) => selectedSet.has(row.module)))

  return {
    full: false,
    reason: `selected ${selected.length}/${allModules.length} affected module(s): ${selected.join(', ')}`,
    modules: selected,
    matrix: { include: filteredInclude },
    has_modules: filteredInclude.length > 0,
  }
}

export function getChangedFilesFromGit(repoRoot, baseSha) {
  if (!baseSha) return null
  try {
    const out = execFileSync('git', ['diff', '--name-only', '-z', `${baseSha}...HEAD`], {
      cwd: repoRoot,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'pipe'],
    })
    return out ? out.split('\0').filter(Boolean) : []
  } catch {
    return null
  }
}

export function getFileAtRefFromGit(repoRoot, ref, filePath) {
  if (!ref || !filePath) return null
  try {
    return execFileSync('git', ['show', `${ref}:${filePath}`], {
      cwd: repoRoot,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'pipe'],
    })
  } catch {
    return null
  }
}

function writeGitHubOutput(outputFile, values) {
  if (!outputFile) return
  const lines = []
  for (const [key, val] of Object.entries(values)) {
    const serialized = typeof val === 'string' ? val : JSON.stringify(val)
    lines.push(`${key}=${serialized}`)
  }
  appendFileSync(outputFile, `${lines.join('\n')}\n`, 'utf8')
}

function writeStepSummary(summaryFile, result, totalRows) {
  if (!summaryFile) return
  const rows = result.matrix.include.length
  const summary = [
    '### Affected Module Selection',
    '',
    `- **Mode**: \`${result.full ? 'full' : 'filtered'}\``,
    `- **Reason**: ${result.reason}`,
    `- **Modules**: ${result.modules.length > 0 ? result.modules.map((m) => `\`${m}\``).join(', ') : '_none_'}`,
    `- **Matrix jobs**: ${rows} / ${totalRows}`,
    '',
  ].join('\n')
  appendFileSync(summaryFile, summary, 'utf8')
}

function main() {
  const repoRoot = pathResolve(fileURLToPath(new URL('..', import.meta.url)))
  const loadedModules = loadModules(repoRoot)
  const fullMatrix = loadMatrix(repoRoot)
  const graph = buildDependencyGraph(repoRoot, loadedModules)

  const eventName = process.env.GITHUB_EVENT_NAME ?? ''
  const baseSha = process.env.PR_BASE_SHA ?? ''
  const changedFiles = eventName === 'pull_request' ? getChangedFilesFromGit(repoRoot, baseSha) : null

  const readBaseFile = eventName === 'pull_request' && baseSha
    ? (filePath) => getFileAtRefFromGit(repoRoot, baseSha, filePath)
    : null
  const readHeadFile = (filePath) => {
    const abs = pathResolve(repoRoot, filePath)
    if (!existsSync(abs)) return null
    try {
      return readFileSync(abs, 'utf8')
    } catch {
      return null
    }
  }

  const result = selectModules({
    eventName,
    headRef: process.env.GITHUB_HEAD_REF ?? '',
    refName: process.env.GITHUB_REF_NAME ?? '',
    labels: process.env.PR_LABELS ?? '',
    changedFiles,
    loadedModules,
    graph,
    fullMatrix,
    readBaseFile,
    readHeadFile,
  })

  writeGitHubOutput(process.env.GITHUB_OUTPUT, {
    matrix: JSON.stringify(result.matrix),
    modules: JSON.stringify(result.modules),
    has_modules: String(result.has_modules),
    full: String(result.full),
    reason: result.reason,
  })
  writeStepSummary(process.env.GITHUB_STEP_SUMMARY, result, fullMatrix.include.length)

  console.log(`[select-modules] mode=${result.full ? 'full' : 'filtered'} jobs=${result.matrix.include.length}/${fullMatrix.include.length} — ${result.reason}`)
}

if (process.argv[1] && pathResolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main()
}
