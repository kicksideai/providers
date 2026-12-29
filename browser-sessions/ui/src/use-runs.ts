// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { onUnmounted, ref, shallowRef, watch } from 'vue'
import { latestRequest } from '@kickside/ui-kit/latestRequest'
import { listRuns, names } from './api.ts'
import type { Run } from './types.ts'
import { useChanges } from './use-changes.ts'

// The runs of all browsers or of one, the newest first, with the names of the other people who used them.
export function useRuns(browserId: () => string | undefined) {
  const runs = shallowRef<Run[]>([])
  const icons = shallowRef<Record<string, string>>({})
  const people = ref<Record<string, string>>({})
  const cut = ref(false)
  const loaded = ref(false)
  const error = ref('')
  const begin = latestRequest()

  // The parts that the person asked for, so that a change on the server brings all of them up to date.
  let parts = 1

  async function refresh() {
    const current = begin()
    try {
      const list: Run[] = []
      const pictures: Record<string, string> = {}
      let after: string | undefined
      for (let part = 0; part < parts && (part === 0 || after); part += 1) {
        const found = await listRuns(browserId(), after)
        if (!current()) return
        list.push(...found.runs)
        Object.assign(pictures, found.icons)
        after = found.next
      }
      runs.value = list
      cut.value = !!after
      icons.value = pictures
      error.value = ''
      const unknown = [...new Set(list.map((r) => r.actor).filter((id): id is string => !!id && !(id in people.value)))]
      if (unknown.length) people.value = { ...people.value, ...Object.fromEntries(unknown.map((id) => [id, ''])), ...await names(unknown) }
    } catch (cause) {
      if (current()) error.value = (cause as Error).message
    }
    if (current()) loaded.value = true
  }

  function older() {
    parts += 1
    return refresh()
  }

  watch(browserId, () => {
    parts = 1
    void refresh()
  })
  useChanges(refresh)
  void refresh()
  onUnmounted(begin)
  return { runs, icons, people, cut, loaded, error, refresh, older }
}
