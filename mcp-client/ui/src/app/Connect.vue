<script setup lang="ts">
import { computed, onBeforeUnmount, ref } from 'vue'
import { api } from '@wippy-fe/proxy'
import { useEvents, useProps } from '@wippy-fe/webcomponent-vue'

import CatalogPicker from './CatalogPicker.vue'
import {
  resolveServerEndpoint,
  serverMonogram,
  type CatalogAuthType,
  type CatalogServer,
} from '../catalog'
import { createOAuthFlow } from '../oauth'
import type { ConnectProps, ConnectEvents } from '../types'

type AuthMode = CatalogAuthType
const ALL_AUTH_MODES: ReadonlyArray<readonly [AuthMode, string, string]> = [
  ['oauth', 'Sign in with OAuth', 'Authorize your account'],
  ['none', 'No authentication', 'Public or network-protected'],
  ['bearer', 'Access token', 'Paste an existing bearer token'],
  ['header', 'API key', 'Custom request header'],
]

const props = useProps<ConnectProps>()
const emit = useEvents<ConnectEvents>()

const existingId = computed(() => props.value.componentId || '')
const selectedPreset = ref<CatalogServer | null>(null)
const selectedRegion = ref('')
const viewMode = ref<'catalog' | 'form'>(existingId.value ? 'form' : 'catalog')

const name = ref('Remote MCP')
const endpoint = ref('')
const authMode = ref<AuthMode>('oauth')
const clientId = ref('')
const clientSecret = ref('')
const clientAuthMethod = ref('none')
const scopes = ref('')
const oauth = createOAuthFlow()
onBeforeUnmount(() => oauth.cancel())
const bearerToken = ref('')
const headerName = ref('X-API-Key')
const headerValue = ref('')
const protocolVersion = ref('2025-11-25')
const showSecret = ref(false)
const advancedOpen = ref(false)
const advPanelId = `mcp-adv-${Math.random().toString(36).slice(2, 9)}`
const busy = ref(false)
const error = ref('')
const result = ref<{ toolCount: number } | null>(null)

const advancedCustomizedCount = computed(() => {
  let count = 0
  if (authMode.value === 'oauth') {
    if (clientId.value.trim()) count += 1
    if (clientSecret.value) count += 1
    if (clientAuthMethod.value !== 'none') count += 1
    if (scopes.value.trim()) count += 1
  }
  const defaultProtocol = selectedPreset.value?.protocol_version || '2025-11-25'
  if (protocolVersion.value.trim() && protocolVersion.value.trim() !== defaultProtocol) count += 1
  return count
})

const availableAuthModes = computed(() => {
  if (!selectedPreset.value) return ALL_AUTH_MODES
  const allowed = new Set(selectedPreset.value.supported_auth)
  return ALL_AUTH_MODES.filter(([mode]) => allowed.has(mode))
})

const endpointReadOnly = computed(() => Boolean(selectedPreset.value) && !existingId.value)

const submitLabel = computed(() =>
  busy.value
    ? 'Connecting…'
    : authMode.value === 'oauth'
      ? (existingId.value ? 'Sign in again' : 'Sign in with OAuth')
      : existingId.value
        ? 'Verify and reconnect'
        : 'Verify and connect',
)

function choosePreset(server: CatalogServer) {
  selectedPreset.value = server
  selectedRegion.value = server.regions?.[0]?.id || ''
  name.value = server.name
  authMode.value = server.auth_type
  headerName.value = server.header_name || 'X-API-Key'
  protocolVersion.value = server.protocol_version || '2025-11-25'
  endpoint.value = resolveServerEndpoint(server, server.auth_type, selectedRegion.value)
  error.value = ''
  result.value = null
  viewMode.value = 'form'
}

function chooseCustom() {
  selectedPreset.value = null
  selectedRegion.value = ''
  name.value = 'Remote MCP'
  endpoint.value = ''
  authMode.value = 'oauth'
  headerName.value = 'X-API-Key'
  protocolVersion.value = '2025-11-25'
  error.value = ''
  result.value = null
  viewMode.value = 'form'
}

function backToCatalog() {
  selectedPreset.value = null
  selectedRegion.value = ''
  error.value = ''
  result.value = null
  viewMode.value = 'catalog'
}

function selectRegion(regionId: string) {
  selectedRegion.value = regionId
  if (selectedPreset.value) {
    endpoint.value = resolveServerEndpoint(selectedPreset.value, authMode.value, regionId)
  }
  result.value = null
}

function selectAuth(mode: AuthMode) {
  authMode.value = mode
  if (selectedPreset.value) {
    endpoint.value = resolveServerEndpoint(selectedPreset.value, mode, selectedRegion.value)
  }
  error.value = ''
  result.value = null
}

function validationError(): string {
  if (!endpoint.value.trim()) return 'Enter the MCP server endpoint.'
  try {
    const u = new URL(endpoint.value.trim())
    if (!['http:', 'https:'].includes(u.protocol)) return 'The endpoint must use HTTP or HTTPS.'
  } catch {
    return 'Enter a valid MCP endpoint URL.'
  }
  if (authMode.value === 'bearer' && !bearerToken.value.trim()) return 'Enter the access token.'
  if (authMode.value === 'header' && (!headerName.value.trim() || !headerValue.value.trim())) return 'Enter both the API-key header and value.'
  return ''
}

function privateContext() {
  return {
    auth_type: authMode.value,
    endpoint_url: endpoint.value.trim(),
    bearer_token: authMode.value === 'bearer' ? bearerToken.value.trim() : '',
    header_name: authMode.value === 'header' ? headerName.value.trim() : '',
    header_value: authMode.value === 'header' ? headerValue.value.trim() : '',
    protocol_version: protocolVersion.value.trim() || '2025-11-25',
  }
}

async function save() {
  error.value = validationError()
  result.value = null
  if (error.value) return
  busy.value = true
  try {
    if (authMode.value === 'oauth') {
      await oauth.start({
        name: name.value.trim() || 'Remote MCP',
        scopes: scopes.value.trim() ? scopes.value.trim().split(/\s+/) : [],
        ...(existingId.value ? { component_id: existingId.value } : {}),
        provider_options: {
          endpoint_url: endpoint.value.trim(),
          protocol_version: protocolVersion.value.trim(),
          client_id: clientId.value.trim(),
          client_secret: clientSecret.value,
          token_endpoint_auth_method: clientAuthMethod.value,
        },
      })
      emit('connection-saved', { success: true, ...(existingId.value ? { component_id: existingId.value } : {}) })
      return
    }
    const displayName = name.value.trim() || 'Remote MCP'
    let response
    if (existingId.value) {
      response = await api.put(`/api/v1/mcp-client/connections/${encodeURIComponent(existingId.value)}`, {
        name: displayName,
        private_context: privateContext(),
      })
    } else if (selectedPreset.value) {
      response = await api.post(`/api/v1/mcp-client/catalog/${encodeURIComponent(selectedPreset.value.id)}/connect`, {
        name: displayName,
        auth_type: authMode.value,
        region: selectedRegion.value || undefined,
        bearer_token: authMode.value === 'bearer' ? bearerToken.value.trim() : undefined,
        header_name: authMode.value === 'header' ? headerName.value.trim() : undefined,
        header_value: authMode.value === 'header' ? headerValue.value.trim() : undefined,
        validate: true,
      })
    } else {
      response = await api.post('/api/v1/connections', {
        impl_id: 'kickside.mcp_client:remote_connection',
        name: displayName,
        private_context: privateContext(),
        validate: true,
      })
    }
    const data = response.data
    if (!data?.success) throw new Error(data?.error || 'The server could not be verified.')
    result.value = { toolCount: Number(data.tool_count ?? 0) }
    emit('connection-saved', { success: true, component_id: data.component_id || existingId.value })
  } catch (e) {
    error.value = e instanceof Error ? e.message : String(e)
    emit('connection-saved', { success: false, error: error.value })
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <CatalogPicker
    v-if="viewMode === 'catalog' && !existingId"
    @choose="choosePreset"
    @custom="chooseCustom"
  />
  <form v-else class="mcp connect" aria-label="Remote MCP connection" @submit.prevent="save">
    <div v-if="!existingId" class="preset-nav">
      <button type="button" class="back-btn" :disabled="busy" @click="backToCatalog">← Server catalog</button>
      <a
        v-if="selectedPreset?.docs_url"
        class="docs-link"
        :href="selectedPreset.docs_url"
        target="_blank"
        rel="noopener noreferrer"
      >Setup docs ↗</a>
    </div>

    <div v-if="selectedPreset && !existingId" class="preset-banner">
      <span class="server-avatar" :data-cat="selectedPreset.category" aria-hidden="true">{{ serverMonogram(selectedPreset.name) }}</span>
      <span class="preset-copy">
        <strong>
          {{ selectedPreset.name }}
          <span v-if="selectedPreset.verified" class="verified-mark" title="Verified official endpoint">✓</span>
        </strong>
        <small>{{ selectedPreset.description }}</small>
      </span>
    </div>

    <section class="section" aria-labelledby="mcp-server-heading">
      <div id="mcp-server-heading" class="section-title">Server details</div>
      <label class="field"><span>Connection name</span><input v-model="name" autocomplete="off" placeholder="Engineering tools" /></label>
      <div v-if="selectedPreset?.regions?.length && !existingId" class="field">
        <span>Region</span>
        <div class="region-strip" role="radiogroup" aria-label="Server region">
          <button
            v-for="region in selectedPreset.regions"
            :key="region.id"
            type="button"
            class="cat-pill"
            :class="{ active: selectedRegion === region.id }"
            role="radio"
            :aria-checked="selectedRegion === region.id"
            @click="selectRegion(region.id)"
          >{{ region.label }}</button>
        </div>
      </div>
      <label class="field">
        <span>Streamable HTTP endpoint <em>{{ endpointReadOnly ? 'Curated' : 'Required' }}</em></span>
        <input v-model="endpoint" :readonly="endpointReadOnly" type="url" inputmode="url" autocomplete="url" placeholder="https://mcp.example.com/mcp" @input="result=null" />
        <small>{{ endpointReadOnly ? 'Pinned to the verified official endpoint.' : 'The exact MCP endpoint, not the provider homepage.' }}</small>
      </label>
    </section>

    <section class="section" aria-labelledby="mcp-auth-heading">
      <div id="mcp-auth-heading" class="section-title">Authentication</div>
      <div class="auth-grid" role="radiogroup" aria-label="Authentication method">
        <button
          v-for="mode in availableAuthModes"
          :key="mode[0]"
          type="button"
          :disabled="busy"
          class="auth-card"
          :class="{active:authMode===mode[0]}"
          role="radio"
          :aria-checked="authMode===mode[0]"
          @click="selectAuth(mode[0])"
        >
          <span class="radio-dot"></span>
          <strong>{{mode[1]}}</strong>
          <small>{{mode[2]}}</small>
        </button>
      </div>
      <p v-if="authMode==='oauth'" class="footnote">Sign in on the server’s authorization page and choose the access to grant. KickSide renews the connection automatically when supported.</p>
      <label v-if="authMode==='bearer'" class="field secret-field"><span>Access token <em>Required</em></span><span class="secret-wrap"><input v-model="bearerToken" :type="showSecret?'text':'password'" autocomplete="new-password" placeholder="Paste a token issued for this MCP server" /><button type="button" class="reveal" :aria-label="showSecret?'Hide token':'Show token'" :aria-pressed="showSecret" @click="showSecret=!showSecret">{{showSecret?'Hide':'Show'}}</button></span><small>Sent as <code>Authorization: Bearer</code> on every MCP request.</small></label>
      <div v-if="authMode==='header'" class="header-pair"><label class="field"><span>Header name <em>Required</em></span><input v-model="headerName" autocomplete="off" placeholder="X-API-Key" /></label><label class="field secret-field"><span>Header value <em>Required</em></span><span class="secret-wrap"><input v-model="headerValue" :type="showSecret?'text':'password'" autocomplete="new-password" /><button type="button" class="reveal" :aria-label="showSecret?'Hide header value':'Show header value'" :aria-pressed="showSecret" @click="showSecret=!showSecret">{{showSecret?'Hide':'Show'}}</button></span></label></div>
      <p class="security-note"><span aria-hidden="true">◆</span> Credentials stay on the server and never enter agent prompts.</p>
    </section>

    <div class="advanced-box">
      <button type="button" class="advanced-toggle" :aria-expanded="advancedOpen" :aria-controls="advPanelId" @click="advancedOpen=!advancedOpen">
        <span class="advanced-toggle-label">
          Advanced protocol settings
          <span v-if="advancedCustomizedCount" class="adv-badge">{{advancedCustomizedCount}} customized</span>
        </span>
        <svg class="adv-chevron" :class="{ open: advancedOpen }" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
          <path d="M4 6l4 4 4-4" />
        </svg>
      </button>
      <section v-if="advancedOpen" :id="advPanelId" class="advanced">
        <template v-if="authMode==='oauth'">
          <label class="field"><span>OAuth client id</span><input v-model="clientId" autocomplete="off" /><small>Leave blank for automatic client registration. Some services require a registered client.</small></label>
          <label class="field"><span>OAuth client secret</span><input v-model="clientSecret" type="password" autocomplete="new-password" /></label>
          <label class="field"><span>Client authentication</span><select v-model="clientAuthMethod"><option value="none">Public client (PKCE)</option><option value="client_secret_post">Client secret in request body</option><option value="client_secret_basic">Client secret with HTTP Basic</option></select></label>
          <label class="field"><span>Requested scopes</span><input v-model="scopes" autocomplete="off" /><small>Space-separated permissions. Leave blank to use the server’s requested permissions.</small></label>
        </template>
        <label class="field"><span>MCP protocol version</span><input v-model="protocolVersion" autocomplete="off" /><small>The server may negotiate another supported version during initialization.</small></label>
      </section>
    </div>

    <div v-if="error" class="feedback error" role="alert"><span>!</span><div><strong>Connection failed</strong><small>{{error}}</small></div></div>
    <div v-if="result" class="feedback success" role="status"><span>✓</span><div><strong>Connection verified</strong><small>{{result.toolCount ? `${result.toolCount} tools discovered and ready.` : 'The MCP handshake completed successfully.'}}</small></div></div>
    <p class="footnote">A worker starts only while this connection is in use.</p>
    <button class="primary" type="submit" :disabled="busy"><span v-if="busy" class="spinner"></span>{{submitLabel}}</button>
  </form>
</template>
