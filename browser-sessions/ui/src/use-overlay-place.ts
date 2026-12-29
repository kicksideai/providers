// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import { onMounted, ref } from 'vue'

// The list of a Select inside a drawer goes to the layer of the drawer. The scrolling part of the drawer would cut the list at its footer.
// Everywhere else it stays beside its field.
export function useOverlayPlace() {
  const root = ref<HTMLElement | null>(null)
  const place = ref<HTMLElement | 'self'>('self')
  onMounted(() => { place.value = root.value?.closest<HTMLElement>('.kx-drawer-mask') ?? 'self' })
  return { root, place }
}
