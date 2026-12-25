<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import {
  authLabel,
  fetchCatalog,
  filterCatalogServers,
  serverMonogram,
  type CatalogCategory,
  type CatalogServer,
} from '../catalog'

const props = defineProps<{
  servers?: CatalogServer[]
  categories?: CatalogCategory[]
}>()

const emit = defineEmits<{
  choose: [server: CatalogServer]
  custom: []
}>()

function pick(server: CatalogServer) {
  emit('choose', server)
}

const loadedServers = ref<CatalogServer[]>(props.servers ?? [])
const loadedCategories = ref<CatalogCategory[]>(props.categories ?? [])
const loading = ref(!props.servers)
const error = ref('')
const query = ref('')
const activeCategory = ref('all')

const tabs = computed(() => [
  { id: 'all', label: 'All' },
  { id: 'recommended', label: 'Recommended' },
  ...loadedCategories.value,
])

const filtered = computed(() =>
  filterCatalogServers(loadedServers.value, {
    query: query.value,
    category: activeCategory.value,
  }),
)

async function load() {
  if (props.servers) {
    loadedServers.value = props.servers
    loadedCategories.value = props.categories ?? []
    loading.value = false
    error.value = ''
    return
  }
  loading.value = true
  error.value = ''
  try {
    const res = await fetchCatalog()
    loadedServers.value = res.servers
    loadedCategories.value = res.categories
  } catch (e) {
    error.value = e instanceof Error ? e.message : String(e)
  } finally {
    loading.value = false
  }
}

onMounted(() => { void load() })
</script>

<template>
  <div class="mcp server-catalog" aria-label="Remote MCP server catalog">
    <div class="catalog-top">
      <div>
        <div class="section-title">Choose a remote MCP server</div>
        <small class="catalog-sub">Curated Streamable HTTP endpoints with verified authentication, or add any custom server.</small>
      </div>
      <button type="button" class="custom-link" @click="emit('custom')">Custom server</button>
    </div>

    <div class="search catalog-search">
      <span aria-hidden="true">⌕</span>
      <input
        v-model="query"
        type="search"
        autocomplete="off"
        placeholder="Search servers, categories, or tags…"
        aria-label="Search MCP server catalog"
      />
      <button v-if="query" type="button" class="clear-search" aria-label="Clear search" @click="query = ''">×</button>
    </div>

    <div class="category-strip" role="tablist" aria-label="Server categories">
      <button
        v-for="tab in tabs"
        :key="tab.id"
        type="button"
        role="tab"
        class="cat-pill"
        :class="{ active: activeCategory === tab.id }"
        :aria-selected="activeCategory === tab.id"
        @click="activeCategory = tab.id"
      >{{ tab.label }}</button>
    </div>

    <div v-if="loading" class="server-grid" aria-busy="true" aria-label="Loading server catalog">
      <div v-for="n in 6" :key="n" class="server-card skeleton-card"></div>
    </div>

    <div v-else-if="error" class="feedback error" role="alert">
      <span>!</span>
      <div>
        <strong>Catalog unavailable</strong>
        <small>{{ error }}</small>
        <div class="error-actions">
          <button type="button" class="inline-btn" @click="load">Retry</button>
          <button type="button" class="inline-btn" @click="emit('custom')">Connect custom server</button>
        </div>
      </div>
    </div>

    <div v-else-if="filtered.length === 0" class="empty connection-empty">
      <strong>No matching servers</strong>
      <small>Try another search or category, or connect any Streamable HTTP endpoint manually.</small>
      <button type="button" class="custom-link" @click="emit('custom')">Add custom MCP server</button>
    </div>

    <div v-else class="server-grid">
      <button
        v-for="server in filtered"
        :key="server.id"
        type="button"
        class="server-card"
        :data-cat="server.category"
        @click="pick(server)"
      >
        <div class="server-card-head">
          <span class="server-avatar" :data-cat="server.category" aria-hidden="true">{{ serverMonogram(server.name) }}</span>
          <span class="server-title-wrap">
            <strong>
              {{ server.name }}
              <span v-if="server.verified" class="verified-mark" title="Verified official endpoint" aria-label="Verified">✓</span>
            </strong>
            <span class="server-badges">
              <span class="meta-pill">{{ authLabel(server.auth_type) }}</span>
              <span v-if="server.regions?.length" class="meta-pill subtle">{{ server.regions.map(r => r.id.toUpperCase()).join(' / ') }}</span>
            </span>
          </span>
        </div>
        <small class="server-desc" :title="server.description">{{ server.description }}</small>
      </button>
    </div>

    <div class="catalog-foot">
      <small class="footnote">{{ filtered.length }} of {{ loadedServers.length }} servers</small>
      <button type="button" class="secondary-btn" @click="emit('custom')">Connect a custom MCP server →</button>
    </div>
  </div>
</template>
