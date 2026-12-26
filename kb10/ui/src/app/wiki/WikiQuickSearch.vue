<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, ref, watch } from 'vue'
import { Icon } from '@iconify/vue'
import { api } from '@wippy-fe/proxy'
import type { WikiLinkTarget, WikiPageNode, WikiTopicRef } from '../types'

// Cmd+K quick-jump modal searching Pages, # Section headings, and Topics,
// with 1-click handoff to full semantic Ask/Search.
const props = defineProps<{
  kbId: string
  open: boolean
  pages: WikiPageNode[]
  topics: WikiTopicRef[]
}>()

const emit = defineEmits<{
  (e: 'close'): void
  (e: 'open-page', payload: { pageId: string; sectionSlug?: string }): void
  (e: 'select-topic', topicId: string): void
  (e: 'open-semantic-search', query: string): void
}>()

interface QuickHit {
  key: string
  kind: 'page' | 'section' | 'topic'
  id: string
  title: string
  subtitle: string
  sectionSlug?: string
  icon: string
}

const query = ref('')
const activeIdx = ref(0)
const inputRef = ref<HTMLInputElement | null>(null)
const remoteTargets = ref<WikiLinkTarget[]>([])
let seq = 0
let searchTimer: ReturnType<typeof setTimeout> | null = null

function clearSearchTimer() {
  if (searchTimer) { clearTimeout(searchTimer); searchTimer = null }
}

watch(() => props.open, (isOpen) => {
  if (isOpen) {
    query.value = ''
    activeIdx.value = 0
    void nextTick(() => inputRef.value?.focus())
  } else {
    clearSearchTimer()
  }
})

watch(query, (q) => {
  activeIdx.value = 0
  clearSearchTimer()
  if (!props.open || !props.kbId) return
  const trimmed = q.trim()
  if (!trimmed) {
    remoteTargets.value = []
    return
  }
  const run = ++seq
  searchTimer = setTimeout(() => {
    searchTimer = null
    api.get(`/api/v1/kb10/${encodeURIComponent(props.kbId)}/wiki/links/search?q=${encodeURIComponent(trimmed)}&limit=20`)
      .then(({ data }: any) => {
        if (run === seq && data?.success && Array.isArray(data.items)) {
          remoteTargets.value = data.items as WikiLinkTarget[]
        }
      })
      .catch(() => { /* keep instant local hits */ })
  }, 150)
})

onBeforeUnmount(clearSearchTimer)

const hits = computed<QuickHit[]>(() => {
  const q = query.value.trim().toLowerCase()
  const out: QuickHit[] = []
  const seen = new Set<string>()

  const pushTarget = (t: WikiLinkTarget) => {
    const key = `${t.kind}:${t.node_id}:${t.section_slug || ''}`
    if (seen.has(key)) return
    seen.add(key)
    out.push({
      key,
      kind: t.kind,
      id: t.node_id,
      title: t.title,
      subtitle: t.kind === 'section' && t.parent_title ? `Section in ${t.parent_title}` : 'Wiki page',
      sectionSlug: t.section_slug,
      icon: t.kind === 'section' ? 'tabler:hash' : (t.icon || 'tabler:file-text'),
    })
  }

  if (remoteTargets.value.length && q) {
    for (const t of remoteTargets.value) pushTarget(t)
  }

  for (const p of props.pages) {
    if (!q || p.title.toLowerCase().includes(q) || (p.excerpt || '').toLowerCase().includes(q)) {
      pushTarget({ kind: 'page', node_id: p.id, title: p.title, icon: p.icon })
    }
    for (const h of p.headings || []) {
      if (!q || `${p.title} ${h.title}`.toLowerCase().includes(q)) {
        pushTarget({
          kind: 'section',
          node_id: p.id,
          title: h.title,
          parent_title: p.title,
          section_slug: h.slug,
          section_title: h.title,
        })
      }
    }
    if (out.length >= 24) break
  }

  for (const t of props.topics) {
    if (!q || t.label.toLowerCase().includes(q)) {
      out.push({
        key: `topic:${t.id}`,
        kind: 'topic',
        id: t.id,
        title: t.label,
        subtitle: `Topic · ${t.count || 0} pages`,
        icon: 'tabler:topology-star-3',
      })
    }
  }

  return out.slice(0, 20)
})

function pick(hit: QuickHit) {
  if (hit.kind === 'topic') {
    emit('select-topic', hit.id)
  } else {
    emit('open-page', { pageId: hit.id, sectionSlug: hit.sectionSlug })
  }
  emit('close')
}

function onKeyDown(e: KeyboardEvent) {
  if (e.key === 'Escape') {
    emit('close')
  } else if (e.key === 'ArrowDown' && hits.value.length) {
    e.preventDefault()
    activeIdx.value = (activeIdx.value + 1) % hits.value.length
  } else if (e.key === 'ArrowUp' && hits.value.length) {
    e.preventDefault()
    activeIdx.value = (activeIdx.value - 1 + hits.value.length) % hits.value.length
  } else if (e.key === 'Enter' && hits.value[activeIdx.value]) {
    e.preventDefault()
    pick(hits.value[activeIdx.value])
  }
}
</script>

<template>
  <div v-if="open" class="wkq-backdrop" @mousedown.self="emit('close')">
    <div class="wkq-modal" role="dialog" aria-modal="true" aria-label="Quick search" @keydown="onKeyDown">
      <div class="wkq-input-row">
        <Icon icon="tabler:search" class="wkq-ic" aria-hidden="true" />
        <input
          ref="inputRef"
          v-model="query"
          type="text"
          class="wkq-input"
          placeholder="Jump to page, # section, or topic…"
        />
        <kbd class="wkq-esc">ESC</kbd>
      </div>

      <div class="wkq-list" role="listbox">
        <button
          v-for="(hit, idx) in hits"
          :key="hit.key"
          type="button"
          role="option"
          class="wkq-item"
          :class="{ on: idx === activeIdx, [hit.kind]: true }"
          :aria-selected="idx === activeIdx"
          @mouseenter="activeIdx = idx"
          @click="pick(hit)"
        >
          <span class="wkq-item-ic" :class="hit.kind">
            <Icon :icon="hit.icon" aria-hidden="true" />
          </span>
          <span class="wkq-item-body">
            <b class="kx-cut">{{ hit.title }}</b>
            <span class="doc-quiet kx-cut">{{ hit.subtitle }}</span>
          </span>
          <span class="wkq-item-tag">{{ hit.kind }}</span>
        </button>

        <div v-if="!hits.length" class="wkq-empty">
          No matching pages, sections, or topics.
        </div>
      </div>

      <div class="wkq-foot">
        <button
          type="button"
          class="wkq-semantic-btn"
          @click="emit('open-semantic-search', query); emit('close')"
        >
          <Icon icon="tabler:sparkles" aria-hidden="true" />
          <span>Full semantic search &amp; Ask AI</span>
        </button>
      </div>
    </div>
  </div>
</template>
