class_name VrmThumbnailExtractor
extends RefCounted

const GLB_MAGIC: int = 0x46546C67 # "glTF"
const GLB_CHUNK_JSON: int = 0x4E4F534A # "JSON"
const GLB_CHUNK_BIN: int = 0x004E4942 # "BIN\0"
const MAX_JSON_CHUNK_BYTES: int = 16 * 1024 * 1024
const MAX_THUMBNAIL_BYTES: int = 8 * 1024 * 1024
const DEFAULT_COVER_SIZE_PX: int = 256
const DEFAULT_CORNER_RADIUS_RATIO: float = 0.14

static var _corner_alpha_luts: Dictionary = {} # String "size:radius" -> PackedByteArray


static func extract_thumbnail_bytes_from_file(file_path: String) -> PackedByteArray:
	if file_path.is_empty() or not FileAccess.file_exists(file_path):
		return PackedByteArray()
	var f := FileAccess.open(file_path, FileAccess.READ)
	if f == null:
		return PackedByteArray()
	var file_len := int(f.get_length())
	if file_len < 20:
		f.close()
		return PackedByteArray()

	var hdr := f.get_buffer(20)
	if hdr.size() < 20:
		f.close()
		return PackedByteArray()
	var magic := hdr.decode_u32(0)
	var version := hdr.decode_u32(4)
	var json_len := hdr.decode_u32(12)
	var json_type := hdr.decode_u32(16)
	if magic != GLB_MAGIC or version != 2 or json_type != GLB_CHUNK_JSON:
		f.close()
		return PackedByteArray()
	if json_len <= 0 or json_len > MAX_JSON_CHUNK_BYTES or 20 + json_len > file_len:
		f.close()
		return PackedByteArray()

	var json_buf := f.get_buffer(json_len)
	if json_buf.size() != json_len:
		f.close()
		return PackedByteArray()

	var parsed: Variant = JSON.parse_string(json_buf.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		f.close()
		return PackedByteArray()
	var gltf: Dictionary = parsed

	var img_def := _resolve_vrm_thumbnail_image_def(gltf)
	if img_def.is_empty():
		f.close()
		return PackedByteArray()

	var uri := str(img_def.get("uri", "")).strip_edges()
	if uri.begins_with("data:"):
		f.close()
		return _decode_data_uri_image(uri)

	if not img_def.has("bufferView"):
		f.close()
		return PackedByteArray()
	var bv_idx := int(img_def.get("bufferView", -1))
	var bvs: Variant = gltf.get("bufferViews", [])
	if bv_idx < 0 or typeof(bvs) != TYPE_ARRAY or bv_idx >= (bvs as Array).size():
		f.close()
		return PackedByteArray()
	if typeof((bvs as Array)[bv_idx]) != TYPE_DICTIONARY:
		f.close()
		return PackedByteArray()
	var bv: Dictionary = (bvs as Array)[bv_idx]
	var bv_offset := int(bv.get("byteOffset", 0))
	var bv_len := int(bv.get("byteLength", 0))
	if bv_offset < 0 or bv_len <= 0 or bv_len > MAX_THUMBNAIL_BYTES:
		f.close()
		return PackedByteArray()

	var pos := 20 + json_len
	while pos + 8 <= file_len:
		f.seek(pos)
		var ch_hdr := f.get_buffer(8)
		if ch_hdr.size() < 8:
			break
		var ch_len := int(ch_hdr.decode_u32(0))
		var ch_type := int(ch_hdr.decode_u32(4))
		var data_start := pos + 8
		if ch_len < 0 or data_start + ch_len > file_len:
			break
		if ch_type == GLB_CHUNK_BIN:
			if bv_offset + bv_len > ch_len:
				f.close()
				return PackedByteArray()
			f.seek(data_start + bv_offset)
			var img_bytes := f.get_buffer(bv_len)
			f.close()
			return img_bytes if img_bytes.size() == bv_len else PackedByteArray()
		pos = data_start + ch_len

	f.close()
	return PackedByteArray()


static func extract_thumbnail_bytes_from_glb_buffer(glb_bytes: PackedByteArray) -> PackedByteArray:
	var total := glb_bytes.size()
	if total < 20:
		return PackedByteArray()
	var magic := glb_bytes.decode_u32(0)
	var version := glb_bytes.decode_u32(4)
	var json_len := int(glb_bytes.decode_u32(12))
	var json_type := glb_bytes.decode_u32(16)
	if magic != GLB_MAGIC or version != 2 or json_type != GLB_CHUNK_JSON:
		return PackedByteArray()
	if json_len <= 0 or json_len > MAX_JSON_CHUNK_BYTES or 20 + json_len > total:
		return PackedByteArray()

	var json_str := glb_bytes.slice(20, 20 + json_len).get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(json_str)
	if typeof(parsed) != TYPE_DICTIONARY:
		return PackedByteArray()
	var gltf: Dictionary = parsed

	var img_def := _resolve_vrm_thumbnail_image_def(gltf)
	if img_def.is_empty():
		return PackedByteArray()

	var uri := str(img_def.get("uri", "")).strip_edges()
	if uri.begins_with("data:"):
		return _decode_data_uri_image(uri)

	if not img_def.has("bufferView"):
		return PackedByteArray()
	var bv_idx := int(img_def.get("bufferView", -1))
	var bvs: Variant = gltf.get("bufferViews", [])
	if bv_idx < 0 or typeof(bvs) != TYPE_ARRAY or bv_idx >= (bvs as Array).size():
		return PackedByteArray()
	if typeof((bvs as Array)[bv_idx]) != TYPE_DICTIONARY:
		return PackedByteArray()
	var bv: Dictionary = (bvs as Array)[bv_idx]
	var bv_offset := int(bv.get("byteOffset", 0))
	var bv_len := int(bv.get("byteLength", 0))
	if bv_offset < 0 or bv_len <= 0 or bv_len > MAX_THUMBNAIL_BYTES:
		return PackedByteArray()

	var pos := 20 + json_len
	while pos + 8 <= total:
		var ch_len := int(glb_bytes.decode_u32(pos))
		var ch_type := int(glb_bytes.decode_u32(pos + 4))
		var data_start := pos + 8
		if ch_len < 0 or data_start + ch_len > total:
			break
		if ch_type == GLB_CHUNK_BIN:
			if bv_offset + bv_len > ch_len:
				return PackedByteArray()
			return glb_bytes.slice(data_start + bv_offset, data_start + bv_offset + bv_len)
		pos = data_start + ch_len
	return PackedByteArray()


static func _resolve_vrm_thumbnail_image_def(gltf: Dictionary) -> Dictionary:
	var exts_val: Variant = gltf.get("extensions", null)
	if typeof(exts_val) != TYPE_DICTIONARY:
		return {}
	var exts: Dictionary = exts_val
	var img_idx := -1

	# 1. VRM 1.0: extensions.VRMC_vrm.meta.thumbnailImage -> images[img_idx]
	var vrmc_val: Variant = exts.get("VRMC_vrm", null)
	if typeof(vrmc_val) == TYPE_DICTIONARY:
		var meta1: Variant = (vrmc_val as Dictionary).get("meta", null)
		if typeof(meta1) == TYPE_DICTIONARY and (meta1 as Dictionary).has("thumbnailImage"):
			var ti: Variant = (meta1 as Dictionary).get("thumbnailImage", -1)
			if typeof(ti) == TYPE_INT or typeof(ti) == TYPE_FLOAT:
				img_idx = int(ti)

	# 2. VRM 0.x: extensions.VRM.meta.texture -> textures[tex_idx].source -> images[img_idx]
	if img_idx < 0:
		var vrm0_val: Variant = exts.get("VRM", null)
		if typeof(vrm0_val) == TYPE_DICTIONARY:
			var meta0: Variant = (vrm0_val as Dictionary).get("meta", null)
			if typeof(meta0) == TYPE_DICTIONARY and (meta0 as Dictionary).has("texture"):
				var tv: Variant = (meta0 as Dictionary).get("texture", -1)
				if (typeof(tv) == TYPE_INT or typeof(tv) == TYPE_FLOAT) and int(tv) >= 0:
					var tex_idx := int(tv)
					var textures: Variant = gltf.get("textures", [])
					if typeof(textures) == TYPE_ARRAY and tex_idx < (textures as Array).size():
						var t_entry: Variant = (textures as Array)[tex_idx]
						if typeof(t_entry) == TYPE_DICTIONARY:
							var td: Dictionary = t_entry
							if td.has("source"):
								var sv: Variant = td.get("source", -1)
								if typeof(sv) == TYPE_INT or typeof(sv) == TYPE_FLOAT:
									img_idx = int(sv)
							elif typeof(td.get("extensions", null)) == TYPE_DICTIONARY:
								var webp_ext: Variant = (td.get("extensions") as Dictionary).get("EXT_texture_webp", null)
								if typeof(webp_ext) == TYPE_DICTIONARY and (webp_ext as Dictionary).has("source"):
									img_idx = int((webp_ext as Dictionary).get("source", -1))

	if img_idx < 0:
		return {}
	var images: Variant = gltf.get("images", [])
	if typeof(images) != TYPE_ARRAY or img_idx >= (images as Array).size():
		return {}
	var entry: Variant = (images as Array)[img_idx]
	return (entry as Dictionary) if typeof(entry) == TYPE_DICTIONARY else {}


static func _decode_data_uri_image(uri: String) -> PackedByteArray:
	var marker := ";base64,"
	var idx := uri.find(marker)
	if idx < 0:
		return PackedByteArray()
	var b64 := uri.substr(idx + marker.length()).strip_edges()
	if b64.is_empty() or b64.length() > (MAX_THUMBNAIL_BYTES * 4) / 3 + 16:
		return PackedByteArray()
	var decoded := Marshalls.base64_to_raw(b64)
	if decoded.size() > MAX_THUMBNAIL_BYTES:
		return PackedByteArray()
	return decoded


static func decode_image_bytes(img_bytes: PackedByteArray) -> Image:
	if img_bytes.size() < 8 or img_bytes.size() > MAX_THUMBNAIL_BYTES:
		return null
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	# PNG: 89 50 4E 47
	if img_bytes[0] == 0x89 and img_bytes[1] == 0x50 and img_bytes[2] == 0x4E and img_bytes[3] == 0x47:
		err = img.load_png_from_buffer(img_bytes)
	# JPEG: FF D8 FF
	elif img_bytes[0] == 0xFF and img_bytes[1] == 0xD8 and img_bytes[2] == 0xFF:
		err = img.load_jpg_from_buffer(img_bytes)
	# WebP: "RIFF" .... "WEBP"
	elif img_bytes.size() >= 12 and img_bytes[0] == 0x52 and img_bytes[1] == 0x49 and img_bytes[2] == 0x46 and img_bytes[3] == 0x46 and img_bytes[8] == 0x57 and img_bytes[9] == 0x45 and img_bytes[10] == 0x42 and img_bytes[11] == 0x50:
		err = img.load_webp_from_buffer(img_bytes)
	# BMP: "BM"
	elif img_bytes[0] == 0x42 and img_bytes[1] == 0x4D:
		err = img.load_bmp_from_buffer(img_bytes)
	else:
		err = img.load_png_from_buffer(img_bytes)
		if err != OK:
			err = img.load_jpg_from_buffer(img_bytes)
		if err != OK:
			err = img.load_webp_from_buffer(img_bytes)
	if err != OK or img.is_empty():
		return null
	return img


static func bytes_to_rounded_cover_texture(
	img_bytes: PackedByteArray,
	target_px: int = DEFAULT_COVER_SIZE_PX,
	corner_radius_ratio: float = DEFAULT_CORNER_RADIUS_RATIO
) -> ImageTexture:
	var img := decode_image_bytes(img_bytes)
	if img == null:
		return null
	var w := img.get_width()
	var h := img.get_height()
	if w <= 0 or h <= 0:
		return null
	if img.is_compressed():
		img.decompress()

	# Center-crop to square (equivalent to STRETCH_KEEP_ASPECT_COVERED / ContentScale.Crop)
	if w != h:
		var side := mini(w, h)
		var crop_x := (w - side) / 2
		var crop_y := (h - side) / 2
		img = img.get_region(Rect2i(crop_x, crop_y, side, side))

	var sz := clampi(target_px, 32, 512)
	if img.get_width() != sz or img.get_height() != sz:
		img.resize(sz, sz, Image.INTERPOLATE_LANCZOS)

	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)

	var radius_px := clampi(int(round(float(sz) * clampf(corner_radius_ratio, 0.0, 0.5))), 0, sz / 2)
	if radius_px > 0:
		_apply_rounded_corners_rgba8(img, sz, radius_px)

	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _get_quarter_corner_lut(radius_px: int) -> PackedByteArray:
	var key := str(radius_px)
	if _corner_alpha_luts.has(key):
		return _corner_alpha_luts[key]
	var lut := PackedByteArray()
	lut.resize(radius_px * radius_px)
	var center := float(radius_px)
	for y in range(radius_px):
		var dy := center - (float(y) + 0.5)
		for x in range(radius_px):
			var dx := center - (float(x) + 0.5)
			var dist := sqrt(dx * dx + dy * dy)
			var cov := clampf(center + 0.5 - dist, 0.0, 1.0)
			lut[y * radius_px + x] = int(round(cov * 255.0))
	_corner_alpha_luts[key] = lut
	return lut


static func _apply_rounded_corners_rgba8(img: Image, sz: int, r: int) -> void:
	var lut := _get_quarter_corner_lut(r)
	var data := img.get_data()
	if data.size() != sz * sz * 4:
		return
	for y in range(r):
		var top_row := y * sz
		var bot_row := (sz - 1 - y) * sz
		var lut_row := y * r
		for x in range(r):
			var m := int(lut[lut_row + x])
			if m >= 255:
				continue
			var idx_tl := (top_row + x) * 4 + 3
			var idx_tr := (top_row + (sz - 1 - x)) * 4 + 3
			var idx_bl := (bot_row + x) * 4 + 3
			var idx_br := (bot_row + (sz - 1 - x)) * 4 + 3
			data[idx_tl] = (int(data[idx_tl]) * m) >> 8
			data[idx_tr] = (int(data[idx_tr]) * m) >> 8
			data[idx_bl] = (int(data[idx_bl]) * m) >> 8
			data[idx_br] = (int(data[idx_br]) * m) >> 8
	img.set_data(sz, sz, false, Image.FORMAT_RGBA8, data)
