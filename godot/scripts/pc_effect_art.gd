extends RefCounted
## Genesis-derived effects. Original observed bitmaps own all animation.
## Captured normal and thermal modes share this exact RGB palette. STATUS
## occlusion belongs to original UI ownership, not an invented effect tint.
const Colour = preload("res://scripts/pc_colour.gd")
const PC_PALETTE = preload("res://scripts/pc_tandem_frame.gd").ART_PALETTE
static var _pc_json_palette: Array = JSON.parse_string(JSON.stringify(PC_PALETTE))
const SOURCE_HASH := "8d6483bdc0ad1df38338e24c2bd413ca497603d0aea819034b72a1862f19db41"
const ASSETS := [
	["effects-v1/impact-15-native-candidate.png", "7b74f5e897a2b0e207c786c489885b154be602721ccb58f79441591528c5f6a3"],
	["effects-v1/impact-16-native-candidate.png", "d1efe6e54c5ba57dd8902df0fed992b0845760de7370d58e830ca4221261ce94"],
	["effects-v1/smoke-17-candidate-03.png", "3737fcf01168274143b2a347fff1813c72df8c3e06343d34fe76b9ac593a5827"],
	["effects-v2/effect-00.png", "f9b46783d86e51491965c9d06cb5637010efe517371b3b5614befee921775fb0"],
	["effects-v2/effect-01.png", "bcf9f7538a0ccd4bc184040ad9fcae2b1fcbe5e6f5f7102888d007a93b4423cd"],
	["effects-v2/effect-02.png", "8fca1bdd093be116ac90a16ac1b5fcada8fc1e711eb1dd37cefca04e53df3042"],
	["effects-v2/effect-03.png", "ae60dab552011fdedc5333a93d2b4f9e962c6e508f5f833e26739047e33204e1"],
	["effects-v2/effect-04.png", "b497cda14e0385030d019f5e5f647817434d46562da41d5c188068e27ac77a89"],
	["effects-v2/effect-05.png", "22d1b2ff20cae01caf75a8efb02abc3b4e74fe2e346303a6609f6d2e439f5116"],
	["effects-v2/effect-06.png", "18f1d9220e9f963dd991bb1ca9a509790f653516280042c9fca2ec386a4988ab"],
	["effects-v2/effect-07.png", "5aaa47eb5804b6c7daa617e8e24defdacb97c81ceaf288be9c6b187c70c6a4a9"],
	["effects-v2/effect-08.png", "ea3bfccfe184b6a8f52fa5ce90089f7464e6ca961d1b2353aeca4518e02f7a8a"],
	["effects-v2/effect-09-r2.png", "8c1c8890aed38ffdee2867c780f1a970ed0146e12b5800fe3b9edb4404ec8d11"],
	["effects-v2/effect-10.png", "64a3c48e7109096f71cf1feeeab765d0d1b6598120e5035739765bed0d2baf20"],
	["effects-v2/effect-11.png", "5231e84f8442721e35e47804e34816cd7163c3839788928ea460e93b2bb13d2a"],
	["effects-v2/effect-12-r2.png", "2181664e167edd68e2a44a8a6d98619440e5e7810c9baa4fbc8eefc88bda5a20"],
	["effects-v2/effect-13.png", "60367b6387d511dcca74ce54f068db3f7d07bec81de8101af4ad1f8daf00b170"],
	["effects-v2/effect-14.png", "15501e8244265bb5b8e81d52ba5966703c32da305dc32b8d73202d67ee8f1611"],
	["effects-v2/effect-62-r3.png", "f1d137df5264dc924fcbee6ebc2e75d5c216b0cd37b8b85e3e8461f8e173240c"],
	["effects-v2/effect-63-r3.png", "6a8fc5b1341c3151995876a5401c1db32e2bd082f82a20443dcf8f1c8fa28ed9"]]
const BASES := [15, 16, 17, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 62, 63]
const DONORS := {0: 3, 1: 4, 2: 5, 3: 6, 4: 7, 5: 8, 6: 9, 7: 10, 8: 11, 9: 12, 10: 13, 11: 14, 12: 15, 13: 16, 14: 17, 15: 0, 16: 1, 17: 2, 18: 3, 19: 4, 20: 5, 21: 6, 22: 7, 23: 8, 24: 9, 25: 10, 26: 11, 27: 12, 28: 13, 29: 14, 30: 15, 31: 16, 32: 17, 33: 0, 34: 1, 35: 2, 36: 3, 37: 4, 38: 5, 39: 6, 40: 7, 41: 8, 42: 9, 43: 10, 44: 11, 45: 12, 46: 13, 47: 14, 48: 15, 49: 16, 50: 17, 51: 0, 52: 1, 53: 2, 54: 18, 55: 19, 56: 18, 57: 19, 58: 18, 59: 19, 60: 18, 61: 19, 62: 18, 63: 19}
const ROOTS := {0: 33306, 1: 33332, 2: 33358, 3: 33384, 4: 33410, 5: 33436, 6: 33462, 7: 33488, 8: 33514, 9: 33540, 10: 33566, 11: 33592, 12: 33618, 13: 33644, 14: 33670, 15: 33696, 16: 33722, 17: 33748, 18: 33308, 19: 33334, 20: 33360, 21: 33386, 22: 33412, 23: 33438, 24: 33464, 25: 33490, 26: 33516, 27: 33542, 28: 33568, 29: 33594, 30: 33620, 31: 33646, 32: 33672, 33: 33698, 34: 33724, 35: 33750, 36: 33310, 37: 33336, 38: 33362, 39: 33388, 40: 33414, 41: 33440, 42: 33466, 43: 33492, 44: 33518, 45: 33544, 46: 33570, 47: 33596, 48: 33622, 49: 33648, 50: 33674, 51: 33700, 52: 33726, 53: 33752, 54: 33786, 55: 33824, 56: 33788, 57: 33826, 58: 33790, 59: 33828, 60: 33784, 61: 33822, 62: 33782, 63: 33820}
const SHAPES := {0: 168, 1: 169, 2: 170, 3: 171, 4: 172, 5: 173, 6: 174, 7: 175, 8: 176, 9: 177, 10: 178, 11: 179, 12: 180, 13: 181, 14: 182, 15: 183, 16: 184, 17: 185, 18: 168, 19: 169, 20: 170, 21: 171, 22: 172, 23: 173, 24: 174, 25: 175, 26: 176, 27: 177, 28: 178, 29: 179, 30: 180, 31: 181, 32: 182, 33: 183, 34: 184, 35: 185, 36: 168, 37: 169, 38: 170, 39: 171, 40: 172, 41: 173, 42: 174, 43: 175, 44: 176, 45: 177, 46: 178, 47: 179, 48: 180, 49: 181, 50: 182, 51: 183, 52: 184, 53: 185, 54: 186, 55: 187, 56: 186, 57: 187, 58: 186, 59: 187, 60: 186, 61: 187, 62: 186, 63: 187}
const ART_BOUNDS := [[0.026599568655643422, 0.020335985853227233, 0.9388928828181164, 0.9522546419098143], [0.009866102889358703, 0.008122743682310469, 0.959830866807611, 0.973826714801444], [0.005637773079633545, 0.011732851985559567, 0.9887244538407329, 0.9693140794223827], [0.11034047919293821, 0.11088709677419355, 0.7862547288776797, 0.7963709677419355], [0.116331096196868, 0.013640238704177323, 0.7531692766592095, 0.9735720375106565], [0.0421455938697318, 0.001658374792703151, 0.9065134099616858, 0.9842454394693201], [0.1306930693069307, 0.06551059730250482, 0.7366336633663366, 0.9261400128452152], [0.20347957639939485, 0.2773109243697479, 0.47049924357034795, 0.7058823529411765], [0.23696319018404907, 0.16583747927031509, 0.5168711656441718, 0.7802653399668324], [0.03656998738965952, 0.010080645161290322, 0.9432534678436317, 0.969758064516129], [0.10887573964497041, 0.01611170784103115, 0.8562130177514793, 0.949516648764769], [0.06847545219638243, 0.09547244094488189, 0.8630490956072352, 0.8110236220472441], [0.056338028169014086, 0.06500541711809317, 0.8890845070422535, 0.8851570964247021], [0.04401408450704225, 0.030335861321776816, 0.8620892018779343, 0.9447453954496208], [0.1541251133272892, 0.008415147265077139, 0.6980961015412511, 0.9831697054698457], [0.2265625, 0.015625, 0.5419921875, 0.9720052083333334], [0.050965250965250966, 0.03871499176276771, 0.9227799227799228, 0.9159802306425041], [0.014967259120673527, 0.28843537414965986, 0.9700654817586529, 0.33877551020408164], [0.02501786990707648, 0.02402135231316726, 0.9492494639027877, 0.9395017793594306], [0.09006433166547534, 0.020462633451957295, 0.8205861329521087, 0.9564056939501779]]
const TILE := 512
const PAD := 2
const STRIDE := TILE+PAD*2
const COLUMNS := 5
const ROWS := 4
var revision := 0
var sources: Dictionary = {}
var bounds: Dictionary = {}
var loaded := false
var atlas: Texture2D
var correction: Texture2D

func load_assets(root_path: String) -> bool:
	revision += 1
	sources.clear()
	bounds.clear()
	loaded = false
	correction = null
	atlas = null
	var path := root_path.path_join("local-art/genesis/source/effects-v1/effects.json")
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != SOURCE_HASH: return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or not data.get("images") is Array or data.images.size() != 64: return false
	var tile := 0
	var packed := Image.create(STRIDE*COLUMNS,STRIDE*ROWS,false,Image.FORMAT_RGBA8)
	packed.fill(Color(0,0,0,0))
	for asset: Array in ASSETS:
		path = root_path.path_join("local-art/genesis/remastered/"+asset[0])
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != asset[1]: return false
		var image := Image.load_from_file(path)
		if image == null or image.is_empty(): return false
		image.convert(Image.FORMAT_RGBA8)
		# A bounded 512-square tile exceeds the largest original 56x45 sprite at
		# tested 5x scale. Two transparent texels isolate linear filter footprints.
		image.resize(TILE,TILE,Image.INTERPOLATE_LANCZOS)
		# Only the packed atlas is sampled; per-donor textures would duplicate VRAM.
		packed.blit_rect(image,Rect2i(0,0,TILE,TILE),Vector2i((tile%COLUMNS)*STRIDE+PAD,(tile/COLUMNS)*STRIDE+PAD))
		tile += 1
	for index: int in DONORS:
		var source: Dictionary = data.images[index]
		if int(source.index) != index: return false
		sources[index] = source
		var box := Rect2i(int(source.width),int(source.height),0,0)
		var lo := box.position
		var hi := Vector2i.ZERO
		for at in source.opaque.size():
			if source.opaque[at]:
				var p := Vector2i(at % int(source.width),at / int(source.width))
				lo = lo.min(p)
				hi = hi.max(p+Vector2i.ONE)
		bounds[index] = Rect2(Vector2(lo),Vector2(hi-lo))
	# Half-float lookup is core linearly filterable in WebGL 2.0 / OpenGL ES 3.0
	# and preserves the existing Compatibility colour correction cleanly.
	var lut := Image.create(256,1,false,Image.FORMAT_RGBAH)
	var compatibility := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	for n in 256: lut.set_pixel(n,0,Colour.input_color([n,n,n],compatibility))
	correction = ImageTexture.create_from_image(lut)
	atlas = ImageTexture.create_from_image(packed)
	loaded = true
	return true

static func _is_int(v: Variant) -> bool:
	return (v is int or v is float) and is_finite(float(v)) and float(v)==floorf(float(v))

func mapping(object: Dictionary, camera: Dictionary, palette: Array) -> Dictionary:
	if not loaded or atlas==null or object.get("kind","")!="sprite" or object.get("sprite_status","")!="observed": return {}
	if palette.size()!=16: return {}
	# JSON numbers arrive as floats; nested Array equality is type-sensitive.
	# Compare the actual channels rather than rejecting an identical live palette.
	if palette != PC_PALETTE and palette != _pc_json_palette:
		for i in 16:
			if not palette[i] is Array or palette[i].size()!=3: return {}
			for c in 3:
				if palette[i][c]!=PC_PALETTE[i][c]: return {}
	var sprite: Variant = object.get("sprite")
	if not sprite is Dictionary: return {}
	var raw_index: Variant = sprite.get("index")
	var raw_bitmap: Variant = object.get("bitmap_index")
	var raw_shape: Variant = object.get("shape_index")
	var raw_root: Variant = object.get("root")
	var raw_width: Variant = sprite.get("width")
	var raw_height: Variant = sprite.get("height")
	if not (_is_int(raw_index) and _is_int(raw_bitmap) and _is_int(raw_shape) and _is_int(raw_root) and _is_int(raw_width) and _is_int(raw_height)): return {}
	var index: int = int(raw_index)
	if index not in sources or int(raw_bitmap)!=index: return {}
	if int(raw_shape)!=SHAPES[index] or int(raw_root)!=ROOTS[index]: return {}
	var source: Dictionary = sources[index]
	if int(raw_width)!=int(source.width) or int(raw_height)!=int(source.height): return {}
	var spx: Variant = sprite.get("pixels")
	var sop: Variant = sprite.get("opaque")
	if not spx is Array or not sop is Array or spx.size()!=source.pixels.size() or sop.size()!=source.opaque.size(): return {}
	if spx != source.pixels:
		for i in spx.size():
			var v: Variant = spx[i]
			if not (v is int or v is float) or not is_finite(float(v)) or float(v)!=float(source.pixels[i]): return {}
	if sop != source.opaque: return {}
	# The EGA blitter copies only the descriptor's first eight bytes. The
	# trace field named flags is its trailing word: 16 for phase 63, 8 otherwise.
	# Keep this per-entry fingerprint exact; it never changes pixel opacity.
	var raw_flags: Variant = sprite.get("flags")
	if not _is_int(raw_flags) or int(raw_flags)!=(16 if index==63 else 8): return {}
	for value in [sprite.get("origin"),sprite.get("clip"),camera.get("clip")]:
		if not value is Array: return {}
		for n in value:
			if not _is_int(n): return {}
	if sprite.origin.size()!=2 or sprite.clip.size()!=4 or camera.clip.size()!=4: return {}
	var clip: Array = sprite.clip
	var left := maxi(int(clip[0]),int(camera.clip[0]))
	var top := maxi(int(clip[1]),int(camera.clip[1]))
	var right := mini(int(clip[2]),int(camera.clip[2]))+1
	var bottom := mini(int(clip[3]),int(camera.clip[3]))+1
	if right<=left or bottom<=top: return {}
	var donor: int = DONORS[index]
	var base: Dictionary = sources[BASES[donor]]
	var source_box: Rect2 = bounds[BASES[donor]]
	var target: Rect2 = bounds[index]
	target.position += Vector2(sprite.origin[0],sprite.origin[1])
	var visible := target.intersection(Rect2(left,top,right-left,bottom-top))
	if not visible.has_area(): return {}
	var base_size := Vector2(base.width,base.height)
	var local_uv := Rect2(source_box.position/base_size,source_box.size/base_size)
	# Generated canvas padding is not source padding. Register each new donor's
	# alpha-cutout bounds to the original opaque bounds; retain curated v1 UVs.
	if donor>=3:
		var box: Array = ART_BOUNDS[donor]
		local_uv = Rect2(box[0],box[1],box[2],box[3])
	var tile_origin := Vector2((donor%COLUMNS)*STRIDE+PAD,(donor/COLUMNS)*STRIDE+PAD)
	var atlas_size := Vector2(STRIDE*COLUMNS,STRIDE*ROWS)
	return {"index":index,"donor":donor,"rect":visible,"target":target,"local_uv":local_uv,
		"source_uv":Rect2((tile_origin+local_uv.position*TILE)/atlas_size,local_uv.size*TILE/atlas_size)}
