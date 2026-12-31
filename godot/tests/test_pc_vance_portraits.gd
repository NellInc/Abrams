extends SceneTree
## Verifies the VANCE living portraits and the speech-to-emotion mapping for
## Commander, Gunner, Driver, Loader, and Col. Wilson (Classic & EGA/Black),
## with the inked and with the painted (Modern and Tactical) set of drawings,
## and plays every recorded line through the engine one film frame at a time.
## Runs headless checks by default; pass `-- --native [--output DIR]` for GPU
## rendering verification and visual QA contact sheets.

const Portraits = preload("res://scripts/pc_portrait_art.gd")
const Frontend = preload("res://scripts/pc_frontend_art.gd")
const PcAudio = preload("res://scripts/pc_audio.gd")
const VanceEngine = preload("res://scripts/pc_vance_engine.gd")
const VancePhonetics = preload("res://scripts/pc_vance_phonetics.gd")
const VanceSheet = preload("res://scripts/pc_vance_sheet.gd")
const VanceActing = preload("res://scripts/pc_vance_acting.gd")
const BridgeViewer = preload("res://scripts/pc_bridge_viewer.gd")
const LIPS_SHUT := [VanceSheet.REST, VanceSheet.SEAL, VanceSheet.SEAL_ROUND]
const PACKS := ["pc-vance-v1", "pc-vance-modern-v1"]

var checks := 0
var errors: Array[String] = []
var art := ""   # which set of drawings the checks are about, for the messages
var native := false
var output := ""

func check(ok: bool, reason: String) -> void:
	checks += 1
	if ok or errors.size() >= 40: return
	errors.append(art + reason)
	printerr("FAIL: " + art + reason)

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

	_check_words()
	_check_art(root_path)
	_check_recordings(root_path, "local-art/pc-vance-modern-v1", 1)
	_check_recordings(root_path, "local-art/pc-vance-v1", 4)
	_check_audio(root_path)
	await _check_crew_portraits(root_path, [false, true])
	await _check_wilson_pages(root_path, [false, true])
	finish()

func _check_words() -> void:
	# 1. Words to sounds, and sounds to mouths
	# As they are said, not as they are spelled: from the list of all the words in the game, and by rule for a name it can't know.
	var said := {"sabot,": "S EY1 B OW0", "enough!": "IH0 N AH1 F", "one": "W AH1 N", "bomb": "B AA1 M", "know": "N OW1", "could": "K UH1 D",
		"Colonel": "K ER1 N AH0 L", "Sergeant.": "S AA1 R JH AH0 N T", "every": "EH1 V R IY0", "live": "L IH1 V", "the": "DH AH0",
		"M113": "EH1 M W AH1 N W AH1 N TH R IY1", "T-72,": "T IY1 S EH1 V AH0 N T IY0 T UW1", "048": "Z IH1 R OW0 F AO1 R EY1 T",
		"GPS": "JH IY1 P IY1 EH1 S", "FSTs": "EH1 F EH1 S T IY1 Z", "Wright": "R AY1 T", "Dale": "D EY1 L", "...": ""}
	for word: String in said: check(" ".join(VancePhonetics.word_to_phones(word)) == said[word], "\"%s\" is said %s (got %s)" % [word, said[word], VancePhonetics.word_to_phones(word)])
	_check_shapes("Boom! Bump!", ["M", "B", "P"], "his lips shut", func(d: int) -> bool: return d in [VanceSheet.SEAL, VanceSheet.SEAL_ROUND])
	_check_shapes("Five! Fire!", ["F", "V"], "his teeth on his lip", func(d: int) -> bool: return d in [VanceSheet.BITE, VanceSheet.BITE_OPEN])
	_check_shapes("Stop! Target!", ["AA"], "his jaw well down", func(d: int) -> bool: return d >= VanceSheet.EASY and VanceSheet.openness(d) >= 0.6)
	_check_shapes("Two! Move!", ["UW"], "his lips rounded", func(d: int) -> bool: return d >= VanceSheet.ROUND and d < VanceSheet.GRIN)
	_check_shapes("See! Leave!", ["IY"], "his lips spread", func(d: int) -> bool: return d >= VanceSheet.SPREAD and d < VanceSheet.HALF_ROUND)
	_check_shapes("One! Once!", ["W"], "his lips rounded", func(d: int) -> bool: return d >= VanceSheet.HALF_ROUND and d < VanceSheet.GRIN)
	_check_shapes("Enough! Enough!", ["F"], "his teeth on his lip", func(d: int) -> bool: return d in [VanceSheet.BITE, VanceSheet.BITE_OPEN])
	_check_quick_words()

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

func _check_art(root_path: String) -> void:
	# 3. The art: maps, stations, a plate for each mood, and a sheet of drawings for every face on every plate.
	for pack: String in PACKS: _check_faces(root_path, pack)
	var engine = VanceEngine.new()
	check(engine.load_sources(root_path, [], true), "VANCE asset pack loaded from local-art/pc-vance-v1")
	check(engine.speech_timings.size() >= 450, "all crew WAV speech timings loaded (got %d)" % engine.speech_timings.size())
	var sample_info: Dictionary = engine.cue_info("pc_right_tread_is_getting_really_bad")
	check(sample_info.get("energy") is Array and (sample_info.get("energy") as Array).size() >= 20, "WAV 25Hz acoustic energy envelope loaded for voiced cues")
	check(engine.line_phones.size() == engine.speech_timings.size(), "every recording has its aligned phones (%d of %d)" % [engine.line_phones.size(), engine.speech_timings.size()])
	# Each man once, because his pictures are large: his map, his station and the plates for his moods.
	var plates := {"commander": ["stern", "alarmed", "proud"], "gunner": ["stern", "alarmed", "proud"], "driver": ["stern", "alarmed", "proud"], "loader": ["stern", "alarmed", "proud"],
		"0": ["stern", "proud"], "1": ["stern", "proud"], "2": [], "3": ["stern"], "4": ["stern"], "5": ["proud"]}
	for k in ["crew:commander", "crew:gunner", "crew:driver", "crew:loader",
			"wilson:classic:0", "wilson:classic:1", "wilson:classic:2", "wilson:classic:3", "wilson:classic:4", "wilson:classic:5",
			"wilson:ega:0", "wilson:ega:1", "wilson:ega:2", "wilson:ega:3", "wilson:ega:4", "wilson:ega:5"]:
		check(engine.has_portrait(k) and engine._ensure_portrait_loaded(k), "VANCE catalog & maps present: " + k)
		check(engine.bg_textures.has(k) == k.begins_with("crew:"), "bespoke M1 Abrams station loaded for the crew: " + k)
		for mood in plates[k.get_slice(":", k.get_slice_count(":") - 1)]:
			check(engine.expr_textures.get(k, {}).has(mood), "%s plate loaded: %s" % [mood, k])
	check(bool(engine.catalog["wilson:classic:2"].get("face_occluded", false)), "Classic Wilson facepalm marked face_occluded")
	check(bool(engine.catalog["wilson:ega:2"].get("face_occluded", false)), "EGA Wilson facepalm marked face_occluded")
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
	check(int(st_sil0.get("vis_a", -1)) == VanceSheet.REST and lock_mat.get_shader_parameter("u_sheet_show").x == 0.0, "before his first word the inked Wilson rests with the drawing of a shut mouth, over a plate that shows an open one")
	w62_sil["snap_emotion"] = false
	var st_sub: Dictionary = engine.apply_to_material(lock_mat, "wilson:classic:5", 1.0 / 60.0, w62_sil, true)
	check(absf(float(st_sub.get("rig_dx", 0.0)) - float(st_sil0.get("rig_dx", 0.0))) < 1e-6 and int(st_sub.get("vis_a", -1)) == VanceSheet.REST, "24fps clock lock holds exact frame across 60Hz sub-tick")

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

func _check_audio(root_path: String) -> void:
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
		audio.sync_wilson_dialogue('"What are you..an idiot?"', "ega", 2)
		check(audio.active_wilson_cue == "wilson_051" and audio.wilson_player.bus == audio.hands_bus and AudioServer.get_bus_index(audio.hands_bus) > 0, "Wilson is heard from behind his hands, muffled by them")
		audio.sync_wilson_dialogue('"A damn good piece of work Soldier!"', "ega", 5)
		check(audio.active_wilson_cue == "wilson_062" and audio.wilson_player.bus == audio.presentation_bus, "and clearly again when they are down")
		audio.clear_wilson_dialogue()
		# While the typed words still fit several recordings his voice is on its way, so his lips wait for it.
		audio.sync_wilson_dialogue('"Soldier, this war isn\'t going to be', "classic", 0)
		check(bool(audio.active_wilson_voice_state().get("due", false)), "Wilson ambiguous typewriter prefix reports a voice that is due")
		audio.sync_wilson_dialogue('"These words are in no recording of his."', "classic", 0)
		check(not bool(audio.active_wilson_voice_state().get("due", true)), "Wilson words without a recording report no voice due")
		audio.clear_wilson_dialogue()
		_check_his_words(root_path, audio)
		# Between battles every frame of the original reports its sound off. His voice goes on through them, until the player's
		# own switches or the end of the page stop it.
		var silent_frame := {"schema": 3, "frame": 1, "epoch": 0, "last_id": 0, "events": [], "active": false, "enabled": false, "loops": {}}
		for ending in ["", "set_focus_muted", "set_transport_muted", "set_source_paused", "stop_all"]:
			audio.clear_wilson_dialogue()
			audio.sync_wilson_dialogue('"Makes me mad!"', "ega", 1)
			for k in 3:
				silent_frame.frame += 1
				audio.apply_audio(silent_frame)
			check(audio.failure.is_empty() and bool(audio.active_wilson_voice_state().get("playing", false)), "the original's silent frames leave Wilson's voice alone")
			if ending.is_empty(): continue
			if ending == "stop_all": audio.stop_all()
			else: audio.call(ending, true)
			check(not audio.wilson_player.playing and audio.active_wilson_cue.is_empty(), "Wilson stops for " + ending)
			if ending == "stop_all": continue
			audio.call(ending, false)
			audio.sync_wilson_dialogue('"Makes me mad!"', "ega", 1)
			check(not audio.wilson_player.playing, "a line cut off by %s does not begin again" % ending)
			audio.clear_wilson_dialogue()
			audio.call(ending, true)
			audio.sync_wilson_dialogue('"Makes me mad!"', "ega", 1)
			audio.call(ending, false)
			audio.sync_wilson_dialogue('"Makes me mad!"', "ega", 1)
			check(audio.wilson_player.playing, "a page that came up during %s is spoken after it" % ending)
		audio.clear_wilson_dialogue()
		_check_levels(audio)
	audio.reset_timeline()
	check(audio.active_voice_cue == "" and audio.active_voice_speaker == -1, "reset_timeline clears voice attribution")
	audio.queue_free()

## A soft line is no longer lost after a loud one, and a volume slider moved while somebody speaks leaves him at his level.
func _check_levels(audio: Node) -> void:
	var levels: Array = []
	for style: String in audio.wilson_manifest.banks:
		for cue: String in audio.wilson_manifest.banks[style]:
			audio.active_wilson_style = style
			audio.active_wilson_cue = cue
			levels.append(float(audio.wilson_manifest.banks[style][cue].rms_dbfs) + audio._wilson_volume_db())
	audio.stop_wilson()
	levels.sort()
	check(levels.size() > 400 and levels[-1] - levels[0] < 7.0 and levels[levels.size() * 9 / 10] - levels[levels.size() / 10] < 2.5, "Wilson's lines come out nearly level: %.1f dB between the softest and the loudest" % (levels[-1] - levels[0]))
	audio.sync_wilson_dialogue('"Makes me mad!"', "ega", 1)
	var level: float = audio.wilson_player.volume_db
	audio.set_mix(audio.mix)
	check(audio.wilson_player.playing and is_equal_approx(audio.wilson_player.volume_db, level), "a volume slider moved while Wilson speaks leaves him at his level")
	audio.clear_wilson_dialogue()
	# Thirteen of the crew's recordings are much quieter than the rest (tests/test_pc_crew_voice.py measures them all).
	var own: AudioStream = audio.get_stream("voice_pc_out_of_fuel")
	var lift := func() -> float: return audio.voice.volume_db - linear_to_db(audio.volume * audio.voice_volume * 0.8)
	audio.muted = false                          # stop_all() left the original's mute on
	audio.speak_attributed("pc_out_of_fuel", 2, "we are out of fuel")
	check(audio.voice.playing and is_equal_approx(lift.call(), audio.QUIET_CALLS.pc_out_of_fuel if audio.voice.stream == own else 0.0), "a quiet recording of the crew's is played louder")
	audio.voice.stream = own
	audio.set_mix(audio.mix)
	check(is_equal_approx(lift.call(), audio.QUIET_CALLS.pc_out_of_fuel), "a volume slider moved while he speaks leaves it so")
	audio.voice.stream = audio.get_stream("voice_pc_hit_zero_four_three")
	audio.set_mix(audio.mix)
	check(is_zero_approx(lift.call()), "another reading of the line keeps its own level")
	audio.voice.stop()

func _check_crew_portraits(root_path: String, sets: Array) -> void:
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
	check(portraits.default_vance.loaded and portraits.modern_vance.loaded, "pc_portrait_art has both VANCE engines active")
	check(portraits.modern_textures.size() == 4, "all four painted crew portraits load")
	check(is_same(portraits.default_vance.speech_timings, portraits.modern_vance.speech_timings), "both engines share one copy of the timing tables")
	_check_prepare(root_path)
	_check_put_right(root_path)
	for modern: bool in sets:
		portraits.set_modern_art(modern)
		art = "[painted] " if modern else "[inked] "
		await _check_crew(portraits, crew_view, crew_bg, "modern-" if modern else "")
	art = ""
	crew_view.queue_free()
	portraits = null

func _check_wilson_pages(root_path: String, sets: Array) -> void:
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
	check(frontend.default_vance.loaded and frontend.modern_vance.loaded, "pc_frontend_art has both VANCE engines active")
	check(frontend.modern_classic_portraits.size() == 6 and frontend.modern_black_portraits.size() == 6, "all twelve painted Wilson pictures match their manifest and load")
	for modern: bool in sets:
		frontend.set_modern_art(modern)
		check(frontend.vance == (frontend.modern_vance if modern else frontend.default_vance), "Wilson uses the drawings of the art on show")
		art = "[painted] " if modern else "[inked] "
		await _check_wilson(root_path, frontend, w_view, w_bg, "modern-" if modern else "")
	w_view.queue_free()

## One of his pages as the original writes it: white letters of its own font in the blue box, ten rows to a line.
func _write_page(font: PackedByteArray, lines: PackedStringArray) -> Image:
	var page := Image.create_empty(320, 200, false, Image.FORMAT_RGB8)
	page.fill(Color8(85, 85, 255))
	for n in lines.size():
		for i in lines[n].length():
			var glyph := 4 + (lines[n].unicode_at(i) - font[2]) * 8
			for dy in 8:
				for dx in 8:
					if font[glyph + dy] & (128 >> dx): page.set_pixel(8 + i * 8 + dx, 199 - 10 * (lines.size() - n) + dy, Color.WHITE)
	return page

## Whatever his page says, the portrait reads it from the top line down and finds the recording of exactly those words.
func _check_his_words(root_path: String, audio) -> void:
	var office = Frontend.new()
	root.add_child(office)
	check(office.typography.load_sources(root_path.path_join("GAME")), "the original's lettering loads")
	var font: PackedByteArray = office.typography.fonts.get(office.typography.FONT_SOURCES["8X8.FNT"], PackedByteArray())
	var pages := [["wilson_027", PackedStringArray(['"I\'ll put this simply... Good guys help', "other good guys.  They don't blast them", 'into the ground with heat rounds."'])]]   # to the edge of the screen
	for cue: String in audio.wilson_manifest.banks.classic:
		for words: String in audio.wilson_manifest.banks.classic[cue].match_texts:
			var lines := PackedStringArray([""])
			for word in words.split(" ", false):
				if lines[-1].length() + word.length() > 36: lines.append("")
				lines[-1] += word if lines[-1].is_empty() else " " + word
			pages.append([cue, lines])
	var lost: Array = []
	for page in pages:
		if font.is_empty(): break
		office.typography.set_office_dialogue(_write_page(font, page[1]), 197 - 10 * page[1].size())
		if audio.wilson_cue_for_dialogue(office._wilson_visible_dialogue()) != page[0]: lost.append(page[0])
	check(pages.size() > 200 and lost.is_empty(), "every page he can show finds its recording (%d of %d do not: %s)" % [lost.size(), pages.size(), str(lost.slice(0, 8))])
	office.queue_free()

## One caption spoken at an even pace, two sentences: each of these sounds must show its own shape of mouth, and the lips must
## meet before, between and after the sentences.
func _check_shapes(text: String, sounds: Array, shape: String, fits: Callable) -> void:
	var length: float = VanceEngine.estimate_text_duration(text)
	var phones: Array = VanceSheet.text_phones(text.split(" "), 0, 0.20, length - 0.06, VancePhonetics)
	var sheet: PackedInt32Array = VanceSheet.plan(phones, [], maxf(length, float(phones[-1][2]) + 0.15))
	var heard := 0
	var shown := 0
	for phone in phones:
		if not str(phone[0]).rstrip("012") in sounds: continue
		heard += 1
		for f in range(VanceSheet.frame_at(float(phone[1]) - 0.06), mini(sheet.size(), VanceSheet.frame_at(float(phone[2])) + 1)):
			if fits.call(sheet[f]): shown += 1; break
	check(heard > 0 and shown == heard, "\"%s\" shows %s on every %s (%d of %d)" % [text, shape, "/".join(sounds), shown, heard])
	check(sheet[0] == VanceSheet.REST and sheet[-1] == VanceSheet.REST, "\"%s\" starts and ends with the mouth at rest" % text)
	for phone in phones:
		if phone[0] == "-": check(sheet[VanceSheet.frame_at((float(phone[1]) + float(phone[2])) * 0.5)] in LIPS_SHUT, "\"%s\" shuts the mouth between sentences" % text)
	check(_flickers(sheet).is_empty(), "\"%s\": no mouth flashes by" % text)

## Frames that jump: the jaw falls and is back up, or the lips change family and change back, within one frame. Lips and teeth
## that meet are quick by nature.
func _flickers(sheet: PackedInt32Array, phones: Array = []) -> Array:
	var out: Array = []
	var ws: Array = phones.filter(func(p): return p[0] == "W")   # round, even where there is only a frame for it
	for f in range(1, sheet.size() - 1):
		var a: float = VanceSheet.openness(sheet[f - 1])
		var b: float = VanceSheet.openness(sheet[f])
		var c: float = VanceSheet.openness(sheet[f + 1])
		var kind: int = VanceSheet._family(sheet[f - 1])
		var w: bool = ws.any(func(p): return f >= VanceSheet.frame_at(float(p[1]) - 0.06) and f <= VanceSheet.frame_at(float(p[2])))
		if b - maxf(a, c) > 0.31 or (not w and kind >= 0 and kind == VanceSheet._family(sheet[f + 1]) and VanceSheet._family(sheet[f]) >= 0 and kind != VanceSheet._family(sheet[f])): out.append(f)
	return out

func _touches(drawing: int) -> bool: return drawing > VanceSheet.REST and drawing < VanceSheet.EASY

## "We've been hit", as fast as the crew say it: W, EE, V and B in a sixth of a second. Wherever the frames happen to fall in it, each
## sound shows its own mouth, one after the other; only the EE, the shortest, may give its frame to the W. 359 of the recordings begin like this.
func _check_quick_words() -> void:
	var mouths: Array = [["rounded", func(d): return VanceSheet._family(d) >= 2],
		["teeth on the lip", func(d): return d in [VanceSheet.BITE, VanceSheet.BITE_OPEN]], ["lips shut", func(d): return d in [VanceSheet.SEAL, VanceSheet.SEAL_ROUND]], ["open", func(d): return VanceSheet._family(d) >= 0]]
	var spread := 0
	for silence in range(25, 30):
		var met := 0
		var shown: PackedInt32Array = VanceSheet.plan(VanceSheet.parse_track("-:%d 0|W:7 IY1:3 V:2 1|B:5 IH1:6 N:4 2|HH:9 IH1:11 T:10 -:30" % silence), [], 1.2)
		for drawing in shown:
			if met < mouths.size() and mouths[met][1].call(drawing): met += 1
		spread += int(Array(shown).any(func(d): return VanceSheet._family(d) == 1))
		check(met == mouths.size(), "\"We've been\" %d ms into the line shows every one of its mouths%s" % [silence * 10, "" if met == mouths.size() else ", but not " + mouths[met][0]])
	check(spread >= 4, "\"We've been\" spreads his lips where there is a frame for the EE (in %d places of 5)" % spread)

## How far the lips of a drawing really are apart, as a part of this face's widest: the tool measured it on the drawing.
func _parted(face: Dictionary, drawing: int) -> float:
	if drawing < VanceSheet.EASY: return float(face.open.get(["rest", "seal", "seal_round", "bite", "bite_open", "hiss", "hiss_wide", "hiss_round"][drawing], 0.0))
	if drawing == VanceSheet.GRIN: return float(face.open.get("grin", 0.0))
	return float(face.open[["easy", "spread", "half", "round"][(drawing - VanceSheet.EASY) / 9] + str((drawing - VanceSheet.EASY) % 9)])

## The sheets of drawings: one for every face on every plate it is shown on, made from that very plate. Its lips part by even
## steps and its chin goes down with them. The tool measured both on the drawings (tools/build_pc_vance_faces.py).
func _check_faces(root_path: String, pack: String) -> void:
	var folder := root_path.path_join("local-art").path_join(pack)
	var data = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("faces.json")))
	check(data is Dictionary and int(data.get("schema", 0)) == 1, pack + ": its drawings are listed")
	if not data is Dictionary: return
	var engine = VanceEngine.new()
	engine.load_sources(root_path, [], true, "local-art/" + pack)
	var wanted := {}
	for key: String in engine.catalog:
		var entry: Dictionary = engine.catalog[key]
		if bool(entry.get("face_occluded", false)) or engine._face_key(key) != key: continue
		for mood: String in [""] + entry.get("expressions", {}).keys(): wanted["%s|%s" % [key, mood]] = entry
	var missing: Array = wanted.keys().filter(func(id): return not data.faces.has(id))
	check(missing.is_empty() and data.faces.size() == wanted.size(), "%s: every face has its drawings in every mood (missing %s)" % [pack, missing])
	var stale: Array = []
	var shapes: Array = []
	var stiff: Array = []
	var uneven: Array = []
	for id: String in data.faces:
		var face: Dictionary = data.faces[id]
		var file := folder.path_join(str(face.file))
		if not FileAccess.file_exists(file) or FileAccess.get_sha256(file) != str(face.sha256): stale.append(id); continue
		if not wanted.has(id): stale.append(id); continue
		var mood := id.get_slice("|", 1)
		if not mood.is_empty() and FileAccess.get_sha256(folder.path_join(str(wanted[id].expressions[mood]))) != str(face.plate): stale.append(id)
		var picture := Image.load_from_file(file)
		var cell: Array = face.cell
		var rows := ceili(VanceSheet.COUNT / 7.0)
		if picture == null or picture.get_size() != Vector2i(int(cell[0]) * 7, int(cell[1]) * rows + int(cell[2]) * ceili(VanceActing.LOOKS.size() / 7.0)): shapes.append(id)
		for rect in [face.mouth, face.brow]: if rect[0] < 0.0 or rect[1] < 0.0 or rect[0] + rect[2] > 1.0 or rect[1] + rect[3] > 1.0: shapes.append(id)
		for lips in ["easy", "spread", "half", "round"]:
			var row: Array = range(9).map(func(i): return float(face.chin[lips + str(i)]))
			var least := 99.0
			for i in 8: least = minf(least, row[i + 1] - row[i])
			if least < -1.0 or row[8] < 12.0 or row[8] - row[0] < 8.0: stiff.append("%s %s %s" % [id, lips, row])
			var apart: Array = range(9).map(func(i): return float(face.open[lips + str(i)]))
			var steps: Array = range(8).map(func(i): return apart[i + 1] - apart[i])
			if steps.min() < -0.03 or steps.max() > 0.26 or apart[8] < 0.7: uneven.append("%s %s %s" % [id, lips, apart])
		if maxf(float(face.chin.seal), float(face.chin.hiss)) > 2.0: stiff.append(id + " opens where its lips or teeth meet")
		if maxf(float(face.open.seal), float(face.open.seal_round)) > 0.05: uneven.append(id + " does not shut its lips on M, B and P")
		for held in ["bite", "bite_open", "hiss", "hiss_wide", "hiss_round"]:
			if float(face.open[held]) < 0.06: uneven.append("%s shuts its mouth on F, S or SH (%s)" % [id, held])
	check(stale.is_empty(), "%s: every sheet is the one that was built, from the plate on show (not so: %s)" % [pack, stale])
	check(shapes.is_empty(), "%s: every sheet holds %d mouths and %d looks in place (not so: %s)" % [pack, VanceSheet.COUNT, VanceActing.LOOKS.size(), shapes])
	check(stiff.is_empty(), "%s: the chin goes down with every mouth (not so: %s)" % [pack, stiff])
	check(uneven.is_empty(), "%s: every mouth opens by even steps (not so: %s)" % [pack, uneven])

## Who says a recorded line. Wilson says his from each pose in turn.
func _portrait_for(cue: String, info: Dictionary, n: int) -> String:
	if cue.begins_with("wilson_"): return "wilson:%s:%d" % [cue.get_slice("_", 1), [0, 1, 3, 4, 5][n % 5]]
	var names := ["commander", "gunner", "driver", "loader"]
	var speaker = info.get("speaker")
	if speaker != null and int(speaker) in [0, 1, 2, 3]: return "crew:" + names[int(speaker)]
	var role := str(info.get("role", "")).to_lower()
	if role.begins_with("pc_crew_"): return "crew:" + names[int(role.trim_prefix("pc_crew_"))]
	return "crew:" + (role if role in names else ("gunner" if cue == "on_the_way" else "loader"))

## Every recording, played through the engine at 24 frames a second as a player would see it, with stand-ins for the pictures.
func _check_recordings(root_path: String, subdir: String, every: int) -> void:
	var pack := subdir.get_file()
	var engine = VanceEngine.new()
	check(engine.load_sources(root_path, [], true, subdir), "drawings loaded for the recordings: " + pack)
	engine._lazy_lru = false
	for key: String in engine.catalog:
		engine.pbr_textures[key] = engine.fallback_atlas
		var plates := {}
		for slot in engine.catalog[key].get("expressions", {}): plates[slot] = engine.fallback_atlas
		engine.expr_textures[key] = plates
	for id: String in engine.faces: engine.sheets[id] = engine.fallback_atlas
	for style in ["classic", "ega"]: engine.wilson_arm_atlases[style] = engine.fallback_atlas
	var mat := ShaderMaterial.new()
	var cues: Array = engine.speech_timings.keys()
	cues.sort()
	var count := {"lines": 0, "seal": 0, "seals": 0, "brief": 0, "bite": 0, "bites": 0, "rounded": 0, "rounds": 0, "smiles": 0, "smiled": 0, "laughs": 0, "laughed": 0, "flashed": 0, "hurried": 0}
	var fastest := 0.0
	var faults := {"no phones": [], "no director's note": [], "flashed a mouth": [], "left out a W": [], "used a drawing that his plate has not got": [],
		"kept its mouth open in a pause": [], "moved its lips after the voice": [], "blinked behind dark glasses": [], "moved too far or too fast": [],
		"jumped to a strong look": [], "smiled with its mouth alone": [], "shut its lips for an instant before a smile": []}
	var looks := {}
	var lags: Array = range(-5, 6)
	var sums: Array = lags.map(func(_l): return [0.0, 0.0, 0.0, 0.0, 0.0, 0.0])   # n, x, y, xx, yy, xy of opening against loudness
	for n in range(0, cues.size(), every):
		var cue: String = cues[n]
		var info: Dictionary = engine.cue_info(cue)
		var phones: Array = VanceSheet.parse_track(str(engine.line_phones.get(cue, {}).get("phones", "")))
		if phones.is_empty(): faults["no phones"].append(cue); continue
		if engine.note_for(cue).is_empty() and str(info.get("role", "")) != "Radio": faults["no director's note"].append(cue)
		var key := _portrait_for(cue, info, n)
		var actor := "wilson" if key.begins_with("wilson") else key.get_slice(":", 1)
		var emotion := str(info.get("emotion", "firm"))
		var length := float(info.duration)
		var energy: Array = info.get("energy", [])
		var speech := {"active": true, "line_id": "cue:" + cue, "text": str(info.get("text", "")), "duration": length, "energy": energy,
			"emotion": emotion, "expr_slot": VanceEngine.emotion_to_expr_slot(emotion, actor), "edge_lock": actor != "wilson", "snap_emotion": true}
		engine.reset_state(key)
		var shown := PackedInt32Array()
		var worn := PackedStringArray()                      # the look on his face
		var parted := PackedFloat64Array()                   # how far his lips really are apart, frame by frame
		var before := Vector3.ZERO
		var last_look := ""
		var steady := true
		for f in int(ceilf(length * 24.0)):
			speech.position = float(f) / 24.0
			var seen: Dictionary = engine.apply_to_material(mat, key, 1.0 / 24.0, speech, true)
			speech.snap_emotion = false
			shown.append(int(seen.vis_a))
			worn.append(str(seen.look))
			parted.append(_parted(engine.faces["%s|%s" % [engine._face_key(key), seen.expr_slot]], int(seen.vis_a)))
			if int(seen.vis_a) < 0 or int(seen.vis_a) >= VanceSheet.COUNT or (int(seen.vis_a) == VanceSheet.GRIN and seen.expr_slot != "proud"):
				if not cue in faults["used a drawing that his plate has not got"]: faults["used a drawing that his plate has not got"].append(cue)
			if actor == "commander" and float(seen.blink) > 0.0 and not cue in faults["blinked behind dark glasses"]: faults["blinked behind dark glasses"].append(cue)
			looks[seen.look] = true
			if f > 0 and seen.look != last_look and VanceActing.toward(last_look, seen.look) != seen.look and not cue in faults["jumped to a strong look"]:
				faults["jumped to a strong look"].append(cue)
			last_look = seen.look
			var rig := Vector3(float(seen.rig_dx), float(seen.rig_dy), float(seen.rig_roll))
			if actor == "wilson":
				if f >= 2: fastest = maxf(fastest, (rig - before).length())
				steady = steady and (f < 2 or (rig - before).length() < 0.0014)
			else: steady = steady and absf(rig.x) + absf(rig.y) + absf(rig.z) < 0.06
			before = rig
		if not steady: faults["moved too far or too fast"].append(cue)
		if not _flickers(shown, phones).is_empty(): faults["flashed a mouth"].append(cue)
		count.flashed += int(range(1, parted.size() - 1).any(func(f): return parted[f] - maxf(parted[f - 1], parted[f + 1]) > 0.31))
		for f in range(1, shown.size() - 1):                 # lips or teeth that touch for one frame, between two open mouths
			count.brief += int(_touches(shown[f]) and not _touches(shown[f - 1]) and not _touches(shown[f + 1]))
		for f in range(1, shown.size() - 1):                 # a vowel at its widest, for one frame only
			count.hurried += int(shown[f] >= VanceSheet.EASY and shown[f] < VanceSheet.GRIN and shown[f - 1] != shown[f] and shown[f + 1] != shown[f]
				and VanceSheet.openness(shown[f]) - maxf(VanceSheet.openness(shown[f - 1]), VanceSheet.openness(shown[f + 1])) >= 0.15)
		count.lines += 1
		# How wide he opens against how loud he is, with the picture shifted a frame at a time.
		if not energy.is_empty():
			var top := maxf(12.0, float(energy.max()))
			for l in lags.size():
				for f in shown.size():
					var at := (float(f + lags[l]) / 24.0) * 25.0 - 0.5
					if at < 0.0 or at >= float(energy.size() - 1): continue
					var loud := lerpf(float(energy[int(at)]), float(energy[int(at) + 1]), at - floorf(at)) / top
					var wide := parted[f]
					var add := [1.0, wide, loud, wide * wide, loud * loud, wide * loud]
					for k in 6: sums[l][k] += add[k]
		for phone in phones:
			var sound := str(phone[0]).rstrip("012")
			var a := float(phone[1])
			var b := float(phone[2])
			if int(phone[3]) < 0 and sound != str(phone[0]):  # the vowel of a laugh, which is in no word
				var f: int = VanceSheet.frame_at((a + b) * 0.5 - VanceSheet.LEAD)
				count.laughs += 1
				count.laughed += int(shown[f] < VanceSheet.GRIN and VanceSheet.openness(shown[f]) >= 0.2 and worn[f] in ["beam", "squint"])
			if sound in ["M", "B", "P", "F", "V"]:
				var lips := sound in ["M", "B", "P"]
				var met := -1
				for f in range(VanceSheet.frame_at(a - 0.06), mini(shown.size(), VanceSheet.frame_at(b) + 1)):
					if shown[f] in LIPS_SHUT if lips else shown[f] in [VanceSheet.BITE, VanceSheet.BITE_OPEN]: met = f
				count["seals" if lips else "bites"] += 1
				count["seal" if lips else "bite"] += int(met >= 0)
			elif sound == "W":
				var round := func(d: int) -> bool: return d in [VanceSheet.SEAL_ROUND, VanceSheet.HISS_ROUND] or VanceSheet._family(d) >= 2
				count.rounds += 1
				count.rounded += int(round.call(shown[mini(shown.size() - 1, VanceSheet.frame_at((a + b) * 0.5 - VanceSheet.LEAD))]))   # the frame that shows its middle
				if not range(VanceSheet.frame_at(a - 0.04), mini(shown.size(), VanceSheet.frame_at(b) + 1)).any(func(f): return round.call(shown[f])) and not cue in faults["left out a W"]: faults["left out a W"].append(cue)
			elif sound == "-" and b - a >= 0.33:
				var middle: int = VanceSheet.frame_at((a + b) * 0.5)
				if middle < shown.size() and not shown[middle] in LIPS_SHUT + [VanceSheet.GRIN, VanceSheet.SPREAD] and not cue in faults["kept its mouth open in a pause"]:
					faults["kept its mouth open in a pause"].append(cue)
		# Afterwards he shuts his mouth, or smiles for a moment with his whole face and then lets it go.
		speech.active = false
		var pleased := str(engine._get_state(key).look) == "beam" or str(info.get("closing_emotion", emotion)) in VanceActing.SMILES
		count.smiles += int(pleased)
		var whole := shown.duplicate()
		for f in 48:
			var after: Dictionary = engine.apply_to_material(mat, key, 1.0 / 24.0, speech, true)
			whole.append(int(after.vis_a))
			if f == 5: count.smiled += int(pleased and after.look == "beam")
			var teeth := int(after.vis_a) in [VanceSheet.GRIN, VanceSheet.SPREAD]
			if teeth and f > 3 and f < 24 and after.look != "beam" and not cue in faults["smiled with its mouth alone"]: faults["smiled with its mouth alone"].append(cue)
			if ((f >= 3 and not teeth) or f >= 36) and int(after.vis_a) != VanceSheet.REST and not cue in faults["moved its lips after the voice"]: faults["moved its lips after the voice"].append(cue)
		var g := whole.find(VanceSheet.GRIN)
		while g > 0 and whole[g - 1] == VanceSheet.SPREAD: g -= 1
		var rest := 0
		while g - rest > 0 and whole[g - rest - 1] == VanceSheet.REST: rest += 1
		if rest > 0 and rest < 4 and not whole[g - rest - 1] in LIPS_SHUT: faults["shut its lips for an instant before a smile"].append(cue)
	var name := "%s, %d recordings" % [pack, count.lines]
	for fault in faults: check(faults[fault].is_empty(), "%s: a line %s: %s" % [name, fault, str(faults[fault].slice(0, 6))])
	var seal := float(count.seal) / maxf(1.0, count.seals)
	var bite := float(count.bite) / maxf(1.0, count.bites)
	var fit: Array = sums.map(func(q): return (q[5] - q[1] * q[2] / q[0]) / sqrt((q[3] - q[1] * q[1] / q[0]) * (q[4] - q[2] * q[2] / q[0])))
	var best: int = lags[fit.find(fit.max())]
	check(count.lines * every >= 860, name + ": all of them were played")
	for look in ["raise", "doubt", "knit", "beam", "squint", "press", "lift"]: check(looks.has(look), "%s: \"%s\" is on somebody's face" % [name, look])
	check(seal >= 0.99, "%s: lips meet on M, B and P (%d of %d)" % [name, count.seal, count.seals])
	check(count.brief <= 0.01 * count.lines, "%s: lips and teeth that touch do so for two frames or more, or something else touches next (%d for one)" % [name, count.brief])
	check(bite >= 0.99, "%s: teeth touch the lip on F and V (%d of %d)" % [name, count.bite, count.bites])
	check(count.rounded >= 0.97 * count.rounds, "%s: lips are round in the middle of a W (%d of %d)" % [name, count.rounded, count.rounds])
	check(count.flashed <= 0.05 * count.lines, "%s: his lips do not spring open for a single frame (they do in %d lines)" % [name, count.flashed])
	check(count.hurried <= 0.08 * count.lines, "%s: a vowel at its widest stays for two frames (%d of them do not)" % [name, count.hurried])
	check(count.smiles > 20 / every and count.smiled == count.smiles, "%s: whoever is pleased at the end smiles with his eyes as well (%d of %d)" % [name, count.smiled, count.smiles])
	check((count.laughs > 0 or every > 1) and count.laughed == count.laughs, "%s: he laughs with his mouth and his eyes (%d of %d)" % [name, count.laughed, count.laughs])
	check(best >= 0 and best <= 2, "%s: his mouth is with his voice, at most two frames ahead of it (it fits best %d frames ahead)" % [name, best])
	check(fit.max() >= 0.5, "%s: he opens wide where he is loud (%.2f)" % [name, fit.max()])        # not more: a short vowel keeps the jaw up, loud or not
	print("PC_VANCE_RECORDINGS: %s; lips meet %.1f%%, teeth on lip %.1f%%, mouth fits the voice best %d frames ahead (%.2f), Wilson's fastest move %.5f" % [name, seal * 100.0, bite * 100.0, best, fit.max(), fastest])
	if every == 1: _check_other_words(engine)

## The crew's calls and reports that are recorded in several wordings. Each keeps the mood and manner of its report, and he leans
## only on words he says.
func _check_other_words(engine) -> void:
	var calls := {}
	var tails := {}
	if not FileAccess.file_exists("res://assets/audio/crew_calls_provenance.json"):
		print("PC_VANCE_OTHER_WORDS: NOT RUN, the other wordings are not in this checkout")
		return
	for bank in ["gun_calls_provenance", "gun_calls_extra_provenance", "crew_calls_provenance"]:
		var read: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/audio/%s.json" % bank))
		calls.merge(read.samples)
		tails.merge(read.get("bearings", {}))
	var bearings: Array = tails.keys()
	var count := {"seal": 0, "seals": 0, "bite": 0, "bites": 0}
	var faults := {"flashed a mouth": [], "leans on a small word": [], "lost the manner of its report": []}
	var state: Dictionary = engine._get_state("crew:commander")
	for n in calls.size():
		var id: String = calls.keys()[n]
		var call: Dictionary = calls[id]
		var cue := str(call.cue)
		var words := str(call.text).split(" ", false)
		var phones := str(call.phones)
		var energy: Array = call.energy.duplicate()
		if cue == "impact_report":                           # a new opening before the recorded bearing
			cue = bearings[n * 7 % bearings.size()]
			phones += " " + str(tails[cue].phones)
			energy += tails[cue].energy
			for i in 4: phones = phones.replace("@%d|" % i, "%d|" % (words.size() + i))
			words.append_array(["Bearing", str(tails[cue].digits)])
		state.line = {}
		var speech := {"line_id": "cue:" + id, "cue": cue, "text": " ".join(words), "duration": energy.size() * 0.04, "energy": energy, "phones": phones, "position": 0.0}
		var line: Dictionary = engine._line_for(state, speech, "firm")
		engine._mouth_at(line, speech)
		var shown: PackedInt32Array = line.mouth
		if not _flickers(shown, line.phones).is_empty(): faults["flashed a mouth"].append(id)
		for w: int in line.acting.keys:
			if w < words.size() and VanceActing._bare(words[w]) in VancePhonetics.light(): faults["leans on a small word"].append(id)
		var note: Dictionary = engine.note_for(cue)
		var manner := str(note.get("manner", "nod"))
		var moves: Array = line.acting.beats
		if manner != "still" and (moves.is_empty() or int(moves[0][2]) != int(VanceActing.MANNERS.get(manner, VanceActing.NOD))): faults["lost the manner of its report"].append(id)
		if str(note.get("brow", "none")) == "knit" and not line.acting.looks.any(func(look): return look[2] == "knit"): faults["lost the manner of its report"].append(id)
		for phone in line.phones:
			var sound := str(phone[0])
			if not sound in ["M", "B", "P", "F", "V"]: continue
			var lips := sound in ["M", "B", "P"]
			var met := false
			for f in range(VanceSheet.frame_at(float(phone[1]) - 0.06), mini(shown.size(), VanceSheet.frame_at(float(phone[2])) + 1)):
				met = met or (shown[f] in LIPS_SHUT if lips else shown[f] in [VanceSheet.BITE, VanceSheet.BITE_OPEN])
			count["seals" if lips else "bites"] += 1
			count["seal" if lips else "bite"] += int(met)
	check(calls.size() > 1000, "the crew's calls in other words were found (%d)" % calls.size())
	for fault in faults: check(faults[fault].is_empty(), "a call in other words %s: %s" % [fault, str(faults[fault].slice(0, 6))])
	check(count.seal >= 0.99 * count.seals, "calls in other words: lips meet on M, B and P (%d of %d)" % [count.seal, count.seals])
	check(count.bite >= 0.99 * count.bites, "calls in other words: teeth touch the lip on F and V (%d of %d)" % [count.bite, count.bites])
	print("PC_VANCE_OTHER_WORDS: %d recordings; lips meet %d of %d, teeth on lip %d of %d" % [calls.size(), count.seal, count.seals, count.bite, count.bites])

## Pictures loaded ahead of time on a worker thread are the ones that would be loaded on the spot, whether they are left to
## finish, asked for half way, or thrown away half way.
func _check_prepare(root_path: String) -> void:
	var ids := ["crew:gunner", "crew:gunner|proud", "arm:classic", "crew:driver", "crew:loader"]
	var ahead = VanceEngine.new()
	var direct = VanceEngine.new()
	for engine in [ahead, direct]: engine.load_sources(root_path, [], true, "local-art/pc-vance-modern-v1")
	ahead.prepare(ids)
	check(not ahead._is_loaded(ids[0]), "preparing a portrait leaves the frame that asked for it alone")
	for i in 3000:
		if ahead._is_loaded(ids[0]) and ahead._is_loaded(ids[1]) and ahead._is_loaded(ids[2]) and ahead._is_loaded(ids[3]) and ahead._work.is_empty(): break
		ahead.prepare(ids)
		OS.delay_msec(5)
	check(ahead._is_loaded(ids[0]) and ahead._is_loaded(ids[1]) and ahead._is_loaded(ids[2]) and ahead._is_loaded(ids[3]), "portraits, their drawings and Wilson's arm load ahead of time")
	for i in 3000:
		if ahead._prepared.size() == ids.size() and ahead._work.is_empty(): break
		ahead.prepare(ids)
		OS.delay_msec(5)
	check(ahead._is_loaded(ids[0]) and ahead._loaded_order.size() == mini(3, ahead._room()), "preparing never pushes out a portrait to make room for another")
	direct._ensure_portrait_loaded(ids[0])
	direct._sheet(ids[1])
	for pictures in [["pbr_textures", ids[0]], ["bg_textures", ids[0]], ["sheets", ids[1]]]:
		check(ahead.get(pictures[0])[pictures[1]].get_image().get_data() == direct.get(pictures[0])[pictures[1]].get_image().get_data(), "prepared pictures match those loaded on the spot: " + pictures[0])
	check(ahead.expr_textures[ids[0]].keys() == direct.expr_textures[ids[0]].keys(), "prepared pictures include every plate")
	direct.prepare([ids[3]])
	check(direct._ensure_portrait_loaded(ids[3]) and direct._work.is_empty() and direct.expr_textures.has(ids[3]), "a portrait needed before it is ready is finished on the spot")
	# A browser has no worker thread. One picture a call there, the same pictures in the end, and a man who is needed early is finished as well.
	var alone = VanceEngine.new()
	alone.threads = false
	alone.load_sources(root_path, [], true, "local-art/pc-vance-modern-v1")
	var most := 0
	for i in 3000:
		if alone._is_loaded(ids[0]) and alone._is_loaded(ids[1]) and alone._work.is_empty(): break
		var before: int = alone._work.files.size() if not alone._work.is_empty() else -1
		alone.prepare(ids.slice(0, 2))
		if before >= 0 and not alone._work.is_empty(): most = maxi(most, before - alone._work.files.size())
		OS.delay_msec(5)
	check(alone._is_loaded(ids[0]) and alone._is_loaded(ids[1]) and most == 1, "without threads pictures load ahead of time as well, one a call (%d)" % most)
	alone.prepare([ids[3]])
	alone.prepare([ids[3]])
	check(alone._work.images.size() == 1 and alone._work.files.size() > 1, "without threads a set is half done after two calls")
	check(alone._ensure_portrait_loaded(ids[3]) and alone._work.is_empty(), "without threads, a portrait needed before it is ready is finished on the spot")
	for man: String in [ids[0], ids[3]]:
		check(alone.expr_textures[man].keys() == direct.expr_textures[man].keys() and alone.expr_textures[man].keys().all(func(mood): return alone.expr_textures[man][mood].get_image().get_data() == direct.expr_textures[man][mood].get_image().get_data())
			and alone.pbr_textures[man].get_image().get_data() == direct.pbr_textures[man].get_image().get_data(), "without threads the pictures are the same: " + man)
	check(alone.sheets[ids[1]].get_image().get_data() == direct.sheets[ids[1]].get_image().get_data(), "without threads the drawings are the same")
	var others: Array = direct.faces.keys().filter(func(id): return id != ids[1]).slice(0, VanceEngine.MAX_SHEETS)
	for id: String in others: direct._sheet(id)
	check(direct.sheets.size() == VanceEngine.MAX_SHEETS and not direct.sheets.has(ids[1]) and direct.sheets.has(others[-1]), "the drawings not shown for longest make room")
	direct.prepare([ids[2]])
	direct = null

## What is put right on the pictures as they load. A face mask leaves out glasses and microphones; a hole in the face itself
## would let the neutral picture through every mood. The painted commander's smile has pale hairs and a spark beside it.
func _check_put_right(root_path: String) -> void:
	var engine
	for pack: String in ["pc-vance-v1", "pc-vance-modern-v1"]:
		engine = VanceEngine.new()
		engine.load_sources(root_path, [], true, "local-art/" + pack)
		for who: String in ["commander", "gunner", "driver", "loader"]:
			var files: Dictionary = engine._files("crew:" + who)
			var loaded := {}
			VanceEngine._decode({"map": files.map}, loaded)
			var painted := _left_out(Image.load_from_file(files.map[0]))
			var shown := _left_out(loaded.map)
			check(painted.x >= 100 and shown.x == 0, "%s %s: no holes in his face (%d points in the file, %d as loaded)" % [pack, who, painted.x, shown.x])
			check(shown.y == painted.y, "%s %s: glasses and microphone stay in front of his face" % [pack, who])
	var smile: Array = engine._files("crew:commander")["plate proud"]
	var pictures := {}
	VanceEngine._decode({"smile": smile}, pictures)
	var before := Image.load_from_file(smile[0])
	var after: Image = pictures.smile
	var spot := Rect2i(486, 766, 62, 52)
	var marks := [0, 0]
	for y in range(spot.position.y + 10, spot.end.y - 10):
		for x in range(spot.position.x + 10, spot.end.x - 10):
			for i in 2:
				var tone := [before, after][i].get_pixel(x, y) as Color
				marks[i] += int(tone.get_luminance() > 0.62 or (tone.get_luminance() > 0.30 and tone.b > tone.r * 0.5))
	check(marks[0] >= 100 and marks[1] <= 10, "the mark beside the commander's smile is painted out (%d points in the file, %d as loaded)" % marks)
	after.clear_mipmaps()
	before.convert(after.get_format())
	before.blit_rect(after, spot, spot.position)
	check(before.get_data() == after.get_data(), "the rest of his smile stays as painted")

## The points a face mask leaves out: those that are holes in the face, and those joined to what lies past its edge.
func _left_out(map: Image) -> Vector2i:
	var face := Rect2i(map.get_size() / 2, Vector2i.ONE)
	var out := func(x: int, y: int) -> bool: return map.get_pixel(x, y).g8 * 250 < maxi(map.get_pixel(x, y).a8, 1)
	for y in range(8, map.get_height() - 8, 4):
		for x in range(8, map.get_width() - 8, 4):
			if not out.call(x, y): face = face.merge(Rect2i(x - 8, y - 8, 17, 17))
	var reached := {}
	for y in range(face.position.y, face.end.y):
		for x in range(face.position.x, face.end.x):
			if out.call(x, y): reached[Vector2i(x, y)] = false
	var edge: Array[Vector2i] = [face.position]
	reached[face.position] = true
	var joined := 0
	while not edge.is_empty():
		var at: Vector2i = edge.pop_back()
		joined += 1
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if reached.get(at + step, true): continue
			reached[at + step] = true
			edge.append(at + step)
	return Vector2i(reached.size() - joined, joined)

## An inked man has the same nose in every mood, with no second outline round it, and the mood still shows beside it. The drawings of
## the mouth lie over his cheeks, so his plates are compared without them. That they keep this nose is tested where they are made.
func _check_nose(portraits, view: SubViewport, face: Rect2i, who: String, slot: String) -> void:
	var mat: ShaderMaterial = portraits.material
	var drawings: Vector2 = mat.get_shader_parameter("u_sheet_show")
	mat.set_shader_parameter("u_comic_rig", Vector4(0, 0, 0, 0.96))
	mat.set_shader_parameter("u_comic_lean", 1.0)
	mat.set_shader_parameter("u_sheet_show", -Vector2.ONE)
	var shots: Array[Image] = []
	for mood: float in [0.0, 1.0]:
		mat.set_shader_parameter("u_v_expr_mix", mood)
		await process_frame
		RenderingServer.force_draw(false)
		RenderingServer.force_sync()
		shots.append(view.get_texture().get_image().get_region(face))
	mat.set_shader_parameter("u_sheet_show", drawings)
	var nose: Vector4 = VanceEngine.NOSES["legacy crew:" + who]
	var changed := [0, 0]
	for y in face.size.y:
		for x in face.size.x:
			var away := ((Vector2(x + 0.5, y + 0.5) / Vector2(face.size) - Vector2(nose.x, nose.y)) / Vector2(nose.z, nose.w)).length()
			if away < 1.6 and shots[0].get_pixel(x, y) != shots[1].get_pixel(x, y): changed[int(away > 0.62)] += 1
	check(changed[0] == 0 and changed[1] >= 100, "%s, %s: one nose, and the mood around it (%d points differ on it, %d beside it)" % [who, slot, changed[0], changed[1]])

## The crew popup, all four men, with the art that is on.
func _check_crew(portraits, crew_view: SubViewport, crew_bg: TextureRect, prefix: String) -> void:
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
		var saw_unjudged := false
		for step in 45:
			voice_live.position = 0.04 + float(step) * 0.025
			check(portraits.advance(1.0 / 30.0, voice_live, spec.text), "crew advance returns true: " + item.name)
			max_jaw = maxf(max_jaw, float(portraits.vance_state.get("jaw", 0.0)))
			max_rig = maxf(max_rig, absf(float(portraits.vance_state.get("rig_dx", 0.0))) + absf(float(portraits.vance_state.get("rig_dy", 0.0))) + absf(float(portraits.vance_state.get("rig_roll", 0.0))))
			var va_live := int(portraits.vance_state.get("vis_a", 0))
			if va_live > 0:
				saw_drawn_motion = true
			if va_live < 0 or va_live >= VanceSheet.COUNT: saw_unjudged = true
			if float(portraits.vance_state.get("blink", 0.0)) > 0.15:
				saw_blink = true

		check(saw_drawn_motion and not saw_unjudged, "crew %s speaks in the drawings of his sheet" % item.name)

		# Verify smooth closure when speech ends mid-syllable AND zero phantom twitching once closed!
		var end_voice := {"playing": false, "cue": "", "position": 0.0, "duration": 0.0, "speaker": -1, "text": ""}
		var was_open_before_end := float(portraits.vance_state.get("jaw", 0.0)) > 0.3
		var saw_settle_close := not was_open_before_end
		for ps_i in 60:   # a man who is pleased smiles a moment longer
			portraits.advance(1.0 / 30.0, end_voice, "")
			if int(portraits.vance_state.get("vis_a", 0)) in [VanceSheet.EASY, VanceSheet.EASY + 1]: saw_settle_close = true
		check(saw_settle_close and int(portraits.vance_state.get("vis_a", -1)) == 0, "crew %s settles cleanly to closed rest (0) with zero phantom post-speech twitch" % item.name)

		# Verify zero 1-frame VANCE flicker when incoming DOSBox frame repeats same active portrait
		portraits.set_frame(source, ui, {})
		check(bool(portraits.material.get_shader_parameter("vance_enabled")), "no 1-frame VANCE flicker on repeated crew frame: " + item.name)

		check(max_jaw > 0.12, "crew JALI jaw articulates during live voice: %s (max=%.3f)" % [item.name, max_jaw])
		check(max_rig > 0.0018 and max_rig < 0.06, "crew rigid-body tank wobble/judder active & bounded: %s (max=%.4f)" % [item.name, max_rig])
		if id == 0: check(not saw_blink, "nobody sees the commander blink behind black glasses")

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

		# A report said in other words: his lips follow the words of this recording, his brow the director's note for the report.
		var words_now := "Too far out!"
		var reworded := {"playing": true, "cue": "pc_assigned_area", "position": 0.3, "duration": 1.02, "speaker": id, "text": words_now, "delivery": {
			"cue": "pc_assigned_area", "text": words_now, "dry_file": "area-1.wav", "energy": [0, 0, 40, 90, 80, 60, 20, 50, 80, 90, 100, 90, 60, 30, 20, 60, 100, 90, 70, 40, 20, 5, 0, 0, 0],
			"phones": "-:7 0|T:8 UW1:11 1|F:9 AA1:15 R:7 2|AW1:20 T:6 -:19"}}
		portraits.advance(1.0 / 30.0, reworded, words_now)
		var line: Dictionary = portraits.vance._get_state(portraits._held_actor).line
		check(line.phones.size() == 9 and line.phones[3][0] == "F", "crew %s speaks the words of the recording that plays" % item.name)
		check(line.acting.looks.any(func(look): return look[2] == "knit"), "crew %s keeps the look of the report, whatever its words" % item.name)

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
				if portraits.vance == portraits.default_vance: await _check_nose(portraits, crew_view, face_rect, item.name, ec.slot)

		if native and strip_tiles.size() == 4:
			var strip := _build_strip(strip_tiles)
			check(strip.save_png(output.path_join("%screw-%s-qa.png" % [prefix, item.name])) == OK, "saved 4-state crew QA strip: " + item.name)

		# Reduced motion revert
		portraits.motion_enabled = false
		check(portraits.advance(1.0 / 30.0, voice_live, spec.text), "turning off motion_enabled signals viewport refresh")
		check(not bool(portraits.material.get_shader_parameter("vance_enabled")), "Reduced Motion disables vance_enabled immediately: " + item.name)
		portraits.reset_motion()

	var scenes: Array = []
	for id in 4:
		var popup := Image.create_empty(320, 200, false, Image.FORMAT_RGB8)
		_paint_crew(popup, portraits.templates[id], at)
		scenes.append({"frame": [popup, ui, {}], "words": crew_test_lines[id].text,
			"voice": {"playing": true, "cue": crew_test_lines[id].cue, "duration": 1.8, "speaker": id, "text": crew_test_lines[id].text}})
	portraits.motion_enabled = true
	_check_between_frames("crew", portraits, scenes)
	portraits.reset_motion()

## Wilson at his desk in every pose and both styles, with the art that is on.
func _check_wilson(root_path: String, frontend, w_view: SubViewport, w_bg: TextureRect, prefix: String) -> void:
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
				var bare := 0
				for s_p in 24:
					frontend.advance(1.0 / 30.0, {}, "Congratulations! You've completed your mission! Your team is one of my finest!")
					bare += int(str(frontend.vance_state.expr_slot) == "proud" and frontend.material.get_shader_parameter("u_sheet_show").y < 0.0)
				check(str(frontend.vance_state.get("expr_slot", "")) == "proud", "Wilson %s pose %d engages proud plate" % [style, pose])
				if style == "ega" and frontend.vance == frontend.modern_vance:
					check(bare == 0, "the knitted brows of his smiling plate never show (%d frames)" % bare)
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
				# The inked pose 5 is painted with an open grin, so a drawing shuts it. The painted one wears the first pose's shut mouth.
				frontend.reset_motion()
				frontend.motion_enabled = true
				frontend.advance(1.0 / 30.0, {}, "")
				var at_rest := 0.0 if frontend.vance == frontend.default_vance else -1.0
				check(int(frontend.vance_state.get("vis_a", -1)) == VanceSheet.REST and frontend.material.get_shader_parameter("u_sheet_show").x == at_rest, "Wilson %s pose 5 rests with his mouth closed when silent" % style)
			if pose == 2:
				# With a recording he is heard from behind his hands: they stay where they are, and he moves with his words.
				var said: Dictionary = frontend.vance.cue_info("wilson_%s_092" % style)
				var moved := 0.0
				var from := float(frontend.vance_state.rig_roll)
				for i in 72:
					frontend.advance(1.0 / 24.0, {"playing": true, "cue": "wilson_%s_092" % style, "position": i / 24.0, "duration": float(said.duration)}, str(said.text))
					moved = maxf(moved, absf(float(frontend.vance_state.rig_roll) - from) + absf(float(frontend.vance_state.rig_dy)))
				check(bool(frontend.vance_state.speaking) and float(frontend.vance_state.jaw) == 0.0 and frontend.material.get_shader_parameter("u_sheet_show") == -Vector2.ONE and moved > 0.002,
					"Wilson %s speaks from behind his hands, and they stay over his face (moved %.4f)" % [style, moved])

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
				check(w_strip.save_png(output.path_join("%swilson-%s-pose%d-qa.png" % [prefix, style, pose])) == OK, "saved Wilson QA strip: %s %d" % [style, pose])

			if native and pose != 2: await _check_drawings(frontend, w_view, w_bg, "%s pose %d" % [style, pose])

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
			# His hands leave his face on ones, so that his mouth is free by his first word.
			while frontend._wilson_fp_active: frontend.advance(fp_dt, {}, "")
			frontend.set_frame(fixture_map[0].image, {"name": "BRIEF"})
			var fp_down := 0.0
			for _di in int(round(hz * 0.9)):
				frontend.advance(fp_dt, {}, "Listening.")
				fp_down += fp_dt
				if not frontend._wilson_fp_active: break
			check(absf(fp_down - 0.292) < 0.06, "his hands come down in 0.29 s at %.0fHz (got %.3fs)" % [hz, fp_down])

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
	var w164: Dictionary = frontend.vance.cue_info("wilson_classic_164")
	var pause := Vector2.ZERO
	for phone in VanceSheet.parse_track(str(frontend.vance.line_phones.get("wilson_classic_164", {}).get("phones", ""))):
		if phone[0] == "-" and float(phone[1]) > 1.0 and float(phone[2]) < float(w164.get("duration", 0.0)) - 1.0 and float(phone[2]) - float(phone[1]) > pause.y - pause.x:
			pause = Vector2(float(phone[1]), float(phone[2]))
	check(pause.y - pause.x >= 0.42, "long Wilson briefing has a deliberate pause of at least 420 ms (%.2f s)" % (pause.y - pause.x))
	if fixture_map.has(0):
		frontend.reset_motion()
		frontend.motion_enabled = true
		frontend.set_frame(fixture_map[0].image, {"name": "BRIEF"})
		var shut := true
		for step in 5:
			frontend.advance(1.0 / 24.0, {"playing": true, "cue": "wilson_classic_164", "position": (pause.x + pause.y) * 0.5 + float(step - 2) / 24.0,
				"duration": float(w164.get("duration", 0.0)), "text": str(w164.get("text", ""))}, str(w164.get("text", "")))
			shut = shut and float(frontend.vance_state.get("jaw", 1.0)) == 0.0
		check(shut, "Wilson keeps his mouth shut in the middle of that pause")

	# 7d. The same pages with the original's own frames in between, through every kind of change of pose.
	for style in ["classic", "ega"]:
		if not frontend.set_wilson_style(style): continue
		var scenes: Array = []
		for pose in [0, 1, 4, 3, 5, 0, 2, 1]:
			if not fixture_map.has(pose): continue
			scenes.append({"frame": [fixture_map[pose].image, {"name": fixture_map[pose].program}], "words": wilson_dialogues[pose],
				"voice": {"playing": true, "cue": "wilson_%s_%03d" % [style, 92 if pose == 2 else 10 + pose], "duration": 3.0}})
		_check_between_frames("Wilson " + style, frontend, scenes)

## In the game sixty new frames of the original arrive in a second and the drawings change twenty-four times. A frame that brings
## nothing new has to leave every value of the shader as it was, or a drawing goes out until its next change and flickers.
func _check_between_frames(who: String, man, scenes: Array) -> void:
	var names: Array = man.material.shader.get_shader_uniform_list().map(func(u): return str(u.name))
	var runs: Array = []
	for every_step in [false, true]:
		man.reset_motion()
		man.clear()
		var run: Array = []
		for scene in scenes:
			var voice: Dictionary = scene.voice.duplicate()
			for i in 45:   # the voice outlasts Wilson's hands on their way down from his face, 0.58 s
				if i == 0 or every_step: man.set_frame.callv(scene.frame)
				voice.position = i / 60.0
				man.advance(1.0 / 60.0, voice if i < 38 else {}, scene.words)
				var row := {"what is on show": man.vance_state.duplicate()}
				for n: String in names:
					var value = man.material.get_shader_parameter(n)
					if not value is Object: row[n] = value
				run.append(row)
		runs.append(run)
	var changed := {}
	for i in runs[0].size():
		for n: String in runs[0][i]:
			if runs[0][i][n] != runs[1][i].get(n): changed[n] = int(changed.get(n, 0)) + 1
	check(changed.is_empty(), "%s: a new frame of the original changes nothing in the picture (changed, in how many of %d steps: %s)" % [who, runs[0].size(), changed])

## A drawing covers its part of the face and fades into the plate at its rim: nothing changes outside it, there is no edge round
## it, and a wide open mouth and a shut one are a different picture.
func _check_drawings(man, view: SubViewport, bg: TextureRect, who: String) -> void:
	var mat: ShaderMaterial = man.material
	var rect: Vector4 = mat.get_shader_parameter("portrait_rect")
	var head: Vector4 = mat.get_shader_parameter("u_comic_head")
	var spot: Vector4 = mat.get_shader_parameter("u_sheet_mouth")
	var span := Vector2(rect.z, rect.w) / Vector2(head.x, head.y) * 8.0
	var corner := (Vector2(rect.x, rect.y) * 8.0 + Vector2(spot.x - head.z, spot.y - head.w) * span - Vector2(20, 20)).floor()
	var size := man.size as Vector2
	for node in [bg, man]:
		node.size = Vector2(320, 200) * 8.0
		node.position = -corner
	mat.set_shader_parameter("u_comic_rig", Vector4(0, 0, 0, 0.96))
	mat.set_shader_parameter("u_comic_lean", 1.0)
	var shots: Array[Image] = []
	for number in [-1, VanceSheet.EASY + 1, VanceSheet.EASY + 8]:
		mat.set_shader_parameter("u_sheet_show", Vector2(number, -1))
		await process_frame
		RenderingServer.force_draw(false)
		RenderingServer.force_sync()
		shots.append(view.get_texture().get_image())
	for node in [bg, man]:
		node.size = size
		node.position = Vector2.ZERO
	var wide := Vector2(spot.z, spot.w) * span
	var outside := 0
	var rim := 0.0
	var rims := 0
	var inside := 0.0
	var all := 0
	for y in range(0, mini(view.size.y, int(wide.y) + 40), 2):
		for x in range(0, mini(view.size.x, int(wide.x) + 40), 2):
			var at := (Vector2(x, y) - Vector2(20, 20)) / wide
			var edge := minf(minf(at.x, 1.0 - at.x), minf(at.y, 1.0 - at.y))
			var plain := shots[0].get_pixel(x, y)
			if edge < -0.01: outside += int(shots[1].get_pixel(x, y) != plain or shots[2].get_pixel(x, y) != plain)
			elif edge > 0.0 and edge < 0.03:
				rim += absf(shots[1].get_pixel(x, y).get_luminance() - plain.get_luminance())
				rims += 1
			elif edge > 0.2:
				inside += absf(shots[2].get_pixel(x, y).get_luminance() - shots[1].get_pixel(x, y).get_luminance())
				all += 1
	check(outside == 0, "Wilson %s: a drawing changes nothing outside its place (%d points)" % [who, outside])
	check(rim / maxi(rims, 1) < 0.006, "Wilson %s: a drawing has no edge (%.4f)" % [who, rim / maxi(rims, 1)])
	check(inside / maxi(all, 1) > 0.01, "Wilson %s: a wide mouth is another picture than a shut one (%.4f)" % [who, inside / maxi(all, 1)])

func finish() -> void:
	print("PC_VANCE_PORTRAITS: %d checks, %d errors" % [checks, errors.size()])
	quit(0 if errors.is_empty() else 1)
