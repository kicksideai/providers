<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { Icon } from '@iconify/vue'
import type { WikiHeading, WikiPageConnections, WikiTopicRef } from '../types'
import { fetchConnections, getCachedConnections, prefetchConnections, prefetchDocument } from './wikiCache'

// Right-hand contextual rail beside the Wiki Tiptap page editor:
//   1. On this page (TOC) with active section bar & click smooth-scroll
//   2. Local Graph interactive SVG mini-map (1-hop connected pages)
//   3. Linked from (N) backlink cards with # Section badge & context snippet
//   4. Links to (N) outgoing page/section links
//   5. Topics semantic pills
const props = defineProps<{
  kbId: string
  pageId: string
  pageTitle: string
  headings: WikiHeading[]
  activeHeading: string
  fallbackTopics?: WikiTopicRef[]
  refreshNonce?: number
}>()

const emit = defineEmits<{
  (e: 'scroll-heading', slug: string): void
  (e: 'open-page', payload: { pageId: string; sectionSlug?: string }): void
  (e: 'open-graph', focusNodeId: string): void
  (e: 'select-topic', topicId: string): void
}>()

const connections = ref<WikiPageConnections>({
  incoming: [],
  outgoing: [],
  topics: [],
  local_graph: { center_id: '', neighbors: [] },
})
const loading = ref(false)
let seq = 0
let lastNonce = props.refreshNonce

async function loadConnections(force = false) {
  if (!props.kbId || !props.pageId) return
  const run = ++seq
  const cached = getCachedConnections(props.kbId, props.pageId, -1)
  if (cached) {
    connections.value = cached
  }
  loading.value = !cached
  try {
    const next = await fetchConnections(props.kbId, props.pageId, {
      force,
      fallbackTopics: props.fallbackTopics,
    })
    if (run === seq) connections.value = next
  } finally {
    if (run === seq) loading.value = false
  }
}

function prefetchTarget(targetPageId: string) {
  if (!props.kbId || !targetPageId || targetPageId === props.pageId) return
  prefetchDocument(props.kbId, targetPageId)
  prefetchConnections(props.kbId, targetPageId)
}

watch(
  () => [props.kbId, props.pageId, props.refreshNonce] as const,
  ([, , nonce]) => {
    const force = nonce !== lastNonce
    lastNonce = nonce
    void loadConnections(force)
  },
  { immediate: true },
)

const displayTopics = computed(() =>
  connections.value.topics.length ? connections.value.topics : (props.fallbackTopics || []),
)

// Deterministic 1-hop radial SVG positions for the Local Graph mini-map.
const miniNodes = computed(() => {
  const neighbors = (connections.value.local_graph?.neighbors || []).slice(0, 7)
  const cx = 118
  const cy = 62
  const rx = 80
  const ry = 42
  return neighbors.map((n, i) => {
    const angle = -Math.PI / 2 + (i / Math.max(neighbors.length, 1)) * Math.PI * 2
    return {
      ...n,
      x: Math.round(cx + Math.cos(angle) * rx),
      y: Math.round(cy + Math.sin(angle) * ry),
      short: (n.title || '').length > 15 ? `${(n.title || '').slice(0, 14)}…` : (n.title || ''),
    }
  })
})
</script>

<template>
  <div class="wkr-rail">
    <!-- 1. On this page (TOC) -->
    <section v-if="headings.length" class="wkr-sec">
      <div class="wkr-sec-h">On this page</div>
      <nav class="wkr-toc" aria-label="On this page">
        <button
          v-for="h in headings"
          :key="h.slug"
          type="button"
          class="wkr-toc-item"
          :class="{ on: activeHeading === h.slug, [`lvl-${h.level}`]: true }"
          @click="emit('scroll-heading', h.slug)"
        >
          <span class="kx-cut">{{ h.title }}</span>
        </button>
      </nav>
    </section>

    <!-- 2. Local Graph mini-map -->
    <section class="wkr-sec">
      <div class="wkr-sec-h">
        <span>Local graph</span>
        <button
          type="button"
          class="wkr-sec-act"
          @click="emit('open-graph', pageId)"
        >
          <span>Full graph</span>
          <Icon icon="tabler:arrow-up-right" aria-hidden="true" />
        </button>
      </div>

      <div class="wkr-minimap">
        <svg viewBox="0 0 236 124" class="wkr-minimap-svg" role="img" :aria-label="`Connections for ${pageTitle}`">
          <g>
            <line
              v-for="n in miniNodes"
              :key="`l:${n.id}`"
              x1="118"
              y1="62"
              :x2="n.x"
              :y2="n.y"
              class="wkr-mm-edge"
              :class="n.direction"
            />
          </g>
          <g
            v-for="n in miniNodes"
            :key="n.id"
            class="wkr-mm-node"
            @mouseenter="prefetchTarget(n.id)"
            @click="emit('open-page', { pageId: n.id })"
          >
            <circle :cx="n.x" :cy="n.y" r="5" :class="n.direction" />
            <text :x="n.x" :y="n.y > 62 ? n.y + 13 : n.y - 8" text-anchor="middle" class="wkr-mm-lbl">
              {{ n.short }}
            </text>
          </g>
          <g class="wkr-mm-center" role="button" tabindex="0" @click="emit('open-graph', pageId)">
            <title>Focus this page in the full graph</title>
            <circle cx="118" cy="62" r="8" />
            <text x="118" y="81" text-anchor="middle" class="wkr-mm-center-lbl">
              {{ pageTitle.length > 18 ? pageTitle.slice(0, 17) + '…' : pageTitle }}
            </text>
          </g>
        </svg>
        <p v-if="!loading && !miniNodes.length" class="wkr-mm-hint">
          Type <code>[[</code> to link a page or section
        </p>
      </div>
    </section>

    <!-- 3. Linked from (backlinks) -->
    <section class="wkr-sec">
      <div class="wkr-sec-h">
        <span>Linked from</span>
        <span class="wkr-count">{{ connections.incoming.length }}</span>
      </div>
      <div v-if="connections.incoming.length" class="wkr-backlinks">
        <button
          v-for="bl in connections.incoming"
          :key="bl.id"
          type="button"
          class="wkr-bl-card"
          @mouseenter="prefetchTarget(bl.page_id)"
          @click="emit('open-page', { pageId: bl.page_id, sectionSlug: bl.from_section_slug || undefined })"
        >
          <div class="wkr-bl-head">
            <Icon icon="tabler:corner-down-right" aria-hidden="true" />
            <b class="kx-cut">{{ bl.page_title }}</b>
          </div>
          <span v-if="bl.to_section_title || bl.to_section_slug" class="wkr-sec-pill">
            <Icon icon="tabler:hash" aria-hidden="true" />
            <span class="kx-cut">{{ bl.to_section_title || bl.to_section_slug }}</span>
          </span>
          <p v-if="bl.context_snippet" class="wkr-bl-snippet">{{ bl.context_snippet }}</p>
        </button>
      </div>
      <p v-else class="wkr-quiet">No pages link here yet.</p>
    </section>

    <!-- 4. Links to (outgoing) -->
    <section v-if="connections.outgoing.length" class="wkr-sec">
      <div class="wkr-sec-h">
        <span>Links to</span>
        <span class="wkr-count">{{ connections.outgoing.length }}</span>
      </div>
      <div class="wkr-outlinks">
        <button
          v-for="ol in connections.outgoing"
          :key="ol.id"
          type="button"
          class="wkr-out-pill"
          @mouseenter="prefetchTarget(ol.page_id)"
          @click="emit('open-page', { pageId: ol.page_id, sectionSlug: ol.to_section_slug || undefined })"
        >
          <Icon :icon="ol.to_section_slug ? 'tabler:hash' : 'tabler:file-text'" aria-hidden="true" />
          <span class="kx-cut">
            {{ ol.page_title }}<template v-if="ol.to_section_title || ol.to_section_slug"> · {{ ol.to_section_title || ol.to_section_slug }}</template>
          </span>
        </button>
      </div>
    </section>

    <!-- 5. Semantic Topics -->
    <section v-if="displayTopics.length" class="wkr-sec">
      <div class="wkr-sec-h">Topics</div>
      <div class="wkr-topics">
        <button
          v-for="t in displayTopics"
          :key="t.id"
          type="button"
          class="wkr-topic-chip"
          @click="emit('select-topic', t.id)"
        >
          <Icon icon="tabler:topology-star-3" aria-hidden="true" />
          <span class="kx-cut">{{ t.label }}</span>
        </button>
      </div>
    </section>
  </div>
</template>
