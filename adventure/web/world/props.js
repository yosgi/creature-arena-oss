// Sprites of things standing in the field: houses, trees, rocks and scenery, baked once per
// region.
import * as life from '../life.js'
import * as north from '../north.js'
import * as gyms from '../gyms.js'
import { station, signal, elderTree, clocktower, cityFacade } from '../places.js'
import { treeSprite, pineSprite, rockSprite } from '../flora.js'
import { MAPS } from '../maps/index.js'
import { art, index, look, landOf } from './catalog.js'

// Source rectangles follow each silhouette, including spires above the row boundary.
const houses = {
  lab:[8,0,402,397], tackle_shop:[413,23,414,374], bakery:[831,0,419,386],
  photo_studio:[0,404,415,405], herbalist:[416,413,420,397], hall:[837,386,417,423],
  dojo:[0,817,424,432], temple:[425,810,410,441], clock:[836,809,418,443]
}
const landscape = {
  oak:[0,0,418,388], ash:[424,0,408,386], maple:[833,0,421,389],
  fir:[53,389,314,388], rock:[419,410,397,347], cave:[830,394,424,379],
  mill:[416,772,313,482], station:[755,775,499,479]
}
const architecture = {
  gym_deepwood:'hall',gym_sandstone:'temple',
  city_gym:'clock',gym_gorge:'dojo',city_hall:'hall',city_exchange:'temple',
  city_market:'bakery',city_arcade:'photo_studio',city_row:'clock',
  red:'bakery',blue:'herbalist',clocktower:'clock'
}

// The ranch's three huts are thatched, each roof tinted differently by blending, since old Safari
// has no canvas filter.
const thatch={wool_shed:'#8a5fb8',dog_house:'#b8562e',cheese_house:'#e8b21e'}
function dyed(sheet,bounds,w,h,color) {
  return art.bake(w*2,h*2,g=>{
    g.imageSmoothingEnabled=true;g.imageSmoothingQuality='high'
    g.drawImage(sheet,...bounds,0,0,w*2,h*2)
    const fade=g.createLinearGradient(0,h*.9,0,h*1.35)
    fade.addColorStop(0,color+'70');fade.addColorStop(1,color+'00')
    g.globalCompositeOperation='source-atop';g.fillStyle=fade;g.fillRect(0,0,w*2,h*2)
  })
}

function scenery(c,kind,z,n) {
  const zone=look(z)
  const room=index.regionIds?.[n]?.split('.')[1]
  let name=architecture[kind] || kind
  let width=110,height=98,offset=0
  if(kind==='T'){
    if(zone.fruit||zone.persimmon||zone.frost)return false
    const autumn=zone.maple==='all'||(zone.maple==='some'&&n===1)
    name=zone.pine?'fir':autumn?'maple':n%2?'ash':'oak'
    width=(zone.pine?32:39)+n*3
    height=(zone.pine?51:41)+n*4
  }else if(kind==='R'){
    if(zone.frost||zone.lava||zone.soil||zone.crystal||n===0)return false
    name='rock'
    width=32
    height=24
  }else if(kind==='red'||kind==='blue'){
    if(houses[room])name=room
    if(room==='herder_hut'||thatch[room])name='herbalist'
    if(room==='shipwright')name='tackle_shop'
    if(name==='bakery')offset=-10
  }else if(kind==='mill'){
    width=79
    height=124
  }else if(kind==='cave'){
    height=80
  }else if(kind.startsWith('gym_')||['station','city_gym','city_exchange','city_hall'].includes(kind)){
    width=138
    height=124
  }
  const sheet=art.imgs[houses[name]?'world-houses':'world-landscape']
  const bounds=houses[name]||landscape[name]
  if(!sheet||!bounds)return false
  c.save()
  c.imageSmoothingEnabled=true
  c.imageSmoothingQuality='high'
  art.oval(4,0,width*.48,Math.min(10,width*.16),'#163b3a4d')
  art.oval(1,-1,width*.39,Math.min(6,width*.11),'#1a303949')
  if(kind==='gym_deepwood')c.filter='hue-rotate(-48deg)'
  if(kind==='gym_gorge')c.filter='hue-rotate(-65deg)'
  c.drawImage(thatch[room]?dyed(sheet,bounds,width,height,thatch[room]):sheet,...(thatch[room]?[0,0,width*2,height*2]:bounds),offset-width/2,4-height,width,height)
  c.restore()
  return true
}

// A map may bring its own trees (`trees` in maps/index.js).
export const ownTrees=z=>MAPS[index.regionIds?.[z]]?.trees
export function prop(R,kind,n) {
  const {z,props}=R, key = kind+'-'+z+'-'+n
  if (props.has(key)) return props.get(key)
  const {rect,oval,bake,tree,house,tower,line,streetLight} = art
  const img = bake(288,280,c => {
    c.scale(2,2)
    c.translate(72,128)
    if(gyms.facade(art,c,kind)) return
    if(north.house(art,c,kind))return
    const own=kind==='T' && ownTrees(z)
    if(own) {
      const p=own.paint(n), sprite=art.bake(p.w,p.h,ctx=>ctx.putImageData(new ImageData(p.data,p.w,p.h),0,0))
      c.drawImage(sprite,-p.ax,-p.ay)
      return
    }
    const painted=scenery(c,kind,z,n)
    if(painted){
      if(kind==='red'||kind==='blue'){
        streetLight(-57,4)
        c.save()
        c.translate(-44,16)
        c.scale(.8,.8)
        life.facade(art,index.regionIds?.[n],true)
        c.restore()
      }
      return
    }
    const pal=R.model?.pal
    if ((kind==='T' || kind==='R') && pal) {
      const L=look(z)
      const spr=kind==='R' ? rockSprite(pal,{seed:L.seed??z,n,frost:!!L.frost,moss:!L.soil && !L.lava,crystal:!!L.crystal || n===0})
        : L.pine ? pineSprite(pal,{seed:L.seed??z,n,frost:!!L.frost})
        : treeSprite(pal,{seed:L.seed??z,n,maple:L.maple==='all' || (L.maple==='some' && n===1)})
      const sprite=art.bake(spr.w,spr.h,ctx=>ctx.putImageData(new ImageData(spr.data,spr.w,spr.h),0,0))
      c.drawImage(sprite,-spr.ax,-spr.ay)
      if (kind==='T' && !L.pine) {
        // Fruit follows the crown's real shape: each preset point moves towards the centre until it
        // has 3 px of crown all around, so it never hangs outside small trees.
        const inside=(x,y)=>{const u=spr.ax+x,v=spr.ay+y;return u>=0&&v>=0&&u<spr.w&&v<spr.h&&spr.data[(v*spr.w+u)*4+3]>0}
        let sx=0,sy=0,sn=0
        for(let v=0;v<spr.ay-22;v++) for(let u=0;u<spr.w;u++) if(spr.data[(v*spr.w+u)*4+3]){sx+=u-spr.ax;sy+=v-spr.ay;sn++}
        const cx=sn?sx/sn:0, cy=sn?sy/sn:-40
        const fit=([x,y])=>{
          for(let k=0;k<=12;k++){
            const f=1-k*.08, u=Math.round(cx+(x-cx)*f), v=Math.round(cy+(y-cy)*f)
            if(inside(u,v)&&inside(u-3,v)&&inside(u+3,v)&&inside(u,v-3)&&inside(u,v+3)) return [u,v]
          }
          return [Math.round(cx),Math.round(cy)]
        }
        // Orchard: some fruit in the crowns.
        if (L.fruit) for (const [x,y] of [[-12,-40],[9,-48],[14,-32],[-4,-56],[-16,-28]].slice(0,2+n).map(fit))
          { oval(x,y,3,3,'#d9433a'); rect(x-1,y-2,1,1,'#ffd6c0') }
        // Persimmon Lane: every tree is full of orange persimmons.
        if (L.persimmon) for (const [x,y] of [[-12,-40],[9,-48],[14,-32],[-4,-56],[-16,-28],[4,-36]].map(fit))
          { oval(x,y,3.5,3,'#e8742c'); rect(x-1,y-3,2,1,'#4f6b2a'); rect(x-2,y-1,1,1,'#ffd2a0') }
      }
    } else if (kind==='mill') tower(0,0,.94,false)
    else if (kind.startsWith('city_') || kind.startsWith('gym_')) cityFacade(art,kind)
    else if (kind==='cave') {
      for(let i=5;i>0;i--) oval(0,-i*5,23+i*7,24+i*4,'#534864')
      oval(0,-13,23,31,'#242339')
      rect(-30,0,60,20,landOf(z))
      streetLight(-33,0)
    } else if (kind==='wreck') {
      c.rotate(-.23)
      rect(-4,-95,7,83,'#5f3731')
      rect(-31,-76,62,4,'#784036')
      for(let j=0;j<30;j++) rect(-28+j*.6,-72+j,50-j*.9,1,'#f3dea8')
      for(let j=0;j<24;j++) rect(-52+j,-26+j,106-2*j,1,j%6?'#905130':'#532f2e')
      for(let j=-2;j<=2;j++) oval(j*12,-18,3,3,'#412a2d')
    } else if (kind==='station') station(art)
    else if (kind==='signal') signal(art,0)
    else if (kind==='elder_tree') { c.scale(.7,.7); elderTree(art) }
    else if (kind==='clocktower') { c.scale(.75,.75); clocktower(art,0) }
    else {
      house(0,0,kind==='red')
      streetLight(-54,4)
      life.facade(art,index.regionIds?.[n])
    }
  })
  props.set(key,img)
  return img
}
