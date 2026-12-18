// node tools/prologue/ceremony_test.mjs：结算清单和进化仪式的纯逻辑（web/ceremony.js）。
import assert from 'node:assert/strict'
import { barSegments, rowLines, pendingEvolutions, seenStore, swapInterval } from './web/ceremony.js'

// 没升级：一段；升级：先走满再从 0 走；升到上限停在满格。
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
// 放生：留在队伍里的直接获得经验，放生后照样可以升级、进化。
assert.deepEqual(rowLines({ old: 'charmander', form: 'charmeleon', gained: 12, fought: false, release: true, levelled: true, level: 5, evolved: true }, name),
  ['小火龙 获得了 12 点经验', '小火龙 升到了 Lv.5！', '咦？小火龙 的样子……'])
assert.deepEqual(pendingEvolutions({ id: 'r1', growth: [{ evolved: true, release: true, form: 'charmeleon' }] }, seenStore(null)).map(r => r.form), ['charmeleon'])

// 每份结算只播一次；存储坏了也不出错。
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

// 交替越来越快。
assert.ok(swapInterval(0) > swapInterval(0.5) && swapInterval(0.5) > swapInterval(1))
assert.equal(swapInterval(2), swapInterval(1))
console.log('ceremony_test ok')
