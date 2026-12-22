<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { ref, computed, watch, onMounted, onBeforeUnmount } from 'vue'
import { Icon } from '@iconify/vue'
import { api, host } from '@wippy-fe/proxy'
import { IconButton, KbButton } from './shared'
import { sanitizeMarkdown, isSafeLinkUrl } from './markdownSanitize'

export interface SavedDocument {
  id: string
  title: string
  content: string
  version: number
  content_type?: string
  updated_at?: string
}

const props = defineProps<{
  kbId: string
  nodeId: string
  initialTitle: string
  initialContent: string
  initialVersion: number
  contentType?: string
}>()

const emit = defineEmits<{
  (e: 'saved', doc: SavedDocument): void
  (e: 'cancel'): void
}>()

const title = ref(props.initialTitle)
const draft = ref(props.initialContent)
const expectedVersion = ref(props.initialVersion)
const mode = ref<'write' | 'split' | 'preview'>('write')
const saving = ref(false)
const error = ref('')
const statusNote = ref('')
const conflict = ref<{ currentVersion?: number; message: string } | null>(null)
const liveStatus = ref<'idle' | 'connected' | 'offline'>('idle')
const textareaRef = ref<HTMLTextAreaElement | null>(null)

const isDirty = computed(() =>
  title.value !== props.initialTitle || draft.value !== props.initialContent,
)
const wordCount = computed(() => {
  const t = draft.value.trim()
  return t ? t.split(/\s+/).length : 0
})
const sanitizedPreview = computed(() => sanitizeMarkdown(draft.value))

watch(() => props.nodeId, () => {
  title.value = props.initialTitle
  draft.value = props.initialContent
  expectedVersion.value = props.initialVersion
  conflict.value = null
  error.value = ''
  statusNote.value = ''
})

// Join the per-document live actor room on editor mount if available; degrade
// cleanly to direct CAS saves if live collaboration isn't enabled on this host.
async function joinLiveRoom() {
  if (!props.kbId || !props.nodeId) return
  try {
    const { data } = await api.post(`/api/v1/kb10/${props.kbId}/documents/${props.nodeId}/live/join`, {})
    if (data?.success) {
      liveStatus.value = 'connected'
      if (typeof data.settled_version === 'number' && data.settled_version > expectedVersion.value) {
        expectedVersion.value = data.settled_version
      }
    } else {
      liveStatus.value = 'offline'
    }
  } catch {
    liveStatus.value = 'offline'
  }
}

async function leaveLiveRoom() {
  if (liveStatus.value !== 'connected' || !props.kbId || !props.nodeId) return
  try {
    await api.post(`/api/v1/kb10/${props.kbId}/documents/${props.nodeId}/live/leave`, {})
  } catch {
    // Best-effort leave on unmount; room auto-exits on idle.
  }
}

function applyFormat(kind: string) {
  const el = textareaRef.value
  const src = draft.value
  const start = el ? el.selectionStart : src.length
  const end = el ? el.selectionEnd : src.length
  const selected = src.slice(start, end)

  let insert = ''
  let cursorOffset = 0
  switch (kind) {
    case 'h1': insert = `# ${selected || 'Heading'}`; cursorOffset = insert.length; break
    case 'h2': insert = `## ${selected || 'Section'}`; cursorOffset = insert.length; break
    case 'bold': insert = `**${selected || 'bold text'}**`; cursorOffset = insert.length - 2; break
    case 'italic': insert = `*${selected || 'italic text'}*`; cursorOffset = insert.length - 1; break
    case 'code': insert = `\`${selected || 'code'}\``; cursorOffset = insert.length - 1; break
    case 'link': {
      const label = selected || 'link text'
      const href = 'https://example.com'
      insert = isSafeLinkUrl(href) ? `[${label}](${href})` : label
      cursorOffset = insert.length - 1
      break
    }
    case 'ul': insert = selected ? selected.split('\n').map(l => `- ${l}`).join('\n') : '- List item'; cursorOffset = insert.length; break
    case 'ol': insert = selected ? selected.split('\n').map((l, i) => `${i + 1}. ${l}`).join('\n') : '1. First item'; cursorOffset = insert.length; break
    case 'check': insert = selected ? selected.split('\n').map(l => `- [ ] ${l}`).join('\n') : '- [ ] Action item'; cursorOffset = insert.length; break
    case 'quote': insert = selected ? selected.split('\n').map(l => `> ${l}`).join('\n') : '> Quoted note'; cursorOffset = insert.length; break
    case 'table': insert = '| Column | Value |\n| --- | --- |\n| Item | Detail |'; cursorOffset = insert.length; break
    case 'codeblock': insert = `\`\`\`\n${selected || 'code'}\n\`\`\``; cursorOffset = insert.length - 4; break
    default: return
  }

  draft.value = src.slice(0, start) + insert + src.slice(end)
  requestAnimationFrame(() => {
    if (!textareaRef.value) return
    textareaRef.value.focus()
    const pos = start + cursorOffset
    textareaRef.value.setSelectionRange(pos, pos)
  })
}

async function save(forceVersion?: number) {
  if (saving.value) return
  const cleanTitle = title.value.trim()
  if (!cleanTitle) {
    error.value = 'Document title is required.'
    return
  }
  saving.value = true
  error.value = ''
  statusNote.value = ''
  conflict.value = null
  const cleanContent = sanitizeMarkdown(draft.value)
  const sendVersion = forceVersion !== undefined ? forceVersion : expectedVersion.value

  try {
    const { data } = await api.put(`/api/v1/kb10/${props.kbId}/documents/${props.nodeId}`, {
      title: cleanTitle,
      content: cleanContent,
      expected_version: sendVersion,
    })
    if (!data?.success || !data.document) {
      throw new Error(data?.error || 'Could not save document')
    }
    const saved: SavedDocument = {
      id: data.document.id,
      title: data.document.title || cleanTitle,
      content: data.document.content ?? cleanContent,
      version: Number(data.document.version ?? sendVersion + 1),
      content_type: data.document.content_type || props.contentType,
      updated_at: data.document.updated_at,
    }
    expectedVersion.value = saved.version
    draft.value = saved.content
    title.value = saved.title
    statusNote.value = `Saved v${saved.version} — indexing changed sections…`
    emit('saved', saved)
  } catch (e: any) {
    const status = e?.response?.status
    const payload = e?.response?.data
    if (status === 409) {
      conflict.value = {
        currentVersion: typeof payload?.current_version === 'number' ? payload.current_version : undefined,
        message: payload?.error || 'This document was updated by another user or agent while you were editing.',
      }
      return
    }
    error.value = payload?.error || e?.message || 'Could not save document'
    if (status === 401) host.handleError('auth-expired', e)
  } finally {
    saving.value = false
  }
}

async function reloadLatest() {
  saving.value = true
  error.value = ''
  try {
    const { data } = await api.get(`/api/v1/kb10/${props.kbId}/documents/${props.nodeId}`)
    if (!data?.success || !data.document) throw new Error(data?.error || 'Could not load latest version')
    title.value = data.document.title || title.value
    draft.value = String(data.document.content || '')
    expectedVersion.value = Number(data.document.version || 0)
    conflict.value = null
    statusNote.value = `Loaded latest v${expectedVersion.value}.`
  } catch (e: any) {
    error.value = e?.response?.data?.error || e?.message || 'Could not load latest version'
  } finally {
    saving.value = false
  }
}

async function overwriteAsNewVersion() {
  try {
    const { data } = await api.get(`/api/v1/kb10/${props.kbId}/documents/${props.nodeId}`)
    const latest = Number(data?.document?.version ?? conflict.value?.currentVersion ?? expectedVersion.value)
    await save(latest)
  } catch (e: any) {
    error.value = e?.response?.data?.error || e?.message || 'Could not resolve conflict'
  }
}

function onKeydown(e: KeyboardEvent) {
  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 's') {
    e.preventDefault()
    save()
  }
}

const toolbarItems = [
  { id: 'h1', icon: 'tabler:h-1', label: 'Heading 1' },
  { id: 'h2', icon: 'tabler:h-2', label: 'Heading 2' },
  { id: 'bold', icon: 'tabler:bold', label: 'Bold' },
  { id: 'italic', icon: 'tabler:italic', label: 'Italic' },
  { id: 'code', icon: 'tabler:code', label: 'Inline code' },
  { id: 'link', icon: 'tabler:link', label: 'Link' },
  { id: 'ul', icon: 'tabler:list', label: 'Bullet list' },
  { id: 'ol', icon: 'tabler:list-numbers', label: 'Numbered list' },
  { id: 'check', icon: 'tabler:checkbox', label: 'Checklist' },
  { id: 'quote', icon: 'tabler:blockquote', label: 'Quote' },
  { id: 'table', icon: 'tabler:table', label: 'Table' },
  { id: 'codeblock', icon: 'tabler:file-code', label: 'Code block' },
] as const

onMounted(() => {
  window.addEventListener('keydown', onKeydown)
  joinLiveRoom()
})
onBeforeUnmount(() => {
  window.removeEventListener('keydown', onKeydown)
  leaveLiveRoom()
})
</script>

<template>
  <section class="de" aria-label="Document editor">
    <div class="de-top">
      <input
        v-model="title"
        type="text"
        class="de-title"
        aria-label="Document title"
        placeholder="Untitled document"
        maxlength="240"
      />
      <div class="de-top-meta">
        <span class="de-pill" :class="liveStatus">
          <span class="de-dot" aria-hidden="true" />
          {{ liveStatus === 'connected' ? 'Live room' : 'Versioned' }}
        </span>
        <span v-if="expectedVersion > 0" class="dr-chip">v{{ expectedVersion }}</span>
        <span class="de-words">{{ wordCount.toLocaleString() }} words</span>
      </div>
    </div>

    <div v-if="conflict" class="de-conflict" role="alert">
      <div class="de-conflict-head">
        <Icon icon="tabler:git-merge" aria-hidden="true" />
        <strong>Version conflict detected</strong>
      </div>
      <p class="de-conflict-body">{{ conflict.message }}</p>
      <div class="de-conflict-actions">
        <KbButton size="sm" @click="reloadLatest">Reload latest</KbButton>
        <KbButton size="sm" variant="primary" :disabled="saving" @click="overwriteAsNewVersion">Save mine as new version</KbButton>
      </div>
    </div>

    <div v-if="error" class="de-alert err" role="alert">
      <Icon icon="tabler:alert-circle" aria-hidden="true" />
      <span>{{ error }}</span>
    </div>
    <div v-if="statusNote" class="de-alert ok" role="status">
      <Icon icon="tabler:circle-check" aria-hidden="true" />
      <span>{{ statusNote }}</span>
    </div>

    <div class="de-toolbar" role="toolbar" aria-label="Formatting">
      <div class="de-toolbar-group">
        <IconButton
          v-for="item in toolbarItems"
          :key="item.id"
          :icon="item.icon"
          :label="item.label"
          size="sm"
          @click="applyFormat(item.id)"
        />
      </div>
      <div class="de-mode-switch" role="tablist" aria-label="Editor layout">
        <button type="button" class="de-mode-btn" :class="{ on: mode === 'write' }" role="tab" :aria-selected="mode === 'write'" @click="mode = 'write'">Write</button>
        <button type="button" class="de-mode-btn" :class="{ on: mode === 'split' }" role="tab" :aria-selected="mode === 'split'" @click="mode = 'split'">Split</button>
        <button type="button" class="de-mode-btn" :class="{ on: mode === 'preview' }" role="tab" :aria-selected="mode === 'preview'" @click="mode = 'preview'">Preview</button>
      </div>
    </div>

    <div class="de-surface" :class="mode">
      <textarea
        v-if="mode !== 'preview'"
        ref="textareaRef"
        v-model="draft"
        class="de-input"
        aria-label="Document content"
        placeholder="Write Markdown content…"
        spellcheck="true"
      />
      <div v-if="mode !== 'write'" class="de-preview" aria-label="Document preview">
        <wc-resource-view class="dr-rv" content-type="text/markdown" :source="sanitizedPreview" />
      </div>
    </div>

    <footer class="de-foot">
      <span class="de-hint">
        <Icon icon="tabler:sparkles" aria-hidden="true" />
        Only modified sections are re-embedded on save.
      </span>
      <div class="de-foot-actions">
        <KbButton size="sm" :disabled="saving" @click="emit('cancel')">Cancel</KbButton>
        <KbButton
          size="sm"
          variant="primary"
          :disabled="saving || !title.trim()"
          @click="save()"
        >
          <Icon :icon="saving ? 'tabler:loader-2' : 'tabler:device-floppy'" :class="saving && 'spin'" aria-hidden="true" />
          {{ saving ? 'Saving…' : isDirty ? 'Save changes' : 'Save' }}
        </KbButton>
      </div>
    </footer>
  </section>
</template>
