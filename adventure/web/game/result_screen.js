// Result of a battle: verdict, rewards, experience bars and evolutions.
import { language, SOURCE, tr } from '../i18n.js'
import { revealPopupElement } from '../popup.js'
import * as field from '../field.js'
import * as art from '../art.js'
import * as ceremony from '../ceremony.js'
import { storePrefix, ui, $, reducedMotion } from './page.js'
import { state, ok } from './session.js'
import { beep } from './sound.js'
import { toast, btn, on, panel } from './panels.js'
import { badgePicture } from '../town_props.js'

// Plays the evolutions of this result not seen yet, on the result screen and after a release from
// the box.
export function evolutions(result) {
  const queue = ceremony.pendingEvolutions(result, ceremoniesSeen)
  if (!queue.length) return Promise.resolve()
  ceremoniesSeen.add(result.id)
  return ceremony.playAll(queue, { name: field.formName, reduced: reducedMotion(), beep,
    paint: (c, k) => field.showPortrait(c, k, art.portrait), load: keys => art.loadWild(keys) })
}
function growthRows(a) {
  // Older servers send no growth: build the leader's row from before / after.
  if (a.growth) return a.growth
  if (!a.before || a.result === 'loss') return []
  const b = a.before, f = a.after
  return [{ slot: 0, old: b.form, form: f.form, prior: b.level, level: f.level, gained: a.gained, fought: true, lead: true,
    levelled: f.level > b.level, evolved: f.form !== b.form, capped: f.next == null,
    bar: [b.xp, b.floor ?? b.xp, b.next, f.xp, f.floor ?? f.xp, f.next] }]
}
// One line after another, as read out by a screen reader.
const sentences = rows => language === SOURCE ? rows.map((row, i) => i < rows.length - 1 && !/[。！？…]$/.test(row) ? row + '。' : row).join('')
  : rows.map(row => /[.!?…]$/.test(row) ? row : row + '.').join(' ')
function growthRow(r, i) {
  const name = field.formName(r.old)
  const tag = r.fought ? '<em class="role fought">' + tr('上场') + '</em>' : '<em class="role bench">' + tr('跟队') + '</em>'
  const level = r.levelled ? '<span class="lvUp">Lv.' + r.prior + ' → <b>' + r.level + '</b></span>' : '<span>Lv.' + r.level + '</span>'
  const gain = r.gained > 0 ? '+' + r.gained + ' EXP' : r.capped ? tr('已到上限') : '+0 EXP'
  return '<li class="gainRow' + (r.lead ? ' lead' : '') + '" id="gain' + i +
    '"><canvas width="48" height="48"></canvas><div class="gainBody"><div class="gainHead"><strong>' + name + '</strong>' + tag + level +
    '<b class="gainXp">' + gain + '</b></div><div class="xpBar" role="progressbar" aria-label="' + tr('{name}的经验', { name }) +
    '" aria-valuemin="0" aria-valuemax="100"><i></i></div><small class="gainLine" aria-live="polite"></small><span class="gainAnnouncement" aria-live="polite"></span></div></li>'
}
const ceremoniesSeen = ceremony.seenStore((() => { try { return sessionStorage } catch { return null } })(), storePrefix + 'prologue.ceremonies')
const resultsAnimated = new Set()
let resultRun = null
// Milliseconds before "continue" reacts.
const RESULT_HOLD = 500
// The friend may ask for the next battle while the result is still open.
export function resultAsked({asked}) {
  const line=ui.querySelector('.battle-result .asked')
  if (!line) return
  if (asked && line.hidden) beep('notice')
  line.hidden=!asked
  line.textContent=asked||''
}
export function wildResult(a) {
  const {result}=a
  const caught=a.eliteCapture||(result==='caught'?a:null)
  const name=field.formName(a.key)
  const titles={victory:tr('击败了{name}', { name }), caught:tr('收服了{name}', { name }), loss:tr('败给了{name}', { name }), draw:tr('对手是{name}', { name }),
    error:tr('战斗连接中断'), repelled:tr('击退了{name}', { name })}
  const title=a.heading||titles[result]
  // A large banner tells the result first, since bosses without a badge (elites, legends, staff,
  // rematches) otherwise look the same whether won or lost.
  const verdict={victory:[tr('胜利！'),'★'],caught:[tr('收服成功！'),'★'],loss:[tr('落败'),'✕'],draw:[tr('平手'),'＝'],repelled:[tr('击退！'),'≈']}[result]
  // On a day when something sad has happened a victory is said in small letters, without gold or stars.
  const plain=!!state?.quiet && result==='victory'
  if (plain) verdict[0]=tr('打赢了')
  const badge=a.badge
  const loot=[a.coins?tr('金币 +{coins}', { coins: a.coins }):'',a.refill?tr('补给 +1 球'):'',a.coins && a.wallet!=null?tr('余额 {wallet} 金币', { wallet: a.wallet }):''].filter(Boolean).join('　')
  const rows=growthRows(a)
  const key=a.id||JSON.stringify([a.key,a.before?.xp,a.after?.xp,result])
  const pending=()=>ceremony.pendingEvolutions({id:key,growth:rows},ceremoniesSeen)
  // The same result drawn again (reconnect, new rev): show it without replaying the experience
  // bars.
  if (resultRun) { if (resultRun.key===key) resultsAnimated.add(key); resultRun.cancel() }
  panel((verdict?'<div class="verdict'+(resultsAnimated.has(key)?' still':'')+(plain?' plain':'')+'" data-result="'+result+'">'+[plain?'':verdict[1],verdict[0],plain?'':verdict[1]].map((v,n)=>n===1?'<strong>'+v+'</strong>':v&&'<i aria-hidden="true">'+v+'</i>').join('')+'</div>':'')+'<h3></h3>'+
    (badge?'<section class="badge-award" aria-label="' + tr('获得徽章') + '"><i aria-hidden="true">◆</i><span>' + tr('获得徽章') + '</span><strong></strong></section>':'')+
    (caught?'<div class="newCatch"><canvas width="48" height="48" id="caughtIcon"></canvas>'+
      (a.eliteCapture?tr('已收服')+' · ':'')+'Lv.'+caught.level+'　'+(caught.boxed?tr('队伍已满，已自动送入电脑箱'):tr('加入队伍'))+'</div>':'')+
    (result==='victory' && a.down?'<p class="downHint">' + (a.afloat?tr('{name}没力气了，浮在水面上。点「继续探索」后 {down} 秒内投球，比平时好抓得多。', { name, down: a.down }):
      tr('{name}趴在地上了。点「继续探索」后 {down} 秒内投球，比平时好抓得多。', { name, down: a.down })) + '</p>':'')+
    (a.braved||[]).map(([old,now])=>'<p class="braved">'+tr('{who}在战斗中进化成了{mon}！', { who: field.formName(old), mon: field.formName(now) })+'</p>').join('')+
    (rows.length?'<ol class="gainList">'+rows.map(growthRow).join('')+'</ol>':'')+
    '<p class="capHint asked" hidden></p>'+
    (a.rule?'<p class="shareRule">'+a.rule+'</p>':'')+
    (a.capHint?'<p class="capHint">'+a.capHint+'</p>':'')+
    (a.advice?'<p class="capHint">'+a.advice+'</p>':'')+
    (a.coinsLost!=null?'<p class="gymLoss">' + tr('落败扣款') + ' <strong>' + tr('−{coinsLost} 金币', { coinsLost: a.coinsLost }) + '</strong></p>':'')+
    (loot?'<small class="wallet">'+loot+'</small>':'')+btn('ok',tr('继续探索'),'gold'),'battle-result')
  ui.querySelector('.battle-result h3').textContent=title
  resultAsked(a)
  if (badge) {
    ui.querySelector('.badge-award strong').textContent=badge
    const id=['浪花徽章','风铃徽章','枫叶徽章'].find(id=>badge===id || badge===tr(id)) // i18n: skip
    if (id) {
      const mark=ui.querySelector('.badge-award i')
      mark.classList.add('drawn')
      mark.replaceChildren(badgePicture(id).image)
    }
  }
  const lines=rows.map(r=>ceremony.rowLines(r,field.formName))
  function icons() {
    if (state?.scene.kind!=='wildResult') return
    // Show the old form until the evolution has played, for suspense.
    const waiting=pending().length>0
    rows.forEach((r,i)=>{ const c=$('gain'+i)?.querySelector('canvas'); if (c) field.showPortrait(c,r.evolved && waiting?r.old:r.form,art.portrait) })
    if ($('caughtIcon')) field.showPortrait($('caughtIcon'),a.key,art.portrait)
  }
  function settle(i) {
    const li=$('gain'+i), r=rows[i]
    if (!li) return
    const segs=ceremony.barSegments(r.bar,r.levelled)
    li.querySelector('.xpBar i').style.width=(segs[segs.length-1].to*100)+'%'
    li.querySelector('.xpBar').setAttribute('aria-valuenow',Math.round(segs[segs.length-1].to*100))
    li.querySelector('.gainLine').textContent=r.evolved?tr('即将进化！'):r.levelled?tr('等级提升！'):''
    li.querySelector('.gainAnnouncement').textContent=sentences(lines[i])
    li.classList.add('done')
    if (r.levelled) li.classList.add('levelled')
    if (r.evolved) li.classList.add('evolving')
  }
  function finishAll() {
    if (resultRun?.key===key) resultRun.cancel()
    rows.forEach((_,i)=>settle(i))
    resultsAnimated.add(key)
    label()
    icons()
  }
  function label() {
    if (!$('ok')) return
    const animating=resultRun?.key===key
    $('ok').textContent=animating?tr('快进 ›'):pending().length?tr('继续 ›'):tr('继续探索')
  }
  icons()
  art.loadWild([a.key,...rows.flatMap(r=>[r.old,r.form])]).then(icons).catch(()=>toast(tr('伙伴图像加载失败')))
  if (resultsAnimated.has(key) || reducedMotion() || !rows.length) finishAll()
  else animateRows()
  function animateRows() {
    // One at a time: the bar runs from before to after, filling up and restarting at each level
    // with a sound.
    let cancelled=false, raf=0
    resultRun={key,cancel(){ cancelled=true; cancelAnimationFrame(raf); resultRun=null }}
    label()
    const segTime=480
    let i=0, seg=0, began=performance.now()+260
    const step=now=>{
      if (cancelled || !$('gain'+i)) return
      const r=rows[i], segs=ceremony.barSegments(r.bar,r.levelled), li=$('gain'+i)
      if (!li.classList.contains('active')) revealPopupElement(li)
      const t=Math.max(0,Math.min(1,(now-began)/segTime))
      const s=segs[seg]
      li.classList.add('active')
      li.querySelector('.xpBar i').style.width=((s.from+(s.to-s.from)*t)*100)+'%'
      li.querySelector('.gainAnnouncement').textContent=sentences(lines[i].slice(0,seg+1))
      if (t>=1) {
        if (seg===0 && r.levelled) beep('levelUp')
        if (seg+1<segs.length) { seg++; began=now+120 }
        else { li.classList.remove('active'); settle(i); i++; seg=0; began=now+200
          if (i>=rows.length) { resultsAnimated.add(key); resultRun=null; label(); return } }
      }
      raf=requestAnimationFrame(step)
    }
    raf=requestAnimationFrame(step)
  }
  // A press that was still meant for a card when the result appeared does not close it.
  const openedAt=performance.now()
  on('ok',()=>{
    if (performance.now()-openedAt<RESULT_HOLD) return
    if (resultRun?.key===key) return finishAll()
    const queue=pending()
    const close=()=>{ field.resultClosed(); ok() }
    if (!queue.length) return close()
    evolutions({id:key,growth:rows}).then(()=>{
      if (state?.scene.kind==='wildResult' && state.scene.id===a.id) close()
    })
  })
}
