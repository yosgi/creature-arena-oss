// How the trees of a wood are spread, so that they stand in no rows: used by maps that bring their own trees (`trees`
// in index.js). The pictures and colours are each map's own; this only chooses one of them for every cell.
import { hash3 } from './pix.js'

const h2 = (x, y, s = 1) => hash3(x + 4096, y + 4096, s)
// Slow waves over the map: where the wood is thin, and where it is old.
const wave = (x, y, s) => (Math.sin(x * .41 + s) + Math.sin(y * .53 + s * 2.1) + Math.sin((x + y) * .29 + s * 3.7) + Math.sin((x - y) * .37 + s * 1.3)) / 8 + .5

/* Every list holds numbers of pictures, two or more of them.
   low, middle, tall  by height (up to about 45, 70 and any): the nearer below open ground, the lower, so that they
           never cover more than the legs of whoever walks there; no tall one right beside open ground either
   close   true: a closer rim. Only trees right below open ground stay low, and some of those are middle ones, so
           the map itself sees to it that nobody is hidden
   gap     what grows where the wood is thin: bushes, ferns, fallen trunks
   rare    old, dead or odd ones
   logs    those of gap that are fallen trunks: never two close together; soft: what stands there instead
   thin    how much of the deep wood is thin, 0 to 1
   Gives pick(rows, i, j), the number for the tree in cell (i, j). The result is kept, so a frame costs nothing. */
export function grove({ low, middle, tall, gap, rare, logs = [], soft = gap, thin = .36, close = false }) {
  const maps = new WeakMap()
  return function pick(rows, i, j) {
    let all = maps.get(rows)
    if (!all) {
      const W = rows[0].length, H = rows.length, open = (x, y) => y >= 0 && y < H && x >= 0 && x < W && !'T#R~'.includes(rows[y][x])
      all = new Uint8Array(W * H)
      for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
        if (rows[y][x] !== 'T') continue
        const n = h2(x, y, 5), m = h2(x, y, 6)
        const rim = [[1, 0], [-1, 0], [0, 1], [2, 0], [-2, 0], [0, 2]].some(([a, b]) => open(x + a, y + b))
        const wide = d => open(x, y - d) || open(x - 1, y - d) || open(x + 1, y - d)
        // How many cells further up the open ground begins, 9 for none near.
        const above = close ? wide(1) ? 1 : [2, 3].find(d => open(x, y - d)) || 9 : [1, 2, 3, 4].find(wide) || 9
        const deep = above === 9 && !rim && wave(x, y, 1) < thin, old = wave(x, y, 4) < .4
        const beside = !close && (open(x - 1, y) || open(x + 1, y))
        const set = close && above === 1 ? (n < .78 ? low : middle)
          : close && above === 2 ? (n < .3 ? low : middle)
          : above === 1 || beside && n < .5 ? low : beside ? middle
          : above === 2 ? (n < .4 ? low : middle) : above === 3 && !close ? (n < .8 ? middle : low)
          : deep ? (n < .72 ? gap : n < .9 ? low : middle)
          : close && above === 3 || old ? (n < .5 ? middle : n < .85 ? tall : low)
          : above === 9 && n < (rim ? .16 : .13) ? rare : n < .3 ? middle : rim && n > .9 ? low : tall
        let k = set[Math.floor(m * set.length)]
        // Never the same as the one on the left or behind.
        if (x && all[y * W + x - 1] === k || y && all[(y - 1) * W + x] === k) k = set[(set.indexOf(k) + 1) % set.length]
        // One fallen trunk at a time; several in a heap look like a ladder.
        const near = (a, b) => x + a >= 0 && x + a < W && y + b >= 0 && logs.includes(all[(y + b) * W + x + a])
        if (logs.includes(k) && [-3, -2, -1, 0, 1, 2, 3].some(a => near(a, -1) || near(a, -2) || near(a, -3) || a < 0 && near(a, 0))) {
          const free = soft.filter(q => q !== all[y * W + x - 1] && !(y && q === all[(y - 1) * W + x]))
          k = free[Math.floor(m * 97) % free.length]
        }
        all[y * W + x] = k
      }
      maps.set(rows, all)
    }
    return all[j * rows[0].length + i]
  }
}
