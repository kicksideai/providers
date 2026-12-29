<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, toRaw, watch } from 'vue'
import KxButton from '@kickside/ui-kit/KxButton.vue'
import KxFormField from '@kickside/ui-kit/KxFormField.vue'
import KxNote from '@kickside/ui-kit/KxNote.vue'
import KxTextInput from '@kickside/ui-kit/KxTextInput.vue'
import { getBrowser, getDefaults, updateBrowser } from '../api.ts'
import { changes, fieldsOf, missing } from '../fields.ts'
import type { Browser, Defaults } from '../types.ts'
import BrowserForm from './browser-form.vue'

const props = defineProps<{ id: string, session: string }>()
const emit = defineEmits<{ changed: [], unsaved: [yes: boolean] }>()

const fields = ref(fieldsOf({}))
const before = ref(fieldsOf({}))
const usual = ref<Defaults>()
const busy = ref(false)
const problem = ref('')
const loaded = ref(false)
const saved = ref(false)
const changed = computed(() => Object.keys(changes(before.value, fields.value)).length > 0)
const needs = computed(() => (changed.value ? missing(fields.value) : ''))
watch(changed, (now) => {
  emit('unsaved', now)
  if (now) saved.value = false
})

function take(b: Browser) {
  fields.value = fieldsOf(b)
  before.value = fieldsOf(b)
  loaded.value = true
}

async function run(work: () => Promise<void>) {
  busy.value = true
  problem.value = ''
  try {
    await work()
  } catch (cause) {
    problem.value = (cause as Error).message
  }
  busy.value = false
}

const save = () => run(async () => {
  const sent = { ...fields.value }
  const now = await updateBrowser(props.id, changes(before.value, sent))
  // What the person changed since then stays, and waits for the next save.
  const later = Object.entries(fields.value).filter(([field, value]) => JSON.stringify(value) !== JSON.stringify(sent[field as keyof typeof sent]))
  take(now)
  Object.assign(fields.value, Object.fromEntries(later))
  saved.value = !later.length
  emit('changed')
})

function discard() {
  problem.value = ''
  fields.value = structuredClone(toRaw(before.value))
}

onBeforeUnmount(() => emit('unsaved', false))
onMounted(() => run(async () => {
  const [browser, defaults] = await Promise.all([getBrowser(props.id), getDefaults()])
  usual.value = defaults
  take(browser)
}))
</script>

<template>
  <form v-if="loaded" class="bs-form bs-settings" @submit.prevent="save">
    <BrowserForm v-model="fields" :usual="usual">
      <KxFormField label="Name for agents" help="Agents, workflows and automations give this name to use the browser."><KxTextInput :model-value="session" readonly mono /></KxFormField>
    </BrowserForm>
    <footer>
      <KxNote v-if="problem || needs" tone="error">{{ problem || needs }}</KxNote>
      <span v-else-if="changed || saved" class="bs-muted" role="status">{{ changed ? 'Not saved yet' : 'Saved' }}</span>
      <KxButton v-if="changed" variant="ghost" :disabled="busy" @click="discard">Discard</KxButton>
      <KxButton type="submit" :loading="busy" :disabled="!changed || !!needs">Save</KxButton>
    </footer>
  </form>
  <KxNote v-else :tone="problem ? 'error' : undefined">{{ problem || 'Loading…' }}</KxNote>
</template>
