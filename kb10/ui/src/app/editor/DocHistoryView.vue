<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { ref, computed, watch } from 'vue'
import { Icon } from '@iconify/vue'
import { api } from '@wippy-fe/proxy'
import { IconButton, KbButton } from '../shared'
import { relativeTime } from '../docMeta'
import { renderVisualDiffHtml } from './inlineDiff'

// Visual History View matching documents-proto/shots/history-{1440,390}-{light,dark}.png:
//   - .bar: Back | Document title | Restore button
//   - .work.has-side: 720px formatted prose with word-level <del>/<ins> inline diff
//     beside a 300px right-hand version timeline (.side.versions).

export interface VersionSummary {
  id: string
  version: number
  title: string
  author_kind: string
  actor_id?: string | null
  created_at: string
  base_version?: number | null
  metadata?: Record<string, any>
}

export interface VersionSnapshot extends VersionSummary {
  content: string
  content_type: string
}

const props = defineProps<{
  kbId: string
  nodeId: string
  title: string
  currentContent: string
  currentVersion: number
  canWrite: boolean
}>()
const emit = defineEmits<{
  (e: 'back'): void
  (e: 'restored', doc: { version: number; title: string; content: string }): void
}>()

const loading = ref(false)
const restoring = ref(false)
const error = ref('')
const versions = ref<VersionSummary[]>([])
const selectedVersion = ref<number>(0)
const snapshots = ref<Record<number, VersionSnapshot>>({})

const latestVersionNum = computed(() => versions.value[0]?.version ?? props.currentVersion)
const isCurrentSelected = computed(() => selectedVersion.value === latestVersionNum.value)

function authorLabel(v: VersionSummary): string {
  if (v.author_kind === 'agent') return 'Agent'
  if (v.author_kind === 'import' || v.author_kind === 'seed') return 'Import'
  if (v.actor_id && v.actor_id.length < 32) return v.actor_id
  return 'Editor'
}

function authorIcon(v: VersionSummary): string {
  if (v.author_kind === 'agent') return 'tabler:robot'
  if (v.author_kind === 'import' || v.author_kind === 'seed') return 'tabler:file-import'
  return 'tabler:user'
}

function versionSummaryLine(v: VersionSummary): string {
  if (v.metadata?.restored_from_version) {
    return `Restored version v${v.metadata.restored_from_version}`
  }
  if (v.author_kind === 'seed' || v.author_kind === 'import') {
    return v.title || 'Imported document'
  }
  if (v.version === 1) return 'Created document'
  return `Updated document (v${v.version})`
}

async function fetchSnapshot(ver: number): Promise<VersionSnapshot | null> {
  if (snapshots.value[ver]) return snapshots.value[ver]
  try {
    const { data } = await api.get(
      `/api/v1/kb10/${encodeURIComponent(props.kbId)}/documents/${encodeURIComponent(props.nodeId)}/versions?version=${ver}`,
    )
    if (data?.success && data.version) {
      snapshots.value = { ...snapshots.value, [ver]: data.version as VersionSnapshot }
      return data.version as VersionSnapshot
    }
  } catch {
    // Handled gracefully below.
  }
  return null
}

async function loadVersions() {
  if (!props.kbId || !props.nodeId) return
  loading.value = true
  error.value = ''
  try {
    const { data } = await api.get(
      `/api/v1/kb10/${encodeURIComponent(props.kbId)}/documents/${encodeURIComponent(props.nodeId)}/versions?limit=50`,
    )
    if (!data?.success) throw new Error(data?.error || 'Could not load version history')
    versions.value = (data.versions || []) as VersionSummary[]
    if (versions.value.length > 0) {
      await selectVersion(versions.value[0].version)
    }
  } catch (e: any) {
    error.value = e?.response?.data?.error || e?.message || 'Could not load version history'
  } finally {
    loading.value = false
  }
}

async function selectVersion(ver: number) {
  selectedVersion.value = ver
  const idx = versions.value.findIndex((v) => v.version === ver)
  const prevVer = idx >= 0 && idx + 1 < versions.value.length ? versions.value[idx + 1].version : null
  await Promise.all([
    fetchSnapshot(ver),
    prevVer ? fetchSnapshot(prevVer) : Promise.resolve(null),
  ])
}

const diffHtml = computed(() => {
  const snap = snapshots.value[selectedVersion.value]
  if (!snap) {
    return renderVisualDiffHtml(props.currentContent, props.currentContent)
  }
  const idx = versions.value.findIndex((v) => v.version === selectedVersion.value)
  const prevSummary = idx >= 0 && idx + 1 < versions.value.length ? versions.value[idx + 1] : null
  const prevSnap = prevSummary ? snapshots.value[prevSummary.version] : null
  if (prevSnap) {
    // Show what changed in this version relative to the immediately preceding version.
    return renderVisualDiffHtml(prevSnap.content, snap.content)
  }
  return renderVisualDiffHtml(snap.content, snap.content)
})

async function doRestore() {
  if (!props.canWrite || restoring.value || !selectedVersion.value || isCurrentSelected.value) return
  restoring.value = true
  error.value = ''
  try {
    const { data } = await api.post(
      `/api/v1/kb10/${encodeURIComponent(props.kbId)}/documents/${encodeURIComponent(props.nodeId)}/restore`,
      {
        target_version: selectedVersion.value,
        expected_version: latestVersionNum.value,
      },
    )
    if (!data?.success || !data.document) throw new Error(data?.error || 'Could not restore version')
    emit('restored', {
      version: Number(data.document.version),
      title: String(data.document.title || props.title),
      content: String(data.document.content || ''),
    })
  } catch (e: any) {
    error.value = e?.response?.data?.error || e?.message || 'Could not restore version'
  } finally {
    restoring.value = false
  }
}

watch(() => [props.kbId, props.nodeId], () => { void loadVersions() }, { immediate: true })
</script>

<template>
  <div class="doc-shell">
    <div class="doc-bar">
      <IconButton icon="tabler:arrow-left" label="Back to editor" @click="emit('back')" />
      <h2 class="doc-bar-title kx-cut">{{ title || 'Document' }}</h2>
      <span class="doc-grow" />
      <KbButton
        v-if="canWrite && versions.length > 0"
        icon="tabler:restore"
        small
        :loading="restoring"
        :disabled="restoring || isCurrentSelected"
        @click="doRestore"
      >
        Restore
      </KbButton>
    </div>

    <div v-if="error" class="doc-alert err" role="alert">
      <Icon icon="tabler:alert-circle" aria-hidden="true" />
      <span>{{ error }}</span>
    </div>

    <div class="doc-work has-side">
      <article class="doc-prose" aria-label="Version diff">
        <div v-if="loading && !versions.length" class="doc-quiet">Loading version history…</div>
        <div v-else-if="!versions.length" class="doc-quiet">
          No saved versions yet. Edits automatically record version history.
        </div>
        <!-- eslint-disable-next-line vue/no-v-html -->
        <div v-else class="doc-diff-body" v-html="diffHtml" />
      </article>

      <aside class="doc-side doc-versions" aria-label="Versions">
        <button
          v-for="v in versions"
          :key="v.id"
          type="button"
          class="doc-ver"
          :class="{ on: v.version === selectedVersion }"
          @click="selectVersion(v.version)"
        >
          <Icon :icon="authorIcon(v)" aria-hidden="true" />
          <span class="kx-cut"><b>{{ authorLabel(v) }}</b></span>
          <span class="doc-quiet">{{ v.version === latestVersionNum ? 'Current' : relativeTime(v.created_at) }}</span>
          <span class="doc-ver-what doc-quiet kx-cut">{{ versionSummaryLine(v) }}</span>
        </button>
      </aside>
    </div>
  </div>
</template>
