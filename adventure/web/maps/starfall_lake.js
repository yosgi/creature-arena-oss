// Starfall Lake: what only this map has. index.js explains the parts. The ground is painted in
// starfall_lake_ground.js, the things that stand on it in _props.js and _houses.js, what moves in
// _life.js, the stars and the anger of the water in _water.js, the people in _story.js.
import { lakeGround } from './starfall_lake_ground.js'
import { PROPS } from './starfall_lake_props.js'
import { HOUSES, HUT } from './starfall_lake_houses.js'
import { extras, hutLive, live, moving } from './starfall_lake_life.js'
import { water } from './starfall_lake_water.js'
import { answers } from './starfall_lake_answers.js'
import trees from './starfall_lake_trees.js'
import * as story from './starfall_lake_story.js'
import { eggPictures } from './starfall_lake_carp.js'

export default {
  props: { ...PROPS, ...HOUSES }, live, moving, ferry: true, pixels: { lake_ground: lakeGround },
  // What a hint keeps clear of: where one looks in, and the bottles within reach.
  free: { sl_scope: [-14, -36, 12, 0], sl_bottles: [-46, -96, 46, -20] },
  // Nothing lies over the gates of the weir, nor over the frogs while they leap.
  spots: { lake_sluice: { x: 1008, y: 792, half: 26, box: [984, 754, 1032, 840], free: [980, 752, 1036, 840] }, lake_frogs: { x: 1128, y: 1032, half: 60, box: [1056, 912, 1200, 1032], free: [1060, 918, 1196, 1026] } },
  lamps: {
    sl_lamp: [14, -38, 50, '#ffe2a0'], sl_star: [-20, -20, 24, '#ffd58a'],
    sl_halves: [[-21, -27, 28, '#ffc870'], [21, -25, 28, '#ffc870']],
  },
  houses: { lake_hut: { paint: HUT, lamps: [[32, -26, 34, '#ffc870'], [0, -18, 26, '#ffb860']], plate: null, live: hutLive } },
  scene(E) { water(E); extras(E); answers(E); story.scene(E) },
  eggPictures, trees,
  critters: ({ still }) => [still('teddiursa', 5, 7, { scale: .66 })],
}
