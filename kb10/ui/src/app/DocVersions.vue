<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { ref, computed, watch } from 'vue'
import { Icon } from '@iconify/vue'
import { api, host } from '@wippy-fe/proxy'
import { KbButton } from './shared'
import { fullDate, relativeTime } from './docMeta'
import { diffLines, sanitizeMarkdown } from './markdownSanitize'

export interface VersionSummary {
  version: number
  title: string
  content_hash: string
  author_id?: string | null
  author_kind?: string
  byte_size?: number
  created_at?: string
}

interface VersionSnapshot extends VersionSummary {
  content: string
  content_type?: string
}

const props = defineProps<{
  kbId: string
  nodeId: string
  currentVersion: number
  currentContent: string
  canWrite: boolean
}>()

const emit = defineEmits<{
  (e: 'restored', doc: { id: string; title: string; content: string; version: number }): void
}>()

const loading = ref(false)
const loadingSnapshot = ref(false)
const restoring = ref(false)
const error = ref('')
const versions = ref<VersionSummary[]>([])
const selectedVersion = ref<number | null>(null)
const snapshot = ref<VersionSnapshot | null>(null)
const viewMode = ref<'snapshot' | 'diff'>('snapshot')

const isOlderVersion = computed(() =>
  selectedVersion.value !== null && selectedVersion.value !== props.currentVersion,
)

const lineDiff = computed(() => {
  if (!snapshot.value) return []
  return diffLines(snapshot.value.content, props.currentContent)
})

const safeSnapshotContent = computed(() =>
  snapshot.value ? sanitizeMarkdown(snapshot.value.content) : '',
)

async function loadList() {
  if (!props.kbId || !props.nodeId) return
  loading.value = true
  error.value = ''
  try {
    const { data } = await api.get(`/api/v1/kb10/${props.kbId}/documents/${props.nodeId}/versions?limit=50`)
    if (!data?.success) throw new Error(data?.error || 'Could not load version history')
    versions.value = Array.isArray(data.versions) ? data.versions : []
    if (versions.value.length && selectedVersion.value === null) {
      await selectVersion(versions.value[0].version)
    }
  } catch (e: any) {
    error.value = e?.response?.data?.error || e?.message || 'Could not load version history'
    if (e?.response?.status === 401) host.handleError('auth-expired', e)
  } finally {
    loading.value = false
  }
}

async function selectVersion(v: number) {
  selectedVersion.value = v
  loadingSnapshot.value = true
  error.value = ''
  try {
    const { data } = await api.get(`/api/v1/kb10/${props.kbId}/documents/${props.nodeId}/versions?version=${v}`)
    if (!data?.success || !data.version) throw new Error(data?.error || `Could not load v${v}`)
    snapshot.value = data.version as VersionSnapshot
  } catch (e: any) {
    error.value = e?.response?.data?.error || e?.message || `Could not load v${v}`
  } finally {
    loadingSnapshot.value = false
  }
}

async function restoreSelected() {
  if (!props.canWrite || selectedVersion.value === null || restoring.value) return
  restoring.value = true
  error.value = ''
  try {
    const { data } = await api.post(`/api/v1/kb10/${props.kbId}/documents/${props.nodeId}/restore`, {
      version: selectedVersion.value,
      expected_version: props.currentVersion,
    })
    if (!data?.success || !data.document) throw new Error(data?.error || 'Could not restore version')
    emit('restored', {
      id: data.document.id,
      title: data.document.title || '',
      content: data.document.content || '',
      version: Number(data.document.version || props.currentVersion + 1),
    })
    await loadList()
  } catch (e: any) {
    error.value = e?.response?.data?.error || e?.message || 'Could not restore version'
  } finally {
    restoring.value = false
  }
}

function authorIcon(kind?: string): string {
  if (kind === 'agent') return 'tabler:robot'
  if (kind === 'restore') return 'tabler:history'
  return 'tabler:user'
}

watch(() => [props.kbId, props.nodeId, props.currentVersion], () => {
  selectedVersion.value = null
  snapshot.value = null
  loadList()
}, { immediate: true })
</script>

<template>
  <div class="dv">
    <div v-if="loading" class="dr-skel"><div v-for="i in 4" :key="i" class="dr-skel-line" /></div>
    <div v-else-if="error" class="dr-state err"><Icon icon="tabler:alert-circle" aria-hidden="true" /> {{ error }}</div>
    <div v-else-if="!versions.length" class="dr-state">
      <Icon icon="tabler:history" aria-hidden="true" />
      No saved versions yet. Edit and save this document to start version history.
    </div>

    <div v-else class="dv-grid">
      <nav class="dv-list" aria-label="Version history">
        <button
          v-for="v in versions"
          :key="v.version"
          type="button"
          class="dv-item"
          :class="{ on: selectedVersion === v.version }"
          @click="selectVersion(v.version)"
        >
          <Icon :icon="authorIcon(v.author_kind)" class="dv-item-ic" aria-hidden="true" />
          <span class="dv-item-main">
            <span class="dv-item-top">
              <strong>v{{ v.version }}</strong>
              <span v-if="v.version === currentVersion" class="dv-current">Current</span>
              <span v-if="v.created_at" class="dv-time" :title="fullDate(v.created_at)">{{ relativeTime(v.created_at) }}</span>
            </span>
            <span class="dv-item-sub">{{ v.title || 'Untitled' }}</span>
            <span class="dv-item-meta">
              <span>{{ v.author_kind || 'human' }}</span>
              <span v-if="v.byte_size">{{ v.byte_size.toLocaleString() }} B</span>
              <span v-if="v.content_hash" class="mono">{{ v.content_hash.slice(0, 7) }}</span>
            </span>
          </span>
        </button>
      </nav>

      <div class="dv-pane">
        <div v-if="loadingSnapshot" class="dr-skel"><div v-for="i in 4" :key="i" class="dr-skel-line" /></div>
        <template v-else-if="snapshot">
          <header class="dv-pane-head">
            <div>
              <h3 class="dv-pane-title">v{{ snapshot.version }} — {{ snapshot.title || 'Untitled' }}</h3>
              <span v-if="snapshot.created_at" class="dv-pane-sub">{{ fullDate(snapshot.created_at) }}</span>
            </div>
            <div class="dv-pane-actions">
              <div class="de-mode-switch" role="tablist" aria-label="Version view">
                <button type="button" class="de-mode-btn" :class="{ on: viewMode === 'snapshot' }" role="tab" :aria-selected="viewMode === 'snapshot'" @click="viewMode = 'snapshot'">Snapshot</button>
                <button type="button" class="de-mode-btn" :class="{ on: viewMode === 'diff' }" role="tab" :aria-selected="viewMode === 'diff'" @click="viewMode = 'diff'">Diff vs current</button>
              </div>
              <KbButton
                v-if="canWrite && isOlderVersion"
                size="sm"
                variant="primary"
                :disabled="restoring"
                @click="restoreSelected"
              >
                <Icon :icon="restoring ? 'tabler:loader-2' : 'tabler:history'" :class="restoring && 'spin'" aria-hidden="true" />
                {{ restoring ? 'Restoring…' : `Restore v${snapshot.version}` }}
              </KbButton>
            </div>
          </header>

          <div v-if="viewMode === 'snapshot'" class="dv-snapshot">
            <wc-resource-view class="dr-rv" :content-type="snapshot.content_type || 'text/markdown'" :source="safeSnapshotContent" />
          </div>
          <div v-else class="dv-diff" aria-label="Diff against current version">
            <div
              v-for="(line, idx) in lineDiff"
              :key="idx"
              class="dv-diff-line"
              :class="line.kind"
            >
              <span class="dv-diff-sig" aria-hidden="true">{{ line.kind === 'add' ? '+' : line.kind === 'del' ? '−' : ' ' }}</span>
              <span class="dv-diff-text">{{ line.text || ' ' }}</span>
            </div>
          </div>
        </template>
      </div>
    </div>
  </div>
</template>
