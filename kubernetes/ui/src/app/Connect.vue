<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { api } from '@wippy-fe/proxy'
import { useEvents, useProps } from '@wippy-fe/webcomponent-vue'

import { parseKubeconfig, type KubeconfigContextSummary } from '../kubeconfig'
import type { ConnectEvents, ConnectProps, TestConnectionResponse } from '../types'

type SetupMode = 'kubeconfig' | 'manual'

const props = useProps<ConnectProps>()
const emit = useEvents<ConnectEvents>()

const existingId = computed(() => String(props.value.componentId || '').trim())
const isReconnect = computed(() => existingId.value !== '')

const mode = ref<SetupMode>('kubeconfig')
const kubeconfigText = ref('')
const dragActive = ref(false)
const selectedContextName = ref('')
const name = ref(props.value.initialName || '')
const apiUrl = ref('')
const token = ref('')
const namespace = ref('default')
const showToken = ref(false)

// Advanced settings (collapsed by default)
const advancedOpen = ref(false)
const advPanelId = `k8s-adv-${Math.random().toString(36).slice(2, 9)}`
const ca = ref('')
const allowedNamespaces = ref('')
const timeoutSeconds = ref(30)
const defaultTailLines = ref(200)
const insecureSkipVerify = ref(false)

const testing = ref(false)
const saving = ref(false)
const error = ref('')
const testResult = ref<TestConnectionResponse | null>(null)
const savedMessage = ref('')

const parsedKubeconfig = computed(() => {
  if (!kubeconfigText.value.trim()) return null
  return parseKubeconfig(kubeconfigText.value)
})

const availableContexts = computed<KubeconfigContextSummary[]>(() =>
  parsedKubeconfig.value?.ok ? parsedKubeconfig.value.contexts : [],
)

const activeContext = computed<KubeconfigContextSummary | null>(() => {
  if (!availableContexts.value.length) return null
  return availableContexts.value.find(c => c.name === selectedContextName.value) || availableContexts.value[0]
})

function applyContext(ctx: KubeconfigContextSummary) {
  apiUrl.value = ctx.apiUrl
  namespace.value = ctx.namespace || 'default'
  if (ctx.token) token.value = ctx.token
  ca.value = ctx.ca || ''
  insecureSkipVerify.value = Boolean(ctx.insecureSkipVerify)
  if (!name.value.trim()) name.value = ctx.name
  testResult.value = null
  error.value = ''
}

watch(parsedKubeconfig, parsed => {
  if (!parsed?.ok) return
  if (!selectedContextName.value || !parsed.contexts.some(c => c.name === selectedContextName.value)) {
    selectedContextName.value = parsed.currentContext
  }
  const found = parsed.contexts.find(c => c.name === selectedContextName.value) || parsed.contexts[0]
  if (found) applyContext(found)
})

watch(selectedContextName, next => {
  const found = availableContexts.value.find(c => c.name === next)
  if (found) applyContext(found)
})

const hasWarningAdvanced = computed(() => insecureSkipVerify.value)

const advancedCustomizedCount = computed(() => {
  let count = 0
  if (ca.value.trim()) count += 1
  if (allowedNamespaces.value.trim()) count += 1
  if (insecureSkipVerify.value) count += 1
  if (Number(timeoutSeconds.value) !== 30) count += 1
  if (Number(defaultTailLines.value) !== 200) count += 1
  return count
})

const advancedSummary = computed(() => {
  const parts: string[] = [`${timeoutSeconds.value}s timeout`, `${defaultTailLines.value} log lines`]
  if (ca.value.trim()) parts.push('Custom CA')
  if (allowedNamespaces.value.trim()) parts.push('Scoped namespaces')
  if (!insecureSkipVerify.value) parts.push('TLS verified')
  return parts.join(' · ')
})

const showFileUploadError = ref('')

function loadKubeconfigFile(file: File | undefined) {
  showFileUploadError.value = ''
  if (!file) return
  if (file.size > 512 * 1024) {
    showFileUploadError.value = 'Kubeconfig file is too large (max 512 KB).'
    return
  }
  const reader = new FileReader()
  reader.onload = () => {
    kubeconfigText.value = String(reader.result || '')
  }
  reader.onerror = () => {
    showFileUploadError.value = 'Could not read the selected file.'
  }
  reader.readAsText(file)
}

function onFilePicked(event: Event) {
  const input = event.target as HTMLInputElement
  loadKubeconfigFile(input.files?.[0])
  input.value = ''
}

function onDropFile(event: DragEvent) {
  dragActive.value = false
  loadKubeconfigFile(event.dataTransfer?.files?.[0])
}

function clearKubeconfig() {
  kubeconfigText.value = ''
  selectedContextName.value = ''
  showFileUploadError.value = ''
  testResult.value = null
  error.value = ''
}

function apiError(e: unknown, fallback: string): string {
  const resp = (e as { response?: { data?: { error?: string } } })?.response
  if (resp?.data?.error) return resp.data.error
  return e instanceof Error && e.message ? e.message : fallback
}

function buildPayload() {
  return {
    api_url: apiUrl.value.trim().replace(/\/+$/, ''),
    token: token.value.trim(),
    namespace: namespace.value.trim() || 'default',
    ca: ca.value.trim() || undefined,
    allowed_namespaces: allowedNamespaces.value.trim() || undefined,
    timeout_seconds: String(Number(timeoutSeconds.value) || 30),
    default_tail_lines: String(Number(defaultTailLines.value) || 200),
    insecure_skip_verify: insecureSkipVerify.value,
  }
}

function validateForm(): string {
  const url = apiUrl.value.trim()
  if (!url) {
    return mode.value === 'kubeconfig'
      ? 'Paste a valid kubeconfig with a server URL, or switch to Manual setup.'
      : 'Enter the Kubernetes API server URL (for example https://10.0.0.1:6443).'
  }
  try {
    const parsed = new URL(url)
    if (parsed.protocol !== 'https:') return 'Kubernetes API server URL must use https://.'
  } catch {
    return 'Enter a valid HTTPS Kubernetes API server URL.'
  }
  if (!token.value.trim()) {
    return 'Enter a ServiceAccount bearer token. Client certificates and exec plugins are not supported yet.'
  }
  const timeout = Number(timeoutSeconds.value)
  if (!Number.isFinite(timeout) || timeout < 5 || timeout > 120) {
    advancedOpen.value = true
    return 'Request timeout must be between 5 and 120 seconds.'
  }
  const tail = Number(defaultTailLines.value)
  if (!Number.isFinite(tail) || tail < 1 || tail > 2000) {
    advancedOpen.value = true
    return 'Default log tail lines must be between 1 and 2000.'
  }
  return ''
}

async function testConnection() {
  error.value = ''
  savedMessage.value = ''
  testResult.value = null
  const invalid = validateForm()
  if (invalid) {
    error.value = invalid
    return
  }
  testing.value = true
  try {
    const resp = await api.post('/api/v1/kubernetes/test-connection', buildPayload())
    const data = resp.data as TestConnectionResponse | undefined
    if (!data?.success) {
      throw new Error(data?.error || 'Could not reach the Kubernetes cluster.')
    }
    testResult.value = data
  } catch (e) {
    error.value = apiError(e, 'Could not reach the Kubernetes cluster.')
  } finally {
    testing.value = false
  }
}

async function save() {
  error.value = ''
  savedMessage.value = ''
  const invalid = validateForm()
  if (invalid) {
    error.value = invalid
    return
  }
  saving.value = true
  try {
    const displayName = name.value.trim() || activeContext.value?.name || 'Kubernetes Cluster'
    const resp = isReconnect.value
      ? await api.put(`/api/v1/kubernetes/connections/${encodeURIComponent(existingId.value)}`, {
          name: displayName,
          private_context: buildPayload(),
        })
      : await api.post('/api/v1/connections', {
          impl_id: 'kickside.kubernetes.connection:connection',
          name: displayName,
          private_context: buildPayload(),
          validate: true,
        })
    const data = resp.data as { success?: boolean; component_id?: string; error?: string } | undefined
    if (!data?.success) {
      throw new Error(data?.error || 'Could not save and verify this Kubernetes connection.')
    }
    savedMessage.value = isReconnect.value ? `Updated "${displayName}".` : `Connected "${displayName}".`
    emit('connection-saved', { success: true, component_id: data.component_id || existingId.value })
  } catch (e) {
    error.value = apiError(e, 'Could not save and verify this Kubernetes connection.')
    emit('connection-saved', { success: false, error: error.value })
  } finally {
    saving.value = false
  }
}
</script>

<template>
  <form class="k8s" aria-label="Kubernetes cluster connection" @submit.prevent="save">
    <div class="mode-tabs" role="tablist" aria-label="Setup mode">
      <button
        type="button"
        role="tab"
        class="mode-tab"
        :class="{ active: mode === 'kubeconfig' }"
        :aria-selected="mode === 'kubeconfig'"
        @click="mode = 'kubeconfig'; error = ''"
      >
        Kubeconfig
      </button>
      <button
        type="button"
        role="tab"
        class="mode-tab"
        :class="{ active: mode === 'manual' }"
        :aria-selected="mode === 'manual'"
        @click="mode = 'manual'; error = ''"
      >
        Manual setup
      </button>
    </div>

    <section v-if="mode === 'kubeconfig'" class="section">
      <div class="field">
        <span class="field-label">
          <span>Kubeconfig YAML or JSON</span>
          <span class="label-actions">
            <button v-if="kubeconfigText" type="button" class="text-btn" @click="clearKubeconfig">Clear</button>
            <label class="file-btn">
              Load file
              <input type="file" accept=".yaml,.yml,.json,.conf,.kubeconfig,text/plain" @change="onFilePicked" />
            </label>
          </span>
        </span>
        <div
          class="drop-wrap"
          :class="{ dragging: dragActive }"
          @dragover.prevent="dragActive = true"
          @dragleave.prevent="dragActive = false"
          @drop.prevent="onDropFile"
        >
          <textarea
            v-model="kubeconfigText"
            class="mono-area"
            rows="5"
            spellcheck="false"
            autocomplete="off"
            placeholder="Paste or drop a kubeconfig file…&#10;apiVersion: v1&#10;kind: Config&#10;clusters:&#10;  - name: prod"
          />
        </div>
        <small>Parsed locally in your browser. Only the selected API server URL, CA, namespace, and bearer token are saved.</small>
        <small v-if="showFileUploadError" class="inline-err">{{ showFileUploadError }}</small>
      </div>

      <div v-if="parsedKubeconfig && !parsedKubeconfig.ok" class="banner warn" role="status">
        <span class="banner-icon">!</span>
        <div>
          <strong>Could not extract cluster</strong>
          <small>{{ parsedKubeconfig.error }}</small>
        </div>
      </div>

      <template v-else-if="activeContext">
        <label v-if="availableContexts.length > 1" class="field">
          <span class="field-label"><span>Context</span><em>{{ availableContexts.length }} found</em></span>
          <select v-model="selectedContextName" class="select-input">
            <option v-for="ctx in availableContexts" :key="ctx.name" :value="ctx.name">
              {{ ctx.name }} — {{ ctx.apiUrl }}
            </option>
          </select>
        </label>

        <div class="summary-pill" role="status">
          <span class="pill-dot" :class="{ warn: Boolean(activeContext.warning) }" />
          <span>
            Extracted <strong>{{ activeContext.clusterName || activeContext.name }}</strong>
            · <code>{{ apiUrl || activeContext.apiUrl }}</code>
            · namespace <code>{{ namespace || activeContext.namespace }}</code>
            <template v-if="ca.trim()"> · CA included</template>
          </span>
        </div>

        <div v-if="activeContext.warning" class="banner warn" role="status">
          <span class="banner-icon">!</span>
          <div>
            <strong>Bearer token needed</strong>
            <small>{{ activeContext.warning }}</small>
          </div>
        </div>

        <div class="grid-2">
          <label class="field">
            <span class="field-label"><span>Connection name</span></span>
            <input v-model="name" autocomplete="off" placeholder="prod-k3s" />
          </label>
          <label class="field">
            <span class="field-label"><span>Default namespace</span></span>
            <input v-model="namespace" autocomplete="off" placeholder="default" @input="testResult = null" />
          </label>
        </div>

        <label class="field">
          <span class="field-label"><span>API Server URL</span><em>Editable</em></span>
          <input
            v-model="apiUrl"
            type="url"
            inputmode="url"
            autocomplete="url"
            placeholder="https://10.0.0.1:6443"
            @input="testResult = null"
          />
          <small>Override if your kubeconfig points to localhost (e.g. <code>127.0.0.1:6443</code>).</small>
        </label>

        <label v-if="activeContext.warning || !token" class="field">
          <span class="field-label"><span>Service Account Token</span><em>Required</em></span>
          <span class="secret-wrap">
            <input
              v-model="token"
              :type="showToken ? 'text' : 'password'"
              autocomplete="new-password"
              placeholder="Paste a ServiceAccount bearer token"
              @input="testResult = null"
            />
            <button
              type="button"
              class="reveal"
              :aria-label="showToken ? 'Hide token' : 'Show token'"
              :aria-pressed="showToken"
              @click="showToken = !showToken"
            >
              {{ showToken ? 'Hide' : 'Show' }}
            </button>
          </span>
        </label>
      </template>
    </section>

    <section v-else class="section">
      <div class="grid-2">
        <label class="field">
          <span class="field-label"><span>Connection name</span></span>
          <input v-model="name" autocomplete="off" placeholder="Production k3s" />
        </label>
        <label class="field">
          <span class="field-label"><span>Default namespace</span></span>
          <input v-model="namespace" autocomplete="off" placeholder="default" @input="testResult = null" />
        </label>
      </div>

      <label class="field">
        <span class="field-label"><span>API Server URL</span><em>Required</em></span>
        <input
          v-model="apiUrl"
          type="url"
          inputmode="url"
          autocomplete="url"
          placeholder="https://10.0.0.1:6443"
          @input="testResult = null"
        />
        <small>HTTPS endpoint of your Kubernetes API server (private cluster IPs supported).</small>
      </label>

      <label class="field">
        <span class="field-label"><span>Service Account Token</span><em>Required</em></span>
        <span class="secret-wrap">
          <input
            v-model="token"
            :type="showToken ? 'text' : 'password'"
            autocomplete="new-password"
            placeholder="eyJhbGciOiJSUzI1NiIs..."
            @input="testResult = null"
          />
          <button
            type="button"
            class="reveal"
            :aria-label="showToken ? 'Hide token' : 'Show token'"
            :aria-pressed="showToken"
            @click="showToken = !showToken"
          >
            {{ showToken ? 'Hide' : 'Show' }}
          </button>
        </span>
        <small>Encrypted in private component context; never exposed to callers or prompts.</small>
      </label>
    </section>

    <div class="advanced-box">
      <button
        type="button"
        class="advanced-toggle"
        :aria-expanded="advancedOpen"
        :aria-controls="advPanelId"
        @click="advancedOpen = !advancedOpen"
      >
        <span class="adv-left">
          <span class="adv-title-row">
            <strong>Advanced settings</strong>
            <span v-if="advancedCustomizedCount" class="adv-badge" :class="{ warn: hasWarningAdvanced }">
              {{ hasWarningAdvanced ? 'TLS unverified' : `${advancedCustomizedCount} set` }}
            </span>
          </span>
          <small>{{ advancedSummary }}</small>
        </span>
        <svg
          class="adv-chevron"
          :class="{ open: advancedOpen }"
          viewBox="0 0 16 16"
          fill="none"
          stroke="currentColor"
          stroke-width="1.8"
          stroke-linecap="round"
          stroke-linejoin="round"
          aria-hidden="true"
        >
          <path d="M4 6l4 4 4-4" />
        </svg>
      </button>

      <div v-if="advancedOpen" :id="advPanelId" class="advanced-body">
        <label class="field">
          <span class="field-label"><span>Cluster CA Certificate (PEM)</span><em>Optional</em></span>
          <textarea
            v-model="ca"
            class="mono-area"
            rows="3"
            spellcheck="false"
            placeholder="-----BEGIN CERTIFICATE-----&#10;...&#10;-----END CERTIFICATE-----"
            @input="testResult = null"
          />
          <small>Required only if your cluster uses a private CA not trusted by the host.</small>
        </label>

        <label class="field">
          <span class="field-label"><span>Allowed Namespaces</span><em>Optional</em></span>
          <input
            v-model="allowedNamespaces"
            autocomplete="off"
            placeholder="default, staging, production"
            @input="testResult = null"
          />
          <small>Comma-separated allowlist restricting every read and write tool. Leave empty for all accessible namespaces.</small>
        </label>

        <div class="grid-2">
          <label class="field">
            <span class="field-label"><span>Request timeout (sec)</span></span>
            <input v-model.number="timeoutSeconds" type="number" min="5" max="120" @input="testResult = null" />
          </label>
          <label class="field">
            <span class="field-label"><span>Default log tail lines</span></span>
            <input v-model.number="defaultTailLines" type="number" min="1" max="2000" @input="testResult = null" />
          </label>
        </div>

        <label class="toggle-row">
          <input v-model="insecureSkipVerify" type="checkbox" @change="testResult = null" />
          <span class="toggle-copy">
            <strong>Skip TLS verification</strong>
            <small>Disable certificate verification for self-signed local dev or lab clusters.</small>
          </span>
        </label>

        <div v-if="insecureSkipVerify" class="banner warn" role="status">
          <span class="banner-icon">!</span>
          <div>
            <strong>TLS verification disabled</strong>
            <small>Only use this for trusted internal dev clusters. Prefer pasting the Cluster CA Certificate for production.</small>
          </div>
        </div>
      </div>
    </div>

    <p class="security-note">
      <span aria-hidden="true">◆</span>
      <span>Token is encrypted at rest. Kubernetes <code>Secret</code> objects are permanently blocked, and scaling, restarts, or pod deletes always require human approval.</span>
    </p>

    <div v-if="error" class="banner error" role="alert">
      <span class="banner-icon">!</span>
      <div>
        <strong>Connection check failed</strong>
        <small>{{ error }}</small>
      </div>
    </div>

    <div v-if="testResult" class="banner success" role="status">
      <span class="banner-icon">✓</span>
      <div>
        <strong>Cluster reachable · {{ testResult.version || 'Kubernetes' }}</strong>
        <small>
          <template v-if="testResult.namespace_count && testResult.namespace_count > 0">
            {{ testResult.namespace_count }} accessible namespace{{ testResult.namespace_count === 1 ? '' : 's' }}<template v-if="testResult.sample_namespaces?.length">: {{ testResult.sample_namespaces.join(', ') }}</template>.
          </template>
          <template v-else>
            Connected to API server (namespace listing restricted by RBAC; default namespace still usable).
          </template>
        </small>
      </div>
    </div>

    <div v-if="savedMessage" class="banner success" role="status">
      <span class="banner-icon">✓</span>
      <div><strong>{{ savedMessage }}</strong></div>
    </div>

    <footer class="actions">
      <button type="button" class="secondary" :disabled="testing || saving" @click="testConnection">
        <span v-if="testing" class="spinner dark" />
        {{ testing ? 'Testing…' : 'Test Connection' }}
      </button>
      <button type="submit" class="primary" :disabled="saving || testing">
        <span v-if="saving" class="spinner" />
        {{ saving ? (isReconnect ? 'Updating…' : 'Connecting…') : (isReconnect ? 'Update & Reconnect' : 'Save & Connect') }}
      </button>
    </footer>
  </form>
</template>
