extends Reference
# Just enough .zip reading for .osz files (Godot 3.6 has no zip reader of its own).


# {lowercase name: entry}
static func entries(path):
	var out = {}
	var f = File.new()
	if f.open(path, File.READ) != OK:
		return out
	var size = f.get_len()
	var tail_at = max(0, size - 65558)
	f.seek(tail_at)
	var tail = f.get_buffer(size - tail_at)
	var end = -1
	for i in range(tail.size() - 22, -1, -1):
		if tail[i] == 0x50 and tail[i + 1] == 0x4b and tail[i + 2] == 0x05 and tail[i + 3] == 0x06:
			end = tail_at + i
			break
	if end < 0:
		return out
	f.seek(end + 10)
	var count = f.get_16()
	f.seek(end + 16)
	var pos = f.get_32()
	for _i in range(count):
		f.seek(pos + 10)
		var method = f.get_16()
		f.seek(pos + 16)
		var crc = f.get_32()
		var packed = f.get_32()
		var full = f.get_32()
		var name_len = f.get_16()
		var skip = f.get_16() + f.get_16()
		f.seek(pos + 42)
		var local = f.get_32()
		f.seek(pos + 46)
		var name = f.get_buffer(name_len).get_string_from_utf8()
		out[name.to_lower()] = {"name": name, "method": method, "crc": crc, "packed": packed, "full": full, "local": local}
		pos += 46 + name_len + skip
	f.close()
	return out


static func read(path, e):
	var f = File.new()
	if f.open(path, File.READ) != OK:
		return PoolByteArray()
	f.seek(e["local"] + 26)
	var skip = f.get_16() + f.get_16()
	f.seek(e["local"] + 30 + skip)
	var data = f.get_buffer(e["packed"])
	f.close()
	if e["method"] == 0:
		return data
	if e["method"] != 8 or e["full"] == 0:
		return PoolByteArray()
	# zip stores bare deflate: give it a gzip header and trailer so Godot can unpack it
	var gz = PoolByteArray([31, 139, 8, 0, 0, 0, 0, 0, 0, 255])
	gz.append_array(data)
	for v in [e["crc"], e["full"]]:
		for shift in [0, 8, 16, 24]:
			gz.append((v >> shift) & 255)
	return gz.decompress(e["full"], File.COMPRESSION_GZIP)
