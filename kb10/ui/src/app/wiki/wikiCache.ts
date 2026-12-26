// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Bounded per-KB in-memory SWR cache + in-flight request deduplication for
// Wiki documents and page connections. Enables instant Graph <-> Document
// transitions and hover prefetching while invalidating cleanly on edits or
// realtime KB updates.

import { api } from '@wippy-fe/proxy'
import type {
  DocumentComment,
  DocumentSuggestion,
  WikiPageConnections,
  WikiTopicRef,
} from '../types'

export interface CachedDocumentData {
  id: string
  title?: string
  content: string
  content_type: string
  version: number
  metadata: Record<string, any>
  folder_id?: string | null
  is_template?: boolean
  trashed_at?: string | null
}

export interface DocumentBundle {
  document: CachedDocumentData | null
  suggestions: DocumentSuggestion[]
  comments: DocumentComment[]
  fetchedAt: number
}

interface ConnectionsEntry {
  data: WikiPageConnections
  fetchedAt: number
}

const MAX_DOCS = 40
const MAX_CONNS = 80
export const DOC_FRESH_MS = 15_000
export const CONN_FRESH_MS = 20_000

const docCache = new Map<string, DocumentBundle>()
const docInflight = new Map<string, Promise<DocumentBundle>>()
const connCache = new Map<string, ConnectionsEntry>()
const connInflight = new Map<string, Promise<WikiPageConnections>>()

function cacheKey(kbId: string, nodeId: string): string {
  return `${kbId}::${nodeId}`
}

function lruSet<T>(map: Map<string, T>, key: string, value: T, max: number) {
  if (map.has(key)) map.delete(key)
  map.set(key, value)
  while (map.size > max) {
    const oldest = map.keys().next().value
    if (oldest === undefined) break
    map.delete(oldest)
  }
}

export function getCachedDocument(
  kbId: string,
  nodeId: string,
  maxAgeMs = DOC_FRESH_MS,
): DocumentBundle | null {
  if (!kbId || !nodeId) return null
  const key = cacheKey(kbId, nodeId)
  const entry = docCache.get(key)
  if (!entry) return null
  if (maxAgeMs >= 0 && Date.now() - entry.fetchedAt > maxAgeMs) return null
  return entry
}

export function setCachedDocument(
  kbId: string,
  nodeId: string,
  patch: Partial<DocumentBundle>,
): void {
  if (!kbId || !nodeId) return
  const key = cacheKey(kbId, nodeId)
  const prev = docCache.get(key)
  lruSet(
    docCache,
    key,
    {
      document: patch.document !== undefined ? patch.document : (prev?.document ?? null),
      suggestions: patch.suggestions !== undefined ? patch.suggestions : (prev?.suggestions ?? []),
      comments: patch.comments !== undefined ? patch.comments : (prev?.comments ?? []),
      fetchedAt: Date.now(),
    },
    MAX_DOCS,
  )
}

export async function fetchDocumentBundle(
  kbId: string,
  nodeId: string,
  opts?: { force?: boolean; fallbackBrowse?: boolean; maxAgeMs?: number },
): Promise<DocumentBundle> {
  const key = cacheKey(kbId, nodeId)
  const maxAge = opts?.maxAgeMs ?? DOC_FRESH_MS
  if (!opts?.force) {
    const cached = getCachedDocument(kbId, nodeId, maxAge)
    if (cached && cached.document) return cached
    const pending = docInflight.get(key)
    if (pending) return pending
  }

  const encodedKb = encodeURIComponent(kbId)
  const encodedNode = encodeURIComponent(nodeId)
  const run = (async (): Promise<DocumentBundle> => {
    const [docRes, sugRes, comRes] = await Promise.all([
      api.get(`/api/v1/kb10/${encodedKb}/documents/${encodedNode}`).catch(() => null),
      api.get(`/api/v1/kb10/${encodedKb}/documents/${encodedNode}/suggestions`).catch(() => null),
      api.get(`/api/v1/kb10/${encodedKb}/documents/${encodedNode}/comments`).catch(() => null),
    ])

    let doc: CachedDocumentData | null = null
    if (docRes?.data?.success && docRes.data.document) {
      const d = docRes.data.document
      doc = {
        id: d.id || nodeId,
        title: d.title || undefined,
        content: typeof d.content === 'string' ? d.content : '',
        content_type: d.content_type || 'text/markdown',
        version: Number(d.version) || 0,
        metadata: d.metadata || {},
        folder_id: d.folder_id || null,
        is_template: !!d.is_template,
        trashed_at: d.trashed_at || null,
      }
    } else if (opts?.fallbackBrowse !== false) {
      const bRes = await api
        .get(`/api/v1/kb10/${encodedKb}/browse?node_id=${encodedNode}`)
        .catch(() => null)
      if (bRes?.data?.success && bRes.data.node) {
        const n = bRes.data.node
        doc = {
          id: n.id || nodeId,
          content: typeof n.content === 'string' ? n.content : '',
          content_type: n.content_type || 'text/markdown',
          version: Number(n.metadata?.version) || 0,
          metadata: n.metadata || {},
        }
      }
    }

    const bundle: DocumentBundle = {
      document: doc,
      suggestions: Array.isArray(sugRes?.data?.suggestions) ? sugRes.data.suggestions : [],
      comments: Array.isArray(comRes?.data?.comments) ? comRes.data.comments : [],
      fetchedAt: Date.now(),
    }
    if (doc) lruSet(docCache, key, bundle, MAX_DOCS)
    return bundle
  })()

  docInflight.set(key, run)
  try {
    return await run
  } finally {
    if (docInflight.get(key) === run) docInflight.delete(key)
  }
}

export function prefetchDocument(kbId: string, nodeId: string): void {
  if (!kbId || !nodeId) return
  if (getCachedDocument(kbId, nodeId, DOC_FRESH_MS)) return
  if (docInflight.has(cacheKey(kbId, nodeId))) return
  void fetchDocumentBundle(kbId, nodeId, { fallbackBrowse: false }).catch(() => {})
}

export function getCachedConnections(
  kbId: string,
  nodeId: string,
  maxAgeMs = CONN_FRESH_MS,
): WikiPageConnections | null {
  if (!kbId || !nodeId) return null
  const entry = connCache.get(cacheKey(kbId, nodeId))
  if (!entry) return null
  if (maxAgeMs >= 0 && Date.now() - entry.fetchedAt > maxAgeMs) return null
  return entry.data
}

export async function fetchConnections(
  kbId: string,
  nodeId: string,
  opts?: { force?: boolean; fallbackTopics?: WikiTopicRef[]; maxAgeMs?: number },
): Promise<WikiPageConnections> {
  const key = cacheKey(kbId, nodeId)
  const maxAge = opts?.maxAgeMs ?? CONN_FRESH_MS
  if (!opts?.force) {
    const cached = getCachedConnections(kbId, nodeId, maxAge)
    if (cached) return cached
    const pending = connInflight.get(key)
    if (pending) return pending
  }

  const run = (async (): Promise<WikiPageConnections> => {
    try {
      const { data } = await api.get(
        `/api/v1/kb10/${encodeURIComponent(kbId)}/wiki/pages/${encodeURIComponent(nodeId)}/connections`,
      )
      if (data?.success) {
        const result: WikiPageConnections = {
          incoming: Array.isArray(data.incoming) ? data.incoming : [],
          outgoing: Array.isArray(data.outgoing) ? data.outgoing : [],
          topics: Array.isArray(data.topics) ? data.topics : [],
          local_graph: data.local_graph || { center_id: nodeId, neighbors: [] },
        }
        lruSet(connCache, key, { data: result, fetchedAt: Date.now() }, MAX_CONNS)
        return result
      }
    } catch {
      // Fall through to cached or fallback state.
    }
    const stale = connCache.get(key)?.data
    if (stale) return stale
    return {
      incoming: [],
      outgoing: [],
      topics: opts?.fallbackTopics || [],
      local_graph: { center_id: nodeId, neighbors: [] },
    }
  })()

  connInflight.set(key, run)
  try {
    return await run
  } finally {
    if (connInflight.get(key) === run) connInflight.delete(key)
  }
}

export function prefetchConnections(kbId: string, nodeId: string): void {
  if (!kbId || !nodeId) return
  if (getCachedConnections(kbId, nodeId, CONN_FRESH_MS)) return
  if (connInflight.has(cacheKey(kbId, nodeId))) return
  void fetchConnections(kbId, nodeId).catch(() => {})
}

export function invalidateDocument(kbId: string, nodeId: string): void {
  if (!kbId || !nodeId) return
  const key = cacheKey(kbId, nodeId)
  docCache.delete(key)
  connCache.delete(key)
}

export function invalidateKbCache(kbId: string): void {
  if (!kbId) return
  const prefix = `${kbId}::`
  for (const key of docCache.keys()) {
    if (key.startsWith(prefix)) docCache.delete(key)
  }
  for (const key of connCache.keys()) {
    if (key.startsWith(prefix)) connCache.delete(key)
  }
}

export function clearWikiCache(): void {
  docCache.clear()
  docInflight.clear()
  connCache.clear()
  connInflight.clear()
}
