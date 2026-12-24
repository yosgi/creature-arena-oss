// The faces Ampharos makes while it is petted, eats or leans over to somebody. Its own sheet shows the
// lowered head from above, without eyes, so the head is painted here over the body of that frame: eyes
// shut while a hand is on it, open when the hand has gone, shut with the mouth open to bite. The result
// is one more sheet, 'lampPet': upright, eyes shut, eyes open, biting.
const INK = { '#': '#000000', a: '#a76f00', b: '#fff700', c: '#dfb700', d: '#ffffff', e: '#d73f00', f: '#9f0000' }
export const UPRIGHT = 0, SHUT = 1, OPEN = 2, BITE = 3
const FRAMES = [UPRIGHT, SHUT, OPEN, BITE]
const W = 32, H = 64
// x, y: the corner in the frame. clear: what goes of the old head, [x, y, w, h]. A dot leaves the frame alone.
export const HEADS = {
  side: { x: 2, y: 13, clear: [[0, 0, 19, 24], [0, 24, 12, 5]], bottom: 39, rows: [
    '..........##....',
    '.........###....',
    '...###..#ba#....',
    '..#de#####b#....',
    '..#eff#bbbcc#...',
    '.#bbf#bbbbbcc#..',
    '.#bbbbb##bbbc#..',
    '#bbbbb#bb#bbcc#.',
    '#bbbbbbbbbbbcbc#',
    '#bbbb#bbbbbcc#c#',
    '#c###bbbbccc##b#',
    '.#ccbbbccc##cbc#',
    '..#cccc##..#ccb#',
    '...####....#cbc#'], open: { 6: '.#bbbbd#bbbbc#..', 7: '#bbbbb##bbbbcc#.' },
    bite: { 10: '#cfffbbbbccc##b#', 11: '.####bbccc##cbc#', 12: '..#cccc##..#ccb#' } },
  front: { x: 7, y: 13, clear: [[0, 0, W, 25]], bottom: 38, rows: [
    '.....#######.....',
    '###.#cbdefbc#.###',
    '.##b#bbeffbb#b##.',
    '..#c#bbbfbbb#c#..',
    '...#bbbbbbbbb#...',
    '..#bb##bbb##bb#..',
    '..#b#bb#b#bb#b#..',
    '..#bbbbbbbbbbb#..',
    '..#cbbb#b#bbbc#..',
    '...#cbbb#bbbc#...',
    '....##ccccc##....',
    '.....#aaaaa#.....'], open: { 5: '..#bbd#bbb#dbb#..', 6: '..#bb##bbb##bb#..' },
    bite: { 8: '..#cbbb###bbbc#..', 9: '...#cbb#f#bbc#...' } },
}
// Makes the sheet once. False while the usual one is missing or is another picture (stand_ins.py).
export function petSheet(art) {
  if (art.imgs.lampPet) return true
  const from = art.imgs.lampIdle, cells = art.sheets?.lampIdle
  if (!from?.bounds || cells?.[0] !== W || cells[1] !== H || cells[2] < 2 || typeof document === 'undefined') return false
  const im = document.createElement('canvas'), g = im.getContext('2d')
  im.width = FRAMES.length * W; im.height = 8 * H
  im.anchors = Array.from({ length: FRAMES.length * 8 }, () => ({ mid: 15.5, bottom: 39 }))
  // Rows as in every sheet: 0 to the front, 2 to the right, 6 to the left. The right one mirrors the left.
  for (const [row, source, head] of [[0, 0, HEADS.front], [2, 6, HEADS.side], [6, 6, HEADS.side]]) {
    for (const frame of FRAMES) {
      g.save()
      g.translate(frame * W, row * H)
      if (row === 2) { g.translate(W, 0); g.scale(-1, 1) }
      g.drawImage(from, (frame === UPRIGHT ? 1 : 0) * W, source * H, W, H, 0, 0, W, H)
      if (frame !== UPRIGHT) {
        for (const box of head.clear) g.clearRect(...box)
        const other = frame === OPEN ? head.open : frame === BITE ? head.bite : {}
        head.rows.forEach((line, j) => [...(other[j] || line)].forEach((ink, i) => {
          if (ink !== '.') { g.fillStyle = INK[ink]; g.fillRect(head.x + i, head.y + j, 1, 1) }
        }))
      }
      g.restore()
      // All frames stand on the same feet.
      im.anchors[row * FRAMES.length + frame] = { mid: row === 2 ? W - 15.5 : 15.5, bottom: head.bottom }
    }
  }
  im.bounds = from.bounds
  art.sheets.lampPet = [W, H, FRAMES.length]
  art.imgs.lampPet = im
  return true
}
