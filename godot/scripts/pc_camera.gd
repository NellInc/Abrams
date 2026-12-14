extends RefCounted
## Original camera matrix and asymmetric projection. Display scaling is handled
## outside the 3D viewport so the original rectangular pixels stay consistent.
const WorldView = preload("res://scripts/pc_world_view.gd")

static func _is_finite_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func _is_finite_array(value: Variant, expected_size: int) -> bool:
	if not value is Array or value.size() != expected_size:
		return false
	for item: Variant in value:
		if not _is_finite_number(item):
			return false
	return true

static func apply(camera: Camera3D, frame: Dictionary, anchor: Vector3) -> Vector2i:
	if camera == null or not anchor.is_finite():
		return Vector2i.ZERO
	var raw_values: Variant = frame.get("matrix_q14_columns")
	var raw_clip: Variant = frame.get("clip")
	var raw_center: Variant = frame.get("center")
	var raw_world_position: Variant = frame.get("world_position_raw")
	var raw_focal: Variant = frame.get("focal_pixels")
	var raw_near: Variant = frame.get("near_raw")
	if not _is_finite_array(raw_values, 9) or not _is_finite_array(raw_clip, 4) or not _is_finite_array(raw_center, 2) or not _is_finite_array(raw_world_position, 3):
		return Vector2i.ZERO
	if not _is_finite_number(raw_focal) or not _is_finite_number(raw_near):
		return Vector2i.ZERO
	var values: Array = raw_values
	var clip: Array = raw_clip
	# Enforce the compositor's inclusive source-pixel bounds before this
	# extent can size any render target or change the live projection.
	for edge in clip:
		if float(edge)!=floorf(float(edge)): return Vector2i.ZERO
	if clip[0]<0 or clip[1]<0 or clip[2]>=320 or clip[3]>=200 or clip[0]>clip[2] or clip[1]>clip[3]:
		return Vector2i.ZERO
	var center: Array = raw_center
	var world_position_raw: Array = raw_world_position
	var focal: float = float(raw_focal)
	var near_plane: float = float(raw_near) / WorldView.DISPLAY_SCALE
	var dimensions := Vector2i(int(clip[2]) - int(clip[0]) + 1, int(clip[3]) - int(clip[1]) + 1)
	if focal <= 0.0 or not is_finite(near_plane) or near_plane <= 0.0 or near_plane >= 2048.0 or dimensions.x < 1 or dimensions.y < 1:
		return Vector2i.ZERO
	var matrix := Basis(Vector3(float(values[0]), float(values[1]), float(values[2])) / 16384.0,
		Vector3(float(values[3]), float(values[4]), float(values[5])) / 16384.0,
		Vector3(float(values[6]), float(values[7]), float(values[8])) / 16384.0)
	var det: float = matrix.determinant()
	if not is_finite(det) or absf(det) <= 1e-6:
		return Vector2i.ZERO
	var axis := Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP)
	var camera_basis: Basis = (axis * matrix * axis.inverse()).inverse()
	var camera_position: Vector3 = WorldView.coordinates(world_position_raw) - anchor
	var factor: float = near_plane / focal
	var frustum_size: float = float(dimensions.y) * factor
	var offset := Vector2(((float(clip[0]) + float(clip[2]) + 1.0) * 0.5 - float(center[0])) * factor,
		(float(center[1]) - (float(clip[1]) + float(clip[3]) + 1.0) * 0.5) * factor)
	if not camera_basis.is_finite() or not camera_position.is_finite() or not is_finite(frustum_size) or frustum_size <= 0.0 or not offset.is_finite():
		return Vector2i.ZERO
	camera.basis = camera_basis
	camera.position = camera_position
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.set_frustum(frustum_size, offset, near_plane, 2048.0)
	return dimensions
