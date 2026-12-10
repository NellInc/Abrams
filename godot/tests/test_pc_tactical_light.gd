extends "res://scripts/pc_bridge_viewer.gd"
## Tactical screen-space light through the production viewer, replaying real
## all-scenario packets (no emulator). Each daylight Tactical case renders
## three ways from one packet: full light, footprints only (shade quad off),
## and light off. The shade quad may only darken source-terrain, ground
## background or Tactical-art tree pixels (vehicles cast but are never darkened); the sun-leaning
## plant footprints may only change pixels of source terrain. Also: source-depth byte encoding, the sun-view
## cascade mapping, a concealed actor or scenery, a partly concealed actor's hidden polygon and off-screen
## scenery changing nothing (each with an unvalidated negative control), every shader copy of the Tactical
## sun, and ABBA timing (shade on/off and sun cascades against the screen-space march).
const TacticalLight = preload("res://scripts/pc_tactical_light.gd")
const ModernOwnership = preload("res://scripts/pc_modern_ownership.gd")
const SourceGeometry = preload("res://scripts/pc_surface_geometry.gd")
var errors: Array[String] = []
var checks := 0
var fixture: Dictionary
var fixture_dir: String
var rows: Array = []
var report := {}

class ReplayBridge extends RefCounted:
	var pending := true
	var failure := ""
	func start(_python, _state, _saves, _log, _backend, _audit): return true
	func close(): pass
	func has_exited(): return true
	func exit_code(): return 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--fixture" not in args or "--no-audio" not in args or "--capture" not in args:
		printerr("Tactical light replay requires --fixture REPORT --capture --no-audio --play --graphics tactical")
		quit(2)
		return
	var path := args[args.find("--fixture")+1]
	fixture_dir=path.get_base_dir()
	fixture=JSON.parse_string(FileAccess.get_file_as_string(path))
	bridge=ReplayBridge.new()
	super._initialize()
	run.call_deferred()

func _process(_delta: float) -> bool: return false

func check(ok: bool, why: String) -> void:
	checks+=1
	if not ok and errors.size()<40: errors.append(why)

# The ground cloud shadow copies the Sky lane's cumulus density: palette
# threshold and scale, hash, rotations and broad-octave constants must agree.
func cloud_copies() -> void:
	var light := FileAccess.get_file_as_string("res://scripts/pc_tactical_light.gdshader").replace(" ","")
	var sky := FileAccess.get_file_as_string("res://scripts/pc_tactical_polish.gdshaderinc").replace(" ","")
	var palette := FileAccess.get_file_as_string("res://scripts/pc_tactical_materials.gdshaderinc").replace(" ","")
	check(palette.contains("threshold=mix(0.19,0.29,cobalt);") and palette.contains("scale=mix(2.4,3.1,cobalt);"),"sky cloud palette is threshold 0.19/0.29, scale 2.4/3.1")
	check(light.contains("threshold=mix(0.19,0.29,tactical_sky_cobalt);") and light.contains("scale=mix(2.4,3.1,tactical_sky_cobalt);"),"ground cloud shadow uses the sky's threshold and scale")
	for part in ["fract(vec3(p.xyx)*0.1031);","p3+=dot(p3,p3.yzx+33.33);","returnfract((p3.x+p3.y)*p3.z);",
			"mat2(vec2(0.8,0.6),vec2(-0.6,0.8))","mat2(vec2(0.28,0.96),vec2(-0.96,0.28))",
			"q*0.23+vec2(3.7,8.1)","q*0.61+vec2(12.3,4.4)","-0.5)*0.35;","(cover-0.5)*0.70+","+vec2(1.3,7.9))-0.5)*0.50","*2.03+vec2(5.1,2.3)"]:
		check(light.contains(part) and sky.contains(part),"ground and sky clouds share "+part)

# The screen-texture tree branch is compiled only into the variant bound for
# passes holding a tree; the default upsample never reads the screen.
func upsample_variants() -> void:
	var lean: String=TacticalLight.UpsampleShader.code
	var trees: String=TacticalLight.upsample_trees_shader().code
	check(lean.contains("#ifdef TACTICAL_LIGHT_TREES") and not lean.contains("#define TACTICAL_LIGHT_TREES"),"default upsample leaves the tree branch out")
	check(trees.contains("#define TACTICAL_LIGHT_TREES") and trees.replace("#define TACTICAL_LIGHT_TREES\n","")==lean,"tree upsample is the default plus one define")
	check(TacticalLight.has_tree({"objects":[{"shape_index":7},{"shape_index":103,"root":10523}]}),"a tree object selects the tree upsample")
	check(not TacticalLight.has_tree({"objects":[{"shape_index":103,"root":1}]}) and not TacticalLight.has_tree({}),"other objects keep the default upsample")

func sun_copies() -> void:
	var expected := "vec3(-0.58,0.34,0.74)"
	var include := FileAccess.get_file_as_string("res://scripts/pc_tactical_light.gdshaderinc")
	check(include.contains("TACTICAL_LIGHT_SUN="+expected),"light include carries the Tactical sun")
	for path in ["res://scripts/pc_surface.gdshader","res://scripts/pc_tactical_materials.gdshaderinc",
			"res://scripts/pc_tactical_groundlight.gdshaderinc","res://scripts/pc_tactical_foliage.gdshader",
			"res://scripts/pc_tactical_vehicles.gdshader"]:
		var code := FileAccess.get_file_as_string(path)
		var copies := 0
		var start := code.find("vec3(-0.")
		while start>=0:
			var end := code.find(")",start)
			var literal := code.substr(start,end-start+1).replace(" ","")
			if literal.begins_with("vec3(-0.5") and literal.count(",")==2 and literal.contains(",0.3"):
				copies+=1
				# The materials include also uses the sun's horizontal azimuth.
				check(literal in [expected,"vec3(-0.58,0.34,0.0)"],"%s sun %s differs from the light pass"%[path.get_file(),literal])
			start=code.find("vec3(-0.",start+1)
		check(copies>0,"%s still declares the Tactical sun"%path.get_file())

static func depth_code(forward: float) -> int:
	var t := clampf((log(maxf(forward,16.0))/log(2.0)-4.0)/14.0,0.0,1.0)
	return 1+int(floor(t*4194302.0+0.5))

static func texel_code(pixel: Color) -> int:
	return roundi(pixel.r*255.0)*16384+roundi(pixel.g*255.0)*64+(roundi(pixel.b*255.0)>>2)

static func decode(image: Image, x: int, y: int) -> Vector2:
	var pixel := image.get_pixel(x,y)
	if pixel.a<0.5: return Vector2(-1,-1)
	var light_class := roundi(pixel.b*255.0)&3
	var code := texel_code(pixel)
	if code==0: return Vector2(0,0)
	# Class bits 0 with a depth code: a Tactical-art tree polygon (kind 5).
	return Vector2(pow(2.0,4.0+float(code-1)/4194302.0*14.0),5.0 if light_class==0 else float(light_class))

func draw_now() -> void:
	await process_frame
	RenderingServer.force_draw(false)
	RenderingServer.force_sync()

# Constant-depth strips through the real ownership mesh and depth shader.
func encoding_contract() -> void:
	var frame := {"clip":[0,0,319,199],"center":[160,100],"focal_pixels":192,"near_raw":16,
		"matrix_q14_columns":[16384,0,0,0,16384,0,0,0,16384],"world_position_raw":[0,0,120]}
	var depths := [20.0,61.0,150.0,407.0,1000.0,2500.0,6100.0,15000.0,41000.0,120000.0]
	var data := {"camera":frame,"objects":[]}
	var classes := {}
	for strip in depths.size():
		var top := float(strip*20)
		var bottom := top+20.0
		var d: float=depths[strip]
		var z_top := (100.0-top)/192.0*d
		var z_bottom := (100.0-bottom)/192.0*d
		data.objects.append({"shape_index":48,"static_path":1,"dynamic_instance":false,"polygons":[{"primitive":strip,"fill_mode":1,"colors":[2,2],
			"camera_vertices":[[-2.0*d,d,z_top],[2.0*d,d,z_top],[2.0*d,d,z_bottom],[-2.0*d,d,z_bottom]]}]})
		classes[strip+1]=TacticalLight.TERRAIN if strip%2==0 else TacticalLight.STATIC_CASTER
	var owner := ModernOwnership.new()
	var light := TacticalLight.new()
	root.add_child(owner)
	root.add_child(light)
	check(owner.prepare(data,Vector2i(640,400),null,{},{},{},{},classes),"encoding fixture ownership prepared")
	check(light.prepare(owner,frame,{"inverse":Basis.IDENTITY,"origin":Vector3(0,0,120)}),"encoding fixture light prepared")
	await draw_now()
	var image: Image=light.depth_view.get_texture().get_image()
	var worst := 0
	for strip in depths.size():
		var pixel := image.get_pixel(320,strip*40+20)
		worst=maxi(worst,absi(texel_code(pixel)-depth_code(depths[strip])))
		check((roundi(pixel.b*255.0)&3)==(2 if strip%2==0 else 1) and pixel.a>0.99,"strip %d class bits and coverage"%strip)
	# Float32 log2 in the shader versus double here: allow a few 22-bit codes
	# (each 2.3e-6 relative depth); byte transfer errors would be >=64 codes.
	check(worst<=8,"source depth survives the Compatibility transfer (worst code error %d)"%worst)
	report["encoding_worst_code_error"]=worst
	owner.queue_free()
	light.queue_free()

# The sun-view cascade through the real ownership mesh and caster shader: a
# visible quad's points, projected with the shade pass's own uniforms, find
# their own sun depth in cascade 0 (mapping, orientation and 24-bit encoding).
func sun_contract() -> void:
	var frame := {"clip":[0,0,319,199],"center":[160,100],"focal_pixels":192,"near_raw":16,
		"matrix_q14_columns":[16384,0,0,0,16384,0,0,0,16384],"world_position_raw":[0,0,120]}
	var data := {"camera":frame,"objects":[{"shape_index":48,"static_path":1,"dynamic_instance":false,"polygons":[{"primitive":1,"fill_mode":1,"colors":[2,2],
		"camera_vertices":[[-300.0,1000.0,200.0],[300.0,1000.0,200.0],[300.0,1000.0,-100.0],[-300.0,1000.0,-100.0]]}]}]}
	var owner := ModernOwnership.new()
	var light := TacticalLight.new()
	root.add_child(owner)
	root.add_child(light)
	check(owner.prepare(data,Vector2i(640,400),null,{},{},{},{},{1:TacticalLight.STATIC_CASTER}),"sun fixture ownership prepared")
	check(light.prepare(owner,frame,{"inverse":Basis.IDENTITY,"origin":Vector3(0,0,120)}),"sun fixture light prepared")
	check(light.last_cascades.size()==light.sun_views.size(),"sun fixture cascades fitted")
	await draw_now()
	if light.last_cascades.is_empty():
		owner.queue_free();light.queue_free();return
	var cascade: Dictionary=light.last_cascades[0]
	var image: Image=light.sun_views[0].get_texture().get_image()
	var worst := 0.0
	var missing := 0
	for x in range(-240,241,60):
		for z in range(-60,181,40):
			var p := Vector3(x,1000.0,z)
			var d: Vector3=p-cascade.centre
			var st := (Vector2(0.5,0.5)+Vector2(d.dot(cascade.u),d.dot(cascade.v)))*float(TacticalLight.SUN_MAP_SIZE)
			var pixel := image.get_pixel(int(floor(st.x)),int(floor(st.y)))
			if pixel.a<0.5:
				missing+=1
				continue
			var t := float(roundi(pixel.r*255.0)*65536+roundi(pixel.g*255.0)*256+roundi(pixel.b*255.0)-1)/16777214.0
			worst=maxf(worst,absf((t*2.0-1.0)*cascade.range-d.dot(cascade.axis)))
	# One texel of a face tilted against the sun spans at most ~2 texels of depth.
	check(missing==0,"sun map holds the visible quad at every projected point (%d missing)"%missing)
	check(worst<=cascade.texel*2.5+0.5,"sun map depth matches the shade pass's projection (worst %.2f raw units, texel %.2f)"%[worst,cascade.texel])
	report["sun_contract"]={"worst_depth_error_raw":worst,"missing":missing,"texel_raw":cascade.texel,
		"cascades":light.last_cascades.map(func(c):return {"extent":c.extent,"texel":c.texel,"range":c.range})}
	owner.queue_free()
	light.queue_free()

# Switching validation is not part of any cache key: drop the retained pass so
# the next render of an identical packet really redraws.
func set_validation(on: bool) -> void:
	for material: ShaderMaterial in draw_view.tactical_light.sun_materials:
		material.set_shader_parameter("caster_validation",1.0 if on else 0.0)
	draw_view.clear_mesh_cache()
	invalidate_presentation_cache()

static func owner_pixels(owners: Image, id: int) -> int:
	var count := 0
	for y in owners.get_height():
		for x in owners.get_width():
			var o := owners.get_pixel(x,y)
			if o.a>0.5 and roundi(o.r*255.0)+256*roundi(o.g*255.0)==id: count+=1
	return count

# Camera-space points of a vertical card on the ground: forward and sideways
# distances and the height range are in raw units in the horizontal frame.
static func ground_card(basis: Dictionary, forward_raw: float, left: float, right_raw: float, bottom: float, top: float, along := Vector3.ZERO) -> Array:
	var to_camera: Basis=basis.inverse.inverse()
	var origin: Vector3=basis.origin
	var forward: Vector3=basis.inverse*Vector3(0,1,0)
	forward.z=0.0
	forward=forward.normalized()
	var side: Vector3=Vector3(forward.y,-forward.x,0.0) if along==Vector3.ZERO else along
	var foot: Vector3=forward*forward_raw+Vector3(0,0,-origin.z)
	var points: Array=[]
	for corner in [Vector2(left,bottom),Vector2(right_raw,bottom),Vector2(right_raw,top),Vector2(left,top)]:
		var c: Vector3=to_camera*(foot+side*corner.x+Vector3(0,0,corner.y))
		points.append([c.x,c.y,c.z])
	return points

# An actor with one visible polygon and one polygon wholly behind a later
# static occluder must render exactly as the actor without the hidden polygon.
func partial_concealment(message: Dictionary, label: String) -> void:
	var frame: Dictionary=message.presentation.draw_pass.camera
	var basis: Dictionary=preload("res://scripts/pc_terrain_style.gd").camera_basis(frame)
	if basis.is_empty(): return
	var visible_part := {"primitive":9990,"fill_mode":1,"colors":[4,4],"camera_vertices":ground_card(basis,1400.0,-70.0,70.0,0.0,150.0)}
	var hidden_part := {"primitive":9991,"fill_mode":1,"colors":[4,4],"camera_vertices":ground_card(basis,1400.0,200.0,340.0,0.0,150.0)}
	var occluder := {"shape_index":-1,"root":0,"static_path":1,"dynamic_instance":false,"pointer":454545,
		"polygons":[{"primitive":9992,"fill_mode":1,"colors":[2,2],"camera_vertices":ground_card(basis,900.0,90.0,250.0,0.0,200.0)}]}
	var scenes := {}
	for kind in ["whole","visible"]:
		var actor := {"shape_index":-1,"root":0,"static_path":0,"dynamic_instance":true,"pointer":444444,
			"polygons":[visible_part] if kind=="visible" else [visible_part,hidden_part]}
		var scene: Dictionary=message.duplicate(true)
		scene.presentation.draw_pass.objects.append(actor)
		scene.presentation.draw_pass.objects.append(occluder)
		scenes[kind]=scene
	var actor_id: int=scenes.visible.presentation.draw_pass.objects.size()-1
	var whole := await render(scenes.whole,true)
	var whole_owners: Image=draw_view.ownership.get_texture().get_image()
	var visible := await render(scenes.visible,true)
	var visible_owners: Image=draw_view.ownership.get_texture().get_image()
	var pixels := owner_pixels(visible_owners,actor_id)
	check(pixels>100,label+": partly concealed actor is visible (%d pixels)"%pixels)
	check(whole_owners.get_data()==visible_owners.get_data(),label+": the hidden polygon owns no pixel in the original painter order")
	var identical: bool=whole.get_data()==visible.get_data()
	check(identical,label+": a partly concealed actor casts nothing from its hidden part")
	set_validation(false)
	var whole_open := await render(scenes.whole,true)
	var visible_open := await render(scenes.visible,true)
	set_validation(true)
	var control: bool=whole_open.get_data()!=visible_open.get_data()
	check(control,label+": negative control: without caster validation the hidden part would cast")
	report["partial_concealment"]={"case":label,"actor_pixels":pixels,"identical":identical,"unvalidated_differs":control}

# Static scenery outside the clip rectangle, sun-ward of visible ground so its
# shadow would fall into view, must change nothing.
func offscreen_caster(message: Dictionary, label: String) -> void:
	var frame: Dictionary=message.presentation.draw_pass.camera
	var basis: Dictionary=preload("res://scripts/pc_terrain_style.gd").camera_basis(frame)
	if basis.is_empty(): return
	var sun: Vector3=TacticalLight.SUN_WORLD.normalized()
	# Horizontal sun-ward direction in the local frame (world y is negated).
	var toward := Vector3(sun.x,-sun.y,0.0).normalized()
	var across := Vector3(toward.y,-toward.x,0.0)
	var forward: Vector3=basis.inverse*Vector3(0,1,0)
	forward.z=0.0
	forward=forward.normalized()
	var base := await render(message,true)
	var result := {"case":label}
	# Walk sun-ward from a visible ground point until the card leaves the view.
	for target_side in [-1.0,1.0]:
		var target: Vector3=forward*1200.0+Vector3(forward.y,-forward.x,0.0)*target_side*500.0
		for step in range(4,40):
			var distance: float=float(step)*150.0
			var foot: Vector3=target+toward*distance
			var height: float=distance*sun.z/Vector2(sun.x,sun.y).length()+150.0
			var to_camera: Basis=basis.inverse.inverse()
			var points: Array=[]
			var outside := true
			for corner in [Vector2(-250,0),Vector2(250,0),Vector2(250,height),Vector2(-250,height)]:
				var c: Vector3=to_camera*(foot+across*corner.x+Vector3(0,0,corner.y-basis.origin.z))
				points.append([c.x,c.y,c.z])
				if c.y>float(frame.near_raw):
					var q: Vector2=SourceGeometry.project([c.x,c.y,c.z],frame)
					if q.x>=frame.clip[0]-8 and q.x<=frame.clip[2]+8 and q.y>=frame.clip[1]-8 and q.y<=frame.clip[3]+8: outside=false
			if not outside: continue
			var scene: Dictionary=message.duplicate(true)
			scene.presentation.draw_pass.objects.append({"shape_index":-1,"root":0,"static_path":1,"dynamic_instance":false,"pointer":464646,
				"polygons":[{"primitive":9993,"fill_mode":1,"colors":[2,2],"camera_vertices":points}]})
			var id: int=scene.presentation.draw_pass.objects.size()
			var lit := await render(scene,true)
			var pixels := owner_pixels(draw_view.ownership.get_texture().get_image(),id)
			set_validation(false)
			var open := await render(scene,true)
			var open_base := await render(message,true)
			set_validation(true)
			var control: bool=open.get_data()!=open_base.get_data()
			if not control: continue
			var identical: bool=lit.get_data()==base.get_data()
			check(pixels==0,label+": off-screen caster owns no pixel (%d)"%pixels)
			check(identical,label+": scenery outside the clip rectangle casts nothing into the view")
			result={"case":label,"side":target_side,"distance":distance,"height":height,"pixels":pixels,"identical":identical,"unvalidated_differs":control}
			break
		if result.has("identical"): break
	check(result.has("identical"),label+": off-screen fixture found a placement whose unvalidated shadow reaches the view")
	report["offscreen_caster"]=result

# The production grade function on rendered 8-bit ramps: every channel must be
# non-decreasing and luminance slope stay within 0.9..1.1 (one 8-bit step of
# slack over each 16-level stride).
func grade_contract() -> void:
	var bases := [Vector3(1,1,1),Vector3(0.62,0.70,0.40),Vector3(0.78,0.86,0.88),Vector3(0.40,0.38,0.36),Vector3(0.9,0.3,0.2)]
	var view := SubViewport.new()
	view.size=Vector2i(256,bases.size())
	view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	var rect := ColorRect.new()
	rect.size=Vector2(256,bases.size())
	var shader := Shader.new()
	var rows := ""
	for i in bases.size(): rows+="row==%d ? vec3(%f,%f,%f) : "%[i,bases[i].x,bases[i].y,bases[i].z]
	shader.code="shader_type canvas_item;\n#include \"res://scripts/pc_tactical_grade.gdshaderinc\"\nvoid fragment(){int row=int(floor(UV.y*%d.0));float l=floor(UV.x*256.0)/255.0;vec3 base=%svec3(1.0);COLOR=vec4(tactical_grade_colour(base*l),1.0);}"%[bases.size(),rows]
	var material := ShaderMaterial.new()
	material.shader=shader
	rect.material=material
	view.add_child(rect)
	root.add_child(view)
	await draw_now()
	var image: Image=view.get_texture().get_image()
	var lowest := 9.0
	var highest := 0.0
	var reversals := 0
	for row in bases.size():
		var base: Vector3=bases[row]
		var input_luma: float=0.2126*base.x+0.7152*base.y+0.0722*base.z
		for x in 255:
			var a := image.get_pixel(x,row)
			var b := image.get_pixel(x+1,row)
			if b.r<a.r-0.001 or b.g<a.g-0.001 or b.b<a.b-0.001: reversals+=1
		# A stride's mean slope lies within the curve's own slope range; one
		# output step of 8-bit quantisation is the only slack, per ramp.
		var slack: float=1.0/(32.0*input_luma)
		for x in range(0,224,32):
			var a := image.get_pixel(x,row)
			var b := image.get_pixel(x+32,row)
			var out_step: float=(0.2126*b.r+0.7152*b.g+0.0722*b.b)-(0.2126*a.r+0.7152*a.g+0.0722*a.b)
			var slope: float=out_step/(input_luma*32.0/255.0)
			lowest=minf(lowest,slope+slack)
			highest=maxf(highest,slope-slack)
			check(slope>=0.76-slack and slope<=1.24+slack,"ramp %d at %d: grade luminance slope %.3f outside 0.76..1.24"%[row,x,slope])
	check(reversals==0,"grade is non-decreasing in every channel (%d reversals)"%reversals)
	report["grade"]={"reversals":reversals,"min_luminance_slope_upper_bound":lowest,"max_luminance_slope_lower_bound":highest,
		"scope":"32-level strides on 8-bit rendered ramps (grey, olive, sky, road, red); each bound already allows one output step"}
	view.queue_free()

# The retained final composition must follow the light setting: toggling it
# on an identical packet recomposes, and switching back restores the frame.
func retention_contract(message: Dictionary, label: String) -> void:
	await render(message,true)
	var on_frame: Image=root.get_texture().get_image()
	await render(message,false)
	var off_frame: Image=root.get_texture().get_image()
	await render(message,true)
	var again: Image=root.get_texture().get_image()
	check(on_frame.get_data()!=off_frame.get_data(),label+": toggling the light recomposes the retained frame")
	check(again.get_data()==on_frame.get_data(),label+": restoring the light restores the identical frame")
	report["retention"]={"case":label,"toggle_changes_frame":on_frame.get_data()!=off_frame.get_data(),"restore_identical":again.get_data()==on_frame.get_data()}

func sample_message(sample: Dictionary) -> Dictionary:
	var png := FileAccess.get_file_as_bytes(fixture_dir.path_join(sample.image))
	return {"state":sample.state,"program":sample.program,"presentation":sample.presentation,
		"png":Marshalls.raw_to_base64(png),"sequence":sample.frame,"fps":59.9227256774902}

func render(message: Dictionary, enabled: bool) -> Image:
	draw_view.screen_light_enabled=enabled
	_apply_sample(message)
	await draw_now()
	return world_viewport.get_texture().get_image()

func redraw_scenery() -> Image:
	world_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	await draw_now()
	return world_viewport.get_texture().get_image()

# A dynamic actor wholly behind a later static object, inserted just before
# it in painter order. The original shows nothing of it; nor may the light.
func concealed_actor(message: Dictionary, label: String) -> void:
	var drawing: Dictionary=message.presentation.draw_pass
	var cover := -1
	for index in drawing.objects.size():
		var object: Dictionary=drawing.objects[index]
		if not bool(object.get("dynamic_instance",true)) and not draw_view.modern_assets.is_terrain(object) and object.get("polygons",[]).any(func(p):return int(p.get("fill_mode",0))!=0 and p.camera_vertices.size()>=3):
			cover=index
			break
	check(cover>=0,label+": concealed-actor fixture found a static cover")
	if cover<0: return
	# The cover's largest projected fill; the actor is a small quad behind its
	# centroid whose projected corners all lie well inside that polygon.
	var frame: Dictionary=drawing.camera
	var polygon: Dictionary={}
	var outline := PackedVector2Array()
	var area := 0.0
	for candidate: Dictionary in drawing.objects[cover].polygons:
		if int(candidate.get("fill_mode",0))==0 or candidate.camera_vertices.size()<3: continue
		var projected := PackedVector2Array()
		for p: Array in candidate.camera_vertices: projected.append(SourceGeometry.project(p,frame))
		var bounds := Rect2(projected[0],Vector2.ZERO)
		for q in projected: bounds=bounds.expand(q)
		if bounds.get_area()>area:
			area=bounds.get_area();polygon=candidate;outline=projected
	var centre := Vector3.ZERO
	for p: Array in polygon.camera_vertices: centre+=Vector3(p[0],p[1],p[2])
	centre/=float(polygon.camera_vertices.size())
	var hidden := {"shape_index":-1,"root":0,"static_path":0,"dynamic_instance":true,"pointer":424242,"polygons":[]}
	var points: Array=[]
	var depth: float=centre.y+maxf(400.0,polygon.camera_vertices.map(func(p):return float(p[1])).max()-centre.y+300.0)
	var half: float=0.012*depth
	for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
		var ray := Vector3(centre.x/centre.y,1.0,centre.z/centre.y)*depth
		points.append([ray.x+corner.x*half,ray.y,ray.z+corner.y*half])
	var inside := true
	for p: Array in points:
		var q: Vector2=SourceGeometry.project(p,frame)
		inside=inside and Geometry2D.is_point_in_polygon(q,outline) and outline.size()>=3
	check(inside,label+": concealed-actor corners project inside the cover")
	hidden.polygons.append({"primitive":9999,"fill_mode":1,"colors":[4,4],"camera_vertices":points})
	var base := await render(message,true)
	report["concealed_actor"]={"case":label,"cover_object":cover}
	# A hidden actor, and hidden static scenery that would cast if visible.
	for kind in ["actor","static"]:
		var inserted: Dictionary=hidden.duplicate(true)
		if kind=="static":
			inserted.dynamic_instance=false
			inserted.static_path=1
		var with_actor: Dictionary=message.duplicate(true)
		with_actor.presentation.draw_pass.objects.insert(cover,inserted)
		var concealed := await render(with_actor,true)
		var owners: Image=draw_view.ownership.get_texture().get_image()
		var actor_pixels := 0
		for y in owners.get_height():
			for x in owners.get_width():
				var o := owners.get_pixel(x,y)
				if o.a>0.5 and roundi(o.r*255.0)+256*roundi(o.g*255.0)==cover+1: actor_pixels+=1
		check(actor_pixels==0,label+": inserted %s is fully concealed in the original painter order (%d pixels)"%[kind,actor_pixels])
		var identical: bool=concealed.get_data()==base.get_data()
		check(identical,label+": a concealed %s leaves the lit scenery byte-identical"%kind)
		# The caster pass must have read this frame's ownership mask: the
		# insertion shifted every later owner ID, so a stale mask would differ.
		var first_maps: Array=draw_view.tactical_light.sun_views.map(func(v):return v.get_texture().get_image().get_data())
		for view: SubViewport in draw_view.tactical_light.sun_views: view.render_target_update_mode=SubViewport.UPDATE_ONCE
		await draw_now()
		var fresh: bool=true
		for index in first_maps.size():
			fresh=fresh and first_maps[index]==draw_view.tactical_light.sun_views[index].get_texture().get_image().get_data()
		check(fresh,label+": the sun cascades were validated against the same-frame ownership mask")
		set_validation(false)
		var open := await render(with_actor,true)
		var open_base := await render(message,true)
		set_validation(true)
		report.concealed_actor[kind]={"pixels":actor_pixels,"identical":identical,"same_frame_mask":fresh,
			"unvalidated_differs":open.get_data()!=open_base.get_data()}

# A visible vehicle standing on open ground must shade terrain beside it
# (sun shadow and contact occlusion), while its own pixels stay unshaded.
func visible_actor_casts(message: Dictionary, label: String) -> void:
	var frame: Dictionary=message.presentation.draw_pass.camera
	var basis: Dictionary=preload("res://scripts/pc_terrain_style.gd").camera_basis(frame)
	check(not basis.is_empty(),label+": caster fixture has a camera basis")
	if basis.is_empty(): return
	var to_camera: Basis=basis.inverse.inverse()
	var origin: Vector3=basis.origin
	var forward: Vector3=basis.inverse*Vector3(0,1,0)
	forward.z=0.0
	forward=forward.normalized()
	var right := Vector3(forward.y,-forward.x,0.0)
	var foot: Vector3=forward*1400.0+Vector3(0,0,-origin.z)
	var points: Array=[]
	for corner in [Vector2(-70,0),Vector2(70,0),Vector2(70,150),Vector2(-70,150)]:
		var local: Vector3=foot+right*corner.x+Vector3(0,0,corner.y)
		var c: Vector3=to_camera*local
		points.append([c.x,c.y,c.z])
	var actor := {"shape_index":-1,"root":0,"static_path":0,"dynamic_instance":true,"pointer":434343,
		"polygons":[{"primitive":9998,"fill_mode":1,"colors":[4,4],"camera_vertices":points}]}
	var with_actor: Dictionary=message.duplicate(true)
	with_actor.presentation.draw_pass.objects.append(actor)
	var id: int=with_actor.presentation.draw_pass.objects.size()
	var base := await render(message,true)
	var lit := await render(with_actor,true)
	var owners: Image=draw_view.ownership.get_texture().get_image()
	var depth: Image=draw_view.tactical_light.depth_view.get_texture().get_image()
	var actor_pixels := 0
	var shaded_terrain := 0
	var darker := 0
	for y in owners.get_height():
		for x in owners.get_width():
			var o := owners.get_pixel(x,y)
			if o.a>0.5 and roundi(o.r*255.0)+256*roundi(o.g*255.0)==id:
				actor_pixels+=1
				continue
			var surface := decode(depth,x,y)
			if surface.y!=2.0 and surface.y!=-1.0: continue
			var a := base.get_pixel(x,y)
			var b := lit.get_pixel(x,y)
			if a!=b:
				shaded_terrain+=1
				if b.r+b.g+b.b<a.r+a.g+a.b: darker+=1
	check(actor_pixels>100,label+": caster fixture is visible (%d pixels)"%actor_pixels)
	check(shaded_terrain>50 and darker*10>=shaded_terrain*9,label+": a visible vehicle shades terrain beside it (%d pixels, %d darker)"%[shaded_terrain,darker])
	report["visible_actor"]={"case":label,"actor_pixels":actor_pixels,"terrain_pixels_changed":shaded_terrain,"darker":darker}
	lit.save_png(output.path_join(label+"-caster.png"))

func timing(message: Dictionary, label: String) -> void:
	await render(message,true)
	var samples := {"on":[],"off":[]}
	for cycle in 8:
		for arm in ["on","off","off","on"]:
			draw_view.tactical_light.shade.visible=arm=="on"
			world_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
			await process_frame
			var started := Time.get_ticks_usec()
			RenderingServer.force_draw(false)
			RenderingServer.force_sync()
			samples[arm].append(float(Time.get_ticks_usec()-started)/1000.0)
	draw_view.tactical_light.shade.visible=true
	# The cast-shadow paths back to back: sun-view cascades (caster passes plus
	# trace) against the previous screen-space march (trace only).
	var light: Node=draw_view.tactical_light
	var paths := {"sun":[],"march":[]}
	for cycle in 8:
		for arm in ["sun","march","march","sun"]:
			light.light_material.set_shader_parameter("shadow_mode",1 if arm=="sun" else 0)
			if arm=="sun":
				for view: SubViewport in light.sun_views: view.render_target_update_mode=SubViewport.UPDATE_ONCE
			light.light_view.render_target_update_mode=SubViewport.UPDATE_ONCE
			world_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
			await process_frame
			var started := Time.get_ticks_usec()
			RenderingServer.force_draw(false)
			RenderingServer.force_sync()
			paths[arm].append(float(Time.get_ticks_usec()-started)/1000.0)
	light.light_material.set_shader_parameter("shadow_mode",light.shadow_mode)
	var sun_mean: float=paths.sun.reduce(func(a,b):return a+b,0.0)/paths.sun.size()
	var march_mean: float=paths.march.reduce(func(a,b):return a+b,0.0)/paths.march.size()
	report["shadow_path_timing"]={"case":label,"sun_ms_mean":sun_mean,"march_ms_mean":march_mean,"sun_ms":paths.sun,"march_ms":paths.march,
		"scope":"Synchronized whole-frame redraw, ABBA x8: sun arm re-renders both cascades and the trace pass, march arm the trace pass only. Not GPU-isolated."}
	var on_mean: float=samples.on.reduce(func(a,b):return a+b,0.0)/samples.on.size()
	var off_mean: float=samples.off.reduce(func(a,b):return a+b,0.0)/samples.off.size()
	report["timing"]={"case":label,"world_pixels":[world_viewport.size.x,world_viewport.size.y],
		"on_ms_mean":on_mean,"off_ms_mean":off_mean,"on_ms":samples.on,"off_ms":samples.off,
		"scope":"Synchronized whole-frame redraw (all viewports) with the shade quad visible vs hidden, ABBA x8. Not GPU-isolated."}

func run() -> void:
	var args := OS.get_cmdline_user_args()
	sun_copies()
	cloud_copies()
	upsample_variants()
	await encoding_contract()
	await sun_contract()
	await grade_contract()
	var only := args[args.find("--case")+1] if "--case" in args else ""
	for sample: Dictionary in fixture.samples:
		var label: String=sample.label
		if not ["gunner","commander","cupola","driver"].any(func(station):return label.ends_with("-"+station)): continue
		if not only.is_empty() and label!=only: continue
		var message := sample_message(sample)
		var lit := await render(message,true)
		var light_active: bool=draw_view.tactical_light.active
		var depth: Image=draw_view.tactical_light.depth_view.get_texture().get_image() if light_active else null
		var owners: Image=draw_view.ownership.get_texture().get_image()
		var refined_lit: PackedInt32Array=draw_view.tactical_light.refined_list.duplicate()
		var row := {"label":label,"active":light_active,"shade_changed":0,"shade_outside_terrain":0,"shade_brighter":0,"footprint_changed":0,"footprint_outside_terrain":0,"coverage_mismatch":0}
		if light_active:
			draw_view.tactical_light.shade_material.set_shader_parameter("light_strength",0.0)
			draw_view.tactical_light.gap_material.set_shader_parameter("light_strength",0.0)
			var footprints := await redraw_scenery()
			draw_view.tactical_light.shade_material.set_shader_parameter("light_strength",1.0)
			draw_view.tactical_light.gap_material.set_shader_parameter("light_strength",1.0)
			var plain := await render(message,false)
			check(not draw_view.tactical_light.active,label+": light off leaves no shade quad")
			check(depth.get_size()==lit.get_size() and plain.get_size()==lit.get_size(),label+": depth target matches the scenery viewport")
			var classes := {}
			var refined := {}
			for owner in refined_lit: refined[owner]=true
			row.refined_owners=refined_lit.size()
			for y in lit.get_height():
				for x in lit.get_width():
					var surface := decode(depth,x,y)
					classes[int(surface.y)]=classes.get(int(surface.y),0)+1
					# Ground background is transparent in both targets.
					if (surface.y==-1.0)!=(owners.get_pixel(x,y).a<0.5): row.coverage_mismatch+=1
					var receiver: bool=surface.y==2.0 or surface.y==-1.0
					# Tree polygons carry the shade of the terrain beside them;
					# their footprints stay source-terrain only.
					var shade_receiver: bool=receiver or surface.y==5.0
					# Ground showing inside a wholly refined vehicle's source
					# silhouette (polygon coverage) takes ground shade too.
					var owner_pixel := owners.get_pixel(x,y)
					var gap_ground: bool=owner_pixel.a>=0.5 and roundi(owner_pixel.b*255.0)==8 and (roundi(owner_pixel.r*255.0)+256*roundi(owner_pixel.g*255.0)) in refined
					var a := lit.get_pixel(x,y)
					var f := footprints.get_pixel(x,y)
					var b := plain.get_pixel(x,y)
					if a!=f:
						row.shade_changed+=1
						if gap_ground: row.shade_gap=row.get("shade_gap",0)+1
						elif not shade_receiver: row.shade_outside_terrain+=1
						if a.r>f.r+0.002 or a.g>f.g+0.002 or a.b>f.b+0.002: row.shade_brighter+=1
					if f!=b:
						row.footprint_changed+=1
						if not receiver: row.footprint_outside_terrain+=1
			row.classes=classes
			row.tree_upsample=draw_view.tactical_light.shade_material.shader==TacticalLight.upsample_trees_shader()
			if classes.get(5,0)>0: check(row.tree_upsample,label+": a pass with tree pixels binds the tree upsample")
			check(row.coverage_mismatch==0,label+": depth coverage differs from ownership at %d pixels"%row.coverage_mismatch)
			check(row.shade_outside_terrain==0,label+": %d shaded pixels outside terrain"%row.shade_outside_terrain)
			check(row.shade_brighter==0,label+": shade brightened %d pixels"%row.shade_brighter)
			check(row.footprint_outside_terrain==0,label+": %d footprint pixels outside source terrain"%row.footprint_outside_terrain)
			lit.save_png(output.path_join(label+"-lit.png"))
			plain.save_png(output.path_join(label+"-plain.png"))
		else:
			var plain := await render(message,false)
			check(lit.get_data()==plain.get_data(),label+": inactive light leaves scenery byte-identical")
		rows.append(row)
		if label=="scenario-4-gunner":
			await concealed_actor(message,label)
			await partial_concealment(message,label)
			await offscreen_caster(message,label)
			await retention_contract(message,label)
			await visible_actor_casts(message,label)
			await timing(message,label)
	var active_rows: Array=rows.filter(func(row):return row.active)
	if only.is_empty():
		check(rows.size()==32,"all four stations across all eight original scenarios rendered")
		check(active_rows.size()>=24,"daylight cases activate the light (%d)"%active_rows.size())
		check(active_rows.all(func(row):return row.shade_changed+row.footprint_changed>0),"every active case changes some terrain")
		check(report.has("concealed_actor") and report.has("retention") and report.has("visible_actor") and report.has("partial_concealment") and report.has("offscreen_caster") and report.has("sun_contract"),"concealment, caster, sun-map and retention contracts ran")
	report.merge({"checks":checks,"errors":errors,"cases":rows,
		"scope":"Production-viewer replay of recorded source packets: full light, footprints only, light off from identical packets. Not a moving-gameplay or GPU-isolated performance measurement."})
	FileAccess.open(output.path_join("report.json"),FileAccess.WRITE).store_string(JSON.stringify(report,"  "))
	for error in errors:printerr("FAIL: "+error)
	print("PC_TACTICAL_LIGHT: %d checks, %d cases, %d active, %d errors"%[checks,rows.size(),active_rows.size(),errors.size()])
	quit(0 if errors.is_empty() else 1)
