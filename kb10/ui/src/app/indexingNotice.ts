// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0

export function formatIndexingNotice(pending: unknown): string {
  if (typeof pending !== 'object' || !pending) return ''
  const { count, truncated, status } = pending as { count?: unknown; truncated?: unknown; status?: unknown }
  const state = status === 'invalid' ? 'Indexing stopped' : status === 'paused' ? 'Indexing paused' : status === 'active' ? 'Indexing' : ''
  const idle = state === 'Indexing' ? '' : state
  if (typeof count !== 'number' || !Number.isSafeInteger(count) || count < 0) return idle
  if (count === 0) return truncated === true ? (state ? `${state} — waiting count unknown` : 'Waiting count unknown') : idle
  const capped = count > 100 || truncated === true
  const waiting = `${Math.min(count, 100)}${capped ? '+' : ''}`
  const prefix = state ? `${state} — ` : ''
  return `${prefix}${waiting} ${count === 1 && !capped ? 'change' : 'changes'} waiting`
}
