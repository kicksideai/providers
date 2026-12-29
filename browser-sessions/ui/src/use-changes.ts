// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { onUnmounted } from 'vue'
import { on } from '@wippy-fe/proxy'
import { useHostVisibilityRefresh } from '@wippy-fe/webcomponent-vue'

const TOPIC = 'kickside.browser_sessions.changed'
// An agent does several steps in a second. They are read together.
const TOGETHER_MS = 300
// While the steps go on, a list reads again after this time. The first change shows at once.
const EVERY_MS = 3000

// useChanges reads again when the server tells of a change, when the connection comes back, and when the page is seen again.
export function useChanges(read: () => Promise<void>, every = EVERY_MS) {
  let timer: ReturnType<typeof setTimeout> | undefined
  let last = -every
  const changed = () => {
    timer ??= setTimeout(() => {
      timer = undefined
      last = performance.now()
      void read()
    }, Math.max(TOGETHER_MS, last + every - performance.now()))
  }
  const stops = [on(TOPIC, changed), on('welcome', changed)]
  useHostVisibilityRefresh(read)
  onUnmounted(() => {
    clearTimeout(timer)
    for (const stop of stops) stop()
  })
}
