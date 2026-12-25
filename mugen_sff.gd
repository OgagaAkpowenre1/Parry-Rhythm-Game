class_name MugenSff
extends Reference
# Reads a MUGEN .sff sprite file and decodes its sprites to RGBA images, so fans can import a fighter
# straight from its own files (no Fighter Factory, no Python).
#
#   var sff = MugenSff.new()
#   if not sff.load_from("C:/mugen/chars/kfm/kfm.sff"): print(sff.error)
#   sff.has(0, 0)               is there a sprite group 0, image 0?
#   sff.axis(0, 0)              [x, y]: the sprite's origin, where MUGEN pins it (between the feet)
#   sff.size(0, 0)              [w, h] in pixels
#   var img = sff.image_of(0, 0)    decoded RGBA Image (palette colour 0 is transparent), or null + .error
#
# SFF v1 palettes: a sprite flagged "same palette" uses the file's SHARED palette, the one carried by the first
# sprite that has one, and only a sprite with its own palette keeps it (Fighter Factory does exactly this: in
# a typical file the portraits come first with palettes of their own, and every body sprite after them is
# drawn with the palette of the first portrait, not the second). Taking "previous" literally gave black bodies.
#
# Supported: SFF v1 (PCX sprites, shared or own palettes) and SFF v2 with raw, RLE8, LZ5 and 24/32-bit PNG
# sprites. A sprite that cannot be decoded (a format it does not support such as v2 RLE5 or indexed PNG, a
# damaged sprite, a missing palette) makes image_of() return null with `error` naming the reason; it never
# stops the other sprites from loading, and a sprite is never decoded into guessed pixels (the decoded size
# must match the size the file declares). `warnings` lists oddities in the file itself (e.g. a header that
# promises more sprites than the file holds).

var path = ""
var error = ""
var version = 0
var warnings = []

var _buf = PoolByteArray()
var _entries = []        # file order; each: {"g","i","ax","ay","w","h","linked","off","len","fmt","pal"}
var _index = {}          # "g_i" -> position in _entries (the last one wins, like MUGEN)
var _cache = {}          # position -> decoded Image
var _idx_cache = {}      # v2: position -> palette indices (a link reuses them with its own palette)
var _palettes = []       # v2: [{"off", "len", "linked", "n"}]
var _ldata = 0
var _tdata = 0


func load_from(p) -> bool:
	path = p
	error = ""
	var f = File.new()
	if f.open(p, File.READ) != OK:
		error = "cannot open " + p
		return false
	_buf = f.get_buffer(f.get_len())
	f.close()
	if _buf.size() < 64 or _buf.subarray(0, 11).get_string_from_ascii() != "ElecbyteSpr":
		error = p + " is not an SFF file (missing the ElecbyteSpr signature)"
		return false
	version = _buf[15]
	if version == 1:
		return _read_v1()
	if version == 2:
		return _read_v2()
	error = "%s: unsupported SFF version %d (this reads v1 and v2)" % [p, version]
	return false


func has(g, i):
	return _index.has("%d_%d" % [g, i])


func axis(g, i):
	var e = _entries[_index["%d_%d" % [g, i]]]
	return [e["ax"], e["ay"]]


func size(g, i):
	var e = _entries[_index["%d_%d" % [g, i]]]
	return [e["w"], e["h"]]


func count():
	return _entries.size()


# ---- helpers ---------------------------------------------------------------------------------------

func _u16(o):
	return _buf[o] | (_buf[o + 1] << 8)


func _s16(o):
	var v = _u16(o)
	return v - 65536 if v >= 32768 else v


func _u32(o):
	return _buf[o] | (_buf[o + 1] << 8) | (_buf[o + 2] << 16) | (_buf[o + 3] << 24)


# ---- SFF v1 ----------------------------------------------------------------------------------------

func _read_v1() -> bool:
	var count = _u32(20)
	var off = _u32(24)
	var shared_pal = PoolByteArray()          # the palette of the first sprite that carries one
	for n in range(count):
		if off <= 0 or off + 32 > _buf.size():
			if n == 0:
				error = "%s: the first sprite is outside the file" % path
				return false
			warnings.append("the header promises %d sprites but the file holds %d" % [count, n])
			break
		var nxt = _u32(off)
		var length = _u32(off + 4)
		var e = {"g": _u16(off + 12), "i": _u16(off + 14), "ax": _s16(off + 8), "ay": _s16(off + 10),
				"linked": _u16(off + 16), "off": off + 32, "len": length, "fmt": 0, "pal": PoolByteArray(), "w": 0, "h": 0}
		var same_pal = _buf[off + 18] != 0
		if length == 0:                                     # a link: same pixels and palette as an earlier sprite
			if e["linked"] >= n:
				e["broken"] = "sprite %d_%d links to sprite %d, which does not exist yet" % [e["g"], e["i"], e["linked"]]
			else:
				var src = _entries[e["linked"]]
				if src.has("broken"):
					e["broken"] = "sprite %d_%d links to a sprite that is damaged (%s)" % [e["g"], e["i"], src["broken"]]
				else:
					e["w"] = src["w"]
					e["h"] = src["h"]
		else:
			var p0 = off + 32
			if off + 32 + length > _buf.size() or length < 129:
				e["broken"] = "sprite %d_%d is cut off" % [e["g"], e["i"]]
			elif _buf[p0 + 3] != 8 or _buf[p0 + 65] != 1:
				e["broken"] = "sprite %d_%d is not an 8-bit single-plane PCX (only those are supported)" % [e["g"], e["i"]]
			else:
				e["w"] = _u16(p0 + 8) - _u16(p0 + 4) + 1
				e["h"] = _u16(p0 + 10) - _u16(p0 + 6) + 1
				var end = p0 + length
				if not same_pal and length >= 129 + 769 and _buf[end - 769] == 12:
					e["pal"] = _buf.subarray(end - 768, end - 1)           # its own palette
					if shared_pal.size() != 768:
						shared_pal = e["pal"]
		_entries.append(e)
		_index["%d_%d" % [e["g"], e["i"]]] = n
		off = nxt
	# sprites without a palette of their own use the shared one; a link uses its source's palette
	for e in _entries:
		if e.has("broken"):
			continue
		if e["len"] == 0:
			e["pal"] = _entries[e["linked"]]["pal"]
		elif e["pal"].size() != 768:
			if shared_pal.size() == 768:
				e["pal"] = shared_pal
			else:
				e["broken"] = "sprite %d_%d has no palette and the file has none to share" % [e["g"], e["i"]]
	return true


func _decode_v1(e):
	if e.has("broken"):
		error = e["broken"]
		return null
	var p0 = e["off"]
	var w = e["w"]
	var h = e["h"]
	var bpl = _u16(p0 + 66)
	if bpl < w:
		error = "bad PCX line length in sprite %d_%d" % [e["g"], e["i"]]
		return null
	var end = p0 + e["len"]
	if end - 769 > p0 and _buf[end - 769] == 12:
		end -= 769
	var out = PoolByteArray()
	out.resize(w * h)
	for z in range(w * h):
		out[z] = 0
	var pos = p0 + 128
	for y in range(h):
		var x = 0
		var row = y * w
		while x < bpl:
			if pos >= end:
				error = "sprite %d_%d: pixel data ends early" % [e["g"], e["i"]]
				return null
			var b = _buf[pos]
			pos += 1
			var run = 1
			if (b & 0xC0) == 0xC0:
				run = b & 0x3F
				if pos >= end:
					error = "sprite %d_%d: pixel data ends early" % [e["g"], e["i"]]
					return null
				b = _buf[pos]
				pos += 1
			for k in range(run):
				if x < w:
					out[row + x] = b
				x += 1
	return _to_image(w, h, out, e["pal"], 3)


# ---- SFF v2 ----------------------------------------------------------------------------------------

func _read_v2() -> bool:
	var first = _u32(36)
	var count = _u32(40)
	var pal_first = _u32(44)
	var pal_count = _u32(48)
	_ldata = _u32(52)
	_tdata = _u32(60)
	for n in range(pal_count):
		var o = pal_first + n * 16
		if o + 16 > _buf.size():
			error = "%s: palette table runs past the end of the file" % path
			return false
		_palettes.append({"n": _u16(o + 4), "linked": _u16(o + 6), "off": _u32(o + 8), "len": _u32(o + 12)})
	for n in range(count):
		var o = first + n * 28
		if o + 28 > _buf.size():
			error = "%s: sprite %d of %d runs past the end of the file" % [path, n, count]
			return false
		var flags = _u16(o + 26)
		var e = {"g": _u16(o), "i": _u16(o + 2), "w": _u16(o + 4), "h": _u16(o + 6), "ax": _s16(o + 8), "ay": _s16(o + 10),
				"linked": _u16(o + 12), "fmt": _buf[o + 14], "depth": _buf[o + 15],
				"off": _u32(o + 16) + (_tdata if (flags & 1) != 0 else _ldata), "len": _u32(o + 20), "palidx": _u16(o + 24)}
		_entries.append(e)
		_index["%d_%d" % [e["g"], e["i"]]] = n
	return true


func _palette_v2(idx):
	var guard = 0
	while idx < _palettes.size() and _palettes[idx]["len"] == 0 and guard < 16:
		idx = _palettes[idx]["linked"]
		guard += 1
	if idx >= _palettes.size() or _palettes[idx]["len"] == 0:
		return PoolByteArray()
	var p = _palettes[idx]
	var start = _ldata + p["off"]
	return _buf.subarray(start, start + p["len"] - 1)


# the pixels of a v2 sprite as palette indices ({"idx"}), or as a finished image for 24/32-bit PNG ({"image"});
# null with `error` set if it cannot be decoded. Cached, because links reuse them.
func _indices_v2(pos):
	if _idx_cache.has(pos):
		return _idx_cache[pos]
	var e = _entries[pos]
	var w = e["w"]
	var h = e["h"]
	var start = e["off"]
	var stop = start + e["len"] - 1
	if stop >= _buf.size():
		error = "sprite %d_%d is cut off" % [e["g"], e["i"]]
		return null
	var fmt = e["fmt"]
	var idx = null
	if fmt == 0:
		if e["len"] != w * h:
			error = "sprite %d_%d: raw data is %d bytes, expected %d" % [e["g"], e["i"], e["len"], w * h]
			return null
		idx = _buf.subarray(start, stop)
	elif fmt == 2:
		idx = _rle8(_buf.subarray(start + 4, stop), w * h)
	elif fmt == 4:
		idx = _lz5(_buf.subarray(start + 4, stop), w * h)
	elif fmt == 11 or fmt == 12:
		var img2 = Image.new()
		if img2.load_png_from_buffer(_buf.subarray(start + 4, stop)) != OK and img2.load_png_from_buffer(_buf.subarray(start, stop)) != OK:
			error = "sprite %d_%d: the PNG data could not be read" % [e["g"], e["i"]]
			return null
		if img2.get_width() != w or img2.get_height() != h:
			error = "sprite %d_%d: PNG is %dx%d but the file says %dx%d" % [e["g"], e["i"], img2.get_width(), img2.get_height(), w, h]
			return null
		img2.convert(Image.FORMAT_RGBA8)
		_idx_cache[pos] = {"image": img2}
		return _idx_cache[pos]
	elif fmt == 3:
		error = "sprite %d_%d uses RLE5 compression, which is not supported yet" % [e["g"], e["i"]]
		return null
	elif fmt == 10:
		error = "sprite %d_%d is an indexed PNG, which is not supported yet" % [e["g"], e["i"]]
		return null
	else:
		error = "sprite %d_%d uses unknown format %d" % [e["g"], e["i"], fmt]
		return null
	if idx == null or idx.size() != w * h:
		error = "sprite %d_%d did not decode to %dx%d pixels" % [e["g"], e["i"], w, h]
		return null
	_idx_cache[pos] = {"idx": idx}
	return _idx_cache[pos]


func _decode_v2(pos):
	var e = _entries[pos]
	var src_pos = pos
	var guard = 0
	while _entries[src_pos]["len"] == 0 and guard < 16:          # follow links to the sprite that holds the pixels
		var lk = _entries[src_pos]["linked"]
		if lk >= _entries.size() or lk == src_pos:
			error = "sprite %d_%d links to a sprite that does not exist" % [e["g"], e["i"]]
			return null
		src_pos = lk
		guard += 1
	if _entries[src_pos]["len"] == 0:
		error = "sprite %d_%d is a link to a link to a link ... (too deep)" % [e["g"], e["i"]]
		return null
	var res = _indices_v2(src_pos)
	if res == null:
		return null
	if res.has("image"):
		return res["image"]
	var pal = _palette_v2(e["palidx"])                # the sprite's OWN palette: a link is often a palette swap
	if pal.size() < 4:
		error = "sprite %d_%d has no palette (palette %d)" % [e["g"], e["i"], e["palidx"]]
		return null
	var src = _entries[src_pos]
	return _to_image(src["w"], src["h"], res["idx"], pal, 4)


static func _rle8(rle, size):
	var p = PoolByteArray()
	p.resize(size)
	var i = 0
	var j = 0
	var L = rle.size()
	while j < size and i < L:
		var n = 1
		var d = rle[i]
		i += 1
		if (d & 0xC0) == 0x40:
			n = d & 0x3F
			if i >= L:
				break
			d = rle[i]
			i += 1
		while n > 0 and j < size:
			p[j] = d
			j += 1
			n -= 1
	if j < size:
		return PoolByteArray()
	return p


# LZ5, the compression MUGEN 1.1 uses for most v2 sprites
static func _lz5(rle, size):
	var p = PoolByteArray()
	p.resize(size)
	var L = rle.size()
	if L < 2:
		return p
	var i = 0
	var j = 0
	var n = 0
	var ct = rle[0]
	var cts = 0
	var rb = 0
	var rbc = 0
	i = 1
	while i < L and j < size:
		var d = rle[i]
		i += 1
		if (ct & (1 << cts)) != 0:
			if (d & 0x3F) == 0:
				if i + 1 >= L:
					break
				d = ((d << 2) | rle[i]) + 1
				i += 1
				n = rle[i] + 2
				i += 1
			else:
				rb |= (d & 0xC0) >> rbc
				rbc += 2
				n = d & 0x3F
				if rbc < 8:
					if i >= L:
						break
					d = rle[i] + 1
					i += 1
				else:
					d = rb + 1
					rb = 0
					rbc = 0
			while n >= 0:
				if j < size and j - d >= 0:
					p[j] = p[j - d]
					j += 1
				n -= 1
		else:
			if (d & 0xE0) == 0:
				if i >= L:
					break
				n = rle[i] + 8
				i += 1
			else:
				n = d >> 5
				d &= 0x1F
			while n > 0:
				if j < size:
					p[j] = d
					j += 1
				n -= 1
		cts += 1
		if cts >= 8:
			if i >= L:
				break
			ct = rle[i]
			cts = 0
			i += 1
	if j < size:
		return PoolByteArray()
	return p


# ---- shared ----------------------------------------------------------------------------------------

# colour 0 is transparent, like MUGEN. `stride` is bytes per palette entry: 3 (RGB, v1) or 4 (RGBA, v2)
static func _to_image(w, h, idx, pal, stride):
	var px = PoolByteArray()
	px.resize(w * h * 4)
	var n = w * h
	var colors = pal.size() / stride
	for k in range(n):
		var c = idx[k]
		var o = k * 4
		if c == 0 or c >= colors:
			px[o] = 0
			px[o + 1] = 0
			px[o + 2] = 0
			px[o + 3] = 0
			continue
		var q = c * stride
		px[o] = pal[q]
		px[o + 1] = pal[q + 1]
		px[o + 2] = pal[q + 2]
		px[o + 3] = 255
	var img = Image.new()
	img.create_from_data(w, h, false, Image.FORMAT_RGBA8, px)
	return img


func image_of(g, i):
	if not has(g, i):
		error = "there is no sprite %d,%d in %s" % [g, i, path]
		return null
	var pos = _index["%d_%d" % [g, i]]
	if _cache.has(pos):
		return _cache[pos]
	var img = null
	if version == 1:
		var e = _entries[pos]
		if e["len"] == 0:
			var src = _entries[e["linked"]]
			img = image_of(src["g"], src["i"])
		else:
			img = _decode_v1(e)
	else:
		img = _decode_v2(pos)
	if img != null:
		_cache[pos] = img
	return img
