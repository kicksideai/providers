<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, ref, watch, onBeforeUnmount, onMounted } from 'vue'
import { Icon } from '@iconify/vue'
import { api, host } from '@wippy-fe/proxy'
import {
  type GraphConcept,
  type GraphEdge,
  type WikiTreeResponse,
  isEngineMissing,
  ENGINE_NOTICE,
} from './types'
import { KbNotice, KbLoading } from './shared'
import WikiView from './WikiView.vue'
import WikiGraphView from './wiki/WikiGraphView.vue'
import { invalidateKbCache } from './wiki/wikiCache'
import { subscribeComponentMeta } from './componentMeta'
import { formatIndexingNotice } from './indexingNotice'
import { useProps, useEvents } from '@wippy-fe/webcomponent-vue'

// kx-kb-wiki — unified Page-First Wiki + Interactive Section-Link Graph detail.
// Owns single-roundtrip /graph?include_indexing=true&include_sections=true&include_tree=true
// loading, realtime refresh, deep-link route, and kept-alive Pages <-> Graph
// transitions so camera, layout, filters, and live editor state stay seamless.
interface P { config?: { kb_id?: string; route?: string; view?: 'wiki' | 'graph' } | null }
interface E {
  'kb-changed': { kb_id: string }
  navigate: string
}
const props = useProps<P>()
const emit = useEvents<E>()
const kbId = computed(() => props.value.config?.kb_id || '')
const routeParam = computed(() => props.value.config?.route || '')
let applyingRoute = false

const VIEW_KEY = 'kb10:wiki:view'
function readView(): 'wiki' | 'graph' {
  const v = props.value.config?.view
  if (v === 'graph' || v === 'wiki') return v
  return localStorage.getItem(VIEW_KEY) === 'graph' ? 'graph' : 'wiki'
}
const view = ref<'wiki' | 'graph'>(readView())
// Lazy-mount WikiGraphView on first Graph visit, then keep it warm via v-show
// so ForceSim positions, camera pan/zoom, filters, and search survive round-trips.
const graphMounted = ref(view.value === 'graph')
const graphFocusNonce = ref(0)
const openedFromGraph = ref(false)
const lastGraphNodeId = ref('')
const activeTopicId = ref('')

function setView(next: 'wiki' | 'graph', opts?: { focusGraph?: boolean; fromGraph?: boolean }) {
  if (next === 'graph') {
    graphMounted.value = true
    openedFromGraph.value = false
    if (opts?.focusGraph) graphFocusNonce.value++
  } else if (opts?.fromGraph !== undefined) {
    openedFromGraph.value = opts.fromGraph
  }
  view.value = next
  try { localStorage.setItem(VIEW_KEY, next) } catch { /* ignore storage quota */ }
}

watch(() => props.value.config?.view, (v) => {
  if (v === 'graph' && view.value !== 'graph') {
    onOpenGraph()
  } else if (v === 'wiki' && view.value !== 'wiki') {
    setView('wiki', { fromGraph: false })
  }
})

const loading = ref(false)
const notice = ref('')
const indexingNotice = ref('')
const concepts = ref<GraphConcept[]>([])
const edges = ref<GraphEdge[]>([])
const wikiTree = ref<WikiTreeResponse | null>(null)
const selectedId = ref('')
const targetSection = ref('')
const connectionsNonce = ref(0)

interface EnrichmentState { error?: string; agent_missing?: boolean; agent_error?: string }
const enrichment = ref<EnrichmentState | null>(null)
const retrying = ref(false)
const attention = computed(() => {
  const e = enrichment.value
  if (!e) return ''
  if (e.error) return `Graph enrichment failed: ${e.error}`
  if (e.agent_missing) return e.agent_error || 'The configured enrichment agent is unavailable; documents fall back to default placement.'
  return ''
})
const canRetry = computed(() => !!enrichment.value?.error)
async function retryEnrichment() {
  if (!kbId.value || retrying.value) return
  retrying.value = true
  try {
    await api.post(`/api/v1/kb10/${encodeURIComponent(kbId.value)}/enrichment`)
    enrichment.value = null
  } catch (e: any) {
    host.handleError(e?.response?.status === 401 ? 'auth-expired' : 'other', e)
  } finally {
    retrying.value = false
  }
}

const conceptsById = computed(() => {
  const m = new Map<string, GraphConcept>()
  for (const c of concepts.value) m.set(c.id, c)
  return m
})

const pageIds = computed(() => new Set((wikiTree.value?.pages || []).map((p) => p.id)))

function normalizeWikiTree(raw: any): WikiTreeResponse {
  return {
    home: raw.home || null,
    description: raw.description || '',
    pages: Array.isArray(raw.pages) ? raw.pages : [],
    topics: Array.isArray(raw.topics) ? raw.topics : [],
    top_sections: Array.isArray(raw.top_sections) ? raw.top_sections : [],
    total_links: Number(raw.total_links) || 0,
  }
}

let loadRunId = 0
const kbDeleted = ref(false)
async function load(quiet = false) {
  const id = kbId.value
  if (!id || kbDeleted.value) return
  const run = ++loadRunId
  if (!quiet) loading.value = true
  notice.value = ''
  try {
    // Single roundtrip: /graph with include_tree=true returns nodes, edges,
    // section nodes, indexing status, and full wiki_tree in one DB pass.
    const graphRes = await api.get(
      `/api/v1/kb10/${encodeURIComponent(id)}/graph?include_indexing=true&include_sections=true&include_tree=true`,
    )
    if (run !== loadRunId || kbId.value !== id) return

    const data = graphRes?.data
    if (data?.success) {
      concepts.value = (data.nodes || []) as GraphConcept[]
      edges.value = (data.edges || []) as GraphEdge[]
      indexingNotice.value = formatIndexingNotice(data.pending_source)
      const enr = (data.enrichment || {}) as EnrichmentState
      enrichment.value = enr.error || enr.agent_missing ? enr : null
      if (data.wiki_tree && typeof data.wiki_tree === 'object') {
        wikiTree.value = normalizeWikiTree(data.wiki_tree)
      } else {
        // Fallback for older servers or unit-test mocks without inline wiki_tree.
        const treeRes = await api.get(`/api/v1/kb10/${encodeURIComponent(id)}/wiki/tree`).catch(() => null)
        if (run !== loadRunId || kbId.value !== id) return
        if (treeRes?.data?.success) {
          wikiTree.value = normalizeWikiTree(treeRes.data)
        }
      }
    } else {
      notice.value = data?.error && isEngineMissing(data.error) ? ENGINE_NOTICE : data?.error || ''
    }

    if (selectedId.value && !conceptsById.value.has(selectedId.value) && !pageIds.value.has(selectedId.value)) {
      selectedId.value = ''
    }
    if (!selectedId.value && routeParam.value) {
      if (conceptsById.value.has(routeParam.value) || pageIds.value.has(routeParam.value)) {
        applyRoute(routeParam.value)
      }
    }
    connectionsNonce.value++
  } catch (e: any) {
    if (run !== loadRunId) return
    const msg = e?.response?.data?.error || e?.message || 'could not load the knowledge base'
    notice.value = isEngineMissing(msg) ? ENGINE_NOTICE : msg
    host.handleError(e?.response?.status === 401 ? 'auth-expired' : 'other', e)
  } finally {
    if (run === loadRunId && !quiet) loading.value = false
  }
}

function applyRoute(r: string) {
  if ((r || '') === (selectedId.value || '')) return
  if (!r) { selectedId.value = ''; return }
  if (!conceptsById.value.has(r) && !pageIds.value.has(r)) return
  applyingRoute = true
  selectedId.value = r
  applyingRoute = false
}
watch(selectedId, (id) => { if (!applyingRoute) emit('navigate', id || '') })
watch(routeParam, (r) => applyRoute(r))

// Realtime component-meta refresh
let refreshTimer: ReturnType<typeof setTimeout> | null = null
function cancelRefresh() {
  if (refreshTimer) { clearTimeout(refreshTimer); refreshTimer = null }
}
function scheduleRefresh() {
  if (kbDeleted.value || !kbId.value) return
  cancelRefresh()
  refreshTimer = setTimeout(() => {
    refreshTimer = null
    invalidateKbCache(kbId.value)
    void load(true)
  }, 400)
}
function stopForDeletion() {
  kbDeleted.value = true
  loadRunId++
  cancelRefresh()
  loading.value = false
}
let unbindRealtime: (() => void) | null = null
let realtimeRun = 0
function syncRealtime(id: string) {
  const run = ++realtimeRun
  kbDeleted.value = false
  if (unbindRealtime) { unbindRealtime(); unbindRealtime = null }
  if (!id) return
  const off = subscribeComponentMeta(
    id,
    () => { if (run === realtimeRun) scheduleRefresh() },
    () => { if (run === realtimeRun) stopForDeletion() },
  )
  if (run !== realtimeRun) {
    if (off) off()
    return
  }
  unbindRealtime = off
}

function onGlobalShortcut(e: KeyboardEvent) {
  if (e.altKey && !e.metaKey && !e.ctrlKey && e.key.toLowerCase() === 'g') {
    const tag = (e.target as HTMLElement | null)?.tagName
    if (tag === 'INPUT' || tag === 'TEXTAREA') return
    e.preventDefault()
    if (view.value === 'graph') {
      setView('wiki', { fromGraph: false })
    } else {
      onOpenGraph()
    }
  }
}
onMounted(() => window.addEventListener('keydown', onGlobalShortcut))

onBeforeUnmount(() => {
  realtimeRun++
  cancelRefresh()
  window.removeEventListener('keydown', onGlobalShortcut)
  if (unbindRealtime) unbindRealtime()
})

watch(kbId, (id, prevId) => {
  if (prevId && prevId !== id) invalidateKbCache(prevId)
  cancelRefresh()
  selectedId.value = ''
  targetSection.value = ''
  activeTopicId.value = ''
  openedFromGraph.value = false
  lastGraphNodeId.value = ''
  indexingNotice.value = ''
  wikiTree.value = null
  syncRealtime(id)
  void load()
}, { immediate: true })

function onSelect(id: string) {
  if (id !== selectedId.value) selectedId.value = id
  if (view.value === 'wiki' && id !== lastGraphNodeId.value) {
    openedFromGraph.value = false
  }
}

function onOpenPageFromGraph(payload: { pageId: string; sectionSlug?: string }) {
  activeTopicId.value = ''
  selectedId.value = payload.pageId
  targetSection.value = payload.sectionSlug || ''
  const secId = payload.sectionSlug ? `sec:${payload.pageId}#${payload.sectionSlug}` : ''
  lastGraphNodeId.value = secId && conceptsById.value.has(secId) ? secId : payload.pageId
  setView('wiki', { fromGraph: true })
}

function onOpenTopicFromGraph(topicId: string) {
  activeTopicId.value = topicId
  selectedId.value = ''
  targetSection.value = ''
  lastGraphNodeId.value = topicId
  setView('wiki', { fromGraph: true })
}

function resolveGraphFocusTarget(explicitId?: string): string {
  if (explicitId && conceptsById.value.has(explicitId)) return explicitId
  if (selectedId.value && targetSection.value) {
    const secId = `sec:${selectedId.value}#${targetSection.value}`
    if (conceptsById.value.has(secId)) return secId
  }
  if (selectedId.value && conceptsById.value.has(selectedId.value)) return selectedId.value
  if (activeTopicId.value && conceptsById.value.has(activeTopicId.value)) return activeTopicId.value
  if (lastGraphNodeId.value && conceptsById.value.has(lastGraphNodeId.value)) return lastGraphNodeId.value
  return ''
}

function onOpenGraph(focusNodeId?: string) {
  const target = resolveGraphFocusTarget(focusNodeId)
  if (target) selectedId.value = target
  setView('graph', { focusGraph: !!target })
}

function onGraphBackToPages() {
  setView('wiki', { fromGraph: false })
}

function onChanged() {
  if (kbId.value) {
    invalidateKbCache(kbId.value)
    emit('kb-changed', { kb_id: kbId.value })
  }
  void load(true)
}
function onReload() {
  if (kbId.value) invalidateKbCache(kbId.value)
  void load()
}
</script>

<template>
  <div class="kb-page">
    <KbNotice v-if="notice" tone="info">{{ notice }}</KbNotice>
    <KbNotice v-if="indexingNotice" role="status">{{ indexingNotice }}</KbNotice>

    <KbNotice v-if="attention" tone="warn">
      {{ attention }}
      <button
        v-if="canRetry"
        type="button"
        class="kx-notice-action"
        :disabled="retrying"
        @click="retryEnrichment"
      >{{ retrying ? 'Retrying…' : 'Retry' }}</button>
    </KbNotice>

    <KbLoading
      v-if="loading && !concepts.length && !(wikiTree?.pages?.length)"
      :icon="view === 'graph' ? 'tabler:topology-star-3' : undefined"
      :label="view === 'graph' ? 'Building the wiki graph…' : undefined"
    />

    <div v-else class="kb-surface-host">
      <WikiView
        v-show="view === 'wiki'"
        class="kb-view"
        :kb-id="kbId"
        :concepts="concepts"
        :edges="edges"
        :wiki-tree="wikiTree"
        :selected-id="selectedId"
        :target-section="targetSection"
        :active-topic-id="activeTopicId"
        :opened-from-graph="openedFromGraph"
        :active="view === 'wiki'"
        :kb-deleted="kbDeleted"
        :connections-nonce="connectionsNonce"
        :loading="loading"
        @select="onSelect"
        @update:active-topic-id="activeTopicId = $event"
        @open-graph="onOpenGraph"
        @changed="onChanged"
        @reload="onReload"
      >
        <template #view-switch>
          <div class="wk-view-seg" role="tablist" aria-label="Wiki mode">
            <button type="button" role="tab" class="wk-seg-btn on" aria-selected="true" @click="setView('wiki', { fromGraph: false })">
              <Icon icon="tabler:book-2" aria-hidden="true" />
              <span>Pages</span>
            </button>
            <button type="button" role="tab" class="wk-seg-btn" aria-selected="false" @click="onOpenGraph()">
              <Icon icon="tabler:topology-star-3" aria-hidden="true" />
              <span>Graph</span>
            </button>
          </div>
        </template>
      </WikiView>

      <WikiGraphView
        v-if="graphMounted"
        v-show="view === 'graph'"
        class="kb-view"
        :kb-id="kbId"
        :concepts="concepts"
        :edges="edges"
        :selected-id="selectedId"
        :active="view === 'graph'"
        :focus-nonce="graphFocusNonce"
        :loading="loading"
        @select="onSelect"
        @open-page="onOpenPageFromGraph"
        @open-topic="onOpenTopicFromGraph"
        @back-to-pages="onGraphBackToPages"
        @reload="onReload"
      >
        <template #view-switch>
          <div class="wk-view-seg" role="tablist" aria-label="Wiki mode">
            <button type="button" role="tab" class="wk-seg-btn" aria-selected="false" @click="setView('wiki', { fromGraph: false })">
              <Icon icon="tabler:book-2" aria-hidden="true" />
              <span>Pages</span>
            </button>
            <button type="button" role="tab" class="wk-seg-btn on" aria-selected="true" @click="setView('graph')">
              <Icon icon="tabler:topology-star-3" aria-hidden="true" />
              <span>Graph</span>
            </button>
          </div>
        </template>
      </WikiGraphView>
    </div>
  </div>
</template>
