<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import EmptyState from '@kickside/ui-kit/EmptyState.vue'
import KxCountPill from '@kickside/ui-kit/KxCountPill.vue'
import KxNote from '@kickside/ui-kit/KxNote.vue'
import KxSpinner from '@kickside/ui-kit/KxSpinner.vue'
import { getDefaults } from '../api.ts'
import type { Browser, Handoff, Run } from '../types.ts'
import { useRuns } from '../use-runs.ts'
import RunList from './run-list.vue'
import SiteIcon from './site-icon.vue'

// What the agents did, by browser. The browser with the newest run stands first.
const props = defineProps<{ browsers: Browser[], requests: Handoff[], query: string, session: string }>()
const emit = defineEmits<{ run: [id: string] }>()

const FEW = 6
const whole = ref(new Set<string>())
const { runs, icons, people, cut, loaded, error, refresh, older } = useRuns(() => props.browsers.find((b) => b.session === props.session)?.browser_id)
// How long the app keeps a run. A browser can have its own days.
const days = ref<number>()
onMounted(async () => { days.value = (await getDefaults().catch(() => undefined))?.history_days })

const groups = computed(() => {
  const words = props.query.trim().toLowerCase()
  const by = new Map<string, { title: string, icon?: string, runs: Run[] }>()
  for (const r of runs.value) {
    const key = r.session || ''
    const browser = props.browsers.find((b) => b.session === key)
    const title = browser?.title || (key ? 'A deleted browser' : 'Without a browser')
    if ((props.session && key !== props.session) || !`${title} ${r.title} ${r.url}`.toLowerCase().includes(words)) continue
    if (!by.has(key)) by.set(key, { icon: browser?.icon, title, runs: [] })
    by.get(key)!.runs.push(r)
  }
  return [...by.entries()].map(([key, group]) => ({ key, ...group }))
})
const shown = (key: string, all: Run[]) => (props.query.trim() || props.session || whole.value.has(key) ? all : all.slice(0, FEW))
</script>

<template>
  <KxSpinner v-if="!loaded" label="Loading history" />
  <EmptyState v-else-if="error && !runs.length" icon="tabler:plug-connected-x" tone="error" title="The history could not be loaded" :hint="error" cta="Try again" @cta="refresh" />
  <EmptyState v-else-if="!runs.length" icon="tabler:history" title="No history yet" hint="Each page that an agent opens is kept here for some days, with a picture of each step." />
  <EmptyState v-else-if="!groups.length" icon="tabler:search-off" title="Nothing matches" :hint="cut ? `Only the newest ${runs.length} pages are searched.` : ''" :cta="cut ? 'Search older pages' : undefined" @cta="older" />
  <template v-else>
    <KxNote v-if="error" tone="error">{{ error }}</KxNote>
    <section v-for="g in groups" :key="g.key" class="bs-group">
      <h2><SiteIcon :icon="g.icon" :name="g.key && g.title" /><span class="kx-cut">{{ g.title }}</span><KxCountPill :value="g.runs.length" /></h2>
      <RunList :runs="shown(g.key, g.runs)" :icons="icons" :people="people" :requests="requests" @run="emit('run', $event)" />
      <button v-if="shown(g.key, g.runs).length < g.runs.length" type="button" class="bs-more" @click="whole = new Set([...whole, g.key])">Show all {{ g.runs.length }}</button>
    </section>
    <button v-if="cut" type="button" class="bs-more" @click="older">Show older pages</button>
    <p v-else-if="days" class="bs-muted bs-kept">Kept for {{ days }} {{ days === 1 ? 'day' : 'days' }}, or as long as the settings of a browser say.</p>
  </template>
</template>
