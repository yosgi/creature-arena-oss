// Whoever or whatever a trainer talks to or handles, as boxes [x0, y0, x1, y1] in the world: in a shared
// picture they stay in that trainer's half (split_view.js: `things`).
import * as detail from '../map_detail.js'
import * as rooms from '../rooms/rooms.js'

const HANDS = 2.5 // seconds after a press in which somebody is still at a thing
const REACH = 64 // world pixels from a trainer to a tree they shake
const NEAR = 190 // world pixels: further away it belongs to the picture of somebody else
const FACE = 34 // pixels from the top that hold the head of a creature
const px = n => n * 24 + 12

export const union = boxes => [0, 1, 2, 3].map(i => Math[i < 2 ? 'min' : 'max'](...boxes.map(b => b[i])))
// The part of a very large one that has to be seen: the head, on the side it looks to (face 0-7 from the
// front, against the clock on the screen: 2 right, 6 left), or the part of a thing beside the trainer.
export function mainPart({ box, face = 0, thing = false }, [x, y]) {
  const [a, b, c, d] = box
  if (thing) {
    const u = Math.max(a, Math.min(c, x)), v = Math.max(b, Math.min(d, y))
    return [Math.max(a, u - 24), Math.max(b, v - 44), Math.min(c, u + 24), Math.min(d, v + 8)]
  }
  const half = Math.min((c - a) / 2, 26), room = (c - a) / 2 - half, side = Math.sin(face * Math.PI / 4)
  const mid = (a + c) / 2 + side * room
  return [mid - half, b, mid + half, Math.min(d, b + FACE)]
}
// What trainer i is doing something with now. focus: what their button is about; at: where they are;
// thrown: their throws; rows: the cells of the map; map: its name.
export function handled(scene, i, { focus, at, look, map, room, rows, thrown = [] }) {
  const id = focus?.pick?.id, out = [], thing = box => box && out.push({ box, thing: true })
  const pressed = id?.play !== undefined && (scene.rest?.[i]?.[5] === id.play || (scene.play?.find(p => p.id === id.play)?.ago ?? 99) < HANDS)
  // Whoever still has their hands on it has no button for it meanwhile. A view into the distance (eye) is no thing.
  const work = pressed ? null : scene.play?.find(p => !p.eye && p.by?.some(q => q[0] === i))
  if (pressed || work) {
    const [u, v] = pressed ? focus.pick.at : [work.x, work.y]
    const used = detail.usedThing(map, id?.play ?? work.id, look, px(u), v * 24 + 21)
    thing(used?.box || used?.free || [px(u) - 14, px(v) - 16, px(u) + 14, px(v) + 12])
  }
  if (room && Number.isInteger(id?.prop) && scene.touched?.some(([n, , age]) => n === id.prop && age < rooms.TALK)) rooms.about(room, id.prop).forEach(thing)
  // The signs over the night book are what the dial needs (rooms/sprout.js), and the words above them say how.
  if (scene.trip?.sprout?.code?.length) thing([180, 46, 276, 140])
  // The float of their line, and the tree or stone they shake.
  const line = scene.lines?.[i]
  if (line) thing([px(line.x) - 14, px(line.y) - 14, px(line.x) + 14, px(line.y) + 10])
  for (const [x, y] of scene.shakes || []) if (Math.hypot(px(x) - at[0], px(y) - at[1]) < REACH) {
    const [side, top] = rows?.[y]?.[x] === 'T' ? [28, 64] : [16, 26]
    thing([px(x) - side, px(y) + 9 - top, px(x) + side, px(y) + 14])
  }
  // What hangs up high (a kite in a tree) is where it is drawn, not over the grass below.
  const up = id?.site !== undefined && scene.trip?.spots?.find(s => s.id === id.site && s.high)
  if (up) thing([px(up.x) + up.high[0] - 16, px(up.y) + up.high[1] - 16, px(up.x) + up.high[0] + 16, px(up.y) + up.high[1] + 30])
  const skill = scene.skillEvents?.[i]
  if (skill) thing([px(skill[4]) - 20, px(skill[5]) - 32, px(skill[4]) + 20, px(skill[5]) + 14])
  for (const [, , , , , u, v] of thrown) out.push({ box: [u - 20, v - 36, u + 20, v + 6] })
  return out
}
// By seat: only what is near its trainer, and what both are at only for the one who is nearer.
export function shareOut(lists, at) {
  const far = ({ box: [a, b, c, d] }, [x, y]) => Math.hypot(Math.max(a - x, 0, x - c), Math.max(b - y, 0, y - d))
  const same = (p, q) => p.box.every((v, n) => Math.abs(v - q.box[n]) < 12)
  return lists.map((list, i) => list.filter(q => far(q, at[i]) < NEAR && !(lists[1 - i].some(o => same(o, q)) && (far(q, at[1 - i]) - far(q, at[i]) || i - .5) < 0)))
}
