<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import KxButton from '@kickside/ui-kit/KxButton.vue'
import EmptyState from '@kickside/ui-kit/EmptyState.vue'
import KxIconButton from '@kickside/ui-kit/KxIconButton.vue'
import KxNote from '@kickside/ui-kit/KxNote.vue'
import KxPill from '@kickside/ui-kit/KxPill.vue'
import KxSpinner from '@kickside/ui-kit/KxSpinner.vue'
import { latestRequest } from '@kickside/ui-kit/latestRequest'
import { names, runSteps } from '../api.ts'
import { pictureOf } from '../pictures.ts'
import { callsOf, goesOn, stepTitle, time } from '../text.ts'
import type { Step } from '../types.ts'
import { useChanges } from '../use-changes.ts'

// One run of an agent: its steps, and the page after each of them. A run that goes on grows while the person looks.
const props = defineProps<{ id: string }>()
const emit = defineEmits<{ back: [], remove: [] }>()

const steps = ref<Step[]>([])
const at = ref(0)
const picture = ref('')
// The step that the picture is from.
const from = ref(0)
const large = ref(false)
const problem = ref('')
const loaded = ref(false)
const mayDelete = ref(false)
// The person of the run, when it is somebody else.
const who = ref('')
const begin = latestRequest()
const step = computed<Step | undefined>(() => steps.value[at.value])
const calls = computed(() => (step.value ? callsOf(step.value) : []))
const title = computed(() => steps.value.find((s) => s.title)?.title || steps.value[0]?.url || 'A page')
const live = computed(() => {
  const last = steps.value.at(-1)
  return !!last && goesOn({ ended: last.kind === 'close', last_at: last.at }, last.kind === 'handoff')
})

async function load() {
  const current = begin()
  try {
    const found = await runSteps(props.id)
    if (found.actor && !who.value) who.value = (await names([found.actor]))[found.actor] || 'Another person'
    if (!current()) return
    const wasLast = at.value === steps.value.length - 1
    steps.value = found.steps
    mayDelete.value = found.can_delete === true
    problem.value = ''
    if (loaded.value && wasLast && live.value) await choose(steps.value.length - 1)
  } catch (cause) {
    if (!current()) return
    problem.value = (cause as Error).message
  }
  if (!loaded.value) {
    loaded.value = true
    await choose(live.value ? steps.value.length - 1 : 0)
  }
}

// A step without a picture of its own shows the page as it was before.
async function choose(index: number) {
  if (index < 0 || index >= steps.value.length) return
  at.value = index
  problem.value = ''
  const shown = steps.value.slice(0, index + 1).reverse().find((s) => s.has_picture)
  if (!shown) {
    picture.value = ''
    return
  }
  try {
    const found = await pictureOf(props.id, shown.step)
    if (at.value !== index) return
    picture.value = found
    from.value = shown.step
  } catch (cause) {
    if (at.value !== index) return
    picture.value = ''
    problem.value = (cause as Error).message
  }
}

function key(e: KeyboardEvent) {
  const by = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 }[e.key]
  if (!by) return
  e.preventDefault()
  void choose(at.value + by)
}

onMounted(load)
// A run that is over does not change any more.
useChanges(async () => { if (live.value || !loaded.value) await load() }, 0)
</script>

<template>
  <div class="bv br" :class="{ 'is-fit': !large }" @keydown="key">
    <header class="bs-head">
      <KxIconButton icon="tabler:arrow-left" label="Back" @click="emit('back')" />
      <h1 class="kx-cut" :title="title">{{ title }}</h1>
      <KxPill v-if="live" severity="info" dot>Going on now</KxPill>
      <span v-else-if="steps.length" class="bs-sub">{{ time(steps[0].at) }}</span>
      <KxIconButton v-if="mayDelete" variant="danger" icon="tabler:trash" label="Delete" class="bs-end" @click="emit('remove')" />
      <span v-if="steps.length" class="bs-time" :class="{ 'bs-end': !mayDelete }">{{ at + 1 }} of {{ steps.length }}</span>
      <KxIconButton variant="bordered" icon="tabler:chevron-left" label="Previous" :disabled="at < 1" @click="choose(at - 1)" />
      <KxIconButton variant="bordered" icon="tabler:chevron-right" label="Next" :disabled="at >= steps.length - 1" @click="choose(at + 1)" />
    </header>
    <KxSpinner v-if="!loaded" label="Loading steps" />
    <EmptyState v-else-if="!steps.length && problem" icon="tabler:alert-triangle" title="This history could not be read" :hint="problem" cta="Try again" @cta="load" />
    <EmptyState v-else-if="!steps.length" icon="tabler:history-off" title="This history is not there" hint="It was deleted, or its days are over." cta="Back" @cta="emit('back')" />
    <div v-else class="br-body">
      <ol class="br-steps" aria-label="Steps">
        <li v-for="(s, i) in steps" :key="s.step">
          <button class="br-step" type="button" :aria-current="i === at ? 'step' : undefined" @click="choose(i)">
            <span class="br-number">{{ s.step }}</span>
            <span class="br-text" :class="{ 'is-bad': !s.ok }" :title="stepTitle(s, who)">{{ stepTitle(s, who) }}</span>
          </button>
        </li>
      </ol>
      <div class="br-side">
        <KxNote v-if="problem" tone="error">{{ problem }}</KxNote>
        <div v-if="picture" class="bv-bar">
          <span class="bv-note is-first">{{ step && from !== step.step ? `This step has no picture. This is the page after step ${from}.` : '' }}</span>
          <KxButton variant="ghost" small :aria-pressed="large" @click="large = !large">{{ large ? 'Fit' : 'Enlarge' }}</KxButton>
        </div>
        <div class="bv-frame" :class="{ 'is-large': large }">
          <img v-if="picture" class="bv-picture" :src="picture" :style="large ? { width: 'max(100%, 900px)' } : {}" :alt="`The page after step ${from}`">
          <KxNote v-else>This step has no picture.</KxNote>
        </div>
        <dl v-if="step" class="br-facts">
          <template v-if="step.error"><dt>Problem</dt><dd class="is-bad">{{ step.error }}</dd></template>
          <template v-if="step.url"><dt>Page</dt><dd>{{ step.url }}</dd></template>
          <template v-if="calls.length"><dt>Steps</dt><dd><ol class="br-calls"><li v-for="(call, i) in calls" :key="i">{{ call }}</li></ol></dd></template>
          <template v-else-if="step.kind !== 'open' && (step.name || step.detail)"><dt>Call</dt><dd>{{ [step.name, step.detail].filter(Boolean).join(' ') }}</dd></template>
        </dl>
      </div>
    </div>
  </div>
</template>
