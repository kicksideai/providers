<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { loadByTagName } from '@wippy-fe/proxy'
import KxNotice from '@kickside/ui-kit/KxNotice.vue'

// The Share window of KickSide. It has its own frame.
const props = defineProps<{ id: string, title: string }>()
const emit = defineEmits<{ close: [] }>()
const place = ref<HTMLElement | null>(null)
const problem = ref('')

onMounted(async () => {
  try {
    await loadByTagName('kickside-share', { timeoutMs: 8000 })
  } catch {
    problem.value = 'The Share window did not load. Try again later.'
    return
  }
  const id = encodeURIComponent(props.id)
  const popup = document.createElement('kickside-share')
  popup.setAttribute('config', JSON.stringify({ resource_id: props.id, title: props.title, access_url: `/api/v1/component-access/grants/${id}`, share_url: `/api/v1/component-access/share/${id}` }))
  popup.style.display = 'block'
  popup.addEventListener('close', () => emit('close'))
  place.value?.appendChild(popup)
})
</script>

<template>
  <div ref="place"><KxNotice v-if="problem" severity="danger" class="bs-notice" @dismiss="emit('close')">{{ problem }}</KxNotice></div>
</template>
