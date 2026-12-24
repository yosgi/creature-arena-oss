// The time between coming to a place and seeing it. Meanwhile this page does nothing and says
// nothing: keys and taps are ignored (game/walking.js), and field.js keeps dialogue, cards, notices
// and sounds until the picture opens.
import { opened, region } from '../world.js'
import { PATIENCE } from '../world/arrival.js'
import { state, seat } from './context.js'

// A picture that is not drawn at all (page in the background, renderer lost) never opens; after
// this many milliseconds everything goes on without it.
const LIMIT = (PATIENCE + 1) * 1000
let since = 0
export function arriving(now = performance.now()) {
  if (state?.scene.kind !== 'field') { since = 0; return false }
  // The map itself is still loading: there is nothing to act on, however long it takes.
  if (state.players[seat].region !== region) { since = 0; return true }
  if (opened()) { since = 0; return false }
  since ||= now
  return now - since < LIMIT
}
