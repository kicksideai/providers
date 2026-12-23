<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, ref, watch, onBeforeUnmount } from 'vue'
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
import { subscribeComponentMeta } from './componentMeta'
import { formatIndexingNotice } from './indexingNotice'
import { useProps, useEvents } from '@wippy-fe/webcomponent-vue'

// kx-kb-wiki — unified Page-First Wiki + Interactive Section-Link Graph detail.
// Owns /graph?include_sections=true + /wiki/tree data loading, realtime refresh,
// deep-link route, and seamless Pages <-> Graph switching (staying in sync with
// host config.view when provided).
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
watch(() => props.value.config?.view, (v) => {
  if ((v === 'graph' || v === 'wiki') && v !== view.value) view.value = v
})
function setView(next: 'wiki' | 'graph') {
  view.value = next
  try { localStorage.setItem(VIEW_KEY, next) } catch { /* ignore storage quota */ }
}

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
    await api.post(`/api/v1/kb10/${kbId.value}/enrichment`)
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

let loadRunId = 0
let kbDeleted = false
async function load(quiet = false) {
  const id = kbId.value
  if (!id || kbDeleted) return
  const run = ++loadRunId
  if (!quiet) loading.value = true
  notice.value = ''
  try {
    const [graphRes, treeRes] = await Promise.all([
      api.get(`/api/v1/kb10/${id}/graph?include_indexing=true&include_sections=true`),
      api.get(`/api/v1/kb10/${id}/wiki/tree`).catch(() => null),
    ])
    if (run !== loadRunId || kbId.value !== id) return

    const data = graphRes?.data
    if (data?.success) {
      concepts.value = (data.nodes || []) as GraphConcept[]
      edges.value = (data.edges || []) as GraphEdge[]
      indexingNotice.value = formatIndexingNotice(data.pending_source)
      const enr = (data.enrichment || {}) as EnrichmentState
      enrichment.value = enr.error || enr.agent_missing ? enr : null
    } else {
      notice.value = data?.error && isEngineMissing(data.error) ? ENGINE_NOTICE : data?.error || ''
    }

    if (treeRes?.data?.success) {
      wikiTree.value = {
        home: treeRes.data.home || null,
        description: treeRes.data.description || '',
        pages: Array.isArray(treeRes.data.pages) ? treeRes.data.pages : [],
        topics: Array.isArray(treeRes.data.topics) ? treeRes.data.topics : [],
        top_sections: Array.isArray(treeRes.data.top_sections) ? treeRes.data.top_sections : [],
        total_links: Number(treeRes.data.total_links) || 0,
      }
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
  if (kbDeleted || !kbId.value) return
  cancelRefresh()
  refreshTimer = setTimeout(() => { refreshTimer = null; void load(true) }, 400)
}
function stopForDeletion() {
  kbDeleted = true
  loadRunId++
  cancelRefresh()
  loading.value = false
}
let unbindRealtime: (() => void) | null = null
let realtimeRun = 0
function syncRealtime(id: string) {
  const run = ++realtimeRun
  kbDeleted = false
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
onBeforeUnmount(() => {
  realtimeRun++
  cancelRefresh()
  if (unbindRealtime) unbindRealtime()
})

watch(kbId, (id) => {
  cancelRefresh()
  selectedId.value = ''
  targetSection.value = ''
  indexingNotice.value = ''
  wikiTree.value = null
  syncRealtime(id)
  void load()
}, { immediate: true })

function onSelect(id: string) {
  if (id !== selectedId.value) selectedId.value = id
}
function onOpenPage(payload: { pageId: string; sectionSlug?: string }) {
  selectedId.value = payload.pageId
  targetSection.value = payload.sectionSlug || ''
  setView('wiki')
}
function onOpenGraph(focusNodeId?: string) {
  if (focusNodeId) selectedId.value = focusNodeId
  setView('graph')
}
function onChanged() {
  if (kbId.value) emit('kb-changed', { kb_id: kbId.value })
  void load(true)
}
function onReload() { void load() }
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

    <Transition v-else name="kb-fade" mode="out-in">
      <WikiView
        v-if="view === 'wiki'"
        key="wiki"
        class="kb-view"
        :kb-id="kbId"
        :concepts="concepts"
        :edges="edges"
        :wiki-tree="wikiTree"
        :selected-id="selectedId"
        :target-section="targetSection"
        :connections-nonce="connectionsNonce"
        :loading="loading"
        @select="onSelect"
        @open-graph="onOpenGraph"
        @changed="onChanged"
        @reload="onReload"
      >
        <template #view-switch>
          <div class="wk-view-seg" role="tablist" aria-label="Wiki mode">
            <button type="button" role="tab" class="wk-seg-btn on" aria-selected="true" @click="setView('wiki')">
              <Icon icon="tabler:book-2" aria-hidden="true" />
              <span>Pages</span>
            </button>
            <button type="button" role="tab" class="wk-seg-btn" aria-selected="false" @click="setView('graph')">
              <Icon icon="tabler:topology-star-3" aria-hidden="true" />
              <span>Graph</span>
            </button>
          </div>
        </template>
      </WikiView>

      <WikiGraphView
        v-else
        key="graph"
        class="kb-view"
        :kb-id="kbId"
        :concepts="concepts"
        :edges="edges"
        :selected-id="selectedId"
        :loading="loading"
        @select="onSelect"
        @open-page="onOpenPage"
        @reload="onReload"
      >
        <template #view-switch>
          <div class="wk-view-seg" role="tablist" aria-label="Wiki mode">
            <button type="button" role="tab" class="wk-seg-btn" aria-selected="false" @click="setView('wiki')">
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
    </Transition>
  </div>
</template>
