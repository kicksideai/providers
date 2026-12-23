<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { ref, computed } from 'vue'
import { Icon } from '@iconify/vue'
import type { Editor } from '@tiptap/core'
import { IconButton, KbButton } from '../shared'
import { sanitizeUrl } from './convert'

// 42px formatting toolbar matching documents-proto/src/Tools.vue.
// Docks to the bottom on narrow phone viewports (<= 760px).
const props = defineProps<{
  editor: Editor | null
  disabled?: boolean
  wikiMode?: boolean
}>()
const emit = defineEmits<{
  (e: 'comment'): void
  (e: 'wiki-link'): void
}>()

const styleOpen = ref(false)
const promptMode = ref<'' | 'link' | 'image'>('')
const promptUrl = ref('')
const promptError = ref('')

const styleLabel = computed(() => {
  const ed = props.editor
  if (!ed) return 'Text'
  if (ed.isActive('heading', { level: 1 })) return 'Heading 1'
  if (ed.isActive('heading', { level: 2 })) return 'Heading 2'
  if (ed.isActive('heading', { level: 3 })) return 'Heading 3'
  if (ed.isActive('blockquote')) return 'Quote'
  if (ed.isActive('codeBlock')) return 'Code'
  return 'Text'
})

function setBlockStyle(kind: 'p' | 'h1' | 'h2' | 'h3' | 'quote' | 'code') {
  styleOpen.value = false
  const ed = props.editor
  if (!ed) return
  const chain = ed.chain().focus()
  if (kind === 'p') chain.setParagraph().run()
  else if (kind === 'h1') chain.toggleHeading({ level: 1 }).run()
  else if (kind === 'h2') chain.toggleHeading({ level: 2 }).run()
  else if (kind === 'h3') chain.toggleHeading({ level: 3 }).run()
  else if (kind === 'quote') chain.toggleBlockquote().run()
  else if (kind === 'code') chain.toggleCodeBlock().run()
}

function openUrlPrompt(mode: 'link' | 'image') {
  promptError.value = ''
  if (mode === 'link' && props.editor?.isActive('link')) {
    promptUrl.value = String(props.editor.getAttributes('link').href || '')
  } else {
    promptUrl.value = ''
  }
  promptMode.value = mode
}

function submitUrlPrompt() {
  const ed = props.editor
  if (!ed) return
  const raw = promptUrl.value.trim()
  if (promptMode.value === 'link') {
    if (!raw) {
      ed.chain().focus().extendMarkRange('link').unsetLink().run()
      promptMode.value = ''
      return
    }
    const clean = sanitizeUrl(raw, false)
    if (!clean) {
      promptError.value = 'Enter an http(s), mailto, or relative URL.'
      return
    }
    ed.chain().focus().extendMarkRange('link').setLink({ href: clean }).run()
    promptMode.value = ''
  } else if (promptMode.value === 'image') {
    const clean = sanitizeUrl(raw, true)
    if (!clean) {
      promptError.value = 'Enter a valid http(s) or relative image URL.'
      return
    }
    ed.chain().focus().setImage({ src: clean }).run()
    promptMode.value = ''
  }
}

function insertOrToggleTable() {
  const ed = props.editor
  if (!ed) return
  if (ed.isActive('table')) {
    ed.chain().focus().addRowAfter().run()
  } else {
    ed.chain().focus().insertTable({ rows: 3, cols: 3, withHeaderRow: true }).run()
  }
}
</script>

<template>
  <div class="doc-tools-wrap">
    <div class="doc-tools" role="toolbar" aria-label="Formatting">
      <div class="doc-tools-style-wrap">
        <button
          type="button"
          class="doc-tools-style"
          :disabled="disabled || !editor"
          :aria-expanded="styleOpen"
          @click="styleOpen = !styleOpen"
        >
          <span>{{ styleLabel }}</span>
          <span class="doc-tools-caret" aria-hidden="true" />
        </button>
        <div v-if="styleOpen" class="doc-style-menu" role="menu">
          <button type="button" role="menuitem" class="doc-style-item" @click="setBlockStyle('p')">Normal text</button>
          <button type="button" role="menuitem" class="doc-style-item h1" @click="setBlockStyle('h1')">Heading 1</button>
          <button type="button" role="menuitem" class="doc-style-item h2" @click="setBlockStyle('h2')">Heading 2</button>
          <button type="button" role="menuitem" class="doc-style-item h3" @click="setBlockStyle('h3')">Heading 3</button>
          <button type="button" role="menuitem" class="doc-style-item" @click="setBlockStyle('quote')">Quote</button>
          <button type="button" role="menuitem" class="doc-style-item" @click="setBlockStyle('code')">Code block</button>
        </div>
      </div>

      <IconButton
        icon="tabler:bold"
        label="Bold"
        size="sm"
        :active="!!editor?.isActive('bold')"
        :disabled="disabled || !editor"
        @click="editor?.chain().focus().toggleBold().run()"
      />
      <IconButton
        icon="tabler:italic"
        label="Italic"
        size="sm"
        :active="!!editor?.isActive('italic')"
        :disabled="disabled || !editor"
        @click="editor?.chain().focus().toggleItalic().run()"
      />
      <IconButton
        icon="tabler:link"
        label="Link"
        size="sm"
        :active="!!editor?.isActive('link')"
        :disabled="disabled || !editor"
        @click="openUrlPrompt('link')"
      />
      <IconButton
        icon="tabler:list"
        label="List"
        size="sm"
        :active="!!editor?.isActive('bulletList')"
        :disabled="disabled || !editor"
        @click="editor?.chain().focus().toggleBulletList().run()"
      />
      <IconButton
        icon="tabler:list-numbers"
        label="Numbered list"
        size="sm"
        :active="!!editor?.isActive('orderedList')"
        :disabled="disabled || !editor"
        @click="editor?.chain().focus().toggleOrderedList().run()"
      />
      <IconButton
        icon="tabler:checkbox"
        label="Checklist"
        size="sm"
        :active="!!editor?.isActive('taskList')"
        :disabled="disabled || !editor"
        @click="editor?.chain().focus().toggleTaskList().run()"
      />
      <IconButton
        icon="tabler:table"
        label="Table"
        size="sm"
        :active="!!editor?.isActive('table')"
        :disabled="disabled || !editor"
        @click="insertOrToggleTable()"
      />
      <IconButton
        icon="tabler:photo"
        label="Image"
        size="sm"
        :disabled="disabled || !editor"
        @click="openUrlPrompt('image')"
      />
      <IconButton
        v-if="wikiMode"
        icon="tabler:link-plus"
        label="Link page or section"
        size="sm"
        :disabled="disabled || !editor"
        @click="emit('wiki-link')"
      />
      <IconButton
        v-if="wikiMode"
        icon="tabler:bulb"
        label="Callout"
        size="sm"
        :active="!!editor?.isActive('blockquote')"
        :disabled="disabled || !editor"
        @click="editor?.chain().focus().toggleBlockquote().run()"
      />
      <IconButton
        icon="tabler:message-plus"
        label="Comment"
        size="sm"
        :disabled="disabled"
        @click="emit('comment')"
      />
    </div>

    <div v-if="promptMode" class="doc-url-prompt" role="dialog" :aria-label="promptMode === 'link' ? 'Insert link' : 'Insert image'">
      <Icon :icon="promptMode === 'link' ? 'tabler:link' : 'tabler:photo'" aria-hidden="true" />
      <input
        v-model="promptUrl"
        class="doc-url-input"
        type="url"
        :placeholder="promptMode === 'link' ? 'https://example.com' : 'https://example.com/image.png'"
        @keydown.enter.prevent="submitUrlPrompt"
        @keydown.escape.prevent="promptMode = ''"
      />
      <KbButton small @click="submitUrlPrompt">{{ promptMode === 'link' ? 'Apply' : 'Insert' }}</KbButton>
      <KbButton small variant="ghost" @click="promptMode = ''">Cancel</KbButton>
      <span v-if="promptError" class="doc-url-err">{{ promptError }}</span>
    </div>
  </div>
</template>
