import {gymSign} from './places.js'
import {bobber} from './fishing.js'
import {drawEmote, EMOTES} from './emotes.js'
// 野外片数和每片的外观属性由 field.js 在拿到 info.json 后传进来（configure）。
let world={zones:12,looks:[]}
export function configure(field) {
  world={zones:field?.zones?.length??12,looks:field?.looks||[]}
}
const outdoors=z=>z>=0&&z<world.zones
const look=z=>world.looks[z]||{}

// The room clock drives both the scenery and the characters on duty.
// opts.tint=false：暮色、夜色和窗灯路灯交给 fx.lighting，这里只画灯塔光束和萤火虫。
export function light(art,c,a,z,map,view,me,t,opts={}) {
  const {rect,glow,oval,rnd}=art
  const {x,y,w,h}=view
  const tint=opts.tint!==false
  const hour=a.minutes/60
  const twilight=Math.max(0,1-Math.min(Math.abs(hour-6),Math.abs(hour-18))/2)
  const night=Math.min(1,Math.max(0,(Math.abs(hour-12)-5)/2))
  if(!twilight && !night) return
  c.save()
  if(tint){
    c.globalAlpha=twilight*(outdoors(z)?.23:.08)
    rect(x,y,w,h,'#fa8151')
    c.globalAlpha=night*(outdoors(z)?.51:.22)
    rect(x,y,w,h,'#141344')
  }
  c.globalAlpha=night
  if(!outdoors(z)) {
    if(!tint){c.restore();return}
    for(const u of [20,244]) for(const v of [110,179]) glow(u,v,48,'#ffb947b0')
    glow(130,55,65,'#ffe19d77')
  } else {
    for(const p of me)glow(...p,67,'#fff8a347')
    for(const [i,j,kind] of map.buildings) {
      const u=i*24+12,v=j*24+21
      if(u<x-110||u>x+w+110||v<y-90||v>y+h+180) continue
      if(kind==='light') {
        const angle=Math.sin(t*.52)*.75-1.2
        c.save()
        c.translate(u,v-72)
        c.rotate(angle)
        const beam=c.createLinearGradient(0,0,230,0)
        beam.addColorStop(0,'#ffee95ad')
        beam.addColorStop(1,'#ffee9500')
        c.fillStyle=beam
        c.beginPath()
        c.moveTo(0,0);c.lineTo(230,-41);c.lineTo(230,41);c.fill()
        c.restore()
        if(tint)glow(u,v-72,43,'#fff27dde')
      } else if(!tint) {
        continue
      } else if(kind==='red'||kind==='blue') {
        for(const dx of [-27,27]) {
          glow(u+dx,v-20,29,'#ffbd528f')
          for(const b of [-4,1]) rect(u+dx+b,v-24,3,7,'#ffe594')
        }
      }
      if(tint)glow(u,v,36,'#ffb24b55')
    }
    for(let i=0;i<52;i++){
      const u=rnd(i*16+4)*1536+Math.sin(t+i)*8,v=rnd(i*13+5)*1152+Math.cos(t*.55+i)*6
      if(u<x||u>x+w||v<y||v>y+h) continue
      c.globalAlpha=night*(.6+.4*Math.sin(i+t*2))
      glow(u,v,8,'#eafa6999');oval(u,v,1,1,'#fffca0')
    }
  }
  c.restore()
}

export function details(art,c,scene,z,positions,t) {
  const {rect,oval,line,glow}=art
  // Mark only nearby undiscovered entrances. A found path stays marked.
  for(const [i,j] of [...scene.glints,...scene.routes.filter(r=>r[1]===z).map(r=>r.slice(2,4))]) {
    const u=i*24+12,v=j*24+3+Math.sin(t*3)*3
    glow(u,v,15,'#adfff9cc')
    rect(u-1,v-5,2,10,'#f9ffd6');rect(u-4,v-1,8,2,'#f9ffd6')
  }
  // 寻踪罗盘：本区的隐藏小路和足迹远远就闪，画成一圈金色的光和一个小爪印（shop.py view_extra）。
  for(const [i,j] of scene.compass||[]) {
    const u=i*24+12,v=j*24+12,k=(t*1.4+i*.37)%1
    c.globalAlpha=1-k
    c.beginPath();c.ellipse(u,v,6+k*14,3+k*7,0,0,7);c.lineWidth=2;c.strokeStyle='#ffd86a';c.stroke()
    c.globalAlpha=1
    glow(u,v,12,'#ffe28a88')
    for(const [a,b] of [[-4,-3],[0,-5],[4,-3]]) oval(u+a,v+b,1.6,1.6,'#5a3b22')
    oval(u,v+1,3,2.4,'#5a3b22')
  }
  scene.lines.forEach((cast,i)=>{
    if(!cast) return
    // 浮漂按本地时钟画：假咬钩轻轻一点（小涟漪），真咬钩猛地沉下去（大水花 + 感叹号），拉线时绷紧乱晃。
    const {mode,k}=bobber(cast),[x,y]=positions[i]
    const fight=mode==='fight', bite=mode==='bite'
    const dip=mode==='nibble'?Math.sin(k*Math.PI)*3:bite?6*k:fight?4+Math.sin(t*23)*3:0
    const u=cast.x*24+12+(fight?Math.sin(t*9)*5:0),v=cast.y*24+12+Math.sin(t*3)*1+dip
    const dx=(u-x)*.55,dy=(v-y)*.5-(fight?8:18)
    line(x,y-6,x+dx,y+dy,'#422e2d',2)
    line(x,y-7,x+dx,y+dy-1,'#f5c673')
    line(x+dx,y+dy,u,v,fight?'#fffef0':'#fff4d6ae')
    c.beginPath()
    const ring=mode==='nibble'?(1-k)*8+4:bite||fight?10+(t*16)%12:6+(t*6)%6
    c.ellipse(u,v-dip,ring,ring/3,0,0,7)
    c.lineWidth=bite||fight?2:1
    c.strokeStyle='#d0faff'
    c.stroke()
    if(bite||fight) {
      // 猛沉：浮漂没进水里，两圈大水波 + 水花。
      c.beginPath()
      c.ellipse(u,v-dip,ring*1.7,ring*.55,0,0,7)
      c.strokeStyle='#d0faff88'
      c.stroke()
      for(let n=0;n<8;n++) oval(u+Math.sin(t*11+n*1.3)*12,v-dip-3-Math.abs(Math.sin(t*13+n))*11,2,2,'#e8fdff')
      if(bite) {
        glow(u,v-26,24,'#fff186d0')
        rect(u-2,v-40,5,12,'#fff395');rect(u-2,v-25,5,4,'#fff395')
      }
    } else {
      if(mode==='nibble') oval(u+5,v-6,1.5,1.5,'#e8fdff')
      oval(u,v,3,3,'#fffce0')
      oval(u,v-2,3,2,'#ee473b')
    }
  })
}

export function residents(art,objects,people,me,t) {
  for(const [n,,look,i,j,shop,direction,moving] of people) {
    const u=i*24+12,v=j*24+12
    const face=moving ? direction : Math.hypot(me[0]-u,me[1]-v)<65 ? (8+Math.round(Math.atan2(u-me[0],me[1]-v)*4/Math.PI))%8 : 0
    objects.push([v,()=>{
      art.hero(look,u,v,face,moving?t*6:null,1)
      const y=v-33+Math.sin(t*2+n)
      art.oval(u,y,7,5,'#253342')
      art.oval(u,y-1,6,4,shop?'#ffda79':'#fff4d6')
      art.rect(u-3,y+2,2,3,shop?'#ffda79':'#fff4d6')
      if(shop) {
        art.rect(u-3,y-2,6,4,'#905235')
        art.rect(u-1,y-3,2,2,'#905235')
      } else for(const dx of [-3,0,3]) art.rect(u+dx,y-1,1,1,'#253342')
    }])
  }
}

export function clockLabel(minutes, day) {
  return (Number.isInteger(day) ? '第'+day+'天　' : '')+(minutes>=360 && minutes<1080?'☀ ':'☾ ')+[Math.floor(minutes/60),minutes%60].map(n=>String(n).padStart(2,'0')).join(':')
}

// Keep each street recognisable even before the player sees a shopkeeper.
// room：房间的稳定 ID（regions.py 的 ROOM_TABLE）。
export function facade(art,room,signOnly=false) {
  const {rect:r,oval:o,line:l}=art
  const dark='#3a2734',light='#ffe7a3'
  const tint=({'room.lab':'#227980','room.photo_studio':'#713650','room.tackle_shop':'#255f81','room.bakery':'#bc4831',
    'room.herder_hut':'#66743a','room.herbalist':'#366d42','room.maple_gym':'#b2462e','room.lane_seven':'#d07a32','room.deepwood_gym':'#3f7a4a',
    'room.homing_hall':'#4f7486','room.shipwright':'#8a5a3a',
    'room.wool_shed':'#7b5a86','room.dog_house':'#8c5a34','room.cheese_house':'#b98420',
    // 第五章：峡谷道馆、研究所主楼、研究所档案室。
    'room.gorge_gym':'#5a5878','room.lab_main':'#56606a','room.lab_archive':'#4c5f74'})[room]
  if(!tint) return
  if(!signOnly && ['room.tackle_shop','room.bakery','room.herbalist'].includes(room)) {
    r(-35,-37,70,11,dark)
    for(let i=0;i<9;i++) {
      const u=i*7.5-33,col=i%2?'#ffedba':tint
      r(u,-36,7,8,col)
      o(u+3,-28,3.6,3.2,col)
      r(u,-32,7,2,'#532b342a')
    }
  }
  o(0,-46,13,12,dark);o(0,-46,11,10,light);o(0,-46,10,9,tint)
  if(room==='room.lab') {
    o(0,-46,8,7,light);o(0,-48,7,4,'#d65d50')
    r(-7,-46,14,2,dark);o(0,-45,2.5,2.5,dark);o(0,-45,1.5,1.5,light)
  } else if(room==='room.photo_studio') {
    r(-4,-52,8,12,light);r(-8,-51,4,5,light);r(4,-51,4,5,light)
    r(-2,-53,4,3,tint);r(-3,-42,6,1,'#e8b178')
  } else if(room==='room.tackle_shop') {
    o(-1,-46,6,4,light);l(3,-46,7,-49,light,3);l(3,-46,7,-43,light,3);o(-4,-47,1,1,dark)
  } else if(room==='room.bakery') {
    o(0,-46,8,5,light)
    for(const x of [-4,0,4]) l(x-1,-50,x+1,-46,tint,1.5)
  } else if(room==='room.maple_gym') {
    // 枫叶：五个小瓣加叶柄。
    for(let j=0;j<5;j++){const g=j*1.26-1.57;o(Math.cos(g)*4,-47+Math.sin(g)*4,3,3,'#ffd27a')}
    l(0,-44,0,-38,light,2)
  } else if(room==='room.lane_seven') {
    // 柿子巷七号：一颗柿子，门牌「7」缺了一角。
    o(0,-45,6,5,'#e8742c');r(-3,-51,6,2,'#4f6b2a');r(-1,-53,2,3,'#4f6b2a')
    for(const x of [-38,32]) {o(x+5,-12,4,4,'#e8742c');o(x+11,-10,4,4,'#d9622b')}
  } else if(room==='room.gorge_gym') {
    // 峡谷道馆：门牌上一道闪电，屋顶一根避雷针。
    l(2,-53,-2,-46,'#ffe35a',2.5);l(-2,-46,3,-45,'#ffe35a',2.5);l(3,-45,-1,-39,'#ffe35a',2.5)
    l(30,-30,30,-58,dark,2);o(30,-58,2,2,'#ffe35a')
  } else if(room==='room.lab_main') {
    // 研究所主楼：门牌上一只空的小笼子，门边一个旧电闸箱。
    r(-5,-50,10,8,dark);for(const x of [-3,0,3]) r(x,-50,1,8,light)
    r(30,-20,8,11,dark);r(31,-19,6,9,'#7c8691');l(34,-17,34,-12,'#e0d25a',1.5)
  } else if(room==='room.lab_archive') {
    // 研究所档案室：门牌上一摞纸，门边贴着半张封条。
    for(const y of [-50,-47,-44]) r(-5,y,10,2,y===-47?'#d9d2b8':light)
    r(-38,-22,10,4,'#f1ead2');l(-38,-22,-28,-18,'#b8433a',1.5)
  } else if(room==='room.wool_shed') {
    // 羊毛棚：门牌上一个毛线球，门边挂着两绺羊毛。
    o(0,-46,6,6,light);l(-5,-48,5,-44,tint,1);l(-5,-44,5,-48,tint,1);l(-2,-51,2,-41,tint,1);l(5,-42,10,-39,light,1.5)
    for(const x of [-37,34]) {o(x,-14,4,5,'#fffcea');o(x+1,-10,3,4,'#e9e2d2')}
  } else if(room==='room.dog_house') {
    // 牧犬小屋：门牌上一个爪印。
    o(0,-44,4,3.4,light);for(const [x,y] of [[-5,-48],[-2,-51],[2,-51],[5,-48]]) o(x,y,1.8,2.2,light)
  } else if(room==='room.cheese_house') {
    // 奶酪坊：门牌上一块三角奶酪，门边两只奶桶。
    for(let j=0;j<8;j++) r(-7+j,-43-j*.6,14-j,1.6,'#ffd45e')
    r(-7,-44,14,4,'#ffd45e');o(-2,-43,1.4,1.4,tint);o(3,-42,1.2,1.2,tint)
    for(const x of [-41,33]) {r(x,-14,8,13,'#a9b7bd');r(x+1,-17,6,4,'#c9d4d8');r(x,-10,8,2,'#7f9097')}
  } else if(room==='room.herder_hut') {
    for(let j=-1;j<=1;j++) o(j*4,-47,4,4,'#fffcea')
    o(0,-44,4,4,dark);r(-2,-45,1,1,light);r(1,-45,1,1,light)
  } else {
    o(-3,-46,4,3,'#98cd75');o(3,-49,3,4,light)
    l(0,-40,1,-48,light,2)
    for(const x of [-38,32]) for(let k=0;k<4;k++) o(x+k*3,-9,3,4,k%2?'#739b43':'#428451')
  }
}

// Place evidence in world coordinates, so it can be discovered without opening the journal.
function footprints(art,c,s,u,v,opacity,tracked,actors=[]) {
  const angle=s.angle??0, ca=Math.cos(angle), sa=Math.sin(angle)
  c.save()
  c.globalAlpha*=opacity
  for(let j=0;j<4;j++){
    const along=j*9-12, side=j%2?3:-3
    const x=u+ca*along-sa*side, y=v+sa*along+ca*side
    if(actors.some(([a,b])=>Math.abs(x-a)<12 && y>b-30 && y<b+3))continue
    if(tracked)art.oval(x,y,3.6,4,'#fff1b4')
    art.oval(x,y,2.4,3,tracked?'#533720':'#654e35')
    art.oval(x+ca*3,y+sa*3,1.2,1.2,tracked?'#fff1b4':'#654e35')
  }
  c.restore()
}

export function trackedFootprints(art,c,trip,me,actors) {
  for(const s of trip.spots){
    if(s.kind!=='elite' || (s.stage!==1 && s.stage!==2))continue
    const u=s.x*24+12,v=s.y*24+12
    // 足迹进度两人共用，离任何一位在场的训练家近都显出来：合屏时左右两半由不同座位画，按「离自己多远」算会在接缝两边不一致。
    const d=Math.min(...[me,...actors].map(([a,b])=>Math.hypot(u-a,v-b)))
    const opacity=Math.max(0,Math.min(1,(190-d)/72))
    if(opacity)footprints(art,c,s,u,v,opacity,true,actors)
  }
}

function tideStage(art,u,v) {
  const {rect,oval}=art
  oval(u,v+13,54,22,'#203d3b70')
  rect(u-49,v-22,98,38,'#5a665d')
  rect(u-47,v-23,94,36,'#97a994')
  rect(u-43,v-20,86,30,'#b9c4a4')
  for(const dx of [-39,39]){
    rect(u+dx-2,v-36,4,42,'#6c513a')
    rect(u+dx-2,v-37,4,2,'#ffdb8c')
    rect(u+dx-8,v-34,16,18,'#287a82')
    rect(u+dx-8,v-17,16,2,'#f6d89a')
  }
  rect(u-30,v-12,60,24,'#544139')
  rect(u-28,v-16,56,25,'#b37c4c')
  rect(u-26,v-14,52,20,'#d8ac70')
  for(let y=v-10;y<v+5;y+=5)rect(u-26,y,52,1,'#bc8a57')
  rect(u-22,v-11,44,16,'#397276')
  rect(u-21,v-10,42,14,'#4c9296')
  rect(u-16,v-7,32,1,'#92c1b0')
  rect(u-16,v+0,32,1,'#92c1b0')
  for(const dx of [-27,27]){
    rect(u+dx-1,v-22,3,15,'#654631')
    rect(u+dx-2,v-23,5,2,'#ffe7a0')
    rect(u+dx-1,v+1,3,9,'#654631')
    rect(u+dx-2,v,5,2,'#ffe7a0')
  }
  rect(u-25,v-14,50,1,'#ead098')
  rect(u-8,v+10,16,3,'#ab774c')
  rect(u-10,v+13,20,2,'#815840')
}

// 牧场的阿响和小芒逃跑：沿路线匀速跑，进度按本地时钟算，不跟着快照一顿一顿。
const flights=new Map()
function flight(flee,t,late) {
  if(!flights.has(flee.at)){flights.clear();flights.set(flee.at,t-flee.age)}
  let left=Math.max(0,t-flights.get(flee.at)-late)*flee.speed/24
  const path=flee.path
  for(let n=1;n<path.length;n++){
    const [a,b]=path[n-1],[p,q]=path[n],step=Math.hypot(p-a,q-b)
    if(left<=step){
      const k=step?left/step:1
      return {x:(a+(p-a)*k)*24+12,y:(b+(q-b)*k)*24+12,face:(8+Math.round(Math.atan2(a-p,q-b)*4/Math.PI))%8,moving:left>0}
    }
    left-=step
  }
  return null
}
export function landmarks(art,c,objects,trip,view,me,t,ids) {
  const {rect,line,oval,glow,sprite}=art
  const {x,y,w,h}=view
  for(const s of trip.spots){
    if(s.flee){
      for(const [look,late,dx,dy] of [[s.trainer,0,0,0],[9,.35,25,5]]){
        const f=flight(s.flee,t,late)
        if(!f)continue
        // 小芒从旁边起跑，半秒内并到路上。
        const near=Math.max(0,1-Math.max(0,t-flights.get(s.flee.at)-late)*2)
        const a=f.x+dx*near,b=f.y+dy*near
        objects.push([b,()=>{
          if(f.moving)for(let n=1;n<4;n++)oval(a-Math.sin(t*9+n)*4,b+1-n*(f.face===4?-4:4),3-n*.6,2-n*.3,'#e6d6aa88')
          art.hero(look,a,b,f.face,f.moving?t*13:null,.95)
        }])
      }
      continue
    }
    const u=s.x*24+12,v=s.y*24+12
    if(u<x-60||v<y-45||u>x+w+60||v>y+h+80)continue
    const d=Math.hypot(u-me[0],v-me[1])
    const k=s.id, bob=Math.sin(t*2+u)
    if(k==='bridge'){
      const n=s.done?10:trip.building?Math.ceil(10-trip.building*.75):2
      for(let i=0;i<10;i++){
        rect(u-58+i*12,v+11,12,19,'#466b80')
        if(i<n || i===9){
          rect(u-58+i*12,v+9,11,22,'#593f30')
          rect(u-57+i*12,v+9,9,19,'#dfa762')
        }
      }
      if(s.done)sprite(ids.machop,u+42,v+20,2,'Walk',.78)
    }
    const tideGym=k==='tide'||k==='tide_rematch'
    if(tideGym){
      tideStage(art,u,v)
      gymSign(c,u,v-64)
    }
    if(k==='school'||k==='desk'){
      for(const a of k==='school'?[-30,25]:[0]){
        let b=u+a+Math.floor(Math.sin(t+a)*2)
        rect(b-8,v-7,3,9,'#724b32');rect(b+6,v-7,3,9,'#724b32')
        rect(b-10,v-13,21,8,'#653e34');rect(b-9,v-13,19,5,'#e1aa65')
        rect(b-5,v-13,7,4,'#f3e8c8')
      }
    }
    if(k==='village'&&!trip.story.village?.includes('散去')){
      for(const a of [-36,36]){
        glow(u+a,v-14,36,'#fbadff80')
        art.hero(10,u+a,v,0,null,.9)
        for(let j=0;j<6;j++)oval(u+a+Math.sin(j*8)*8,v-24+((t*14+j*4)%24),2,1,'#ffabb6')
      }
    }
    if(k==='hollow'){
      // 老枫树的树洞：獾挡在洞口，救出来之后洞里露出一窝软草。
      rect(u-30,v-70,22,74,'#5b3b2a');rect(u-28,v-70,6,74,'#8a5a3a')
      oval(u-19,v-30,8,12,'#1d1410')
      if(s.done)oval(u-19,v-24,6,4,'#d9b860')
      for(let j=0;j<5;j++)oval(u-19+Math.sin(j*2)*22,v-84+Math.cos(j*3)*8,16,11,['#c9532a','#e39a35','#a8382a'][j%3])
    }
    if(k==='lake_shore' && s.rainbow){
      c.save()
      c.globalAlpha=.64
      for(const [i,color] of ['#ed838d','#f1c476','#f3e78b','#9cdda4','#83d2ee','#ba9de6'].entries()){
        c.beginPath()
        c.moveTo(u+6,v+i*1.8)
        c.quadraticCurveTo(u+72,v-47+i*1.8,u+145,v+i*1.8)
        c.strokeStyle=color
        c.lineWidth=2.2
        c.stroke()
      }
      c.restore()
    }
    const face=(x,y)=>(Math.round(Math.atan2(x-me[0],me[1]-y)*4/Math.PI)+8)%8
    objects.push([v,()=>{
      // ---- 第二章 ----
      if(k==='lake_shore'||k==='lake_island'){
        const onIsland=me[0]>=39*24 && me[1]>=29*24 && me[1]<32*24
        const riding=trip.lakeRides?.some(ride=>ride &&
          Math.abs(ride[0]+(ride[2]-ride[0])*ride[4]-me[0])<22 &&
          Math.abs(ride[1]+(ride[3]-ride[1])*ride[4]-me[1])<22)
        if(!riding && (k==='lake_island')===onIsland)sprite(ids.lapras,u,v,2,'Idle',.9)
        return
      }
      if(k==='lake_net'){
        sprite(ids.lapras,u,v,2,'Idle',.9)
        for(const x of [u-26,u+24]){
          rect(x-3,v-19,6,21,'#533729')
          rect(x-2,v-19,4,17,'#a77c52')
        }
        line(u-23,v-15,u+26,v-12,'#695043',5)
        for(let j=-2;j<=2;j++){
          line(u-23,v-17+j*4,u+23,v-13+j*4,'#dfcba5',1.5)
          line(u+j*8-5,v-28,u+j*8+4,v-5,'#dfcba5',1.5)
        }
        art.hero(14,u+39,v-5,face(u+39,v-5),null,.95)
        art.hero(15,u+61,v+9,face(u+61,v+9),null,.95)
        return
      }
      if(k==='ranch_fraud'){
        art.hero(s.trainer,u,v,face(u,v),null,.95)
        art.hero(9,u+25,v+5,face(u+25,v+5),null,.95)
        if(s.call&&!art.talking){
          // 该找他说话了：头上跳一个感叹号。
          const y=v-44+Math.abs(Math.sin(t*4))*-5
          rect(u-4,y-2,8,17,'#253342');rect(u-3,y-1,6,15,'#ffda4a')
          rect(u-3,y+8,6,2,'#253342')
        }
        return
      }
      if(k.startsWith('farm_')&&farm(art,c,s,u,v,t,ids,face(u,v)))return
      // 城外雾林的两串脚印，和家乡湿地的画法一样。
      if(k.startsWith('fog_print')){pawPrints(art,u,v,s.angle);return}
      // 双弹瓦斯护着的幼崽：挤在它身后，它不在了就只剩它们。
      if(s.young){
        for(const [n,[dx,dy]] of [[-20,-13],[18,-15],[-2,-22],[27,-3]].entries())sprite(ids.koffing,u+dx,v+dy+Math.sin(t*1.6+n*2)*2,n%2?6:2,'Idle',.5)
        if(!s.form)return
      }
      if(s.pet&&s.trainer==null){
        oval(u+15,v+1,5,2,'#6b4a2e');for(let n=-3;n<4;n+=2)rect(u+15+n,v+1,1,4,'#6b4a2e')
        sprite(ids[s.pet],u,v,0,art.imgs[ids[s.pet]+'Sleep']?'Sleep':'Idle',.9)
        return
      }
      if(s.trainer!=null&&!s.form){
        if(s.seated)seated(art,c,s.trainer,u,v)
        else art.hero(s.trainer,u,v,face(u,v),null,.95)
        if(s.pet)sprite(ids[s.pet],u+(s.seated?13:22),v+(s.seated?5:3),6,art.imgs[ids[s.pet]+'Sleep']?'Sleep':'Idle',.85)
        return
      }
      if(k==='ahe_mother'){art.hero(11,u,v,0,null,.95);return}
      if(k==='old_mailbox'){
        rect(u-9,v-14,18,14,'#352536');rect(u-8,v-13,16,12,'#2f6b5e');rect(u-5,v-10,10,2,'#1b2b2a')
        rect(u-8,v-14,16,3,'#4a8a7a');oval(u+4,v-4,1.5,1.5,'#d9a13b');return
      }
      if(k==='ticket_window'){
        rect(u-14,v-30,28,30,'#352536');rect(u-12,v-28,24,26,'#2f6b5e');rect(u-9,v-24,18,9,'#bfe6e0')
        rect(u-16,v-34,32,6,'#b2462e');rect(u-4,v-12,8,3,'#f6e6c2');return
      }
      if(k==='platform_bench'){
        rect(u-16,v-10,32,4,'#985337');rect(u-16,v-16,32,3,'#985337');rect(u-14,v-6,3,6,'#352536');rect(u+11,v-6,3,6,'#352536')
        if(trip.evidence?.length)for(const [n,h] of trip.evidence.entries())rect(u-10+n*10,v-14,7,5,h==='mailbox'?'#f5dca1':'#e8742c')
        return
      }
      if(k==='letter_pile'){
        for(let j=0;j<6;j++)rect(u-14+(j%3)*9,v-6-Math.floor(j/3)*5,9,5,j%2?'#f5e6c8':'#e8d6b0')
        rect(u-3,v-14,8,5,'#fff6dc');oval(u+1,v-12,1.5,1.5,'#b2462e')
        return
      }
      if(k==='lost_prints0'||k==='lost_prints1'){
        pawPrints(art,u,v,s.angle)
        return
      }
      if(k==='xiaoman'||k==='xiaoman_tent'||k==='tent_keeper'){
        art.hero(k==='tent_keeper'?7:5,u,v,0,null,.95)
        return
      }
      if(k==='hatch_nest'){
        oval(u,v,16,7,'#6b4a2e');oval(u,v-2,13,5,'#d9b860')
        if(trip.eggs?.shelter!=='hatched'){oval(u,v-7,6,8,'#ffffff');oval(u-2,v-10,2,2,'#f6c8a8')}
        else sprite(ids.nestkeeper,u,v-4,2,'Idle',.55)
        return
      }
      if(k==='ticket_booth'){
        rect(u-14,v-30,28,30,'#352536');rect(u-12,v-28,24,26,'#2f6b5e');rect(u-9,v-24,18,9,'#bfe6e0')
        rect(u-16,v-34,32,6,'#b2462e');return
      }
      if(k==='station_bench'){
        rect(u-16,v-10,32,4,'#985337');rect(u-16,v-16,32,3,'#985337');rect(u-14,v-6,3,6,'#352536');rect(u+11,v-6,3,6,'#352536')
        return
      }
      if(k==='honey'){
        rect(u-6,v-40,12,40,'#5b3b2a');for(let j=0;j<3;j++)oval(u-2+j*2,v-22+((t*6+j*7)%14),1.5,2.5,'#f2b34a')
      }else if(k==='fruit'){
        oval(u,v-3,11,6,'#985337');for(const [dx,dy] of [[-5,-7],[0,-9],[5,-7]])oval(u+dx,v+dy,3.5,3.5,'#d9433a')
      }else if(k.startsWith('net')){
        oval(u,v,18,6,'#538b9a')
        sprite(ids.magikarp,u,v-1,2,'Walk',.85)
        for(let j=-2;j<=2;j++){
          line(u-12,v-9+j*3,u+11,v-5+j*3,'#f6d7a3',1)
          line(u+j*5-1,v-16,u+j*5+2,v,'#95633b',1)
        }
      }else if(s.kind==='elite' && !s.form){
        if(s.stage===0)footprints(art,c,s,u,v,1,false)
        const near=s.stage===3?Math.max(0,Math.min(1,(190-d)/70)):0
        if(near>0){
          const sway=Math.sin(t*5)*2.5*(s.done?0:1)
          c.globalAlpha=near
          for(let j=-2;j<=2;j++)line(u+j*5,v+4,u+j*5+sway*(1-Math.abs(j)*.2),v-9+Math.abs(j)*2,'#3f7a3c',2)
          if(trip.sky!=='晴'||t%4<.25)for(const e of [-3,3])oval(u+e,v-5,1.2,1.2,'#ffe98a')
          c.globalAlpha=1
        }
      }else if(s.form){
        if(k==='road'){
          const sleeping=!s.roadMoving
          const anim=sleeping&&art.imgs[ids[s.form]+'Sleep']?'Sleep':s.roadWalking?'Walk':'Idle'
          const size=art.imgs[ids[s.form]+anim]?.bounds
          const scale=size?Math.min(2.1,72/Math.max(size.width,size.height)):1.7
          sprite(ids[s.form],u,v,0,anim,scale)
          if(sleeping){
            c.fillStyle='#fff8cc';c.font='bold 11px system-ui'
            c.fillText('Z z',u+16,v-37+bob*2)
          }
          return
        }
        const boss=s.kind==='boss'||s.kind==='legend'
        const size=art.imgs[ids[s.form]+'Idle']?.bounds
        const scale=size?Math.min(2,(boss?50:34)/Math.max(size.width,size.height)):1
        const slide=k==='bay'?Math.sin(t*1.1)*(26-5*s.freed):s.kind==='elite'?Math.sin(t*1.5)*7:0
        if(k==='bay'){
          oval(u,v-2,37,10,'#27526888')
          for(let n=0;n<s.freed;n++){
            const fish=t*2+n*2.1
            sprite(ids.magikarp,u+Math.sin(fish)*38,v+13+Math.cos(fish)*7,Math.cos(fish)>0?6:2,'Walk',.54)
          }
          for(let j=0;j<7;j++)rect(u-30+j*9,v-2+6*Math.sin(j*9+t),6,1,'#c4faff')
        }
        if(boss)glow(u,v-12,32+3*bob,s.kind==='legend'?'#eebdff77':'#ffb05755')
        const px=u+slide-(tideGym?12:0), py=v+bob*2-(tideGym?6:0)
        sprite(ids[s.form],px,py,s.kind==='gym'||k==='lamplight'&&s.fed?face(px,py):slide>0?6:2,slide?'Walk':'Idle',scale)
        if(k==='ranch_sheep' && d<115)drawEmote(c,EMOTES.sleep,px,py,t,25)
        if(k==='lamplight' && s.fed && d<105)drawEmote(c,EMOTES.heart,px,py,t,36)
        if(tideGym)art.hero(6,u+15,v-7,face(u+15,v-7),null,.9)
        for(const [i,look] of (s.trainers||[]).entries()){
          const x=u+29+i*29,y=v-6
          art.hero(look,x,y,face(x,y),null,.95)
        }
        if(k==='wind'||k==='wind_rematch')art.hero(9,u+29,v-6,face(u+29,v-6),null,.95)
        if(k==='school') {
          c.fillStyle='#fff8cc';c.font='bold 11px system-ui';c.fillText('…',u+12,v-37+bob*2)
        }
      }else if(k==='nest'){
        const chase=trip.swarm && d<210
        for(let j=0;j<3;j++)sprite(ids.beedrill,(chase?me[0]:u)+Math.sin(t*2+j*2)*18,(chase?me[1]:v)+Math.cos(t*2+j*2)*8,0,'Walk',.58)
      }else if(k==='stone'||k==='rock'){
        for(let j=-1;j<=1;j++)oval(u+j*7,v-4,7,6-j,'#746b64')
      }else if(k==='timber'||k==='flute'){
        rect(u-12,v-6,25,6,'#916440');rect(u-10,v-6,21,2,'#eec988')
      }else if(k==='well'||k==='spring'||k==='ford'){
        oval(u,v-3,15,8,'#5d5557');oval(u,v-4,12,6,s.lakeSpring==='dark'?'#30384c':'#82cbd7')
      }else if(k!=='desk'&&k!=='honey'&&k!=='fruit'){
        rect(u-6,v-8,12,9,'#80503a');rect(u-5,v-9,10,6,'#f5dca1')
      }
    }])
  }
}
// 小爪印：一串朝下一处线索的方向。
function pawPrints({oval},u,v,a=0) {
  const ca=Math.cos(a), sa=Math.sin(a)
  for(let j=0;j<5;j++){
    const f=j*8-16, side=j%2?3:-3
    oval(u+ca*f-sa*side,v+sa*f+ca*side,2,2.4,'#6a4a2e')
  }
}
// 靠着桥栏坐着的人：矮木栏在身后，腿收在裙摆下面。
function seated(art,c,look,u,v) {
  const {rect,oval}=art
  for(const x of [-17,14])rect(u+x,v-17,4,19,'#533f30')
  rect(u-19,v-15,40,4,'#805b3f');rect(u-19,v-7,40,3,'#805b3f')
  c.save()
  c.beginPath();c.rect(u-20,v-60,40,55);c.clip()
  art.hero(look,u,v+4,0,null,.95)
  c.restore()
  oval(u,v-2,9,4.5,'#352536');oval(u,v-2.5,8,3.8,'#4f8f8c')
}
// 牧场的日常（ranch_life.py）：羊毛、风筝、告示板这些小物件，和趴着数羊的大麦。返回 true 表示画完了。
function farm(art,c,s,u,v,t,ids,face) {
  const {rect,oval,line,sprite}=art
  const k=s.id, dark='#352536', wood='#80503a'
  if(k.startsWith('farm_wool')){
    if(k!=='farm_wool2'){rect(u-2,v-15,5,16,dark);rect(u-1,v-14,3,14,wood)}
    else for(let j=-3;j<4;j++)line(u+j*4,v+3,u+j*5,v-6,'#c9b05e',2)
    const y=k==='farm_wool2'?v-1:v-11
    oval(u-4,y,5,4,'#e6dfd0');oval(u+4,y,5,4,'#e6dfd0');oval(u,y-2,6,5,'#fffcf0')
  }else if(k==='farm_kite')kite(art,u-14,v-46+Math.sin(t*2)*1.5,t)
  else if(k==='farm_board'){
    for(const x of [-13,10])rect(u+x,v-24,3,25,dark)
    rect(u-18,v-33,36,20,dark);rect(u-17,v-32,34,18,wood);rect(u-20,v-36,40,4,'#985337')
    rect(u-14,v-29,9,8,'#fff6dc');rect(u-3,v-30,8,10,'#f5dca1');rect(u+7,v-28,8,9,'#d8ecf6')
    rect(u+8,v-22,4,2,'#3f7fc4')
  }else if(k==='farm_well'){
    rect(u-13,v-34,3,30,dark);rect(u+10,v-34,3,30,dark);rect(u-18,v-40,36,8,'#8a4a38');rect(u-15,v-43,30,4,'#a85c44')
    line(u,v-32,u,v-14,'#d8c49a',1.5);oval(u,v-4,16,8,'#5d5557');oval(u,v-6,13,6,'#8d8480');oval(u,v-6,10,4,'#2f5f74')
    for(const [x,z] of [[21,1],[30,.7]]){rect(u+x-4*z,v-8*z,8*z,9*z,dark);rect(u+x-3*z,v-7*z,6*z,7*z,'#b98a5a')}
  }else if(k==='farm_hay'){
    oval(u,v-2,24,8,'#8d7434');oval(u,v-13,22,16,'#d9b04c');oval(u-3,v-18,15,10,'#efcd6c')
    for(let j=0;j<9;j++)line(u-17+j*4,v-8-(j*7)%14,u-14+j*4,v-13-(j*7)%14,'#b98d34',1)
    oval(u+9,v-6,6,5,'#8d7434')
  }else if(k==='farm_trough'){
    rect(u-22,v-12,44,13,dark);rect(u-21,v-11,42,11,wood);rect(u-19,v-11,38,5,'#4f9cc0')
    rect(u-12+Math.sin(t)*4,v-10,9,1,'#c8f0ff')
  }else if(k==='farm_scarecrow'){
    rect(u-1,v-30,3,31,wood);rect(u-15,v-25,31,3,wood);rect(u-8,v-26,17,17,'#e0b63c');rect(u-15,v-26,8,7,'#e0b63c');rect(u+8,v-26,8,7,'#e0b63c')
    oval(u,v-34,6,6,'#ecd9a2');rect(u-3,v-35,2,2,dark);rect(u+2,v-35,2,2,dark)
    rect(u-9,v-40,19,3,'#8d7434');rect(u-5,v-45,11,6,'#b98d34')
    rect(u+4,v-22,1,5,'#4f8a3f');oval(u+4,v-23,2.5,2.5,'#f08aa0')
  }else if(s.trainer!=null){
    // 小豆把风筝放上了天：一根长线从手里牵上去。
    if(s.kite){
      const x=u+30+Math.sin(t*.8)*7,y=v-88+Math.sin(t*1.3)*4
      c.save();c.globalAlpha=.75;line(u+5,v-14,x,y+9,'#f4f1e4',.9);c.restore()
      kite(art,x,y,t)
    }
    art.hero(art.dressed(s.trainer,s.outfit),u,v,face,null,k==='farm_kid'?.82:.95)
    if(s.call&&!art.talking){
      const y=v-44+Math.abs(Math.sin(t*4))*-5
      rect(u-4,y-2,8,17,'#253342');rect(u-3,y-1,6,15,'#ffda4a');rect(u-3,y+8,6,2,'#253342')
    }
  }else{
    const size=art.imgs[ids[s.form]+'Idle']?.bounds
    const scale=size?Math.min(2,30/Math.max(size.width,size.height)):1
    sprite(ids[s.form],u,v,k==='farm_dog'?6:2,'Idle',scale)
    if(s.blanket){oval(u+1,v-8,11,6,'#7b5a86');oval(u+1,v-9,10,5,'#c59ad0');for(const x of [-5,0,5])rect(u+x,v-13,2,8,'#fff1d0')}
    if(s.call&&!art.talking){
      const y=v-44+Math.abs(Math.sin(t*4))*-5
      rect(u-4,y-2,8,17,'#253342');rect(u-3,y-1,6,15,'#ffda4a');rect(u-3,y+8,6,2,'#253342')
    }
  }
  return true
}
function kite({rect,line,oval},x,y,t) {
  for(let j=-9;j<=9;j++){const w=9-Math.abs(j);if(w)rect(x-w*.8,y+j,w*1.6,1,j<0?'#5fb2ee':'#3f86cf')}
  line(x,y-9,x,y+9,'#dcefff',1);line(x-7,y,x+7,y,'#dcefff',1)
  for(let j=0;j<4;j++)oval(x+Math.sin(t*3+j)*2.5,y+13+j*5,1.8,1.3,j%2?'#ffda79':'#f28a7a')
  rect(x+2,y+20,5,4,'#fff6dc')
}
// 快龙救援的计时按镜头分开记（opts.slot，缺省 0）：两个镜头看不同区域时不会互相把计时重置。
const rescues=[]
// opts.rain=false：雨滴交给 fx.rain（带水花的粒子池），这里只画雨天的色调、薄雾和快龙。
export function weather(art,c,trip,z,view,t,ids,opts={}) {
  const {x,y,w,h}=view
  const {rect,oval,line,sprite}=art
  // 海边（look.coast）的雷雨里快龙出海救援。
  const key=trip.sky==='雷雨'&&look(z).coast?z:-1
  const slot=opts.slot??0
  if(key!==rescues[slot]?.key)rescues[slot]={key,start:t+2.5}
  const rescue=rescues[slot]
  // 城外雾林的故事：走散时浓雾把画面四周都盖住，只看得清身边；之后只剩双弹瓦斯和幼崽身边那一团。
  if(trip.fog===2){
    const u=x+w/2,v=y+h/2,g=c.createRadialGradient(u,v,50,u,v,Math.max(w,h)*.55)
    g.addColorStop(0,'#dbe6ea30');g.addColorStop(.45,'#d3e0e6a0');g.addColorStop(1,'#cbdae1ee')
    c.fillStyle=g;c.fillRect(x,y,w,h)
    for(let i=0;i<9;i++)oval(x+(i*73+t*10)%(w+120)-60,y+((i*127)%h),92,10,'#f4fbff2e')
  }else if(trip.fog===1){
    const s=trip.spots.find(s=>s.id==='fog_lead')
    if(s){
      const u=s.x*24+12,v=s.y*24,g=c.createRadialGradient(u,v,10,u,v,170)
      g.addColorStop(0,'#dbe6ea78');g.addColorStop(.6,'#d3e0e64a');g.addColorStop(1,'#d3e0e600')
      c.fillStyle=g;c.fillRect(u-170,v-170,340,340)
      for(let i=0;i<5;i++)oval(u-90+(i*47+t*7)%180,v-56+i*27,58,8,'#f4fbff2a')
    }
  }
  if(trip.sky==='薄雾'){
    rect(x,y,w,h,'#ccdbe334')
    for(let i=0;i<8;i++)oval(x+(i*69+t*9)%(w+90)-45,y+((i*131)%h),87,9,'#f2ffff21')
  }else if(trip.sky!=='晴'){
    const storm=trip.sky==='雷雨'
    rect(x,y,w,h,storm?'#0924494a':'#183d5625')
    if(opts.rain!==false)for(let j=0;j<(storm?135:72);j++){
      const u=x+((j*81.2+t*38)%w),v=y+((j*173.7+t*(170+j%3*20))%h)
      line(u,v,u-2,v-6,'#d7f2ff66',.8)
    }
    // 风暴里快龙出海救援：每场雷雨、每片海边只飞过一次，从高处斜着掠向海面。
    const k=(t-rescue.start)/6
    if(key>=0&&k>=0&&k<=1){
      const u=x-60+(w+120)*k,v=y+h*(.12+.1*k)+Math.sin(t*3)*4
      oval(u+30,y+h*.55+k*h*.15,26*(1-k*.4),6,'#0000002a')
      sprite(ids.dragonite,u,v,6,'Walk',.9-.25*k)
    }
  }
  for(const mark of trip.marks){
    if(!mark||mark[0]!==z)continue
    const u=mark[1]*24+12,v=mark[2]*24+12
    rect(u,v-30,2,30,'#463541');rect(u+2,v-30,15,10,'#f7895f');rect(u+2,v-30,15,2,'#ffe99d')
  }
}
