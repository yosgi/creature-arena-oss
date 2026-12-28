// Red Rock Valley: what only this map has. index.js explains the parts.
import { valleyGround } from './red_rock_valley_ground.js'
import { HOUSE_PROPS } from './red_rock_valley_houses.js'

export default {
  pixels: { valley_ground: valleyGround },
  props: { ...HOUSE_PROPS },
}
