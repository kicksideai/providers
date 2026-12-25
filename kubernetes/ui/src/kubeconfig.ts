// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Zero-dependency client-side kubeconfig (YAML or JSON) parser.
// Extracts API URL, bearer token, cluster CA PEM, default namespace,
// insecure-skip-tls-verify, and multi-context selection right in the browser.

export interface KubeconfigContextSummary {
  name: string
  clusterName: string
  userName: string
  apiUrl: string
  namespace: string
  token: string
  ca: string
  insecureSkipVerify: boolean
  unsupportedAuth?: 'client-cert' | 'exec' | 'auth-provider' | 'missing-token'
  warning?: string
}

export interface ParsedKubeconfig {
  ok: boolean
  error?: string
  currentContext: string
  contexts: KubeconfigContextSummary[]
}

interface RawCluster {
  name?: string
  cluster?: {
    server?: string
    'certificate-authority-data'?: string
    'insecure-skip-tls-verify'?: boolean | string
  }
}

interface RawContext {
  name?: string
  context?: {
    cluster?: string
    user?: string
    namespace?: string
  }
}

interface RawUser {
  name?: string
  user?: {
    token?: string
    'client-certificate-data'?: string
    'client-key-data'?: string
    'client-certificate'?: string
    'client-key'?: string
    exec?: unknown
    'auth-provider'?: unknown
  }
}

interface RawKubeconfig {
  'current-context'?: string
  clusters?: RawCluster[]
  contexts?: RawContext[]
  users?: RawUser[]
}

function unquote(value: string): string {
  const trimmed = value.trim()
  if (trimmed.length >= 2 && ((trimmed.startsWith('"') && trimmed.endsWith('"')) || (trimmed.startsWith("'") && trimmed.endsWith("'")))) {
    const inner = trimmed.slice(1, -1)
    if (trimmed.startsWith('"')) {
      return inner.replace(/\\n/g, '\n').replace(/\\"/g, '"').replace(/\\\\/g, '\\')
    }
    return inner.replace(/''/g, "'")
  }
  return trimmed
}

function stripInlineComment(line: string): string {
  let quote: string | null = null
  for (let i = 0; i < line.length; i++) {
    const ch = line[i]
    if ((ch === '"' || ch === "'") && line[i - 1] !== '\\') {
      quote = quote === ch ? null : quote === null ? ch : quote
    } else if (ch === '#' && quote === null && (i === 0 || /\s/.test(line[i - 1]))) {
      return line.slice(0, i)
    }
  }
  return line
}

function parseScalar(raw: string): string | boolean | number {
  const v = unquote(raw)
  if (v === 'true') return true
  if (v === 'false') return false
  if (v === 'null' || v === '~') return ''
  return v
}

// Focused indentation-based YAML parser for standard kubeconfig documents.
function parseKubeconfigYaml(input: string): Record<string, unknown> {
  const lines = input.replace(/\r\n/g, '\n').split('\n')
  const tokens: Array<{ indent: number; text: string }> = []
  for (const rawLine of lines) {
    const cleaned = stripInlineComment(rawLine)
    if (!cleaned.trim()) continue
    const indent = cleaned.length - cleaned.trimStart().length
    tokens.push({ indent, text: cleaned.trim() })
  }

  let pos = 0

  function parseBlock(minIndent: number): unknown {
    if (pos >= tokens.length) return {}
    if (tokens[pos].text.startsWith('- ') || tokens[pos].text === '-') {
      return parseArray(tokens[pos].indent)
    }
    return parseMap(minIndent)
  }

  function parseArray(arrIndent: number): unknown[] {
    const out: unknown[] = []
    while (pos < tokens.length && tokens[pos].indent === arrIndent && (tokens[pos].text.startsWith('- ') || tokens[pos].text === '-')) {
      const rest = tokens[pos].text.slice(1).trim()
      pos++
      if (!rest) {
        if (pos < tokens.length && tokens[pos].indent > arrIndent) {
          out.push(parseBlock(tokens[pos].indent))
        } else {
          out.push(null)
        }
      } else {
        const kv = splitKeyValue(rest)
        if (kv) {
          const item: Record<string, unknown> = {}
          if (kv.value === '') {
            if (pos < tokens.length && tokens[pos].indent > arrIndent) {
              item[kv.key] = parseBlock(tokens[pos].indent)
            } else {
              item[kv.key] = {}
            }
          } else if (kv.value === '|' || kv.value === '|-') {
            item[kv.key] = parseBlockScalar(arrIndent)
          } else {
            item[kv.key] = parseScalar(kv.value)
          }
          if (pos < tokens.length && tokens[pos].indent > arrIndent) {
            const sub = parseMap(tokens[pos].indent)
            Object.assign(item, sub)
          }
          out.push(item)
        } else {
          out.push(parseScalar(rest))
        }
      }
    }
    return out
  }

  function parseBlockScalar(parentIndent: number): string {
    const parts: string[] = []
    let baseIndent = -1
    while (pos < tokens.length && tokens[pos].indent > parentIndent) {
      if (baseIndent === -1) baseIndent = tokens[pos].indent
      parts.push(tokens[pos].text)
      pos++
    }
    return parts.join('\n')
  }

  function splitKeyValue(text: string): { key: string; value: string } | null {
    let quote: string | null = null
    for (let i = 0; i < text.length; i++) {
      const ch = text[i]
      if ((ch === '"' || ch === "'") && text[i - 1] !== '\\') {
        quote = quote === ch ? null : quote === null ? ch : quote
      } else if (ch === ':' && quote === null) {
        const next = text[i + 1]
        if (next === undefined || next === ' ') {
          return {
            key: unquote(text.slice(0, i)),
            value: text.slice(i + 1).trim(),
          }
        }
      }
    }
    return null
  }

  function parseMap(mapIndent: number): Record<string, unknown> {
    const obj: Record<string, unknown> = {}
    while (pos < tokens.length && tokens[pos].indent === mapIndent && !tokens[pos].text.startsWith('- ')) {
      const kv = splitKeyValue(tokens[pos].text)
      if (!kv) {
        pos++
        continue
      }
      pos++
      if (kv.value === '|' || kv.value === '|-') {
        obj[kv.key] = parseBlockScalar(mapIndent)
      } else if (kv.value === '') {
        if (pos < tokens.length && tokens[pos].indent > mapIndent) {
          obj[kv.key] = parseBlock(tokens[pos].indent)
        } else {
          obj[kv.key] = ''
        }
      } else if (kv.value === '{}') {
        obj[kv.key] = {}
      } else if (kv.value === '[]') {
        obj[kv.key] = []
      } else {
        obj[kv.key] = parseScalar(kv.value)
      }
    }
    return obj
  }

  const parsed = parseBlock(tokens.length > 0 ? tokens[0].indent : 0)
  return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? (parsed as Record<string, unknown>) : {}
}

function decodeBase64(b64: string): string {
  const clean = b64.replace(/\s+/g, '')
  if (!clean) return ''
  try {
    return globalThis.atob(clean)
  } catch {
    return ''
  }
}

function toBool(value: unknown): boolean {
  return value === true || value === 'true'
}

export function parseKubeconfig(raw: string): ParsedKubeconfig {
  const trimmed = raw.trim()
  if (!trimmed) {
    return { ok: false, error: 'Paste a kubeconfig YAML or JSON document to extract cluster details.', currentContext: '', contexts: [] }
  }

  let doc: RawKubeconfig
  try {
    doc = trimmed.startsWith('{')
      ? (JSON.parse(trimmed) as RawKubeconfig)
      : (parseKubeconfigYaml(trimmed) as RawKubeconfig)
  } catch {
    return { ok: false, error: 'Could not parse kubeconfig. Check that it is valid YAML or JSON.', currentContext: '', contexts: [] }
  }

  const clusters = Array.isArray(doc.clusters) ? doc.clusters : []
  const users = Array.isArray(doc.users) ? doc.users : []
  const contexts = Array.isArray(doc.contexts) ? doc.contexts : []

  if (clusters.length === 0) {
    return { ok: false, error: 'No clusters found in this kubeconfig. Make sure it includes a clusters section with server URL.', currentContext: '', contexts: [] }
  }

  const clusterByName = new Map<string, RawCluster['cluster']>()
  for (const entry of clusters) {
    if (entry?.name && entry.cluster) clusterByName.set(String(entry.name), entry.cluster)
  }

  const userByName = new Map<string, RawUser['user']>()
  for (const entry of users) {
    if (entry?.name && entry.user) userByName.set(String(entry.name), entry.user)
  }

  const effectiveContexts: RawContext[] =
    contexts.length > 0
      ? contexts
      : [{ name: String(clusters[0].name || 'default'), context: { cluster: String(clusters[0].name || ''), user: String(users[0]?.name || '') } }]

  const summaries: KubeconfigContextSummary[] = []
  for (const ctx of effectiveContexts) {
    const ctxName = String(ctx?.name || '').trim()
    const clusterName = String(ctx?.context?.cluster || '').trim()
    const userName = String(ctx?.context?.user || '').trim()
    const cluster = clusterByName.get(clusterName)
    const user = userByName.get(userName)
    if (!cluster?.server) continue

    const apiUrl = String(cluster.server).trim().replace(/\/+$/, '')
    const caData = typeof cluster['certificate-authority-data'] === 'string' ? decodeBase64(cluster['certificate-authority-data']) : ''
    const insecureSkipVerify = toBool(cluster['insecure-skip-tls-verify'])
    const namespace = typeof ctx?.context?.namespace === 'string' && ctx.context.namespace.trim() ? ctx.context.namespace.trim() : 'default'
    const token = typeof user?.token === 'string' ? user.token.trim() : ''

    let unsupportedAuth: KubeconfigContextSummary['unsupportedAuth']
    let warning: string | undefined
    if (!token) {
      if (user?.exec) {
        unsupportedAuth = 'exec'
        warning = 'This context uses an external exec auth plugin (e.g. aws/gcloud/kubelogin), which cannot run inside KickSide. Create a ServiceAccount bearer token and paste it in the Manual tab.'
      } else if (user?.['client-certificate-data'] || user?.['client-certificate']) {
        unsupportedAuth = 'client-cert'
        warning = 'Client-certificate authentication is not supported yet. Cluster URL and CA were extracted — paste a ServiceAccount bearer token in the Manual tab to finish connecting.'
      } else if (user?.['auth-provider']) {
        unsupportedAuth = 'auth-provider'
        warning = 'Legacy auth-provider credentials are not supported. Create a ServiceAccount bearer token and paste it in the Manual tab.'
      } else {
        unsupportedAuth = 'missing-token'
        warning = 'No bearer token was found for this user. Enter a ServiceAccount token below or switch to Manual setup.'
      }
    }

    summaries.push({
      name: ctxName || clusterName,
      clusterName,
      userName,
      apiUrl,
      namespace,
      token,
      ca: caData,
      insecureSkipVerify,
      unsupportedAuth,
      warning,
    })
  }

  if (summaries.length === 0) {
    return { ok: false, error: 'No context with a valid cluster server URL was found in this kubeconfig.', currentContext: '', contexts: [] }
  }

  const currentRaw = typeof doc['current-context'] === 'string' ? doc['current-context'].trim() : ''
  const currentContext = summaries.some(c => c.name === currentRaw) ? currentRaw : summaries[0].name

  return { ok: true, currentContext, contexts: summaries }
}
