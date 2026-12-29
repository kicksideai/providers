// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
import type { Box } from './types.ts'

// beside places an element under a part of the picture, and keeps it inside the frame of the picture.
// width is the real width of the picture, which can stand smaller or cut on the screen.
export function beside(element: HTMLElement, box: Box, picture: HTMLImageElement, width: number): Record<string, string> {
  const size = element.getBoundingClientRect()
  const frame = element.parentElement!
  const scale = picture.clientWidth / width
  const at = (start: number, length: number, room: number) => `${Math.max(0, Math.min(start, room - length))}px`
  return {
    left: at(picture.offsetLeft + box.x * scale, size.width, frame.clientWidth + frame.scrollLeft),
    top: at(picture.offsetTop + (box.y + box.height) * scale, size.height, frame.clientHeight + frame.scrollTop),
  }
}
