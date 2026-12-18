extends SceneTree
## Compare both representations with the same authored source and camera inputs.
const Modern = preload("res://scripts/pc_modern_assets.gd")
const FRAME = {"clip":[0,0,319,199],"center":[160,100],"focal_pixels":192,"near_raw":16}

func _initialize() -> void:
	run.call_deferred()

func load_mapper(compact:bool) -> RefCounted:
	var art := Modern.new()
	art.mapping_only = compact
	var root_path := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	if not art.configure(art.load_catalogue(root_path)): return null
	return art

func run() -> void:
	var before := OS.get_static_memory_usage()
	var full = load_mapper(false)
	var first := OS.get_static_memory_usage()
	var lean = load_mapper(true)
	var second := OS.get_static_memory_usage()
	if not full or not lean or second-first >= first-before:
		push_error("Mapping catalogue failed to load or shrink")
		quit(1)
		return
	print("Mapper retained bytes: full ",first-before," lean ",second-first)
	var checks := 0
	var facets := 0
	var times := [0,0]
	for shape in full.models:
		var model:Dictionary = full.models[shape]
		for pid in model.faces:
			var face:Dictionary = model.faces[pid]
			if face.triangles.is_empty(): continue
			var root_id := -1
			for candidate in model.roots:
				if pid in model.roots[candidate]:
					root_id = candidate
					break
			if root_id < 0: continue
			var obj := {"shape_index":shape,"root":root_id}
			for depth in [4096.0,160.0,16.0]:
				var points := []
				for v in face.source:
					points.append([v[0]*0.8+v[1]*0.6,depth-v[0]*0.6+v[1]*0.8,v[2]])
				var poly := {"primitive":pid,"fill_mode":1,"camera_vertices":points}
				for phase in [NAN,37.25,-1234.5]:
					var results := [[],[]]
					for i in [checks%2,1-checks%2]:
						var art = full if i==0 else lean
						var start := Time.get_ticks_usec()
						results[i] = art.mapping(obj,poly,FRAME,Modern.PC_PALETTE,false,phase,false)
						times[i] += Time.get_ticks_usec()-start
					if var_to_bytes(results[0]) != var_to_bytes(results[1]):
						push_error("Mapping changed at shape %s, primitive %s" % [shape,pid])
						quit(1)
						return
					facets += results[0].size()
					checks += 1
	if facets == 0:
		quit(1)
		return
	print("Mapped facets ",facets," CPU us full / lean ",times)
	print("MAPPER_MEMORY: %d checks, 0 errors" % checks)
	quit()
