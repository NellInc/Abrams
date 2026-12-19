extends RefCounted
class_name PCVanceEngine
## Comic-Native Living Portrait Engine v3 for M1 Abrams.
## Combines every AI Guardian VANCE technique *mutatis mutandis* with Abrams' 1989 comic art:
##   - 11 hand-inked Nano Banana 3 comic phoneme visemes + hand-inked blink atlas (4x3 grid)
##   - Direct Cohen & Massaro coarticulated ARPAbet dual-viseme S-curve blending
##   - Critically-damped analytical Spring2D head gestures, breathing, & M1 Abrams tank judder
##   - Pure rigid-body 2D cel wobble/tilt (zero wavy ink lines, zero 3D dentures, zero waxy PBR)
##   - Physiological asymmetric blinks, non-metronome micro-saccades + VOR eye contact, & lens sheen

const PhoneticsScript = preload("res://scripts/pc_vance_phonetics.gd")

# Per-viseme mouth openness (0..1) and horizontal spread/pucker (-1=rounded OO .. +1=wide EE)
# Indices: 0=rest, 1=mbp, 2=fv, 3=ee, 4=mid, 5=open, 6=oh, 7=round, 8=th_l,
#          9=p_ee, 10=p_open, 11=p_rnd, 12=sh_ch, 13=wide_aa, 14=ae_smile, 15=k_g_n,
#          16=p_mid, 17=p_mbp, 18=p_fv, 19=p_th_l, 20=grit_ee, 21=alarmed_aa, 22=tight_oo
const VIS_OPENNESS := [0.00, 0.04, 0.24, 0.34, 0.54, 0.84, 0.68, 0.44, 0.40, 0.34, 0.88, 0.48, 0.38, 1.00, 0.66, 0.28, 0.58, 0.05, 0.24, 0.38, 0.38, 0.90, 0.36]
const VIS_WIDTH    := [0.00, 0.05, 0.22, 0.85, 0.35, 0.15, -0.45, -0.88, 0.25, 0.92, 0.45, -0.50, -0.35, 0.20, 0.88, 0.10, 0.68, 0.45, 0.55, 0.52, 0.92, 0.18, -0.96]

static func _smootherstep(u: float) -> float:
	var c := clampf(u, 0.0, 1.0)
	return c * c * c * (c * (c * 6.0 - 15.0) + 10.0)

const MOOD_TINTS := {
	"cockpit_intercom": Vector4(1.00, 1.00, 1.00, 0.00),
	"victory_warm":     Vector4(1.06, 1.02, 0.94, 0.03),
	"crisis_alert":     Vector4(1.08, 0.94, 0.90, 0.035),
	"office_briefing":  Vector4(1.00, 1.00, 1.00, 0.00),
	"office_proud":     Vector4(1.05, 1.02, 0.95, 0.025),
	"office_stern":     Vector4(0.97, 0.98, 1.03, 0.025),
}

class Spring2D extends RefCounted:
	var x := 0.0
	var y := 0.0
	var vx := 0.0
	var vy := 0.0
	var k := 16.0
	var c := 8.2
	var seeded := false

	func _init(stiffness: float = 16.0, damping: float = 8.2) -> void:
		k = stiffness
		c = damping

	func reset() -> void:
		x = 0.0; y = 0.0; vx = 0.0; vy = 0.0; seeded = false

	func step(tx: float, ty: float, dt: float) -> Vector2:
		if not seeded:
			x = tx; y = ty; vx = 0.0; vy = 0.0; seeded = true
			return Vector2(x, y)
		if dt <= 0.0:
			return Vector2(x, y)
		var w := sqrt(k)
		var h := 0.5 * c
		var fast := w
		var decay := 0.0
		var impulse := 0.0
		var velocity := 0.0
		if h > w:
			var root := sqrt(h * h - k)
			var slow := h - root
			fast = h + root
			var a := exp(-slow * dt)
			var b := exp(-fast * dt)
			impulse = (a - b) / (2.0 * root)
			decay = a + slow * impulse
			velocity = b - slow * impulse
		else:
			var e := exp(-w * dt)
			impulse = dt * e
			decay = e * (1.0 + w * dt)
			velocity = e * (1.0 - w * dt)
		var dx := x - tx
		var dy := y - ty
		if dx * (vx + fast * dx) <= 0.0: vx = -fast * dx
		if dy * (vy + fast * dy) <= 0.0: vy = -fast * dy
		x = tx + decay * dx + impulse * vx
		y = ty + decay * dy + impulse * vy
		vx = velocity * vx - k * impulse * dx
		vy = velocity * vy - k * impulse * dy
		return Vector2(x, y)

var loaded := false
var catalog: Dictionary = {}
var speech_timings: Dictionary = {}
var pbr_textures: Dictionary = {}
var comic_atlases: Dictionary = {}
var expr_textures: Dictionary = {}
var bg_textures: Dictionary = {}
var fallback_atlas: Texture2D
var fallback_expr: Texture2D
var fallback_bg: Texture2D
var phonetics = PhoneticsScript.new()

var _states: Dictionary = {}
var _base_dir := ""
var _available_keys: Dictionary = {}
var _loaded_order: Array[String] = []
var _lazy_lru := false
const MAX_CACHED_PORTRAITS := 6


func _ensure_portrait_loaded(key: String) -> bool:
	if pbr_textures.has(key):
		if _lazy_lru:
			var idx := _loaded_order.find(key)
			if idx >= 0:
				_loaded_order.remove_at(idx)
			_loaded_order.append(key)
		return true
	if not _available_keys.has(key) or not catalog.has(key) or _base_dir.is_empty():
		return false
	var entry: Dictionary = catalog[key]
	var pbr_path := _base_dir.path_join(str(entry.get("pbr_packed", "")))
	if not FileAccess.file_exists(pbr_path):
		return false
	var pbr_img := Image.load_from_file(pbr_path)
	if pbr_img == null:
		return false
	pbr_textures[key] = ImageTexture.create_from_image(pbr_img)

	var atlas_rel = entry.get("comic_atlas", null)
	if atlas_rel is String and not atlas_rel.is_empty():
		var a_path := _base_dir.path_join(atlas_rel)
		if FileAccess.file_exists(a_path):
			var a_img := Image.load_from_file(a_path)
			if a_img != null:
				a_img.convert(Image.FORMAT_RGBA8)
				a_img.premultiply_alpha()
				a_img.generate_mipmaps()
				comic_atlases[key] = ImageTexture.create_from_image(a_img)

	var expr_map: Dictionary = entry.get("expressions", {})
	if not expr_map.is_empty():
		var loaded_exprs := {}
		var is_wilson := str(entry.get("role", "")) == "wilson"
		for slot: String in expr_map:
			var e_path := _base_dir.path_join(str(expr_map[slot]))
			if not FileAccess.file_exists(e_path): continue
			var e_img := Image.load_from_file(e_path)
			if e_img == null: continue
			if is_wilson:
				e_img.convert(Image.FORMAT_RGBA8)
				e_img.premultiply_alpha()
			e_img.generate_mipmaps()
			loaded_exprs[slot] = ImageTexture.create_from_image(e_img)
		if not loaded_exprs.is_empty():
			expr_textures[key] = loaded_exprs

	var bg_rel = entry.get("background", null)
	if bg_rel is String and not bg_rel.is_empty():
		var bg_path := _base_dir.path_join(bg_rel)
		if FileAccess.file_exists(bg_path):
			var bg_img := Image.load_from_file(bg_path)
			if bg_img != null:
				bg_img.convert(Image.FORMAT_RGB8)
				bg_img.generate_mipmaps()
				bg_textures[key] = ImageTexture.create_from_image(bg_img)

	if _lazy_lru:
		_loaded_order.append(key)
		while _loaded_order.size() > MAX_CACHED_PORTRAITS:
			var evict_k: String = _loaded_order.pop_front()
			if evict_k == key:
				_loaded_order.append(evict_k)
				break
			pbr_textures.erase(evict_k)
			comic_atlases.erase(evict_k)
			expr_textures.erase(evict_k)
			bg_textures.erase(evict_k)
	return true


func load_sources(root_path: String, only_keys: Array = [], lazy: bool = false) -> bool:
	loaded = false
	catalog.clear()
	speech_timings.clear()
	pbr_textures.clear()
	comic_atlases.clear()
	expr_textures.clear()
	bg_textures.clear()
	_states.clear()
	_available_keys.clear()
	_loaded_order.clear()
	_lazy_lru = lazy

	var base_dir := root_path.path_join("local-art/pc-vance-v1")
	_base_dir = base_dir
	var cat_path := base_dir.path_join("catalog.json")
	if not FileAccess.file_exists(cat_path): return false
	var cat_parsed = JSON.parse_string(FileAccess.get_file_as_string(cat_path))
	if not cat_parsed is Dictionary or int(cat_parsed.get("schema", 0)) != 1: return false

	var blank := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	blank.fill(Color(0, 0, 0, 0))
	fallback_atlas = ImageTexture.create_from_image(blank)
	fallback_expr = fallback_atlas
	fallback_bg = fallback_atlas

	var portraits: Dictionary = cat_parsed.get("portraits", {})
	catalog = portraits
	var has_any_atlas := false
	for key: String in portraits:
		if not only_keys.is_empty() and not (key in only_keys):
			continue
		var entry: Dictionary = portraits[key]
		var pbr_path := base_dir.path_join(str(entry.get("pbr_packed", "")))
		if not FileAccess.file_exists(pbr_path):
			continue
		_available_keys[key] = true
		var atlas_rel = entry.get("comic_atlas", null)
		if atlas_rel is String and not atlas_rel.is_empty() and FileAccess.file_exists(base_dir.path_join(atlas_rel)):
			has_any_atlas = true
		if not lazy:
			_ensure_portrait_loaded(key)

	var timings_path := base_dir.path_join("speech_timings.json")
	if FileAccess.file_exists(timings_path):
		var parsed_t = JSON.parse_string(FileAccess.get_file_as_string(timings_path))
		if parsed_t is Dictionary and parsed_t.get("cues") is Dictionary:
			speech_timings = parsed_t.cues

	loaded = (not _available_keys.is_empty()) and has_any_atlas
	return loaded


func has_portrait(key: String) -> bool:
	return loaded and catalog.has(key) and _available_keys.has(key)


func reset_state(key: String = "") -> void:
	if key.is_empty(): _states.clear()
	else: _states.erase(key)


func _get_state(key: String) -> Dictionary:
	if not _states.has(key):
		var seed_sum := 0
		for i in key.length(): seed_sum += key.unicode_at(i)
		var seed_v := float(seed_sum % 97) * 0.13
		_states[key] = {
			"t": 0.0,
			"seed": seed_v,
			"blink_t": -1.0,
			"blink_curve": [0.068, 0.026, 0.140],
			"blink_amp": 1.0,
			"next_blink": 1.45 + fmod(seed_v * 13.7, 1.85),
			"last_gaze_bucket": -999,
			"last_breath": 0.0,
			"head": Spring2D.new(16.0, 8.2),
			"phrase": Spring2D.new(52.0, 15.0),
			"roll": Spring2D.new(82.0, 18.5),
			"nod": Spring2D.new(170.0, 27.0),
			"inhale": Spring2D.new(120.0, 22.0),
			"judder": Spring2D.new(440.0, 38.0),
			# Dedicated 2-stage C2 zero-jerk overdamped executive springs for Col. Wilson's independent head
			"w_pre_sway": Vector2.ZERO,
			"w_pre_nod": 0.0,
			"w_pre_roll": 0.0,
			"w_pre_lean": 0.0,
			"w_sway": Spring2D.new(2.2, 3.4),
			"w_nod": Spring2D.new(4.8, 5.2),
			"w_roll": Spring2D.new(2.6, 3.8),
			"w_lean": Spring2D.new(3.0, 4.0),
			"w_settle": Spring2D.new(12.0, 7.6),
			"w_gest": Spring2D.new(9.5, 6.8),
			"w_inhale_t": -1.0,
			"was_speaking": false,
			"brow": Spring2D.new(18.0, 10.5),
			"act_mode": 0,
			"act_hold_t": 0.0,
			"act_cool_t": 0.0,
			"brow_up_w": 0.0,
			"squint_w": 0.0,
			"glare_w": 0.0,
			"skeptical_w": 0.0,
			"cheek_grit_w": 0.0,
			"jaw_drop": 0.0,
			"cheek_lift": 0.0,
			"flinch_hold_t": 0.0,
			"expr_slot": "",
			"expr_seeded": false,
			# Crisp hand-inked cel in-between state machine (ZERO 3-way alpha smear!)
			"cel_cur": 0,
			"cel_prev": 0,
			"cel_edge": 1.0,
			"cel_hold": 0.0,
			"cel_inbetween": -1,
		}
	return _states[key]


static func emotion_to_expr_slot(emotion: String, actor: String = "") -> String:
	if emotion in ["proud", "happy", "excited", "warm", "relieved"]:
		return "proud"
	if emotion in ["anxious", "worried", "concerned", "sad"]:
		return "alarmed"
	if emotion in ["stern", "angry", "frustrated"]:
		return "stern"
	if actor == "gunner" and emotion in ["firm", "serious", "confident", "professional", "normal", "neutral"]:
		return "stern"
	return ""


static func classify_text_emotion(text: String, fallback_emotion: String = "firm", pose: int = -1) -> String:
	var low := text.to_lower()
	if pose == 2: return "frustrated"
	if pose == 5: return "proud"
	if pose == 4:
		if "good" in low or "congratulations" in low or "well done" in low: return "confident"
		return "angry"

	if "career is over" in low or "complete failure" in low or "court martial" in low or "disgrace" in low or "blast them" in low or "failed to take out" in low or "blew up the bridge" in low or "blow you away" in low or "kill you myself" in low or "idiot" in low or "screw up" in low or "brain dead" in low or "terminally stupid" in low or "serious trouble" in low or "wrong side" in low or "inexcusable" in low or "incompetence" in low:
		return "angry"
	if "good guys help" in low or "road isn't cleared" in low or "didn't get them" in low or "not achieved" in low or "still intact" in low or "not clear" in low or "not concluded" in low or "not completed" in low or "haven't destroyed" in low or "disappointed" in low or "failed" in low or "get out of my office" in low or "get out of my sight" in low or "dismissed" in low or "makes me mad" in low or "partial success" in low or "peeling potatoes" in low or "peeling spuds" in low or "what were you thinking" in low or "what the hell" in low or "screwed up" in low or "abandoned" in low:
		return "frustrated" if pose >= 0 else "stern"
	if "completed your mission" in low or "one of my" in low or "good luck" in low or "that's all three" in low or "that's all of them" in low or "we've done it" in low or "congratulations" in low or "outstanding" in low or "excellent" in low or "well done" in low or "medal" in low or "promoted" in low or "drinks are on me" in low or "buyin' drinks" in low or "damn good" in low or "damn right" in low or "way to go" in low or "way to kick" in low or "made me proud" in low or "should be proud" in low or "great job" in low or "great work" in low or "major victory" in low or "complete success" in low:
		return "excited" if ("!" in text or "three" in low or "done it" in low or "outstanding" in low or "congratulations" in low) else "proud"
	if "road is clear" in low or "good hit" in low or "good work" in low or "good job" in low or "nice job" in low or "nice work" in low or "succeeded" in low or "accomplished" in low or "victory" in low or "escort completed" in low or "escort concluded" in low or "both bases are destroyed" in low or "base and comstation destroyed" in low or "bridge is destroyed" in low or "killed him" in low:
		return "proud"
	if "destroyed" in low and not ("main gun" in low or "halon" in low or "turret" in low or "radio" in low or "convoy" in low or "computer" in low or "gps" in low or "coax" in low or "thermal" in low or "smoke" in low or "tread" in low or "engine" in low or "bridge" in low):
		return "proud"
	if "overheating" in low or "to our rear" in low or "emergency" in low or "out of fuel" in low or "getting really bad" in low or "we've been hit" in low:
		return "anxious"
	if "destroyed" in low or "lost" in low or "convoy member" in low or ("killed" in low and ("crew" in low or "tank" in low or "convoy" in low)):
		return "worried" if pose < 0 else "angry"
	if "damaged" in low or "inoperable" in low or "no smoke" in low or "no rounds" in low or "quit now" in low:
		return "concerned"
	if "cannot leave" in low or "must destroy" in low or "orders are simple" in low or "orders" in low or "interdiction" in low or "abort" in low or "not amphibious" in low or "too steep" in low:
		return "stern"
	if "on the way" in low or "smoke out" in low or "up!" in low:
		return "confident"
	if "welcome" in low or "glad" in low or "thanks" in low or "thank you" in low or "party" in low:
		return "warm"
	return fallback_emotion


static func estimate_text_duration(text: String) -> float:
	var words := 0
	var in_w := false
	var pauses := 0.0
	for i in text.length():
		var c := text[i]
		var is_alnum := (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c == "'"
		if is_alnum and not in_w:
			words += 1
			in_w = true
		elif not is_alnum:
			in_w = false
			if c in [".", "!", "?"]: pauses += 0.24
			elif c in [",", ";", ":"]: pauses += 0.14
	if words == 0: return 0.0
	return clampf(float(words) * 0.34 + pauses + 0.25, 0.9, 14.0)


func cue_info(cue_id: String) -> Dictionary:
	return speech_timings.get(cue_id, {})


## AI Guardian's physiological asymmetric curved blink (crisp cel close/open, zero ghostly half-fade).
static func _step_blink(state: Dictionary, dt: float, speaking: bool, emotion: String, breath_inhale: float, is_crew: bool = true) -> float:
	var t_cls := 0.052 if is_crew else 0.068
	var t_hld := 0.036 if is_crew else 0.044
	var t_opn := 0.092 if is_crew else 0.125
	var emo_cad := (3.65 if speaking else 3.20) if is_crew else (4.45 if speaking else 3.95)
	if emotion in ["thinking", "concerned", "worried", "sad"]:
		t_cls += 0.010; t_hld += 0.008; t_opn += 0.018; emo_cad += 0.45
	elif emotion in ["firm", "serious", "stern", "angry", "excited", "frustrated", "anxious"]:
		if is_crew:
			t_cls = 0.046; t_hld = 0.030; t_opn = 0.084; emo_cad = 4.35
		else:
			t_cls = 0.062; t_hld = 0.038; t_opn = 0.112; emo_cad = 4.85

	var elapsed := clampf(dt, 0.0, 0.05)
	if float(state.blink_t) >= 0.0:
		var curve: Array = state.blink_curve
		var c0 := float(curve[0]); var c1 := c0 + float(curve[1]); var tot := c1 + float(curve[2])
		state.blink_t = float(state.blink_t) + elapsed
		var bt := float(state.blink_t)
		var w := 0.0
		if bt < c0:
			w = _smootherstep(bt / c0)
		elif bt < c1:
			w = 1.0
		elif bt < tot:
			w = _smootherstep(1.0 - (bt - c1) / float(curve[2]))
		else:
			state.blink_t = -1.0
			w = 0.0
		return clampf(w * float(state.blink_amp), 0.0, 1.0)

	var t_eff := float(state.t) + float(state.seed) * 1.73205
	var t_gaze := t_eff * 0.36 + 0.22 * sin(t_eff * 0.19 + float(state.seed))
	var g_bucket := int(floorf(t_gaze))
	var gaze_shifted := (int(state.last_gaze_bucket) != -999 and g_bucket != int(state.last_gaze_bucket))
	state.last_gaze_bucket = g_bucket

	var breath_rise := (breath_inhale > 0.42 and float(state.last_breath) <= 0.42)
	state.last_breath = breath_inhale
	state.next_blink = float(state.next_blink) - elapsed

	var h_tr := sin(float(g_bucket) * 23.17 + float(state.seed) * 41.3) * 43758.5453
	var h_u := h_tr - floorf(h_tr)
	var fire := false
	var amp := 1.0
	if float(state.next_blink) <= 0.0:
		fire = true
	elif gaze_shifted and float(state.next_blink) < 2.4 and h_u < 0.56:
		fire = true
	elif breath_rise and float(state.next_blink) < 2.2 and h_u < 0.48:
		fire = true; amp = 0.92

	if fire:
		state.blink_t = 0.0
		state.blink_curve = [t_cls, t_hld, t_opn]
		state.blink_amp = amp
		if gaze_shifted and h_u < 0.08:
			state.next_blink = 0.36 + h_u * 1.2
		else:
			state.next_blink = emo_cad + (h_u * 2.15 - 0.65)
	return 0.0


static func _fix_point(idx: int, seed_v: float, speaking: bool, reflective: bool) -> Vector2:
	var h1 := sin(float(idx) * 12.9898 + seed_v * 78.233) * 43758.5453
	var h2 := sin(float(idx) * 39.3468 + seed_v * 11.135) * 24634.6345
	var h3 := sin(float(idx) * 91.1137 + seed_v * 43.719) * 15731.7431
	var u1 := (h1 - floorf(h1)) * 2.0 - 1.0
	var u2 := (h2 - floorf(h2)) * 2.0 - 1.0
	var u3 := h3 - floorf(h3)
	if not reflective and u3 < (0.68 if speaking else 0.62):
		return Vector2(u1 * 0.08, u2 * 0.05)
	var spread := 0.72 if reflective else (0.34 if speaking else 0.40)
	return Vector2(u1 * spread, u2 * spread * 0.46)


## Sample 25 Hz (40ms) normalized WAV acoustic loudness & rising-edge vocal stress peak.
static func _sample_acoustic_energy(energy: Array, pos: float) -> Vector2:
	if energy.is_empty() or pos < 0.0:
		return Vector2(-1.0, 0.0)
	var n := energy.size()
	var fidx := pos * 25.0
	var i0 := clampi(int(floorf(fidx)), 0, n - 1)
	var i1 := clampi(i0 + 1, 0, n - 1)
	var frac := clampf(fidx - float(i0), 0.0, 1.0)
	var e_now := lerpf(float(energy[i0]), float(energy[i1]), frac) * 0.01
	var iprev := clampi(i0 - 2, 0, n - 1)
	var e_prev := float(energy[iprev]) * 0.01
	var accent := clampf((e_now - e_prev) * 2.2 + maxf(0.0, e_now - 0.58) * 1.4, 0.0, 1.0)
	return Vector2(clampf(e_now, 0.0, 1.0), accent)


func apply_to_material(mat: ShaderMaterial, key: String, dt: float, speech: Dictionary = {}, enabled: bool = true) -> Dictionary:
	if mat == null: return {}
	if not enabled or not has_portrait(key) or not _ensure_portrait_loaded(key):
		mat.set_shader_parameter("vance_enabled", false)
		return {"enabled": false}

	var entry: Dictionary = catalog[key]
	var state := _get_state(key)
	var step_dt := clampf(dt, 0.0, 0.05)
	state.t = float(state.t) + step_dt
	var phase_t := float(state.t)
	var seed_v := float(state.seed)
	var t_dyn := phase_t + seed_v * 1.73205

	var speaking := bool(speech.get("active", false))
	var actor := str(entry.get("actor", ""))
	var is_crew := str(entry.get("role", "")) == "crew"
	var emotion := str(speech.get("emotion", ""))
	if emotion.is_empty():
		emotion = str(entry.get("base_emotion", "firm"))

	var mood_name := str(speech.get("mood", ""))
	if mood_name.is_empty():
		if not is_crew:
			if emotion in ["proud", "happy", "excited", "warm", "relieved"]:
				mood_name = "office_proud"
			elif emotion in ["stern", "angry", "frustrated", "anxious", "worried"]:
				mood_name = "office_stern"
			else:
				mood_name = "office_briefing"
		else:
			if emotion in ["anxious", "worried", "concerned", "angry"]:
				mood_name = "crisis_alert"
			elif emotion in ["proud", "happy", "excited", "warm", "relieved"]:
				mood_name = "victory_warm"
			else:
				mood_name = "cockpit_intercom"
	var mood_tint: Vector4 = MOOD_TINTS.get(mood_name, MOOD_TINTS["cockpit_intercom"])

	var face_occluded := bool(entry.get("face_occluded", false))
	var has_atlas: bool = comic_atlases.has(key) and not face_occluded
	var has_blink := bool(entry.get("has_blink_tile", false)) and has_atlas
	var has_half_blink := bool(entry.get("has_half_blink_tile", false)) and has_atlas
	var has_acting_tiles := bool(entry.get("has_acting_tiles", false)) and has_atlas
	var has_glare_tile := bool(entry.get("has_glare_tile", false)) and has_atlas
	var has_cheek_grit := bool(entry.get("has_cheek_grit_tile", false)) and has_atlas
	var has_closed_tile := bool(entry.get("has_closed_tile", false)) and has_atlas
	var glasses = entry.get("glasses")
	var is_opaque_glasses := glasses is Dictionary and bool(glasses.get("opaque", false))

	# 1. Crisp Expression Selection (instant on popup entry; blink-masked on mid-scene shift!)
	var desired_slot := str(speech.get("expr_slot", ""))
	if desired_slot.is_empty():
		desired_slot = emotion_to_expr_slot(emotion, actor)
	var avail_exprs: Dictionary = expr_textures.get(key, {})
	if not desired_slot.is_empty() and not avail_exprs.has(desired_slot):
		if desired_slot == "alarmed" and avail_exprs.has("stern"):
			desired_slot = "stern"
		else:
			desired_slot = ""

	var snap_emo := bool(speech.get("snap_emotion", false)) or not bool(state.expr_seeded)
	if not face_occluded:
		if desired_slot != str(state.expr_slot):
			if not snap_emo and has_blink and float(state.blink_t) < 0.0:
				state.blink_t = 0.0
				state.blink_curve = [0.045, 0.025, 0.095]
				state.blink_amp = 1.0
			state.expr_slot = desired_slot
		state.expr_seeded = true
	else:
		state.expr_slot = ""

	var active_expr_slot := str(state.expr_slot)
	var expr_mix := 1.0 if (not active_expr_slot.is_empty() and avail_exprs.has(active_expr_slot)) else 0.0
	if expr_mix > 0.5:
		mat.set_shader_parameter("vance_expr_tex", avail_exprs[active_expr_slot])
		mat.set_shader_parameter("u_v_expr_mix", 1.0)
	else:
		mat.set_shader_parameter("vance_expr_tex", fallback_expr)
		mat.set_shader_parameter("u_v_expr_mix", 0.0)

	# 2. Crisp 22-Viseme Emotion-Colored Cel In-Between Lip-Sync + RMS Peak Snapping + Pre-Speech Breath!
	var g_tgt := {"nod": 0.0, "yaw": 0.0, "roll": 0.0, "lean": 0.0, "inhale": 0.0, "activity": 0.0, "accent": 0.0}
	var p_brow := 0.0
	var is_proud := active_expr_slot == "proud" or emotion in ["proud", "happy", "excited"]
	var mood_cls := "proud" if is_proud else ("alarmed" if (active_expr_slot == "alarmed" or emotion in ["anxious", "worried", "concerned"]) else ("stern" if (active_expr_slot == "stern" or emotion in ["angry", "stern", "frustrated"]) else ""))
	var desired_v := 0
	var ac_e := -1.0
	var ac_accent := 0.0
	var spoken_text_ref := str(speech.get("text", ""))

	if speaking and has_atlas:
		var lid := str(speech.get("line_id", "line"))
		var text := spoken_text_ref
		var dur := float(speech.get("duration", 0.0))
		var pos := float(speech.get("position", 0.0))
		var cues: Array = speech.get("cues", [])
		var words: Array = speech.get("words", [])
		var energy: Array = speech.get("energy", [])
		if dur > 0.05 and not text.is_empty():
			var lead := 0.042 - 0.5 * (step_dt if step_dt > 0.0 else (1.0 / 60.0))
			var vres := phonetics.eval_comic_visemes(lid, text, dur, pos, cues, lead, is_proud, false, words, energy, mood_cls)
			var perf := phonetics.eval_performance(lid, text, dur, pos, cues, lead, words, energy)
			g_tgt = phonetics.eval_gesture(lid, text, dur, pos, actor, cues, 0.045, words, energy)
			desired_v = int(vres.a)
			p_brow = float(perf[12]) if perf.size() > 12 else 0.0
			var ac := _sample_acoustic_energy(energy, pos + lead)
			ac_e = ac.x
			ac_accent = ac.y
			# Audio-driven mouth amplitude: shouted peaks hit wide_aa (13) or alarmed_aa (21); soft syllables stay crisp!
			if ac_e >= 0.0:
				if not is_proud and desired_v in [5, 21] and ac_e > 0.84:
					desired_v = 13  # wide_aa emphatic shout!
				elif not is_proud and desired_v == 4 and ac_e > 0.84:
					desired_v = 21 if mood_cls == "alarmed" else 5
				elif not is_proud and desired_v in [5, 21] and ac_e < 0.28:
					desired_v = 4   # restrained mid on quiet unstressed syllable
				elif desired_v == 20 and ac_e < 0.62 and ac_accent < 0.50:
					desired_v = 3   # keep grit_ee for genuinely emphatic/shouted stern syllables!
				elif ac_e < 0.08:
					desired_v = 0   # clean closed mouth on true acoustic pauses!
			# Pre-speech breath parting: subtle lip part ~120ms before speech onset or after comma breath pauses
			if desired_v == 0 and float(g_tgt.inhale) > 0.34 and (ac_e < 0.0 or ac_e < 0.22):
				desired_v = 16 if is_proud else 15

	# Step through real hand-inked intermediate tiles on large jaw jumps (0/mbp <-> open/wide_aa/alarmed_aa, open <-> round)
	state.cel_hold = float(state.cel_hold) + step_dt
	var cur_v := int(state.cel_cur)
	var min_hold := 0.036 if is_crew else 0.044
	if int(state.cel_inbetween) >= 0:
		if float(state.cel_hold) >= 0.030:
			var next_final := desired_v if desired_v != cur_v else int(state.cel_inbetween)
			state.cel_prev = cur_v
			state.cel_cur = next_final
			state.cel_edge = 0.0
			state.cel_hold = 0.0
			state.cel_inbetween = -1
	elif desired_v != cur_v:
		var urgent := (desired_v in [0, 1, 2, 12, 13, 14, 15, 17, 18, 19, 20, 21, 22]) and float(state.cel_hold) >= 0.022
		if urgent or float(state.cel_hold) >= min_hold:
			var d_open := absf(float(VIS_OPENNESS[desired_v]) - float(VIS_OPENNESS[cur_v]))
			var d_wid := absf(float(VIS_WIDTH[desired_v]) - float(VIS_WIDTH[cur_v]))
			var bridge := -1
			if d_open >= 0.46:
				if is_proud:
					bridge = 11 if (desired_v == 11 or cur_v == 11) else 16  # step through proud_mid (16)!
				else:
					if (desired_v == 13 or cur_v == 13) and d_open >= 0.62:
						bridge = 21 if mood_cls == "alarmed" else 5
					else:
						bridge = 6 if (desired_v in [6, 7, 22] or cur_v in [6, 7, 22]) else 4
			elif d_wid >= 1.20 and not is_proud:
				bridge = 4
			if bridge >= 0 and bridge != cur_v and bridge != desired_v:
				state.cel_prev = cur_v
				state.cel_cur = bridge
				state.cel_inbetween = desired_v
			else:
				state.cel_prev = cur_v
				state.cel_cur = desired_v
				state.cel_inbetween = -1
			state.cel_edge = 0.0
			state.cel_hold = 0.0

	# Razor-brief 1-frame (16ms) anti-pop edge only; 85%+ of frames render 100% pure single ink tile!
	state.cel_edge = minf(1.0, float(state.cel_edge) + (step_dt / 0.016 if step_dt > 0.0 else 1.0))
	var vis_a := int(state.cel_cur)
	var vis_b := int(state.cel_cur)
	var vis_blend := 0.0
	if float(state.cel_edge) < 0.99 and int(state.cel_prev) != int(state.cel_cur):
		vis_a = int(state.cel_prev)
		vis_b = int(state.cel_cur)
		vis_blend = _smootherstep(float(state.cel_edge))
	var openness := clampf(lerpf(float(VIS_OPENNESS[vis_a]), float(VIS_OPENNESS[vis_b]), vis_blend), 0.0, 1.0)
	var accent_eff := clampf(maxf(float(g_tgt.accent), ac_accent), 0.0, 1.0)

	# 3. Critically-Damped Head Springs + M1 Abrams Tank Crew Wobble & Judder!
	var breath_ph := t_dyn * 1.18 + 0.32 * sin(t_dyn * 0.39) + 0.21 * sin(t_dyn * 0.17)
	var breath := 0.76 * sin(breath_ph) + 0.12 * sin(2.0 * breath_ph) + 0.12 * sin(t_dyn * 0.31)
	var listen_scale := 1.0 if speaking else 0.65
	var target_x := (0.28 * sin(t_dyn * 0.42 + 0.5) + 0.14 * sin(t_dyn * 0.87)) * listen_scale
	var target_y := 0.22 * breath * listen_scale
	if face_occluded:
		target_x = 0.30 * sin(t_dyn * 1.35) * (0.45 + 0.55 * sin(t_dyn * 0.42))
		target_y = 0.22 * breath

	var head_v: Vector2 = state.head.step(target_x, target_y, step_dt)
	var phrase_v: Vector2 = state.phrase.step(float(g_tgt.yaw), float(g_tgt.lean), step_dt)
	var roll_v: Vector2 = state.roll.step(float(g_tgt.roll), 0.0, step_dt)
	var nod_v: Vector2 = state.nod.step(float(g_tgt.nod), 0.0, step_dt)
	var inh_v: Vector2 = state.inhale.step(float(g_tgt.inhale), 0.0, step_dt)

	var rig_dx := 0.0
	var rig_dy := 0.0
	var rig_roll := 0.0
	var rig_piv_y := 0.96
	var lean_scale := 1.0
	var torso_breath_y := 0.0
	var split_head := false
	var para_x := 0.0
	var para_y := 0.0
	var flash_boost := 0.0

	if is_crew:
		# Authentic M1 Abrams motion coupling: ZERO road jiggle/judder when stationary or near-stationary;
		# smooth hull rumble when driving; physical seat jolt on hits, damage, cannon fire, or coax MG!
		var crisis_mul := 1.38 if emotion in ["anxious", "worried", "concerned", "angry"] else (1.12 if emotion in ["stern", "excited"] else 1.0)
		var motion_mul := 1.0
		var hull_dx := 0.0
		var hull_dy := 0.0
		var t_mot = speech.get("tank_motion")
		if t_mot is Dictionary and not t_mot.is_empty():
			var spd_mph := absf(float(t_mot.get("speed", 0.0)))
			var h_shift = t_mot.get("hull_shift", Vector2.ZERO)
			var h_len := (h_shift as Vector2).length() if h_shift is Vector2 else 0.0
			# Strictly calm when parked or creeping (<= 2 mph and no hull bump)
			if spd_mph <= 2.0 and h_len < 0.03:
				motion_mul = 0.0
			else:
				var drive := clampf((spd_mph - 2.0) / 18.0, 0.0, 1.0)
				motion_mul = _smootherstep(drive) * 1.18
				if h_shift is Vector2 and h_len >= 0.03:
					var h_gate := _smootherstep(clampf((h_len - 0.03) / 0.14, 0.0, 1.0))
					hull_dx = clampf(h_shift.x * 0.0065 * h_gate, -0.0045, 0.0045)
					hull_dy = clampf(h_shift.y * 0.0038 * h_gate, -0.0055, 0.0055)

		var road_x := (0.58 * sin(t_dyn * 2.15) + 0.42 * sin(t_dyn * 3.85 + 1.2) + 0.30 * sin(t_dyn * 6.40 + 2.4)) * motion_mul
		var road_y := (0.62 * sin(t_dyn * 2.75 + 0.7) + 0.46 * sin(t_dyn * 4.95 + 2.1) + 0.34 * sin(t_dyn * 7.80 + 0.3)) * motion_mul
		var jud_raw_x := (0.60 * sin(t_dyn * 12.8 + seed_v) + 0.40 * sin(t_dyn * 19.6 + seed_v * 2.1)) * crisis_mul * motion_mul
		var jud_raw_y := (0.65 * sin(t_dyn * 15.2 + seed_v * 1.3) + 0.35 * sin(t_dyn * 23.4 + seed_v * 0.7)) * crisis_mul * motion_mul
		var jolt_ph := fmod(t_dyn * 0.58 + seed_v, 1.0)
		var jolt := exp(-pow((jolt_ph - 0.18) / 0.048, 2.0)) * (1.25 if crisis_mul > 1.2 else 0.75) * motion_mul

		# Physical hit/damage jostling + 120mm cannon recoil + coax MG vibration (no surging lights!)
		var c_imp = speech.get("combat_impulse")
		var rec_x := 0.0
		var rec_y := 0.0
		var rec_roll := 0.0
		var jostle_dx := 0.0
		var jostle_dy := 0.0
		var jostle_active := false
		if c_imp is Dictionary and not c_imp.is_empty():
			var kind := str(c_imp.get("kind", ""))
			var age := float(c_imp.get("age", 99.0))
			var strg := clampf(float(c_imp.get("strength", 1.0)), 0.0, 1.6)
			var dir_s := 1.0 if fmod(seed_v, 0.26) < 0.13 else -1.0
			if kind == "hit" and age >= 0.0 and age < 0.58:
				jostle_active = true
				var h_env := exp(-age * 6.8) * strg
				jostle_dx = h_env * 0.0155 * dir_s * cos(age * 30.0)
				jostle_dy = h_env * 0.0145 * sin(age * 26.0 + 0.4)
				rec_x += h_env * 4.6 * dir_s * cos(age * 32.0)
				rec_y += h_env * 4.2 * sin(age * 27.0 + 0.3)
				rec_roll += h_env * 0.032 * dir_s * sin(age * 22.0 + 0.6)
				flash_boost = maxf(flash_boost, exp(-age * 16.0) * 0.42 * strg)
			elif kind == "damage" and age >= 0.0 and age < 0.52:
				jostle_active = true
				var d_env := exp(-age * 7.5) * strg
				jostle_dx = d_env * 0.0120 * dir_s * sin(age * 28.0 + 0.5)
				jostle_dy = d_env * 0.0110 * cos(age * 24.0)
				rec_x += d_env * 3.6 * dir_s * sin(age * 29.0)
				rec_y += d_env * 3.2 * cos(age * 25.0)
				rec_roll += d_env * 0.024 * dir_s * cos(age * 20.0)
			elif kind == "cannon" and age >= 0.0 and age < 0.38:
				jostle_active = true
				var k_env := exp(-age * 10.5) * strg
				jostle_dy = k_env * 0.0085 * sin(age * 26.0 + 0.5)
				rec_y += k_env * 3.4 * sin(age * 28.0 + 0.5)
				rec_x += k_env * 1.4 * dir_s
				rec_roll += k_env * 0.016 * dir_s
				flash_boost = maxf(flash_boost, exp(-age * 20.0) * 0.35 * strg)
			elif kind == "mg" and age >= 0.0 and age < 0.22:
				var m_env := exp(-age * 14.0) * strg
				rec_x += m_env * 1.3 * sin(t_dyn * 42.0)
				rec_y += m_env * 1.4 * cos(t_dyn * 47.0)

		var jud_v: Vector2 = state.judder.step(jud_raw_x + rec_x, jud_raw_y + jolt * 1.5 + rec_y, step_dt)
		var ac_nod_boost := accent_eff * 0.0028 if speaking else 0.0
		var max_xy := 0.030 if jostle_active else 0.017
		var max_roll := 0.052 if jostle_active else 0.032

		rig_dx = clampf((road_x * 0.0025 + jud_v.x * 0.0014) * crisis_mul + hull_dx + jostle_dx + phrase_v.x * 0.0038 + head_v.x * 0.0022, -max_xy, max_xy)
		rig_dy = clampf((road_y * 0.0029 + jud_v.y * 0.0018) * crisis_mul + hull_dy + jostle_dy + nod_v.x * 0.0078 + ac_nod_boost + phrase_v.y * 0.0024 - inh_v.x * 0.0026 + head_v.y * 0.0018, -max_xy, max_xy)
		rig_roll = clampf((0.0082 * sin(t_dyn * 1.95 + 0.4) + 0.0040 * sin(t_dyn * 4.50) + jud_v.x * 0.0030) * crisis_mul * motion_mul + roll_v.x * 0.017 + phrase_v.x * 0.006 + rec_roll, -max_roll, max_roll)
		lean_scale = clampf(1.0 + maxf(0.0, phrase_v.y) * 0.014 + accent_eff * 0.008 + breath * 0.0025, 0.996, 1.020)
		para_x = clampf(phrase_v.x * 0.0085 + head_v.x * 0.0045, -0.011, 0.011)
		para_y = clampf(nod_v.x * 0.0055 + head_v.y * 0.0035, -0.008, 0.008)
		rig_piv_y = 0.96
	else:
		# Col. Wilson in HQ office: Two-part articulation + Pre-Speech Inhale Beat + Pose-Settle Spring!
		split_head = not face_occluded
		var w_scale := 0.45 if face_occluded else 1.0
		if speaking and not bool(state.was_speaking):
			state.w_inhale_t = 0.0
		var inhale_lift := 0.0
		if float(state.w_inhale_t) >= 0.0:
			state.w_inhale_t = float(state.w_inhale_t) + step_dt
			var it := float(state.w_inhale_t)
			if it < 0.24:
				inhale_lift = sin(PI * (it / 0.24)) * 0.75
			else:
				state.w_inhale_t = -1.0

		if bool(speech.get("pose_changed", false)):
			state.w_settle.y = -0.0030
			state.w_settle.x = 0.0045 * (1.0 if fmod(seed_v, 0.26) < 0.13 else -1.0)
			state.w_settle.seeded = true
		var settle_v: Vector2 = state.w_settle.step(0.0, 0.0, step_dt)

		var w_breath := sin(t_dyn * 1.05 + 0.4) * 0.82 + sin(t_dyn * 0.42) * 0.18
		torso_breath_y = (w_breath * 0.0018 - inhale_lift * 0.0014 + settle_v.y * 0.45) * w_scale
		var w_idle_x := (0.65 * sin(t_dyn * 1.35) * (0.45 + 0.55 * sin(t_dyn * 0.42))) if face_occluded else (0.55 * sin(t_dyn * 0.32 + 0.6) + 0.25 * sin(t_dyn * 0.58 + 1.9))
		var pre_a := 1.0 - exp(-step_dt / 0.38) if step_dt > 0.0 else 1.0
		var raw_sway := Vector2(w_idle_x * 0.46 + float(g_tgt.yaw) * 0.62, w_breath * 0.55 + float(g_tgt.lean) * 0.45)
		var raw_nod := float(g_tgt.nod) * 0.68 + accent_eff * 0.34 - float(g_tgt.inhale) * 0.35 - inhale_lift * 0.55
		var raw_roll := 0.35 * sin(t_dyn * 0.28 + 1.1) + float(g_tgt.roll) * 0.72 + float(g_tgt.yaw) * 0.28
		var raw_lean := clampf(float(g_tgt.lean) * 0.72 + accent_eff * 0.52 + (0.25 if emotion in ["angry", "stern"] else 0.0), -0.2, 1.0)
		state.w_pre_sway = (state.w_pre_sway as Vector2).lerp(raw_sway, pre_a)
		state.w_pre_nod = lerpf(float(state.w_pre_nod), raw_nod, pre_a)
		state.w_pre_roll = lerpf(float(state.w_pre_roll), raw_roll, pre_a)
		state.w_pre_lean = lerpf(float(state.w_pre_lean), raw_lean, pre_a)

		var w_sway_v: Vector2 = state.w_sway.step((state.w_pre_sway as Vector2).x, (state.w_pre_sway as Vector2).y, step_dt)
		var w_nod_v: Vector2 = state.w_nod.step(float(state.w_pre_nod), 0.0, step_dt)
		var w_roll_v: Vector2 = state.w_roll.step(float(state.w_pre_roll), 0.0, step_dt)
		var w_lean_v: Vector2 = state.w_lean.step(float(state.w_pre_lean), 0.0, step_dt)

		rig_dx = clampf(w_sway_v.x * 0.0046 * w_scale, -0.0056, 0.0056)
		rig_dy = clampf((w_sway_v.y * 0.0026 + w_nod_v.x * 0.0036 + settle_v.y) * w_scale, -0.0056, 0.0056)
		rig_roll = clampf((w_roll_v.x * 0.0128 + settle_v.x) * w_scale, -0.0160, 0.0160)
		lean_scale = clampf(1.0 + w_lean_v.x * 0.014 * w_scale, 0.996, 1.016)
		para_x = clampf(w_sway_v.x * 0.0090 * w_scale, -0.010, 0.010)
		para_y = clampf(w_nod_v.x * 0.0055 * w_scale, -0.007, 0.007)
		rig_piv_y = 1.22
	state.was_speaking = speaking

	# 4. Expressive Eye Glances + VOR Eye Contact + Hand-Inked Brow/Squint Acting + Crisp Cel Blinks
	var reflective := emotion in ["thinking", "concerned", "worried", "sad"]
	var gaze_rate := 0.30 if is_crew else 0.20
	var t_gaze := t_dyn * gaze_rate + 0.16 * sin(t_dyn * 0.14 + seed_v)
	var bucket := int(floorf(t_gaze))
	var frac := t_gaze - float(bucket)
	var sacc_dur := 0.048 if is_crew else 0.075
	var sacc_t := _smootherstep(frac / sacc_dur)
	var p0_g := _fix_point(bucket - 1, seed_v, speaking, reflective)
	var p1_g := _fix_point(bucket, seed_v, speaking, reflective)
	var gx := lerpf(p0_g.x, p1_g.x, sacc_t)
	var gy := lerpf(p0_g.y, p1_g.y, sacc_t)
	var contact_pull := clampf(openness * 0.50 + accent_eff * 0.48 + (0.65 if float(state.w_inhale_t) >= 0.0 else 0.0), 0.0, 0.88)
	var eye_scale := 1.0 if is_crew else 0.92
	var gx_eff := clampf((gx * (1.0 - contact_pull) - rig_dx * 10.0) * eye_scale, -1.0, 1.0)
	var gy_eff := clampf((gy * (1.0 - contact_pull) - rig_dy * 8.0) * eye_scale, -1.0, 1.0)

	# Calm, composed phrase-level upper-face acting (NEVER flaps eyebrows on rapid syllables!)
	var emo_brow := 0.16 if is_proud else (-0.22 if emotion in ["angry", "stern", "frustrated"] else (0.14 if emotion in ["anxious", "worried"] else 0.0))
	var brow_target := clampf(p_brow * 0.55 + emo_brow * (0.45 if speaking else 0.20), -0.65, 0.65)
	var brow_v: Vector2 = state.brow.step(brow_target, 0.0, step_dt)
	var brow_enabled := (not is_opaque_glasses) and (not face_occluded)

	var has_skeptical := bool(entry.get("has_skeptical_tile", false))
	var flinch_blink := 0.0
	var c_imp_fx = speech.get("combat_impulse")
	if is_crew and c_imp_fx is Dictionary and not c_imp_fx.is_empty():
		var fx_kind := str(c_imp_fx.get("kind", ""))
		var fx_age := float(c_imp_fx.get("age", 99.0))
		if fx_kind in ["hit", "cannon"] and fx_age >= 0.015 and fx_age < 0.155:
			flinch_blink = sin(PI * clampf((fx_age - 0.015) / 0.140, 0.0, 1.0))
			state.flinch_hold_t = 0.42
	state.flinch_hold_t = maxf(0.0, float(state.flinch_hold_t) - step_dt)

	state.act_hold_t = float(state.act_hold_t) + step_dt
	state.act_cool_t = maxf(0.0, float(state.act_cool_t) - step_dt)
	var cur_mode := int(state.act_mode)
	var min_mode_hold := 0.68 if is_crew else 0.85
	var low_txt := spoken_text_ref.to_lower()
	var is_sarcastic := has_skeptical and (("?" in spoken_text_ref) or ("idiot" in low_txt) or ("ruin" in low_txt) or ("trying" in low_txt) or ("not bad" in low_txt) or ("suppose" in low_txt))
	if not speaking or not has_acting_tiles:
		if cur_mode != 0 and float(state.act_hold_t) >= 0.35:
			state.act_mode = 0
			state.act_hold_t = 0.0
			state.act_cool_t = 0.80
	elif float(state.act_hold_t) >= min_mode_hold:
		var want_mode := 0
		if is_sarcastic and float(state.act_cool_t) <= 0.0:
			want_mode = 4  # Col. Wilson asymmetric skeptical brow (held calmly >= 0.85s, cooled >= 1.35s)
		elif has_glare_tile and emotion in ["angry", "stern", "frustrated"] and (p_brow < -0.14 or ac_e > 0.45):
			want_mode = 3  # steady composed glare across stern/angry clause
		elif has_blink and is_proud and (ac_e > 0.36 or openness > 0.42):
			want_mode = 2  # warm steady Duchenne eye crinkle
		elif float(state.act_cool_t) <= 0.0 and (p_brow > 0.24 or (emotion in ["anxious", "worried", "excited"] and accent_eff > 0.62)):
			want_mode = 1  # single deliberate brow raise (held >= 0.7s, then cooled down >= 1.3s!)
		if want_mode != cur_mode:
			if cur_mode in [1, 4]:
				state.act_cool_t = 1.35  # enforce calm cooldown after any brow raise!
			state.act_mode = want_mode
			state.act_hold_t = 0.0

	var active_mode := int(state.act_mode)
	var rise_r := step_dt / 0.13 if step_dt > 0.0 else 1.0
	var fall_r := step_dt / 0.19 if step_dt > 0.0 else 1.0
	state.brow_up_w = move_toward(float(state.brow_up_w), 1.0 if active_mode == 1 else 0.0, rise_r if active_mode == 1 else fall_r)
	var want_sq := 1.0 if (active_mode == 2 or (has_blink and float(state.flinch_hold_t) > 0.0 and not has_glare_tile)) else 0.0
	var want_gl := 1.0 if (active_mode == 3 or (has_glare_tile and float(state.flinch_hold_t) > 0.0)) else 0.0
	state.squint_w = move_toward(float(state.squint_w), want_sq, rise_r if want_sq > 0.5 else fall_r)
	state.glare_w = move_toward(float(state.glare_w), want_gl, rise_r if want_gl > 0.5 else fall_r)
	state.skeptical_w = move_toward(float(state.skeptical_w), 1.0 if active_mode == 4 else 0.0, rise_r if active_mode == 4 else fall_r)
	var want_grit := 1.0 if (has_cheek_grit and (float(state.flinch_hold_t) > 0.0 or (speaking and (emotion in ["stern", "angry", "anxious", "firm"] and (ac_e > 0.45 or accent_eff > 0.45))))) else 0.0
	state.cheek_grit_w = move_toward(float(state.cheek_grit_w), want_grit, rise_r if want_grit > 0.5 else fall_r)

	# Smooth jaw-hinged chin drop (big open vowels) + proud smile lower-eyelid cheek lift
	var tgt_jaw := clampf((openness - 0.40) / 0.60, 0.0, 1.0) if speaking else 0.0
	var tgt_cheek := (clampf(openness * 1.15, 0.0, 1.0) if speaking else 0.30) if is_proud else 0.0
	state.jaw_drop = move_toward(float(state.jaw_drop), tgt_jaw, (step_dt / 0.06 if tgt_jaw > float(state.jaw_drop) else step_dt / 0.10) if step_dt > 0.0 else 1.0)
	state.cheek_lift = move_toward(float(state.cheek_lift), tgt_cheek, (step_dt / 0.10 if tgt_cheek > float(state.cheek_lift) else step_dt / 0.16) if step_dt > 0.0 else 1.0)

	var blink_w := _step_blink(state, step_dt, speaking, emotion, float(g_tgt.inhale), is_crew) if has_blink else 0.0
	if has_blink:
		# Involuntary startle flinch-blink on hits/cannon fire + subtle gaze-coupled downward eyelid follow-through
		blink_w = maxf(blink_w, flinch_blink)
		if has_half_blink and not face_occluded:
			var down_gaze := clampf(gy_eff * 0.65 + maxf(0.0, rig_dy) * 45.0, 0.0, 1.0)
			blink_w = maxf(blink_w, down_gaze * 0.25)
	var catch_gain := 0.0 if (is_opaque_glasses or face_occluded) else (0.98 if is_proud else 0.86)

	# 5. Bind Crisp Comic-Native v9 Uniforms (5x5 Atlas + QuasiRay Cockpit GI + 4-Stage Cel Blinks + Wilson Gestures!)
	mat.set_shader_parameter("vance_enabled", true)
	mat.set_shader_parameter("vance_pbr_packed", pbr_textures[key])
	mat.set_shader_parameter("vance_atlas", comic_atlases.get(key, fallback_atlas))
	var has_bg := bg_textures.has(key) and is_crew
	mat.set_shader_parameter("vance_bg_tex", bg_textures.get(key, fallback_bg))
	mat.set_shader_parameter("u_comic_bg_enabled", 1.0 if has_bg else 0.0)
	mat.set_shader_parameter("u_v_edge_lock", 1.0 if bool(speech.get("edge_lock", is_crew)) else 0.0)

	var mr_raw = entry.get("mouth_rect")
	var mr: Array = mr_raw if mr_raw is Array else [0.35, 0.50, 0.30, 0.25]
	var er_raw = entry.get("eye_rect")
	var er: Array = er_raw if er_raw is Array else [0.30, 0.32, 0.40, 0.16]
	var el_raw = entry.get("eye_l")
	var el: Array = el_raw if el_raw is Array else [0.43, 0.36, 0.02, 0.012]
	var er_e_raw = entry.get("eye_r")
	var er_e: Array = er_e_raw if er_e_raw is Array else [0.57, 0.36, 0.02, 0.012]
	var neck_cx := 0.5 * (float(el[0]) + float(er_e[0]))
	var neck_y := float(mr[1]) + float(mr[3]) + 0.02
	var eye_mid_y := 0.5 * (float(el[1]) + float(er_e[1]))
	var ipd := maxf(0.055, absf(float(er_e[0]) - float(el[0])))
	var brow_y := eye_mid_y - (0.37 * ipd if not is_crew else 0.24 * ipd)
	var para_gain := 0.0 if face_occluded else (0.35 if actor == "driver" else 1.0)
	var station_id := 0.0
	if actor == "gunner": station_id = 1.0
	elif actor == "driver": station_id = 2.0
	elif actor == "loader": station_id = 3.0

	# Upgrade #5: Wilson pose-specific hand/pistol/thumbs-up gesture emphasis!
	var gest_vec := Vector4(0.24, 0.72, 0.15, 0.0)
	if not is_crew and not face_occluded:
		var pose_idx := int(entry.get("pose", 0))
		var g_in := (accent_eff * 0.65 + maxf(0.0, float(g_tgt.nod)) * 0.35) if speaking else 0.0
		var g_v: Vector2 = state.w_gest.step(g_in, 0.0, step_dt)
		if pose_idx == 1:
			gest_vec = Vector4(0.26, 0.74, 0.17, clampf(g_v.x * 0.0095, -0.004, 0.011))
		elif pose_idx == 4:
			gest_vec = Vector4(0.21, 0.44, 0.17, clampf(g_v.x * 0.0110, -0.004, 0.013))
		elif pose_idx == 5:
			gest_vec = Vector4(0.21, 0.48, 0.17, clampf(g_v.x * 0.0105, -0.004, 0.012))

	mat.set_shader_parameter("u_comic_mouth_rect", Vector4(float(mr[0]), float(mr[1]), float(mr[2]), float(mr[3])))
	mat.set_shader_parameter("u_comic_eye_rect", Vector4(float(er[0]), float(er[1]), float(er[2]), float(er[3])))
	mat.set_shader_parameter("u_comic_viseme", Vector4(float(vis_a), float(vis_b), vis_blend, 1.0 if has_atlas else 0.0))
	mat.set_shader_parameter("u_comic_eye_state", Vector4(gx_eff, gy_eff, blink_w, catch_gain))
	mat.set_shader_parameter("u_comic_upper", Vector4(float(state.brow_up_w), float(state.squint_w), 1.0 if has_acting_tiles else 0.0, float(state.glare_w)))
	mat.set_shader_parameter("u_comic_extra", Vector4(1.0 if has_half_blink else 0.0, float(state.cheek_grit_w), station_id, phase_t))
	mat.set_shader_parameter("u_comic_rig", Vector4(rig_dx, rig_dy, rig_roll, rig_piv_y))
	mat.set_shader_parameter("u_comic_head_zone", Vector4(neck_cx, neck_y, torso_breath_y, 1.0 if split_head else 0.0))
	mat.set_shader_parameter("u_comic_act", Vector4(clampf(brow_v.x, -1.0, 1.0), lean_scale, brow_y, 1.0 if brow_enabled else 0.0))
	mat.set_shader_parameter("u_comic_parallax", Vector4(para_x, para_y, para_gain, flash_boost))
	var excl_raw = entry.get("exclusion")
	var has_excl: bool = (excl_raw is Array) and (excl_raw as Array).size() >= 4
	mat.set_shader_parameter("u_comic_gesture", gest_vec)
	mat.set_shader_parameter("u_comic_micro", Vector4(float(state.jaw_drop), float(state.cheek_lift), float(state.skeptical_w), 1.0 if has_excl else 0.0))
	if has_excl:
		mat.set_shader_parameter("u_comic_excl", Vector4(float(excl_raw[0]), float(excl_raw[1]), float(excl_raw[2]), float(excl_raw[3])))
	else:
		mat.set_shader_parameter("u_comic_excl", Vector4.ZERO)
	mat.set_shader_parameter("u_comic_tint", mood_tint)

	mat.set_shader_parameter("u_v3d_eye_l", Vector4(el[0], el[1], el[2], el[3]))
	mat.set_shader_parameter("u_v3d_eye_r", Vector4(er_e[0], er_e[1], er_e[2], er_e[3]))
	if glasses is Dictionary:
		var gl_l: Array = glasses.l
		var gl_r: Array = glasses.r
		mat.set_shader_parameter("u_v8_glass_l", Vector4(gl_l[0], gl_l[1], gl_l[2], gl_l[3]))
		mat.set_shader_parameter("u_v8_glass_r", Vector4(gl_r[0], gl_r[1], gl_r[2], gl_r[3]))
		mat.set_shader_parameter("u_v8_glass_meta", Vector4(float(glasses.get("p", 2.8)), float(glasses.get("roll", 0.0)), 1.0, 1.0 if is_opaque_glasses else 0.0))
	else:
		mat.set_shader_parameter("u_v8_glass_meta", Vector4(2.8, 0.0, 0.0, 0.0))

	return {
		"enabled": true,
		"key": key,
		"emotion": emotion,
		"expr_slot": active_expr_slot if expr_mix > 0.5 else "",
		"expr_mix": expr_mix,
		"mood": mood_name,
		"speaking": speaking,
		"vis_a": vis_a,
		"vis_b": vis_b,
		"vis_blend": vis_blend,
		"jaw": openness,
		"blink": blink_w,
		"rig_dx": rig_dx,
		"rig_dy": rig_dy,
		"rig_roll": rig_roll,
	}
