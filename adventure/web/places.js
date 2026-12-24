import * as school from './school.js'
// Drawings here share the collision grid in regions.py. The camera is in world.js. room is the
// position in regions.ROOMS (runtime index minus the number of outdoor regions), so new regions do
// not shift it. Window panes [x, y, w, h] per room, except the old school and gyms; weather.panes
// draws rain, night and lightning on them. Keep in sync with the windows in interior().
const SQUARE=[98,143].flatMap(x=>[[x+4,23,7,11],[x+13,23,7,11],[x+4,36,7,11],[x+13,36,7,11]])
const ROUND=[[123,25,7,7],[134,25,7,7],[123,36,7,7],[134,36,7,7]]
export const windowPanes=(room,id,gym)=>gym||id===school.ROOM?null:[1,4,8,9].includes(room)?ROUND:SQUARE
export function interior(art,room,furniture,id,rows,gym) {
  if(id===school.ROOM) return school.room(art)
  const {bake,rect:r,oval:o,line:l,rnd,glow}=art
  // Maple gym (maple red); chapter two: old signal tower (iron blue), Persimmon Lane 7 (orange).
  const colors=['#388a89','#824657','#28667e','#b84c36','#386078',
    '#9b632d','#537344','#42845d','#364b63','#635085','#b07a3e','#b2462e','#2f6b5e','#4a5a72','#d07a32']
  // From chapter three on, colours go by room id, because indexes shift when rooms are inserted:
  // sandstone gym (sandstone, stone floor), deepwood gym (moss); chapter four: homing hall (misty
  // blue), shipwright (timber), fog gym (clock tower grey, stone floor); chapter five: gorge gym
  // (storm grey-violet, stone floor), main laboratory (iron grey, stone floor), archive (old paper,
  // blue-grey).
  const byId={'room.sandstone_gym':'#b8864e','room.deepwood_gym':'#3f7a4a',
    'room.homing_hall':'#4f7486','room.shipwright':'#8a5a3a','room.fog_gym':'#646a82',
    'room.gorge_gym':'#5a5878','room.lab_main':'#56606a','room.lab_archive':'#4c5f74',
    'room.wool_shed':'#7b5a86','room.dog_house':'#8c5a34','room.cheese_house':'#b98420'}
  const i=room, tint=byId[id]||colors[i]||'#6d5a4b', dark='#352536', wood='#914c34', light='#fcd585'
  const stone=[0,4,9].includes(i)||['room.sandstone_gym','room.fog_gym','room.gorge_gym','room.lab_main'].includes(id)
  if(gym) return gymInterior(art,furniture,rows,id,gym,GYM_INTERIORS[id])
  return bake(264,240,()=>{
    // Raised floor with a recessed threshold.
    r(12,12,240,209,dark)
    r(17,17,230,196,stone?'#6d6272':'#754238')
    for(let j=0;j<16;j++) for(let k=0;k<7;k++) {
      const x=21+k*36-(j%2)*18, y=63+j*9
      const u=Math.max(22,x)
      if(u>=242) continue
      const w=Math.min(x+35,242)-u
      r(u,y,w,8,stone?['#90888f','#847c81'][j%2]:['#ba7247','#c78050','#da9358'][Math.floor(rnd(k+42*j)*3)])
      r(u,y,w,1,'#fff5c640')
      r(u+2,y+5,Math.min(7,w-2),1,'#301d2926')
    }
    // Tile, darkroom boards, deck planks and rails have different silhouettes underfoot.
    if(i===0 || i===3 || i===7) {
      for(let j=0;j<6;j++) for(let k=0;k<9;k++) {
        const colors=i===0?['#8aa4a3','#97b6b1']:i===3?['#cc8058','#ffce91']:['#567c54','#71955d']
        r(24+k*24,62+j*24,23,23,colors[(j+k)%2])
      }
    } else if([1,2,8,9].includes(i)) r(22,62,220,144,['#36112f88','#12527777','#112c52aa','#38265277'][[1,2,8,9].indexOf(i)])
    if(i===9) for(const y of [157,180]) {r(28,y,204,5,dark);r(28,y,204,2,'#c9b3aa')}
    r(19,18,226,41,[1,8,9].includes(i)?'#503746':stone?'#74687a':'#f4cb8e')
    for(let x=22;x<245;x+=12) r(x,18,2,41,'#612a3530')
    r(18,51,228,13,dark)
    r(20,53,224,8,wood)
    for(const x of [16,84,171,239]) {
      r(x,14,9,54,dark);r(x+2,16,5,49,wood);r(x+2,16,1,49,light)
    }
    // Windows and curtains.
    if([1,4,8,9].includes(i)) {
      o(132,34,18,18,dark);o(132,34,14,14,i===1?'#ca4047':i===9?'#6c5691':'#5ea0ba')
      r(131,19,2,30,wood);r(117,33,30,2,wood)
    } else for(const x of [98,143]) {
      r(x,21,24,29,dark)
      r(x+2,23,20,24,stone?'#545889':'#72bdd3')
      r(x+2,23,20,9,'#bdedef')
      r(x+11,22,2,26,wood);r(x,34,24,2,wood)
      r(x-2,48,28,3,light)
      for(const u of [x-3,x+20]) {r(u,19,7,27,tint);r(u+1,20,2,24,'#ffffff33');r(u,35,7,3,light)}
    }
    if(i===0) for (const x of [29,186]) {
      r(x,22,49,43,dark);r(x+2,24,45,39,wood)
      for(let j=0;j<3;j++){
        r(x+3,25+j*12,43,10,'#553139')
        for(let k=0;k<8;k++){
          const h=4+Math.floor(rnd(j*82+k+i*13)*6)
          const col=[tint,light,'#f88b57','#9dbf75','#e5c9a1'][Math.floor(rnd(k+14*j+x+i)*5)]
          r(x+5+k*5,35+j*12-h,4,h,col)
          r(x+5+k*5,36+j*12-h,4,1,'#ffffff66')
        }
        r(x+2,35+12*j,45,1,light)
      }
    }
    if(i===1 || i===6) {
      o(132,136,63,45,dark);o(132,135,61,43,tint);o(132,135,52,35,light);o(132,135,49,32,tint)
      for(let n=-17;n<=17;n++) r(115+Math.abs(n),135+n,(17-Math.abs(n))*2,1,'#fff5ce54')
    } else if(i===4 || i===5) {
      for(let j=0;j<4;j++) o(132,124,64-j*7,54-j*6,[dark,tint,light,tint][j])
    } else if(i!==8 && i!==9) {
      r(111,83,42,118,tint)
      for(const x of [114,148]) r(x,85,2,114,light)
      for(let j=0;j<9;j++) r(124,89+j*13,16,2,'#fff5ce66')
    }
    if(i===4) {
      // Brass compass rose under the lantern.
      for(let k=0;k<8;k++) {
        const angle=k*Math.PI/4
        for(let j=0;j<26;j++) {
          const u=132+Math.sin(angle)*j,v=124+Math.cos(angle)*j
          const size=(26-j)/6
          l(u,v,u+Math.cos(angle)*size,v-Math.sin(angle)*size,k%2?'#77a3aa':light,1.3)
          l(u,v,u-Math.cos(angle)*size,v+Math.sin(angle)*size,k%2?'#24425d':'#c58b55',1.3)
        }
      }
      o(132,124,5,5,dark);o(132,124,3,3,light)
    } else if(i===5) {
      for(let j=0;j<36;j++) {
        const a=j*2.4,u=132+Math.sin(a)*Math.sqrt(j)*5,v=124+Math.cos(a)*Math.sqrt(j)*4
        o(u,v,1.5,1,light)
      }
    } else if(i===6) {
      for(const [x,y] of [[117,129],[140,139]]) {
        o(x,y,6,4,light)
        for(let k=-1;k<=1;k++) o(x+k*5,y-5+Math.abs(k),2,2,light)
      }
    } else if(i===8 || i===9) {
      for(const x of [26,214]) for(const y of [85,183]) {
        for(let k=0;k<9;k++) {
          const u=x+rnd(y+k)*16,v=y+rnd(x+k)*16
          o(u,v,4,3,dark);o(u,v-2,3,2,i===8?'#926649':'#786680')
        }
      }
    }
    for(const prop of furniture) furnishing(art,prop)
    // Two side walls frame the work area. Personal belongings vary by address.
    for(const x of [25,185]) {
      if(i===1) {
        l(x,18,x+48,20,dark)
        for(let k=0;k<3;k++) {
          const u=x+k*16,v=18+k%2*3
          r(u,v,14,15,'#fff1cb');r(u+2,v+2,10,9,k%2?'#628ba0':'#955743')
          o(u+6,v+6,3,3,light);r(u+6,v-2,2,5,wood)
        }
      } else if(i===2 || i===8) {
        o(x+25,39,16,16,dark);o(x+25,39,14,14,'#d84e34')
        r(x+21,26,8,27,'#fff6c9');r(x+12,35,27,8,'#fff6c9')
        o(x+25,39,8,8,dark);o(x+25,39,6,6,'#447c87')
      } else if(i===3 || i===5) {
        if(i===5) {
          o(x+25,40,20,20,dark);o(x+25,40,17,17,wood)
          for(let j=0;j<8;j++){
            const a=j*Math.PI/4
            l(x+25,40,x+25+Math.cos(a)*16,40+Math.sin(a)*16,light,2)
          }
          o(x+25,40,5,5,dark)
          continue
        }
        for(let k=0;k<3;k++) {
          const u=x+8+k*15
          o(u,54,8,10,'#e4ad67')
          r(u-5,42,10,4,'#a75234');r(u-4,40,8,3,light)
          l(u-3,56,u+3,53,wood)
        }
      } else if(i===7 || i===6) {
        for(let k=0;k<4;k++){
          const u=x+8+k*12
          r(u,13,1,14,wood);o(u,29,4,7,'#456d46');o(u-3,28,2,5,'#8dbb59')
          r(u-2,33,4,4,k%2?'#e59184':'#f3c574')
        }
      } else if(i===4 || i===9) {
        o(x+24,42,17,17,dark);o(x+24,42,15,15,'#467890')
        o(x+24,42,11,11,i===4?'#93dae8':'#594761')
        r(x+23,26,2,31,wood);r(x+9,41,30,2,wood)
      }
    }
    // Workbench and the distinctive object kept in each building.
    r(106,54,52,19,dark);r(108,55,48,13,wood);r(108,56,48,3,light)
    r(116,60,32,7,tint)
    if(i===1) {
      r(120,46,23,15,dark);r(123,43,8,4,dark);o(132,53,6,6,'#99909a')
      o(132,53,4,4,'#254159');o(131,52,2,2,'#a2f8ef')
    } else if(i===3 || i===5) {
      for (let n=0;n<3;n++) {
        const x=121+n*10
        o(x,56,7,6,wood);o(x,54,7,5,'#e69144');l(x-3,50,x,55,light,2)
      }
    } else if(i===4 || i===9 || i===6) {
      r(125,42,14,19,dark);r(127,44,10,15,light);r(123,59,18,4,dark)
      glow(132,51,33,'#ffd65a99')
    } else if (i===8) {
      r(120,44,24,17,'#613123');r(122,46,20,13,'#ddb364')
      for(let n=0;n<3;n++) r(125,48+n*4,14,1,wood)
    } else {
      for(const x of [118,132]) {
        r(x,46,14,16,wood);r(x+1,46,12,14,'#fff4c4')
        for(let j=0;j<4;j++) r(x+3,49+3*j,8,1,'#b9936c')
      }
      if(i===7) o(136,51,3,4,'#76aa42')
    }
    for(const x of [16,240]) {
      r(x,61,8,151,dark);r(x+2,62,4,148,wood)
      for(const y of [103,172]) {r(x-1,y,10,16,dark);r(x+1,y+2,6,11,light);glow(x+4,y+7,27,'#ffb94488')}
    }
    for(const x of [16,146]) {r(x,203,102,10,dark);r(x,203,102,3,light)}
    for(let j=0;j<3;j++) {r(116-j*2,204+j*5,32+j*4,5,wood);r(116-j*2,204+j*5,32+j*4,2,light)}
  })
}

function furnishing(art,[kind,col,row,cols,rows]) {
  const {rect:r,line:l,oval:o,glow,rnd}=art
  const x=col*24+2,y=row*24+1,w=cols*24-4,h=rows*24-3,a=x+w/2,b=y+h/2
  const ink='#352534',wood='#985337',cream='#ffe5a2',sea='#298dae'
  const box=(fill,border=ink)=>{
    r(x,y,w,h,border);r(x+2,y+2,w-4,h-5,fill)
    r(x+3,y+2,w-6,2,'#fff2bf66');r(x+2,y+h-6,w-4,3,'#30142148')
  }
  o(a,y+h,w*.54,4,'#38162955')
  switch(kind) {
    case '水族箱': case '破舱口':
      box(kind==='水族箱'?sea:'#174d66')
      for(let j=0;j<12;j++){
        const u=x+3+rnd(j)* (w-12),v=y+4+rnd(j+20)*(h-10)
        r(u,v,6,1,'#c7fff668')
      }
      if(kind==='水族箱'){
        for(let j=0;j<cols;j++){
          const u=x+11+j*22
          r(u-3,y+3,2,h-8,'#c7fff633')
          o(u,b+j%2*3,5,3,j%2?'#ffd667':'#ff8f62')
          r(u-5,b-1+j%2*3,2,2,ink)
          o(u+5,b+j%2*3,2,3,cream)
        }
      } else for(let i=0;i<4;i++) l(x+i*21,y+i%2*32,x+i*21+25,y+i%2*28+12,wood,6)
      break
    case '暗房':
      box('#5b1833')
      for(let j=0;j<3;j++) {
        l(x+2,y+5+j*20,x+w-2,y+6+j*20,cream)
        for(let k=0;k<2;k++){
          const u=x+6+k*17,v=y+7+j*20+k*2
          r(u,v,13,15,'#ffc899');r(u+1,v+1,11,10,'#ae3e42')
          o(u+6,v+5,3,3,'#62243b');r(u+5,v-3,2,5,wood)
        }
      }
      glow(a,b,49,'#ff203570')
      break
    case '相机':
      for(const dx of [-9,0,9]) l(a,b-6,a+dx,y+h,ink,2)
      r(x,y-6,20,15,ink);r(a-4,y-9,7,3,cream)
      o(a,y+2,6,6,'#cb9071');o(a,y+2,5,5,'#203451');o(a-1,y,2,2,'#9bf2ff')
      break
    case '渔网': case '鱼篓':
      box('#5b5650')
      for(let j=0;j<h-6;j+=8) for(let k=0;k<w-6;k+=10) {
        const u=x+k+2,v=y+j+2
        l(u,v,u+9,v+8,cream);l(u+9,v,u,v+8,'#c58c56')
      }
      if(cols>1) for(let i=0;i<5;i++) {o(x+8+i*13,y+6,4,4,'#dc503d');r(x+4+i*13,y+5,8,2,'#fffbe8')}
      break
    case '烤炉': case '壁炉':
      box('#813f37')
      for(let j=0;j<h-8;j+=8) for(let k=0;k<w-12;k+=14)
        r(x+2+k+(j%16?4:0),y+3+j,12,6,'#c26b4d')
      o(a,b+5,w*.35,16,ink);r(a-w*.35,b+5,w*.7,11,ink)
      for(let j=-2;j<=2;j++) {
        o(a+j*5,b+7,5,10-Math.abs(j)*2,'#fe632c');o(a+j*5,b+11,4,6,'#ffd13a')
      }
      glow(a,b+8,56,'#ffb62890')
      break
    case '面包架': case '长桌': case '长凳': case '药柜': case '标本柜': case '实验台': case '便当柜台':
      box(wood)
      for(let j=0;j<rows;j++){
        r(x+3,y+4+j*24,w-6,13,'#58333a');r(x+2,y+17+j*24,w-4,2,cream)
        for(let k=0;k<cols;k++) {
          const u=x+10+k*24,v=y+j*24+11
          if(kind==='便当柜台') {
            r(u-8,v-4,17,9,'#f6efe0');r(u-6,v-2,6,5,'#f2b34a');o(u+4,v,3,3,'#d9433a');r(u-7,v+3,15,1,ink)
          } else if(kind==='面包架'||kind==='长桌') {
            o(u,v,9,6,'#e99944');for(let m=-1;m<=1;m++)l(u+m*4-1,v-5,u+m*4+2,v-1,cream,2)
          } else if(kind==='长凳') r(u-6,v-5,15,10,'#a3454d')
          else for(let m=-1;m<=1;m++){
            o(u+m*6,v+2,3,4,['#80c7c7','#e88283','#83ac59'][(j+k+m+1)%3])
            r(u+m*6-1,v-5,3,5,cream);r(u+m*6-2,v-5,5,2,'#e7994a')
          }
        }
      }
      break
    case '楼梯':
      box('#483f62')
      for(let j=0;j<7;j++){
        r(x+3+j*3,y+3+j*6,w-6-j*3,5,'#888599')
        r(x+3+j*3,y+3+j*6,w-6-j*3,1,cream)
      }
      break
    case '磨盘': case '齿轮': case '透镜':
      for(let j=0;j<12;j++) {
        const angle=j*Math.PI/6
        o(a+26*Math.sin(angle),b+Math.cos(angle)*(h*.37),6,6,ink)
      }
      for(const [rad,color] of [[1,ink],[.92,'#c18454'],[.81,ink],[.76,kind==='透镜'?sea:'#807479'],[.46,cream],[.29,ink]])
        o(a,b,w*.43*rad,h*.43*rad,color)
      if(kind==='透镜') {o(a,b,10,10,'#ffffca');glow(a,b,48,'#fff694cf')}
      else l(a,b,a-22,b-11,wood,5)
      break
    case '海图':
      box('#f1c983')
      for(let j=0;j<8;j++) o(x+8+rnd(j)*25,y+7+rnd(j+12)*26,6,4,'#69a586')
      l(x+8,y+8,a,b,'#c7402d',2);l(a,b,x+w-7,y+9,'#c7402d',2)
      break
    case '帆布床':
      box('#c9a46a')
      for(let j=0;j<rows;j++){r(x+3,y+4+j*24,13,12,'#fff3d1');r(x+17,y+3+j*24,w-20,15,'#7c9a6b');l(x+17,y+10+j*24,x+w-3,y+10+j*24,cream)}
      break
    case '孵蛋箱':
      box('#8a5a3a')
      r(x+3,y+3,w-6,h-8,'#f3d9a4')
      for(let k=0;k<cols;k++){const u=x+12+k*24;o(u,b,7,8,'#ffffff');o(u-2,b-3,2,2,'#f6c8a8');glow(u,b,18,'#ffd97a66')}
      break
    case '票价牌':
      box('#24453f')
      r(x+5,y+6,w-10,3,cream);for(let j=0;j<3;j++)r(x+6,y+14+j*9,w-14-j*5,2,'#e9f2d8')
      o(x+w-10,y+9,3,3,'#e66a3b')
      break
    case '羊毛床':
      box('#e9b970')
      r(x+3,y+3,13,14,'#fff3d1');r(x+17,y+2,23,15,'#619171')
      for(let j=0;j<4;j++) r(x+19+j*5,y+3,2,12,cream)
      break
    // The three huts on the ranch.
    case '毛线筐': case '奶桶':
      for(let j=0;j<rows;j++){
        const v=y+12+j*24
        if(kind==='奶桶'){o(a,v+6,10,8,ink);r(a-9,v-6,18,12,ink);r(a-8,v-6,16,13,'#a9b7bd');r(a-8,v,16,2,'#7f9097');o(a,v-6,9,4,ink);o(a,v-7,8,3,'#f6f3e6')}
        else {r(a-10,v-1,20,12,ink);r(a-9,v,18,10,'#b98a5a');for(const [d,c2] of [[-5,'#fffcf0'],[1,'#e6d3ea'],[6,'#f2dfb8']]){o(a+d,v-2,5,5,ink);o(a+d,v-2,4,4,c2)}}
      }
      break
    case '织布机':
      r(x+3,y,5,h,ink);r(x+w-8,y,5,h,ink);r(x+4,y,3,h-1,wood);r(x+w-7,y,3,h-1,wood)
      r(x,y+2,w,5,ink);r(x+1,y+3,w-2,3,'#c07a48');r(x,y+h-9,w,6,ink);r(x+1,y+h-8,w-2,4,'#c07a48')
      for(let j=0;j<12;j++)l(x+11+j*4,y+7,x+11+j*4,y+h-9,'#fff6e0',1)
      for(let j=0;j<4;j++)r(x+10,y+h-13-j*5,w-20,4,['#fffcf0','#c59ad0','#fffcf0','#e6d3ea'][j])
      break
    case '晾毛架':
      r(x,y+4,w,3,ink);r(x+1,y+4,w-2,2,wood);for(const u of [x+2,x+w-4])r(u,y+4,3,h-4,ink)
      for(let k=0;k<5;k++){const u=x+10+k*(w-20)/4;o(u,y+11,6,6,'#e0d8c6');o(u,y+9,6,5,'#fffcf0')}
      break
    case '狗窝':
      o(a,b+3,w*.46,h*.44,ink);o(a,b+2,w*.44,h*.4,'#b5734a');o(a,b+4,w*.34,h*.28,'#6f3f33');o(a,b+5,w*.3,h*.22,'#c9a27c')
      for(let j=0;j<3;j++)l(a-14+j*9,b+2,a-8+j*9,b+9,'#a87c58',2)
      o(a+2,b+5,4,4,'#d9a13b');r(a+1,b+7,2,2,ink)
      break
    case '牧杖架':
      r(x+2,y+h-12,w-4,9,ink);r(x+3,y+h-11,w-6,7,wood)
      for(const [d,top] of [[-6,0],[0,4],[6,14]]){l(a+d,y+h-8,a+d,y+top+5,'#c78a52',2.5);l(a+d,y+top+5,a+d+4,y+top,'#c78a52',2.5);l(a+d+4,y+top,a+d+5,y+top+5,'#c78a52',2)}
      break
    case '饭盆':
      for(const [d,s] of [[-8,1],[11,.7]]){o(a+d,b+4,11*s,7*s,ink);o(a+d,b+3,10*s,6*s,'#5a92b8');o(a+d,b+1,8*s,4*s,'#8a5a3a');for(const e of [-3,1,4])o(a+d+e*s,b+s,1.8*s,1.5*s,'#c98a4a')}
      break
    case '奶酪架':
      box(wood)
      for(let j=0;j<rows;j++){
        r(x+3,y+4+j*24,w-6,13,'#58333a');r(x+2,y+17+j*24,w-4,2,cream)
        for(let k=0;k<cols;k++){const u=x+11+k*23,v=y+12+j*22;o(u,v,9,5,ink);o(u,v-1,8,4,'#d99a1e');o(u,v-3,8,4,'#ffd45e');l(u+3,v-4,u+3,v-10,ink,1);r(u+3,v-10,5,3,j%2?'#e88283':'#80c7c7')}
      }
      break
    case '小饭桌':
      box('#b5743f')
      for(let k=0;k<cols;k++){const u=x+12+k*24;o(u,b-1,8,5,ink);o(u,b-2,7,4,k===2?'#c9d4d8':'#fffcf0');if(k!==2)o(u,b-2,4,2,'#e9b46a')}
      break
    case '花圃': case '草垛': case '谷仓':
      box('#693c2c')
      for(let j=0;j<3;j++) for(let k=0;k<4;k++){
        const u=x+7+k*(w-14)/3,v=y+8+j*13
        if(kind==='花圃') {
          o(u-2,v,6,5,'#337448');o(u+3,v-2,5,4,'#95b657')
          o(u,v-4,3,3,['#ffe37d','#fe9cad','#c689ec'][(j+k+row)%3])
        } else {
          o(u,v,7,8,'#d9a252');o(u,v-2,6,5,'#ffdb89');l(u-4,v+4,u+4,v-3,wood)
        }
      }
      break
    case '矿晶':
      box('#51435b')
      for(let j=0;j<8;j++){
        const u=x+8+rnd(j)*(w-18),v=y+12+rnd(j+7)*(h-26)
        o(u,v,6,13,j%2?'#8f7ad5':'#6296cd');r(u-3,v-9,2,14,'#cceeff')
        glow(u,v-7,14,'#a478f4aa')
      }
      break
    case '铜钟':
      o(a,b-2,16,20,ink);o(a,b-1,14,18,'#da923d')
      o(a,b+12,20,6,ink);o(a,b+9,18,4,cream);r(a-8,b-12,4,13,cream)
      break
    case '矿车':
      for(const dx of [-26,26]) {o(a+dx,y+h-2,7,7,ink);o(a+dx,y+h-2,3,3,cream)}
      box('#675c6a');r(x+3,y+4,w-6,17,ink)
      for(let j=0;j<7;j++)o(x+9+j*12,y+9+rnd(j)*6,7,7,j%2?'#918296':'#64526e')
      r(x,y+20,w,3,'#ce8c55')
      break
    case '镐架': case '木箱':
      box(wood)
      for(let j=4;j<w;j+=7) r(x+j,y+2,2,h-6,'#663531')
      l(x+5,y+4,x+w-5,y+h-5,cream,3)
      l(x+w-5,y+4,x+5,y+h-5,kind==='镐架'?'#94afd0':cream,3)
      if(kind==='镐架') l(x+w-17,y,x+w,y+17,'#b8ccdf',4)
      break
  }
}

const around=(p,at,size)=>at-8+(((p-at+8)%(size+16))+size+16)%(size+16)
// Particles and decorations in a region follow its look from the server, never its index. env is
// the weather seen by this camera (weather.sense): fireflies only on dry nights, always in caves;
// no petals or sand in rain.
export function decorations(art,look,t,x,y,w,h,fences,env,blow) {
  const {rect,oval,line,rnd}=art
  if(look.decor==='rails') rails(art,x,y,w,h,look.rails??30)
  if(look.decor==='lane') lanterns(art,x,y,w,h,t)
  if(look.decor==='canals') bridgeLamps(art,x,y,w,h,t)
  if(look.decor==='tide') {
    for(const [col,row,n] of fences) {
      const a=col*24,b=row*24+11
      for(let i=0;i<n*2;i++) {
        const u=a+i*12
        oval(u+3,b,7,3,'#35463152')
        rect(u-1,b-8,13,3,'#744129')
        rect(u-1,b-8,13,1,'#eac282')
        rect(u,b-11,4,13,'#844832')
        rect(u,b-12,3,11,'#efca89')
        const c=['#fff6c5','#fb8963','#ffce51'][i%3]
        oval(u+6,b,4,3,'#498754')
        rect(u+4,b-5,5,3,c);rect(u+6,b-6,1,5,c)
      }
    }
    for(const col of [30,34]) {
      const u=col*24+12, v=22*24
      rect(u-2,v-28,4,32,'#6c4830');rect(u-1,v-28,1,31,'#ebba72')
      rect(u-3,v-31,6,5,'#ffcf6e')
    }
    for(let n=0;n<96;n++) {
      const u=732+n,v=500+Math.sin(n*Math.PI/96)*9
      rect(u,v,1,1,'#553633')
      const d=n%12
      if(d>0) rect(u,v+1,1,8-Math.abs(d-6),['#bf4d3c','#ffdb75','#357a80'][Math.floor(n/12)%3])
    }
  }
  if(look.fog) {
    // Chapter four: a thin veil of mist and a few bands drifting sideways (one rectangle and some
    // ellipses, cheap).
    rect(x,y,w,h,'#e4edf01a')
    for(let i=0;i<4;i++) {
      const a=x+((t*4+rnd(i+120)*w*1.4)%(w*1.4))-.2*w
      oval(a,y+rnd(i+140)*h,w*.5,18,'#f1f6f714')
    }
  }
  const p=look.particles, snow=p==='snow', fire=p==='embers', leaves=p==='leaves', petals=p==='petals'
  if(look.mist) {
    for(let i=0;i<8;i++) {
      const a=x+((t*7+rnd(i)*w*1.6)%(w*1.6))-.3*w
      oval(a,y+rnd(i+80)*h,w*.38,12+8*Math.sin(i+t*.3),'#ebfaff0c')
    }
  }
  const wet=env?.wet||0, glow=look.roof?1:(env?.night??1)*(1-wet)
  // The breeze of open country is in wind.js.
  if(p==='spray' || p==='fireflies'&&glow<.05 || wet>.3&&(petals||p==='dust')) return
  for(let i=0;i<Math.ceil(w*h/5100);i++) {
    // Each keeps its place over the ground while the camera moves, and comes back on the other side
    // after leaving the view.
    const u=around(rnd(i+63)*4096+t*(leaves?14:6)+(snow&&blow?blow[0]:0),x,w),v=around(rnd(i+35)*4096+t*(snow?20:fire?-16:leaves?12:petals?8:5)+(snow&&blow?blow[1]:0),y,h)
    if(snow||fire) rect(u,v,2,2,snow?'#fffef7cc':'#ffdd84')
    else if(leaves) {
      // Falling leaves swing as they come down.
      if(i%2) continue
      const s=Math.sin(t*2+i)*3
      rect(u+s,v,3,2,['#d9622b','#e8a33a','#b8432e'][i%3]);rect(u+s+1,v-1,1,1,'#ffd27a')
    } else if(petals) {
      if(i%3) continue
      oval(u+Math.sin(t+i)*4,v,2,1,i%2?'#ffe6ef':'#ffffffcc')
    } else if(p==='fireflies') {
      if(Math.sin(t*1.8+i*8)>.28 && rnd(i+9)<glow) {
        oval(u,v,3,3,'#ffffbe40')
        rect(u,v,1,1,'#fffac4')
      }
    } else if(p==='dust') {
      // Fine sand in gusts across the stone circles and halls of chapter three.
      if(i%2) continue
      const s=around(t*38+rnd(i+7)*4096,x,w)
      line(s,v,s+6,v+Math.sin(t+i)*1.5,'#f3dfae55')
    }
  }
}

// Rails: three tiles wide from map row row (7 in Maple Bridge, 30 by the railway), one sleeper per
// tile.
function rails(art,x,y,w,h,row) {
  const {rect}=art
  const top=row*24, bottom=(row+3)*24
  if(y>bottom || y+h<top) return
  const a=Math.max(3*24,Math.floor(x/24)*24), b=Math.min(61*24,x+w+24)
  for(let u=a;u<b;u+=12) rect(u,top+10,6,48,'#6b4a35')
  for(const v of [top+18,top+48]) {rect(a,v,b-a,3,'#8e98a0');rect(a,v,b-a,1,'#e6edf0')}
}

// Persimmon Lane: posts every few tiles along the main street (row 24), strings of small lanterns
// between them.
function lanterns(art,x,y,w,h,t) {
  const {rect,oval,line}=art
  const v=22*24+6
  if(y>v+60 || y+h<v-40) return
  for(let col=8;col<58;col+=6) {
    const u=col*24+12
    if(u<x-160 || u>x+w+160) continue
    rect(u-2,v-26,4,34,'#5b3b2a');rect(u-1,v-26,1,33,'#a8754e')
    if(col+6<58) {
      const b=u+144
      for(let j=1;j<6;j++) {
        const a=u+j*24, sag=Math.sin(j/6*Math.PI)*10, sway=Math.sin(t*1.6+col+j)*1.5
        line(a-24,v-24+Math.sin((j-1)/6*Math.PI)*10,a,v-24+sag,'#3a2734',1)
        oval(a+sway,v-18+sag,4,5,j%2?'#e8742c':'#f2a33a');rect(a-1+sway,v-24+sag,2,2,'#3a2734')
      }
      line(b-24,v-24+Math.sin(5/6*Math.PI)*10,b,v-24,'#3a2734',1)
    }
  }
}

// Fog Harbor: lamps at both ends of the canal bridges, swaying in the mist. Positions in
// regions.canals.
const BRIDGE_ENDS=[[15,12],[22,12],[15,24],[22,24],[15,33],[22,33],[41,14],[48,14],[41,24],[48,24],[41,34],[48,34]]
// Their light at night, for fx.lighting.
export const BRIDGE_LAMPS=BRIDGE_ENDS.map(([col,row])=>({x:col*24+12,y:row*24-34,r:54,color:'#ffd27a'}))
function bridgeLamps(art,x,y,w,h,t) {
  const {rect,oval}=art
  for(const [col,row] of BRIDGE_ENDS) {
    const u=col*24+12, v=row*24
    if(u<x-40 || u>x+w+40 || v<y-60 || v>y+h+40) continue
    rect(u-1,v-30,3,30,'#3e3a40');rect(u,v-30,1,29,'#8d8a90')
    const s=Math.sin(t*1.3+col)*1
    oval(u+s,v-34,5,6,'#2f2a30');oval(u+s,v-34,3.5,4.5,'#ffd27a');oval(u+s,v-34,9,9,'#ffd27a22')
  }
}

// The stopped clock tower, a landmark without an entrance. Origin at the middle of its base.
export function clocktower(art,t) {
  const {rect,oval,line,glow}=art
  rect(-26,-8,52,8,'#4a4650')
  rect(-20,-120,40,114,'#3a3640');rect(-17,-118,34,112,'#8a8690')
  for(let j=0;j<7;j++) rect(-17,-110+j*16,34,1,'#6e6a74')
  rect(-6,-26,12,20,'#3a3640');rect(-4,-24,8,18,'#5a3e30')
  oval(0,-92,15,15,'#3a3640');oval(0,-92,12.5,12.5,'#f2ead8')
  for(let k=0;k<12;k++) {const a=k*Math.PI/6;rect(Math.cos(a)*10-0.5,-92+Math.sin(a)*10-0.5,1.5,1.5,'#3a3640')}
  // The hands stopped at an odd time: hour hand lower left, minute hand upper right.
  line(0,-92,-6,-87,'#2a2630',2);line(0,-92,7,-101,'#2a2630',1.5)
  for(let j=0;j<12;j++) rect(-24+j*2,-132+j*1.2,48-j*4,2,j%2?'#4a4e66':'#3a3e56')
  line(0,-146,0,-160,'#3a3640',2)
  if(glow) glow(0,-92,18+Math.sin(t*.7)*2,'#f2ead822')
}

// The old signal tower: a slim iron mast with a small yellow lamp. Origin at the middle of its
// base.
export function signal(art,t) {
  const {rect,oval,line,glow}=art
  rect(-22,-6,44,8,'#4a4048')
  for(const s of [-1,1]) line(s*16,0,s*6,-92,'#3d4a5c',4)
  for(let j=0;j<5;j++) line(-15+j*2,-10-j*18,15-j*2,-22-j*18,'#5d6b80',2)
  rect(-12,-118,24,26,'#352536');rect(-10,-116,20,20,'#e9d6b0');rect(-6,-110,12,8,'#9fd3df')
  for(let j=0;j<10;j++) rect(-16+j*1.2,-130+j*1.4,32-j*2.4,2,'#7e2c22')
  oval(14,-104,5,5,'#352536');oval(14,-104,3.5,3.5,'#ffd24a')
  if(glow) glow(14,-104,14+Math.sin(t*2)*2,'#ffd24a66')
  rect(-6,-30,12,30,'#352536');rect(-4,-28,8,28,'#6a4a33')
}

// The station, a building without an entrance: red tiles, a clock, a sign. Origin at the middle of
// its base.
export function station(art) {
  const {rect,oval,line}=art
  rect(-60,-56,120,56,'#352536');rect(-58,-54,116,52,'#e9d6b0')
  for(let j=0;j<14;j++) rect(-68+j*1.5,-84+j*2,136-j*3,2,j%3?'#b2462e':'#7e2c22')
  rect(-14,-30,28,30,'#352536');rect(-12,-28,24,28,'#7b4a33')
  for(const u of [-46,26]) {rect(u,-42,20,16,'#352536');rect(u+2,-40,16,12,'#9fd3df')}
  oval(0,-66,9,9,'#352536');oval(0,-66,7,7,'#fff6dc');line(0,-66,0,-71,'#352536');line(0,-66,4,-66,'#352536')
  rect(-26,-52,52,9,'#24453f');for(let j=0;j<4;j++) rect(-20+j*11,-49,7,3,'#ffe5a2')
}

// The thousand-year tree, a landmark without an entrance: trunk, roots, a huge crown, glowing grain
// in the middle.
export function elderTree(art) {
  const {rect,oval}=art
  for(const [x,w] of [[-58,22],[36,22],[-30,14],[18,14]]) oval(x+w/2,-4,w,6,'#5a3f2c')
  rect(-20,-70,40,70,'#3b2a24');rect(-17,-70,34,70,'#6e4a32')
  for(let j=0;j<6;j++) rect(-15+j*6,-66,2,62,'#5b3b29')
  oval(0,-40,9,11,'#3b2a24');oval(0,-40,7,9,'#f2c760');oval(0,-40,4,5,'#fff1b0')
  for(const [x,y,r,c] of [[-50,-96,34,'#2f5a36'],[48,-98,34,'#2f5a36'],[0,-122,46,'#2f5a36'],
    [-34,-110,30,'#4a8a4c'],[30,-112,30,'#4a8a4c'],[0,-134,32,'#5fa35a'],[-12,-142,14,'#8cc66e'],[20,-126,10,'#8cc66e']])
    oval(x,y,r,r*.72,c)
}


// The boat at a landing stage; the signboard beside it is drawn by world/boards.js.
export function ferryBoat(art,gate,clock) {
  const {rect,oval,line}=art
  const x=gate.x*24+12,y=gate.y*24+12,bob=Math.sin(clock*2)
  oval(x+27,y+4,17,3,'#14334233')
  for(let j=0;j<8;j++) rect(x+13+j,y-7+j+bob,30-2*j,2,'#532d25')
  for(let j=0;j<8;j++) rect(x+14+j,y-6+j+bob,28-2*j,1,j<2?'#ffe195':'#8c482d')
  line(x+26,y-27+bob,x+26,y-7+bob,'#66341e',2)
  for(let j=0;j<14;j++) rect(x+28,y-26+j+bob,1+j*.75,1,'#fff3d3')
}

// Details are baked once into visible 8 × 8 chunks.
export function details(art,look,kind,x,y,noise) {
  const d=look.detail
  const {rect:r,oval:o,line:l}=art
  const a=x+5+noise(15)*13,b=y+5+noise(19)*13
  if(kind==='~') {
    if(look.pond==='lily' && noise(4)<.18) {
      o(a,b,6,3,'#20565d'); o(a,b-1,6,3,'#6aab53')
      l(a,b-1,a+4,b-3,'#c5d568')
      if(noise(34)<.45) {o(a,b-3,3,2,'#ffcace');r(a-1,b-5,2,2,'#fff59b')}
    }
    if(look.pond==='lava') {
      for(let n=0;n<9;n++) r(x+noise(42+n)*19,y+noise(52+n)*23,2+n%4,1,n%2?'#f57526':'#ffa939')
    }
    return
  }
  if(!'.,'.includes(kind)) return
  if(d==='wheat' && kind===',') {
    for(let n=0;n<13;n++) {
      const u=x+noise(12+n)*21,v=y+6+noise(44+n)*18
      r(u,v-4,1,5,'#827437');r(u+1,v-6,2,5,'#e9b23e');r(u+2,v-7,1,3,'#fff6ae')
    }
  } else if(d==='snow') {
    o(a,b,6,3,'#d7eaec');o(a-2,b-1,5,2,'#f8ffff')
  } else if(d==='crystal' && noise(5)<.32) {
    o(a,b,5,2,'#392b49')
    for(let n=0;n<3;n++) {r(a-3+n*2,b-3-n,2,4+n,'#998ace');r(a-3+n*2,b-4-n,1,3,'#e0fdff')}
  } else if(d==='cracks') {
    l(a-5,b-4,a+2,b+1,'#863326');l(a+2,b+1,a-1,b+4,'#813325')
    r(a,b-1,2,1,'#ffa353')
  } else if((d==='mushroom-purple'||d==='mushroom-red') && noise(2)<.35) {
    o(a,b,6,2,'#304e3d58')
    for(let n=0;n<2;n++){
      const u=a+5*n,v=b-n*3
      r(u,v-3,2,4,'#f5d19c');o(u,v-4,3,2,d==='mushroom-purple'?'#ae90e3':'#cf5635');r(u-1,v-5,2,1,'#fff7ce')
    }
  } else if(d==='daisies' && noise(6)<.52) {
    for(let n=0;n<5;n++){
      const u=x+noise(38+n)*21,v=y+noise(29+n)*20
      r(u,v,1,3,'#447743');r(u-1,v-1,3,2,n%2?'#ffee9d':'#fffdfa')
    }
  } else if(d==='pebbles' || d==='driftwood' || d==='shells') {
    if(noise(3)<.18) {
      const c=d==='driftwood'?'#935e48':d==='shells'?'#dc7754':'#63606a'
      if(d==='driftwood') {
        l(a-7,b+2,a+6,b-2,'#633e3a',3);l(a-7,b+1,a+6,b-3,'#daa365')
        l(a,b,a-3,b-4,c,2)
      } else {
        o(a,b,4,2,c);o(a,b-1,3,2,d==='pebbles'?'#a19b91':'#ffede1')
        r(a,b-3,1,2,c)
      }
    }
    if(d==='shells') l(x+2,y+13,x+14,y+9,'#ffe5a288')
  } else if(d==='leaves' && noise(7)<.4) {
    // Maple wood: leaves on the ground.
    for(let n=0;n<3;n++) r(x+noise(70+n)*20,y+noise(80+n)*20,3,2,['#c9532a','#e39a35','#a8382a'][n])
  } else if(d==='fruit' && noise(8)<.12) {
    o(a,b,3,3,'#d9433a');r(a-1,b-2,1,1,'#ffd6c0');r(a,b-4,1,2,'#5d7a3a')
  }
}

// Only these small moving details are redrawn over the cached room.
export function workshop(art,props,t) {
  const {rect,glow,oval,line}=art
  for(const [kind,u,v,w,h] of props) {
    const a=(u+w/2)*24,b=(v+h/2)*24
    if(kind==='水族箱') {
      for(let i=0;i<w*2;i++) {
        const x=u*24+7+i*10+Math.sin(t*3+i)
        const y=b+6-(t*7+i*4)%13
        oval(x,y,1,1,'#dcffffae')
      }
    } else if(kind==='烤炉'||kind==='壁炉') {
      glow(a,b+5,32+5*Math.sin(t*10),'#ff8f2080')
      for(let j=0;j<5;j++) {
        const dy=(t*22+j*11)%32
        rect(a+Math.sin(t*3+j)*10,b+9-dy,1,2,'#ffe187')
      }
    } else if(kind==='磨盘'||kind==='齿轮') {
      for(let j=0;j<6;j++) {
        const angle=j*Math.PI/3+t*(kind==='磨盘'?.48:-1.05)
        line(a+Math.cos(angle)*11,b+Math.sin(angle)*9,
          a+Math.cos(angle)*20,b+Math.sin(angle)*(h*6),'#412838ae',2)
      }
    } else if(kind==='透镜'||kind==='矿晶') {
      const x=a+Math.cos(t*1.6)*16
      glow(x,b,19,kind==='透镜'?'#fff9beae':'#e6ccff96')
      rect(x,b-3,1,7,'#fffcec');rect(x-2,b,5,1,'#fffcec')
    } else if(kind==='破舱口') {
      for(let j=0;j<3;j++) rect(a-29+j*22+Math.sin(t*2+j)*7,b+j*3,13,1,'#aae8f8ab')
    } else if(kind==='花圃') {
      const x=a+Math.cos(t+u)*24,y=b+Math.sin(t*2+u)*12
      for(const side of [-1,1]) oval(x+side*2,y,1.8+Math.sin(t*13),2.5,'#fff6b7')
      rect(x,y,1,3,'#644037')
    }
  }
}

export function cityFacade(art,kind) {
  const {rect:r,oval:o,line:l}=art
  const civic=kind.startsWith('gym_') || ['city_hall','city_gym','city_exchange','city_market'].includes(kind)
  const [wall,edge,roof,metal]=GYM_FACADES[kind] || (kind==='city_gym'?['#8b9cac','#4c6279','#344e6b','#edcc86']:
    kind==='city_hall'?['#aeb5ac','#667d78','#507b77','#f1d59b']:
    kind==='city_market'?['#bdab8b','#796f61','#854d50','#f5be88']:
    kind==='city_exchange'?['#a7aa9c','#5d7475','#407484','#e7c881']:
    kind==='city_arcade'?['#b5a58e','#74666a','#846163','#eac387']:['#9aaba5','#5d7874','#587181','#f2d393'])
  const span=civic?68:53, top=civic?-103:-79
  o(0,0,span+3,7,'#183c3b70')
  r(-span,top,span*2,-top,edge)
  r(-span+4,top+4,span*2-10,-top-9,wall)
  for(let y=top+12;y<-4;y+=9) for(let x=-span+5+(y%2)*4;x<span-8;x+=15) r(x,y,9,1,'#24414524')
  r(-span-2,-8,span*2+4,6,edge); r(-span-3,-9,span*2+6,2,metal)
  for(let y=top+20;y<-23;y+=26) {
    r(-span+3,y+17,span*2-7,3,edge)
    for(let x=-span+12;x<span-9;x+=18){
      if(Math.abs(x+4)<13 && y>-58) continue
      r(x-1,y,11,15,edge); o(x+4,y,5,4,edge)
      r(x+1,y+1,7,12,'#254755'); o(x+4,y+1,3,3,'#254755')
      r(x+2,y+2,5,4,metal); r(x+4,y+1,1,12,edge); r(x-2,y+14,13,2,metal)
    }
  }
  for(let j=0;j<12;j++) r(-span+j*2,top-j,span*2-j*4,2,roof)
  r(-span-2,top+1,span*2+4,5,roof); r(-span-2,top+5,span*2+4,2,metal)
  for(const x of civic?[-54,-30,30,54]:[-44,44]){
    r(x-3,top+13,7,-top-23,edge);r(x-2,top+13,2,-top-23,metal)
    r(x-5,top+11,11,4,wall); r(x-5,-13,11,4,wall)
  }
  if(civic){
    r(-18,-50,36,47,edge);o(0,-51,18,13,edge);o(0,-51,13,10,metal)
    r(-14,-51,28,47,roof);r(-11,-46,22,43,'#233b48');r(-1,-45,2,43,edge)
    r(-19,-32,38,4,metal);r(-17,-2,34,4,wall);r(-23,2,46,4,edge)
    o(0,top+20,10,10,edge);o(0,top+20,8,8,metal)
    l(-4,top+20,4,top+20,roof,2);l(0,top+16,0,top+24,roof,2)
  }else{
    r(-12,-29,24,27,roof);o(0,-29,12,8,roof)
    r(-8,-25,16,23,'#203f49');r(-13,-3,26,3,metal)
  }
}

function arenaFloor(art,x,y,w,h,tint) {
  const {rect:r,oval:o}=art
  r(x-w/2-3,y-h/2+4,w+6,h,'#263542')
  r(x-w/2,y-h/2,w,h,'#e3c68a')
  r(x-w/2+3,y-h/2+3,w-6,h-6,'#293946')
  r(x-w/2+6,y-h/2+6,w-12,h-12,tint)
  r(x-1,y-h/2+7,2,h-14,'#ead8aa')
  o(x,y,10,10,'#ead8aa')
  o(x,y,8,8,tint)
  for(const dx of [-1,1]) for(const dy of [-1,1]) r(x+dx*(w/2-7)-2,y+dy*(h/2-7)-2,4,4,'#fff0b9')
}

const GYM_FACADES={
  gym_sandstone:['#c7aa80','#866749','#a47852','#f3d495'],
  gym_deepwood:['#a3b086','#566d52','#42664d','#dfd696'],
  gym_gorge:['#9a97ab','#535971','#494567','#e6d495'],
}
const GYM_INTERIORS={
  'room.sandstone_gym':{wall:'#695744',stone:'#ad9876',floor:'#8e694f',trim:'#edd4a0',glass:'#d7ae79',motif:'stone'},
  'room.deepwood_gym':{wall:'#425f54',stone:'#7e927a',floor:'#4b775e',trim:'#d4d79b',glass:'#98c092',motif:'vine'},
  'room.fog_gym':{wall:'#596779',stone:'#758391',floor:'#447180',trim:'#d2b68b',glass:'#7ab4c4',motif:'clock'},
  'room.gorge_gym':{wall:'#555371',stone:'#808098',floor:'#585887',trim:'#e4ce83',glass:'#a6a2d4',motif:'coil'},
}

function gymMotif(art,colors,x,y) {
  const {rect:r,line:l,oval:o}=art
  switch(colors.motif) {
    case 'chime':
      for(let n=-10;n<=10;n+=5){
        l(x+n,y-10,x+n,y-4+(n+10)%7,colors.trim,1)
        o(x+n,y-3+(n+10)%7,1.5,2,colors.trim)
      }
      break
    case 'leaf':
      l(x,y+8,x+2,y-10,colors.trim,2)
      o(x-5,y-1,6,4,colors.glass)
      o(x+6,y-6,7,4,colors.trim)
      break
    case 'vine':
      l(x-5,y+8,x+5,y-8,colors.trim,2)
      for(const [dx,dy] of [[-7,4],[4,1],[-3,-4],[8,-8]])
        o(x+dx,y+dy,4,2,colors.glass)
      break
    case 'stone':
      r(x-8,y-9,16,17,colors.trim)
      for(let n=-5;n<=5;n+=5)r(x-4,y+n,8,2,colors.wall)
      break
    case 'clock':
      o(x,y,10,10,colors.trim)
      o(x,y,8,8,colors.wall)
      l(x,y-5,x,y,colors.trim,1)
      l(x,y,x+4,y+2,colors.trim,1)
      break
    case 'coil':
      r(x-7,y+5,14,4,colors.trim)
      for(let n=-5;n<=4;n+=3)o(x,y+n,6,2,colors.glass)
      l(x+5,y-7,x+10,y-10,colors.trim,1)
      break
  }
}

function gymWindow(art, colors, x, y) {
  const {rect:r,line:l,oval:o}=art
  const {wall,glass,trim,motif}=colors
  r(x-2,y+4,40,35,'#17262f')
  r(x+3,y,30,39,'#17262f')
  r(x+6,y+3,24,33,glass)
  r(x+1,y+7,34,26,glass)
  if(motif==='chime'||motif==='clock'){
    o(x+18,y+17,9,9,'#ffedaf55')
    gymMotif(art,colors,x+18,y+17)
  }else if(motif==='leaf'||motif==='vine'){
    for(const offset of [0,12]) {
      l(x+8+offset,y+29,x+14+offset,y+8,wall,1)
      o(x+6+offset,y+19,4,2,trim)
      o(x+14+offset,y+13,4,2,trim)
    }
  }else{
    l(x+6,y+27,x+13,y+13,wall,2)
    l(x+13,y+13,x+21,y+21,wall,2)
    l(x+21,y+21,x+29,y+9,trim,2)
  }
  r(x-4,y+34,44,4,wall)
  r(x-4,y+34,44,1,trim)
  r(x+5,y+40,26,2,'#14252b66')
}

function gymCourt(art, colors, x, y) {
  const {rect:r}=art
  const {wall,floor,trim}=colors
  const left=x-122, top=y-50, bottom=y+50
  r(left-5,top+9,254,99,'#172a3066')
  r(left,bottom-2,244,11,wall)
  arenaFloor(art,x,y,244,100,floor)
  r(left+5,bottom-4,234,2,trim)
  r(left+5,bottom+3,234,1,'#14272e77')
  for(let step=0;step<3;step++){
    const span=40+step*8
    r(x-span/2,bottom+step*4,span,4,wall)
    r(x-span/2,bottom+step*4,span,1,trim)
  }
}

// Stand offsets are relative to the arena center. Practice offsets are in
// tiles, relative to the entrance and then to each trainer checkpoint.
const GYM_LAYOUTS={
  'room.sandstone_gym':{stands:[[-87,5,[4,4,4,3]],[84,-4,[3,3,4]]],practice:[[[-3,'left'],[7,'spar']],[[6,'right']],[[-5,'spar'],[4,'left']]]},
  'room.deepwood_gym':{stands:[[-82,-9,[3,4,3]],[91,12,[4,4,3,4]]],practice:[[[6,'spar']],[[-5,'left'],[5,'spar']],[[4,'right'],[10,'left']]]},
  'room.fog_gym':{stands:[[-92,10,[4,4,3,4]],[83,2,[3,4,3]]],practice:[[[-3,'spar'],[6,'right']],[[-6,'left']],[[-4,'right'],[6,'spar']]]},
  'room.gorge_gym':{stands:[[-91,-12,[4,3,4,3]],[84,11,[3,4,4]]],practice:[[[9,'right']],[[-5,'spar'],[5,'left']],[[-8,'spar']]]},
}

export function gymStands(id,{stage:[col,row]}) {
  return GYM_LAYOUTS[id].stands.map(([dx,dy,seats])=>({
    x:col*24+36+dx,y:row*24+12+dy,side:Math.sign(dx),seats,
    tierHeight:seats.length===4?18:24,
  }))
}

export function gymPracticeAreas(id,rows,{entry,checkpoints}) {
  return [[5,entry+1],...checkpoints].flatMap(([opening,row],i)=>
    GYM_LAYOUTS[id].practice[i].flatMap(([offset,mode])=>{
      const col=opening+offset
      // Only decorate existing solid tiles, and leave the gate clear.
      if(col<2||col>rows[row].length-3||rows[row].slice(col-1,col+2)!=='###')return []
      return [{x:col*24+12,y:row*24+12,target:mode!=='spar',direction:mode==='left'?-1:1}]
    }))
}

function gymStand(art, colors, {x,y,seats,tierHeight}) {
  const {rect:r}=art
  const {wall,stone,trim,floor,glass}=colors
  r(x-35,y-41,72,78,'#15293088')
  r(x-36,y-44,72,77,wall)
  for(const [tier,capacity] of seats.entries()){
    const v=y-40+tier*tierHeight
    r(x-33,v,66,tierHeight-5,tier%2?stone:floor)
    r(x-33,v+tierHeight-6,66,5,wall)
    r(x-33,v+tierHeight-6,66,1,trim)
    for(let seat=1;seat<capacity;seat++)r(x-33+66*seat/capacity,v,1,tierHeight-6,'#172a3055')
  }
  r(x-36,y+31,72,3,trim)
  for(const offset of [-36,33]){
    r(x+offset,y-43,3,77,trim)
    r(x+offset,y-46,3,3,glass)
  }
}

function gymPracticeCourt(art, colors, {x,y,target,direction}) {
  const {rect:r,line:l,oval:o}=art
  const {wall,floor,trim}=colors
  r(x-36,y-10,72,23,'#182e35')
  r(x-34,y-9,68,19,floor)
  r(x-32,y-7,64,1,'#f5e6bb66')
  l(x,y-6,x,y+9,'#f5e6bb66',1)
  o(x,y+2,7,4,'#e8dbad33')
  // Front rail aligns with the solid map strip rather than an open tile.
  r(x-36,y+8,72,3,wall)
  r(x-36,y+8,72,1,trim)
  for(const offset of [-35,0,33])r(x+offset,y+5,2,8,trim)
  if(target){
    const u=x+direction*24
    r(u-1,y-15,3,17,wall)
    o(u,y-17,8,7,trim)
    o(u,y-17,5,4,'#984d3d')
    o(u,y-17,2,2,'#ffe8b0')
  }
}

function gymInterior(art,furniture,rows,id,gym,colors) {
  const {entry,checkpoints,stage}=gym
  const {bake,rect:r,line:l}=art
  const width=rows[0].length*24, height=rows.length*24
  const walls=new Set(checkpoints.map(([,y])=>y))
  const [arenaX,arenaY]=stage.map(n=>n*24+12)
  const stageX=arenaX+24
  return bake(width,height,()=>{
    r(0,0,width,height,'#182f37')
    for(const [y,row] of rows.entries()) for(let x=1;x<row.length-1;x++){
      if(y===0||y===rows.length-1)continue
      const u=x*24,v=y*24
      if(row[x]==='#'&&(walls.has(y)||y<=2||y===entry+1)){
        r(u,v,24,24,colors.wall)
        r(u,v,24,3,colors.stone)
        r(u,v+19,24,5,'#182f3766')
        r(u+1,v+6,22,1,'#fff5cc22')
        r(u+(y%2?5:15),v+7,1,11,'#14272e44')
        r(u,v+14,24,1,'#14272e44')
      }else{
        r(u,v,24,24,colors.stone)
        if((x+y)%2===0)r(u,v,24,24,'#182f3714')
        r(u,v,24,1,'#fff5cc26')
        r(u,v,1,24,'#182f3722')
        if((x+y)%3===0){
          r(u+4,v+7,9,1,'#fff5cc24')
          r(u+12,v+17,6,1,'#182f372e')
        }
      }
    }
    // The floor inlay follows the open side of each wall and ends at the stage steps.
    const [first,second]=checkpoints
    const turnY=Math.round((first[1]+second[1])/2)
    const path=[[5,entry+1],[5,entry-1],[first[0],entry-1],[first[0],turnY],
      [second[0],turnY],[second[0],second[1]-1],[stage[0]+1,second[1]-1],[stage[0]+1,stage[1]+2]]
    for(let i=1;i<path.length;i++){
      const [x,y]=path[i-1].map(n=>n*24+12),[u,v]=path[i].map(n=>n*24+12)
      l(x,y,u,v,'#182f374d',12)
    }
    for(let i=1;i<path.length;i++){
      const [x,y]=path[i-1].map(n=>n*24+12),[u,v]=path[i].map(n=>n*24+12)
      l(x,y,u,v,colors.floor,8)
      const acrossX=x===u?1:0, acrossY=y===v?1:0
      for(const offset of [-3,3]) l(x+acrossX*offset,y+acrossY*offset,u+acrossX*offset,v+acrossY*offset,colors.trim,1)
    }
    gymCourt(art,colors,stageX,arenaY)
    for(const stand of gymStands(id,gym))gymStand(art,colors,stand)
    for(let x=53;x<width-42;x+=72)gymWindow(art,colors,x,23)
    for(const [n,[x,y]] of checkpoints.entries()){
      const u=x*24+12,v=y*24
      r(u-19,v-13,5,30,colors.wall)
      r(u+14,v-13,5,30,colors.wall)
      r(u-21,v+14,9,4,'#182f3755')
      r(u+12,v+14,9,4,'#182f3755')
      r(u-20,v-16,40,5,colors.trim)
      r(u-18,v-12,2,26,colors.glass)
      r(u+15,v-12,2,26,colors.glass)
      gymMotif(art,colors,u,v-17)
      for(let j=0;j<=n;j++)r(u-6+j*8,v+7,4,3,'#fff8cc')
    }
    for(const court of gymPracticeAreas(id,rows,gym))gymPracticeCourt(art,colors,court)
    for(const prop of furniture) furnishing(art,prop)
  })
}

export function gymSign(ctx,x,y) {
  ctx.save()
  ctx.translate(x,y)
  ctx.fillStyle='#493226'
  ctx.fillRect(-18,-2,36,24)
  ctx.fillStyle='#a96b42'
  ctx.fillRect(-16,0,32,20)
  ctx.fillStyle='#d29a5f'
  ctx.fillRect(-16,1,32,2)
  ctx.fillRect(-12,17,24,1)
  ctx.fillStyle='#6d4935'
  ctx.fillRect(-13,4,2,2)
  ctx.fillRect(11,4,2,2)
  ctx.strokeStyle='#ffedb9'
  ctx.lineWidth=2
  ctx.strokeRect(-8,5,16,10)
  ctx.beginPath()
  ctx.moveTo(-8,9);ctx.lineTo(8,9);ctx.moveTo(-4,5);ctx.lineTo(-4,15)
  ctx.moveTo(4,5);ctx.lineTo(4,15);ctx.stroke()
  ctx.restore()
}
