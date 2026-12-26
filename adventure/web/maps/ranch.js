// The ranch: what only this map has. index.js explains the parts. Pictures are in ranch_houses.js,
// ranch_things.js and ranch_ground.js, motion in ranch_motion.js, the sheep in ranch_flock.js.
import eggs from './ranch_eggs.js'
import ground, { overRoad } from './ranch_ground.js'
import houses from './ranch_houses.js'
import { live, front, hands, places, lamps, scene, critters } from './ranch_motion.js'
import props from './ranch_things.js'
import { gust as blow } from './ranch_wind.js'
// What hints and bubbles must not cover while it is in use: the wool on the line, the hollow of the
// heap. The walls next to things are not what one uses.
const free = { woolline: [0, -40, 98, -4], woolheap: [-22, -44, 56, 2], sheepwash: [-20, -50, 44, 6], windpump: [-30, -124, 36, -62], stonewall: null, wattle: null, bank: null, linepost: null, valleylights: null, lakerope: [-34, -34, 8, 70] }
// The grass bows when the chimes and the wool do (wind.js).
const gust = (x, y, t) => blow(x, t)
export default { props, houses, free, ground, overRoad, live, front, hands, places, lamps, scene, critters, eggs, gust }
