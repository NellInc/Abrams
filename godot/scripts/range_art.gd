extends RefCounted
## Read-only art inputs. No guest actors, frame, command transport or playback.
const Surface = preload("res://scripts/range_vehicle.gdshader")
const Roster = preload("res://scripts/pc_tactical_vehicle_assets.gd")
const FieldPanel = preload("res://scripts/pc_tactical_panel.gd")
const Effects = preload("res://scripts/pc_effect_art.gd")
const AIRCRAFT_UNIT := 0.0232
const SHAPES := [115,117,119,121]
# Real widths in metres. Length and height follow from the model.
const WIDTH := {115:3.30, 117:3.42, 119:3.58, 121:3.58, 125:3.66}
var roster: RefCounted
var terrain: Texture2D
var effects: RefCounted
var _contact_mesh: PlaneMesh

class PastureActor extends Node3D:
	var coat: ShaderMaterial
	var seconds:=0.0

	func advance(delta: float) -> void:
		if not is_finite(delta) or delta<=0.0: return
		seconds=fposmod(seconds+minf(delta,0.1),16.0)
		coat.set_shader_parameter("pasture_seconds",seconds)

# Render-only observer. The exercise roster stays unchanged.
class CabinActor extends Node3D:
	const Crew = preload("res://scripts/hind_crew.gd")
	var crew := Crew.new()
	var shell: MeshInstance3D
	var pivot := Crew.NECK
	var tripo_anim: Array[Dictionary] = []
	var rotor_seconds := 0.0

	func _process(delta: float) -> void:
		var camera := get_viewport().get_camera_3d()
		if not camera or not is_visible_in_tree(): return
		if is_finite(delta) and delta > 0.0 and not tripo_anim.is_empty():
			rotor_seconds = fposmod(rotor_seconds + minf(delta, 0.1), 3600.0)
		var local := shell.global_transform.affine_inverse()
		var direction := local*camera.global_position-pivot
		if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
			direction = local.basis*camera.global_basis.z
		crew.observe(direction)
		crew.advance(delta)
		for anim: Dictionary in tripo_anim:
			var part_name: String = str(anim.name)
			var rest: Transform3D = anim.rest
			var rot := Basis.IDENTITY
			if part_name == "main_rotor":
				rot = Basis(Vector3.UP, rotor_seconds * 8.5)
			elif part_name == "tail_rotor":
				rot = Basis(Vector3.RIGHT, rotor_seconds * 26.0)
			elif part_name == "copilot_head" or part_name == "passenger_head":
				rot = Basis.from_euler(Vector3(-crew.gaze.y, crew.gaze.x, 0.0), EULER_ORDER_YXZ)
			elif part_name == "gunner_head":
				var phase := fposmod(rotor_seconds, 24.0) * 0.261799388
				var s3 := sin(phase * 3.0 - 0.8)
				var t3 := clampf((s3 - 0.38) / 0.57, 0.0, 1.0)
				var glance := t3 * t3 * (3.0 - 2.0 * t3)
				var s4 := sin(phase * 4.0 + 0.2)
				var t4 := clampf((s4 - 0.6) / 0.4, 0.0, 1.0)
				var nod := t4 * t4 * (3.0 - 2.0 * t4)
				rot = Basis.from_euler(Vector3(0.04 + 0.11 * nod, 0.14 - 0.26 * glance + 0.025 * sin(phase * 5.0), 0.0), EULER_ORDER_YXZ)
			var xf := Transform3D(rest.basis * rot, rest.origin)
			for mat: ShaderMaterial in anim.materials:
				mat.set_shader_parameter("node_basis", xf.basis)
				mat.set_shader_parameter("node_origin", xf.origin)

func load_standalone() -> void:
	var directory := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	FieldPanel.load_sources(directory)
	effects = Effects.new()
	effects.load_assets(directory)
	roster = Roster.new()
	roster.gpu_only = true
	if roster.load_material_textures(directory) and roster.load_realism_atlas(directory):
		terrain = roster.material_atlas
	if roster.load_detail(directory):
		if roster.tripo_pack.available and 2 in roster.tripo_pack.available_tiers:
			roster.set_model_quality(2)
		roster.release_cpu_geometry()

func _tripo_model(shape: int) -> Node3D:
	var rec: Dictionary = roster.tripo_pack.get_shape(shape)
	if rec.is_empty(): return null
	var bounds: AABB = rec.dos_aabb
	if bounds.size.x <= 0.0: return null
	var actor: Node3D
	if shape == 157:
		actor = PastureActor.new()
	else:
		actor = CabinActor.new() if bool(rec.get("has_cabin", false)) else Node3D.new()
	actor.set_meta("tactical_shape", shape)
	var unit: float = 0.02 if shape == 157 else WIDTH.get(shape,3.5) / bounds.size.x
	if shape in [163, 164]: unit = AIRCRAFT_UNIT
	var basis := Basis(Vector3.RIGHT, -PI / 2.0).scaled(Vector3.ONE * unit)
	var foot := Vector3(bounds.get_center().x, bounds.get_center().y if shape == 157 else 0.0, bounds.position.z)
	if shape in [163, 164]: foot = Vector3.ZERO
	var part_xf := Transform3D(basis, -(basis * foot))
	var pack = roster.tripo_pack
	for part: Dictionary in rec.parts:
		var mi := MeshInstance3D.new()
		mi.mesh = part.mesh
		mi.custom_aabb = bounds
		mi.transform = part_xf
		var part_mats: Array[ShaderMaterial] = []
		for s in part.surfaces.size():
			var mat := ShaderMaterial.new()
			pack.bind_surface_material(mat, part.surfaces[s], rec, part.rest_transform, true)
			mi.set_surface_override_material(s, mat)
			part_mats.append(mat)
		actor.add_child(mi)
		if actor is CabinActor and str(part.name) in ["main_rotor", "tail_rotor", "copilot_head", "gunner_head", "passenger_head"]:
			actor.tripo_anim.append({"name": str(part.name), "rest": part.rest_transform, "materials": part_mats})
	if actor is PastureActor:
		var cow_data: Dictionary = pack.get_animated_cow()
		var c_mat := ShaderMaterial.new()
		c_mat.shader = Surface
		roster.bind_finish(c_mat, 157)
		var bank: Array = roster.bank_for_shape(157)
		if bank.size() >= 3:
			c_mat.set_shader_parameter("tactical_vehicle_albedo", bank[0])
			c_mat.set_shader_parameter("tactical_vehicle_normal", bank[1])
			c_mat.set_shader_parameter("tactical_vehicle_orm", bank[2])
		if not cow_data.is_empty():
			c_mat.set_shader_parameter("farm_skin", true)
			c_mat.set_shader_parameter("cow_albedo", cow_data.albedo)
			var c_mi := MeshInstance3D.new()
			c_mi.mesh = cow_data.mesh
			c_mi.material_override = c_mat
			c_mi.transform = part_xf
			actor.add_child(c_mi)
		actor.coat = c_mat
		return actor
	if actor is CabinActor:
		actor.shell = actor.get_child(0) as MeshInstance3D
		actor.pivot = CabinActor.Crew.pivot(shape, true)
	var contact := MeshInstance3D.new()
	if not _contact_mesh:
		_contact_mesh = PlaneMesh.new()
		_contact_mesh.size = Vector2(4.2, 7.5)
		_contact_mesh.material = _contact_material()
	contact.mesh = _contact_mesh
	contact.position.y = 0.018
	contact.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	contact.set_meta("contact", true)
	actor.add_child(contact)
	return actor

func model(shape: int) -> Node3D:
	if not roster or not roster.ready: return null
	if roster.has_tripo_shape(shape):
		var hd := _tripo_model(shape)
		if hd != null: return hd
	if not roster.gpu_groups.has(shape): return null
	var bank: Array = roster.bank_for_shape(shape)
	if bank.size() < 3: return null
	# Each root is an alternative assembly. Never draw multiple poses together.
	var meshes: Array[ArrayMesh] = []
	for primitives: Array in roster.models[shape].roots.values():
		var selected: Array[ArrayMesh] = []
		for group: Dictionary in roster.gpu_groups[shape].values():
			if group.primitives.all(func(pid): return pid in primitives):
				selected.append(group.mesh)
		if selected.size() > meshes.size(): meshes = selected
	if meshes.is_empty(): return null
	var bounds := meshes[0].get_aabb()
	for mesh in meshes: bounds = bounds.merge(mesh.get_aabb())
	if bounds.size.x <= 0.0: return null
	var material := ShaderMaterial.new()
	material.shader = Surface
	material.set_shader_parameter("hind_skin",shape in [163,164])
	roster.bind_finish(material,shape)
	material.set_shader_parameter("tactical_vehicle_albedo",bank[0])
	material.set_shader_parameter("tactical_vehicle_normal",bank[1])
	material.set_shader_parameter("tactical_vehicle_orm",bank[2])
	var actor: Node3D
	if shape==157:
		var farm:=PastureActor.new()
		farm.coat=material
		actor=farm
	else:
		actor=CabinActor.new() if shape in [163,164] or shape in CabinActor.Crew.ROAD else Node3D.new()
	actor.set_meta("tactical_shape",shape)
	var unit:float = 0.02 if shape==157 else WIDTH.get(shape,3.5)/bounds.size.x
	# Detached debris extends beyond the right track. Centre the chassis
	# on the former actor and keep its width independent of loose parts.
	var wreck: bool = shape-1 in roster.WRECK_ART
	if wreck: unit = WIDTH.get(shape-1,3.5)/80.0
	if shape in [163,164]:unit=AIRCRAFT_UNIT
	var basis := Basis(Vector3.RIGHT,-PI/2.0).scaled(Vector3.ONE*unit)
	var foot := Vector3(0.0 if wreck else bounds.get_center().x,bounds.get_center().y if shape==157 else 0.0,bounds.position.z)
	# The airborne pose and the separating sections share a centre pivot.
	if shape in [163,164]:foot=Vector3.ZERO
	for mesh in meshes:
		var part := MeshInstance3D.new()
		part.mesh = mesh
		part.material_override = material
		part.transform = Transform3D(basis,-(basis*foot))
		actor.add_child(part)
	if actor is PastureActor: return actor
	if actor is CabinActor:
		actor.shell = actor.get_child(0) as MeshInstance3D
		actor.pivot=CabinActor.Crew.pivot(shape)
		actor.crew.bind(material)
	# A small feathered footprint remains when directional shadows fade.
	var contact := MeshInstance3D.new()
	if not _contact_mesh:
		_contact_mesh = PlaneMesh.new()
		_contact_mesh.size = Vector2(4.2,7.5)
		_contact_mesh.material = _contact_material()
	contact.mesh = _contact_mesh
	contact.position.y = 0.018
	contact.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	contact.set_meta("contact",true)
	actor.add_child(contact)
	return actor

static func _contact_material() -> StandardMaterial3D:
	var shade := StandardMaterial3D.new()
	shade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var falloff := GradientTexture2D.new()
	falloff.fill = GradientTexture2D.FILL_RADIAL
	falloff.fill_from = Vector2(0.5,0.5)
	falloff.fill_to = Vector2(1,0.5)
	falloff.gradient = Gradient.new()
	falloff.gradient.colors = PackedColorArray([Color(0.02,0.04,0.02,0.72),Color(0.02,0.04,0.02,0)])
	shade.albedo_texture = falloff
	return shade

func plume(hit: bool, smoke: bool) -> Sprite3D:
	if not effects or not effects.loaded or not effects.atlas: return null
	var tile := 2 if smoke else 0 if hit else 1
	var sprite := Sprite3D.new()
	sprite.texture = effects.atlas
	sprite.region_enabled = true
	sprite.region_rect = Rect2(tile*Effects.STRIDE+Effects.PAD,Effects.PAD,Effects.TILE,Effects.TILE)
	sprite.pixel_size = 3.0/Effects.TILE
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.position.y = 0.85
	return sprite
