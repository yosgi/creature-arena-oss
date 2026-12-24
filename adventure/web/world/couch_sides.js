// On which side of a shared picture each player's buttons and boxes are. They follow the players, but
// not at every step: while somebody walks, the sides change only when the players are clearly on the
// wrong ones. Once both have stood still left and right of each other for a moment, the sides are
// put right even if the players are close together.
const SWAP_AT = 48 // world pixels while walking, so that two above one another do not flip back and forth
const SIDE_BY_SIDE = 12 // standing
const SETTLE = 1000 // ms
const STILL = 2 // world pixels that still count as standing

export function createSides() {
  let swapped = false, merged = false, since = 0, stood = null
  // a, b: where 1P and 2P are; open: one of them has a menu, a talk or a scene; pressing: one of them
  // holds a key. Returns whether 1P is on the right.
  return (now, together, a, b, { open = false, pressing = false } = {}) => {
    const dx = together ? b[0] - a[0] : 0
    const moved = !stood || !together || [a, b].some((p, i) => Math.hypot(p[0] - stood[i][0], p[1] - stood[i][1]) > STILL)
    if (moved || open || pressing) {
      since = now
      stood = together ? [[...a], [...b]] : null
    }
    // Just merged with a menu open: stay on the sides of the split view (1P left, 2P right), so that
    // nothing jumps.
    if (together && !merged) swapped = !open && dx < 0
    else if (together && !open) {
      const least = now - since >= SETTLE ? SIDE_BY_SIDE : SWAP_AT
      if (swapped ? dx > least : dx < -least) swapped = !swapped
    }
    merged = together
    return swapped
  }
}
