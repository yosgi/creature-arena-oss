// North Wind Mountain: what only this map has. index.js explains the parts. The ground is painted in _ground.js and
// _gorge.js, trees in _trees.js, things and houses in _props.js and _houses.js; what moves is in _live.js. The people and
// the story of the bridge are drawn by the files that web/north.js brings together.
import { northGround } from './north_wind_ground.js'
import trees from './north_wind_trees.js'
import { PROPS } from './north_wind_props.js'
import { HOME, SHED, STANDS } from './north_wind_houses.js'
import { extras, homeLive, live, shedLive, sky } from './north_wind_live.js'

const men = Array.from({ length: 13 }, (_, n) => ['nw_man', 38 + n % 8, 7, n])
export default {
  props: PROPS, live, trees, pixels: { north_ground: northGround },
  houses: {
    // Nobody goes in at these three: no plate over the door.
    north_farm: { paint: STANDS.north_farm, plate: null, live: live.north_farm, lamps: [[-36, -18, 28, '#ffc870'], [36, -18, 28, '#ffc870']] },
    north_forge: { paint: STANDS.north_forge, plate: null, live: live.north_forge, lamps: [[-31, -12, 70, '#ff9a4a', .6], [36, -28, 26, '#ffc870']] },
    north_stall: { paint: STANDS.north_stall, plate: null, live: live.north_stall, lamps: [[-56, -26, 46, '#ffb85a'], [56, -26, 46, '#ffb85a']] },
    north_shed: { paint: SHED, lamps: [[34, -26, 34, '#ffc870']], plate: [40, 'red'], live: shedLive },
    north_home: { paint: HOME, lamps: [[-30, -21, 30, '#ffc870'], [30, -21, 30, '#ffc870'], [0, -66, 22, '#ffd58a']], plate: [40, 'red'], live: homeLive },
  },
  lamps: {
    nw_lamp: [13, -38, 52, '#ffd58a'], nw_hut: [24, -34, 44, '#ffd08a'],
  },
  flat: ['nw_rail'], free: { nw_harp: [-10, -46, 52, 0] },
  moving: [...men, ['nw_slide', 32, 4, 0], ['nw_slide', 32, 4, 1], ['nw_sled', 36, 27, 0], ['nw_sled', 36, 27, 1], ['nw_cart', 59, 17, 0], ['nw_table', 45, 5, 0],
    ['nw_flower', 30, 37, 0], ...[0, 1, 2, 3, 4, 5].map(v => ['nw_snowlamp', 8, 33, v]), ...[0, 1, 2, 3].map(v => ['nw_geode', 54, 28, v]), ['nw_post', 29, 8, 0], ['nw_cushions', 20, 34, 0], ['nw_stump', 27, 17, 0], ['nw_stump', 27, 17, 1]],
  spots: { north_cart: { x: 1428, y: 440, half: 18, box: [1408, 396, 1448, 446], free: [1408, 396, 1448, 446] } },
  scene: extras, sky,
  critters: ({ still }) => [still('hoppip', 5, 40, { scale: .6 }), still('hoppip', 6, 38, { scale: .6 })],
}
