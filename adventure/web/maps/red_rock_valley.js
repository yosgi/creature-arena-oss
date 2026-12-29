// Red Rock Valley: what only this map has. index.js explains the parts. The village comes and goes with the story and
// is drawn by web/valley.js, with the houses and people from here.
import { valleyGround } from './red_rock_valley_ground.js'
import { HOUSE_PROPS } from './red_rock_valley_houses.js'
import { live, scene } from './red_rock_valley_live.js'
import { PROPS } from './red_rock_valley_props.js'
import { VILLAGE_PROPS } from './red_rock_valley_village.js'

const HOUSES = [[9, 37], [14, 31], [20, 31], [20, 37], [26, 37], [26, 31]]   // as in regions.VILLAGE
export default {
  pixels: { valley_ground: valleyGround },
  props: { ...HOUSE_PROPS, ...VILLAGE_PROPS, ...PROPS },
  live, scene, flat: ['rv_rail', 'rv_petals'],
  moving: [
    ...HOUSES.flatMap(([x, y], n) => [['rv_home', x, y, n], ['rv_ruin', x, y, n], ['rv_corner', x - 2, y - 1, n * 2], ['rv_corner', x + 2, y - 1, n * 2 + 1]]),
    ['rv_horse', 36, 33, 0], ['rv_horse', 36, 33, 1], ['rv_scare', 54, 31, 0], ['rv_scare', 54, 31, 1], ['rv_scare', 54, 31, 2], ['rv_table', 19, 34, 0], ['rv_bowl', 20, 34, 0],
    ['rv_well', 16, 35, 0], ['rv_well', 16, 35, 1], ['rv_oven', 23, 35, 0], ['rv_rack', 23, 37, 0], ['rv_grave', 17, 25, 0], ['rv_seat', 30, 31, 0], ['rv_note', 30, 31, 0], ['rv_post', 31, 30, 0],
    ['rv_lantern', 23, 31, 0], ['rv_mark', 5, 32, 0], ['rv_pebble', 11, 33, 0], ['rv_chili', 40, 18, 0], ['rv_sacks', 18, 25, 0],
  ],
  critters: ({ still, family }) => [
    still('ponyta', 41, 35.4, { face: 2, scale: .82 }), still('sandshrew', 48.1, 40.3, { scale: .62 }), still('sandshrew', 51, 42.3, { scale: .5, face: 7 }),
    family('growlithe', [[57, 41], [46, 41], [54, 43]], [.6, .44, .42]),
  ],
  lamps: { rv_fire: [0, -8, 70, '#ff9a4a'], rv_cart: [2, -36, 40, '#ffc76a'] },
}
