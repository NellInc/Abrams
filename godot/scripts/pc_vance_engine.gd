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

# Per-key-viseme mouth openness (0..1) and horizontal spread/pucker (-1=rounded OO .. +1=wide EE)
# 41 hand-inked NB3 key nodes: 0=rest, 1..40=NB3 plates (41..235=baked optical-flow interstitials)
const VIS_OPENNESS := [
	0.00, 0.04, 0.24, 0.34, 0.54, 0.84, 0.68, 0.44, 0.40, 0.34, # 0..9
	0.88, 0.48, 0.38, 1.00, 0.66, 0.28, 0.58, 0.05, 0.24, 0.38, # 10..19
	0.36, 0.90, 0.36,                                           # 20..22
	0.14, 0.32, 0.44, 0.48, 0.76, 0.54, 0.14, 0.30, 0.44,       # 23..31: part_1..th_open
	0.15, 0.52, 0.18, 0.58, 0.14, 0.32, 0.64, 0.66, 0.70,       # 32..40: stern/alarmed/proud halfways + open_mid
]
const VIS_WIDTH := [
	0.00, 0.05, 0.22, 0.85, 0.35, 0.15, -0.45, -0.88, 0.25, 0.92, # 0..9
	0.45, -0.50, -0.35, 0.20, 0.88, 0.10, 0.68, 0.45, 0.55, 0.52, # 10..19
	0.82, 0.18, -0.96,                                            # 20..22
	0.06, 0.18, 0.62, -0.22, -0.28, -0.68, 0.08, 0.24, 0.26,      # 23..31
	0.08, 0.24, 0.06, 0.16, 0.54, 0.64, -0.28, 0.86, 0.22,        # 32..40
]
const PROUD_KEY_IDS := [0, 9, 10, 11, 16, 17, 18, 19, 36, 37, 38, 39]
const SALIENT_HOLD_KEYS := [0, 2, 7, 11, 29, 36]
const VOWEL_APEX_KEYS := [4, 5, 6, 7, 10, 11, 16, 27, 38, 40]
const ANIME_BANNED_KEYS := [1, 12, 13, 14, 17, 20, 21, 22, 35, 39]
const ANIM_FPS := 24.0
const ANIM_DT := 1.0 / 24.0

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
var action_textures: Dictionary = {}
var bg_textures: Dictionary = {}
var wilson_arm_meta: Dictionary = {}
var wilson_arm_atlases: Dictionary = {}
var wilson_larm_atlases: Dictionary = {}
var wilson_fp_textures: Dictionary = {}
var fallback_atlas: Texture2D
var fallback_expr: Texture2D
var fallback_bg: Texture2D
var phonetics = PhoneticsScript.new()

var _states: Dictionary = {}
var _base_dir := ""
var _available_keys: Dictionary = {}
var _loaded_order: Array[String] = []
var _lazy_lru := false
const MAX_CACHED_PORTRAITS := 4

# Dense 16x16 pure hand-inked NB3 anime atlas graph (loaded from catalog.json; ZERO optical flow!)
var _edge_tiles: Dictionary = {}     # "a-b" -> [mid, mid, mid] (both directions)
var _anime_mids: Dictionary = {}     # "a-b" -> pure hand-inked NB3 50% midpoint tile (41..74)
var _anime_spines: Dictionary = {}   # "a-b" -> Array of 4 coherent 20/40/60/80% NB3 spine tiles (75..106)
var _adj: Dictionary = {}            # key_id -> Array[int]
var _path_cache: Dictionary = {}     # "a|b|p" -> Array[int]
var _tile_openness: Dictionary = {}  # tile_idx (0..106) -> float
var _tile_width: Dictionary = {}     # tile_idx (0..106) -> float
var _tile_nearest_key: Dictionary = {} # tile_idx (0..106) -> nearest key_id (0..40)
var atlas_mouth_positions := 107


func _build_interstitial_graph(edges_raw: Dictionary, anime_mids_raw: Dictionary = {}, anime_spines_raw: Dictionary = {}) -> void:
	_edge_tiles.clear()
	_anime_mids.clear()
	_anime_spines.clear()
	_adj.clear()
	_path_cache.clear()
	_tile_openness.clear()
	_tile_width.clear()
	_tile_nearest_key.clear()
	for ki in VIS_OPENNESS.size():
		_tile_openness[ki] = float(VIS_OPENNESS[ki])
		_tile_width[ki] = float(VIS_WIDTH[ki])
		_tile_nearest_key[ki] = ki
	for mk: String in anime_mids_raw:
		var parts := mk.split("-")
		if parts.size() != 2: continue
		var a := int(parts[0])
		var b := int(parts[1])
		var tid := int(anime_mids_raw[mk])
		_anime_mids["%d-%d" % [a, b]] = tid
		_anime_mids["%d-%d" % [b, a]] = tid
		var oa := float(VIS_OPENNESS[a]) if a < VIS_OPENNESS.size() else 0.0
		var ob := float(VIS_OPENNESS[b]) if b < VIS_OPENNESS.size() else 0.0
		var wa := float(VIS_WIDTH[a]) if a < VIS_WIDTH.size() else 0.0
		var wb := float(VIS_WIDTH[b]) if b < VIS_WIDTH.size() else 0.0
		_tile_openness[tid] = 0.5 * (oa + ob)
		_tile_width[tid] = 0.5 * (wa + wb)
		_tile_nearest_key[tid] = b
	for sk: String in anime_spines_raw:
		var sparts := sk.split("-")
		if sparts.size() != 2: continue
		var sa := int(sparts[0])
		var sb := int(sparts[1])
		var sarr = anime_spines_raw[sk]
		if not sarr is Array or (sarr as Array).size() != 4: continue
		var fwd4 := [int(sarr[0]), int(sarr[1]), int(sarr[2]), int(sarr[3])]
		var rev4 := [int(sarr[3]), int(sarr[2]), int(sarr[1]), int(sarr[0])]
		_anime_spines["%d-%d" % [sa, sb]] = fwd4
		_anime_spines["%d-%d" % [sb, sa]] = rev4
		var soa := float(VIS_OPENNESS[sa]) if sa < VIS_OPENNESS.size() else 0.0
		var sob := float(VIS_OPENNESS[sb]) if sb < VIS_OPENNESS.size() else 0.0
		var swa := float(VIS_WIDTH[sa]) if sa < VIS_WIDTH.size() else 0.0
		var swb := float(VIS_WIDTH[sb]) if sb < VIS_WIDTH.size() else 0.0
		var sfr := [0.20, 0.40, 0.60, 0.80]
		for si in 4:
			var stid := int(fwd4[si])
			_tile_openness[stid] = lerpf(soa, sob, float(sfr[si]))
			_tile_width[stid] = lerpf(swa, swb, float(sfr[si]))
			_tile_nearest_key[stid] = sa if si < 2 else sb
	for ek: String in edges_raw:
		var parts := ek.split("-")
		if parts.size() != 2: continue
		var a := int(parts[0])
		var b := int(parts[1])
		var arr = edges_raw[ek]
		if not arr is Array or (arr as Array).size() != 3: continue
		var fwd := [int(arr[0]), int(arr[1]), int(arr[2])]
		var rev := [int(arr[2]), int(arr[1]), int(arr[0])]
		_edge_tiles["%d-%d" % [a, b]] = fwd
		_edge_tiles["%d-%d" % [b, a]] = rev
		if not _adj.has(a): _adj[a] = []
		if not _adj.has(b): _adj[b] = []
		if not (b in _adj[a]): (_adj[a] as Array).append(b)
		if not (a in _adj[b]): (_adj[b] as Array).append(a)
		var oa := float(VIS_OPENNESS[a]) if a < VIS_OPENNESS.size() else 0.0
		var ob := float(VIS_OPENNESS[b]) if b < VIS_OPENNESS.size() else 0.0
		var wa := float(VIS_WIDTH[a]) if a < VIS_WIDTH.size() else 0.0
		var wb := float(VIS_WIDTH[b]) if b < VIS_WIDTH.size() else 0.0
		var fracs := [0.25, 0.50, 0.75]
		for si in 3:
			var tid := int(fwd[si])
			if _tile_openness.has(tid): continue
			var f := float(fracs[si])
			_tile_openness[tid] = lerpf(oa, ob, f)
			_tile_width[tid] = lerpf(wa, wb, f)
			_tile_nearest_key[tid] = a if f < 0.5 else b


func _plan_interstitial_path(from_tile: int, to_key: int, is_proud: bool) -> Array:
	var start_key := int(_tile_nearest_key.get(from_tile, 0))
	if start_key == to_key:
		return [] if from_tile == to_key else [to_key]
	if _adj.is_empty():
		return [to_key]
	var ck := "%d|%d|%d" % [start_key, to_key, 1 if is_proud else 0]
	if _path_cache.has(ck):
		return (_path_cache[ck] as Array).duplicate()

	# BFS shortest anatomical path keeping proud speech strictly on proud nodes and non-proud off proud nodes
	var q: Array[int] = [start_key]
	var parent := {start_key: -1}
	var found := false
	while not q.is_empty():
		var u: int = q.pop_front()
		if u == to_key:
			found = true
			break
		var nbrs: Array = _adj.get(u, [])
		for nb_v in nbrs:
			var nb := int(nb_v)
			if parent.has(nb): continue
			if nb != to_key and nb != 0:
				var nb_proud := nb in PROUD_KEY_IDS
				if is_proud and not nb_proud: continue
				if not is_proud and nb_proud: continue
			parent[nb] = u
			q.append(nb)

	var tile_seq: Array = []
	if found:
		var key_chain: Array[int] = []
		var cur := to_key
		while cur != -1 and cur != start_key:
			key_chain.push_front(cur)
			cur = int(parent.get(cur, -1))
		var prev_k := start_key
		var is_single_hop := key_chain.size() == 1
		for next_k in key_chain:
			var ek := "%d-%d" % [prev_k, next_k]
			if _edge_tiles.has(ek):
				var mids: Array = _edge_tiles[ek]
				# Full smooth optical-flow glide across rebuilt artifact-free interstitials:
				# - Single-hop edge: ALL 3 optical-flow steps (t25 -> t50 -> t75 -> target) for silky 24fps fluidity
				# - Multi-hop edge: midpoint t50 per hop so every transition glides continuously
				if is_single_hop:
					tile_seq.append(int(mids[0]))
					tile_seq.append(int(mids[1]))
					tile_seq.append(int(mids[2]))
				else:
					tile_seq.append(int(mids[1]))
			tile_seq.append(next_k)
			prev_k = next_k
	else:
		tile_seq.append(to_key)

	if _path_cache.size() >= 512:
		_path_cache.clear()
	_path_cache[ck] = tile_seq
	return tile_seq.duplicate()


## Plan a 100% pure hand-drawn 1989 OVA anime cel path (ONLY crisp NB3 drawings <= 40, ZERO optical-flow warps!).
## Uses our real hand-drawn passing cels (23 part_1, 24 part_2, 26 mid_round, 28 oo_mid, 37 proud_part_2, 38 proud_oh, 40 open_mid)
## so every mouth opening, closing, and vowel transition animates cleanly on ones/twos like Studio Ghibli / Patlabor cel animation.
func _plan_anime_path(from_key: int, to_key: int, is_proud: bool, mood_cls: String = "") -> Array:
	var a := int(_tile_nearest_key.get(from_key, 0))
	var b := to_key
	if a == b:
		return []
	var oa := float(VIS_OPENNESS[a]) if a < VIS_OPENNESS.size() else 0.0
	var ob := float(VIS_OPENNESS[b]) if b < VIS_OPENNESS.size() else 0.0
	var wa := float(VIS_WIDTH[a]) if a < VIS_WIDTH.size() else 0.0
	var wb := float(VIS_WIDTH[b]) if b < VIS_WIDTH.size() else 0.0
	var seq: Array = []

	if is_proud:
		# Proud smiling hand-drawn cel ladder: 36 (closed smile) <-> 37 (soft) <-> 16 (mid) <-> 10 (open) | 38 (oh) <-> 11 (round)
		# Pure verified hand-inked key ladder ONLY (zero unaligned NB3 spine/midpoint detours!)
		if b in [11, 38] and a in [36, 37, 16, 10]:
			if a in [36, 10] and a != 37:
				seq.append(37)
			if b == 11 and a != 38:
				seq.append(38)
		elif a in [11, 38] and b in [36, 37, 16, 10]:
			if a == 11 and b != 38:
				seq.append(38)
			if b in [36, 10] and a != 37:
				seq.append(37)
		elif ob > oa + 0.22:
			if oa < 0.22 and b in [16, 10] and a != 37:
				seq.append(37)
			if b == 10 and a != 16:
				seq.append(16)
		elif oa > ob + 0.22:
			if a == 10 and b != 16:
				seq.append(16)
			if ob < 0.22 and a != 37:
				seq.append(37)
		if seq.is_empty() or int(seq[seq.size() - 1]) != b:
			seq.append(b)
		if seq.size() < 4 and a == 36 and b == 10:
			return [37, 16, 38, 10]
		return seq

	# Neutral / Stern / Alarmed hand-drawn anime cel ladder (ZERO banned/grotesque tiles, ZERO unaligned spine detours!)
	var part_cel := 32 if mood_cls == "stern" else (34 if mood_cls == "alarmed" else 23)
	var mid_cel := 33 if mood_cls == "stern" else 4
	var is_a_round := a in [6, 7, 26, 27, 28]
	var is_b_round := b in [6, 7, 26, 27, 28]

	if is_b_round and not is_a_round:
		if oa < 0.16 and a != part_cel:
			seq.append(part_cel)
		elif oa >= 0.16 and a != 24 and b == 7:
			seq.append(24)
		if b == 7 and a != 28:
			seq.append(28)
		elif b == 6 and a != 26:
			seq.append(26)
	elif is_a_round and not is_b_round:
		if a == 7 and b != 28:
			seq.append(28)
		elif a == 6 and ob < 0.28 and a != 26:
			seq.append(26)
		if ob < 0.16 and a != part_cel:
			seq.append(part_cel)
	elif ob > oa + 0.20:
		if oa < 0.16 and b != part_cel:
			seq.append(part_cel)
		if b in [5, 40] and oa < 0.30 and a != 24:
			seq.append(24)
		if b == 5 and oa < 0.48 and a != mid_cel:
			seq.append(mid_cel)
	elif oa > ob + 0.20:
		if a == 5 and ob < 0.42 and b != 24:
			seq.append(24)
		elif a in [4, 33, 40] and ob < 0.16 and b != part_cel:
			seq.append(part_cel)
		elif oa >= 0.28 and ob < 0.12 and b != part_cel:
			seq.append(part_cel)
	elif absf(wb - wa) >= 0.70:
		seq.append(24)

	if seq.is_empty() or int(seq[seq.size() - 1]) != b:
		seq.append(b)
	return seq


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

	var act_map = entry.get("actions", {})
	if act_map is Dictionary and not (act_map as Dictionary).is_empty():
		var loaded_acts := {}
		for ak: String in act_map:
			var ap := _base_dir.path_join(str(act_map[ak]))
			if not FileAccess.file_exists(ap): continue
			var ai := Image.load_from_file(ap)
			if ai == null: continue
			ai.convert(Image.FORMAT_RGB8)
			ai.generate_mipmaps()
			loaded_acts[ak] = ImageTexture.create_from_image(ai)
		if not loaded_acts.is_empty():
			action_textures[key] = loaded_acts

	if _lazy_lru:
		_loaded_order.append(key)
		var max_cache := 2 if DisplayServer.get_name() == "headless" else MAX_CACHED_PORTRAITS
		while _loaded_order.size() > max_cache:
			var evict_k: String = _loaded_order.pop_front()
			if evict_k == key:
				_loaded_order.append(evict_k)
				break
			pbr_textures.erase(evict_k)
			comic_atlases.erase(evict_k)
			expr_textures.erase(evict_k)
			action_textures.erase(evict_k)
			bg_textures.erase(evict_k)
	return true


func load_sources(root_path: String, only_keys: Array = [], lazy: bool = false) -> bool:
	loaded = false
	catalog.clear()
	speech_timings.clear()
	pbr_textures.clear()
	comic_atlases.clear()
	expr_textures.clear()
	action_textures.clear()
	bg_textures.clear()
	wilson_arm_meta.clear()
	wilson_arm_atlases.clear()
	wilson_larm_atlases.clear()
	wilson_fp_textures.clear()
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
	var edges_raw = cat_parsed.get("interstitial_edges", {})
	var anime_mids_raw = cat_parsed.get("anime_mouth_midpoints", {})
	var anime_spines_raw = cat_parsed.get("anime_mouth_spines", {})
	if edges_raw is Dictionary or anime_mids_raw is Dictionary or anime_spines_raw is Dictionary:
		_build_interstitial_graph(
			edges_raw if edges_raw is Dictionary else {},
			anime_mids_raw if anime_mids_raw is Dictionary else {},
			anime_spines_raw if anime_spines_raw is Dictionary else {},
		)
	var layout_raw = cat_parsed.get("atlas_layout", {})
	if layout_raw is Dictionary:
		atlas_mouth_positions = int(layout_raw.get("mouth_positions", 107))
	var war_raw = cat_parsed.get("wilson_arms", {})
	if war_raw is Dictionary:
		wilson_arm_meta = war_raw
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


func _ensure_wilson_arm_atlas(style: String) -> Texture2D:
	if wilson_arm_atlases.has(style):
		return wilson_arm_atlases[style]
	var meta: Dictionary = wilson_arm_meta.get(style, {})
	var rel := str(meta.get("atlas", ""))
	if rel.is_empty() or _base_dir.is_empty():
		return fallback_atlas
	var ap := _base_dir.path_join(rel)
	if not FileAccess.file_exists(ap):
		return fallback_atlas
	var im := Image.load_from_file(ap)
	if im == null:
		return fallback_atlas
	im.convert(Image.FORMAT_RGBA8)
	im.generate_mipmaps()
	var tex := ImageTexture.create_from_image(im)
	wilson_arm_atlases[style] = tex
	return tex


func _ensure_wilson_larm_atlas(style: String) -> Texture2D:
	if wilson_larm_atlases.has(style):
		return wilson_larm_atlases[style]
	var meta: Dictionary = wilson_arm_meta.get(style, {})
	var rel := str(meta.get("left_atlas", ""))
	if rel.is_empty() or _base_dir.is_empty():
		return fallback_atlas
	var ap := _base_dir.path_join(rel)
	if not FileAccess.file_exists(ap):
		return fallback_atlas
	var im := Image.load_from_file(ap)
	if im == null:
		return fallback_atlas
	im.convert(Image.FORMAT_RGBA8)
	im.generate_mipmaps()
	var tex := ImageTexture.create_from_image(im)
	wilson_larm_atlases[style] = tex
	return tex


func get_wilson_facepalm_frames(style: String) -> Array:
	if wilson_fp_textures.has(style):
		return (wilson_fp_textures[style] as Array).duplicate()
	var out: Array = []
	var meta: Dictionary = wilson_arm_meta.get(style, {})
	var files = meta.get("facepalm_frames", [])
	if files is Array and not _base_dir.is_empty():
		for rel_v in files:
			var fp := _base_dir.path_join(str(rel_v))
			if not FileAccess.file_exists(fp):
				continue
			var im := Image.load_from_file(fp)
			if im == null:
				continue
			im.convert(Image.FORMAT_RGBA8)
			im.premultiply_alpha()
			im.generate_mipmaps()
			out.append(ImageTexture.create_from_image(im))
	wilson_fp_textures[style] = out
	return out.duplicate()


static func _state_key_for(key: String) -> String:
	# Share Wilson's continuous acting state (breath, blink, springs, arm cursor) across poses within each style!
	if key.begins_with("wilson:"):
		var parts := key.split(":")
		if parts.size() >= 2:
			return "wilson_shared:" + parts[1]
	return key


static func _find_best_pause(words: Array) -> Vector2:
	# Find the longest inter-word pause >= 0.42s for a deliberate Wilson acting rest + turn-taking blink.
	if words.size() < 2:
		return Vector2(-1.0, -1.0)
	var best_gap := 0.0
	var best_span := Vector2(-1.0, -1.0)
	for i in range(words.size() - 1):
		if not (words[i] is Array and words[i + 1] is Array):
			continue
		var w0: Array = words[i]
		var w1: Array = words[i + 1]
		if w0.size() < 2 or w1.size() < 1:
			continue
		var t_end := float(w0[1])
		var t_nxt := float(w1[0])
		var gap := t_nxt - t_end
		if gap >= 0.42 and gap > best_gap:
			best_gap = gap
			best_span = Vector2(t_end, t_nxt)
	return best_span


func reset_state(key: String = "") -> void:
	if key.is_empty(): _states.clear()
	else:
		_states.erase(key)
		_states.erase(_state_key_for(key))


func _get_state(key: String) -> Dictionary:
	var sk := _state_key_for(key)
	if not _states.has(sk):
		var seed_sum := 0
		for i in sk.length(): seed_sum += sk.unicode_at(i)
		var seed_v := float(seed_sum % 97) * 0.13
		_states[sk] = {
			"t": 0.0,
			"seed": seed_v,
			"anim_acc": 0.0,
			"anim_seeded": false,
			"last_pose": -1,
			"last_occluded": false,
			"last_speaking": false,
			"last_hit_flag": false,
			"last_result": {},
			"voice_open": false,
			"sil_frames": 0,
			"ac_e_smooth": 0.0,
			"blink_t": -1.0,
			"blink_curve": [0.068, 0.032, 0.140],
			"blink_amp": 1.0,
			"next_blink": 1.85 + fmod(seed_v * 13.7, 2.15),
			"last_blink_t": -9.0,
			"last_gaze_bucket": -999,
			"last_breath": 0.0,
			"head": Spring2D.new(5.5, 5.2),
			"phrase": Spring2D.new(8.0, 6.4),
			"roll": Spring2D.new(9.0, 6.8),
			"nod": Spring2D.new(7.5, 6.2),
			"inhale": Spring2D.new(10.0, 7.2),
			"judder": Spring2D.new(18.0, 10.5),
			# Dedicated 2-stage C2 zero-jerk overdamped executive springs for Col. Wilson's independent head
			"w_pre_sway": Vector2.ZERO,
			"w_pre_nod": 0.0,
			"w_pre_roll": 0.0,
			"w_pre_lean": 0.0,
			"w_sway": Spring2D.new(2.2, 3.4),
			"w_nod": Spring2D.new(4.2, 4.8),
			"w_roll": Spring2D.new(2.4, 3.6),
			"w_lean": Spring2D.new(2.6, 3.8),
			"w_settle": Spring2D.new(10.0, 7.2),
			"w_gest": Spring2D.new(9.5, 6.8),
			"w_inhale_t": -1.0,
			"w_fp_sigh_t": -1.0,
			"pause_line_id": "",
			"pause_span": Vector2(-1.0, -1.0),
			"pause_blink_done": false,
			"was_speaking": false,
			"brow": Spring2D.new(10.0, 7.2),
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
			"moust_lift": 0.0,
			"mouth_w_smooth": 0.0,
			"wry_asym": 0.0,
			"prev_yaw_ref": 0.0,
			"breath_phase": seed_v * 3.1,
			"adrenaline": 0.0,
			"post_exhale_t": -1.0,
			"reprimand_lean": 0.0,
			"flinch_hold_t": 0.0,
			"post_speech_hold_t": 0.0,
			"post_settle_t": -1.0,
			"low_e_timer": 0.0,
			"expr_slot": "",
			"expr_seeded": false,
			"cel_seeded": false,
			# Continuous fractional 24fps optical-flow cursor (liquid-smooth adjacent-neighbor glide, ZERO broken jumps!)
			"cel_cur": 0,
			"cel_target": 0,
			"cel_path": [0],
			"cel_pos": 0.0,
			"cel_queue": [],
			"cel_step_t": 0.0,
			"cel_lock_t": 0.0,
			"cel_origin_tile": 0,
			"cel_prev_settled": -1,
			"cel_prev_age": 9.0,
			# Pure 24fps hand-inked NB3 Wilson right-arm + left-arm cel state (5-7f pose transitions + vocal beats)
			"arm_queue": [],
			"arm_q_total": 0,
			"arm_tile": 0,
			"arm_step_t": 0.0,
			"arm_hold_t": 0.0,
			"arm_beat_cd": 0.35,
			"arm_cycle_idx": 0,
			"larm_tile": 0,
			"larm_hold_t": 0.0,
			"larm_cd": 1.40,
			"larm_idx": 0,
			"stern_brow_w": 0.0,
			"subtle_brow_w": 0.0,
			"subtle_crinkle_w": 0.0,
			"subtle_gaze_x": 0.0,
		}
	return _states[sk]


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
	if "destroyed" in low and not ("main gun" in low or "halon" in low or "turret" in low or "radio" in low or "convoy" in low or "computer" in low or "gps" in low or "coax" in low or "thermal" in low or "smoke" in low or "tread" in low or "engine" in low or "bridge" in low or "m1" in low or "m one" in low or "m60" in low or "m2" in low or "m two" in low or "a-10" in low or "a one zero" in low or "building" in low or "farm" in low or "haven't" in low):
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


## Ultra-smooth 8-stage hand-inked NB3 anime blink at 24fps (slots 200..207, ZERO flow):
## closes across 4 drawn eyelid stages (100ms), holds shut 2f (83ms), opens across 5 drawn stages (145ms)!
static func _step_blink(state: Dictionary, dt: float, speaking: bool, emotion: String, breath_inhale: float, is_crew: bool = true, suppress_random: bool = false) -> float:
	var t_cls := 0.105
	var t_hld := 0.084
	var t_opn := 0.145
	var emo_cad := (3.85 if speaking else 3.40) if is_crew else (4.65 if speaking else 4.10)
	if emotion in ["thinking", "concerned", "worried", "sad"]:
		t_hld = 0.096; emo_cad += 0.45
	elif emotion in ["firm", "serious", "stern", "angry", "excited", "frustrated", "anxious"]:
		emo_cad = 4.50 if is_crew else 5.10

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
		if suppress_random:
			state.next_blink = 0.16
		else:
			fire = true
	elif not suppress_random and gaze_shifted and float(state.next_blink) < 2.4 and h_u < 0.56:
		fire = true
	elif not suppress_random and breath_rise and float(state.next_blink) < 2.2 and h_u < 0.48:
		fire = true; amp = 0.92

	if fire:
		state.blink_t = 0.0
		state.blink_curve = [t_cls, t_hld, t_opn]
		state.blink_amp = amp
		state.last_blink_t = float(state.t)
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


## Sample 25 Hz speaker-normalized vocal F0 pitch contour (0=unvoiced, 0.50=median, >0.62=rising, <0.38=falling)
static func _sample_pitch(pitch_arr: Array, pos: float) -> Vector2:
	if pitch_arr.is_empty() or pos < 0.0:
		return Vector2(0.0, 0.0)
	var n := pitch_arr.size()
	var fidx := pos * 25.0
	var i0 := clampi(int(floorf(fidx)), 0, n - 1)
	var i1 := clampi(i0 + 1, 0, n - 1)
	var p0 := float(pitch_arr[i0]) * 0.01
	var p1 := float(pitch_arr[i1]) * 0.01
	if p0 <= 0.04 and p1 <= 0.04:
		return Vector2(0.0, 0.0)
	var frac := clampf(fidx - float(i0), 0.0, 1.0)
	var p_now := (p1 if p0 <= 0.04 else (p0 if p1 <= 0.04 else lerpf(p0, p1, frac)))
	var iprev := clampi(i0 - 3, 0, n - 1)
	var p_prev := float(pitch_arr[iprev]) * 0.01
	var slope := (p_now - p_prev) if p_prev > 0.04 else 0.0
	return Vector2(clampf(p_now, 0.0, 1.0), clampf(slope * 2.5, -1.0, 1.0))


func apply_to_material(mat: ShaderMaterial, key: String, dt: float, speech: Dictionary = {}, enabled: bool = true) -> Dictionary:
	if mat == null: return {}
	if not enabled or not has_portrait(key) or not _ensure_portrait_loaded(key):
		mat.set_shader_parameter("vance_enabled", false)
		return {"enabled": false}

	var entry: Dictionary = catalog[key]
	var state := _get_state(key)
	var speaking := bool(speech.get("active", false))
	var c_imp_chk = speech.get("combat_impulse")
	var has_hit_now: bool = (c_imp_chk is Dictionary and not (c_imp_chk as Dictionary).is_empty())
	var fp_transition_pre := bool(speech.get("fp_transition", false))
	var occluded_now := bool(entry.get("face_occluded", false)) or fp_transition_pre
	var force_tick := (not bool(state.anim_seeded)) or dt <= 0.0 or bool(speech.get("snap_emotion", false)) or bool(speech.get("pose_changed", false)) or (speaking != bool(state.last_speaking)) or (occluded_now != bool(state.last_occluded)) or (has_hit_now and not bool(state.last_hit_flag))

	# Lock ALL portrait animations cleanly to exact 24 fps film cadence!
	var step_dt := 0.0
	if force_tick:
		state.anim_seeded = true
		state.anim_acc = 0.0
		step_dt = ANIM_DT if dt > 0.0 else 0.0
	else:
		state.anim_acc = float(state.anim_acc) + clampf(dt, 0.0, 0.125)
		if float(state.anim_acc) < ANIM_DT - 0.0005:
			mat.set_shader_parameter("vance_enabled", true)
			return state.last_result
		var n_ticks := mini(3, int(floor((float(state.anim_acc) + 0.0005) / ANIM_DT)))
		state.anim_acc = maxf(0.0, float(state.anim_acc) - float(n_ticks) * ANIM_DT)
		step_dt = float(n_ticks) * ANIM_DT

	var prev_speaking := bool(state.last_speaking)
	state.last_speaking = speaking
	state.last_occluded = occluded_now
	state.last_hit_flag = has_hit_now
	state.t = float(state.t) + step_dt
	var phase_t := float(state.t)
	var seed_v := float(state.seed)
	var t_dyn := phase_t + seed_v * 1.73205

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

	var fp_transition := bool(speech.get("fp_transition", false))
	var face_occluded := bool(entry.get("face_occluded", false)) or fp_transition
	var has_atlas: bool = comic_atlases.has(key) and not face_occluded
	var cur_pose_id := int(entry.get("pose", -1)) if not is_crew else -1
	var pose_switched := (not is_crew) and (int(state.last_pose) != -1) and (int(state.last_pose) != cur_pose_id)
	if not is_crew:
		state.last_pose = cur_pose_id
		if pose_switched or bool(speech.get("pose_changed", false)):
			# Clear stale destination mouth queues when switching Wilson poses while keeping shared breath/blink/springs!
			state.cel_queue = []
			state.cel_seeded = false
			state.cel_step_t = 0.0
			state.cel_lock_t = 0.0
			state.expr_seeded = false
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

	# 2. Fluid 236-Position Anti-Flapping Interstitial Lip-Sync + 25Hz Spectral Alignment + Post-Speech Settle!
	var g_tgt := {"nod": 0.0, "yaw": 0.0, "roll": 0.0, "lean": 0.0, "inhale": 0.0, "activity": 0.0, "accent": 0.0}
	var p_brow := 0.0
	var is_proud := active_expr_slot == "proud" or emotion in ["proud", "happy", "excited"]
	var mood_cls := "proud" if is_proud else ("alarmed" if (active_expr_slot == "alarmed" or emotion in ["anxious", "worried", "concerned"]) else ("stern" if (active_expr_slot == "stern" or emotion in ["angry", "stern", "frustrated"]) else ""))
	var desired_v := 0
	var ac_e := -1.0
	var ac_accent := 0.0
	var ac_pitch := 0.0
	var ac_pitch_slope := 0.0
	var spoken_text_ref := str(speech.get("text", ""))
	var soft_part_key := 36 if is_proud else (34 if mood_cls == "alarmed" else (32 if mood_cls == "stern" else 23))
	# On poses whose painted donor art has an open mouth (Wilson Pose 1 & Pose 5), rest cleanly closed
	# on warm natural proud_part_1 (36, 100% intact mustache) or natural soft closed mbp_release (29)!
	var rest_tile := (36 if is_proud else 29) if has_closed_tile else 0
	if not bool(state.cel_seeded) and has_atlas:
		state.cel_seeded = true
		state.cel_cur = rest_tile
		state.cel_target = rest_tile
		state.cel_origin_tile = rest_tile
		state.cel_path = [rest_tile]
		state.cel_pos = 0.0

	# Emotion-coupled continuous respiratory cadence (phase-integrated => zero phase jump on emotion shifts!)
	var tgt_adr := 1.0 if (emotion in ["anxious", "worried"] or float(state.flinch_hold_t) > 0.0) else (0.55 if emotion in ["angry", "concerned"] else 0.0)
	state.adrenaline = move_toward(float(state.adrenaline), tgt_adr, (step_dt / 0.35 if tgt_adr > float(state.adrenaline) else step_dt / 2.60) if step_dt > 0.0 else 1.0)
	var b_rate := 1.18 + float(state.adrenaline) * 0.38 - (0.14 if is_proud else 0.0)
	state.breath_phase = float(state.breath_phase) + step_dt * b_rate
	var breath_ph := float(state.breath_phase) + 0.28 * sin(t_dyn * 0.39) + 0.18 * sin(t_dyn * 0.17)
	var breath := 0.76 * sin(breath_ph) + 0.12 * sin(2.0 * breath_ph) + 0.12 * sin(t_dyn * 0.31)

	var crew_intake_dy := 0.0
	var wilson_pause_dy := 0.0
	var trigger_pause_blink := false
	if speaking and has_atlas:
		state.post_settle_t = -1.0
		state.post_exhale_t = -1.0
		state.post_speech_hold_t = 0.0
		var lid := str(speech.get("line_id", "line"))
		var text := spoken_text_ref
		var dur := float(speech.get("duration", 0.0))
		var pos := float(speech.get("position", 0.0))
		var cues: Array = speech.get("cues", [])
		var words: Array = speech.get("words", [])
		var energy: Array = speech.get("energy", [])
		var sib: Array = speech.get("sib", [])
		var tilt: Array = speech.get("tilt", [])
		var pitch_arr: Array = speech.get("pitch", [])
		# Crew anticipatory shoulder breath intake (3 frames before first aligned word, 5-frame eased release; lips stay at rest!)
		if is_crew and not has_hit_now and words.size() > 0 and words[0] is Array and (words[0] as Array).size() >= 1:
			var first_t0 := float(words[0][0])
			if first_t0 >= 0.12:
				var in_start := first_t0 - ANIM_DT * 3.0
				var in_end := first_t0 + ANIM_DT * 5.0
				if pos >= in_start and pos <= in_end:
					var peak_uv := 0.0015 if actor == "commander" else (0.0022 if actor == "gunner" else (0.0013 if actor == "driver" else 0.0026))
					var w_in := _smootherstep((pos - in_start) / (ANIM_DT * 3.0)) if pos < first_t0 else _smootherstep(1.0 - (pos - first_t0) / (ANIM_DT * 5.0))
					crew_intake_dy = -peak_uv * w_in
		# Deliberate Wilson long-speech pause phrasing (strongest >=420ms word gap: calm head settle + 1 turn-taking blink)
		if not is_crew and words.size() >= 2:
			if str(state.pause_line_id) != lid:
				state.pause_line_id = lid
				state.pause_span = _find_best_pause(words)
				state.pause_blink_done = false
			var pspan: Vector2 = state.pause_span
			if pspan.x >= 0.0 and pos >= pspan.x and pos <= pspan.y:
				var p_u := clampf((pos - pspan.x) / maxf(pspan.y - pspan.x, 0.05), 0.0, 1.0)
				wilson_pause_dy = 0.0015 * sin(PI * p_u)
				if not bool(state.pause_blink_done) and pos >= pspan.x + ANIM_DT * 2.0:
					state.pause_blink_done = true
					trigger_pause_blink = true
		if dur > 0.05 and not text.is_empty():
			var lead := 0.036
			var vres := phonetics.eval_comic_visemes(lid, text, dur, pos, cues, lead, is_proud, has_closed_tile, words, energy, mood_cls, sib, tilt)
			var perf := phonetics.eval_performance(lid, text, dur, pos, cues, lead, words, energy)
			g_tgt = phonetics.eval_gesture(lid, text, dur, pos, actor, cues, 0.045, words, energy)
			desired_v = int(vres.a)
			if desired_v == 0 and has_closed_tile:
				desired_v = rest_tile
			p_brow = float(perf[12]) if perf.size() > 12 else 0.0
			var ac_now := _sample_acoustic_energy(energy, pos + 0.020)
			var ac_ahead := _sample_acoustic_energy(energy, pos + 0.050)
			ac_e = maxf(ac_now.x, ac_ahead.x) if ac_now.x >= 0.0 else -1.0
			ac_accent = maxf(ac_now.y, ac_ahead.y) if ac_now.x >= 0.0 else 0.0
			var pf0 := _sample_pitch(pitch_arr, pos + lead)
			ac_pitch = pf0.x
			ac_pitch_slope = pf0.y
			if ac_pitch > 0.65:
				p_brow = clampf(p_brow + (ac_pitch - 0.65) * 0.55, -0.60, 0.90)
			# Smooth syllable-level acoustic loudness envelope (tracks real 3-5Hz syllables, filters 20Hz noise!)
			if ac_e >= 0.0:
				var sm_tau := 0.065 if ac_e > float(state.ac_e_smooth) else 0.095
				var sm_a := (1.0 - exp(-step_dt / sm_tau)) if step_dt > 0.0 else 1.0
				state.ac_e_smooth = lerpf(float(state.ac_e_smooth), ac_e, sm_a)
			else:
				state.ac_e_smooth = clampf(float(vres.get("openness", 0.45)), 0.0, 1.0)
			var ac_sm := float(state.ac_e_smooth)

			# Calm Acoustic Voice-Activity Schmitt Trigger (closes ONLY on genuine pauses >= 200ms, NEVER mid-word!)
			if ac_e >= 0.0:
				if not bool(state.voice_open):
					if ac_e >= 0.11:
						state.voice_open = true
						state.sil_frames = 0
				else:
					if ac_e < 0.040:
						state.sil_frames = int(state.sil_frames) + 1
						if int(state.sil_frames) >= 5:
							state.voice_open = false
					else:
						state.sil_frames = 0
			else:
				state.voice_open = float(vres.get("activity", 0.0)) >= 0.18
				state.sil_frames = 0

			if not bool(state.voice_open):
				desired_v = rest_tile
			else:
				# Cohesive 1989 OVA Anime Lip-Sync Vocabulary (ZERO neutral-in-proud, ZERO rapid threshold chatter!):
				var raw_v := desired_v
				var cur_t_h := int(state.cel_target)
				if is_proud:
					# Visually verified proud smiling ladder (ZERO grotesque buck-tooth #11, ZERO neutral #24!):
					# 16 = closed warm smile (M/B/P) | 36 = soft teeth smile (EE/S/F) | 38 = mid-open smile (EH/IH)
					# 37 = open proud vowel (AA/AH) | 6/28 = clean natural rounded vowels (OH/OO/W)
					if raw_v in [1, 17, 18, 29]:
						desired_v = 16
					elif raw_v in [7, 11, 22, 28]:
						desired_v = 6 if (ac_sm >= 0.44 or (cur_t_h == 6 and ac_sm >= 0.28)) else 28
					elif raw_v in [6, 12, 26, 27, 38]:
						desired_v = 6 if (ac_sm >= 0.48 or (cur_t_h == 6 and ac_sm >= 0.30)) else 38
					elif raw_v in [5, 10, 13, 14, 16, 21, 40]:
						desired_v = 37 if (ac_sm >= 0.36 or (cur_t_h == 37 and ac_sm >= 0.22)) else 38
					elif raw_v in [2, 3, 4, 8, 9, 15, 19, 20, 23, 24, 25, 30, 31, 33, 35, 37, 39]:
						desired_v = 38 if (ac_sm >= 0.42 or (cur_t_h == 38 and ac_sm >= 0.26)) else 36
					else:
						desired_v = 36 if ac_sm < 0.22 else 38
				else:
					var soft_cel := 32 if mood_cls == "stern" else (34 if mood_cls == "alarmed" else 23)
					var mid_cel := 33 if mood_cls == "stern" else 4
					if raw_v in [1, 17, 29]:
						desired_v = 29 if has_closed_tile else soft_cel
					elif raw_v in [2, 18, 30]:
						desired_v = 2
					elif raw_v in [7, 11, 22, 28]:
						desired_v = 28 if actor == "loader" else (7 if (ac_sm >= 0.42 or (cur_t_h == 7 and ac_sm >= 0.26)) else 28)
					elif raw_v in [6, 12, 26, 27, 38]:
						desired_v = 6 if (ac_sm >= 0.44 or (cur_t_h == 6 and ac_sm >= 0.28)) else 26
					elif raw_v in [3, 8, 9, 19, 20, 25, 31, 39]:
						desired_v = 25
					elif raw_v in [5, 10, 13, 14, 21, 40]:
						desired_v = 5 if (ac_sm >= 0.68 or (cur_t_h == 5 and ac_sm >= 0.50)) else 40
					elif raw_v in [4, 15, 16, 24, 33, 35, 37]:
						desired_v = mid_cel if (ac_sm >= 0.38 or (cur_t_h == mid_cel and ac_sm >= 0.24)) else 24
					else:
						desired_v = soft_cel if ac_sm < 0.22 else 24
		else:
			state.voice_open = false
			state.sil_frames = 0
			desired_v = rest_tile
	elif has_atlas:
		state.voice_open = false
		state.sil_frames = 0
		state.low_e_timer = 0.0
		state.ac_e_smooth = move_toward(float(state.ac_e_smooth), 0.0, step_dt / 0.08 if step_dt > 0.0 else 1.0)
		if bool(state.was_speaking):
			state.post_exhale_t = 0.0
			state.post_speech_hold_t = 0.50 if not is_crew else 0.40
		desired_v = rest_tile
	var post_exhale := 0.0
	if float(state.post_exhale_t) >= 0.0:
		state.post_exhale_t = float(state.post_exhale_t) + step_dt
		var pex := float(state.post_exhale_t)
		if pex < 0.55:
			post_exhale = sin(PI * (pex / 0.55))
		else:
			state.post_exhale_t = -1.0
	state.post_speech_hold_t = maxf(0.0, float(state.post_speech_hold_t) - step_dt)

	# True 1989 OVA Anime Dialogue Lip-Sync (ON TWOS/THREES: 83-125ms crisp holds, ZERO 24fps mouth chatter, ZERO A->B->A ping-pong!):
	state.cel_lock_t = maxf(0.0, float(state.cel_lock_t) - step_dt)
	state.cel_step_t = float(state.cel_step_t) + step_dt
	state.cel_prev_age = float(state.cel_prev_age) + step_dt
	var cur_tile := int(state.cel_cur)
	var cur_target := int(state.cel_target)
	var q_tiles: Array = state.cel_queue

	var want_close := (not speaking) or (not bool(state.voice_open))
	if want_close:
		if cur_target != rest_tile:
			var close_p := _plan_anime_path(cur_tile, rest_tile, is_proud, mood_cls)
			if close_p.size() > 2:
				close_p = [int(close_p[close_p.size() / 2]), rest_tile]
			state.cel_origin_tile = cur_tile
			state.cel_queue = close_p
			q_tiles = close_p
			state.cel_target = rest_tile
			state.cel_lock_t = 0.0
	elif desired_v != cur_target and q_tiles.is_empty():
		var is_ping_pong := (desired_v == int(state.cel_prev_settled)) and float(state.cel_prev_age) < 0.20
		var can_switch := float(state.cel_lock_t) <= 0.0 and not is_ping_pong
		if can_switch:
			var new_p := _plan_anime_path(cur_tile, desired_v, is_proud, mood_cls)
			if new_p.size() > 2:
				new_p = [int(new_p[new_p.size() / 2]), desired_v]
			state.cel_origin_tile = cur_tile
			state.cel_queue = new_p
			q_tiles = new_p
			state.cel_target = desired_v

	# Classic Studio Ghibli / Patlabor anime cadence:
	# - Passing cel holds ON TWOS (83.3ms = 12fps)
	# - Settled syllable shape holds cleanly ON THREES (125ms = 8fps) -> ~5-7 readable, rock-solid shapes/sec!
	var step_need := (ANIM_DT * 2.0 - 0.002)
	if not q_tiles.is_empty() and step_dt > 0.0 and float(state.cel_step_t) >= step_need:
		state.cel_step_t = maxf(0.0, float(state.cel_step_t) - ANIM_DT * 2.0) if q_tiles.size() > 1 else 0.0
		var nxt_tile := int(q_tiles.pop_front())
		state.cel_cur = nxt_tile
		cur_tile = nxt_tile
		if q_tiles.is_empty():
			state.cel_prev_settled = int(state.cel_origin_tile)
			state.cel_prev_age = 0.0
			if nxt_tile != rest_tile:
				state.cel_lock_t = ANIM_DT * 2.8  # calm 117ms (3-frame) syllable hold -> ZERO twitching!

	# 100% PURE SINGLE HAND-DRAWN CEL PER FRAME (vis_blend = 0.0 — ZERO optical-flow sludge, ZERO crossfade ghosting!)
	var vis_a := cur_tile
	var vis_b := cur_tile
	var vis_blend := 0.0
	var openness := clampf(float(_tile_openness.get(vis_a, 0.0)), 0.0, 1.0)
	var mouth_w := clampf(float(_tile_width.get(vis_a, 0.0)), -1.0, 1.0)
	var accent_eff := clampf(maxf(float(g_tgt.accent), ac_accent * 0.45), 0.0, 1.0) if bool(state.voice_open) else 0.0
	var f0_nod_bias := 0.0
	if bool(state.voice_open) and ac_pitch > 0.05:
		if ac_pitch > 0.66:
			f0_nod_bias = -clampf((ac_pitch - 0.66) * 0.90, 0.0, 0.25)
		elif ac_pitch < 0.36 and ac_e > 0.28:
			f0_nod_bias = clampf((0.36 - ac_pitch) * 1.05, 0.0, 0.28)

	# 3. Grounded 1989 Anime Stillness + Purposeful Emphasis Nods + Solid Tank Physics (ZERO continuous balloon sway!)
	var target_x := (0.18 * sin(t_dyn * 0.95) * (0.45 + 0.55 * sin(t_dyn * 0.30))) if face_occluded else 0.0
	var target_y := 0.14 * breath * (0.35 if speaking else 0.22)

	var head_v: Vector2 = state.head.step(target_x, target_y, step_dt)
	var phrase_v: Vector2 = state.phrase.step(float(g_tgt.yaw) * 0.30, float(g_tgt.lean) * 0.30, step_dt)
	var roll_v: Vector2 = state.roll.step(float(g_tgt.roll) * 0.26, 0.0, step_dt)
	var nod_v: Vector2 = state.nod.step(float(g_tgt.nod) * 0.42, 0.0, step_dt)
	var inh_v: Vector2 = state.inhale.step(float(g_tgt.inhale) * 0.30, 0.0, step_dt)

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
		# Authentic 65-ton M1 Abrams hydraulic suspension feel:
		# - ZERO road sway when stationary/creeping (<= 2 mph)
		# - Slow, heavy, fluid low-frequency hull heave when driving (ZERO buzzing high-freq jitter!)
		# - Crisp physical jolt strictly on combat hits, damage, cannon recoil, or coax MG!
		var crisis_mul := 1.18 if emotion in ["anxious", "worried", "concerned", "angry"] else 1.0
		var motion_mul := 1.0
		var hull_dx := 0.0
		var hull_dy := 0.0
		var t_mot = speech.get("tank_motion")
		if t_mot is Dictionary and not t_mot.is_empty():
			var spd_mph := absf(float(t_mot.get("speed", 0.0)))
			var h_shift = t_mot.get("hull_shift", Vector2.ZERO)
			var h_len := (h_shift as Vector2).length() if h_shift is Vector2 else 0.0
			if spd_mph <= 2.0 and h_len < 0.03:
				motion_mul = 0.0
			else:
				var drive := clampf((spd_mph - 2.0) / 18.0, 0.0, 1.0)
				motion_mul = _smootherstep(drive) * 1.05
				if h_shift is Vector2 and h_len >= 0.03:
					var h_gate := _smootherstep(clampf((h_len - 0.03) / 0.14, 0.0, 1.0))
					hull_dx = clampf(h_shift.x * 0.0040 * h_gate, -0.0030, 0.0030)
					hull_dy = clampf(h_shift.y * 0.0026 * h_gate, -0.0038, 0.0038)

		# Slow, weighted low-frequency suspension heave (0.85..2.05 rad/s — smooth & fluid, NEVER twitchy!)
		var road_x := (0.68 * sin(t_dyn * 0.92) + 0.32 * sin(t_dyn * 1.78 + 1.2)) * motion_mul
		var road_y := (0.70 * sin(t_dyn * 1.18 + 0.7) + 0.30 * sin(t_dyn * 2.05 + 2.1)) * motion_mul

		# Physical hit/damage jostling + 120mm cannon recoil + coax MG vibration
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
				# Single weighty damped directional recoil jolt + smooth hydraulic settle (ZERO cosine shake seizure!)
				jostle_active = true
				var h_rise := sin(clampf(age / 0.08, 0.0, 1.0) * PI * 0.5)
				var h_env := h_rise * exp(-maxf(0.0, age - 0.08) * 6.0) * strg
				jostle_dx = h_env * 0.0085 * dir_s
				jostle_dy = h_env * 0.0075
				rec_x += h_env * 1.4 * dir_s
				rec_y += h_env * 1.2
				rec_roll += h_env * 0.014 * dir_s
				flash_boost = maxf(flash_boost, exp(-age * 12.0) * 0.28 * strg)
			elif kind == "damage" and age >= 0.0 and age < 0.52:
				jostle_active = true
				var d_rise := sin(clampf(age / 0.09, 0.0, 1.0) * PI * 0.5)
				var d_env := d_rise * exp(-maxf(0.0, age - 0.09) * 6.2) * strg
				jostle_dx = d_env * 0.0068 * dir_s
				jostle_dy = d_env * 0.0060
				rec_x += d_env * 1.1 * dir_s
				rec_y += d_env * 0.9
				rec_roll += d_env * 0.011 * dir_s
			elif kind == "cannon" and age >= 0.0 and age < 0.38:
				jostle_active = true
				var k_rise := sin(clampf(age / 0.07, 0.0, 1.0) * PI * 0.5)
				var k_env := k_rise * exp(-maxf(0.0, age - 0.07) * 7.8) * strg
				jostle_dy = k_env * 0.0055
				rec_y += k_env * 1.0
				rec_x += k_env * 0.5 * dir_s
				rec_roll += k_env * 0.008 * dir_s
				flash_boost = maxf(flash_boost, exp(-age * 14.0) * 0.22 * strg)
			elif kind == "mg" and age >= 0.0 and age < 0.22:
				var m_env := exp(-age * 10.0) * strg
				rec_x += m_env * 0.35 * dir_s
				rec_y += m_env * 0.35

		var jud_v: Vector2 = state.judder.step(rec_x, rec_y, step_dt)
		var char_nod_mul := 1.12 if actor == "gunner" else (1.08 if actor == "loader" else (0.88 if actor == "driver" else 0.94))
		var char_inh_mul := 1.15 if actor == "loader" else (0.90 if actor == "driver" else 1.0)
		var max_xy := 0.015 if jostle_active else 0.0068
		var max_roll := 0.022 if jostle_active else 0.0110

		rig_dx = clampf((road_x * 0.0007 + jud_v.x * 0.0006) * crisis_mul + hull_dx * 0.30 + jostle_dx * 0.58 + phrase_v.x * 0.0014 + head_v.x * 0.0007, -max_xy, max_xy)
		rig_dy = clampf((road_y * 0.0009 + jud_v.y * 0.0008) * crisis_mul + hull_dy * 0.30 + jostle_dy * 0.58 + nod_v.x * 0.0034 * char_nod_mul + phrase_v.y * 0.0010 - inh_v.x * 0.0010 * char_inh_mul + head_v.y * 0.0007 + crew_intake_dy, -max_xy, max_xy)
		rig_roll = clampf((0.0018 * sin(t_dyn * 1.05 + 0.4) + jud_v.x * 0.0009) * crisis_mul * motion_mul + roll_v.x * 0.0055 + phrase_v.x * 0.0018 + rec_roll * 0.52, -max_roll, max_roll)
		lean_scale = clampf(1.0 + maxf(0.0, phrase_v.y) * 0.004 + breath * 0.0010, 0.998, 1.006)
		para_x = 0.0
		para_y = 0.0
		rig_piv_y = 0.96
	else:
		# Col. Wilson in HQ office: solid 1989 anime cel over painted HQ background (ZERO neck-splitting rubber distortion!)
		# Whole head+shoulders stay one crisp rigid cel pinned cleanly to the desk blotter, holding dignified stillness
		# punctuated by slow breathing and clean purposeful emphasis nods on stressed words.
		split_head = false
		var w_scale := 0.45 if face_occluded else 1.0
		if speaking and not bool(state.was_speaking):
			state.w_inhale_t = 0.0
		var inhale_lift := 0.0
		if float(state.w_inhale_t) >= 0.0:
			state.w_inhale_t = float(state.w_inhale_t) + step_dt
			var it := float(state.w_inhale_t)
			if it < 0.28:
				inhale_lift = sin(PI * (it / 0.28)) * 0.45
			else:
				state.w_inhale_t = -1.0

		if bool(speech.get("pose_changed", false)):
			state.w_settle.y = -0.0014
			state.w_settle.x = 0.0016 * (1.0 if fmod(seed_v, 0.26) < 0.13 else -1.0)
			state.w_settle.seeded = true
		var settle_v: Vector2 = state.w_settle.step(0.0, 0.0, step_dt)

		var w_breath := sin(float(state.breath_phase) * 0.78 + 0.4)
		torso_breath_y = 0.0
		var tgt_rep_lean := 1.0 if (speaking and emotion in ["angry", "stern", "frustrated"]) else 0.0
		state.reprimand_lean = move_toward(float(state.reprimand_lean), tgt_rep_lean, (step_dt / 1.40 if tgt_rep_lean > float(state.reprimand_lean) else step_dt / 1.10) if step_dt > 0.0 else 1.0)
		var w_idle_x := (0.42 * sin(t_dyn * 0.95) * (0.45 + 0.55 * sin(t_dyn * 0.30))) if face_occluded else 0.0
		var pre_a := 1.0 - exp(-step_dt / 0.42) if step_dt > 0.0 else 1.0
		var raw_sway := Vector2(w_idle_x * 0.35 + float(g_tgt.yaw) * 0.14, w_breath * 0.24 + float(g_tgt.lean) * 0.12)
		var raw_nod := float(g_tgt.nod) * 0.38 - inhale_lift * 0.18 + post_exhale * 0.08
		var raw_roll := float(g_tgt.roll) * 0.16
		var raw_lean := clampf(float(g_tgt.lean) * 0.20 + float(state.reprimand_lean) * 0.25, -0.05, 0.45)
		state.w_pre_sway = (state.w_pre_sway as Vector2).lerp(raw_sway, pre_a)
		state.w_pre_nod = lerpf(float(state.w_pre_nod), raw_nod, pre_a)
		state.w_pre_roll = lerpf(float(state.w_pre_roll), raw_roll, pre_a)
		state.w_pre_lean = lerpf(float(state.w_pre_lean), raw_lean, pre_a)

		var w_sway_v: Vector2 = state.w_sway.step((state.w_pre_sway as Vector2).x, (state.w_pre_sway as Vector2).y, step_dt)
		var w_nod_v: Vector2 = state.w_nod.step(float(state.w_pre_nod), 0.0, step_dt)
		var w_roll_v: Vector2 = state.w_roll.step(float(state.w_pre_roll), 0.0, step_dt)
		var w_lean_v: Vector2 = state.w_lean.step(float(state.w_pre_lean), 0.0, step_dt)

		if bool(speech.get("fp_sigh", false)) or (cur_pose_id == 2 and bool(speech.get("pose_changed", false)) and not fp_transition):
			state.w_fp_sigh_t = 0.0
		var fp_sigh_dy := 0.0
		if float(state.w_fp_sigh_t) >= 0.0:
			state.w_fp_sigh_t = float(state.w_fp_sigh_t) + step_dt
			var st_s := float(state.w_fp_sigh_t)
			if st_s < 0.65:
				fp_sigh_dy = 0.0025 * _smootherstep(st_s / 0.32) if st_s < 0.32 else 0.0025 * (1.0 - 0.35 * _smootherstep((st_s - 0.32) / 0.33))
			elif st_s < 1.35:
				fp_sigh_dy = 0.0025 * 0.65 * (1.0 - _smootherstep((st_s - 0.65) / 0.70))
			else:
				state.w_fp_sigh_t = -1.0

		rig_dx = clampf(w_sway_v.x * 0.0018 * w_scale, -0.0022, 0.0022)
		rig_dy = clampf((w_sway_v.y * 0.0014 + w_nod_v.x * 0.0024 + settle_v.y * 0.55) * w_scale + wilson_pause_dy + fp_sigh_dy, -0.0036, 0.0038)
		rig_roll = clampf((w_roll_v.x * 0.0040 + settle_v.x * 0.45) * w_scale, -0.0050, 0.0050)
		lean_scale = clampf(1.0 + w_lean_v.x * 0.0055 * w_scale, 0.999, 1.006)
		para_x = 0.0
		para_y = 0.0
		rig_piv_y = 0.96
	state.was_speaking = speaking

	# 4. Crisp Steady Anime Eye Contact (locked on viewer during speech, occasional clean 2-frame glance on pauses!)
	var reflective := emotion in ["thinking", "concerned", "worried", "sad"]
	var gaze_rate := 0.07
	var gaze_x_mul := 0.36
	if is_crew:
		if actor == "gunner":
			gaze_rate = 0.11; gaze_x_mul = 0.48
		elif actor == "driver":
			gaze_rate = 0.08; gaze_x_mul = 0.24
		elif actor == "loader":
			gaze_rate = 0.10; gaze_x_mul = 0.44
		else:
			gaze_rate = 0.08; gaze_x_mul = 0.34
	var t_gaze := t_dyn * gaze_rate + 0.06 * sin(t_dyn * 0.08 + seed_v)
	var bucket := int(floorf(t_gaze))
	var frac := t_gaze - float(bucket)
	var sacc_dur := 0.084
	var sacc_t := _smootherstep(frac / sacc_dur)
	var p0_g := _fix_point(bucket - 1, seed_v, speaking, reflective)
	var p1_g := _fix_point(bucket, seed_v, speaking, reflective)
	var gx := lerpf(p0_g.x, p1_g.x, sacc_t) * gaze_x_mul
	var gy := lerpf(p0_g.y, p1_g.y, sacc_t) * 0.42
	var post_hold_pull := clampf(float(state.post_speech_hold_t) / 0.28, 0.0, 1.0) * 0.94
	var speech_hold_pull := 0.92 if speaking else 0.0
	var contact_pull := clampf(maxf(speech_hold_pull, post_hold_pull), 0.0, 0.95)
	var eye_scale := 0.72 if is_crew else 0.65
	# Keep eye contact rock-steady on intercom crew and on non-neutral expression plates (ZERO mismatched eye-plate swaps!)
	var gaze_allowed := (not is_crew) and (active_expr_slot == "" or active_expr_slot == "stern") and not speaking
	var gx_eff := clampf((gx * (1.0 - contact_pull)) * eye_scale, -0.55, 0.55) if gaze_allowed else 0.0
	var gy_eff := clampf((gy * (1.0 - contact_pull)) * eye_scale, -0.40, 0.40) if gaze_allowed else 0.0

	# Ultra-calm phrase-level upper-face acting (long holds + smooth 3-stage glides, ZERO brow twitching!)
	var emo_brow := 0.12 if is_proud else (-0.18 if emotion in ["angry", "stern", "frustrated"] else (0.10 if emotion in ["anxious", "worried"] else 0.0))
	var brow_target := clampf(p_brow * 0.42 + emo_brow * (0.40 if speaking else 0.15), -0.55, 0.55)
	var brow_v: Vector2 = state.brow.step(brow_target, 0.0, step_dt)
	var brow_enabled := (not is_opaque_glasses) and (not face_occluded)

	var has_skeptical := bool(entry.get("has_skeptical_tile", false))
	var flinch_blink := 0.0
	var c_imp_fx = speech.get("combat_impulse")
	if is_crew and c_imp_fx is Dictionary and not c_imp_fx.is_empty():
		var fx_kind := str(c_imp_fx.get("kind", ""))
		var fx_age := float(c_imp_fx.get("age", 99.0))
		if fx_kind == "hit" and fx_age >= 0.01 and fx_age < 0.26:
			# Smooth natural physiological startle blink (65ms close -> 45ms hold -> 140ms open, ZERO strobe!)
			if fx_age < 0.075:
				flinch_blink = _smootherstep((fx_age - 0.01) / 0.065)
			elif fx_age < 0.120:
				flinch_blink = 1.0
			else:
				flinch_blink = _smootherstep(1.0 - (fx_age - 0.120) / 0.140)
			state.flinch_hold_t = 0.42
	state.flinch_hold_t = maxf(0.0, float(state.flinch_hold_t) - step_dt)

	state.act_hold_t = float(state.act_hold_t) + step_dt
	state.act_cool_t = maxf(0.0, float(state.act_cool_t) - step_dt)
	var cur_mode := int(state.act_mode)
	var min_mode_hold := 1.60 if is_crew else 2.00
	var low_txt := spoken_text_ref.to_lower()
	var is_sarcastic := has_skeptical and (("?" in spoken_text_ref) or ("idiot" in low_txt) or ("ruin" in low_txt) or ("trying" in low_txt) or ("not bad" in low_txt) or ("suppose" in low_txt))
	# NEVER overlay neutral-plate brow_up/glare/squint/skeptical tiles onto an incompatible alarmed/proud/stern expression plate!
	# Each locked expression plate (alarmed, proud, stern) ALREADY has its exact hand-painted eyebrows & eyes!
	var upper_plate_compat := (active_expr_slot == "")
	if not speaking or not has_acting_tiles or not upper_plate_compat:
		if cur_mode != 0:
			state.act_mode = 0
			state.act_hold_t = 0.0
			state.act_cool_t = 1.40
	elif float(state.act_hold_t) >= min_mode_hold:
		var want_mode := 0
		if is_sarcastic and float(state.act_cool_t) <= 0.0:
			want_mode = 4
		elif has_glare_tile and emotion in ["angry", "stern", "frustrated"] and (p_brow < -0.14 or float(state.ac_e_smooth) > 0.48):
			want_mode = 3
		elif has_blink and is_proud and float(state.ac_e_smooth) > 0.42:
			want_mode = 2
		elif float(state.act_cool_t) <= 0.0 and (p_brow > 0.34 or (emotion in ["anxious", "worried", "excited"] and accent_eff > 0.72)):
			want_mode = 1
		if want_mode != cur_mode:
			if cur_mode in [1, 4]:
				state.act_cool_t = 2.40
			state.act_mode = want_mode
			state.act_hold_t = 0.0

	var active_mode := int(state.act_mode) if upper_plate_compat else 0
	# Smooth 8-stage hand-inked NB3 upper-face glide ONLY when compatible with the active expression plate (ZERO brow teleporting!)
	var rise_r := step_dt / 0.33 if step_dt > 0.0 else 1.0
	var fall_r := step_dt / 0.38 if step_dt > 0.0 else 1.0
	state.brow_up_w = move_toward(float(state.brow_up_w), 1.0 if active_mode == 1 else 0.0, rise_r if active_mode == 1 else fall_r)
	var want_sq := 1.0 if (active_mode == 2) else 0.0
	var want_gl := 1.0 if (active_mode == 3) else 0.0
	state.squint_w = move_toward(float(state.squint_w), want_sq, rise_r if want_sq > 0.5 else fall_r)
	state.glare_w = move_toward(float(state.glare_w), want_gl, rise_r if want_gl > 0.5 else fall_r)
	state.skeptical_w = move_toward(float(state.skeptical_w), 1.0 if active_mode == 4 else 0.0, rise_r if active_mode == 4 else fall_r)
	var want_grit := 1.0 if (has_cheek_grit and upper_plate_compat and (float(state.flinch_hold_t) > 0.0 or (bool(state.voice_open) and (emotion in ["stern", "angry", "anxious", "firm"] and float(state.ac_e_smooth) > 0.52)))) else 0.0
	state.cheek_grit_w = move_toward(float(state.cheek_grit_w), want_grit, rise_r if want_grit > 0.5 else fall_r)

	# Smooth non-warping chin-AO metadata (strictly subtle <= 1.5% under-chin shadow)
	var tgt_jaw := clampf((openness - 0.38) / 0.62, 0.0, 1.0) if bool(state.voice_open) else 0.0
	var tgt_cheek := (clampf(openness * 1.15, 0.0, 1.0) if bool(state.voice_open) else 0.30) if is_proud else 0.0
	var lip_raw = entry.get("lip")
	var lip_dict: Dictionary = lip_raw if lip_raw is Dictionary else {}
	var has_moust := bool(lip_dict.get("has_moustache", false))
	var tgt_moust := 0.0
	if has_moust:
		if bool(state.voice_open):
			var grit_b := 0.42 if (vis_a == 20 or float(state.cheek_grit_w) > 0.4) else 0.0
			var proud_b := 0.36 if is_proud else 0.0
			var round_comp := -0.58 * maxf(0.0, -mouth_w)
			tgt_moust = clampf(openness * 0.65 + grit_b + proud_b + round_comp, -0.75, 1.0)
		elif is_proud:
			tgt_moust = 0.28
	state.jaw_drop = move_toward(float(state.jaw_drop), tgt_jaw, (step_dt / 0.08 if tgt_jaw > float(state.jaw_drop) else step_dt / 0.12) if step_dt > 0.0 else 1.0)
	state.cheek_lift = move_toward(float(state.cheek_lift), tgt_cheek, (step_dt / 0.14 if tgt_cheek > float(state.cheek_lift) else step_dt / 0.20) if step_dt > 0.0 else 1.0)
	state.moust_lift = move_toward(float(state.moust_lift), tgt_moust, (step_dt / 0.08 if absf(tgt_moust) > absf(float(state.moust_lift)) else step_dt / 0.12) if step_dt > 0.0 else 1.0)
	state.mouth_w_smooth = move_toward(float(state.mouth_w_smooth), mouth_w, step_dt / 0.08 if step_dt > 0.0 else 1.0)
	var tgt_wry := (0.75 * float(state.skeptical_w)) if not is_crew else (0.45 if (actor == "commander" and is_proud and speaking) else 0.0)
	state.wry_asym = move_toward(float(state.wry_asym), tgt_wry, step_dt / 0.20 if step_dt > 0.0 else 1.0)

	# Clean physiological blinks + deliberate pause / turn-taking punctuation blinks (ZERO double-blink chatter!)
	var end_turn_blink := (prev_speaking and not speaking) or trigger_pause_blink
	if has_blink and not is_opaque_glasses and not face_occluded and end_turn_blink and float(state.blink_t) < 0.0 and (float(state.t) - float(state.last_blink_t)) >= 2.5:
		state.blink_t = 0.0
		state.blink_curve = [0.105, 0.084, 0.145]
		state.blink_amp = 1.0
		state.last_blink_t = float(state.t)
		state.next_blink = 4.2
	var suppress_blink := speaking and (accent_eff > 0.52 or openness > 0.65)
	var blink_w := _step_blink(state, step_dt, speaking, emotion, float(g_tgt.inhale), is_crew, suppress_blink) if has_blink else 0.0
	if has_blink:
		blink_w = maxf(blink_w, flinch_blink)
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

	# Pure 24fps Hand-Inked NB3 Wilson Right-Arm + Left-Arm Cel State Machine (5-7f ease-in/out pose transitions + vocal beats!)
	var arm_tile := 0
	var arm_tile_b := 0
	var arm_blend_t := 0.0
	var larm_tile := 0
	var arm_enabled := false
	var arm_rect_v := Vector4(74.0, 30.0, 78.0, 138.0)
	var arm_grid_v := Vector2(9.0, 4.0)
	var larm_rect_v := Vector4(168.0, 118.0, 62.0, 50.0)
	var larm_grid_v := Vector2(4.0, 1.0)
	if not is_crew and face_occluded:
		# Explicitly clear arm overlays whenever facepalm or face-occluded cel is active (zero stale arm artifacts!)
		state.arm_queue = []
		state.arm_tile = 0
		state.arm_step_t = 0.0
		mat.set_shader_parameter("u_v_arm_meta", Vector4.ZERO)
		mat.set_shader_parameter("u_v_arm_blend", Vector4.ZERO)
		mat.set_shader_parameter("u_v_larm_meta", Vector4.ZERO)
	elif not is_crew and not face_occluded:
		var kparts := key.split(":")
		var w_style := kparts[1] if kparts.size() >= 2 else "classic"
		var pose_idx := int(kparts[2]) if kparts.size() >= 3 else int(entry.get("pose", 0))
		var arm_m: Dictionary = wilson_arm_meta.get(w_style, {})
		if not arm_m.is_empty():
			arm_enabled = true
			var or_arr = arm_m.get("office_rect", [74.0, 30.0, 78.0, 138.0])
			if or_arr is Array and or_arr.size() >= 4:
				arm_rect_v = Vector4(float(or_arr[0]), float(or_arr[1]), float(or_arr[2]), float(or_arr[3]))
			var gr_arr = arm_m.get("grid", [9, 4])
			if gr_arr is Array and gr_arr.size() >= 2:
				arm_grid_v = Vector2(float(gr_arr[0]), float(gr_arr[1]))
			var lor_arr = arm_m.get("left_office_rect", [168.0, 118.0, 62.0, 50.0])
			if lor_arr is Array and lor_arr.size() >= 4:
				larm_rect_v = Vector4(float(lor_arr[0]), float(lor_arr[1]), float(lor_arr[2]), float(lor_arr[3]))
			var lgr_arr = arm_m.get("left_grid", [4, 1])
			if lgr_arr is Array and lgr_arr.size() >= 2:
				larm_grid_v = Vector2(float(lgr_arr[0]), float(lgr_arr[1]))

			var prev_pose := int(speech.get("prev_pose", -1))
			var arm_just_seeded := false
			if bool(speech.get("pose_changed", false)) and prev_pose >= 0 and prev_pose != pose_idx:
				var tr_key := "%d-%d" % [prev_pose, pose_idx]
				var tr_map: Dictionary = arm_m.get("transitions", {})
				if tr_map.has(tr_key) and tr_map[tr_key] is Array:
					var q_new: Array = []
					for tid_v in tr_map[tr_key]:
						q_new.append(int(tid_v))
					q_new.append(0) # settle squarely on target pose's canonical hand
					# Seamless mid-arc reversal: if interrupted mid-transition and the displayed tile is in q_new, resume from it!
					var cur_disp := int(state.arm_tile)
					if cur_disp > 0:
						var hit_idx := q_new.find(cur_disp)
						if hit_idx > 0:
							q_new = q_new.slice(hit_idx)
					state.arm_queue = q_new
					state.arm_q_total = q_new.size()
					state.arm_tile = int(q_new[0])
					state.arm_step_t = 0.0
					state.arm_hold_t = 0.0
					state.arm_beat_cd = 0.75
					arm_just_seeded = true
				else:
					state.arm_queue = []
					state.arm_tile = 0
					state.arm_step_t = 0.0
			var aq: Array = state.arm_queue
			if not aq.is_empty():
				if not arm_just_seeded:
					state.arm_step_t = float(state.arm_step_t) + step_dt
				# Weighty, dignified 1989 anime arm arcs ON TWOS (83.3ms/cel = ~0.50s total, ZERO snappy 250ms whip!)
				var dur_cel := ANIM_DT * 2.0
				while float(state.arm_step_t) >= dur_cel - 0.002 and not aq.is_empty():
					state.arm_step_t = maxf(0.0, float(state.arm_step_t) - dur_cel)
					aq.pop_front()
				state.arm_tile = int(aq[0]) if not aq.is_empty() else 0
			else:
				state.arm_hold_t = float(state.arm_hold_t) + step_dt
				state.arm_beat_cd = maxf(0.0, float(state.arm_beat_cd) - step_dt)
				var cyc_map: Dictionary = arm_m.get("speaking_cycles", {})
				var cyc_raw = cyc_map.get(str(pose_idx), [])
				var cyc_arr: Array = cyc_raw if cyc_raw is Array else []
				if speaking and bool(state.voice_open) and cyc_arr.size() >= 2:
					var cur_at := int(state.arm_tile)
					var stress_hit := float(state.ac_e_smooth) > 0.34 or accent_eff > 0.48
					if cur_at == 0:
						if stress_hit and float(state.arm_beat_cd) <= 0.0:
							var nidx: int = (int(state.arm_cycle_idx) + 1) % cyc_arr.size()
							if int(cyc_arr[nidx]) == 0:
								nidx = (nidx + 1) % cyc_arr.size()
							state.arm_cycle_idx = nidx
							state.arm_tile = int(cyc_arr[nidx])
							state.arm_hold_t = 0.0
					else:
						# Dignified, weighty senior-officer gesture hold (0.85..1.10s) before settling calmly back
						var hold_lim := 0.85 if pose_idx == 1 else 1.05
						if float(state.arm_hold_t) >= hold_lim:
							var nidx2: int = (int(state.arm_cycle_idx) + 1) % cyc_arr.size()
							state.arm_cycle_idx = nidx2
							state.arm_tile = int(cyc_arr[nidx2])
							state.arm_hold_t = 0.0
							if int(state.arm_tile) == 0:
								state.arm_beat_cd = 1.95 if pose_idx == 1 else 2.40
				else:
					if int(state.arm_tile) != 0 and float(state.arm_hold_t) >= 0.24:
						state.arm_tile = 0
						state.arm_hold_t = 0.0
						state.arm_beat_cd = 0.85

			# Keep left hand calmly anchored on the desk blotter (zero competing fidgeting or left-sleeve seam)
			state.larm_tile = 0

			arm_tile = int(state.arm_tile)
			larm_tile = int(state.larm_tile)
			mat.set_shader_parameter("vance_arm_atlas", _ensure_wilson_arm_atlas(w_style))
			mat.set_shader_parameter("u_v_arm_rect", arm_rect_v)
			mat.set_shader_parameter("u_v_arm_meta", Vector4(float(arm_tile), arm_grid_v.x, arm_grid_v.y, 1.0))
			mat.set_shader_parameter("u_v_arm_blend", Vector4(float(arm_tile_b), arm_blend_t, 0.0, 0.0))
			mat.set_shader_parameter("u_v_larm_rect", larm_rect_v)
			mat.set_shader_parameter("u_v_larm_meta", Vector4(float(larm_tile), arm_grid_v.x, arm_grid_v.y, 1.0))
		else:
			mat.set_shader_parameter("u_v_arm_meta", Vector4(0.0, 10.0, 4.0, 0.0))
			mat.set_shader_parameter("u_v_arm_blend", Vector4.ZERO)
			mat.set_shader_parameter("u_v_larm_meta", Vector4(0.0, 10.0, 4.0, 0.0))

	# Expression-matched subtle, natural upper-face micro-acting, blinks, & gentle eye glances (v22)!
	# Every active expression plate (proud, alarmed, stern) gets smooth, organic, vocal-coupled micro-movement
	# through its own plate-matched 4-stage hand-inked cels (NEVER frozen, NEVER bug-eyed, NEVER abrupt!).
	var use_al_blink := is_crew and active_expr_slot == "alarmed" and bool(entry.get("has_alarmed_blink_tiles", false))
	var use_pr_blink := false  # Wilson's 8-stage lens-masked 200..207 blink is crisp & closes fully across proud/stern/neutral!
	var use_st_brow := is_crew and active_expr_slot == "stern" and bool(entry.get("has_stern_brow_tiles", false))
	var al_blink_w := blink_w if use_al_blink else 0.0
	var pr_blink_w := blink_w if use_pr_blink else 0.0
	var neutral_blink_w := 0.0 if (use_al_blink or use_pr_blink) else blink_w

	# Rock-solid 1989 anime upper-face composure (ZERO syllable brow/eye/glasses chattering!):
	# - Alarmed clear-eyed crew (Gunner & Loader): lock cleanly on heroic focused stage #169 from Frame 0 (zero switches!)
	# - Proud / Stern / Sunglasses / Col. Wilson: stay 100% locked on pristine hand-painted expression plate (only smooth blinks!)
	var sub_mode := 0.0
	var tgt_sub_brow := 0.0
	if is_crew and active_expr_slot == "alarmed" and bool(entry.get("has_alarmed_focus_tiles", false)):
		sub_mode = 2.0
		tgt_sub_brow = 0.40  # locks squarely onto #169 (calm heroic tactical focus, ZERO switching!)
	state.subtle_brow_w = tgt_sub_brow
	state.subtle_crinkle_w = 0.0
	state.subtle_gaze_x = 0.0
	state.stern_brow_w = 0.0
	mat.set_shader_parameter("u_comic_expr_upper", Vector4(al_blink_w, 0.0, 0.0, pr_blink_w))
	mat.set_shader_parameter("u_comic_subtle_upper", Vector4(sub_mode, float(state.subtle_brow_w), 0.0, 0.0))
	mat.set_shader_parameter("u_v_action_mix", 0.0)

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
	mat.set_shader_parameter("u_comic_eye_state", Vector4(gx_eff, gy_eff, neutral_blink_w, catch_gain))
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
	var moust_y := float(lip_dict.get("cy", float(mr[1]) + float(mr[3]) * 0.45)) - float(lip_dict.get("w_half", 0.08)) * 0.42
	var moust_rx := maxf(0.03, float(lip_dict.get("w_half", 0.08)) * 1.10)
	mat.set_shader_parameter("u_comic_moust", Vector4(float(state.moust_lift), 1.0 if has_moust else 0.0, moust_y, moust_rx))
	mat.set_shader_parameter("u_comic_cheek", Vector4(float(state.mouth_w_smooth), openness, float(state.wry_asym), float(state.jaw_drop)))
	mat.set_shader_parameter("u_comic_tint", mood_tint)

	mat.set_shader_parameter("u_v3d_eye_l", Vector4(el[0], el[1], el[2], el[3]))
	mat.set_shader_parameter("u_v3d_eye_r", Vector4(er_e[0], er_e[1], er_e[2], er_e[3]))
	if glasses is Dictionary and not face_occluded:
		var gl_l: Array = glasses.l
		var gl_r: Array = glasses.r
		mat.set_shader_parameter("u_v8_glass_l", Vector4(gl_l[0], gl_l[1], gl_l[2], gl_l[3]))
		mat.set_shader_parameter("u_v8_glass_r", Vector4(gl_r[0], gl_r[1], gl_r[2], gl_r[3]))
		mat.set_shader_parameter("u_v8_glass_meta", Vector4(float(glasses.get("p", 2.8)), float(glasses.get("roll", 0.0)), 1.0, 1.0 if is_opaque_glasses else 0.0))
	else:
		mat.set_shader_parameter("u_v8_glass_meta", Vector4(2.8, 0.0, 0.0, 0.0))

	var res := {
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
		"arm_tile": arm_tile,
	}
	state.last_result = res
	return res
