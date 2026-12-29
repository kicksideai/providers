<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { onMounted, ref } from 'vue'
import KxButton from '@kickside/ui-kit/KxButton.vue'
import { attach } from '../api.ts'
import { beside } from '../beside.ts'
import type { Box, ChoiceFile, Handoff } from '../types.ts'

// The page asks for a file. The person takes it from their own device, and only the website gets it.
const props = defineProps<{ file: ChoiceFile, handoff: Handoff, box?: Box, picture: HTMLImageElement, width: number }>()
const emit = defineEmits<{ choose: [attached: boolean] }>()

const MOST_BYTES = 20 * 1024 * 1024
const MOST_FILES = 20
const form = ref<HTMLFormElement | null>(null)
const files = ref<File[]>([])
const sent = ref(0)
const sending = ref(false)
const problem = ref('')
const placement = ref<Record<string, string>>({ visibility: 'hidden' })

function pick(e: Event) {
  files.value = [...(e.target as HTMLInputElement).files ?? []]
  sent.value = 0
  const bytes = files.value.reduce((sum, f) => sum + f.size, 0)
  problem.value = files.value.length > MOST_FILES ? `Choose at most ${MOST_FILES} files.` : bytes > MOST_BYTES ? 'Choose files of at most 20 MB together.' : ''
}

async function give() {
  sending.value = true
  problem.value = ''
  const all = files.value.reduce((sum, f) => sum + f.size, 0) || 1
  // A try that stopped can have left a part of a file. The files of this one stand alone.
  const selection = `${Date.now()}`
  let before = 0
  try {
    for (const file of files.value) {
      await attach(props.handoff, file, selection, (bytes) => { sent.value = Math.floor(((before + bytes) / all) * 100) })
      before += file.size
    }
    emit('choose', true)
  } catch (cause) {
    problem.value = (cause as Error).message
  }
  sending.value = false
}

// A field that never stands on the page has no place, and then the window stands in the upper middle.
onMounted(() => {
  placement.value = beside(form.value!, props.box ?? { x: props.width * 0.35, y: 80, width: 0, height: 0 }, props.picture, props.width)
})
</script>

<template>
  <form ref="form" class="bv-choice bv-files" aria-label="The website asks for a file" :style="placement" @submit.prevent="give" @keydown.esc.prevent="emit('choose', false)">
    <strong>{{ file.multiple ? 'The website asks for files' : 'The website asks for a file' }}</strong>
    <input type="file" :multiple="file.multiple" :accept="file.accept" :disabled="sending" aria-label="From your device" @change="pick">
    <p v-if="problem" class="bv-warn" role="alert">{{ problem }}</p>
    <div class="bv-buttons">
      <KxButton variant="ghost" small :disabled="sending" @click="emit('choose', false)">Cancel</KxButton>
      <KxButton type="submit" small :disabled="!files.length || !!problem && !sent" :loading="sending">{{ sending ? `Sending, ${sent} %` : 'Give to the website' }}</KxButton>
    </div>
  </form>
</template>
