extends RefCounted

# 令牌与比较工具。令牌全部来自 Crypto.generate_random_bytes（CSPRNG）。
# 服务端只保存令牌的 SHA-256，校验时对两边摘要做定长（与内容无关的）比较。

static var _crypto: Crypto = null


static func _get_crypto() -> Crypto:
	if _crypto == null:
		_crypto = Crypto.new()
	return _crypto


static func random_hex(num_bytes: int) -> String:
	return _get_crypto().generate_random_bytes(num_bytes).hex_encode()


# 1 .. 2^63-1 的随机种子（8 字节 CSPRNG；Godot int 为有符号 64 位，清最高位保证为正）
static func random_seed() -> int:
	var b := _get_crypto().generate_random_bytes(8)
	var v: int = b.decode_u64(0) & 0x7fffffffffffffff
	return v if v != 0 else 1


static func sha256(text: String) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish()


# 定长比较：两边都是 32 字节摘要，遍历全部字节后再判断，耗时与内容无关
static func digest_equals(a: PackedByteArray, b: PackedByteArray) -> bool:
	if a.size() != 32 or b.size() != 32:
		return false
	var diff := 0
	for i in 32:
		diff = diff | (a[i] ^ b[i])
	return diff == 0


static func token_matches(candidate: String, stored_digest: PackedByteArray) -> bool:
	if stored_digest.is_empty():
		return false
	return digest_equals(sha256(candidate), stored_digest)


# 令牌格式：只接受指定长度的小写 hex，其余直接视为无效（避免把任意输入塞进哈希表键）
static func is_hex_token(text: String, hex_len: int) -> bool:
	if text.length() != hex_len:
		return false
	for i in text.length():
		var c := text.unicode_at(i)
		var ok := (c >= 48 and c <= 57) or (c >= 97 and c <= 102)
		if not ok:
			return false
	return true
