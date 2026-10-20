extends RefCounted

# 列表用小头像：每个形态只取 Idle（缺失时 Walk）图集朝下一行的第一帧，按需加载并缓存；
# 不构建完整 SpriteSet（5 种动作 × 8 方向），手机首次进入图鉴不会解码 100 套动画。
# 列表界面把"控件 ← 头像"的请求放进队列，每帧最多处理 per_frame 个（pump），滚动列表不会一次卡住。

const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")

var per_frame := 6
var loads := 0                    # 实际加载（解码）次数，测试用
var _cache: Dictionary = {}       # sprite_dir -> Texture2D 或 null（无素材）
var _queue: Array = []            # [Object（TextureRect / Button）, sprite_dir]


func icon_for_dir(sprite_dir: String) -> Texture2D:
	if sprite_dir == "":
		return null
	if _cache.has(sprite_dir):
		return _cache[sprite_dir]
	var tex: Texture2D = _load_first_frame(sprite_dir.trim_suffix("/"))
	_cache[sprite_dir] = tex
	return tex


func icon_for_form(content, form_id: String) -> Texture2D:
	return icon_for_dir(str(content.form(form_id).get("sprite_dir", "")))


func is_cached(sprite_dir: String) -> bool:
	return _cache.has(sprite_dir)


# 请求把头像放到控件上（TextureRect.texture 或 Button.icon）；已缓存时立即放置
func request(target: Object, sprite_dir: String) -> void:
	if _cache.has(sprite_dir):
		_apply(target, _cache[sprite_dir])
		return
	_queue.append([target, sprite_dir])


func pending() -> int:
	return _queue.size()


# 处理最多 limit 个请求（默认 per_frame）；返回剩余数量
func pump(limit: int = -1) -> int:
	var n := per_frame if limit < 0 else limit
	while n > 0 and not _queue.is_empty():
		var item: Array = _queue.pop_front()
		var target: Object = item[0]
		if not is_instance_valid(target):
			continue
		_apply(target, icon_for_dir(str(item[1])))
		n -= 1
	return _queue.size()


func clear_queue() -> void:
	_queue.clear()


func _apply(target: Object, tex: Texture2D) -> void:
	if tex == null or not is_instance_valid(target):
		return
	if target is TextureRect:
		(target as TextureRect).texture = tex
	elif target is Button:
		(target as Button).icon = tex


func _load_first_frame(base: String) -> Texture2D:
	var info := SpriteLibrary.parse_anim_data(base + "/AnimData.xml")
	for anim_name in ["Idle", "Walk"]:
		if not info.has(anim_name):
			continue
		var entry: Dictionary = info[anim_name]
		var fw: int = int(entry.get("frame_width", 0))
		var fh: int = int(entry.get("frame_height", 0))
		var png := "%s/%s-Anim.png" % [base, str(entry.get("source", anim_name))]
		if fw <= 0 or fh <= 0 or not ResourceLoader.exists(png):
			continue
		var tex := load(png) as Texture2D
		if tex == null or tex.get_width() < fw or tex.get_height() < fh:
			continue
		loads += 1
		var at := AtlasTexture.new()
		at.atlas = tex
		at.region = Rect2(0, 0, fw, fh)
		return at
	return null
