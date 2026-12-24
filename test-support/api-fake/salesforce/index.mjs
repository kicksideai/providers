// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Salesforce sign-in, describe, query, limits and record reads as one stand-in. sources.json names what it follows
// and what no source settles.
//
// Control beyond the shared paths, all POST:
//   /_fake/sf/authorize { url, user, deny? }      the person's browser at the consent page; answers { location }
//   /_fake/sf/app       { callback }              the callback address registered in the app
//   /_fake/sf/expire                              every session ends, refresh tokens stay
//   /_fake/sf/disconnect                          every approval of the app ends
//   /_fake/sf/advance   { seconds }               time passes
//   /_fake/sf/permissions { org?, user, without?, hidden? }
//   /_fake/sf/records   { org?, object, record }  a record is added or changed
//   /_fake/sf/delete    { org?, object, id }
//   /_fake/sf/settings  { batch?, daily?, used? }
//   /_fake/sf/faults    { unavailable? }
import { createHash, randomBytes } from 'node:crypto'
import { answer, createStandIn } from '../base.mjs'
import { OBJECTS, organisation, recordId } from './org.mjs'
import { parse, Refused, run, Unsupported } from './soql.mjs'
import sources from './sources.json' with { type: 'json' }

const VERSION = sources.api_version
const DATA = '/services/data/' + VERSION

export const APP = { client_id: '3MVG9fake.consumer.key', client_secret: 'fake-consumer-secret' }
export const CALLBACK = 'http://localhost:19119/api/public/oauth/callback'
export const ORG = { host: 'northwind.my.salesforce.com', orgId: '00D000000000001AAA', domain: 'northwind.example' }
export const SANDBOX = { host: 'northwind--uat.sandbox.my.salesforce.com', orgId: '00D000000000002AAA', domain: 'northwind.example' }
export const SECOND = { host: 'contoso.my.salesforce.com', orgId: '00D000000000003AAA', domain: 'contoso.example' }
const SETUPS = [ORG, SANDBOX, SECOND]
export const HOSTS = SETUPS.map(setup => setup.host)

const APP_SCOPES = ['api', 'refresh_token', 'openid', 'pardot_api']
const SESSION_SECONDS = 2 * 3600
const IDLE_SECONDS = 30 * 86400
const APPROVALS = 5

const error = (status, errorCode, message, headers) => answer(status, [{ message, errorCode }], headers)
const refused = (code, description) => answer(400, { error: code, error_description: description })
const secret = prefix => prefix + randomBytes(24).toString('base64url')

for (const setup of SETUPS) Object.assign(setup, { id: setup.orgId, users: organisation(setup).users })

export function createSalesforceStandIn() {
  let state
  const reset = () => {
    state = {
      orgs: new Map(SETUPS.map(setup => [setup.host, organisation(setup)])),
      callback: CALLBACK, codes: new Map(), grants: [], sessions: new Map(), locators: new Map(),
      offset: 0, batch: 2000, daily: 115000, used: 0, faults: {},
    }
  }
  reset()
  const now = () => Math.floor(Date.now() / 1000) + state.offset

  const endSessions = grant => {
    for (const session of grant.sessions) session.revoked = true
  }
  const endGrant = grant => {
    grant.ended = true
    endSessions(grant)
  }

  function authorize({ url, user, deny }) {
    const target = new URL(url)
    const org = state.orgs.get(target.host)
    const query = Object.fromEntries(target.searchParams)
    if (!org || target.pathname !== '/services/oauth2/authorize') return refused('invalid_request', 'not an authorization address')
    if (query.client_id !== APP.client_id) return refused('invalid_client_id', 'client identifier invalid')
    if (query.redirect_uri !== state.callback) return refused('redirect_uri_mismatch', 'redirect_uri must match configuration')
    if (query.response_type !== 'code') return refused('unsupported_response_type', 'response type not supported')
    if (!query.code_challenge || query.code_challenge_method !== 'S256') return refused('invalid_request', 'missing required code challenge')
    const scopes = (query.scope ?? APP_SCOPES.join(' ')).split(' ')
    if (scopes.some(scope => !APP_SCOPES.includes(scope))) return refused('invalid_scope', 'the requested scope is not allowed')
    const person = org.users[user]
    if (!person) return refused('invalid_request', 'unknown person')
    const back = new URL(state.callback)
    if (deny || !person.approved) {
      back.searchParams.set('error', 'access_denied')
      back.searchParams.set('error_description', deny ? 'end-user denied authorization' : 'user is not admin approved to access this app')
    } else {
      const code = secret('aPrx')
      state.codes.set(code, { host: org.host, user, scopes, challenge: query.code_challenge, redirect_uri: query.redirect_uri })
      back.searchParams.set('code', code)
    }
    if (query.state !== undefined) back.searchParams.set('state', query.state)
    return answer(200, { location: back.toString() })
  }

  function session(grant, tokens) {
    const access = secret(grant.orgId.slice(0, 15) + '!')
    const held = { scopes: grant.scopes, host: grant.host, user: grant.user, revoked: false, expires: now() + SESSION_SECONDS }
    grant.sessions.push(held)
    state.sessions.set(access, held)
    tokens.set(access, held)
    return access
  }

  function tokenAnswer(org, grant, access) {
    const issued = {
      access_token: access,
      signature: createHash('sha256').update(access).digest('base64'),
      scope: grant.scopes.join(' '),
      instance_url: 'https://' + org.host,
      id: 'https://login.salesforce.com/id/' + org.id + '/' + org.users[grant.user].id,
      token_type: 'Bearer',
      issued_at: String(now() * 1000),
    }
    if (grant.scopes.includes('openid')) issued.id_token = secret('eyJ')
    if (grant.refresh) issued.refresh_token = grant.refresh
    return answer(200, issued)
  }

  const GRANTS = {
    authorization_code: ['grant_type', 'code', 'client_id', 'client_secret', 'redirect_uri', 'code_verifier', 'format'],
    refresh_token: ['grant_type', 'refresh_token', 'client_id', 'client_secret', 'format'],
  }

  const token = org => ({ text, headers, tokens }) => {
    if (!String(headers['content-type']).startsWith('application/x-www-form-urlencoded')) throw new Error('token request: the body is not a form')
    const form = Object.fromEntries(new URLSearchParams(text))
    const known = GRANTS[form.grant_type]
    if (!known) return refused('unsupported_grant_type', 'grant type not supported')
    for (const name of Object.keys(form)) if (!known.includes(name)) throw new Error('token request: unknown field ' + name)
    if (form.client_id !== APP.client_id) return refused('invalid_client_id', 'client identifier invalid')
    if (form.client_secret !== APP.client_secret) return refused('invalid_client', 'invalid client credentials')

    if (form.grant_type === 'authorization_code') {
      const code = state.codes.get(form.code)
      state.codes.delete(form.code)
      if (!code || code.host !== org.host) return refused('invalid_grant', 'invalid authorization code')
      if (code.redirect_uri !== form.redirect_uri) return refused('redirect_uri_mismatch', 'redirect_uri must match configuration')
      const challenge = createHash('sha256').update(form.code_verifier ?? '').digest('base64url')
      if (challenge !== code.challenge) return refused('invalid_grant', 'invalid code verifier')
      const grant = { host: org.host, orgId: org.id, user: code.user, scopes: code.scopes, used: new Set(), sessions: [], lastUsed: now(), ended: false }
      if (grant.scopes.includes('refresh_token')) grant.refresh = secret('5Aep861')
      const held = state.grants.filter(other => !other.ended && other.host === org.host && other.user === code.user)
      if (held.length >= APPROVALS) endGrant(held[0])
      state.grants.push(grant)
      return tokenAnswer(org, grant, session(grant, tokens))
    }

    const grant = state.grants.find(item => item.host === org.host && (item.refresh === form.refresh_token || item.used.has(form.refresh_token)))
    if (grant && grant.used.has(form.refresh_token)) endGrant(grant)
    else if (grant && now() - grant.lastUsed > IDLE_SECONDS) endGrant(grant)
    if (!grant || grant.ended) return refused('invalid_grant', 'expired access/refresh token')
    grant.used.add(grant.refresh)
    grant.refresh = secret('5Aep861')
    grant.lastUsed = now()
    return tokenAnswer(org, grant, session(grant, tokens))
  }

  // What one person sees of an object.
  const visible = (org, user) => name => {
    const person = org.users[user]
    const object = OBJECTS.find(item => item.name.toLowerCase() === name.toLowerCase())
    if (!object || person.without.includes(object.name)) return undefined
    const hidden = person.hidden[object.name] ?? []
    return { ...object, fields: object.fields.filter(item => !hidden.includes(item.name)) }
  }
  const live = org => name => (org.records[name] ?? []).filter(row => !row.IsDeleted)

  const attributes = (object, row) => ({ type: object, url: DATA + '/sobjects/' + object + '/' + row.Id })

  function shape(result, row) {
    const out = { attributes: attributes(result.object, row) }
    for (const column of result.selected) {
      if (!column.link) {
        out[column.field.name] = column.read(row)
        continue
      }
      const parent = column.parentOf(row)
      const key = column.link.relationshipName
      if (!parent) out[key] = null
      else {
        out[key] ??= { attributes: attributes(column.parent, parent) }
        out[key][column.field.name] = parent[column.field.name] ?? null
      }
    }
    return out
  }

  function page(rows, total, owner) {
    const records = rows.slice(0, state.batch)
    const rest = rows.slice(state.batch)
    const body = { totalSize: total, done: rest.length === 0, records }
    if (rest.length) {
      const locator = '01g' + String(state.locators.size + 1).padStart(12, '0') + '-' + state.batch
      state.locators.set(locator, { rows: rest, total, owner })
      body.nextRecordsUrl = DATA + '/query/' + locator
    }
    return answer(200, body)
  }

  function query({ org, grant, query: params, violation }) {
    try {
      const parsed = parse(params.get('q') ?? '')
      const result = run(parsed, { schema: visible(org, grant.user), rows: live(org) })
      if (parsed.count) return answer(200, { totalSize: result.found.length, done: true, records: [] })
      return page(result.found.map(row => shape(result, row)), result.found.length, grant.user + '@' + org.host)
    } catch (problem) {
      if (problem instanceof Refused) return error(400, problem.code, problem.message)
      if (!(problem instanceof Unsupported)) throw problem
      violation([problem.message])
      return error(400, 'MALFORMED_QUERY', problem.message)
    }
  }

  function record({ org, grant, params, query: search }) {
    const object = visible(org, grant.user)(params.object)
    const row = object && org.records[object.name]?.find(item => item.Id === params.id)
    if (!row) return error(404, 'NOT_FOUND', 'The requested resource does not exist')
    if (row.IsDeleted) return error(404, 'ENTITY_IS_DELETED', 'entity is deleted')
    let names = object.fields.map(item => item.name)
    if (search.get('fields')) {
      names = []
      for (const asked of search.get('fields').split(',')) {
        const found = object.fields.find(item => item.name.toLowerCase() === asked.toLowerCase())
        if (!found) return error(400, 'INVALID_FIELD', "No such column '" + asked + "' on entity '" + object.name + "'.")
        names.push(found.name)
      }
    }
    return answer(200, { attributes: attributes(object.name, row), ...Object.fromEntries(names.map(name => [name, row[name] ?? null])) })
  }

  const summary = object => ({ name: object.name, label: object.label, labelPlural: object.labelPlural, keyPrefix: object.keyPrefix,
    custom: false, queryable: true, retrieveable: true, searchable: true, createable: true, updateable: true, deletable: true })

  const RESOURCES = [
    { pattern: /^\/sobjects\/?$/, params: [], respond: ({ org, grant }) => {
      const see = visible(org, grant.user)
      return answer(200, { encoding: 'UTF-8', maxBatchSize: 200, sobjects: OBJECTS.filter(item => see(item.name)).map(summary) })
    } },
    { pattern: /^\/sobjects\/(\w+)\/describe\/?$/, keys: ['object'], params: [], respond: ({ org, grant, params }) => {
      const object = visible(org, grant.user)(params.object)
      if (!object) return error(404, 'NOT_FOUND', 'The requested resource does not exist')
      return answer(200, { ...summary(object), fields: object.fields })
    } },
    { pattern: /^\/sobjects\/(\w+)\/([0-9A-Za-z]{15,18})$/, keys: ['object', 'id'], params: ['fields'], respond: record },
    { pattern: /^\/query\/?$/, params: ['q'], required: ['q'], respond: query },
    { pattern: /^\/query\/([0-9A-Za-z-]+)$/, keys: ['locator'], params: [], respond: ({ org, grant, params }) => {
      const held = state.locators.get(params.locator)
      if (!held || held.owner !== grant.user + '@' + org.host) return error(400, 'INVALID_QUERY_LOCATOR', 'invalid query locator')
      return page(held.rows, held.total, held.owner)
    } },
    { pattern: /^\/limits\/?$/, params: [], respond: () =>
      answer(200, { DailyApiRequests: { Max: state.daily, Remaining: Math.max(state.daily - state.used, 0) } }) },
    { pattern: /^\/limits\/recordCount$/, params: ['sObjects'], required: ['sObjects'], respond: ({ org, query: search }) => {
      const names = search.get('sObjects').split(',')
      return answer(200, { sObjects: names.filter(name => org.records[name]).map(name => ({ count: live(org)(name).length, name })) })
    } },
  ]

  const description = resource => ({
    requestProblems(method, search, body) {
      const problems = [...search.keys()].filter(name => !resource.params.includes(name)).map(name => name + ' is not a parameter')
      for (const name of resource.required ?? []) if (!search.get(name)) problems.push(name + ' is required')
      if (body !== undefined) problems.push('the operation takes no body')
      return problems
    },
    answerProblems: () => [],
  })

  // Every REST call spends one of the org's daily calls and reports the count.
  const counted = (org, grant, resource, context) => {
    if (grant.host !== org.host) return error(401, 'INVALID_SESSION_ID', 'Session expired or invalid')
    if (state.faults.unavailable > 0) {
      state.faults.unavailable--
      return error(503, 'SERVER_UNAVAILABLE', 'server unavailable')
    }
    if (state.used >= state.daily) return error(403, 'REQUEST_LIMIT_EXCEEDED', 'TotalRequests Limit exceeded.')
    state.used++
    const reply = resource.respond({ ...context, org, grant })
    reply.headers['Sforce-Limit-Info'] = 'api-usage=' + state.used + '/' + state.daily
    return reply
  }

  function userinfo({ org, grant }) {
    const person = org.users[grant.user]
    const base = 'https://' + org.host
    return answer(200, {
      sub: 'https://login.salesforce.com/id/' + org.id + '/' + person.id,
      user_id: person.id,
      organization_id: org.id,
      preferred_username: person.username,
      name: person.name,
      email: person.email,
      email_verified: true,
      active: true,
      user_type: 'STANDARD',
      urls: { rest: base + '/services/data/v{version}/', query: base + '/services/data/v{version}/query/', custom_domain: base },
    })
  }

  function route(host, verb, path) {
    const org = state.orgs.get(host)
    if (!org) return undefined
    if (path === '/services/oauth2/token') return verb === 'POST' ? { token: token(org) } : undefined
    if (verb !== 'GET') return undefined
    if (path === '/services/oauth2/userinfo') {
      return { method: { scopes: ['openid', 'api'] }, service: 'sf', params: {}, description: description({ params: [] }),
        respond: ({ grant }) => (grant.host === org.host ? userinfo({ org, grant }) : error(401, 'INVALID_SESSION_ID', 'Session expired or invalid')) }
    }
    if (!path.startsWith(DATA + '/')) return undefined
    const rest = path.slice(DATA.length)
    for (const resource of RESOURCES) {
      const match = resource.pattern.exec(rest)
      if (!match) continue
      const params = Object.fromEntries((resource.keys ?? []).map((key, index) => [key, match[index + 1]]))
      return { method: { scopes: ['api'] }, service: 'sf', params, description: description(resource),
        respond: context => counted(org, context.grant, resource, context) }
    }
    return undefined
  }

  const orgOf = body => state.orgs.get(body.org ?? ORG.host)

  const CONTROL = {
    authorize,
    app: body => { state.callback = body.callback },
    expire: () => { for (const held of state.sessions.values()) held.revoked = true },
    disconnect: () => { for (const grant of state.grants) endGrant(grant) },
    advance: ({ seconds }) => {
      state.offset += seconds
      for (const held of state.sessions.values()) if (held.expires <= now()) held.revoked = true
    },
    permissions: body => {
      const person = orgOf(body).users[body.user]
      if (body.without) person.without = body.without
      if (body.hidden) person.hidden = body.hidden
    },
    records: body => {
      const rows = orgOf(body).records[body.object]
      const at = new Date(now() * 1000).toISOString().replace('Z', '+0000')
      const held = rows.find(row => row.Id === body.record.Id)
      const stamped = { ...body.record, LastModifiedDate: at, SystemModstamp: at }
      if (held) Object.assign(held, stamped)
      else {
        const prefix = OBJECTS.find(item => item.name === body.object).keyPrefix
        rows.push({ Id: recordId(prefix, rows.length + 1), IsDeleted: false, CreatedDate: at, ...stamped })
      }
    },
    delete: body => {
      const row = orgOf(body).records[body.object].find(item => item.Id === body.id)
      row.IsDeleted = true
      row.SystemModstamp = new Date(now() * 1000).toISOString().replace('Z', '+0000')
    },
    settings: body => {
      for (const name of ['batch', 'daily', 'used']) if (body[name] !== undefined) state[name] = body[name]
    },
    faults: body => { Object.assign(state.faults, body) },
  }

  return createStandIn({
    hosts: HOSTS,
    route,
    limited: () => error(403, 'REQUEST_LIMIT_EXCEEDED', 'TotalRequests Limit exceeded.'),
    unauthenticated: () => error(401, 'INVALID_SESSION_ID', 'Session expired or invalid'),
    insufficientScope: () => error(403, 'INSUFFICIENT_ACCESS', 'the session lacks the required scope'),
    reset,
    control(verb, path, body) {
      const action = CONTROL[path.replace('/_fake/sf/', '')]
      if (verb !== 'POST' || !path.startsWith('/_fake/sf/') || !action) return undefined
      return action(body) ?? answer(200, {})
    },
  })
}
