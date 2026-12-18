const { chromium } = require('playwright-core')
const { strict: assert } = require('node:assert')
const path = require('node:path')
const url = process.argv[2] || 'http://127.0.0.1:18884/'
const errors = []
const shot = (p,name) => p.screenshot({ path:path.join(__dirname,'../../build/prologue-check/wild-'+name+'.png') })
const click = (p,id) => p.locator('#'+id).click({timeout:5000})
async function screen(browser,mobile) {
  const p=await browser.newPage(mobile ? {viewport:{width:390,height:844},isMobile:true,hasTouch:true} :
    {viewport:{width:1060,height:670}})
  p.setDefaultTimeout(7000)
  // 新手教程另有检查；这里先标记看过，免得提示卡挡住按钮。
  await p.addInitScript(()=>{ for(const k of ['keyboard','touch','pad']) try{localStorage.setItem('summer.tutorial.story.'+k,'1')}catch{} })
  p.on('pageerror',e=>{errors.push(e.message); if(errors.length<4) console.log(e.stack)})
  p.on('response',r=>{if(r.status()>=400) errors.push(r.url())})
  // Observe accepted snapshots even when the browser changes to the local data channel.
  await p.route('**/game.js',async route=>{
    const response=await route.fetch()
    const body=(await response.text()).replace('state = data', 'state = window.testRoom = data')
    await route.fulfill({response,body})
  })
  return p
}
// 钓鱼：等浮漂猛沉（轻点时不提竿），提竿，再用拉线机器人收线。机器人照着 #reelGame 上的数字按住 / 松开，
// 手机用按住 #reel（pointer 事件），电脑用空格键。返回收获：'loot' / 'mon' / 'gone' / 'miss'（没拉上来）。
async function reelBot(p,how){
  const box=await p.locator('#reel').boundingBox()
  if(how!=='key') await p.mouse.move(box.x+box.width/2,box.y+box.height/2)
  let down=false, last=null
  const press=async want=>{
    if(want===down) return
    down=want
    if(how==='key') await (want?p.keyboard.down(' '):p.keyboard.up(' '))
    else await (want?p.mouse.down():p.mouse.up())
  }
  for(let n=0;n<600;n++){
    const s=await p.evaluate(()=>{const g=document.querySelector('#reelGame.show');return g?{...g.dataset}:null})
    if(s) last=s
    if(!s || s.result) break
    const fish=+s.fish, zone=+s.zone, size=+s.size, vel=+s.vel
    await press(zone+size/2+vel*Math.abs(vel)/6<fish)
    await p.waitForTimeout(20)
  }
  await press(false)
  return last
}
async function fishOnce(p,how,shots){
  // 浮漂和拉线按 requestAnimationFrame 走，后台标签页不跑：先切到前台。
  await p.bringToFront()
  await p.waitForSelector('#reel:not([hidden])',{timeout:40000})
  // 评审 C9：以前先最多等 8 秒轻点再等咬钩，轻点没抓到时这 8 秒会把咬钩窗口（不到一秒）整个吃掉；
  // 截图也夹在咬钩和按键之间。现在每帧在页面里看，轻点或咬钩谁先来都立刻返回；咬钩后先按，再截图。
  const cue=()=>p.waitForFunction(()=>{const r=document.querySelector('#reel');return r?.classList.contains('gold')?'gold':r?.dataset.bob==='nibble'?'nibble':''},null,{polling:'raf',timeout:40000}).then(h=>h.jsonValue())
  // 收获序号落地前不会变：先读好，咬钩后不再多一次往返。
  const haul=await p.evaluate(()=>window.testRoom.scene.haul?.[0]??0)
  const seen=await cue()
  if(seen==='nibble') {
    if(shots) await shot(p,shots+'-nibble')
    await p.waitForSelector('#reel.gold',{timeout:20000,state:'attached'})
  } else if(shots) console.log('nibble not caught')
  // 咬钩窗口不到一秒：跳过可点性检查，立刻按。
  if(how==='key') await p.keyboard.press('e')
  else await p.locator('#reel').click({force:true,noWaitAfter:true})
  if(!await p.waitForSelector('#reelGame.show',{timeout:2500}).then(()=>true,()=>false))
    return 'miss:'+(await p.evaluate(()=>window.testRoom.scene.notice?.[1]))
  const bot=reelBot(p,how)
  if(shots) {
    await shot(p,shots+'-plunge')
    await p.waitForTimeout(1500)
    await shot(p,shots+'-reel')
  }
  const local=await bot
  await p.waitForSelector('#reel',{state:'hidden',timeout:20000})
  const after=await p.evaluate(()=>window.testRoom.scene.haul)
  if(!after || after[0]===haul) return 'lost:'+(local?.result||'?')+':'+(await p.evaluate(()=>window.testRoom.scene.notice?.[1]))
  await p.waitForSelector('#haulCard.show',{timeout:3000})
  if(shots) await shot(p,shots+'-haul-'+after[2])
  return after[2]
}
const play=async (p,index)=>{
  await click(p,'pick'+index)
  await click(p,'ok')
  await p.waitForSelector('#atlas')
}
async function test() {
  // 屋子的运行时下标 = 野外片数 + 在 ROOM_TABLE 里的位置（第一章追加了野外，屋子整体后移）。
  const OUT=(await (await fetch(url+'info.json')).json()).field.zones.length
  const LAB=OUT, PHOTO=OUT+1, TACKLE=OUT+2
  const browser=await chromium.launch({channel:'chrome',args:['--enable-unsafe-swiftshader','--disable-background-timer-throttling']})
  try {
    const a=await screen(browser,false), b=await screen(browser,true)
    if (process.argv.includes('--build')) {
      // 构建号握手（评审 C1）：让这页的 info.json 带一个和服务端不一样的构建号，冒充旧版页面。
      // 第一次入房：提示「游戏已更新，正在刷新…」并刷新；刷新后还对不上：「更新中，请稍候」，不再进房间。
      await a.route('**/info.json',async route=>{
        const response=await route.fetch()
        const info=await response.json()
        await route.fulfill({response,json:{...info,build:'stale-test'}})
      })
      let loads=0
      a.on('load',()=>loads++)
      const sent=[]
      a.on('websocket',ws=>ws.on('framesent',f=>sent.push(String(f.payload))))
      await a.goto(url+'?world=1')
      await a.waitForSelector('#explore')
      await click(a,'explore')
      // 提示一闪就刷新了（等 0 秒），这里看页面确实重新加载了、防循环的记数记下了一次。
      for(let k=0;k<50 && loads<2;k++) await a.waitForTimeout(100)
      assert.equal(loads,2)
      await a.waitForSelector('#explore')
      const marks=await a.evaluate(()=>Object.keys(sessionStorage).filter(k=>k.startsWith('prologue.reload.')).map(k=>sessionStorage[k]))
      assert.deepEqual(marks,['1'])
      await a.waitForSelector('#explore')
      await click(a,'explore')
      await a.waitForSelector('#buildStale[data-action=wait]')
      assert.match(await a.locator('#buildStale').innerText(),/更新中，请稍候/)
      // 旧版页面只发过入房请求，没发任何游戏操作；也没进房间。
      assert(sent.every(m=>m.includes('"t":"prologue"')),sent.join('\n'))
      assert.equal(await a.locator('#roomcode').count(),0)
      await a.waitForTimeout(1500)
      assert.equal(loads,2)
      // 构建号对得上的页面照常进房间。
      await b.goto(url+'?world=1')
      await b.waitForSelector('#explore')
      await click(b,'explore')
      await b.waitForSelector('#roomcode')
      assert.deepEqual(errors,[])
      console.log('BUILD PASS')
      return
    }
    if (process.argv.includes('--interiors')) {
      await a.route('**/art.js',async route=>{
        const response=await route.fetch()
        await route.fulfill({response,body:(await response.text())+'\nexport const palette={rect,oval,line,glow,bake,rnd}'})
      })
      await a.setViewportSize({width:1400,height:596})
      await a.goto(url+'?world=1')
      await a.waitForSelector('#explore')
      await a.evaluate(async()=>{
        const art=await import('./art.js')
        const places=await import('./places.js')
        const info=await (await fetch('./info.json')).json()
        const out=info.field.zones.length
        const rooms=await Promise.all(info.field.rooms.map(async (name,n)=>{
          const data=await (await fetch('./region-'+(out+n)+'.json')).json()
          return {name,canvas:places.interior(art.palette,n,data.furniture)}
        }))
        const sheet=document.createElement('div')
        sheet.style='display:grid;grid-template-columns:repeat(5,280px);width:1400px;height:596px;position:fixed;z-index:9999;inset:0;background:#122631;color:#ffdfb8;text-align:center;padding:10px 0'
        document.body.appendChild(sheet)
        for(const {name,canvas} of rooms) {
          const item=document.createElement('div')
          item.append(canvas,document.createElement('br'),name)
          sheet.appendChild(item)
        }
      })
      await shot(a,'interiors')
      assert.deepEqual(errors,[])
      console.log('INTERIORS PASS')
      return
    }
    await a.goto(url+'?world=1')
    await a.waitForSelector('#explore')
    assert.equal(a.url(),url)
    assert.equal(await a.locator('#create').count(),0)
    await shot(a,'home')
    await click(a,'explore')
    await a.waitForSelector('#roomcode')
    const invite=new URL(a.url())
    invite.searchParams.set('chapter','2')
    await b.goto(invite.href)
    await b.waitForSelector('#roomcode')
    assert.equal(b.url(),a.url())
    await b.fill('#name','小安')
    await a.fill('#name','小蓝')
    await click(b,'ready')
    await click(a,'ready')
    await Promise.all([play(a,0),play(b,2)])
    await b.waitForTimeout(350)
    await shot(a,'town')
    await shot(b,'mobile')
    if (process.argv.includes('--trip')) {
      const check=async(p,name)=>{
        await p.waitForTimeout(260)
        await shot(p,'trip-'+name)
        assert.deepEqual(errors,[])
        if(await p.locator('#fieldSheet[open]').count())assert(await p.locator('#fieldSheet').evaluate(el=>el.scrollWidth<=el.clientWidth))
      }
      // 点「手记」里的地点后，服务器让训练家先走到地点旁边，走到了才弹出 #point。
      // 走路按服务器时钟（每轮固定推进 75ms，实际约 80 像素/秒），沉船湾从网边走到断桅约 13 格、5～6 秒，
      // 默认 7 秒超时只剩一秒余量，机器一忙就超时。这里按走路时间给足余量。
      const reach=p=>p.waitForSelector('#point',{timeout:25000})
      await b.waitForSelector('#tripButton')
      await click(b,'wildBook')
      await check(b,'team')
      await click(b,'boxTab')
      await check(b,'box')
      await click(b,'closeSheet')
      await click(b,'tripButton')
      await check(b,'guide')
      await click(b,'memoryPage')
      await check(b,'album')
      await click(b,'friendsPage')
      await check(b,'peer')
      await click(b,'duel')
      await a.waitForSelector('#acceptTrip')
      await check(a,'invite')
      await click(a,'acceptTrip')
      await Promise.all([a,b].map(p=>p.waitForSelector('.engine.active',{timeout:50000})))
      await check(b,'duel')
      await click(a,'retreat')
      await b.waitForSelector('#tripButton')
      await click(b,'tripButton')
      await b.locator('[data-site="tide"]').click()
      await reach(b)
      await check(b,'gym')
      await b.locator('[data-resolve="coop"]').click()
      await click(a,'acceptTrip')
      await Promise.all([a,b].map(p=>p.waitForSelector('.engine.active',{timeout:30000})))
      await check(b,'coop')
      await click(b,'retreat')
      await b.waitForSelector('#tripButton')
      await check(b,'outside')
      await click(b,'atlas')
      await b.locator('#exits button').filter({hasText:'沉船湾'}).click()
      await b.waitForFunction(()=>window.testRoom.players[1].region===11,null,{timeout:18000})
      await b.waitForTimeout(550)
      for(const p of [a,b]){await click(p,'clock');await click(p,'morning')}
      await b.waitForFunction(()=>window.testRoom.scene.trip.low)
      await click(b,'tripButton')
      await check(b,'nets')
      await b.locator('[data-site="net0"]').click()
      await reach(b)
      await check(b,'rescue')
      await b.locator('[data-resolve="help"]').click()
      await b.waitForFunction(()=>window.testRoom.scene.trip.stats.rescues===1)
      await b.reload()
      await b.waitForSelector('#tripButton')
      await check(b,'bay')
      assert.equal(await b.evaluate(()=>window.testRoom.scene.trip.stats.rescues),1)
      assert(!await b.evaluate(()=>window.testRoom.scene.trip.spots.some(s=>s.id==='net0')))
      await click(b,'tripButton')
      await b.locator('[data-site="bay"]').click()
      await reach(b)
      await check(b,'boss')
      console.log('TRIP PASS')
      return
    }
    if (process.argv.includes('--bag')) {
      const bag=async p=>p.evaluate(()=>window.testRoom.scene.bag)
      await a.keyboard.press('b')
      await a.waitForSelector('#inventory')
      // 衣柜：还没买衣服时只有「原本的样子」，而且是穿着的。
      assert.equal(await a.locator('#wardrobe [data-outfit=""][aria-pressed="true"]').count(),1)
      await shot(a,'bag-desktop')
      await click(a,'closeSheet')
      await click(b,'clock')
      await shot(b,'bag')
      await b.locator('#exits button').filter({hasText:'道具商店'}).click()
      await b.waitForSelector('#shop')
      await shot(b,'supplies')
      // 货架：原来的几样排在前面，后面是追加的货、服装和一行今日特价（shop.py）。
      assert.equal(await b.locator('#shop .itemRow.special').count(),1)
      // 要的徽章比手里多的货一律禁用；每家店都卖一套服装。
      for(const row of await b.locator('#shop .itemRow.locked').all()) assert(await row.locator('button').isDisabled())
      assert.equal(await b.locator('#shop .itemRow').filter({hasText:'服装'}).count()>=1,true)
      await b.locator('[data-buy="1"]').click()
      await b.waitForFunction(()=>window.testRoom.scene.bag.balls===15)
      assert.equal(await b.evaluate(()=>window.testRoom.scene.coins),8)
      assert(await b.isDisabled('[data-buy="1"]'))
      assert(await b.isDisabled('[data-buy="3"]'))
      await shot(b,'purchased')
      await b.locator('[data-buy="2"]').click()
      await b.waitForFunction(()=>window.testRoom.scene.bag.bait===1)
      assert.equal((await bag(a)).balls,10)
      await click(b,'closeSheet')
      await click(b,'clock')
      await b.locator('[data-toggle="autoBait"]').click()
      await b.waitForFunction(()=>!window.testRoom.scene.bag.autoBait)
      await click(b,'closeSheet')
      await b.reload()
      await b.waitForSelector('#clock')
      assert.equal((await bag(b)).balls,15)
      assert.equal((await bag(b)).autoBait,false)
      await b.setViewportSize({width:320,height:568})
      await click(b,'clock')
      await shot(b,'bag-small')
      assert(await b.locator('#fieldSheet').evaluate(el=>el.scrollWidth===el.clientWidth))
      await click(b,'closeSheet')
      await click(a,'clock')
      await a.locator('#exits button').filter({hasText:'麦子'}).click()
      await click(a,'purchase')
      await a.waitForFunction(()=>window.testRoom.scene.bag.bread===1)
      await click(a,'closeSheet')
      await click(a,'clock')
      await click(a,'eatBread')
      await a.waitForFunction(()=>window.testRoom.scene.sprint>80)
      assert.equal((await bag(a)).bread,0)
      await shot(a,'bag-sprint')
      // 电脑上钓一次：E 提竿，空格按住收线。钓到什么都不会直接入册，球也不会少。
      if(await a.locator('#fieldSheet[open]').count()) await click(a,'closeSheet')
      await click(a,'clock')
      await a.locator('#exits button').filter({hasText:'去钓鱼'}).click()
      const got=await fishOnce(a,'key','bag')
      console.log('bag fishing:',got)
      // 评审 C3：拉线时键盘 Esc、B 都能剪线（B 这时不开背包），剪了不给收获。
      for(const key of ['Escape','b']){
        const before=await a.evaluate(()=>window.testRoom.scene.haul?.[0]??0)
        await click(a,'clock')
        await a.locator('#exits button').filter({hasText:'去钓鱼'}).click()
        await a.bringToFront()
        await a.waitForSelector('#reel.gold',{timeout:40000,state:'attached'})
        await a.keyboard.press('e')
        await a.waitForSelector('#reelGame.show',{timeout:2500})
        await a.keyboard.press(key)
        await a.waitForSelector('#reel',{state:'hidden',timeout:5000})
        assert.equal(await a.locator('#fieldSheet[open]').count(),0,key)
        // 收获提示过一阵会从视图里消失（序号变 0），只要不是新的序号就说明没给收获。
        const after=await a.evaluate(()=>window.testRoom.scene.haul?.[0]??0)
        assert(after===0||after===before,key+' '+after)
        assert.equal(await a.locator('#haulCard.show').count(),0,key)
      }
      assert.equal(await a.evaluate(()=>window.testRoom.scene.book.length),1)
      assert((await bag(a)).balls>=10)
      assert.equal((await bag(b)).balls,15)
      assert.deepEqual(errors,[])
      console.log('BAG PASS')
      return
    }
    if (process.argv.includes('--life')) {
      const go=async(p,label)=>{
        await click(p,'atlas')
        await p.locator('#exits button').filter({hasText:label}).first().click()
      }
      const enter=async(p,z,id)=>{
        await p.waitForFunction(([z,id])=>window.testRoom.players[id].region===z &&
          document.querySelector('#atlas:not(:disabled)'),[z,id],{timeout:22000})
        await p.waitForTimeout(550)
      }
      await click(b,'inspectPlace')
      await b.waitForSelector('#conversation')
      await shot(b,'resident')
      await click(b,'closeSheet')
      await go(b,'老汀')
      await click(b,'purchase')
      await b.waitForFunction(()=>window.testRoom.scene.bag.bait===1)
      assert.equal(await b.evaluate(()=>window.testRoom.scene.coins),24)
      assert.equal(await a.evaluate(()=>window.testRoom.scene.coins),30)
      await shot(b,'shop')
      await click(b,'closeSheet')
      await go(b,'去钓鱼')
      await b.waitForSelector('#reel:not([hidden])',{timeout:20000})
      assert.equal(await b.evaluate(()=>window.testRoom.scene.bag.bait),0)
      await shot(b,'line')
      // 带着香饵：轻点、猛沉、拉线、收获卡片各截一张。钓上什么都不直接入册。
      const got=await fishOnce(b,'touch','life')
      console.log('life fishing:',got)
      // 评审 C2：窄屏上「剪线」不能被摇杆或别的按钮盖住。拉线时屏幕上的东西都摆出来（剪线、收线键、摇杆、动作区）再量。
      const size=b.viewportSize()
      for(const [w,h] of [[320,568],[375,812],[390,844]]){
        await b.setViewportSize({width:w,height:h})
        const hits=await b.evaluate(()=>{
          const cut=document.getElementById('cutLine'), reel=document.getElementById('reel')
          const was=[cut.hidden,reel.hidden]
          cut.hidden=reel.hidden=false
          const r=cut.getBoundingClientRect(), out=[]
          if(r.left<0||r.right>innerWidth||r.bottom>innerHeight) out.push('offscreen')
          for(const el of document.querySelectorAll('#ui button, #ui .stick')){
            if(el===cut||!el.offsetParent) continue
            const o=el.getBoundingClientRect()
            const x=Math.min(r.right,o.right)-Math.max(r.left,o.left), y=Math.min(r.bottom,o.bottom)-Math.max(r.top,o.top)
            if(x>0&&y>0) out.push((el.id||el.className)+' '+Math.round(x)+'x'+Math.round(y))
          }
          ;[cut.hidden,reel.hidden]=was
          return out
        })
        assert.deepEqual(hits,[],w+'x'+h)
      }
      await b.setViewportSize(size)
      // 香饵抛竿时用掉；杂物可能又钓回 1 个。
      assert(await b.evaluate(()=>window.testRoom.scene.bag.bait)<=1)
      assert.equal(await b.evaluate(()=>window.testRoom.scene.book.length),1)
      assert(await b.evaluate(()=>window.testRoom.scene.bag.balls)>=10)
      for(const p of [a,b]){
        await click(p,'clock')
        await click(p,'evening')
      }
      await a.waitForFunction(()=>window.testRoom.scene.minutes>=1200)
      await b.waitForFunction(()=>window.testRoom.scene.minutes>=1200)
      await a.waitForTimeout(2700)
      await shot(a,'night')
      await go(a,'旧照相馆')
      await enter(a,PHOTO,0)
      await shot(a,'studio')
      await go(a,'出门')
      await enter(a,9,0)
      await a.keyboard.down('d')
      await a.waitForTimeout(525)
      await a.keyboard.up('d')
      await a.waitForTimeout(260)
      // 动作键会粘住上一个目标（门），亮光要明显更近才换过去：没换就再往右挪一小步。
      const glint=a.locator('#inspectPlace').filter({hasText:'调查亮光'})
      for(let n=0;n<5 && !await glint.isVisible();n++){
        await a.keyboard.down('d')
        await a.waitForTimeout(110)
        await a.keyboard.up('d')
        await a.waitForTimeout(300)
      }
      await shot(a,'secret')
      await glint.click()
      await b.waitForFunction(()=>window.testRoom.scene.routes.length===1)
      await go(b,'芦苇隧道')
      await enter(b,7,1)
      await shot(b,'lake')
      await go(b,'芦苇隧道')
      await enter(b,9,1)
      await go(b,'渔具铺')
      await enter(b,TACKLE,1)
      await shot(b,'fishshop')
      await go(b,'自助柜台')
      const coins=await b.evaluate(()=>window.testRoom.scene.coins)
      await click(b,'purchase')
      await b.waitForFunction(c=>window.testRoom.scene.coins===c-6,coins)
      await click(b,'closeSheet')
      assert.deepEqual(errors,[])
      console.log('LIFE PASS')
      return
    }
    if (process.argv.includes('--places')) {
      const waitRegion=async(p,n,id)=>{
        await p.waitForFunction(([n,id])=>window.testRoom?.players[id].region===n &&
          document.querySelector('#atlas:not(:disabled)'),[n,id],{timeout:20000})
        await p.waitForTimeout(480)
      }
      await b.touchscreen.tap(45,308)
      await waitRegion(b,LAB,1)
      await shot(b,'room')
      assert.equal(await a.evaluate(()=>window.testRoom.players[0].region),9)
      assert.equal(await b.evaluate(()=>window.testRoom.scene.wild.length),0)
      await b.touchscreen.tap(195,332)
      await b.waitForFunction(lab=>window.testRoom.scene.finds.includes(lab),LAB)
      await shot(b,'clue')
      await b.reload()
      await waitRegion(b,LAB,1)
      await b.keyboard.down('s')
      await b.waitForTimeout(1300)
      await b.keyboard.up('s')
      await click(b,'inspectPlace')
      await waitRegion(b,9,1)
      await b.touchscreen.tap(120,517)
      await b.waitForFunction(()=>!!window.testRoom.scene.notice)
      await shot(b,'fruit')
      await b.waitForTimeout(2400)
      await click(b,'atlas')
      await shot(b,'routes')
      await b.locator('#exits button').filter({hasText:'沉船湾'}).click()
      await waitRegion(b,11,1)
      await shot(b,'bay')
      await a.waitForFunction(()=>window.testRoom.players[1].region===11)
      await click(a,'atlas')
      await shot(a,'split-map')
      await click(a,'closeSheet')
      await a.mouse.click(120,140)
      await a.waitForTimeout(300)
      await a.keyboard.down('w')
      await a.waitForTimeout(800)
      await a.keyboard.up('w')
      assert.deepEqual(errors,[])
      console.log('ROOMS PASS')
      return
    }
    // 没有等级碾压：不能直投，只能对战；没有树果按钮。
    assert(await a.isDisabled('#throwBall'))
    assert(await a.isEnabled('#challenge'))
    assert.equal(await a.locator('#berry').count(),0)
    assert.match(await b.innerText('#wildFocus'),/先对战/)
    await shot(b,'prepared')
    if (process.argv.includes('--battle')) {
      await click(b,'challenge')
      await b.waitForSelector('#encounterBar')
      await a.waitForFunction(()=>window.testRoom.players[1].battling)
      assert.equal(await a.evaluate(()=>window.testRoom.scene.kind),'field')
      const origin=await a.evaluate(()=>window.testRoom.players[0].pos[0])
      await a.keyboard.down('a')
      await a.waitForTimeout(710)
      await a.keyboard.up('a')
      assert(await a.evaluate(()=>window.testRoom.players[0].pos[0]) < origin - 15)
      await shot(a,'peer')
      await b.waitForSelector('.engine.active',{timeout:40000})
      await shot(b,'battle')
      assert.equal(await b.locator('#catchFight').count(),0)
      await b.waitForSelector('[data-kind=wildResult]',{timeout:120000})
      let result=await b.evaluate(()=>window.testRoom.scene)
      // 自动对战不保证赢：输了不会趴下，换个回合再打，最多三次。
      for(let n=0;n<2 && result.result!=='victory';n++){
        assert.equal(await b.locator('.downHint').count(),0)
        await click(b,'ok')
        await b.waitForSelector('#challenge:enabled',{timeout:15000})
        await click(b,'challenge')
        await b.waitForSelector('[data-kind=wildResult]',{timeout:120000})
        result=await b.evaluate(()=>window.testRoom.scene)
      }
      console.log(result)
      assert.equal(result.result,'victory')
      assert(await b.isVisible('.downHint'))
      assert(result.gained>0)
      // 结算清单：每只队伍成员一行，规则说明一行；经验条走完后按钮变成「继续」。
      assert.equal(await b.locator('.gainRow').count(),result.growth.length)
      assert(await b.isVisible('.shareRule'))
      await b.waitForFunction(()=>!/快进/.test(document.querySelector('#ok').textContent),null,{timeout:10000})
      await shot(b,'result')
      if (result.after.form!==result.before.form) {
        await click(b,'ok')
        await b.waitForSelector('#evoCeremony')
        await b.waitForSelector('#evoCeremony .evoOk:enabled',{timeout:10000})
        await shot(b,'evolution')
        await b.keyboard.press('Enter')
      } else await click(b,'ok')
      await b.waitForSelector('#wildBook')
      if (result.after.form!==result.before.form) {
        await b.waitForTimeout(360)
        await shot(b,'evolved-field')
        assert.equal(await b.evaluate(()=>window.testRoom.players[1].lead),result.after.form)
      }
      // 它趴在原地：赢家投球，挣脱了还能再投。
      await b.waitForFunction(()=>document.querySelector('#wildFocus').textContent.match(/投球 \d+%|靠近投球|没球/))
      await shot(b,'knocked-down')
      for(let n=0;n<8 && await b.evaluate(()=>window.testRoom.scene.book.length)<2;n++){
        await b.waitForSelector('#throwBall:enabled')
        await click(b,'throwBall')
        await b.waitForTimeout(1400)
      }
      assert.equal(await b.evaluate(()=>window.testRoom.scene.book.length),2)
      const spent=10-await b.evaluate(()=>window.testRoom.scene.bag.balls)
      assert(spent>=1)
      await click(b,'wildBook')
      await shot(b,'grown')
      // 新抓的那只设为随行：点它弹出小菜单 →「设为随行」（不在队里就先从电脑箱入队）。
      if (!await b.evaluate(()=>window.testRoom.scene.trip.party.includes(1))) {
        await click(b,'boxTab')
        await b.locator('#wildList [data-mon="1"]').click()
        await b.locator('.monMenu [data-act="in"]').click()
        await b.waitForFunction(()=>window.testRoom.scene.trip.party.includes(1))
        await click(b,'teamTab')
      }
      await b.locator('#wildList [data-mon="1"]').click()
      await b.locator('.monMenu [data-act="lead"]').click()
      await b.waitForFunction(()=>window.testRoom.players[1].slot===1)
      await click(b,'closeSheet')
      await b.reload()
      await b.waitForSelector('#wildBook')
      assert.equal(await b.evaluate(()=>window.testRoom.scene.bag.balls),10-spent)
      assert.equal(await b.evaluate(()=>window.testRoom.scene.book[0].xp),result.after.xp)
      assert.equal(await b.evaluate(()=>window.testRoom.scene.book.length),2)
      assert.equal(await b.evaluate(()=>window.testRoom.players[1].slot),1)
      await click(b,'challenge')
      await b.waitForSelector('.engine.active',{timeout:35000})
      await click(b,'retreat')
      await b.waitForSelector('#wildBook')
      assert.equal(await b.evaluate(()=>window.testRoom.scene.book[1].xp),await b.evaluate(()=>window.testRoom.scene.book[1].floor))
      assert.deepEqual(errors,[])
      console.log('FIELD BATTLE PASS')
      return
    }
    // 不碾压时投球按钮是灰的，球不会少；第二只伙伴靠钓鱼拿到，继续测整理队伍。
    assert(await b.isDisabled('#throwBall'))
    assert.equal(await b.evaluate(()=>window.testRoom.scene.bag.balls),10)
    await click(b,'sneak')
    // 钓到伙伴要先对战、打倒再投球：一直钓到有伙伴被拽上岸为止。
    // 「去钓鱼」先走到水边再抛竿。走路放慢以后（6e0db53）从镇中心走过去要十几秒。
    let hooked=null
    for(let n=0;n<14 && !hooked;n++){
      await click(b,'clock')
      await b.locator('#exits button').filter({hasText:'去钓鱼'}).click()
      const got=await fishOnce(b,'touch',n?null:'default')
      console.log('cast',n,got)
      if(got==='mon') hooked=await b.evaluate(()=>window.testRoom.scene.wild.find(w=>w[17]===1))
      await b.waitForTimeout(400)
    }
    assert(hooked,'no creature hooked')
    assert.equal(await b.evaluate(()=>window.testRoom.scene.book.length),1)
    // 钓上来的只能先对战：投球按钮是灰的。
    await b.waitForFunction(id=>document.querySelector('#wildFocus').textContent.includes('先对战'),hooked[0])
    assert(await b.isDisabled('#throwBall'))
    await shot(b,'hooked')
    // 钓上来的水系常克制初始伙伴，自动对战可能连输几次：输了它回到岸边，再打。
    let fought=null
    for(let n=0;n<6 && fought?.result!=='victory';n++){
      if(n){ await click(b,'ok'); await b.waitForSelector('#challenge:enabled',{timeout:15000}) }
      await click(b,'challenge')
      if(!n) {
        await b.waitForSelector('.engine.active',{timeout:40000})
        await b.waitForTimeout(1500)
        await shot(b,'hooked-battle')
      }
      await b.waitForSelector('[data-kind=wildResult]',{timeout:120000})
      if(!n) await shot(b,'hooked-result')
      fought=await b.evaluate(()=>window.testRoom.scene)
    }
    assert.equal(fought.result,'victory')
    await b.waitForFunction(()=>!/快进/.test(document.querySelector('#ok').textContent),null,{timeout:10000})
    if (fought.after.form!==fought.before.form) {
      await click(b,'ok')
      await b.waitForSelector('#evoCeremony .evoOk:enabled',{timeout:10000})
      await b.keyboard.press('Enter')
    } else await click(b,'ok')
    await b.waitForSelector('#wildBook')
    for(let n=0;n<8 && await b.evaluate(()=>window.testRoom.scene.book.length)<2;n++){
      await b.waitForSelector('#throwBall:enabled')
      await click(b,'throwBall')
      await b.waitForTimeout(1400)
    }
    await b.waitForSelector('#catchReward.show',{timeout:5000})
    await shot(b,'catch-popup')
    await b.locator('#catchReward .cr-card').click()
    await b.waitForFunction(()=>window.testRoom.scene.book.length===2)
    assert.equal((await b.evaluate(()=>window.testRoom)).scene.book.length,2)
    assert.equal((await a.evaluate(()=>window.testRoom)).scene.book.length,1)
    await click(b,'wildBook')
    await shot(b,'party')
    // 点一只伙伴弹出小菜单：寄存 → 电脑箱里入队 → 设为随行。
    const menu=async n=>{
      await b.locator('#wildList [data-mon="'+n+'"]').click()
      await b.locator('.monMenu').waitFor()
    }
    await menu(1)
    await shot(b,'party-menu')
    await b.locator('.monMenu [data-act="box"]').click()
    await b.waitForFunction(()=>window.testRoom.scene.trip.party.length===1)
    await click(b,'boxTab')
    await b.locator('#wildList [data-mon="1"]').waitFor()
    await shot(b,'box-stored')
    await menu(1)
    await b.locator('.monMenu [data-act="in"]').click()
    await b.waitForFunction(()=>window.testRoom.scene.trip.party.length===2)
    await click(b,'teamTab')
    await menu(1)
    await b.locator('.monMenu [data-act="lead"]').click()
    await b.waitForFunction(()=>JSON.stringify(window.testRoom.scene.trip.party)==='[1,0]')
    await b.locator('#wildList .partyLine:first-child em.lead').waitFor()
    await click(b,'closeSheet')
    await a.waitForFunction(()=>window.testRoom.players[1].slot===1)
    assert.equal((await a.evaluate(()=>window.testRoom)).players[1].slot,1)
    await b.reload()
    await b.waitForSelector('#atlas')
    assert.equal((await b.evaluate(()=>window.testRoom)).scene.book.length,2)
    assert.equal((await b.evaluate(()=>window.testRoom)).players[1].slot,1)
    if(!await b.evaluate(()=>window.testRoom.players[1].sneak)) await click(b,'sneak')
    await click(a,'atlas')
    await shot(a,'map')
    const x = (await b.evaluate(()=>window.testRoom)).players[1].pos[0]
    const stick=await b.locator('#stick').boundingBox()
    await b.mouse.move(stick.x+53,stick.y+53)
    await b.mouse.down()
    await b.mouse.move(stick.x+94,stick.y+53)
    await b.waitForTimeout(1150)
    await b.mouse.up()
    await b.waitForTimeout(230)
    assert((await b.evaluate(()=>window.testRoom)).players[1].pos[0]>x+20)
    assert((await b.evaluate(()=>window.testRoom)).players[1].sneak)
    await click(a,'closeSheet')
    await a.keyboard.down('w')
    await a.waitForTimeout(5100)
    await a.keyboard.up('w')
    await a.waitForTimeout(220)
    await shot(a,'road')
    console.log('split',(await a.evaluate(()=>window.testRoom)).players.map(p=>p.pos))
    assert((await a.evaluate(()=>window.testRoom)).players[0].pos[1]<470)
    await a.close()
    await b.close()
    const solo=await screen(browser,true)
    await solo.goto(url)
    await solo.waitForSelector('#explore')
    await shot(solo,'home-phone')
    await click(solo,'explore')
    await click(solo,'solo')
    await play(solo,1)
    await solo.waitForTimeout(500)
    await shot(solo,'solo')
    await solo.touchscreen.tap(195,280)
    await solo.waitForFunction(()=>document.querySelector('#wildFocus').textContent.includes('皮丘'))
    await solo.touchscreen.tap(195,224)
    await solo.waitForTimeout(1300)
    assert((await solo.evaluate(()=>window.testRoom)).players[0].pos[1]<550)
    assert((await solo.evaluate(()=>window.testRoom)).solo)
    assert.deepEqual(errors,[])
    console.log('Two trainers, catch, follow, reconnect, map, controls and solo OK')
  } finally {await browser.close()}
}
test().catch(e=>{console.error(e);process.exitCode=1})
