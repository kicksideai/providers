<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, ref } from 'vue'
import { Icon } from '@iconify/vue'
import Select from 'primevue/select'
import KxButton from '@kickside/ui-kit/KxButton.vue'
import KxSearchField from '@kickside/ui-kit/KxSearchField.vue'
import KxSegmented from '@kickside/ui-kit/KxSegmented.vue'
import type { Action, Browser, Handoff } from '../types.ts'
import BrowserList from './browser-list.vue'
import History from './history.vue'
import NewBrowser from './new-browser.vue'
import Requests from './requests.vue'

// The first place of the page: the browsers, or what the agents did in them.
const props = defineProps<{ browsers: Browser[], requests: Handoff[], now: number, opening: string, history: boolean }>()
const emit = defineEmits<{ tab: [at: 'browsers' | 'history'], show: [id: string], take: [request: Handoff], run: [id: string], act: [what: Action, browser: Browser], created: [browser: Browser, signIn: boolean] }>()

const query = ref('')
// A Select shows an empty value as nothing chosen, so all browsers have a value too.
// No browser and no state has this name.
const ALL = '*'
const state = ref(ALL)
const chosen = ref(ALL)
const making = ref(false)

const views = computed(() => [{ value: 'browsers', label: 'Browsers', count: props.browsers.length }, { value: 'history', label: 'History' }])
const STATES = [
  { value: ALL, label: 'All browsers' },
  { value: 'in', label: 'Signed in' },
  { value: 'out', label: 'Not signed in' },
  { value: 'mine', label: 'My browsers' },
  { value: 'shared', label: 'Shared with me' },
]
const sessions = computed(() => [{ value: ALL, label: 'All browsers' }, ...props.browsers.map((b) => ({ value: b.session, label: b.title }))])
// A browser that was deleted is no choice any more.
const session = computed({ get: () => (props.browsers.some((b) => b.session === chosen.value) ? chosen.value : ALL), set: (one) => { chosen.value = one } })
const IS: Record<string, (b: Browser) => boolean> = { in: (b) => b.signed_in, out: (b) => !b.signed_in, mine: (b) => b.owner, shared: (b) => !b.owner }
const listed = computed(() => {
  const words = query.value.trim().toLowerCase()
  // One that waits for the person stands first.
  return props.browsers.filter((b) => (IS[state.value]?.(b) ?? true) && `${b.title} ${b.site}`.toLowerCase().includes(words)).sort((a, b) => Number(!!b.waiting) - Number(!!a.waiting))
})
const filtered = computed(() => !!(query.value.trim() || state.value !== ALL))

function clear() {
  query.value = ''
  state.value = ALL
}
</script>

<template>
  <div class="bs-page">
    <header class="bs-head">
      <span class="bs-head-id"><span class="bs-head-ico"><Icon icon="tabler:browser" aria-hidden="true" /></span><h1>Browser</h1></span>
      <KxSegmented :model-value="history ? 'history' : 'browsers'" label="Show" :options="views" @update:model-value="emit('tab', $event as 'browsers' | 'history')" />
      <KxSearchField v-model="query" class="bs-search" :placeholder="history ? 'Search history' : 'Search browsers'" />
      <Select v-if="history" v-model="session" append-to="self" option-label="label" option-value="value" aria-label="Browser" :options="sessions" />
      <Select v-else v-model="state" append-to="self" option-label="label" option-value="value" aria-label="Filter" :options="STATES" />
      <KxButton icon="tabler:plus" class="bs-end" @click="making = true">New browser</KxButton>
    </header>
    <div class="bs-scroll">
      <Requests v-if="requests.length" :requests="requests" :now="now" named @take="emit('take', $event)" />
      <History v-if="history" :browsers="browsers" :requests="requests" :query="query" :session="session === ALL ? '' : session" @run="emit('run', $event)" />
      <BrowserList v-else :browsers="listed" :filtered="filtered" :now="now" :opening="opening" @show="emit('show', $event)" @act="(what, b) => emit('act', what, b)" @new="making = true" @clear="clear" />
    </div>
    <NewBrowser :open="making" @close="making = false" @created="(b, signIn) => { making = false; emit('created', b, signIn) }" />
  </div>
</template>
