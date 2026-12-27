// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// @vitest-environment node
import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'

function extractConnectViewProps(yamlText: string): {
  tagName?: string
  entryPoint?: string
  propsType?: string
  properties: Record<string, { type?: string }>
} {
  const lines = yamlText.split(/\r?\n/)
  const start = lines.findIndex((line) => /^\s*-\s+name:\s*connect_view\s*$/.test(line))
  if (start < 0) throw new Error('connect_view entry not found in simplefin/src/_index.yaml')

  let end = lines.length
  for (let i = start + 1; i < lines.length; i++) {
    if (/^\s*-\s+name:\s*/.test(lines[i])) {
      end = i
      break
    }
  }
  const block = lines.slice(start, end)
  const tagName = block.find((l) => /^\s*tag_name:\s*/.test(l))?.replace(/^\s*tag_name:\s*/, '').trim()
  const entryPoint = block.find((l) => /^\s*entry_point:\s*/.test(l))?.replace(/^\s*entry_point:\s*/, '').trim()

  const propsIdx = block.findIndex((l) => /^\s*props:\s*$/.test(l))
  if (propsIdx < 0) throw new Error('connect_view.meta.props missing')
  const propsIndent = block[propsIdx].match(/^(\s*)/)![1].length

  let propsType: string | undefined
  let propertiesIndent: number | null = null
  const properties: Record<string, { type?: string }> = {}

  for (let i = propsIdx + 1; i < block.length; i++) {
    const line = block[i]
    if (!line.trim() || line.trim().startsWith('#')) continue
    const indent = line.match(/^(\s*)/)![1].length
    if (indent <= propsIndent) break

    if (propertiesIndent === null) {
      const typeMatch = line.match(/^\s*type:\s*(\S+)\s*$/)
      if (typeMatch) {
        propsType = typeMatch[1]
        continue
      }
      if (/^\s*properties:\s*$/.test(line)) {
        propertiesIndent = indent
        continue
      }
    } else if (indent > propertiesIndent) {
      const inlineProp = line.match(/^\s*([a-zA-Z0-9_-]+):\s*\{\s*type:\s*([a-zA-Z0-9_-]+)\s*\}\s*$/)
      if (inlineProp) {
        properties[inlineProp[1]] = { type: inlineProp[2] }
        continue
      }
      const keyMatch = line.match(/^\s*([a-zA-Z0-9_-]+):\s*$/)
      if (keyMatch) {
        const nextLine = block[i + 1] || ''
        const nestedType = nextLine.match(/^\s*type:\s*([a-zA-Z0-9_-]+)\s*$/)
        properties[keyMatch[1]] = { type: nestedType?.[1] }
      }
    } else {
      propertiesIndent = null
    }
  }

  return { tagName, entryPoint, propsType, properties }
}

describe('simplefin view.component contract', () => {
  it('connect_view meta.props uses JSON Schema wrapper matching ui/package.json wippy.props', () => {
    const indexYaml = readFileSync(new URL('../src/_index.yaml', import.meta.url), 'utf8')
    const pkg = JSON.parse(readFileSync(new URL('./package.json', import.meta.url), 'utf8'))

    const manifest = extractConnectViewProps(indexYaml)
    const pkgProps = pkg.wippy?.props

    expect(manifest.tagName).toBe(pkg.wippy?.tagName)
    expect(manifest.entryPoint).toBe('index.js')
    expect(manifest.propsType).toBe('object')
    expect(pkgProps?.type).toBe('object')

    const pkgPropKeys = Object.keys(pkgProps.properties).sort()
    const yamlPropKeys = Object.keys(manifest.properties).sort()
    expect(yamlPropKeys).toEqual(pkgPropKeys)

    for (const key of pkgPropKeys) {
      expect(manifest.properties[key]?.type).toBe(pkgProps.properties[key].type)
    }
  })
})
