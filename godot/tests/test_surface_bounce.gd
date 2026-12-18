extends SceneTree
## Headless regression: no viewport, physics world or user preferences needed.
const Field = preload("res://scripts/field_layer.gd")
const VehicleSurface = preload("res://scripts/range_vehicle.gdshader")

func _initialize() -> void:
	var field := Field.new()
	var bounce = field.bounce
	var parts: Array[MeshInstance3D] = []
	var cube := BoxMesh.new()
	for i in 2:
		var part := MeshInstance3D.new()
		var skin := ShaderMaterial.new()
		skin.shader = VehicleSurface
		part.material_override = skin
		part.mesh = cube
		part.position.x = 2.0 * i
		field.add_child(part)
		parts.append(part)
		bounce.register(part, part.transform, Vector3.ZERO)
	assert(bounce.cache.is_empty())
	var start := Vector3(0.51, 0, 0)
	for quality in [1, 2]:
		bounce.quality = quality
		for part in parts:
			bounce.register(part, part.transform, Vector3.ZERO)
		assert(bounce.builds == 1)
		assert(bounce.surfaces.size() == 2)
		var mat := parts[0].material_override as ShaderMaterial
		var receiver: Dictionary = bounce.surfaces[mat]
		assert(mat.get_shader_parameter("patch_count") == quality * 8)
		assert(bounce._blocked(receiver, start, Vector3(-2, 0, 0)))
		assert(not bounce._blocked(receiver, start, Vector3(1, 0, 0)))
		# Second instance of the same mesh shadows only the High path.
		assert(bounce._blocked(receiver, start, Vector3(4, 0, 0)) == (quality == 2))
	var left: Vector3 = bounce._ground(field, Vector3(2.599, 0, 90))
	var right: Vector3 = bounce._ground(field, Vector3(2.601, 0, 90))
	assert(left.distance_to(right) < 0.001)
	assert(left.distance_to(bounce._ground(field, Vector3(6, 0, 90))) > 0.05)
	bounce.quality = 0
	assert(bounce.surfaces.is_empty() and bounce.cache.is_empty())
	for part in parts:
		assert(part.material_override.get_shader_parameter("patch_count") == 0)
	field.free()
	print("SURFACE_BOUNCE: 18 checks, 0 errors")
	quit()
