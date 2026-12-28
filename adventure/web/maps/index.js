// One file per outdoor map with everything only this map draws. Where things stand is in
// server/world/maps/<zone>.py. The files run in the page and in terrain_worker.js: no document or
// window while loading, and nothing imported that waits (i18n.js, and with it actions.js and
// world/labels.js). Every part is optional:
//   props     { kind: [width, height, origin x, origin y, (p, v) => paint] }, p is a Pix (pix.js)
//   houses    { kind: { paint: as in props, lamps, plate: [height of
//               the name over the doorstep, 'red' | 'blue' | 'green' | 'slate'] or null when the
//               name is painted on, live, lens: [dx, dy] of a lighthouse, whose light turns at
//               night } }; the kind is given in zones.ROOM_TABLE
//   live      { kind: (environment, x, ground y, state, variant) => draw what moves on the prop }
//   free      { kind: [left, top, right, bottom] }: around the ground point, the part of a thing that
//               no label or bubble may cover while it is in use, such as the dial of a scale
//               (without an entry: all of a thing up to 76 x 92; null: nobody uses it, such as the
//               wall beside a thing, so the thing next to it is taken)
//   sheer     [kinds]: whoever is behind shows on them already, so they never open up (world/reveal.js)
//   front     { kind: [other prop, how much later it is drawn] }: covers someone sitting in it
//   boulders  { obstacle id: { size: [width, height, origin x, origin y], around, paint: (p, turn) => … }:
//             what a boulder to push looks like here; `around` pixels are one turn (0 to 1)
//   flat      [kinds]: lie on the ground, people always walk on top
//   lamps     { kind: [dx, dy, radius, colour] or a list of these }: light at night. Each is
//               lit at its own minute of the evening; `dark` in live follows the first of them
//   ground    { name: (rect, x, y, cell) => draw }: decals, see GROUND in map_detail.js
//   overRoad  [names]: decals that also cover roads
//   pixels    { name: ({ data, w, h }, first cell x, y, drawing, model) => paint }: decals painted straight into the
//             baked terrain, water included, in the worker; for a map that paints its whole ground
//   spots     { 'play id': { x, y, half, free } }: a thing to do that `scene` draws, in map pixels, as
//             thingAt in map_detail.js returns it; without x the ring lies round the feet
//   poses     { pose: (person, t) => [dx, dy] }: moves someone sitting in a pose of this map
//   tools     { 'play id': (art, c, person, t) => draw what they hold while they work at it }
//   critters  makers => [creatures that live here], see the makers in map_detail.js
//   eggs      { 'egg.prop': ({ art, c, t }, x, ground y, state) => draw a thing of an easter egg }
//   eggPictures { 'egg.take': ({ art, c, t }, w, h) => draw the background of its journal picture; false: paint it again, something is still loading }
//   hands     { id in PLAY: ({ art, c, t }, x, y, seconds, side, row) => { lean: [dx, dy], hands:
//               [[x, y], ...], over() } }: arms of somebody at work there, see `work` in PLAY
//   held      { id in PLAY: (person, seconds) => hands as in gestures.js }: what somebody on a seat holds
//   places    { id in PLAY: (side, row) => x of the feet }: where one stands beside a thing that
//               grows, instead of the place in `work`
//   gust      (x, y, seconds) => 0-1: how hard it blows there, where the look has wind (wind.js)
//   stone     (art, c, x, ground y, ink, open, seconds) => draw the stone for fast travel, whose
//               engraving has the colour `ink`; its light and question mark are common to all
//   trees     { count, paint(n) => a Pix with the ground point at 72, 128, pick(rows, i, j) => n }: own pictures
//             for the trees of the map, one for each cell as elsewhere, at most 144 x 140
//   ferry     true: `scene` draws the boat at the landing stage, places.js does not
//   moving    [[prop, cell x, cell y, variant]]: pictures that `scene` and `live` draw with E.sprite, so that
//             they are painted before somebody arrives, like the things of the map
//   sky       (trip, [x, y] of the middle of the picture, seconds) => an evening of this map's own, or null:
//             { k: how much of it, 0-1, sky: { k, twilight, night } as in moodAt (daylight.js), long: how much longer the shadows of
//             everybody are, 1 as usual }. Rain and fog are weaker by k.
//   scene     (environment) => draw anything else, every frame
import evergreenWood from './evergreen_wood.js'
import fogWoods from './fog_woods.js'
import mapleBridge from './maple_bridge.js'
import mapleWood from './maple_wood.js'
import mistPines from './mist_pines.js'
import moonviewCave from './moonview_cave.js'
import northWind from './north_wind.js'
import orchardSlope from './orchard_slope.js'
import ranch from './ranch.js'
import redRockValley from './red_rock_valley.js'
import rockyShore from './rocky_shore.js'
import shipwreckBay from './shipwreck_bay.js'
import starfallLake from './starfall_lake.js'
import tideTown from './tide_town.js'
import whiteSand from './white_sand.js'
import windmillMeadow from './windmill_meadow.js'

export const MAPS = { evergreen_wood: evergreenWood, fog_woods: fogWoods, maple_bridge: mapleBridge, maple_wood: mapleWood, mist_pines: mistPines, moonview_cave: moonviewCave, north_wind: northWind, orchard_slope: orchardSlope, ranch: ranch, red_rock_valley: redRockValley, rocky_shore: rockyShore, shipwreck_bay: shipwreckBay, starfall_lake: starfallLake, tide_town: tideTown, white_sand: whiteSand, windmill_meadow: windmillMeadow }

// The entries of one part from all maps. A name used by two maps would silently replace a picture.
export function all(part) {
  const out = {}
  for (const [id, map] of Object.entries(MAPS)) for (const [name, value] of Object.entries(map[part] || {})) {
    if (name in out) throw new Error(`${part}.${name} of ${id} is taken`)
    out[name] = value
  }
  return out
}
export const PROPS = all('props'), HOUSES = all('houses')
