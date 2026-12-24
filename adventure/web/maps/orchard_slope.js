// Orchard Slope: what only this map has. index.js explains the parts.
export default {
  critters: ({ family, still, perch, appleThief }) => [appleThief(40, 4), appleThief(43, 8), perch('strawcaw', 24, 10, 19, -33, .55), still('teddiursa', 40, 42.4, { scale: .7 }), family('ledyba', [[50, 9], [57, 9]], [.55, .42])],
}
