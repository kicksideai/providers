<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { ref, shallowRef, computed, watch, onBeforeUnmount } from 'vue'
import { Icon } from '@iconify/vue'
import type { Editor as CoreEditor } from '@tiptap/core'
import { Editor, EditorContent } from '@tiptap/vue-3'
import Collaboration from '@tiptap/extension-collaboration'
import CollaborationCaret from '@tiptap/extension-collaboration-caret'
import { api } from '@wippy-fe/proxy'
import {
  type BrowseNode,
  type LibraryFolder,
  type DocumentSuggestion,
  type DocumentComment,
  type WikiHeading,
  type WikiLinkTarget,
  type WikiPageNode,
  nodeLabel,
  isRawRenderable,
  uploadIdOf,
} from '../types'
import { relativeTime } from '../docMeta'
import { IconButton, KbButton, KbDrawer, OriginalOverlay, StatusPill } from '../shared'
import NodeMenu, { type KbMenuItem } from '../NodeMenu.vue'
import { createExtensions, LARGE_DOC_READONLY_BYTES, toMarkdown, YJS_FIELD } from './convert'
import { extractDocHeadings, type DocHeadingAnchor } from './wikiLink'
import { useCollabDoc } from './useCollabDoc'
import { renderSuggestionSnippetHtml } from './inlineDiff'
import { fetchDocumentBundle, invalidateDocument, setCachedDocument } from '../wiki/wikiCache'
import TiptapToolbar from './TiptapToolbar.vue'
import SlashMenu, { type SlashItem } from './SlashMenu.vue'
import WikiLinkMenu from './WikiLinkMenu.vue'
import DocHistoryView from './DocHistoryView.vue'

// Direct Tiptap 3.35 visual editor workspace matching documents-proto/shots/edit-*.png
// and shots/wiki-*.png. Shared by both Library documents and Wiki pages.

export interface WikiTopicPill {
  id: string
  label: string
}

const props = withDefaults(defineProps<{
  kbId: string
  node: BrowseNode
  canWrite: boolean
  active?: boolean
  kbDeleted?: boolean
  backLabel?: string
  showBack?: boolean
  folders?: LibraryFolder[]
  topics?: WikiTopicPill[]
  userName?: string
  libraryOrg?: boolean
  relativePath?: string
  wikiMode?: boolean
  wikiPages?: WikiPageNode[]
  scrollToSection?: string
  breadcrumbs?: { id: string; title: string }[]
  hasRightRail?: boolean
  showMobileNav?: boolean
}>(), {
  active: true,
  kbDeleted: false,
  backLabel: 'Back',
  showBack: true,
  folders: () => [],
  topics: () => [],
  userName: 'You',
  libraryOrg: true,
  relativePath: '',
  wikiMode: false,
  wikiPages: () => [],
  scrollToSection: '',
  breadcrumbs: () => [],
  hasRightRail: false,
  showMobileNav: false,
})

const emit = defineEmits<{
  (e: 'back'): void
  (e: 'updated'): void
  (e: 'org-changed'): void
  (e: 'delete-permanent', node: BrowseNode): void
  (e: 'select-topic', topicId: string): void
  (e: 'open-wiki-link', payload: { nodeId: string; sectionSlug?: string }): void
  (e: 'headings-change', headings: WikiHeading[]): void
  (e: 'active-heading', slug: string): void
  (e: 'create-subpage'): void
  (e: 'open-crumb', pageId: string): void
  (e: 'open-mobile-nav'): void
}>()

const loading = ref(true)
const error = ref('')
const title = ref(nodeLabel(props.node))
const rawContent = ref(props.node.content || '')
const contentType = ref(props.node.content_type || 'text/markdown')
const metadata = ref<Record<string, any>>(props.node.metadata || {})
const version = ref(Number(props.node.metadata?.version) || 0)
const isTemplate = ref(!!props.node.is_template)
const trashedAt = ref<string | null>(props.node.trashed_at || null)
const folderId = ref<string | null>(props.node.folder_id || null)

const historyOpen = ref(false)
const origOpen = ref(false)
const infoDrawer = ref<'' | 'summary' | 'chunks' | 'move'>('')
const infoError = ref('')
const summaryText = ref('')
const chunks = ref<{ id: string; content: string; prefix: string }[]>([])

const suggestions = ref<DocumentSuggestion[]>([])
const comments = ref<DocumentComment[]>([])
const commentOpen = ref(false)
const commentDraft = ref('')
const commentBusy = ref(false)
const resolvingSuggestion = ref<Record<string, boolean>>({})

const SPREADSHEET_MIMES = new Set([
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-excel',
  'application/vnd.oasis.opendocument.spreadsheet',
  'text/csv',
])

const originalMime = computed(() => String(metadata.value?.original_mime_type || metadata.value?.source_mime || ''))
const hasOriginal = computed(() => {
  const mime = originalMime.value
  const uid = uploadIdOf(metadata.value)
  return (!!uid && isRawRenderable(mime)) || mime === 'application/pdf'
})
const sourceUrl = computed(() => `/api/v1/kb10/${encodeURIComponent(props.kbId)}/nodes/${encodeURIComponent(props.node.id)}/source`)
const isSpreadsheet = computed(() => SPREADSHEET_MIMES.has(originalMime.value.toLowerCase()) || SPREADSHEET_MIMES.has(contentType.value.toLowerCase()))
const isLargeReadOnly = computed(() => rawContent.value.length > LARGE_DOC_READONLY_BYTES)
const isEditable = computed(() => props.canWrite && !isSpreadsheet.value && !isLargeReadOnly.value && !trashedAt.value && collab.status.value !== 'revoked')

const pendingSuggestions = computed(() => suggestions.value.filter((s) => s.status === 'pending'))
const openComments = computed(() => comments.value.filter((c) => !c.resolved))
const showSide = computed(() => pendingSuggestions.value.length > 0 || openComments.value.length > 0 || commentOpen.value || props.hasRightRail)

// Slash command popover state
const slashOpen = ref(false)
const slashQuery = ref('')
const slashIndex = ref(0)
const slashPos = ref({ top: 0, left: 0 })
const slashFrom = ref(0)
const slashMenuRef = ref<InstanceType<typeof SlashMenu> | null>(null)

// [[ WikiLink autocomplete popover state
const linkOpen = ref(false)
const linkQuery = ref('')
const linkIndex = ref(0)
const linkPos = ref({ top: 0, left: 0 })
const linkFrom = ref(0)
const linkMenuRef = ref<InstanceType<typeof WikiLinkMenu> | null>(null)
const docHeadings = ref<DocHeadingAnchor[]>([])
const workScrollRef = ref<HTMLElement | null>(null)
const proseRef = ref<HTMLElement | null>(null)

const collab = useCollabDoc({
  kbId: () => props.kbId,
  nodeId: () => props.node.id,
  canWrite: () => isEditable.value,
  isDeleted: () => props.kbDeleted,
  userName: () => props.userName || 'You',
  onSettled: (res) => {
    version.value = res.version
    if (res.title) title.value = res.title
    rawContent.value = res.content
    invalidateDocument(props.kbId, props.node.id)
    emit('updated')
  },
  onReset: (res) => {
    version.value = res.version
    if (res.title) title.value = res.title
    rawContent.value = res.content
    invalidateDocument(props.kbId, props.node.id)
  },
  onRevoked: () => {
    error.value = 'Your edit access to this document was revoked.'
    editor.value?.setEditable(false)
  },
})

let unmounted = false
const editor = shallowRef<Editor | null>(null)

function mountEditor() {
  destroyEditor()
  if (isSpreadsheet.value || isLargeReadOnly.value) return
  editor.value = new Editor({
    editable: isEditable.value,
    extensions: [
      ...createExtensions(),
      Collaboration.configure({
        document: collab.doc,
        field: YJS_FIELD,
      }),
      CollaborationCaret.configure({
        provider: { awareness: collab.awareness },
        user: {
          name: collab.myName.value,
          color: collab.myColor.value,
        },
      }),
    ],
    editorProps: {
      attributes: {
        class: 'doc-pm',
        'aria-label': 'Document editor',
      },
      handleKeyDown(_view, event) {
        if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 's') {
          event.preventDefault()
          void handleManualSave()
          return true
        }
        if (linkOpen.value) {
          const list = linkMenuRef.value?.items || []
          if (event.key === 'Escape') {
            linkOpen.value = false
            return true
          }
          if (event.key === 'ArrowDown' && list.length) {
            event.preventDefault()
            linkIndex.value = (linkIndex.value + 1) % list.length
            return true
          }
          if (event.key === 'ArrowUp' && list.length) {
            event.preventDefault()
            linkIndex.value = (linkIndex.value - 1 + list.length) % list.length
            return true
          }
          if (event.key === 'Enter' && list.length) {
            event.preventDefault()
            pickWikiLink(list[linkIndex.value] || list[0])
            return true
          }
        }
        if (slashOpen.value) {
          const list = slashMenuRef.value?.filtered || []
          if (event.key === 'Escape') {
            slashOpen.value = false
            return true
          }
          if (event.key === 'ArrowDown' && list.length) {
            event.preventDefault()
            slashIndex.value = (slashIndex.value + 1) % list.length
            return true
          }
          if (event.key === 'ArrowUp' && list.length) {
            event.preventDefault()
            slashIndex.value = (slashIndex.value - 1 + list.length) % list.length
            return true
          }
          if (event.key === 'Enter' && list.length) {
            event.preventDefault()
            pickSlashItem(list[slashIndex.value] || list[0])
            return true
          }
        }
        return false
      },
    },
    onCreate({ editor: ed }) {
      syncHeadings(ed)
      if (props.scrollToSection) {
        setTimeout(() => scrollToHeading(props.scrollToSection), 60)
      }
    },
    onUpdate({ editor: ed }) {
      updateWikiLinkMenu(ed)
      updateSlashMenu(ed)
      syncHeadings(ed)
    },
  })
}

function syncHeadings(ed: CoreEditor) {
  const next = extractDocHeadings(ed)
  docHeadings.value = next
  emit('headings-change', next.map(({ slug, title: hTitle, level }) => ({ slug, title: hTitle, level })))
}

function scrollToHeading(slug: string) {
  if (!slug) return
  const target = docHeadings.value.find((h) => h.slug === slug)
  const root = proseRef.value
  if (!root) return
  let el: HTMLElement | null = null
  if (target && editor.value) {
    try {
      const dom = editor.value.view.nodeDOM(target.pos)
      if (dom instanceof HTMLElement) el = dom
    } catch { /* fallback below */ }
  }
  if (!el) {
    const idx = docHeadings.value.findIndex((h) => h.slug === slug)
    const nodes = root.querySelectorAll('h1, h2, h3, h4')
    if (idx >= 0 && nodes[idx] instanceof HTMLElement) el = nodes[idx] as HTMLElement
  }
  if (el) {
    el.scrollIntoView({ behavior: 'smooth', block: 'start' })
    el.classList.remove('wk-sec-flash')
    void el.offsetWidth
    el.classList.add('wk-sec-flash')
    setTimeout(() => el?.classList.remove('wk-sec-flash'), 1600)
    emit('active-heading', slug)
  }
}

function onWorkScroll() {
  if (!props.wikiMode || !docHeadings.value.length || !proseRef.value || !workScrollRef.value) return
  const boxTop = workScrollRef.value.getBoundingClientRect().top + 96
  const headings = proseRef.value.querySelectorAll('h1, h2, h3, h4')
  let active = docHeadings.value[0]?.slug || ''
  headings.forEach((el, idx) => {
    const rect = el.getBoundingClientRect()
    if (rect.top <= boxTop && docHeadings.value[idx]) {
      active = docHeadings.value[idx].slug
    }
  })
  if (active) emit('active-heading', active)
}

function updateWikiLinkMenu(ed: CoreEditor) {
  if (!props.wikiMode || !isEditable.value) { linkOpen.value = false; return }
  const { from, empty } = ed.state.selection
  if (!empty) { linkOpen.value = false; return }
  const $from = ed.state.selection.$from
  const textBefore = $from.parent.textBetween(0, $from.parentOffset, undefined, '\ufffc')
  const match = /\[\[([^\[\]]*)$/.exec(textBefore)
  if (!match) {
    linkOpen.value = false
    return
  }
  slashOpen.value = false
  linkQuery.value = match[1] || ''
  linkIndex.value = 0
  linkFrom.value = from - match[1].length - 2
  try {
    const coords = ed.view.coordsAtPos(from)
    const hostRect = proseRef.value?.getBoundingClientRect()
    if (hostRect) {
      linkPos.value = {
        top: Math.max(8, coords.bottom - hostRect.top + 6),
        left: Math.max(8, Math.min(coords.left - hostRect.left, hostRect.width - 310)),
      }
    }
  } catch {
    linkPos.value = { top: 48, left: 32 }
  }
  linkOpen.value = true
}

function pickWikiLink(target: WikiLinkTarget) {
  const ed = editor.value
  if (!ed) return
  const to = ed.state.selection.from
  const label = target.kind === 'section' && target.parent_title
    ? `${target.parent_title} → ${target.section_title || target.title}`
    : target.title
  ed.chain()
    .focus()
    .deleteRange({ from: linkFrom.value, to })
    .insertContent([
      {
        type: 'wikiLink',
        attrs: {
          nodeId: target.node_id,
          sectionSlug: target.kind === 'section' ? (target.section_slug || '') : '',
          label,
        },
      },
      { type: 'text', text: ' ' },
    ])
    .run()
  linkOpen.value = false
}

function triggerWikiLinkPicker() {
  const ed = editor.value
  if (!ed || !isEditable.value) return
  ed.chain().focus().insertContent('[[').run()
}

function onProseClick(e: MouseEvent) {
  const el = (e.target as HTMLElement | null)?.closest?.('[data-wiki-link]') as HTMLElement | null
  if (!el) return
  const nodeId = el.getAttribute('data-node-id') || ''
  if (!nodeId) return
  e.preventDefault()
  e.stopPropagation()
  const sectionSlug = el.getAttribute('data-section-slug') || ''
  emit('open-wiki-link', { nodeId, sectionSlug: sectionSlug || undefined })
}

function updateSlashMenu(ed: CoreEditor) {
  if (!isEditable.value || linkOpen.value) { slashOpen.value = false; return }
  const { from, empty } = ed.state.selection
  if (!empty) { slashOpen.value = false; return }
  const $from = ed.state.selection.$from
  const textBefore = $from.parent.textBetween(0, $from.parentOffset, undefined, '\ufffc')
  const match = /(?:^|\s)\/([a-z0-9 ]*)$/i.exec(textBefore)
  if (!match) {
    slashOpen.value = false
    return
  }
  slashQuery.value = match[1] || ''
  slashIndex.value = 0
  slashFrom.value = from - match[1].length - 1
  try {
    const coords = ed.view.coordsAtPos(from)
    const hostRect = proseRef.value?.getBoundingClientRect()
    if (hostRect) {
      slashPos.value = {
        top: Math.max(8, coords.bottom - hostRect.top + 6),
        left: Math.max(8, Math.min(coords.left - hostRect.left, hostRect.width - 240)),
      }
    }
  } catch {
    slashPos.value = { top: 48, left: 32 }
  }
  slashOpen.value = true
}

function pickSlashItem(item: SlashItem) {
  const ed = editor.value
  if (!ed) return
  const to = ed.state.selection.from
  ed.chain().focus().deleteRange({ from: slashFrom.value, to }).run()
  slashOpen.value = false
  if (item.action === 'subpage') {
    emit('create-subpage')
    return
  }
  item.run(ed)
}

function destroyEditor() {
  if (editor.value) {
    editor.value.destroy()
    editor.value = null
  }
}

watch(isEditable, (editable) => {
  editor.value?.setEditable(editable)
})

let loadSeq = 0
async function loadDocument() {
  const seq = ++loadSeq
  const kbId = props.kbId
  const nodeId = props.node.id
  loading.value = true
  error.value = ''
  historyOpen.value = false
  origOpen.value = false
  infoDrawer.value = ''
  infoError.value = ''
  try {
    const bundle = await fetchDocumentBundle(kbId, nodeId, { fallbackBrowse: true })
    if (unmounted || seq !== loadSeq) return

    let loadedContent = props.node.content || ''
    let loadedVersion = Number(props.node.metadata?.version) || 0
    if (bundle.document) {
      const d = bundle.document
      title.value = d.title || nodeLabel({ ...props.node, metadata: d.metadata })
      loadedContent = typeof d.content === 'string' ? d.content : loadedContent
      contentType.value = d.content_type || 'text/markdown'
      metadata.value = d.metadata || props.node.metadata || {}
      loadedVersion = Number(d.version) || 0
      folderId.value = d.folder_id || null
      isTemplate.value = !!d.is_template
      trashedAt.value = d.trashed_at || null
    }

    rawContent.value = loadedContent
    version.value = loadedVersion
    suggestions.value = bundle.suggestions
    comments.value = bundle.comments

    if (unmounted || seq !== loadSeq) return
    if (!isSpreadsheet.value && !isLargeReadOnly.value && props.active && !props.kbDeleted) {
      await collab.join(loadedContent, loadedVersion)
      if (unmounted || seq !== loadSeq) return
      mountEditor()
    }
  } catch (e: any) {
    if (seq === loadSeq) {
      error.value = e?.response?.data?.error || e?.message || 'Could not load document'
    }
  } finally {
    if (seq === loadSeq) loading.value = false
  }
}

async function handleManualSave() {
  if (!isEditable.value) return
  try {
    await collab.settle(title.value)
  } catch (e: any) {
    error.value = e?.response?.data?.error || e?.message || 'Could not save document'
  }
}

async function openHistory() {
  if (isEditable.value && collab.dirtySinceSettle.value) {
    await collab.settle(title.value).catch(() => {})
  }
  try {
    const md = editor.value
      ? toMarkdown(editor.value.getJSON(), collab.baselineMarkdown.value)
      : collab.currentMarkdown()
    if (md) rawContent.value = md
  } catch {
    // Keep last known rawContent so Version history always opens cleanly.
  }
  historyOpen.value = true
}

async function onRestored(restored: { version: number; title: string; content: string }) {
  version.value = restored.version
  title.value = restored.title
  rawContent.value = restored.content
  invalidateDocument(props.kbId, props.node.id)
  historyOpen.value = false
  destroyEditor()
  await collab.leave(false)
  await collab.join(restored.content, restored.version)
  mountEditor()
  emit('updated')
}

async function resolveSuggestion(s: DocumentSuggestion, decision: 'accept' | 'decline') {
  if (resolvingSuggestion.value[s.id]) return
  resolvingSuggestion.value = { ...resolvingSuggestion.value, [s.id]: true }
  try {
    if (decision === 'accept' && isEditable.value) {
      collab.replaceContent(s.proposed_content)
      await collab.settle(title.value, s.proposed_content)
    }
    const { data } = await api.post(
      `/api/v1/kb10/${encodeURIComponent(props.kbId)}/documents/${encodeURIComponent(props.node.id)}/suggestions/${encodeURIComponent(s.id)}/resolve`,
      { decision, apply_edit: decision === 'accept' && !isEditable.value },
    )
    if (data?.success) {
      suggestions.value = suggestions.value.filter((item) => item.id !== s.id)
      setCachedDocument(props.kbId, props.node.id, { suggestions: suggestions.value })
      emit('updated')
    }
  } catch (e: any) {
    error.value = e?.response?.data?.error || e?.message || 'Could not resolve suggestion'
  } finally {
    const next = { ...resolvingSuggestion.value }
    delete next[s.id]
    resolvingSuggestion.value = next
  }
}

async function addComment() {
  const body = commentDraft.value.trim()
  if (!body || commentBusy.value) return
  commentBusy.value = true
  try {
    const { data } = await api.post(
      `/api/v1/kb10/${encodeURIComponent(props.kbId)}/documents/${encodeURIComponent(props.node.id)}/comments`,
      { body, author_name: collab.myName.value !== 'You' ? collab.myName.value : (props.userName || 'Member') },
    )
    if (data?.success && data.comment) {
      comments.value = [data.comment as DocumentComment, ...comments.value]
      setCachedDocument(props.kbId, props.node.id, { comments: comments.value })
      commentDraft.value = ''
    }
  } catch (e: any) {
    error.value = e?.response?.data?.error || e?.message || 'Could not post comment'
  } finally {
    commentBusy.value = false
  }
}

async function resolveComment(c: DocumentComment) {
  error.value = ''
  try {
    const { data } = await api.post(
      `/api/v1/kb10/${encodeURIComponent(props.kbId)}/documents/${encodeURIComponent(props.node.id)}/comments/${encodeURIComponent(c.id)}/resolve`,
      { resolved: true },
    )
    if (!data?.success) {
      throw new Error(data?.error || 'Could not resolve comment')
    }
    comments.value = comments.value.filter((item) => item.id !== c.id)
    setCachedDocument(props.kbId, props.node.id, { comments: comments.value })
  } catch (e: any) {
    error.value = e?.response?.data?.error || e?.message || 'Could not resolve comment'
  }
}

async function loadSummaryAndChunks() {
  infoError.value = ''
  try {
    const { data } = await api.get(
      `/api/v1/kb10/${encodeURIComponent(props.kbId)}/browse?parent_id=${encodeURIComponent(props.node.id)}&include_content=true&limit=200`,
    )
    if (!data?.success) {
      throw new Error(data?.error || 'Could not load document summary and chunks')
    }
    const kids = (data.nodes || []) as any[]
    const sum = kids.find((k) => k.node_type === 'summary')
    summaryText.value = sum?.content ? String(sum.content) : ''
    chunks.value = kids
      .filter((k) => k.node_type === 'chunk')
      .sort((a, b) => Number(a.metadata?.chunk_index ?? 0) - Number(b.metadata?.chunk_index ?? 0))
      .map((k) => ({
        id: k.id,
        content: String(k.content || ''),
        prefix: String(k.metadata?.contextual_prefix || ''),
      }))
  } catch (e: any) {
    summaryText.value = ''
    chunks.value = []
    infoError.value = e?.response?.data?.error || e?.message || 'Could not load document summary and chunks'
  }
}

function exportMarkdown() {
  const md = collab.currentMarkdown() || rawContent.value
  const blob = new Blob([md], { type: 'text/markdown;charset=utf-8' })
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = `${(title.value || 'document').replace(/[^a-z0-9._-]+/gi, '-')}.md`
  a.click()
  setTimeout(() => URL.revokeObjectURL(url), 1000)
}

async function updateOrg(patch: Record<string, any>) {
  try {
    const { data } = await api.patch(
      `/api/v1/kb10/${encodeURIComponent(props.kbId)}/documents/${encodeURIComponent(props.node.id)}/org`,
      patch,
    )
    if (data?.success && data.org) {
      folderId.value = data.org.folder_id || null
      isTemplate.value = !!data.org.is_template
      trashedAt.value = data.org.trashed_at || null
      infoDrawer.value = ''
      emit('org-changed')
    }
  } catch (e: any) {
    error.value = e?.response?.data?.error || e?.message || 'Could not update document'
  }
}

// Overflow menu (···)
const moreBtnRef = ref<any>(null)
const menu = ref({ open: false, x: 0, y: 0 })
const menuItems = computed<KbMenuItem[]>(() => {
  const items: KbMenuItem[] = [
    { id: 'summary', label: 'Summary', icon: 'tabler:sparkles' },
    { id: 'chunks', label: 'Indexed chunks', icon: 'tabler:layout-grid' },
    { id: 'export', label: 'Export Markdown', icon: 'tabler:download' },
  ]
  if (props.canWrite) {
    items.push({ id: 'sep1', divider: true })
    if (isEditable.value) items.push({ id: 'save', label: 'Save version', icon: 'tabler:device-floppy' })
    if (props.libraryOrg) {
      if (props.folders.length > 0) items.push({ id: 'move', label: 'Move to folder…', icon: 'tabler:folder-symlink' })
      items.push({
        id: 'template',
        label: isTemplate.value ? 'Remove from templates' : 'Save as template',
        icon: 'tabler:template',
      })
      items.push({ id: 'sep2', divider: true })
      if (trashedAt.value) {
        items.push({ id: 'restore-trash', label: 'Restore from Trash', icon: 'tabler:restore' })
        items.push({ id: 'delete', label: 'Delete permanently', icon: 'tabler:trash', danger: true })
      } else {
        items.push({ id: 'trash', label: 'Move to Trash', icon: 'tabler:trash', danger: true })
      }
    } else {
      items.push({ id: 'sep2', divider: true })
      items.push({ id: 'delete', label: 'Delete page', icon: 'tabler:trash', danger: true })
    }
  }
  return items
})

function openMoreMenu() {
  const el = moreBtnRef.value?.$el as HTMLElement | undefined
  const r = el?.getBoundingClientRect()
  menu.value = { open: true, x: r ? r.right : 200, y: r ? r.bottom + 4 : 64 }
}

async function onMenuPick(id: string) {
  if (id === 'summary' || id === 'chunks') {
    infoDrawer.value = id
    await loadSummaryAndChunks()
  } else if (id === 'export') {
    exportMarkdown()
  } else if (id === 'save') {
    await handleManualSave()
  } else if (id === 'move') {
    infoDrawer.value = 'move'
  } else if (id === 'template') {
    await updateOrg({ is_template: !isTemplate.value })
  } else if (id === 'trash') {
    await updateOrg({ trash: true })
    emit('back')
  } else if (id === 'restore-trash') {
    await updateOrg({ restore: true })
  } else if (id === 'delete') {
    emit('delete-permanent', props.node)
  }
}

function peerInitial(name?: string | null, fallback = 'U'): string {
  const s = (name || '').trim()
  return (s ? s[0] : fallback).toUpperCase()
}

function faceClass(idx: number, kind?: string): string {
  if (kind === 'agent') return 'c'
  return idx % 3 === 0 ? 'a' : idx % 3 === 1 ? 'b' : 'c'
}

watch([() => props.kbId, () => props.node.id], async ([nextKb, nextId], [prevKb, prevId]) => {
  if (prevKb !== undefined && nextKb === prevKb && nextId === prevId) return
  destroyEditor()
  await collab.leave(true, title.value)
  await loadDocument()
}, { immediate: true })

watch(() => props.kbDeleted, (deleted) => {
  if (deleted) collab.markDeleted()
})

watch(() => props.active, async (isActive, wasActive) => {
  if (isActive === wasActive) return
  if (!isActive) {
    await collab.leave(true, title.value)
    return
  }
  if (!unmounted && !props.kbDeleted && !loading.value && !isSpreadsheet.value && !isLargeReadOnly.value && collab.status.value === 'idle') {
    destroyEditor()
    await collab.join(rawContent.value, version.value)
    if (!unmounted && !props.kbDeleted && props.active) mountEditor()
  }
})

watch(() => props.scrollToSection, (slug) => {
  if (slug && !loading.value) {
    setTimeout(() => scrollToHeading(slug), 50)
  }
})

defineExpose({ scrollToHeading })

onBeforeUnmount(() => {
  unmounted = true
  // Always tear down Tiptap/ProseMirror FIRST so y-tiptap & CollaborationCaret
  // detach all listeners before useCollabDoc snapshots, flushes, and destroys Y.Doc.
  destroyEditor()
  void collab.dispose(true, title.value)
})
</script>

<template>
  <DocHistoryView
    v-if="historyOpen"
    :kb-id="kbId"
    :node-id="node.id"
    :title="title"
    :current-content="rawContent"
    :current-version="version"
    :can-write="canWrite"
    @back="historyOpen = false"
    @restored="onRestored"
  />

  <div v-else class="doc-shell">
    <!-- 56px document bar matching documents-proto/src/App.vue -->
    <div class="doc-bar">
      <IconButton
        v-if="showMobileNav"
        class="doc-phone"
        icon="tabler:menu-2"
        label="Pages"
        @click="emit('open-mobile-nav')"
      />
      <IconButton v-if="showBack" icon="tabler:arrow-left" :label="backLabel" @click="emit('back')" />
      <div class="wk-docbar-title-col">
        <nav v-if="breadcrumbs.length" class="wk-docbar-crumbs doc-wide" aria-label="Breadcrumb">
          <template v-for="b in breadcrumbs" :key="b.id">
            <button type="button" class="wk-docbar-crumb" @click="emit('open-crumb', b.id)">{{ b.title }}</button>
            <Icon icon="tabler:chevron-right" class="wk-crumb-sep" aria-hidden="true" />
          </template>
        </nav>
        <input
          v-if="isEditable"
          v-model="title"
          class="doc-bar-title-input kx-cut"
          type="text"
          aria-label="Document title"
          @blur="collab.dirtySinceSettle.value ? handleManualSave() : undefined"
          @keydown.enter.prevent="($event.target as HTMLInputElement).blur()"
        />
        <h2 v-else class="doc-bar-title kx-cut">{{ title }}</h2>
      </div>
      <span class="doc-quiet doc-wide" data-testid="save-state">{{ collab.saveState.value }}</span>
      <span class="doc-grow" />

      <slot name="bar-extra" />

      <span
        v-if="collab.activeEditors.value.length > 0"
        class="doc-faces"
        :aria-label="`${collab.activeEditors.value.length} active editors`"
      >
        <b
          v-for="(peer, idx) in collab.activeEditors.value.slice(0, 4)"
          :key="peer.actor_id"
          class="doc-face"
          :class="faceClass(idx, peer.kind)"
          :title="peer.name || peer.actor_id"
        >
          <Icon v-if="peer.kind === 'agent'" icon="tabler:robot" aria-hidden="true" />
          <template v-else>{{ peerInitial(peer.name, peer.actor_id) }}</template>
        </b>
      </span>

      <span v-if="hasOriginal" class="doc-wide">
        <KbButton variant="ghost" icon="tabler:file-text" small @click="origOpen = true">Original</KbButton>
      </span>
      <IconButton icon="tabler:history" label="Version history" @click="openHistory" />
      <IconButton ref="moreBtnRef" icon="tabler:dots" label="More" @click="openMoreMenu" />
    </div>

    <TiptapToolbar
      v-if="isEditable && !loading"
      :editor="editor"
      :wiki-mode="wikiMode"
      @comment="commentOpen = true"
      @wiki-link="triggerWikiLinkPicker"
    />

    <div v-if="trashedAt" class="doc-banner warn" role="status">
      <Icon icon="tabler:trash" aria-hidden="true" />
      <span>This document is in Trash. Restore it to edit again.</span>
      <KbButton v-if="canWrite" small variant="ghost" icon="tabler:restore" @click="updateOrg({ restore: true })">Restore</KbButton>
    </div>

    <div v-if="isLargeReadOnly || isSpreadsheet" class="doc-banner info" role="status">
      <Icon icon="tabler:lock" aria-hidden="true" />
      <span>{{ isSpreadsheet ? 'Spreadsheets open read-only. Download or view the original file.' : 'Large document (>300 KB) opened read-only to preserve performance.' }}</span>
    </div>

    <div v-if="error" class="doc-alert err" role="alert">
      <Icon icon="tabler:alert-circle" aria-hidden="true" />
      <span>{{ error }}</span>
    </div>

    <div ref="workScrollRef" class="doc-work" :class="{ 'has-side': showSide }" @scroll="onWorkScroll">
      <article ref="proseRef" class="doc-prose" @click="onProseClick">
        <div v-if="loading" class="doc-skel">
          <div v-for="i in 6" :key="i" class="doc-skel-line" />
        </div>

        <template v-else-if="isSpreadsheet || isLargeReadOnly">
          <wc-resource-view class="doc-rv" content-type="text/markdown" :source="rawContent" />
        </template>

        <template v-else>
          <EditorContent v-if="editor" :editor="editor" class="doc-editor-host" />
          <SlashMenu
            ref="slashMenuRef"
            :open="slashOpen"
            :query="slashQuery"
            :active-index="slashIndex"
            :top="slashPos.top"
            :left="slashPos.left"
            :wiki-mode="wikiMode"
            @pick="pickSlashItem"
          />
          <WikiLinkMenu
            v-if="wikiMode"
            ref="linkMenuRef"
            :kb-id="kbId"
            :open="linkOpen"
            :query="linkQuery"
            :active-index="linkIndex"
            :top="linkPos.top"
            :left="linkPos.left"
            :pages="wikiPages"
            @pick="pickWikiLink"
          />
        </template>

        <div v-if="topics.length || relativePath" class="doc-links">
          <template v-if="topics.length">
            <span class="doc-quiet">Topics</span>
            <button
              v-for="t in topics"
              :key="t.id"
              type="button"
              class="doc-topic-btn"
              @click="emit('select-topic', t.id)"
            >
              <StatusPill icon="tabler:topology-star-3">{{ t.label }}</StatusPill>
            </button>
          </template>
          <span v-if="relativePath" class="wk-path-meta kx-cut" :title="relativePath">
            <Icon icon="tabler:folder" aria-hidden="true" />
            <span>{{ relativePath }}</span>
          </span>
        </div>
      </article>

      <aside v-if="showSide" class="doc-side" :class="{ 'is-wiki-rail': hasRightRail }" aria-label="Outline, connections, suggestions, and comments">
        <slot name="right-rail" />

        <div v-for="s in pendingSuggestions" :key="s.id" class="doc-card" data-testid="suggestion-card">
          <div class="doc-card-head">
            <Icon :icon="s.author_kind === 'agent' ? 'tabler:robot' : 'tabler:user'" aria-hidden="true" />
            <b class="kx-cut">{{ s.author_name }}</b>
            <span class="doc-quiet">{{ relativeTime(s.created_at) }}</span>
          </div>
          <p class="doc-card-summary">{{ s.summary }}</p>
          <!-- eslint-disable-next-line vue/no-v-html -->
          <div
            v-if="renderSuggestionSnippetHtml(rawContent, s.proposed_content)"
            class="doc-card-diff"
            v-html="renderSuggestionSnippetHtml(rawContent, s.proposed_content)"
          />
          <div v-if="canWrite" class="doc-card-acts">
            <KbButton
              small
              icon="tabler:check"
              :loading="!!resolvingSuggestion[s.id]"
              :disabled="!!resolvingSuggestion[s.id]"
              @click="resolveSuggestion(s, 'accept')"
            >Accept</KbButton>
            <KbButton
              small
              variant="ghost"
              :disabled="!!resolvingSuggestion[s.id]"
              @click="resolveSuggestion(s, 'decline')"
            >Decline</KbButton>
          </div>
        </div>

        <div v-if="commentOpen && canWrite" class="doc-card">
          <div class="doc-card-head">
            <Icon icon="tabler:message-plus" aria-hidden="true" />
            <b>Add comment</b>
          </div>
          <textarea
            v-model="commentDraft"
            class="doc-comment-input"
            rows="3"
            placeholder="Write a comment…"
            @keydown.meta.enter.prevent="addComment"
            @keydown.ctrl.enter.prevent="addComment"
          />
          <div class="doc-card-acts">
            <KbButton small :loading="commentBusy" :disabled="!commentDraft.trim() || commentBusy" @click="addComment">Post</KbButton>
            <KbButton small variant="ghost" @click="commentOpen = false; commentDraft = ''">Cancel</KbButton>
          </div>
        </div>

        <div v-for="c in openComments" :key="c.id" class="doc-card" data-testid="comment-card">
          <div class="doc-card-head">
            <Icon icon="tabler:message" aria-hidden="true" />
            <b class="kx-cut">{{ c.author_name }}</b>
            <span class="doc-quiet">{{ relativeTime(c.created_at) }}</span>
            <IconButton
              v-if="canWrite"
              icon="tabler:check"
              label="Resolve comment"
              size="sm"
              @click="resolveComment(c)"
            />
          </div>
          <blockquote v-if="c.anchor_quote" class="doc-card-quote">{{ c.anchor_quote }}</blockquote>
          <p>{{ c.body }}</p>
        </div>
      </aside>
    </div>

    <NodeMenu
      :open="menu.open"
      :x="menu.x"
      :y="menu.y"
      :items="menuItems"
      @pick="onMenuPick"
      @close="menu.open = false"
    />

    <OriginalOverlay
      :open="origOpen"
      :title="title"
      :content-type="originalMime"
      :source-url="sourceUrl"
      :filename="metadata?.filename || metadata?.original_filename"
      @close="origOpen = false"
    />

    <KbDrawer
      :open="infoDrawer === 'summary'"
      title="Document summary"
      icon="tabler:sparkles"
      @close="infoDrawer = ''"
    >
      <div v-if="infoError" class="doc-alert err" role="alert">
        <Icon icon="tabler:alert-circle" aria-hidden="true" />
        <span>{{ infoError }}</span>
      </div>
      <p v-else-if="summaryText" class="doc-drawer-text">{{ summaryText }}</p>
      <p v-else class="doc-quiet">No generated summary yet.</p>
    </KbDrawer>

    <KbDrawer
      :open="infoDrawer === 'chunks'"
      :title="`Indexed chunks (${chunks.length})`"
      icon="tabler:layout-grid"
      @close="infoDrawer = ''"
    >
      <div v-if="infoError" class="doc-alert err" role="alert">
        <Icon icon="tabler:alert-circle" aria-hidden="true" />
        <span>{{ infoError }}</span>
      </div>
      <div v-else-if="chunks.length" class="doc-drawer-chunks">
        <div v-for="(ch, idx) in chunks" :key="ch.id" class="doc-card">
          <div class="doc-card-head"><b>Chunk {{ idx + 1 }}</b></div>
          <p v-if="ch.prefix" class="doc-quiet">{{ ch.prefix }}</p>
          <p class="doc-drawer-text">{{ ch.content }}</p>
        </div>
      </div>
      <p v-else class="doc-quiet">No indexed chunks yet.</p>
    </KbDrawer>

    <KbDrawer
      :open="infoDrawer === 'move'"
      title="Move to folder"
      icon="tabler:folder-symlink"
      @close="infoDrawer = ''"
    >
      <div class="doc-move-list">
        <button
          type="button"
          class="kx-rail-item"
          :class="{ on: !folderId }"
          @click="updateOrg({ folder_id: '' })"
        >
          <Icon icon="tabler:files" aria-hidden="true" />
          <span>No folder (Library root)</span>
        </button>
        <button
          v-for="f in folders"
          :key="f.id"
          type="button"
          class="kx-rail-item"
          :class="{ on: folderId === f.id }"
          @click="updateOrg({ folder_id: f.id })"
        >
          <Icon icon="tabler:folder" aria-hidden="true" />
          <span class="kx-cut">{{ f.name }}</span>
        </button>
      </div>
    </KbDrawer>
  </div>
</template>
