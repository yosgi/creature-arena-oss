// White Sand: what only this map has. index.js explains the parts.
export default {
  critters: ({ crab, still, tailFisher, starryShore }) => [crab(23, 34), crab(11, 31), crab(34, 37), crab(46, 35), tailFisher(31, 38), starryShore([[34, 38], [37, 37], [35, 39], [13, 36], [45, 36]]),
    still('psyduck', 16, 9, { bob: 1, scale: .74 }), still('psyduck', 18, 9.6, { bob: 1.2, scale: .5 }), still('psyduck', 17, 10.3, { bob: 1.3, scale: .5 }), still('shellder', 49, 6, { scale: .6 })],
}
