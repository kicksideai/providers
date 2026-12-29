// SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
type Pixels = { data: Uint8ClampedArray, width: number, height: number }

const COLUMNS = 160

// startOf says where to begin to show a picture of which only a share of the width fits: in the middle, or, when that is almost empty, where
// the most is to see. The result is a share of the width, too.
export function startOf({ data, width, height }: Pixels, share: number): number {
  const fits = Math.round(width * share)
  if (fits >= width) return 0
  // A column with text or fields differs from the next one, and an empty one does not.
  const filled = new Array<number>(width).fill(0)
  for (let y = 0; y < height; y++) for (let x = 0; x < width - 1; x++) {
    const at = (y * width + x) * 4
    for (let c = 0; c < 3; c++) filled[x] += Math.abs(data[at + c] - data[at + c + 4])
  }
  const seen = (from: number) => filled.slice(from, from + fits).reduce((a, b) => a + b, 0)
  const middle = Math.round((width - fits) / 2)
  const starts = filled.slice(0, width - fits + 1).map((_, from) => seen(from))
  const most = Math.max(...starts)
  if (most <= seen(middle) * 2) return middle / width
  const first = starts.indexOf(most)
  let last = first
  while (starts[last + 1] === most) last++
  return (first + last) / 2 / width
}

// pixelsOf makes a small copy of a picture. It is null when the picture is not there yet.
export function pixelsOf(picture: HTMLImageElement): Pixels | null {
  if (!picture.naturalWidth) return null
  const canvas = document.createElement('canvas')
  canvas.width = COLUMNS
  canvas.height = Math.max(1, Math.round((COLUMNS * picture.naturalHeight) / picture.naturalWidth))
  const area = canvas.getContext('2d')
  if (!area) return null
  area.drawImage(picture, 0, 0, canvas.width, canvas.height)
  return area.getImageData(0, 0, canvas.width, canvas.height)
}
