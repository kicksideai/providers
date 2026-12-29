<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { onUnmounted, ref, watch } from 'vue'
import { latestRequest } from '@kickside/ui-kit/latestRequest'
import { listControls } from '../api.ts'
import { aboutOf, nameOf } from '../controls.ts'
import type { Control, Handoff } from '../types.ts'

// The buttons and the fields of the page by name, for a screen reader, a keyboard, and a picture that is too small to press.
const props = defineProps<{ handoff: Handoff, tab: number, picture?: string, taken: number }>()
const emit = defineEmits<{ press: [control: Control] }>()

// A page that moves all the time gives a new list at most this often.
const EVERY_MS = 1000
const controls = ref<Control[]>([])
const more = ref(false)
const loaded = ref(false)
const problem = ref('')
const said = ref('')
const begin = latestRequest()
let timer: ReturnType<typeof setTimeout> | undefined
let last = -EVERY_MS

function countOf(list: Control[]) {
  const n = list.length
  if (n < 2) return n ? '1 button or field' : 'No buttons and no fields'
  return list.some((c) => c.role === 'link') ? `${n} buttons, fields and links` : `${n} buttons and fields`
}
const namesOf = (list: Control[]) => list.map((c) => `${c.role} ${c.name}`).join('\n')

async function read() {
  timer = undefined
  last = performance.now()
  const current = begin()
  try {
    const found = await listControls(props.handoff, props.tab)
    if (!current()) return
    if (!loaded.value || namesOf(found.controls) !== namesOf(controls.value)) said.value = countOf(found.controls)
    controls.value = found.controls
    more.value = found.more
    problem.value = ''
  } catch (cause) {
    if (current()) problem.value = (cause as Error).message
  }
  if (current()) loaded.value = true
}

// The picture tells that the page changed. A press can also change a part that the picture does not show.
watch(() => [props.picture, props.taken, props.tab], () => {
  timer ??= setTimeout(() => void read(), Math.max(0, last + EVERY_MS - performance.now()))
}, { immediate: true })
onUnmounted(() => {
  begin()
  clearTimeout(timer)
})
</script>

<template>
  <section class="bv-list" aria-label="Buttons and fields of the page">
    <p class="bs-muted" role="status">{{ problem || (loaded ? `${said}${more ? ', and the page has more' : ''}` : 'Reading the page…') }}</p>
    <ul>
      <li v-for="c in controls" :key="c.ref">
        <button type="button" class="bv-control" :disabled="c.disabled" :title="nameOf(c)" @click="emit('press', c)">
          <span>{{ nameOf(c) }}</span> <span v-if="aboutOf(c)" class="bs-muted">{{ aboutOf(c) }}</span>
        </button>
      </li>
    </ul>
  </section>
</template>
