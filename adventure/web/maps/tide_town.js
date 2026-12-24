// Tide Town: what only this map has. index.js explains the parts. The pictures are in
// tide_town_ground.js (paving, walls, cliff), _houses.js and _props.js, all motion in _life.js.
import { tideGround } from './tide_town_ground.js'
import { PROPS, TALL } from './tide_town_props.js'
import { eggs } from './tide_town_grill.js'
import { houses, live, poses, scene } from './tide_town_life.js'

export default {
  houses, props: PROPS, tall: TALL, live, poses, scene, eggs,
  lamps: {
    tt_lamp: [10, -37, 52, '#ffd58a'], tt_grill: [12, -34, 40, '#ffc27a'], tt_market: [23, -36, 40, '#ffdf9a'],
    tide_home: [[-32, -24, 32, '#ffc870'], [32, -24, 32, '#ffc870']],
  },
  ground: { tide_ground: tideGround }, overRoad: ['tide_ground'], overWater: ['tide_ground'],
  critters: ({ family, crab, still, flock, tailFisher, starryShore }) => [
    family('butterfree', [[38, 6], [46, 8], [41, 13]], [.5, .45], { speed: 20, gap: 24 }),
    family('mareep', [[42, 11], [46, 10], [41, 7]], [.62, .5], { speed: 11 }),
    family('marill', [[56, 34], [59, 35], [57, 36]], [.62, .5, .44], { speed: 14 }),
    crab(5, 36), crab(11, 34), crab(55, 35), flock('pidgey', 38, 34, 4), flock('pidgey', 13, 14, 3),
    tailFisher(34, 38), starryShore([[4, 36], [12, 35], [55, 37], [59, 36]]),
    still('squirtle', 15, 36, { bob: 1, scale: .55 }), still('lapras', 11, 43, { bob: 1.4, scale: 1, nap: false }),
  ],
}
