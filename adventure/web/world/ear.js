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
