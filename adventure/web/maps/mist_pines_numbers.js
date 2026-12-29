// A number of the wood drawn over the picture, in the same strokes as on its board. The
// strokes are those of mist_pines_things.js.
import { NUMBERS } from './mist_pines_things.js'

export function number(art, u, v, n, size = 1, hex = '#fff3cf') {
  const at = (x, y) => [u + (x - 4) * size, v + (y - 4) * size]
  if (size > 1) for (const [a, b, c, d] of NUMBERS[n]) art.line(...at(a, b), ...at(c, d), '#4a3330', size + 3)
  for (const [a, b, c, d] of NUMBERS[n]) art.line(...at(a, b), ...at(c, d), hex, size + (size > 1 ? .6 : 0))
}
