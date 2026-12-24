// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// A vendor API stand-in under the vendor's real host names. The job resolves the hosts to loopback; this server answers
// them over TLS with a certificate of its own authority, checks every request against the vendor's description, holds the
// access tokens it accepts and records each request the description does not admit.
//
// Control (plain HTTP, JSON):
//   POST /_fake/reset
//   POST /_fake/tokens   { access_token, refresh_token?, scopes[] }
//   POST /_fake/revoke   { access_token? }          the person withdraws the grant
//   POST /_fake/limit    { service, requests }      the next requests to the service meet its quota
//   GET  /_fake/requests
//   GET  /_fake/violations
//   any other /_fake/ path is the service's own state
import { execFile } from 'node:child_process'
import { lookup } from 'node:dns/promises'
import { existsSync } from 'node:fs'
import { readFile, writeFile, mkdir } from 'node:fs/promises'
import { createServer as createHttpServer } from 'node:http'
import { createServer as createTlsServer } from 'node:https'
import { join } from 'node:path'
import { promisify } from 'node:util'

const exec = promisify(execFile)
const SYSTEM_ROOTS = ['/etc/ssl/certs/ca-certificates.crt', '/etc/pki/tls/certs/ca-bundle.crt', '/etc/ssl/cert.pem']

export async function makeCertificates(directory, hosts) {
  await mkdir(directory, { recursive: true })
  const openssl = (...args) => exec('openssl', args, { cwd: directory })
  await openssl('req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2', '-subj', '/CN=Vendor stand-in CA', '-keyout', 'ca.key', '-out', 'ca.pem')
  await writeFile(join(directory, 'leaf.cnf'), `subjectAltName=${hosts.map(host => 'DNS:' + host).join(',')}\nextendedKeyUsage=serverAuth\n`)
  await openssl('req', '-newkey', 'rsa:2048', '-nodes', '-subj', '/CN=' + hosts[0], '-keyout', 'leaf.key', '-out', 'leaf.csr')
  await openssl('x509', '-req', '-in', 'leaf.csr', '-CA', 'ca.pem', '-CAkey', 'ca.key', '-CAcreateserial', '-days', '2', '-extfile', 'leaf.cnf', '-out', 'leaf.pem')
  const roots = SYSTEM_ROOTS.find(path => existsSync(path))
  if (!roots) throw new Error('no system CA bundle found in ' + SYSTEM_ROOTS.join(', '))
  await writeFile(join(directory, 'bundle.pem'), (await readFile(roots, 'utf8')) + '\n' + await readFile(join(directory, 'ca.pem'), 'utf8'))
  return { key: await readFile(join(directory, 'leaf.key')), cert: await readFile(join(directory, 'leaf.pem')), bundle: join(directory, 'bundle.pem') }
}

export async function assertLoopback(hosts) {
  for (const host of hosts) {
    const addresses = await lookup(host, { all: true }).catch(() => [])
    if (!addresses.length || addresses.some(item => !/^127\./.test(item.address) && item.address !== '::1')) {
      throw new Error(host + ' must resolve to loopback where the stand-in runs')
    }
  }
}

export const answer = (status, body, headers = {}) => ({ status, body, headers })

async function readBody(request) {
  const chunks = []
  for await (const chunk of request) chunks.push(chunk)
  return Buffer.concat(chunks).toString()
}

// createStandIn(service) -> { handle(request) , control(method, path, body), tokens }
// service = { hosts, routes(host) -> description, handle(context), limited(name), tokenEndpoint?, control, reset,
//             unauthenticated() , forbidden(reason) }
export function createStandIn(service, { resolveToken } = {}) {
  const tokens = new Map()
  const limits = new Map()
  const requests = []
  const violations = []

  const held = async token => (token ? tokens.get(token) ?? await resolveToken?.(token) : undefined)

  async function handle({ verb, host, url, headers, text }) {
    const parsed = new URL(url, 'https://' + host)
    const found = service.route(host, verb, parsed.pathname)
    const violation = problems => violations.push({ host, verb, path: parsed.pathname, problems })
    if (!found) {
      violation(['the operation is not described'])
      return answer(404, { error: { code: 404, message: 'Not Found', status: 'NOT_FOUND' } })
    }
    if (found.token) return found.token({ text, headers, tokens })
    let body
    if (text) {
      try { body = JSON.parse(text) } catch {
        violation(['the body is not JSON'])
        return answer(400, { error: { code: 400, message: 'Invalid JSON payload received.', status: 'INVALID_ARGUMENT' } })
      }
    }
    const grant = await held(/^Bearer (.+)$/.exec(headers.authorization ?? '')?.[1])
    if (!grant || grant.revoked) return service.unauthenticated()
    if (!(found.method.scopes ?? []).some(scope => grant.scopes.includes(scope))) return service.insufficientScope()
    const problems = found.description.requestProblems(found.method, parsed.searchParams, body)
    if (problems.length) {
      violation(problems)
      return answer(400, { error: { code: 400, message: problems.join('; '), status: 'INVALID_ARGUMENT' } })
    }
    if ((limits.get(found.service) ?? 0) > 0) {
      limits.set(found.service, limits.get(found.service) - 1)
      return service.limited(found.service)
    }
    const reply = found.respond({ params: found.params, query: parsed.searchParams, body, grant, violation })
    if (reply.status === 200) {
      const wrong = found.description.answerProblems(found.method, reply.body)
      if (wrong.length) violation(wrong)
    }
    return reply
  }

  function control(verb, path, body) {
    if (path === '/_fake/reset') {
      tokens.clear(); limits.clear(); requests.length = 0; violations.length = 0
      service.reset()
      return answer(200, {})
    }
    if (path === '/_fake/tokens' && verb === 'POST') {
      tokens.set(body.access_token, { scopes: body.scopes ?? [], refresh_token: body.refresh_token, revoked: false })
      return answer(200, {})
    }
    if (path === '/_fake/revoke' && verb === 'POST') {
      for (const [token, grant] of tokens) if (!body.access_token || token === body.access_token) grant.revoked = true
      return answer(200, {})
    }
    if (path === '/_fake/limit' && verb === 'POST') {
      limits.set(body.service, body.requests)
      return answer(200, {})
    }
    if (path === '/_fake/requests') return answer(200, { requests })
    if (path === '/_fake/violations') return answer(200, { violations })
    return service.control(verb, path, body) ?? answer(404, { error: 'unknown control path' })
  }

  async function serve(request, response) {
    const text = await readBody(request)
    const host = String(request.headers.host ?? '').replace(/:\d+$/, '').toLowerCase()
    let reply
    try {
      reply = await handle({ verb: request.method, host, url: request.url, headers: request.headers, text })
    } catch (error) {
      violations.push({ host, verb: request.method, path: request.url, problems: [String(error.stack ?? error)] })
      reply = answer(500, { error: { code: 500, message: 'stand-in failure', status: 'INTERNAL' } })
    }
    requests.push({ host, method: request.method, url: request.url, body: text, status: reply.status })
    send(response, reply)
  }

  function send(response, reply) {
    const text = JSON.stringify(reply.body)
    response.writeHead(reply.status, { 'Content-Type': 'application/json; charset=UTF-8', 'Content-Length': Buffer.byteLength(text), ...reply.headers })
    response.end(text)
  }

  async function serveControl(request, response) {
    const text = await readBody(request)
    let reply
    try {
      reply = control(request.method, new URL(request.url, 'http://x').pathname, text ? JSON.parse(text) : {})
    } catch (error) {
      reply = answer(400, { error: String(error.message ?? error) })
    }
    send(response, reply)
  }

  return { serve, serveControl, handle, control, hosts: service.hosts }
}

export async function listen(standIn, { directory, port = 443, controlPort = 0 }) {
  const tls = await makeCertificates(directory, standIn.hosts)
  const server = createTlsServer({ key: tls.key, cert: tls.cert }, standIn.serve)
  const controlServer = createHttpServer(standIn.serveControl)
  for (const [target, at] of [[server, port], [controlServer, controlPort]]) {
    await new Promise((done, fail) => { target.once('error', fail); target.listen(at, '127.0.0.1', done) })
  }
  return {
    bundle: tls.bundle,
    control: 'http://127.0.0.1:' + controlServer.address().port,
    async close() {
      for (const target of [server, controlServer]) {
        target.closeAllConnections?.()
        await new Promise(done => target.close(done))
      }
    },
  }
}
