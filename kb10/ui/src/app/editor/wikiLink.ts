// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
// Inline WikiLink Tiptap node for [[node:<uuid>#<slug>|Display Label]] links
// and heading extraction helpers matching kb10's backend slugger 1-for-1.

import { Node, mergeAttributes } from '@tiptap/core'
import type { Editor } from '@tiptap/core'
import { slugifyHeading, type WikiHeading } from '../types'

const WIKI_LINK_RE = /^\[\[node:([a-zA-Z0-9-]+)(?:#([^\]|]+))?\|([^\]]+)\]\]/

export interface DocHeadingAnchor extends WikiHeading {
  pos: number
}

export const WikiLink = Node.create({
  name: 'wikiLink',
  group: 'inline',
  inline: true,
  atom: true,
  selectable: true,

  addAttributes() {
    return {
      nodeId: {
        default: '',
        parseHTML: (el) => el.getAttribute('data-node-id') || '',
        renderHTML: (attrs) => ({ 'data-node-id': String(attrs.nodeId || '') }),
      },
      sectionSlug: {
        default: '',
        parseHTML: (el) => el.getAttribute('data-section-slug') || '',
        renderHTML: (attrs) => (attrs.sectionSlug ? { 'data-section-slug': String(attrs.sectionSlug) } : {}),
      },
      label: {
        default: '',
        parseHTML: (el) => el.getAttribute('data-label') || el.textContent || '',
        renderHTML: (attrs) => ({ 'data-label': String(attrs.label || '') }),
      },
    }
  },

  parseHTML() {
    return [{ tag: 'span[data-wiki-link]' }]
  },

  renderHTML({ node, HTMLAttributes }) {
    const label = String(node.attrs.label || 'Wiki link')
    const hasSection = Boolean(node.attrs.sectionSlug)
    return [
      'span',
      mergeAttributes(HTMLAttributes, {
        'data-wiki-link': '',
        class: hasSection ? 'wk-inline-link is-section' : 'wk-inline-link',
        role: 'button',
        tabindex: '0',
      }),
      hasSection ? `# ${label}` : label,
    ]
  },

  markdownTokenName: 'wikiLink',

  markdownTokenizer: {
    name: 'wikiLink',
    level: 'inline' as const,
    start(src: string) {
      return src.indexOf('[[node:')
    },
    tokenize(src: string) {
      const m = WIKI_LINK_RE.exec(src)
      if (!m) return undefined
      return {
        type: 'wikiLink',
        raw: m[0],
        nodeId: m[1] || '',
        sectionSlug: (m[2] || '').trim(),
        label: (m[3] || '').trim(),
      }
    },
  },

  parseMarkdown(token: any) {
    return {
      type: 'wikiLink',
      attrs: {
        nodeId: String(token.nodeId || ''),
        sectionSlug: String(token.sectionSlug || ''),
        label: String(token.label || ''),
      },
    }
  },

  renderMarkdown(node: any) {
    const id = String(node.attrs?.nodeId || '')
    const sec = String(node.attrs?.sectionSlug || '')
    const lbl = String(node.attrs?.label || id)
    if (!id) return lbl
    return sec ? `[[node:${id}#${sec}|${lbl}]]` : `[[node:${id}|${lbl}]]`
  },
})

export function extractDocHeadings(editor: Editor | null): DocHeadingAnchor[] {
  if (!editor) return []
  const out: DocHeadingAnchor[] = []
  const used = new Map<string, number>()
  editor.state.doc.descendants((node, pos) => {
    if (node.type.name === 'heading') {
      const level = Number(node.attrs.level) || 2
      const title = (node.textContent || '').trim()
      if (title && level >= 1 && level <= 4) {
        const base = slugifyHeading(title)
        const count = (used.get(base) || 0) + 1
        used.set(base, count)
        const slug = count === 1 ? base : `${base}-${count}`
        out.push({ slug, title, level, pos })
      }
    }
  })
  return out
}
