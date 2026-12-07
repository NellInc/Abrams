extends Control
## Static registered commander metalwork. No live display is repainted.
## Call only after the compositor has validated the source/plate provenance.
const CAMERA = Rect2i(0,10,320,43)
const PROTECTED = [Rect2i(15,62,146,98),Rect2i(14,176,80,18),
	Rect2i(101,176,62,18),Rect2i(214,81,66,49),Rect2i(212,131,70,12),
	Rect2i(207,148,82,39)]
const SCREWS = [Vector2(190,66),Vector2(305,66),Vector2(196,149),
	Vector2(297,149),Vector2(196,187),Vector2(297,187)]
const CommanderTrimShader = preload("res://scripts/pc_commander_trim.gdshader")
var active := false
var scale_xy := Vector2.ONE
var _ui_texture: ImageTexture
var _plate_texture: ImageTexture
var _verified_ui := PackedByteArray()
var _verified_tags := PackedByteArray()
var _meta_tags := PackedByteArray()
var _meta_valid := false
var _meta_spans := PackedInt32Array()

## Partition {i | tags[i] != 0} into maximal contiguous [lo, hi) byte spans.
## Depends solely on tags, so reticle/HUD changes inside the 3D aperture never rebuild it.
static func extract_plate_spans(tags: PackedByteArray) -> PackedInt32Array:
	var n := tags.size()
	var spans := PackedInt32Array()
	if n == 0 or tags.count(0) == n:
		return spans
	var y_rows := n / 320
	var run_start := -1
	for y in y_rows:
		var lo := y * 320
		var hi := lo + 320
		var row := tags.slice(lo, hi)
		var zeros := row.count(0)
		if zeros == 320:
			if run_start >= 0:
				spans.append(run_start); spans.append(lo)
				run_start = -1
		elif zeros == 0:
			if run_start < 0:
				run_start = lo
		else:
			for x in 320:
				if row[x] != 0:
					if run_start < 0: run_start = lo + x
				elif run_start >= 0:
					spans.append(run_start); spans.append(lo + x)
					run_start = -1
	if run_start >= 0:
		spans.append(run_start); spans.append(n)
	return spans

## Exact proof that every pixel inside every [lo, hi) plate span has ui_bits[i] == 255.
static func spans_owned_by_ui(spans: PackedInt32Array, ui_bits: PackedByteArray) -> bool:
	var count := spans.size()
	if count == 0:
		return true
	if ui_bits.size() != 64000:
		return false
	if ui_bits.count(255) == 64000:
		return true
	var i := 0
	while i < count:
		var lo := spans[i]
		var hi := spans[i + 1]
		var span_len := hi - lo
		if span_len >= 16:
			if ui_bits.slice(lo, hi).count(255) != span_len:
				return false
		else:
			for k in range(lo, hi):
				if ui_bits[k] != 255:
					return false
		i += 2
	return true

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := ShaderMaterial.new()
	shader.shader = CommanderTrimShader
	material = shader
	resized.connect(_layout)
	clear()

func clear() -> void:
	active = false
	hide()

func _layout() -> void:
	scale_xy = size/Vector2(320,200)
	material.set_shader_parameter("frame_size",size)
	queue_redraw()

func set_frame(source: Image, ui: Image, tags: Image, camera: Rect2i, world: Texture2D = null) -> void:
	set_frame_with_bytes(source, ui, tags, camera, world)

func set_frame_with_bytes(source: Image, ui: Image, tags: Image, camera: Rect2i, world: Texture2D = null, ui_bytes_in: PackedByteArray = PackedByteArray(), tag_bytes_in: PackedByteArray = PackedByteArray()) -> void:
	clear()
	if camera!=CAMERA or world==null: return
	for im in [source,ui,tags]:
		if im==null or im.get_size()!=Vector2i(320,200): return
	if ui.get_format()!=Image.FORMAT_L8 or tags.get_format()!=Image.FORMAT_L8: return
	var bits := tag_bytes_in if tag_bytes_in.size() == 64000 else tags.get_data()
	var owners := ui_bytes_in if ui_bytes_in.size() == 64000 else ui.get_data()
	# The textures always hold the last verified pair, so an unchanged pair
	# needs no upload at all.
	var uploaded := _ui_texture!=null and bits==_verified_tags and owners==_verified_ui
	if bits!=_verified_tags or owners!=_verified_ui:
		if bits!=_meta_tags:
			# A mixed station transition cannot inherit an earlier settled housing.
			var valid := bits.count(0)+bits.count(2)==bits.size()
			# Demand the complete outer housing anchors, not an isolated plate pixel.
			if valid:
				for p in [Vector2i(187,63),Vector2i(307,63),Vector2i(187,192),Vector2i(307,192)]:
					if bits[p.y*320+p.x]!=2:
						valid = false
						break
			_meta_tags = bits
			_meta_valid = valid
			_meta_spans = extract_plate_spans(bits) if valid else PackedInt32Array()
		if not _meta_valid or not spans_owned_by_ui(_meta_spans, owners): return
		_verified_tags = bits
		_verified_ui = owners
	if not uploaded:
		_ui_texture=upload(_ui_texture,ui)
		_plate_texture=upload(_plate_texture,tags)
	material.set_shader_parameter("ui_mask",_ui_texture)
	material.set_shader_parameter("plate_mask",_plate_texture)
	active = true
	_layout()
	show()

# Persistent mask textures: a same-size/format mask is uploaded in place
# instead of allocating and freeing a texture resource every frame.
static func upload(current: ImageTexture, image: Image) -> ImageTexture:
	if current!=null and DisplayServer.get_name()!="headless" and Vector2i(current.get_size())==image.get_size() and current.get_format()==image.get_format():
		current.update(image)
		return current
	return ImageTexture.create_from_image(image)

func _rect(box: Rect2, color: Color) -> void:
	draw_rect(Rect2(box.position*scale_xy,box.size*scale_xy),color)

func _poly(points: Array, color: Color) -> void:
	var vertices := PackedVector2Array()
	for p: Vector2 in points: vertices.append(p*scale_xy)
	draw_colored_polygon(vertices,color)
	vertices.append(vertices[0])
	draw_polyline(vertices,color,1.0,true)

func _panel(box: Rect2) -> void:
	_rect(box,Color("30363a"))
	_rect(box.grow(-0.5),Color("dedfdd"))
	var r := box.grow(-1.2)
	draw_polygon(PackedVector2Array([r.position*scale_xy,Vector2(r.end.x,r.position.y)*scale_xy,r.end*scale_xy,Vector2(r.position.x,r.end.y)*scale_xy]),
		PackedColorArray([Color("bfc0c0"),Color("afb0b2"),Color("9c9fa3"),Color("b1b3b5")]))

func screw_center(p: Vector2) -> Vector2: return p*scale_xy
func screw_radius() -> float: return 2.65*minf(scale_xy.x,scale_xy.y)

func _screw(p: Vector2) -> void:
	var c := screw_center(p)
	var r := screw_radius()
	draw_circle(c,r,Color("303438"),true,-1,true)
	draw_circle(c,r*0.84,Color("dedfdd"),true,-1,true)
	draw_circle(c,r*0.70,Color("8e9192"),true,-1,true)
	draw_line(c-Vector2(r*0.51,0),c+Vector2(r*0.51,0),Color("1b1e20"),r*0.28,true)
	draw_line(c-Vector2(0,r*0.51),c+Vector2(0,r*0.51),Color("1b1e20"),r*0.28,true)

func _draw() -> void:
	if not active or size.x <= 0.0 or size.y <= 0.0: return
	# Continuous outer rails and planar bevels replace the donor's pinched,
	# row-dependent warp. Geometry stays registered to the original apertures.
	_panel(Rect2(187,63,121,130))
	_panel(Rect2(192,66,109,65))
	_poly([Vector2(198,67),Vector2(295,67),Vector2(280,80),Vector2(214,80)],Color("30363a"))
	_poly([Vector2(198,67),Vector2(214,80),Vector2(214,129),Vector2(198,129)],Color("81868a"))
	_poly([Vector2(295,67),Vector2(295,129),Vector2(280,129),Vector2(280,80)],Color("747a7e"))
	_rect(Rect2(214,80,66,50),Color("101718"))
	_rect(Rect2(198,129,97,1),Color("d0d1d0"))
	# One clean horizontal junction, without touching heading or compass ink.
	_rect(Rect2(211,130,72,14),Color("343a3e"))
	_rect(Rect2(211,144,72,0.6),Color("dedfdd"))
	_rect(Rect2(206,147,84,41),Color("343a3e"))
	_rect(Rect2(206,188,84,0.6),Color("dedfdd"))
	for p in SCREWS: _screw(p)
