<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { ref, computed, defineAsyncComponent, onMounted, onBeforeUnmount, watch } from 'vue'
import { Icon } from '@iconify/vue'
import { api, loadByTagName } from '@wippy-fe/proxy'
import { useProps, useEvents } from '@wippy-fe/webcomponent-vue'
import { type BrowseNode, type LibraryFolder, nodeLabel } from './types'
import { docIcon, relativeTime } from './docMeta'
import { useKbBrowse, type DocumentScope } from './useKbBrowse'
import { useKbAccess } from './useKbAccess'
import {
  KbShell, RailHeader, RailItem, IconButton, KbButton, SearchField,
  StatusPill, KbNotice, KbDrawer, KbConfirm, KbSearch,
} from './shared'
import NodeMenu, { type KbMenuItem } from './NodeMenu.vue'
import EmptyState from './EmptyState.vue'
import AddPanel from './AddPanel.vue'

// Lazy-load the Tiptap 3.35 + Yjs collaborative editor chunk on first document open
// so the Library folder table boots fast and keeps idle memory minimal.
const TiptapDocWorkspace = defineAsyncComponent(() => import('./editor/TiptapDocWorkspace.vue'))

interface P { config?: { kb_id?: string; route?: string } | null }
interface E { navigate: string }
const props = useProps<P>()
const emit = useEvents<E>()
const kbId = computed(() => props.value.config?.kb_id || '')
const routeParam = computed(() => props.value.config?.route || '')

let routedId = ''
let applyingRoute = false
let routeRequest = 0

const scope = ref<DocumentScope>('documents')
const activeFolderId = ref('')
const folders = ref<LibraryFolder[]>([])
const newFolderOpen = ref(false)
const newFolderName = ref('')
const folderBusy = ref(false)
const folderError = ref('')
const actionError = ref('')
const routeError = ref('')
const mobileFoldersOpen = ref(false)
const creatingDoc = ref(false)

function apiErrorMessage(error: unknown, fallback: string): string {
  const err = error as { response?: { data?: { error?: string } }; message?: string } | null
  return err?.response?.data?.error || err?.message || fallback
}

const {
  loading, notice, indexingNotice, indexingRetrying, documents, deleting, scopeCounts,
  scheduleRefresh, remove, findDoc, page, pageSize, total, hasPrev, hasNext, next, prev,
} = useKbBrowse(() => kbId.value, {
  includeIndexing: true,
  scope: () => scope.value,
  folderId: () => activeFolderId.value,
})

const { canWrite, error: accessError } = useKbAccess(() => kbId.value)

async function loadFolders() {
  const id = kbId.value
  if (!id) {
    folders.value = []
    folderError.value = ''
    return
  }
  folderError.value = ''
  try {
    const { data } = await api.get(`/api/v1/kb10/${encodeURIComponent(id)}/folders`)
    if (id !== kbId.value) return
    if (!data?.success || !Array.isArray(data.folders)) {
      throw new Error(data?.error || 'Could not load folders')
    }
    folders.value = data.folders as LibraryFolder[]
  } catch (error) {
    if (id !== kbId.value) return
    folderError.value = apiErrorMessage(error, 'Could not load folders')
  }
}

async function createFolder() {
  const id = kbId.value
  const name = newFolderName.value.trim()
  if (!id || !name || folderBusy.value) return
  folderBusy.value = true
  actionError.value = ''
  try {
    const { data } = await api.post(`/api/v1/kb10/${encodeURIComponent(id)}/folders`, {
      name,
      parent_id: activeFolderId.value || undefined,
    })
    if (id !== kbId.value) return
    if (!data?.success || !data.folder) {
      throw new Error(data?.error || 'Could not create folder')
    }
    newFolderName.value = ''
    newFolderOpen.value = false
    await loadFolders()
  } catch (error) {
    if (id !== kbId.value) return
    actionError.value = apiErrorMessage(error, 'Could not create folder')
  } finally {
    folderBusy.value = false
  }
}

async function deleteFolder(folder: LibraryFolder) {
  const id = kbId.value
  if (!id) return
  actionError.value = ''
  try {
    const { data } = await api.delete(`/api/v1/kb10/${encodeURIComponent(id)}/folders/${encodeURIComponent(folder.id)}`)
    if (id !== kbId.value) return
    if (!data?.success) {
      throw new Error(data?.error || 'Could not delete folder')
    }
    if (activeFolderId.value === folder.id) activeFolderId.value = ''
    await loadFolders()
    scheduleRefresh()
  } catch (error) {
    if (id !== kbId.value) return
    actionError.value = apiErrorMessage(error, 'Could not delete folder')
  }
}

const activeFolder = computed(() => folders.value.find((f) => f.id === activeFolderId.value) || null)
const childFolders = computed(() => {
  if (scope.value !== 'documents') return []
  return folders.value.filter((f) => (f.parent_id || '') === activeFolderId.value)
})

const viewTitle = computed(() => {
  if (scope.value === 'templates') return 'Templates'
  if (scope.value === 'trash') return 'Trash'
  if (scope.value === 'failures') return 'Indexing failures'
  return activeFolder.value ? activeFolder.value.name : 'All documents'
})

const q = ref('')
const filtered = computed(() => {
  const s = q.value.trim().toLowerCase()
  return s ? documents.value.filter((n) => nodeLabel(n).toLowerCase().includes(s)) : documents.value
})

const rangeStart = computed(() => (total.value === 0 ? 0 : page.value * pageSize.value + 1))
const rangeEnd = computed(() => Math.min((page.value + 1) * pageSize.value, total.value))

const selectedId = ref('')
const linkedDocument = ref<BrowseNode | null>(null)
const selected = computed(() => {
  if (!selectedId.value || deleting.value[selectedId.value]) return null
  return findDoc(selectedId.value) || (linkedDocument.value?.id === selectedId.value ? linkedDocument.value : null)
})

const addOpen = ref(false)
const searchOpen = ref(false)
const confirmTarget = ref<BrowseNode | null>(null)
const confirmBusy = computed(() => !!confirmTarget.value && !!deleting.value[confirmTarget.value.id])
const retryNotice = ref('')
const retrying = ref<Record<string, boolean>>({})
const moveTarget = ref<BrowseNode | null>(null)

// Row overflow menu (···)
const rowMenu = ref<{ open: boolean; x: number; y: number; node: BrowseNode | null; folder: LibraryFolder | null }>({
  open: false, x: 0, y: 0, node: null, folder: null,
})

const rowMenuItems = computed<KbMenuItem[]>(() => {
  if (rowMenu.value.folder) {
    const items: KbMenuItem[] = [{ id: 'open-folder', label: 'Open folder', icon: 'tabler:folder-open' }]
    if (canWrite.value) {
      items.push({ id: 'delete-folder', label: 'Delete folder', icon: 'tabler:trash', danger: true })
    }
    return items
  }
  const n = rowMenu.value.node
  if (!n) return []
  const items: KbMenuItem[] = [{ id: 'open', label: 'Open', icon: 'tabler:arrow-right' }]
  if (canWrite.value) {
    items.push({ id: 'sep1', divider: true })
    if (folders.value.length > 0 && !n.trashed_at) {
      items.push({ id: 'move', label: 'Move to folder…', icon: 'tabler:folder-symlink' })
    }
    if (!n.trashed_at) {
      items.push({
        id: 'template',
        label: n.is_template ? 'Remove from templates' : 'Save as template',
        icon: 'tabler:template',
      })
    }
    items.push({ id: 'sep2', divider: true })
    if (n.trashed_at) {
      items.push({ id: 'restore-trash', label: 'Restore from Trash', icon: 'tabler:restore' })
      items.push({ id: 'delete', label: 'Delete permanently', icon: 'tabler:trash', danger: true })
    } else {
      items.push({ id: 'trash', label: 'Move to Trash', icon: 'tabler:trash', danger: true })
      items.push({ id: 'delete', label: 'Delete permanently', icon: 'tabler:trash-x', danger: true })
    }
  }
  return items
})

function openNodeMenu(e: MouseEvent | undefined, node: BrowseNode) {
  const el = e?.currentTarget as HTMLElement | null | undefined
  const r = el?.getBoundingClientRect()
  rowMenu.value = { open: true, x: r ? r.right : (e?.clientX ?? 240), y: r ? r.bottom + 4 : (e?.clientY ?? 140), node, folder: null }
}

function openFolderMenu(e: MouseEvent | undefined, folder: LibraryFolder) {
  const el = e?.currentTarget as HTMLElement | null | undefined
  const r = el?.getBoundingClientRect()
  rowMenu.value = { open: true, x: r ? r.right : (e?.clientX ?? 240), y: r ? r.bottom + 4 : (e?.clientY ?? 140), node: null, folder }
}

async function patchDocOrg(node: BrowseNode, patch: Record<string, any>) {
  const id = kbId.value
  if (!id) return
  actionError.value = ''
  try {
    const { data } = await api.patch(
      `/api/v1/kb10/${encodeURIComponent(id)}/documents/${encodeURIComponent(node.id)}/org`,
      patch,
    )
    if (id !== kbId.value) return
    if (!data?.success) {
      throw new Error(data?.error || 'Could not update document')
    }
    moveTarget.value = null
    await loadFolders()
    scheduleRefresh()
  } catch (error) {
    if (id !== kbId.value) return
    actionError.value = apiErrorMessage(error, 'Could not update document')
  }
}

async function onRowMenuPick(actionId: string) {
  if (rowMenu.value.folder) {
    const f = rowMenu.value.folder
    if (actionId === 'open-folder') selectFolder(f.id)
    else if (actionId === 'delete-folder') await deleteFolder(f)
    return
  }
  const n = rowMenu.value.node
  if (!n) return
  if (actionId === 'open') openDocument(n)
  else if (actionId === 'move') moveTarget.value = n
  else if (actionId === 'template') await patchDocOrg(n, { is_template: !n.is_template })
  else if (actionId === 'trash') await patchDocOrg(n, { trash: true })
  else if (actionId === 'restore-trash') await patchDocOrg(n, { restore: true })
  else if (actionId === 'delete') askRemove(n)
}

async function createBlankDocument(templateId?: string) {
  const id = kbId.value
  if (!id || !canWrite.value || creatingDoc.value) return
  creatingDoc.value = true
  actionError.value = ''
  try {
    const { data } = await api.post(`/api/v1/kb10/${encodeURIComponent(id)}/documents`, {
      title: 'Untitled document',
      content: '# Untitled document\n\n',
      folder_id: scope.value === 'documents' && activeFolderId.value ? activeFolderId.value : undefined,
      is_template: scope.value === 'templates',
      template_id: templateId,
    })
    if (id !== kbId.value) return
    if (!data?.success || !data.document) {
      throw new Error(data?.error || 'Could not create document')
    }
    const created: BrowseNode = {
      id: data.document.id,
      node_type: 'document',
      content_type: data.document.content_type || 'text/markdown',
      content: data.document.content || '',
      metadata: data.document.metadata || { title: data.document.title },
      folder_id: data.document.folder_id || null,
      is_template: !!data.document.is_template,
    }
    linkedDocument.value = created
    openDocument(created)
    await loadFolders()
    scheduleRefresh()
  } catch (error) {
    if (id !== kbId.value) return
    actionError.value = apiErrorMessage(error, 'Could not create document')
  } finally {
    creatingDoc.value = false
  }
}

async function retrySource(node: BrowseNode) {
  const id = kbId.value
  const eventId = node.retry_source_event_id
  if (!id || !eventId || retrying.value[eventId]) return
  retrying.value[eventId] = true
  retryNotice.value = ''
  try {
    const { data } = await api.post(`/api/v1/knowledge/${encodeURIComponent(id)}/retry-source`, {
      node_id: node.id, failed_event_id: eventId,
    })
    if (id !== kbId.value) return
    if (!data?.success) throw new Error(data?.error || 'Could not retry indexing')
    retryNotice.value = 'Indexing retry requested.'
    scheduleRefresh()
  } catch (error: any) {
    if (id !== kbId.value) return
    retryNotice.value = error?.response?.data?.error || error?.message || 'Could not retry indexing'
  } finally {
    if (id === kbId.value) delete retrying.value[eventId]
  }
}

function openDocument(n: BrowseNode) {
  if (deleting.value[n.id]) return
  searchOpen.value = false
  routeError.value = ''
  const changed = selectedId.value !== n.id
  selectedId.value = n.id
  if (changed && !applyingRoute) {
    routedId = n.id
    emit('navigate', n.id)
  }
}

function closeDocument() {
  selectedId.value = ''
  linkedDocument.value = null
  routeError.value = ''
  if (routedId) {
    routedId = ''
    emit('navigate', '')
  }
  void loadFolders()
  scheduleRefresh()
}

function selectById(id: string) {
  const n = findDoc(id)
  if (n) { openDocument(n); searchOpen.value = false }
}

function selectScope(nextScope: DocumentScope) {
  routeRequest++
  searchOpen.value = false
  retryNotice.value = ''
  actionError.value = ''
  routeError.value = ''
  selectedId.value = ''
  linkedDocument.value = null
  mobileFoldersOpen.value = false
  q.value = ''
  activeFolderId.value = ''
  scope.value = nextScope
  if (routedId) { routedId = ''; emit('navigate', '') }
}

function selectFolder(folderId: string) {
  routeRequest++
  searchOpen.value = false
  retryNotice.value = ''
  actionError.value = ''
  routeError.value = ''
  selectedId.value = ''
  linkedDocument.value = null
  mobileFoldersOpen.value = false
  q.value = ''
  scope.value = 'documents'
  activeFolderId.value = folderId
  if (routedId) { routedId = ''; emit('navigate', '') }
}

function askRemove(n: BrowseNode) { confirmTarget.value = n }
async function doRemove() {
  const n = confirmTarget.value
  if (!n) return
  const ok = await remove(n)
  if (ok) {
    if (selectedId.value === n.id) selectedId.value = ''
    if (linkedDocument.value?.id === n.id) linkedDocument.value = null
    if (routedId === n.id) {
      routeRequest++
      routedId = ''
      emit('navigate', '')
    }
    confirmTarget.value = null
    await loadFolders()
  }
}

function editorDisplay(n: BrowseNode): { name: string; isAgent: boolean } {
  if (n.last_editor_kind === 'agent') {
    return { name: n.last_editor_name || 'Agent', isAgent: true }
  }
  if (n.last_editor_name) {
    return { name: n.last_editor_name, isAgent: false }
  }
  const src = n.metadata?.source
  if (src === 'editor') return { name: 'Edited', isAgent: false }
  return { name: 'Imported', isAgent: false }
}

function onKeydown(e: KeyboardEvent) {
  if (e.key === 'Escape' && searchOpen.value) searchOpen.value = false
}

onMounted(() => {
  window.addEventListener('keydown', onKeydown)
  loadByTagName('wc-resource-view', { timeoutMs: 10000 }).catch(() => {})
})
onBeforeUnmount(() => {
  routeRequest++
  window.removeEventListener('keydown', onKeydown)
})

watch(kbId, () => {
  selectedId.value = ''
  linkedDocument.value = null
  activeFolderId.value = ''
  retryNotice.value = ''
  folderError.value = ''
  actionError.value = ''
  routeError.value = ''
  retrying.value = {}
  void loadFolders()
}, { immediate: true })

watch([kbId, routeParam], async ([id, route]) => {
  routedId = route
  const request = ++routeRequest
  routeError.value = ''
  if (linkedDocument.value?.id !== route) linkedDocument.value = null
  if (!id || !route || route === selectedId.value) return
  let target = findDoc(route)
  if (!target) {
    try {
      const { data } = await api.get(`/api/v1/kb10/${encodeURIComponent(id)}/browse?node_id=${encodeURIComponent(route)}`)
      if (request !== routeRequest || id !== kbId.value) return
      if (!data?.success) {
        routeError.value = data?.error || 'Could not load linked document'
        return
      }
      if (data?.node?.node_type !== 'document' || data.node.parent_id) {
        routeError.value = 'Linked document could not be found'
        return
      }
      target = data.node as BrowseNode
    } catch (error) {
      if (request !== routeRequest || id !== kbId.value) return
      routeError.value = apiErrorMessage(error, 'Could not load linked document')
      return
    }
  }
  if (target.metadata?.status === 'failed') scope.value = 'failures'
  linkedDocument.value = findDoc(target.id) ? null : target
  applyingRoute = true
  try { openDocument(target) } finally { applyingRoute = false }
}, { immediate: true })
</script>

<template>
  <div class="kb-page kd">
    <KbNotice v-if="accessError" class="kd-notice">{{ accessError }}</KbNotice>
    <KbNotice v-if="notice" class="kd-notice">{{ notice }}</KbNotice>
    <KbNotice v-if="folderError" class="kd-notice" tone="error" role="alert">{{ folderError }}</KbNotice>
    <KbNotice v-if="actionError" class="kd-notice" tone="error" role="alert">{{ actionError }}</KbNotice>
    <KbNotice v-if="routeError" class="kd-notice" tone="error" role="alert">{{ routeError }}</KbNotice>
    <KbNotice v-if="indexingNotice" class="kd-notice" role="status">{{ indexingNotice }}</KbNotice>
    <KbNotice v-if="indexingNotice && indexingRetrying" class="kd-notice" role="status">Work is delayed and will retry automatically.</KbNotice>
    <KbNotice v-if="retryNotice" class="kd-notice" role="status">{{ retryNotice }}</KbNotice>

    <KbShell>
      <template #rail>
        <RailHeader title="Folders" :count="total">
          <template #actions>
            <IconButton
              v-if="canWrite"
              icon="tabler:folder-plus"
              label="New folder"
              size="sm"
              :active="newFolderOpen"
              @click="newFolderOpen = !newFolderOpen"
            />
          </template>
        </RailHeader>

        <form v-if="newFolderOpen && canWrite" class="kd-new-folder" @submit.prevent="createFolder">
          <input
            v-model="newFolderName"
            class="kd-new-folder-input"
            type="text"
            placeholder="Folder name…"
            aria-label="New folder name"
            autofocus
          />
          <IconButton icon="tabler:check" label="Create folder" size="sm" :disabled="!newFolderName.trim() || folderBusy" @click="createFolder" />
          <IconButton icon="tabler:x" label="Cancel" size="sm" @click="newFolderOpen = false; newFolderName = ''" />
        </form>

        <div class="kx-rail-body">
          <nav class="kx-rail-nav" aria-label="Library folders">
            <RailItem
              label="All documents"
              icon="tabler:files"
              :active="scope === 'documents' && !activeFolderId"
              @select="selectScope('documents')"
            />
            <RailItem
              v-for="f in folders"
              :key="f.id"
              :label="f.name"
              :icon="activeFolderId === f.id && scope === 'documents' ? 'tabler:folder-open' : 'tabler:folder'"
              :active="scope === 'documents' && activeFolderId === f.id"
              :count="f.document_count"
              @select="selectFolder(f.id)"
            />
            <RailItem
              label="Templates"
              icon="tabler:template"
              :active="scope === 'templates'"
              :count="scopeCounts.templates"
              @select="selectScope('templates')"
            />
            <RailItem
              label="Trash"
              icon="tabler:trash"
              :active="scope === 'trash'"
              :count="scopeCounts.trash"
              @select="selectScope('trash')"
            />
            <RailItem
              label="Indexing failures"
              icon="tabler:alert-triangle"
              :active="scope === 'failures'"
              @select="selectScope('failures')"
            />
          </nav>
        </div>
      </template>

      <!-- Main content: Search panel, OR direct Tiptap 3 visual document editor, OR Library table -->
      <div v-if="searchOpen" class="kx-main-scroll kd-main">
        <KbSearch
          :kb-id="kbId"
          layout="panel"
          ask
          @open="(h) => h.parent_id && selectById(h.parent_id)"
          @close="searchOpen = false"
        />
      </div>

      <div v-else-if="selected && selected.metadata?.status === 'failed'" class="doc-shell">
        <div class="doc-bar">
          <IconButton icon="tabler:arrow-left" :label="`Back to ${viewTitle}`" @click="closeDocument" />
          <h2 class="doc-bar-title kx-cut">{{ nodeLabel(selected) }}</h2>
          <span class="doc-grow" />
          <KbButton
            v-if="selected.retry_source_event_id"
            small
            icon="tabler:refresh"
            :loading="!!retrying[selected.retry_source_event_id]"
            @click="retrySource(selected)"
          >Retry indexing</KbButton>
        </div>
        <div class="doc-prose">
          <div class="doc-alert err" role="status">
            <Icon icon="tabler:alert-circle" aria-hidden="true" />
            <span>Indexing failed: {{ selected.metadata?.error || 'This document could not be read.' }}</span>
          </div>
        </div>
      </div>

      <TiptapDocWorkspace
        v-else-if="selected"
        :key="selected.id"
        :kb-id="kbId"
        :node="selected"
        :can-write="canWrite"
        :back-label="`Back to ${viewTitle}`"
        :folders="folders"
        @back="closeDocument"
        @updated="scheduleRefresh()"
        @org-changed="loadFolders(); scheduleRefresh()"
        @delete-permanent="askRemove"
      />

      <div v-else class="doc-shell">
        <!-- 56px folder action bar matching documents-proto/src/App.vue -->
        <div class="doc-bar">
          <button type="button" class="doc-phone-folder" @click="mobileFoldersOpen = true">
            <Icon icon="tabler:folder-open" aria-hidden="true" />
            <span>{{ viewTitle }}</span>
            <span class="doc-tools-caret" aria-hidden="true" />
          </button>
          <h2 class="doc-bar-title doc-wide">{{ viewTitle }}</h2>
          <span class="doc-grow" />
          <div class="doc-wide doc-bar-search">
            <SearchField
              v-model="q"
              placeholder="Search in this library"
              @keydown.enter.prevent="q.trim() ? (searchOpen = true) : undefined"
            />
          </div>
          <span class="doc-phone">
            <IconButton icon="tabler:search" label="Search" @click="searchOpen = true" />
          </span>
          <span v-if="canWrite" class="doc-wide">
            <KbButton variant="ghost" icon="tabler:upload" small @click="addOpen = true">Upload</KbButton>
          </span>
          <KbButton
            v-if="canWrite && scope !== 'trash' && scope !== 'failures'"
            icon="tabler:plus"
            small
            :loading="creatingDoc"
            :disabled="creatingDoc"
            @click="createBlankDocument()"
          >New</KbButton>
        </div>

        <!-- 44px Library table matching documents-proto/src/App.vue -->
        <div class="doc-list" role="table" :aria-label="`Documents in ${viewTitle}`">
          <div class="doc-row doc-row-head" role="row">
            <span />
            <span>Name</span>
            <span class="doc-wide">Last change by</span>
            <span class="doc-right">Changed</span>
            <span />
          </div>

          <div v-if="loading && !documents.length && !childFolders.length" class="kd-list-skel">
            <div v-for="i in 6" :key="i" class="kd-skel-row" />
          </div>

          <!-- Subfolder rows -->
          <div
            v-for="f in childFolders"
            :key="'folder-' + f.id"
            class="doc-row doc-row-clickable"
            role="row"
            @click="selectFolder(f.id)"
          >
            <Icon icon="tabler:folder" class="doc-row-icon folder" aria-hidden="true" />
            <span class="doc-row-name"><span class="kx-cut">{{ f.name }}</span></span>
            <span class="doc-wide doc-quiet kx-cut">{{ f.document_count || 0 }} {{ (f.document_count || 0) === 1 ? 'document' : 'documents' }}</span>
            <span class="doc-right doc-quiet" />
            <span @click.stop="openFolderMenu($event, f)">
              <IconButton icon="tabler:dots" :label="'More for ' + f.name" size="sm" />
            </span>
          </div>

          <!-- Document rows -->
          <div
            v-for="n in filtered"
            :key="n.id"
            class="doc-row doc-row-clickable"
            :class="{ 'is-deleting': !!deleting[n.id] }"
            role="row"
            @click="openDocument(n)"
          >
            <Icon :icon="docIcon(n)" class="doc-row-icon" aria-hidden="true" />
            <span class="doc-row-name">
              <span class="kx-cut">{{ nodeLabel(n) }}</span>
              <span
                v-if="typeof n.metadata?.relative_path === 'string' && n.metadata.relative_path"
                class="doc-row-path kx-cut"
                :title="n.metadata.relative_path"
              >{{ n.metadata.relative_path }}</span>
              <StatusPill v-if="(n.active_editors || 0) > 0" severity="success">{{ n.active_editors }} editing</StatusPill>
              <StatusPill v-if="(n.pending_suggestions || 0) > 0" severity="info">{{ n.pending_suggestions }} new</StatusPill>
              <StatusPill v-if="n.metadata?.status === 'failed'" severity="danger">Not readable</StatusPill>
            </span>
            <span class="doc-wide doc-quiet kx-cut doc-row-by">
              <Icon v-if="editorDisplay(n).isAgent" icon="tabler:robot" aria-hidden="true" />{{ editorDisplay(n).name }}
            </span>
            <span class="doc-right doc-quiet">{{ relativeTime(n.updated_at || n.created_at) }}</span>
            <span class="doc-row-acts" @click.stop>
              <IconButton
                v-if="n.retry_source_event_id"
                icon="tabler:refresh"
                :label="`Retry indexing ${nodeLabel(n)}`"
                size="sm"
                :spin="!!retrying[n.retry_source_event_id]"
                :disabled="!!retrying[n.retry_source_event_id] || !!deleting[n.id]"
                @click="retrySource(n)"
              />
              <span @click.stop="openNodeMenu($event, n)">
                <IconButton
                  icon="tabler:dots"
                  :label="`More for ${nodeLabel(n)}`"
                  size="sm"
                  :disabled="!!deleting[n.id]"
                />
              </span>
            </span>
          </div>

          <EmptyState
            v-if="!loading && !notice && !routeError && !filtered.length && !childFolders.length"
            class="kd-empty"
            :icon="scope === 'trash' ? 'tabler:trash' : scope === 'templates' ? 'tabler:template' : 'tabler:files'"
            :title="scope === 'failures' ? 'No indexing failures' : scope === 'trash' ? 'Trash is empty' : scope === 'templates' ? 'No templates yet' : (indexingNotice ? 'Documents appear here after indexing.' : 'No documents yet.')"
            :hint="scope === 'documents' && canWrite ? 'Create a new visual document or upload files to build this library.' : ''"
            tone="muted"
          />
        </div>

        <div v-if="total > pageSize" class="kd-pager">
          <IconButton icon="tabler:chevron-left" label="Previous page" size="sm" :disabled="!hasPrev" @click="prev" />
          <span class="kd-pager-label">{{ rangeStart }}–{{ rangeEnd }} of {{ total }}</span>
          <IconButton icon="tabler:chevron-right" label="Next page" size="sm" :disabled="!hasNext" @click="next" />
        </div>
      </div>
    </KbShell>

    <NodeMenu
      :open="rowMenu.open"
      :x="rowMenu.x"
      :y="rowMenu.y"
      :items="rowMenuItems"
      @pick="onRowMenuPick"
      @close="rowMenu.open = false"
    />

    <KbDrawer v-if="canWrite" :open="addOpen" title="Upload to library" icon="tabler:upload" @close="addOpen = false">
      <AddPanel :kb-id="kbId" noun="document" @changed="closePanel => { if (closePanel) addOpen = false; scheduleRefresh() }" />
    </KbDrawer>

    <KbDrawer :open="mobileFoldersOpen" title="Folders" icon="tabler:folder" @close="mobileFoldersOpen = false">
      <nav class="kx-rail-nav" aria-label="Folders">
        <RailItem label="All documents" icon="tabler:files" :active="scope === 'documents' && !activeFolderId" @select="selectScope('documents')" />
        <RailItem v-for="f in folders" :key="f.id" :label="f.name" icon="tabler:folder" :active="scope === 'documents' && activeFolderId === f.id" :count="f.document_count" @select="selectFolder(f.id)" />
        <RailItem label="Templates" icon="tabler:template" :active="scope === 'templates'" :count="scopeCounts.templates" @select="selectScope('templates')" />
        <RailItem label="Trash" icon="tabler:trash" :active="scope === 'trash'" :count="scopeCounts.trash" @select="selectScope('trash')" />
        <RailItem label="Indexing failures" icon="tabler:alert-triangle" :active="scope === 'failures'" @select="selectScope('failures')" />
      </nav>
    </KbDrawer>

    <KbDrawer :open="!!moveTarget" title="Move to folder" icon="tabler:folder-symlink" @close="moveTarget = null">
      <div v-if="moveTarget" class="doc-move-list">
        <button type="button" class="kx-rail-item" :class="{ on: !moveTarget.folder_id }" @click="patchDocOrg(moveTarget, { folder_id: '' })">
          <Icon icon="tabler:files" aria-hidden="true" /><span>No folder (Library root)</span>
        </button>
        <button v-for="f in folders" :key="f.id" type="button" class="kx-rail-item" :class="{ on: moveTarget.folder_id === f.id }" @click="patchDocOrg(moveTarget, { folder_id: f.id })">
          <Icon icon="tabler:folder" aria-hidden="true" /><span class="kx-cut">{{ f.name }}</span>
        </button>
      </div>
    </KbDrawer>

    <KbConfirm
      v-if="canWrite"
      :open="!!confirmTarget"
      danger
      icon="tabler:trash"
      title="Delete document"
      :subtitle="confirmTarget ? nodeLabel(confirmTarget) : ''"
      confirm-label="Delete"
      :busy="confirmBusy"
      @cancel="confirmTarget = null"
      @confirm="doRemove"
    >
      Remove <strong>{{ confirmTarget ? nodeLabel(confirmTarget) : '' }}</strong> permanently from this library? It and its indexed chunks are deleted; the change applies once indexing catches up.
    </KbConfirm>
  </div>
</template>
