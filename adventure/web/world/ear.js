// Which page plays the sounds of what happens on the map. Online every trainer has a screen, so every
// page plays them. In couch play two pages share one pair of speakers: the first seat's page plays
// what both of them receive, and the second seat's page only what the first one does not get, because
// its trainer is in another region, in a battle, reading a result, or offline.
export const oneScreen = () => typeof document !== 'undefined' && document.documentElement.hasAttribute('data-couch')

export function playsHere(s, me, couch = oneScreen()) {
  if (!couch || !me) return true
  const first = s.players[0]
  return !first || first.region !== s.players[me].region || first.onMap === false || !!first.offline
}

// The trainers whose distance from a sound counts for the page of `me`: on one screen both who are on this map, online
// everybody hears from where they stand.
export function ears(s, me, couch = oneScreen()) {
  const mine = s.players[me], other = s.players[1 - me]
  return couch && !s.solo && other && other.region === mine.region && other.onMap !== false && !other.offline ? [mine, other] : [mine]
}

// Whether this page has followed the map without a gap: false after a battle, a result, a lost
// connection or a sleeping tab, on arriving on another map, and on the first call. What is already
// going on then is no news: note it and play nothing. Call it once per update, also on the page that
// stays silent. part: who asks, for instance 'eggs'.
// A tab that slept gets all the states it missed within a few milliseconds; they are late too.
const GAP = 1, RUSH = .03 // seconds between two updates
const visits = new Map()
export function running(part, s, me, now = performance.now() / 1000) {
  const { region, onMap } = s.players[me], key = part + me, old = visits.get(key)
  if (onMap === false) { visits.delete(key); return false }
  const since = old ? now - old.now : 0, late = since > GAP || !!old?.late && since < RUSH
  visits.set(key, { region, now, late })
  return !!old && old.region === region && !late
}
