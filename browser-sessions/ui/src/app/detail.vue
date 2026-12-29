<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import EmptyState from '@kickside/ui-kit/EmptyState.vue'
import KxButton from '@kickside/ui-kit/KxButton.vue'
import KxContextMenu from '@kickside/ui-kit/KxContextMenu.vue'
import KxIconButton from '@kickside/ui-kit/KxIconButton.vue'
import KxNote from '@kickside/ui-kit/KxNote.vue'
import KxSpinner from '@kickside/ui-kit/KxSpinner.vue'
import KxTabs from '@kickside/ui-kit/KxTabs.vue'
import { names, sharedWith } from '../api.ts'
import { menuOf } from '../menu.ts'
import { ago, day, place } from '../text.ts'
import type { Action, Browser, Handoff } from '../types.ts'
import { useRuns } from '../use-runs.ts'
import Requests from './requests.vue'
import RunList from './run-list.vue'
import SiteIcon from './site-icon.vue'
import BrowserSettings from './settings.vue'
import StateTag from './state-tag.vue'

// One browser: its sign-in, its history, who may use it, and its settings.
const props = defineProps<{ browser: Browser, requests: Handoff[], now: number, opening: boolean, settings: boolean }>()
const emit = defineEmits<{ back: [], tab: [settings: boolean], act: [what: Action], take: [request: Handoff], run: [id: string], changed: [], unsaved: [yes: boolean] }>()

const { runs, icons, people, cut, loaded, error, refresh, older } = useRuns(() => props.browser.browser_id)
const menu = ref<{ x: number, y: number } | null>(null)
// Open and Share stand beside the menu.
const items = computed(() => menuOf(props.browser, (what) => emit('act', what)).filter((item) => !['Open', 'Sign in', 'Share'].includes(item.label)))
const tabs = computed(() => [{ id: 'history', label: 'History', icon: 'tabler:history' }, ...(props.browser.can_manage ? [{ id: 'settings', label: 'Settings', icon: 'tabler:settings' }] : [])])
// Who else is in: the number of people and groups for the ones who may share it, and the owner for the others.
const others = ref(0)
const owner = ref('')
onMounted(async () => {
  const { browser } = props
  if (browser.can_manage) others.value = await sharedWith(browser.browser_id)
  if (browser.owner_id) owner.value = (await names([browser.owner_id]))[browser.owner_id] || ''
})
const role = computed(() => {
  if (props.browser.owner) return ''
  const by = owner.value ? `Shared by ${owner.value}` : 'Shared with you'
  return props.browser.can_manage ? `${by}. You can change it.` : props.browser.can_use ? `${by}. Your agents can use it.` : `${by} to view.`
})
const facts = computed(() => [
  props.browser.preview ? `last page ${place(props.browser.preview.url)}` : props.browser.site || 'No start page',
  props.browser.expires_at && `kept until ${day(props.browser.expires_at)}`,
  props.browser.last_used_at ? `last used ${ago(props.browser.last_used_at, props.now)}` : 'never used',
  role.value,
].filter(Boolean).join(' · '))

function openMenu(event: MouseEvent) {
  const box = (event.currentTarget as HTMLElement).getBoundingClientRect()
  menu.value = { x: box.left, y: box.bottom }
}
</script>

<template>
  <div class="bs-page">
    <header class="bs-head">
      <KxIconButton icon="tabler:arrow-left" label="Back" @click="emit('back')" />
      <SiteIcon :icon="browser.icon" :name="browser.title" />
      <h1 class="kx-cut" :title="browser.title">{{ browser.title }}</h1>
      <StateTag :browser="browser" />
      <span class="bs-sub">{{ facts }}</span>
      <KxButton v-if="browser.can_manage" variant="ghost" icon="tabler:share" class="bs-end" @click="emit('act', 'share')">{{ others ? `Shared with ${others}` : 'Share' }}</KxButton>
      <KxButton v-if="browser.can_use && !browser.waiting" :loading="opening" :disabled="!browser.site" :title="browser.site ? undefined : 'Give it a start page first, in the settings.'" @click="emit('act', 'open')">{{ browser.signed_in ? 'Open' : 'Sign in' }}</KxButton>
      <span v-if="items.length" @click="openMenu"><KxIconButton variant="bordered" icon="tabler:dots-vertical" label="More actions" /></span>
    </header>
    <KxTabs v-if="tabs.length > 1" class="bs-tabs" :tabs="tabs" :active="settings && browser.can_manage ? 'settings' : 'history'" @select="emit('tab', $event === 'settings')" />
    <div class="bs-scroll">
      <Requests v-if="requests.length" :requests="requests" :now="now" @take="emit('take', $event)" />
      <BrowserSettings v-if="settings && browser.can_manage" :id="browser.browser_id" :session="browser.session" @changed="emit('changed')" @unsaved="emit('unsaved', $event)" />
      <KxSpinner v-else-if="!loaded || (opening && !runs.length)" :label="opening ? `Opening ${browser.site || 'the website'}` : 'Loading history'" />
      <EmptyState v-else-if="error && !runs.length" icon="tabler:plug-connected-x" tone="error" title="The history could not be loaded" :hint="error" cta="Try again" @cta="refresh" />
      <EmptyState v-else-if="!runs.length" icon="tabler:history" title="No history yet" hint="Each page that an agent opens in this browser is kept here for some days, with a picture of each step." />
      <template v-else>
        <KxNote v-if="error" tone="error">{{ error }}</KxNote>
        <RunList :runs="runs" :icons="icons" :people="people" :requests="requests" @run="emit('run', $event)" />
        <button v-if="cut" type="button" class="bs-more" @click="older">Show older pages</button>
      </template>
    </div>
    <KxContextMenu v-if="menu" :x="menu.x" :y="menu.y" :items="items" @close="menu = null" />
  </div>
</template>
