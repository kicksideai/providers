<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed } from 'vue'
import { Icon } from '@iconify/vue'
import type { Editor } from '@tiptap/core'

export interface SlashItem {
  id: string
  label: string
  hint: string
  icon: string
  run: (editor: Editor) => void
}

const ITEMS: SlashItem[] = [
  { id: 'h1', label: 'Heading 1', hint: 'Large section heading', icon: 'tabler:h-1', run: (e) => e.chain().focus().toggleHeading({ level: 1 }).run() },
  { id: 'h2', label: 'Heading 2', hint: 'Subsection heading', icon: 'tabler:h-2', run: (e) => e.chain().focus().toggleHeading({ level: 2 }).run() },
  { id: 'bullet', label: 'Bullet list', hint: 'Unordered list', icon: 'tabler:list', run: (e) => e.chain().focus().toggleBulletList().run() },
  { id: 'ordered', label: 'Numbered list', hint: 'Ordered steps', icon: 'tabler:list-numbers', run: (e) => e.chain().focus().toggleOrderedList().run() },
  { id: 'task', label: 'Checklist', hint: 'Interactive to-do items', icon: 'tabler:checkbox', run: (e) => e.chain().focus().toggleTaskList().run() },
  { id: 'table', label: 'Table', hint: 'Insert a 3×3 table', icon: 'tabler:table', run: (e) => e.chain().focus().insertTable({ rows: 3, cols: 3, withHeaderRow: true }).run() },
  { id: 'quote', label: 'Quote', hint: 'Callout quotation', icon: 'tabler:blockquote', run: (e) => e.chain().focus().toggleBlockquote().run() },
  { id: 'code', label: 'Code block', hint: 'Monospace fenced code', icon: 'tabler:code', run: (e) => e.chain().focus().toggleCodeBlock().run() },
  { id: 'hr', label: 'Divider', hint: 'Horizontal rule', icon: 'tabler:minus', run: (e) => e.chain().focus().setHorizontalRule().run() },
]

const props = defineProps<{
  open: boolean
  query: string
  activeIndex: number
  top: number
  left: number
}>()
const emit = defineEmits<{
  (e: 'pick', item: SlashItem): void
}>()

const filtered = computed(() => {
  const q = props.query.trim().toLowerCase()
  if (!q) return ITEMS
  return ITEMS.filter((item) => item.label.toLowerCase().includes(q) || item.hint.toLowerCase().includes(q))
})

defineExpose({ filtered })
</script>

<template>
  <div
    v-if="open && filtered.length"
    class="doc-slash-menu"
    role="listbox"
    aria-label="Insert block"
    :style="{ top: top + 'px', left: left + 'px' }"
  >
    <button
      v-for="(item, idx) in filtered"
      :key="item.id"
      type="button"
      role="option"
      class="doc-slash-item"
      :class="{ on: idx === activeIndex }"
      :aria-selected="idx === activeIndex"
      @mousedown.prevent="emit('pick', item)"
    >
      <Icon :icon="item.icon" aria-hidden="true" />
      <span class="doc-slash-text">
        <b>{{ item.label }}</b>
        <span class="doc-quiet">{{ item.hint }}</span>
      </span>
    </button>
  </div>
</template>
