// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { onUnmounted, ref, shallowRef } from 'vue'
import { latestRequest } from '@kickside/ui-kit/latestRequest'
import { listBrowsers, listRequests } from './api.ts'
import type { Browser, Handoff } from './types.ts'
import { useChanges } from './use-changes.ts'

const CLOCK_MS = 15_000

// The browsers of the person and the pages that wait for them. They follow each change on the server.
export function useBrowsers() {
  const browsers = shallowRef<Browser[]>([])
  const requests = shallowRef<Handoff[]>([])
  const loaded = ref(false)
  const error = ref('')
  const now = ref(Date.now())
  const begin = latestRequest()

  async function refresh() {
    const current = begin()
    try {
      const [open, all] = await Promise.all([listRequests(), listBrowsers()])
      if (!current()) return
      const waiting = new Set(open.map((h) => h.browser_id))
      requests.value = open
      browsers.value = all.map((b) => ({ ...b, waiting: waiting.has(b.browser_id) }))
      error.value = ''
    } catch (cause) {
      if (current()) error.value = (cause as Error).message
    }
    now.value = Date.now()
    if (current()) loaded.value = true
  }

  const clock = setInterval(() => { now.value = Date.now() }, CLOCK_MS)
  useChanges(refresh)
  void refresh()
  onUnmounted(() => {
    begin()
    clearInterval(clock)
  })
  return { browsers, requests, loaded, error, now, refresh }
}
