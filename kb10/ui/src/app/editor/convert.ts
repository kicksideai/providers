// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Lossless block-by-block Markdown <-> Tiptap ProseMirror converter + Yjs XmlFragment
// seeding helpers (ported directly from documents-probe/engine/convert.mjs & engine.mjs).
//
// Invariant:
//   - Blocks that round-trip with identical normalized HTML become editable Tiptap nodes.
//   - Exotic blocks (raw HTML, link definitions, footnotes, page markers) stay as
//     locked `verbatim` atom blocks and preserve their exact original Markdown bytes.
//   - Untouched blocks keep their exact original Markdown bytes from `before` on save,
//     so editing one paragraph leaves the rest of the file byte-identical (maximizing
//     selective chunk re-embedding reuse!).

import { getSchema, Node, type JSONContent, type AnyExtension } from '@tiptap/core'
import StarterKit from '@tiptap/starter-kit'
import Code from '@tiptap/extension-code'
import { TableKit } from '@tiptap/extension-table'
import Image from '@tiptap/extension-image'
import { TaskList, TaskItem } from '@tiptap/extension-list'
import { MarkdownManager } from '@tiptap/markdown'
import { updateYFragment, yXmlFragmentToProseMirrorRootNode } from '@tiptap/y-tiptap'
import { Marked } from 'marked'
import * as Y from 'yjs'
import { WikiLink } from './wikiLink'

export const YJS_FIELD = 'default'
export const LARGE_DOC_READONLY_BYTES = 300 * 1024

export const Verbatim = Node.create({
  name: 'verbatim',
  group: 'block',
  atom: true,
  selectable: true,
  addAttributes() {
    return {
      src: { default: '' },
    }
  },
  parseHTML() {
    return [{ tag: 'pre[data-verbatim]' }]
  },
  renderHTML({ node }) {
    return [
      'pre',
      {
        'data-verbatim': '',
        title: 'Preserved raw block (locked to prevent formatting loss)',
      },
      String(node.attrs.src || ''),
    ]
  },
})

export function createExtensions(): AnyExtension[] {
  return [
    StarterKit.configure({
      undoRedo: false,
      code: false,
      link: {
        openOnClick: false,
        HTMLAttributes: { rel: 'noopener noreferrer nofollow', target: '_blank' },
        validate: (href: string) => sanitizeUrl(href, false) !== null,
      },
    }),
    Code.extend({ excludes: '' }),
    TableKit,
    Image.configure({ inline: true, allowBase64: false }),
    TaskList,
    TaskItem.configure({ nested: true }),
    WikiLink,
    Verbatim,
  ]
}

export const extensions: AnyExtension[] = createExtensions()

export const schema = getSchema(extensions)
// Keep a clean Marked instance for HTML normalization & block tokenization,
// separate from the instance MarkdownManager mutates with Tiptap tokenizers.
const htmlParser = new Marked({ gfm: true })
const manager = new MarkdownManager({ extensions, marked: new Marked({ gfm: true }) as any })

const SAFE_URL_PROTOCOLS = new Set(['http:', 'https:', 'mailto:'])
const SAFE_IMAGE_DATA_RE = /^data:image\/(png|jpeg|jpg|gif|webp);base64,[A-Za-z0-9+/=]+$/i

export function sanitizeUrl(raw: string, allowImageData = false): string | null {
  const s = (raw || '').trim()
  if (!s) return null
  if (s.startsWith('/') || s.startsWith('#') || s.startsWith('./') || s.startsWith('../')) {
    return s
  }
  if (allowImageData && SAFE_IMAGE_DATA_RE.test(s)) return s
  try {
    const parsed = new URL(s)
    if (SAFE_URL_PROTOCOLS.has(parsed.protocol)) return s
    return null
  } catch {
    return null
  }
}

const isInlineNode = (n: JSONContent): boolean => Boolean(n.type && schema.nodes[n.type]?.isInline)

const wrapInlineChildren = (n: JSONContent): JSONContent => {
  if (!n.content) return n
  const type = n.type ? schema.nodes[n.type] : undefined
  let content = n.content.map(wrapInlineChildren)
  if (type && !type.inlineContent && content.some(isInlineNode)) {
    const out: JSONContent[] = []
    let run: JSONContent | null = null
    for (const c of content) {
      if (isInlineNode(c)) {
        if (!run) {
          run = { type: 'paragraph', content: [] }
          out.push(run)
        }
        run.content!.push(c)
      } else {
        run = null
        out.push(c)
      }
    }
    content = out
  }
  return { ...n, content }
}

export function norm(md: string): string {
  const html = String(htmlParser.parse(md) || '')
  return html
    .replace(/\s+/g, ' ')
    .replace(/ ?(<\/?(?:p|li|ul|ol|table|thead|tbody|tr|td|th|blockquote|pre|h\d|br)[^>]*>) ?/g, '$1')
    .replace(/<\/?p>/g, '')
    .trim()
}

function writeBlock(block: JSONContent): string {
  return manager.serialize({ type: 'doc', content: [block] }).trim()
}

export interface ParsedBlock {
  raw: string
  node: JSONContent
}

export function blocks(md: string): ParsedBlock[] {
  const out: ParsedBlock[] = []
  const tokens = htmlParser.lexer(md || '')
  for (const t of tokens) {
    if (t.type === 'space') {
      if (out.length) out[out.length - 1].raw += t.raw
      continue
    }
    let nodes: JSONContent[] | null = null
    if (t.type !== 'def' && t.type !== 'html') {
      try {
        const parsed = wrapInlineChildren(manager.parse(t.raw.trimEnd()))
        const pmNode = schema.nodeFromJSON(parsed)
        pmNode.check()
        const children = pmNode.toJSON().content as JSONContent[] | undefined
        if (children?.length === 1 && norm(writeBlock(children[0])) === norm(t.raw)) {
          nodes = children
        }
      } catch {
        // Unconvertible or non-roundtripping block falls back to Verbatim.
      }
    }
    out.push({
      raw: t.raw,
      node: nodes
        ? nodes[0]
        : { type: 'verbatim', attrs: { src: t.raw.replace(/\s+$/, '') } },
    })
  }
  return out
}

export function toDoc(md: string): JSONContent {
  const c = blocks(md).map((b) => b.node)
  return { type: 'doc', content: c.length ? c : [{ type: 'paragraph' }] }
}

function blockKey(n: JSONContent): string {
  return JSON.stringify(schema.nodeFromJSON(n).toJSON())
}

// Untouched blocks keep their exact original Markdown bytes from `before`.
export function toMarkdown(doc: JSONContent, before = ''): string {
  const raw = new Map<string, string>()
  for (const b of blocks(before)) {
    const k = blockKey(b.node)
    if (!raw.has(k)) raw.set(k, b.raw)
  }
  let out = ''
  for (const n of doc.content || []) {
    if (out && !/\n\s*\n$/.test(out)) out = out.replace(/\n*$/, '\n\n')
    out += raw.get(blockKey(n)) ?? (n.type === 'verbatim' ? String(n.attrs?.src || '') : writeBlock(n))
  }
  return out
}

// Seed a Y.XmlFragment("default") deterministically (default clientID = 1) so
// first-open seeding produces an identical CRDT tree across clients.
export function seedXmlFragment(md: string, clientId = 1): Uint8Array {
  const doc = new Y.Doc()
  doc.clientID = clientId
  const pmDoc = schema.nodeFromJSON(toDoc(md))
  doc.transact(() => {
    updateYFragment(doc, doc.getXmlFragment(YJS_FIELD), pmDoc, {
      mapping: new Map(),
      isOMark: new Map(),
    } as any)
  }, 'seed')
  const update = Y.encodeStateAsUpdate(doc)
  doc.destroy()
  return update
}

export function readMarkdownFromDoc(doc: Y.Doc, before = ''): string {
  const pmNode = yXmlFragmentToProseMirrorRootNode(doc.getXmlFragment(YJS_FIELD), schema)
  return toMarkdown(pmNode.toJSON(), before)
}

export function applyMarkdownToDoc(doc: Y.Doc, md: string, origin: unknown = 'local'): void {
  const pmDoc = schema.nodeFromJSON(toDoc(md))
  doc.transact(() => {
    updateYFragment(doc, doc.getXmlFragment(YJS_FIELD), pmDoc, {
      mapping: new Map(),
      isOMark: new Map(),
    } as any)
  }, origin)
}
