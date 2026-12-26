// Shipwreck Bay: what only this map has. index.js explains the parts.
import { bayGround } from './shipwreck_bay_ground.js'
import { WRECK } from './shipwreck_bay_wreck.js'
import { EGG_THINGS } from './shipwreck_bay_story.js'

export default {
  eggs: EGG_THINGS,
  pixels: { bay_ground: bayGround },
  houses: { wreck: { paint: WRECK, plate: [66, 'slate'] } },
}
