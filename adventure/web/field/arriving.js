// The time between coming to a place and seeing it. Meanwhile this page does nothing and says
// nothing: keys and taps are ignored (game/walking.js), and field.js keeps dialogue, cards, notices
// and sounds until the picture opens.
import { opened, region, view } from '../world.js'
import { PATIENCE } from '../world/arrival.js'
import { state, seat } from './context.js'

// A picture that is not drawn at all (page in the background, renderer lost) never opens; after
// this many milliseconds everything goes on without it. They count from its first dark picture, or on
// a slow computer a card would show just before the place does; and once more from the host's first one,
// when it takes over from this page (couch).
const LIMIT = (PATIENCE + 1) * 1000
let since = 0, drawn = false, starts = 0
function over() { since = starts = 0; drawn = false; return false }
export function arriving(now = performance.now()) {
  if (state?.scene.kind !== 'field') return over()
  // The map itself is still loading: there is nothing to act on, however long it takes.
  if (state.players[seat].region !== region) { over(); return true }
  if (opened()) return over()
  if (view && !drawn && starts++ < 2) since = now
  drawn = !!view
  since ||= now
  return now - since < LIMIT
}
