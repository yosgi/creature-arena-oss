// Moonview Cave: what only this map has. index.js explains the parts.
export default {
  critters: ({ still, pretend }) => [pretend(23, 21), pretend(49, 35), pretend(40, 12), still('sableye', 29, 21, { scale: .65, when: 'night' }), still('teddiursa', 13, 9, { scale: .62 }), still('zubat', 45, 34.4, { scale: .55, when: 'night', nap: false })],
}
