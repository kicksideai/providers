<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { nextTick, onMounted, ref } from 'vue'
import { beside } from '../beside.ts'
import type { Box, ChoiceOption } from '../types.ts'

// The open list of the page. The website cannot take a click on it, so the person chooses here.
const props = defineProps<{ options: ChoiceOption[], box: Box, picture: HTMLImageElement, width: number }>()
const emit = defineEmits<{ choose: [index?: number] }>()

const ROWS = 12
const list = ref<HTMLSelectElement | null>(null)
const chosen = ref(props.options.find((o) => o.selected)?.index)
const placement = ref<Record<string, string>>({ visibility: 'hidden' })
// The arrows only move through the list. A click, or the list of a phone, chooses.
let walks = false
let told = false

function tell(index?: number) {
  if (told) return
  told = true
  emit('choose', index)
}

function key(e: KeyboardEvent) {
  walks = true
  if (e.key !== 'Enter' && e.key !== 'Escape' && e.key !== 'Tab') return
  e.preventDefault()
  e.stopPropagation()
  tell(e.key === 'Enter' ? chosen.value : undefined)
}

onMounted(async () => {
  placement.value = beside(list.value!, props.box, props.picture, props.width)
  // Only a list that can be seen takes the keyboard.
  await nextTick()
  list.value?.focus({ preventScroll: true })
})
</script>

<template>
  <select ref="list" v-model="chosen" class="bv-choice" aria-label="Choose" :size="Math.max(2, Math.min(ROWS, options.length))" :style="placement" @pointerdown="walks = false" @keydown="key" @change="walks || tell(chosen)" @click="($event.target as HTMLElement).localName === 'option' && tell(chosen)">
    <option v-for="o in options" :key="o.index" :value="o.index" :disabled="o.disabled">{{ o.name || 'No name' }}</option>
  </select>
</template>
