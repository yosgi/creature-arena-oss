"""Allow the prologue's Godot 4.7.2 Web export to start on plain LAN HTTP."""
from pathlib import Path


def enable_http_audio(bundle):
    # The export initializes its sample position tracker before checking for
    # AudioWorklet support. Our SFX use streams. Skipping this optional tracker
    # lets Godot select its built-in ScriptProcessor stream driver on HTTP.
    original = 'GodotAudio.audioPositionWorkletPromise=ctx.audioWorklet.addModule(path)'
    guarded = 'if(ctx.audioWorklet)' + original
    script = bundle.read_text()
    if guarded not in script:
        if script.count(original) != 1:
            raise RuntimeError(
                'Unexpected Godot audio loader. Recheck LAN HTTP playback for this export.')
        script = script.replace(original, guarded)
    # Expose just the export's audio-context resume function to the same-origin
    # battle frame. The parent can call it inside a real click or key gesture.
    marker = 'GodotAudio.ctx=ctx;'
    hook = (marker + 'window.arenaResumeSound=()=>'
            '{if(ctx.state==="suspended")ctx.resume().catch(()=>{})};')
    if hook not in script:
        if script.count(marker) != 1:
            raise RuntimeError('Unexpected Godot audio context initialization.')
        script = script.replace(marker, hook)
    bundle.write_text(script)


if __name__ == '__main__':
    enable_http_audio(Path(__file__).resolve().parents[3] / 'build/prologue-battle/index.js')
