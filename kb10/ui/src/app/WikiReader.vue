<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { ref, computed, watch, onMounted, defineAsyncComponent } from 'vue'
import { Icon } from '@iconify/vue'
import { api, loadByTagName } from '@wippy-fe/proxy'
import {
  type BrowseNode,
  type GraphConcept,
  type GraphEdge,
  conceptColor,
  conceptIcon,
  attachedDocIdsOf,
  subPagesOf,
  relatedOf,
  childCountOf,
} from './types'
import { docIcon, relativeTime } from './docMeta'
import { IconButton, KbButton, SearchField, StatusPill } from './shared'
import EmptyState from './EmptyState.vue'
import NodeMenu, { type KbMenuItem } from './NodeMenu.vue'

const TiptapDocWorkspace = defineAsyncComponent(() => import('./editor/TiptapDocWorkspace.vue'))

const props = withDefaults(defineProps<{
  kbId: string
  concept: GraphConcept | null
  edges: GraphEdge[]
  conceptsById: Map<string, GraphConcept>
  canWrite?: boolean
  crumbs?: GraphConcept[]
  editable?: boolean
  creatingPage?: boolean
}>(), {
  canWrite: false,
  crumbs: () => [],
  editable: false,
  creatingPage: false,
})

const emit = defineEmits<{
  (e: 'navigate', concept: GraphConcept): void
  (e: 'updated'): void
  (e: 'new-page'): void
  (e: 'upload'): void
  (e: 'open-search'): void
  (e: 'open-topics'): void
  (e: 'open-structure', pos: { x: number; y: number }): void
  (e: 'delete-page', node: BrowseNode): void
}>()

interface DocPage {
  id: string
  title: string
  content: string
  contentType: string
  metadata: Record<string, any>
  externalId?: string
  externalSource?: string
  createdAt?: string
  updatedAt?: string
  lastEditorName?: string | null
  lastEditorKind?: string | null
  pendingSuggestions?: number
  activeEditors?: number
}

const loading = ref(false)
const error = ref('')
const pages = ref<DocPage[]>([])
const activePageId = ref('')
const listQuery = ref('')
const overviewQuery = ref('')

const attachedDocIds = computed(() => attachedDocIdsOf(props.concept, props.edges))
const subPages = computed(() => subPagesOf(props.concept, props.edges, props.conceptsById))
const related = computed(() => relatedOf(props.concept, props.edges, props.conceptsById))
const parentConcept = computed<GraphConcept | null>(() =>
  props.crumbs.length ? props.crumbs[props.crumbs.length - 1] : null)
const rootConcept = computed<GraphConcept | null>(() => {
  for (const c of props.conceptsById.values()) {
    if (c.is_root) return c
  }
  return null
})

// Single-doc topics & directly selected documents open straight into Tiptap.
// Multi-doc topics show a Library-style table; clicking any row opens it full-surface.
const activePage = computed<DocPage | null>(() => {
  if (pages.value.length === 1) return pages.value[0]
  if (activePageId.value) return pages.value.find((p) => p.id === activePageId.value) || null
  return null
})
const showingMultiDocTable = computed(() => pages.value.length > 1 && !activePage.value)

const topicTitle = computed(() => {
  if (!props.concept) return 'Wiki'
  if (props.concept.is_root) return 'Overview'
  return props.concept.label || props.concept.id
})

const filteredPages = computed(() => {
  const q = listQuery.value.trim().toLowerCase()
  if (!q) return pages.value
  return pages.value.filter((p) => {
    const path = relativePathOf(p).toLowerCase()
    return p.title.toLowerCase().includes(q) || path.includes(q)
  })
})

const filteredSubPages = computed(() => {
  const q = (showingMultiDocTable.value ? listQuery.value : overviewQuery.value).trim().toLowerCase()
  if (!q) return subPages.value
  return subPages.value.filter((s) =>
    (s.label || s.id).toLowerCase().includes(q)
    || (s.description || '').toLowerCase().includes(q))
})

function relativePathOf(p: DocPage): string {
  const raw = p.metadata?.relative_path
  return typeof raw === 'string' && raw.trim() ? raw.trim() : ''
}

function asBrowseNode(p: DocPage): BrowseNode {
  return {
    id: p.id,
    node_type: 'document',
    content: p.content,
    content_type: p.contentType,
    metadata: p.metadata,
    external_id: p.externalId,
    external_source: p.externalSource,
    created_at: p.createdAt,
    updated_at: p.updatedAt,
    last_editor_name: p.lastEditorName,
    last_editor_kind: p.lastEditorKind,
    pending_suggestions: p.pendingSuggestions,
    active_editors: p.activeEditors,
  }
}

function editorDisplay(p: DocPage): { name: string; isAgent: boolean } {
  if (p.lastEditorKind === 'agent') {
    return { name: p.lastEditorName || 'Agent', isAgent: true }
  }
  if (p.lastEditorName) return { name: p.lastEditorName, isAgent: false }
  if (p.metadata?.source === 'editor') return { name: 'Edited', isAgent: false }
  return { name: 'Imported', isAgent: false }
}

// Bottom "Topics" pills shown inside TiptapDocWorkspace (matching wiki-1440-{light,dark}.png)
const wikiTopicPills = computed(() => {
  const pills: { id: string; label: string }[] = []
  const seen = new Set<string>()
  const pushConcept = (c: GraphConcept | null | undefined) => {
    if (!c || c.is_root || c.node_type === 'document' || seen.has(c.id)) return
    seen.add(c.id)
    pills.push({ id: c.id, label: c.label || c.id })
  }
  // If viewing a topic's page, include the topic itself, parent, subtopics, and related topics
  if (props.concept && props.concept.node_type !== 'document') {
    pushConcept(props.concept)
  } else if (parentConcept.value) {
    pushConcept(parentConcept.value)
  }
  for (const s of subPages.value) pushConcept(s)
  for (const r of related.value) pushConcept(r.concept)
  return pills
})

const showEditorBack = computed(() => {
  if (pages.value.length > 1 && activePage.value) return true
  if (parentConcept.value) return true
  if (rootConcept.value && props.concept && rootConcept.value.id !== props.concept.id) return true
  return false
})

const editorBackLabel = computed(() => {
  if (pages.value.length > 1 && activePage.value) return `Back to ${topicTitle.value}`
  if (parentConcept.value) return `Back to ${parentConcept.value.label || parentConcept.value.id}`
  return 'Back to Overview'
})

function onEditorBack() {
  if (pages.value.length > 1 && activePage.value) {
    activePageId.value = ''
    return
  }
  if (parentConcept.value) {
    emit('navigate', parentConcept.value)
    return
  }
  if (rootConcept.value && props.concept && rootConcept.value.id !== props.concept.id) {
    emit('navigate', rootConcept.value)
    return
  }
  emit('open-topics')
}

function onTopicPillClick(topicId: string) {
  if (props.concept?.id === topicId && pages.value.length > 1 && activePage.value) {
    activePageId.value = ''
    return
  }
  const c = props.conceptsById.get(topicId)
  if (c) emit('navigate', c)
}

// Row overflow menu for multi-doc table
const rowMenu = ref<{ open: boolean; x: number; y: number; page: DocPage | null }>({
  open: false, x: 0, y: 0, page: null,
})
const rowMenuItems = computed<KbMenuItem[]>(() => {
  const p = rowMenu.value.page
  if (!p) return []
  const items: KbMenuItem[] = [{ id: 'open', label: 'Open page', icon: 'tabler:arrow-right' }]
  if (props.canWrite) {
    items.push({ id: 'sep', divider: true })
    items.push({ id: 'delete', label: 'Delete page', icon: 'tabler:trash', danger: true })
  }
  return items
})
function openRowMenu(e: MouseEvent | undefined, page: DocPage) {
  const el = e?.currentTarget as HTMLElement | null | undefined
  const r = el?.getBoundingClientRect()
  rowMenu.value = { open: true, x: r ? r.right : (e?.clientX ?? 240), y: r ? r.bottom + 4 : (e?.clientY ?? 140), page }
}
function onRowMenuPick(actionId: string) {
  const p = rowMenu.value.page
  if (!p) return
  if (actionId === 'open') activePageId.value = p.id
  else if (actionId === 'delete') emit('delete-page', asBrowseNode(p))
}

const structBtnRef = ref<any>(null)
function onStructClick() {
  const el = structBtnRef.value?.$el as HTMLElement | undefined
  const r = el?.getBoundingClientRect()
  emit('open-structure', { x: r ? r.right : 240, y: r ? r.bottom + 4 : 64 })
}

async function fetchDoc(id: string): Promise<DocPage | null> {
  const { data } = await api.get(`/api/v1/kb10/${props.kbId}/browse?node_id=${encodeURIComponent(id)}`)
  if (!data?.success || !data.node) return null
  const node = data.node
  const content = typeof node.content === 'string' ? node.content : ''
  const metadata = node.metadata || {}
  if (!content.trim() && metadata.status !== 'failed') return null
  const title = metadata.title || metadata.filename || metadata.original_filename || metadata.source_url || props.conceptsById.get(id)?.label || 'Untitled page'
  return {
    id,
    title,
    content,
    contentType: node.content_type || 'text/markdown',
    metadata,
    externalId: node.external_id,
    externalSource: node.external_source,
    createdAt: node.created_at,
    updatedAt: node.updated_at,
    lastEditorName: node.last_editor_name,
    lastEditorKind: node.last_editor_kind,
    pendingSuggestions: Number(node.pending_suggestions) || 0,
    activeEditors: Number(node.active_editors) || 0,
  }
}

onMounted(() => { loadByTagName('wc-resource-view', { timeoutMs: 10000 }).catch(() => {}) })

let loadRunId = 0
async function load() {
  const c = props.concept
  const run = ++loadRunId
  pages.value = []
  activePageId.value = ''
  listQuery.value = ''
  overviewQuery.value = ''
  error.value = ''
  if (!c || !props.kbId) return
  const ids = attachedDocIds.value
  if (!ids.length) return
  loading.value = true
  try {
    const results = await Promise.all(ids.map((id) => fetchDoc(id).catch(() => null)))
    if (run !== loadRunId) return
    pages.value = results.filter((p): p is DocPage => p != null)
    if (!pages.value.length && ids.length) error.value = 'The source for this page could not be loaded.'
  } catch (e: any) {
    if (run !== loadRunId) return
    error.value = e?.response?.data?.error || e?.message || 'Could not load this page'
  } finally {
    if (run === loadRunId) loading.value = false
  }
}

watch([() => props.concept?.id, () => props.kbId], ([nextId, nextKb], [prevId, prevKb]) => {
  if (prevId !== undefined && nextId === prevId && nextKb === prevKb) return
  load()
}, { immediate: true })
</script>

<template>
  <div v-if="concept" class="doc-shell wr-shell">
    <!-- Loading state -->
    <template v-if="loading">
      <div class="doc-bar">
        <button type="button" class="doc-phone-folder" @click="emit('open-topics')">
          <Icon icon="tabler:topology-star-3" aria-hidden="true" />
          <span class="kx-cut">{{ topicTitle }}</span>
          <span class="doc-tools-caret" aria-hidden="true" />
        </button>
        <h2 class="doc-bar-title doc-wide kx-cut">{{ topicTitle }}</h2>
      </div>
      <div class="doc-prose">
        <div class="doc-skel">
          <div v-for="i in 6" :key="i" class="doc-skel-line" />
        </div>
      </div>
    </template>

    <!-- Error state -->
    <template v-else-if="error">
      <div class="doc-bar">
        <button type="button" class="doc-phone-folder" @click="emit('open-topics')">
          <Icon icon="tabler:topology-star-3" aria-hidden="true" />
          <span class="kx-cut">{{ topicTitle }}</span>
          <span class="doc-tools-caret" aria-hidden="true" />
        </button>
        <h2 class="doc-bar-title doc-wide kx-cut">{{ topicTitle }}</h2>
      </div>
      <div class="wr-state err">
        <Icon icon="tabler:alert-circle" aria-hidden="true" />
        <span>{{ error }}</span>
      </div>
    </template>

    <!-- Full-surface Tiptap 3.35 visual editor (single-doc topic, direct doc node,
         or a page opened from a multi-doc topic table). Zero legacy wrapper chrome! -->
    <TiptapDocWorkspace
      v-else-if="activePage"
      :key="activePage.id"
      :kb-id="kbId"
      :node="asBrowseNode(activePage)"
      :can-write="canWrite"
      :library-org="false"
      :show-back="showEditorBack"
      :back-label="editorBackLabel"
      :topics="wikiTopicPills"
      :relative-path="relativePathOf(activePage)"
      @back="onEditorBack"
      @select-topic="onTopicPillClick"
      @updated="emit('updated')"
      @delete-permanent="emit('delete-page', $event)"
    />

    <!-- Multi-doc topic: Library-style table -> click any page to open full-surface Tiptap -->
    <template v-else-if="showingMultiDocTable">
      <div class="doc-bar">
        <button type="button" class="doc-phone-folder" @click="emit('open-topics')">
          <Icon icon="tabler:topology-star-3" aria-hidden="true" />
          <span class="kx-cut">{{ topicTitle }}</span>
          <span class="doc-tools-caret" aria-hidden="true" />
        </button>
        <div class="wk-bar-heading doc-wide">
          <nav v-if="crumbs.length" class="wk-crumbs-inline" aria-label="Topic path">
            <template v-for="c in crumbs" :key="c.id">
              <button type="button" class="wk-crumb" @click="emit('navigate', c)">{{ c.label || c.id }}</button>
              <Icon class="wk-crumb-sep" icon="tabler:chevron-right" aria-hidden="true" />
            </template>
          </nav>
          <h2 class="doc-bar-title kx-cut">{{ topicTitle }}</h2>
        </div>
        <span class="doc-grow" />
        <div class="doc-wide doc-bar-search">
          <SearchField
            v-model="listQuery"
            placeholder="Search in this topic"
            @enter="listQuery.trim() ? emit('open-search') : undefined"
          />
        </div>
        <span class="doc-phone">
          <IconButton icon="tabler:search" label="Search wiki" @click="emit('open-search')" />
        </span>
        <span v-if="canWrite" class="doc-wide">
          <KbButton variant="ghost" icon="tabler:upload" small @click="emit('upload')">Upload</KbButton>
        </span>
        <KbButton
          v-if="canWrite"
          icon="tabler:plus"
          small
          :loading="creatingPage"
          :disabled="creatingPage"
          @click="emit('new-page')"
        >New page</KbButton>
        <IconButton
          v-if="editable"
          ref="structBtnRef"
          icon="tabler:dots"
          label="Topic options"
          size="sm"
          @click="onStructClick"
        />
      </div>

      <p v-if="concept.description" class="wk-topic-desc">{{ concept.description }}</p>

      <div class="doc-list" role="table" :aria-label="`Pages in ${topicTitle}`">
        <div class="doc-row doc-row-head" role="row">
          <span />
          <span>Name</span>
          <span class="doc-wide">Last change by</span>
          <span class="doc-right">Changed</span>
          <span />
        </div>

        <!-- Subtopics in this topic -->
        <div
          v-for="s in filteredSubPages"
          :key="'topic-' + s.id"
          class="doc-row doc-row-clickable"
          role="row"
          @click="emit('navigate', s)"
        >
          <Icon icon="tabler:topology-star-3" class="doc-row-icon folder" aria-hidden="true" />
          <span class="doc-row-name"><span class="kx-cut">{{ s.label || s.id }}</span></span>
          <span class="doc-wide doc-quiet kx-cut">{{ s.document_count || 0 }} {{ (s.document_count || 0) === 1 ? 'page' : 'pages' }}</span>
          <span class="doc-right doc-quiet" />
          <span class="doc-row-acts">
            <Icon class="wk-row-go" icon="tabler:chevron-right" aria-hidden="true" />
          </span>
        </div>

        <!-- Document pages in this topic -->
        <div
          v-for="p in filteredPages"
          :key="p.id"
          class="doc-row doc-row-clickable"
          role="row"
          data-testid="wiki-page-row"
          @click="activePageId = p.id"
        >
          <Icon :icon="docIcon(asBrowseNode(p))" class="doc-row-icon" aria-hidden="true" />
          <span class="doc-row-name">
            <span class="kx-cut">{{ p.title }}</span>
            <span
              v-if="relativePathOf(p)"
              class="doc-row-path kx-cut"
              :title="relativePathOf(p)"
            >{{ relativePathOf(p) }}</span>
            <StatusPill v-if="(p.activeEditors || 0) > 0" severity="success">{{ p.activeEditors }} editing</StatusPill>
            <StatusPill v-if="(p.pendingSuggestions || 0) > 0" severity="info">{{ p.pendingSuggestions }} new</StatusPill>
            <StatusPill v-if="p.metadata?.status === 'failed'" severity="danger">Not readable</StatusPill>
          </span>
          <span class="doc-wide doc-quiet kx-cut doc-row-by">
            <Icon v-if="editorDisplay(p).isAgent" icon="tabler:robot" aria-hidden="true" />{{ editorDisplay(p).name }}
          </span>
          <span class="doc-right doc-quiet">{{ relativeTime(p.updatedAt || p.createdAt) }}</span>
          <span class="doc-row-acts" @click.stop>
            <span @click.stop="openRowMenu($event, p)">
              <IconButton
                icon="tabler:dots"
                :label="`More for ${p.title}`"
                size="sm"
              />
            </span>
          </span>
        </div>

        <EmptyState
          v-if="!filteredPages.length && !filteredSubPages.length"
          icon="tabler:search-off"
          title="No matching pages"
          hint="Try a different filter or search the entire wiki."
          tone="muted"
        />

        <!-- Related cross-links at bottom of multi-doc list -->
        <footer v-if="related.length" class="wr-foot">
          <div class="wr-foot-group">
            <span class="wr-foot-h">Related topics</span>
            <div class="wr-foot-links">
              <button v-for="r in related" :key="r.concept.id" type="button" class="doc-topic-btn" @click="emit('navigate', r.concept)">
                <StatusPill icon="tabler:topology-star-3">{{ r.concept.label || r.concept.id }}</StatusPill>
              </button>
            </div>
          </div>
        </footer>
      </div>
    </template>

    <!-- Pure category / Overview: polished Topic Overview card grid -->
    <template v-else-if="subPages.length">
      <div class="doc-bar">
        <button type="button" class="doc-phone-folder" @click="emit('open-topics')">
          <Icon :icon="concept.is_root ? 'tabler:home' : 'tabler:topology-star-3'" aria-hidden="true" />
          <span class="kx-cut">{{ topicTitle }}</span>
          <span class="doc-tools-caret" aria-hidden="true" />
        </button>
        <div class="wk-bar-heading doc-wide">
          <nav v-if="crumbs.length" class="wk-crumbs-inline" aria-label="Topic path">
            <template v-for="c in crumbs" :key="c.id">
              <button type="button" class="wk-crumb" @click="emit('navigate', c)">{{ c.label || c.id }}</button>
              <Icon class="wk-crumb-sep" icon="tabler:chevron-right" aria-hidden="true" />
            </template>
          </nav>
          <h2 class="doc-bar-title kx-cut">{{ topicTitle }}</h2>
        </div>
        <span class="doc-grow" />
        <div class="doc-wide doc-bar-search">
          <SearchField
            v-model="overviewQuery"
            placeholder="Filter topics…"
            @enter="overviewQuery.trim() ? emit('open-search') : undefined"
          />
        </div>
        <span class="doc-phone">
          <IconButton icon="tabler:search" label="Search wiki" @click="emit('open-search')" />
        </span>
        <span v-if="canWrite" class="doc-wide">
          <KbButton variant="ghost" icon="tabler:upload" small @click="emit('upload')">Upload</KbButton>
        </span>
        <KbButton
          v-if="canWrite"
          icon="tabler:plus"
          small
          :loading="creatingPage"
          :disabled="creatingPage"
          @click="emit('new-page')"
        >New page</KbButton>
        <IconButton
          v-if="editable"
          ref="structBtnRef"
          icon="tabler:dots"
          label="Topic options"
          size="sm"
          @click="onStructClick"
        />
      </div>

      <div class="wk-overview-scroll">
        <p v-if="concept.description" class="wr-lede">{{ concept.description }}</p>

        <div v-if="filteredSubPages.length" class="wr-grid">
          <button
            v-for="s in filteredSubPages"
            :key="s.id"
            type="button"
            class="wr-card"
            :style="{ '--c': conceptColor(s).fill }"
            @click="emit('navigate', s)"
          >
            <span class="wr-card-top">
              <span class="wr-card-ic"><Icon :icon="conceptIcon(s)" aria-hidden="true" /></span>
              <Icon class="wr-card-go" icon="tabler:arrow-up-right" aria-hidden="true" />
            </span>
            <span class="wr-card-name">{{ s.label || s.id }}</span>
            <span v-if="s.description" class="wr-card-desc">{{ s.description }}</span>
            <span class="wr-card-meta">
              <span v-if="s.document_count" class="wr-card-stat">
                <Icon icon="tabler:file-text" aria-hidden="true" />
                {{ s.document_count }} {{ s.document_count === 1 ? 'page' : 'pages' }}
              </span>
              <span v-if="childCountOf(s.id, edges)" class="wr-card-stat">
                <Icon icon="tabler:topology-star-3" aria-hidden="true" />
                {{ childCountOf(s.id, edges) }} {{ childCountOf(s.id, edges) === 1 ? 'subtopic' : 'subtopics' }}
              </span>
              <span v-if="!s.document_count && !childCountOf(s.id, edges)" class="wr-card-stat">No pages yet</span>
            </span>
          </button>
        </div>

        <EmptyState
          v-else
          icon="tabler:search-off"
          title="No matching topics"
          hint="Try a different filter or search across the full wiki."
          tone="muted"
        />

        <footer v-if="related.length" class="wr-foot">
          <div class="wr-foot-group">
            <span class="wr-foot-h">Related topics</span>
            <div class="wr-foot-links">
              <button v-for="r in related" :key="r.concept.id" type="button" class="doc-topic-btn" @click="emit('navigate', r.concept)">
                <StatusPill icon="tabler:topology-star-3">{{ r.concept.label || r.concept.id }}</StatusPill>
              </button>
            </div>
          </div>
        </footer>
      </div>
    </template>

    <!-- Empty topic state -->
    <template v-else>
      <div class="doc-bar">
        <button type="button" class="doc-phone-folder" @click="emit('open-topics')">
          <Icon :icon="concept.is_root ? 'tabler:home' : 'tabler:topology-star-3'" aria-hidden="true" />
          <span class="kx-cut">{{ topicTitle }}</span>
          <span class="doc-tools-caret" aria-hidden="true" />
        </button>
        <h2 class="doc-bar-title doc-wide kx-cut">{{ topicTitle }}</h2>
        <span class="doc-grow" />
        <span v-if="canWrite" class="doc-wide">
          <KbButton variant="ghost" icon="tabler:upload" small @click="emit('upload')">Upload</KbButton>
        </span>
        <KbButton
          v-if="canWrite"
          icon="tabler:plus"
          small
          :loading="creatingPage"
          :disabled="creatingPage"
          @click="emit('new-page')"
        >New page</KbButton>
        <IconButton
          v-if="editable"
          ref="structBtnRef"
          icon="tabler:dots"
          label="Topic options"
          size="sm"
          @click="onStructClick"
        />
      </div>

      <div class="wk-overview-scroll">
        <EmptyState
          icon="tabler:file-plus"
          title="No pages in this topic yet"
          :hint="canWrite ? 'Start writing a new page right here, or upload existing files to populate this topic.' : 'Pages attached to this topic will appear here.'"
          :cta="canWrite ? 'New page' : undefined"
          cta-icon="tabler:plus"
          tone="muted"
          @cta="emit('new-page')"
        />
      </div>
    </template>

    <NodeMenu
      :open="rowMenu.open"
      :x="rowMenu.x"
      :y="rowMenu.y"
      :items="rowMenuItems"
      @pick="onRowMenuPick"
      @close="rowMenu.open = false"
    />
  </div>
</template>
