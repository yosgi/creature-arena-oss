// On which side of the screen each player's half, buttons and boxes are. Players look for them where they
// were, so they stay: the sides change only when the two have walked past each other and go on walking the
// other way round for a while. Never while both stand still, and never while one of them has a menu, a
// talk, a scene, a line in the water or a creature to throw at. A battle or another room keeps the sides.
// While the sides and the places differ, the halves stand upright on the sides (split_view.js).
const APART = 40 // world pixels to the wrong side that count
const LEVEL = .4 // above one another is neither way round
export const CHANGE = 2000 // ms walked the other way round
const STEP = 60 // world pixels in one frame: put somewhere else, not walked
const REST = 150 // ms without a step that still count as walking

export function createSides() {
  let right = false, first = true, walked = 0, stepped = -1e9, last = null
  // a, b: where 1P and 2P are; open: one of them is busy as above; fresh: no game yet; fight: a battle is on.
  // Returns whether 1P is on the right.
  return (now, together, a, b, { open = false, fresh = false, fight = false } = {}) => {
    if (fresh) { right = false; first = true }
    if (fight) first = false
    if (!together) { last = null; walked = 0; return right }
    const dt = last ? Math.min(100, now - last.now) : 0, moved = last ? Math.max(...[a, b].map((p, i) => Math.hypot(p[0] - last.at[i][0], p[1] - last.at[i][1]))) : 0
    last = { now, at: [[...a], [...b]] }
    if (moved > .05 && moved < STEP) stepped = now
    const dx = b[0] - a[0]
    // The very first picture has no sides to keep yet.
    if (first && !open) { right = dx < 0; first = false; return right }
    const wrong = (right ? dx > APART : dx < -APART) && Math.abs(dx) >= LEVEL * Math.abs(b[1] - a[1])
    if (!wrong || open) walked = 0
    else if (now - stepped < REST) {
      walked += dt
      if (walked >= CHANGE) { right = !right; walked = 0 }
    }
    return right
  }
}
