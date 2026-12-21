// 剧情配乐与剧情音效的「接线表」：哪些剧情时刻换哪种情绪配乐、哪些服务端消息放哪种音效。
// 这里只做判断（纯函数 + 一点点跨包状态），声音本身都在 audio.js 里合成。
//  - STORY_TRIGGERS：声明式表。每行用真实存在的 ID 匹配（对话 / 剧情点 / 道馆 / 首领的 spot ID、区域 ID、
//    章节标记、天气、昼夜），给出 mood（情绪配乐，audio.js 的 MOODS）或 music（换区域变体，原 chapterMusic）。
//    从上往下第一行命中的生效；具体 ID 在前，按 spot 种类的兜底在后。
//  - storyScene()：game.js 每个野外包调一次，在原来的场景上加 story（情绪），选初始伙伴和拿徽章的结算也在这里。
//    防闪烁（对话框开开关关）由 audio.js 的 createStoryDirector 做滞回，这里只报「现在想要什么」。
//  - fightSting()：从野外进入首领 / 道馆 / 传说战时，返回一段开场短音（bossIntro / legendIntro）。
//  - noticeCue() / talkVoice() / fieldSfx()：把服务端的提示文字、说话人、走路状态映射到音效。
// 测试：test_story_audio.py 会把这张表和 journey.SPOTS / regions / 章节代码逐项核对，ID 写错会直接失败。

// 有海浪声的海边区域（regions.py 里 coast=True 的野外）。
export const COAST_ZONES = ['rocky_shore', 'tide_town', 'white_sand', 'shipwreck_bay', 'fog_harbor']

// when 的字段：
//   scene   state.scene.kind（'field' | 'pick' | 'wildResult'）；没写时默认只在野外（含室内）匹配
//   point   当前打开的剧情点 / 对话（trip.point.id）
//   kind    当前剧情点的 spot 种类（gym / boss / legend / elite / story …）
//   region  玩家所在区域 ID（regions.REGION_IDS）
//   sky     天气；night 昼夜（true 只在夜里，false 只在白天）
//   flag    [trip 里的路径, 值]；值写 true 表示「为真即可」
//   badge   结算里拿到了徽章
// chapter 只是给人看的分组：0 = 家乡（潮汐镇、风车草原、牧场、星落湖），1–5 = 第一至第五章。
export const STORY_TRIGGERS = [
  // ---- 开场与初始伙伴 ----
  { id: 'starter', chapter: 0, when: { scene: 'pick' }, mood: 'rival', note: '选初始伙伴：两人约好在顶峰见的伙伴主题' },
  { id: 'badge', chapter: 0, when: { scene: 'wildResult', badge: true }, mood: 'celebrate', note: '道馆结算拿到徽章' },
  { id: 'opening', chapter: 0, when: { point: ['tide_opening'] }, mood: 'rival', note: '出发的早晨' },
  // ---- 家乡：潮汐镇《等待归来的电龙》 ----
  { id: 'tide_reveal', chapter: 0, when: { point: ['tide_reveal'] }, mood: 'sad', note: '海音：电龙的训练家出海未归' },
  { id: 'lamplight_night', chapter: 0, when: { point: ['lamplight'], night: true }, mood: 'night', note: '夜里陪电龙坐一会儿' },
  { id: 'lamplight', chapter: 0, when: { point: ['lamplight'] }, mood: 'sad', note: '灯塔下望海的电龙' },
  { id: 'tide_outcome', chapter: 0, when: { point: ['tide_outcome'] }, mood: 'rival', note: '送不送面包之后两人的交流' },
  { id: 'tide_departure', chapter: 0, when: { point: ['tide_departure'] }, mood: 'heroic', note: '离开潮汐镇，向风车草原出发' },
  // ---- 家乡：风车草原 / 牧场 / 星落湖 ----
  { id: 'road_snorlax', chapter: 0, when: { point: ['road', 'flute'] }, mood: 'mystery', note: '挡路的卡比兽和磨坊外的竹笛' },
  { id: 'meadow_result', chapter: 0, when: { point: ['meadow_result'] }, mood: 'celebrate', note: '通往牧场的路开了' },
  { id: 'ranch_fraud', chapter: 0, when: { point: ['ranch_fraud', 'ranch_evidence'] }, mood: 'mystery', note: '假牧羊人阿响与羊铃的纸条' },
  { id: 'ranch_return', chapter: 0, when: { point: ['ranch_return'] }, mood: 'celebrate', note: '小羊回家' },
  { id: 'lake_first', chapter: 0, when: { point: ['lake_first', 'suicune'] }, mood: 'legend', note: '水君踏着湖面出现 / 湖心再战' },
  { id: 'lake_aftermath', chapter: 0, when: { point: ['lake_aftermath'] }, mood: 'sad', note: '一招都接不住，水君退回湖心' },
  { id: 'lake_net', chapter: 0, when: { point: ['lake_net'] }, mood: 'tense', note: '黑衣人和被网缠住的拉普拉斯' },
  { id: 'lake_rescue', chapter: 0, when: { point: ['lake_rescue', 'lake_welcome'] }, mood: 'rival', note: '解开渔网，拉普拉斯愿意同行' },
  { id: 'old_mysteries', chapter: 0, when: { point: ['school', 'desk', 'photo', 'village', 'well', 'flowers'] }, mood: 'mystery', note: '旧校舍的笑声、没有影子的村庄' },
  { id: 'bay_shadow', chapter: 0, when: { point: ['bay'] }, mood: 'tense', note: '断桅下的黑影' },
  // ---- 第一章《第一次离开家》 ----
  { id: 'ch1_lost', chapter: 1, when: { point: ['lost_pup', 'xiaoman'] }, mood: 'sad', note: '原地绕圈的小伙伴、找伙伴的小满' },
  { id: 'ch1_prints', chapter: 1, when: { point: ['lost_prints0', 'lost_prints1'] }, mood: 'mystery', note: '小小的脚印' },
  { id: 'ch1_hatch', chapter: 1, when: { point: ['hatch_nest'] }, mood: 'celebrate', note: '第一次见证孵化' },
  { id: 'ch1_bench', chapter: 1, when: { point: ['station_bench'] }, mood: 'rival', note: '站台长椅约劲敌战' },
  { id: 'ch1_escort', chapter: 1, when: { flag: ['escort.0', 'mapleling'] }, mood: 'rival', note: '带走失的小枫回帐篷（任务状态，整段路都放）' },
  // ---- 第二章《被遗弃的伙伴》 ----
  { id: 'ch2_bench_night', chapter: 2, when: { point: ['platform_bench'], night: true }, mood: 'night', note: '夜里陪栗子看末班车' },
  { id: 'ch2_waiting', chapter: 2, when: { point: ['chestnut', 'platform_bench', 'ahe_mother', 'letter_pile'] }, mood: 'sad', note: '等车的站台猫、阿禾的最后一封信' },
  { id: 'ch2_letters', chapter: 2, when: { point: ['old_mailbox', 'ticket_window'] }, mood: 'mystery', note: '旧报箱和售票窗口查地址' },
  { id: 'ch2_morning', chapter: 2, when: { point: ['chestnut_morning'] }, mood: 'rival', note: '早晨跟上来的栗子' },
  { id: 'ch2_hound', chapter: 2, when: { point: ['hound'] }, mood: 'tense', note: '末班车前的巷尾犬' },
  // ---- 第三章《我们开始不一样了》 ----
  { id: 'ch3_reluctant', chapter: 3, when: { point: ['reluctant', 'heart_talk'] }, mood: 'sad', note: '不肯比赛的陶俑兵、古树下的两张折凳' },
  { id: 'ch3_rival', chapter: 3, when: { point: ['rival2'] }, mood: 'rival', note: '根桥上的第二次劲敌战' },
  { id: 'ch3_glyphs', chapter: 3, when: { point: ['buoy', 'glyph0', 'glyph1', 'glyph2'] }, mood: 'mystery', note: '半埋的浮标、石环碑文' },
  { id: 'ch3_stele', chapter: 3, when: { point: ['stele'] }, mood: 'legend', note: '沉睡的碑王' },
  // ---- 第四章《没有训练家的城市》 ----
  { id: 'ch4_chase', chapter: 4, when: { flag: ['chapter4.hold', 'chasing'] }, mood: 'tense', note: '托球日：追跑进雾林的初始伙伴（任务状态）' },
  { id: 'ch4_chase_marks', chapter: 4, when: { point: ['chase_a0', 'chase_a1', 'chase_b0', 'chase_b1'] }, mood: 'tense', note: '熟悉的小脚印' },
  { id: 'ch4_roster', chapter: 4, when: { point: ['roster'] }, mood: 'sad', note: '认不出训练家的伙伴名册' },
  { id: 'ch4_fog', chapter: 4, when: { point: ['hall_keeper', 'ashore', 'faceless0', 'faceless1', 'faceless2', 'gear0', 'gear1'] }, mood: 'mystery', note: '栖婆婆、阿岸、雾里的小小身影、旧齿轮' },
  { id: 'ch4_swarm', chapter: 4, when: { point: ['fog_swarm', 'wujian'] }, mood: 'heroic', note: '初始伙伴主动出战 / 馆主雾见' },
  // ---- 第五章《分头行动》 ----
  { id: 'ch5_lab_incident', chapter: 5, when: { flag: ['chapter5.incident', true], region: ['lab_yard', 'room.lab_main', 'room.lab_archive'] }, music: { family: 'cave', variant: 'bare' }, note: '基地出事以后研究所一带的极简配乐（原 chapterMusic）' },
  { id: 'ch5_gorge_storm', chapter: 5, when: { region: ['thunder_gorge'], sky: '雷雨' }, music: { family: 'mountain', variant: 'thunderstorm' }, note: '雷鸣峡谷下雷雨（原 chapterMusic）' },
  { id: 'ch5_camp', chapter: 5, when: { point: ['xm_camp'] }, mood: 'rival', note: '归巢会的峡谷营地' },
  { id: 'ch5_a_line', chapter: 5, when: { point: ['a_nest', 'a_ring', 'a_tag'] }, mood: 'mystery', note: 'A 线：岩架鸟巢、旧纸、笼牌' },
  { id: 'ch5_b_line', chapter: 5, when: { point: ['b_seal', 'b_memo', 'b_log', 'fusebox'] }, mood: 'tense', note: 'B 线：封条、抽屉、档案柜、总闸柜' },
  { id: 'ch5_rival', chapter: 5, when: { point: ['rival3'] }, mood: 'rival', note: '断崖铁索桥的第三次劲敌战' },
  { id: 'ch5_lan', chapter: 5, when: { point: ['lan'] }, mood: 'heroic', note: '馆主岚' },
  // ---- 按种类兜底 ----
  { id: 'kind_gym', chapter: 0, when: { kind: ['gym'] }, mood: 'heroic', note: '道馆面板：大战之前' },
  { id: 'kind_legend', chapter: 0, when: { kind: ['legend'] }, mood: 'legend', note: '传说伙伴' },
  { id: 'kind_boss', chapter: 0, when: { kind: ['boss', 'gym_staff'] }, mood: 'tense', note: '首领 / 拦路的对手' },
  { id: 'kind_elite', chapter: 0, when: { kind: ['elite'] }, mood: 'mystery', note: '追踪隐秘足迹' },
]

// 首领 / 道馆开场短音：spot ID → 章节（决定调性和动机）。传说战另放 legendIntro。
export const BOSS_STINGS = {
  tide: 0, wind: 0, tide_rematch: 0, wind_rematch: 0, road: 0, bay: 0, school: 0, bridge: 0, village: 0, ranch_fraud: 0, lake_net: 0,
  maple: 1, hollow: 1,
  afeng: 2, tower_owl: 2, switchyard: 2, hound: 2,
  sandstone: 3, deepwood: 3, stele: 3,
  fog_gym: 4, clocktower: 4, fog_swarm: 4,
  canyon_gym: 5, no07: 5,
}
export const LEGEND_STINGS = ['lake_first', 'suicune', 'raikou', 'entei', 'mew', 'ho-oh', 'elderheart', 'thundrel']

// 取 trip 里的路径，比如 'chapter4.hold'、'escort.0'
function dig(obj, path) {
  let v = obj
  for (const k of path.split('.')) { if (v == null) return undefined; v = v[k] }
  return v
}

// 一行是否命中。ctx：{ scene, point, kind, region, sky, night, trip, badge }
export function matches(when, ctx) {
  const scene = ctx.scene || 'field'
  if ((when.scene || 'field') !== scene) return false
  if (when.point && !when.point.includes(ctx.point)) return false
  if (when.kind && !when.kind.includes(ctx.kind)) return false
  if (when.region && !when.region.includes(ctx.region)) return false
  if (when.sky && when.sky !== ctx.sky) return false
  if (when.night != null && when.night !== !!ctx.night) return false
  if (when.badge && !ctx.badge) return false
  if (when.flag) {
    const v = dig(ctx.trip || {}, when.flag[0])
    if (when.flag[1] === true ? !v : v !== when.flag[1]) return false
  }
  return true
}

// 情绪配乐：返回第一行命中的 { mood, id }，没有则 null。
export function resolveStory(ctx) {
  for (const row of STORY_TRIGGERS) if (row.mood && matches(row.when, ctx)) return { mood: row.mood, id: row.id }
  return null
}

// 区域变体（原 chapterMusic 的泛化）：命中 music 行就换变体，否则原样返回 music。
export function variantFor(music, ctx) {
  for (const row of STORY_TRIGGERS) if (row.music && matches(row.when, ctx)) return { ...row.music }
  return music
}

const isNight = minutes => Math.abs((minutes ?? 720) / 60 - 12) > 5

// 跨包记住上一次在野外看到的剧情点和地点，用来判断「刚从道馆面板进了战斗」。
const memo = { spots: null, point: null, at: 0, fight: '' }
const clock = () => (globalThis.performance ? performance.now() : Date.now())

/**
 * storyScene(scene, state, me, regionIds) → 加了 story / coast 的场景（或原样）。
 *  scene 是 game.js fieldScene() 的结果（可能是 null）；选初始伙伴时 scene 为 null，这里换成程序化的伙伴主题。
 */
export function storyScene(scene, state, me, regionIds = [], now = clock()) {
  const kind = state?.scene?.kind
  if (kind === 'pick') {
    const hit = resolveStory({ scene: 'pick' })
    return hit ? { mode: 'title', story: hit.mood, storyId: hit.id } : scene
  }
  if (!scene) return scene
  if (kind === 'wildResult') {
    const hit = resolveStory({ scene: 'wildResult', badge: !!state.scene.badge })
    return hit ? { ...scene, story: hit.mood, storyId: hit.id } : scene
  }
  if (kind !== 'field') return scene
  memo.fight = '' // 回到野外：下一场战斗可以再响开场音
  const s = state.scene, trip = s.trip
  const region = state.players?.[me]?.region
  const regionId = regionIds[region]
  const point = trip?.point
  const spot = point && trip.spots?.find(x => x.id === point.id)
  if (trip && point) { memo.spots = trip.spots || null; memo.point = point.id; memo.at = now }
  const ctx = { scene: 'field', point: point?.id, kind: spot?.kind, region: regionId, sky: trip?.sky, night: isNight(s.minutes), trip }
  const hit = resolveStory(ctx)
  const out = { ...scene }
  if (COAST_ZONES.includes(regionId)) out.coast = true
  if (hit) { out.story = hit.mood; out.storyId = hit.id }
  return out
}

/**
 * fightSting(state, now) → { cue, chapter, kind } | null
 * 进入战斗的那一包调用。只有刚在野外看到过剧情点（10 秒内），且战斗的 trial 名字对得上那片区域的
 * 首领 / 道馆 / 传说 spot 时才返回；同一场战斗只返回一次，重连回到战斗里不会再响。
 */
export function fightSting(state, now = clock()) {
  const s = state?.scene
  if (!s || s.kind !== 'wildFight') { memo.fight = ''; return null }
  const key = (s.trial || '') + '|' + (s.key || '')
  if (memo.fight === key) return null
  memo.fight = key
  if (!s.trial || !memo.spots || now - memo.at > 10000) return null
  const spot = memo.spots.find(x => x.name === s.trial) || memo.spots.find(x => x.id === memo.point && x.form === s.key)
  if (!spot) return null
  if (LEGEND_STINGS.includes(spot.id)) return { cue: 'legendIntro', chapter: 0, kind: 'legend' }
  if (Object.hasOwn(BOSS_STINGS, spot.id)) return { cue: 'bossIntro', chapter: BOSS_STINGS[spot.id], kind: spot.kind === 'gym' ? 'gym' : 'boss' }
  return null
}
export function _resetMemo() { memo.spots = null; memo.point = null; memo.at = 0; memo.fight = '' }

// 服务端提示文字 → 音效。顺序即优先级；都没命中放原来的 notice。
export const NOTICE_CUES = [
  [/委托已开启|接受.*委托/, 'questAccept'],
  [/迷路的伙伴回家了|最后一封信读完了|拆穿了|退回 \d+ 金币|小羊回家/, 'questComplete'],
  [/^天亮了|镇上的灯亮了/, 'heal'],
  [/衣柜 \+|获得时装|收进了纪念册|已加入队伍或寄放/, 'keyItem'],
  [/找到了|精灵球 \+|地图上多了一条路|折给了你/, 'itemGet'],
  [/扑了过来|走了过来，准备挑战你/, 'encounter'],
  [/跑进了草丛/, 'getUp'],
  [/树叶沙沙响/, 'treeShake'],
  [/石头下有|石缝里/, 'rockSearch'],
  [/水下闪过|扑通一声跳回水里/, 'splash'],
  [/沙沙|什么也没/, 'rustle'],
]
export function noticeCue(text) {
  const t = String(text || '')
  for (const [re, cue] of NOTICE_CUES) if (re.test(t)) return cue
  return 'notice'
}

// 对话逐句的提示音按说话人分三种：旁白（轻）、伙伴（啾啾的滑音）、人（方波哔哔）。
// names 是伙伴名（map.names / map.forms 的值）；剧情里会说话的伙伴名单另外列上，免得还没加载图鉴时认错。
const CREATURE_SPEAKERS = ['电龙', '水君', '拉普拉斯', '卡比兽', '栗子', '小枫', '咩利羊', '小卷']
export function talkVoice(speaker, names) {
  if (!speaker || speaker === '旁白') return 'narrator'
  if (CREATURE_SPEAKERS.includes(speaker)) return 'creature'
  if (names) for (const k in names) if (names[k] === speaker) return 'creature'
  return 'person'
}

// 走路音效：脚步（按地面）、撞墙（按住方向却没挪动）。状态放在模块里，每包调一次，不分配新对象。
// 地图字符：'.' 草地、',' 沙土、'=' 道路石板、'+' 木桥；室内是木地板。
const steps = { x: 0, y: 0, t: -1e9, moving: false, stuckSince: -1, bumpAt: -1e9, region: -1 }
export function surfaceFor(ch, indoor) {
  if (indoor) return 'wood'
  return ch === '+' ? 'bridge' : ch === '=' ? 'stone' : ch === ',' ? 'sand' : 'grass'
}
// 任务完成：trip.story 里多了一条剧情步骤（journey.STEPS 的 bay / school / … 解开），
// 或同一区域里某个 story 种类的剧情点从未完成变成完成。刚连上 / 换区域时只记基线，不响。
const quests = { steps: -1, done: new Set(), region: -1, seen: null }
export function questSfx(trip, region, beep) {
  if (!trip) return ''
  const n = trip.story ? Object.keys(trip.story).length : 0
  let fire = quests.steps >= 0 && n > quests.steps
  quests.steps = n
  const fresh = region !== quests.region
  quests.region = region
  for (const s of trip.spots || []) {
    if (s.kind !== 'story') continue
    if (s.done) {
      if (!fresh && !quests.done.has(s.id) && quests.seen?.has(s.id)) fire = true
      quests.done.add(s.id)
    } else quests.done.delete(s.id)
  }
  quests.seen = new Set((trip.spots || []).map(s => s.id))
  if (fire) { beep('questComplete'); return 'questComplete' }
  return ''
}
export function _resetSfx() { quests.steps = -1; quests.done.clear(); quests.region = -1; quests.seen = null; steps.region = -1; steps.t = -1e9; steps.bumpAt = -1e9 }

/**
 * fieldSfx(p, a, rows, tile, indoor, beep, now) → 本次放了哪个音效（'step' / 'bump' / 'questComplete' / ''），给测试看。
 *  p：自己的玩家（pos、moving、sneak、region）；a：state.scene；rows：地图行；beep：field.js 的 beep(cue, sec, delay, opts)。
 */
export function fieldSfx(p, a, rows, tile, indoor, beep, now = clock()) {
  if (!p || !p.pos) return ''
  const quest = questSfx(a?.trip, p.region, beep)
  const [x, y] = p.pos
  if (p.region !== steps.region) { steps.region = p.region; steps.x = x; steps.y = y; steps.stuckSince = -1; return '' }
  const moved = Math.hypot(x - steps.x, y - steps.y)
  let out = ''
  if (p.moving && moved < 0.5) {
    // 按着方向但位置没动：撞到墙。持续 250 ms 才算，之后最多 0.7 秒响一次。
    if (steps.stuckSince < 0) steps.stuckSince = now
    else if (now - steps.stuckSince > 250 && now - steps.bumpAt > 700) { steps.bumpAt = now; out = 'bump'; beep('bump') }
  } else steps.stuckSince = -1
  if (p.moving && moved >= 0.5 && !p.sneak && now - steps.t > 300 && moved < 200) {
    const ch = rows?.[Math.floor(y / tile)]?.[Math.floor(x / tile)]
    steps.t = now
    out = 'step'
    beep('step', 0, 0, { surface: surfaceFor(ch, indoor), volume: 0.7 })
  }
  steps.x = x; steps.y = y
  return out || quest
}
