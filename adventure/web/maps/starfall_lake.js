// Starfall Lake: what only this map has. index.js explains the parts. The ground is painted in
// starfall_lake_ground.js.
import { lakeGround } from './starfall_lake_ground.js'

export default {
  pixels: { lake_ground: lakeGround },
  critters: ({ still }) => [still('teddiursa', 5, 7, { scale: .66 })],
}
