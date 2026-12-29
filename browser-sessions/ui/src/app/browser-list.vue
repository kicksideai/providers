<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, ref } from 'vue'
import { Icon } from '@iconify/vue'
import EmptyState from '@kickside/ui-kit/EmptyState.vue'
import KxContextMenu from '@kickside/ui-kit/KxContextMenu.vue'
import KxIconButton from '@kickside/ui-kit/KxIconButton.vue'
import { menuOf } from '../menu.ts'
import { ago, day, place } from '../text.ts'
import type { Action, Browser } from '../types.ts'
import Preview from './preview.vue'
import SiteIcon from './site-icon.vue'
import StateTag from './state-tag.vue'

const props = defineProps<{ browsers: Browser[], filtered: boolean, now: number, opening: string }>()
const emit = defineEmits<{ show: [id: string], act: [what: Action, browser: Browser], new: [], clear: [] }>()

const menu = ref<{ id: string, x: number, y: number } | null>(null)
const items = computed(() => {
  const b = props.browsers.find((one) => one.browser_id === menu.value?.id)
  return b ? menuOf(b, (what) => emit('act', what, b)) : []
})

function openMenu(b: Browser, event: MouseEvent) {
  const box = (event.currentTarget as HTMLElement).getBoundingClientRect()
  menu.value = { id: b.browser_id, x: event.type === 'contextmenu' ? event.clientX : box.left, y: event.type === 'contextmenu' ? event.clientY : box.bottom }
}
</script>

<template>
  <EmptyState v-if="!browsers.length && filtered" icon="tabler:search-off" title="No browser matches" cta="Clear filters" @cta="emit('clear')" />
  <EmptyState v-else-if="!browsers.length" icon="tabler:browser" title="Make your first browser" hint="It opens a website, you sign in, and it keeps the sign-in for your agents." cta="New browser" cta-icon="tabler:plus" @cta="emit('new')" />
  <div v-else class="bs-table">
    <div class="bs-cols bs-row-head" aria-hidden="true"><span>Name</span><span>Last page</span><span>State</span><span>Kept until</span><span>Last used</span></div>
    <ul>
      <li v-for="b in browsers" :key="b.browser_id" class="bs-item" @contextmenu.prevent="openMenu(b, $event)">
        <button type="button" class="bs-cols bs-row" @click="emit('show', b.browser_id)">
          <span class="bs-name">
            <SiteIcon :icon="b.icon" :name="b.title" />
            <strong class="kx-cut" :title="b.title">{{ b.title }}</strong>
            <Icon v-if="!b.owner" icon="tabler:users" aria-label="Shared with you" />
          </span>
          <span class="bs-last">
            <Preview :run="b.preview?.run_id" :step="b.preview?.step" />
            <span class="bs-muted kx-cut" :title="b.preview?.title || undefined">{{ place(b.preview?.url) || b.site || 'No start page' }}</span>
          </span>
          <span><StateTag :browser="b" /></span>
          <span class="bs-muted">{{ b.expires_at ? day(b.expires_at) : '–' }}</span>
          <span class="bs-muted">{{ b.last_used_at ? ago(b.last_used_at, now) : 'Never' }}</span>
        </button>
        <span v-if="menuOf(b, () => {}).length" class="bs-dots" @click="openMenu(b, $event)"><KxIconButton icon="tabler:dots-vertical" size="sm" :label="`Actions for ${b.title}`" :spin="opening === b.browser_id" /></span>
      </li>
    </ul>
    <KxContextMenu v-if="menu && items.length" :x="menu.x" :y="menu.y" :items="items" @close="menu = null" />
  </div>
</template>
