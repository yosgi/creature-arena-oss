// Evergreen Wood: what only this map has. index.js explains the parts.
export default {
  critters: ({ family, still, flock, oddishRing }) => [flock('pidgey', 28, 19, 5), oddishRing(8, 8), family('caterpie', [[5, 43], [16, 44], [10, 41]], [.5, .5, .5, .5, .5], { speed: 8, gap: 13 }), family('butterfree', [[24, 15], [31, 19], [27, 21]], [.55, .5], { speed: 20, gap: 22 }), still('heracross', 45, 40, { when: 'night', scale: .7 })],
}
