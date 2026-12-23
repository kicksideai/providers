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
    'release-please-config.json',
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
