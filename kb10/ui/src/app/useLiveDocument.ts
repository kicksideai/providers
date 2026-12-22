// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Real browser-side Yjs CRDT + Wippy realtime composable for collaborative
// KB10 document editing. Wire-compatible with Rust `yrs` 0.21.3 (lib0 v1).
import { ref, computed, onBeforeUnmount } from 'vue'
import * as Y from 'yjs'
import { api, on } from '@wippy-fe/proxy'

export const LIVE_TOPIC_UPDATE = 'kickside.kb10.engine.live.doc.update'
export const LIVE_TOPIC_PRESENCE = 'kickside.kb10.engine.live.doc.presence'
export const LIVE_TOPIC_REVOKED = 'kickside.kb10.engine.live.doc.revoked'

export interface LivePeer {
  actorId: string
  authorKind: 'human' | 'agent'
  lastSeen: number
}

export interface LiveSettleResult {
  id: string
  title: string
  content: string
  version: number
  headSeq: number
}

export function bytesToBase64(bytes: Uint8Array): string {
  let binary = ''
  const chunk = 0x8000
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk))
  }
  return btoa(binary)
}

export function base64ToBytes(b64: string): Uint8Array {
  const binary = atob(b64)
  const out = new Uint8Array(binary.length)
  for (let i = 0; i < binary.length; i++) out[i] = binary.charCodeAt(i)
  return out
}

// Compute minimal single-span UTF-16 splice between two strings so concurrent
// Y.Text edits outside the changed span merge conflict-free.
export function computeTextSplice(oldText: string, newText: string): {
  index: number
  deleteCount: number
  insertText: string
} | null {
  if (oldText === newText) return null
  let prefix = 0
  const minLen = Math.min(oldText.length, newText.length)
  while (prefix < minLen && oldText.charCodeAt(prefix) === newText.charCodeAt(prefix)) {
    prefix++
  }
  let suffix = 0
  while (
    suffix < minLen - prefix &&
    oldText.charCodeAt(oldText.length - 1 - suffix) === newText.charCodeAt(newText.length - 1 - suffix)
  ) {
    suffix++
  }
  return {
    index: prefix,
    deleteCount: oldText.length - prefix - suffix,
    insertText: newText.slice(prefix, newText.length - suffix),
  }
}

function isRecord(v: unknown): v is Record<string, unknown> {
  return !!v && typeof v === 'object' && !Array.isArray(v)
}

function unwrapPayload(msg: unknown): { topic: string; data: Record<string, unknown> } {
  const root = isRecord(msg) ? msg : {}
  const topic = typeof root.topic === 'string' ? root.topic : ''
  const data = isRecord(root.data)
    ? root.data
    : isRecord(root.payload)
      ? root.payload
      : isRecord(root.detail)
        ? root.detail
        : root
  return { topic, data }
}

export interface UseLiveDocumentOptions {
  kbId: () => string
  nodeId: () => string
  onRemoteText: (text: string, meta: { actorId?: string; authorKind?: string; seq?: number }) => void
  onRevoked?: (reason: string) => void
  debounceMs?: number
  catchupMs?: number
}

export function useLiveDocument(opts: UseLiveDocumentOptions) {
  const status = ref<'idle' | 'connected' | 'offline' | 'revoked'>('idle')
  const storeId = ref('')
  const headSeq = ref(0)
  const settledVersion = ref(0)
  const syncing = ref(false)
  const lastRemoteAuthor = ref<{ actorId: string; authorKind: string } | null>(null)
  const peerMap = ref<Record<string, LivePeer>>({})

  const activePeers = computed(() => {
    const now = Date.now()
    return Object.values(peerMap.value).filter((p) => now - p.lastSeen < 20_000)
  })
  const peerCount = computed(() => activePeers.value.length)

  let ydoc: Y.Doc | null = null
  let ytext: Y.Text | null = null
  let pendingDeltas: Uint8Array[] = []
  let flushTimer: ReturnType<typeof setTimeout> | null = null
  let catchupTimer: ReturnType<typeof setInterval> | null = null
  let presenceTimer: ReturnType<typeof setInterval> | null = null
  let unsubs: (() => void)[] = []
  const appliedSeqs = new Set<number>()
  let inFlightFlush: Promise<void> | null = null
  let destroyed = false

  function recordPeer(actorId: string, authorKind: 'human' | 'agent' = 'human') {
    if (!actorId) return
    peerMap.value = {
      ...peerMap.value,
      [actorId]: { actorId, authorKind, lastSeen: Date.now() },
    }
  }

  function applyRemoteUpdate(updateB64: string, seq?: number, actorId?: string, authorKind?: string) {
    if (!ydoc || !ytext || !updateB64) return
    if (typeof seq === 'number' && seq > 0) {
      if (appliedSeqs.has(seq)) return
      appliedSeqs.add(seq)
      if (seq > headSeq.value) headSeq.value = seq
    }
    try {
      const bytes = base64ToBytes(updateB64)
      if (!bytes.length) return
      const before = ytext.toString()
      Y.applyUpdate(ydoc, bytes, 'remote')
      const after = ytext.toString()
      if (actorId) {
        const kind = authorKind === 'agent' ? 'agent' : 'human'
        recordPeer(actorId, kind)
        lastRemoteAuthor.value = { actorId, authorKind: kind }
      }
      if (after !== before) {
        opts.onRemoteText(after, { actorId, authorKind, seq })
      }
    } catch {
      // Ignore corrupt wire frames safely.
    }
  }

  function matchesDoc(data: Record<string, unknown>): boolean {
    if (String(data.node_id || '') !== opts.nodeId()) return false
    if (storeId.value && data.store_id && String(data.store_id) !== storeId.value) return false
    return true
  }

  function handleMessage(forcedTopic: string | null, msg: unknown) {
    if (status.value !== 'connected') return
    const unwrapped = unwrapPayload(msg)
    const topic = forcedTopic || unwrapped.topic
    const data = unwrapped.data
    if (!matchesDoc(data)) return

    if (topic === LIVE_TOPIC_UPDATE && typeof data.update_b64 === 'string') {
      applyRemoteUpdate(
        data.update_b64,
        typeof data.seq === 'number' ? data.seq : undefined,
        typeof data.actor_id === 'string' ? data.actor_id : undefined,
        typeof data.author_kind === 'string' ? data.author_kind : undefined,
      )
    } else if (topic === LIVE_TOPIC_PRESENCE && typeof data.actor_id === 'string') {
      recordPeer(data.actor_id, 'human')
    } else if (topic === LIVE_TOPIC_REVOKED) {
      status.value = 'revoked'
      cleanupTimersAndSubs()
      opts.onRevoked?.(String(data.reason || 'access_revoked'))
    }
  }

  function subscribeRealtime() {
    cleanupSubs()
    const regs = [
      on(LIVE_TOPIC_UPDATE, (m: unknown) => handleMessage(LIVE_TOPIC_UPDATE, m)),
      on(LIVE_TOPIC_PRESENCE, (m: unknown) => handleMessage(LIVE_TOPIC_PRESENCE, m)),
      on(LIVE_TOPIC_REVOKED, (m: unknown) => handleMessage(LIVE_TOPIC_REVOKED, m)),
      on('@message', (m: unknown) => handleMessage(null, m)),
    ]
    for (const off of regs) {
      if (typeof off === 'function') unsubs.push(off)
    }
  }

  async function pollCatchup() {
    if (status.value !== 'connected' || destroyed) return
    const kb = opts.kbId()
    const node = opts.nodeId()
    if (!kb || !node) return
    try {
      const { data } = await api.get(
        `/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/updates?after=${headSeq.value}`,
      )
      if (!data?.success || status.value !== 'connected') return
      if (typeof data.snapshot_b64 === 'string' && data.snapshot_b64) {
        applyRemoteUpdate(data.snapshot_b64)
      }
      if (Array.isArray(data.updates)) {
        for (const u of data.updates) {
          if (u && typeof u.update_b64 === 'string') {
            applyRemoteUpdate(u.update_b64, u.seq, u.actor_id, u.author_kind)
          }
        }
      }
    } catch {
      // Transient catch-up poll error does not disrupt local typing.
    }
  }

  async function sendPresence(cursorOffset = 0) {
    if (status.value !== 'connected' || destroyed) return
    const kb = opts.kbId()
    const node = opts.nodeId()
    if (!kb || !node) return
    try {
      await api.post(`/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/presence`, {
        payload: JSON.stringify({ cursor: cursorOffset }),
      })
    } catch {
      // Presence heartbeat is best-effort.
    }
  }

  async function flush(): Promise<void> {
    if (flushTimer !== null) {
      clearTimeout(flushTimer)
      flushTimer = null
    }
    if (inFlightFlush) {
      await inFlightFlush
    }
    if (!pendingDeltas.length || status.value !== 'connected') return
    const batch = pendingDeltas.splice(0, pendingDeltas.length)
    const merged = batch.length === 1 ? batch[0] : Y.mergeUpdates(batch)
    const kb = opts.kbId()
    const node = opts.nodeId()
    if (!kb || !node || !merged.length) return

    syncing.value = true
    const run = (async () => {
      try {
        const { data } = await api.post(
          `/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/updates`,
          { update_b64: bytesToBase64(merged) },
        )
        if (data?.success && typeof data.seq === 'number') {
          appliedSeqs.add(data.seq)
          if (data.seq > headSeq.value) headSeq.value = data.seq
        }
      } catch {
        // Re-queue failed delta for next flush attempt.
        pendingDeltas.unshift(merged)
      } finally {
        syncing.value = false
      }
    })()
    inFlightFlush = run
    await run
    if (inFlightFlush === run) inFlightFlush = null
  }

  function applyLocalText(newText: string) {
    if (status.value !== 'connected' || !ydoc || !ytext) return
    const current = ytext.toString()
    const splice = computeTextSplice(current, newText)
    if (!splice) return
    ydoc.transact(() => {
      if (splice.deleteCount > 0) ytext!.delete(splice.index, splice.deleteCount)
      if (splice.insertText.length > 0) ytext!.insert(splice.index, splice.insertText)
    }, 'local')
  }

  function scheduleFlush() {
    if (flushTimer !== null) clearTimeout(flushTimer)
    flushTimer = setTimeout(() => {
      flushTimer = null
      void flush()
    }, opts.debounceMs ?? 100)
  }

  async function join(fallbackText: string): Promise<{ text: string; settledVersion: number } | null> {
    const kb = opts.kbId()
    const node = opts.nodeId()
    if (!kb || !node) return null
    cleanupTimersAndSubs()
    appliedSeqs.clear()
    pendingDeltas = []
    peerMap.value = {}
    lastRemoteAuthor.value = null

    try {
      const { data } = await api.post(
        `/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/join`,
        {},
      )
      if (!data?.success) {
        status.value = 'offline'
        return null
      }
      const doc = new Y.Doc()
      const text = doc.getText('content')
      if (typeof data.snapshot_b64 === 'string' && data.snapshot_b64) {
        Y.applyUpdate(doc, base64ToBytes(data.snapshot_b64), 'remote')
      }
      if (Array.isArray(data.updates)) {
        for (const u of data.updates) {
          if (u && typeof u.update_b64 === 'string' && u.update_b64) {
            Y.applyUpdate(doc, base64ToBytes(u.update_b64), 'remote')
            if (typeof u.seq === 'number') appliedSeqs.add(u.seq)
          }
        }
      }
      if (text.length === 0 && fallbackText && !data.snapshot_b64) {
        doc.transact(() => { text.insert(0, fallbackText) }, 'seed')
      }

      doc.on('update', (update: Uint8Array, origin: unknown) => {
        if (origin !== 'local') return
        pendingDeltas.push(update)
        scheduleFlush()
      })

      ydoc = doc
      ytext = text
      storeId.value = typeof data.store_id === 'string' ? data.store_id : ''
      headSeq.value = typeof data.head_seq === 'number' ? data.head_seq : 0
      settledVersion.value = typeof data.settled_version === 'number' ? data.settled_version : 0
      status.value = 'connected'

      subscribeRealtime()
      void sendPresence(0)
      if ((opts.catchupMs ?? 3000) > 0) {
        catchupTimer = setInterval(() => { void pollCatchup() }, opts.catchupMs ?? 3000)
      }
      presenceTimer = setInterval(() => {
        const now = Date.now()
        const next: Record<string, LivePeer> = {}
        for (const [k, p] of Object.entries(peerMap.value)) {
          if (now - p.lastSeen < 20_000) next[k] = p
        }
        peerMap.value = next
        void sendPresence(0)
      }, 8000)

      return { text: text.toString(), settledVersion: settledVersion.value }
    } catch {
      status.value = 'offline'
      return null
    }
  }

  async function settle(title?: string, markdown?: string): Promise<LiveSettleResult | null> {
    if (status.value !== 'connected') return null
    await flush()
    const kb = opts.kbId()
    const node = opts.nodeId()
    if (!kb || !node) return null
    const { data } = await api.post(
      `/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/settle`,
      { title, markdown },
    )
    if (!data?.success) throw new Error(data?.error || 'Could not settle live document')
    const version = Number(data.version || settledVersion.value + 1)
    settledVersion.value = version
    if (typeof data.head_seq === 'number') headSeq.value = data.head_seq
    return {
      id: node,
      title: typeof data.title === 'string' ? data.title : (title || ''),
      content: typeof data.content === 'string' ? data.content : (ytext?.toString() || markdown || ''),
      version,
      headSeq: headSeq.value,
    }
  }

  function cleanupSubs() {
    for (const off of unsubs.splice(0)) {
      try { off() } catch {}
    }
  }

  function cleanupTimersAndSubs() {
    cleanupSubs()
    if (flushTimer !== null) { clearTimeout(flushTimer); flushTimer = null }
    if (catchupTimer !== null) { clearInterval(catchupTimer); catchupTimer = null }
    if (presenceTimer !== null) { clearInterval(presenceTimer); presenceTimer = null }
  }

  async function leave() {
    if (status.value === 'connected') {
      await flush().catch(() => {})
      const kb = opts.kbId()
      const node = opts.nodeId()
      cleanupTimersAndSubs()
      status.value = 'idle'
      if (kb && node) {
        try {
          await api.post(`/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/leave`, {})
        } catch {
          // Best-effort leave; doc_room auto-exits on idle.
        }
      }
    } else {
      cleanupTimersAndSubs()
    }
    ydoc?.destroy()
    ydoc = null
    ytext = null
  }

  function currentText(): string {
    return ytext ? ytext.toString() : ''
  }

  onBeforeUnmount(() => {
    destroyed = true
    void leave()
  })

  return {
    status,
    storeId,
    headSeq,
    settledVersion,
    syncing,
    activePeers,
    peerCount,
    lastRemoteAuthor,
    join,
    leave,
    applyLocalText,
    flush,
    settle,
    sendPresence,
    pollCatchup,
    currentText,
  }
}
