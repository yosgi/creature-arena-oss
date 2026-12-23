// The journal: next step, places nearby, friends, people, mounts and the album.
import { skyName } from '../weather.js'
import { map, art, index, region, ids, look } from '../world.js'
import { peoplePage, peopleKey } from '../people.js'
import * as school from '../school.js'
import * as townUi from '../town_games.js'
import * as mounts from '../mounts.js'
import { $, send, beep, portrait, state, seat, title, tags, esc } from './context.js'
import { imageTag, fillIcons } from './creature_card.js'
import { keepFocus, tabKeys } from './menu.js'

function journalHint(goal) {
  const gate=goal.via==null?null:map.gates[goal.via]
  const gym=index.spots?.[goal.id]?.kind==='gym'
  const destination=goal.z===region?'就在这一带。':'在'+title(goal.z)+'。'
  // The old school's goal is a hint in itself and needs no "you could go to".
  if(goal.id==='school')return destination+(gate?'可以从「'+gate.name+'」过去。':'')
  return (gym?'可以去挑战':'可以去看看')+goal.name+'。'+destination+(gate?'可以从「'+gate.name+'」过去。':'')
}
// Journal pages longer than the screen: up and down scroll first and move the cursor at the end.
// next is the control the cursor would move to.
export function scrollGuide(dir,next){
  const box=$('guideBody')
  if(!box || dir!=='up'&&dir!=='down')return false
  const down=dir==='down'
  if(down?box.scrollTop+box.clientHeight>=box.scrollHeight-2:box.scrollTop<=1)return false
  if(next&&box.contains(next)){
    const r=next.getBoundingClientRect(), b=box.getBoundingClientRect(), reach=b.height*.5
    if(down?r.top<b.bottom+reach:r.bottom>b.top-reach)return false
  }
  box.scrollBy({top:(down?1:-1)*Math.max(80,box.clientHeight*.45),behavior:'smooth'})
  return true
}
function sheetAction(id,action,value){
  if($(id))$(id).onclick=()=>{ $('fieldSheet').close();send(action,value) }
}
export function guide(tab='next'){
  const at=$('guide')?.dataset.tab===tab?$('guideBody').scrollTop:0
  keepFocus($('sheetBody'),()=>drawGuide(tab))
  $('guideBody').scrollTop=at
}
function drawGuide(tab){
  const a=state.scene.trip,stats=a.stats
  $('sheetBody').innerHTML='<section id="guide"><header class="wallet"><h3>'+title(region)+'</h3><strong>'+skyName(a.sky,look(region))+' · '+(a.low?'退潮':'涨潮')+
    '</strong></header><div class="tripTabs"><button id="nextPage">下一步</button><button id="localPage">附近</button><button id="friendsPage">同行</button><button id="peoplePage">人物</button><button id="ridesPage">坐骑</button><button id="memoryPage">纪念册</button></div><div id="guideBody"></div></section>'
  for(const page of ['next','local','friends','people','rides','memory'])$(page+'Page').onclick=()=>{beep('pageTurn');guide(page)}
  $(tab+'Page').classList.add('gold')
  tabKeys()
  $('guide').dataset.tab=tab
  $('guide').dataset.signature=guideKey(a)
  const body=$('guideBody')
  if(tab==='next'){
    const goal=state.scene.goal
    body.innerHTML=(a.school?.stolen?school.COVER:'')+'<section class="journalHint">'+(goal?
      '<h4>'+esc(goal.name)+'</h4><p>'+esc(journalHint(goal))+'</p>':
      '<p>这段旅程先走到这里。前面的路还在修，修好以前，可以坐小火车、钓鱼、骑伙伴出海，或者去看看认识的人。</p>')+'</section>'
  }else if(tab==='local'){
    const p=state.players[seat].pos
    const entries=a.spots.filter(s=>!s.hidden).sort((l,r)=>Number(l.done)-Number(r.done))
    const trails=a.spots.filter(s=>s.hidden && s.stage>0)
    body.innerHTML='<div class="paths"></div><div id="discoveries"></div>'
    for(const n of a.roads){
      const [,name,z,to]=index.tracks[n]
      if(z!==region&&to!==region)continue
      const b=document.createElement('button')
      b.textContent=name+' → '+title(z===region?to:z)
      b.onclick=()=>{ $('fieldSheet').close();send('shortcut',n) }
      body.querySelector('.paths').append(b)
    }
    for(const s of entries){
      const b=document.createElement('button')
      b.dataset.site=s.id
      const d=Math.hypot(p[0]-s.x*24-12,p[1]-s.y*24-12)
      b.innerHTML='<i class="'+s.kind+'">'+(s.done?'✓':s.kind==='elite'?'？':tags[s.kind])+'</i><span>'+s.name+
        (s.level && s.kind!=='elite'?'<small>Lv.'+s.level+'</small>':'')+'</span><b>'+(d<43?'查看':Math.ceil(d/24)+' 步')+' ›</b>'
      b.onclick=()=>{ $('fieldSheet').close();send('site',s.id) }
      $('discoveries').append(b)
    }
    for(const s of trails){
      const b=document.createElement('button')
      b.dataset.site=s.id
      b.className='trail'
      b.innerHTML='<i class="elite">？</i><span>追踪中 · '+s.name+'<small>'+(s.trace||'就在这附近')+'</small></span><b>自己找 ›</b>'
      b.onclick=()=>{ $('fieldSheet').close();send('site',s.id) }
      $('discoveries').append(b)
    }
    if(!entries.length&&!trails.length)$('discoveries').innerHTML='<p>'+(region<index.zones.length?'这一带没看到明显的动静。留意地上的足迹。':'看看屋内的陈设，或出门继续探索。')+'</p>'
    body.insertAdjacentHTML('beforeend','<button id="searchPoint">四处找找有没有痕迹</button>')
    $('searchPoint').disabled=!a.spots.length
    sheetAction('searchPoint','search')
  }else if(tab==='friends'){
    const mark=a.marks[1-seat]
    body.innerHTML='<div class="friendCard"><strong id="peerName"></strong><small>'+(state.players[1-seat].apart?'在雾里走散了':title(state.players[1-seat].region))+
      (a.bot?' · AI 同行':' · 在线')+'</small></div><button class="gold" id="duel">发起劲敌对战</button>'+
      '<p>劲敌战 '+stats.duels+' 场　'+stats.wins+' 胜　'+stats.losses+' 负</p>'+
      (state.solo?'':'<div class="tripTabs"><button id="markHere">标记这里</button><button id="shareEvidence">分享线索</button></div>'+
        (mark?'<button id="goMark">好友标记 · '+title(mark[0])+' ('+mark[1]+', '+mark[2]+')</button>':''))+
      '<p>'+(a.clue||'')+'</p><p>'+(a.observer?'好友发现　'+a.observer:'')+'</p>'
    $('peerName').textContent=state.players[1-seat].name
    $('duel').disabled=(!state.solo&&a.bot)||!!a.invited||!!a.apart
    sheetAction('duel','duel')
    sheetAction('markHere','mark')
    if($('shareEvidence'))$('shareEvidence').disabled=!a.clue
    sheetAction('shareEvidence','share')
    if($('goMark'))$('goMark').disabled=mark[0]!==region
  }else if(tab==='people'){
    peoplePage(body,index,a,{art,ids,portrait,title})
  }else if(tab==='rides'){
    mounts.ridesPage(body,index,state.scene.book,a,imageTag)
    fillIcons()
    // pictures of those never met are not loaded yet
    art.loadWild(Object.keys(index.mounts.rides),['Idle']).then(()=>$('ridesPage')?.isConnected&&fillIcons()).catch(()=>{})
  }else if(a.school?.stolen){
    body.innerHTML=school.COVER+'<p class="journalHint">纪念册夹在手记里，也被叼走了。找到阿影就能拿回来，离开这一带也会自己飞回来。</p>'
  }else{
    // Photos received on the way: [canvas id, caption, how to draw]; add new ones here.
    const album=[
      a.dragonPhoto&&['dragonPhoto','和电龙的合照 · 灯塔下',cv=>art.dragonPhoto(cv,a.dragonPhoto)],
      a.bayPhoto&&['bayPhoto','毯子下的旧照 · 沉船底舱',cv=>art.oldPhoto(cv)],
    ].filter(Boolean)
    body.innerHTML='<div class="tripPhoto"><canvas id="pairPhoto" width="320" height="174"></canvas><strong>出发那天 · 潮汐镇</strong></div>'+
      album.map(([id,label])=>'<div class="tripPhoto"><canvas id="'+id+'" width="320" height="174"></canvas><strong>'+label+'</strong></div>').join('')+
      '<p>'+a.visited.filter(z=>z<index.zones.length).length+' / '+index.zones.length+' 区域　'+stats.battles+' 场战斗　'+stats.coops+' 次合作　'+stats.rescues+' 次救援</p>'+
      '<div class="medals">'+['浪花徽章','风铃徽章','枫叶徽章'].map(v=>'<span class="'+(a.badges.includes(v)?'won':'')+'">'+(a.badges.includes(v)?'◆ ':'◇ ')+v+'</span>').join('')+'</div>'+
      (a.school?.page?school.PAGE:'')+(a.keepsakes||[]).map(k=>'<div class="keepsake"><strong>'+esc(k.title)+'</strong>'+(k.snap?'<canvas class="townSnap"></canvas>':'')+'<p>'+esc(k.text)+'</p></div>').join('')+
      '<div class="travelNotes">'+[a.first,a.evolution,...Object.values(a.story),...a.log.slice().reverse()].filter(Boolean).map(line=>'<p>'+line+'</p>').join('')+'</div>'+
      '<small>'+(state.saved?'自动存档 · 原设备可继续':'存档暂不可用')+'</small>'
    // on the day of departure they had not met Ampharos yet; there is another photo with it
    art.photo($('pairPhoto'),state.players,[0,0],false,false)
    for(const [id,,paint] of album)paint($(id))
    const snaps=(a.keepsakes||[]).filter(k=>k.snap)
    body.querySelectorAll('.townSnap').forEach((c,n)=>townUi.snapshot(c,snaps[n].snap,art))
  }
  school.paintPages(body)
}
export function guideKey(a){
  return [JSON.stringify(state.scene.goal),mounts.ridesKey(index,state.scene.book,a),a.sky,a.low,a.roads.length,a.bot,a.invited?.ticket,a.marks[1-seat],a.observer,(a.keepsakes||[]).length,!!a.dragonPhoto,!!a.bayPhoto,!!a.school?.stolen,!!a.school?.page,peopleKey(a),a.spots.map(s=>s.id+Number(s.done)+(s.stage??'')).join()].join('|')
}
