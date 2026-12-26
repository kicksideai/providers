<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { Icon } from '@iconify/vue'
import { ForceSim, type SimLink, type SimNode } from '../force'
import { type GraphConcept, type GraphEdge, truncate } from '../types'
import { relativeTime } from '../docMeta'
import { IconButton, KbButton } from '../shared'
import {
  fetchDocumentBundle,
  getCachedDocument,
  prefetchConnections,
  prefetchDocument,
} from './wikiCache'

// Interactive Full Wiki Graph View:
//   - 3 visual layers: Topic clusters (--p-help-500 / --kx-tone-violet),
//     Wiki Page cards (--p-primary-color / --kx-surface-1), and
//     Linked Section pills (--p-success-500) connected by directed curved
//     section_link arrows.
//   - Kept warm across Pages <-> Graph switches: preserves ForceSim layout,
//     camera pan/zoom, filters, and search with zero layout recomputation.
//   - Warm-start incremental ForceSim on graph mutations, O(1) adjacency
//     spotlighting, rAF-throttled local drag, hover/select document prefetch,
//     smooth animated camera focus + spotlight pulse on return from Document,
//     and rich inline section/topic preview with 1-click Document jumps.
const props = withDefaults(defineProps<{
  kbId: string
  concepts: GraphConcept[]
  edges: GraphEdge[]
  selectedId: string
  active?: boolean
  focusNonce?: number
  loading: boolean
}>(), {
  active: true,
  focusNonce: 0,
})

const emit = defineEmits<{
  (e: 'select', id: string): void
  (e: 'open-page', payload: { pageId: string; sectionSlug?: string }): void
  (e: 'open-topic', topicId: string): void
  (e: 'back-to-pages'): void
  (e: 'reload'): void
}>()

type GraphFilter = 'all' | 'pages' | 'sections' | 'topics' | 'orphans'

const filter = ref<GraphFilter>('all')
const showSectionLinks = ref(true)
const search = ref('')
const hoverId = ref<string | null>(null)
const pulsingId = ref<string | null>(null)
const previewSnippet = ref('')
const containerRef = ref<HTMLDivElement | null>(null)
const svgRef = ref<SVGSVGElement | null>(null)

const tx = ref(0)
const ty = ref(0)
const scale = ref(1)
const ready = ref(false)
let hasCamera = false

interface LayoutNode {
  id: string
  x: number
  y: number
  kind: 'page' | 'section' | 'topic'
  w: number
  h: number
  radius: number
  node: GraphConcept
}

interface LayoutLink {
  id: string
  from: string
  to: string
  edge_type: string
  path: string
  labelX: number
  labelY: number
  linkText: string
}

const positions = new Map<string, { x: number; y: number }>()
const rNodes = ref<LayoutNode[]>([])
const rLinks = ref<LayoutLink[]>([])
let lastKey = ''
let layoutTries = 0
let resizeObserver: ResizeObserver | null = null
let resizeTimer: ReturnType<typeof setTimeout> | null = null
let hoverPrefetchTimer: ReturnType<typeof setTimeout> | null = null
let pulseTimer: ReturnType<typeof setTimeout> | null = null
let cameraAnimRaf: number | null = null
let dragRaf: number | null = null
let pendingDragPos: { id: string; x: number; y: number } | null = null
let previewSeq = 0

// Exclude the synthetic hidden root concept from cluttering the graph unless it's the only node.
const graphNodes = computed<GraphConcept[]>(() => {
  const nonRoot = props.concepts.filter((c) => !c.is_root)
  return nonRoot.length ? nonRoot : props.concepts
})

const nodeById = computed(() => {
  const m = new Map<string, GraphConcept>()
  for (const n of graphNodes.value) m.set(n.id, n)
  return m
})

function kindOf(n: GraphConcept): 'page' | 'section' | 'topic' {
  if (n.node_type === 'section') return 'section'
  if (n.node_type === 'document') return 'page'
  return 'topic'
}

// Compute connection counts (section links + topic links) to identify Orphans.
const degreeMap = computed(() => {
  const deg = new Map<string, number>()
  for (const e of props.edges) {
    if (!nodeById.value.has(e.from_node_id) || !nodeById.value.has(e.to_node_id)) continue
    deg.set(e.from_node_id, (deg.get(e.from_node_id) || 0) + 1)
    deg.set(e.to_node_id, (deg.get(e.to_node_id) || 0) + 1)
  }
  return deg
})

const counts = computed(() => {
  let pages = 0, sections = 0, topics = 0, orphans = 0
  for (const n of graphNodes.value) {
    const k = kindOf(n)
    if (k === 'page') {
      pages++
      if ((degreeMap.value.get(n.id) || 0) === 0) orphans++
    } else if (k === 'section') {
      sections++
    } else {
      topics++
    }
  }
  return { all: graphNodes.value.length, pages, sections, topics, orphans }
})

const visibleIds = computed<Set<string>>(() => {
  const q = search.value.trim().toLowerCase()
  const out = new Set<string>()
  for (const n of graphNodes.value) {
    const k = kindOf(n)
    if (filter.value === 'pages' && k !== 'page') continue
    if (filter.value === 'sections' && k !== 'section' && k !== 'page') continue
    if (filter.value === 'topics' && k !== 'topic') continue
    if (filter.value === 'orphans' && !(k === 'page' && (degreeMap.value.get(n.id) || 0) === 0)) continue
    if (!showSectionLinks.value && k === 'section') continue
    if (q) {
      const hay = `${n.label || ''} ${n.page_title || ''} ${n.description || ''}`.toLowerCase()
      if (!hay.includes(q)) continue
    }
    out.add(n.id)
  }
  return out
})

// Pre-computed O(1) adjacency lookup over rendered links so hovering never scans O(E).
const adjacencyMap = computed(() => {
  const adj = new Map<string, Set<string>>()
  for (const l of rLinks.value) {
    let a = adj.get(l.from)
    if (!a) { a = new Set<string>([l.from]); adj.set(l.from, a) }
    a.add(l.to)
    let b = adj.get(l.to)
    if (!b) { b = new Set<string>([l.to]); adj.set(l.to, b) }
    b.add(l.from)
  }
  return adj
})

const selectedNode = computed(() => (props.selectedId ? nodeById.value.get(props.selectedId) || null : null))

const selectedIncoming = computed(() => {
  if (!selectedNode.value) return []
  const id = selectedNode.value.id
  return props.edges.filter((e) => e.to_node_id === id && e.edge_type !== 'has_section' && e.edge_type !== 'categorized_as')
})

const selectedOutgoing = computed(() => {
  if (!selectedNode.value) return []
  const id = selectedNode.value.id
  return props.edges.filter((e) => e.from_node_id === id && e.edge_type !== 'has_section' && e.edge_type !== 'categorized_as')
})

// Pages categorized under the currently selected Topic node.
const selectedTopicPages = computed<GraphConcept[]>(() => {
  const n = selectedNode.value
  if (!n || kindOf(n) !== 'topic') return []
  const ids = new Set<string>()
  for (const e of props.edges) {
    if (e.edge_type === 'categorized_as' && e.to_node_id === n.id) {
      ids.add(e.from_node_id)
    }
  }
  const out: GraphConcept[] = []
  for (const pid of ids) {
    const pageNode = nodeById.value.get(pid)
    if (pageNode && kindOf(pageNode) === 'page') out.push(pageNode)
  }
  out.sort((a, b) => (a.label || '').localeCompare(b.label || ''))
  return out
})

// Headings exposed on the selected Page node for 1-click jump to any # section.
const selectedHeadings = computed(() => {
  const n = selectedNode.value
  if (!n || kindOf(n) !== 'page') return []
  return (n.headings || []).slice(0, 8)
})

const focusSet = computed<Set<string> | null>(() => {
  const target = hoverId.value || props.selectedId
  if (!target || !visibleIds.value.has(target)) return null
  return adjacencyMap.value.get(target) || new Set<string>([target])
})

function extractSnippet(markdown: string): string {
  if (!markdown) return ''
  let inFence = false
  for (const rawLine of markdown.split(/\r?\n/)) {
    const line = rawLine.trim()
    if (line.startsWith('```')) { inFence = !inFence; continue }
    if (inFence || !line || line.startsWith('#') || line.startsWith('|') || line.startsWith('---')) continue
    const clean = line
      .replace(/\[\[node:[^\]|]+\|([^\]]+)\]\]/g, '$1')
      .replace(/\[\[([^\]|]+)\|([^\]]+)\]\]/g, '$2')
      .replace(/\[\[([^\]]+)\]\]/g, '$1')
      .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
      .replace(/[`*_]/g, '')
    return clean.length > 200 ? `${clean.slice(0, 197)}…` : clean
  }
  return ''
}

function pageIdForNode(n: GraphConcept | null | undefined): string {
  if (!n) return ''
  const k = kindOf(n)
  if (k === 'page') return n.id
  if (k === 'section') return n.page_id || ''
  return ''
}

function scheduleNodePrefetch(id: string) {
  if (hoverPrefetchTimer) clearTimeout(hoverPrefetchTimer)
  const n = nodeById.value.get(id)
  const pid = pageIdForNode(n)
  if (!pid || !props.kbId) return
  hoverPrefetchTimer = setTimeout(() => {
    hoverPrefetchTimer = null
    prefetchDocument(props.kbId, pid)
    prefetchConnections(props.kbId, pid)
  }, 140)
}

function cancelNodePrefetch() {
  if (hoverPrefetchTimer) { clearTimeout(hoverPrefetchTimer); hoverPrefetchTimer = null }
}

function onNodeEnter(id: string) {
  hoverId.value = id
  scheduleNodePrefetch(id)
}

function onNodeLeave() {
  hoverId.value = null
  cancelNodePrefetch()
}

// Hydrate & prefetch the selected Page/Section so opening it is instant AND
// even pages with an empty excerpt display a rich live preview snippet.
async function hydrateSelectedPreview(node: GraphConcept | null) {
  const run = ++previewSeq
  previewSnippet.value = ''
  const pid = pageIdForNode(node)
  if (!pid || !props.kbId) return
  prefetchConnections(props.kbId, pid)
  const cached = getCachedDocument(props.kbId, pid)
  if (cached?.document?.content) {
    previewSnippet.value = extractSnippet(cached.document.content)
    return
  }
  try {
    const bundle = await fetchDocumentBundle(props.kbId, pid, { fallbackBrowse: false })
    if (run === previewSeq && bundle.document?.content) {
      previewSnippet.value = extractSnippet(bundle.document.content)
    }
  } catch {
    // Non-blocking preview enrichment.
  }
}

watch(selectedNode, (node) => { void hydrateSelectedPreview(node) }, { immediate: true })

function size() {
  const r = containerRef.value?.getBoundingClientRect()
  return { w: r?.width || 1000, h: r?.height || 660 }
}

function dimsFor(n: GraphConcept): { w: number; h: number; radius: number } {
  const k = kindOf(n)
  const labelLen = Math.min(24, (n.label || '').length)
  if (k === 'section') {
    const w = Math.max(106, Math.min(184, 34 + labelLen * 6.8))
    return { w, h: 28, radius: Math.max(w / 2, 22) }
  }
  if (k === 'topic') {
    return { w: 46, h: 46, radius: 28 }
  }
  const w = Math.max(126, Math.min(196, 42 + labelLen * 7.1))
  return { w, h: 38, radius: Math.max(w / 2, 34) }
}

function computeLinkGeometry(e: GraphEdge, s: { x: number; y: number }, t: { x: number; y: number }): LayoutLink {
  const mx = (s.x + t.x) / 2
  const my = (s.y + t.y) / 2
  const dx = t.x - s.x
  const dy = t.y - s.y
  const len = Math.hypot(dx, dy) || 1
  const bow = e.edge_type === 'has_section' ? 0 : Math.min(34, len * 0.14)
  const cx = mx - (dy / len) * bow
  const cy = my + (dx / len) * bow
  return {
    id: e.id,
    from: e.from_node_id,
    to: e.to_node_id,
    edge_type: e.edge_type || 'related',
    path: `M${s.x},${s.y} Q${cx},${cy} ${t.x},${t.y}`,
    labelX: (s.x + 2 * cx + t.x) / 4,
    labelY: (s.y + 2 * cy + t.y) / 4,
    linkText: e.link_text || (e.edge_type === 'section_link' ? 'links to' : ''),
  }
}

function computeLayout() {
  const { w, h } = size()
  const cx = w / 2
  const cy = h / 2
  const nodes = graphNodes.value
  const seed = new Map<string, { x: number; y: number }>()
  let warmCount = 0

  const topics = nodes.filter((n) => kindOf(n) === 'topic')
  const pages = nodes.filter((n) => kindOf(n) === 'page')
  const sections = nodes.filter((n) => kindOf(n) === 'section')

  // Warm-start from existing positions so incremental refreshes keep nodes stable.
  for (const n of nodes) {
    const prev = positions.get(n.id)
    if (prev && Number.isFinite(prev.x) && Number.isFinite(prev.y)) {
      seed.set(n.id, { x: prev.x, y: prev.y })
      warmCount++
    }
  }

  topics.forEach((t, i) => {
    if (seed.has(t.id)) return
    const a = -Math.PI / 2 + (i / Math.max(topics.length, 1)) * Math.PI * 2
    const r = Math.min(w, h) * 0.34
    seed.set(t.id, { x: cx + Math.cos(a) * r, y: cy + Math.sin(a) * r })
  })

  pages.forEach((p, i) => {
    if (seed.has(p.id)) return
    const a = -Math.PI / 2 + (i / Math.max(pages.length, 1)) * Math.PI * 2 + 0.35
    const r = pages.length <= 1 ? 0 : Math.min(w, h) * (p.is_home ? 0.08 : 0.24)
    seed.set(p.id, { x: cx + Math.cos(a) * r, y: cy + Math.sin(a) * r })
  })

  const secPerPage = new Map<string, number>()
  sections.forEach((s) => {
    if (seed.has(s.id)) return
    const pid = s.page_id || s.parent_id || ''
    const parentPos = seed.get(pid) || { x: cx, y: cy }
    const idx = secPerPage.get(pid) || 0
    secPerPage.set(pid, idx + 1)
    const a = -Math.PI / 3 + idx * 1.15
    seed.set(s.id, { x: parentPos.x + Math.cos(a) * 110, y: parentPos.y + Math.sin(a) * 86 })
  })

  if (nodes.length < 2) return seed

  const idxMap = new Map<string, number>()
  nodes.forEach((n, i) => idxMap.set(n.id, i))
  const simNodes: SimNode[] = nodes.map((n) => {
    const p = seed.get(n.id) || { x: cx, y: cy }
    const d = dimsFor(n)
    return { id: n.id, x: p.x, y: p.y, vx: 0, vy: 0, fx: null, fy: null, radius: d.radius * 0.85 }
  })

  const simLinks: SimLink[] = props.edges
    .filter((e) => idxMap.has(e.from_node_id) && idxMap.has(e.to_node_id))
    .map((e) => ({
      source: idxMap.get(e.from_node_id)!,
      target: idxMap.get(e.to_node_id)!,
      distance: e.edge_type === 'has_section' ? 92 : e.edge_type === 'section_link' ? 175 : 155,
      strength: e.edge_type === 'has_section' ? 0.85 : e.edge_type === 'section_link' ? 0.55 : 0.35,
    }))

  const isWarm = warmCount >= Math.max(1, Math.floor(nodes.length * 0.6))
  const sim = new ForceSim(simNodes, simLinks, w, h, -950)
  if (isWarm) sim.alpha = 0.28
  const ticks = isWarm ? 42 : (nodes.length > 150 ? 85 : 130)
  for (let i = 0; i < ticks; i++) sim.tick()
  sim.resolveOverlaps(isWarm ? 30 : 65)

  const out = new Map<string, { x: number; y: number }>()
  for (const sn of simNodes) out.set(sn.id, { x: sn.x, y: sn.y })
  return out
}

function paint() {
  const vis = visibleIds.value
  rNodes.value = graphNodes.value
    .filter((n) => vis.has(n.id))
    .map((n) => {
      const p = positions.get(n.id) || { x: 0, y: 0 }
      const d = dimsFor(n)
      return { id: n.id, x: p.x, y: p.y, kind: kindOf(n), w: d.w, h: d.h, radius: d.radius, node: n }
    })

  rLinks.value = props.edges
    .filter((e) => {
      if (!showSectionLinks.value && (e.edge_type === 'section_link' || e.edge_type === 'has_section')) return false
      return positions.has(e.from_node_id) && positions.has(e.to_node_id)
        && vis.has(e.from_node_id) && vis.has(e.to_node_id)
    })
    .map((e) => computeLinkGeometry(e, positions.get(e.from_node_id)!, positions.get(e.to_node_id)!))
}

function cancelCameraAnimation() {
  if (cameraAnimRaf !== null) {
    cancelAnimationFrame(cameraAnimRaf)
    cameraAnimRaf = null
  }
}

function prefersReducedMotion(): boolean {
  try {
    return typeof window !== 'undefined' && window.matchMedia?.('(prefers-reduced-motion: reduce)').matches
  } catch {
    return false
  }
}

function animateCameraTo(targetTx: number, targetTy: number, targetScale: number, animate = true) {
  cancelCameraAnimation()
  hasCamera = true
  if (!animate || !ready.value || prefersReducedMotion() || typeof requestAnimationFrame !== 'function') {
    tx.value = targetTx
    ty.value = targetTy
    scale.value = targetScale
    return
  }
  const startTx = tx.value
  const startTy = ty.value
  const startScale = scale.value
  const duration = 240
  const startAt = performance.now()
  const step = (now: number) => {
    const t = Math.min(1, (now - startAt) / duration)
    const ease = 1 - Math.pow(1 - t, 3)
    tx.value = startTx + (targetTx - startTx) * ease
    ty.value = startTy + (targetTy - startTy) * ease
    scale.value = startScale + (targetScale - startScale) * ease
    if (t < 1) {
      cameraAnimRaf = requestAnimationFrame(step)
    } else {
      cameraAnimRaf = null
    }
  }
  cameraAnimRaf = requestAnimationFrame(step)
}

function triggerPulse(id: string) {
  if (pulseTimer) clearTimeout(pulseTimer)
  pulsingId.value = id
  pulseTimer = setTimeout(() => {
    pulseTimer = null
    if (pulsingId.value === id) pulsingId.value = null
  }, 1500)
}

function fit(animate = false) {
  if (!rNodes.value.length) return
  const { w, h } = size()
  if (w < 2 || h < 2) return
  let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity
  for (const n of rNodes.value) {
    minX = Math.min(minX, n.x - n.w / 2)
    minY = Math.min(minY, n.y - n.h / 2)
    maxX = Math.max(maxX, n.x + n.w / 2)
    maxY = Math.max(maxY, n.y + n.h / 2)
  }
  if (!Number.isFinite(minX)) return
  const pad = 76
  minX -= pad; minY -= pad; maxX += pad; maxY += pad
  const bw = Math.max(maxX - minX, 1)
  const bh = Math.max(maxY - minY, 1)
  const s = Math.max(0.32, Math.min(w / bw, h / bh, 1.18))
  const offsetX = props.selectedId && w > 760 ? -155 : 0
  const offsetY = props.selectedId && w <= 760 ? -130 : 0
  const nextTx = (w - bw * s) / 2 + offsetX - minX * s
  const nextTy = (h - bh * s) / 2 + offsetY - minY * s
  animateCameraTo(nextTx, nextTy, s, animate)
}

function focusNode(id: string, opts?: { animate?: boolean; pulse?: boolean; ensureVisible?: boolean }) {
  if (!id) return
  if (opts?.ensureVisible && nodeById.value.has(id) && !visibleIds.value.has(id)) {
    filter.value = 'all'
    search.value = ''
    if (kindOf(nodeById.value.get(id)!) === 'section') showSectionLinks.value = true
    if (lastKey) paint()
  }
  const p = positions.get(id)
  if (!p) return
  const { w, h } = size()
  if (w < 2 || h < 2) return
  const s = Math.max(scale.value, 1.05)
  const offsetX = w > 760 ? -155 : 0
  const offsetY = w <= 760 ? -130 : 0
  const nextTx = w / 2 + offsetX - p.x * s
  const nextTy = h / 2 + offsetY - p.y * s
  animateCameraTo(nextTx, nextTy, s, opts?.animate ?? true)
  if (opts?.pulse) triggerPulse(id)
}

function applyLayout(refit: boolean) {
  if (!props.active) return
  const { w, h } = size()
  if ((w < 2 || h < 2) && layoutTries < 40) {
    layoutTries++
    requestAnimationFrame(() => applyLayout(refit))
    return
  }
  layoutTries = 0
  const next = computeLayout()
  positions.clear()
  for (const [k, v] of next) positions.set(k, v)
  paint()
  if (refit) {
    if (props.selectedId && positions.has(props.selectedId)) {
      focusNode(props.selectedId, { animate: false, pulse: props.focusNonce > 0, ensureVisible: true })
    } else {
      fit(false)
      requestAnimationFrame(() => {
        if (!props.selectedId) fit(false)
      })
    }
  }
  ready.value = true
}

function syncData() {
  if (!graphNodes.value.length) {
    rNodes.value = []
    rLinks.value = []
    lastKey = ''
    ready.value = true
    return
  }
  const key = graphNodes.value.map((n) => n.id).join('|') + '::' + props.edges.length
  if (key === lastKey) { paint(); return }
  const first = !lastKey || !hasCamera
  lastKey = key
  if (props.active) {
    nextTick(() => applyLayout(first))
  }
}

function zoomBy(factor: number) {
  cancelCameraAnimation()
  const { w, h } = size()
  const next = Math.max(0.18, Math.min(4, scale.value * factor))
  tx.value = w / 2 - (w / 2 - tx.value) * (next / scale.value)
  ty.value = h / 2 - (h / 2 - ty.value) * (next / scale.value)
  scale.value = next
  hasCamera = true
}

function onWheel(e: WheelEvent) {
  e.preventDefault()
  cancelCameraAnimation()
  const rect = svgRef.value?.getBoundingClientRect()
  if (!rect) return
  const px = e.clientX - rect.left
  const py = e.clientY - rect.top
  const factor = e.deltaY < 0 ? 1.12 : 1 / 1.12
  const next = Math.max(0.18, Math.min(4, scale.value * factor))
  tx.value = px - (px - tx.value) * (next / scale.value)
  ty.value = py - (py - ty.value) * (next / scale.value)
  scale.value = next
  hasCamera = true
}

// Pan & rAF-throttled local node drag
let panning = false
let panMoved = false
let panStart = { x: 0, y: 0, tx: 0, ty: 0 }
let dragId: string | null = null
let dragMoved = false
let dragStart = { x: 0, y: 0 }

function onBgDown(e: MouseEvent) {
  if (e.button !== 0) return
  cancelCameraAnimation()
  panning = true
  panMoved = false
  panStart = { x: e.clientX, y: e.clientY, tx: tx.value, ty: ty.value }
  window.addEventListener('mousemove', onPanMove)
  window.addEventListener('mouseup', onPanUp)
}
function onPanMove(e: MouseEvent) {
  if (!panning) return
  if (Math.abs(e.clientX - panStart.x) + Math.abs(e.clientY - panStart.y) > 3) panMoved = true
  tx.value = panStart.tx + (e.clientX - panStart.x)
  ty.value = panStart.ty + (e.clientY - panStart.y)
  hasCamera = true
}
function onPanUp() {
  if (panning && !panMoved) emit('select', '')
  panning = false
  window.removeEventListener('mousemove', onPanMove)
  window.removeEventListener('mouseup', onPanUp)
}

function applyDraggedNodePosition(id: string, x: number, y: number) {
  positions.set(id, { x, y })
  const node = rNodes.value.find((n) => n.id === id)
  if (node) {
    node.x = x
    node.y = y
  }
  const edgeById = new Map<string, GraphEdge>()
  for (const e of props.edges) edgeById.set(e.id, e)
  for (let i = 0; i < rLinks.value.length; i++) {
    const l = rLinks.value[i]
    if (l.from !== id && l.to !== id) continue
    const s = positions.get(l.from)
    const t = positions.get(l.to)
    const raw = edgeById.get(l.id)
    if (s && t && raw) {
      rLinks.value[i] = computeLinkGeometry(raw, s, t)
    }
  }
}

function onNodeDown(e: MouseEvent, id: string) {
  if (e.button !== 0) return
  e.stopPropagation()
  cancelCameraAnimation()
  dragId = id
  dragMoved = false
  dragStart = { x: e.clientX, y: e.clientY }
  window.addEventListener('mousemove', onNodeMove)
  window.addEventListener('mouseup', onNodeUp)
}
function onNodeMove(e: MouseEvent) {
  if (!dragId || !svgRef.value) return
  if (!dragMoved) {
    if (Math.hypot(e.clientX - dragStart.x, e.clientY - dragStart.y) < 3) return
    dragMoved = true
  }
  const rect = svgRef.value.getBoundingClientRect()
  const x = (e.clientX - rect.left - tx.value) / scale.value
  const y = (e.clientY - rect.top - ty.value) / scale.value
  if (!Number.isFinite(x) || !Number.isFinite(y)) return
  pendingDragPos = { id: dragId, x, y }
  if (dragRaf === null) {
    dragRaf = requestAnimationFrame(() => {
      dragRaf = null
      if (pendingDragPos) {
        const next = pendingDragPos
        pendingDragPos = null
        applyDraggedNodePosition(next.id, next.x, next.y)
      }
    })
  }
}
function onNodeUp() {
  const id = dragId
  const dragged = dragMoved
  dragId = null
  if (dragRaf !== null) {
    cancelAnimationFrame(dragRaf)
    dragRaf = null
  }
  if (pendingDragPos) {
    applyDraggedNodePosition(pendingDragPos.id, pendingDragPos.x, pendingDragPos.y)
    pendingDragPos = null
  }
  window.removeEventListener('mousemove', onNodeMove)
  window.removeEventListener('mouseup', onNodeUp)
  if (!dragged && id) emit('select', props.selectedId === id ? '' : id)
}

function openNodeDirectly(node: GraphConcept | null | undefined) {
  if (!node) return
  const k = kindOf(node)
  if (k === 'section' && node.page_id) {
    emit('open-page', { pageId: node.page_id, sectionSlug: node.section_slug })
  } else if (k === 'page') {
    emit('open-page', { pageId: node.id })
  } else if (k === 'topic') {
    emit('open-topic', node.id)
  }
}

function openEdgeTargetInEditor(nodeId: string) {
  const node = nodeById.value.get(nodeId)
  if (node) openNodeDirectly(node)
}

function openSelectedInEditor() {
  openNodeDirectly(selectedNode.value)
}

function isDimmed(id: string): boolean {
  return !!focusSet.value && !focusSet.value.has(id)
}

function edgeStateClass(l: LayoutLink): string[] {
  const cls = ['wkg-edge', `is-${l.edge_type}`]
  if (focusSet.value) {
    if (focusSet.value.has(l.from) && focusSet.value.has(l.to)) cls.push('lit')
    else cls.push('faded')
  }
  return cls
}

// Keyboard shortcuts when Graph is active: Enter opens selected node, Esc clears
// selection (or returns to Pages), f fits the graph.
function onKeyDown(e: KeyboardEvent) {
  if (!props.active) return
  const tag = (e.target as HTMLElement | null)?.tagName
  if (tag === 'INPUT' || tag === 'TEXTAREA' || (e.target as HTMLElement | null)?.isContentEditable) return
  if (e.metaKey || e.ctrlKey || e.altKey) return
  if (e.key === 'Enter' && selectedNode.value) {
    e.preventDefault()
    openSelectedInEditor()
  } else if (e.key === 'Escape') {
    if (props.selectedId) {
      e.preventDefault()
      emit('select', '')
    } else {
      e.preventDefault()
      emit('back-to-pages')
    }
  } else if (e.key.toLowerCase() === 'f') {
    e.preventDefault()
    fit(true)
  }
}
onMounted(() => window.addEventListener('keydown', onKeyDown))

watch(() => [props.concepts, props.edges] as const, () => syncData(), { immediate: true })
watch([filter, showSectionLinks, search], () => { if (lastKey) paint() })
watch(() => props.selectedId, (id) => {
  if (props.active && id && positions.has(id)) {
    focusNode(id, { animate: true, ensureVisible: true })
  }
})

// Returning to Graph (or clicking "Show in Graph" from a Document) keeps the
// existing layout & camera intact and smoothly glides + pulses the target node.
watch(
  () => [props.active, props.focusNonce] as const,
  ([isActive, nonce], [, prevNonce]) => {
    if (!isActive) return
    nextTick(() => {
      if (!positions.size && graphNodes.value.length) {
        applyLayout(true)
        return
      }
      if (props.selectedId && (nonce !== prevNonce || !hasCamera)) {
        focusNode(props.selectedId, { animate: hasCamera, pulse: true, ensureVisible: true })
      } else if (!hasCamera && rNodes.value.length) {
        fit(false)
      }
    })
  },
)

watch(containerRef, (el) => {
  if (el && !resizeObserver) {
    resizeObserver = new ResizeObserver((entries) => {
      if (!props.active) return
      const rect = entries[0]?.contentRect
      if (!rect || rect.width < 2 || rect.height < 2) return
      if (resizeTimer) clearTimeout(resizeTimer)
      resizeTimer = setTimeout(() => {
        if (!props.active || !lastKey) return
        if (!hasCamera) fit(false)
      }, 120)
    })
    resizeObserver.observe(el)
  }
})

onBeforeUnmount(() => {
  window.removeEventListener('keydown', onKeyDown)
  resizeObserver?.disconnect()
  cancelCameraAnimation()
  cancelNodePrefetch()
  if (dragRaf !== null) cancelAnimationFrame(dragRaf)
  if (resizeTimer) clearTimeout(resizeTimer)
  if (pulseTimer) clearTimeout(pulseTimer)
  window.removeEventListener('mousemove', onPanMove)
  window.removeEventListener('mouseup', onPanUp)
  window.removeEventListener('mousemove', onNodeMove)
  window.removeEventListener('mouseup', onNodeUp)
})

defineExpose({ fit, focusNode })
</script>

<template>
  <div class="wkg-root">
    <!-- Top glass command bar: search, filter pills, section-links toggle, & Pages|Graph switch -->
    <div class="wkg-topbar">
      <div class="wkg-search-box">
        <Icon icon="tabler:search" aria-hidden="true" />
        <input
          v-model="search"
          type="text"
          class="wkg-search-input"
          placeholder="Filter pages, # sections, topics…"
          aria-label="Filter graph nodes"
        />
        <button v-if="search" type="button" class="wkg-search-clear" aria-label="Clear filter" @click="search = ''">
          <Icon icon="tabler:x" aria-hidden="true" />
        </button>
      </div>

      <div class="wkg-pills" role="group" aria-label="Graph filters">
        <button type="button" class="wkg-pill" :class="{ on: filter === 'all' }" @click="filter = 'all'">
          All <span>{{ counts.all }}</span>
        </button>
        <button type="button" class="wkg-pill" :class="{ on: filter === 'pages' }" @click="filter = 'pages'">
          Pages <span>{{ counts.pages }}</span>
        </button>
        <button type="button" class="wkg-pill is-sec" :class="{ on: filter === 'sections' }" @click="filter = 'sections'">
          # Sections <span>{{ counts.sections }}</span>
        </button>
        <button v-if="counts.topics" type="button" class="wkg-pill is-topic" :class="{ on: filter === 'topics' }" @click="filter = 'topics'">
          Topics <span>{{ counts.topics }}</span>
        </button>
        <button v-if="counts.orphans" type="button" class="wkg-pill is-warn" :class="{ on: filter === 'orphans' }" @click="filter = 'orphans'">
          Orphans <span>{{ counts.orphans }}</span>
        </button>
      </div>

      <button
        type="button"
        class="wkg-toggle-chip doc-wide"
        :class="{ on: showSectionLinks }"
        @click="showSectionLinks = !showSectionLinks"
      >
        <Icon icon="tabler:link" aria-hidden="true" />
        <span>Section links</span>
      </button>

      <span class="doc-grow" />

      <slot name="view-switch" />

      <IconButton icon="tabler:refresh" label="Refresh graph" size="sm" :spin="loading" @click="emit('reload')" />
    </div>

    <!-- Interactive full-bleed SVG canvas -->
    <div ref="containerRef" class="wkg-canvas-wrap">
      <svg ref="svgRef" class="wkg-svg" @wheel="onWheel" @mousedown="onBgDown" @contextmenu.prevent>
        <defs>
          <pattern id="wkg-dots" width="28" height="28" patternUnits="userSpaceOnUse">
            <circle cx="1.5" cy="1.5" r="1.1" class="wkg-dot" />
          </pattern>
          <marker id="wkg-arrow-sec" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
            <path d="M 1 1 L 9 5 L 1 9 z" class="wkg-arrow-sec" />
          </marker>
          <marker id="wkg-arrow-page" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="5" markerHeight="5" orient="auto-start-reverse">
            <path d="M 1 1 L 9 5 L 1 9 z" class="wkg-arrow-page" />
          </marker>
        </defs>

        <rect x="-50%" y="-50%" width="200%" height="200%" fill="url(#wkg-dots)" class="wkg-grid-bg" />

        <g :transform="`translate(${tx},${ty}) scale(${scale})`" :style="{ opacity: ready ? 1 : 0, transition: 'opacity .2s ease' }">
          <!-- Directed edges -->
          <g class="wkg-edges">
            <path
              v-for="l in rLinks"
              :key="l.id"
              :d="l.path"
              :class="edgeStateClass(l)"
              :marker-end="l.edge_type === 'section_link' ? 'url(#wkg-arrow-sec)' : (l.edge_type === 'links_to' ? 'url(#wkg-arrow-page)' : undefined)"
            />
          </g>

          <!-- Nodes across 3 semantic visual layers -->
          <g class="wkg-nodes">
            <g
              v-for="n in rNodes"
              :key="n.id"
              :transform="`translate(${n.x},${n.y})`"
              class="wkg-node"
              :class="[`kind-${n.kind}`, { dim: isDimmed(n.id), sel: n.id === selectedId, hov: n.id === hoverId, pulsing: n.id === pulsingId }]"
              :data-node-id="n.id"
              @mousedown="onNodeDown($event, n.id)"
              @mouseenter="onNodeEnter(n.id)"
              @mouseleave="onNodeLeave"
              @dblclick.stop="openNodeDirectly(n.node)"
            >
              <!-- Spotlight pulse ring when returning from Document -->
              <rect
                v-if="n.id === pulsingId && n.kind !== 'topic'"
                :x="-n.w / 2 - 8"
                :y="-n.h / 2 - 8"
                :width="n.w + 16"
                :height="n.h + 16"
                :rx="n.kind === 'section' ? 20 : 14"
                class="wkg-focus-pulse"
                :class="n.kind"
              />
              <circle
                v-else-if="n.id === pulsingId && n.kind === 'topic'"
                r="38"
                class="wkg-focus-pulse topic"
              />

              <!-- Topic node: soft halo + violet diamond -->
              <template v-if="n.kind === 'topic'">
                <circle r="32" class="wkg-topic-halo" />
                <rect x="-15" y="-15" width="30" height="30" rx="7" transform="rotate(45)" class="wkg-topic-shape" />
                <text y="34" text-anchor="middle" class="wkg-node-lbl is-topic">{{ truncate(n.node.label, 24) }}</text>
              </template>

              <!-- Linked Section node: emerald # pill -->
              <template v-else-if="n.kind === 'section'">
                <rect
                  :x="-n.w / 2"
                  :y="-n.h / 2"
                  :width="n.w"
                  :height="n.h"
                  rx="14"
                  class="wkg-sec-shape"
                />
                <text y="1" text-anchor="middle" dominant-baseline="central" class="wkg-sec-lbl">
                  # {{ truncate(n.node.label, 22) }}
                </text>
              </template>

              <!-- Wiki Page node: crisp surface card -->
              <template v-else>
                <rect
                  :x="-n.w / 2"
                  :y="-n.h / 2"
                  :width="n.w"
                  :height="n.h"
                  rx="10"
                  class="wkg-page-shape"
                  :class="{ home: n.node.is_home }"
                />
                <text y="1" text-anchor="middle" dominant-baseline="central" class="wkg-page-lbl">
                  {{ truncate(n.node.label, 24) }}
                </text>
                <g v-if="(n.node.incoming_links || 0) > 0" :transform="`translate(${n.w / 2 - 4}, ${-n.h / 2 + 2})`">
                  <circle r="9" class="wkg-badge-bg" />
                  <text text-anchor="middle" dominant-baseline="central" class="wkg-badge-txt">
                    {{ n.node.incoming_links }}
                  </text>
                </g>
              </template>
            </g>
          </g>
        </g>
      </svg>

      <!-- Bottom-left legend -->
      <div class="wkg-legend">
        <span class="wkg-leg-item"><i class="wkg-swatch page" />Page</span>
        <span class="wkg-leg-item"><i class="wkg-swatch sec" /># Linked Section</span>
        <span class="wkg-leg-item"><i class="wkg-swatch topic" />Topic</span>
        <span class="wkg-leg-item"><i class="wkg-line sec" />Section link</span>
      </div>

      <!-- Bottom-right zoom controls -->
      <div class="wkg-zoom" :class="{ 'with-preview': !!selectedNode }">
        <button type="button" class="gx-ctrl" title="Zoom in" aria-label="Zoom in" @click="zoomBy(1.25)">
          <Icon icon="tabler:plus" aria-hidden="true" />
        </button>
        <span class="gx-ctrl-read">{{ Math.round(scale * 100) }}%</span>
        <button type="button" class="gx-ctrl" title="Zoom out" aria-label="Zoom out" @click="zoomBy(0.8)">
          <Icon icon="tabler:minus" aria-hidden="true" />
        </button>
        <button type="button" class="gx-ctrl fit" title="Fit graph (F)" aria-label="Fit graph" @click="fit(true)">
          <Icon icon="tabler:focus-centered" aria-hidden="true" />
        </button>
      </div>

      <!-- Glass slide-over preview card with instant section jump & live snippet -->
      <Transition name="gx-ins-fade">
        <aside v-if="selectedNode" class="wkg-preview" aria-label="Selected node details">
          <div class="wkg-prev-head">
            <span class="wkg-prev-badge" :class="kindOf(selectedNode)">
              <Icon
                :icon="kindOf(selectedNode) === 'section' ? 'tabler:hash' : (kindOf(selectedNode) === 'topic' ? 'tabler:topology-star-3' : 'tabler:file-text')"
                aria-hidden="true"
              />
              <span>{{ kindOf(selectedNode) === 'section' ? 'Linked Section' : (kindOf(selectedNode) === 'topic' ? 'Topic' : 'Wiki Page') }}</span>
            </span>
            <span v-if="selectedNode.updated_at || selectedNode.created_at" class="wkg-prev-time">
              {{ relativeTime(selectedNode.updated_at || selectedNode.created_at) }}
            </span>
            <button type="button" class="gx-ins-x" aria-label="Close preview" @click="emit('select', '')">
              <Icon icon="tabler:x" aria-hidden="true" />
            </button>
          </div>

          <h3 class="wkg-prev-title">{{ selectedNode.label }}</h3>

          <button
            v-if="kindOf(selectedNode) === 'section' && selectedNode.page_title && selectedNode.page_id"
            type="button"
            class="wkg-prev-parent"
            @click="emit('select', selectedNode.page_id)"
          >
            <Icon icon="tabler:file-text" aria-hidden="true" />
            <span class="kx-cut">Inside <b>{{ selectedNode.page_title }}</b></span>
          </button>
          <p v-else-if="selectedNode.description || previewSnippet" class="wkg-prev-desc">
            {{ selectedNode.description || previewSnippet }}
          </p>

          <!-- Primary Document / Topic CTA -->
          <div class="wkg-prev-cta">
            <KbButton
              variant="primary"
              :icon="kindOf(selectedNode) === 'section' ? 'tabler:arrow-right' : (kindOf(selectedNode) === 'topic' ? 'tabler:folders' : 'tabler:pencil')"
              @click="openSelectedInEditor"
            >
              {{
                kindOf(selectedNode) === 'section'
                  ? 'Jump to § Section'
                  : (kindOf(selectedNode) === 'topic'
                    ? (selectedTopicPages.length ? `Browse ${selectedTopicPages.length} ${selectedTopicPages.length === 1 ? 'page' : 'pages'}` : 'View in Wiki')
                    : 'Open page')
              }}
            </KbButton>
            <KbButton
              v-if="kindOf(selectedNode) === 'section' && selectedNode.page_id"
              variant="ghost"
              small
              icon="tabler:file-text"
              @click="emit('open-page', { pageId: selectedNode.page_id })"
            >Full page</KbButton>
            <kbd class="wkg-enter-hint doc-wide" title="Press Enter to open">↵</kbd>
          </div>

          <div class="wkg-prev-scroll">
            <!-- Clickable page sections for direct jump into any heading -->
            <div v-if="selectedHeadings.length" class="wkg-prev-group">
              <div class="wkg-prev-gh">Sections ({{ selectedHeadings.length }})</div>
              <div class="wkg-prev-secs">
                <button
                  v-for="h in selectedHeadings"
                  :key="h.slug"
                  type="button"
                  class="wkg-prev-sec-chip"
                  @click="emit('open-page', { pageId: selectedNode.id, sectionSlug: h.slug })"
                >
                  <Icon icon="tabler:hash" aria-hidden="true" />
                  <span class="kx-cut">{{ h.title }}</span>
                </button>
              </div>
            </div>

            <!-- Pages inside a selected Topic node -->
            <div v-if="selectedTopicPages.length" class="wkg-prev-group">
              <div class="wkg-prev-gh">Pages in topic ({{ selectedTopicPages.length }})</div>
              <div v-for="p in selectedTopicPages" :key="p.id" class="wkg-prev-rel-row">
                <button
                  type="button"
                  class="wkg-prev-rel"
                  @mouseenter="scheduleNodePrefetch(p.id)"
                  @click="emit('open-page', { pageId: p.id })"
                >
                  <span class="wkg-prev-rel-t kx-cut">{{ p.label }}</span>
                  <span v-if="p.description" class="wkg-prev-rel-s">{{ p.description }}</span>
                </button>
                <button
                  type="button"
                  class="wkg-prev-rel-go"
                  title="Focus page in graph"
                  aria-label="Focus page in graph"
                  @click="emit('select', p.id)"
                >
                  <Icon icon="tabler:focus-2" aria-hidden="true" />
                </button>
              </div>
            </div>

            <!-- Topic chips on a selected Page -->
            <div v-if="selectedNode.topics?.length" class="wkg-prev-group">
              <div class="wkg-prev-gh">Topics</div>
              <div class="wkg-prev-secs">
                <button
                  v-for="t in selectedNode.topics"
                  :key="t.id"
                  type="button"
                  class="wkr-topic-chip"
                  @click="nodeById.has(t.id) ? emit('select', t.id) : emit('open-topic', t.id)"
                >
                  <Icon icon="tabler:topology-star-3" aria-hidden="true" />
                  <span class="kx-cut">{{ t.label }}</span>
                </button>
              </div>
            </div>

            <div v-if="selectedIncoming.length" class="wkg-prev-group">
              <div class="wkg-prev-gh">Linked from ({{ selectedIncoming.length }})</div>
              <div v-for="e in selectedIncoming" :key="e.id" class="wkg-prev-rel-row">
                <button
                  type="button"
                  class="wkg-prev-rel"
                  @mouseenter="scheduleNodePrefetch(e.from_node_id)"
                  @click="emit('select', e.from_node_id)"
                >
                  <span class="wkg-prev-rel-t kx-cut">{{ e.from_label || nodeById.get(e.from_node_id)?.label || e.from_node_id.slice(0, 8) }}</span>
                  <span v-if="e.context_snippet" class="wkg-prev-rel-s">{{ e.context_snippet }}</span>
                </button>
                <button
                  v-if="nodeById.has(e.from_node_id)"
                  type="button"
                  class="wkg-prev-rel-go"
                  title="Open directly"
                  aria-label="Open directly"
                  @click="openEdgeTargetInEditor(e.from_node_id)"
                >
                  <Icon icon="tabler:arrow-up-right" aria-hidden="true" />
                </button>
              </div>
            </div>

            <div v-if="selectedOutgoing.length" class="wkg-prev-group">
              <div class="wkg-prev-gh">Links to ({{ selectedOutgoing.length }})</div>
              <div v-for="e in selectedOutgoing" :key="e.id" class="wkg-prev-rel-row">
                <button
                  type="button"
                  class="wkg-prev-rel"
                  @mouseenter="scheduleNodePrefetch(e.to_node_id)"
                  @click="emit('select', e.to_node_id)"
                >
                  <span class="wkg-prev-rel-t kx-cut">{{ e.to_label || nodeById.get(e.to_node_id)?.label || e.to_node_id.slice(0, 8) }}</span>
                  <span v-if="e.link_text" class="wkg-prev-rel-s">{{ e.link_text }}</span>
                </button>
                <button
                  v-if="nodeById.has(e.to_node_id)"
                  type="button"
                  class="wkg-prev-rel-go"
                  title="Open directly"
                  aria-label="Open directly"
                  @click="openEdgeTargetInEditor(e.to_node_id)"
                >
                  <Icon icon="tabler:arrow-up-right" aria-hidden="true" />
                </button>
              </div>
            </div>

            <p v-if="!selectedIncoming.length && !selectedOutgoing.length && !selectedHeadings.length && !selectedTopicPages.length" class="wkr-quiet">
              No direct links yet.
            </p>
          </div>
        </aside>
      </Transition>
    </div>
  </div>
</template>
