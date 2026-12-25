class_name MugenText
extends Reference
# Reads MUGEN's text files (.def .air .cns .cmd .st) from raw bytes.
#
# Why: File.get_as_text() returns an EMPTY string for a file with any byte that is not valid UTF-8, and
# a lot of downloaded fighters have them (accents or Japanese in a comment, saved in a legacy code page,
# or the whole file in UTF-16). The importer then saw a .def with no "sprite =" line. Godot's
# get_string_from_utf8() is no better on bad input (garbage or empty), so validity is checked by hand.
#
#   var text = MugenText.read("res://fighters/x/x.def")      # "" only if the file cannot be opened
#   var text2 = MugenText.decode(bytes)
#
# What it does:
#   UTF-16 (byte-order mark)        decoded; characters outside plain ASCII become "?"
#   valid UTF-8 (with or without a BOM)   decoded as is
#   anything else (Shift-JIS, Latin-1 ...)  every byte above 127 becomes "?", so the structure of the file
#                                          (lines, sections, keys, numbers, file names) is always intact
# The file names, keys and numbers MUGEN files depend on are plain ASCII, so nothing the importer needs is lost.


static func read(path):
	var f = File.new()
	if f.open(path, File.READ) != OK:
		return ""
	var bytes = f.get_buffer(f.get_len())
	f.close()
	return decode(bytes)


static func decode(bytes):
	var n = bytes.size()
	if n == 0:
		return ""
	if n >= 2 and ((bytes[0] == 0xFF and bytes[1] == 0xFE) or (bytes[0] == 0xFE and bytes[1] == 0xFF)):
		return _utf16(bytes)
	var start = 0
	if n >= 3 and bytes[0] == 0xEF and bytes[1] == 0xBB and bytes[2] == 0xBF:
		start = 3
	if _valid_utf8(bytes, start):
		if start == 0:
			return bytes.get_string_from_utf8()
		return bytes.subarray(start, n - 1).get_string_from_utf8()
	return _ascii_only(bytes, start)


static func _valid_utf8(bytes, start):
	var n = bytes.size()
	var i = start
	while i < n:
		var b = bytes[i]
		if b < 0x80:
			i += 1
			continue
		var extra = 0
		if b >= 0xC2 and b <= 0xDF:
			extra = 1
		elif b >= 0xE0 and b <= 0xEF:
			extra = 2
		elif b >= 0xF0 and b <= 0xF4:
			extra = 3
		else:
			return false
		if i + extra >= n:
			return false
		for k in range(1, extra + 1):
			if (bytes[i + k] & 0xC0) != 0x80:
				return false
		i += extra + 1
	return true


# bytes above 127 -> "?", NUL -> space (a NUL would end the string)
static func _ascii_only(bytes, start):
	var out = PoolByteArray()
	out.resize(bytes.size() - start)
	for i in range(start, bytes.size()):
		var b = bytes[i]
		if b == 0:
			b = 0x20
		elif b > 127:
			b = 0x3F
		out[i - start] = b
	return out.get_string_from_ascii()


static func _utf16(bytes):
	var big = (bytes[0] == 0xFE)
	var out = PoolByteArray()
	var i = 2
	while i + 1 < bytes.size():
		var u = (bytes[i] << 8 | bytes[i + 1]) if big else (bytes[i + 1] << 8 | bytes[i])
		if u == 0:
			u = 0x20
		elif u > 127:
			u = 0x3F
		out.append(u)
		i += 2
	return out.get_string_from_ascii()
