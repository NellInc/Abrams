extends Control
## A cartographic finish over the complete verified map, never a new map model.
const FieldPanel = preload("res://scripts/pc_tactical_panel.gd")
const Proof = preload("res://scripts/pc_dynamic_map_art.gd")
const TacticalMapShader = preload("res://scripts/pc_tactical_map.gdshader")
const MonoFont = preload("res://assets/fonts/IBMPlexMono-Regular.ttf")
var proof = Proof.new()
var picture := TextureRect.new()
var ink := ShaderMaterial.new()
var packet: Dictionary = {}
var map_box := Rect2()
var crop_texture: ImageTexture
var crop_hash := ""
var surface_texture: ImageTexture
var surface_hash := ""
var surface_build_count := 0
var proof_reuse_count := 0
# Styled surfaces for the last few exact terrain crops. Blinking contacts and
# marker phases alternate between crops; each key is a complete content hash.
const SURFACE_CACHE_SIZE := 4
var _surface_cache: Dictionary = {}
var _surface_order: Array[String] = []
var _last_terrain_mode := -1
var _last_terrain_bytes := PackedByteArray()
var _last_terrain_key := ""
var _last_crop_bytes := PackedByteArray()
var _last_crop_sha := ""
var in_place := false
# Two exact original material recipes, not inferred hill/object identities.
# RGB labels with a 43 channel cannot collide with the standard EGA palette.
const EARTH_DARK := 0x552b00
const EARTH_LIGHT := 0x80552b
const SURFACES := [0x00aa00,0xaaaaaa,0x555555,0x5555ff,0xaa5500]
static var _surface_set: Dictionary = {}
static var _alpha_bits: int = 0
static var _rgb_mask: int = 0
var font: Font = MonoFont

# Opaque RGBA8 words: one native pass replaces per-cell byte reads. Words only
# ever compare for equality, so their byte order is irrelevant. Their alpha
# byte is 255, so every word is negative and 0/1 are free as pattern marks.
const UNMARKED := 0
const AMBIGUOUS := 1

static func _word(rgb: int) -> int:
	return PackedByteArray([(rgb>>16)&255,(rgb>>8)&255,rgb&255,255]).to_int32_array()[0]

static func _words(terrain: Image) -> PackedInt32Array:
	# RGB alone defines a class; the protected stencil's zero alpha does not.
	var opaque:=terrain.duplicate()
	opaque.convert(Image.FORMAT_RGB8);opaque.convert(Image.FORMAT_RGBA8)
	return opaque.get_data().to_int32_array()

# Cardinal same-class flood fill from each listed start cell not yet reached.
static func _components(codes: PackedInt32Array, width: int, starts: PackedInt32Array) -> Array:
	var count:=codes.size()
	var seen:=PackedByteArray();seen.resize(count)
	var result: Array=[]
	var last_col:=width-1
	var last_row:=count-width
	for start in starts:
		if seen[start]: continue
		var code:=codes[start]
		var cells:=PackedInt32Array([start]);seen[start]=1
		var cursor:=0
		while cursor<cells.size():
			var at:=cells[cursor];cursor+=1
			var column:=at%width
			if column>0 and not seen[at-1] and codes[at-1]==code: seen[at-1]=1;cells.append(at-1)
			if column<last_col and not seen[at+1] and codes[at+1]==code: seen[at+1]=1;cells.append(at+1)
			if at>=width and not seen[at-width] and codes[at-width]==code: seen[at-width]=1;cells.append(at-width)
			if at<last_row and not seen[at+width] and codes[at+width]==code: seen[at+width]=1;cells.append(at+width)
		result.append(cells)
	return result

# The same unique cardinal components as _components, labelled once per
# horizontal run. Each run's root is its component's first run in scan order.
static func _run_components(codes: PackedInt32Array, width: int) -> Dictionary:
	var total:=codes.size()
	var starts:=PackedInt32Array();starts.resize(total)
	var lengths:=PackedInt32Array();lengths.resize(total)
	var parent:=PackedInt32Array();parent.resize(total)
	var run_codes:=PackedInt32Array();run_codes.resize(total)
	var run_count:=0
	var above:=0
	var row:=0
	while row<total:
		var first:=run_count
		var row_end:=row+width
		var at:=row
		while at<row_end:
			var code:=codes[at]
			var end_at:=at+1
			while end_at<row_end and codes[end_at]==code: end_at+=1
			var run:=run_count
			run_count+=1
			starts[run]=at;lengths[run]=end_at-at;parent[run]=run;run_codes[run]=code
			# Join every same-class run of the row above that shares a column.
			var prev_start:=at-width
			var prev_end:=end_at-width
			while above<first and starts[above]+lengths[above]<=prev_start: above+=1
			var q:=above
			while q<first and starts[q]<prev_end:
				if run_codes[q]==code:
					var a:=q
					while parent[a]!=a: parent[a]=parent[parent[a]];a=parent[a]
					var b:=run
					while parent[b]!=b: parent[b]=parent[parent[b]];b=parent[b]
					if a<b: parent[b]=a
					elif b<a: parent[a]=b
				q+=1
			at=end_at
		above=first
		row=row_end
	starts.resize(run_count);lengths.resize(run_count);parent.resize(run_count)
	var sizes:=PackedInt32Array();sizes.resize(run_count)
	for run in run_count:
		var a:=run
		while parent[a]!=a: a=parent[a]
		parent[run]=a
		sizes[a]+=lengths[run]
	return {"starts":starts,"lengths":lengths,"roots":parent,"sizes":sizes}

static func surface_image(terrain: Image, local: bool) -> Image:
	if terrain == null or terrain.is_empty(): return null
	var rgba: Image = terrain
	if rgba.get_format() != Image.FORMAT_RGBA8:
		rgba = terrain.duplicate()
		rgba.convert(Image.FORMAT_RGBA8)
	var width:=rgba.get_width()
	var height:=rgba.get_height()
	if _alpha_bits==0:
		_alpha_bits=_word(0)
		_rgb_mask=~_alpha_bits
	var alpha_bits:=_alpha_bits
	var rgb_mask:=_rgb_mask
	var raw_words:=rgba.get_data().to_int32_array()
	var codes:=_words(rgba)
	var pattern:=PackedInt32Array()
	var has_pattern:=false
	if local and height>1 and width>1:
		# Match complete 2x2 periods at the original screen phase (origin16,63).
		# A whole recognition window must avoid the protected player stencil.
		# Scan brown cells monotonically in a single pass rather than rescanning
		# every remaining row from scratch.
		var brown:=_word(0xaa5500)
		var limit:=(height-1)*width
		var at:=codes.find(brown,0)
		if at>=0 and at<limit:
			var black:=_word(0x000000)
			var gray:=_word(0x555555)
			var dark_word:=_word(EARTH_DARK)
			var light_word:=_word(EARTH_LIGHT)
			var last_col:=width-1
			pattern.resize(codes.size()) # PackedInt32Array zero-initializes to UNMARKED (0).
			var any_marked:=false
			while at>=0 and at<limit:
				var cell:=at
				at=codes.find(brown,at+1)
				var y:=cell/width
				var bx:=cell-y*width
				if ((bx+y+63)&1)==0 or (raw_words[cell]&alpha_bits)==0: continue
				var below:=cell+width
				# Window to the left (x = bx - 1): odd == false, i1 = cell is already brown & opaque.
				if bx>0:
					var i0:=cell-1
					var alt:=codes[i0]
					if (alt==black or alt==gray) and codes[below]==alt and codes[below-1]==brown:
						if (raw_words[i0]&alpha_bits)!=0 and (raw_words[below-1]&alpha_bits)!=0 and (raw_words[below]&alpha_bits)!=0:
							var recipe:=dark_word if alt==black else light_word
							any_marked=true
							var p0:=pattern[i0]; pattern[i0]=recipe if p0==UNMARKED else (p0 if p0==recipe else AMBIGUOUS)
							var p1:=pattern[cell]; pattern[cell]=recipe if p1==UNMARKED else (p1 if p1==recipe else AMBIGUOUS)
							var p2:=pattern[below-1]; pattern[below-1]=recipe if p2==UNMARKED else (p2 if p2==recipe else AMBIGUOUS)
							var p3:=pattern[below]; pattern[below]=recipe if p3==UNMARKED else (p3 if p3==recipe else AMBIGUOUS)
				# Window starting here (x = bx): odd == true, i0 = cell is already brown & opaque.
				if bx<last_col:
					var i1:=cell+1
					var alt:=codes[i1]
					if (alt==black or alt==gray) and codes[below]==alt and codes[below+1]==brown:
						if (raw_words[i1]&alpha_bits)!=0 and (raw_words[below]&alpha_bits)!=0 and (raw_words[below+1]&alpha_bits)!=0:
							var recipe:=dark_word if alt==black else light_word
							any_marked=true
							var p0:=pattern[cell]; pattern[cell]=recipe if p0==UNMARKED else (p0 if p0==recipe else AMBIGUOUS)
							var p1:=pattern[i1]; pattern[i1]=recipe if p1==UNMARKED else (p1 if p1==recipe else AMBIGUOUS)
							var p2:=pattern[below]; pattern[below]=recipe if p2==UNMARKED else (p2 if p2==recipe else AMBIGUOUS)
							var p3:=pattern[below+1]; pattern[below+1]=recipe if p3==UNMARKED else (p3 if p3==recipe else AMBIGUOUS)
			# Unique cardinally connected coverage via horizontal run labelling.
			# Tiny or incomplete patterned marks keep their original source ink.
			if any_marked:
				has_pattern=true
				var plab:=_run_components(pattern,width)
				var pstarts: PackedInt32Array=plab.starts
				var plengths: PackedInt32Array=plab.lengths
				var proots: PackedInt32Array=plab.roots
				var psizes: PackedInt32Array=plab.sizes
				for prun in pstarts.size():
					var proot:=proots[prun]
					if psizes[proot]<16: continue
					var pstart:=pstarts[prun]
					var pat_word:=pattern[pstart]
					if pat_word>=0: continue # UNMARKED (0) or AMBIGUOUS (1)
					var pat_rgb:=pat_word&rgb_mask
					var pend:=pstart+plengths[prun]
					var p:=pstart
					while p<pend:
						codes[p]=pat_word
						raw_words[p]=(raw_words[p]&alpha_bits)|pat_rgb
						p+=1
	# Unknown colours and small components are exact nearest-source patches.
	# Large regions retain a finite source-cell core in the contour shader.
	if _surface_set.is_empty():
		for surface in SURFACES: _surface_set[_word(surface)]=true
	var surface_set:=_surface_set
	var labelled:=_run_components(codes,width)
	var starts: PackedInt32Array=labelled.starts
	var lengths: PackedInt32Array=labelled.lengths
	var roots: PackedInt32Array=labelled.roots
	var sizes: PackedInt32Array=labelled.sizes
	for run in starts.size():
		var root:=roots[run]
		if sizes[root]>=8:
			var first:=starts[root]
			var code:=codes[first]
			if surface_set.has(code) or (has_pattern and pattern[first]==code): continue
		var at:=starts[run]
		var end_at:=at+lengths[run]
		while at<end_at:
			raw_words[at]=raw_words[at]&rgb_mask
			at+=1
	return Image.create_from_data(width,height,false,Image.FORMAT_RGBA8,raw_words.to_byte_array())

static func terrain_image(source: Image, item: Dictionary) -> Image:
	if int(item.mode)==0:
		# Rebuild the observed cells, excluding the final player dot completely.
		var result:=Image.create(48,48,false,Image.FORMAT_RGBA8)
		var rgb: Array=item.palette_rgb[int(item.background)]
		result.fill(Color8(rgb[0],rgb[1],rgb[2]))
		for i in range(0,item.lines.size()-1,2):
			var row: Array=item.lines[i];rgb=item.palette_rgb[int(row[4])]
			result.set_pixel((int(row[0])-16)/3,(int(row[1])-63)/2,Color8(rgb[0],rgb[1],rgb[2]))
		return result
	var result:=source.get_region(Proof.MAP_RECT);result.convert(Image.FORMAT_RGBA8)
	# LOCAL has no evidence for terrain beneath its marker. Keep a full stencil
	# around it untouched, and make cache identity independent of marker blinking.
	result.fill_rect(Rect2i(69,45,6,6),Color(0,0,0,0))
	return result

func _surface(source: Image, item: Dictionary) -> void:
	var terrain:=terrain_image(source,item)
	var terrain_bytes:=terrain.get_data()
	var mode_id:=int(item.mode)
	if mode_id!=_last_terrain_mode or terrain_bytes!=_last_terrain_bytes:
		var hash:=HashingContext.new();hash.start(HashingContext.HASH_SHA256);hash.update(terrain_bytes)
		_last_terrain_mode=mode_id
		_last_terrain_bytes=terrain_bytes
		_last_terrain_key=str(item.mode)+hash.finish().hex_encode()
	var key:=_last_terrain_key
	if key!=surface_hash or surface_texture==null:
		var styled: Image=_surface_cache.get(key)
		if styled==null:
			styled=surface_image(terrain,int(item.mode)==1)
			surface_build_count+=1
			_surface_cache[key]=styled
			if _surface_order.size()>=SURFACE_CACHE_SIZE: _surface_cache.erase(_surface_order.pop_front())
		else: _surface_order.erase(key)
		_surface_order.append(key)
		if surface_texture==null or DisplayServer.get_name()=="headless" or Vector2i(surface_texture.get_size())!=styled.get_size() or surface_texture.get_format()!=styled.get_format():
			surface_texture=ImageTexture.create_from_image(styled)
		else: surface_texture.update(styled)
		surface_hash=key
	ink.set_shader_parameter("surface_pixels",surface_texture)
	ink.set_shader_parameter("grid_size",Vector2(terrain.get_size()))
	ink.set_shader_parameter("local_map",int(item.mode)==1)

func _init() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	ink.shader=TacticalMapShader
	picture.material=ink
	picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	picture.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(picture)
	add_child(proof)
	proof.hide()
	resized.connect(_place)
	clear()

func clear() -> void:
	packet.clear()
	in_place=false
	picture.hide()
	proof.clear()
	queue_redraw()

# The tandem frame proves the same map for its own restored layer. Reuse that
# proof only for this exact packet, page and source crop; otherwise prove here.
func _proved_map(frame: Control) -> Dictionary:
	var source: Image=frame._cached_source
	var item=frame._cached_presentation.get("dynamic_map")
	var shared: Dictionary=frame.dynamic_map_art.packet
	if not shared.is_empty() and item is Dictionary and source!=null and source.get_size()==Vector2i(320,200) \
			and shared.recursive_equal(item,8) and shared.get("page_offset")==frame._cached_presentation.get("page_offset"):
		var crop:=source.get_region(Proof.MAP_RECT)
		if crop.get_format()!=Image.FORMAT_RGB8: crop.convert(Image.FORMAT_RGB8)
		var crop_bytes:=crop.get_data()
		if crop_bytes!=_last_crop_bytes:
			var hash:=HashingContext.new();hash.start(HashingContext.HASH_SHA256);hash.update(crop_bytes)
			_last_crop_bytes=crop_bytes
			_last_crop_sha=hash.finish().hex_encode()
		if _last_crop_sha==shared.get("pixel_sha256"):
			proof.clear()
			proof_reuse_count+=1
			return shared
	if not proof.set_frame(source,frame._cached_presentation): return {}
	proof.hide()
	return proof.packet

func set_frame(frame: Control, layout: Dictionary, ui: PackedByteArray=PackedByteArray()) -> bool:
	packet.clear()
	in_place=false
	picture.hide()
	queue_redraw()
	if frame==null or not frame.world_enabled:
		proof.clear()
		return false
	var item: Dictionary=_proved_map(frame)
	if item.is_empty():
		proof.clear()
		return false
	var raw_in_place: Variant = layout.get("in_place", false)
	var next_in_place: bool = false
	if raw_in_place is bool and bool(raw_in_place):
		if ui.size()!=64000:
			clear()
			return false
		var mx := Proof.MAP_RECT.position.x
		var mw := Proof.MAP_RECT.size.x
		for y in range(Proof.MAP_RECT.position.y,Proof.MAP_RECT.end.y):
			var row_start := y*320+mx
			if ui.slice(row_start,row_start+mw).count(255)!=mw:
				clear()
				return false
		next_in_place=true
	# The source observer distinguishes cell rows from the final player draw.
	# Enforce that shape here too before treating any line as player ink.
	var lines: Array=item.lines
	if int(item.mode)==0:
		if lines.size()%2!=1:
			clear()
			return false
		for i in range(0,lines.size()-1,2):
			var a: Array=lines[i]
			var b: Array=lines[i+1]
			var ax0 := int(a[0]); var ay0 := int(a[1]); var ax1 := int(a[2]); var ay1 := int(a[3]); var ac := int(a[4])
			if (ax0-16)%3!=0 or (ay0-63)%2!=0 or ax1-ax0!=2:
				clear()
				return false
			if int(b[0])!=ax0 or int(b[1])!=ay0+1 or int(b[2])!=ax1 or int(b[3])!=ay1+1 or int(b[4])!=ac:
				clear()
				return false
		var last: Array=lines[-1]
		if int(last[0])!=int(last[2]):
			clear()
			return false
	else:
		if lines.size()<2:
			clear()
			return false
		for i in 2:
			var expected: Array[int]=[87,110+i,88,110+i]
			for j in 4:
				if int(lines[i][j])!=expected[j]:
					clear()
					return false
	var next_box: Rect2
	if next_in_place:
		next_box=Rect2(Vector2(16,63)/Vector2(320,200)*Vector2(1600,900),Vector2(144,96)/Vector2(320,200)*Vector2(1600,900))
	else:
		var destinations: Variant = layout.get("destination")
		if not (destinations is Array) or destinations.size()<2 or not (destinations[1] is Vector4):
			clear()
			return false
		var d: Vector4 = destinations[1]
		if not (is_finite(d.x) and is_finite(d.y) and is_finite(d.z) and is_finite(d.w)) or not (d.z>d.x and d.w>d.y):
			clear()
			return false
		next_box=Rect2(d.x*1600,d.y*900,(d.z-d.x)*1600,(d.w-d.y)*900)
	# Palette classes stay distinct. Unrecognised RGB is passed through by the
	# shader; the exact, currently selected player colour is drawn last.
	var marker_count:=2 if int(item.mode)==1 else 1
	for i in 2:
		var row: Array=lines[lines.size()-marker_count+mini(i,marker_count-1)]
		var colour: Array=item.palette_rgb[int(row[4])]
		ink.set_shader_parameter("marker_"+str(i),Vector4(row[0]-16,row[1]-63,row[2]-15,row[3]-62))
		ink.set_shader_parameter("marker_colour_"+str(i),Color8(int(colour[0]),int(colour[1]),int(colour[2])))
	if crop_hash!=item.pixel_sha256 or crop_texture==null:
		var crop: Image=frame._cached_source.get_region(Proof.MAP_RECT)
		if crop_texture==null or DisplayServer.get_name()=="headless" or Vector2i(crop_texture.get_size())!=crop.get_size() or crop_texture.get_format()!=crop.get_format():
			crop_texture=ImageTexture.create_from_image(crop)
		else: crop_texture.update(crop)
		crop_hash=item.pixel_sha256
	picture.texture=crop_texture
	ink.set_shader_parameter("map_pixels",crop_texture)
	_surface(frame._cached_source,item)
	in_place=next_in_place
	map_box=next_box
	packet=item.duplicate(true)
	_place()
	picture.show()
	queue_redraw()
	return true

func _place() -> void:
	# The existing reflow includes a one-source-pixel surround on every side.
	var factor:=size/Vector2(1600,900)
	var inset:=Vector2.ZERO if in_place else map_box.size/Vector2(146,98)
	picture.position=(map_box.position+inset)*factor
	picture.size=(map_box.size-inset*2)*factor
	queue_redraw()

func _mode_layout(mode: String, scale: float) -> Dictionary:
	var point:=clampi(ceili(11.0/maxf(scale,0.01)),16,23)
	var key_point:=maxi(9,point-2)
	var key_width:=font.get_string_size("Z",HORIZONTAL_ALIGNMENT_LEFT,-1,key_point).x+10
	var label_width:=font.get_string_size(mode,HORIZONTAL_ALIGNMENT_LEFT,-1,point).x
	var at:=Vector2(map_box.end.x-key_width-8-label_width,map_box.position.y-16)
	return {"point":point,"key_point":key_point,"key":Rect2(at.x,at.y-point-1,key_width,point+5),
		"key_at":at+Vector2(5,0),"label_at":at+Vector2(key_width+8,0),"label_width":label_width}

func _border_stroke(scale: float) -> float:
	return maxf(1,1.0/maxf(scale,0.01))

func _draw() -> void:
	if packet.is_empty() or in_place: return
	draw_set_transform(Vector2.ZERO,0,size/Vector2(1600,900))
	var scale:=maxf(0.01,minf(size.x/1600.0,size.y/900.0))
	FieldPanel.recess(self,map_box,scale)
	var mode: String="LOCAL" if int(packet.mode)==1 else "OVERVIEW"
	var label:=_mode_layout(mode,scale)
	var kstroke:=maxf(1,1.0/scale)
	draw_rect(Rect2(label.key.position-Vector2(4,0),Vector2(map_box.end.x-label.key.position.x+8,label.key.size.y)),Color("0d140f"))
	draw_rect(Rect2(label.key.position+Vector2(0,1.2),label.key.size),Color(0.0,0.015,0.008,0.58))
	draw_rect(label.key,Color("16261d"))
	draw_rect(Rect2(label.key.position,Vector2(label.key.size.x,label.key.size.y*0.44)),Color(0.45,0.68,0.52,0.12))
	draw_line(label.key.position,Vector2(label.key.end.x,label.key.position.y),Color(0.55,0.74,0.58,0.38),kstroke,true)
	draw_rect(label.key,Color("6c8668"),false,kstroke,true)
	draw_string(font,label.key_at+Vector2(0,0.7),"Z",HORIZONTAL_ALIGNMENT_LEFT,-1,label.key_point,Color(0.91,0.71,0.40,0.28))
	draw_string(font,label.key_at,"Z",HORIZONTAL_ALIGNMENT_LEFT,-1,label.key_point,Color("f0c476"))
	draw_string(font,label.label_at,mode,HORIZONTAL_ALIGNMENT_LEFT,-1,label.point,Color("cdd8c6"))
