// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// The address of the page under /browser-sign-ins:
//   ''                    the browsers
//   history               what the agents did, by browser
//   {browser}[/settings]  one browser
//   run/{run}             one run
//   request/{request}     a page that waits for the person
export type Route =
  | { at: 'browsers' }
  | { at: 'history' }
  | { at: 'browser', id: string, settings?: boolean }
  | { at: 'run', id: string }
  | { at: 'request', id: string }

export function parseRoute(path: string | undefined): Route {
  const [first, second] = (path ?? '').split(/[?#]/)[0].split('/').filter(Boolean)
  if (!first) return { at: 'browsers' }
  if (first === 'history') return { at: 'history' }
  if ((first === 'run' || first === 'request') && second) return { at: first, id: second }
  return { at: 'browser', id: first, ...(second === 'settings' ? { settings: true } : {}) }
}

export function formatRoute(route: Route): string {
  if (route.at === 'browsers') return ''
  if (route.at === 'history') return 'history'
  if (route.at === 'browser') return route.settings ? `${route.id}/settings` : route.id
  return `${route.at}/${route.id}`
}
