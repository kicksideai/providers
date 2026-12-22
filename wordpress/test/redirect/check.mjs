#!/usr/bin/env node
// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Run with unshare -Urn node check.mjs /absolute/path/to/wippy.
import assert from 'node:assert/strict'
import { execFileSync, spawn } from 'node:child_process'
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs'
import http from 'node:http'
import https from 'node:https'
import { join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const FIXTURE = fileURLToPath(new URL('.', import.meta.url))
// These addresses are assigned to loopback in a namespace without external interfaces.
const SITES = ['8.8.4.4', '8.8.8.8', '10.77.0.2', '127.0.0.1']
const AUTH = 'Basic Zml4dHVyZTpkdW1teQ=='
const TARGETS = {
  private: 'https://10.77.0.2:18443',
  loopback: 'https://127.0.0.1:18443',
  downgrade: 'http://8.8.4.4:18080',
  unrelated: 'https://8.8.8.8:18443',
  same: 'https://8.8.4.4:18443',
}
const hits = []
const seen = (path, authorization) => hits.filter((hit) => hit.path === path && hit.authorization === authorization).length

function receive(request, response) {
  const path = request.url.replace(/^\//, '')
  hits.push({ path, authorization: request.headers.authorization ?? null })
  if (Object.hasOwn(TARGETS, path)) {
    response.writeHead(302, { Location: `${TARGETS[path]}/destination/${path}` })
  } else {
    response.writeHead(204)
  }
  response.end()
}

const listen = (server, port) => new Promise((done, failed) => {
  server.once('error', failed)
  server.listen(port, '0.0.0.0', done)
})

function test(binary, cwd, env) {
  return new Promise((done, failed) => {
    const child = spawn(binary, ['test', '-c'], { cwd, env, stdio: ['ignore', 'pipe', 'pipe'], timeout: 40000 })
    let stdout = ''
    let stderr = ''
    child.stdout.on('data', (data) => { stdout += data })
    child.stderr.on('data', (data) => { stderr += data })
    child.on('error', failed)
    child.on('close', (status) => status === 0 ? done(stdout)
      : failed(new Error(`wippy test exited with ${status}\n${stdout}${stderr}`)))
  })
}

async function run(binary, work) {
  const source = join(work, 'src')
  mkdirSync(source)
  copyFileSync(join(FIXTURE, 'index.yaml.fixture'), join(source, '_index.yaml'))
  copyFileSync(join(FIXTURE, 'probe.lua'), join(source, 'probe.lua'))
  copyFileSync(join(FIXTURE, '../../src/security/_index.yaml'), join(source, 'policies.yaml'))
  writeFileSync(join(work, 'wippy.yaml'), 'organization: kickside\nmodule: wordpress-redirect-regression\n')
  writeFileSync(join(work, 'wippy.lock'), 'version: v1\nmodules: []\n')
  writeFileSync(join(work, '.wippy.yaml'),
    'version: "1.0"\nsecurity: {strict_mode: false}\ndirectories: {modules: .wippy, src: ./src}\n')
  const certificate = join(work, 'fixture.crt')
  const key = join(work, 'fixture.key')
  execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1',
    '-subj', '/CN=WordPress fixture', '-addext', `subjectAltName=${SITES.map((site) => `IP:${site}`).join(',')}`,
    '-keyout', key, '-out', certificate], { stdio: 'pipe' })
  const servers = [
    https.createServer({ cert: readFileSync(certificate), key: readFileSync(key) }, receive),
    http.createServer(receive),
  ]
  try {
    await listen(servers[0], 18443)
    await listen(servers[1], 18080)
    const output = await test(binary, work, { ...process.env, SSL_CERT_FILE: certificate, NO_PROXY: '*', TMPDIR: work })
    const evidence = `${JSON.stringify(hits)}\n${output}`
    for (const name of Object.keys(TARGETS)) assert.equal(seen(name, AUTH), 1, evidence)
    for (const name of ['private', 'loopback', 'downgrade']) {
      assert.ok(output.includes(`RESULT ${name} denied`), output)
      assert.ok(!hits.some((hit) => hit.path === `destination/${name}`), evidence)
    }
    for (const [name, authorization] of [['unrelated', null], ['same', AUTH]]) {
      assert.ok(output.includes(`RESULT ${name} 204`), output)
      assert.deepEqual(hits.filter((hit) => hit.path === `destination/${name}`).map((hit) => hit.authorization),
        [authorization], evidence)
    }
    console.log('Private and loopback: denied, zero destination requests')
    console.log('HTTP downgrade: denied, zero destination requests')
    console.log('Unrelated HTTPS: one destination request, no Authorization')
  } finally {
    for (const server of servers) {
      server.closeAllConnections()
      server.close()
    }
  }
}

// /proc/net/dev lists every interface of this network namespace, the ones that are down included.
const interfaces = readFileSync('/proc/net/dev', 'utf8').split('\n').slice(2)
  .map((line) => line.split(':')[0].trim()).filter(Boolean)
if (interfaces.length !== 1 || interfaces[0] !== 'lo') {
  console.error('Run in a new network namespace with only the loopback interface')
  process.exit(1)
}
execFileSync('ip', ['link', 'set', 'lo', 'up'])
for (const site of SITES.slice(0, -1)) execFileSync('ip', ['addr', 'add', `${site}/32`, 'dev', 'lo'])
const binary = realpathSync(resolve(process.argv[2]))
const directory = mkdtempSync(join(process.cwd(), 'wordpress-redirect-'))
try {
  await run(binary, directory)
} finally {
  rmSync(directory, { recursive: true, force: true })
}
