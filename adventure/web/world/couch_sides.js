// On which side of the screen each player's half, buttons and boxes are. Players look for them where they
// were, so they stay: the sides change only when the two have walked past each other and go on walking the
// other way round for a while, or at the moment when one picture parts into two halves, which then open the
// right way round. After a talk or a scene, and when the halves opened while one of them was busy, they are put
// right with the first step, in one picture as well: they stand close together then, and nobody walks far.
// Never while both stand still, and never while one of them has a menu, a talk, a scene, a line in the water
// or a creature to throw at. A battle or another room keeps the sides.
// While the sides and the places differ, the halves stand upright on the sides (split_view.js).
const APART = 40 // world pixels to the wrong side that count
const LEVEL = .4 // above one another is neither way round
const BESIDE = 12 // world pixels after a scene that moved them: they stand close together then
const TILT = .2 // the same when the picture parts: less than turns the halves upright (CROSSED in split_view.js)
export const CHANGE = 2000 // ms walked the other way round
const STEP = 60 // world pixels in one frame: put somewhere else, not walked
const REST = 150 // ms without a step that still count as walking

export function createSides() {
  let right = false, first = true, walked = 0, stepped = -1e9, last = null, parted = null
  let owed = false // the halves opened, or somebody was moved, while one was busy
  // a, b: where 1P and 2P are; apart: they have a half each; open: one of them is busy as above; told: with a talk or a scene; fresh: no game yet; fight: a battle is on.
  // Returns whether 1P is on the right.
  return (now, together, a, b, { apart = false, open = false, told = false, fresh = false, fight = false } = {}) => {
    if (fresh) { right = false; first = true; owed = false }
    if (fight) first = false
    if (!together) { last = parted = null; walked = 0; owed = false; return right }
    const dt = last ? Math.min(100, now - last.now) : 0, moved = last ? Math.max(...[a, b].map((p, i) => Math.hypot(p[0] - last.at[i][0], p[1] - last.at[i][1]))) : 0
    last = { now, at: [[...a], [...b]] }
    if (moved > .05 && moved < STEP && !told) stepped = now
    const dx = b[0] - a[0]
    // The very first picture has no sides to keep yet.
    if (first && !open) { right = dx < 0; first = false; return right }
    const opens = apart && parted === false
    parted = apart
    if (opens) walked = 0
    if (told || open && (opens || moved > .05) || moved >= STEP) owed = true
    if ((opens || owed && now - stepped < REST) && !open && !told) {
      const clear = Math.abs(dx) >= Math.max(apart ? 0 : BESIDE, TILT * Math.abs(b[1] - a[1]))
      owed &&= !apart && !clear // in one picture as soon as they stand beside one another
      if (clear) { right = dx < 0; return right }
    }
    const wrong = (right ? dx > APART : dx < -APART) && Math.abs(dx) >= LEVEL * Math.abs(b[1] - a[1])
    if (!wrong || open || told) walked = 0
    else if (now - stepped < REST) {
      walked += dt
      if (walked >= CHANGE) { right = !right; walked = 0 }
    }
    return right
  }
}
