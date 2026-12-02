// SPDX-License-Identifier: MPL-2.0
import { mount } from '@vue/test-utils'
import { describe, expect, it, vi } from 'vitest'
import { ref } from 'vue'
import BrowseList from './BrowseList.vue'

vi.mock('@wippy-fe/proxy', () => ({ api: { get: vi.fn() }, on: vi.fn(), host: {} }))
vi.mock('./useKbBrowse', () => ({ useKbBrowse: () => ({
  loading: ref(false), notice: ref(''), deleting: ref({}), reload: vi.fn(), remove: vi.fn(),
  documents: ref([{ id: 'doc', node_type: 'document', metadata: { title: 'Spec', relative_path: 'Design/Spec.txt' } }]),
}) }))

describe('Drive document paths', () => {
  it('shows a stored relative path in the document list', () => {
    const wrapper = mount(BrowseList, { props: { kbId: 'kb' } })
    expect(wrapper.text()).toContain('Design/Spec.txt')
  })
})
