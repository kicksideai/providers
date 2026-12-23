<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { Icon } from '@iconify/vue'
import {
  type GraphConcept,
  type GraphEdge,
  type TreeNode,
  buildTree,
  indexTree,
  levelEntries,
  navPath,
  searchTree,
} from './types'
import WikiNav from './WikiNav.vue'

// Shared concept navigation rail.
// - variant="wiki": clean documents-proto Topics hierarchy starting with Overview
//   (tabler:home), topics (tabler:topology-star-3), and pages (tabler:file-text)
//   with subtle indentation, active pill styling, and collapsible branches.
// - variant="graph" (default): file-manager single-level rail used by GraphView.
const props = withDefaults(defineProps<{
  concepts: GraphConcept[]
  edges: GraphEdge[]
  selectedId: string
  variant?: 'graph' | 'wiki'
  showFilter?: boolean
}>(), {
  variant: 'graph',
  showFilter: false,
})

const emit = defineEmits<{
  (e: 'select', id: string): void
  (e: 'context', payload: { concept: GraphConcept; x: number; y: number }): void
}>()

const tree = computed(() => buildTree(props.concepts, props.edges))
const treeIndex = computed(() => indexTree(tree.value))
const navFolderId = ref('')
const navQuery = ref('')
const navFolderNode = computed(() => treeIndex.value.byId.get(navFolderId.value))
const navCrumbs = computed<GraphConcept[]>(() =>
  navFolderId.value ? navPath(navFolderId.value, treeIndex.value.byId, treeIndex.value.parentOf) : [])
const navEntries = computed(() => levelEntries(navFolderNode.value))
const navResults = computed(() =>
  searchTree(navQuery.value, treeIndex.value.byId, treeIndex.value.parentOf))

function folderForNode(id: string): string {
  const node = treeIndex.value.byId.get(id)
  if (node && node.children.length) return id
  const parent = treeIndex.value.parentOf.get(id)
  if (parent) return parent
  return tree.value[0]?.concept.id || id
}
function rootFolder(): string {
  return tree.value[0]?.concept.id || ''
}
function reconcileFolder(id: string) {
  const folder = id ? folderForNode(id) : (navFolderId.value || rootFolder())
  if (folder && folder !== navFolderId.value) navFolderId.value = folder
}
function enterFolder(c: GraphConcept) { navFolderId.value = c.id; navQuery.value = ''; emit('select', c.id) }
function openLeaf(c: GraphConcept) { emit('select', c.id) }
function goUp() {
  const parent = treeIndex.value.parentOf.get(navFolderId.value)
  if (parent) { navFolderId.value = parent; emit('select', parent) }
}

// ── Wiki hierarchy tree (Overview + collapsible topics/pages) ─────────────────
const rootNode = computed<TreeNode | null>(() => {
  const explicit = tree.value.find((r) => r.concept.is_root)
  return explicit || tree.value[0] || null
})

// Subtopics/pages directly under the root (or all roots when no explicit root exists)
const topWikiNodes = computed<TreeNode[]>(() => {
  if (rootNode.value && tree.value.length === 1) return sortWikiChildren(rootNode.value.children)
  if (rootNode.value && rootNode.value.concept.is_root) {
    const others = tree.value.filter((r) => r.concept.id !== rootNode.value!.concept.id)
    return sortWikiChildren([...rootNode.value.children, ...others])
  }
  return sortWikiChildren(tree.value)
})

function sortWikiChildren(nodes: TreeNode[]): TreeNode[] {
  return nodes.slice().sort((a, b) => {
    const aIsDoc = a.concept.node_type === 'document'
    const bIsDoc = b.concept.node_type === 'document'
    if (aIsDoc !== bIsDoc) return aIsDoc ? 1 : -1
    return (a.concept.label || a.concept.id).localeCompare(b.concept.label || b.concept.id)
  })
}

const expanded = ref<Record<string, boolean>>({})

interface FlatWikiRow {
  concept: GraphConcept
  depth: number
  hasSubtopics: boolean
  isExpanded: boolean
  childCount: number
  isOverview?: boolean
}

// Only show expandable chevrons for subtopics (not attached leaf documents, since
// clicking a topic opens its single page or Library-style multi-doc table directly).
function topicSubChildren(node: TreeNode): TreeNode[] {
  return sortWikiChildren(node.children.filter((c) => c.concept.node_type !== 'document'))
}

const flatWikiRows = computed<FlatWikiRow[]>(() => {
  const rows: FlatWikiRow[] = []
  if (rootNode.value) {
    rows.push({
      concept: rootNode.value.concept,
      depth: 0,
      hasSubtopics: false,
      isExpanded: false,
      childCount: 0,
      isOverview: true,
    })
  }
  const walk = (nodes: TreeNode[], depth: number) => {
    for (const node of nodes) {
      const subTopics = topicSubChildren(node)
      const isExpanded = !!expanded.value[node.concept.id]
      const docCount = node.concept.document_count || node.children.filter((c) => c.concept.node_type === 'document').length
      rows.push({
        concept: node.concept,
        depth: Math.min(depth, 3),
        hasSubtopics: subTopics.length > 0,
        isExpanded,
        childCount: docCount,
      })
      if (subTopics.length > 0 && isExpanded) {
        walk(subTopics, depth + 1)
      }
    }
  }
  walk(topWikiNodes.value, 0)
  return rows
})

function toggleExpand(id: string) {
  expanded.value = { ...expanded.value, [id]: !expanded.value[id] }
}

function wikiRowIcon(row: FlatWikiRow): string {
  if (row.isOverview) return 'tabler:home'
  if (row.concept.node_type === 'document') return 'tabler:file-text'
  return 'tabler:topology-star-3'
}

function wikiRowLabel(row: FlatWikiRow): string {
  if (row.isOverview) return 'Overview'
  return row.concept.label || (row.concept.node_type === 'document' ? 'Untitled page' : row.concept.id)
}

function isRowActive(row: FlatWikiRow): boolean {
  if (row.concept.id === props.selectedId) return true
  // If a document node attached directly to this topic is selected, highlight its topic
  if (props.selectedId) {
    const sel = treeIndex.value.byId.get(props.selectedId)
    if (sel?.concept.node_type === 'document' && treeIndex.value.parentOf.get(props.selectedId) === row.concept.id) {
      return true
    }
  }
  return false
}

function onWikiKebab(e: MouseEvent, concept: GraphConcept) {
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect()
  emit('context', { concept, x: r.right, y: r.bottom + 4 })
}

function onWikiCtx(e: MouseEvent, concept: GraphConcept) {
  emit('context', { concept, x: e.clientX, y: e.clientY })
}

// Keep ancestors expanded when selectedId changes so deep links always show active topic
watch(() => props.selectedId, (id) => {
  reconcileFolder(id)
  if (!id || props.variant !== 'wiki') return
  const trail = navPath(id, treeIndex.value.byId, treeIndex.value.parentOf)
  const next = { ...expanded.value }
  let changed = false
  for (const ancestor of trail.slice(0, -1)) {
    if (!ancestor.is_root && !next[ancestor.id]) {
      next[ancestor.id] = true
      changed = true
    }
  }
  if (changed) expanded.value = next
}, { immediate: true })

// Recover when a refresh / delete strands navFolderId on a vanished node.
watch([() => treeIndex.value, navFolderId], () => {
  if (navFolderId.value && treeIndex.value.byId.has(navFolderId.value)) return
  const fallback = props.selectedId ? folderForNode(props.selectedId) : rootFolder()
  if (fallback) navFolderId.value = fallback
}, { immediate: true })
</script>

<template>
  <div class="cn" :class="{ 'cn-wiki': variant === 'wiki' }">
    <div v-if="variant === 'graph' || showFilter || navQuery" class="wn-filter">
      <Icon class="wn-filter-ic" icon="tabler:filter-search" aria-hidden="true" />
      <input
        v-model="navQuery"
        class="wn-filter-input"
        type="text"
        placeholder="Filter topics & pages…"
        aria-label="Filter the contents"
      />
      <button v-if="navQuery" type="button" class="wn-filter-x" aria-label="Clear filter" @click="navQuery = ''">
        <Icon icon="tabler:x" aria-hidden="true" />
      </button>
    </div>

    <nav class="kx-rail-body" aria-label="Contents">
      <!-- Wiki Topics tree matching documents-proto/shots/wiki-1440-{light,dark}.png -->
      <template v-if="variant === 'wiki' && !navQuery.trim()">
        <div class="kx-rail-nav wn-wiki-nav" role="tree" aria-label="Wiki topics">
          <div
            v-for="row in flatWikiRows"
            :key="row.concept.id"
            class="wn-wiki-row"
            :class="{ active: isRowActive(row), nested: row.depth > 0, 'has-sub': row.hasSubtopics }"
            :style="row.depth > 0 ? { paddingLeft: `${row.depth * 14}px` } : undefined"
            role="treeitem"
            :aria-selected="isRowActive(row)"
            :aria-expanded="row.hasSubtopics ? row.isExpanded : undefined"
            @contextmenu.prevent="!row.isOverview && onWikiCtx($event, row.concept)"
          >
            <button
              type="button"
              class="kx-rail-item wn-wiki-item"
              :class="{ on: isRowActive(row), 'has-sub': row.hasSubtopics }"
              :aria-current="isRowActive(row) ? 'page' : undefined"
              @click="emit('select', row.concept.id)"
            >
              <Icon :icon="wikiRowIcon(row)" aria-hidden="true" />
              <span class="kx-cut">{{ wikiRowLabel(row) }}</span>
              <span v-if="!row.isOverview && row.childCount > 1" class="kx-rail-count">{{ row.childCount }}</span>
            </button>
            <button
              v-if="row.hasSubtopics"
              type="button"
              class="wn-wiki-chev"
              :aria-label="row.isExpanded ? 'Collapse subtopics' : 'Expand subtopics'"
              @click.stop="toggleExpand(row.concept.id)"
            >
              <Icon :icon="row.isExpanded ? 'tabler:chevron-down' : 'tabler:chevron-right'" aria-hidden="true" />
            </button>
            <button
              v-if="!row.isOverview"
              type="button"
              class="wn-kebab"
              :aria-label="`Actions for ${wikiRowLabel(row)}`"
              @click.stop="onWikiKebab($event, row.concept)"
            >
              <Icon icon="tabler:dots-vertical" aria-hidden="true" />
            </button>
          </div>
        </div>
      </template>

      <!-- Filtered results or GraphView file-manager rail -->
      <WikiNav
        v-else
        :crumbs="navCrumbs"
        :entries="navEntries"
        :selected-id="selectedId"
        :query="navQuery"
        :results="navResults"
        @open="openLeaf"
        @enter="enterFolder"
        @up="goUp"
        @context="(p) => emit('context', p)"
      />
    </nav>
  </div>
</template>
