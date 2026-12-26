<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, defineAsyncComponent, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { Icon } from '@iconify/vue'
import { api, host } from '@wippy-fe/proxy'
import {
  type BrowseNode,
  type GraphConcept,
  type GraphEdge,
  type SearchHit,
  type WikiHeading,
  type WikiPageNode,
  type WikiTopSection,
  type WikiTopicRef,
  type WikiTreeResponse,
  contentDeletePayload,
  nodeLabel,
} from './types'
import { KbShell, RailHeader, IconButton, KbConfirm, KbDrawer, KbSearch } from './shared'
import AddPanel from './AddPanel.vue'
import EmptyState from './EmptyState.vue'
import NodeMenu, { type KbMenuItem } from './NodeMenu.vue'
import WikiPageTree from './wiki/WikiPageTree.vue'
import WikiHomeView from './wiki/WikiHomeView.vue'
import WikiRightRail from './wiki/WikiRightRail.vue'
import WikiQuickSearch from './wiki/WikiQuickSearch.vue'
import { invalidateDocument, prefetchConnections, prefetchDocument } from './wiki/wikiCache'
import { useRailResizer } from './useRailResizer'
import { useKbAccess } from './useKbAccess'

const TiptapDocWorkspace = defineAsyncComponent(() => import('./editor/TiptapDocWorkspace.vue'))

// Page-first Wiki workspace:
//   - Left rail: nested Page hierarchy (drag-reparent, + subpage) + collapsible Topics
//   - Center: editable Wiki Home OR full-surface Tiptap 3.35 collaborative editor with [[Page#Section]] links
//   - Right rail: On this page (TOC) + Local Graph mini-map + Linked from / Links to + Topics
//   - Cmd+K Quick Search + Upload + 390px mobile drawers
const props = withDefaults(defineProps<{
  kbId: string
  concepts: GraphConcept[]
  edges: GraphEdge[]
  wikiTree?: WikiTreeResponse | null
  selectedId: string
  targetSection?: string
  activeTopicId?: string
  openedFromGraph?: boolean
  active?: boolean
  kbDeleted?: boolean
  connectionsNonce?: number
  loading: boolean
}>(), {
  wikiTree: null,
  targetSection: '',
  activeTopicId: '',
  openedFromGraph: false,
  active: true,
  kbDeleted: false,
  connectionsNonce: 0,
})

const emit = defineEmits<{
  (e: 'select', id: string): void
  (e: 'update:activeTopicId', topicId: string): void
  (e: 'open-graph', focusNodeId?: string): void
  (e: 'changed'): void
  (e: 'reload'): void
}>()

const { navWidth, railRef, navDragging, onStart } = useRailResizer()
const { canWrite } = useKbAccess(() => props.kbId)

// Build unified pages/topics/topSections from /wiki/tree when available, or
// project seamlessly from /graph concepts + edges for legacy callers/tests.
const rootConcept = computed(() => props.concepts.find((c) => c.is_root) || null)

const pages = computed<WikiPageNode[]>(() => {
  if (props.wikiTree && Array.isArray(props.wikiTree.pages)) return props.wikiTree.pages
  const topicLabels = new Map<string, string>()
  for (const c of props.concepts) {
    if (c.node_type !== 'document' && c.node_type !== 'section' && !c.is_root) {
      topicLabels.set(c.id, c.label || c.id.slice(0, 8))
    }
  }
  const topicsForDoc = new Map<string, WikiTopicRef[]>()
  for (const e of props.edges) {
    if (e.edge_type === 'categorized_as' && topicLabels.has(e.to_node_id)) {
      const list = topicsForDoc.get(e.from_node_id) || []
      list.push({ id: e.to_node_id, label: topicLabels.get(e.to_node_id)! })
      topicsForDoc.set(e.from_node_id, list)
    }
  }
  return props.concepts
    .filter((c) => c.node_type === 'document')
    .map((c, idx) => ({
      id: c.id,
      title: c.label || 'Untitled page',
      parent_page_id: c.parent_page_id || null,
      position: idx,
      icon: '',
      is_home: !!c.is_home,
      pinned: !!c.pinned,
      excerpt: c.description || '',
      headings: c.headings || [],
      topics: c.topics || topicsForDoc.get(c.id) || [],
      incoming_links: c.incoming_links || 0,
      outgoing_links: c.outgoing_links || 0,
      metadata: { title: c.label || 'Untitled page' },
    }))
})

const topics = computed<WikiTopicRef[]>(() => {
  if (props.wikiTree && Array.isArray(props.wikiTree.topics)) return props.wikiTree.topics
  return props.concepts
    .filter((c) => c.node_type !== 'document' && c.node_type !== 'section' && !c.is_root)
    .map((c) => ({
      id: c.id,
      label: c.label || c.id.slice(0, 8),
      description: c.description || '',
      count: c.document_count || 0,
    }))
})

const topSections = computed<WikiTopSection[]>(() => props.wikiTree?.top_sections || [])
const totalLinks = computed(() => props.wikiTree?.total_links || 0)
const homePage = computed<WikiPageNode | null>(() => props.wikiTree?.home || pages.value.find((p) => p.is_home) || null)
const wikiTitle = computed(() => rootConcept.value?.label || 'Wiki')
const wikiDescription = computed(() => props.wikiTree?.description || rootConcept.value?.description || '')

const pageById = computed(() => {
  const m = new Map<string, WikiPageNode>()
  for (const p of pages.value) m.set(p.id, p)
  return m
})

// Local transient created page so clicking "+ New page" opens Tiptap immediately before refresh completes.
const createdPage = ref<BrowseNode | null>(null)
const creatingPage = ref(false)
const localTopicId = ref(props.activeTopicId || '')
const activeSectionSlug = ref(props.targetSection || '')
const searchOpen = ref(false)
const quickSearchOpen = ref(false)
const mobileNavOpen = ref(false)
const mobileOutlineOpen = ref(false)
const sheet = ref<'' | 'add'>('')
const localConnectionsNonce = ref(0)

const editorRef = ref<any>(null)
const liveHeadings = ref<WikiHeading[]>([])
const activeHeading = ref('')

watch(() => props.activeTopicId, (tid) => {
  if (tid !== undefined && tid !== localTopicId.value) localTopicId.value = tid
})
function setActiveTopic(tid: string) {
  localTopicId.value = tid
  emit('update:activeTopicId', tid)
}

const conceptIdSet = computed(() => new Set(props.concepts.map((c) => c.id)))
const currentGraphFocusId = computed(() => {
  const pid = editorNode.value?.id
  if (!pid) return localTopicId.value || ''
  const secSlug = activeHeading.value || activeSectionSlug.value
  if (secSlug) {
    const secId = `sec:${pid}#${secSlug}`
    if (conceptIdSet.value.has(secId)) return secId
  }
  return pid
})

function onPrefetchPage(pageId: string) {
  if (!props.kbId || !pageId || pageId === editorNode.value?.id) return
  prefetchDocument(props.kbId, pageId)
  prefetchConnections(props.kbId, pageId)
}

watch(() => props.targetSection, (s) => {
  if (s) activeSectionSlug.value = s
})

// Determine whether we're viewing a concrete page or Wiki Home.
const activePage = computed<WikiPageNode | null>(() => {
  if (props.selectedId && pageById.value.has(props.selectedId)) {
    return pageById.value.get(props.selectedId) || null
  }
  return null
})

const editorNode = computed<BrowseNode | null>(() => {
  if (createdPage.value) return createdPage.value
  const p = activePage.value
  if (!p) return null
  return {
    id: p.id,
    node_type: 'document',
    content_type: p.content_type || 'text/markdown',
    metadata: p.metadata || { title: p.title },
    external_id: p.external_id,
    external_source: p.external_source,
    created_at: p.created_at,
    updated_at: p.updated_at,
  }
})

const homeActive = computed(() => !editorNode.value)

const pageBreadcrumbs = computed<{ id: string; title: string }[]>(() => {
  const p = activePage.value
  if (!p) return []
  const out: { id: string; title: string }[] = []
  let cur: string | null | undefined = p.parent_page_id
  const guard = new Set<string>([p.id])
  while (cur && !guard.has(cur)) {
    guard.add(cur)
    const parent = pageById.value.get(cur)
    if (!parent) break
    out.unshift({ id: parent.id, title: parent.title })
    cur = parent.parent_page_id
  }
  return out
})

const effectiveHeadings = computed<WikiHeading[]>(() => {
  if (liveHeadings.value.length) return liveHeadings.value
  return activePage.value?.headings || []
})

watch(() => editorNode.value?.id, () => {
  liveHeadings.value = []
  activeHeading.value = ''
})

// ── Page CRUD, Subpages, and Drag-and-Drop Reparenting ────────────────────────
async function createPage(parentPageId?: string) {
  if (!props.kbId || !canWrite.value || creatingPage.value) return
  creatingPage.value = true
  searchOpen.value = false
  mobileNavOpen.value = false
  try {
    const title = parentPageId ? 'Untitled subpage' : 'Untitled page'
    const { data } = await api.post(`/api/v1/kb10/${encodeURIComponent(props.kbId)}/documents`, {
      title,
      content: `# ${title}\n\n`,
      parent_page_id: parentPageId || undefined,
      concept_id: localTopicId.value || undefined,
    })
    if (data?.success && data.document) {
      createdPage.value = {
        id: data.document.id,
        node_type: 'document',
        content_type: data.document.content_type || 'text/markdown',
        content: data.document.content || '',
        metadata: data.document.metadata || { title: data.document.title || title },
        external_id: data.document.external_id,
      }
      activeSectionSlug.value = ''
      emit('select', data.document.id)
      emit('changed')
    }
  } catch (e: any) {
    try { host?.toast?.(e?.response?.data?.error || e?.message || 'Could not create page') } catch { /* ignore */ }
  } finally {
    creatingPage.value = false
  }
}

async function updatePageMeta(pageId: string, patch: Record<string, any>) {
  if (!props.kbId || !canWrite.value) return
  try {
    const { data } = await api.patch(
      `/api/v1/kb10/${encodeURIComponent(props.kbId)}/wiki/pages/${encodeURIComponent(pageId)}`,
      patch,
    )
    if (data?.success) emit('changed')
  } catch (e: any) {
    try { host?.toast?.(e?.response?.data?.error || e?.message || 'Could not update page') } catch { /* ignore */ }
  }
}

async function onReparent(payload: { pageId: string; parentPageId: string | null }) {
  await updatePageMeta(payload.pageId, { parent_page_id: payload.parentPageId ?? '' })
}

// ── Navigation helpers ────────────────────────────────────────────────────────
function goHome() {
  createdPage.value = null
  setActiveTopic('')
  activeSectionSlug.value = ''
  searchOpen.value = false
  mobileNavOpen.value = false
  emit('select', '')
}

function handleDocumentBack() {
  if (props.openedFromGraph) {
    emit('open-graph', currentGraphFocusId.value)
    return
  }
  goHome()
}

function openPage(payload: { pageId: string; sectionSlug?: string }) {
  createdPage.value = null
  setActiveTopic('')
  searchOpen.value = false
  mobileNavOpen.value = false
  mobileOutlineOpen.value = false
  const samePage = payload.pageId === editorNode.value?.id
  activeSectionSlug.value = payload.sectionSlug || ''
  if (samePage && payload.sectionSlug) {
    editorRef.value?.scrollToHeading?.(payload.sectionSlug)
  } else {
    emit('select', payload.pageId)
  }
}

function selectTopic(topicId: string) {
  createdPage.value = null
  setActiveTopic(localTopicId.value === topicId ? '' : topicId)
  searchOpen.value = false
  mobileNavOpen.value = false
  emit('select', '')
}

function onWikiUpdated() {
  if (props.kbId && editorNode.value?.id) invalidateDocument(props.kbId, editorNode.value.id)
  localConnectionsNonce.value++
  emit('changed')
}

function openSearchHit(hit: SearchHit) {
  const id = pageById.value.has(hit.id)
    ? hit.id
    : (hit.parent_id && pageById.value.has(hit.parent_id) ? hit.parent_id : '')
  if (id) openPage({ pageId: id })
  searchOpen.value = false
}

// ── Page context menu ─────────────────────────────────────────────────────────
const menu = ref<{ open: boolean; x: number; y: number; page: WikiPageNode | null }>({
  open: false, x: 0, y: 0, page: null,
})
const menuItems = computed<KbMenuItem[]>(() => {
  const p = menu.value.page
  if (!p) return []
  const items: KbMenuItem[] = [
    { id: 'open', label: 'Open page', icon: 'tabler:arrow-right' },
    { id: 'graph', label: 'Show in Graph', icon: 'tabler:topology-star-3' },
  ]
  if (canWrite.value) {
    items.push(
      { id: 'sep1', divider: true },
      { id: 'subpage', label: 'Add subpage', icon: 'tabler:file-plus' },
      { id: 'pin', label: p.pinned ? 'Unpin from Home' : 'Pin to Home', icon: 'tabler:pin' },
      { id: 'home', label: p.is_home ? 'Unset Wiki Home' : 'Set as Wiki Home', icon: 'tabler:home' },
    )
    if (p.parent_page_id) {
      items.push({ id: 'root', label: 'Move to top level', icon: 'tabler:arrow-up-left' })
    }
    items.push(
      { id: 'sep2', divider: true },
      { id: 'delete', label: 'Delete page', icon: 'tabler:trash', danger: true },
    )
  }
  return items
})

function onPageContext(payload: { page: WikiPageNode; x: number; y: number }) {
  menu.value = { open: true, x: payload.x, y: payload.y, page: payload.page }
}

async function onMenuPick(id: string) {
  const p = menu.value.page
  if (!p) return
  if (id === 'open') { openPage({ pageId: p.id }); return }
  if (id === 'graph') { emit('open-graph', p.id); return }
  if (id === 'subpage') { await createPage(p.id); return }
  if (id === 'pin') { await updatePageMeta(p.id, { pinned: !p.pinned }); return }
  if (id === 'home') { await updatePageMeta(p.id, { is_home: !p.is_home }); return }
  if (id === 'root') { await updatePageMeta(p.id, { parent_page_id: '' }); return }
  if (id === 'delete') {
    deleteTarget.value = { id: p.id, metadata: p.metadata || { title: p.title }, external_id: p.external_id }
  }
}

// ── Page deletion ─────────────────────────────────────────────────────────────
const deleteTarget = ref<BrowseNode | null>(null)
const deleteBusy = ref(false)
async function confirmDeletePage() {
  const n = deleteTarget.value
  if (!n || !props.kbId || deleteBusy.value) return
  deleteBusy.value = true
  try {
    await api.delete(`/api/v1/knowledge/${encodeURIComponent(props.kbId)}/content`, {
      data: contentDeletePayload(n),
    })
    invalidateDocument(props.kbId, n.id)
    if (createdPage.value?.id === n.id) createdPage.value = null
    if (props.selectedId === n.id) emit('select', '')
    deleteTarget.value = null
    emit('changed')
  } catch (e: any) {
    try { host?.toast?.(e?.response?.data?.error || e?.message || 'Could not delete page') } catch { /* ignore */ }
  } finally {
    deleteBusy.value = false
  }
}

// ── Cmd+K global shortcut ─────────────────────────────────────────────────────
function onGlobalKeyDown(e: KeyboardEvent) {
  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
    e.preventDefault()
    quickSearchOpen.value = !quickSearchOpen.value
  }
}
onMounted(() => window.addEventListener('keydown', onGlobalKeyDown))
onBeforeUnmount(() => window.removeEventListener('keydown', onGlobalKeyDown))

watch(() => props.selectedId, (id) => {
  if (createdPage.value && id !== createdPage.value.id) createdPage.value = null
})

function onAdded(closePanel: boolean) {
  if (closePanel) sheet.value = ''
  emit('changed')
}
</script>

<template>
  <div
    ref="railRef"
    class="wk"
    :class="{ 'wk-dragging': navDragging }"
    :style="{ '--kx-rail-width': navWidth + 'px' }"
  >
    <KbShell v-if="pages.length || topics.length || createdPage || concepts.length">
      <template #rail>
        <RailHeader title="Wiki">
          <template #actions>
            <IconButton
              icon="tabler:search"
              label="Quick search (Cmd+K)"
              size="sm"
              :active="quickSearchOpen || searchOpen"
              @click="quickSearchOpen = true"
            />
            <IconButton
              icon="tabler:refresh"
              label="Refresh"
              size="sm"
              :disabled="loading"
              :spin="loading"
              @click="emit('reload')"
            />
            <IconButton
              v-if="canWrite"
              icon="tabler:plus"
              label="New page"
              size="sm"
              :disabled="creatingPage"
              @click="createPage()"
            />
          </template>
        </RailHeader>

        <WikiPageTree
          :pages="pages"
          :topics="topics"
          :selected-page-id="editorNode?.id || ''"
          :active-topic-id="localTopicId"
          :home-active="homeActive"
          :can-write="canWrite"
          @select-home="goHome"
          @select-page="(id) => openPage({ pageId: id })"
          @select-topic="selectTopic"
          @create-subpage="(pid) => createPage(pid)"
          @reparent="onReparent"
          @context="onPageContext"
          @prefetch-page="onPrefetchPage"
        />

        <div
          class="wn-resizer"
          role="separator"
          aria-orientation="vertical"
          aria-label="Resize navigation"
          @pointerdown="onStart"
        ><span class="wn-resizer-grip" /></div>
      </template>

      <!-- Full semantic / Ask AI search panel -->
      <div v-if="searchOpen" class="kx-main-scroll">
        <KbSearch
          :kb-id="kbId"
          layout="panel"
          ask
          placeholder="Search or ask this wiki…"
          @open="openSearchHit"
          @close="searchOpen = false"
        />
      </div>

      <!-- Page Editor + Contextual Right Rail (TOC + Local Graph + Backlinks + Topics) -->
      <TiptapDocWorkspace
        v-else-if="editorNode"
        ref="editorRef"
        :key="editorNode.id"
        :kb-id="kbId"
        :node="editorNode"
        :can-write="canWrite"
        :active="active"
        :kb-deleted="kbDeleted"
        :library-org="false"
        :wiki-mode="true"
        :wiki-pages="pages"
        :scroll-to-section="activeSectionSlug"
        :breadcrumbs="pageBreadcrumbs"
        :has-right-rail="true"
        :show-mobile-nav="true"
        :show-back="true"
        :back-label="openedFromGraph ? 'Back to Graph' : 'Back to Home'"
        :topics="activePage?.topics || []"
        @back="handleDocumentBack"
        @open-crumb="(pid) => openPage({ pageId: pid })"
        @open-mobile-nav="mobileNavOpen = true"
        @open-wiki-link="(p) => openPage({ pageId: p.nodeId, sectionSlug: p.sectionSlug })"
        @headings-change="liveHeadings = $event"
        @active-heading="activeHeading = $event"
        @create-subpage="createPage(editorNode.id)"
        @select-topic="selectTopic"
        @updated="onWikiUpdated"
        @delete-permanent="deleteTarget = $event"
      >
        <template #bar-extra>
          <button
            type="button"
            class="wk-graph-jump"
            :class="{ 'is-return': openedFromGraph }"
            data-testid="doc-show-in-graph"
            :title="openedFromGraph ? 'Return to this node in Graph (Alt+G)' : 'Show this page in Graph (Alt+G)'"
            @click="emit('open-graph', currentGraphFocusId)"
          >
            <Icon :icon="openedFromGraph ? 'tabler:arrow-back-up' : 'tabler:topology-star-3'" aria-hidden="true" />
            <span class="doc-wide">{{ openedFromGraph ? 'Back to Graph' : 'Show in Graph' }}</span>
          </button>
          <slot name="view-switch" />
          <IconButton
            class="wk-outline-btn"
            icon="tabler:list-details"
            label="Outline & connections"
            @click="mobileOutlineOpen = true"
          />
        </template>

        <template #right-rail>
          <WikiRightRail
            :kb-id="kbId"
            :page-id="editorNode.id"
            :page-title="activePage?.title || nodeLabel(editorNode)"
            :headings="effectiveHeadings"
            :active-heading="activeHeading"
            :fallback-topics="activePage?.topics || []"
            :refresh-nonce="connectionsNonce + localConnectionsNonce"
            @scroll-heading="(slug) => editorRef?.scrollToHeading?.(slug)"
            @open-page="openPage"
            @open-graph="(fid) => emit('open-graph', fid)"
            @select-topic="selectTopic"
          />
        </template>
      </TiptapDocWorkspace>

      <!-- Editable Wiki Home landing page -->
      <WikiHomeView
        v-else
        :title="wikiTitle"
        :description="wikiDescription"
        :home-page="homePage"
        :pages="pages"
        :topics="topics"
        :top-sections="topSections"
        :total-links="totalLinks"
        :active-topic-id="localTopicId"
        :can-write="canWrite"
        :creating-page="creatingPage"
        @open-page="openPage"
        @create-page="createPage()"
        @upload="sheet = 'add'"
        @open-graph="(fid) => emit('open-graph', fid)"
        @clear-topic="setActiveTopic('')"
        @open-quick-search="quickSearchOpen = true"
        @open-mobile-nav="mobileNavOpen = true"
        @delete-page="(p) => (deleteTarget = { id: p.id, metadata: p.metadata || { title: p.title }, external_id: p.external_id })"
      >
        <template #view-switch>
          <slot name="view-switch" />
        </template>
      </WikiHomeView>
    </KbShell>

    <EmptyState
      v-else
      icon="tabler:book-2"
      title="This wiki is empty"
      hint="Create your first page or upload documents to start building a connected team handbook."
      :cta="canWrite ? 'New page' : undefined"
      cta-icon="tabler:plus"
      @cta="createPage()"
    />

    <WikiQuickSearch
      :kb-id="kbId"
      :open="quickSearchOpen"
      :pages="pages"
      :topics="topics"
      @close="quickSearchOpen = false"
      @open-page="openPage"
      @select-topic="selectTopic"
      @open-semantic-search="searchOpen = true"
    />

    <KbDrawer :open="sheet === 'add'" title="Upload to wiki" icon="tabler:upload" @close="sheet = ''">
      <AddPanel :kb-id="kbId" noun="page" @changed="onAdded" />
    </KbDrawer>

    <KbDrawer :open="mobileNavOpen" title="Pages & Topics" icon="tabler:book-2" @close="mobileNavOpen = false">
      <WikiPageTree
        :pages="pages"
        :topics="topics"
        :selected-page-id="editorNode?.id || ''"
        :active-topic-id="localTopicId"
        :home-active="homeActive"
        :can-write="canWrite"
        @select-home="goHome"
        @select-page="(id) => openPage({ pageId: id })"
        @select-topic="selectTopic"
        @create-subpage="(pid) => createPage(pid)"
        @reparent="onReparent"
        @context="onPageContext"
        @prefetch-page="onPrefetchPage"
      />
    </KbDrawer>

    <KbDrawer
      v-if="editorNode"
      :open="mobileOutlineOpen"
      title="Outline & Connections"
      icon="tabler:list-details"
      @close="mobileOutlineOpen = false"
    >
      <WikiRightRail
        :kb-id="kbId"
        :page-id="editorNode.id"
        :page-title="activePage?.title || nodeLabel(editorNode)"
        :headings="effectiveHeadings"
        :active-heading="activeHeading"
        :fallback-topics="activePage?.topics || []"
        :refresh-nonce="connectionsNonce + localConnectionsNonce"
        @scroll-heading="(slug) => { mobileOutlineOpen = false; editorRef?.scrollToHeading?.(slug) }"
        @open-page="openPage"
        @open-graph="(fid) => { mobileOutlineOpen = false; emit('open-graph', fid) }"
        @select-topic="(tid) => { mobileOutlineOpen = false; selectTopic(tid) }"
      />
    </KbDrawer>

    <NodeMenu
      :open="menu.open"
      :x="menu.x"
      :y="menu.y"
      :items="menuItems"
      @pick="onMenuPick"
      @close="menu.open = false"
    />

    <KbConfirm
      v-if="canWrite"
      :open="!!deleteTarget"
      danger
      icon="tabler:trash"
      title="Delete page"
      :subtitle="deleteTarget ? nodeLabel(deleteTarget) : ''"
      confirm-label="Delete"
      :busy="deleteBusy"
      @cancel="deleteTarget = null"
      @confirm="confirmDeletePage"
    >
      Remove <strong>{{ deleteTarget ? nodeLabel(deleteTarget) : '' }}</strong> permanently from this wiki? It and its indexed chunks are deleted; the change applies once indexing catches up.
    </KbConfirm>
  </div>
</template>
