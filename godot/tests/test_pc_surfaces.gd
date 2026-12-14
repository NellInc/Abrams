extends SceneTree
const DrawPass = preload("res://scripts/pc_draw_pass.gd")
const Geometry = preload("res://scripts/pc_surface_geometry.gd")
const PcCamera = preload("res://scripts/pc_camera.gd")
var failures: Array[String] = []
const PALETTE = ["000000","0000aa","00aa00","00aaaa","aa0000","aa00aa","aa5500","aaaaaa",
	"555555","5555ff","55ff55","55ffff","ff5555","ff55ff","ffff55","ffffff"]
var frame := {"clip": [32,13,287,109], "center": [159,61], "near_raw": 16, "focal_pixels": 128,
	"matrix_q14_columns": [16384,0,0,0,16384,0,0,0,16384], "world_position_raw": [0,0,0]}
var view: Node3D
var viewport: SubViewport

func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)

func quad(x: float, y: float, w: float, h: float, depth: float, material: int) -> Dictionary:
	var points: Array = []
	for p in [Vector2(x,y), Vector2(x+w,y), Vector2(x+w,y+h), Vector2(x,y+h)]:
		points.append(Geometry.unproject(p, depth, frame))
	return {"camera_vertices": points, "colors": [material, material], "fill_mode": 1}

func fixture(polygons: Array) -> Dictionary:
	var palette: Array = []
	for hex in PALETTE:
		var c := Color(hex)
		palette.append([roundi(c.r * 255), roundi(c.g * 255), roundi(c.b * 255)])
	var materials: Array = []
	for i in 32: materials.append([i % 16, i % 16])
	materials[17] = [0x0700, 0x0007]
	return {"camera": frame, "palette_rgb": palette, "materials": materials,
		"background": {"kind": "solid", "color": 0}, "objects": [{"static_path": 1, "polygons": polygons}]}

func color_check(im: Image, x: int, y: int, index: int, context: String) -> void:
	var actual := im.get_pixel((x - 32) * 4 + 2, (y - 13) * 4 + 2)
	check(actual.to_rgba32() == Color(PALETTE[index]).to_rgba32(), "%s pixel %d,%d actual=%s expected=%s" % [context,x,y,actual.to_html(),PALETTE[index]])

func _initialize() -> void:
	# A runtime script error aborts _run before quit(); fail instead of idling.
	create_timer(600.0).timeout.connect(func(): printerr("FAIL: PC_SURFACES deadline"); quit(1))
	_run.call_deferred()

func _check_signed_shader_math() -> void:
	# Sample the actual shared shader on both sides of the origin and on-axis.
	var probe := SubViewport.new()
	probe.size = Vector2i(10,4)
	probe.disable_3d = true
	probe.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var strip := ColorRect.new()
	strip.size = Vector2(probe.size)
	var shader := Shader.new()
	shader.code = """shader_type canvas_item;
#include "res://scripts/pc_shader_math.gdshaderinc"
void fragment() {
    float d=floor(UV.x*5.0)-2.0;
    COLOR=vec4(pc_gaussian(d),0.5+pc_atan2(d,0.0)/PI,0.5+pc_atan2(d,1.0)/PI,1.0);
}"""
	var material := ShaderMaterial.new()
	material.shader = shader
	strip.material = material
	probe.add_child(strip)
	root.add_child(probe)
	await process_frame
	await RenderingServer.frame_post_draw
	var image := probe.get_texture().get_image()
	for i in 5:
		var d := float(i-2)
		var pixel := image.get_pixel(2*i+1,2)
		check(absf(pixel.r-exp(-d*d))<0.005 and absf(pixel.g-(0.5+signf(d)*0.5))<0.005 and
			absf(pixel.b-(0.5+atan(d)/PI))<0.005, "signed falloff and polar axis at %s: %s" % [d,pixel])
	probe.free()

func _run() -> void:
	var clipped := Geometry.near_clip([[-64,8,0],[64,32,0],[0,32,64]], 16.0)
	check(clipped.size() == 4, "near plane must insert two intersections")
	for point: Array in clipped: check(point[1] >= 16, "vertex behind near plane")
	check(Geometry.triangle_vertices([[-64,8,0],[64,8,0],[0,8,64]], frame).is_empty(), "hidden polygon survived")
	check(Geometry.line_vertices([-64,128,0],[64,128,0],frame).size() == 6, "screen-width line needs two triangles")
	# The clipped end is a quarter of the way up this beam, even if authored
	# top first. The finish cannot move the six original display vertices.
	for reverse in [false,true]:
		var a:=[-16,8,0];var b:=[20,40,12]
		var from_point:=b if reverse else a
		var to_point:=a if reverse else b
		var plain:=Geometry.line_vertices(from_point,to_point,frame)
		var steel:=Geometry.line_vertices(from_point,to_point,frame,Vector2(1,0) if reverse else Vector2(0,1))
		check(plain.size()==6 and steel.size()==6,"clipped steel ribbon")
		for i in steel.size():
			check(plain[i].size()==3 and steel[i].slice(0,3)==plain[i],"bridge paint cannot expand coverage")
			check(is_equal_approx(steel[i][3],0.25 if steel[i][1]==16.0 else 1.0),"no false collar on near plane")
			check(steel[i][4]==[0,1,1,0,1,0][i],"consistent cross-section across both triangles")
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(1024,388)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	PcCamera.apply(camera, frame, Vector3.ZERO)
	camera.make_current()
	view = DrawPass.new()
	view.solid_enabled = true
	camera.add_child(view)
	var stripes: Array = []
	for i in 16: stripes.append(quad(32 + i * 16, 13, 16, 97, 1024, i))
	view.apply_pass(fixture(stripes))
	check(view.mesh_node.mesh != null and view.polygon_count == 16, "solid polygon stream missing")
	check(view.mesh_node.mesh != null and view.mesh_node.mesh.surface_get_array_len(0) == 102, "one background and sixteen ordered quads")
	check(view.render_warnings.is_empty(), "unexpected surface warning")
	if "--native" in OS.get_cmdline_user_args():
		await _check_signed_shader_math()
		await process_frame
		await RenderingServer.frame_post_draw
		var im := viewport.get_texture().get_image()
		for i in 16: color_check(im, 40 + i * 16, 40, i, "palette")
		var args := OS.get_cmdline_user_args()
		var path := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir().path_join("artifacts/pc-surface-palette-01.png")
		if "--output" in args and args.find("--output")+1<args.size():
			DirAccess.make_dir_recursive_absolute(args[args.find("--output")+1])
			path = args[args.find("--output")+1].path_join("pc-surface-palette-01.png")
		im.save_png(path)
		view.apply_pass(fixture([quad(32,13,256,97,1024,17)]))
		await process_frame
		await RenderingServer.frame_post_draw
		im = viewport.get_texture().get_image()
		for y in range(13,21):
			for x in range(32,40): color_check(im,x,y,0 if (x+y)%2 == 0 else 7,"dither")
		view.apply_pass(fixture([quad(32,13,256,97,128,4),quad(32,13,256,97,1024,2)]))
		await process_frame
		await RenderingServer.frame_post_draw
		color_check(viewport.get_texture().get_image(),159,61,2,"later far face must cover earlier near face")
		view.apply_pass(fixture([quad(32,13,256,97,1024,2),quad(32,13,256,97,128,4)]))
		await process_frame
		await RenderingServer.frame_post_draw
		color_check(viewport.get_texture().get_image(),159,61,4,"reversed painter order")
		var horizon := fixture([])
		horizon.background = {"kind":"horizon", "line":[[32,61],[287,61]], "colors":[11,2]}
		view.apply_pass(horizon)
		await process_frame
		await RenderingServer.frame_post_draw
		im = viewport.get_texture().get_image()
		color_check(im,159,60,11,"sky")
		color_check(im,159,61,2,"ground")
	view.apply_pass({"objects": []})
	check(view.mesh_node.mesh == null, "unavailable pass must clear surfaces")
	for failure in failures: printerr("FAIL: " + failure)
	print("PC_SURFACES: %s; native=%s" % ["PASS" if failures.is_empty() else "FAIL", "--native" in OS.get_cmdline_user_args()])
	quit(0 if failures.is_empty() else 1)
