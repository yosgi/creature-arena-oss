"""Allow the prologue's Godot 4.7.2 Web export to start on plain LAN HTTP."""
from pathlib import Path


def enable_http_audio(bundle):
    # The export initializes its sample position tracker before checking for
    # AudioWorklet support. Our SFX use streams. Skipping this optional tracker
    # lets Godot select its built-in ScriptProcessor stream driver on HTTP.
    original = 'GodotAudio.audioPositionWorkletPromise=ctx.audioWorklet.addModule(path)'
    guarded = 'if(ctx.audioWorklet)' + original
    script = bundle.read_text()
    if guarded in script:
        return
    if script.count(original) != 1:
        raise RuntimeError('Unexpected Godot audio loader. Recheck LAN HTTP playback for this export.')
    bundle.write_text(script.replace(original, guarded))


if __name__ == '__main__':
    enable_http_audio(Path(__file__).resolve().parents[2] / 'build/prologue-battle/index.js')
