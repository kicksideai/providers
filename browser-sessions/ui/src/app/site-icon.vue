<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { ref, watch } from 'vue'
import { Icon } from '@iconify/vue'

// The icon of a website. A site without one shows its first letter.
const props = defineProps<{ icon?: string, name: string }>()
const broken = ref(false)
watch(() => props.icon, () => { broken.value = false })
</script>

<template>
  <span class="bs-icon" aria-hidden="true">
    <img v-if="icon && !broken" :src="icon" alt="" @error="broken = true">
    <template v-else-if="name">{{ [...name][0].toUpperCase() }}</template>
    <Icon v-else icon="tabler:world" />
  </span>
</template>
