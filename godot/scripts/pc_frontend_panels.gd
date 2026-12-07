extends Control
## Only the complete source-owned mission-title surround is replaced.
const GUARDS = [[56, 76, 208, 9], [56, 115, 208, 9], [56, 85, 9, 30], [255, 85, 9, 30]]
const BORDER_SHA = "f405f18570187101d0a7072f30ac249edc202a24e85df3336459ad343a93a9c5"
var active := false
var _last_guard_bytes := PackedByteArray()
var _last_guard_ok := false
static var _blue_panel_bytes := PackedByteArray()
static var _screw_circle_40 := PackedVector2Array()
func _init() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	clear()
func clear() -> void:
	active=false;hide();queue_redraw()
func set_frame(source: Image,program: Dictionary) -> bool:
	clear()
	if program.get("name")!="BRIEF" or source==null or source.get_size()!=Vector2i(320,200) or source.get_format()!=Image.FORMAT_RGB8: return false
	var combined:=PackedByteArray()
	for r in GUARDS: combined.append_array(source.get_region(Rect2i(r[0],r[1],r[2],r[3])).get_data())
	if combined==_last_guard_bytes:
		if not _last_guard_ok: return false
	else:
		var hash:=HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update(combined)
		_last_guard_bytes=combined
		_last_guard_ok=hash.finish().hex_encode()==BORDER_SHA
		if not _last_guard_ok: return false
	active=true;show();queue_redraw();return true
func title_mask(source: Image, ui: Image, runs: Array) -> Image:
	if not active: return ui
	var panel:=Rect2i(65,85,190,30)
	var blue:=Color8(85,85,255)
	var blue_runs: Array = runs.filter(func(r): return r.kind=="frontend" and r.background==blue)
	# The text observer marks glyph cells only. The complete matched chrome
	# plus every interior texel proves the remaining uniformly blue cells;
	# no unobserved mark or world pixel is admitted as a word space.
	var integer_rects := source.get_format()==Image.FORMAT_RGB8
	for run in blue_runs:
		if Rect2(Rect2i(run.rect))!=run.rect:
			integer_rects=false
			break
	if integer_rects:
		if _blue_panel_bytes.is_empty():
			var solid:=Image.create_empty(panel.size.x,panel.size.y,false,Image.FORMAT_RGB8)
			solid.fill(blue)
			_blue_panel_bytes=solid.get_data()
		var crop:=source.get_region(panel)
		for run in blue_runs:
			var clipped:=Rect2i(run.rect).intersection(panel)
			if clipped.has_area():
				crop.fill_rect(Rect2i(clipped.position-panel.position,clipped.size),blue)
		if crop.get_data()!=_blue_panel_bytes: return ui
	else:
		for y in range(panel.position.y,panel.end.y):
			for x in range(panel.position.x,panel.end.x):
				if source.get_pixel(x,y)==blue:continue
				var known:=false
				for run in blue_runs:
					if run.rect.has_point(Vector2(x,y)):known=true;break
				if not known:return ui
	var proof:=ui.duplicate()
	proof.fill_rect(panel,Color.WHITE)
	return proof
func _draw() -> void:
	if not active: return
	if _screw_circle_40.is_empty():
		for i in 40: _screw_circle_40.append(Vector2.from_angle(TAU*i/40.0)*1.45)
	var scale:=size/Vector2(320,200)
	# Brushed CARC olive-gunmetal mitered beveled armor plate matching the M1A1 cockpit frame.
	var plate_base:=Color8(54,64,50)
	var plate_lit:=Color8(68,80,62)
	var plate_dim:=Color8(40,48,38)
	var catchlight:=Color8(124,140,112)
	var shadow_bevel:=Color8(17,22,17)
	var amber_rim:=Color(0.84,0.68,0.40,0.44)
	for r in GUARDS: draw_rect(Rect2(Vector2(r[0],r[1])*scale,Vector2(r[2],r[3])*scale),plate_base)
	# Seamless 45-degree mitered directional bevel facets (sunlit top/left, shaded bottom/right).
	draw_colored_polygon(PackedVector2Array([Vector2(56,76)*scale,Vector2(264,76)*scale,Vector2(255,85)*scale,Vector2(65,85)*scale]),plate_lit)
	draw_colored_polygon(PackedVector2Array([Vector2(56,76)*scale,Vector2(65,85)*scale,Vector2(65,115)*scale,Vector2(56,124)*scale]),Color8(61,72,56))
	draw_colored_polygon(PackedVector2Array([Vector2(56,124)*scale,Vector2(65,115)*scale,Vector2(255,115)*scale,Vector2(264,124)*scale]),plate_dim)
	draw_colored_polygon(PackedVector2Array([Vector2(264,76)*scale,Vector2(264,124)*scale,Vector2(255,115)*scale,Vector2(255,85)*scale]),Color8(46,55,43))
	# Outer chamfered armor bevel: crisp sunlit top/left edge, deep bottom/right shadow.
	for r in [Rect2(56,76,208,0.85),Rect2(56,76,0.85,48)]: draw_rect(Rect2(r.position*scale,r.size*scale),catchlight)
	for r in [Rect2(56,123.1,208,0.9),Rect2(263.1,76,0.9,48)]: draw_rect(Rect2(r.position*scale,r.size*scale),shadow_bevel)
	# Recessed instrument aperture surround with warm tactical amber hairline rim.
	for r in [Rect2(63.4,83.4,193.2,1.6),Rect2(63.4,83.4,1.6,33.2),Rect2(255.0,83.4,1.6,33.2),Rect2(63.4,115.0,193.2,1.6)]:
		draw_rect(Rect2(r.position*scale,r.size*scale),shadow_bevel)
	for r in [Rect2(64.5,84.5,191.0,0.5),Rect2(64.5,115.0,191.0,0.5),Rect2(64.5,84.5,0.5,31.0),Rect2(255.0,84.5,0.5,31.0)]:
		draw_rect(Rect2(r.position*scale,r.size*scale),amber_rim)
	# Machined recessed socket-head armor fasteners with washer ring & specular rim.
	for c in [Vector2(60.5,80.5),Vector2(160,80.2),Vector2(259.5,80.5),Vector2(60.5,119.5),Vector2(160,119.8),Vector2(259.5,119.5)]:
		var well:=PackedVector2Array()
		var cap:=PackedVector2Array()
		for v in _screw_circle_40:
			well.append((c+v*1.12)*scale)
			cap.append((c+v*0.84)*scale)
		draw_colored_polygon(well,Color8(20,25,19))
		draw_colored_polygon(cap,Color8(74,84,68))
		draw_line((c+Vector2(-0.78,-0.78))*scale,(c+Vector2(0.78,0.78))*scale,Color8(14,18,14),maxf(1.2,scale.y*0.42),true)
		draw_line((c+Vector2(-0.78,0.78))*scale,(c+Vector2(0.78,-0.78))*scale,Color8(14,18,14),maxf(1.2,scale.y*0.42),true)
		draw_line((c+Vector2(-0.9,-1.0))*scale,(c+Vector2(0.2,-1.1))*scale,Color8(152,166,138),maxf(1.0,scale.y*0.28),true)
