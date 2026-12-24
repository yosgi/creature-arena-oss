// Tide Town: what only this map has. index.js explains the parts.
import { tideGround } from './tide_town_ground.js'

export default {
  ground: { tide_ground: tideGround }, overRoad: ['tide_ground'], overWater: ['tide_ground'],
  critters: ({ family }) => [family('butterfree', [[38, 6], [46, 8], [41, 13]], [.5, .45], { speed: 20, gap: 24 })],
}
