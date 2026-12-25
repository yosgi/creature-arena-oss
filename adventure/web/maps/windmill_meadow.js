// Windmill Meadow: what only this map has. index.js explains the parts.
import { MILL, oldmill, oldmillLive, oldpump, oldpumpLive } from './windmill_meadow_mill.js'
import { PROPS } from './windmill_meadow_props.js'
import { lullabyPicture } from './windmill_meadow_snorlax.js'
import { FARM, ROLLER, roller } from './windmill_meadow_farm.js'
import { BEDS, GARDEN, milestone } from './windmill_meadow_garden.js'
import { GROUND } from './windmill_meadow_ground.js'
import { held } from './windmill_meadow_hands.js'
import { LIVE, hands, oddishBed, scene } from './windmill_meadow_live.js'

export default {
  houses: { meadow_mill: MILL },
  props: { ...PROPS, ...FARM, ...GARDEN, oldmill, oldpump },
  ground: { ...GROUND, beds: BEDS }, stone: milestone, overRoad: ['land', 'mead_ruts'], scene, hands, held,
  flat: ['stile'],
  eggPictures: { 'lullaby.small': lullabyPicture, 'lullaby.middle': lullabyPicture, 'lullaby.big': lullabyPicture },
  front: { rick: ['rickfront', 3] },
  // What no label may cover while it is in use: the face, the hat and the arms of the scarecrow, the gate
  // and its wheel, the hollow on top of the rick, the ropes of the swings, the bench with both.
  free: { strawman: [-36, -80, 44, -28], sluice: [-34, -62, 34, 16], rick: [-24, -86, 50, -34], oak: [-50, -72, 78, 2], kitebench: [-22, -40, 48, 2] },
  boulders: { 10: { size: ROLLER, around: 88, paint: roller } },
  lamps: { postlamp: [14, -32, 66, '#ffd08a'], honeycart: [14, -28, 46, '#ffd08a'], haybarn: [40, -46, 54, '#ffd08a'], picnic: [-13, -23, 44, '#ffd08a'] },
  live: { ...LIVE, oldmill: oldmillLive, oldpump: oldpumpLive },
  critters: ({ family, still, drift, flock, crab }) => [
    drift(['skiploom', 'hoppip', 'hoppip', 'hoppip', 'jumpluff'], 15, 15),
    still('poliwag', 9, 38, { bob: 1, scale: .6 }), still('poliwag', 11, 39, { bob: 1.2, scale: .45 }), still('poliwag', 8.8, 39, { bob: 1.1, scale: .45 }),
    still('psyduck', 12.6, 37, { scale: .62, face: 7 }), still('wooper', 25, 41.4, { scale: .55, face: 5 }),
    family('ledyba', [[5, 32.4], [12.4, 32.6]], [.6, .45, .45]),  // back and forth between tulips and bees
    family('mareep', [[17, 17.4], [19, 19.4], [24, 17]], [.75, .52]),  // in the paddock of the oak
    family('caterpie', [[8, 43.2], [11, 42.8]], [.5, .42]), oddishBed(16.4, 43),
    family('sentret', [[52.4, 38.2], [54.4, 37], [54.4, 33.4], [52.6, 32.4]], [.6, .45]),
    still('sunflora', 38, 42, { scale: .62, bob: .6 }), flock('pidgey', 27, 25, 4), flock('spearow', 59, 40, 3),
    still('pidgey', 45.6, 11, { scale: .5 }), family('butterfree', [[36, 40.4], [40.6, 42.2], [36.4, 42.6]], [.55]),
  ],
}
