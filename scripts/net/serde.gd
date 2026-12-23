extends RefCounted

# JSON encoding shared by server and client. Vector2 becomes {"__v2": [x, y]}, everything else is plain JSON, so positions
# in snapshots and events survive the round trip at float precision.
const V2_KEY := "__v2"


static func encode(value: Variant) -> Variant:
	var t := typeof(value)
	if t <= TYPE_STRING:  # nil / bool / int / float / String: the most common case, so it is checked first
		return value
	match t:
		TYPE_VECTOR2, TYPE_VECTOR2I:
			var v: Vector2 = Vector2(value)
			return {V2_KEY: [v.x, v.y]}
		TYPE_DICTIONARY:
			var out := {}
			var d: Dictionary = value
			for k in d:
				var item: Variant = d[k]
				# Write simple values in place. One recursive call per field was the main cost of encoding snapshots.
				var key: Variant = k if typeof(k) == TYPE_STRING else str(k)
				out[key] = item if typeof(item) <= TYPE_STRING else encode(item)
			return out
		TYPE_ARRAY:
			var src: Array = value
			var arr: Array = []
			arr.resize(src.size())
			for i in src.size():
				var item: Variant = src[i]
				arr[i] = item if typeof(item) <= TYPE_STRING else encode(item)
			return arr
		TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_VECTOR2_ARRAY:
			var arr2: Array = []
			for item in value:
				arr2.append(encode(item))
			return arr2
		TYPE_STRING_NAME:
			return String(value)
		_:
			return value


static func decode(value: Variant) -> Variant:
	match typeof(value):
		TYPE_DICTIONARY:
			var d: Dictionary = value
			if d.size() == 1 and d.has(V2_KEY):
				# Accept only [number, number]. Malformed input is returned unchanged for the caller's type checks to reject.
				var raw: Variant = d[V2_KEY]
				if raw is Array and (raw as Array).size() == 2:
					var a: Array = raw
					if _is_number(a[0]) and _is_number(a[1]):
						return Vector2(float(a[0]), float(a[1]))
				return {V2_KEY: null}
			var out := {}
			for k in d:
				out[k] = decode(d[k])
			return out
		TYPE_ARRAY:
			var arr: Array = []
			for item in value:
				arr.append(decode(item))
			return arr
		_:
			return value


static func _is_number(v: Variant) -> bool:
	return typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT


static func to_json(value: Variant) -> String:
	return JSON.stringify(encode(value))


# Returns null if parsing fails. Uses a JSON instance so that bad frames do not log engine errors.
# Vector2i decodes to Vector2, and integers come back as floats.
static func from_json(text: String) -> Variant:
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	if json.data == null:
		return null
	return decode(json.data)
