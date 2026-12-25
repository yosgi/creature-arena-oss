// On which side of a shared picture each player's buttons and boxes are. Players look for them where
// they were, so they stay: only when the two have really been the other way round for some seconds do the
// sides change, and never while one of them has a menu, a talk or a scene.
const APART = 12 // world pixels to the wrong side that count
const LEVEL = .4 // above one another is neither way round
export const CHANGE = 4000 // ms the other way round
const HANDS_OFF = 4000 // ms more to wait for a moment without a key held

export function createSides() {
  let right = false, first = true, since = null
  // a, b: where 1P and 2P are; open: one of them has a menu, a talk or a scene; pressing: one of them
  // holds a key. Returns whether 1P is on the right. In a split by seats 1P is on the left.
  return (now, together, a, b, { open = false, pressing = false } = {}) => {
    if (!together) { right = false; since = null; return right }
    const dx = b[0] - a[0], wrong = (right ? dx > APART : dx < -APART) && Math.abs(dx) >= LEVEL * Math.abs(b[1] - a[1])
    // The very first picture has no sides to keep yet.
    if (first && !open) { right = dx < 0; first = false; return right }
    if (!wrong || open) since = null
    else {
      since ??= now
      if (now - since >= CHANGE + (pressing ? HANDS_OFF : 0)) { right = !right; since = null }
    }
    return right
  }
}
