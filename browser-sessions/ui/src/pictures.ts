// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { runPicture } from './api.ts'

// The pictures of steps. A step never changes, so each one is loaded once. The oldest go when there are many.
const MOST = 80
const kept = new Map<string, Promise<string>>()

export function pictureOf(run: string, step: number): Promise<string> {
  const key = `${run}/${step}`
  const known = kept.get(key)
  if (known) return known
  const loading = runPicture(run, step)
  kept.set(key, loading)
  loading.catch(() => kept.delete(key))
  if (kept.size > MOST) kept.delete(kept.keys().next().value!)
  return loading
}
