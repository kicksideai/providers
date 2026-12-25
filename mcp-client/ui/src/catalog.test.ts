// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { describe, expect, it, vi } from 'vitest'
import { mount } from '@vue/test-utils'
import {
  authLabel,
  filterCatalogServers,
  resolveServerEndpoint,
  serverMonogram,
  type CatalogCategory,
  type CatalogServer,
} from './catalog'
import CatalogPicker from './app/CatalogPicker.vue'

vi.mock('@wippy-fe/proxy', () => ({
  api: {
    get: vi.fn(),
    post: vi.fn(),
    put: vi.fn(),
  },
}))

const CATEGORIES: CatalogCategory[] = [
  { id: 'developer', label: 'Developer & Code' },
  { id: 'observability', label: 'Observability' },
]

const SERVERS: CatalogServer[] = [
  {
    id: 'linear',
    name: 'Linear',
    description: 'Issues, projects, cycles, and roadmaps.',
    category: 'developer',
    tags: ['issues', 'planning'],
    icon: 'linear',
    transport: 'streamable-http',
    url: 'https://mcp.linear.app/mcp',
    auth_type: 'oauth',
    supported_auth: ['oauth', 'bearer'],
    docs_url: 'https://linear.app/docs/mcp',
    recommended: true,
    verified: true,
    protocol_version: '2025-11-25',
  },
  {
    id: 'context7',
    name: 'Context7',
    description: 'Library documentation lookup.',
    category: 'developer',
    tags: ['docs', 'libraries'],
    icon: 'context7',
    transport: 'streamable-http',
    url: 'https://mcp.context7.com/mcp',
    oauth_url: 'https://mcp.context7.com/mcp/oauth',
    auth_type: 'header',
    supported_auth: ['header', 'bearer', 'oauth'],
    header_name: 'CONTEXT7_API_KEY',
    docs_url: 'https://context7.com/docs/overview',
    recommended: true,
    verified: true,
    protocol_version: '2025-11-25',
  },
  {
    id: 'datadog',
    name: 'Datadog',
    description: 'Logs, metrics, and traces.',
    category: 'observability',
    tags: ['logs', 'apm'],
    icon: 'datadog',
    transport: 'streamable-http',
    url: 'https://mcp.datadoghq.com/v1/mcp',
    regions: [
      { id: 'us', label: 'US', url: 'https://mcp.datadoghq.com/v1/mcp' },
      { id: 'eu', label: 'EU', url: 'https://mcp.datadoghq.eu/v1/mcp' },
    ],
    auth_type: 'oauth',
    supported_auth: ['oauth'],
    docs_url: 'https://docs.datadoghq.com/bits_ai/mcp_server/',
    recommended: false,
    verified: true,
    protocol_version: '2025-11-25',
  },
]

describe('catalog helpers', () => {
  it('filters by category, recommended, tag, and search query', () => {
    expect(filterCatalogServers(SERVERS, {}).length).toBe(3)
    expect(filterCatalogServers(SERVERS, { category: 'recommended' }).map((s) => s.id)).toEqual(['linear', 'context7'])
    expect(filterCatalogServers(SERVERS, { category: 'observability' }).map((s) => s.id)).toEqual(['datadog'])
    expect(filterCatalogServers(SERVERS, { tag: 'apm' }).map((s) => s.id)).toEqual(['datadog'])
    expect(filterCatalogServers(SERVERS, { query: 'DOCS' }).map((s) => s.id)).toEqual(['context7'])
    expect(filterCatalogServers(SERVERS, { query: 'nothing-here' })).toEqual([])
  })

  it('resolves regional and oauth_url overrides cleanly', () => {
    expect(resolveServerEndpoint(SERVERS[2], 'oauth', 'eu')).toBe('https://mcp.datadoghq.eu/v1/mcp')
    expect(resolveServerEndpoint(SERVERS[2], 'oauth', 'us')).toBe('https://mcp.datadoghq.com/v1/mcp')
    expect(resolveServerEndpoint(SERVERS[1], 'oauth')).toBe('https://mcp.context7.com/mcp/oauth')
    expect(resolveServerEndpoint(SERVERS[1], 'header')).toBe('https://mcp.context7.com/mcp')
    expect(authLabel('header')).toBe('API key')
    expect(serverMonogram('Hugging Face')).toBe('HF')
    expect(serverMonogram('Linear')).toBe('LI')
  })
})

describe('CatalogPicker', () => {
  it('renders servers, filters by category and search, emits choose and custom', async () => {
    const wrapper = mount(CatalogPicker, { props: { servers: SERVERS, categories: CATEGORIES } })
    expect(wrapper.findAll('.server-card').length).toBe(3)

    const obsTab = wrapper.findAll('[role="tab"]').find((b) => b.text() === 'Observability')
    await obsTab!.trigger('click')
    expect(wrapper.findAll('.server-card').length).toBe(1)
    expect(wrapper.text()).toContain('Datadog')

    await wrapper.find('.server-card').trigger('click')
    expect(wrapper.emitted('choose')?.[0]?.[0]).toEqual(SERVERS[2])

    const allTab = wrapper.findAll('[role="tab"]').find((b) => b.text() === 'All')
    await allTab!.trigger('click')
    await wrapper.find('input[type="search"]').setValue('nonexistent')
    expect(wrapper.text()).toContain('No matching servers')

    await wrapper.find('.custom-link').trigger('click')
    expect(wrapper.emitted('custom')?.length).toBe(1)
  })

  it('exposes full server description tooltip and preserves single-line strip, chip metrics, and high-contrast verified badge', async () => {
    const wrapper = mount(CatalogPicker, { props: { servers: SERVERS, categories: CATEGORIES } })
    const descs = wrapper.findAll('.server-desc')
    expect(descs.map((d) => d.attributes('title'))).toEqual(SERVERS.map((s) => s.description))

    const fsModule = 'node:' + 'fs'
    const { readFileSync } = await import(/* @vite-ignore */ fsModule) as { readFileSync: (path: string, encoding: string) => string }
    const css = readFileSync('src/styles.css', 'utf8')
    const stripBlock = css.match(/\.category-strip\s*\{[^}]+\}/)?.[0] ?? ''
    expect(stripBlock).toContain('flex-wrap: nowrap')
    expect(stripBlock).toContain('overflow-x: auto')

    const activePillBlock = css.match(/\.cat-pill\.active\s*\{[^}]+\}/)?.[0] ?? ''
    expect(activePillBlock).toContain('font-weight: 500')
    expect(activePillBlock).not.toContain('font-weight: 600')

    const verifiedBlock = css.match(/\.verified-mark\s*\{[^}]+\}/)?.[0] ?? ''
    expect(verifiedBlock).toContain('background: var(--kx-wash-success)')
    expect(verifiedBlock).toContain('color: var(--kx-ink-success)')
  })
})
