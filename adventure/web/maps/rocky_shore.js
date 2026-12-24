// Rocky Shore: what only this map has. index.js explains the parts.
export default {
  critters: ({ crab, still }) => [still('seel', 24.3, 41.6, { scale: .8, dy: -2 }), still('seel', 25.6, 42, { scale: .56, dy: -4 }), still('dewgong', 26.4, 41.6, { scale: .72, dy: 0 }), crab(8, 30), crab(45, 34), crab(40, 37), still('staryu', 43.4, 33.3, { scale: .42, nap: false, bob: .4 }), still('shellder', 4.6, 28.2, { scale: .45, bob: .4 }), still('wooper', 46.4, 35.2, { scale: .5, bob: .5 })],
}
