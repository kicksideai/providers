// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { mkdtemp, rm } from 'node:fs/promises'
import { request } from 'node:https'
import { fileURLToPath } from 'node:url'
import { test } from 'node:test'
import { listen } from '../base.mjs'
import { loadPublishedExamples } from './published.mjs'
import { createSalesforceStandIn, ORG, SANDBOX, SECOND, APP, CALLBACK } from './index.mjs'
import queries from './queries.json' with { type: 'json' }

const VERSION = 'v68.0'
const DATA = '/services/data/' + VERSION
const VERIFIER = 'verifier-'.repeat(6)
const challenge = createHash('sha256').update(VERIFIER).digest('base64url')

const make = () => createSalesforceStandIn()

const call = (fake, url, { token, verb = 'GET', host = ORG.host, text, headers = {} } = {}) =>
  fake.handle({ verb, host, url, text: text ?? '', headers: { ...(token ? { authorization: 'Bearer ' + token } : {}), ...headers } })
const control = (fake, path, body = {}) => {
  const reply = fake.control('POST', path, body)
  assert.equal(reply.status, 200, path + ' ' + JSON.stringify(reply.body))
  return reply.body
}
const violations = fake => fake.control('GET', '/_fake/violations').body.violations
const form = (fake, values, host = ORG.host) => call(fake, '/services/oauth2/token',
  { verb: 'POST', host, text: new URLSearchParams(values).toString(), headers: { 'content-type': 'application/x-www-form-urlencoded' } })

function authorizeUrl(overrides = {}, host = ORG.host) {
  const params = { response_type: 'code', client_id: APP.client_id, redirect_uri: CALLBACK, state: 's 1',
    scope: 'api refresh_token openid', code_challenge: challenge, code_challenge_method: 'S256', ...overrides }
  return 'https://' + host + '/services/oauth2/authorize?' + new URLSearchParams(params)
}

const approve = (fake, overrides, user = 'admin', host = ORG.host) => {
  const location = new URL(control(fake, '/_fake/sf/authorize', { url: authorizeUrl(overrides, host), user }).location)
  return location.searchParams
}

const exchange = (code, more = {}) => ({ grant_type: 'authorization_code', code, client_id: APP.client_id,
  client_secret: APP.client_secret, redirect_uri: CALLBACK, code_verifier: VERIFIER, ...more })
const refresh = (refresh_token, more = {}) => ({ grant_type: 'refresh_token', refresh_token, client_id: APP.client_id,
  client_secret: APP.client_secret, ...more })

async function signIn(fake, user = 'admin', scope, host = ORG.host) {
  const code = approve(fake, scope ? { scope } : {}, user, host).get('code')
  const reply = await form(fake, exchange(code), host)
  assert.equal(reply.status, 200, JSON.stringify(reply.body))
  return reply.body
}

const soql = (fake, token, text, options) => call(fake, DATA + '/query/?q=' + encodeURIComponent(text), { token, ...options })

test('sign-in answers the published token fields and the org address', async () => {
  const fake = make()
  const granted = await signIn(fake)
  assert.equal(granted.instance_url, 'https://' + ORG.host)
  assert.equal(granted.token_type, 'Bearer')
  assert.equal(granted.scope, 'api refresh_token openid')
  assert.ok(granted.access_token && granted.refresh_token && granted.issued_at && granted.id_token)
  assert.equal(granted.expires_in, undefined)
  assert.equal(granted.id, 'https://login.salesforce.com/id/' + ORG.id + '/' + ORG.users.admin.id)
  assert.deepEqual(violations(fake), [])
})

test('the code needs its verifier, its callback and the secret, and works once', async () => {
  const fake = make()
  const code = () => approve(fake).get('code')
  assert.equal((await form(fake, exchange(code(), { code_verifier: 'other-'.repeat(9) }))).body.error, 'invalid_grant')
  assert.equal((await form(fake, exchange(code(), { redirect_uri: CALLBACK + '/x' }))).body.error, 'redirect_uri_mismatch')
  assert.equal((await form(fake, exchange(code(), { client_secret: 'wrong' }))).body.error, 'invalid_client')
  assert.equal((await form(fake, exchange(code(), { client_id: 'wrong' }))).body.error, 'invalid_client_id')
  const once = code()
  assert.equal((await form(fake, exchange(once))).status, 200)
  assert.equal((await form(fake, exchange(once))).body.error, 'invalid_grant')
})

test('authorize asks for PKCE and the registered callback, and a refusal comes back with the state', async () => {
  const fake = make()
  const refused = overrides => fake.control('POST', '/_fake/sf/authorize', { url: authorizeUrl(overrides), user: 'admin' })
  assert.equal(refused({ code_challenge: '' }).status, 400)
  assert.equal(refused({ redirect_uri: 'https://elsewhere.example.test/cb' }).status, 400)
  assert.equal(refused({ scope: 'api web' }).status, 400)
  const back = new URL(control(fake, '/_fake/sf/authorize', { url: authorizeUrl(), user: 'admin', deny: true }).location)
  assert.equal(back.searchParams.get('error'), 'access_denied')
  assert.equal(back.searchParams.get('state'), 's 1')
  const blocked = new URL(control(fake, '/_fake/sf/authorize', { url: authorizeUrl(), user: 'unassigned' }).location)
  assert.equal(blocked.searchParams.get('error'), 'access_denied')
})

test('a refresh rotates the token, and using a rotated one ends the connection', async () => {
  const fake = make()
  const first = await signIn(fake)
  const second = (await form(fake, refresh(first.refresh_token))).body
  assert.notEqual(second.refresh_token, first.refresh_token)
  assert.equal((await soql(fake, second.access_token, 'SELECT Id FROM Account')).status, 200)
  const reuse = await form(fake, refresh(first.refresh_token))
  assert.equal(reuse.status, 400)
  assert.equal(reuse.body.error, 'invalid_grant')
  assert.equal((await form(fake, refresh(second.refresh_token))).body.error, 'invalid_grant')
  const dead = await soql(fake, second.access_token, 'SELECT Id FROM Account')
  assert.equal(dead.status, 401)
  assert.equal(dead.body[0].errorCode, 'INVALID_SESSION_ID')
})

test('ending the approvals ends sessions and refresh', async () => {
  const fake = make()
  const held = await signIn(fake)
  control(fake, '/_fake/sf/disconnect')
  assert.equal((await soql(fake, held.access_token, 'SELECT Id FROM Account')).status, 401)
  assert.equal((await form(fake, refresh(held.refresh_token))).body.error, 'invalid_grant')
})

test('thirty idle days end the connection and use keeps it', async () => {
  const fake = make()
  let held = (await signIn(fake)).refresh_token
  for (let round = 0; round < 3; round++) {
    control(fake, '/_fake/sf/advance', { seconds: 29 * 86400 })
    const next = await form(fake, refresh(held))
    assert.equal(next.status, 200)
    held = next.body.refresh_token
  }
  control(fake, '/_fake/sf/advance', { seconds: 30 * 86400 + 1 })
  assert.equal((await form(fake, refresh(held))).body.error, 'invalid_grant')
})

test('a sixth approval of one person ends the oldest', async () => {
  const fake = make()
  const grants = []
  for (let index = 0; index < 6; index++) grants.push(await signIn(fake))
  assert.equal((await form(fake, refresh(grants[0].refresh_token))).body.error, 'invalid_grant')
  assert.equal((await form(fake, refresh(grants[1].refresh_token))).status, 200)
})

test('an expired session answers 401 until it is refreshed', async () => {
  const fake = make()
  const held = await signIn(fake)
  control(fake, '/_fake/sf/expire')
  assert.equal((await soql(fake, held.access_token, 'SELECT Id FROM Account')).status, 401)
  const next = (await form(fake, refresh(held.refresh_token))).body
  assert.equal((await soql(fake, next.access_token, 'SELECT Id FROM Account')).status, 200)
})

test('a token works only at its own org and only with the api scope', async () => {
  const fake = make()
  const held = await signIn(fake)
  assert.equal((await soql(fake, held.access_token, 'SELECT Id FROM Account', { host: SECOND.host })).status, 401)
  const narrow = await signIn(fake, 'admin', 'openid refresh_token')
  assert.equal((await soql(fake, narrow.access_token, 'SELECT Id FROM Account')).status, 403)
  const sandbox = await signIn(fake, 'admin', undefined, SANDBOX.host)
  assert.equal(sandbox.instance_url, 'https://' + SANDBOX.host)
  const who = await call(fake, '/services/oauth2/userinfo', { token: sandbox.access_token, host: SANDBOX.host })
  assert.equal(who.body.organization_id, SANDBOX.id)
})

test('userinfo names the person and the org', async () => {
  const fake = make()
  const held = await signIn(fake)
  const who = (await call(fake, '/services/oauth2/userinfo', { token: held.access_token })).body
  assert.equal(who.user_id, ORG.users.admin.id)
  assert.equal(who.organization_id, ORG.id)
  assert.equal(who.preferred_username, ORG.users.admin.username)
})

test('describe lists only what the person may see', async () => {
  const fake = make()
  const admin = await signIn(fake)
  const rep = await signIn(fake, 'rep')
  const objects = async token => (await call(fake, DATA + '/sobjects/', { token })).body.sobjects.map(row => row.name)
  assert.ok((await objects(admin.access_token)).includes('Opportunity'))
  assert.ok(!(await objects(rep.access_token)).includes('Opportunity'))
  const fields = async token => (await call(fake, DATA + '/sobjects/Contact/describe', { token })).body.fields.map(row => row.name)
  assert.ok((await fields(admin.access_token)).includes('Salary__c'))
  assert.ok(!(await fields(rep.access_token)).includes('Salary__c'))
  const hidden = await call(fake, DATA + '/sobjects/Opportunity/describe', { token: rep.access_token })
  assert.equal(hidden.status, 404)
  assert.equal(hidden.body[0].errorCode, 'NOT_FOUND')
  assert.deepEqual(violations(fake), [])
})

test('a record is read with the fields asked for', async () => {
  const fake = make()
  const rep = await signIn(fake, 'rep')
  const contact = (await soql(fake, rep.access_token, "SELECT Id FROM Contact WHERE LastName = 'ito'")).body.records[0]
  const row = await call(fake, DATA + '/sobjects/Contact/' + contact.Id + '?fields=FirstName,Email', { token: rep.access_token })
  assert.equal(row.body.FirstName, 'Mika')
  assert.equal(row.body.Email, 'mika.ito@globex.example')
  assert.deepEqual(Object.keys(row.body).sort(), ['Email', 'FirstName', 'attributes'])
  const all = (await call(fake, DATA + '/sobjects/Contact/' + contact.Id, { token: rep.access_token })).body
  assert.ok(!('Salary__c' in all))
  const secret = await call(fake, DATA + '/sobjects/Contact/' + contact.Id + '?fields=Salary__c', { token: rep.access_token })
  assert.equal(secret.status, 400)
  assert.equal(secret.body[0].errorCode, 'INVALID_FIELD')
  const missing = await call(fake, DATA + '/sobjects/Contact/003000000000999AAA', { token: rep.access_token })
  assert.equal(missing.status, 404)
  control(fake, '/_fake/sf/delete', { object: 'Contact', id: contact.Id })
  const gone = await call(fake, DATA + '/sobjects/Contact/' + contact.Id, { token: rep.access_token })
  assert.equal(gone.body[0].errorCode, 'ENTITY_IS_DELETED')
  assert.equal((await soql(fake, rep.access_token, "SELECT Id FROM Contact WHERE LastName = 'Ito'")).body.totalSize, 0)
})

test('every listed query form answers as recorded', async () => {
  const fake = make()
  const rep = await signIn(fake, 'rep')
  for (const item of queries.queries) {
    const before = violations(fake).length
    const reply = await soql(fake, rep.access_token, item.soql)
    const recorded = violations(fake).slice(before).flatMap(row => row.problems)
    if (item.outcome === 'unsupported') {
      assert.match(recorded.join(), /query form not supported by the fake/, item.soql)
    } else {
      assert.deepEqual(recorded, [], item.soql)
      const code = item.outcome === 'ok' ? 200 : 400
      assert.equal(reply.status, code, item.soql + ' ' + JSON.stringify(reply.body))
      if (item.outcome !== 'ok') assert.equal(reply.body[0].errorCode, item.outcome, item.soql)
      if ('rows' in item) assert.equal(reply.body.totalSize, item.rows, item.soql)
    }
  }
})

test('values compare the way Salesforce compares them', async () => {
  const fake = make()
  const rep = await signIn(fake)
  const names = async text => (await soql(fake, rep.access_token, text)).body.records.map(row => row.Name)
  assert.deepEqual(await names("SELECT Name FROM Account WHERE Name = 'GLOBEX'"), ['Globex'])
  assert.deepEqual(await names("SELECT Name FROM Account WHERE Name LIKE 'ini%'"), ['Initech'])
  assert.deepEqual(await names("SELECT Name FROM Account WHERE Name LIKE 'O\\'Brien\\_%'"), ["O'Brien_Partners"])
  assert.deepEqual(await names('SELECT Name FROM Account WHERE Website = null ORDER BY Name'), ["O'Brien_Partners"])
  assert.deepEqual(await names("SELECT Name FROM Account WHERE NumberOfEmployees > 100 ORDER BY Name DESC"), ['Initech', 'Globex'])
  assert.deepEqual(await names("SELECT Name FROM Account WHERE CreatedDate >= 2026-11-01T00:00:00Z AND (Name = 'Initech' OR Name = 'Globex') ORDER BY Name"), ['Globex', 'Initech'])
  assert.deepEqual(await names("SELECT Name FROM Account WHERE NOT (Name IN ('Globex', 'Initech')) ORDER BY Name"), ["O'Brien_Partners"])
  const row = (await soql(fake, rep.access_token, "SELECT Name, Account.Name, Owner.Name FROM Contact WHERE Email = 'mika.ito@globex.example'")).body.records[0]
  assert.equal(row.Account.Name, 'Globex')
  assert.equal(row.Account.attributes.type, 'Account')
  assert.equal(row.Owner.Name, 'Alex Doe')
  const count = (await soql(fake, rep.access_token, 'SELECT COUNT() FROM Contact')).body
  assert.equal(count.totalSize, 3)
  assert.deepEqual(count.records, [])
})

test('a long result is read over the next-page link', async () => {
  const fake = make()
  const held = await signIn(fake)
  control(fake, '/_fake/sf/settings', { batch: 2 })
  const first = (await soql(fake, held.access_token, 'SELECT Id FROM Contact ORDER BY Id')).body
  assert.equal(first.done, false)
  assert.equal(first.records.length, 2)
  assert.equal(first.totalSize, 3)
  const last = (await call(fake, first.nextRecordsUrl, { token: held.access_token })).body
  assert.equal(last.done, true)
  assert.equal(last.records.length, 1)
  const bad = await call(fake, DATA + '/query/01g000000000000-9999', { token: held.access_token })
  assert.equal(bad.body[0].errorCode, 'INVALID_QUERY_LOCATOR')
})

test('limits count every call and end the day', async () => {
  const fake = make()
  const held = await signIn(fake)
  control(fake, '/_fake/sf/settings', { daily: 15000, used: 14997 })
  const limits = await call(fake, DATA + '/limits', { token: held.access_token })
  assert.equal(limits.headers['Sforce-Limit-Info'], 'api-usage=14998/15000')
  assert.deepEqual(limits.body.DailyApiRequests, { Max: 15000, Remaining: 2 })
  const counts = await call(fake, DATA + '/limits/recordCount?sObjects=Account,Contact', { token: held.access_token })
  assert.deepEqual(counts.body.sObjects, [{ count: 3, name: 'Account' }, { count: 3, name: 'Contact' }])
  assert.equal((await soql(fake, held.access_token, 'SELECT Id FROM Account')).status, 200)
  const over = await soql(fake, held.access_token, 'SELECT Id FROM Account')
  assert.equal(over.status, 403)
  assert.equal(over.body[0].errorCode, 'REQUEST_LIMIT_EXCEEDED')
  assert.deepEqual(violations(fake), [])
})

test('armed faults answer once each', async () => {
  const fake = make()
  const held = await signIn(fake)
  control(fake, '/_fake/sf/faults', { unavailable: 1 })
  assert.equal((await soql(fake, held.access_token, 'SELECT Id FROM Account')).status, 503)
  assert.equal((await soql(fake, held.access_token, 'SELECT Id FROM Account')).status, 200)
})

test('a request outside the description is recorded', async () => {
  const fake = make()
  const held = await signIn(fake)
  await call(fake, DATA + '/sobjects/Account', { token: held.access_token, verb: 'POST', text: '{}' })
  await call(fake, '/services/data/v1.0/limits', { token: held.access_token })
  await call(fake, DATA + '/query/?q=SELECT+Id+FROM+Account&all=true', { token: held.access_token })
  await call(fake, DATA + '/limits/recordCount', { token: held.access_token })
  assert.equal(violations(fake).length, 4)
  await assert.rejects(form(fake, refresh(held.refresh_token, { scope: 'api' })), /scope/)
})

test('answers use the field names of the published examples', async () => {
  const published = await loadPublishedExamples(process.env.SALESFORCE_DOCUMENTS
    ?? fileURLToPath(new URL('../../../salesforce/test/.local/salesforce-documents', import.meta.url)))
  const fake = make()
  const held = await signIn(fake)
  const within = (ours, theirs, label) => {
    for (const key of Object.keys(ours)) assert.ok(key in theirs, label + ' has ' + key + ', the published example does not')
  }
  const rotated = (await form(fake, refresh(held.refresh_token))).body
  const { refresh_token, ...refreshed } = rotated
  within(held, published.token, 'token')
  within(refreshed, published.refresh, 'refresh')
  within((await call(fake, '/services/oauth2/userinfo', { token: rotated.access_token })).body, published.userinfo, 'userinfo')
  const describe = (await call(fake, DATA + '/sobjects/Lead/describe', { token: rotated.access_token })).body
  within(describe, published.describe, 'describe')
  const field = new Set(published.describe.fields.flatMap(row => Object.keys(row)))
  for (const row of describe.fields) for (const key of Object.keys(row)) assert.ok(field.has(key), 'field key ' + key)
  const query = (await soql(fake, rotated.access_token, 'SELECT Id FROM Account')).body
  within(query, published.query, 'query')
  within(query.records[0].attributes, published.query.records[0].attributes, 'attributes')
  const counts = (await call(fake, DATA + '/limits/recordCount?sObjects=Account', { token: rotated.access_token })).body
  within(counts.sObjects[0], published.recordCount.sObjects[0], 'recordCount')
  assert.ok('DailyApiRequests' in published.limits)
})

test('the org answers under its own name over TLS', async () => {
  const directory = await mkdtemp(fileURLToPath(new URL('./.tls-', import.meta.url)))
  const server = await listen(make(), { directory, port: 19443 })
  try {
    const { readFile } = await import('node:fs/promises')
    const ca = await readFile(server.bundle)
    const status = await new Promise((done, fail) => {
      const req = request({ host: '127.0.0.1', port: 19443, servername: ORG.host, ca, path: DATA + '/limits',
        headers: { host: ORG.host } }, response => { response.resume(); done(response.statusCode) })
      req.on('error', fail)
      req.end()
    })
    assert.equal(status, 401)
  } finally {
    await server.close()
    await rm(directory, { recursive: true, force: true })
  }
})
