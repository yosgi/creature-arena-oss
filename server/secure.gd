extends RefCounted

# Tokens and comparison. Tokens come from Crypto.generate_random_bytes. The server stores only their SHA-256 and compares
# digests in constant time.

static var _crypto: Crypto = null


static func _get_crypto() -> Crypto:
	if _crypto == null:
		_crypto = Crypto.new()
	return _crypto


static func random_hex(num_bytes: int) -> String:
	return _get_crypto().generate_random_bytes(num_bytes).hex_encode()


# Random seed in 1 .. 2^63-1: 8 random bytes with the top bit cleared, since Godot's int is signed.
static func random_seed() -> int:
	var b := _get_crypto().generate_random_bytes(8)
	var v: int = b.decode_u64(0) & 0x7fffffffffffffff
	return v if v != 0 else 1


static func sha256(text: String) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish()


# Constant-time comparison of two 32-byte digests: always reads every byte, so timing reveals nothing.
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


# Accepts only lower-case hex of the given length, which keeps arbitrary input out of dictionary keys.
static func is_hex_token(text: String, hex_len: int) -> bool:
	if text.length() != hex_len:
		return false
	for i in text.length():
		var c := text.unicode_at(i)
		var ok := (c >= 48 and c <= 57) or (c >= 97 and c <= 102)
		if not ok:
			return false
	return true
