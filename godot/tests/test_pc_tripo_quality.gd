extends SceneTree
## Verification + real GPU benchmark for Abrams multi-tier Tripo H3.5 Model Quality
## (Standard 8k / High 45k·2K / Ultra 100k·4K / Maximum 300k·8K).
const VehicleAssets = preload("res://scripts/pc_tactical_vehicle_assets.gd")
const PlayMenu = preload("res://scripts/pc_play_menu.gd")
const RangeArt = preload("res://scripts/range_art.gd")
const TripoPack = preload("res://scripts/pc_tactical_tripo.gd")

var checks := 0
var failures: Array[String] = []

func check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures.append(msg)
		printerr("FAIL: ", msg)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var root_dir := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var args := OS.get_cmdline_user_args()
	var do_gpu := "--gpu-bench" in args and DisplayServer.get_name() != "headless"

	# 1. Verify manifest & multi-tier availability
	var assets := VehicleAssets.new()
	assets.gpu_only = true
	check(assets.load_detail(root_dir), "base roster + tripo manifest load")
	check(assets.tripo_pack.available, "tripo pack available")
	check(assets.tripo_pack.available_tiers == [0, 1, 2, 3], "all 4 tiers [0,1,2,3] advertised")
	check(assets.model_quality == 0, "bare VehicleAssets defaults to 0 (preserves existing schema-3 tests)")

	# 2. Verify PlayMenu Model Quality preference & persistence
	var tmp_cfg := OS.get_user_data_dir().path_join("test_tripo_quality.cfg")
	if FileAccess.file_exists(tmp_cfg): DirAccess.remove_absolute(tmp_cfg)
	var menu := PlayMenu.new()
	menu.config_path = ""
	menu.quality_config_path = tmp_cfg
	menu.model_quality_tiers = assets.tripo_pack.available_tiers.duplicate()
	check(menu.load_quality_settings(), "load default quality settings")
	check(menu.model_quality == 2, "desktop default model quality is Ultra (2)")
	check(menu.choose_model_quality(3), "switch to Maximum (300k · 8K)")
	check(menu.model_quality == 3, "model_quality updated to 3")
	var menu2 := PlayMenu.new()
	menu2.config_path = ""
	menu2.quality_config_path = tmp_cfg
	menu2.model_quality_tiers = assets.tripo_pack.available_tiers.duplicate()
	check(menu2.load_quality_settings(), "reload saved model quality")
	check(menu2.model_quality == 3, "Maximum (3) persisted across reload")
	check(not menu2.choose_model_quality(99), "invalid tier rejected")
	check(menu2.reset_quality(), "reset_quality succeeds")
	check(menu2.model_quality == 2, "reset_quality restores Ultra (2)")
	menu.free()
	menu2.free()
	if FileAccess.file_exists(tmp_cfg): DirAccess.remove_absolute(tmp_cfg)

	# 3. Verify lazy loading, animated parts, and cache eviction across High / Ultra / Maximum
	var key_shapes := [125, 163, 159, 137, 141, 143, 157, 121, 161, 162, 155, 47]
	for lvl in [1, 2, 3]:
		check(assets.set_model_quality(lvl), "set_model_quality(%d)" % lvl)
		check(assets.tripo_pack._cache.is_empty(), "cache cleared on tier switch to %d" % lvl)
		var t0 := Time.get_ticks_usec()
		var loaded_tris := 0
		for sid in [125, 163, 159, 137, 157]:
			var rec: Dictionary = assets.tripo_pack.get_shape(sid)
			check(not rec.is_empty(), "tier %d loaded shape %d" % [lvl, sid])
			loaded_tris += int(rec.get("triangles", 0))
			if sid == 163:
				var pnames: Array = rec.parts.map(func(p): return str(p.name))
				for req in ["main_rotor", "tail_rotor", "copilot_head", "gunner_head"]:
					check(req in pnames, "tier %d Hind has node %s (found %s)" % [lvl, req, str(pnames)])
			elif sid == 137:
				var pnames: Array = rec.parts.map(func(p): return str(p.name))
				check("passenger_head" in pnames, "tier %d BTR-70 has passenger_head" % lvl)
		var load_ms := (Time.get_ticks_usec() - t0) / 1000.0
		print("TIER_LOAD level=%d (%s) 5_hero_shapes_tris=%d load_ms=%.1f" % [lvl, TripoPack.QUALITY_NAMES[lvl], loaded_tris, load_ms])

	# Verify LRU cap on Maximum (limit = 10)
	for sid in key_shapes:
		var r: Dictionary = assets.tripo_pack.get_shape(sid)
		check(not r.is_empty(), "max tier loaded shape %d" % sid)
	check(assets.tripo_pack._cache.size() <= 10, "Maximum tier LRU cache bounded <= 10 (got %d)" % assets.tripo_pack._cache.size())
	assets.tripo_pack.clear_cache()

	# 4. Real Metal GPU render & FPS benchmark across all 4 tiers!
	if do_gpu:
		var range_art := RangeArt.new()
		range_art.roster = assets
		var vp := SubViewport.new()
		vp.size = Vector2i(960, 540)
		vp.own_world_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		vp.msaa_3d = Viewport.MSAA_4X
		root.add_child(vp)

		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.54, 0.65, 0.78)
		var we := WorldEnvironment.new()
		we.environment = env
		vp.add_child(we)

		var cam := Camera3D.new()
		cam.fov = 38.0
		cam.position = Vector3(0.0, 4.6, 13.5)
		vp.add_child(cam)
		cam.look_at(Vector3(0.0, 1.3, -1.5), Vector3.UP)
		cam.make_current()

		var stage := Node3D.new()
		vp.add_child(stage)

		var placements := [
			[125, Vector3(-4.2, 0.0, 2.5),  0.45],
			[121, Vector3( 0.0, 0.0, 2.0), -0.35],
			[137, Vector3( 4.2, 0.0, 2.5), -0.55],
			[159, Vector3(-5.8, 0.0,-3.5),  0.65],
			[141, Vector3( 5.8, 0.0,-3.5), -0.65],
			[157, Vector3( 0.0, 0.0,-8.5),  0.15],
			[163, Vector3( 0.8, 4.6,-2.5),  0.40],
		]

		var shots: Array[Image] = []
		for lvl in [0, 1, 2, 3]:
			for c in stage.get_children():
				c.queue_free()
			await process_frame
			assets.set_model_quality(lvl)
			var t_load := Time.get_ticks_usec()
			var farm_actor: RangeArt.PastureActor = null
			for row in placements:
				var sid: int = int(row[0])
				var actor := range_art.model(sid)
				check(actor != null, "GPU tier %d built range model %d" % [lvl, sid])
				if actor != null:
					actor.position = row[1]
					actor.rotation.y = float(row[2])
					stage.add_child(actor)
					if actor is RangeArt.PastureActor:
						farm_actor = actor
			var build_ms := (Time.get_ticks_usec() - t_load) / 1000.0
			# Warmup 6 frames
			for _w in 6:
				if farm_actor != null: farm_actor.advance(0.033)
				await process_frame
			# Measure 30 rendered frames
			var dts: Array[float] = []
			var prev := Time.get_ticks_usec()
			for _f in 30:
				if farm_actor != null: farm_actor.advance(0.016)
				await process_frame
				var now := Time.get_ticks_usec()
				dts.append((now - prev) / 1000.0)
				prev = now
			dts.sort()
			var med_ms: float = dts[dts.size() / 2]
			var p95_ms: float = dts[int(dts.size() * 0.95)]
			var fps := 1000.0 / maxf(med_ms, 0.01)
			print("GPU_BENCH tier=%d (%s) | build_7_actors_ms=%.1f | median_ms=%.2f (%.1f FPS) | p95_ms=%.2f" % [lvl, TripoPack.QUALITY_NAMES[lvl], build_ms, med_ms, fps, p95_ms])
			shots.append(vp.get_texture().get_image())

		# Composite 2x2 QA sheet (Standard | High / Ultra | Maximum)
		var out_img := Image.create(960 * 2, 540 * 2, false, Image.FORMAT_RGBA8)
		for idx in shots.size():
			var im := shots[idx]
			im.convert(Image.FORMAT_RGBA8)
			out_img.blit_rect(im, Rect2i(0, 0, 960, 540), Vector2i((idx % 2) * 960, (idx / 2) * 540))
		var out_p := root_dir.path_join("artifacts/tripo35-pilot-20261218/retopo/godot_4tier_benchmark_qa.png")
		out_img.save_png(out_p)
		print("SAVED_GPU_QA: ", out_p)
		vp.queue_free()

	print("TRIPO_QUALITY_TEST: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
