// Starfall Lake: what only this map has. index.js explains the parts. The ground is painted in
// starfall_lake_ground.js, the things that stand on it in _props.js and _houses.js, what moves in
// _life.js, the stars and the anger of the water in _water.js, the people in _story.js.
import { lakeGround } from './starfall_lake_ground.js'
import { PROPS } from './starfall_lake_props.js'
import { HOUSES } from './starfall_lake_houses.js'
import { extras, live, moving } from './starfall_lake_life.js'
import { water } from './starfall_lake_water.js'
import * as story from './starfall_lake_story.js'
import { eggPictures } from './starfall_lake_carp.js'

export default {
  props: { ...PROPS, ...HOUSES }, live, moving, flat: ['sl_mat'], pixels: { lake_ground: lakeGround },
  // What a hint keeps clear of: where one looks in, and the bottles within reach.
  free: { sl_scope: [-14, -36, 12, 0], sl_bottles: [-20, -46, 20, 0] },
  lamps: {
    sl_lamp: [14, -38, 50, '#ffe2a0'], sl_hut: [32, -26, 30, '#ffc870'], sl_star: [-20, -20, 24, '#ffd58a'],
    sl_halves: [[-21, -27, 28, '#ffc870'], [21, -25, 28, '#ffc870']],
  },
  scene(E) { water(E); extras(E); story.scene(E) },
  eggPictures,
  critters: ({ still }) => [still('teddiursa', 5, 7, { scale: .66 })],
}
