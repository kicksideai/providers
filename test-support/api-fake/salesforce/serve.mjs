// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// node serve.mjs --directory <dir> --control-port <port> [-- <command> [args...]]
// Serves the Salesforce orgs on 127.0.0.1:443. With a command, runs it with the stand-in's authority trusted and
// exits with its code.
import { spawn } from 'node:child_process'
import { assertLoopback, listen } from '../base.mjs'
import { createSalesforceStandIn, HOSTS } from './index.mjs'

const argv = process.argv.slice(2)
const split = argv.indexOf('--')
const flags = split < 0 ? argv : argv.slice(0, split)
const command = split < 0 ? [] : argv.slice(split + 1)
const flag = (name, fallback) => (flags.includes(name) ? flags[flags.indexOf(name) + 1] : fallback)

await assertLoopback(HOSTS)
const directory = flag('--directory')
if (!directory) throw new Error('--directory is required')
const server = await listen(createSalesforceStandIn(), { directory, controlPort: Number(flag('--control-port', 19148)) })
console.log('Salesforce stand-in: control ' + server.control + ', trust ' + server.bundle)

if (command.length) {
  const child = spawn(command[0], command.slice(1), { stdio: 'inherit', env: { ...process.env, SSL_CERT_FILE: server.bundle } })
  child.on('error', error => { console.error(error.message); process.exit(1) })
  child.on('exit', code => server.close().then(() => process.exit(code ?? 1)))
}
