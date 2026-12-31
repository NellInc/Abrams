extends SceneTree
const Frontend = preload("res://scripts/pc_frontend_art.gd")
const MipReference = preload("res://tests/pc_mip_reference.gd")
var errors: Array[String] = []
var checks := 0
var view: SubViewport
var original: TextureRect
var art: TextureRect
var samples: Array[Dictionary] = []
var native := false
var output: String
var outlines = preload("res://tests/pc_outline_oracle.gd").new()

class PortraitProbe extends RefCounted:
	var requests: Array = []
	func prepare(ids: Array) -> void:
		requests.append(ids)

func check_office_preparation() -> void:
	var panel := Frontend.new()
	var probe := PortraitProbe.new()
	panel.vance = probe
	panel.motion_enabled = true
	var image := Image.create_empty(320,200,false,Image.FORMAT_RGB8)
	panel.set_frame(image,{"name":"SIM"})
	check(probe.requests.is_empty(),"direct SIM entry skips office texture preparation")
	for program in ["START","BRIEF","END"]:
		var before := probe.requests.size()
		panel.set_frame(image,{"name":program})
		check(probe.requests.size()==before+1 and "wilson:classic:0" in probe.requests.back(),"prepare office portraits in "+program)
		panel.set_frame(image,{"name":"SIM"})
		check(probe.requests.size()==before+1,"SIM does not advance background office uploads after "+program)
	panel.free()

func check(ok: bool, reason: String) -> void:
	checks+=1
	if not ok and errors.size()<20: errors.append(reason)

func _initialize() -> void: run.call_deferred()

func bilinear(image: Image, uv: Vector2) -> Color:
	var p := uv*Vector2(image.get_size())-Vector2(0.5,0.5)
	var a := Vector2i(floori(p.x),floori(p.y))
	var f := p-Vector2(a)
	var bounds := image.get_size()-Vector2i.ONE
	var c00 := image.get_pixelv(a.clamp(Vector2i.ZERO,bounds))
	var c10 := image.get_pixelv((a+Vector2i.RIGHT).clamp(Vector2i.ZERO,bounds))
	var c01 := image.get_pixelv((a+Vector2i.DOWN).clamp(Vector2i.ZERO,bounds))
	var c11 := image.get_pixelv((a+Vector2i.ONE).clamp(Vector2i.ZERO,bounds))
	return c00.lerp(c10,f.x).lerp(c01.lerp(c11,f.x),f.y)

func render(source: Image, label: String) -> void:
	original.texture = ImageTexture.create_from_image(source)
	await process_frame
	RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	var image := view.get_texture().get_image()
	var height := int(art.active.get("height",0))
	var map_frame: bool = art.active.get("scene","")=="map_frame"
	var title_plate: bool = art.active.get("scene","")=="mission_title"
	if map_frame:
		check(art.map_art.active.get("content_preserved")==[10,10,300,166],"source-verified map content bounds")
	var changed := 0
	for y in 800:
		for x in 1280:
			var same := image.get_pixel(x,y).to_rgba32()==source.get_pixel(x/4,y/4).to_rgba32()
			var text_run: Dictionary = {}
			for run in art.typography.runs:
				if run.rect.has_point(Vector2(x/4,y/4)): text_run=run; break
			if not text_run.is_empty(): check(outlines.matches(image.get_pixel(x,y),text_run,Vector2(x+0.5,y+0.5)/4,Vector2(4,4)),"outline office letterform: "+label)
			elif map_frame:
				# END can legitimately select the remastered FRAME surround.
				# Its protected contents still require exact original pixels.
				if Rect2i(10,10,300,166).has_point(Vector2i(x/4,y/4)):
					check(same,"protected map contents changed: "+label)
				elif not same: changed+=1
			elif title_plate and art.panels.GUARDS.any(func(r): return Rect2i(r[0],r[1],r[2],r[3]).has_point(Vector2i(x/4,y/4))):
				# The BRIEF title plate redraws only its hash-verified guard chrome.
				if not same: changed+=1
			elif y>=height*4: check(same,"protected original text/fallback changed: "+label)
			elif not same: changed+=1
	if map_frame: check(changed>1000,"source-verified FRAME surround visibly remastered")
	if title_plate: check(changed>1000,"source-verified title plate visibly remastered: "+label)
	if height>0:
		check(changed>100000,"restored office visibly drawn: "+label)
		var office: Image = art.material.get_shader_parameter("office").get_image()
		var face: Image = art.portraits[art.active.pose].get_image()
		var rect: Array = art.catalog.templates[art.active.pose].portrait_rect
		# Wilson is premultiplied and mipmapped: composite every candidate level.
		check(face.has_mipmaps() and face.get_format()==Image.FORMAT_RGBA8,"premultiplied mipmapped Wilson: "+label)
		var minified: float=maxf(face.get_width()/(float(rect[2])*4.0),face.get_height()/(float(rect[3])*4.0))
		var levels := {}
		for y in range(0,height*4,31):
			for x in range(0,1280,29):
				var p := (Vector2(x,y)+Vector2(0.5,0.5))/4
				var under := bilinear(office,p/Vector2(320,200))
				var candidates: Array[Color]=[under]
				var q := (p-Vector2(rect[0],rect[1]))/Vector2(rect[2],rect[3])
				if q.x>=0 and q.y>=0 and q.x<1 and q.y<1:
					candidates.clear()
					for fg in MipReference.samples(face,q,minified,levels):
						candidates.append(Color(under.r*(1.0-fg.a)+fg.r,under.g*(1.0-fg.a)+fg.g,under.b*(1.0-fg.a)+fg.b))
				check(MipReference.inside(image.get_pixel(x,y),candidates,3.0/255),"wrong Genesis donor/alpha/filter: "+label)
	check(image.save_png(output.path_join(label+".png"))==OK,"save native frame: "+label)
	samples.append({"label":label,"active":art.active.duplicate(),"changed_pixels":changed,
		"text":art.typography.runs.map(func(r):return r.text)})

func run() -> void:
	check_office_preparation()
	var root_path := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	outlines.load_sources(root_path)
	var args := OS.get_cmdline_user_args()
	native = "--native" in args
	output = root_path.path_join("artifacts/pc-frontend-native")
	var fixture := root_path.path_join("artifacts/pc-live-type-lifecycle-01/report.json")
	for flag in ["--output","--fixture"]:
		if flag in args:
			var at := args.find(flag)+1
			if at>=args.size(): check(false,"missing argument: "+flag); finish(); return
			if flag=="--output": output=args[at]
			else: fixture=args[at]
	if native: check(DirAccess.make_dir_recursive_absolute(output)==OK,"native output directory")
	view=SubViewport.new()
	view.size=Vector2i(1280,800)
	view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	original=TextureRect.new()
	original.size=view.size
	original.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	original.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	view.add_child(original)
	art=Frontend.new()
	art.text_enabled = "--text" in args
	art.size=view.size
	view.add_child(art)
	check(art.load_sources(root_path),"pinned original templates and Genesis art loaded")
	for face in art.portraits:
		# Premultiplied: no channel can exceed its own coverage.
		var image: Image=face.get_image()
		var premultiplied: bool=image.get_format()==Image.FORMAT_RGBA8 and image.has_mipmaps()
		for at in [Vector2i(0,0),image.get_size()/2,image.get_size()/3,image.get_size()*2/3]:
			var c:=image.get_pixelv(at)
			premultiplied=premultiplied and c.r<=c.a+0.5/255 and c.g<=c.a+0.5/255 and c.b<=c.a+0.5/255
		check(premultiplied,"Wilson portrait premultiplied with mipmaps")
	check(FileAccess.file_exists(fixture),"fixture exists")
	if art.catalog.is_empty() or not FileAccess.file_exists(fixture): finish(); return
	var data = JSON.parse_string(FileAccess.get_file_as_string(fixture))
	check(data is Dictionary and data.get("samples") is Array,"fixture samples available")
	if not data is Dictionary or not data.get("samples") is Array: finish(); return
	var coverage := {0:0,1:0,2:0}
	for entry in data.samples:
		var source := Image.load_from_file(fixture.get_base_dir().path_join(entry.image))
		check(source!=null and source.get_size()==Vector2i(320,200),"source image available")
		if source==null or source.get_size()!=Vector2i(320,200): continue
		var program: Dictionary = entry.program if entry.get("program") is Dictionary else {}
		var enabled: bool = art.set_frame(source,program)
		if enabled and art.active.get("scene")=="office": coverage[art.active.pose]+=1
		if entry.label in ["boot-15","boot-17","boot-19","debrief"]: check(enabled,"observed office must restore: "+entry.label)
		if program.get("name") not in ["BRIEF","END"]:
			var scene: String=art.active.get("scene","")
			check(not enabled or (program.get("name")=="START" and scene in ["intro","information","map_frame","splash_aftermath"]),"non-office program only permits source-verified START families")
			if enabled:
				var binding: Dictionary={"intro":art.intro_art.active,"information":art.information_art.active,
					"map_frame":art.map_art.active,"splash_aftermath":art.splash_aftermath_art.active}
				check(not binding.get(scene,{}).is_empty(),"selected START child has its own current source proof")
				check(not art.active.has("pose"),"START restoration never retains an office pose")
		if native and program.get("name") in ["BRIEF","END"]: await render(source,entry.label)
		if entry.label=="boot-17":
			var changed := source.duplicate()
			changed.set_pixel(20,50,Color.MAGENTA)
			check(not art.set_frame(changed,program),"one changed office pixel rejects replacement")
			if native: await render(changed,"negative-overwrite")
			changed=source.duplicate()
			changed.set_pixel(20,180,Color.GREEN)
			check(art.set_frame(changed,program),"dialogue contents remain independent")
			if native: await render(changed,"negative-dialogue-retained")
			changed=source.duplicate()
			changed.set_pixel(0,167,Color.BLACK)
			check(not art.set_frame(changed,program),"partial dialogue border rejected")
			check(not art.set_frame(source,{"name":"SIM"}),"identical pixels in wrong program rejected")
			check(not art.visible and art.active.is_empty(),"fallback hides stale office")
		if entry.label=="boot-19":
			art.typography.set_office_dialogue(source,167)
			check(art.typography.runs.size()==3,"three fully displayed source dialogue lines decode")
			var words: Array = art.typography.runs.map(func(r):return r.text.strip_edges())
			check('"If we\'re gonna go down, lets do it' in words,"original dialogue words preserved exactly")
			check(art._wilson_visible_dialogue()=='"If we\'re gonna go down, lets do it right!  Go out there and kick some major butt!"',"his words are read from the top line down")
			var changed := source.duplicate()
			changed.set_pixel(8,169,Color.MAGENTA)
			art.typography.set_office_dialogue(changed,167)
			check(art.typography.runs.size()==2,"one non-glyph pixel retains its whole original line")
			check(art.typography.runs.all(func(r):return r.rect.position.y!=169),"uncertain first line is not guessed")
			art.typography.clear_runs()
	for id in coverage: check(coverage[id]>0,"real source pose coverage: "+str(id))
	# The compositor must hide a previous frontend before a SIM/menu update.
	var tandem = preload("res://scripts/pc_tandem_frame.gd").new()
	root.add_child(tandem)
	tandem.frontend_art.visible=true
	tandem.frontend_art.active={"name":"test"}
	tandem.set_frame(Image.create_empty(320,200,false,Image.FORMAT_RGB8),{},null)
	check(not tandem.frontend_art.visible and tandem.frontend_art.active.is_empty(),"tandem clears stale frontend")
	tandem.queue_free()
	# Outline text needs only the pinned GAME fonts: a missing Wilson supplement
	# disables the office but never information-page typography.
	# A per-run root, never the shared player profile: links always point at
	# this checkout and are removed afterwards.
	var partial:=OS.get_temp_dir().path_join("abrams-frontend-partial-%d"%OS.get_process_id())
	remove_partial_root(partial)
	check(not DirAccess.dir_exists_absolute(partial) and DirAccess.make_dir_recursive_absolute(partial.path_join("local-art"))==OK,"fresh partial asset root: "+partial)
	var links:=DirAccess.open(partial)
	check(links!=null,"partial asset root opens")
	if links!=null:
		var targets:=[["GAME","GAME"]]
		for folder in DirAccess.get_directories_at(root_path.path_join("local-art")):
			if folder!="pc-wilson-completion-v1": targets.append(["local-art/"+folder,"local-art/"+folder])
		for item in targets:
			check(links.create_link(root_path.path_join(item[0]),partial.path_join(item[1]))==OK,"partial root link: "+item[1])
	var fresh=Frontend.new() # No fonts retained from the complete load above.
	fresh.text_enabled=true
	check(not fresh.load_sources(partial) and fresh.catalog.is_empty(),"missing Wilson supplement disables office art")
	check(fresh.typography.fonts.size()==4,"office failure keeps verified outline fonts")
	var info_path:=root_path.path_join("artifacts/pc-information-baseline-02/report.json")
	if FileAccess.file_exists(info_path):
		var info:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(info_path))
		var heat:Dictionary=info.samples.filter(func(e):return e.label=="heat")[0]
		check(fresh.set_frame(Image.load_from_file(info_path.get_base_dir().path_join(heat.image)),heat.program) and fresh.active.get("scene")=="information","information art independent of office")
		check(not fresh.typography.runs.is_empty(),"information outline text independent of office")
	fresh.free()
	check(remove_partial_root(partial),"partial asset root removed")
	# START/ANIM replay marker survives the text-only presentation, and a
	# nonbinary UI mask rejects both the replay and the menu typography.
	var menu_path:=root_path.path_join("artifacts/pc-menu-text-trace-04/report.json")
	if FileAccess.file_exists(menu_path):
		var menus:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(menu_path))
		var prompt:Dictionary=menus.samples.filter(func(e):return e.label=="joystick")[0]
		var menu:=Image.load_from_file(menu_path.get_base_dir().path_join(prompt.image))
		var replay:Dictionary=prompt.presentation.duplicate(true)
		replay.draw_pass={"frontend_scene":"START/ANIM"}
		var text_was: bool=art.text_enabled
		art.text_enabled=true
		check(art.set_frame(menu,prompt.program,replay,true) and art.active.get("scene")=="text","paired START menu shows original typography")
		check(art.active.get("preview")=="Original START/ANIM draw, high-resolution replay","visible text keeps START/ANIM replay marker")
		var ui_bits:=Image.new()
		ui_bits.load_png_from_buffer(Marshalls.base64_to_raw(replay.ui_overlay.mask_png))
		ui_bits.set_pixel(0,0,Color8(128,128,128))
		replay.ui_overlay.mask_png=Marshalls.raw_to_base64(ui_bits.save_png_to_buffer())
		check(not art.set_frame(menu,prompt.program,replay,true) and art.flow_typography.runs.is_empty() and not art.material.get_shader_parameter("scene_enabled"),"nonbinary UI mask rejects menu typography and replay")
		art.text_enabled=text_was
	check(not art.load_sources(root_path.path_join("artifacts/missing-frontends")),"missing assets rejected")
	check(art.catalog.is_empty() and not art.visible,"failed load clears old art")
	if native:
		var file := FileAccess.open(output.path_join("report.json"),FileAccess.WRITE)
		file.store_string(JSON.stringify({"checks":checks,"errors":errors,"coverage":coverage,
			"fixture":fixture,"fixture_sha256":FileAccess.get_sha256(fixture),"samples":samples},"  "))
	finish()

# Removes only symbolic links and the empty folders this test made; it never
# recurses through a link into GAME/ or local-art/.
func remove_partial_root(partial: String) -> bool:
	if not DirAccess.dir_exists_absolute(partial): return true
	var top:=DirAccess.open(partial)
	if top==null: return false
	for name in ["GAME"]+Array(DirAccess.get_directories_at(partial.path_join("local-art"))).map(func(n):return "local-art/"+n):
		if top.is_link(name): top.remove(name)
	for name in ["local-art",""]:
		var path:=partial.path_join(name) if not name.is_empty() else partial
		if DirAccess.dir_exists_absolute(path) and DirAccess.get_directories_at(path).is_empty() and DirAccess.get_files_at(path).is_empty(): DirAccess.remove_absolute(path)
	return not DirAccess.dir_exists_absolute(partial)

func finish() -> void:
	for error in errors: printerr("FAIL: "+error)
	print("PC_FRONTEND_ART: %d checks, %d errors"%[checks,errors.size()])
	quit(0 if errors.is_empty() else 1)
