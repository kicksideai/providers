<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, onBeforeUnmount, ref } from 'vue'
import { Icon } from '@iconify/vue'
import type { WikiPageNode, WikiTopicRef } from '../types'

// Page-first nested Wiki navigation rail with drag-and-drop reparenting,
// inline + subpage action, Home entry, and collapsible semantic Topics.
const props = defineProps<{
  pages: WikiPageNode[]
  topics: WikiTopicRef[]
  selectedPageId: string
  activeTopicId: string
  homeActive: boolean
  canWrite: boolean
}>()

const emit = defineEmits<{
  (e: 'select-home'): void
  (e: 'select-page', pageId: string): void
  (e: 'select-topic', topicId: string): void
  (e: 'create-subpage', parentPageId: string): void
  (e: 'reparent', payload: { pageId: string; parentPageId: string | null }): void
  (e: 'context', payload: { page: WikiPageNode; x: number; y: number }): void
  (e: 'prefetch-page', pageId: string): void
}>()

interface PageTreeRow {
  page: WikiPageNode
  depth: number
  hasChildren: boolean
  expanded: boolean
}

const collapsed = ref<Set<string>>(new Set())
const topicsOpen = ref(true)
const draggingId = ref<string | null>(null)
const dropTargetId = ref<string | null>(null)
const dropRootActive = ref(false)

const pageById = computed(() => {
  const m = new Map<string, WikiPageNode>()
  for (const p of props.pages) m.set(p.id, p)
  return m
})

const childrenOf = computed(() => {
  const m = new Map<string, WikiPageNode[]>()
  const sortPages = (a: WikiPageNode, b: WikiPageNode) => {
    if (a.is_home !== b.is_home) return a.is_home ? -1 : 1
    if (a.position !== b.position) return a.position - b.position
    return (a.title || '').localeCompare(b.title || '')
  }
  for (const p of props.pages) {
    const pid = p.parent_page_id && pageById.value.has(p.parent_page_id) ? p.parent_page_id : ''
    const list = m.get(pid) || []
    list.push(p)
    m.set(pid, list)
  }
  for (const list of m.values()) list.sort(sortPages)
  return m
})

const visibleRows = computed<PageTreeRow[]>(() => {
  const out: PageTreeRow[] = []
  const seen = new Set<string>()
  const markSubtreeSeen = (parentId: string) => {
    for (const child of childrenOf.value.get(parentId) || []) {
      if (seen.has(child.id)) continue
      seen.add(child.id)
      markSubtreeSeen(child.id)
    }
  }
  const walk = (parentId: string, depth: number) => {
    const list = childrenOf.value.get(parentId) || []
    for (const p of list) {
      if (seen.has(p.id)) continue
      seen.add(p.id)
      const kids = childrenOf.value.get(p.id) || []
      const hasChildren = kids.length > 0
      const expanded = !collapsed.value.has(p.id)
      out.push({ page: p, depth, hasChildren, expanded })
      if (hasChildren) {
        if (expanded) walk(p.id, depth + 1)
        else markSubtreeSeen(p.id)
      }
    }
  }
  walk('', 0)
  // Safety pass in case any page had a broken/cyclic parent.
  for (const p of props.pages) {
    if (!seen.has(p.id)) {
      out.push({ page: p, depth: 0, hasChildren: false, expanded: true })
    }
  }
  return out
})

function toggleExpand(id: string) {
  const next = new Set(collapsed.value)
  if (next.has(id)) next.delete(id)
  else next.add(id)
  collapsed.value = next
}

function isDescendant(candidateId: string, ancestorId: string): boolean {
  let cur: string | null | undefined = candidateId
  const guard = new Set<string>()
  while (cur && !guard.has(cur)) {
    if (cur === ancestorId) return true
    guard.add(cur)
    cur = pageById.value.get(cur)?.parent_page_id
  }
  return false
}

function onDragStart(e: DragEvent, page: WikiPageNode) {
  if (!props.canWrite || page.is_home) return
  draggingId.value = page.id
  if (e.dataTransfer) {
    e.dataTransfer.effectAllowed = 'move'
    e.dataTransfer.setData('text/plain', page.id)
  }
}

function onDragOverRow(e: DragEvent, target: WikiPageNode) {
  if (!props.canWrite || !draggingId.value) return
  if (draggingId.value === target.id || isDescendant(target.id, draggingId.value)) return
  e.preventDefault()
  dropTargetId.value = target.id
  dropRootActive.value = false
}

function onDropRow(e: DragEvent, target: WikiPageNode) {
  e.preventDefault()
  const dragged = draggingId.value || e.dataTransfer?.getData('text/plain') || ''
  clearDrag()
  if (!dragged || dragged === target.id || isDescendant(target.id, dragged)) return
  emit('reparent', { pageId: dragged, parentPageId: target.id })
}

function onDragOverRoot(e: DragEvent) {
  if (!props.canWrite || !draggingId.value) return
  e.preventDefault()
  dropRootActive.value = true
  dropTargetId.value = null
}

function onDropRoot(e: DragEvent) {
  e.preventDefault()
  const dragged = draggingId.value || e.dataTransfer?.getData('text/plain') || ''
  clearDrag()
  if (!dragged) return
  emit('reparent', { pageId: dragged, parentPageId: null })
}

function clearDrag() {
  draggingId.value = null
  dropTargetId.value = null
  dropRootActive.value = false
}

let prefetchTimer: ReturnType<typeof setTimeout> | null = null
function onRowHover(pageId: string) {
  if (prefetchTimer) clearTimeout(prefetchTimer)
  prefetchTimer = setTimeout(() => {
    prefetchTimer = null
    emit('prefetch-page', pageId)
  }, 140)
}
function cancelHoverPrefetch() {
  if (prefetchTimer) { clearTimeout(prefetchTimer); prefetchTimer = null }
}
onBeforeUnmount(cancelHoverPrefetch)

function openMenu(e: MouseEvent, page: WikiPageNode) {
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect()
  emit('context', { page, x: r.right, y: r.bottom + 4 })
}
</script>

<template>
  <div class="wkt-root">
    <!-- Home overview entry -->
    <div class="wkt-section">
      <button
        type="button"
        class="kx-rail-item wkt-home-btn"
        :class="{ on: homeActive && !activeTopicId }"
        @click="emit('select-home')"
      >
        <Icon icon="tabler:home" aria-hidden="true" />
        <span class="kx-cut">Home</span>
        <span v-if="pages.length" class="kx-rail-count">{{ pages.length }}</span>
      </button>
    </div>

    <!-- Pages hierarchy tree -->
    <div
      class="wkt-section wkt-pages"
      :class="{ 'drop-root': dropRootActive }"
      @dragover="onDragOverRoot"
      @dragleave="dropRootActive = false"
      @drop="onDropRoot"
    >
      <div class="wkt-sec-label">
        <span>Pages</span>
        <span v-if="draggingId" class="wkt-drop-hint">Drop to move to root</span>
      </div>

      <div v-if="visibleRows.length" class="wkt-tree" role="tree" aria-label="Wiki pages">
        <div
          v-for="row in visibleRows"
          :key="row.page.id"
          role="treeitem"
          class="wkt-row"
          :class="{
            active: !homeActive && selectedPageId === row.page.id,
            dragging: draggingId === row.page.id,
            'drop-target': dropTargetId === row.page.id,
          }"
          :style="{ '--depth': row.depth }"
          :draggable="canWrite && !row.page.is_home"
          @dragstart="onDragStart($event, row.page)"
          @dragover.stop="onDragOverRow($event, row.page)"
          @dragleave="dropTargetId === row.page.id ? (dropTargetId = null) : undefined"
          @drop.stop="onDropRow($event, row.page)"
          @dragend="clearDrag"
          @contextmenu.prevent="openMenu($event, row.page)"
        >
          <button
            v-if="row.hasChildren"
            type="button"
            class="wkt-chev"
            :aria-label="row.expanded ? 'Collapse subpages' : 'Expand subpages'"
            @click.stop="toggleExpand(row.page.id)"
          >
            <Icon :icon="row.expanded ? 'tabler:chevron-down' : 'tabler:chevron-right'" aria-hidden="true" />
          </button>
          <span v-else class="wkt-chev-spacer" aria-hidden="true" />

          <button
            type="button"
            class="wkt-btn"
            @mouseenter="onRowHover(row.page.id)"
            @mouseleave="cancelHoverPrefetch"
            @click="emit('select-page', row.page.id)"
          >
            <Icon
              :icon="row.page.icon || (row.page.is_home ? 'tabler:star' : 'tabler:file-text')"
              class="wkt-page-ic"
              aria-hidden="true"
            />
            <span class="wkt-title kx-cut">{{ row.page.title }}</span>
            <span v-if="(row.page.active_editors || 0) > 0" class="wkt-live-dot" title="Editing now" />
            <span
              v-else-if="(row.page.incoming_links || 0) > 0"
              class="wkt-link-badge"
              :title="`${row.page.incoming_links} incoming links`"
            >{{ row.page.incoming_links }}</span>
          </button>

          <div v-if="canWrite" class="wkt-row-acts">
            <button
              type="button"
              class="wkt-act"
              title="Add subpage"
              aria-label="Add subpage"
              @click.stop="emit('create-subpage', row.page.id)"
            >
              <Icon icon="tabler:plus" aria-hidden="true" />
            </button>
            <button
              type="button"
              class="wkt-act"
              title="Page actions"
              aria-label="Page actions"
              @click.stop="openMenu($event, row.page)"
            >
              <Icon icon="tabler:dots" aria-hidden="true" />
            </button>
          </div>
        </div>
      </div>

      <p v-else class="wkt-empty">No pages yet</p>
    </div>

    <!-- Collapsible semantic Topics from the concept graph -->
    <div v-if="topics.length" class="wkt-section wkt-topics">
      <button type="button" class="wkt-sec-toggle" @click="topicsOpen = !topicsOpen">
        <Icon :icon="topicsOpen ? 'tabler:chevron-down' : 'tabler:chevron-right'" aria-hidden="true" />
        <span>Topics</span>
        <span class="kx-rail-count">{{ topics.length }}</span>
      </button>

      <div v-if="topicsOpen" class="wkt-topic-list">
        <button
          v-for="t in topics"
          :key="t.id"
          type="button"
          class="kx-rail-item wkt-topic-item"
          :class="{ on: activeTopicId === t.id }"
          @click="emit('select-topic', t.id)"
        >
          <Icon icon="tabler:topology-star-3" aria-hidden="true" />
          <span class="kx-cut">{{ t.label }}</span>
          <span v-if="t.count" class="kx-rail-count">{{ t.count }}</span>
        </button>
      </div>
    </div>
  </div>
</template>
