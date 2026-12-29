<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { Icon } from '@iconify/vue'
import KxPill from '@kickside/ui-kit/KxPill.vue'
import { goesOn, place, resultOf, siteOf, time } from '../text.ts'
import type { Handoff, Run } from '../types.ts'
import Preview from './preview.vue'
import SiteIcon from './site-icon.vue'

// A run of somebody else says who it was.
defineProps<{ runs: Run[], icons: Record<string, string>, people: Record<string, string>, requests: Handoff[] }>()
const hostOf = (url: string) => url.replace(/^https?:\/\//, '').split(/[/?#]/)[0]
const SOURCES = { chat: 'Chat', workflow: 'Workflow' }
const emit = defineEmits<{ run: [id: string] }>()
</script>

<template>
  <ul>
    <li v-for="r in runs" :key="r.page_id">
      <button class="bs-run bs-row" type="button" @click="emit('run', r.page_id)">
        <Preview :run="r.page_id" :step="r.picture" />
        <span class="bs-name">
          <SiteIcon :icon="icons[hostOf(r.url)]" :name="siteOf(r.url)" />
          <span class="bs-line"><strong class="kx-cut" :title="r.title || r.url">{{ r.title || place(r.url) || 'A page' }}</strong><span v-if="r.title && r.title !== place(r.url)" class="bs-sub">{{ place(r.url) }}</span></span>
        </span>
        <span class="bs-muted kx-cut">{{ [r.actor && (people[r.actor] || 'Another person'), r.source && SOURCES[r.source]].filter(Boolean).join(', ') }}</span>
        <span class="bs-muted">{{ r.steps }} {{ r.steps === 1 ? 'step' : 'steps' }}</span>
        <span class="bs-when">
          <KxPill v-if="goesOn(r, requests.some((h) => h.page_id === r.page_id))" severity="info" dot>Going on now</KxPill>
          <template v-else>
            <span class="bs-muted">{{ time(r.started_at) }}</span>
            <KxPill v-if="resultOf(r)" :severity="resultOf(r).severity">{{ resultOf(r).label }}</KxPill>
          </template>
        </span>
        <Icon icon="tabler:chevron-right" aria-hidden="true" />
      </button>
    </li>
  </ul>
</template>
