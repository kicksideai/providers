<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { Icon } from '@iconify/vue'
import KxButton from '@kickside/ui-kit/KxButton.vue'
import { left, saidOf, titleOf } from '../text.ts'
import type { Handoff } from '../types.ts'

// The pages that wait for the person. They stand first, because the agent waits too.
defineProps<{ requests: Handoff[], now: number, named?: boolean }>()
const emit = defineEmits<{ take: [request: Handoff] }>()
</script>

<template>
  <section class="bs-needs" aria-label="Needs you">
    <ul>
      <li v-for="h in requests" :key="h.handoff_id" class="bs-need">
        <Icon icon="tabler:user-question" aria-hidden="true" />
        <span class="bs-line"><strong>{{ titleOf(h) }}</strong><span class="bs-sub" :title="saidOf(h)">{{ [named && h.title, saidOf(h)].filter(Boolean).join(': ') }}</span></span>
        <span class="bs-time">{{ left(h.expires_at, now) }}</span>
        <KxButton small @click="emit('take', h)">Open</KxButton>
      </li>
    </ul>
  </section>
</template>
