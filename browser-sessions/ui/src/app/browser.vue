<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, defineAsyncComponent, nextTick, ref, watch } from 'vue'
import { useEvents, useProps } from '@wippy-fe/webcomponent-vue'
import EmptyState from '@kickside/ui-kit/EmptyState.vue'
import KxConfirm from '@kickside/ui-kit/KxConfirm.vue'
import KxNotice from '@kickside/ui-kit/KxNotice.vue'
import KxSpinner from '@kickside/ui-kit/KxSpinner.vue'
import { type ServerError, deleteBrowser, deleteRun, signOut, start } from '../api.ts'
import { type Route, formatRoute, parseRoute } from '../route.ts'
import { endOf, explain, ofCard } from '../text.ts'
import type { Action, Browser, ComponentEvents, ComponentProps, End, Handoff } from '../types.ts'
import { useBrowsers } from '../use-browsers.ts'
import BrowserHome from './home.vue'
import RequestCard from './card.vue'
import SharePopup from './share.vue'

// The whole page. The host owns the address, and each place of the page has one.
const BrowserDetail = defineAsyncComponent(() => import('./detail.vue'))
const RunView = defineAsyncComponent(() => import('./run.vue'))
const PageViewer = defineAsyncComponent(() => import('./viewer.vue'))

interface Question { title: string, text: string, label: string, icon: string, danger: boolean, run: () => Promise<void> | void }

const props = useProps<ComponentProps>()
const emit = useEvents<ComponentEvents>()
const card = ofCard(props.value.dataMeta)
const { browsers, requests, loaded, error, now, refresh } = useBrowsers()

const route = ref<Route>(parseRoute(props.value.route || props.value.componentId))
const problem = ref('')
// What became of the page that the person gave back.
const told = ref('')
const opening = ref('')
const sharing = ref<Browser | null>(null)
const question = ref<Question | null>(null)
const asking = ref(false)

const browser = computed(() => {
  const at = route.value
  return at.at === 'browser' ? browsers.value.find((b) => b.browser_id === at.id) : undefined
})
const request = computed(() => {
  const at = route.value
  return at.at === 'request' ? requests.value.find((h) => h.handoff_id === at.id) : undefined
})

watch(() => props.value.route, (path) => { route.value = parseRoute(path) })
// The app gives the same address back after a move here.
watch(() => formatRoute(route.value), () => { problem.value = told.value = '' })

// The place that a run was opened from.
const before = ref<Route>({ at: 'history' })

// The settings that the person changed and did not save go only when they say so.
const unsaved = ref(false)
function go(next: Route) {
  if (unsaved.value) {
    question.value = { title: 'Leave without saving?', label: 'Leave', icon: 'tabler:alert-triangle', danger: true, text: 'What you changed in the settings is not saved.', run: () => { unsaved.value = false; go(next) } }
    return
  }
  if (next.at === 'run' && route.value.at !== 'run') before.value = route.value
  route.value = next
  emit('navigate', { path: formatRoute(next) })
}
const show = (id: string) => go({ at: 'browser', id })
const take = (h: Handoff) => go({ at: 'request', id: h.handoff_id })

async function open(b: Browser, fresh = false) {
  if (opening.value) return
  opening.value = b.browser_id
  problem.value = ''
  try {
    const made = { ...await start(b.browser_id, fresh), browser_id: b.browser_id, title: b.title }
    requests.value = [...requests.value.filter((h) => h.handoff_id !== made.handoff_id), made]
    take(made)
    // A list that was asked for before does not know this page.
    void refresh()
  } catch (cause) {
    problem.value = explain(cause as ServerError)
  }
  opening.value = ''
}

// A new browser goes to its sign-in at once.
function created(b: Browser, signIn: boolean) {
  browsers.value = [...browsers.value, b]
  show(b.browser_id)
  if (signIn && b.start_url) void open(b)
}

const ACTIONS: Record<Action, (b: Browser) => void> = {
  open: (b) => void open(b),
  'sign-in-again': (b) => void open(b, true),
  settings: (b) => go({ at: 'browser', id: b.browser_id, settings: true }),
  share: (b) => {
    question.value = {
      title: `Share ${b.title}?`, label: 'Choose people', icon: 'tabler:share', danger: false, run: () => { sharing.value = b },
      text: `Read shows its history, with pictures. Write lets them and their agents use it, signed in as ${b.owner ? 'you' : 'its owner'}${b.site ? ` on ${b.site}` : ''}. Admin lets them change its settings, also what it asks you before, and share it with others. Give Read together with each of the others. Nobody sees your password.`,
    }
  },
  'sign-out': (b) => {
    question.value = {
      title: 'Delete this sign-in?', label: 'Delete sign-in', icon: 'tabler:logout', danger: true, run: async () => { await signOut(b.browser_id) },
      text: 'Agents can no longer go on as you. To end it on the website too, sign out there.',
    }
  },
  delete: (b) => {
    question.value = {
      title: `Delete ${b.title}?`, label: 'Delete browser', icon: 'tabler:trash', danger: true, text: 'Its sign-in and its history are deleted, for each person who uses it.',
      run: async () => {
        await deleteBrowser(b.browser_id)
        unsaved.value = false
        browsers.value = browsers.value.filter((one) => one.browser_id !== b.browser_id)
        go({ at: 'browsers' })
      },
    }
  },
}

function removeRun(id: string) {
  question.value = {
    title: 'Delete this history?', label: 'Delete', icon: 'tabler:trash', danger: true, text: 'Its steps and pictures are deleted.',
    run: async () => {
      await deleteRun(id)
      go(before.value)
    },
  }
}

async function answer() {
  asking.value = true
  problem.value = ''
  try {
    await question.value?.run()
    void refresh()
  } catch (cause) {
    problem.value = (cause as Error).message
  }
  asking.value = false
  question.value = null
}

async function over(end?: End) {
  const { browser_id: id, own } = request.value ?? {}
  go(id ? { at: 'browser', id } : { at: 'browsers' })
  void refresh()
  await nextTick()
  if (end === 'ended') problem.value = endOf(end)
  else if (end) told.value = endOf(end, own)
}
</script>

<template>
  <RequestCard v-if="card" :card="card" :requests="requests" :loaded="loaded" :error="error" />
  <div v-else class="bs">
    <KxNotice v-if="told" severity="success" class="bs-notice" @dismiss="told = ''">{{ told }}</KxNotice>
    <KxNotice v-if="problem" severity="danger" class="bs-notice" @dismiss="problem = ''">{{ problem }}</KxNotice>
    <KxNotice v-if="error && browsers.length" severity="danger" class="bs-notice">The list could not be brought up to date. {{ error }}</KxNotice>
    <KxSpinner v-if="!loaded" label="Loading browsers" />
    <EmptyState v-else-if="error && !browsers.length" icon="tabler:plug-connected-x" tone="error" title="The browsers could not be loaded" :hint="error" cta="Try again" @cta="refresh" />
    <PageViewer v-else-if="request" :key="request.handoff_id" :handoff="request" :card="false" @over="over" @back="over()" />
    <EmptyState v-else-if="route.at === 'request'" icon="tabler:circle-check" title="This page no longer waits for you" cta="All browsers" @cta="go({ at: 'browsers' })" />
    <RunView v-else-if="route.at === 'run'" :id="route.id" :key="route.id" @back="go(before)" @remove="removeRun(route.id)" />
    <BrowserDetail
      v-else-if="route.at === 'browser' && browser" :key="browser.browser_id" :browser="browser" :requests="requests.filter((h) => h.browser_id === browser!.browser_id)" :now="now" :opening="opening === browser.browser_id" :settings="!!route.settings"
      @back="go({ at: 'browsers' })" @tab="go({ at: 'browser', id: browser.browser_id, settings: $event })" @act="ACTIONS[$event](browser!)" @take="take" @run="go({ at: 'run', id: $event })" @changed="refresh" @unsaved="unsaved = $event"
    />
    <EmptyState v-else-if="route.at === 'browser'" icon="tabler:browser-x" title="This browser is not there" hint="It was deleted, or nobody shares it with you." cta="All browsers" @cta="go({ at: 'browsers' })" />
    <BrowserHome v-else :browsers="browsers" :requests="requests" :now="now" :opening="opening" :history="route.at === 'history'" @tab="go({ at: $event })" @show="show" @take="take" @run="go({ at: 'run', id: $event })" @act="(what, b) => ACTIONS[what](b)" @created="created" />

    <KxConfirm v-if="question" open :title="question.title" :icon="question.icon" :danger="question.danger" :busy="asking" :confirm-label="question.label" @confirm="answer" @cancel="question = null">{{ question.text }}</KxConfirm>
    <SharePopup v-if="sharing" :id="sharing.browser_id" :title="sharing.title" @close="sharing = null; refresh()" />
  </div>
</template>
