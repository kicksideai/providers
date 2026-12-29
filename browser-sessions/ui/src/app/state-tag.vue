<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed } from 'vue'
import KxPill from '@kickside/ui-kit/KxPill.vue'
import { stateOf } from '../text.ts'
import type { Browser } from '../types.ts'

const props = defineProps<{ browser: Browser }>()
const state = computed(() => stateOf(props.browser))
</script>

<template>
  <KxPill :severity="state.severity" dot class="bs-state">{{ state.label }}</KxPill>
</template>
