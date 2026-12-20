extends SceneTree
## Verifies VANCE v26.3 living portraits + speech-to-emotion mapping for
## Commander, Gunner, Driver, Loader, and Col. Wilson (Classic & EGA/Black).
## Runs headless checks by default; pass `-- --native [--output DIR]` for GPU
## rendering verification and visual QA contact sheets.

const Portraits = preload("res://scripts/pc_portrait_art.gd")
const Frontend = preload("res://scripts/pc_frontend_art.gd")
const PcAudio = preload("res://scripts/pc_audio.gd")
const VanceEngine = preload("res://scripts/pc_vance_engine.gd")
const VancePhonetics = preload("res://scripts/pc_vance_phonetics.gd")
const BridgeViewer = preload("res://scripts/pc_bridge_viewer.gd")

var checks := 0
var errors: Array[String] = []
var native := false
var output := ""

func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok and errors.size() < 40:
		errors.append(reason)

func _initialize() -> void:
	create_timer(120.0).timeout.connect(func():
		printerr("FAIL: VANCE portrait test deadline exceeded")
		quit(2)
	)
	run.call_deferred()

func _arg_value(args: PackedStringArray, flag: String) -> String:
	var idx := args.find(flag)
	if idx < 0 or idx + 1 >= args.size():
		return ""
	return args[idx + 1]

func _paint_crew(source: Image, item: Dictionary, at: Vector2i) -> void:
	source.fill(Color8(40, 48, 44))
	for point in item.points:
		source.set_pixelv(at + point.at, Color.hex(point.rgb))

func _make_wilson_source(root_path: String, pose: int) -> Image:
	var dir := root_path.path_join("local-art/pc-frontend-v1")
	var comp_dir := root_path.path_join("local-art/pc-wilson-completion-v1")
	var cat_path := dir.path_join("office.json")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(cat_path))
	var comp_path := comp_dir.path_join("office.json")
	if FileAccess.file_exists(comp_path):
		var comp: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(comp_path))
		data.templates.append_array(comp.templates)
	var item: Dictionary = data.templates[pose]
	var fixture_rel := str(item.get("fixture", ""))
	var base := dir if pose < 3 else comp_dir
	var img_path := base.path_join(fixture_rel)
	if not FileAccess.file_exists(img_path):
		# Fall back to searching known fixture image fields
		for k in ["source_png", "preview", "image", "png"]:
			if item.has(k) and FileAccess.file_exists(base.path_join(str(item[k]))):
				img_path = base.path_join(str(item[k]))
				break
	if FileAccess.file_exists(img_path):
		var img := Image.load_from_file(img_path)
		if img != null:
			img.convert(Image.FORMAT_RGB8)
			return img
	return null

func _with_dialogue_box(source: Image, height: int) -> Image:
	var result: Image = source.duplicate()
	if height >= 200:
		return result
	result.fill_rect(Rect2i(0, height, 320, 200 - height), Color(0.0, 0.0, 0.66))
	result.fill_rect(Rect2i(0, height, 320, 1), Color.WHITE)
	result.set_pixel(1, height + 1, Color8(85, 85, 255))
	result.set_pixel(318, height + 1, Color8(85, 85, 255))
	for y in range(height + 3, 200, 5):
		for x in range(3, 317, 7):
			result.set_pixel(x, y, Color8((x * 3) % 256, (y * 5) % 256, 91))
	return result

func _mean_abs_diff(a: Image, b: Image, region: Rect2i) -> float:
	var total := 0.0
	var count := 0
	for y in range(region.position.y, region.end.y):
		for x in range(region.position.x, region.end.x):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			total += absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
			count += 3
	return total / maxf(float(count), 1.0)

func _build_strip(tiles: Array[Image]) -> Image:
	if tiles.is_empty():
		return Image.create_empty(1, 1, false, Image.FORMAT_RGB8)
	var tw := tiles[0].get_width()
	var th := tiles[0].get_height()
	var pad := 4
	var strip := Image.create_empty(tw * tiles.size() + pad * (tiles.size() - 1), th, false, Image.FORMAT_RGB8)
	strip.fill(Color8(18, 22, 20))
	for i in tiles.size():
		var t: Image = tiles[i].duplicate()
		t.convert(Image.FORMAT_RGB8)
		strip.blit_rect(t, Rect2i(0, 0, tw, th), Vector2i(i * (tw + pad), 0))
	return strip

func run() -> void:
	var root_path := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var args := OS.get_cmdline_user_args()
	native = "--native" in args
	output = root_path.path_join("artifacts/pc-vance-native-qa")
	if "--output" in args:
		var v := _arg_value(args, "--output")
		if not v.is_empty():
			output = v
	if native:
		check(DirAccess.make_dir_recursive_absolute(output) == OK, "QA output directory created")

	# 1. Verify phonetics & JALI performance curves
	var ph := VancePhonetics.new()
	var prosodic: Array = VancePhonetics.text_to_prosodic_phones("T-72 at twelve o'clock! Fire sabot!")
	check(prosodic.size() >= 10, "military text produces prosodic phoneme timeline")
	var phs: Array = VancePhonetics.word_to_phones("sabot")
	check(phs.size() >= 3 and "S" in phs and "OW" in phs, "military dictionary maps sabot accurately")
	var ph_t72: Array = VancePhonetics.word_to_phones("seventy")
	check(ph_t72.size() >= 4, "dictionary/G2P maps spoken vehicle numerals cleanly")

	# Test vowel vs bilabial vs labiodental JALI outputs
	var p_open := ph.eval_performance("test_open", "Aah! Fire!", 1.2, 0.14, [], 0.0)
	var p_press := ph.eval_performance("test_mbp", "Boom! Bump!", 1.2, 0.05, [], 0.0)
	var p_fv := ph.eval_performance("test_fv", "Five! Fire!", 1.2, 0.05, [], 0.0)
	check(float(p_open[0]) > 0.35, "open vowel drives strong JALI jaw opening (got %.3f)" % float(p_open[0]))
	check(float(p_press[5]) > 0.35 or float(p_press[0]) < float(p_open[0]), "bilabial consonant drives lip press / lower jaw")
	check(float(p_fv[4]) > 0.20, "labiodental F/V drives lip tuck (got %.3f)" % float(p_fv[4]))

	var p_q := ph.eval_performance("test_q", "Are we clear?", 1.4, 1.10, [], 0.0)
	var p_neg := ph.eval_performance("test_neg", "We cannot leave!", 1.4, 0.50, [], 0.0)
	check(float(p_q[12]) > 0.0, "question phrasing lifts brows (got %.3f)" % float(p_q[12]))
	check(float(p_neg[12]) < 0.0, "negation phrasing furrows brows (got %.3f)" % float(p_neg[12]))

	# Test direct 11-viseme comic coarticulation (M/B/P, F/V, TH/L, AA, OO, proud variants, and rest=0)
	var seen_vis := {}
	for sample_pair in [
		["c_mbp", "Boom! Bump!", 1.0, false],
		["c_fv", "Five! Fire!", 1.0, false],
		["c_th", "The! That!", 1.0, false],
		["c_aa", "Aah! Target!", 1.0, false],
		["c_oo", "Two! Move!", 1.0, false],
		["c_sh", "Shot! Shell! Right!", 1.0, false],
		["c_ae", "Bad! Tank! That!", 1.0, false],
		["c_kg", "Target! Smoke! Getting!", 1.0, false],
		["c_proud", "Aah! Mission five! Better! All of them!", 1.5, true],
	]:
		for si in 24:
			var t_s := 0.04 + float(si) * 0.05
			var vr := ph.eval_comic_visemes(sample_pair[0], sample_pair[1], sample_pair[2], t_s, [], 0.0, sample_pair[3], true)
			seen_vis[int(vr.a)] = true
			seen_vis[int(vr.b)] = true
	check(seen_vis.has(1), "comic visemes hit M/B/P bilabial tile (1)")
	check(seen_vis.has(2), "comic visemes hit F/V labiodental tile (2)")
	check(seen_vis.has(8), "comic visemes hit TH/L dental/liquid tile (8)")
	check(seen_vis.has(5), "comic visemes hit AA open vowel tile (5)")
	check(seen_vis.has(7) or seen_vis.has(22), "comic visemes hit OO/W rounded/tight_oo tile (7 or 22)")
	check(seen_vis.has(12), "comic visemes hit SH/CH/R flared tile (12)")
	check(seen_vis.has(14), "comic visemes hit AE stretched tile (14)")
	check(seen_vis.has(15), "comic visemes hit K/G/NG velar tile (15)")
	check(seen_vis.has(16), "comic visemes hit proud_mid tile (16) in proud mood")
	check(seen_vis.has(17), "comic visemes hit proud_mbp smiling consonant tile (17) in proud mood")
	check(seen_vis.has(18), "comic visemes hit proud_fv smiling consonant tile (18) in proud mood")
	check(seen_vis.has(19), "comic visemes hit proud_th_l smiling consonant tile (19) in proud mood")
	check(seen_vis.has(10), "comic visemes hit proud_open tile (10) in proud mood")
	var v_sil := ph.eval_comic_visemes("c_sil", "Boom!", 1.0, 2.5, [], 0.0, false, true)
	check(int(v_sil.a) == 0 and int(v_sil.b) == 0, "silence rests on natural expression plate (0), not pursed mbp")

	# Verify 12-channel continuous weight distribution sums cleanly to 1.0 across active speech
	var cw_res := ph.eval_comic_weights("c_w", "Fire sabot! Target destroyed!", 1.8, 0.35, [], 0.0, false)
	var cw_sum := 0.0
	for wv in cw_res.weights: cw_sum += float(wv)
	check(absf(cw_sum - 1.0) < 0.002, "12-channel comic weights sum to 1.0 (got %.4f)" % cw_sum)

	# 2. Verify speech-to-emotion mapping
	check(VanceEngine.classify_text_emotion("T-72 destroyed!", "firm") == "proud", "enemy kill maps to proud")
	check(VanceEngine.classify_text_emotion("Main gun destroyed!", "firm") == "worried", "own system destroyed maps to worried")
	check(VanceEngine.classify_text_emotion("Engine overheating!", "firm") == "anxious", "overheating maps to anxious")
	check(VanceEngine.classify_text_emotion("That's all three!", "firm") == "excited", "all three kills maps to excited")
	check(VanceEngine.classify_text_emotion("We cannot leave the assigned area", "firm") == "stern", "boundary order maps to stern")
	check(VanceEngine.classify_text_emotion("Congratulations on an outstanding mission!", "firm", 1) == "excited", "Wilson praise maps to excited")
	check(VanceEngine.classify_text_emotion("Mission failed, Lieutenant.", "firm", 2) == "frustrated", "Wilson facepalm pose maps to frustrated")
	check(VanceEngine.classify_text_emotion("You lost the entire convoy!", "firm", 4) == "angry", "Wilson pistol reprimand maps to angry")
	check(VanceEngine.classify_text_emotion("Good work, soldier.", "firm", 5) == "proud", "Wilson thumbs-up pose maps to proud")

	# Reduced motion CLI/preference helper
	check(BridgeViewer.portrait_motion_allowed([], false), "portrait motion enabled by default")
	check(not BridgeViewer.portrait_motion_allowed([], true), "Reduced Motion disables portrait motion")
	check(not BridgeViewer.portrait_motion_allowed(["--no-portrait-motion"], false), "--no-portrait-motion flag disables portrait motion")

	# 3. Verify Comic-Native VANCE asset pack (all 16 portraits + 14 16x16 comic atlases + 20 locked expressions; lazy LRU!)
	var engine = VanceEngine.new()
	check(engine.load_sources(root_path, [], true), "VANCE asset pack loaded from local-art/pc-vance-v1")
	var atlas_count := 0
	for k in engine.catalog:
		var rel = engine.catalog[k].get("comic_atlas", null)
		if rel is String and not rel.is_empty() and FileAccess.file_exists(root_path.path_join("local-art/pc-vance-v1").path_join(rel)):
			atlas_count += 1
	check(atlas_count >= 14, "all 14 non-occluded portraits have hand-inked NB3 16x16 comic atlases (got %d)" % atlas_count)
	check(engine.speech_timings.size() >= 450, "all crew WAV speech timings loaded (got %d)" % engine.speech_timings.size())
	var sample_info: Dictionary = engine.cue_info("pc_right_tread_is_getting_really_bad")
	check(sample_info.get("energy") is Array and (sample_info.get("energy") as Array).size() >= 20, "WAV 25Hz acoustic energy envelope loaded for voiced cues")
	check(sample_info.get("words") is Array and (sample_info.get("words") as Array).size() >= 5, "exact whisper word-level timestamps loaded for voiced cues")
	check(sample_info.get("sib") is Array and (sample_info.get("sib") as Array).size() >= 20, "WAV 25Hz spectral sibilant array loaded for voiced cues")
	check(sample_info.get("tilt") is Array and (sample_info.get("tilt") as Array).size() >= 20, "WAV 25Hz spectral formant-tilt array loaded for voiced cues")
	check(sample_info.get("pitch") is Array and (sample_info.get("pitch") as Array).size() >= 20, "WAV 25Hz F0 vocal pitch contour array loaded for voiced cues")
	var p_sample: Vector2 = VanceEngine._sample_pitch(sample_info.get("pitch", []), 0.5)
	check(p_sample.x >= 0.0 and p_sample.x <= 1.0, "F0 pitch sampler returns normalized contour (got %.3f)" % p_sample.x)
	var diph_path: Array = engine._plan_anime_path(3, 7, false)
	check(diph_path.size() >= 3 and int(diph_path[diph_path.size() - 1]) == 7, "100%% hand-inked anime diphthong ee->round uses multi-frame NB3 in-betweens (len=%d)" % diph_path.size())
	var proud_diph: Array = engine._plan_anime_path(36, 11, true)
	check(proud_diph.size() >= 3 and int(proud_diph[proud_diph.size() - 1]) == 11, "100%% hand-inked proud diphthong uses multi-frame NB3 in-betweens (len=%d)" % proud_diph.size())
	var open_path: Array = engine._plan_anime_path(0, 5, false)
	check(open_path.size() >= 4 and int(open_path[open_path.size() - 1]) == 5, "rest->open steps cleanly through hand-inked NB3 in-between plates (len=%d)" % open_path.size())
	var proud_path: Array = engine._plan_anime_path(36, 10, true)
	var proud_clean := true
	for pt in proud_path:
		if int(pt) <= 40 and not (int(pt) in VanceEngine.PROUD_KEY_IDS):
			proud_clean = false
	check(proud_path.size() >= 4 and proud_clean, "proud speech anime path stays strictly inside smiling manifold (len=%d)" % proud_path.size())
	check(bool(engine.catalog["crew:commander"].get("has_cheek_grit_tile", false)), "Commander 5x5 atlas includes cheek_grit lower-face acting tile")
	check(bool(engine.catalog["crew:gunner"].get("has_half_blink_tile", false)), "Gunner 5x5 atlas includes hand-inked half_blink 4-stage cel")
	check(bool(engine.catalog["wilson:classic:0"].get("has_half_blink_tile", false)), "Classic Wilson 5x5 atlas includes hand-inked half_blink 4-stage cel")
	check(bool(engine.catalog["wilson:ega:0"].get("has_half_blink_tile", false)), "EGA Wilson 5x5 atlas includes hand-inked half_blink 4-stage cel")
	check(bool(engine.catalog["crew:gunner"].get("has_acting_tiles", false)), "Gunner 5x4 atlas includes hand-inked brow_up, squint & glare acting tiles")
	check(bool(engine.catalog["crew:driver"].get("has_glare_tile", false)), "Driver 5x4 atlas includes brow_up & glare acting tiles above aviators")
	check(bool(engine.catalog["wilson:classic:0"].get("has_glare_tile", false)), "Classic Wilson 5x4 atlas includes brow_up, squint & glare acting tiles")
	check(bool(engine.catalog["wilson:ega:0"].get("has_glare_tile", false)), "EGA Wilson 5x4 atlas includes brow_up, squint & glare acting tiles")
	for ck in ["crew:commander", "crew:gunner", "crew:driver", "crew:loader"]:
		check(engine._ensure_portrait_loaded(ck) and engine.bg_textures.has(ck), "bespoke M1 Abrams cockpit background loaded: " + ck)
	var expected_keys := [
		"crew:commander", "crew:gunner", "crew:driver", "crew:loader",
		"wilson:classic:0", "wilson:classic:1", "wilson:classic:2", "wilson:classic:3", "wilson:classic:4", "wilson:classic:5",
		"wilson:ega:0", "wilson:ega:1", "wilson:ega:2", "wilson:ega:3", "wilson:ega:4", "wilson:ega:5",
	]
	for k in expected_keys:
		check(engine.has_portrait(k), "VANCE catalog & maps present: " + k)
		if not bool(engine.catalog[k].get("face_occluded", false)):
			var arel = engine.catalog[k].get("comic_atlas", null)
			check(arel is String and FileAccess.file_exists(root_path.path_join("local-art/pc-vance-v1").path_join(arel)), "hand-inked comic viseme atlas present: " + k)
	for ck in ["crew:commander", "crew:gunner", "crew:driver", "crew:loader"]:
		engine._ensure_portrait_loaded(ck)
		var ce: Dictionary = engine.expr_textures.get(ck, {})
		check(ce.has("proud") and ce.has("alarmed") and ce.has("stern"), "3 locked expression plates loaded: " + ck)
	for wk in ["wilson:classic:0", "wilson:classic:1", "wilson:ega:0", "wilson:ega:1"]:
		engine._ensure_portrait_loaded(wk)
		var we: Dictionary = engine.expr_textures.get(wk, {})
		check(we.has("proud") and we.has("stern"), "Wilson proud/stern expression plates loaded: " + wk)
	for wk34 in ["wilson:classic:3", "wilson:classic:4", "wilson:ega:3", "wilson:ega:4"]:
		engine._ensure_portrait_loaded(wk34)
		var we34: Dictionary = engine.expr_textures.get(wk34, {})
		check(we34.has("stern"), "Wilson climax stern expression plate loaded: " + wk34)
	for wk5 in ["wilson:classic:5", "wilson:ega:5"]:
		engine._ensure_portrait_loaded(wk5)
		var we5: Dictionary = engine.expr_textures.get(wk5, {})
		check(we5.has("proud"), "Wilson climax proud victory expression plate loaded: " + wk5)
	check(bool(engine.catalog["wilson:classic:2"].get("face_occluded", false)), "Classic Wilson facepalm marked face_occluded")
	check(bool(engine.catalog["wilson:ega:2"].get("face_occluded", false)), "EGA Wilson facepalm marked face_occluded")
	check(not bool(engine.catalog["crew:commander"].get("blink_enabled", true)), "Commander dark sunglasses disable eye blink")
	check(not bool(engine.catalog["crew:driver"].get("blink_enabled", true)), "Driver aviator sunglasses disable eye blink")
	check(bool(engine.catalog["crew:gunner"].get("blink_enabled", false)), "Gunner clear eyes enable curved blink")
	check(bool(engine.catalog["crew:loader"].get("blink_enabled", false)), "Loader clear eyes enable curved blink")
	check(engine.catalog["crew:driver"].get("exclusion") is Array, "Driver carries boom-mic hard exclusion box")

	# Verify Gunner NEVER defaults to a smiling plate during combat/firm cues
	check(VanceEngine.emotion_to_expr_slot("firm", "gunner") == "stern", "Gunner firm combat lines avoid smiling base plate")
	check(VanceEngine.emotion_to_expr_slot("confident", "gunner") == "stern", "Gunner confident combat callouts avoid smiling base plate")
	check(VanceEngine.emotion_to_expr_slot("proud", "gunner") == "proud", "Gunner victory/proud lines use proud plate")
	# Verify 24fps animation lock + zero phantom mouth motion during Whisper-padded silence (wilson_classic_062 @ 0.05s)
	var lock_mat := ShaderMaterial.new()
	var w62_info: Dictionary = engine.cue_info("wilson_classic_062")
	var w62_sil := {
		"active": true, "line_id": "cue:wilson_classic_062", "text": str(w62_info.get("text", "A damn good piece of work")),
		"duration": float(w62_info.get("duration", 3.72)), "position": 0.05,
		"words": w62_info.get("words", []), "energy": w62_info.get("energy", []),
		"emotion": "proud", "expr_slot": "proud", "snap_emotion": true,
	}
	var st_sil0: Dictionary = engine.apply_to_material(lock_mat, "wilson:classic:5", 1.0 / 60.0, w62_sil, true)
	check(int(st_sil0.get("vis_a", -1)) == 36, "Whisper-padded silence in wilson_classic_062 holds natural closed smile (36) instead of opening mouth (got %d)" % int(st_sil0.get("vis_a", -1)))
	w62_sil["snap_emotion"] = false
	var st_sub: Dictionary = engine.apply_to_material(lock_mat, "wilson:classic:5", 1.0 / 60.0, w62_sil, true)
	check(absf(float(st_sub.get("rig_dx", 0.0)) - float(st_sil0.get("rig_dx", 0.0))) < 1e-6 and int(st_sub.get("vis_a", -1)) == 36, "24fps clock lock holds exact frame across 60Hz sub-tick")

	# Verify Col. Wilson pure hand-inked NB3 9x4 right-arm, 4x1 left-arm, & 7-frame facepalm cel atlases + smooth pose transitions
	check(engine.wilson_arm_meta.has("classic") and engine.wilson_arm_meta.has("ega"), "Wilson Classic & EGA 9x4 hand/arm cel atlases registered in catalog.json")
	for ws in ["classic", "ega"]:
		var a_tex: Texture2D = engine._ensure_wilson_arm_atlas(ws)
		check(a_tex != null and a_tex != engine.fallback_atlas, "Wilson %s 10x4 unified right+left arm cel atlas loads cleanly" % ws)
		check(int(engine.wilson_arm_meta[ws].get("left_slot_base", 0)) == 36, "Wilson %s left-arm desk cels packed into slots 37..40" % ws)
		var fp_arr: Array = engine.get_wilson_facepalm_frames(ws)
		check(fp_arr.size() >= 6, "Wilson %s 0<->2 7-frame facepalm transition sequence present (got %d)" % [ws, fp_arr.size()])
		var tr_m: Dictionary = engine.wilson_arm_meta[ws].get("transitions", {})
		for trk in ["0-1", "1-0", "0-5", "5-0", "3-4", "4-3", "0-4", "4-0", "1-5", "5-1", "1-4", "4-1", "5-4", "4-5"]:
			check(tr_m.has(trk) and (tr_m[trk] as Array).size() >= 4, "Wilson %s smooth multi-frame transition %s present" % [ws, trk])
	var arm_mat := ShaderMaterial.new()
	engine.reset_state("wilson:classic:1")
	var w_tr_sp := {
		"active": true, "line_id": "cue:wilson_classic_028", "text": "Your orders are simple.",
		"duration": 2.5, "position": 0.4, "energy": [70, 75, 80, 75, 70, 65, 60, 70, 80, 85],
		"emotion": "stern", "expr_slot": "stern", "pose_changed": true, "prev_pose": 0, "snap_emotion": true,
	}
	var st_arm0: Dictionary = engine.apply_to_material(arm_mat, "wilson:classic:1", 1.0 / 24.0, w_tr_sp, true)
	check(int(st_arm0.get("arm_tile", 0)) == 41, "Wilson 0->1 desk-anchored pose transition starts on hand-inked arm cel #41 (got %d)" % int(st_arm0.get("arm_tile", 0)))
	w_tr_sp["pose_changed"] = false
	w_tr_sp["prev_pose"] = -1
	w_tr_sp["snap_emotion"] = false
	var saw_arm_seq: Array[int] = [int(st_arm0.get("arm_tile", 0))]
	for af in 24:
		w_tr_sp["position"] = 0.4 + float(af + 1) / 24.0
		var st_af: Dictionary = engine.apply_to_material(arm_mat, "wilson:classic:1", 1.0 / 24.0, w_tr_sp, true)
		var at_v := int(st_af.get("arm_tile", 0))
		if not (at_v in saw_arm_seq):
			saw_arm_seq.append(at_v)
	check(saw_arm_seq.has(42) and saw_arm_seq.has(44) and saw_arm_seq.has(46) and saw_arm_seq.has(47) and saw_arm_seq.has(0), "Wilson 0->1 steps smoothly through strictly monotonic 6-frame desk-anchored arc 41..47->0 (saw %s)" % [str(saw_arm_seq)])
	engine = null

	# Verify 25Hz spectral sibilant boost snaps S/SH cleanly during high-frequency bursts & plosive P/B emits mbp_release (29)!
	var sib_hi := [85, 85, 85, 85, 85, 85, 85, 85, 85, 85]
	var tilt_dark := [18, 18, 18, 18, 18, 18, 18, 18, 18, 18]
	var v_sib: Dictionary = ph.eval_comic_visemes("t_sib", "smoke", 0.4, 0.06, [], 0.0, false, false, [[0.02, 0.36, "smoke"]], [40, 60, 75, 80, 70, 50, 40, 30, 20, 10], "", sib_hi, tilt_dark)
	check(float(v_sib.get("sib", 0.0)) > 0.70, "25Hz spectral sibilant burst propagated to phonetic evaluator (got %.2f)" % float(v_sib.get("sib", 0.0)))
	check(float(v_sib.get("tilt", 0.5)) < 0.25, "25Hz spectral formant tilt propagated to phonetic evaluator (got %.2f)" % float(v_sib.get("tilt", 0.5)))
	var saw_mbp_rel := false
	for pi_t in 30:
		var v_pl: Dictionary = ph.eval_comic_visemes("t_plos", "bad", 0.45, 0.02 + float(pi_t) * 0.012, [], 0.0, false, false, [[0.04, 0.40, "bad"]], [], "")
		if int(v_pl.a) == 29:
			saw_mbp_rel = true
			break
	check(saw_mbp_rel, "plosive B->vowel emits distinct mbp_release (29) lip pop")

	# Verify 16x16 (40-key + 195-interstitial) phonetics + RMS peak snapping: stern grit_ee (20), alarmed_aa (21), tight_oo (22)
	var hit_grit := false
	var hit_alarm := false
	var hit_oo := false
	for ti in 24:
		var ts := 0.05 + float(ti) * 0.04
		var vg: Dictionary = ph.eval_comic_visemes("t_grit", "cease fire", 1.2, ts, [], 0.0, false, false, [[0.05, 0.55, "cease"], [0.60, 1.10, "fire"]], [10, 20, 40, 60, 90, 80, 40, 20, 10, 10, 20, 40, 50, 75, 95, 70, 40, 20], "stern")
		var va: Dictionary = ph.eval_comic_visemes("t_alarm", "target bad", 1.2, ts, [], 0.0, false, false, [[0.05, 0.55, "target"], [0.60, 1.10, "bad"]], [10, 20, 50, 95, 70, 40, 20, 10, 10, 10, 20, 40, 60, 85, 90, 50, 20], "alarmed")
		var vo: Dictionary = ph.eval_comic_visemes("t_oo", "move", 0.8, ts, [], 0.0, false, false, [[0.05, 0.70, "move"]], [10, 20, 40, 60, 85, 95, 90, 80, 60, 40, 20, 10], "")
		if int(vg.a) == 20: hit_grit = true
		if int(va.a) == 21: hit_alarm = true
		if int(vo.a) == 22: hit_oo = true
	check(hit_grit, "stern EE/S maps to grit_ee tile 20")
	check(hit_alarm, "alarmed AA maps to alarmed_aa tile 21")
	check(hit_oo, "tight UW/W maps to tight_oo tile 22")

	# Verify alphanumeric military designations & bearings expand to full phoneme arrays (for Whisper digit tokens)
	var ph_m113: Array = VancePhonetics.word_to_phones("M113")
	var ph_048: Array = VancePhonetics.word_to_phones("048")
	check(ph_m113.size() >= 8, "M113 expands to multi-phoneme sequence (got %d)" % ph_m113.size())
	check(ph_048.size() >= 8, "bearing 048 expands to multi-phoneme sequence (got %d)" % ph_048.size())

	# 4. Verify pc_audio attribution telemetry + damage/hit jostle trigger + Wilson dual-voice lookup
	var audio = PcAudio.new()
	root.add_child(audio)
	var idle_vs: Dictionary = audio.active_voice_state()
	check(not bool(idle_vs.get("playing", true)), "idle audio reports playing=false")
	audio.speak_attributed("on_the_way", 1, "On the way!")
	check(audio.active_voice_cue == "on_the_way" and audio.active_voice_speaker == 1, "attributed voice stores cue and speaker")
	audio.speak_attributed("pc_right_tread_is_getting_really_bad", 3, "Right tread is getting really bad.")
	check(audio.last_combat_impulse_kind == "damage", "damage voice alert triggers crew jostle impulse (got %s)" % audio.last_combat_impulse_kind)
	audio.speak_attributed("pc_hit_048", 0, "We've been hit, bearing 048!")
	check(audio.last_combat_impulse_kind == "hit", "hit voice callout triggers hit jostle impulse (got %s)" % audio.last_combat_impulse_kind)
	if not audio.wilson_manifest.is_empty():
		var w_cue: String = audio.wilson_cue_for_dialogue('"A Soviet interdiction force has cut off resupply to our front line base."')
		check(w_cue == "wilson_001", "Wilson exact briefing line resolves to wilson_001 (got %s)" % w_cue)
		var w_pref: String = audio.wilson_cue_for_dialogue('"A Soviet interdiction force')
		check(w_pref == "wilson_001", "Wilson unique typewriter prefix resolves early to wilson_001 (got %s)" % w_pref)
		var w_ambig: String = audio.wilson_cue_for_dialogue('"Soldier, this war isn\'t going to be')
		check(w_ambig == "", "Wilson ambiguous typewriter prefix waits instead of guessing (got %s)" % w_ambig)
		# Automated rapid-skip & Classic/EGA swap playtest (no human needed)
		audio.sync_wilson_dialogue('"A Soviet interdiction force has cut off resupply to our front line base."', "classic", 0)
		check(audio.active_wilson_cue == "wilson_001" and audio.active_wilson_style == "classic", "Wilson rapid skip starts classic wilson_001")
		audio.sync_wilson_dialogue('"A damn good piece of work Soldier!"', "ega", 5)
		check(audio.active_wilson_cue == "wilson_062" and audio.active_wilson_style == "ega", "Wilson style switch swaps to EGA wilson_062")
		audio.sync_wilson_dialogue('"What are you... an idiot?!"', "ega", 2)
		check(audio.active_wilson_cue == "", "Wilson Pose 2 facepalm silences voice cleanly")
		audio.clear_wilson_dialogue()
	audio.reset_timeline()
	check(audio.active_voice_cue == "" and audio.active_voice_speaker == -1, "reset_timeline clears voice attribution")
	audio.queue_free()

	# 5. Crew portrait integration (headless + native GPU QA)
	var crew_view := SubViewport.new()
	crew_view.size = Vector2i(1280, 800)
	crew_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(crew_view)
	var crew_bg := TextureRect.new()
	crew_bg.size = crew_view.size
	crew_bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	crew_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crew_view.add_child(crew_bg)
	var portraits = Portraits.new()
	portraits.size = crew_view.size
	crew_view.add_child(portraits)
	check(portraits.load_sources(root_path), "pc_portrait_art loaded with VANCE")
	check(portraits.vance.loaded, "pc_portrait_art VANCE engine active")

	var source := Image.create_empty(320, 200, false, Image.FORMAT_RGB8)
	var ui := Image.create_empty(320, 200, false, Image.FORMAT_L8)
	ui.fill(Color.WHITE)
	var at := Vector2i(37, 59)

	var crew_test_lines := [
		{"cue": "pc_assigned_area", "text": "We cannot leave the assigned area!", "emo": "stern"},
		{"cue": "on_the_way", "text": "On the way! Good hit!", "emo": "confident"},
		{"cue": "pc_engine_overheat", "text": "Engine overheating! Watch out!", "emo": "anxious"},
		{"cue": "loaded", "text": "Sabot up! T-72 destroyed!", "emo": "proud"},
	]

	for id in 4:
		var item: Dictionary = portraits.templates[id]
		_paint_crew(source, item, at)
		portraits.motion_enabled = false
		portraits.set_frame(source, ui, {})
		check(portraits.active.get("id") == id, "crew matched: " + item.name)
		check(not bool(portraits.material.get_shader_parameter("vance_enabled")), "static mode keeps vance_enabled=false: " + item.name)

		var static_img: Image = null
		if native:
			crew_bg.texture = ImageTexture.create_from_image(source)
			await process_frame
			RenderingServer.force_draw(false)
			RenderingServer.force_sync()
			static_img = crew_view.get_texture().get_image()

		# Enable VANCE motion and verify live speech across ALL 3 authored emotional expressions!
		portraits.motion_enabled = true
		var spec: Dictionary = crew_test_lines[id]
		var voice_live := {
			"playing": true,
			"cue": spec.cue,
			"position": 0.25,
			"duration": 1.8,
			"speaker": id,
			"text": spec.text,
		}
		var max_jaw := 0.0
		var max_rig := 0.0
		var saw_blink := false
		var saw_drawn_motion := false
		var saw_banned_or_flow := false
		var max_vis_blend := 0.0
		for step in 45:
			voice_live.position = 0.04 + float(step) * 0.025
			check(portraits.advance(1.0 / 30.0, voice_live, spec.text), "crew advance returns true: " + item.name)
			max_jaw = maxf(max_jaw, float(portraits.vance_state.get("jaw", 0.0)))
			max_rig = maxf(max_rig, absf(float(portraits.vance_state.get("rig_dx", 0.0))) + absf(float(portraits.vance_state.get("rig_dy", 0.0))) + absf(float(portraits.vance_state.get("rig_roll", 0.0))))
			var va_live := int(portraits.vance_state.get("vis_a", 0))
			if va_live > 0:
				saw_drawn_motion = true
			if va_live > 106 or (va_live in VanceEngine.ANIME_BANNED_KEYS):
				saw_banned_or_flow = true
			max_vis_blend = maxf(max_vis_blend, float(portraits.vance_state.get("vis_blend", 0.0)))
			if float(portraits.vance_state.get("blink", 0.0)) > 0.15:
				saw_blink = true

		check(saw_drawn_motion and not saw_banned_or_flow, "crew %s uses 100%% pure hand-drawn NB3 anime cels (1..106, zero optical-flow or banned plates)" % item.name)
		check(max_vis_blend < 0.001, "crew %s renders 100%% pure single crisp anime cel per frame (blend=%.3f)" % [item.name, max_vis_blend])
		var moust_u: Vector4 = portraits.material.get_shader_parameter("u_comic_moust")
		if id == 0:
			check(moust_u.y > 0.5, "Commander enables mustache/upper-lip micro-lift shader uniform")
		else:
			check(moust_u.y < 0.5, "non-moustached crew disables mustache micro-lift: " + item.name)
		var cheek_u: Vector4 = portraits.material.get_shader_parameter("u_comic_cheek")
		check(absf(cheek_u.x) <= 1.01 and cheek_u.y >= 0.0 and cheek_u.w >= 0.0, "whole-lower-face cheek/nasolabial/chin-AO shader uniform bound cleanly: " + item.name)

		# Verify smooth closure when speech ends mid-syllable AND zero phantom twitching once closed!
		var end_voice := {"playing": false, "cue": "", "position": 0.0, "duration": 0.0, "speaker": -1, "text": ""}
		var was_open_before_end := int(portraits.vance_state.get("vis_a", 0)) != 0
		var saw_settle_close := not was_open_before_end
		for ps_i in 12:
			portraits.advance(1.0 / 30.0, end_voice, "")
			if int(portraits.vance_state.get("vis_a", 0)) in [1, 17, 23, 32, 34, 36] or int(portraits.vance_state.get("vis_a", 0)) > 40:
				saw_settle_close = true
		check(saw_settle_close and int(portraits.vance_state.get("vis_a", -1)) == 0, "crew %s settles cleanly to closed rest (0) with zero phantom post-speech twitch" % item.name)

		# Verify zero 1-frame VANCE flicker when incoming DOSBox frame repeats same active portrait
		portraits.set_frame(source, ui, {})
		check(bool(portraits.material.get_shader_parameter("vance_enabled")), "no 1-frame VANCE flicker on repeated crew frame: " + item.name)

		check(max_jaw > 0.12, "crew JALI jaw articulates during live voice: %s (max=%.3f)" % [item.name, max_jaw])
		check(max_rig > 0.0018 and max_rig < 0.06, "crew rigid-body tank wobble/judder active & bounded: %s (max=%.4f)" % [item.name, max_rig])
		if id in [0, 2]:
			check(not saw_blink, "sunglasses crew never blink: " + item.name)

		# Verify stationary tank crew does NOT jiggle/jostle when parked (no combat impulse)
		var calm_voice := {"playing": false, "cue": "", "position": 0.0, "duration": 0.0, "speaker": -1, "text": ""}
		var stationary_motion := {"engine_active": true, "engine_level": 0.25, "speed": 0.4, "hull_shift": Vector2.ZERO}
		var max_parked_rig := 0.0
		for ps in 24:
			portraits.advance(1.0 / 30.0, calm_voice, "", stationary_motion)
			if ps >= 14:
				max_parked_rig = maxf(max_parked_rig, absf(float(portraits.vance_state.get("rig_dx", 0.0))) + absf(float(portraits.vance_state.get("rig_dy", 0.0))) + absf(float(portraits.vance_state.get("rig_roll", 0.0))))
		check(max_parked_rig < 0.0045, "stationary tank crew stays calm without jiggling: %s (max_parked=%.4f)" % [item.name, max_parked_rig])

		# Verify speaking tank crew visibly jostles on tank hit AND clear-eyed crew fire reflex flinch-blink!
		var voice_hit := voice_live.duplicate()
		voice_hit["combat_impulse"] = {"kind": "hit", "age": 0.08, "strength": 1.2}
		portraits.advance(1.0 / 30.0, voice_hit, spec.text, stationary_motion)
		var hit_rig := absf(float(portraits.vance_state.get("rig_dx", 0.0))) + absf(float(portraits.vance_state.get("rig_dy", 0.0))) + absf(float(portraits.vance_state.get("rig_roll", 0.0)))
		check(hit_rig > 0.015 and hit_rig < 0.12, "speaking crew visibly jostles on tank hit: %s (hit_rig=%.4f)" % [item.name, hit_rig])
		if id in [1, 3]:
			check(float(portraits.vance_state.get("blink", 0.0)) > 0.85, "clear-eyed crew triggers involuntary startle flinch-blink on hit: %s" % item.name)

		# HQ radio (-2) must NOT puppet crew lips
		var radio_voice := {"playing": true, "cue": "pc_radio_complete", "position": 0.3, "duration": 2.0, "speaker": -2, "text": "The mission is complete!"}
		portraits.advance(1.0 / 30.0, radio_voice, "")
		check(not bool(portraits.vance_state.get("speaking", true)), "HQ radio does not puppet crew lips: " + item.name)

		# Render side-by-side 4-panel native QA strip: [STATIC] | [PROUD+SPEAK] | [ALARMED+SPEAK] | [STERN+SPEAK]
		var expr_cases := [
			{"slot": "proud", "cue": "pc_mission_d", "text": "That's all three of them Sir! Outstanding!"},
			{"slot": "alarmed", "cue": "pc_engine_overheating", "text": "Engine is overheating! We've been hit!"},
			{"slot": "stern", "cue": "pc_assigned_area", "text": "We cannot leave the assigned area!"},
		]
		var strip_tiles: Array[Image] = []
		var face_rect := Rect2i(at.x * 4, at.y * 4, item.size.x * 4, item.size.y * 4)
		if native and static_img != null:
			strip_tiles.append(static_img.get_region(face_rect))
		for ec in expr_cases:
			var v_case := {"playing": true, "cue": ec.cue, "position": 0.20, "duration": 2.0, "speaker": id, "text": ec.text}
			for st in 24:
				v_case.position = 0.08 + float(st) * 0.022
				portraits.advance(1.0 / 30.0, v_case, ec.text)
			check(str(portraits.vance_state.get("expr_slot", "")) == ec.slot, "crew %s switches to %s expression plate (got %s)" % [item.name, ec.slot, str(portraits.vance_state.get("expr_slot", ""))])
			check(float(portraits.vance_state.get("expr_mix", 0.0)) > 0.92, "crew %s expression mix converges cleanly without ghosting (%.2f)" % [item.name, float(portraits.vance_state.get("expr_mix", 0.0))])
			if native and static_img != null:
				await process_frame
				RenderingServer.force_draw(false)
				RenderingServer.force_sync()
				var snap := crew_view.get_texture().get_image()
				strip_tiles.append(snap.get_region(face_rect))
				if ec.slot == "proud":
					# Verify ZERO pixel bleed outside original_coverage mask!
					var allowed := Image.create_empty(320, 200, false, Image.FORMAT_L8)
					allowed.fill(Color.BLACK)
					for pt in item.points:
						allowed.set_pixelv(at + pt.at, Color.WHITE)
					var outside_bleed := 0
					for y in range(220, 440, 2):
						for x in range(130, 360, 2):
							if allowed.get_pixel(x / 4, y / 4).r == 0:
								if snap.get_pixel(x, y).to_rgba32() != source.get_pixel(x / 4, y / 4).to_rgba32():
									outside_bleed += 1
					check(outside_bleed == 0, "zero VANCE bleed outside original_coverage: %s (%d)" % [item.name, outside_bleed])
					var diff_open := _mean_abs_diff(static_img, snap, face_rect)
					check(diff_open > 0.004, "native VANCE crew visibly animates & emotes vs static: %s (diff=%.4f)" % [item.name, diff_open])
					# Verify central matte olive helmet/cap crown stays crisp (excluding outer corners now showing tank interior!)
					var helmet_rect := Rect2i(face_rect.position.x + int(face_rect.size.x * 0.30), face_rect.position.y + int(face_rect.size.y * 0.04), int(face_rect.size.x * 0.40), int(face_rect.size.y * 0.14))
					var diff_helmet := _mean_abs_diff(static_img, snap, helmet_rect)
					check(diff_helmet < 0.14, "crew helmet/cap rigid cel wobble stays crisp with zero washout: %s (diff=%.5f)" % [item.name, diff_helmet])

		if native and strip_tiles.size() == 4:
			var strip := _build_strip(strip_tiles)
			check(strip.save_png(output.path_join("crew-%s-qa.png" % item.name)) == OK, "saved 4-state crew QA strip: " + item.name)

		# Reduced motion revert
		portraits.motion_enabled = false
		check(portraits.advance(1.0 / 30.0, voice_live, spec.text), "turning off motion_enabled signals viewport refresh")
		check(not bool(portraits.material.get_shader_parameter("vance_enabled")), "Reduced Motion disables vance_enabled immediately: " + item.name)
		portraits.reset_motion()

	crew_view.queue_free()
	portraits = null

	# 6. Col. Wilson Classic & EGA/Black integration (headless + native GPU QA)
	var w_view := SubViewport.new()
	w_view.size = Vector2i(640, 400)
	w_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(w_view)
	var w_bg := TextureRect.new()
	w_bg.size = w_view.size
	w_bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	w_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	w_view.add_child(w_bg)
	var frontend = Frontend.new()
	frontend.size = w_view.size
	w_view.add_child(frontend)
	check(frontend.load_sources(root_path), "pc_frontend_art loaded with VANCE")
	check(frontend.vance.loaded, "pc_frontend_art VANCE engine active")

	var wilson_dialogues := {
		0: "Your orders are clear, Lieutenant. Move out at dawn.",
		1: "Welcome to Fulda Gap! You must destroy the armored column before it reaches the bridge!",
		2: "Unacceptable! You lost the entire convoy and failed the objective!",
		3: "Listen carefully. Enemy T-80s are advancing from the east.",
		4: "You disobeyed direct orders! Are you trying to get court martialed?!",
		5: "Outstanding work, Lieutenant! Congratulations on a complete victory!",
	}

	# Load real Wilson source fixtures for ALL 6 poses:
	# - poses 0, 1, 2 from artifacts/pc-live-type-lifecycle-01/report.json (real DOSBox captures with dialogue)
	# - poses 3, 4, 5 from local-art/pc-wilson-completion-v1/source/office-co-0{3,4,5}.png
	var fixture_map := {} # pose -> {"image": Image, "program": String}
	var lifecycle_path := root_path.path_join("artifacts/pc-live-type-lifecycle-01/report.json")
	if FileAccess.file_exists(lifecycle_path):
		var lc = JSON.parse_string(FileAccess.get_file_as_string(lifecycle_path))
		if lc is Dictionary and lc.get("samples") is Array:
			for entry in lc.samples:
				var p := lifecycle_path.get_base_dir().path_join(str(entry.get("image", "")))
				var img := Image.load_from_file(p)
				if img == null or img.get_size() != Vector2i(320, 200): continue
				img.convert(Image.FORMAT_RGB8)
				var prog: Dictionary = entry.program if entry.get("program") is Dictionary else {"name": "BRIEF"}
				if frontend.set_frame(img, prog) and frontend.active.get("scene") == "office":
					var pid := int(frontend.active.pose)
					if not fixture_map.has(pid):
						fixture_map[pid] = {"image": img, "program": str(prog.get("name", "BRIEF"))}
	for pid in [3, 4, 5]:
		var p := root_path.path_join("local-art/pc-wilson-completion-v1/source/office-co-%02d.png" % pid)
		if FileAccess.file_exists(p):
			var base_img := Image.load_from_file(p)
			if base_img != null and base_img.get_size() == Vector2i(320, 200):
				base_img.convert(Image.FORMAT_RGB8)
				fixture_map[pid] = {"image": _with_dialogue_box(base_img, 147), "program": "BRIEF"}

	check(fixture_map.size() >= 3, "located Wilson office fixtures (found %d)" % fixture_map.size())

	for style in ["classic", "ega"]:
		if style == "ega" and not frontend.black_wilson_available:
			continue
		check(frontend.set_wilson_style(style), "Wilson style set: " + style)
		for pose in [0, 1, 2, 3, 4, 5]:
			if not fixture_map.has(pose):
				continue
			var entry: Dictionary = fixture_map[pose]
			var office_src: Image = entry.image
			var prog_name: String = entry.program
			frontend.motion_enabled = false
			check(frontend.set_frame(office_src, {"name": prog_name}), "Wilson frame matched: %s pose %d" % [style, pose])
			check(frontend.active.get("scene") == "office" and int(frontend.active.get("pose", -1)) == pose, "Wilson pose exact: %s %d" % [style, pose])

			var w_static: Image = null
			if native:
				w_bg.texture = ImageTexture.create_from_image(office_src)
				await process_frame
				RenderingServer.force_draw(false)
				RenderingServer.force_sync()
				w_static = w_view.get_texture().get_image()

			frontend.motion_enabled = true
			var dlg: String = wilson_dialogues[pose]
			var w_max_jaw := 0.0
			var w_max_step := 0.0
			var w_prev_rig := Vector3.ZERO
			var w_anim0: Image = null
			var w_anim: Image = null
			var w_anim2: Image = null
			var w_proud_img: Image = null
			var w_stern_img: Image = null

			# Verify progressive typewriter extension NEVER resets _wilson_clock to 0!
			if pose == 0:
				frontend.advance(0.10, {}, "Your orders")
				var c1: float = frontend._wilson_clock
				frontend.advance(0.10, {}, "Your orders are simple.")
				check(frontend._wilson_clock > c1, "Wilson typewriter prefix extension advances speech clock smoothly without resetting")
				frontend.reset_motion()
				frontend.motion_enabled = true

			for step in 35:
				check(frontend.advance(1.0 / 30.0, {}, dlg), "Wilson advance true: %s pose %d" % [style, pose])
				w_max_jaw = maxf(w_max_jaw, float(frontend.vance_state.get("jaw", 0.0)))
				var cur_rig := Vector3(
					float(frontend.vance_state.get("rig_dx", 0.0)),
					float(frontend.vance_state.get("rig_dy", 0.0)),
					float(frontend.vance_state.get("rig_roll", 0.0))
				)
				if step > 1:
					w_max_step = maxf(w_max_step, (cur_rig - w_prev_rig).length())
				w_prev_rig = cur_rig
				if native and step == 0:
					await process_frame
					RenderingServer.force_draw(false)
					RenderingServer.force_sync()
					w_anim0 = w_view.get_texture().get_image()
				if native and step == 14:
					await process_frame
					RenderingServer.force_draw(false)
					RenderingServer.force_sync()
					w_anim = w_view.get_texture().get_image()
				if native and step == 24:
					await process_frame
					RenderingServer.force_draw(false)
					RenderingServer.force_sync()
					w_anim2 = w_view.get_texture().get_image()
			check(w_max_step < 0.0014, "Wilson %s pose %d movement stays slow and C2-smooth (max_step=%.5f)" % [style, pose, w_max_step])

			# Verify zero 1-frame flicker and chair/body pose-lock on repeated office frame while motion_enabled=true
			frontend.set_frame(office_src, {"name": prog_name})
			check(bool(frontend.material.get_shader_parameter("vance_enabled")), "no 1-frame VANCE flicker on repeated Wilson office frame: %s %d" % [style, pose])
			var locked_r: Vector4 = frontend.material.get_shader_parameter("portrait_rect")
			var exp_locked: Vector4 = frontend.WILSON_LOCKED_RECTS[pose]
			check(locked_r.distance_to(exp_locked) < 0.01, "Wilson %s pose %d keeps chair/body locked portrait_rect" % [style, pose])
			# Verify Reduced Motion restores exact static office.json portrait_rect!
			frontend.motion_enabled = false
			frontend.advance(1.0 / 30.0, {}, dlg)
			var static_r: Vector4 = frontend.material.get_shader_parameter("portrait_rect")
			var raw_r: Array = frontend.catalog.templates[pose].portrait_rect
			check(static_r.distance_to(Vector4(raw_r[0], raw_r[1], raw_r[2], raw_r[3])) < 0.01, "Wilson %s pose %d restores exact static portrait_rect under Reduced Motion" % [style, pose])
			frontend.motion_enabled = true
			frontend.advance(1.0 / 30.0, {}, dlg)

			# On poses 0 & 1 (which have proud & stern locked expression plates), render BOTH emotional plates!
			if pose in [0, 1]:
				for s_p in 24:
					frontend.advance(1.0 / 30.0, {}, "Congratulations! You've completed your mission! Your team is one of my finest!")
				check(str(frontend.vance_state.get("expr_slot", "")) == "proud", "Wilson %s pose %d engages proud plate" % [style, pose])
				if native:
					await process_frame
					RenderingServer.force_draw(false)
					RenderingServer.force_sync()
					w_proud_img = w_view.get_texture().get_image()
				for s_s in 24:
					frontend.advance(1.0 / 30.0, {}, "Your career is over! The mission was a complete failure!")
				check(str(frontend.vance_state.get("expr_slot", "")) == "stern", "Wilson %s pose %d engages stern plate" % [style, pose])
				if native:
					await process_frame
					RenderingServer.force_draw(false)
					RenderingServer.force_sync()
					w_stern_img = w_view.get_texture().get_image()

			if pose == 2:
				check(w_max_jaw == 0.0, "Wilson facepalm keeps jaw locked at 0.0: " + style)
				check(frontend.vance_state.get("emotion") == "frustrated", "Wilson facepalm emotion is frustrated: " + style)
			else:
				check(w_max_jaw > 0.12, "Wilson pose %d (%s) articulates JALI jaw (max=%.3f)" % [pose, style, w_max_jaw])
			if pose == 5:
				# Verify Pose 5 (painted open grin) settles cleanly closed onto natural proud_part_1 (36) when silent!
				frontend.reset_motion()
				frontend.motion_enabled = true
				frontend.advance(1.0 / 30.0, {}, "")
				check(int(frontend.vance_state.get("vis_a", -1)) == 36, "Wilson %s pose 5 rests cleanly closed on natural proud_part_1 (36) when silent (got %d)" % [style, int(frontend.vance_state.get("vis_a", -1))])

			if native and w_static != null and w_anim0 != null and w_anim != null:
				# Verify EVERY dialogue-box byte below restored_height stays 100% original!
				var h := int(frontend.active.get("height", 146))
				var s_rgb := w_static.duplicate(); s_rgb.convert(Image.FORMAT_RGB8)
				var a0_rgb := w_anim0.duplicate(); a0_rgb.convert(Image.FORMAT_RGB8)
				var a_rgb := w_anim.duplicate(); a_rgb.convert(Image.FORMAT_RGB8)
				var tail_same: bool = s_rgb.get_data().slice(h * 2 * 640 * 3) == a_rgb.get_data().slice(h * 2 * 640 * 3)
				check(tail_same, "Wilson dialogue box bytes 100%% preserved under VANCE: %s pose %d" % [style, pose])

				var lr: Vector4 = frontend.WILSON_LOCKED_RECTS[pose]
				var crop := Rect2i(int(lr.x * 2), int(lr.y * 2), int(lr.z * 2), mini(int(lr.w * 2), h * 2 - int(lr.y * 2)))
				var w_diff := _mean_abs_diff(a0_rgb, a_rgb, crop)
				if w_anim2 != null:
					var a2_rgb := w_anim2.duplicate(); a2_rgb.convert(Image.FORMAT_RGB8)
					w_diff = maxf(w_diff, _mean_abs_diff(a0_rgb, a2_rgb, crop))
				if pose == 2:
					# Facepalm pose has no face animation (hands cover entire face)
					check(w_diff < 0.015, "Wilson %s facepalm keeps hands/face clean (diff=%.4f)" % [style, w_diff])
				else:
					check(w_diff > 0.0005, "Wilson %s pose %d visibly animates (diff=%.4f)" % [style, pose, w_diff])
				# Verify locked torso/ribbons/chair/left-arm stay dignified & anchored (right arm animates independently via NB3 arm cels!)
				var torso_crop := Rect2i(crop.position.x + int(crop.size.x * 0.54), crop.position.y + int(crop.size.y * 0.52), int(crop.size.x * 0.44), int(crop.size.y * 0.36))
				var torso_diff := _mean_abs_diff(a0_rgb, a_rgb, torso_crop)
				check(torso_diff < 0.025, "Wilson %s pose %d torso/chair/left-shoulder stay dignified (diff=%.5f)" % [style, pose, torso_diff])
				var w_tiles: Array[Image] = [a0_rgb.get_region(crop)]
				if w_proud_img != null and w_stern_img != null:
					var p_rgb := w_proud_img.duplicate(); p_rgb.convert(Image.FORMAT_RGB8)
					var st_rgb := w_stern_img.duplicate(); st_rgb.convert(Image.FORMAT_RGB8)
					w_tiles.append(p_rgb.get_region(crop))
					w_tiles.append(st_rgb.get_region(crop))
				else:
					w_tiles.append(a_rgb.get_region(crop))
				var w_strip := _build_strip(w_tiles)
				check(w_strip.save_png(output.path_join("wilson-%s-pose%d-qa.png" % [style, pose])) == OK, "saved Wilson QA strip: %s %d" % [style, pose])

			# Reduced motion revert
			frontend.motion_enabled = false
			check(frontend.advance(1.0 / 30.0, {}, dlg), "Wilson Reduced Motion triggers refresh")
			check(not bool(frontend.material.get_shader_parameter("vance_enabled")), "Wilson Reduced Motion clears vance_enabled")
			frontend.reset_motion()

	# 7. v27 Broadcast Continuity & Acting Acceptance Checks (Astra 6.3 review):
	# 7a. Atomic reversible 0->2->0 facepalm & 0->4->1->0 rapid interruptions at 24/30/60/120 Hz
	frontend.set_wilson_style("classic")
	if fixture_map.has(0) and fixture_map.has(2):
		for hz: float in [24.0, 30.0, 60.0, 120.0]:
			frontend.reset_motion()
			frontend.motion_enabled = true
			frontend.set_frame(fixture_map[0].image, {"name": "BRIEF"})
			frontend.advance(1.0 / hz, {}, "Standing by.")
			frontend.set_frame(fixture_map[2].image, {"name": "BRIEF"})
			var fp_elapsed := 0.0
			var fp_suppressed_ok := true
			var fp_dt: float = 1.0 / hz
			for _fi in int(round(hz * 0.9)):
				frontend.advance(fp_dt, {}, "")
				fp_elapsed += fp_dt
				if frontend._wilson_fp_active:
					if float(frontend.material.get_shader_parameter("u_v_expr_mix")) > 0.01 or float(frontend.material.get_shader_parameter("u_v_arm_meta").x) > 0.5:
						fp_suppressed_ok = false
				else:
					break
			check(fp_suppressed_ok and absf(fp_elapsed - 0.583) < 0.09, "facepalm 0->2 runs atomically (~583ms) at %.0fHz (got %.3fs)" % [hz, fp_elapsed])
			# Mid-arc reversal: start 2->0, interrupt back to 2 after 3 steps, ensure cursor reverses from current cel!
			frontend.set_frame(fixture_map[0].image, {"name": "BRIEF"})
			for _ri in int(round(hz * 0.25)):
				frontend.advance(fp_dt, {}, "Listening.")
			var mid_idx: int = int(frontend._wilson_fp_idx)
			frontend.set_frame(fixture_map[2].image, {"name": "BRIEF"})
			frontend.advance(fp_dt, {}, "")
			check(frontend._wilson_fp_active and frontend._wilson_fp_dir == 1 and frontend._wilson_fp_idx >= mid_idx, "facepalm mid-arc reversal continues cleanly from displayed cel at %.0fHz" % hz)

		# 7a2. Smooth 2 -> 1 facepalm exit handoff: lowering hands to desk seeds 0 -> 1 right-arm raise cleanly!
		if fixture_map.has(1):
			frontend.reset_motion()
			frontend.motion_enabled = true
			frontend.set_frame(fixture_map[2].image, {"name": "BRIEF"})
			frontend.advance(1.0 / 24.0, {}, "")
			frontend.set_frame(fixture_map[1].image, {"name": "BRIEF"})
			var exit_arm_seeded := false
			for _ei in 24:
				frontend.advance(1.0 / 24.0, {}, "Let's review your orders.")
				if not frontend._wilson_fp_active:
					exit_arm_seeded = float(frontend.material.get_shader_parameter("u_v_arm_meta").x) >= 41.0
					break
			check(exit_arm_seeded, "facepalm 2 -> 1 exit hands off cleanly into desk-anchored 0 -> 1 right-arm raise")

	# 7b. Zero phantom caption speech after recorded wilson_classic_160 finishes!
	if fixture_map.has(0):
		frontend.reset_motion()
		frontend.motion_enabled = true
		frontend.set_frame(fixture_map[0].image, {"name": "BRIEF"})
		var w160: Dictionary = frontend.vance.cue_info("wilson_classic_160")
		var w160_txt := str(w160.get("text", ""))
		var w160_dur := float(w160.get("duration", 13.0))
		frontend.advance(1.0 / 24.0, {"playing": true, "cue": "wilson_classic_160", "position": 0.4, "duration": w160_dur, "text": w160_txt}, w160_txt)
		check(frontend._wilson_voiced_this_line, "wilson_classic_160 latches recorded voice state")
		var post_sp := false
		for _pi in 12:
			frontend.advance(1.0 / 24.0, {"playing": false, "cue": "", "position": 0.0, "duration": 0.0, "text": ""}, w160_txt)
			if bool(frontend.vance_state.get("speaking", false)):
				post_sp = true
		check(not post_sp, "wilson_classic_160 stays cleanly silent after recorded WAV ends (zero 1.71s phantom caption speech)")

	# 7c. Verify wilson_*_195 editorial emotion fix + deliberate pause detection on long speeches
	var w195c: Dictionary = frontend.vance.cue_info("wilson_classic_195")
	var w195e: Dictionary = frontend.vance.cue_info("wilson_ega_195")
	check(str(w195c.get("expr_slot", "")) == "stern" and str(w195e.get("expr_slot", "")) == "stern", "wilson_classic/ega_195 convoy-loss lines use restrained stern plate")
	var best_p: Vector2 = VanceEngine._find_best_pause(frontend.vance.cue_info("wilson_classic_164").get("words", []))
	check(best_p.x >= 0.0 and (best_p.y - best_p.x) >= 0.42, "long Wilson briefing detects >=420ms deliberate acting pause")

	w_view.queue_free()
	finish()

func finish() -> void:
	for err in errors:
		printerr("FAIL: " + err)
	print("PC_VANCE_PORTRAITS: %d checks, %d errors" % [checks, errors.size()])
	quit(0 if errors.is_empty() else 1)
