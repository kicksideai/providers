<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from 'vue'
import { useHostVisibility } from '@wippy-fe/webcomponent-vue'
import { Icon } from '@iconify/vue'
import KxButton from '@kickside/ui-kit/KxButton.vue'
import KxIconButton from '@kickside/ui-kit/KxIconButton.vue'
import KxNote from '@kickside/ui-kit/KxNote.vue'
import KxTextInput from '@kickside/ui-kit/KxTextInput.vue'
import KxToggle from '@kickside/ui-kit/KxToggle.vue'
import { ServerError, extend, finish, input, view } from '../api.ts'
import { isField } from '../controls.ts'
import { keyOf } from '../keys.ts'
import { Pointer, place } from '../pointer.ts'
import { InputQueue } from '../queue.ts'
import { pixelsOf, startOf } from '../start.ts'
import { explain, left, titleOf } from '../text.ts'
import type { Control, End, Handoff, Input, View } from '../types.ts'
import PageChoice from './page-choice.vue'
import PageControls from './page-controls.vue'
import PageField from './page-field.vue'
import PageFiles from './page-files.vue'

// A page that waits for the person: its picture, their input, and the way to give it back.
const props = defineProps<{ handoff: Handoff, card: boolean }>()
const emit = defineEmits<{ over: [end: End], back: [] }>()

const EVERY_MS = 500
// After an input the page often changes for a while.
const SOON_MS = 200
const SOON_FOR_MS = 3000

const seen = ref<View | null>(null)
const tab = ref<number | undefined>(undefined)
// What went wrong with the pictures goes with the next picture. What went wrong with an act of the person stays until their next one.
const problem = ref('')
const refused = ref('')
const hostShows = useHostVisibility()
const ending = ref(false)
const unsaved = ref('')
const stale = ref(false)
const large = ref(false)
const whole = ref(false)
const listed = ref(false)
// The inputs that the page took. The list of the controls is read again after each.
const taken = ref(0)
// The field that the person chose in the list.
const field = ref('')
const save = ref(true)
const answer = ref('')
const now = ref(Date.now())
const ends = ref(props.handoff.expires_at)
const extending = ref(false)
const picture = ref<HTMLImageElement | null>(null)
// The place of the last click, until a newer picture shows what it did.
const mark = ref<{ x: number, y: number, at: number } | null>(null)
const asked = ref(false)
let sized = false
// A person who only answers a question about a step has not used the page.
const used = ref(false)
let acted = 0
// When the person chose. A picture from before still has the choice.
let chose = 0
// On a screen for fingers, the keyboard covers the page, so it opens only when the person asks for it.
const touch = matchMedia('(pointer: coarse)').matches
const keys = ref<HTMLTextAreaElement | null>(null)
const frame = ref<HTMLElement | null>(null)
const root = ref<HTMLElement | null>(null)
// The bar is always there, so the keyboard can always leave the page.
const leave = ref<HTMLElement | null>(null)
let timer: ReturnType<typeof setTimeout> | undefined
let looking = false
let stopped = false

const site = computed(() => seen.value?.tabs.find((t) => t.tab === seen.value?.tab)?.url || '')
// The part that asks for a human stands alone, as large as it is readable. The person can see the whole page at any time.
const part = computed(() => (whole.value ? undefined : seen.value?.focus))
const partStyle = computed(() => {
  const box = part.value
  if (!box || !seen.value?.width || !seen.value.height) return null
  const of = (n: number, all: number) => `${(n / all) * 100}%`
  return {
    frame: { '--part-width': `${Math.round(box.width * 1.5)}px`, '--part-ratio': String(box.width / box.height), aspectRatio: `${box.width} / ${box.height}` },
    picture: { position: 'absolute' as const, maxWidth: 'none', maxHeight: 'none', width: of(seen.value.width, box.width), left: of(-box.x, box.width), top: of(-box.y, box.height) },
  }
})
const step = computed(() => seen.value?.step ?? props.handoff.step)
const asksToSave = computed(() => !!props.handoff.session && (!step.value || used.value))
// The question of the app stands beside the name of the step.
const question = computed(() => {
  const text = seen.value?.message ?? props.handoff.message
  return text && text !== step.value?.title ? text : ''
})
const safe = computed(() => site.value.startsWith('https://'))

// gone ends the view of a page that is not there any longer.
// While the person gives the page back, only the answer to that says how it ended.
function gone(cause: unknown, back = false) {
  const { code, reason } = cause as ServerError
  if (code !== 'not_found' && code !== 'page_failed' && reason !== 'session_over') return false
  if (ending.value && !back) return true
  if (!stopped) emit('over', 'ended')
  stopped = true
  return true
}
function failed(cause: unknown, back = false) {
  if (!gone(cause, back)) refused.value = explain(cause as ServerError)
}
const seenNow = () => document.visibilityState === 'visible' && hostShows.value !== false

const passed = computed(() => asked.value && !!seen.value?.picture && !seen.value.focus)

const queue = new InputQueue(async (one, to) => {
  await input(props.handoff, one, to)
  refused.value = ''
}, () => {
  taken.value += 1
  acted = Date.now()
  void look()
}, (cause) => failed(cause))
// add sends an input to the tab of the picture. The person has given the page back when it ends.
function add(one: Input) {
  if (ending.value) return
  used.value = true
  queue.add(one, seen.value?.tab)
}
const pointer = new Pointer(add)

// look gets the next picture. One request is on its way at a time, and input goes first.
async function look() {
  clearTimeout(timer)
  if (stopped || looking) return
  if (!queue.busy && !ending.value && seenNow()) {
    looking = true
    now.value = Date.now()
    const from = now.value
    try {
      seen.value = await view(props.handoff, tab.value)
      ends.value = seen.value.expires_at || ends.value
      if (chose >= from) seen.value.choice = undefined
      if (seen.value.focus) asked.value = true
      // A whole page is too small to read on a phone. A step has its words above the picture.
      if (!sized && seen.value.picture) {
        sized = true
        if (touch && !step.value && !seen.value.focus) void enlarge(true)
      }
      if (mark.value && mark.value.at < from) mark.value = null
      problem.value = ''
    } catch (cause) {
      // The tab that the person chose has closed.
      if (tab.value !== undefined && (cause as ServerError).code === 'not_found') tab.value = undefined
      else if (!gone(cause)) problem.value = (cause as ServerError).message
    }
    looking = false
  }
  if (!stopped) timer = setTimeout(() => void look(), Date.now() - acted < SOON_FOR_MS ? SOON_MS : EVERY_MS)
}

function at(e: { clientX: number, clientY: number }) {
  if (!picture.value || !seen.value?.width || !seen.value.height) return null
  return place({ x: e.clientX, y: e.clientY }, picture.value.getBoundingClientRect(), { width: seen.value.width, height: seen.value.height })
}

// write gives the keyboard to the page.
const write = () => keys.value?.focus({ preventScroll: true })

async function enlarge(on: boolean) {
  large.value = on
  await nextTick()
  const around = frame.value
  if (!on || !around || !picture.value) return
  await picture.value.decode?.().catch(() => {})
  const pixels = picture.value && pixelsOf(picture.value)
  const { clientWidth, scrollWidth } = around
  around.scrollLeft = pixels ? scrollWidth * startOf(pixels, clientWidth / scrollWidth) : (scrollWidth - clientWidth) / 2
}

// The page has one pointer, so a second finger does nothing.
function down(e: PointerEvent) {
  const point = at(e)
  if (!point || !e.isPrimary || ending.value) return
  // A press beside the open choice only closes it.
  if (seen.value?.choice) return choose()
  if (e.pointerType !== 'touch') write()
  if (!large.value || part.value) (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId)
  field.value = ''
  pointer.down(point, e.button)
  const around = (e.currentTarget as HTMLElement).parentElement!
  const box = around.getBoundingClientRect()
  mark.value = { x: e.clientX - box.left + around.scrollLeft, y: e.clientY - box.top + around.scrollTop, at: Date.now() }
}

function move(e: PointerEvent) {
  const point = at(e)
  if (point && e.isPrimary) pointer.move(point, e.pointerType === 'touch')
}

function wheel(e: WheelEvent) {
  const unit = e.deltaMode === 1 ? 16 : 1
  add({ kind: 'scroll', dx: e.deltaX * unit, dy: e.deltaY * unit })
}

// A field of the list gets the keyboard, in the page and here.
function press(control: Control) {
  add({ kind: 'press', ref: control.ref })
  if (!isField(control)) return
  field.value = control.name
  write()
}

function key(e: KeyboardEvent) {
  if (e.key === 'F6') {
    e.preventDefault()
    leave.value?.querySelector<HTMLElement>('button')?.focus()
    return
  }
  const name = keyOf(e)
  if (!name) return
  e.preventDefault()
  add({ kind: 'key', key: name })
}

function typed(e: Event) {
  const field = e.target as HTMLTextAreaElement
  if ((e as InputEvent).isComposing) return
  if (field.value) add({ kind: 'type', text: field.value })
  field.value = ''
}

// A keyboard on the screen of a phone often sends no key for its delete button.
function before(e: InputEvent) {
  if (e.inputType === 'deleteContentBackward' && !e.isComposing) add({ kind: 'key', key: 'Backspace' })
}

function dialog(accept: boolean) {
  if (!seen.value?.dialog) return
  add({ kind: 'dialog', accept, ...(accept && seen.value?.dialog?.type === 'prompt' ? { text: answer.value } : {}) })
  answer.value = ''
  // The next picture shows the dialog again when it still waits.
  seen.value = { ...seen.value, dialog: undefined }
}

function choose(what: { index?: number, value?: string, attached?: true } = {}) {
  if (!seen.value?.choice) return
  chose = Date.now()
  add({ kind: 'choose', ...what })
  seen.value = { ...seen.value, choice: undefined }
  if (!touch) write()
}

async function more() {
  extending.value = true
  try {
    ends.value = (await extend(props.handoff)).expires_at
    now.value = Date.now()
  } catch (cause) {
    failed(cause)
  }
  extending.value = false
}

async function end(outcome: 'done' | 'cancelled', keep = save.value && !!props.handoff.session) {
  const saves = outcome === 'done' && keep && asksToSave.value
  ending.value = true
  unsaved.value = refused.value = ''
  stale.value = false
  // The page gets everything that the person typed before it goes back.
  if (outcome === 'done' && !await queue.settled()) {
    ending.value = false
    return
  }
  try {
    await finish(props.handoff, outcome, saves)
    stopped = true
    emit('over', step.value ? (outcome === 'done' ? 'confirmed' : 'declined') : saves ? 'saved' : outcome)
  } catch (cause) {
    if (!saves) failed(cause, true)
    else if (!gone(cause, true)) {
      unsaved.value = explain(cause as ServerError)
      stale.value = (cause as ServerError).reason === 'stale_session'
    }
  }
  ending.value = false
}

function shown() {
  if (seenNow()) void look()
}
watch(hostShows, shown)

onMounted(() => {
  document.addEventListener('visibilitychange', shown)
  void look()
})
onUnmounted(() => {
  stopped = true
  clearTimeout(timer)
  queue.clear()
  pointer.cancel()
  document.removeEventListener('visibilitychange', shown)
})
</script>

<template>
  <div ref="root" class="bv" :class="{ 'is-fit': !card && !large && !part }">
    <header class="bs-head">
      <KxIconButton v-if="!card" icon="tabler:arrow-left" label="Back" @click="emit('back')" />
      <h1 v-if="!card" class="kx-cut">{{ step ? 'Your agent asks you' : titleOf(handoff) }}</h1>
      <span class="bs-time bs-end">{{ left(ends, now) }}</span>
      <KxButton v-if="handoff.can_extend !== false" variant="ghost" :disabled="extending || ending" @click="more">More time</KxButton>
      <template v-if="!step">
        <KxButton variant="ghost" :disabled="ending" @click="end('cancelled')">Cancel</KxButton>
        <KxButton v-if="!stale" class="bv-done" :loading="ending" @click="end('done')">{{ unsaved ? 'Try again' : 'Done' }}</KxButton>
      </template>
    </header>
    <section v-if="step" class="bv-step" aria-label="Confirm this step">
      <div class="bv-step-text">
        <strong>{{ step.title }}</strong>
        <span v-if="question">{{ question }}</span>
        <dl v-if="step.show.length"><template v-for="one in step.show" :key="one.label + one.text"><dt>{{ one.label }}</dt><dd>{{ one.text }}</dd></template></dl>
        <span class="bs-muted">{{ step.control ? `The agent wants to press “${step.control}”. Nothing is pressed until you confirm.` : 'The agent wants to send this. Nothing is sent until you confirm.' }}</span>
      </div>
      <div class="bv-buttons">
        <KxButton variant="ghost" :disabled="ending" @click="end('cancelled')">Decline</KxButton>
        <KxButton class="bv-done" :loading="ending" :disabled="!seen" @click="end('done')">Confirm</KxButton>
      </div>
    </section>
    <p v-else-if="handoff.own" class="bv-says bs-muted">Sign in as you always do, and press Done when the website knows you. A passkey does not work here.</p>
    <p v-else-if="handoff.message" class="bv-says"><span class="bs-muted">The agent says</span> {{ handoff.message }}</p>

    <div ref="leave" class="bv-bar">
      <KxIconButton v-if="!step" size="sm" icon="tabler:arrow-back-up" label="Page before" @click="add({ kind: 'back' })" />
      <span class="bv-site" :class="{ 'is-plain': site && !safe }"><Icon :icon="safe ? 'tabler:lock' : 'tabler:lock-open'" aria-hidden="true" />{{ site || '…' }}</span>
      <span v-if="site && !safe" class="bv-warn">Not encrypted</span>
      <span class="bv-note">{{ handoff.own ? '' : 'The agent goes on with this page, signed in as you.' }}</span>
      <KxToggle v-if="asksToSave" v-model="save" :label="`Save this sign-in${handoff.title ? '' : ` as ${handoff.session}`}`" />
      <KxButton v-if="touch" variant="ghost" small icon="tabler:keyboard" @click="write">Keyboard</KxButton>
      <KxButton variant="ghost" small :aria-expanded="listed" @click="listed = !listed">Buttons and fields</KxButton>
      <KxButton v-if="!part" variant="ghost" small :aria-pressed="large" @click="enlarge(!large)">{{ large ? 'Fit' : 'Enlarge' }}</KxButton>
      <KxButton v-if="seen?.focus" variant="ghost" small @click="whole = !whole">{{ whole ? 'Only the check' : 'Whole page' }}</KxButton>
    </div>
    <div v-if="seen && seen.tabs.length > 1" class="bv-tabs">
      <button v-for="t in seen.tabs" :key="t.tab" type="button" class="bv-tab" :aria-pressed="t.tab === seen.tab" :title="t.title" @click="tab = t.tab; look()">{{ t.title || t.url }}</button>
    </div>

    <PageControls v-if="listed && seen && !seen.dialog" :key="seen.tab" :handoff="handoff" :tab="seen.tab" :picture="seen.picture" :taken="taken" @press="press" />
    <p v-if="passed" class="kx-notice success" role="status"><Icon icon="tabler:circle-check" aria-hidden="true" />The check is gone. Press Done, and the agent goes on.</p>
    <div ref="frame" class="bv-frame" :class="{ 'is-large': large && !part, 'is-part': part }" :style="partStyle?.frame">
      <textarea ref="keys" class="bv-keys" :aria-label="`${field || 'The page'}. Type here. Press F6 to leave.`" autocapitalize="off" autocomplete="off" autocorrect="off" spellcheck="false" @keydown="key" @beforeinput="before($event as InputEvent)" @input="typed" @compositionend="typed" />
      <img v-if="seen?.picture" ref="picture" class="bv-picture" :src="`data:${seen.mime};base64,${seen.picture}`" :style="partStyle ? partStyle.picture : large ? { width: `${Math.max(seen.width || 0, 900)}px` } : {}" alt="Picture of the page" draggable="false" @mousedown.prevent @pointerdown="down" @pointermove="move" @pointerup="$event.isPrimary && pointer.up($event.detail || 1)" @pointercancel="$event.isPrimary && pointer.cancel()" @pointerleave="$event.isPrimary && pointer.cancel()" @wheel.prevent="wheel" @contextmenu.prevent>
      <KxNote v-if="!seen?.picture && !seen?.dialog">Loading the page…</KxNote>
      <span v-if="mark" :key="mark.at" class="bv-mark" :style="{ left: `${mark.x}px`, top: `${mark.y}px` }" aria-hidden="true" />
      <PageChoice v-if="seen?.choice?.options && seen.choice.box && picture" :key="seen.choice.id" :options="seen.choice.options" :box="seen.choice.box" :picture="picture" :width="seen.width || 1" @choose="choose({ index: $event })" />
      <PageField v-if="seen?.choice?.field && seen.choice.box && picture" :key="seen.choice.id" :field="seen.choice.field" :box="seen.choice.box" :picture="picture" :width="seen.width || 1" @choose="choose({ value: $event })" />
      <PageFiles v-if="seen?.choice?.file && picture" :key="seen.choice.id" :file="seen.choice.file" :handoff="handoff" :box="seen.choice.box" :picture="picture" :width="seen.width || 1" @choose="choose($event ? { attached: true } : {})" />
      <form v-if="seen?.dialog" class="bv-dialog" role="alertdialog" aria-label="The page asks" @submit.prevent="dialog(true)">
        <p>{{ seen.dialog.message || 'The page asks you to continue.' }}</p>
        <KxTextInput v-if="seen.dialog.type === 'prompt'" :model-value="answer" aria-label="Your answer" autocomplete="off" @update:model-value="answer = String($event)" />
        <div class="bv-buttons">
          <KxButton v-if="seen.dialog.type !== 'alert'" variant="ghost" @click="dialog(false)">Cancel</KxButton>
          <KxButton type="submit">OK</KxButton>
        </div>
      </form>
    </div>

    <KxNote v-if="refused || problem" tone="error" role="alert">{{ refused || problem }}</KxNote>
    <div v-if="unsaved" class="kx-notice error" role="alert">
      <span class="kx-notice-text">The sign-in was not saved: {{ unsaved }}</span>
      <KxButton variant="ghost" small :disabled="ending" @click="end('done', false)">Finish without saving</KxButton>
    </div>
  </div>
</template>
