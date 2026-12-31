extends SceneTree
const Portraits = preload("res://scripts/pc_portrait_art.gd")
const MipReference = preload("res://tests/pc_mip_reference.gd")
var view: SubViewport
var background: TextureRect
var portraits: Control
var errors: Array[String] = []
var checks := 0
var samples: Array[Dictionary] = []

func check(ok: bool, reason: String) -> void:
	checks+=1
	if not ok and errors.size()<20: errors.append(reason)

func _initialize() -> void:
	create_timer(180).timeout.connect(func(): printerr("FAIL: portrait art deadline"); quit(2))
	run.call_deferred()

func arg_value(args: PackedStringArray, flag: String) -> String:
	var index := args.find(flag)
	if index<0: return ""
	var ok := index+1<args.size() and not args[index+1].begins_with("--")
	check(ok,"missing value for "+flag)
	return args[index+1] if ok else ""

func packet(id: int, at: Vector2i) -> Dictionary:
	return {"text_runs":[{"kind":"crew_primary","speaker":id,"rect":[at.x+9,at.y+53,60,6]}]}

func paint(source: Image, item: Dictionary, at: Vector2i) -> void:
	for point in item.points: source.set_pixelv(at+point.at,Color.hex(point.rgb))

func snapshot(source: Image) -> Image:
	background.texture=ImageTexture.create_from_image(source)
	await process_frame
	RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	return view.get_texture().get_image()

func verify_native(source: Image, label: String, output: String) -> void:
	var active: Dictionary = portraits.active.duplicate()
	var rendered := await snapshot(source)
	var allowed := Image.create_empty(320,200,false,Image.FORMAT_L8)
	allowed.fill(Color.BLACK)
	if not active.is_empty():
		var item: Dictionary = portraits.templates[active.id]
		for point in item.points: allowed.set_pixelv(active.at+point.at,Color.WHITE)
		var donor: Image = item.texture.get_image()
		check(donor.has_mipmaps(),"portrait donor is mipmapped: "+label)
		# 1280x800 view: one source pixel is four output pixels.
		var minified: float=maxf(donor.get_width()/(item.size.x*4.0),donor.get_height()/(item.size.y*4.0))
		var levels := {}
		for i in range(0,item.points.size(),29):
			var p: Vector2i = item.points[i].at
			var candidates := MipReference.samples(donor,(Vector2(p)+Vector2(0.625,0.625))/Vector2(item.size),minified,levels)
			var actual := rendered.get_pixelv((Vector2i(active.at)+p)*4+Vector2i(2,2))
			check(MipReference.inside(actual,candidates,2.0/255),"wrong portrait donor/filter: "+label)
	var changed := 0
	for y in 800:
		for x in 1280:
			var same := rendered.get_pixel(x,y).to_rgba32()==source.get_pixel(x/4,y/4).to_rgba32()
			if allowed.get_pixel(x/4,y/4).r==0: check(same,"portrait covered source transparency/text/world: %s %d,%d"%[label,x,y])
			elif not same: changed+=1
	if not active.is_empty(): check(changed>1000,"remastered face not visibly drawn: "+label)
	check(rendered.save_png(output.path_join(label+".png"))==OK,"native capture saved: "+label)
	samples.append({"label":label,"portrait":active.get("name"),"id":active.get("id"),"changed_pixels":changed})

## The arc over his helmet lies inside the stairs of the original's outline everywhere, and begins at their top.
func check_crown(item: Dictionary) -> void:
	var shape: Dictionary = item.crown
	check(shape.get("rows",0) in [2,3],"the rows of his helmet above the picture are found: "+item.name)
	if shape.is_empty(): return
	var coverage: Image = item.mask.get_image()
	var outside := 0
	for i in coverage.get_width()*8:
		var x := (i+0.5)/8.0
		var top := 0
		while top<shape.rows and coverage.get_pixel(int(x),top).r<0.5: top+=1
		var side: float = x-shape.arc.x
		outside+=int(side*side*(shape.arc.y if side<0 else shape.arc.z)<top-0.0001)
	check(outside==0,"the arc of his helmet stays inside the original's outline: %s (%d places)"%[item.name,outside])
	check(coverage.get_pixel(int(shape.arc.x),0).r>0.5,"the arc begins at the top of his helmet: "+item.name)

## A frame with scenery beside him. What he hides is magenta here: it must never show, and nothing but the corners of the stairs may change.
func verify_crown(id: int, at: Vector2i, output: String) -> void:
	var item: Dictionary = portraits.templates[id]
	var camera := Rect2i(32,13,256,97)
	var scenery := Image.create_empty(camera.size.x,camera.size.y,false,Image.FORMAT_RGB8)
	for y in camera.size.y:
		for x in camera.size.x: scenery.set_pixel(x,y,Color8(60+x/4,110+y/2,150-y))
	var source := Image.create_empty(320,200,false,Image.FORMAT_RGB8)
	source.blit_rect(scenery,Rect2i(Vector2i.ZERO,camera.size),camera.position)
	var ui := Image.create_empty(320,200,false,Image.FORMAT_L8)
	for point in item.points:
		ui.set_pixelv(at+point.at,Color.WHITE)
		scenery.set_pixelv(at+point.at-camera.position,Color.MAGENTA)
	paint(source,item,at)
	var frame := ShaderMaterial.new()
	frame.shader = load("res://scripts/pc_tandem_frame.gdshader")
	portraits.set_frame(source,ui,{})
	portraits.set_scenery(frame)
	check(not portraits.crown.visible,"without scenery his outline keeps the original's stairs: "+item.name)
	var stairs := await snapshot(source)
	frame.set_shader_parameter("world_texture",ImageTexture.create_from_image(scenery))
	frame.set_shader_parameter("ui_mask",ImageTexture.create_from_image(ui))
	frame.set_shader_parameter("camera_rect",Vector4(camera.position.x,camera.position.y,camera.size.x,camera.size.y))
	portraits.set_scenery(frame)
	check(portraits.crown.visible,"the arc of his helmet is drawn: "+item.name)
	var smooth := await snapshot(source)
	check(smooth.save_png(output.path_join("crown-"+item.name+".png"))==OK,"native capture saved: crown-"+item.name)
	var coverage: Image = item.mask.get_image()
	var changed := 0; var helmet := 0; var free := 0; var hidden := 0
	for y in item.crown.rows*4:
		for x in item.size.x*4:
			var pixel := at*4+Vector2i(x,y)
			var now := smooth.get_pixelv(pixel)
			hidden+=int(now.r>0.45 and now.b>0.45 and now.g<0.35)
			if now.to_rgba32()==stairs.get_pixelv(pixel).to_rgba32(): continue
			changed+=1
			var side: float = (x+0.5)/4.0-item.crown.arc.x
			helmet+=int((y+0.5)/4.0-side*side*(item.crown.arc.y if side<0 else item.crown.arc.z)>0.5)
			free+=int(coverage.get_pixel(x/4,y/4).r<0.5)
	var above := Rect2i(at*4,Vector2i(item.size.x,item.crown.rows)*4)
	for image in [stairs,smooth]: image.fill_rect(above,Color.BLACK)
	check(stairs.get_data()==smooth.get_data(),"nothing below or beside his helmet's top changes: "+item.name)
	check(changed>60 and helmet==0 and free==0,"only the corners of the stairs change: %s (%d places, %d in his helmet, %d in the scenery)"%[item.name,changed,helmet,free])
	check(hidden==0,"scenery that he hides never shows: %s (%d places)"%[item.name,hidden])
	samples.append({"label":"crown-"+item.name,"changed_pixels":changed})
	portraits.clear()

func run() -> void:
	var root_path := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var args := OS.get_cmdline_user_args()
	var native := "--native" in args
	var output := root_path.path_join("artifacts/pc-portrait-test")
	if "--output" in args: output=arg_value(args,"--output")
	if output.is_empty(): finish(); return
	if native: check(DirAccess.make_dir_recursive_absolute(output)==OK,"output directory")
	view=SubViewport.new()
	view.size=Vector2i(1280,800)
	view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	background=TextureRect.new()
	background.size=view.size
	background.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	background.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	view.add_child(background)
	portraits=Portraits.new()
	portraits.size=view.size
	view.add_child(portraits)
	check(portraits.load_sources(root_path),"original samples and four Genesis portraits loaded")
	if portraits.templates.size()!=4:
		finish()
		return
	check(portraits.texture_filter==CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS,"minified faces sample their mip chain")
	for item in portraits.templates:
		check(item.texture.get_image().has_mipmaps() and item.texture.get_size()==Vector2(1254,1254),"full-size face carries mipmaps: "+item.name)
		check_crown(item)
	var source := Image.create_empty(320,200,false,Image.FORMAT_RGB8)
	var ui := Image.create_empty(320,200,false,Image.FORMAT_L8)
	ui.fill(Color.WHITE)
	var at := Vector2i(37,59)
	for id in 4:
		source.fill(Color8(85,85,85))
		var item: Dictionary = portraits.templates[id]
		paint(source,item,at)
		portraits.set_frame(source,ui,{})
		check(portraits.active.get("id")==id,"first complete face precedes caption: "+str(id))
		portraits.set_frame(source,ui,packet(id,at))
		check(portraits.active.get("id")==id,"complete source portrait accepted: "+str(id))
		if native: await verify_native(source,"synthetic-"+item.name,output)
		var p: Vector2i = at+item.points[0].at
		var saved := source.get_pixelv(p)
		source.set_pixelv(p,Color.MAGENTA)
		portraits.set_frame(source,ui,packet(id,at))
		check(portraits.active.is_empty(),"partial/overwritten portrait rejected")
		source.set_pixelv(p,saved)
		ui.set_pixelv(p,Color.BLACK)
		portraits.set_frame(source,ui,packet(id,at))
		check(portraits.active.is_empty(),"non-UI portrait pixel rejected")
		ui.fill(Color.WHITE)
		portraits.set_frame(source,ui,packet((id+1)%4,at))
		check(portraits.active.get("id")==id,"speaker hint cannot override current source identity")
		portraits.set_frame(source,ui,packet(id,Vector2i(-100,-100)))
		check(portraits.active.get("id")==id,"text cannot move the source-defined portrait anchor")
		portraits.set_frame(source,ui,{})
		check(portraits.active.get("id")==id,"caption disappearance cannot remove a still-visible face")
		source.fill(Color8(85,85,85))
		portraits.set_frame(source,ui,packet(id,at))
		check(portraits.active.is_empty(),"source erasure clears portrait even while text remains")
	portraits.set_frame(source,ui,{})
	check(portraits.active.is_empty(),"empty current source clears stale portrait")
	if native:
		for id in 4: await verify_crown(id,at,output)
	var hint := packet(3,at)
	paint(source,portraits.templates[3],Vector2i(190,59))
	hint.text_runs.append(packet(3,Vector2i(190,59)).text_runs[0])
	portraits.set_frame(source,ui,hint)
	check(portraits.active.is_empty(),"text cannot authorize a face outside its original position")
	paint(source,portraits.templates[3],at)
	portraits.set_frame(source,ui,hint)
	check(portraits.active.get("at")==at,"only source-defined position is eligible")
	for invalid in [{"text_runs":null},{"text_runs":[null]},
		{"text_runs":[{"kind":"crew_primary","speaker":1.5,"rect":[46,112,60,6]}]},
		{"text_runs":[{"kind":"crew_primary","speaker":3,"rect":[46.5,112,60,6]}]}]:
		portraits.set_frame(source,ui,invalid)
		check(portraits.active.get("id")==3,"malformed unrelated text cannot delay the proven face")
	# Ambiguity still fails closed; pinned production templates are distinct.
	var original_template: Dictionary = portraits.templates[0]
	portraits.templates[0] = portraits.templates[3].duplicate(true)
	portraits.templates[0].id = 0
	portraits.set_frame(source,ui,{})
	check(portraits.active.is_empty(),"ambiguous source identities retain original")
	portraits.templates[0] = original_template
	for pair in [[null,ui],[source,null],
		[Image.create_empty(640,400,false,Image.FORMAT_RGB8),ui],
		[source,Image.create_empty(320,200,false,Image.FORMAT_RGB8)]]:
		portraits.set_frame(pair[0],pair[1],{})
		check(portraits.active.is_empty(),"invalid current image or provenance clears the face")
	# Exercise the real compositor lifecycle too; a menu, missing world or
	# invalid provenance must remove yesterday's face along with its frame.
	var tandem = preload("res://scripts/pc_tandem_frame.gd").new()
	root.add_child(tandem)
	check(tandem.load_genesis_art(root_path),"tandem Genesis assets loaded")
	var presentation := packet(3,at)
	presentation.draw_pass = {"camera":{"clip":[32,13,287,109]}}
	presentation.ui_overlay = {"width":320,"height":200,"mask_png":Marshalls.raw_to_base64(ui.save_png_to_buffer())}
	var world := ImageTexture.create_from_image(source.get_region(Rect2i(32,13,256,97)))
	check(tandem.set_frame(source,presentation,world),"tandem source accepted")
	check(tandem.portrait_art.active.get("id")==3,"tandem enables verified portrait")
	check(tandem.portrait_art.crown.visible,"tandem rounds the top of his helmet")
	check(not tandem.set_frame(source,{},null),"menu fallback accepted")
	check(tandem.portrait_art.active.is_empty() and not tandem.portrait_art.crown.visible,"menu fallback clears portrait")
	check(tandem.set_frame(source,presentation,world),"portrait restored after fallback")
	check(not tandem.set_frame(source,presentation,null),"missing world rejected")
	check(tandem.portrait_art.active.is_empty(),"missing world clears portrait")
	tandem.queue_free()
	if native:
		var fixture := root_path.path_join("artifacts/pc-live-type-crew-02/report.json")
		if "--fixture" in args: fixture=arg_value(args,"--fixture")
		check(FileAccess.file_exists(fixture),"recorded fixture exists")
		if FileAccess.file_exists(fixture): await recorded(fixture,output)
	check(not portraits.load_sources(root_path.path_join("artifacts/missing-portrait-assets")),"missing original/art set rejected")
	check(portraits.templates.is_empty() and portraits.active.is_empty(),"failed asset load clears stale state")
	if native:
		var file := FileAccess.open(output.path_join("report.json"),FileAccess.WRITE)
		file.store_string(JSON.stringify({"checks":checks,"errors":errors,"samples":samples},"  "))
	finish()

func recorded(path: String, output: String) -> void:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(data is Dictionary and data.get("ui_presentations") is Array,"supported recorded fixture")
	if not data is Dictionary or not data.get("ui_presentations") is Array: return
	var visible := 0
	for entry in data.ui_presentations:
		var source := Image.load_from_file(path.get_base_dir().path_join(entry.image))
		var ui := Image.load_from_file(path.get_base_dir().path_join(entry.mask))
		var presentation = entry.get("presentation")
		if not presentation is Dictionary:
			var frames = data.get("presentations")
			var index := int(entry.get("frame_index",-1))
			check(frames is Array and index>=0 and index<frames.size(),"recorded presentation is present")
			if not frames is Array or index<0 or index>=frames.size(): continue
			presentation = frames[index]
		portraits.set_frame(source,ui,presentation)
		if entry.has("expected_portrait"):
			check(portraits.active.get("id",-1)==int(entry.expected_portrait),"exact recorded portrait lifecycle: "+entry.stage)
		if not portraits.active.is_empty(): visible+=1
		await verify_native(source,"recorded-"+entry.stage,output)
	check(visible>0,"real original portraits visibly restored")

func finish() -> void:
	for error in errors: printerr("FAIL: "+error)
	print("PC_PORTRAIT_ART: %d checks, %d errors"%[checks,errors.size()])
	quit(0 if errors.is_empty() else 1)
