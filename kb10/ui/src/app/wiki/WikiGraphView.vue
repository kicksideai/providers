<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, nextTick, onUnmounted, ref, watch } from 'vue'
import { Icon } from '@iconify/vue'
import { ForceSim, type SimLink, type SimNode } from '../force'
import { type GraphConcept, type GraphEdge, truncate } from '../types'
import { IconButton, KbButton } from '../shared'

// Interactive Full Wiki Graph View:
//   - 3 visual layers: Topic clusters (--p-help-500 / --kx-tone-violet),
//     Wiki Page cards (--p-primary-color / --kx-surface-1), and
//     Linked Section pills (--p-success-500) connected by directed curved
//     section_link arrows!
//   - 100% platform theme inherited via --p-* / --kx-* tokens (zero hardcoded
//     brand/background/surface/text hexes).
//   - Filter pills (All / Pages / Sections / Topics / Orphans), Section links
//     toggle, live search, hover spotlighting, pan/zoom/drag, and a glass
//     slide-over preview card with 1-click "Jump to § Section" / "Open page".
const props = defineProps<{
  kbId: string
  concepts: GraphConcept[]
  edges: GraphEdge[]
  selectedId: string
  loading: boolean
}>()

const emit = defineEmits<{
  (e: 'select', id: string): void
  (e: 'open-page', payload: { pageId: string; sectionSlug?: string }): void
  (e: 'reload'): void
}>()

type GraphFilter = 'all' | 'pages' | 'sections' | 'topics' | 'orphans'

const filter = ref<GraphFilter>('all')
const showSectionLinks = ref(true)
const search = ref('')
const hoverId = ref<string | null>(null)
const containerRef = ref<HTMLDivElement | null>(null)
const svgRef = ref<SVGSVGElement | null>(null)

const tx = ref(0)
const ty = ref(0)
const scale = ref(1)
const ready = ref(false)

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

const selectedNode = computed(() => (props.selectedId ? nodeById.value.get(props.selectedId) || null : null))

const selectedIncoming = computed(() => {
  if (!selectedNode.value) return []
  const id = selectedNode.value.id
  return props.edges.filter((e) => e.to_node_id === id && e.edge_type !== 'has_section')
})

const selectedOutgoing = computed(() => {
  if (!selectedNode.value) return []
  const id = selectedNode.value.id
  return props.edges.filter((e) => e.from_node_id === id && e.edge_type !== 'has_section')
})

const focusSet = computed<Set<string> | null>(() => {
  const target = hoverId.value || props.selectedId
  if (!target || !visibleIds.value.has(target)) return null
  const s = new Set<string>([target])
  for (const l of rLinks.value) {
    if (l.from === target) s.add(l.to)
    if (l.to === target) s.add(l.from)
  }
  return s
})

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

function computeLayout() {
  const { w, h } = size()
  const cx = w / 2
  const cy = h / 2
  const nodes = graphNodes.value
  const seed = new Map<string, { x: number; y: number }>()

  const topics = nodes.filter((n) => kindOf(n) === 'topic')
  const pages = nodes.filter((n) => kindOf(n) === 'page')
  const sections = nodes.filter((n) => kindOf(n) === 'section')

  // Seed topics in an outer semantic ring, pages in a central constellation,
  // and linked sections tightly tethered around their parent page.
  topics.forEach((t, i) => {
    const a = -Math.PI / 2 + (i / Math.max(topics.length, 1)) * Math.PI * 2
    const r = Math.min(w, h) * 0.34
    seed.set(t.id, { x: cx + Math.cos(a) * r, y: cy + Math.sin(a) * r })
  })

  pages.forEach((p, i) => {
    const a = -Math.PI / 2 + (i / Math.max(pages.length, 1)) * Math.PI * 2 + 0.35
    const r = pages.length <= 1 ? 0 : Math.min(w, h) * (p.is_home ? 0.08 : 0.24)
    seed.set(p.id, { x: cx + Math.cos(a) * r, y: cy + Math.sin(a) * r })
  })

  const secPerPage = new Map<string, number>()
  sections.forEach((s) => {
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

  const sim = new ForceSim(simNodes, simLinks, w, h, -950)
  const ticks = nodes.length > 150 ? 90 : 140
  for (let i = 0; i < ticks; i++) sim.tick()
  sim.resolveOverlaps(70)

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
    .map((e) => {
      const s = positions.get(e.from_node_id)!
      const t = positions.get(e.to_node_id)!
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
    })
}

function fit() {
  if (!rNodes.value.length) return
  const { w, h } = size()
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
  scale.value = s
  const offsetX = props.selectedId && w > 760 ? -150 : 0
  const offsetY = props.selectedId && w <= 760 ? -130 : 0
  tx.value = (w - bw * s) / 2 + offsetX - minX * s
  ty.value = (h - bh * s) / 2 + offsetY - minY * s
}

function focusNode(id: string) {
  const p = positions.get(id)
  if (!p) return
  const { w, h } = size()
  const s = Math.max(scale.value, 1.05)
  scale.value = s
  const offsetX = props.selectedId && w > 760 ? -150 : 0
  const offsetY = props.selectedId && w <= 760 ? -130 : 0
  tx.value = w / 2 + offsetX - p.x * s
  ty.value = h / 2 + offsetY - p.y * s
}

function applyLayout(refit: boolean) {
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
    fit()
    requestAnimationFrame(() => fit())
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
  const first = !lastKey
  lastKey = key
  nextTick(() => applyLayout(first))
}

function zoomBy(factor: number) {
  const { w, h } = size()
  const next = Math.max(0.18, Math.min(4, scale.value * factor))
  tx.value = w / 2 - (w / 2 - tx.value) * (next / scale.value)
  ty.value = h / 2 - (h / 2 - ty.value) * (next / scale.value)
  scale.value = next
}

function onWheel(e: WheelEvent) {
  e.preventDefault()
  const rect = svgRef.value?.getBoundingClientRect()
  if (!rect) return
  const px = e.clientX - rect.left
  const py = e.clientY - rect.top
  const factor = e.deltaY < 0 ? 1.12 : 1 / 1.12
  const next = Math.max(0.18, Math.min(4, scale.value * factor))
  tx.value = px - (px - tx.value) * (next / scale.value)
  ty.value = py - (py - ty.value) * (next / scale.value)
  scale.value = next
}

// Pan & node drag
let panning = false
let panMoved = false
let panStart = { x: 0, y: 0, tx: 0, ty: 0 }
let dragId: string | null = null
let dragMoved = false
let dragStart = { x: 0, y: 0 }

function onBgDown(e: MouseEvent) {
  if (e.button !== 0) return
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
}
function onPanUp() {
  if (panning && !panMoved) emit('select', '')
  panning = false
  window.removeEventListener('mousemove', onPanMove)
  window.removeEventListener('mouseup', onPanUp)
}

function onNodeDown(e: MouseEvent, id: string) {
  if (e.button !== 0) return
  e.stopPropagation()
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
  if (Number.isFinite(x) && Number.isFinite(y)) {
    positions.set(dragId, { x, y })
    paint()
  }
}
function onNodeUp() {
  const id = dragId
  const dragged = dragMoved
  dragId = null
  window.removeEventListener('mousemove', onNodeMove)
  window.removeEventListener('mouseup', onNodeUp)
  if (!dragged && id) emit('select', props.selectedId === id ? '' : id)
}

function openSelectedInEditor() {
  const n = selectedNode.value
  if (!n) return
  if (kindOf(n) === 'section' && n.page_id) {
    emit('open-page', { pageId: n.page_id, sectionSlug: n.section_slug })
  } else if (kindOf(n) === 'page') {
    emit('open-page', { pageId: n.id })
  }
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

watch(() => [props.concepts, props.edges] as const, () => syncData(), { immediate: true })
watch([filter, showSectionLinks, search], () => { if (lastKey) paint() })
watch(() => props.selectedId, (id) => { if (id && positions.has(id)) focusNode(id) })

watch(containerRef, (el) => {
  if (el && !resizeObserver) {
    resizeObserver = new ResizeObserver(() => {
      if (resizeTimer) clearTimeout(resizeTimer)
      resizeTimer = setTimeout(() => { if (lastKey) fit() }, 120)
    })
    resizeObserver.observe(el)
  }
})

onUnmounted(() => {
  resizeObserver?.disconnect()
  if (resizeTimer) clearTimeout(resizeTimer)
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

        <g :transform="`translate(${tx},${ty}) scale(${scale})`" :style="{ opacity: ready ? 1 : 0, transition: 'opacity .25s ease' }">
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
              :class="[`kind-${n.kind}`, { dim: isDimmed(n.id), sel: n.id === selectedId, hov: n.id === hoverId }]"
              @mousedown="onNodeDown($event, n.id)"
              @mouseenter="hoverId = n.id"
              @mouseleave="hoverId = null"
              @dblclick.stop="n.kind === 'section' && n.node.page_id ? emit('open-page', { pageId: n.node.page_id, sectionSlug: n.node.section_slug }) : (n.kind === 'page' ? emit('open-page', { pageId: n.id }) : undefined)"
            >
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
      <div class="wkg-zoom">
        <button type="button" class="gx-ctrl" title="Zoom in" aria-label="Zoom in" @click="zoomBy(1.25)">
          <Icon icon="tabler:plus" aria-hidden="true" />
        </button>
        <span class="gx-ctrl-read">{{ Math.round(scale * 100) }}%</span>
        <button type="button" class="gx-ctrl" title="Zoom out" aria-label="Zoom out" @click="zoomBy(0.8)">
          <Icon icon="tabler:minus" aria-hidden="true" />
        </button>
        <button type="button" class="gx-ctrl fit" title="Fit graph" aria-label="Fit graph" @click="fit()">
          <Icon icon="tabler:focus-centered" aria-hidden="true" />
        </button>
      </div>

      <!-- Glass slide-over preview card -->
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
            <button type="button" class="gx-ins-x" aria-label="Close preview" @click="emit('select', '')">
              <Icon icon="tabler:x" aria-hidden="true" />
            </button>
          </div>

          <h3 class="wkg-prev-title">{{ selectedNode.label }}</h3>
          <p v-if="kindOf(selectedNode) === 'section' && selectedNode.page_title" class="wkg-prev-sub">
            Section inside <b>{{ selectedNode.page_title }}</b>
          </p>
          <p v-else-if="selectedNode.description" class="wkg-prev-desc">{{ selectedNode.description }}</p>

          <div v-if="kindOf(selectedNode) !== 'topic'" class="wkg-prev-cta">
            <KbButton
              variant="primary"
              :icon="kindOf(selectedNode) === 'section' ? 'tabler:arrow-right' : 'tabler:pencil'"
              @click="openSelectedInEditor"
            >
              {{ kindOf(selectedNode) === 'section' ? 'Jump to § Section' : 'Open page' }}
            </KbButton>
          </div>

          <div class="wkg-prev-scroll">
            <div v-if="selectedIncoming.length" class="wkg-prev-group">
              <div class="wkg-prev-gh">Linked from ({{ selectedIncoming.length }})</div>
              <button
                v-for="e in selectedIncoming"
                :key="e.id"
                type="button"
                class="wkg-prev-rel"
                @click="emit('select', e.from_node_id)"
              >
                <span class="wkg-prev-rel-t kx-cut">{{ e.from_label || e.from_node_id.slice(0, 8) }}</span>
                <span v-if="e.context_snippet" class="wkg-prev-rel-s">{{ e.context_snippet }}</span>
              </button>
            </div>

            <div v-if="selectedOutgoing.length" class="wkg-prev-group">
              <div class="wkg-prev-gh">Links to ({{ selectedOutgoing.length }})</div>
              <button
                v-for="e in selectedOutgoing"
                :key="e.id"
                type="button"
                class="wkg-prev-rel"
                @click="emit('select', e.to_node_id)"
              >
                <span class="wkg-prev-rel-t kx-cut">{{ e.to_label || e.to_node_id.slice(0, 8) }}</span>
                <span v-if="e.link_text" class="wkg-prev-rel-s">{{ e.link_text }}</span>
              </button>
            </div>

            <p v-if="!selectedIncoming.length && !selectedOutgoing.length" class="wkr-quiet">
              No direct links yet.
            </p>
          </div>
        </aside>
      </Transition>
    </div>
  </div>
</template>
