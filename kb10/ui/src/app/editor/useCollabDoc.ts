// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Real-time Yjs Y.XmlFragment("default") + y-protocols/awareness composable for
// Tiptap 3.35 visual collaborative editing over kb10's per-document doc_room actor.

import { ref, computed } from 'vue'
import * as Y from 'yjs'
import { Awareness, encodeAwarenessUpdate, applyAwarenessUpdate } from 'y-protocols/awareness'
import { api, config, on } from '@wippy-fe/proxy'
import type { LiveEditorPeer } from '../types'
import { seedXmlFragment, readMarkdownFromDoc, applyMarkdownToDoc } from './convert'

export const LIVE_TOPIC_UPDATE = 'kickside.kb10.engine.live.doc.update'
export const LIVE_TOPIC_PRESENCE = 'kickside.kb10.engine.live.doc.presence'
export const LIVE_TOPIC_REVOKED = 'kickside.kb10.engine.live.doc.revoked'
export const LIVE_TOPIC_RESET = 'kickside.kb10.engine.live.doc.reset'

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

export function resolveApiUrl(path: string): string {
  const raw = typeof config?.env?.APP_API_URL === 'string' ? config.env.APP_API_URL.trim() : ''
  const base = raw.replace(/\/+$/, '')
  return base ? `${base}${path}` : path
}

const PALETTE = ['#2563eb', '#16a34a', '#9333ea', '#d97706', '#0891b2', '#e11d48']
export function pickPeerColor(seed: string): string {
  let h = 0
  for (let i = 0; i < seed.length; i++) h = (h * 31 + seed.charCodeAt(i)) >>> 0
  return PALETTE[h % PALETTE.length]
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

export interface UseCollabDocOptions {
  kbId: () => string
  nodeId: () => string
  canWrite: () => boolean
  isDeleted?: () => boolean
  userName?: () => string
  debounceMs?: number
  settleIdleMs?: number
  catchupMs?: number
  onSettled?: (result: { version: number; title: string; content: string }) => void
  onReset?: (payload: { version: number; title: string; content: string }) => void
  onRevoked?: (reason: string) => void
}

export function useCollabDoc(opts: UseCollabDocOptions) {
  const status = ref<'idle' | 'connecting' | 'connected' | 'offline' | 'revoked'>('idle')
  const saveState = ref<'Saved' | 'Saving…' | 'Offline — queued' | 'Revoked' | 'Read-only'>('Saved')
  const storeId = ref('')
  const headSeq = ref(0)
  const settledVersion = ref(0)
  const baselineMarkdown = ref('')
  const editors = ref<LiveEditorPeer[]>([])
  const dirtySinceSettle = ref(false)

  let doc = new Y.Doc()
  let awareness = new Awareness(doc)
  const resolvedSelfName = ref('')

  const myName = computed(() => resolvedSelfName.value || opts.userName?.() || 'You')
  const myColor = computed(() => pickPeerColor(myName.value !== 'You' ? myName.value : String(doc.clientID)))

  let pendingDeltas: Uint8Array[] = []
  let flushTimer: ReturnType<typeof setTimeout> | null = null
  let settleTimer: ReturnType<typeof setTimeout> | null = null
  let catchupTimer: ReturnType<typeof setInterval> | null = null
  let heartbeatTimer: ReturnType<typeof setInterval> | null = null
  let presenceTimer: ReturnType<typeof setTimeout> | null = null
  let unsubs: (() => void)[] = []
  const appliedSeqs = new Set<number>()
  let inFlightFlush: Promise<void> | null = null
  let destroyed = false
  let active = false

  const onDocUpdate = (update: Uint8Array, origin: unknown) => {
    if (!active || destroyed || origin === 'server' || origin === 'seed') return
    if (!opts.canWrite()) return
    pendingDeltas.push(update)
    dirtySinceSettle.value = true
    scheduleFlush()
    scheduleSettle()
  }

  const onAwarenessUpdate = (_changes: unknown, origin: unknown) => {
    if (origin === 'server' || !active || destroyed) return
    schedulePresenceSend()
  }

  function bindDocListeners(targetDoc: Y.Doc, targetAwareness: Awareness) {
    targetDoc.on('update', onDocUpdate)
    targetAwareness.on('update', onAwarenessUpdate)
  }

  function destroyDocPair(targetDoc: Y.Doc, targetAwareness: Awareness) {
    try { targetDoc.off('update', onDocUpdate) } catch {}
    try { targetAwareness.off('update', onAwarenessUpdate) } catch {}
    try { targetAwareness.destroy() } catch {}
    try { targetDoc.destroy() } catch {}
  }

  function resetDoc() {
    const prevDoc = doc
    const prevAwareness = awareness
    doc = new Y.Doc()
    awareness = new Awareness(doc)
    bindDocListeners(doc, awareness)
    destroyDocPair(prevDoc, prevAwareness)
  }

  bindDocListeners(doc, awareness)

  function readBearerToken(): string {
    try {
      const raw = typeof localStorage !== 'undefined' ? localStorage.getItem('@wippy_token_info') : null
      if (!raw) return ''
      const parsed = JSON.parse(raw)
      return typeof parsed?.token === 'string' ? parsed.token : ''
    } catch {
      return ''
    }
  }

  function onPageHide() {
    if (!active || destroyed || status.value !== 'connected' || opts.isDeleted?.()) return
    const kb = opts.kbId()
    const node = opts.nodeId()
    if (!kb || !node) return
    const token = readBearerToken()
    const headers: Record<string, string> = { 'Content-Type': 'application/json' }
    if (token) headers.Authorization = `Bearer ${token}`
    const liveBase = `/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live`
    // Best-effort keepalive flush/leave so abrupt tab close frees the doc_room immediately.
    if (opts.canWrite() && pendingDeltas.length > 0) {
      try {
        const merged = pendingDeltas.length === 1 ? pendingDeltas[0] : Y.mergeUpdates(pendingDeltas)
        pendingDeltas = []
        void fetch(resolveApiUrl(`${liveBase}/updates`), {
          method: 'POST',
          headers,
          body: JSON.stringify({ update_b64: bytesToBase64(merged) }),
          keepalive: true,
        }).catch(() => {})
      } catch {}
    }
    if (opts.canWrite() && dirtySinceSettle.value) {
      try {
        const md = readMarkdownFromDoc(doc, baselineMarkdown.value)
        void fetch(resolveApiUrl(`${liveBase}/settle`), {
          method: 'POST',
          headers,
          body: JSON.stringify({ content: md, actor_name: myName.value }),
          keepalive: true,
        }).catch(() => {})
      } catch {}
    }
    try {
      void fetch(resolveApiUrl(`${liveBase}/leave`), {
        method: 'POST',
        headers,
        body: '{}',
        keepalive: true,
      }).catch(() => {})
    } catch {}
  }

  if (typeof window !== 'undefined') {
    window.addEventListener('pagehide', onPageHide)
  }

  const activeEditors = computed<LiveEditorPeer[]>(() => {
    const map = new Map<string, LiveEditorPeer>()
    for (const e of editors.value) {
      if (e.actor_id) map.set(e.actor_id, e)
    }
    return [...map.values()]
  })

  function applyRemoteBytes(b64: string, seq?: number) {
    if (!b64) return
    if (typeof seq === 'number' && seq > 0) {
      if (appliedSeqs.has(seq)) return
      appliedSeqs.add(seq)
      if (seq > headSeq.value) headSeq.value = seq
      if (appliedSeqs.size > 4096) {
        const floor = headSeq.value - 1024
        for (const s of appliedSeqs) {
          if (s < floor) appliedSeqs.delete(s)
        }
      }
    }
    try {
      const bytes = base64ToBytes(b64)
      if (bytes.length > 0) Y.applyUpdate(doc, bytes, 'server')
    } catch {
      // Ignore malformed frames safely.
    }
  }

  function matchesDoc(data: Record<string, unknown>): boolean {
    if (String(data.node_id || '') !== opts.nodeId()) return false
    if (storeId.value && data.store_id && String(data.store_id) !== storeId.value) return false
    return true
  }

  function handleMessage(forcedTopic: string | null, msg: unknown) {
    if (!active) return
    const unwrapped = unwrapPayload(msg)
    const topic = forcedTopic || unwrapped.topic
    const data = unwrapped.data
    if (!matchesDoc(data)) return

    if (topic === LIVE_TOPIC_UPDATE && typeof data.update_b64 === 'string') {
      const seq = typeof data.seq === 'number' ? data.seq : undefined
      if (seq && seq > headSeq.value + 1) {
        void pollCatchup()
      } else {
        applyRemoteBytes(data.update_b64, seq)
      }
    } else if (topic === LIVE_TOPIC_PRESENCE) {
      if (Array.isArray(data.editors)) {
        editors.value = data.editors as LiveEditorPeer[]
      }
      if (typeof data.awareness_b64 === 'string' && data.awareness_b64) {
        try {
          applyAwarenessUpdate(awareness, base64ToBytes(data.awareness_b64), 'server')
        } catch {
          // Ignore malformed awareness updates.
        }
      }
    } else if (topic === LIVE_TOPIC_RESET) {
      const nextMd = typeof data.content === 'string' ? data.content : ''
      const nextTitle = typeof data.title === 'string' ? data.title : ''
      const nextVer = typeof data.version === 'number' ? data.version : settledVersion.value
      baselineMarkdown.value = nextMd
      settledVersion.value = nextVer
      headSeq.value = 0
      appliedSeqs.clear()
      applyMarkdownToDoc(doc, nextMd, 'server')
      opts.onReset?.({ version: nextVer, title: nextTitle, content: nextMd })
    } else if (topic === LIVE_TOPIC_REVOKED) {
      status.value = 'revoked'
      saveState.value = 'Revoked'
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
      on(LIVE_TOPIC_RESET, (m: unknown) => handleMessage(LIVE_TOPIC_RESET, m)),
      on('@message', (m: unknown) => handleMessage(null, m)),
    ]
    for (const off of regs) {
      if (typeof off === 'function') unsubs.push(off)
    }
  }

  async function pollCatchup() {
    if (!active || status.value !== 'connected' || destroyed || opts.isDeleted?.()) return
    const kb = opts.kbId()
    const node = opts.nodeId()
    if (!kb || !node) return
    try {
      const { data } = await api.get(
        `/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/updates?after=${headSeq.value}`,
      )
      if (!data?.success || !active) return
      if (typeof data.snapshot_b64 === 'string' && data.snapshot_b64) {
        applyRemoteBytes(data.snapshot_b64)
      }
      if (Array.isArray(data.updates)) {
        for (const u of data.updates) {
          if (u && typeof u.update_b64 === 'string') {
            applyRemoteBytes(u.update_b64, u.seq)
          }
        }
      }
    } catch {
      // Transient catch-up failure does not interrupt local editing.
    }
  }

  function schedulePresenceSend() {
    if (!active || status.value !== 'connected' || presenceTimer !== null) return
    presenceTimer = setTimeout(() => {
      presenceTimer = null
      void sendAwareness()
    }, 120)
  }

  async function sendAwareness() {
    if (!active || status.value !== 'connected' || destroyed) return
    const kb = opts.kbId()
    const node = opts.nodeId()
    if (!kb || !node) return
    try {
      const encoded = encodeAwarenessUpdate(awareness, [doc.clientID])
      await api.post(`/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/presence`, {
        awareness_b64: bytesToBase64(encoded),
        name: myName.value,
        color: myColor.value,
        kind: 'human',
      })
    } catch {
      // Presence is best-effort.
    }
  }

  async function flush(): Promise<void> {
    if (flushTimer !== null) {
      clearTimeout(flushTimer)
      flushTimer = null
    }
    if (inFlightFlush) await inFlightFlush
    if (!pendingDeltas.length || !opts.canWrite() || status.value === 'revoked') return
    const batch = pendingDeltas.splice(0, pendingDeltas.length)
    const merged = batch.length === 1 ? batch[0] : Y.mergeUpdates(batch)
    const kb = opts.kbId()
    const node = opts.nodeId()
    if (!kb || !node || !merged.length) return

    saveState.value = 'Saving…'
    const run = (async () => {
      try {
        const { data } = await api.post(
          `/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/updates`,
          { update_b64: bytesToBase64(merged) },
        )
        if (data?.success && typeof data.seq === 'number') {
          appliedSeqs.add(data.seq)
          if (data.seq > headSeq.value) headSeq.value = data.seq
          status.value = 'connected'
          saveState.value = 'Saved'
        } else {
          throw new Error(data?.error || 'update rejected')
        }
      } catch {
        pendingDeltas.unshift(merged)
        saveState.value = 'Offline — queued'
        if (!destroyed && active) {
          flushTimer = setTimeout(() => {
            flushTimer = null
            void flush()
          }, 1500)
        }
      }
    })()
    inFlightFlush = run
    await run
    if (inFlightFlush === run) inFlightFlush = null
  }

  function scheduleFlush() {
    if (flushTimer !== null) clearTimeout(flushTimer)
    saveState.value = 'Saving…'
    flushTimer = setTimeout(() => {
      flushTimer = null
      void flush()
    }, opts.debounceMs ?? 300)
  }

  function scheduleSettle() {
    if (!opts.canWrite()) return
    if (settleTimer !== null) clearTimeout(settleTimer)
    settleTimer = setTimeout(() => {
      settleTimer = null
      if (dirtySinceSettle.value && active && status.value === 'connected') {
        void settle()
      }
    }, opts.settleIdleMs ?? 20_000)
  }

  async function join(initialMarkdown: string, initialVersion = 0): Promise<{
    markdown: string
    settledVersion: number
    connected: boolean
  }> {
    const kb = opts.kbId()
    const node = opts.nodeId()
    cleanupTimersAndSubs()
    resetDoc()
    appliedSeqs.clear()
    pendingDeltas = []
    dirtySinceSettle.value = false
    baselineMarkdown.value = initialMarkdown
    settledVersion.value = initialVersion
    status.value = 'connecting'
    saveState.value = opts.canWrite() ? 'Saved' : 'Read-only'
    active = true

    awareness.setLocalStateField('user', {
      name: myName.value,
      color: myColor.value,
    })

    if (!kb || !node) {
      applyMarkdownToDoc(doc, initialMarkdown, 'seed')
      status.value = 'offline'
      return { markdown: initialMarkdown, settledVersion: initialVersion, connected: false }
    }

    try {
      const { data } = await api.post(
        `/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/join`,
        {
          format: 'tiptap',
          name: myName.value,
          color: myColor.value,
          kind: 'human',
        },
      )
      if (!data?.success) throw new Error(data?.error || 'join failed')

      storeId.value = typeof data.store_id === 'string' ? data.store_id : ''
      headSeq.value = typeof data.head_seq === 'number' ? data.head_seq : 0
      settledVersion.value = typeof data.settled_version === 'number' ? data.settled_version : initialVersion
      editors.value = Array.isArray(data.editors) ? (data.editors as LiveEditorPeer[]) : []
      if (typeof data.self_name === 'string' && data.self_name.trim() && data.self_name.trim() !== 'You') {
        resolvedSelfName.value = data.self_name.trim()
        awareness.setLocalStateField('user', { name: resolvedSelfName.value, color: myColor.value })
      }

      if (data.seeded === true) {
        if (typeof data.snapshot_b64 === 'string' && data.snapshot_b64) {
          applyRemoteBytes(data.snapshot_b64)
        }
        if (Array.isArray(data.updates)) {
          for (const u of data.updates) {
            if (u && typeof u.update_b64 === 'string') applyRemoteBytes(u.update_b64, u.seq)
          }
        }
        // If the existing live snapshot came from a legacy Y.Text("content") writer
        // (e.g. an agent edit or upgraded 0.2.74 document), Y.XmlFragment("default")
        // will be empty: migrate seamlessly from the legacy text or settled Markdown.
        const hasXml = doc.getXmlFragment('default').length > 0
        if (!hasXml) {
          const legacyText = doc.getText('content').toString().trim()
          const fallbackMd = legacyText || (typeof data.content === 'string' && data.content) || initialMarkdown
          if (fallbackMd && fallbackMd.trim().length > 0) {
            baselineMarkdown.value = fallbackMd
            // Use clientID=2 so migration clocks never collide with a legacy
            // Y.Text("content") snapshot that already consumed clientID=1 clocks.
            const seedBytes = seedXmlFragment(fallbackMd, 2)
            if (opts.canWrite()) {
              await api.post(
                `/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/updates`,
                { seed: true, force: true, update_b64: bytesToBase64(seedBytes) },
              ).catch(() => {})
            }
            Y.applyUpdate(doc, seedBytes, 'seed')
          }
        }
      } else {
        const seedSource = typeof data.content === 'string' ? data.content : initialMarkdown
        baselineMarkdown.value = seedSource
        const seedBytes = seedXmlFragment(seedSource, 1)
        if (opts.canWrite()) {
          // Race-free CAS seed: server accepts only if still unseeded, else returns winner.
          const { data: seedRes } = await api.post(
            `/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/updates`,
            { seed: true, update_b64: bytesToBase64(seedBytes) },
          )
          if (seedRes?.already_seeded && typeof seedRes.snapshot_b64 === 'string' && seedRes.snapshot_b64) {
            applyRemoteBytes(seedRes.snapshot_b64)
            if (Array.isArray(seedRes.updates)) {
              for (const u of seedRes.updates) {
                if (u && typeof u.update_b64 === 'string') applyRemoteBytes(u.update_b64, u.seq)
              }
            }
          } else {
            Y.applyUpdate(doc, seedBytes, 'seed')
          }
        } else {
          Y.applyUpdate(doc, seedBytes, 'seed')
        }
      }

      status.value = 'connected'
      saveState.value = opts.canWrite() ? 'Saved' : 'Read-only'
      subscribeRealtime()
      void sendAwareness()
      if ((opts.catchupMs ?? 3000) > 0) {
        catchupTimer = setInterval(() => { void pollCatchup() }, opts.catchupMs ?? 3000)
      }
      // Periodic 30s presence heartbeat keeps active open tabs alive within the
      // server's 90s stale-subscriber TTL without holding dead tabs open.
      heartbeatTimer = setInterval(() => { void sendAwareness() }, 30_000)
      return {
        markdown: readMarkdownFromDoc(doc, baselineMarkdown.value),
        settledVersion: settledVersion.value,
        connected: true,
      }
    } catch {
      applyMarkdownToDoc(doc, initialMarkdown, 'seed')
      status.value = 'offline'
      saveState.value = opts.canWrite() ? 'Saved' : 'Read-only'
      return { markdown: initialMarkdown, settledVersion: initialVersion, connected: false }
    }
  }

  async function settle(title?: string, explicitMarkdown?: string): Promise<{
    version: number
    title: string
    content: string
  } | null> {
    if (!opts.canWrite()) return null
    await flush()
    const kb = opts.kbId()
    const node = opts.nodeId()
    if (!kb || !node) return null
    const md = typeof explicitMarkdown === 'string'
      ? explicitMarkdown
      : readMarkdownFromDoc(doc, baselineMarkdown.value)

    saveState.value = 'Saving…'
    try {
      if (status.value === 'connected') {
        const { data } = await api.post(
          `/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/settle`,
          { content: md, title, actor_name: myName.value },
        )
        if (!data?.success) throw new Error(data?.error || 'Could not save document')
        const version = Number(data.version || settledVersion.value + 1)
        settledVersion.value = version
        baselineMarkdown.value = typeof data.content === 'string' ? data.content : md
        dirtySinceSettle.value = false
        saveState.value = 'Saved'
        const res = {
          version,
          title: typeof data.title === 'string' ? data.title : (title || ''),
          content: baselineMarkdown.value,
        }
        opts.onSettled?.(res)
        return res
      }
      // Offline / non-live fallback: direct CAS PUT.
      const { data } = await api.put(
        `/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}`,
        {
          content: md,
          title,
          expected_version: settledVersion.value,
          actor_name: myName.value,
        },
      )
      if (!data?.success) throw new Error(data?.error || 'Could not save document')
      const version = Number(data.document?.version || settledVersion.value + 1)
      settledVersion.value = version
      baselineMarkdown.value = md
      dirtySinceSettle.value = false
      saveState.value = 'Saved'
      const res = { version, title: data.document?.title || title || '', content: md }
      opts.onSettled?.(res)
      return res
    } catch (err) {
      saveState.value = 'Offline — queued'
      throw err
    }
  }

  function replaceContent(nextMarkdown: string) {
    applyMarkdownToDoc(doc, nextMarkdown, 'local')
  }

  function currentMarkdown(): string {
    return readMarkdownFromDoc(doc, baselineMarkdown.value)
  }

  function cleanupSubs() {
    for (const off of unsubs.splice(0)) {
      try { off() } catch {}
    }
  }

  function cleanupTimersAndSubs() {
    cleanupSubs()
    if (flushTimer !== null) { clearTimeout(flushTimer); flushTimer = null }
    if (settleTimer !== null) { clearTimeout(settleTimer); settleTimer = null }
    if (catchupTimer !== null) { clearInterval(catchupTimer); catchupTimer = null }
    if (heartbeatTimer !== null) { clearInterval(heartbeatTimer); heartbeatTimer = null }
    if (presenceTimer !== null) { clearTimeout(presenceTimer); presenceTimer = null }
  }

  function markDeleted() {
    active = false
    pendingDeltas = []
    dirtySinceSettle.value = false
    cleanupTimersAndSubs()
    status.value = 'idle'
  }

  async function leave(settleIfDirty = true, explicitTitle?: string, snapshotMd?: string) {
    if (opts.isDeleted?.()) {
      markDeleted()
      return
    }
    const wasConnected = status.value === 'connected'
    let mdToSettle = snapshotMd
    if (wasConnected && settleIfDirty && dirtySinceSettle.value && opts.canWrite() && typeof mdToSettle !== 'string') {
      try { mdToSettle = readMarkdownFromDoc(doc, baselineMarkdown.value) } catch {}
    }
    if (wasConnected && settleIfDirty && dirtySinceSettle.value && opts.canWrite()) {
      await settle(explicitTitle, mdToSettle).catch(() => {})
    } else if (wasConnected) {
      await flush().catch(() => {})
    }
    active = false
    cleanupTimersAndSubs()
    status.value = 'idle'
    const kb = opts.kbId()
    const node = opts.nodeId()
    if (wasConnected && kb && node && !opts.isDeleted?.()) {
      await api.post(`/api/v1/kb10/${encodeURIComponent(kb)}/documents/${encodeURIComponent(node)}/live/leave`, {}).catch(() => {})
    }
  }

  // Ordered teardown called by TiptapDocWorkspace AFTER editor.destroy():
  // snapshots Markdown synchronously before destroying Y.Doc/Awareness, flushes
  // & settles dirty edits, notifies /live/leave, and removes window listeners.
  async function dispose(settleIfDirty = true, explicitTitle?: string) {
    if (destroyed) return
    let finalMd: string | undefined
    if (settleIfDirty && dirtySinceSettle.value && opts.canWrite()) {
      try { finalMd = readMarkdownFromDoc(doc, baselineMarkdown.value) } catch {}
    }
    destroyed = true
    if (typeof window !== 'undefined') {
      window.removeEventListener('pagehide', onPageHide)
    }
    const docToDestroy = doc
    const awarenessToDestroy = awareness
    try {
      await leave(settleIfDirty, explicitTitle, finalMd)
    } finally {
      destroyDocPair(docToDestroy, awarenessToDestroy)
    }
  }

  return {
    get doc() { return doc },
    get awareness() { return awareness },
    status,
    saveState,
    storeId,
    headSeq,
    settledVersion,
    baselineMarkdown,
    activeEditors,
    dirtySinceSettle,
    myName,
    myColor,
    join,
    leave,
    markDeleted,
    dispose,
    flush,
    settle,
    replaceContent,
    currentMarkdown,
    pollCatchup,
  }
}
