<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, ref } from 'vue'
import Select from 'primevue/select'
import Textarea from 'primevue/textarea'
import KxButton from '@kickside/ui-kit/KxButton.vue'
import KxFormField from '@kickside/ui-kit/KxFormField.vue'
import KxIconButton from '@kickside/ui-kit/KxIconButton.vue'
import KxTextInput from '@kickside/ui-kit/KxTextInput.vue'
import KxToggle from '@kickside/ui-kit/KxToggle.vue'
import type { Check, ProtectedStep } from '../types.ts'
import { useOverlayPlace } from '../use-overlay-place.ts'

// The steps that an agent never does without the person. Each one has the pages and the buttons that it is about.
const steps = defineModel<ProtectedStep[]>({ required: true })
// usual has the steps of a new browser.
const props = defineProps<{ checks: Check[], usual: ProtectedStep[] }>()
const open = ref(-1)
const { root, place } = useOverlayPlace()

// An empty line stays while the person types. The server leaves it out.
const lines = (value: unknown) => String(value).split('\n')
const filled = (list: string[]) => list.map((line) => line.trim()).filter(Boolean).join(', ')
const about = (s: ProtectedStep) => [
  filled(s.buttons) ? `Buttons: ${filled(s.buttons)}` : 'Each button and link',
  filled(s.pages) ? `on pages with ${filled(s.pages)}` : 'on each page',
].join(' ')
const NONE = 'none'
// A check whose module is gone stays in the list of its step, so that the person can see it and choose another one.
const checkers = (s: ProtectedStep) => [{ value: NONE, label: 'Nothing, ask me' }, ...props.checks.map((c) => ({ value: c.id, label: c.title })),
  ...(s.check && !props.checks.some((c) => c.id === s.check) ? [{ value: s.check, label: 'A check that is no longer installed' }] : [])]

function change(at: number, part: Partial<ProtectedStep>) {
  steps.value = steps.value.map((s, i) => (i === at ? { ...s, ...part } : s))
}
function add() {
  open.value = steps.value.length
  steps.value = [...steps.value, { id: '', title: '', on: true, pages: [], buttons: [] }]
}
const gone = computed(() => props.usual.filter((s) => !steps.value.some((one) => one.id === s.id)))
function remove(at: number) {
  open.value = -1
  steps.value = steps.value.filter((_, i) => i !== at)
}
</script>

<template>
  <div ref="root" class="bs-steps">
    <article v-for="(s, at) in steps" :key="s.id || at" class="bs-step">
      <div class="bs-step-head">
        <KxToggle :model-value="s.on" :aria-label="`Ask before: ${s.title || 'new step'}`" @update:model-value="change(at, { on: $event })" />
        <span class="bs-line"><strong>{{ s.title || 'New step' }}</strong><span class="bs-sub" :title="about(s)">{{ about(s) }}</span></span>
        <KxIconButton size="sm" :icon="open === at ? 'tabler:chevron-up' : 'tabler:pencil'" :label="open === at ? 'Close' : `Change ${s.title || 'new step'}`" @click="open = open === at ? -1 : at" />
        <KxIconButton size="sm" variant="danger" icon="tabler:trash" :label="`Remove ${s.title || 'new step'}`" @click="remove(at)" />
      </div>
      <div v-if="open === at" class="bs-step-form">
        <KxFormField label="Name"><KxTextInput :model-value="s.title" placeholder="Send money" @update:model-value="change(at, { title: String($event) })" /></KxFormField>
        <KxFormField label="Buttons with these words" help="One in each line"><Textarea rows="3" :model-value="s.buttons.join('\n')" placeholder="Send" @update:model-value="change(at, { buttons: lines($event) })" /></KxFormField>
        <KxFormField label="Pages with this in the address" help="One in each line"><Textarea rows="3" :model-value="s.pages.join('\n')" placeholder="/transfer" @update:model-value="change(at, { pages: lines($event) })" /></KxFormField>
        <KxFormField v-if="checks.length || s.check" label="Check first with"><Select :append-to="place" option-label="label" option-value="value" :model-value="s.check || NONE" :options="checkers(s)" @update:model-value="change(at, { check: $event === NONE ? undefined : $event })" /></KxFormField>
      </div>
    </article>
    <div class="bs-add">
      <KxButton variant="ghost" small icon="tabler:plus" @click="add">Add a step</KxButton>
      <KxButton v-if="gone.length" variant="ghost" small icon="tabler:restore" @click="steps = [...gone, ...steps]">Bring back {{ gone.map((s) => `“${s.title}”`).join(' and ') }}</KxButton>
    </div>
  </div>
  <p class="bs-muted">The words are English. For a website in another language, add its own words, such as “Jetzt kaufen”.</p>
</template>
