// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Validates that every publishable module in .github/modules.json declares
// `readme: file://README.md` on its ns.definition and ships a non-empty,
// user-facing README inside its src/ definition directory (where `wippy publish`
// loads file:// references).
import { existsSync, readFileSync, readdirSync } from 'node:fs'
import { dirname, join, posix } from 'node:path'

const MIN_README_CHARS = 80
const DEV_STUB_PATTERNS = [
  { label: 'delegates to package README', re: /See the package README\b/i },
  { label: 'internal source-tree heading', re: /^#\s+.+\bsource\s*$/im },
  { label: 'internal src/_index.yaml shape notes', re: /^##\s+Shape\s*\n+\s*-\s*`src\/_index\.yaml`/im },
  { label: 'internal migration schema opening', re: /migrations:01_\w+`\s+defines the baseline storage/i },
]

function stripLeadingComments(markdown) {
  return String(markdown ?? '').replace(/^(?:\s*<!--[\s\S]*?-->\s*)+/, '').trimStart()
}

export function validateModuleReadme({ modulePath, definitionFile, readmeDecl, readmeFile, readmeContent, allowLegacySourceStub = false }) {
  const findings = []
  const label = `${modulePath} (${definitionFile})`

  if (typeof readmeDecl !== 'string' || !readmeDecl.trim()) {
    findings.push(`${label}: ns.definition is missing readme: file://README.md`)
    return findings
  }
  const trimmedDecl = readmeDecl.trim()
  if (trimmedDecl.includes('..')) {
    findings.push(`${label}: readme "${trimmedDecl}" uses parent traversal, which wippy publish rejects; place the Hub README at ${readmeFile} and set readme: file://README.md`)
    return findings
  }
  if (trimmedDecl !== 'file://README.md') {
    findings.push(`${label}: readme is "${trimmedDecl}", expected "file://README.md"`)
    return findings
  }
  if (readmeContent === null || readmeContent === undefined) {
    findings.push(`${modulePath}: referenced Hub README is missing at ${readmeFile}`)
    return findings
  }

  const trimmed = stripLeadingComments(readmeContent).trim()
  if (trimmed.length < MIN_README_CHARS) {
    findings.push(`${readmeFile}: Hub README is too short (${trimmed.length} chars, minimum ${MIN_README_CHARS})`)
    return findings
  }
  if (!/^#{1,3}\s+\S/m.test(trimmed)) {
    findings.push(`${readmeFile}: Hub README must include a markdown heading`)
  }
  if (!allowLegacySourceStub) {
    for (const { label: reason, re } of DEV_STUB_PATTERNS) {
      if (re.test(readmeContent)) {
        findings.push(`${readmeFile}: Hub README appears to be internal dev notes (${reason}); ship the user-facing README here`)
      }
    }
  }
  return findings
}

function findIndexFiles(rootDir, relDir) {
  const full = join(rootDir, relDir)
  if (!existsSync(full)) return []
  const found = []
  function visit(dir, relPrefix) {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      if (entry.name === 'node_modules' || entry.name === '.wippy') continue
      const nextRel = relPrefix ? `${relPrefix}/${entry.name}` : entry.name
      const nextFull = join(dir, entry.name)
      if (entry.isDirectory()) visit(nextFull, nextRel)
      else if (entry.name === '_index.yaml') found.push(nextRel)
    }
  }
  visit(full, relDir)
  return found.sort()
}

export function checkRepoModuleReadmes(rootDir, { parseYaml, allowLegacySourceStubs = new Set() }) {
  const registry = JSON.parse(readFileSync(join(rootDir, '.github/modules.json'), 'utf8'))
  const modules = Object.values(registry.modules ?? {})
  const findings = []

  for (const mod of modules) {
    const modPath = posix.normalize(mod.path)
    const manifestRel = modPath === '.' ? 'wippy.yaml' : `${modPath}/wippy.yaml`
    const manifest = parseYaml(readFileSync(join(rootDir, manifestRel), 'utf8')) ?? {}
    const srcRel = manifest.directories?.src ? posix.normalize(manifest.directories.src) : 'src'
    const srcRoot = modPath === '.' ? srcRel : posix.join(modPath, srcRel)

    const indexFiles = findIndexFiles(rootDir, srcRoot)
    let defFile = null
    let defEntry = null
    for (const indexFile of indexFiles) {
      const doc = parseYaml(readFileSync(join(rootDir, indexFile), 'utf8')) ?? {}
      const found = (doc.entries ?? []).find(entry => entry && entry.kind === 'ns.definition')
      if (found) {
        defFile = indexFile
        defEntry = found
        break
      }
    }
    if (!defFile || !defEntry) {
      findings.push(`${modPath}: no ns.definition found under ${srcRoot}`)
      continue
    }

    const readmeFile = posix.join(dirname(defFile).replaceAll('\\', '/'), 'README.md')
    const readmeFull = join(rootDir, readmeFile)
    const readmeContent = existsSync(readmeFull) ? readFileSync(readmeFull, 'utf8') : null
    findings.push(...validateModuleReadme({
      modulePath: modPath,
      definitionFile: defFile,
      readmeDecl: defEntry.readme,
      readmeFile,
      readmeContent,
      allowLegacySourceStub: allowLegacySourceStubs.has(modPath),
    }))
  }

  return findings
}
