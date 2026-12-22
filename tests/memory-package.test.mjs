// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { existsSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT = fileURLToPath(new URL('..', import.meta.url))
const MIGRATIONS = join(ROOT, 'memory/src/migrations')
const digest = (data) => createHash('sha256').update(data).digest('hex')
const migration = (name) => readFileSync(join(MIGRATIONS, name))

test('the published schema migration is immutable', () => {
  assert.equal(digest(migration('01_memory_schema.lua')), 'a3d49b0fc9bcf37f58a5fc3d538e5f5972de57897fa2584b85db4293715b3fd6')
  assert.equal(digest(migration('_fn_01_memory_schema.lua')), '1370344229d72d447c9884ca2f1be95d915e00af9ff32ad8b4837eba3002ed54')
  assert.equal(digest(migration('_index.yaml').subarray(0, 845)), '5307cfe19c9d3c2f823b1da7de125e050fe35899c7806d2ecdac1cf3b1b1928d')
})

test('the published forward schema is immutable', () => {
  const source = migration('01_memory_schema.lua')
  const at = source.indexOf('local DROP = {')
  assert.equal(digest(at < 0 ? source : source.subarray(0, at)), '26daa355c65233ba08720f9795f48eb0bd7947f215dfd7792ec3fb8444b4434e')
})

test('one memory package is published', () => {
  assert.equal(existsSync(join(ROOT, 'memory-kb')), false)
  const config = JSON.parse(readFileSync(join(ROOT, 'release-please-config.json'), 'utf8'))
  assert.ok('memory' in config.packages)
  assert.ok(!('memory-kb' in config.packages))
  for (const file of ['Makefile', '.github/workflows/ci.yml']) {
    assert.ok(!readFileSync(join(ROOT, file), 'utf8').includes('memory-kb'), file)
  }
})
