// Shipwreck Bay: what only this map has. index.js explains the parts.
import { bayGround } from './shipwreck_bay_ground.js'
import { WRECK } from './shipwreck_bay_wreck.js'
import { PROPS } from './shipwreck_bay_props.js'
import { EGG_THINGS } from './shipwreck_bay_story.js'
import { live, moving, scene, wreckLive } from './shipwreck_bay_life.js'

export default {
  pixels: { bay_ground: bayGround },
  houses: { wreck: { paint: WRECK, plate: [59, 'slate'], live: wreckLive, lamps: [[-98, -31, 46, '#ffb35a'], [-237, -164, 30, '#ffd58a'], [-145, -49, 20, '#ffd98a'], [-206, -106, 28, '#ffc76a']] } },
  props: PROPS, flat: ['sb_deck'], live, moving, scene, under: 22,
  sheer: ['sb_sail'],
  // What one looks at while using it stays clear of hints and text: sail, name boards, bottles.
  spots: {
    bay_sail: { x: 1369, y: 333, half: 64, free: [1308, 258, 1430, 318] },
    bay_names: { x: 167, y: 141, half: 65, free: [102, 75, 232, 141] },
    bay_bottles: { x: 1406, y: 189, half: 44, free: [1364, 136, 1448, 189] },
  },
  eggs: EGG_THINGS,
  lamps: { sb_post: [12, -46, 50, '#ffd58a'], sb_sail: [[18, -40, 58, '#e0a860'], [104, -40, 58, '#e0a860']], sb_basket: [0, -56, 60, '#ff9a4a'] },
}
