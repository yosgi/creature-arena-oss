// Who draws this seat's field in couch play: the host page (core.js) or, without its camera, this
// page.
import * as world from '../world.js'
import { couchSeat, coreHost, $ } from './page.js'
import { state, me } from './session.js'

// Whether the host draws this seat's field now, and when it last sent a camera.
export let hosted = false
let hostedAt = 0
// excluded: the host knows that this page wants the field but does not draw it (the two are in
// different rooms). worldSince: when it started to want it. In the first frame the host may not
// have given a camera yet (iframe rAF runs before the main page's), so wait up to 250 ms instead of
// drawing one frame and building terrain here.
let excluded = false, worldSince = 0, wasWorld = false
if (couchSeat) world.forward((kind, ...args) => {
  const host = coreHost()
  if (host && state) host[kind](me, world.region, ...args)
})
// Decides once per frame who draws this seat's field. When the host does, draw nothing here (no
// terrain, no sprites) and let the page be transparent; after 250 ms without a camera from the host,
// draw it here. wantWorld: this page shows the field now (always false outside couch play).
export function updateHosted(wantWorld) {
  const at = performance.now()
  if (wantWorld && !wasWorld) worldSince = at
  wasWorld = wantWorld
  const host = !!couchSeat && !!coreHost() && (at - hostedAt < 250 || (wantWorld && !excluded && at - worldSince < 250))
  if (host === hosted) return
  hosted = host
  document.documentElement.toggleAttribute('data-hosted', host)
  // Clear what this canvas showed before the host took over (lobby, starter choice).
  if (host) {
    const g = $('world').getContext('2d')
    g.save()
    g.setTransform(1, 0, 0, 1, 0, 0)
    g.clearRect(0, 0, $('world').width, $('world').height)
    g.restore()
  }
}
// The host passes {view, pos, z, taken, standing, open} every frame: this seat's camera (z is its region; view is
// null until the region is ready), interpolated positions, where both stand on the screen and whether
// it is open or still dark after an arrival (world/arrival.js). null means the host no longer draws this
// seat and this page does; wantWorld is whether this page shows the field at that moment.
export function acceptCamera(cam, wantWorld) {
  if (!cam) {
    hostedAt = 0
    excluded = wantWorld
    return
  }
  excluded = false
  hostedAt = performance.now()
  world.hostView(cam.view, cam.pos, cam.z, cam.taken, cam.open, cam.standing)
}
