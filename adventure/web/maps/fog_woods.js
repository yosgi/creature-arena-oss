// The misty woods outside town: what only this map has. index.js explains the parts. Pictures are in
// fog_woods_things.js and fog_woods_ground.js, motion in fog_woods_live.js, the fog in fog_woods_fog.js.
import ground, { overRoad } from './fog_woods_ground.js'
import { lamps, live, scene, veil } from './fog_woods_live.js'
import story from './fog_woods_story.js'
import props from './fog_woods_things.js'

const free = { fw_bridgelight: null, fw_net: [-4, -76, 92, 2], fw_elder: null, fw_gate: null, fw_fern: null, fw_reeds: null, fw_boulder: null }
export default { props, ground, overRoad, live, lamps, scene, free, veil, ...story }
