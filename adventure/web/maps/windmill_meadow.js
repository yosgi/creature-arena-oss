// Windmill Meadow: what only this map has. index.js explains the parts.
import { MILL, oldmill, oldmillLive, oldpump, oldpumpLive } from './windmill_meadow_mill.js'
import { PROPS } from './windmill_meadow_props.js'
import { GROUND } from './windmill_meadow_ground.js'
import { LIVE, scene } from './windmill_meadow_live.js'

export default {
  houses: { meadow_mill: MILL },
  props: { ...PROPS, oldmill, oldpump },
  ground: GROUND, overRoad: ['ruts'], scene,
  flat: ['stile'],
  lamps: { postlamp: [14, -32, 66, '#ffd08a'] },
  live: { ...LIVE, oldmill: oldmillLive, oldpump: oldpumpLive },
  tall: { oldmill: [44, 110], oldpump: [20, 90], haywagon: [50, 60], sunflower: [16, 46], strawman: [26, 60] },
  critters: ({ family, still, drift }) => [drift(['skiploom', 'hoppip', 'hoppip', 'hoppip', 'jumpluff'], 15, 15), still('poliwag', 10, 38, { bob: 1, scale: .6 }), still('poliwag', 12, 39, { bob: 1.2, scale: .45 }), still('poliwag', 9.6, 39, { bob: 1.1, scale: .45 }), family('ledyba', [[8, 26], [19, 26]], [.6, .45, .45]), family('mareep', [[54, 40], [57, 37], [50, 41]], [.75, .52])],
}
