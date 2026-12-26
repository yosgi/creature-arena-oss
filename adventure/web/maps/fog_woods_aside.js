// Where a scene shows somebody to one player only, set by the story's pictures (fog_art.js). It stands alone so that the
// terrain worker, which loads this map's modules, does not load the story and its texts with them.
export const aside = { spot: () => null }
