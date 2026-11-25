extends RefCounted

# Web 平台桥（JavaScriptBridge）：读取地址、改写地址、sessionStorage / localStorage（读 / 写 / 删）、浏览器语言、剪贴板、系统分享。
# 非 Web 平台安全降级：地址为空、存储只在内存中、浏览器语言为空、剪贴板走 DisplayServer、分享不可用。
# 剪贴板与分享在浏览器中是异步的，结果经 copy_finished / share_finished 信号返回。

signal copy_finished(ok: bool)
signal share_finished(ok: bool)
signal clipboard_read(text: String, error: String)
signal text_file_picked(text: String, error: String)

const JOIN_PREFIX := "/join/"
const TOKEN_MIN_LENGTH := 16
const TOKEN_MAX_LENGTH := 128
const HEX_CHARS := "0123456789abcdefABCDEF"

# 非 Web 平台的存储（只在内存中，进程结束即失效）
var _memory_storage: Dictionary = {}
var _memory_local: Dictionary = {}
var _diagnostic_events: Array[String] = []
# 必须持有 JavaScript 回调对象，否则会被回收
var _copy_callback = null
var _share_callback = null
var _read_callback = null
var _file_callback = null


# 解析 /join/<token> 路径；不是邀请路径或 token 不合法时返回 ""。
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


func get_pathname() -> String:
	if not is_web():
		return ""
	return _js_string("window.location.pathname")


func get_origin() -> String:
	if not is_web():
		return ""
	return _js_string("window.location.origin")


# 用 history.replaceState 改写地址栏（不刷新页面）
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


# localStorage：跨标签页、跨刷新、关闭后重开都保留。用于语言 / 音量设置、单人存档，以及房间恢复票据
#（creature_arena.resume，见 app_settings.gd；不存 session_token）。存储被禁用 / 配额满时写入静默失败、读取为 ""。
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


# 删除 localStorage 中的键（恢复票据离开 / 失效时立即删除）
func local_remove(key: String) -> void:
	if not is_web():
		_memory_local.erase(key)
		return
	JavaScriptBridge.eval("(function(k){try{localStorage.removeItem(k);}catch(e){}})(%s)" % JSON.stringify(key), true)


# 某个 localStorage 键当前是否有值（测试与诊断用；不返回内容）
func local_has(key: String) -> bool:
	return local_get(key) != ""


# 只记录调用者提供的简短状态，不传房间凭证、邀请链接或玩家名称。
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


# 浏览器首选语言（navigator.languages[0] / navigator.language）；非 Web 返回 ""
func get_browser_language() -> String:
	if not is_web():
		return ""
	return _js_string("(function(){try{var l=navigator.languages;return (l&&l.length)?l[0]:(navigator.language||'');}catch(e){return '';}})()")


# 复制文本；结果经 copy_finished 返回（桌面版同步完成，延迟一帧发信号）。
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
	# 优先 Clipboard API（需安全上下文），失败时退回 execCommand('copy')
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


# 调起系统分享面板；结果经 share_finished 返回（用户取消也算 false）。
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
