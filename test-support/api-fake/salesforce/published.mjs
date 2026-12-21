// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// The example answers of the published collection, fetched at their checksum and kept in a cache directory.
import { createHash } from 'node:crypto'
import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import sources from './sources.json' with { type: 'json' }

const EXAMPLES = {
  token: 'Web Server Flow 2',
  refresh: 'Refresh Token',
  userinfo: 'User Info',
  describe: 'SObject Describe',
  query: 'Query',
  limits: 'Limits',
  recordCount: 'Record Count',
}

async function fetchDocument(cache) {
  const pin = sources.documents['platform-apis']
  const file = join(cache, 'platform-apis.json')
  const sum = text => createHash('sha256').update(text).digest('hex')
  let text = await readFile(file, 'utf8').catch(() => undefined)
  if (text === undefined || sum(text) !== pin.sha256) {
    const response = await fetch(pin.url)
    if (!response.ok) throw new Error('reading ' + pin.url + ' answered ' + response.status)
    text = await response.text()
    if (sum(text) !== pin.sha256) throw new Error(pin.url + ' does not match its checksum')
    await mkdir(cache, { recursive: true })
    await writeFile(file, text)
  }
  return JSON.parse(text)
}

export async function loadPublishedExamples(cache) {
  const document = await fetchDocument(cache)
  const answers = new Map()
  const walk = items => {
    for (const item of items) {
      if (item.item) walk(item.item)
      else if (item.response?.length && !answers.has(item.name)) answers.set(item.name, item.response[0].body)
    }
  }
  walk((document.collection ?? document).item)
  return Object.fromEntries(Object.entries(EXAMPLES).map(([key, name]) => [key, JSON.parse(answers.get(name))]))
}
