<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, onBeforeUnmount, ref, watch } from 'vue'
import { Icon } from '@iconify/vue'
import { api } from '@wippy-fe/proxy'
import type { WikiLinkTarget, WikiPageNode } from '../types'

// Inline [[ Page & # Section autocomplete popover for TiptapDocWorkspace.
// Combines instant local matching over wikiPages with live /wiki/links/search API.
const props = defineProps<{
  kbId: string
  open: boolean
  query: string
  activeIndex: number
  top: number
  left: number
  pages?: WikiPageNode[]
}>()

const emit = defineEmits<{
  (e: 'pick', target: WikiLinkTarget): void
}>()

const remoteItems = ref<WikiLinkTarget[]>([])
const loading = ref(false)
let reqSeq = 0
let debounceTimer: ReturnType<typeof setTimeout> | null = null

const localItems = computed<WikiLinkTarget[]>(() => {
  const q = props.query.trim().toLowerCase()
  const out: WikiLinkTarget[] = []
  for (const p of props.pages || []) {
    const title = p.title || 'Untitled page'
    if (!q || title.toLowerCase().includes(q)) {
      out.push({ kind: 'page', node_id: p.id, title, icon: p.icon })
    }
    for (const h of p.headings || []) {
      const combined = `${title} ${h.title}`.toLowerCase()
      if (!q || combined.includes(q)) {
        out.push({
          kind: 'section',
          node_id: p.id,
          title: h.title,
          parent_title: title,
          section_slug: h.slug,
          section_title: h.title,
          level: h.level,
          icon: p.icon,
        })
      }
    }
    if (out.length >= 24) break
  }
  return out.slice(0, 24)
})

const items = computed<WikiLinkTarget[]>(() => {
  if (remoteItems.value.length > 0) return remoteItems.value
  return localItems.value
})

async function fetchTargets(q: string) {
  if (!props.kbId || !props.open) return
  const seq = ++reqSeq
  loading.value = true
  try {
    const { data } = await api.get(
      `/api/v1/kb10/${encodeURIComponent(props.kbId)}/wiki/links/search?q=${encodeURIComponent(q)}&limit=20`,
    )
    if (seq === reqSeq && data?.success && Array.isArray(data.items)) {
      remoteItems.value = data.items as WikiLinkTarget[]
    }
  } catch {
    // Keep instant local matches on network/stub fallback.
  } finally {
    if (seq === reqSeq) loading.value = false
  }
}

watch(
  () => [props.open, props.query] as const,
  ([isOpen, q]) => {
    if (debounceTimer) { clearTimeout(debounceTimer); debounceTimer = null }
    if (!isOpen) {
      remoteItems.value = []
      return
    }
    debounceTimer = setTimeout(() => { void fetchTargets(q) }, 110)
  },
  { immediate: true },
)

onBeforeUnmount(() => {
  if (debounceTimer) { clearTimeout(debounceTimer); debounceTimer = null }
})

defineExpose({ items })
</script>

<template>
  <div
    v-if="open"
    class="wk-link-menu"
    role="listbox"
    aria-label="Link page or section"
    :style="{ top: top + 'px', left: left + 'px' }"
  >
    <div class="wk-link-menu-head">
      <Icon icon="tabler:link-plus" aria-hidden="true" />
      <span>Link page or section</span>
      <span v-if="loading" class="doc-quiet">Searching…</span>
    </div>

    <div v-if="items.length" class="wk-link-menu-list">
      <button
        v-for="(item, idx) in items"
        :key="`${item.kind}:${item.node_id}:${item.section_slug || ''}`"
        type="button"
        role="option"
        class="wk-link-menu-item"
        :class="{ on: idx === activeIndex, section: item.kind === 'section' }"
        :aria-selected="idx === activeIndex"
        @mousedown.prevent="emit('pick', item)"
      >
        <span class="wk-link-menu-ico" :class="item.kind">
          <Icon :icon="item.kind === 'section' ? 'tabler:hash' : (item.icon || 'tabler:file-text')" aria-hidden="true" />
        </span>
        <span class="wk-link-menu-text">
          <b class="kx-cut">{{ item.title }}</b>
          <span v-if="item.kind === 'section' && item.parent_title" class="doc-quiet kx-cut">
            in {{ item.parent_title }}
          </span>
          <span v-else class="doc-quiet">Page</span>
        </span>
      </button>
    </div>

    <div v-else class="wk-link-menu-empty">
      No matching pages or sections
    </div>
  </div>
</template>
