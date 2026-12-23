<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, ref } from 'vue'
import { Icon } from '@iconify/vue'
import type { WikiPageNode, WikiTopSection, WikiTopicRef } from '../types'
import { relativeTime } from '../docMeta'
import { IconButton, KbButton, SearchField, StatusPill } from '../shared'

// Editable Wiki Home landing page: clean handbook overview, pinned pages,
// most connected sections (with 1-click Jump to Section & View in Graph),
// and recently updated pages table — 100% platform theme inherited.
const props = defineProps<{
  title: string
  description: string
  homePage: WikiPageNode | null
  pages: WikiPageNode[]
  topics: WikiTopicRef[]
  topSections: WikiTopSection[]
  totalLinks: number
  activeTopicId: string
  canWrite: boolean
  creatingPage: boolean
}>()

const emit = defineEmits<{
  (e: 'open-page', payload: { pageId: string; sectionSlug?: string }): void
  (e: 'create-page'): void
  (e: 'upload'): void
  (e: 'open-graph', focusNodeId?: string): void
  (e: 'clear-topic'): void
  (e: 'open-quick-search'): void
  (e: 'open-mobile-nav'): void
  (e: 'delete-page', page: WikiPageNode): void
}>()

const filter = ref('')

const activeTopic = computed(() =>
  props.activeTopicId ? props.topics.find((t) => t.id === props.activeTopicId) || null : null,
)

const scopedPages = computed(() => {
  let list = props.pages
  if (props.activeTopicId) {
    list = list.filter((p) => (p.topics || []).some((t) => t.id === props.activeTopicId))
  }
  const q = filter.value.trim().toLowerCase()
  if (q) {
    list = list.filter((p) =>
      (p.title || '').toLowerCase().includes(q)
      || (p.excerpt || '').toLowerCase().includes(q)
      || (p.headings || []).some((h) => h.title.toLowerCase().includes(q)),
    )
  }
  return list
})

const pinnedPages = computed(() => {
  const pinned = scopedPages.value.filter((p) => p.pinned || p.is_home)
  if (pinned.length > 0) return pinned.slice(0, 6)
  return scopedPages.value.slice(0, 4)
})

const recentPages = computed(() =>
  [...scopedPages.value].sort((a, b) => {
    const ta = a.updated_at || a.created_at || ''
    const tb = b.updated_at || b.created_at || ''
    return tb.localeCompare(ta)
  }),
)
</script>

<template>
  <div class="doc-shell wkh-shell">
    <!-- Top bar matching KickSide 56px action rhythm -->
    <div class="doc-bar">
      <IconButton
        class="doc-phone"
        icon="tabler:menu-2"
        label="Pages"
        @click="emit('open-mobile-nav')"
      />
      <div class="wkh-bar-title">
        <h2 class="doc-bar-title kx-cut">{{ activeTopic ? activeTopic.label : (title || 'Wiki') }}</h2>
        <button
          v-if="activeTopic"
          type="button"
          class="wkh-topic-clear"
          title="Clear topic filter"
          @click="emit('clear-topic')"
        >
          <Icon icon="tabler:x" aria-hidden="true" />
          <span>All pages</span>
        </button>
      </div>
      <span class="doc-grow" />

      <button
        type="button"
        class="wkh-cmdk-btn doc-wide"
        aria-label="Quick search"
        @click="emit('open-quick-search')"
      >
        <Icon icon="tabler:search" aria-hidden="true" />
        <span>Search pages &amp; sections…</span>
        <kbd>⌘K</kbd>
      </button>

      <slot name="view-switch" />

      <IconButton
        v-if="canWrite"
        icon="tabler:upload"
        label="Upload document"
        @click="emit('upload')"
      />
      <KbButton
        v-if="canWrite"
        variant="primary"
        icon="tabler:plus"
        :loading="creatingPage"
        :disabled="creatingPage"
        @click="emit('create-page')"
      >New page</KbButton>
    </div>

    <div class="wkh-scroll">
      <!-- Editable Wiki Home hero -->
      <section v-if="!activeTopic" class="wkh-hero">
        <div class="wkh-hero-main">
          <div class="wkh-hero-eyebrow">
            <Icon icon="tabler:book-2" aria-hidden="true" />
            <span>{{ pages.length }} {{ pages.length === 1 ? 'page' : 'pages' }}</span>
            <span class="wkh-dot" aria-hidden="true">·</span>
            <span>{{ totalLinks }} section {{ totalLinks === 1 ? 'link' : 'links' }}</span>
            <template v-if="topics.length">
              <span class="wkh-dot" aria-hidden="true">·</span>
              <span>{{ topics.length }} {{ topics.length === 1 ? 'topic' : 'topics' }}</span>
            </template>
          </div>
          <h1 class="wkh-hero-title">{{ homePage?.title || title || 'Team Handbook' }}</h1>
          <p class="wkh-hero-desc">
            {{ homePage?.excerpt || description || 'Living pages, linked sections, and team knowledge — edit any page collaboratively or inspect how sections connect in the Wiki Graph.' }}
          </p>
        </div>

        <div class="wkh-hero-acts">
          <KbButton
            v-if="homePage"
            variant="soft"
            icon="tabler:pencil"
            @click="emit('open-page', { pageId: homePage.id })"
          >Edit home</KbButton>
          <KbButton
            variant="ghost"
            icon="tabler:topology-star-3"
            @click="emit('open-graph')"
          >Explore graph</KbButton>
        </div>
      </section>

      <p v-else-if="activeTopic.description" class="wkh-topic-desc">
        {{ activeTopic.description }}
      </p>

      <!-- Pinned / Key pages -->
      <section v-if="pinnedPages.length" class="wkh-block">
        <div class="wkh-block-h">
          <Icon icon="tabler:pin" aria-hidden="true" />
          <h3>{{ activeTopic ? 'Pages in topic' : 'Pinned pages' }}</h3>
        </div>
        <div class="wkh-cards">
          <button
            v-for="p in pinnedPages"
            :key="p.id"
            type="button"
            class="wkh-card"
            @click="emit('open-page', { pageId: p.id })"
          >
            <div class="wkh-card-top">
              <span class="wkh-card-ic">
                <Icon :icon="p.icon || (p.is_home ? 'tabler:home' : 'tabler:file-text')" aria-hidden="true" />
              </span>
              <span v-if="(p.incoming_links || 0) > 0" class="wkh-card-links">
                <Icon icon="tabler:link" aria-hidden="true" />
                {{ p.incoming_links }}
              </span>
              <Icon icon="tabler:arrow-up-right" class="wkh-card-go" aria-hidden="true" />
            </div>
            <span class="wkh-card-title kx-cut">{{ p.title }}</span>
            <span v-if="p.excerpt" class="wkh-card-excerpt">{{ p.excerpt }}</span>
            <div class="wkh-card-meta">
              <span v-if="p.headings?.length">{{ p.headings.length }} {{ p.headings.length === 1 ? 'section' : 'sections' }}</span>
              <span v-if="p.updated_at || p.created_at">{{ relativeTime(p.updated_at || p.created_at) }}</span>
            </div>
          </button>
        </div>
      </section>

      <!-- Most Connected Sections (showcasing Wiki's unique section-level graph!) -->
      <section v-if="topSections.length && !activeTopic" class="wkh-block">
        <div class="wkh-block-h">
          <Icon icon="tabler:hash" aria-hidden="true" />
          <h3>Most connected sections</h3>
          <button type="button" class="wkh-link-more" @click="emit('open-graph')">
            <span>Inspect in Graph</span>
            <Icon icon="tabler:arrow-right" aria-hidden="true" />
          </button>
        </div>
        <div class="wkh-sections">
          <div
            v-for="s in topSections"
            :key="`${s.page_id}#${s.section_slug}`"
            class="wkh-sec-card"
          >
            <button
              type="button"
              class="wkh-sec-main"
              @click="emit('open-page', { pageId: s.page_id, sectionSlug: s.section_slug })"
            >
              <span class="wkh-sec-chip">
                <Icon icon="tabler:hash" aria-hidden="true" />
                <span class="kx-cut">{{ s.section_title }}</span>
              </span>
              <span class="wkh-sec-page kx-cut">{{ s.page_title }}</span>
            </button>
            <div class="wkh-sec-right">
              <span class="wkh-sec-count">{{ s.link_count }} {{ s.link_count === 1 ? 'link' : 'links' }}</span>
              <IconButton
                icon="tabler:topology-star-3"
                label="View section in graph"
                size="sm"
                @click="emit('open-graph', `sec:${s.page_id}#${s.section_slug}`)"
              />
            </div>
          </div>
        </div>
      </section>

      <!-- All / Recently Updated pages table -->
      <section class="wkh-block">
        <div class="wkh-block-h wkh-table-head">
          <Icon icon="tabler:clock" aria-hidden="true" />
          <h3>Recently updated</h3>
          <SearchField
            v-model="filter"
            class="wkh-inline-filter"
            placeholder="Filter pages…"
          />
        </div>

        <div v-if="recentPages.length" class="wkh-table">
          <div class="doc-row doc-row-head wkh-row">
            <span />
            <span>Page</span>
            <span class="doc-wide">Last change by</span>
            <span class="doc-wide">Links</span>
            <span class="doc-right">Changed</span>
          </div>

          <div
            v-for="p in recentPages"
            :key="p.id"
            class="doc-row doc-row-clickable wkh-row"
            data-testid="wiki-home-page-row"
            @click="emit('open-page', { pageId: p.id })"
          >
            <Icon :icon="p.icon || (p.is_home ? 'tabler:home' : 'tabler:file-text')" class="doc-row-icon" aria-hidden="true" />
            <div class="doc-row-name">
              <span class="kx-cut">{{ p.title }}</span>
              <StatusPill v-if="(p.active_editors || 0) > 0" severity="success" dot>
                {{ p.active_editors }} editing
              </StatusPill>
              <StatusPill v-if="(p.pending_suggestions || 0) > 0" severity="info">
                {{ p.pending_suggestions }} new
              </StatusPill>
            </div>
            <span class="doc-quiet doc-wide doc-row-by kx-cut">
              <Icon v-if="p.last_editor_kind === 'agent'" icon="tabler:robot" aria-hidden="true" />
              <span class="kx-cut">{{ p.last_editor_name || '—' }}</span>
            </span>
            <span class="doc-quiet doc-wide wkh-row-links">
              <template v-if="(p.incoming_links || 0) + (p.outgoing_links || 0) > 0">
                <Icon icon="tabler:link" aria-hidden="true" />
                {{ (p.incoming_links || 0) + (p.outgoing_links || 0) }}
              </template>
              <template v-else>—</template>
            </span>
            <span class="doc-quiet doc-right">{{ relativeTime(p.updated_at || p.created_at) }}</span>
          </div>
        </div>

        <p v-else class="wkh-empty">No pages match your filter.</p>
      </section>
    </div>
  </div>
</template>
