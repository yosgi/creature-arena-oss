// The misty woods outside town: what only this map has. index.js explains the parts. Pictures are in
// fog_woods_things.js and fog_woods_ground.js, motion in fog_woods_live.js, the fog in fog_woods_fog.js.
import ground, { overRoad } from './fog_woods_ground.js'
import { cabinLive, lamps, live, scene, veil } from './fog_woods_live.js'
import story from './fog_woods_story.js'
import trees from './fog_woods_trees.js'
import props, { cabin } from './fog_woods_things.js'

const free = { fw_hollowlog: null, fw_bridgelight: null, fw_net: [-4, -76, 92, 2], fw_elder: null, fw_gate: null, fw_foxstump: null, fw_nestlog: null, fw_nestend: null, fw_piles: null, fw_footrail: null, fw_footpost: null, fw_fern: null, fw_reeds: null, fw_boulder: null }
const houses = { fog_cabin: { paint: cabin, lamps: [[23, -36, 58, '#ffd99a'], [-24, -36, 40, '#ffd99a']], plate: [70, 'green'], live: cabinLive } }
export default { props, houses, ground, overRoad, live, lamps, scene, free, trees, veil, ...story }
