// Shipwreck Bay: what only this map has. index.js explains the parts.
import { bayGround } from './shipwreck_bay_ground.js'
import { WRECK } from './shipwreck_bay_wreck.js'
import { PROPS } from './shipwreck_bay_props.js'
import { EGG_THINGS } from './shipwreck_bay_story.js'
import { live, moving, scene, wreckLive } from './shipwreck_bay_life.js'

export default {
  pixels: { bay_ground: bayGround },
  houses: { wreck: { paint: WRECK, plate: [66, 'slate'], live: wreckLive, lamps: [[-98, -36, 46, '#ffb35a'], [-237, -164, 30, '#ffd58a'], [-145, -65, 20, '#ffd98a'], [-206, -106, 28, '#ffc76a']] } },
  props: PROPS, flat: ['sb_deck'], live, moving, scene, under: 22, eggs: EGG_THINGS,
  lamps: { sb_post: [12, -46, 50, '#ffd58a'], sb_basket: [0, -56, 60, '#ff9a4a'] },
}
