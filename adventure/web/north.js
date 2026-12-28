// North Wind Mountain as the rest of the game sees it: world.js calls ground / under / house / overlay, life.js calls
// landmarks, and places.js uses blow to slant the snow. All state comes from trip.north (north_view in
// stories/north.py). The drawing is in web/maps/north_wind_*.js.
export { overlay, sounds } from './maps/north_wind_air.js'
export { camera, under } from './maps/north_wind_bridge.js'
export { ground, rim } from './maps/north_wind_gorge.js'
export const house = () => false // painted like the houses of other maps (houses in maps/north_wind.js)
export { blow } from './maps/north_wind_kit.js'
export { forms, knot, portraitLook, shut } from './maps/north_wind_people.js'
export { landmarks, lights, sky } from './maps/north_wind_story.js'
