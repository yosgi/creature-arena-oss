// Which half of a split couch screen shows a battle, for the photo button (css/photo.css): 'left', 'right' or
// 'both', '' without one. battle: whether each seat is in one; swapped: 1P is on the right.
export function splitBattle(battle, swapped) {
  const [left, right] = swapped ? [battle[1], battle[0]] : battle
  return left && right ? 'both' : left ? 'left' : right ? 'right' : ''
}
