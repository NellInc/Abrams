extends SceneTree
## Audit one decoded model at a time. The production loader separately
## validates the entire catalogue, textures and source registry.
const Finish = preload("res://scripts/pc_tactical_mesh_finish.gd")
const Assets = preload("res://scripts/pc_tactical_vehicle_assets.gd")

func _initialize() -> void:
	var root_dir := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var path := root_dir.path_join("local-art/pc-tactical-roster-v1/catalog.json")
	if FileAccess.get_sha256(path) != Finish.CATALOGUE:
		printerr("Mesh audit requires the pinned Tactical roster")
		quit(2)
		return
	var raw := FileAccess.get_file_as_string(path)
	var cursor := raw.find('"models":[') + 10
	var end := raw.find('],"texture_contract":', cursor)
	var checked := 0
	while cursor < end:
		var next := raw.find('},{"shape_index":', cursor)
		var limit := next + 1 if next >= 0 else end
		var model: Dictionary = JSON.parse_string(raw.substr(cursor, limit-cursor))
		if checked >= Assets.SCENE_SHAPES.size() or model.shape_index != Assets.SCENE_SHAPES[checked] or not audit(model):
			printerr("Mesh audit failed at roster index ", checked)
			quit(1)
			return
		checked += 1
		cursor = limit + 1
	if checked != Assets.SCENE_SHAPES.size():
		quit(1)
		return
	print("PC_TACTICAL_MESH_FINISH: %d models, 0 errors" % checked)
	quit()

func audit(model: Dictionary) -> bool:
	var before: Array = model.triangles.duplicate(true)
	Finish.finish(model)
	if before.size() != model.triangles.size(): return false
	var remap := {}
	var moved := 0
	var affected := 0
	var peak := 0.0
	for i in before.size():
		var a: Dictionary = before[i]
		var b: Dictionary = model.triangles[i]
		var old: Array = a.vertices
		# All fields other than position, including UVs and primitive, stay exact.
		a.vertices = b.vertices
		if a != b: return false
		var points := PackedVector3Array()
		var result := PackedVector3Array()
		for k in 3:
			var p := Assets.vec(old[k])
			var q := Assets.vec(b.vertices[k])
			if not q.is_finite() or remap.get(p,q) != q: return false
			if not remap.has(p) and p != q: moved += 1
			remap[p] = q
			points.append(p)
			result.append(q)
			if p == q: continue
			peak = maxf(peak,p.distance_to(q))
			for axis in 3:
				# Existing aircraft allowances apply only to the original
				# extrema. No point can travel farther outside the source.
				for bounds: Dictionary in [model.bounds,model.source_bounds]:
					var low := minf(bounds.min[axis],old[k][axis])
					var high := maxf(bounds.max[axis],old[k][axis])
					if b.vertices[k][axis] < low-0.00001 or b.vertices[k][axis] > high+0.00001: return false
		if points == result: continue
		var original := (points[1]-points[0]).cross(points[2]-points[0])
		var normal := (result[1]-result[0]).cross(result[2]-result[0])
		if normal.dot(original) <= 0.0: return false
		affected += 1
	print("MESH %d %d %d %d %.5f" % [model.shape_index,before.size(),affected,moved,peak])
	return affected > 0 and moved > 0
