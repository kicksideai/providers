<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import KxButton from '@kickside/ui-kit/KxButton.vue'
import KxDrawer from '@kickside/ui-kit/KxDrawer.vue'
import KxNote from '@kickside/ui-kit/KxNote.vue'
import { latestRequest } from '@kickside/ui-kit/latestRequest'
import { createBrowser, getDefaults } from '../api.ts'
import { changes, fieldsOf, missing } from '../fields.ts'
import type { Browser, Defaults } from '../types.ts'
import BrowserForm from './browser-form.vue'

const props = defineProps<{ open: boolean }>()
const emit = defineEmits<{ close: [], created: [browser: Browser, signIn: boolean] }>()

const fields = ref(fieldsOf({}))
const before = ref(fieldsOf({}))
const usual = ref<Defaults>()
const busy = ref<'' | 'create' | 'sign-in'>('')
const problem = ref('')

const begin = latestRequest()
watch(() => props.open, async (open) => {
  const current = begin()
  if (!open) return
  fields.value = fieldsOf({})
  before.value = fieldsOf({})
  problem.value = ''
  usual.value = undefined
  try {
    const found = await getDefaults()
    if (!current()) return
    before.value = fieldsOf({ steps: found.steps })
    fields.value = { ...fields.value, steps: found.steps }
    usual.value = found
  } catch (cause) {
    if (current()) problem.value = (cause as Error).message
  }
}, { immediate: true })

const needs = computed(() => missing(fields.value, true))
const ready = () => !!fields.value.start_url.trim() && !needs.value

async function create(signIn: boolean) {
  if (busy.value || !ready()) return
  busy.value = signIn ? 'sign-in' : 'create'
  problem.value = ''
  try {
    emit('created', await createBrowser(changes(before.value, fields.value)), signIn)
  } catch (cause) {
    problem.value = (cause as Error).message
  }
  busy.value = ''
}
</script>

<template>
  <KxDrawer :open="open" title="New browser" icon="tabler:browser-plus" @close="emit('close')">
    <form id="bs-new" class="bs-form" @submit.prevent="create(true)">
      <BrowserForm v-model="fields" adding :usual="usual" />
    </form>
    <template #footer>
      <KxNote v-if="problem || needs" tone="error" class="bs-problem">{{ problem || needs }}</KxNote>
      <KxButton variant="ghost" :loading="busy === 'create'" :disabled="!ready() || busy === 'sign-in'" @click="create(false)">Create only</KxButton>
      <KxButton :loading="busy === 'sign-in'" :disabled="!ready() || busy === 'create'" type="submit" form="bs-new">Create and sign in</KxButton>
    </template>
  </KxDrawer>
</template>
