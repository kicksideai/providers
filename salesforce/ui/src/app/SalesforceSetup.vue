<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { api } from '@wippy-fe/proxy'

const NAMESPACE = 'kickside.salesforce.oauth'
type Key = 'org_address' | 'client_id' | 'client_secret'
interface Setting { key: Key, value?: string, has_value?: boolean }

const loading = ref(true)
const saving = ref(false)
const saved = ref(false)
const copied = ref(false)
const error = ref('')
const stored = reactive({ org_address: '', client_id: false, client_secret: false })
const draft = reactive<Record<Key, string>>({ org_address: '', client_id: '', client_secret: '' })

const callback = computed(() =>
  `${String(api.defaults?.baseURL || window.location.origin).replace(/\/$/, '')}/api/public/oauth/callback`)

// A pasted address keeps its host.
const host = (value: string) => value.trim().replace(/^https?:\/\//i, '').replace(/\/.*$/, '').toLowerCase()

const changes = computed(() => {
  const out: { namespace: string, key: Key, value: string }[] = []
  const address = host(draft.org_address)
  if (address !== stored.org_address) out.push({ namespace: NAMESPACE, key: 'org_address', value: address })
  for (const key of ['client_id', 'client_secret'] as const) {
    const value = draft[key].trim()
    if (value) out.push({ namespace: NAMESPACE, key, value })
  }
  return out
})

const failure = (e: unknown): string => {
  const body = (e as { response?: { data?: { message?: string, error?: string } } })?.response?.data
  return body?.message || body?.error || (e instanceof Error ? e.message : String(e))
}

async function load() {
  try {
    const { data } = await api.get(`/api/v1/settings?namespace=${NAMESPACE}`)
    if (!data?.success) throw new Error(data?.error || 'The settings could not be read')
    for (const setting of data.settings as Setting[]) {
      if (setting.key === 'org_address') {
        stored.org_address = setting.value || ''
        draft.org_address = stored.org_address
      } else {
        stored[setting.key] = !!setting.has_value
        draft[setting.key] = ''
      }
    }
  } catch (e) {
    error.value = failure(e)
  } finally {
    loading.value = false
  }
}

async function save() {
  saving.value = true
  saved.value = false
  error.value = ''
  try {
    const { data } = await api.put('/api/v1/settings', { values: changes.value })
    if (!data?.success) throw new Error(data?.message || data?.error || 'The settings could not be saved')
    await load()
    saved.value = true
  } catch (e) {
    error.value = failure(e)
  } finally {
    saving.value = false
  }
}

async function copy() {
  try {
    await navigator.clipboard.writeText(callback.value)
    copied.value = true
  } catch {
    error.value = 'Copying is blocked here. Select the address and copy it.'
  }
}

onMounted(load)
</script>

<template>
  <div class="sf">
    <div class="sf-column">
      <section class="sf-card">
        <h2>Before you start</h2>
        <p>Salesforce gives API access in Enterprise, Performance, Unlimited and Developer Edition, and in Professional
          Edition with the paid API add-on. Every person who connects needs the permission <b>API Enabled</b>.</p>
      </section>

      <section class="sf-card">
        <h2>Set up the app in Salesforce, once</h2>
        <p class="sf-muted">A Salesforce administrator does this. The app stays in your own org.</p>
        <ol class="sf-steps">
          <li><div>In Setup, open <b>External Client App Manager</b> and choose <b>New</b>. You need the permission
            "Create, edit, and delete External Client Apps".</div></li>
          <li><div>Enter a name and a contact e-mail, and set the distribution to <b>Local</b>.</div></li>
          <li><div>Enable OAuth and paste this callback address:
            <div class="sf-copy">
              <code>{{ callback }}</code>
              <button type="button" class="kx-btn kx-btn-ghost sm" @click="copy">{{ copied ? 'Copied' : 'Copy' }}</button>
            </div></div></li>
          <li><div>Choose the scopes <code>api</code>, <code>refresh_token</code> and <code>openid</code>.</div></li>
          <li><div>Tick <b>Require secret</b> for the web server flow and for refresh, then choose <b>Create</b>.</div></li>
          <li><div>Under <b>Policies</b>, set <b>Admin approved users are pre-authorized</b> and choose the permission set
            of the people who may connect.</div></li>
          <li><div>Copy the <b>consumer key</b> and <b>consumer secret</b>.</div></li>
          <li><div>Enter your org's address, the key and the secret below, then save.</div></li>
        </ol>

        <form v-if="!loading" @submit.prevent="save">
          <label class="sf-field">
            <span class="sf-label">My Domain address</span>
            <input v-model="draft.org_address" name="org_address" class="sf-input" type="text" autocomplete="off"
              placeholder="acme.my.salesforce.com">
          </label>
          <label class="sf-field">
            <span class="sf-label">Consumer key <span v-if="stored.client_id" class="ks-tag kx-tag-caps ks-tag-on">set</span></span>
            <input v-model="draft.client_id" name="client_id" class="sf-input" type="password" autocomplete="off"
              :placeholder="stored.client_id ? 'Type to replace' : ''">
          </label>
          <label class="sf-field">
            <span class="sf-label">Consumer secret <span v-if="stored.client_secret" class="ks-tag kx-tag-caps ks-tag-on">set</span></span>
            <input v-model="draft.client_secret" name="client_secret" class="sf-input" type="password" autocomplete="off"
              :placeholder="stored.client_secret ? 'Type to replace' : ''">
          </label>
          <div class="sf-actions">
            <button type="submit" class="kx-btn kx-btn-primary" :disabled="!changes.length || saving">
              {{ saving ? 'Saving…' : 'Save' }}
            </button>
            <span v-if="saved && !changes.length" role="status">Saved</span>
          </div>
        </form>
        <p v-if="error" class="sf-error" role="alert">{{ error }}</p>
      </section>

      <section class="sf-card">
        <h2>Then each person connects</h2>
        <p>Under Connections, choose Salesforce, <b>Connect</b>, then <b>Allow</b>. One connection per Salesforce user is
          enough: Salesforce keeps five approvals per person and ends the oldest after that.</p>
      </section>
    </div>
  </div>
</template>
