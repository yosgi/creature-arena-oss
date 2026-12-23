// Pure logic of the growth list and the evolution screen (web/ceremony.js). Run: node
// adventure/tests/ceremony_test.mjs
import assert from 'node:assert/strict'
import { barSegments, rowLines, pendingEvolutions, seenStore, swapInterval } from '../web/ceremony.js'

// No level gained: one segment. Level gained: fill up, then start from 0. At the cap the bar stays
// full.
assert.deepEqual(barSegments([10, 0, 20, 15, 0, 20], false), [{ from: 0.5, to: 0.75 }])
assert.deepEqual(barSegments([15, 0, 20, 25, 20, 40], true), [{ from: 0.75, to: 1 }, { from: 0, to: 0.25 }])
assert.deepEqual(barSegments([90, 80, 100, 100, 100, null], true), [{ from: 0.5, to: 1 }, { from: 0, to: 1 }])
assert.deepEqual(barSegments([100, 100, null, 100, 100, null], false), [{ from: 1, to: 1 }])

const name = k => ({ charmander: '小火龙', charmeleon: '火恐龙', squirtle: '杰尼龟' })[k] || k
assert.deepEqual(rowLines({ old: 'charmander', form: 'charmeleon', gained: 30, fought: true, levelled: true, level: 5, evolved: true }, name),
  ['小火龙 获得了 30 点经验', '小火龙 升到了 Lv.5！', '咦？小火龙 的样子……'])
assert.deepEqual(rowLines({ old: 'squirtle', form: 'squirtle', gained: 9, fought: false, levelled: false, evolved: false }, name),
  ['杰尼龟 跟队获得了 9 点经验'])
assert.deepEqual(rowLines({ old: 'squirtle', form: 'squirtle', gained: 0, capped: true }, name), ['杰尼龟 已到等级上限，没有获得经验'])
// Team members also evolve after a release: the box uses the same list of pending evolutions.
assert.deepEqual(pendingEvolutions({ id: 'r1', growth: [{ evolved: true, form: 'charmeleon' }] }, seenStore(null)).map(r => r.form), ['charmeleon'])

// Each result plays only once, and broken storage causes no error.
const box = new Map()
const storage = { getItem: k => box.get(k) ?? null, setItem: (k, v) => box.set(k, v) }
const seen = seenStore(storage)
const result = { id: 'a1', growth: [{ evolved: true, form: 'x' }, { evolved: false }, { evolved: true, form: 'y' }] }
assert.deepEqual(pendingEvolutions(result, seen).map(r => r.form), ['x', 'y'])
seen.add('a1')
assert.deepEqual(pendingEvolutions(result, seen), [])
assert.ok(seenStore(storage).has('a1'), 'survives a reload')
assert.deepEqual(pendingEvolutions({ growth: result.growth }, seen), [], 'no id, no ceremony')
box.set('prologue.ceremonies', '{bad')
assert.equal(seenStore(storage).has('a1'), false)
assert.equal(seenStore(null).has('a1'), false)

// The alternation speeds up.
assert.ok(swapInterval(0) > swapInterval(0.5) && swapInterval(0.5) > swapInterval(1))
assert.equal(swapInterval(2), swapInterval(1))
console.log('ceremony_test ok')
