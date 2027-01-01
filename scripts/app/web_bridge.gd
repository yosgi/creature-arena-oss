extends RefCounted

# Browser features through JavaScriptBridge: address, session and local storage, language, clipboard and sharing.
# On other platforms the address and language are empty, storage lives in memory, the clipboard uses DisplayServer and
# sharing is unavailable. Clipboard and sharing are asynchronous and answer with copy_finished and share_finished.

signal copy_finished(ok: bool)
signal share_finished(ok: bool)
signal clipboard_read(text: String, error: String)
signal text_file_picked(text: String, error: String)

const JOIN_PREFIX := "/join/"
const TOKEN_MIN_LENGTH := 16
const TOKEN_MAX_LENGTH := 128
const HEX_CHARS := "0123456789abcdefABCDEF"

# Storage for other platforms; lost when the process ends.
var _memory_storage: Dictionary = {}
var _memory_local: Dictionary = {}
var _diagnostic_events: Array[String] = []
# Keep a reference to the JavaScript callbacks, or they are freed.
var _copy_callback = null
var _share_callback = null
var _read_callback = null
var _file_callback = null


# Token from /join/<token>, or "" for any other path.
static func parse_join_token(path: String) -> String:
	var p := path.strip_edges()
	if not p.begins_with(JOIN_PREFIX):
		return ""
	var token := p.substr(JOIN_PREFIX.length())
	if token.ends_with("/"):
		token = token.substr(0, token.length() - 1)
	if token.length() < TOKEN_MIN_LENGTH or token.length() > TOKEN_MAX_LENGTH:
		return ""
	for i in token.length():
		if not HEX_CHARS.contains(token[i]):
			return ""
	return token


func is_web() -> bool:
	return OS.has_feature("web")


func developer_mode_requested() -> bool:
	if not is_web():
		return false
	return _js_string("(function(){var l=window.location;return ['localhost','127.0.0.1','[::1]'].includes(l.hostname)&&new URLSearchParams(l.search).get('dev')==='1'?'yes':'';})()") == "yes"


# The project website serves only this game: no story, no move gallery and no game server. Its page says so.
func solo_only() -> bool:
	return is_web() and _js_string("window.soloOnly===true?'yes':''") == "yes"


func get_pathname() -> String:
	if not is_web():
		return ""
	return _js_string("window.location.pathname")


func get_origin() -> String:
	if not is_web():
		return ""
	return _js_string("window.location.origin")


# Uses history.replaceState, so the page does not reload.
func replace_path(path: String) -> void:
	if not is_web():
		return
	JavaScriptBridge.eval("(function(p){try{history.replaceState(null,'',p);}catch(e){}})(%s)" % JSON.stringify(path), true)


func session_get(key: String) -> String:
	if not is_web():
		return str(_memory_storage.get(key, ""))
	return _js_string("(function(k){try{return sessionStorage.getItem(k);}catch(e){return null;}})(%s)" % JSON.stringify(key))


func session_set(key: String, value: String) -> void:
	if not is_web():
		_memory_storage[key] = value
		return
	JavaScriptBridge.eval("(function(k,v){try{sessionStorage.setItem(k,v);}catch(e){}})(%s,%s)" % [JSON.stringify(key), JSON.stringify(value)], true)


func session_remove(key: String) -> void:
	if not is_web():
		_memory_storage.erase(key)
		return
	JavaScriptBridge.eval("(function(k){try{sessionStorage.removeItem(k);}catch(e){}})(%s)" % JSON.stringify(key), true)


# Shared by all tabs and kept after closing. Holds settings, the solo save and resume tickets, never a session_token.
# With storage disabled or full, writes fail silently and reads return "".
func local_get(key: String) -> String:
	if not is_web():
		return str(_memory_local.get(key, ""))
	return _js_string("(function(k){try{return localStorage.getItem(k);}catch(e){return null;}})(%s)" % JSON.stringify(key))


func local_set(key: String, value: String) -> void:
	if not is_web():
		_memory_local[key] = value
		return
	JavaScriptBridge.eval("(function(k,v){try{localStorage.setItem(k,v);}catch(e){}})(%s,%s)" % [JSON.stringify(key), JSON.stringify(value)], true)


# The save backend needs a truthful result. Verify in the same JS call to avoid
# copying a large save back across the Godot/JavaScript boundary on every write.
func local_set_checked(key: String, value: String) -> String:
	if not is_web():
		_memory_local[key] = value
		return ""
	var result: Variant = JavaScriptBridge.eval("(function(k,v){try{localStorage.setItem(k,v);return localStorage.getItem(k)===v?'':'write_failed';}catch(e){return e&&e.name==='QuotaExceededError'?'quota_exceeded':'unavailable';}})(%s,%s)" % [JSON.stringify(key), JSON.stringify(value)], true)
	return str(result) if result is String else "unavailable"


func local_remove(key: String) -> void:
	if not is_web():
		_memory_local.erase(key)
		return
	JavaScriptBridge.eval("(function(k){try{localStorage.removeItem(k);}catch(e){}})(%s)" % JSON.stringify(key), true)


# Never returns the content.
func local_has(key: String) -> bool:
	return local_get(key) != ""


# Callers pass short states only: no credentials, invitation links or player names.
func log_diagnostic(kind: String, detail: String = "") -> void:
	if not is_web():
		_diagnostic_events.append("%s %s %s" % [Time.get_datetime_string_from_system(), kind, detail])
		if _diagnostic_events.size() > 160:
			_diagnostic_events.pop_front()
		return
	JavaScriptBridge.eval("if (window.__creatureArenaLog) window.__creatureArenaLog(%s,%s)" % [JSON.stringify(kind), JSON.stringify(detail)], true)


func diagnostic_text() -> String:
	if is_web():
		return _js_string("window.__creatureArenaDiagnosticText ? window.__creatureArenaDiagnosticText() : 'Diagnostics unavailable'")
	return "Pokémon Rumblefield diagnostic log\n" + "\n".join(_diagnostic_events)


# "" outside the web.
func get_browser_language() -> String:
	if not is_web():
		return ""
	return _js_string("(function(){try{var l=navigator.languages;return (l&&l.length)?l[0]:(navigator.language||'');}catch(e){return '';}})()")


# Answers with copy_finished. Desktop copies at once but still emits the signal one frame later.
func copy_to_clipboard(text: String) -> void:
	if not is_web():
		var ok := DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
		if ok:
			DisplayServer.clipboard_set(text)
		_emit_copy.call_deferred(ok)
		return
	_copy_callback = JavaScriptBridge.create_callback(_on_js_copy_done)
	var win = JavaScriptBridge.get_interface("window")
	win.__creatureArenaCopyDone = _copy_callback
	# The Clipboard API needs a secure context; fall back to execCommand('copy').
	var js := """(function(t){
		var done = window.__creatureArenaCopyDone;
		function fallback(){
			var ta = null;
			var selection = window.getSelection();
			var ranges = [];
			if (selection) for (var i = 0; i < selection.rangeCount; i++) ranges.push(selection.getRangeAt(i));
			var active = document.activeElement;
			var scrollX = window.scrollX, scrollY = window.scrollY;
			var ok = false;
			try {
				ta = document.createElement('textarea');
				ta.value = t; ta.setAttribute('readonly', '');
				ta.style.cssText = 'position:fixed;left:0;top:0;width:1px;height:1px;opacity:0;pointer-events:none;font-size:16px;';
				document.body.appendChild(ta);
				ta.focus({preventScroll:true});
				ta.select(); ta.setSelectionRange(0, t.length);
				ok = document.execCommand('copy');
			} catch (e) {
				ok = false;
			} finally {
				if (ta && ta.parentNode) ta.parentNode.removeChild(ta);
				try {
					if (selection) {
						selection.removeAllRanges();
						for (var j = 0; j < ranges.length; j++) selection.addRange(ranges[j]);
					}
					if (active && active.focus) active.focus({preventScroll:true});
					window.scrollTo(scrollX, scrollY);
				} catch (e) {}
				done(!!ok);
			}
		}
		try {
			if (navigator.clipboard && window.isSecureContext) {
				navigator.clipboard.writeText(t).then(function(){ done(true); }, fallback);
			} else { fallback(); }
		} catch (e) { fallback(); }
	})(%s)""" % JSON.stringify(text)
	JavaScriptBridge.eval(js, true)


# Import large saves without ever inserting their JSON into a TextEdit.
func read_clipboard_text() -> void:
	if not is_web():
		clipboard_read.emit(DisplayServer.clipboard_get(), "")
		return
	_read_callback = JavaScriptBridge.create_callback(_on_js_clipboard_read)
	JavaScriptBridge.get_interface("window").__creatureArenaReadDone = _read_callback
	JavaScriptBridge.eval("(function(){var done=window.__creatureArenaReadDone;if(!navigator.clipboard||!navigator.clipboard.readText){done('','unavailable');return;}navigator.clipboard.readText().then(function(t){done(t,'');},function(){done('','unavailable');});})()", true)


func pick_text_file() -> void:
	if not is_web():
		text_file_picked.emit("", "unavailable")
		return
	_file_callback = JavaScriptBridge.create_callback(_on_js_file_picked)
	JavaScriptBridge.get_interface("window").__creatureArenaFileDone = _file_callback
	JavaScriptBridge.eval("(function(){var done=window.__creatureArenaFileDone;var input=document.createElement('input');input.type='file';input.accept='.json,application/json';input.style.display='none';document.body.appendChild(input);input.onchange=function(){var file=input.files&&input.files[0];if(!file){input.remove();return;}if(file.size>1048576){done('','too_large');input.remove();return;}var reader=new FileReader();reader.onload=function(){done(String(reader.result||''),'');input.remove();};reader.onerror=function(){done('','unavailable');input.remove();};reader.readAsText(file);};input.click();})()", true)


func can_share() -> bool:
	if not is_web():
		return false
	var v: Variant = JavaScriptBridge.eval("(typeof navigator.share === 'function')", true)
	return v is bool and bool(v)


# Answers with share_finished; cancelling counts as false.
func share_link(title: String, url: String) -> void:
	if not can_share():
		_emit_share.call_deferred(false)
		return
	_share_callback = JavaScriptBridge.create_callback(_on_js_share_done)
	var win = JavaScriptBridge.get_interface("window")
	win.__creatureArenaShareDone = _share_callback
	var js := """(function(title, url){
		var done = window.__creatureArenaShareDone;
		try {
			navigator.share({title: title, url: url}).then(function(){ done(true); }, function(){ done(false); });
		} catch (e) { done(false); }
	})(%s, %s)""" % [JSON.stringify(title), JSON.stringify(url)]
	JavaScriptBridge.eval(js, true)


func _emit_copy(ok: bool) -> void:
	copy_finished.emit(ok)


func _emit_share(ok: bool) -> void:
	share_finished.emit(ok)


func _on_js_copy_done(args: Array) -> void:
	copy_finished.emit(not args.is_empty() and bool(args[0]))


func _on_js_share_done(args: Array) -> void:
	share_finished.emit(not args.is_empty() and bool(args[0]))


func _on_js_clipboard_read(args: Array) -> void:
	clipboard_read.emit(str(args[0]) if args.size() > 0 else "", str(args[1]) if args.size() > 1 else "unavailable")


func _on_js_file_picked(args: Array) -> void:
	text_file_picked.emit(str(args[0]) if args.size() > 0 else "", str(args[1]) if args.size() > 1 else "unavailable")


func _js_string(expr: String) -> String:
	var v: Variant = JavaScriptBridge.eval(expr, true)
	if v == null:
		return ""
	return str(v)
