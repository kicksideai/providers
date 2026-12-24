// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// The query forms the module builds:
//   SELECT fields with one level of parent, or COUNT() alone, FROM one object
//   WHERE = != < <= > >= LIKE IN, AND, OR, NOT, brackets; text, number, boolean, null, date and date-time values
//   ORDER BY fields ASC or DESC; LIMIT
// A query Salesforce refuses answers with Salesforce's error code. A query Salesforce accepts outside these forms
// raises Unsupported, which fails the test.

export class Refused extends Error {
  constructor(code, message) {
    super(message)
    this.code = code
  }
}
export class Unsupported extends Error {}

const malformed = message => new Refused('MALFORMED_QUERY', message)
const invalidField = message => new Refused('INVALID_FIELD', message)
const unsupported = what => new Unsupported('query form not supported by the fake: ' + what)

const ESCAPES = { n: '\n', r: '\r', t: '\t', b: '\b', f: '\f', "'": "'", '"': '"', '\\': '\\' }
const PATTERNS = [
  ['datetime', /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})/],
  ['date', /^\d{4}-\d{2}-\d{2}(?![\dT])/],
  ['number', /^[+-]?\d+(\.\d+)?(?![\w.])/],
  ['name', /^[A-Za-z_]\w*(\.[A-Za-z_]\w*)*(:\d+)?/],
  ['operator', /^(==|!=|<>|<=|>=|=|<|>)/],
  ['punctuation', /^[(),]/],
]
const escapeRegex = text => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')

// A text literal carries its value and the expression LIKE matches with.
function readText(input, start) {
  let value = ''
  let like = ''
  let wildcardEscape = false
  for (let at = start + 1; at < input.length; at++) {
    const char = input[at]
    if (char === "'") return { token: { kind: 'text', value, like, wildcardEscape }, end: at + 1 }
    if (char === '\\') {
      const next = input[++at]
      if (next === '_' || next === '%') {
        value += next
        like += escapeRegex(next)
        wildcardEscape = true
        continue
      }
      if (!(next in ESCAPES)) throw malformed('invalid escape in a text value')
      value += ESCAPES[next]
      like += escapeRegex(ESCAPES[next])
      continue
    }
    value += char
    like += char === '%' ? '[\\s\\S]*' : char === '_' ? '[\\s\\S]' : escapeRegex(char)
  }
  throw malformed('unterminated text value')
}

function tokenize(input) {
  const tokens = []
  let at = 0
  while (at < input.length) {
    const rest = input.slice(at)
    const space = /^\s+/.exec(rest)
    if (space) {
      at += space[0].length
    } else if (rest[0] === "'") {
      const read = readText(input, at)
      tokens.push(read.token)
      at = read.end
    } else {
      const found = PATTERNS.map(([kind, pattern]) => [kind, pattern.exec(rest)]).find(([, match]) => match)
      if (!found) throw malformed('unexpected character ' + rest[0])
      tokens.push({ kind: found[0], value: found[1][0] })
      at += found[1][0].length
    }
  }
  return tokens
}

const RESERVED = new Set(['SELECT', 'FROM', 'WHERE', 'ORDER', 'BY', 'LIMIT', 'AND', 'OR', 'NOT', 'LIKE', 'IN'])
const OUTSIDE_CLAUSES = new Set(['GROUP', 'OFFSET', 'FOR', 'WITH', 'USING', 'HAVING', 'ALL', 'UPDATE'])
const DATE_LITERAL = /^(TODAY|YESTERDAY|TOMORROW|(LAST|NEXT|THIS)_\w+(:\d+)?|N_\w+_AGO:\d+)$/i

export function parse(input) {
  const tokens = tokenize(input)
  let at = 0
  const peek = (ahead = 0) => tokens[at + ahead]
  const word = (ahead = 0) => (peek(ahead)?.kind === 'name' ? peek(ahead).value.toUpperCase() : undefined)
  const is = (value, ahead = 0) => peek(ahead)?.value === value && peek(ahead).kind !== 'text'
  const take = () => tokens[at++]
  const expectWord = expected => {
    if (word() !== expected) throw malformed('expected ' + expected)
    at++
  }
  const expect = value => {
    if (!is(value)) throw malformed('expected ' + value)
    at++
  }

  function field() {
    if (word() === 'TYPEOF') throw unsupported('TYPEOF')
    if (is('(')) throw unsupported('a subquery')
    if (peek()?.kind !== 'name' || RESERVED.has(word())) throw malformed('expected a field name')
    const name = take().value
    if (is('(')) throw unsupported(name.toUpperCase() + '()')
    const path = name.split('.')
    if (path.length > 2) throw unsupported('more than one level of parent')
    return path
  }

  function value() {
    const token = take()
    if (!token) throw malformed('expected a value')
    if (token.kind === 'text') return token
    if (token.kind === 'number') return { kind: 'number', value: Number(token.value) }
    if (token.kind === 'date') return token
    if (token.kind === 'datetime') return { kind: 'datetime', value: Date.parse(token.value) }
    if (token.kind === 'name') {
      const name = token.value.toLowerCase()
      if (name === 'true' || name === 'false') return { kind: 'boolean', value: name === 'true' }
      if (name === 'null') return { kind: 'null', value: null }
      if (DATE_LITERAL.test(token.value)) throw unsupported('a date literal')
    }
    throw malformed('expected a value, found ' + token.value)
  }

  function comparison() {
    const path = field()
    let operator
    if (word() === 'LIKE' || word() === 'IN') operator = take().value.toUpperCase()
    else if (['NOT', 'INCLUDES', 'EXCLUDES'].includes(word())) throw unsupported(word())
    else if (is('<>')) throw unsupported('<>')
    else if (peek()?.kind === 'operator' && !is('==')) operator = take().value
    else throw malformed('expected an operator')
    let values
    if (operator === 'IN') {
      expect('(')
      if (word() === 'SELECT') throw unsupported('a semi-join')
      values = [value()]
      while (is(',')) {
        at++
        values.push(value())
      }
      expect(')')
    } else {
      values = [value()]
    }
    return { path, operator, values }
  }

  function term() {
    if (word() === 'NOT') {
      at++
      return { not: term() }
    }
    if (is('(')) {
      at++
      const inner = condition()
      expect(')')
      return inner
    }
    return comparison()
  }

  function condition() {
    const terms = [term()]
    let joiner
    while (word() === 'AND' || word() === 'OR') {
      const next = take().value.toUpperCase()
      if (joiner && joiner !== next) throw unsupported('AND and OR without brackets')
      joiner = next
      terms.push(term())
    }
    return joiner ? { [joiner === 'AND' ? 'all' : 'any']: terms } : terms[0]
  }

  const query = { fields: [], count: false, where: undefined, order: [], limit: undefined }
  expectWord('SELECT')
  if (word() === 'COUNT' && is('(', 1) && is(')', 2)) {
    at += 3
    query.count = true
  } else {
    query.fields.push(field())
    while (is(',')) {
      at++
      query.fields.push(field())
    }
  }
  expectWord('FROM')
  if (peek()?.kind !== 'name' || RESERVED.has(word())) throw malformed('expected an object name')
  query.object = take().value
  if (word() === 'WHERE') {
    at++
    query.where = condition()
  }
  if (word() === 'ORDER') {
    at++
    expectWord('BY')
    for (;;) {
      const path = field()
      let descending = false
      if (word() === 'ASC' || word() === 'DESC') descending = take().value.toUpperCase() === 'DESC'
      if (word() === 'NULLS') throw unsupported('NULLS')
      query.order.push({ path, descending })
      if (!is(',')) break
      at++
    }
  }
  if (word() === 'LIMIT') {
    at++
    const token = take()
    if (token?.kind !== 'number' || !/^\d+$/.test(token.value)) throw malformed('LIMIT takes a whole number')
    query.limit = Number(token.value)
  }
  if (peek()) {
    if (OUTSIDE_CLAUSES.has(word())) throw unsupported(word())
    throw malformed('unexpected ' + peek().value)
  }
  return query
}

const TEXT_TYPES = new Set(['string', 'email', 'phone', 'url', 'picklist', 'textarea'])
const ID_TYPES = new Set(['id', 'reference'])
const NUMBER_TYPES = new Set(['int', 'double', 'currency', 'percent'])

const accepts = (type, kind) => kind === 'null'
  || (TEXT_TYPES.has(type) || ID_TYPES.has(type) ? kind === 'text'
    : NUMBER_TYPES.has(type) ? kind === 'number' : kind === type)

// schema(object) answers the fields the person sees, or undefined for an object the person does not see.
// rows(object) answers the live records.
export function run(query, { schema, rows }) {
  const fieldsOf = object => schema(object)
  const root = fieldsOf(query.object)
  if (!root) throw new Refused('INVALID_TYPE', "sObject type '" + query.object + "' is not supported.")

  const find = (fields, name, object) => {
    const found = fields.fields.find(item => item.name.toLowerCase() === name.toLowerCase())
    if (!found) throw invalidField("No such column '" + name + "' on entity '" + object + "'.")
    return found
  }
  const resolve = path => {
    if (path.length === 1) {
      const field = find(root, path[0], root.name)
      return { field, read: row => row[field.name] ?? null }
    }
    const link = root.fields.find(item => item.relationshipName?.toLowerCase() === path[0].toLowerCase())
    if (!link) throw invalidField("Didn't understand relationship '" + path[0] + "'.")
    const parent = fieldsOf(link.referenceTo[0])
    if (!parent) throw invalidField("Didn't understand relationship '" + path[0] + "'.")
    const field = find(parent, path[1], parent.name)
    const parentOf = row => rows(parent.name).find(item => item.Id === row[link.name])
    return { field, link, parent: parent.name, parentOf, read: row => parentOf(row)?.[field.name] ?? null }
  }

  const comparable = (field, value) => (value === null ? null
    : field.type === 'datetime' ? Date.parse(value)
      : TEXT_TYPES.has(field.type) ? value.toLowerCase() : value)

  const compile = node => {
    if (node.not) {
      const inner = compile(node.not)
      return row => !inner(row)
    }
    if (node.all || node.any) {
      const inner = (node.all ?? node.any).map(compile)
      return node.all ? row => inner.every(test => test(row)) : row => inner.some(test => test(row))
    }
    const { field, read } = resolve(node.path)
    if (!field.filterable) throw invalidField("field '" + field.name + "' can not be filtered in a query call")
    if (node.operator === 'LIKE' && !TEXT_TYPES.has(field.type)) {
      throw new Refused('INVALID_QUERY_FILTER_OPERATOR', 'invalid operator on ' + field.type + ' field')
    }
    for (const item of node.values) {
      if (!accepts(field.type, item.kind)) throw invalidField("value of filter criterion for field '" + field.name + "' must be of type " + field.type)
      if (item.wildcardEscape && node.operator !== 'LIKE') throw unsupported('a wildcard escape outside LIKE')
    }
    const held = row => comparable(field, read(row))
    const given = node.values.map(item => (item.kind === 'datetime' || item.value === null ? item.value
      : TEXT_TYPES.has(field.type) ? item.value.toLowerCase() : item.value))
    if (node.operator === 'LIKE') {
      const pattern = new RegExp('^' + node.values[0].like + '$', 'i')
      return row => read(row) !== null && pattern.test(read(row))
    }
    if (node.operator === '=' || node.operator === 'IN') return row => given.includes(held(row))
    if (node.operator === '!=') return row => held(row) !== given[0]
    if (field.type === 'boolean' || given[0] === null) throw new Refused('INVALID_QUERY_FILTER_OPERATOR', 'invalid operator ' + node.operator)
    const holds = { '<': (a, b) => a < b, '<=': (a, b) => a <= b, '>': (a, b) => a > b, '>=': (a, b) => a >= b }[node.operator]
    return row => held(row) !== null && holds(held(row), given[0])
  }

  const selected = query.fields.map(resolve)
  const keep = query.where ? compile(query.where) : () => true
  const order = query.order.map(item => {
    const column = resolve(item.path)
    if (!column.field.sortable) throw invalidField("field '" + column.field.name + "' can not be sorted in a query call")
    return { ...column, direction: item.descending ? -1 : 1 }
  })

  let found = rows(root.name).filter(keep)
  found = [...found].sort((left, right) => {
    for (const { field, read, direction } of order) {
      const a = comparable(field, read(left))
      const b = comparable(field, read(right))
      if (a === b) continue
      return (a === null ? -1 : b === null ? 1 : a < b ? -1 : 1) * direction
    }
    return 0
  })
  if (query.limit !== undefined) found = found.slice(0, query.limit)
  return { object: root.name, found, selected }
}
