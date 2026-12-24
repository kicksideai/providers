// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { api } from '@wippy-fe/proxy'

export type CatalogAuthType = 'oauth' | 'bearer' | 'header' | 'none'

export interface CatalogRegion {
  id: string
  label: string
  url: string
}

export interface CatalogCategory {
  id: string
  label: string
}

export interface CatalogServer {
  id: string
  name: string
  description: string
  category: string
  tags: string[]
  icon: string
  transport: 'streamable-http'
  url: string
  oauth_url?: string
  auth_type: CatalogAuthType
  supported_auth: CatalogAuthType[]
  header_name?: string
  regions?: CatalogRegion[]
  docs_url: string
  recommended: boolean
  verified: boolean
  protocol_version: string
}

export interface CatalogResponse {
  servers: CatalogServer[]
  categories: CatalogCategory[]
  total: number
}

const AUTH_LABELS: Record<CatalogAuthType, string> = {
  oauth: 'OAuth',
  bearer: 'Bearer',
  header: 'API key',
  none: 'Public',
}

export function authLabel(auth: CatalogAuthType): string {
  return AUTH_LABELS[auth] || auth
}

export function resolveServerEndpoint(
  server: CatalogServer,
  authType: CatalogAuthType,
  regionId?: string,
): string {
  if (regionId && server.regions?.length) {
    const match = server.regions.find((r) => r.id === regionId)
    if (match) return match.url
  }
  if (authType === 'oauth' && server.oauth_url) return server.oauth_url
  return server.url
}

export function filterCatalogServers(
  servers: CatalogServer[],
  opts: { query?: string; category?: string; tag?: string },
): CatalogServer[] {
  const q = (opts.query || '').trim().toLowerCase()
  const category = (opts.category || '').trim().toLowerCase()
  const tag = (opts.tag || '').trim().toLowerCase()
  return servers.filter((s) => {
    if (category && category !== 'all') {
      if (category === 'recommended') {
        if (!s.recommended) return false
      } else if (s.category !== category) {
        return false
      }
    }
    if (tag && !s.tags.some((t) => t.toLowerCase() === tag)) return false
    if (!q) return true
    return (
      s.id.toLowerCase().includes(q) ||
      s.name.toLowerCase().includes(q) ||
      s.description.toLowerCase().includes(q) ||
      s.category.toLowerCase().includes(q) ||
      s.tags.some((t) => t.toLowerCase().includes(q))
    )
  })
}

export function serverMonogram(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean)
  if (parts.length >= 2) return (parts[0][0] + parts[1][0]).toUpperCase()
  return (parts[0] || '?').slice(0, 2).toUpperCase()
}

export async function fetchCatalog(): Promise<CatalogResponse> {
  const response = await api.get('/api/v1/mcp-client/catalog')
  const data = response?.data
  if (!data?.success || !Array.isArray(data.servers)) {
    throw new Error(data?.error || 'Could not load the MCP server catalog.')
  }
  return {
    servers: data.servers as CatalogServer[],
    categories: Array.isArray(data.categories) ? (data.categories as CatalogCategory[]) : [],
    total: Number(data.total ?? data.servers.length),
  }
}
