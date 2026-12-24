// The size of the partner or person of a place, shared by the map (life.js) and the scene of an
// easter egg that takes over its body (eggs.js), so that nobody changes size when a scene begins.
export const placeScale = (id, kind, bounds) => (bounds ? Math.min(2, (id === 'farm_ewe' ? 34 : id.startsWith('farm_') ? 30 : kind === 'boss' || kind === 'legend' ? 50 : 34) / Math.max(bounds.width, bounds.height)) : 1)
export const personScale = id => (id === 'farm_kid' ? .82 : .95)
