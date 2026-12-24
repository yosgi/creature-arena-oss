// The ranch: what only this map has. index.js explains the parts. Pictures are in ranch_houses.js,
// ranch_things.js and ranch_ground.js, motion in ranch_motion.js, the sheep in ranch_flock.js.
import eggs from './ranch_eggs.js'
import ground, { overRoad } from './ranch_ground.js'
import houses from './ranch_houses.js'
import { live, front, hands, lamps, scene, critters } from './ranch_motion.js'
import props, { tall } from './ranch_things.js'
export default { props, houses, tall, ground, overRoad, live, front, hands, lamps, scene, critters, eggs }
