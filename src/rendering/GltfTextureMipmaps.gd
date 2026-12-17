extends GLTFDocumentExtension

## Generate mipmaps during runtime VRM and GLB decoding, before GPU upload.

func register_for(state: GLTFState) -> void:
	# Godot registers extensions globally and duplicates them for each import.
	# Opt in only the model being loaded, leaving animation imports alone.
	state.handle_binary_image = GLTFState.HANDLE_BINARY_EMBED_AS_UNCOMPRESSED
	state.set_additional_data(&"rendering/model_mipmaps", true)
	GLTFDocument.register_gltf_document_extension(self, true)


func _import_preflight(state: GLTFState, _extensions: PackedStringArray) -> Error:
	return OK if state.get_additional_data(&"rendering/model_mipmaps") else ERR_SKIP


func _parse_image_data(_state: GLTFState, data: PackedByteArray, mime_type: String, image: Image) -> Error:
	match mime_type:
		"image/jpeg", "image/jpg":
			image.load_jpg_from_buffer(data)
		"image/png":
			image.load_png_from_buffer(data)
		"image/webp":
			image.load_webp_from_buffer(data)
		_:
			return OK
	# Leave empty images to Godot's fallback decoder.
	if image.is_empty():
		return OK
	return image.generate_mipmaps()


func _import_post_parse(state: GLTFState) -> Error:
	for material in state.get_materials():
		if not material is BaseMaterial3D:
			continue
		# Many VRM exporters request plain linear filtering. Keep nearest
		# sampling for assets that deliberately use hard pixel edges.
		match material.texture_filter:
			BaseMaterial3D.TEXTURE_FILTER_LINEAR, BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS:
				material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return OK
