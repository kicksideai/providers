<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { Icon } from '@iconify/vue'

// Rail navigation entry matching @kickside/ui-kit KxRailItem (.kx-rail-item).
defineProps<{
  label: string
  icon?: string
  active?: boolean
  count?: number
}>()
const emit = defineEmits<{ (e: 'select'): void }>()
</script>

<template>
  <button
    type="button"
    class="kx-rail-item"
    :class="{ on: active }"
    :aria-current="active ? 'page' : undefined"
    @click="emit('select')"
  >
    <Icon v-if="icon" :icon="icon" aria-hidden="true" />
    <span class="kx-cut">{{ label }}</span>
    <span v-if="typeof count === 'number' && count > 0" class="kx-rail-count">{{ count }}</span>
  </button>
</template>
