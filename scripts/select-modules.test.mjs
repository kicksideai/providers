// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { resolve as pathResolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import {
  buildDependencyGraph,
  computeAffectedModules,
  loadMatrix,
  loadModules,
  selectModules,
} from './select-modules.mjs'

const REPO_ROOT = pathResolve(fileURLToPath(new URL('..', import.meta.url)))
const loadedModules = loadModules(REPO_ROOT)
const fullMatrix = loadMatrix(REPO_ROOT)
const graph = buildDependencyGraph(REPO_ROOT, loadedModules)
const allModules = [...loadedModules.modules.keys()].sort()

test('module-matrix.json covers every module declared in modules.json with unique keys and compact output', () => {
  const matrixModules = new Set(fullMatrix.include.map((row) => row.module))
  for (const mod of allModules) {
    assert.ok(matrixModules.has(mod), `missing matrix entries for module ${mod}`)
  }
  for (const mod of matrixModules) {
    assert.ok(loadedModules.modules.has(mod), `matrix references undeclared module ${mod}`)
  }
  const seenKeys = new Set()
  for (const row of fullMatrix.include) {
    const key = `${row.module}:${row.engine}:${row.shard ?? ''}`
    assert.ok(!seenKeys.has(key), `duplicate matrix key ${key}`)
    seenKeys.add(key)
    assert.ok(typeof row.commands === 'string' && row.commands.trim().length > 0, `missing commands for ${key}`)
  }
  const fullRes = selectModules({ eventName: 'push', refName: 'main', loadedModules, graph, fullMatrix })
  assert.ok(fullRes.matrix.include.every((row) => row.commands === undefined))
  assert.ok(JSON.stringify(fullRes.matrix).length < 16384)
})

test('leaf provider source change selects only that leaf provider', () => {
  const res = selectModules({
    eventName: 'pull_request',
    headRef: 'fix/kb10-doc',
    changedFiles: ['kb10/src/store.lua'],
    loadedModules,
    graph,
    fullMatrix,
  })
  assert.equal(res.full, false)
  assert.deepEqual(res.modules, ['kb10'])
  assert.equal(res.has_modules, true)
  assert.equal(res.matrix.include.length, 2)
  assert.ok(res.matrix.include.every((row) => row.module === 'kb10'))
})

test('upstream shared provider change fans out transitively to dependent providers', () => {
  const ptRes = selectModules({
    eventName: 'pull_request',
    headRef: 'fix/provider-text',
    changedFiles: ['provider-text/src/trim.lua'],
    loadedModules,
    graph,
    fullMatrix,
  })
  assert.equal(ptRes.full, false)
  for (const expected of ['provider-text', 'github', 'slack', 'discord', 'webscout', 'webscout-brave', 'webscout-tavily']) {
    assert.ok(ptRes.modules.includes(expected), `expected ${expected} in provider-text fan-out`)
  }
  assert.equal(ptRes.modules.includes('kb10'), false)

  const siRes = selectModules({
    eventName: 'pull_request',
    headRef: 'fix/search-index',
    changedFiles: ['search-index/src/index.lua'],
    loadedModules,
    graph,
    fullMatrix,
  })
  assert.deepEqual(siRes.modules, ['kb10', 'memory', 'search-index'])

  const wsRes = selectModules({
    eventName: 'pull_request',
    headRef: 'fix/webscout',
    changedFiles: ['webscout/src/config.lua'],
    loadedModules,
    graph,
    fullMatrix,
  })
  assert.deepEqual(wsRes.modules, ['webscout', 'webscout-brave', 'webscout-tavily'])
})

test('transitive reverse-dependency closure propagates across multiple hops', () => {
  const syntheticGraph = {
    srcConsumers: new Map([
      ['core-a', new Set(['mid-b'])],
      ['mid-b', new Set(['leaf-c'])],
      ['leaf-c', new Set()],
      ['other-d', new Set()],
    ]),
    harnessConsumers: new Map([
      ['leaf-c', new Set(['harness-e'])],
    ]),
  }
  const affected = computeAffectedModules(new Set(['core-a']), new Set(), syntheticGraph)
  assert.deepEqual(affected, ['core-a', 'harness-e', 'leaf-c', 'mid-b'])
})

test('test-only change inside a shared provider selects only that provider', () => {
  const res = selectModules({
    eventName: 'pull_request',
    headRef: 'test/search-index',
    changedFiles: ['search-index/test/search_test.lua'],
    loadedModules,
    graph,
    fullMatrix,
  })
  assert.equal(res.full, false)
  assert.deepEqual(res.modules, ['search-index'])
})

test('repo-wide or shared files fall back to full matrix', () => {
  for (const file of [
    '.github/workflows/ci.yml',
    'scripts/select-modules.mjs',
    'package.json',
    'Makefile',
    '.github/modules.json',
    '.github/module-matrix.json',
    'tests/secret-dependencies.test.mjs',
  ]) {
    const res = selectModules({
      eventName: 'pull_request',
      headRef: 'chore/ci-update',
      changedFiles: ['kb10/src/store.lua', file],
      loadedModules,
      graph,
      fullMatrix,
    })
    assert.equal(res.full, true, `expected full matrix for ${file}`)
    assert.deepEqual(res.modules, allModules)
    assert.equal(res.matrix.include.length, fullMatrix.include.length)
  }
})

test('release metadata files alone do not trigger full matrix', () => {
  const res = selectModules({
    eventName: 'pull_request',
    headRef: 'chore/release-meta',
    changedFiles: ['release-please-config.json', '.release-please-manifest.json'],
    loadedModules,
    graph,
    fullMatrix,
  })
  assert.equal(res.full, false)
  assert.deepEqual(res.modules, [])
  assert.equal(res.has_modules, false)
})

test('adding one new provider across modules.json, module-matrix.json, release configs, and Makefile selects only that module', () => {
  const baseModulesJson = JSON.stringify({
    version: 1,
    modules: {
      kb10: { path: 'kb10' },
      memory: { path: 'memory' },
    },
  })
  const headModulesJson = JSON.stringify({
    version: 1,
    modules: {
      kb10: { path: 'kb10' },
      memory: { path: 'memory' },
      acme: { path: 'acme' },
    },
  })
  const baseMatrixJson = JSON.stringify({
    include: [
      { module: 'kb10', engine: 'sqlite', commands: 'test' },
      { module: 'kb10', engine: 'postgres', commands: 'test' },
      { module: 'memory', engine: 'sqlite', commands: 'test' },
      { module: 'memory', engine: 'postgres', commands: 'test' },
    ],
  })
  const headMatrixJson = JSON.stringify({
    include: [
      { module: 'kb10', engine: 'sqlite', commands: 'test' },
      { module: 'kb10', engine: 'postgres', commands: 'test' },
      { module: 'memory', engine: 'sqlite', commands: 'test' },
      { module: 'memory', engine: 'postgres', commands: 'test' },
      { module: 'acme', engine: 'sqlite', commands: 'test' },
      { module: 'acme', engine: 'postgres', commands: 'test' },
    ],
  })
  const baseMakefile = 'MODULES := kb10 memory\n\nlint:\n\t@echo ok\n'
  const headMakefile = 'MODULES := acme kb10 memory\n\nlint:\n\t@echo ok\n'

  const synthModules = {
    modules: new Map([
      ['kb10', { key: 'kb10', path: 'kb10', identity: 'kickside/kb10' }],
      ['memory', { key: 'memory', path: 'memory', identity: 'kickside/memory' }],
      ['acme', { key: 'acme', path: 'acme', identity: 'kickside/acme' }],
    ]),
    identityToKey: new Map([
      ['kickside/kb10', 'kb10'],
      ['kickside/memory', 'memory'],
      ['kickside/acme', 'acme'],
    ]),
    pathsByLengthDesc: [
      { key: 'memory', path: 'memory' },
      { key: 'acme', path: 'acme' },
      { key: 'kb10', path: 'kb10' },
    ],
  }
  const synthGraph = {
    srcConsumers: new Map([['kb10', new Set()], ['memory', new Set()], ['acme', new Set()]]),
    harnessConsumers: new Map([['kb10', new Set()], ['memory', new Set()], ['acme', new Set()]]),
  }
  const synthMatrix = JSON.parse(headMatrixJson)
  const baseFiles = {
    '.github/modules.json': baseModulesJson,
    '.github/module-matrix.json': baseMatrixJson,
    Makefile: baseMakefile,
  }
  const headFiles = {
    '.github/modules.json': headModulesJson,
    '.github/module-matrix.json': headMatrixJson,
    Makefile: headMakefile,
  }

  const res = selectModules({
    eventName: 'pull_request',
    headRef: 'feat/acme',
    changedFiles: [
      'acme/src/api.lua',
      'acme/wippy.yaml',
      '.github/modules.json',
      '.github/module-matrix.json',
      'release-please-config.json',
      '.release-please-manifest.json',
      'Makefile',
    ],
    loadedModules: synthModules,
    graph: synthGraph,
    fullMatrix: synthMatrix,
    readBaseFile: (f) => baseFiles[f] ?? null,
    readHeadFile: (f) => headFiles[f] ?? null,
  })
  assert.equal(res.full, false)
  assert.deepEqual(res.modules, ['acme'])
  assert.equal(res.matrix.include.length, 2)
  assert.ok(res.matrix.include.every((row) => row.module === 'acme'))

  // Changing a shared recipe in Makefile must still fall back to full.
  const recipeChange = selectModules({
    eventName: 'pull_request',
    headRef: 'chore/makefile-recipe',
    changedFiles: ['acme/src/api.lua', 'Makefile'],
    loadedModules: synthModules,
    graph: synthGraph,
    fullMatrix: synthMatrix,
    readBaseFile: (f) => f === 'Makefile' ? baseMakefile : baseFiles[f] ?? null,
    readHeadFile: (f) => f === 'Makefile' ? 'MODULES := acme kb10 memory\n\nlint:\n\t@echo changed\n' : headFiles[f] ?? null,
  })
  assert.equal(recipeChange.full, true)

  // Removing a module from modules.json must fall back to full.
  const removal = selectModules({
    eventName: 'pull_request',
    headRef: 'chore/remove-memory',
    changedFiles: ['.github/modules.json'],
    loadedModules: synthModules,
    graph: synthGraph,
    fullMatrix: synthMatrix,
    readBaseFile: () => headModulesJson,
    readHeadFile: () => baseModulesJson,
  })
  assert.equal(removal.full, true)

  // Modifying a top-level field in modules.json must fall back to full.
  const topLevel = selectModules({
    eventName: 'pull_request',
    headRef: 'chore/modules-version',
    changedFiles: ['.github/modules.json'],
    loadedModules: synthModules,
    graph: synthGraph,
    fullMatrix: synthMatrix,
    readBaseFile: () => baseModulesJson,
    readHeadFile: () => JSON.stringify({ version: 2, modules: { kb10: { path: 'kb10' }, memory: { path: 'memory' } } }),
  })
  assert.equal(topLevel.full, true)
})

test('push, workflow_dispatch, workflow_call, release-please, and release-labeled PRs always run full matrix', () => {
  for (const ctx of [
    { eventName: 'push', refName: 'main', changedFiles: ['kb10/src/store.lua'] },
    { eventName: 'workflow_dispatch', refName: 'main', changedFiles: ['kb10/src/store.lua'] },
    { eventName: 'workflow_call', refName: 'main', changedFiles: ['kb10/src/store.lua'] },
    { eventName: 'pull_request', headRef: 'release-please--branches--main', changedFiles: ['kb10/src/store.lua'] },
    { eventName: 'pull_request', headRef: 'feat/x', labels: ['release'], changedFiles: ['kb10/src/store.lua'] },
  ]) {
    const res = selectModules({ ...ctx, loadedModules, graph, fullMatrix })
    assert.equal(res.full, true)
    assert.equal(res.matrix.include.length, fullMatrix.include.length)
  }
})

test('docs-only PR skips module matrix while module src/README.md still selects its module', () => {
  const docsOnly = selectModules({
    eventName: 'pull_request',
    headRef: 'docs/readme',
    changedFiles: ['README.md', 'docs/overview.md', 'kb10/README.md', 'kb10/CHANGELOG.md'],
    loadedModules,
    graph,
    fullMatrix,
  })
  assert.equal(docsOnly.full, false)
  assert.deepEqual(docsOnly.modules, [])
  assert.deepEqual(docsOnly.matrix, { include: [] })
  assert.equal(docsOnly.has_modules, false)

  const srcReadme = selectModules({
    eventName: 'pull_request',
    headRef: 'docs/module-src-readme',
    changedFiles: ['github/src/README.md'],
    loadedModules,
    graph,
    fullMatrix,
  })
  assert.equal(srcReadme.full, false)
  assert.deepEqual(srcReadme.modules, ['github'])
  assert.equal(srcReadme.has_modules, true)
})
