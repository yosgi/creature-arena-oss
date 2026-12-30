"""Let the Web export of the arena use the numbers of its graphics objects again.

Every buffer, vertex array, texture or fence of WebGL gets a number from the runtime of the export, always a new one, and
the tables behind them keep an empty place for each number ever given. A battle makes some 15000 such objects a second
and frees them at once: only a few hundred are alive, yet the tables grew by about 7 MB in every short battle and were
never freed. Native drivers give a freed number out again, and here it is the same now. Each table counts for itself.

Programs and shaders keep the counter of the export: there are few, and the two must not share a number. The places of
uniforms have a counter of their own in each program and are not touched.
"""
from pathlib import Path

GROWS = 'getNewId:table=>{var ret=GL.counter++;for(var i=table.length;i<ret;i++){table[i]=null}return ret}'
# Whoever frees an object empties its place in the table. The places are collected only when the table is full, so this
# costs next to nothing for each number, and a number rests for a while before it comes back.
AGAIN = ('getNewId:table=>{if(table===GL.programs||table===GL.shaders||table===GL.contexts){'
         'var ret=GL.counter++;for(var i=table.length;i<ret;i++){table[i]=null}return ret}'
         'var free=table.free||=[];if(!free.length&&table.length>=(table.full||=1024)){'
         'for(var i=table.length-1;i>0;i--)if(!table[i])free.push(i);'
         'if(free.length*2<table.length)table.full=table.length*2}'
         'if(free.length)return free.pop();if(!table.length)table.push(null);table.push(null);return table.length-1}')


def reuse_names(bundle):
    script = bundle.read_text()
    if AGAIN in script:
        return
    if script.count(GROWS) != 1:
        raise RuntimeError('Unexpected table of graphics objects. Recheck the memory of a long battle for this export.')
    bundle.write_text(script.replace(GROWS, AGAIN))


if __name__ == '__main__':
    reuse_names(Path(__file__).resolve().parents[3]/'build/prologue-battle/index.js')
