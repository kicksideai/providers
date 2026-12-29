<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { nextTick, onMounted, ref } from 'vue'
import KxButton from '@kickside/ui-kit/KxButton.vue'
import { beside } from '../beside.ts'
import type { Box, ChoiceField } from '../types.ts'

// An open calendar, clock or palette of the page. The person uses the one of their own device.
const props = defineProps<{ field: ChoiceField, box: Box, picture: HTMLImageElement, width: number }>()
const emit = defineEmits<{ choose: [value?: string] }>()

const LABELS: Record<string, string> = { 'date': 'Date', 'time': 'Time', 'month': 'Month', 'week': 'Week', 'datetime-local': 'Date and time', 'color': 'Color' }
const form = ref<HTMLFormElement | null>(null)
const input = ref<HTMLInputElement | null>(null)
const value = ref(props.field.value)
const placement = ref<Record<string, string>>({ visibility: 'hidden' })

onMounted(async () => {
  placement.value = beside(form.value!, props.box, props.picture, props.width)
  // Only a field that can be seen takes the keyboard.
  await nextTick()
  input.value?.focus({ preventScroll: true })
})
</script>

<template>
  <form ref="form" class="bv-choice bv-field" :style="placement" @submit.prevent="emit('choose', value)" @keydown.esc.prevent="emit('choose')">
    <input ref="input" v-model="value" :type="field.type" :min="field.min" :max="field.max" :step="field.step" :aria-label="LABELS[field.type] ?? 'Value'">
    <KxButton type="submit" small>OK</KxButton>
  </form>
</template>
