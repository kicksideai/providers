<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { onMounted, onUnmounted, ref, watch } from 'vue'
import { Icon } from '@iconify/vue'
import { pictureOf } from '../pictures.ts'

// The small picture of a page. It loads when it comes into view.
const props = defineProps<{ run?: string, step?: number }>()
const box = ref<HTMLElement | null>(null)
const picture = ref('')
let seen = false

async function load() {
  const { run, step } = props
  if (!seen) return
  if (!run || !step) {
    picture.value = ''
    return
  }
  const found = await pictureOf(run, step).catch(() => '')
  if (run === props.run && step === props.step) picture.value = found
}

const watcher = new IntersectionObserver((entries) => {
  if (!entries.some((e) => e.isIntersecting)) return
  seen = true
  watcher.disconnect()
  void load()
})
onMounted(() => watcher.observe(box.value!))
onUnmounted(() => watcher.disconnect())
watch(() => [props.run, props.step], load)
</script>

<template>
  <span ref="box" class="bs-preview" aria-hidden="true">
    <img v-if="picture" :src="picture" alt="">
    <Icon v-else icon="tabler:browser" />
  </span>
</template>
