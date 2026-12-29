<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { defineAsyncComponent, ref, watch } from 'vue'
import KxNote from '@kickside/ui-kit/KxNote.vue'
import { tidy } from '../api.ts'
import { endOf, goneOf } from '../text.ts'
import type { End, Handoff } from '../types.ts'

// The body of an inbox card: the one page of the card, or why it is not there.
const PageViewer = defineAsyncComponent(() => import('./viewer.vue'))

const props = defineProps<{ card: Handoff, requests: Handoff[], loaded: boolean, error: string }>()
const shown = ref<Handoff | null>(null)
const over = ref('')
const problem = ref('')
let ended = false

watch(() => [props.loaded, props.requests], async () => {
  if (!props.loaded || props.error || shown.value || ended) return
  shown.value = props.requests.find((h) => h.handoff_id === props.card.handoff_id) ?? null
  if (shown.value) return
  ended = true
  try {
    const found = await tidy(props.card)
    over.value = found.other ? 'This page waits for another person.' : goneOf(found.outcome)
  } catch (cause) {
    ended = false
    problem.value = (cause as Error).message
  }
}, { immediate: true })

function done(end: End) {
  ended = true
  over.value = endOf(end, shown.value?.own)
  shown.value = null
}
</script>

<template>
  <div class="bs is-card">
    <PageViewer v-if="shown" :handoff="shown" card @over="done" />
    <KxNote v-else :tone="!over && (problem || error) ? 'error' : undefined">{{ over || problem || error || 'Loading…' }}</KxNote>
  </div>
</template>
