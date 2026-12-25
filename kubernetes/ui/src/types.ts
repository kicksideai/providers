// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
export interface ConnectProps {
  componentId?: string
  initialName?: string
}

export interface ConnectEvents {
  'connection-saved': {
    success: boolean
    component_id?: string
    error?: string
  }
}

export interface TestConnectionResponse {
  success: boolean
  version?: string
  namespace_count?: number
  sample_namespaces?: string[]
  error?: string
}
