<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import Select from 'primevue/select'
import Textarea from 'primevue/textarea'
import KxButton from '@kickside/ui-kit/KxButton.vue'
import KxFormField from '@kickside/ui-kit/KxFormField.vue'
import KxSegmented from '@kickside/ui-kit/KxSegmented.vue'
import KxTextInput from '@kickside/ui-kit/KxTextInput.vue'
import KxToggle from '@kickside/ui-kit/KxToggle.vue'
import { AS_APP, USUAL, siteOf, type Fields } from '../fields.ts'
import type { Defaults } from '../types.ts'
import { useOverlayPlace } from '../use-overlay-place.ts'
import Steps from './steps.vue'

// The settings of a browser, for a new one and for one that is there. The parent gives one object, and its fields change here. Without usual, the days and the checks of the app are not known yet.
const f = defineModel<Fields>({ required: true })
const props = defineProps<{ usual?: Defaults, adding?: boolean }>()

// A new browser needs only its website. The rest waits behind a button.
const all = ref(!props.adding)

const { root, place } = useOverlayPlace()

type Choice<T> = { value: T, label: string }
// A value that an agent set can be one that the list does not have.
const choices = <T,>(list: Choice<T>[], value: T, label: (value: T) => string): Choice<T>[] => (list.some((c) => c.value === value) ? list : [...list, { value, label: label(value) }])
const days = (n: number) => (n === 0 ? 'Keep none' : n === 1 ? '1 day' : n === 365 ? '1 year' : `${n} days`)
const daysOf = (list: number[], value: number, app?: number) => choices([{ value: AS_APP, label: app === undefined ? 'App default' : `App default (${days(app)})` }, ...list.map((n) => ({ value: n, label: days(n) }))], value, days)

const keeping = computed(() => [{ value: USUAL, label: props.usual ? `App default (${props.usual.keep_sign_ins ? 'Keep up to date' : 'Only when saved'})` : 'App default' }, { value: 'on', label: 'Keep up to date' }, { value: 'off', label: 'Only when saved' }])
const SITES = [{ value: 'any', label: 'Any website' }, { value: 'only', label: 'Only these' }]
const SCREENS = [{ value: USUAL, label: 'Laptop, 1280 × 800' }, { value: 'large', label: 'Large, 1920 × 1080' }, { value: 'tablet', label: 'Tablet, 820 × 1180' }, { value: 'phone', label: 'Phone, 390 × 844' }]
const THEMES = [{ value: USUAL, label: 'Website default' }, { value: 'light', label: 'Light' }, { value: 'dark', label: 'Dark' }]
const LANGUAGES = ['en-US', 'en-GB', 'ar-EG', 'cs-CZ', 'da-DK', 'de-DE', 'el-GR', 'es-ES', 'es-MX', 'fi-FI', 'fr-FR', 'he-IL', 'hi-IN', 'hu-HU', 'id-ID', 'it-IT', 'ja-JP', 'ko-KR', 'nl-NL', 'nb-NO', 'pl-PL', 'pt-BR', 'pt-PT', 'ro-RO', 'ru-RU', 'sv-SE', 'th-TH', 'tr-TR', 'uk-UA', 'vi-VN', 'zh-CN', 'zh-TW']
const named = new Intl.DisplayNames(['en'], { type: 'language' })
const language = (code: string) => {
  try {
    return named.of(code) ?? code
  } catch {
    return code
  }
}
const languages = computed(() => choices([{ value: USUAL, label: 'App default' }, ...LANGUAGES.map((code) => ({ value: code, label: language(code) }))], f.value.locale, language))
const zone = (id: string) => id.replaceAll('_', ' ')
const zones = computed(() => choices([{ value: USUAL, label: 'App default' }, ...['UTC', ...Intl.supportedValuesOf('timeZone')].map((id) => ({ value: id, label: zone(id) }))], f.value.timezone, zone))

function limit(which: string) {
  const site = siteOf(f.value.start_url)
  f.value.limited = which === 'only'
  if (!f.value.sites.length && site) f.value.sites = [site]
}
// The list follows the website of a new browser until the person changes the list.
watch(() => f.value.start_url, (now, before) => {
  if (props.adding && f.value.sites.length === 1 && f.value.sites[0] === siteOf(before)) f.value.sites = [siteOf(now)].filter(Boolean)
})
</script>

<template>
  <section ref="root">
    <KxFormField label="Website"><KxTextInput v-model="f.start_url" autocomplete="off" placeholder="shop.example" /></KxFormField>
    <KxFormField :label="adding ? 'Name (optional)' : 'Name'"><KxTextInput v-model="f.title" autocomplete="off" :placeholder="adding ? 'The name of the website' : ''" /></KxFormField>
    <slot />
  </section>
  <section v-if="adding">
    <p v-if="!all && usual?.steps.length" class="bs-muted">Agents ask you before they order or pay. You can change each setting later.</p>
    <KxButton variant="ghost" small class="bs-all" :icon="all ? 'tabler:chevron-up' : 'tabler:chevron-down'" :aria-expanded="all" @click="all = !all">{{ all ? 'Fewer settings' : 'More settings' }}</KxButton>
  </section>
  <template v-if="all">
    <section v-if="usual">
      <h2>Ask me before</h2>
      <Steps v-model="f.steps" :checks="usual.checks" :usual="usual.steps" />
    </section>
    <section>
      <h2>Agents</h2>
      <div class="bs-choice"><span>Websites they may open</span><KxSegmented label="Websites that agents may open" :model-value="f.limited ? 'only' : 'any'" :options="SITES" @update:model-value="limit" /></div>
      <KxFormField v-if="f.limited" label="Websites" help="One in each line, with its subdomains. Add the one that you sign in with, such as google.com, when it is another. A change counts for the next page that opens."><Textarea rows="3" :model-value="f.sites.join('\n')" placeholder="shop.example" @update:model-value="f.sites = String($event).split('\n')" /></KxFormField>
      <KxFormField label="Notes for agents"><Textarea rows="3" maxlength="4000" v-model="f.note" placeholder="My size is M. Deliver to the office. Never pick used items." /></KxFormField>
      <KxToggle v-model="f.ask_in_inbox" label="Send a card to the inbox when a page needs me" />
    </section>
    <section>
      <h2>What is kept</h2>
      <div class="bs-pair">
        <KxFormField label="Changes of the sign-in" help="A website often changes its sign-in while it is used. Kept up to date, it lasts longer."><Select v-model="f.keep_sign_in" :append-to="place" option-label="label" option-value="value" aria-label="Changes of the sign-in" :options="keeping" /></KxFormField>
        <KxFormField label="Days to stay signed in"><Select v-model="f.sign_in_days" :append-to="place" option-label="label" option-value="value" aria-label="Keep the sign-in" :options="daysOf([1, 7, 30, 90, 365], f.sign_in_days, usual?.sign_in_days)" /></KxFormField>
        <KxFormField label="History and screenshots" :help="!adding && f.history_days === 0 ? 'Deletes the history that is there, too.' : undefined"><Select v-model="f.history_days" :append-to="place" option-label="label" option-value="value" aria-label="Keep the history" :options="daysOf([0, 1, 7, 30, 90], f.history_days, usual?.history_days)" /></KxFormField>
      </div>
    </section>
    <section>
      <h2>How pages look</h2>
      <div class="bs-pair">
        <KxFormField label="Screen"><Select v-model="f.screen" :append-to="place" option-label="label" option-value="value" aria-label="Screen" :options="SCREENS" /></KxFormField>
        <KxFormField label="Colours"><Select v-model="f.theme" :append-to="place" option-label="label" option-value="value" aria-label="Colours" :options="THEMES" /></KxFormField>
        <KxFormField label="Language"><Select v-model="f.locale" :append-to="place" filter option-label="label" option-value="value" aria-label="Language" :options="languages" /></KxFormField>
        <KxFormField label="Time zone"><Select v-model="f.timezone" :append-to="place" filter option-label="label" option-value="value" aria-label="Time zone" :options="zones" /></KxFormField>
      </div>
    </section>
  </template>
</template>
