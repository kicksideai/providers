<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { Icon } from '@iconify/vue'

// Compact status pill styled with KickSide --p-* theme tokens (PrimeVue-free).
withDefaults(defineProps<{
  severity?: 'secondary' | 'success' | 'danger' | 'warn' | 'info'
  icon?: string
  dot?: boolean
}>(), { severity: 'secondary' })
</script>

<template>
  <span class="kp-pill" :class="`kp-pill-${severity}`">
    <span v-if="dot" class="kp-pill-dot" aria-hidden="true" />
    <Icon v-else-if="icon" :icon="icon" aria-hidden="true" />
    <slot />
  </span>
</template>
