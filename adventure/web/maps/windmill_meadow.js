// Windmill Meadow: what only this map has. index.js explains the parts.
export default {
  critters: ({ family, still, drift }) => [drift(['skiploom', 'hoppip', 'hoppip', 'hoppip', 'jumpluff'], 15, 15), still('poliwag', 10, 38, { bob: 1, scale: .6 }), still('poliwag', 12, 39, { bob: 1.2, scale: .45 }), still('poliwag', 9.6, 39, { bob: 1.1, scale: .45 }), family('ledyba', [[8, 26], [19, 26]], [.6, .45, .45]), family('mareep', [[54, 40], [57, 37], [50, 41]], [.75, .52])],
}
