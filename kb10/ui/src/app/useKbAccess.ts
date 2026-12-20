// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { ref, computed, watch } from 'vue'
import { api, host } from '@wippy-fe/proxy'

// Component access bits of the caller's effective mask (READ 1, WRITE 2, DELETE 4,
// ADMIN 8). Adding and removing content is a write to the knowledge base, the
// permission the knowledge content endpoints enforce.
const WRITE = 2

// The caller's access to a knowledge base, read from the Knowledge detail
// endpoint: the same authorized read whose access_level drives the Knowledge
// header. Write actions stay hidden until that mask is known.
export function useKbAccess(kbId: () => string) {
  const accessLevel = ref<number | null>(null)
  const error = ref('')
  let seq = 0

  async function load() {
    const id = kbId()
    const request = ++seq
    accessLevel.value = null
    error.value = ''
    if (!id) return
    try {
      const { data } = await api.get(`/api/v1/knowledge/${encodeURIComponent(id)}`)
      if (request !== seq) return
      if (!data?.success || typeof data.access_level !== 'number') {
        error.value = data?.error || 'Could not read your access to this knowledge base'
        return
      }
      accessLevel.value = data.access_level
    } catch (e: any) {
      if (request !== seq) return
      error.value = e?.response?.data?.error || e?.message || 'Could not read your access to this knowledge base'
      host.handleError(e?.response?.status === 401 ? 'auth-expired' : 'other', e)
    }
  }

  watch(kbId, () => { void load() }, { immediate: true })

  const canWrite = computed(() => accessLevel.value !== null && (accessLevel.value & WRITE) !== 0)
  return { accessLevel, canWrite, error }
}
