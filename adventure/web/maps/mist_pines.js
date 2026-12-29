// Mist Pines: what only this map has. index.js explains the parts. Trees are in mist_pines_trees.js, the ground in
// mist_pines_ground.js, things in mist_pines_things.js, motion and light in mist_pines_live.js.
import ground, { ford, overRoad } from './mist_pines_ground.js'
import { critters, lamps, live, moving, scene, spots } from './mist_pines_live.js'
import props from './mist_pines_things.js'
import trees from './mist_pines_trees.js'

const free = { mp_count: null, mp_hide: null, mp_nest: null, mp_firewood: null, mp_den: null, mp_cart: null }
export default { props, free, pixels: { mp_ford: ford }, ground, overRoad, trees, live, lamps, scene, moving, critters, spots }
