// Which trainer the people and things of a picture look at and react to.
//
// While one picture shows both trainers, its two halves are drawn one after the other by the seats'
// own cameras. Whatever turned to the camera's own player then faced two ways at once, and somebody
// on the line between the halves had two heads. So everything asks here: for a picture that both
// share the answer is the same in either half.
const HOLD = 14 // world pixels by which the other one has to be nearer before a head turns
const CELL = 24
const FORGET = 400
const held = new Map() // place: [the seat it looked at last, when that was settled]
let now = { points: [[0, 0]], me: 0, joined: false, speakers: [], zone: 0, t: 0 }

// Called at the start of every camera. points: by seat, null for a trainer in another region;
// joined: this picture is one half (or the whole) of a view of both; speakers: by seat, where the
// one stands who is talking to that trainer, or null. t: the time of the picture, the same for both
// halves; what the first one settles holds for the second.
export function watch(points, me, { joined = false, speakers = [], zone = 0, t = 0 } = {}) {
  now = { points, me, joined: joined && points.every(Boolean) && points.length > 1, speakers, zone, t }
}
const away = (p, u, v) => Math.hypot(p[0] - u, p[1] - v)
// A speaker's place is worked out from the picture, so tall ones stand a little lower than it says.
const speaks = (at, u, v) => !!at && Math.abs(at[0] - u) < 20 && v - at[1] > -14 && v - at[1] < 60

// The seat that whoever stands at u, v looks at: the one being talked to, else the nearest.
export function seatFor(u, v) {
  const { points, me, joined, speakers, zone, t } = now
  if (!joined) return me
  const key = zone + ':' + Math.floor(u / CELL) + ',' + Math.floor(v / CELL), old = held.get(key)
  if (old?.[1] === t) return old[0]
  const talking = [0, 1].filter(i => speaks(speakers[i], u, v))
  const gap = away(points[0], u, v) - away(points[1], u, v)
  const seat = talking.length === 1 ? talking[0] : !old || Math.abs(gap) > HOLD ? +(gap > 0) : old[0]
  if (held.size > FORGET) held.clear()
  held.set(key, [seat, t])
  return seat
}
// Where that trainer stands.
export const watcher = (u, v) => now.points[seatFor(u, v)]
// Whether this picture is shared, for the few things that belong to one seat.
export const joinedPicture = () => now.joined
// The direction (0 south, 6 east, ...) from u, v towards that trainer.
export function faceTo(u, v) {
  const [x, y] = watcher(u, v)
  return (Math.round(Math.atan2(u - x, y - v) * 4 / Math.PI) + 8) % 8
}
// The same for people who only look up when somebody is near, or null.
export const faceNear = (u, v, reach) => away(watcher(u, v), u, v) < reach ? faceTo(u, v) : null
// Where the nearest of these people within reach is, or null; in a shared picture the watched one.
export function nearBy(people, u, v, reach) {
  if (now.joined) return away(watcher(u, v), u, v) < reach ? watcher(u, v) : null
  return people.reduce((best, p) => { const d = away(p, u, v); return d < best[0] ? [d, p] : best }, [reach, null])[1]
}
// Who carries what only one can carry: in a shared picture always the first trainer.
export const bearer = () => now.points[now.joined ? 0 : now.me]
