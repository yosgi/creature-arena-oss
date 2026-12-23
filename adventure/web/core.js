// 同屏主机画面（core.js）：couch.html 一页一块世界画布，放在两个座位页（iframe）后面，一个 rAF 里画两人的镜头。
// 座位页只管连线、状态、菜单、HUD、提示、声音和对战；野外由这里按各自座位的状态画（服务端按座位裁剪，镜头 i 用座位 i 的状态）。
// 区域数据、精灵、fx 画质、画布变换都归本页；不引入 field.js（界面）。couch.js 每帧调 render，?core=0 时不加载本模块。
import * as art from './art.js'
import * as world from './world.js'
import { sync as syncLine } from './fishing.js'
import * as skills from './skills.js'
import * as north from './north.js'

let zones = 0, ready = false
export async function init() {
  const data = await (await fetch('./info.json')).json()
  zones = data.field?.zones?.length ?? 0
  await art.init(data)
  ready = true
}
export const isReady = () => ready
const indoor = z => z >= zones
// 两人能不能合屏：都由主机画、同一房间不同座位、同一片室外或同一间小屋子
// （小屋子一眼看得全，合成一张放大的，不用左右画两份一样的；大厅和道馆要跟着人走，照旧分屏）。
export function mergeable(a, b) {
  if (!ready || !a?.world || !b?.world || a.code !== b.code || a.me === b.me || a.state.fight || b.state.fight) return false
  const z = a.state.players[a.me].region
  // 城外雾林走散时，双方状态里的对方都是遮住的（region -1）：站在一起也保持分屏。
  return z >= 0 && z === b.state.players[b.me].region && (!indoor(z) || world.wholeRoom(z)) &&
    a.state.players[b.me].region === z && b.state.players[a.me].region === z
}
export const indoorShared = s => indoor(s.state.players[s.me].region)
// 主机插值后的位置（按座位），合屏换边用。
export const positions = () => world.couchPos

// 座位页交来的画面事件（座位页的 world.forward）。me 是座位，z 是那页当前的区域；时间按本页时钟重新盖。
export const events = {
  arrival(me) { world.markArrival(me) },
  marker(me, z, m) { world.setMarker([m[0], m[1], performance.now() / 1000], me, z) },
  // 两个座位页看到同一次投球都会交来，只留一份。
  effect(me, z, seat, event) {
    if (!world.effects.some(f => f.seat === seat && f.event[0] === event[0])) world.addEffect(seat, event, z)
  },
}

// 每个座位要的区域：want 是在等的，entered 是进好的（镜头只在进好的那片才有）。失败 1.8 秒后重试。
const want = new Map(), entered = new Map()
function track(me, z) {
  if (want.get(me) === z) return
  want.set(me, z)
  entered.delete(me)
  world.requestRegion(z, me)
  world.loadArea(z).then(data => {
    if (want.get(me) !== z) return
    world.enterRegion(z, data, me)
    entered.set(me, z)
  }).catch(() => setTimeout(() => { if (want.get(me) === z && !entered.has(me)) want.delete(me) }, 1800))
}
function release(me) {
  if (!want.has(me)) return
  want.delete(me)
  entered.delete(me)
  world.requestRegion(-1, me)
}
// 新状态到了：载野生和伙伴的精灵（同 game.js 收到状态时那一份，图鉴除外），浮漂的本地时钟对一次表。
const seen = new WeakSet()
function arrive(s, me) {
  if (seen.has(s)) return
  seen.add(s)
  const keys = new Set(s.scene.wild.map(m => m[1]))
  for (const p of s.players) if (p) keys.add(p.lead)
  for (const k of world.storyForms(s.scene.trip)) keys.add(k)
  if (s.scene.trip) for (const k of ['dragonite', 'beedrill', 'pikachu', 'machop']) keys.add(k)
  for (const k of north.forms(s.scene.trip)) keys.add(k)
  art.loadWild(keys).catch(() => {})
  const line = s.scene.lines?.[me]
  if (line) syncLine(line)
  // 砍树、碎石、推石的动画按本页记的开始时刻放（skills.draw 只认 update 记过的事件）；声音座位页已经放了，这里不出声（评审 B1）。
  skills.update(s.scene, () => {})
}

const board = document.getElementById('world')
let blank = true, lastAt = 0
// seats：两个座位 [{ss, rect, cam} | null]。ss 是座位页的 seatState()；rect 不给就是整块画布；cam 交给 world.drawView。
// keep：这一帧不画、但区域要留着的座位（对战中的，打完回来不用重进区域）；其余不画的座位放掉区域。
// 返回各座位这一帧交回座位页的 {view, pos, z}（不画的座位是 null；画了但区域还没进好、或主机还没准备好时 view 为 null）。
export function render(seats, keep = []) {
  const now = performance.now(), interval = now - lastAt
  lastAt = now
  const list = []
  // 同一间小屋子合成一张：平时画 1P 那份，2P 用同一个镜头（评审 R5-29）；
  // 1P 刚走进来、那片还没进好，而 2P 已经在屋里：先画 2P 那份，不黑一下（评审 R5-32）。
  const here = v => entered.get(v.ss.me) === v.ss.state.players[v.ss.me].region
  const pair = seats.find(v => v?.shared), first = pair && seats.find(v => v && !v.shared)
  const shown = pair && first && !here(first) && here(pair) ? pair : first
  for (const v of seats) {
    if (!v || !ready) continue
    const { state: s, me, at } = v.ss
    arrive(s, me)
    track(me, s.players[me].region)
    if (!pair || v === shown) list.push({ s, me, at, rect: v.rect, cam: v.cam })
  }
  for (const me of [...want.keys()]) if (!seats.some(v => v?.ss.me === me) && !keep.includes(me)) release(me)
  if (!ready || !list.length) {
    if (!blank) {
      const g = board.getContext('2d')
      g.save(); g.setTransform(1, 0, 0, 1, 0, 0); g.clearRect(0, 0, board.width, board.height); g.restore()
      blank = true
    }
    return seats.map(v => v && { view: null, pos: null, z: -1 })
  }
  blank = false
  art.drawViews(list)
  // 画质按每个镜头平均画了多久自动升降（同 game.js 喂 field.fx.frame）：阈值是按一页一个镜头定的，两个镜头不该提前降（评审 N4）。
  if (interval > 0 && interval < 250 && !document.hidden) world.fx.frame((performance.now() - now) / list.length)
  return seats.map(v => {
    if (!v) return null
    const me = v.ss.me, view = world.viewOf(pair ? shown.ss.me : me)
    return { view: entered.has(me) ? view : null, pos: world.couchPos, z: entered.get(me) ?? -1 }
  })
}
