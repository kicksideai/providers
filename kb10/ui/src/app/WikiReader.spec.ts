// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { flushPromises, shallowMount } from '@vue/test-utils'
import { expect, it, vi } from 'vitest'
import WikiReader from './WikiReader.vue'

const proxy = vi.hoisted(() => ({ get: vi.fn() }))
vi.mock('@wippy-fe/proxy', () => ({
  api: { get: proxy.get },
  loadByTagName: vi.fn(async () => {}),
}))

it('shows each stored path once on its document, including before expansion', async () => {
  const concept = { id: 'topic', label: 'Topic' }
  const documents = [
    { id: 'design', metadata: { title: 'Spec', filename: 'Spec.txt', relative_path: 'Design/Spec.txt' } },
    { id: 'review', metadata: { title: 'Spec', filename: 'Spec.txt', relative_path: 'Review/Spec.txt' } },
    { id: 'legacy', metadata: { title: 'Spec', filename: 'Spec.txt' } },
  ]
  proxy.get.mockImplementation(async (url: string) => {
    const doc = documents.find(({ id }) => url.endsWith('node_id=' + id))
    return { data: doc
      ? { success: true, node: { ...doc, content: '# Spec' } }
      : { success: true, nodes: [] } }
  })
  const wrapper = shallowMount(WikiReader, {
    props: {
      kbId: 'kb',
      concept,
      edges: documents.map(({ id }) => ({ id, edge_type: 'categorized_as', from_node_id: id, to_node_id: concept.id })),
      conceptsById: new Map([[concept.id, concept]]),
    },
  })

  try {
    await flushPromises()
    const [design, review, legacy] = wrapper.findAll('.wr-doc-page')
    expect(design.get('.wr-doc-toggle').attributes('aria-expanded')).toBe('false')
    expect(design.get('.wr-prov-v').text()).toBe('Design/Spec.txt')
    expect(review.get('.wr-prov-v').text()).toBe('Review/Spec.txt')
    expect(legacy.find('.wr-prov').exists()).toBe(false)

    await design.get('.wr-doc-toggle').trigger('click')
    expect(design.get('.wr-doc-toggle').attributes('aria-expanded')).toBe('true')
    expect(design.findAll('[title="Design/Spec.txt"]')).toHaveLength(1)
    expect(design.findAll('.wr-prov-v').map(value => value.text())).toEqual(['Design/Spec.txt', 'Spec.txt'])

    await legacy.get('.wr-doc-toggle').trigger('click')
    expect(legacy.findAll('.wr-prov-v').map(value => value.text())).toEqual(['Spec.txt'])
  } finally {
    wrapper.unmount()
  }
})

it.each([
  ['Nested/Only path.md', ['Nested/Only path.md']],
  ['', []],
  ['  ', []],
  [42, []],
])('uses a nonblank stored string as path provenance by itself (%s)', async (relativePath, expected) => {
  proxy.get.mockImplementation(async (url: string) => ({
    data: url.endsWith('node_id=doc')
      ? { success: true, node: { content: '# Only path', metadata: { relative_path: relativePath } } }
      : { success: true, nodes: [] },
  }))
  const wrapper = shallowMount(WikiReader, {
    props: { kbId: 'kb', concept: { id: 'doc', node_type: 'document' }, edges: [], conceptsById: new Map() },
  })

  try {
    await flushPromises()
    expect(wrapper.findAll('.wr-prov-v').map(value => value.text())).toEqual(expected)
  } finally {
    wrapper.unmount()
  }
})
