<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, defineAsyncComponent, ref, watch } from 'vue'
import { api, host } from '@wippy-fe/proxy'
import {
  type BrowseNode,
  type GraphConcept,
  type GraphEdge,
  type SearchHit,
  type TaxAction,
  contentDeletePayload,
  nodeLabel,
} from './types'
import { KbShell, RailHeader, IconButton, KbConfirm, KbDrawer, KbSearch } from './shared'
import WikiReader from './WikiReader.vue'
import AddPanel from './AddPanel.vue'
import EmptyState from './EmptyState.vue'
import TaxonomyForm from './TaxonomyForm.vue'
import ConceptNavRail from './ConceptNavRail.vue'
import NodeMenu, { type KbMenuItem } from './NodeMenu.vue'
import { useRailResizer } from './useRailResizer'
import { useKbAccess } from './useKbAccess'

const TiptapDocWorkspace = defineAsyncComponent(() => import('./editor/TiptapDocWorkspace.vue'))

// The wiki surface: crisp Topics rail matching documents-proto/shots/wiki-1440-{light,dark}.png
// beside a flush edge-to-edge workspace (Tiptap 3.35 editor, Library-style multi-doc table,
// or Topic Overview grid). Selection and graph data are owned by KbWiki.
const props = defineProps<{
  kbId: string
  concepts: GraphConcept[]
  edges: GraphEdge[]
  selectedId: string
  loading: boolean
}>()
const emit = defineEmits<{
  (e: 'select', id: string): void
  (e: 'changed'): void
  (e: 'reload'): void
}>()

const { navWidth, railRef, navDragging, onStart } = useRailResizer()
const { canWrite } = useKbAccess(() => props.kbId)

const conceptsById = computed(() => {
  const m = new Map<string, GraphConcept>()
  for (const c of props.concepts) m.set(c.id, c)
  return m
})
const selected = computed(() => (props.selectedId ? conceptsById.value.get(props.selectedId) || null : null))
const editable = computed(() => !!selected.value && selected.value.node_type !== 'document' && !selected.value.is_root)

// child → parent over hierarchy edges, for breadcrumbs and new-page placement.
const parentOf = computed(() => {
  const m = new Map<string, string>()
  for (const e of props.edges) {
    if (e.edge_type === 'subtopic_of' || e.edge_type === 'categorized_as') {
      if (conceptsById.value.has(e.from_node_id) && conceptsById.value.has(e.to_node_id)) {
        m.set(e.from_node_id, e.to_node_id)
      }
    }
  }
  return m
})
const crumbTrail = computed<GraphConcept[]>(() => {
  const out: GraphConcept[] = []
  let id: string | undefined = props.selectedId
  const guard = new Set<string>()
  while (id && !guard.has(id)) {
    guard.add(id)
    const c = conceptsById.value.get(id)
    if (!c) break
    out.unshift(c)
    id = parentOf.value.get(id)
  }
  return out.slice(0, -1).filter((c) => !c.is_root)
})

// The non-root topic that a newly created page should attach to, if any.
const activeTopicId = computed<string>(() => {
  const sel = selected.value
  if (!sel) return ''
  if (sel.node_type !== 'document' && !sel.is_root) return sel.id
  if (sel.node_type === 'document') {
    const pid = parentOf.value.get(sel.id)
    const parent = pid ? conceptsById.value.get(pid) : null
    if (parent && !parent.is_root) return parent.id
  }
  return ''
})

// ── Direct "+ New page" visual creation ───────────────────────────────────────
const creatingPage = ref(false)
const createdPage = ref<BrowseNode | null>(null)
const createdTopicId = ref('')

const createdPageTopics = computed(() => {
  if (!createdTopicId.value) return []
  const c = conceptsById.value.get(createdTopicId.value)
  return c && !c.is_root ? [{ id: c.id, label: c.label || c.id }] : []
})

async function createBlankPage() {
  if (!props.kbId || !canWrite.value || creatingPage.value) return
  creatingPage.value = true
  searchOpen.value = false
  mobileTopicsOpen.value = false
  try {
    const targetTopic = activeTopicId.value
    const { data } = await api.post(`/api/v1/kb10/${encodeURIComponent(props.kbId)}/documents`, {
      title: 'Untitled page',
      content: '# Untitled page\n\n',
      concept_id: targetTopic || undefined,
    })
    if (data?.success && data.document) {
      createdTopicId.value = data.document.concept_id || targetTopic || ''
      createdPage.value = {
        id: data.document.id,
        node_type: 'document',
        content_type: data.document.content_type || 'text/markdown',
        content: data.document.content || '',
        metadata: data.document.metadata || { title: data.document.title || 'Untitled page' },
        external_id: data.document.external_id,
      }
      emit('changed')
    }
  } catch (e: any) {
    try { host?.toast?.(e?.response?.data?.error || e?.message || 'Could not create page') } catch (_) {}
  } finally {
    creatingPage.value = false
  }
}

function closeCreatedPage() {
  const topicId = createdTopicId.value
  createdPage.value = null
  createdTopicId.value = ''
  if (topicId && conceptsById.value.has(topicId)) emit('select', topicId)
  emit('changed')
}

// Clear transient createdPage when user picks a different topic in the rail.
watch(() => props.selectedId, () => {
  if (createdPage.value) {
    createdPage.value = null
    createdTopicId.value = ''
  }
})

// ── Page deletion (canonical /knowledge/{id}/content delete with confirm) ─────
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
    if (createdPage.value?.id === n.id) createdPage.value = null
    deleteTarget.value = null
    emit('changed')
  } catch (e: any) {
    try { host?.toast?.(e?.response?.data?.error || e?.message || 'Could not delete page') } catch (_) {}
  } finally {
    deleteBusy.value = false
  }
}

// ── Concept actions menu (kebab / right-click / structure ···) + taxonomy ─────
const menu = ref<{ open: boolean; x: number; y: number; concept: GraphConcept | null }>({
  open: false, x: 0, y: 0, concept: null,
})
const menuItems = computed<KbMenuItem[]>(() => {
  const c = menu.value.concept
  if (!c) return []
  if (c.node_type === 'document') return [{ id: 'open', label: 'Open', icon: 'tabler:arrow-right' }]
  const items: KbMenuItem[] = [{ id: 'open', label: 'Open', icon: 'tabler:arrow-right' }]
  if (canWrite.value) {
    items.push(
      { id: 'sep', divider: true },
      { id: 'add', label: 'Add subtopic', icon: 'tabler:plus' },
      { id: 'rename', label: 'Rename', icon: 'tabler:pencil' },
      { id: 'move', label: 'Move to…', icon: 'tabler:arrow-up-right', disabled: !!c.is_root },
      { id: 'delete', label: 'Delete topic', icon: 'tabler:trash', danger: true, disabled: !!c.is_root },
    )
  }
  return items
})
function openMenu(p: { concept: GraphConcept; x: number; y: number }) {
  menu.value = { open: true, x: p.x, y: p.y, concept: p.concept }
}
function openStructMenu(pos: { x: number; y: number }) {
  if (!selected.value) return
  menu.value = { open: true, x: pos.x, y: pos.y, concept: selected.value }
}
const taxMode = ref<TaxAction | ''>('')
const taxTarget = ref<GraphConcept | null>(null)
const taxTitle = computed(() => (
  { add: 'Add subtopic', rename: 'Rename topic', move: 'Move topic', delete: 'Delete topic' } as Record<TaxAction, string>
)[taxMode.value as TaxAction] || '')
function onMenuPick(id: string) {
  const c = menu.value.concept
  if (!c) return
  if (id === 'open') { selectConcept(c.id); return }
  taxTarget.value = c
  taxMode.value = id as TaxAction
}
function onTaxSaved(nextId: string) {
  taxMode.value = ''
  if (nextId) emit('select', nextId)
  emit('changed')
}

// ── Selection, Search, Upload & Mobile Drawer ─────────────────────────────────
const searchOpen = ref(false)
const mobileTopicsOpen = ref(false)
const sheet = ref<'' | 'add'>('')

function selectConcept(id: string) {
  searchOpen.value = false
  mobileTopicsOpen.value = false
  createdPage.value = null
  createdTopicId.value = ''
  emit('select', id)
}

function openHit(hit: SearchHit) {
  const target = conceptsById.value.get(hit.id) || (hit.parent_id ? conceptsById.value.get(hit.parent_id) : null)
  if (target) selectConcept(target.id)
  searchOpen.value = false
}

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
    <KbShell v-if="concepts.length || createdPage">
      <template #rail>
        <RailHeader title="Topics">
          <template #actions>
            <IconButton
              icon="tabler:search"
              label="Search wiki"
              size="sm"
              :active="searchOpen"
              @click="searchOpen = !searchOpen"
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
              @click="createBlankPage"
            />
          </template>
        </RailHeader>

        <ConceptNavRail
          variant="wiki"
          :concepts="concepts"
          :edges="edges"
          :selected-id="selectedId"
          @select="selectConcept"
          @context="openMenu"
        />

        <div
          class="wn-resizer"
          role="separator"
          aria-orientation="vertical"
          aria-label="Resize navigation"
          @pointerdown="onStart"
        ><span class="wn-resizer-grip" /></div>
      </template>

      <div v-if="searchOpen" class="kx-main-scroll">
        <KbSearch
          :kb-id="kbId"
          layout="panel"
          ask
          placeholder="Search this wiki…"
          @open="openHit"
          @close="searchOpen = false"
        />
      </div>

      <TiptapDocWorkspace
        v-else-if="createdPage"
        :key="createdPage.id"
        :kb-id="kbId"
        :node="createdPage"
        :can-write="canWrite"
        :library-org="false"
        :show-back="true"
        back-label="Back to wiki"
        :topics="createdPageTopics"
        @back="closeCreatedPage"
        @select-topic="selectConcept"
        @updated="emit('changed')"
        @delete-permanent="deleteTarget = $event"
      />

      <WikiReader
        v-else
        :kb-id="kbId"
        :concept="selected"
        :edges="edges"
        :concepts-by-id="conceptsById"
        :can-write="canWrite"
        :crumbs="crumbTrail"
        :editable="editable"
        :creating-page="creatingPage"
        @navigate="(c: GraphConcept) => selectConcept(c.id)"
        @updated="emit('changed')"
        @new-page="createBlankPage"
        @upload="sheet = 'add'"
        @open-search="searchOpen = true"
        @open-topics="mobileTopicsOpen = true"
        @open-structure="openStructMenu"
        @delete-page="deleteTarget = $event"
      />
    </KbShell>

    <EmptyState
      v-else
      icon="tabler:book-2"
      title="This wiki is empty"
      hint="Create a new page or upload documents to start building this wiki — topics and cross-links appear here automatically."
      :cta="canWrite ? 'New page' : undefined"
      cta-icon="tabler:plus"
      @cta="createBlankPage"
    />

    <KbDrawer :open="sheet === 'add'" title="Upload to wiki" icon="tabler:upload" @close="sheet = ''">
      <AddPanel :kb-id="kbId" noun="page" @changed="onAdded" />
    </KbDrawer>

    <KbDrawer :open="mobileTopicsOpen" title="Topics" icon="tabler:topology-star-3" @close="mobileTopicsOpen = false">
      <ConceptNavRail
        variant="wiki"
        :concepts="concepts"
        :edges="edges"
        :selected-id="selectedId"
        @select="selectConcept"
        @context="openMenu"
      />
    </KbDrawer>

    <KbDrawer :open="!!taxMode" :title="taxTitle" icon="tabler:sitemap" @close="taxMode = ''">
      <TaxonomyForm
        v-if="taxMode"
        :kb-id="kbId"
        :mode="taxMode"
        :target="taxTarget"
        :concepts="concepts"
        :edges="edges"
        @saved="onTaxSaved"
        @close="taxMode = ''"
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
