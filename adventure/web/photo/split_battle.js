// Which half of a split couch screen shows a battle, for the photo button at the left edge (css/photo.css):
// 'stack' or 'other' when it is the left one, by the layout of its hand (battleShape), 'right' when only
// the right one is, '' without a battle. one, two: info() of the seats; swapped: 1P is on the right.
export function splitBattle(layout, one, two, swapped) {
  if (layout !== 'fixed') return ''
  const [left, right] = swapped ? [two, one] : [one, two]
  if (left?.fight) return left.shape === 'stack' ? 'stack' : 'other'
  return right?.fight ? 'right' : ''
}
