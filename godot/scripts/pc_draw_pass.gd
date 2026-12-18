extends Node3D
## Camera-relative replay of observed original draw calls. Presentation only.
## Wire outlines do not establish filled-surface occlusion or material parity.
const SurfaceGeometry = preload("res://scripts/pc_surface_geometry.gd")
const SourceCommands = preload("res://scripts/pc_modern_source_commands.gd")
const ModernOwnership = preload("res://scripts/pc_modern_ownership.gd")
const ModernAssets = preload("res://scripts/pc_modern_assets.gd")
const SurfaceShader = preload("res://scripts/pc_surface.gdshader")
const Colour = preload("res://scripts/pc_colour.gd")
const TerrainStyle = preload("res://scripts/pc_terrain_style.gd")
const TacticalFoliage = preload("res://scripts/pc_tactical_foliage.gd")
const TacticalEffects = preload("res://scripts/pc_tactical_effects.gd")
const TacticalLight = preload("res://scripts/pc_tactical_light.gd")
const TacticalVehicleAssets = preload("res://scripts/pc_tactical_vehicle_assets.gd")
const TacticalVehicleView = preload("res://scripts/pc_tactical_vehicle_view.gd")
const MenuBridge = preload("res://scripts/pc_menu_bridge.gd")
const TacticalVehicleShader = preload("res://scripts/pc_tactical_vehicles.gdshader")
var tactical_effects = TacticalEffects.new()
var tactical_light = TacticalLight.new()
var tactical_foliage = TacticalFoliage.new()
var _foliage_pass: Dictionary = {}
var _foliage_mapping: Dictionary = {}
var _effects_inputs: Dictionary = {}
# Per-object running-gear anchors of the current pass (null where none), built
# once from one pass-wide actor index and shared by the mesh key and mapping.
var _motion_anchors: Array = []
var _pass_actors: Dictionary = {}
var profile_builds := false
var last_apply_timings_usec: Dictionary = {}
var mesh_build_count := 0
var mesh_reuse_count := 0
# Only the source-paired Play viewport opts in. River animation refreshes pixels
# separately, retaining the source mesh, ownership mask and composition inputs.
var retain_render_target := false
var water_phase := 0.0
var _river_present := false
var _river_visible := false
var _cached_pass: Dictionary = {}
var _cached_config: Array = []
# Impact sprites a kill blast replaced in the cached mesh (see blast_sprites).
var _blast_built: Dictionary = {}
var _cached_warnings: Array[String] = []
# Held until a build completes: a runtime error mid-build leaves it in place,
# so the compositor shows original pixels instead of a partial or stale world.
const REPLAY_INCOMPLETE := "replay did not complete"
# Sustained camera motion misses every frame, so its full deep snapshot is never
# consulted. After this many consecutive camera-changing misses only the cheap
# camera/object-count pre-key is kept; the first unchanged camera snapshots
# again. A hit still always requires full equality with an independent copy.
const MOTION_SNAPSHOT_SKIP := 4
var _previous_prekey: Array = []
var _motion_misses := 0
var solid_enabled := false:
	set(value):
		if solid_enabled!=value: clear_mesh_cache()
		solid_enabled=value
var modern_enabled := false:
	set(value):
		if modern_enabled!=value: clear_mesh_cache()
		modern_enabled=value
var tactical_landscape := false:
	set(value):
		var was: bool = tactical_landscape
		if was!=value:clear_mesh_cache()
		tactical_landscape=value
		# Choosing Tactical decodes the conifer atlas once, at the mode switch (which
		# already rebuilds the mesh), never mid-pass and never in Modern.
		if value and modern_assets!=null and modern_assets.ready:modern_assets.ensure_tactical_trees()
		if not value and tactical_vehicle_view!=null:tactical_vehicle_view.clear()
		if not value and menu_bridge!=null:menu_bridge.hide()
		# Its source classes enter the ownership mesh, so only a rebuild adds it.
		if not value and tactical_light!=null:tactical_light.clear()
		if value and _modern_active:
			if not was:
				# The light itself needs a rebuild; until then footprints stay upright.
				tactical_foliage.material.set_shader_parameter("sun_footprint",tactical_light.active)
				tactical_foliage.prepare(_foliage_pass,_foliage_mapping,ownership.get_texture(),_blast_built)
				tactical_effects.prepare(_foliage_pass,_foliage_mapping,ownership.get_texture(),modern_assets,effect_art,[],_pass_actors,_blast_built)
				_effects_inputs={"rows":TacticalEffects.inputs(_foliage_pass,_pass_actors).duplicate(true)}
		elif not value or not was:
			# An immersed Tactical pass has no daylight meshes. Reasserting
			# Tactical must keep its cached billows until the next source tick.
			tactical_foliage.clear()
			tactical_effects.clear()
			tactical_effects.air.reset()
		# Switching reuses the paired source data, never requests a guest tick.
		if mesh_node!=null and mesh_node.mesh!=null and mesh_node.mesh.get_surface_count()>0:
			var active: Material=mesh_node.mesh.surface_get_material(0)
			if active is ShaderMaterial:
				active.set_shader_parameter("tactical_landscape",_modern_active and value)
				refresh_surface_shader(active)
				if retain_render_target and get_viewport() is SubViewport:
					get_viewport().render_target_update_mode=SubViewport.UPDATE_ONCE
# Tactical screen-space light (pc_tactical_light.gd). Only the Play viewer opts
# in, so standalone renderer tests keep their preceding Tactical pixels.
var screen_light_enabled := false:
	set(value):
		if screen_light_enabled!=value: clear_mesh_cache()
		screen_light_enabled=value
		if not value:
			if tactical_light!=null: tactical_light.clear()
			if tactical_foliage!=null and tactical_foliage.material!=null:
				tactical_foliage.material.set_shader_parameter("sun_footprint",false)
			if retain_render_target and get_viewport() is SubViewport:
				get_viewport().render_target_update_mode=SubViewport.UPDATE_ONCE
var modern_assets = ModernAssets.new()
var tactical_vehicle_assets = TacticalVehicleAssets.new()
var tactical_vehicle_view = TacticalVehicleView.new()
var menu_bridge:MenuBridge
var tactical_material_textures: Dictionary = {}
var tactical_material_atlas: Texture2D
var modern_prewarmed := false
var modern_prewarm_rows:Array=[]
var source_surface_warm_attempted := false
var source_surface_prewarmed := false
var source_surface_warm_material:ShaderMaterial
var modern_status := "Modern assets unavailable"
var modern_polygon_count := 0
var modern_triangle_count := 0
var modern_tree_count := 0
var modern_running_gear_triangles := 0
var modern_fallback_polygon_count := 0
var source_round_count := 0
var modern_frame_status := "No paired Modern frame"
var ownership = ModernOwnership.new()
var _owner := 0
var _modern_active := false
## False when the original drew the current pass through its night, thermal,
## smoke or flash colour table (ModernAssets.daylight_table). Such a pass keeps
## the source polygons and their own colours.
var _daylight_table := true
## True when this pass painted the ownership mask: every refined pass, and every
## pass kept on source colours for its light state, whose audio beds still read it.
var ownership_painted := false
var _modern_shader: Shader
var _groundlight_shader: Shader
var presentation_palette: Array = []
var terrain_style: RefCounted
var effect_art: RefCounted
var vehicle_art: RefCounted
var vehicle_polygon_count := 0
var effect_art_ids: Array[int] = []
var _surface_vertices := PackedVector3Array()
var _surface_materials := PackedVector2Array()
var _effect_uvs := PackedVector2Array()
var _surface_vcount := 0
var terrain_active := false
var camera_basis_ready := false
var terrain_polygon_count := 0
var hill_polygon_count := 0
var _pattern_palette: Array = []
var _pattern_materials: Array = []
var _pattern_levels := -1
var _pattern_texture: Texture2D
var _mean_texture: Texture2D
var render_warnings: Array[String] = []
const DISPLAY_SCALE := 64.0
const INV_DISPLAY_SCALE := 1.0 / 64.0
# Verified extra terrain hill & plateau tiles in pinned GAME/SHAPE.TBL (9 high-mountain
# brown tiles + 23 green hill/plateau tiles; strictly Tactical-only so TerrainStyle.HILLS
# and all non-Tactical modes stay bit-for-bit unchanged).
const TACTICAL_EXTRA_HILLS := {
	74: [7585, {7603: 28, 7611: 19, 7619: 19}],
	75: [7717, {7731: 19}],
	76: [7786, {7800: 19}],
	77: [7855, {7869: 19}],
	78: [7924, {7938: 19}],
	79: [7993, {8009: 28, 8017: 19}],
	82: [8341, {8357: 17, 8364: 26}],
	83: [8438, {8454: 19, 8461: 28}],
	84: [8535, {8551: 19, 8558: 28}],
	85: [8632, {8648: 28, 8656: 19}],
	86: [8736, {8752: 28, 8760: 19}],
	87: [8840, {8856: 28, 8864: 19}],
	88: [8944, {8960: 28, 8968: 19}],
	89: [9048, {9062: 17}],
	90: [9124, {9140: 19, 9147: 28}],
	91: [9221, {9239: 28, 9247: 19, 9255: 19}],
	92: [9340, {9358: 28, 9366: 19, 9374: 19}],
	93: [9459, {9475: 28, 9483: 19}],
	94: [9563, {9577: 26}],
	95: [9632, {9650: 28, 9658: 19, 9666: 19}],
	97: [9896, {9912: 28, 9919: 19}],
	98: [9993, {10009: 28, 10016: 19}],
	99: [10090, {10106: 28, 10113: 19}],
	100: [10187, {10203: 28, 10210: 19}],
	101: [10284, {10304: 28, 10311: 19, 10319: 19, 10327: 19}],
	102: [10419, {10435: 28, 10443: 19}],
	104: [10681, {10695: 17}],
	105: [10750, {10764: 17}],
	106: [10819, {10833: 26}],
	107: [10888, {10902: 17}],
	109: [11333, {11347: 26}],
	110: [11402, {11416: 26}]}
const TACTICAL_EXTRA_VERTICAL := {
	7611: 9, 7619: 9, 8017: 8, 8364: 8, 8461: 8, 8558: 8, 8656: 9, 8760: 9,
	8864: 9, 8968: 9, 9147: 8, 9247: 9, 9255: 8, 9366: 9, 9374: 8, 9483: 9,
	9658: 8, 9666: 8, 9919: 8, 10016: 8, 10113: 8, 10210: 8, 10311: 8, 10319: 9,
	10327: 8, 10443: 8}

const TACTICAL_EXTRA_GRASS_SLOPES := {
	72: [7295, {7317: 8, 7325: 8, 7333: 8, 7341: 8, 7349: 8}],
	73: [7459, {7479: 8, 7486: 8, 7493: 8, 7500: 8}]}

static func _tactical_extra_hill_kind(object: Dictionary, polygon: Dictionary) -> int:
	if object.get("dynamic_instance", true) or not object.get("static_path", false): return 0
	var fill_mode: Variant = polygon.get("fill_mode", 0)
	var camera_vertices: Variant = polygon.get("camera_vertices", [])
	if not (fill_mode is int or fill_mode is float) or int(fill_mode) == 0 or not camera_vertices is Array or camera_vertices.size() < 3: return 0
	var raw_shape: Variant = object.get("shape_index", -1)
	var raw_primitive: Variant = polygon.get("primitive", -1)
	var colors: Variant = polygon.get("colors", [])
	if not (raw_shape is int or raw_shape is float) or not (raw_primitive is int or raw_primitive is float): return 0
	if not colors is Array or colors.size() != 2: return 0
	var shape: int = int(raw_shape)
	var raw_root: Variant = object.get("root", -1)
	if not (raw_root is int or raw_root is float): return 0
	var primitive: int = int(raw_primitive)
	if shape in TACTICAL_EXTRA_GRASS_SLOPES and int(raw_root) == TACTICAL_EXTRA_GRASS_SLOPES[shape][0]:
		var exp_g: int = TACTICAL_EXTRA_GRASS_SLOPES[shape][1].get(primitive, -1)
		if exp_g >= 0 and int(colors[0]) == exp_g and int(colors[1]) == exp_g: return 1
	if not shape in TACTICAL_EXTRA_HILLS: return 0
	if int(raw_root) != TACTICAL_EXTRA_HILLS[shape][0]: return 0
	var expected: int = TACTICAL_EXTRA_HILLS[shape][1].get(primitive, -1)
	if expected >= 0 and int(colors[0]) == expected and int(colors[1]) == expected:
		return TACTICAL_EXTRA_VERTICAL.get(primitive, 7)
	return 0
var mesh_node: MeshInstance3D
var polygon_count := 0
var dynamic_polygon_count := 0
var sprite_count := 0
var source_points: Array = []
var record_source_points := true
var _surface_mesh := ArrayMesh.new()
var _wireframe_mesh := ArrayMesh.new()
var _surface_material := ShaderMaterial.new()
var _wireframe_material := StandardMaterial3D.new()

func _init() -> void:
	_modern_shader = Shader.new()
	_modern_shader.code = SurfaceShader.code.replace("depth_test_disabled, depth_draw_never", "depth_draw_opaque").replace("void fragment() {", "void fragment() {\n    DEPTH = UV.y > 19.5 && UV.y < 21.5 ? FRAGCOORD.z : 0.0;\n    if (UV.y > 20.04 && UV.y < 20.08) DEPTH = 0.5 + min(UV2.x,1024.0)/4096.0;")
	_groundlight_shader=Shader.new()
	var groundlight_code:=_groundlight_source()
	if groundlight_code.is_empty():_groundlight_shader=null
	else:_groundlight_shader.code=groundlight_code.replace("depth_test_disabled, depth_draw_never", "depth_draw_opaque").replace("void fragment() {", "void fragment() {\n    DEPTH = UV.y > 19.5 && UV.y < 21.5 ? FRAGCOORD.z : 0.0;\n    if (UV.y > 20.04 && UV.y < 20.08) DEPTH = 0.5 + min(UV2.x,1024.0)/4096.0;")
	mesh_node = MeshInstance3D.new()
	add_child(mesh_node)
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wireframe_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_wireframe_material.albedo_color = Color("82a7a0")
	add_child(ownership)
	add_child(tactical_foliage)
	add_child(tactical_effects)
	tactical_effects.air.reparent(self,false)
	add_child(tactical_vehicle_view)
	add_child(tactical_light)


func _groundlight_source() -> String:
	# Extend the existing source template; no duplicate baseline shader to drift.
	var code:=SurfaceShader.code
	var edits:Dictionary={
		"#include \"res://scripts/pc_tactical_materials.gdshaderinc\"":"#include \"res://scripts/pc_tactical_materials.gdshaderinc\"\n#include \"res://scripts/pc_tactical_trees.gdshaderinc\"",
		"    } else if (UV.y > 20.5) {\n        vec4 tree = tactical_landscape ? textureGrad(modern_tree,UV2,tree_dx,tree_dy) : texture(modern_tree,UV2);":"    } else if (UV.y > 20.5 && tactical_tree_atlas_ready && tactical_landscape) {\n        vec4 tree_lit=tactical_tree_fragment(modern_tree,UV2,tree_dx,tree_dy,UV.x,tactical_normal,tactical_position_dx,tactical_position_dy,tactical_to_eye,camera_basis_ready && tactical_daylight_observed());\n        if (tree_lit.a < TACTICAL_TREE_CUTOFF) discard;\n        ALBEDO=OUTPUT_IS_SRGB ? tree_lit.rgb : pow(tree_lit.rgb,vec3(2.2));\n    } else if (UV.y > 20.5) {\n        vec4 tree = tactical_landscape ? textureGrad(modern_tree,UV2,tree_dx,tree_dy) : texture(modern_tree,UV2);",
		"#include \"res://scripts/pc_tactical_effect_finish.gdshaderinc\"":"#include \"res://scripts/pc_tactical_effect_finish.gdshaderinc\"\n#include \"res://scripts/pc_tactical_polish.gdshaderinc\"",
		"                    crown=tactical_crown(tree.rgb,UV2,UV.x);":"                    crown=tactical_polish_crown(tactical_crown(tree.rgb,UV2,UV.x),UV2,UV.x,bark_footprint);",
		"    return mix(colour,lit,cloud*0.40);":"    if(coherent)return tactical_polish_sky_clouds(colour,lit,world_direction,height,p,shape,cloud);\n    return mix(colour,lit,cloud*0.40);",
		"vec3 horizon_vegetation(vec3 colour, vec3 direction, float elevation, vec4 footprint) {":"vec3 horizon_vegetation(vec3 colour, vec3 direction, float elevation, vec4 footprint) {\n    if(modern_environment_polish && modern_surface_variation)return tactical_polish_horizon_vegetation(colour,direction,elevation,footprint,modern_tree);",
		"            ALBEDO=OUTPUT_IS_SRGB ? bark : pow(bark,vec3(2.2));":"            if(modern_environment_polish && modern_surface_variation && tactical_daylight_observed())bark=tactical_polish_collar(bark,UV2,bark_footprint);\n            ALBEDO=OUTPUT_IS_SRGB ? bark : pow(bark,vec3(2.2));",
		"        ALBEDO*=OUTPUT_IS_SRGB ? tint : pow(tint,vec3(2.2));":"        ALBEDO*=OUTPUT_IS_SRGB ? tint : pow(tint,vec3(2.2));\n        ALBEDO=tactical_polish_finish_colour(ALBEDO,tactical_normal,family,finish_sample.x,realism_dx,realism_dy,tactical_position_dx,tactical_position_dy,length(realism_local),tactical_eye_pixel,tactical_realism_ready && realism_usable && finish_sampled);",
		"        finish_sample=realism_sample(realism_uv,realism_dx,realism_dy,family,length(realism_local));\n        finish_sampled=true;\n        finish_normal=tactical_relief_normal":"        finish_sample=tactical_finish_grain_sample(realism_uv,realism_dx,realism_dy,family,length(realism_local));\n        finish_sampled=true;\n        finish_normal=tactical_relief_normal",
		"vec3 tactical_textured_finish_light(vec3 base,vec3 normal,vec3 eye,float legacy_sheen,float family,float distance,float eye_pixel,float texture_gain) {":"#include \"res://scripts/pc_tactical_finishgrain.gdshaderinc\"\n#include \"res://scripts/pc_tactical_diffusion.gdshaderinc\"\n\nvec3 tactical_textured_finish_light(vec3 base,vec3 normal,vec3 eye,float legacy_sheen,float family,float distance,float eye_pixel,float texture_gain) {",
		"    vec3 result=tactical_daylight(base,normal,eye,0.0);":"    vec3 result=tactical_daylight(base,normal,eye,0.0);\n    float rough_gain=tactical_rough_gain(normal,eye,family,texture_gain,distance,eye_pixel);\n    result*=OUTPUT_IS_SRGB ? vec3(rough_gain) : vec3(pow(rough_gain,2.2));",
		"vec3 tactical_soil(vec3 base, vec2 surface, vec2 dx, vec2 dy, vec3 face, vec3 eye, float kind, float distance) {":"#include \"res://scripts/pc_tactical_groundlight.gdshaderinc\"\n\n// Shared exact Fulda meadow evaluator for seamless road verges and riverbanks.\nvec3 tactical_exact_meadow(vec2 ground,vec2 dx,vec2 dy,vec2 footprint,vec3 face,vec3 eye,vec2 r_uv,vec2 r_dx,vec2 r_dy,float local_xy_len,float r_dist,float eye_pixel,float broad,float uv_y,float source_family,float source_gain) {\n    float fine_fade=tactical_ground_detail(footprint,96.0);\n    float colour_fade=tactical_ground_colour_fade(dx,dy,96.0);\n    float range=local_xy_len/6000.0;\n    float distance_fade=1.0/(1.0+range*range);\n    vec2 m_iso=vec2(max(length(dx),length(dy)),0.0);\n    float m_mid=textureGrad(field_detail,ground/384.0,m_iso/384.0,m_iso.yx/384.0).r;\n    float m_fin=textureGrad(field_detail,ground/96.0,m_iso/96.0,m_iso.yx/96.0).r;\n    float m_pat=clamp(broad*0.55+m_mid*0.30+mix(m_mid,m_fin,colour_fade)*0.15,0.0,1.0);\n    float m_sx=textureGrad(field_detail,(ground+vec2(24.0,0.0))/96.0,dx/96.0,dy/96.0).r-m_fin;\n    float m_sy=textureGrad(field_detail,(ground+vec2(0.0,24.0))/96.0,dx/96.0,dy/96.0).r-m_fin;\n    float m_scale=realism_period(source_family)/realism_period(8.0);\n    vec3 m_atlas=realism_sample(r_uv*m_scale,r_dx*m_scale,r_dy*m_scale,8.0,r_dist);\n    vec3 m_slope=tactical_terrain_slope(face,m_atlas.yz,r_uv*m_scale,uv_y,8.0);\n    vec3 m_norm=tactical_slope_normal(face,vec2(m_sx,m_sy)*fine_fade,uv_y);\n    m_norm=tactical_terrain_normal(face,m_norm,m_slope,8.0);\n    m_norm=tactical_meadow_normal(face,m_norm,ground,footprint,r_dist,eye_pixel,false);\n    float m_sun=0.70+0.36*max(dot(m_norm,normalize(vec3(-0.58,0.34,0.74))),0.0);\n    vec3 m_col=mix(vec3(0.32,0.37,0.16),vec3(0.56,0.60,0.27),clamp(0.5+(m_pat-0.432)*1.65,0.0,1.0));\n    m_col*=mix(1.0,m_sun,distance_fade);\n    m_col*=tactical_environment_tint(m_norm,0.55);\n    m_col=tactical_meadow(m_col,ground,footprint,mix(1.0,m_sun,distance_fade));\n    m_col=tactical_meadow_highres(m_col,ground,footprint,r_dist,eye_pixel,false);\n    m_col=mix(m_col,vec3(0.50,0.54,0.36),(1.0-distance_fade)*0.35);\n    m_col*=tactical_rough_gain(m_norm,eye,8.0,m_atlas.x,r_dist,eye_pixel);\n    return tactical_meadow_grade(m_col*(m_atlas.x/max(source_gain,0.25)),ground,footprint,r_dist,eye_pixel,true);\n}\n\nvec3 tactical_soil(vec3 base, vec2 surface, vec2 dx, vec2 dy, vec3 face, vec3 eye, float kind, float distance,vec3 atlas_slope,float atlas_gain,bool brown,vec3 world_point,float eye_pixel,float source_shade) {",
		"    vec3 normal=tactical_slope_normal(face,vec2(sx,sy)*fine_fade,kind);":"    vec3 normal=tactical_slope_normal(face,vec2(sx,sy)*fine_fade,kind);\n    normal=tactical_terrain_normal(face,normal,atlas_slope,10.0);",
		"    base*=OUTPUT_IS_SRGB ? tint : pow(tint,vec3(2.2));\n    vec3 lit=tactical_daylight(base,normal,eye,0.0);":"    vec3 hill_lit_normal=normal;\n    vec3 hill_far_normal=face;\n    if(brown) {\n        vec2 hill_relief;\n        vec3 earth=tactical_hill_upland(face,surface,dx,dy,vec3(broad,middle,fine),hill_mean,world_point.z,source_shade,hill_relief);\n        vec3 hill_n=tactical_slope_normal(face,vec2(sx,sy)*fine_fade+hill_relief,kind);\n        hill_n=tactical_terrain_normal(face,hill_n,atlas_slope,10.0);\n        vec3 hill_lit=tactical_daylight(OUTPUT_IS_SRGB ? earth : pow(earth,vec3(2.2)),hill_n,eye,0.0);\n        float hill_rough=tactical_rough_gain(hill_n,eye,10.0,atlas_gain,distance,eye_pixel)*tactical_hill_sun(face);\n        hill_lit*=OUTPUT_IS_SRGB ? vec3(hill_rough) : vec3(pow(hill_rough,2.2));\n        if(modern_environment_polish && tactical_daylight_observed()) {\n            vec3 hill_tint=tactical_environment_tint(hill_n,0.55);\n            hill_lit*=OUTPUT_IS_SRGB ? hill_tint : pow(hill_tint,vec3(2.2));\n        }\n        return hill_lit;\n    }\n    base*=OUTPUT_IS_SRGB ? tint : pow(tint,vec3(2.2));\n    vec3 lit=tactical_daylight(base,hill_lit_normal,eye,0.0);\n    float rough_near=tactical_rough_gain(hill_lit_normal,eye,10.0,atlas_gain,distance,eye_pixel);\n    lit*=OUTPUT_IS_SRGB ? vec3(rough_near) : vec3(pow(rough_near,2.2));",
		"    vec3 distant=tactical_daylight(base,face,eye,0.0);":"    vec3 distant=tactical_daylight(base,hill_far_normal,eye,0.0);\n    float rough_far=tactical_rough_gain(hill_far_normal,eye,10.0,atlas_gain,distance,eye_pixel);\n    distant*=OUTPUT_IS_SRGB ? vec3(rough_far) : vec3(pow(rough_far,2.2));",
		"    vec3 finish_normal=tactical_normal;":"    vec3 terrain_atlas_slope=vec3(0.0);\n    bool terrain_finish=tactical_landscape && modern_active && modern_environment_polish && modern_surface_variation &&\n        tactical_realism_ready && detail_levels>1.0 && tactical_daylight_observed() && realism_usable && realism_ground(family) &&\n        ((UV.y>0.5 && UV.y<3.5) || (UV.y>6.5 && UV.y<9.5));\n    if(terrain_finish) {\n        finish_sample=realism_sample(realism_uv,realism_dx,realism_dy,family,length(realism_local));\n        finish_sampled=true;\n        vec3 face=UV.y>2.5 && UV.y<3.5 ? vec3(0.0,0.0,1.0) : tactical_normal;\n        terrain_atlas_slope=tactical_terrain_slope(face,finish_sample.yz,realism_uv,UV.y,family);\n    }\n    vec3 finish_normal=tactical_normal;",
		"        terrain_footprint=abs(terrain_dx)+abs(terrain_dy);\n    }":"        terrain_footprint=abs(terrain_dx)+abs(terrain_dy);\n    }\n    vec2 road_edge_d=vec2(dFdx(UV2.x),dFdy(UV2.x));",
		"                    vec3 normal=tactical_slope_normal(face,vec2(slope_x,slope_y)*fine_fade,UV.y);":"                    vec3 normal=tactical_slope_normal(face,vec2(slope_x,slope_y)*fine_fade,UV.y);\n                    if(terrain_finish)normal=tactical_terrain_normal(face,normal,terrain_atlas_slope,family);\n                    if(grass && terrain_finish)normal=tactical_meadow_normal(face,normal,ground,terrain_footprint,length(realism_local),tactical_eye_pixel,UV.y>6.5);\n                    if(road && terrain_finish)normal=tactical_road_normal(face,normal,ground,UV2,terrain_dx,terrain_dy,road_edge_d,terrain_footprint,length(realism_local),tactical_eye_pixel);",
		"                    base=mix(base,distant,(1.0-distance_fade)*0.35);":"                    float road_verge_meadow=0.0;\n                    if(road && terrain_finish) {\n                        vec4 road_hr=tactical_road_verge(tactical_asphalt_grade(base),ground,UV2,terrain_footprint,length(realism_local),tactical_eye_pixel);\n                        base=road_hr.rgb;\n                        road_verge_meadow=road_hr.a;\n                    }\n                    if(grass && terrain_finish)base=tactical_meadow_highres(base,ground,terrain_footprint,length(realism_local),tactical_eye_pixel,UV.y>6.5);\n                    base=mix(base,distant,(1.0-distance_fade)*0.35);\n                    if(terrain_finish)base*=tactical_rough_gain(normal,tactical_to_eye,family,finish_sample.x,length(realism_local),tactical_eye_pixel);\n                    if(road && terrain_finish)base=tactical_asphalt_light(base,normal,tactical_to_eye,finish_sample.x,length(realism_local),tactical_eye_pixel);\n                    if(road && terrain_finish)base=tactical_polish_road_edge(base,UV2,terrain_dx,terrain_dy,length(realism_local));\n                    if(road && terrain_finish && road_verge_meadow>0.0001)base=mix(base,tactical_exact_meadow(ground,terrain_dx,terrain_dy,terrain_footprint,face,tactical_to_eye,realism_uv,realism_dx,realism_dy,length(local.xy),length(realism_local),tactical_eye_pixel,broad,UV.y,family,finish_sample.x),road_verge_meadow);\n                    if(grass && terrain_finish)base=tactical_meadow_grade(base,ground,terrain_footprint,length(realism_local),tactical_eye_pixel,UV.y<6.5);",
		"                ALBEDO=tactical_soil(ALBEDO,surface,terrain_dx,terrain_dy,tactical_normal,tactical_to_eye,UV.y,length(local.xy));":"                ALBEDO=tactical_soil(ALBEDO,surface,terrain_dx,terrain_dy,tactical_normal,tactical_to_eye,UV.y,length(local.xy),terrain_atlas_slope,finish_sample.x,terrain_finish && (abs(UV.x-17.0)<0.25 || abs(UV.x-26.0)<0.25),position,tactical_eye_pixel,abs(UV.x-17.0)<0.25 ? 1.0 : 0.0);",
		"                        water_colour=tactical_textured_water(water,terrain_footprint,tactical_normal,tactical_to_eye,broad,fine,tactical_eye_pixel,length(original_view),finish_sample.x);":"                        vec4 water_hr=tactical_water_highres(water,UV2,terrain_footprint,tactical_normal,tactical_to_eye,broad,fine,tactical_eye_pixel,length(original_view),finish_sample.x);\n                        water_colour=water_hr.rgb;\n                        if(water_hr.a>0.0001)water_colour=mix(water_colour,tactical_exact_meadow(water,terrain_dx,terrain_dy,terrain_footprint,tactical_normal,tactical_to_eye,realism_uv,realism_dx,realism_dy,length(local.xy),length(realism_local),tactical_eye_pixel,broad+0.4323640162,1.0,family,finish_sample.x),water_hr.a);",
		"            ALBEDO *= 1.0+ground_grain_sample(ground,terrain_dx,terrain_dy)*0.5;":"            vec3 ct_srgb=OUTPUT_IS_SRGB ? ALBEDO : pow(max(ALBEDO,vec3(0.0)),vec3(1.0/2.2));\n            vec3 ct_out=tactical_courtyard_turf(ct_srgb,ground,terrain_footprint,length(original_view),tactical_eye_pixel);\n            ALBEDO=OUTPUT_IS_SRGB ? ct_out : pow(ct_out,vec3(2.2));",
		"                        ALBEDO=tactical_textured_glazing(ALBEDO,tactical_normal,tactical_to_eye,length(original_view),tactical_eye_pixel,finish_sample.x);":"                        vec3 gl_srgb=OUTPUT_IS_SRGB ? ALBEDO : pow(max(ALBEDO,vec3(0.0)),vec3(1.0/2.2));\n                        vec3 gl_out=tactical_glazing_highres(gl_srgb,tactical_normal,tactical_to_eye,UV2,length(original_view),tactical_eye_pixel,finish_sample.x);\n                        ALBEDO=OUTPUT_IS_SRGB ? gl_out : pow(gl_out,vec3(2.2));",
		"        float middle=road ? textureGrad(road_detail,ground/384.0,terrain_dx/384.0,terrain_dy/384.0).r : textureGrad(field_detail,ground/384.0,terrain_dx/384.0,terrain_dy/384.0).r;":"        // The field atlas is a photographed grass mat. Grass samples it with an isotropic\n        // major-axis footprint: anisotropic filtering kept its bright strands along the\n        // foreshortened axis and laid them out as a diagonal hatch at grazing angles.\n        vec2 field_iso=vec2(max(length(terrain_dx),length(terrain_dy)),0.0);\n        float middle=road ? textureGrad(road_detail,ground/384.0,terrain_dx/384.0,terrain_dy/384.0).r : textureGrad(field_detail,ground/384.0,field_iso/384.0,field_iso.yx/384.0).r;",
		"        float fine=road ? textureGrad(road_detail,ground/96.0,terrain_dx/96.0,terrain_dy/96.0).r : textureGrad(field_detail,ground/96.0,terrain_dx/96.0,terrain_dy/96.0).r;":"        float fine=road ? textureGrad(road_detail,ground/96.0,terrain_dx/96.0,terrain_dy/96.0).r : textureGrad(field_detail,ground/96.0,field_iso/96.0,field_iso.yx/96.0).r;",
		"            if (tactical_landscape) ALBEDO=tactical_structure(ALBEDO,UV2,finish_footprint,UV.y);":"            if (tactical_landscape) {\n                ALBEDO=tactical_structure(ALBEDO,UV2,finish_footprint,UV.y);\n                vec3 sw_tint=tactical_structure_weathering_tint(UV2,finish_footprint,UV.y,length(original_view),tactical_eye_pixel);\n                ALBEDO*=OUTPUT_IS_SRGB ? sw_tint : pow(sw_tint,vec3(2.2));\n            }"
	}
	for anchor:String in edits:
		if code.count(anchor)!=1:
			push_error("Tactical terrain shader anchor is missing or ambiguous")
			return ""
		code=code.replace(anchor,str(edits[anchor]))
	return code

func refresh_surface_shader(active:Material) -> void:
	if not active is ShaderMaterial:return
	var material:ShaderMaterial=active
	# Shader-default controls are explicitly initialized at material creation.
	# Unknown states retain the exact incumbent program. Call after controls.
	var eligible:bool=_modern_active and tactical_landscape and _groundlight_shader!=null
	eligible=eligible and material.get_shader_parameter("modern_active")==true and material.get_shader_parameter("tactical_landscape")==true
	eligible=eligible and material.get_shader_parameter("tactical_realism_ready")==true and material.get_shader_parameter("tactical_realism_atlas") is Texture2D
	eligible=eligible and material.get_shader_parameter("modern_surface_variation")==true and material.get_shader_parameter("modern_environment_polish")==true
	var levels:Variant=material.get_shader_parameter("detail_levels")
	eligible=eligible and (levels is int or levels is float) and is_finite(float(levels)) and float(levels)>1.0
	var horizon:Variant=material.get_shader_parameter("source_horizon_line")
	eligible=eligible and horizon is Vector3 and horizon.is_finite() and Vector2(horizon.x,horizon.y).length_squared()>0.5
	var selected:Shader=(_groundlight_shader if eligible else _modern_shader) if _modern_active else SurfaceShader
	if material.shader==selected:return
	material.shader=selected
	if _modern_active:
		var tree_atlas:bool=selected==_groundlight_shader and modern_assets.ensure_tactical_trees()!=null
		material.set_shader_parameter("modern_tree",modern_assets.tactical_tree_texture if tree_atlas else modern_assets.tree_texture)
		material.set_shader_parameter("tactical_tree_atlas_ready",tree_atlas)
	if retain_render_target and get_viewport() is SubViewport:
		get_viewport().render_target_update_mode=SubViewport.UPDATE_ONCE

func load_modern_assets(root: String) -> bool:
	clear_mesh_cache()
	var loaded: bool = modern_assets.load_assets(root)
	if not loaded:
		modern_assets.ready = false
		tactical_vehicle_assets.clear_detail()
		tactical_material_textures.clear()
		tactical_material_atlas = null
		tactical_foliage.set_material_atlas(null)
	else:
		if tactical_vehicle_assets.load_detail(root) and OS.has_feature("web"):
			tactical_vehicle_assets.release_cpu_geometry()
		tactical_material_textures = modern_assets.material_textures.duplicate()
		tactical_material_atlas = modern_assets.material_atlas
		tactical_foliage.set_material_atlas(tactical_material_atlas)
	modern_status = modern_assets.status
	modern_prewarmed = false
	modern_prewarm_rows.clear()
	source_surface_warm_attempted=false
	source_surface_prewarmed=false
	source_surface_warm_material=null
	if loaded and DisplayServer.get_name()!="headless":
		modern_prewarmed = _prewarm_modern()
		if not modern_prewarmed:
			modern_assets.ready = false
			tactical_vehicle_assets.clear_detail()
			tactical_material_textures.clear()
			tactical_material_atlas = null
			tactical_foliage.set_material_atlas(null)
			modern_status="Modern GPU warmup unavailable"
			return false
	return loaded

static func camera_point(raw: Array) -> Vector3:
	return Vector3(float(raw[0]), float(raw[2]), -float(raw[1])) / DISPLAY_SCALE

func _screen_light_eligible(pass_data: Dictionary) -> bool:
	return screen_light_enabled and solid_enabled and modern_enabled and tactical_landscape and TacticalLight.daylight(pass_data)

## True for a Tactical pass the original drew inside its own smoke. Its smoke
## table paints every surface colour 2, so the refined view is off and the frame
## is one flat colour. Tactical's immersed billows soften that colour across the
## whole view, and so hide exactly what the original hides.
func _smoke_immersed(pass_data: Dictionary) -> bool:
	if not (modern_enabled and tactical_landscape and ownership_painted) or _daylight_table: return false
	var colours: Variant = pass_data.background.get("colors")
	return colours is Array and colours.size()==2 and int(colours[0])==2 and int(colours[1])==2

func clear_mesh_cache() -> void:
	_cached_pass.clear()
	_cached_config.clear()

func advance_water(delta: float) -> bool:
	# Only a verified, emitted river in Tactical can wake a retained target.
	# Captures/tests stay deterministic unless their caller advances this clock.
	if not is_finite(delta) or delta<=0.0 or not _river_present or not solid_enabled or not modern_enabled or not _modern_active or not tactical_landscape or not camera_basis_ready or not render_warnings.is_empty():return false
	if mesh_node.mesh==null or mesh_node.mesh.get_surface_count()==0:return false
	var material:ShaderMaterial=mesh_node.mesh.surface_get_material(0) as ShaderMaterial
	if material==null or material.get_shader_parameter("modern_environment_polish")!=true or material.get_shader_parameter("modern_surface_variation")!=true:return false
	if material.get_shader_parameter("modern_active")!=true or material.get_shader_parameter("tactical_landscape")!=true:return false
	water_phase=fposmod(water_phase+minf(delta,0.1)*0.084,TAU)
	material.set_shader_parameter("tactical_water_phase",water_phase)
	# Preserve the exact clock/uniform even off screen. Only the GPU redraw can
	# rest: these already near-clipped source triangles cannot reach the viewport.
	if not _river_visible:return false
	if retain_render_target and get_viewport() is SubViewport:
		get_viewport().render_target_update_mode=SubViewport.UPDATE_ONCE
	return true

func reset_water_animation() -> void:
	water_phase=0.0
	if mesh_node.mesh!=null and mesh_node.mesh.get_surface_count()>0:
		var material:=mesh_node.mesh.surface_get_material(0) as ShaderMaterial
		if material!=null:material.set_shader_parameter("tactical_water_phase",0.0)

func _river_intersects_view(points:Array,frame:Dictionary) -> bool:
	# Conservative screen bounds, including a full target pixel plus one source
	# pixel for MSAA/edge rounding. Never cull a partially visible river, alter
	# geometry, infer painter occlusion or read the ownership texture back.
	var extent:=get_viewport().get_visible_rect().size
	if extent.x<=0.0 or extent.y<=0.0:return true
	var padding:=Vector2(1.0,1.0)+Vector2(frame.clip[2]-frame.clip[0]+1,frame.clip[3]-frame.clip[1]+1)/extent
	var lower:=Vector2(INF,INF);var upper:=Vector2(-INF,-INF)
	for point:Array in points:
		var screen:=SurfaceGeometry.project(point,frame)
		if not screen.is_finite():return true
		lower=lower.min(screen);upper=upper.max(screen)
	return upper.x>=float(frame.clip[0])-padding.x and lower.x<=float(frame.clip[2])+padding.x and upper.y>=float(frame.clip[1])-padding.y and lower.y<=float(frame.clip[3])+padding.y

func _mesh_config() -> Array:
	# Loaded presentation assets are immutable between loader revisions. Include
	# the small mutable configuration arrays and texture references explicitly.
	return [solid_enabled,modern_enabled,presentation_palette,tactical_effects.air.bounce.quality,
		tactical_landscape,screen_light_enabled,tactical_vehicle_assets.revision,tactical_vehicle_assets.ready,
		get_viewport().get_visible_rect().size,RenderingServer.get_current_rendering_method(),
		tactical_material_atlas,tactical_material_textures,modern_assets,modern_assets.revision,modern_assets.ready,modern_assets.colour_texture,modern_assets.tree_texture,modern_assets.tactical_tree_texture,
		terrain_style,terrain_style.textures if terrain_style else {},terrain_style.hill_texture if terrain_style else null,
		effect_art,effect_art.atlas if effect_art else null,effect_art.correction if effect_art else null,
		effect_art.revision if effect_art else -1,effect_art.loaded if effect_art else false,
		vehicle_art,vehicle_art.atlas if vehicle_art else null,vehicle_art.regions if vehicle_art else [],
		vehicle_art.genesis_palette if vehicle_art else []]

func apply_pass(pass_data: Dictionary,frontend_preview:bool=false) -> void:
	var started: int=Time.get_ticks_usec() if profile_builds else 0
	render_warnings.assign([REPLAY_INCOMPLETE])
	last_apply_timings_usec={"reused":false,"ownership":0,"mapping":0,"tree_mapping":0,"upload":0,"foliage":0,"effects":0} if profile_builds else {}
	var cacheable: bool = pass_data.get("camera") is Dictionary and pass_data.get("objects") is Array and not pass_data.objects.is_empty() and (not solid_enabled or (pass_data.get("materials") is Array and pass_data.get("palette_rgb") is Array))
	if solid_enabled and modern_enabled and not modern_assets.ready: cacheable=false
	var config: Array = _mesh_config() if cacheable else []
	if frontend_preview:config.append(true)
	var render_input := pass_data.duplicate(false)
	# Delivery/audit fields do not enter geometry, colour, ownership or motion.
	# Retain every camera, object, command, palette and world-position value.
	for field in ["sequence","start_ram_sha256","page_offset"]: render_input.erase(field)
	# The world snapshot is consumed solely for visible running-gear phase.
	# Off-screen actors must still simulate, but cannot dirty this visible mesh.
	var motion_inputs: Array = []
	var actors: Dictionary = {}
	if modern_enabled and pass_data.get("objects") is Array:
		actors = ModernAssets.dynamic_index(pass_data)
		for object: Dictionary in pass_data.objects:
			var anchor: float=modern_assets.running_gear_anchor(object,pass_data,actors)
			motion_inputs.append(anchor if is_finite(anchor) else null)
	_motion_anchors=motion_inputs
	_pass_actors=actors
	render_input["world"]=motion_inputs
	var effects_input: Dictionary={"rows":TacticalEffects.inputs(pass_data,actors)} if modern_enabled and tactical_landscape else {}
	# Full recursive content equality against an independent snapshot, never a
	# sequence/hash-only identity. In-place edits and restored slot reuse miss.
	# A kill blast starting or ending changes which impact sprites are drawn
	# without changing the pass, so the replaced set is part of the cache key.
	var cache_hit := false
	if cacheable and not _cached_pass.is_empty() and mesh_node.mesh!=null and _cached_pass.objects.size()==pass_data.objects.size() and _cached_config==config and _cached_pass.recursive_equal(render_input,64):
		if tactical_landscape and _modern_active:
			tactical_effects.observe_pass(pass_data,modern_assets,not _foliage_mapping.is_empty() and ownership.get_texture()!=null)
		var blast_current: Dictionary=tactical_effects.blast_sprites(pass_data,actors) if tactical_landscape and _modern_active else {}
		cache_hit = blast_current==_blast_built
	if cache_hit:
		if _modern_active:
			_foliage_pass=pass_data
			# A source smoke-clock or actor-identity change updates only the small
			# particle batch; actor speed, heading and position never dirty it.
			# Preserve the existing terrain/actor mesh cache.
			if tactical_landscape and not _effects_inputs.recursive_equal(effects_input,64):
				var effects_started: int=Time.get_ticks_usec() if profile_builds else 0
				tactical_effects.prepare(pass_data,_foliage_mapping,ownership.get_texture(),modern_assets,effect_art,[],actors,_blast_built)
				if profile_builds: last_apply_timings_usec.effects=Time.get_ticks_usec()-effects_started
				_effects_inputs=effects_input.duplicate(true)
				if retain_render_target and get_viewport() is SubViewport:
					get_viewport().render_target_update_mode=SubViewport.UPDATE_ONCE
		elif _smoke_immersed(pass_data) and not _effects_inputs.recursive_equal(effects_input,64):
			# The source smoke clock moves the immersed billows without a rebuild.
			tactical_effects.prepare(pass_data,_foliage_mapping,ownership.get_texture(),modern_assets,effect_art,[],actors,{},true)
			_effects_inputs=effects_input.duplicate(true)
			if retain_render_target and get_viewport() is SubViewport:
				get_viewport().render_target_update_mode=SubViewport.UPDATE_ONCE
		if mesh_node.mesh!=null and mesh_node.mesh.get_surface_count()>0:
			refresh_surface_shader(mesh_node.mesh.surface_get_material(0))
		render_warnings.assign(_cached_warnings)
		mesh_reuse_count += 1
		_motion_misses=0
		_previous_prekey=[_cached_pass.camera,pass_data.objects.size()]
		if profile_builds:
			last_apply_timings_usec.reused=true
			last_apply_timings_usec.total=Time.get_ticks_usec()-started
			last_apply_timings_usec.cache_check=last_apply_timings_usec.total
		return
	if profile_builds: last_apply_timings_usec.cache_check=Time.get_ticks_usec()-started
	clear_mesh_cache()
	if cacheable:
		var same_prekey: bool = _previous_prekey.size()==2 and _previous_prekey[1]==pass_data.objects.size() and _previous_prekey[0]==pass_data.camera
		if same_prekey:
			_motion_misses = 0
		else:
			_motion_misses += 1
			_previous_prekey = [pass_data.camera.duplicate(true), pass_data.objects.size()]
	mesh_build_count += 1
	if retain_render_target and get_viewport() is SubViewport:
		get_viewport().render_target_update_mode=SubViewport.UPDATE_ONCE
	ownership.clear()
	tactical_light.clear()
	tactical_vehicle_view.clear()
	if menu_bridge!=null:menu_bridge.hide()
	tactical_foliage.clear()
	tactical_effects.clear()
	tactical_effects.air.hide()
	tactical_effects.air.bounce.clear()
	# Release borrowed snapshots without clearing the caller's dictionary.
	_foliage_pass={}
	_foliage_mapping={}
	_effects_inputs={}
	_owner = 0
	_modern_active = false
	_daylight_table = true
	ownership_painted = false
	_river_present = false
	_river_visible = false
	modern_tree_count = 0
	modern_running_gear_triangles = 0
	modern_fallback_polygon_count = 0
	source_round_count = 0
	modern_frame_status = "No paired Modern frame"
	modern_polygon_count = 0
	modern_triangle_count = 0
	modern_assets.max_anchor_error = 0.0
	sprite_count = 0
	effect_art_ids.clear()
	terrain_active = false
	camera_basis_ready = false
	terrain_polygon_count = 0
	hill_polygon_count = 0
	vehicle_polygon_count = 0
	if solid_enabled:
		_apply_surfaces(pass_data,effects_input,frontend_preview)
		render_warnings.erase(REPLAY_INCOMPLETE)
		if _modern_active:
			modern_frame_status="%d refined faces, %d tree planes, %d source fallbacks, %d observed round forms"%[modern_polygon_count,modern_tree_count,modern_fallback_polygon_count,source_round_count]
		elif modern_enabled and pass_data.get("camera") is Dictionary:
			modern_frame_status="Source fallback: Modern assets unavailable" if not modern_assets.ready else "Source colours: original night, thermal, smoke or flash view" if not _daylight_table else "Source fallback: unsupported palette or ownership"
		# A light-table fallback is decided by the pass itself, so its mesh may be
		# reused; a failed ownership paint is retried on the next pass instead.
		var settled_fallback: bool = not _daylight_table and ownership_painted
		if cacheable and mesh_node.mesh!=null and (not modern_enabled or _modern_active or settled_fallback) and _motion_misses<MOTION_SNAPSHOT_SKIP:
			_cached_pass=render_input.duplicate(true)
			_cached_config=config.duplicate(true)
			_cached_warnings.assign(render_warnings)
		if profile_builds: last_apply_timings_usec.total=Time.get_ticks_usec()-started
		return
	var vertices := PackedVector3Array()
	polygon_count = 0
	dynamic_polygon_count = 0
	source_points.clear()
	for object in pass_data.objects:
		for polygon in object.polygons:
			var points: Array = polygon.camera_vertices
			if points.size() < 2: continue
			polygon_count += 1
			# A zero-angle dynamic actor can use the original static arithmetic
			# shortcut. Allocation identity and transform path are distinct.
			if bool(object.get("dynamic_instance", not bool(object.get("static_path",false)))): dynamic_polygon_count += 1
			if record_source_points: source_points.append_array(points)
			var edges: int = points.size() if points.size() > 2 else 1
			for i in edges:
				vertices.append(camera_point(points[i]))
				vertices.append(camera_point(points[(i + 1) % points.size()]))
	render_warnings.erase(REPLAY_INCOMPLETE)
	if vertices.is_empty():
		mesh_node.mesh = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	_wireframe_mesh.clear_surfaces()
	_wireframe_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	_wireframe_mesh.surface_set_material(0, _wireframe_material)
	mesh_node.mesh = _wireframe_mesh

# Use the widest local projection for the animated preview's existing paint.
# A fixed diagonal projection streaks on faces close to its grazing angle.
static func _anim_coordinates(triangles:Array,model:Dictionary) -> Array:
	var points:=PackedVector3Array()
	var largest:=0.0
	var omit:=2
	for v in triangles:
		points.append(model.inverse*(ModernAssets.vec(v)-model.origin))
		if points.size()%3==0:
			var area:Vector3=(points[-2]-points[-3]).cross(points[-1]-points[-3]).abs()
			if area.length_squared()>largest:
				omit=area.max_axis_index()
				largest=area.length_squared()
	var result:=[]
	for p in points:
		result.append(Vector2(p.y if omit==0 else p.x,p.z if omit!=2 else p.y))
	return result

func _apply_surfaces(pass_data: Dictionary, effects_input: Dictionary,frontend_preview:bool=false) -> void:
	tactical_vehicle_view.clear()
	mesh_node.mesh = null
	polygon_count = 0
	dynamic_polygon_count = 0
	source_points.clear()
	if not pass_data.get("camera") is Dictionary: return
	if not pass_data.get("materials") is Array or not pass_data.get("palette_rgb") is Array or pass_data.palette_rgb.size() != 16:
		render_warnings.append("Original material/palette observation unavailable")
		return
	var frame: Dictionary = pass_data.camera
	var objects: Array = pass_data.objects
	var obj_count := objects.size()
	var is_terrain_flags := PackedByteArray()
	_modern_active = modern_enabled and modern_assets.ready and modern_assets.supported_palette(pass_data.palette_rgb)
	# Refined colours are authored for the original's daylight table only. A
	# night, thermal, smoke or flash pass keeps the source polygons. It still
	# paints ownership, which the audio beds read, exactly as it did before.
	if _modern_active: _daylight_table = ModernAssets.daylight_table(pass_data)
	if _modern_active:
		var owner_started: int=Time.get_ticks_usec() if profile_builds else 0
		is_terrain_flags.resize(obj_count)
		var guarded_owners:Dictionary={}
		var vehicle_masks:bool=_daylight_table and tactical_landscape and tactical_vehicle_assets.ready
		for index in obj_count:
			var terrain_obj: bool = modern_assets.is_terrain(objects[index])
			is_terrain_flags[index] = 1 if terrain_obj else 0
			if vehicle_masks and not terrain_obj:
				# Original queue IDs, before terrain underpaint reordering. Protect all
				# nonterrain source pixels, including unsupported/fallback objects.
				guarded_owners[index+1]=true
		var pose_overrides:Dictionary=tactical_vehicle_view.admit_poses(tactical_vehicle_assets,pass_data) if vehicle_masks else {}
		var light_classes:Dictionary=TacticalLight.classes(pass_data,modern_assets) if _screen_light_eligible(pass_data) else {}
		_modern_active = ownership.prepare(pass_data,Vector2i(get_viewport().get_visible_rect().size),null,tactical_vehicle_assets.protected_lines if vehicle_masks else {},guarded_owners,tactical_vehicle_assets.protected_surfaces if vehicle_masks else {},pose_overrides,light_classes,true)
		if profile_builds: last_apply_timings_usec.ownership=Time.get_ticks_usec()-owner_started
		ownership_painted = _modern_active
		if not _daylight_table: _modern_active = false
	# Kill debris never starts across a pass the refined view does not show; a
	# burst already in flight keeps its birth and resumes with the next refined pass.
	if modern_enabled and tactical_landscape and not _modern_active: tactical_effects.unshown_pass()
	var palette: Array = presentation_palette if presentation_palette.size() == 16 else pass_data.palette_rgb
	if modern_enabled: palette = ModernAssets.DAY_PALETTE if _modern_active else pass_data.palette_rgb
	_surface_vcount = 0
	var material_count: int = pass_data.materials.size()
	var mapping: Dictionary = terrain_style.mapping(frame,pass_data.palette_rgb) if terrain_style else {}
	terrain_active = not mapping.is_empty()
	var levels: int = TerrainStyle.LEVELS if terrain_active else 1
	var hills: bool = terrain_active and terrain_style.hill_texture!=null
	var vehicle_basis:Dictionary=mapping if terrain_active else TerrainStyle.camera_basis(frame)
	# Only the viewer's accepted non-playable START sample can opt in.
	var preview:bool=(frontend_preview and _modern_active and pass_data.get("frontend_scene")=="START/ANIM"
		and pass_data.get("frontend_view") in ["menu","scenario"] and pass_data.get("unsupported",[])==[])
	if preview and not vehicle_basis.is_empty():
		# START stores camera Y in the same direction as its local delta.
		# Our world shaders reverse local Y. Reverse the eye once too, on the
		# new material mapping shared by soil, foliage and light, never on the PC.
		var eye:Vector3=vehicle_basis.origin
		vehicle_basis.origin=Vector3(eye.x,-eye.y,eye.z)
	# Cache the compensated RGB ramps; the original palette/patterns never change.
	if levels != _pattern_levels or palette != _pattern_palette or pass_data.materials != _pattern_materials:
		var compatibility := RenderingServer.get_current_rendering_method() == "gl_compatibility"
		var texture := Image.create((material_count+16)*2,levels*2,false,Image.FORMAT_RGBAF if compatibility else Image.FORMAT_RGBA8)
		var means := Image.create(material_count+16,levels,false,Image.FORMAT_RGBAF if compatibility else Image.FORMAT_RGBA8)
		# A flash can replace the palette mid-frame. Each dither texel selects
		# one of just 16 colours; shade each once per level. The material mean
		# is independent of level and must still be shaded before rounding.
		var ramp:=PackedColorArray()
		ramp.resize(16*levels)
		for level in levels:
			for value in 16:
				var rgb:Array=TerrainStyle.detail_rgb(palette[value],level) if terrain_active else palette[value]
				ramp[level*16+value]=Colour.input_color(rgb,compatibility)
		for index in material_count+16:
			var words:Array=pass_data.materials[index] if index<material_count else [index-material_count,index-material_count]
			var mean_rgb:=TerrainStyle.material_mean(palette,words)
			for level in levels:
				means.set_pixel(index,level,Colour.input_color(TerrainStyle.detail_rgb(mean_rgb,level) if terrain_active else mean_rgb,compatibility))
			for y in 2:
				var word:=int(words[1-y])
				for x in 2:
					var value:=int(words[0]) & 15 if words[0]==words[1] else (word >> (8 if x==0 else 0)) & 15
					for level in levels:
						texture.set_pixel(index*2+x,level*2+y,ramp[level*16+value])
		_pattern_texture = ImageTexture.create_from_image(texture)
		_mean_texture = ImageTexture.create_from_image(means)
		_pattern_palette = palette.duplicate(true)
		_pattern_materials = pass_data.materials.duplicate(true)
		_pattern_levels = levels
	if pass_data.get("background") is Dictionary:
		var backgrounds: Array = SurfaceGeometry.background_polygons(pass_data.background, frame)
		if backgrounds.is_empty(): render_warnings.append("Unsupported vertical horizon")
		for background: Dictionary in backgrounds:
			var points: Array = []
			for point: Vector2 in background.points: points.append(SurfaceGeometry.unproject(point, 1024.0, frame))
			var kind := 3 if terrain_active and pass_data.background.kind == "horizon" and int(background.material) == 8 else 0
			# Only the background record's own daylight sky (5, or 4 in MASS
			# DESTRUCTION), never a blue actor, water or ground face.
			if _modern_active and terrain_active and int(background.material) in [5,4]: kind=16
			_add_triangles(SurfaceGeometry.triangle_vertices(points, frame), int(background.material), pass_data.materials.size(),kind)
	else:
		render_warnings.append("Original background observation unavailable")
	# Original terrain is the underpaint. Every actor, including a fallback,
	# subsequently obeys the final same-frame original ownership texture.
	var ordered_objects: Array = []
	# Per-object effect-art results, reused by the Tactical effect batch.
	var effect_mappings: Array = []
	effect_mappings.resize(pass_data.objects.size())
	effect_mappings.fill({})
	# Tactical: a kill's own impact sprite gives way to its blast (ground shows
	# through; ownership is unchanged). See pc_tactical_effects.blast_sprites.
	var air=tactical_effects.air
	if _modern_active and tactical_landscape and _daylight_table and (tactical_effects.clock_enabled or air.bounce.quality):
		air.foliage=tactical_foliage.material
		air.sound=tactical_effects.sound
		air.frame(pass_data.get("camera",{}),objects)
		if not tactical_effects.clock_enabled:air.hide()
	var blast_replaced: Dictionary={}
	if _modern_active and tactical_landscape:
		tactical_effects.observe_pass(pass_data,modern_assets,not mapping.is_empty() and ownership.get_texture()!=null)
		blast_replaced=tactical_effects.blast_sprites(pass_data,_pass_actors)
	_blast_built=blast_replaced
	for index in obj_count:
		if _modern_active and is_terrain_flags[index] == 1: ordered_objects.append(index)
	for index in obj_count:
		if not _modern_active or is_terrain_flags[index] == 0: ordered_objects.append(index)
	var cached_ordered: Array = ownership.last_ordered if _modern_active and ownership.last_ordered.size() == obj_count else []
	var cached_tris: Dictionary = ownership.last_triangles if _modern_active else {}
	var cached_rruns: Dictionary = ownership.last_round_runs if _modern_active else {}
	var ownership_tex: Texture2D = ownership.get_texture() if _modern_active else null
	var water_edge_counts: Dictionary = _water_edge_counts(objects, modern_assets) if _modern_active and tactical_landscape else {}
	var span_shadows:=PackedVector4Array()
	var scenic:bool=preview and tactical_landscape and tactical_vehicle_assets.ready
	var span_available:=scenic
	for index: int in ordered_objects:
		var object: Dictionary = objects[index]
		var obj_shape := int(object.get("shape_index",-1))
		var obj_is_terrain := _modern_active and is_terrain_flags[index] == 1
		var vehicle_detail:bool=tactical_landscape and tactical_vehicle_assets.ready and obj_shape in tactical_vehicle_assets.models
		_owner = index+1 if _modern_active and not obj_is_terrain else 0
		if span_available and obj_shape==46 and vehicle_detail:
			if menu_bridge==null:
				menu_bridge=MenuBridge.new()
				add_child(menu_bridge)
			if menu_bridge.present(modern_assets,object,_owner,ownership_tex,
					terrain_style.textures.road if terrain_active else null,mapping.get("origin",Vector3.ZERO)):
				span_available=false
				modern_triangle_count+=menu_bridge.mesh.surface_get_array_index_len(0)/3
				modern_polygon_count+=object.polygons.size()
				for polygon:Dictionary in object.polygons:
					polygon_count+=1
					if record_source_points:source_points.append_array(polygon.camera_vertices)
				continue
		# START-only moving artwork has separate IDs, no gameplay counterpart.
		# Keep its exact polygons and painter strokes. Anchor the finish to each
		# original local frame, so it follows the animation through the turn.
		var anim_basis:Dictionary={}
		if (scenic and obj_shape>=277 and obj_shape<=280 and object.get("source_anim_shape")==obj_shape-256
				and object.get("dynamic_instance")==true and object.get("static_path")==0
				and object.get("root")==[1834,3129,3439,4079][obj_shape-277]):
			anim_basis=TerrainStyle.camera_basis({"matrix_q14_columns":object.get("matrix"),"world_position_raw":object.get("view_origin")})
		if _modern_active and _owner in tactical_vehicle_view.pose_admitted:
			modern_triangle_count+=tactical_vehicle_view.submit_pose(tactical_vehicle_assets,_owner,ownership_tex,vehicle_basis)
			modern_polygon_count+=object.get("polygons",[]).size()
			source_round_count+=1
			for polygon:Dictionary in object.get("polygons",[]):
				polygon_count+=1
				if bool(object.get("dynamic_instance",not bool(object.get("static_path",false)))):dynamic_polygon_count+=1
				if record_source_points: source_points.append_array(polygon.camera_vertices)
			continue
		# A pose-bearing model is atomic: failed admission uses only the common
		# incumbent renderer, never its new geometry inside an old upright mask.
		if obj_shape in tactical_vehicle_assets.gpu_poses:vehicle_detail=false
		if object.get("sprite") is Dictionary and index in blast_replaced:
			sprite_count += 1
		elif object.get("sprite") is Dictionary:
			sprite_count += 1
			var effect: Dictionary = effect_art.mapping(object,frame,pass_data.palette_rgb) if effect_art else {}
			effect_mappings[index]=effect
			if not effect.is_empty():
				effect_art_ids.append(effect.index)
				_add_effect(effect,frame)
			else:
				for run: Dictionary in SurfaceGeometry.sprite_runs(object.sprite, frame):
					var points: Array = []
					for point: Vector2 in run.points: points.append(SurfaceGeometry.unproject(point, 1024.0, frame))
					_add_triangles(SurfaceGeometry.triangle_vertices(points, frame), material_count + int(run.color), material_count + 16)
		var object_facets: Array = []
		var first_deck:=-1
		var contacts:=0
		if _modern_active and vehicle_detail and obj_shape in ModernAssets.BRIDGE_SHAPES and not vehicle_basis.is_empty():
			first_deck=tactical_vehicle_view.active_count
			span_shadows.clear()
		var source_layer := 0
		var gear_anchor: float = float(_motion_anchors[index]) if _modern_active and index<_motion_anchors.size() and _motion_anchors[index]!=null else NAN
		if vehicle_detail and _modern_active:
			var first:int=tactical_vehicle_view.active_count
			modern_triangle_count+=tactical_vehicle_view.prepare_object(tactical_vehicle_assets,object,frame,_owner,ownership_tex,vehicle_basis)
			var slot:=int(object.get("pointer",-1))
			if tactical_landscape and air.bounce.quality and not vehicle_basis.is_empty() and not preview:
				for j in range(first,tactical_vehicle_view.active_count):
					var part:MeshInstance3D=tactical_vehicle_view.instances[j]
					var skin:ShaderMaterial=part.material_override
					if skin.get_shader_parameter("source_group")!=true:continue
					var basis:Basis=skin.get_shader_parameter("source_group_basis")
					var origin:Vector3=skin.get_shader_parameter("source_group_origin")
					var world:Transform3D=air.transform.affine_inverse()*Transform3D((air.Axis*basis)*(1.0/64.0),air.Axis*origin/64.0)
					air.bounce.register(part,world,air.eye)
			if air.visible and tactical_vehicle_view.active_count>first:
				var coat:ShaderMaterial=tactical_vehicle_view.instances[first].material_override
				if coat.get_shader_parameter("source_group")==true:
					var pose:=Transform3D(coat.get_shader_parameter("source_group_basis"),coat.get_shader_parameter("source_group_origin"))
					var local_pose:Transform3D=air.transform.affine_inverse()*Transform3D((air.Axis*pose.basis)*(1.0/64.0),air.Axis*pose.origin/64.0)
					if obj_shape in tactical_effects.KILL_WRECKS:
						var actor:=TacticalEffects.actor_for(object,pass_data,_pass_actors)
						if not actor.is_empty():
							var foot:Vector3=air.metres(ModernAssets.vec(actor.world_position_raw))-Vector3.UP*(29.0/32.0)
							air.drive(slot,obj_shape,foot,local_pose.basis.y.normalized(),coat,1.0/32.0)
					elif obj_shape in [147,151,157]:
						air.building(obj_shape,local_pose,coat)
						if obj_shape==157:
							for sub in range(first+1,tactical_vehicle_view.active_count):
								air.building(157,local_pose,tactical_vehicle_view.instances[sub].material_override)
			if tactical_landscape and slot in tactical_effects.tosses and object.get("dynamic_instance",false) and tactical_vehicle_view.active_count==first+1:
				tactical_effects.place_toss(slot,obj_shape,tactical_vehicle_view,tactical_vehicle_assets,tactical_vehicle_view.instances[first])
		var ordered_cmds: Array = cached_ordered[index] if not cached_ordered.is_empty() else SourceCommands.ordered(object)
		var base_key := index << 16
		var is_dynamic := bool(object.get("dynamic_instance", not bool(object.get("static_path", false))))
		for item_idx in ordered_cmds.size():
			var item: Dictionary = ordered_cmds[item_idx]
			source_layer += 1
			if item.kind=="round_form":
				var rkey := base_key | item_idx
				var runs: Array = cached_rruns[rkey] if rkey in cached_rruns else SourceCommands.round_runs(item.data,frame)
				var head:bool=_modern_active and SourceCommands.crew_head(object,item.data)
				if not runs.is_empty(): source_round_count += 1
				if head and vehicle_detail and not runs.is_empty():
					var head_triangles:int=tactical_vehicle_view.submit_head(tactical_vehicle_assets,object,item.data,frame,_owner,ownership_tex,vehicle_basis)
					if head_triangles>0:
						modern_triangle_count+=head_triangles
						continue
				for run: Dictionary in runs:
					var points: Array=[]
					for point: Vector2 in run.points: points.append(SurfaceGeometry.unproject(point,1024.0,frame))
					var triangles:Array
					if head:
						var uv:Array=[]
						for point:Vector2 in run.points:uv.append((point-Vector2(item.data.center[0],item.data.center[1]))/Vector2(item.data.horizontal_radius,item.data.radius))
						triangles=SurfaceGeometry.textured_triangles(points,uv,frame)
					else:triangles=SurfaceGeometry.triangle_vertices(points,frame)
					_add_triangles(triangles,material_count+int(run.color),material_count+16,23 if head else 22)
				continue
			var polygon: Dictionary=item.data
			var points: Array = polygon.camera_vertices
			if points.size() < 2: continue
			polygon_count += 1
			if is_dynamic: dynamic_polygon_count += 1
			if record_source_points: source_points.append_array(points)
			var fill := int(polygon.get("fill_mode", 0)) != 0 and points.size() >= 3
			var anim:bool=not anim_basis.is_empty() and polygon.get("fill_mode")==1 and polygon.colors[0]==0 and int(polygon.colors[1]) in [0,2,3,22,30]
			var mapping_started: int=Time.get_ticks_usec() if profile_builds else 0
			# The object sort below breaks depth ties by painter_order, so the
			# per-face presort would be redundant work.
			var vehicle_triangles:=0
			if vehicle_detail and fill and _modern_active:
				vehicle_triangles=-1 if int(polygon.get("fill_mode",0))==1 and tactical_vehicle_view.covers(_owner,int(polygon.get("primitive",-1))) else tactical_vehicle_view.submit(tactical_vehicle_assets,object,polygon,frame,_owner,ownership_tex,vehicle_basis,source_layer)
			var facets: Array = modern_assets.mapping(object,polygon,frame,pass_data.palette_rgb,false,gear_anchor,false) if fill and _modern_active and vehicle_triangles==0 else []
			if vehicle_triangles!=0:
				modern_polygon_count+=1;modern_triangle_count+=maxi(0,vehicle_triangles)
			if profile_builds:
				last_apply_timings_usec.mapping+=Time.get_ticks_usec()-mapping_started
				mapping_started=Time.get_ticks_usec()
			var tree: Array = modern_assets.tree_mapping(object,polygon,frame,pass_data.palette_rgb) if fill and _modern_active else []
			if profile_builds: last_apply_timings_usec.tree_mapping+=Time.get_ticks_usec()-mapping_started
			if not facets.is_empty():
				modern_polygon_count += 1
				# Weapon crews are overlapping, coplanar two-sided source sheets.
				# Use the observed primitive painter slots within their ownership
				# mask. Invented thickness or depth ties would corrupt the pose.
				if obj_shape in [161,162]:
					for facet: Dictionary in facets:
						facet.realism_family=roundi(fmod(float(facet.kind),1.0)*64.0) if float(facet.kind)>=24.0 else 0
						facet.kind=20.0625
						facet.flat_source_layer=source_layer
				for facet: Dictionary in facets:
					facet.painter_order=object_facets.size()
					object_facets.append(facet)
			if not tree.is_empty():
				modern_tree_count += 1
				_add_tree(tree,modern_assets.tree_colour_variant(object,frame))
			if fill and facets.is_empty() and tree.is_empty() and vehicle_triangles==0:
				if _modern_active and not obj_is_terrain: modern_fallback_polygon_count += 1
				var tkey := base_key | item_idx
				var triangles: Array = cached_tris[tkey] if tkey in cached_tris else SurfaceGeometry.triangle_vertices(points, frame)
				var kind: float = TerrainStyle.surface_kind(object,polygon,hills) if terrain_active else 0
				if kind == 0 and terrain_active and _modern_active and tactical_landscape and hills:
					kind = _tactical_extra_hill_kind(object, polygon)
				if terrain_active and _modern_active and modern_assets.water_surface(object,polygon): kind=14
				if kind==14 and not triangles.is_empty():
					_river_present=true
					if not _river_visible:_river_visible=_river_intersects_view(triangles,frame)
				if kind != 0: terrain_polygon_count += 1
				if kind >= 7 and kind <= 9: hill_polygon_count += 1
				var panel: Dictionary=vehicle_art.mapping(object,polygon,pass_data.palette_rgb) if vehicle_art else {}
				if not panel.is_empty():
					if not panel.uv.is_empty(): triangles=SurfaceGeometry.textured_triangles(points,panel.uv,frame)
					kind=panel.kind
					vehicle_polygon_count+=1
				var surface_uv:Array=_road_edge_coordinates(points,triangles) if _modern_active and kind==2 and obj_shape in [50,51] else []
				if surface_uv.is_empty() and _modern_active and tactical_landscape and kind==2:
					surface_uv=_tactical_strip_edges(points,triangles,120.0,760.0,2.0,3.0)
				elif _modern_active and tactical_landscape and kind==14 and obj_shape in [34,35,36,37,38,39]:
					surface_uv=_tactical_strip_edges(points,triangles,500.0,1400.0,1.5,3.5)
				elif _modern_active and tactical_landscape and kind==14 and TACTICAL_LAKE_SHAPES.has(obj_shape) and not water_edge_counts.is_empty():
					var lake: Dictionary=_tactical_lake_geometry(points,triangles,frame,water_edge_counts)
					if not lake.is_empty():
						triangles=lake.triangles
						surface_uv=lake.edges
				if anim:
					kind=18
					# Only the two visible outside bands in the original ANIM
					# artwork. All six faces share the same local Y/Z canvas.
					if (obj_shape==280 and polygon.colors[1]==0 and SourceCommands._exact_int(polygon.get("primitive"))
							and int(polygon.primitive) in [4164,4172,4180,4375,4384,4392]):
						kind=18.25
					surface_uv=_anim_coordinates(triangles,anim_basis)
				_add_triangles(triangles, int(polygon.colors[1]), pass_data.materials.size(),kind,surface_uv)
			if first_deck>=0 and vehicle_triangles>0 and polygon.colors[0]!=polygon.colors[1]:
				# A two-colour source polygon also owns its one-pixel perimeter.
				# The replacement face covers the fill only. Keep the original
				# edge strips behind it, with no new edge across a near-plane cut.
				for i in points.size():
					var rim:=SurfaceGeometry.line_vertices(points[i],points[(i+1)%points.size()],frame,Vector2(0,1))
					_add_triangles(rim,int(polygon.colors[0]),material_count,17)
			elif (not fill or polygon.colors[0] != polygon.colors[1]) and tree.is_empty() and facets.is_empty() and vehicle_triangles==0:
				var edges: int = points.size() if points.size() > 2 else 1
				var bridge_colour:int=modern_assets.bridge_line_colour_index(object,polygon,pass_data.palette_rgb) if _modern_active else -1
				var span:=Vector2.ZERO
				if bridge_colour>=0 and tactical_landscape:
					span=modern_assets.models[obj_shape].faces[int(polygon.primitive)].line_span
				elif anim:span=Vector2(0,1) if fill else Vector2(2,3)
				for i in edges:
					var line_points:=SurfaceGeometry.line_vertices(points[i],points[(i+1)%points.size()],frame,span)
					if bridge_colour>=0:
						_add_triangles(line_points,bridge_colour,modern_assets.colour_indices.size(),15)
						if first_deck>=0 and not line_points.is_empty():
							var member:=TacticalVehicleView.project_member(line_points,vehicle_basis.inverse)
							# Keep only actual unclipped shoes first, with the
							# ground end at xy regardless of the drawing order.
							var start_shoe:bool=line_points[0][3] in [0.0,4.0]
							var end_shoe:bool=line_points[2][3] in [0.0,4.0]
							if start_shoe or end_shoe:
								if end_shoe:member=Vector4(member.z,member.w,member.x,member.y)
								span_shadows.insert(contacts,member)
								contacts+=1
							else:span_shadows.append(member)
					elif anim:_add_triangles(line_points,int(polygon.colors[1]),pass_data.materials.size(),19)
					else:_add_triangles(line_points,int(polygon.colors[0]),pass_data.materials.size())
		if first_deck>=0:tactical_vehicle_view.bind_deck_shadows(first_deck,span_shadows,contacts)
		# Sort the refined geometry across the whole original object rather than
		# keeping bevels/wheels trapped in separate source primitive slots.
		# sort_custom is unstable: equal depths keep source face order, then
		# catalogue triangle order, explicitly.
		object_facets.sort_custom(func(a,b): return a.depth>b.depth or (a.depth==b.depth and a.painter_order<b.painter_order))
		for facet: Dictionary in object_facets: _add_modern(facet)
	ownership.last_ordered.clear()
	ownership.last_triangles.clear()
	ownership.last_round_runs.clear()
	if _surface_vcount == 0:
		if menu_bridge!=null:menu_bridge.hide()
		tactical_vehicle_view.clear()
		ownership.clear()
		return
	var upload_started: int=Time.get_ticks_usec() if profile_builds else 0
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _surface_vertices.slice(0, _surface_vcount)
	arrays[Mesh.ARRAY_TEX_UV] = _surface_materials.slice(0, _surface_vcount)
	arrays[Mesh.ARRAY_TEX_UV2] = _effect_uvs.slice(0, _surface_vcount)
	_surface_mesh.clear_surfaces()
	_surface_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var background:Dictionary=pass_data.background if pass_data.get("background") is Dictionary else {}
	var background_colours:Array=background.colors if background.get("colors") is Array else []
	var horizon_line := Vector3.ZERO
	# Browser JSON decodes numbers as floats; Array equality is type-sensitive.
	if background.get("kind","")=="horizon" and background_colours.size()==2 and int(background_colours[0]) in [5,4] and int(background_colours[1])==8:
		var a:=Vector2(background.line[0][0],background.line[0][1])
		var b:=Vector2(background.line[1][0],background.line[1][1])
		if a.x>b.x:
			var swap:=a;a=b;b=swap
		var delta:=b-a
		if delta.length()>0.0:
			horizon_line=Vector3(-delta.y,delta.x,delta.y*a.x-delta.x*a.y)/delta.length()
	var groundlight_eligible: bool = _modern_active and tactical_landscape and _groundlight_shader!=null and tactical_material_atlas!=null and levels>1 and Vector2(horizon_line.x,horizon_line.y).length_squared()>0.5
	var selected_shader: Shader = (_groundlight_shader if groundlight_eligible else _modern_shader) if _modern_active else SurfaceShader
	var material := _surface_material
	if material.shader != selected_shader:
		material.shader = selected_shader
	material.set_shader_parameter("modern_active",_modern_active)
	material.set_shader_parameter("tactical_landscape",_modern_active and tactical_landscape)
	material.set_shader_parameter("modern_surface_variation",true)
	material.set_shader_parameter("modern_environment_polish",true)
	material.set_shader_parameter("tactical_water_phase",water_phase)
	if _modern_active:
		material.set_shader_parameter("source_ownership",ownership.get_texture())
		material.set_shader_parameter("modern_colours",modern_assets.colour_texture)
		material.set_shader_parameter("modern_colour_count",float(modern_assets.colour_indices.size()))
		# Tactical conifer atlas only in the daylight program; every other program keeps the pinned illustration.
		var tree_atlas: bool = selected_shader==_groundlight_shader and modern_assets.ensure_tactical_trees()!=null
		material.set_shader_parameter("modern_tree",modern_assets.tactical_tree_texture if tree_atlas else modern_assets.tree_texture)
		material.set_shader_parameter("tactical_tree_atlas_ready",tree_atlas)
		material.set_shader_parameter("tactical_realism_ready",tactical_material_atlas!=null)
		material.set_shader_parameter("tactical_realism_atlas",tactical_material_atlas)
		material.set_shader_parameter("tactical_material_ready",tactical_material_textures.size()==3)
		for name in ["steel","plaster","stone"]:material.set_shader_parameter("tactical_"+name+"_detail",tactical_material_textures.get(name,null))
	else:
		material.set_shader_parameter("source_ownership",null)
		material.set_shader_parameter("modern_colours",null)
		material.set_shader_parameter("modern_colour_count",0.0)
		material.set_shader_parameter("modern_tree",null)
		material.set_shader_parameter("tactical_tree_atlas_ready",false)
		material.set_shader_parameter("tactical_realism_ready",false)
		material.set_shader_parameter("tactical_realism_atlas",null)
		material.set_shader_parameter("tactical_material_ready",false)
		for name in ["steel","plaster","stone"]:material.set_shader_parameter("tactical_"+name+"_detail",null)
	material.set_shader_parameter("material_patterns",_pattern_texture)
	material.set_shader_parameter("pattern_width",float(_pattern_texture.get_width()))
	material.set_shader_parameter("detail_levels",float(levels))
	if vehicle_polygon_count>0:
		material.set_shader_parameter("vehicle_panels",vehicle_art.atlas)
		material.set_shader_parameter("vehicle_colours",vehicle_art.colours(palette,pass_data.materials))
		material.set_shader_parameter("vehicle_materials",float(material_count))
	if hill_polygon_count>0:
		material.set_shader_parameter("hill_detail",terrain_style.hill_texture)
		material.set_shader_parameter("hill_mean",TerrainStyle.HILL_MEAN)
	if _modern_active or hill_polygon_count>0:
		material.set_shader_parameter("material_means",_mean_texture)
	if not effect_art_ids.is_empty():
		material.set_shader_parameter("impact_burst",effect_art.atlas)
		material.set_shader_parameter("effect_correction",effect_art.correction)
	if terrain_active:
		material.set_shader_parameter("field_detail",terrain_style.textures.field)
		material.set_shader_parameter("road_detail",terrain_style.textures.road)
	# The camera basis is a property of the observed frame, not of terrain art.
	# Without it every world-anchored normal would be a zero vector (NaN).
	var basis:Dictionary=vehicle_basis
	camera_basis_ready=not basis.is_empty()
	material.set_shader_parameter("camera_basis_ready",camera_basis_ready)
	if camera_basis_ready:
		material.set_shader_parameter("camera_to_local",basis.inverse)
		material.set_shader_parameter("world_origin",basis.origin)
	else:
		material.set_shader_parameter("camera_to_local",Basis(Vector3.ZERO,Vector3.ZERO,Vector3.ZERO))
		material.set_shader_parameter("world_origin",Vector3.ZERO)
	if _modern_active and _screen_light_eligible(pass_data):
		tactical_light.prepare(ownership,frame,basis)
		tactical_light.prepare_pass(ownership,pass_data,tactical_vehicle_view,tactical_vehicle_assets)
	material.set_shader_parameter("source_origin", Vector2(frame.clip[0], frame.clip[1]))
	material.set_shader_parameter("source_dimensions", Vector2(frame.clip[2] - frame.clip[0] + 1, frame.clip[3] - frame.clip[1] + 1))
	material.set_shader_parameter("source_focal_pixels",float(frame.focal_pixels))
	material.set_shader_parameter("source_horizon_line",horizon_line)
	# MASS DESTRUCTION authors the deeper sky 4; the Tactical sky reads this key.
	material.set_shader_parameter("tactical_sky_cobalt",1.0 if background_colours.size()==2 and int(background_colours[0])==4 else 0.0)
	_surface_mesh.surface_set_material(0, material)
	mesh_node.mesh = _surface_mesh
	if profile_builds: last_apply_timings_usec.upload=Time.get_ticks_usec()-upload_started
	if _modern_active:
		_foliage_pass=pass_data
		_foliage_mapping=mapping
		if tactical_landscape:
			var prepare_started: int=Time.get_ticks_usec() if profile_builds else 0
			tactical_foliage.material.set_shader_parameter("sun_footprint",tactical_light.active)
			tactical_foliage.prepare(pass_data,mapping,ownership.get_texture(),blast_replaced)
			if profile_builds:
				last_apply_timings_usec.foliage=Time.get_ticks_usec()-prepare_started
				prepare_started=Time.get_ticks_usec()
			tactical_effects.prepare(pass_data,mapping,ownership.get_texture(),modern_assets,effect_art,effect_mappings,_pass_actors,blast_replaced)
			air.bounce.illuminate(air)
			if profile_builds: last_apply_timings_usec.effects=Time.get_ticks_usec()-prepare_started
			# apply_pass already walked these inputs for its cache check.
			_effects_inputs=effects_input.duplicate(true)
	elif _smoke_immersed(pass_data):
		_foliage_mapping=mapping
		tactical_effects.prepare(pass_data,mapping,ownership.get_texture(),modern_assets,effect_art,[],_pass_actors,{},true)
		_effects_inputs=effects_input.duplicate(true)
	_prewarm_source_surface(material)

func _prewarm_source_surface(material:ShaderMaterial) -> void:
	# The generic warm target misses the actual source target's first-use
	# fallback work. Exercise it once before smoke, without presenting altered
	# pixels or changing the live source mesh/material, camera or effect clock.
	if source_surface_warm_attempted or not retain_render_target:return
	if DisplayServer.get_name()=="headless" or not is_inside_tree():return
	if material.shader!=_groundlight_shader or mesh_node.material_override!=null:return
	var view:=get_viewport() as SubViewport
	if view==null or view.size.x<1 or view.size.y<1:return
	source_surface_warm_attempted=true
	var begin:=Time.get_ticks_usec()
	var original_mode:=view.render_target_update_mode
	var composition:=view.get_parent() as SubViewport
	var composition_mode:SubViewport.UpdateMode=composition.render_target_update_mode if composition!=null else SubViewport.UPDATE_DISABLED
	var phase:float=tactical_effects._plume_phase
	source_surface_warm_material=material.duplicate(false) as ShaderMaterial
	source_surface_warm_material.shader=_modern_shader
	source_surface_warm_material.set_shader_parameter("source_horizon_line",Vector3.ZERO)
	mesh_node.material_override=source_surface_warm_material
	view.render_target_update_mode=SubViewport.UPDATE_ONCE
	RenderingServer.force_draw(false) # No window-buffer swap or guest step.
	var image:=view.get_texture().get_image()
	source_surface_prewarmed=image!=null and image.get_size()==view.size
	# The native viewport also has its own pipeline variant for the original
	# palette flash. Exercise it before the same restoration draw below.
	var flash:=material.duplicate(false) as ShaderMaterial
	flash.shader=SurfaceShader
	flash.set_shader_parameter("modern_active",false)
	flash.set_shader_parameter("tactical_landscape",false)
	mesh_node.material_override=flash
	view.render_target_update_mode=SubViewport.UPDATE_ONCE
	RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	mesh_node.material_override=null
	# Put both retained targets back before returning to the normal compositor.
	# The temporary fallback image can never become a later retained frame.
	view.render_target_update_mode=SubViewport.UPDATE_ONCE
	if composition!=null:composition.render_target_update_mode=SubViewport.UPDATE_ONCE
	RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	view.render_target_update_mode=original_mode
	if composition!=null:composition.render_target_update_mode=composition_mode
	modern_prewarm_rows.append({"program":"source-context-modern-fallback",
		"render_usec":Time.get_ticks_usec()-begin,"admitted":source_surface_prewarmed,
		"width":view.size.x,"height":view.size.y,
		"source_restored":mesh_node.mesh.surface_get_material(0)==material and mesh_node.material_override==null,
		"phase_unchanged":tactical_effects._plume_phase==phase})


static func _road_edge_coordinates(original:Array,triangles:Array) -> Array:
	# Original unclipped straight-road quad only. Supporting-line distances
	# are inward-positive in raw source units; no near-plane/endcap seam.
	# This is road-face edge finish, not a claim about adjoining soil/cover.
	if original.size()!=4 or triangles.is_empty():return []
	var p:Array[Vector3]=[]
	for raw:Variant in original:
		if not raw is Array or raw.size()!=3:return []
		for value:Variant in raw:
			if not (value is int or value is float) or not is_finite(float(value)):return []
		p.append(Vector3(raw[0],raw[1],raw[2]))
	var e:Array[Vector3]=[p[1]-p[0],p[2]-p[1],p[3]-p[2],p[0]-p[3]]
	for edge:Vector3 in e:
		if edge.length()<8.0:return []
	# Rounded source-camera transforms permit at most two raw units of error.
	if (e[0]+e[2]).length()>2.0 or (e[1]+e[3]).length()>2.0:return []
	var corner:Vector3=e[0].cross(e[1])
	if corner.length()<1.0:return []
	var normal:Vector3=corner.normalized()
	if absf((p[3]-p[0]).dot(normal))>2.0:return []
	var start:int=0 if e[0].length()>=e[1].length() else 1
	var axis:Vector3=e[start].normalized()
	var side:Vector3=normal.cross(axis).normalized()
	var origin:Vector3=p[start]
	var opposite:Vector3=p[(start+3)%4]
	if (opposite-origin).dot(side)<0.0:side=-side
	var width:float=(opposite-origin).dot(side)
	if not is_finite(width) or width<8.0 or e[start].length()<width*2.0:return []
	# Reject skew/trapezoid/self-crossing/ambiguous strips rather than drawing
	# an invented shoulder. Square junctions and curved primitives never call.
	if absf(axis.dot(e[(start+1)%4].normalized()))>0.005:return []
	if absf((p[(start+2)%4]-origin).dot(side)-width)>2.0:return []
	var result:Array[Vector2]=[]
	for raw:Variant in triangles:
		if not raw is Array or raw.size()<3:return []
		var point:=Vector3(float(raw[0]),float(raw[1]),float(raw[2]))
		if not point.is_finite():return []
		var d:float=(point-origin).dot(side)
		if d < -2.0 or d>width+2.0:return []
		d=clampf(d,0.0,width)
		result.append(Vector2(d,width-d))
	return result

static func _tactical_strip_edges(original:Array,triangles:Array,min_width:float,max_width:float,min_aspect:float,tol:float) -> Array:
	# Unified Tactical parallel-sided strip detector for straight/mitered highways
	# (all kind==2 road strips) and Fulda river channels (shapes 34..39). Strictly
	# requires a planar quad with two opposite parallel rails within [min_width, max_width]
	# and minimum length aspect, cleanly rejecting square junctions and lake tiles.
	if original.size()!=4 or triangles.is_empty():return []
	var p:Array[Vector3]=[]
	for raw:Variant in original:
		if not raw is Array or raw.size()!=3:return []
		for value:Variant in raw:
			if not (value is int or value is float) or not is_finite(float(value)):return []
		p.append(Vector3(raw[0],raw[1],raw[2]))
	var e:Array[Vector3]=[p[1]-p[0],p[2]-p[1],p[3]-p[2],p[0]-p[3]]
	for edge:Vector3 in e:
		if edge.length()<8.0:return []
	var corner:Vector3=e[0].cross(e[1])
	if corner.length()<1.0:return []
	var normal:Vector3=corner.normalized()
	if absf((p[3]-p[0]).dot(normal))>tol:return []
	var pair_a_min:float=minf(e[0].length(),e[2].length())
	var pair_b_min:float=minf(e[1].length(),e[3].length())
	var start:int=0 if pair_a_min>=pair_b_min else 1
	var opp_edge:int=(start+2)%4
	var axis:Vector3=e[start].normalized()
	var opp_axis:Vector3=e[opp_edge].normalized()
	if axis.dot(opp_axis) > -0.998:return []
	var side:Vector3=normal.cross(axis).normalized()
	var origin:Vector3=p[start]
	var opp_a:Vector3=p[(start+3)%4]
	var opp_b:Vector3=p[(start+2)%4]
	if (opp_a-origin).dot(side)<0.0:side=-side
	var width_a:float=(opp_a-origin).dot(side)
	var width_b:float=(opp_b-origin).dot(side)
	if not is_finite(width_a) or not is_finite(width_b):return []
	if absf(width_a-width_b)>tol+1.0:return []
	var width:float=(width_a+width_b)*0.5
	if width<min_width or width>max_width or minf(e[start].length(),e[opp_edge].length())<width*min_aspect:return []
	var result:Array[Vector2]=[]
	for raw:Variant in triangles:
		if not raw is Array or raw.size()<3:return []
		var point:=Vector3(float(raw[0]),float(raw[1]),float(raw[2]))
		if not point.is_finite():return []
		var d:float=(point-origin).dot(side)
		if d < -tol or d>width+tol:return []
		d=clampf(d,0.0,width)
		result.append(Vector2(d,width-d))
	return result

const TACTICAL_LAKE_SHAPES := {40: true, 41: true, 42: true, 43: true, 44: true, 113: true}

static func _water_edge_key(a: Array, b: Array) -> String:
	var ax := roundi(float(a[0]) * 0.125)
	var ay := roundi(float(a[1]) * 0.125)
	var az := roundi(float(a[2]) * 0.125)
	var bx := roundi(float(b[0]) * 0.125)
	var by := roundi(float(b[1]) * 0.125)
	var bz := roundi(float(b[2]) * 0.125)
	if ax > bx or (ax == bx and (ay > by or (ay == by and az > bz))):
		return "%d,%d,%d|%d,%d,%d" % [bx, by, bz, ax, ay, az]
	return "%d,%d,%d|%d,%d,%d" % [ax, ay, az, bx, by, bz]

static func _water_edge_counts(objects: Array, assets: Object) -> Dictionary:
	# Skip edge-topology scanning on passes with no lake/reservoir tiles.
	var has_lake := false
	for obj: Dictionary in objects:
		if TACTICAL_LAKE_SHAPES.has(int(obj.get("shape_index", -1))):
			has_lake = true
			break
	if not has_lake: return {}
	var counts: Dictionary = {}
	var water_shapes: Dictionary = assets.WATER
	for obj: Dictionary in objects:
		var sh := int(obj.get("shape_index", -1))
		if not water_shapes.has(sh): continue
		for poly: Dictionary in obj.get("polygons", []):
			if not assets.water_surface(obj, poly): continue
			var pts: Array = poly.get("camera_vertices", [])
			var n := pts.size()
			if n < 3: continue
			for i in n:
				var a: Variant = pts[i]
				var b: Variant = pts[(i + 1) % n]
				if not (a is Array and a.size() >= 3 and b is Array and b.size() >= 3): continue
				var k := _water_edge_key(a, b)
				counts[k] = int(counts.get(k, 0)) + 1
	return counts

static func _tactical_lake_geometry(original: Array, triangles: Array, frame: Dictionary, edge_counts: Dictionary) -> Dictionary:
	# Exact coastline distance tagging for lake/reservoir/coastal water polygons
	# (shapes 40..44, 113). Shared interior tile borders (edge count >= 2) get zero
	# shoreline blend; unshared coastline edges (edge count == 1) feed directly into
	# tactical_water_highres so straight blue tile borders dissolve into natural Fulda
	# cobble/reed/meadow shorelines. Polygons with 3+ unshared edges subdivide around
	# their centroid and edge midpoints so every sub-triangle tracks at most 2 exact
	# linear coastline distances with C0 continuity across interior diagonals.
	var n := original.size()
	if n < 3 or triangles.is_empty(): return {}
	var p: Array[Vector3] = []
	var centroid := Vector3.ZERO
	for raw: Variant in original:
		if not raw is Array or raw.size() < 3: return {}
		var vx := float(raw[0]); var vy := float(raw[1]); var vz := float(raw[2])
		if not (is_finite(vx) and is_finite(vy) and is_finite(vz)): return {}
		var v := Vector3(vx, vy, vz)
		p.append(v)
		centroid += v
	centroid /= float(n)
	var normal := Vector3.ZERO
	for i in range(1, n - 1):
		var c := (p[i] - p[0]).cross(p[i + 1] - p[0])
		if c.length_squared() > 1.0:
			normal = c.normalized()
			break
	if normal == Vector3.ZERO: return {}
	var edge_unshared: Array[bool] = []
	var edge_origin: Array[Vector3] = []
	var edge_inward: Array[Vector3] = []
	var unshared_list: Array[int] = []
	for i in n:
		var a := p[i]
		var b := p[(i + 1) % n]
		var delta := b - a
		var elen := delta.length()
		var inward := Vector3.ZERO
		if elen >= 1.0:
			inward = normal.cross(delta / elen)
			if (centroid - a).dot(inward) < 0.0: inward = -inward
			if inward.length_squared() > 1e-6: inward = inward.normalized()
		var is_coast := elen >= 32.0 and inward != Vector3.ZERO and int(edge_counts.get(_water_edge_key(original[i], original[(i + 1) % n]), 0)) == 1
		edge_unshared.append(is_coast)
		edge_origin.append(a)
		edge_inward.append(inward)
		if is_coast: unshared_list.append(i)
	var k := unshared_list.size()
	if k == 0: return {}
	if k == 1 or k == 2:
		var e0 := unshared_list[0]
		var o0 := edge_origin[e0]; var in0 := edge_inward[e0]
		var e1 := unshared_list[1] if k == 2 else -1
		var o1 := edge_origin[e1] if k == 2 else Vector3.ZERO
		var in1 := edge_inward[e1] if k == 2 else Vector3.ZERO
		var edges: Array[Vector2] = []
		edges.resize(triangles.size())
		for ti in triangles.size():
			var raw: Variant = triangles[ti]
			if not raw is Array or raw.size() < 3: return {}
			var pt := Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
			if not pt.is_finite(): return {}
			var d0 := maxf(0.0, (pt - o0).dot(in0))
			if k == 1:
				edges[ti] = Vector2(d0, 1400.0)
			else:
				var d1 := maxf(0.0, (pt - o1).dot(in1))
				edges[ti] = Vector2(-(d0 + 1.0), -(d1 + 1.0))
		return {"triangles": triangles, "edges": edges}
	# 3+ unshared coastline edges: fan from centroid through edge midpoints so each
	# half-edge triangle has at most 2 nearest unshared coastline edges.
	var c_arr := [centroid.x, centroid.y, centroid.z]
	var out_tris: Array = []
	var out_edges: Array[Vector2] = []
	for i in n:
		var next_i := (i + 1) % n
		var prev_i := (i + n - 1) % n
		var mid := (p[i] + p[next_i]) * 0.5
		var m_arr := [mid.x, mid.y, mid.z]
		var halves := [
			[[c_arr, original[i], m_arr], i, prev_i],
			[[c_arr, m_arr, original[next_i]], i, next_i]
		]
		for half: Array in halves:
			var sub_tris: Array = SurfaceGeometry.triangle_vertices(half[0], frame)
			if sub_tris.is_empty(): continue
			var ea: int = half[1]
			var eb: int = half[2]
			var has_a := edge_unshared[ea]
			var has_b := edge_unshared[eb]
			for raw: Variant in sub_tris:
				out_tris.append(raw)
				if not has_a and not has_b:
					out_edges.append(Vector2.ZERO)
				else:
					var pt := Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
					if has_a and has_b:
						var da := maxf(0.0, (pt - edge_origin[ea]).dot(edge_inward[ea]))
						var db := maxf(0.0, (pt - edge_origin[eb]).dot(edge_inward[eb]))
						out_edges.append(Vector2(-(da + 1.0), -(db + 1.0)))
					else:
						var ex := ea if has_a else eb
						var dx := maxf(0.0, (pt - edge_origin[ex]).dot(edge_inward[ex]))
						out_edges.append(Vector2(dx, 1400.0))
	if out_tris.is_empty(): return {}
	return {"triangles": out_tris, "edges": out_edges}

func _reserve_surface(needed: int) -> void:
	if needed > _surface_vertices.size():
		var cap := maxi(needed, maxi(512, _surface_vertices.size() * 2))
		_surface_vertices.resize(cap)
		_surface_materials.resize(cap)
		_effect_uvs.resize(cap)

func _add_triangles(points: Array, material: int, count: int, kind: float = 0.0, surface_uv: Array = []) -> void:
	if material < 0 or material >= count:
		render_warnings.append("Unsupported original material %d" % material)
		return
	var n := points.size()
	if n == 0: return
	var base := _surface_vcount
	_surface_vcount = base + n
	_reserve_surface(_surface_vcount)
	var mat_uv := Vector2(material, kind + _owner * 32)
	var use_coords := (kind == 2 or kind == 14 or kind == 18 or kind == 18.25) and surface_uv.size() == n
	var use_uv := kind >= 10
	for i in n:
		var point: Array = points[i]
		_surface_vertices[base + i] = Vector3(float(point[0]) * INV_DISPLAY_SCALE, float(point[2]) * INV_DISPLAY_SCALE, -float(point[1]) * INV_DISPLAY_SCALE)
		_surface_materials[base + i] = mat_uv
		_effect_uvs[base + i] = surface_uv[i] if use_coords else (Vector2(point[3], point[4]) if use_uv and point.size() == 5 else Vector2.ZERO)

func _add_effect(effect: Dictionary, frame: Dictionary) -> void:
	var rect: Rect2 = effect.rect
	var target: Rect2 = effect.target
	var uv: Rect2 = effect.source_uv
	var points := [rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]
	var base := _surface_vcount
	_surface_vcount = base + 6
	_reserve_surface(_surface_vcount)
	var mat_uv := Vector2(float(effect.donor)+1.0,4+_owner*32)
	var indices := [0,1,2,0,2,3]
	for k in 6:
		var point: Vector2 = points[indices[k]]
		_surface_vertices[base + k] = camera_point(SurfaceGeometry.unproject(point,1024.0,frame))
		_surface_materials[base + k] = mat_uv
		_effect_uvs[base + k] = uv.position+(point-target.position)/target.size*uv.size

func _add_modern(facet: Dictionary) -> void:
	var rgb: Array = facet.color
	var packed_rgb: int = (int(rgb[0])<<16)|(int(rgb[1])<<8)|int(rgb[2])
	var colour_idx: int = int(modern_assets.colour_packed_indices.get(packed_rgb,-1))
	if colour_idx < 0:
		colour_idx = modern_assets.colour_indices[modern_assets.colour_key(rgb)]
	var facet_kind := float(facet.get("kind",20))
	var material_uv:=Vector2(colour_idx,facet_kind+_owner*32)
	var pts: Array = facet.points
	var n := pts.size()
	if n == 0: return
	var base := _surface_vcount
	_surface_vcount = base + n
	_reserve_surface(_surface_vcount)
	var has_flat := facet.has("flat_source_layer")
	var flat_layer := float(facet.flat_source_layer) if has_flat else 0.0
	var rfam := int(facet.get("realism_family",0)) if has_flat else 0
	var rfam_off := 128.0 + float(rfam) * 512.0
	for i in n:
		var point: Array = pts[i]
		_surface_vertices[base + i] = Vector3(float(point[0]) * INV_DISPLAY_SCALE, float(point[2]) * INV_DISPLAY_SCALE, -float(point[1]) * INV_DISPLAY_SCALE)
		_surface_materials[base + i] = material_uv
		# Verified crew U is -30..45 and V is -90..25. A 512-wide band
		# carries the family independently of owner-packed kind precision.
		# The vertex shader restores integer painter depth before interpolation.
		if has_flat:
			_effect_uvs[base + i] = Vector2(flat_layer+clampf((float(point[3])+512.0)/1024.0,0.001,0.999),float(point[4])+rfam_off) if rfam>0 and point.size()==5 else Vector2(flat_layer,0)
		else:
			_effect_uvs[base + i] = Vector2(point[3],point[4]) if point.size()==5 else Vector2.ZERO
	modern_triangle_count += n/3
	if facet_kind>20.1 and facet_kind<20.3: modern_running_gear_triangles += n/3

func _add_tree(points: Array, variant: float = 0.5) -> void:
	var n := points.size()
	if n == 0: return
	var base := _surface_vcount
	_surface_vcount = base + n
	_reserve_surface(_surface_vcount)
	var mat_uv := Vector2(variant, 21 + _owner * 32)
	for i in n:
		var point: Array = points[i]
		_surface_vertices[base + i] = Vector3(float(point[0]) * INV_DISPLAY_SCALE, float(point[2]) * INV_DISPLAY_SCALE, -float(point[1]) * INV_DISPLAY_SCALE)
		_surface_materials[base + i] = mat_uv
		_effect_uvs[base + i] = Vector2(point[3], point[4])

func _prewarm_modern() -> bool:
	if _groundlight_shader==null:return false
	# SceneTree._initialize invokes this before its nodes enter the tree.
	# A rendering-server-only target therefore warms production cold startup
	# as well as deferred tests, without modifying the active source scene.
	var warm := RenderingServer.viewport_create()
	var scenario := RenderingServer.scenario_create()
	var warm_camera := RenderingServer.camera_create()
	RenderingServer.viewport_set_size(warm,64,64)
	RenderingServer.viewport_set_transparent_background(warm,true)
	RenderingServer.viewport_set_scenario(warm,scenario)
	RenderingServer.viewport_attach_camera(warm,warm_camera)
	RenderingServer.camera_set_perspective(warm_camera,75.0,0.05,16.0)
	RenderingServer.viewport_set_update_mode(warm,RenderingServer.VIEWPORT_UPDATE_ALWAYS)
	RenderingServer.viewport_set_active(warm,true)
	var arrays:=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=PackedVector3Array([Vector3(-1,-1,-2),Vector3(1,-1,-2),Vector3(0,1,-2)])
	arrays[Mesh.ARRAY_TEX_UV]=PackedVector2Array([Vector2(0,52),Vector2(0,52),Vector2(0,52)])
	arrays[Mesh.ARRAY_TEX_UV2]=PackedVector2Array([Vector2.ZERO,Vector2.ZERO,Vector2.ZERO])
	var mesh:=ArrayMesh.new()
	# A palette flash switches the whole pass to the original painter shader.
	# Its depth state differs from both daylight and the Modern smoke fallback.
	var programs:Array=[SurfaceShader,_modern_shader,_groundlight_shader,ModernOwnership.ShaderSource]
	if tactical_vehicle_assets.ready:programs.append(TacticalVehicleShader)
	programs.append(TacticalEffects.ShaderSource)
	programs.append(TacticalLight.DepthShader)
	programs.append(TacticalLight.SunShader)
	var mask:=Image.create(1,1,false,Image.FORMAT_RGBA8)
	mask.fill(Color(1.0/255.0,0,8.0/255.0,1))
	var ownership_texture:=ImageTexture.create_from_image(mask)
	var roots:=Image.create(2,1,false,Image.FORMAT_RGBAF)
	roots.set_pixel(0,0,Color(1,0,0.37,0));roots.set_pixel(1,0,Color(0.5,0.5,0.5,-1))
	var roots_texture:=ImageTexture.create_from_image(roots)
	var terrain:=Image.create(2,1,false,Image.FORMAT_RGBA8);terrain.fill(Color.WHITE)
	var terrain_texture:=ImageTexture.create_from_image(terrain)
	var instance:=RenderingServer.instance_create()
	RenderingServer.instance_set_base(instance,mesh.get_rid())
	RenderingServer.instance_set_scenario(instance,scenario)
	RenderingServer.instance_set_transform(instance,Transform3D.IDENTITY)
	var complete:=true
	for shader in programs:
		var material:=ShaderMaterial.new()
		material.shader=shader
		var label:="ownership"
		arrays[Mesh.ARRAY_TEX_UV]=PackedVector2Array([Vector2(0,52),Vector2(0,52),Vector2(0,52)])
		if shader==SurfaceShader:
			label="source-palette-fallback"
			arrays[Mesh.ARRAY_TEX_UV]=PackedVector2Array([Vector2.ZERO,Vector2.ZERO,Vector2.ZERO])
			material.set_shader_parameter("source_dimensions",Vector2(320,200))
			material.set_shader_parameter("material_patterns",terrain_texture)
			material.set_shader_parameter("pattern_width",2.0)
		elif shader==_modern_shader or shader==_groundlight_shader:
			label="tactical-daylight" if shader==_groundlight_shader else "tactical-smoke-surface"
			material.set_shader_parameter("modern_colours",modern_assets.colour_texture)
			material.set_shader_parameter("modern_colour_count",float(modern_assets.colour_indices.size()))
			# Exercise the production Tactical controls, not the defaults that
			# leave modern_active false. Smoke removes the observed blue horizon
			# and selects the fallback surface program at its first visible frame.
			material.set_shader_parameter("modern_active",true)
			material.set_shader_parameter("tactical_landscape",true)
			material.set_shader_parameter("detail_levels",17.0)
			material.set_shader_parameter("camera_basis_ready",true)
			material.set_shader_parameter("camera_to_local",Basis.IDENTITY)
			material.set_shader_parameter("world_origin",Vector3(0,0,64))
			material.set_shader_parameter("source_ownership",ownership_texture)
			material.set_shader_parameter("source_horizon_line",Vector3(0,1,0) if shader==_groundlight_shader else Vector3.ZERO)
			material.set_shader_parameter("tactical_realism_ready",tactical_material_atlas!=null)
			if tactical_material_atlas!=null:material.set_shader_parameter("tactical_realism_atlas",tactical_material_atlas)
			var warm_atlas:bool=shader==_groundlight_shader and tactical_landscape and modern_assets.ensure_tactical_trees()!=null
			if warm_atlas:material.set_shader_parameter("modern_tree",modern_assets.tactical_tree_texture)
			elif modern_assets.tree_texture!=null:material.set_shader_parameter("modern_tree",modern_assets.tree_texture)
			material.set_shader_parameter("tactical_tree_atlas_ready",warm_atlas)
			material.set_shader_parameter("tactical_material_ready",tactical_material_textures.size()==3)
			for name in tactical_material_textures:material.set_shader_parameter("tactical_"+str(name)+"_detail",tactical_material_textures[name])
		elif shader==TacticalVehicleShader:
			label="tactical-vehicle"
			material.set_shader_parameter("tactical_vehicle_albedo",tactical_vehicle_assets.albedo_atlas)
			material.set_shader_parameter("tactical_vehicle_normal",tactical_vehicle_assets.normal_atlas)
			material.set_shader_parameter("tactical_vehicle_orm",tactical_vehicle_assets.orm_atlas)
			material.set_shader_parameter("source_ownership",ownership_texture)
			material.set_shader_parameter("instance_owner",1.0)
			material.set_shader_parameter("camera_basis_ready",true)
			material.set_shader_parameter("camera_to_local",Basis.IDENTITY)
			material.set_shader_parameter("world_origin",Vector3(0,0,64))
			material.set_shader_parameter("source_group",true)
			material.set_shader_parameter("source_group_basis",Basis(Vector3(64,0,0),Vector3(0,0,64),Vector3(0,-64,0)))
		elif shader==TacticalEffects.ShaderSource:
			label="tactical-particles"
			arrays[Mesh.ARRAY_TEX_UV]=PackedVector2Array([Vector2(-1,-1),Vector2(1,-1),Vector2(0,1)])
			material.set_shader_parameter("source_ownership",ownership_texture)
			material.set_shader_parameter("allowed_terrain",terrain_texture)
			material.set_shader_parameter("owner_count",2.0)
			material.set_shader_parameter("roots",roots_texture)
			material.set_shader_parameter("root_width",2.0)
			material.set_shader_parameter("plume_phase",0.3)
		else:
			if shader==TacticalLight.DepthShader:label="tactical-light-depth"
			arrays[Mesh.ARRAY_TEX_UV]=PackedVector2Array([Vector2(1.0/255.0,0),Vector2(1.0/255.0,0),Vector2(1.0/255.0,0)])
			if shader==TacticalLight.SunShader:
				# The sun caster must pass its own validation: the centre point
				# projects onto the 1x1 mask, whose owner ID 1 matches the UV bytes.
				label="tactical-sun"
				material.set_shader_parameter("source_ownership",ownership_texture)
				material.set_shader_parameter("source_center",Vector2(0.5,0.5))
				material.set_shader_parameter("source_focal_pixels",1.0)
				material.set_shader_parameter("ids_compat",false)
		mesh.clear_surfaces();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		mesh.surface_set_material(0,material)
		var begin:=Time.get_ticks_usec()
		RenderingServer.force_draw(false);RenderingServer.force_sync()
		var image:=RenderingServer.texture_2d_get(RenderingServer.viewport_get_texture(warm))
		var admitted:bool=image!=null and image.get_size()==Vector2i(64,64) and image.get_pixel(32,32).a>0.01
		modern_prewarm_rows.append({"program":label,"render_usec":Time.get_ticks_usec()-begin,"admitted":admitted})
		complete=complete and admitted
	# Warm the half-res trace pass on transparent target, then feed its output
	# into the multiplicative bilateral upsample pass on an opaque target.
	var depth_texel:=Image.create(2,2,false,Image.FORMAT_RGBA8)
	var code:=1+int(floor(clampf((log(500.0)/log(2.0)-4.0)/14.0,0.0,1.0)*4194302.0+0.5))
	depth_texel.fill(Color8(code>>14,(code>>6)&255,(code&63)*4+2,255))
	var depth_texture:=ImageTexture.create_from_image(depth_texel)
	var trace_material:=ShaderMaterial.new()
	trace_material.shader=TacticalLight.LightShader
	trace_material.set_shader_parameter("source_depth",depth_texture)
	trace_material.set_shader_parameter("source_origin",Vector2.ZERO)
	trace_material.set_shader_parameter("source_dimensions",Vector2.ONE)
	trace_material.set_shader_parameter("source_center",Vector2(0.5,0.5))
	trace_material.set_shader_parameter("source_focal_pixels",1.0)
	trace_material.set_shader_parameter("camera_to_local",Basis.IDENTITY)
	trace_material.set_shader_parameter("eye_height",64.0)
	var quad_arrays:=[]
	quad_arrays.resize(Mesh.ARRAY_MAX)
	quad_arrays[Mesh.ARRAY_VERTEX]=PackedVector3Array([Vector3(-2,-2,-2),Vector3(2,-2,-2),Vector3(2,2,-2),Vector3(-2,-2,-2),Vector3(2,2,-2),Vector3(-2,2,-2)])
	quad_arrays[Mesh.ARRAY_TEX_UV]=PackedVector2Array([Vector2(0,0),Vector2(1,0),Vector2(1,1),Vector2(0,0),Vector2(1,1),Vector2(0,1)])
	quad_arrays[Mesh.ARRAY_TEX_UV2]=PackedVector2Array([Vector2.ZERO,Vector2.ZERO,Vector2.ZERO,Vector2.ZERO,Vector2.ZERO,Vector2.ZERO])
	mesh.clear_surfaces();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,quad_arrays)
	mesh.surface_set_material(0,trace_material)
	# The second draw takes the sun-view cast-shadow branch: a 2x2 sun map
	# whose caster lies a full range sun-ward of every receiver must darken it.
	var sun_texel:=Image.create(2,2,false,Image.FORMAT_RGBA8);sun_texel.fill(Color8(255,255,255,255))
	var sun_texture:=ImageTexture.create_from_image(sun_texel)
	# Cloud shade off for both draws: the cast-shadow admission needs a receiver
	# the cloud field cannot already hold at the shade floor.
	trace_material.set_shader_parameter("cloud_strength",0.0)
	for cascade in 2:
		trace_material.set_shader_parameter("sun_map%d"%cascade,sun_texture)
		trace_material.set_shader_parameter("sun_range%d"%cascade,1.0e6)
	var trace_begin:=Time.get_ticks_usec()
	var traced:Array[Color]=[]
	for sun in [false,true]:
		trace_material.set_shader_parameter("sun_ready",sun)
		RenderingServer.force_draw(false);RenderingServer.force_sync()
		var trace_image:=RenderingServer.texture_2d_get(RenderingServer.viewport_get_texture(warm))
		traced.append(trace_image.get_pixel(32,32) if trace_image!=null and trace_image.get_size()==Vector2i(64,64) else Color(0,0,0,0))
	var trace_pixel:Color=traced[1]
	var trace_admitted:bool=traced[0].a>0.5 and trace_pixel.a>0.5 and trace_pixel.r<traced[0].r-0.01
	modern_prewarm_rows.append({"program":"tactical-light-trace","render_usec":Time.get_ticks_usec()-trace_begin,"admitted":trace_admitted,"red":[traced[0].r,trace_pixel.r],"alpha":[traced[0].a,trace_pixel.a]})
	complete=complete and trace_admitted
	RenderingServer.viewport_set_transparent_background(warm,false)
	var light_texel:=Image.create(1,1,false,Image.FORMAT_RGBA8)
	light_texel.fill(trace_pixel if trace_admitted else Color(1,1,1,1))
	var light_buffer_tex:=ImageTexture.create_from_image(light_texel)
	var light_material:=ShaderMaterial.new()
	light_material.shader=TacticalLight.UpsampleShader
	light_material.set_shader_parameter("source_depth",depth_texture)
	light_material.set_shader_parameter("light_buffer",light_buffer_tex)
	light_material.set_shader_parameter("source_origin",Vector2.ZERO)
	light_material.set_shader_parameter("source_dimensions",Vector2.ONE)
	light_material.set_shader_parameter("source_center",Vector2(0.5,0.5))
	light_material.set_shader_parameter("source_focal_pixels",1.0)
	light_material.set_shader_parameter("camera_to_local",Basis.IDENTITY)
	light_material.set_shader_parameter("eye_height",64.0)
	mesh.clear_surfaces();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,quad_arrays)
	mesh.surface_set_material(0,light_material)
	var light_begin:=Time.get_ticks_usec()
	var shaded:Array[float]=[]
	for strength in [0.0,1.0]:
		light_material.set_shader_parameter("light_strength",strength)
		RenderingServer.force_draw(false);RenderingServer.force_sync()
		var light_image:=RenderingServer.texture_2d_get(RenderingServer.viewport_get_texture(warm))
		shaded.append(light_image.get_pixel(32,32).r if light_image!=null and light_image.get_size()==Vector2i(64,64) else -1.0)
	var light_admitted:bool=shaded[0]>0.0 and shaded[1]>=0.0 and shaded[1]<shaded[0]-0.01
	modern_prewarm_rows.append({"program":"tactical-light","render_usec":Time.get_ticks_usec()-light_begin,"admitted":light_admitted})
	complete=complete and light_admitted
	# The tree variant (screen-texture read) is bound only on passes with a tree;
	# compile it here so the first tree in view does not stall a frame.
	light_material.shader=TacticalLight.upsample_trees_shader()
	var tree_begin:=Time.get_ticks_usec()
	RenderingServer.force_draw(false);RenderingServer.force_sync()
	var tree_image:=RenderingServer.texture_2d_get(RenderingServer.viewport_get_texture(warm))
	var tree_admitted:bool=tree_image!=null and tree_image.get_size()==Vector2i(64,64) and tree_image.get_pixel(32,32).r<shaded[0]-0.01
	modern_prewarm_rows.append({"program":"tactical-light-trees","render_usec":Time.get_ticks_usec()-tree_begin,"admitted":tree_admitted})
	complete=complete and tree_admitted
	# Ground inside a refined vehicle's silhouette: the 1x1 mask's owner 1 is
	# marked refined, so the far-plane quad must pass its depth test and darken.
	var refined_table:=Image.create(2,1,false,Image.FORMAT_R8);refined_table.set_pixel(1,0,Color(1,0,0))
	var gap_material:=ShaderMaterial.new()
	gap_material.shader=TacticalLight.GapShader
	gap_material.set_shader_parameter("source_ownership",ownership_texture)
	gap_material.set_shader_parameter("refined_owners",ImageTexture.create_from_image(refined_table))
	gap_material.set_shader_parameter("light_buffer",light_buffer_tex)
	gap_material.set_shader_parameter("far_view",15.9)
	mesh.surface_set_material(0,gap_material)
	var gap_begin:=Time.get_ticks_usec()
	var gap_shaded:Array[float]=[]
	for strength in [0.0,1.0]:
		gap_material.set_shader_parameter("light_strength",strength)
		RenderingServer.force_draw(false);RenderingServer.force_sync()
		var gap_image:=RenderingServer.texture_2d_get(RenderingServer.viewport_get_texture(warm))
		gap_shaded.append(gap_image.get_pixel(32,32).r if gap_image!=null and gap_image.get_size()==Vector2i(64,64) else -1.0)
	var gap_admitted:bool=gap_shaded[0]>0.0 and gap_shaded[1]>=0.0 and gap_shaded[1]<gap_shaded[0]-0.01
	modern_prewarm_rows.append({"program":"tactical-light-gap","render_usec":Time.get_ticks_usec()-gap_begin,"admitted":gap_admitted})
	complete=complete and gap_admitted
	RenderingServer.viewport_set_active(warm,false)
	RenderingServer.free_rid(instance)
	RenderingServer.free_rid(warm_camera)
	RenderingServer.free_rid(warm)
	RenderingServer.free_rid(scenario)
	return complete
