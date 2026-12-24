"""What the page has ready when it starts (web/art.js): the big sheets of houses and scenery are kept
as unpacked pictures, so the first house of a town does not wait for a whole sheet."""
import json
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1]/'web'
SHEETS = ['world-houses', 'world-landscape']
CODE = """
const none=()=>{}, url=%s, mode=%s, asked=[]
const canvas=()=>new Proxy({},{get:(o,k)=>k in o?o[k]:k==='getImageData'?(x,y,w,h)=>({data:new Uint8ClampedArray(w*h*4),width:w,height:h}):none,set:(o,k,v)=>(o[k]=v,true)})
const sheet=()=>({width:9,height:9,style:{},clientWidth:9,clientHeight:9,getContext:canvas})
globalThis.document={documentElement:{lang:'zh',classList:{contains:()=>false},hasAttribute:()=>false},createElement:sheet,querySelector:sheet}
globalThis.Image=class{constructor(){this.width=this.height=32} async decode(){if(mode==='missing'&&/world-/.test(this.src))throw Error('no sheet')}}
globalThis.ImageData=class{}
globalThis.fetch=async()=>{throw Error('offline')}
if(mode!=='old')globalThis.createImageBitmap=async im=>{asked.push(im.src);if(mode==='refused')throw Error('too big');return {flat:im.src}}
console.warn=none
const art=await import(url+'art.js')
await art.init({sprites:{},field:{tile:24,forms:{},zones:[],rooms:[],looks:[],items:{}},partners:[]})
const imgs=(await import(url+'world/catalog.js')).art.imgs
console.log(JSON.stringify([asked,Object.fromEntries(%s.map(k=>[k,imgs[k]?imgs[k].flat?'unpacked':'picture':'none']))]))
process.exit(0)
"""


class StartSheets(unittest.TestCase):
    def ask(self, mode):
        code = CODE % (json.dumps(WEB.as_uri()+'/'), json.dumps(mode), json.dumps(SHEETS))
        run = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=60)
        self.assertEqual(0, run.returncode, run.stderr[-1500:])
        return json.loads(run.stdout)

    def test_both_big_sheets_are_unpacked_when_the_page_is_ready(self):
        asked, kept = self.ask('')
        self.assertEqual([f'./{key}.png' for key in SHEETS], sorted(asked))
        self.assertEqual(dict.fromkeys(SHEETS, 'unpacked'), kept)

    def test_the_picture_itself_serves_where_that_fails(self):
        for mode in ('old', 'refused'):  # a browser without it, and one that refuses the size
            with self.subTest(mode):
                self.assertEqual(dict.fromkeys(SHEETS, 'picture'), self.ask(mode)[1])

    def test_a_missing_sheet_does_not_stop_the_start(self):
        self.assertEqual(dict.fromkeys(SHEETS, 'none'), self.ask('missing')[1])


if __name__ == '__main__':
    unittest.main()
