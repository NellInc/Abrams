extends RefCounted
class_name PCVanceEngine
## VANCE living portraits: the tank crew in their popup and Colonel Wilson behind his desk.
##
## Twenty-four times a second the portrait shows a face painted in one mood (the plate), with a drawing of its lower half,
## from the cheeks to the chin, and one of its upper half, the brows, eyes and cheekbones. Nothing is warped or cross-faded.
##   pc_vance_sheet.gd   chooses every mouth drawing of a line before it plays
##   pc_vance_acting.gd  decides where in the line the head, the brow and the lids act
##   this file           loads the art, picks the plate, keeps time, and adds breath, hull motion and hits
##   pc_vance_page.gd    has the page decode the pictures in a browser, which has no thread to spare
##   pc_vance_portrait.gdshaderinc  lays the drawings on the plate
##   tools/build_pc_vance_faces.py  painted the drawings: one sheet for each face in each mood, listed in faces.json

const PhoneticsScript = preload("res://scripts/pc_vance_phonetics.gd")
const SheetScript = preload("res://scripts/pc_vance_sheet.gd")
const ActingScript = preload("res://scripts/pc_vance_acting.gd")
const PageScript = preload("res://scripts/pc_vance_page.gd")

const ANIM_DT := 1.0 / SheetScript.FPS
const MAX_CACHED := {"modern": 6, "legacy": 4}   # portraits kept loaded
const MAX_SHEETS := 10       # and sheets of drawings, about 20 MB each for a crewman and 30 for Wilson
const AS_IS := -1            # a picture that holds data keeps its own format

const CUT_OFF := 2           # frames the mouth takes to close when a recording stops in the middle of a word

## A blink, one drawing a frame. The plate changes on the second shut one.
const BLINK := ["half", "shut", "shut", "half"]
const BLINK_SHUT := [0.5, 1.0, 1.0, 0.5]
const LIDS_SWAP := 2
const PASS := 2              # frames a lighter drawing stays on the way to a strong look or to a grin
const LINGER := 1.2          # seconds a smile stays when the talking is over

## In the modern set Wilson wears one face in every pose, the first pose's, laid on the body of the pose he is in. His head is
## the same painting throughout, but most of the other poses have glowing lip corners, an open mouth painted in, or no smile
## at all. Scale x, y and offset x, y from the pose's picture to the first one, measured on his brows, glasses, nose and ears.
const HEADS := {
	"wilson:classic:0": Vector4(1.0, 1.0, 0.0, 0.0), "wilson:classic:1": Vector4(0.99954, 1.00111, 0.00055, 0.05897),
	"wilson:classic:3": Vector4(0.99307, 1.01232, 0.00014, 0.04159), "wilson:classic:4": Vector4(1.05979, 1.02015, -0.03235, 0.06007),
	"wilson:classic:5": Vector4(1.08989, 1.0066, -0.04511, 0.0621),
	"wilson:ega:0": Vector4(1.0, 1.0, 0.0, 0.0), "wilson:ega:1": Vector4(1.00046, 0.99919, 7e-05, 0.06003),
	"wilson:ega:3": Vector4(0.99329, 1.00941, -0.00053, 0.04552), "wilson:ega:4": Vector4(1.05512, 1.01585, -0.03029, 0.06162),
	"wilson:ega:5": Vector4(1.09117, 1.0026, -0.04898, 0.06477),
}

## A spot painted wrong on a plate: where it lies, then the skin at its top left, top right, bottom left and bottom right.
## Whatever is lighter than hair there takes on that skin as the picture loads.
const MENDS := {   # pale hairs and a spark under the end of the smiling commander's moustache
	"modern crew:commander proud": [Rect2i(486, 766, 62, 52), Color8(196, 117, 72), Color8(190, 103, 56), Color8(212, 132, 88), Color8(206, 108, 55)],
}

## The inked moods came out with bits of the neutral nose on top of their own, so a second line ran round the nostrils. Each
## of these men keeps his whole neutral nose in every mood: its centre and size, with the shadow under it.
const NOSES := {
	"legacy crew:commander": Vector4(0.526, 0.533, 0.112, 0.073), "legacy crew:gunner": Vector4(0.616, 0.447, 0.120, 0.112),
	"legacy crew:driver": Vector4(0.648, 0.536, 0.120, 0.083), "legacy crew:loader": Vector4(0.354, 0.447, 0.120, 0.113),
}
## On his mood plates the glasses, headset and microphone were painted a little elsewhere. Along those edges he stays neutral.
const STRAY_EDGES := ["legacy crew:driver"]

const CUE_FIELDS := ["text", "duration", "energy", "emotion", "expr_slot", "speaker", "role"]   # used from the timing table
const STATIONS := ["commander", "gunner", "driver", "loader"]   # by speaker number

## What a blow does to a man in the tank: seconds to its peak, decay, sideways, down, roll, flash, seconds until it is over.
const BLOWS := {
	"hit": [0.08, 6.0, 0.0080, 0.0075, 0.0120, 0.28, 0.58],
	"damage": [0.09, 6.2, 0.0055, 0.0050, 0.0085, 0.0, 0.52],
	"cannon": [0.07, 7.8, 0.0022, 0.0050, 0.0060, 0.22, 0.38],
	"mg": [0.04, 10.0, 0.0008, 0.0012, 0.0, 0.0, 0.22],
}

var loaded := false
var catalog: Dictionary = {}
var speech_timings: Dictionary = {}  # cue -> CUE_FIELDS. Shared by every engine, like the next two
var line_phones: Dictionary = {}     # cue -> {"wav", "phones"}: phones aligned to the recording (data/pc_vance_phones.json)
var line_notes: Dictionary = {}      # line -> the director's notes (data/pc_vance_direction.json)
var pbr_textures: Dictionary = {}
var faces: Dictionary = {}           # portrait|mood -> its entry in faces.json
var sheets: Dictionary = {}          # portrait|mood -> its drawings, the last one shown at the end
var expr_textures: Dictionary = {}
var bg_textures: Dictionary = {}
var neutral_faces: Dictionary = {}   # the first pose's neutral picture for each Wilson, from the desk scene
var wilson_arm_meta: Dictionary = {}
var wilson_arm_atlases: Dictionary = {}
var wilson_fp_textures: Dictionary = {}
var fallback_atlas: Texture2D
var phonetics = PhoneticsScript.new()

var _pack := "legacy"                # or "modern": which of the two sets of drawings this engine holds
var _states: Dictionary = {}
var _base_dir := ""
var _available_keys: Dictionary = {}
var _loaded_order: Array[String] = []
var _lazy_lru := false
var threads := not OS.has_feature("nothreads")   # false in a browser build
var _work: Dictionary = {}           # the set of pictures prepare() is loading: id, task, files still to decode here, images, textures
var _prepared: Dictionary = {}       # ids prepare() has dealt with
static var _tables: Dictionary = {}  # file hash -> parsed table


func _notification(what: int) -> void:
	# An object on its way out can no longer call its own functions.
	if what == NOTIFICATION_PREDELETE and int(_work.get("task", -1)) >= 0: WorkerThreadPool.wait_for_task_completion(_work.task)


## The portrait whose face, plates and drawings this one shows.
func _face_key(key: String) -> String:
	return key.left(key.rfind(":")) + ":0" if _pack == "modern" and HEADS.has(key) else key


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
	_load(key)
	return pbr_textures.has(key)


## Pictures go by id: a portrait's key, "crew:gunner|proud" for its drawings in one mood, "arm:<style>" for Wilson's arm
## between two poses, or "facepalm:<style>".
func _is_loaded(id: String) -> bool:
	if id.contains("|"): return sheets.has(id)
	if id.begins_with("arm:"): return wilson_arm_atlases.has(id.get_slice(":", 1))
	if id.begins_with("facepalm:"): return wilson_fp_textures.has(id.get_slice(":", 1))
	return pbr_textures.has(id)


## The files behind an id: name -> [path, format, premultiplied, what is put right on the picture as it loads].
func _files(id: String) -> Dictionary:
	var out := {}
	var arms: Dictionary = wilson_arm_meta.get(id.get_slice(":", 1), {})
	if id.contains("|"): out["sheet"] = [faces.get(id, {}).get("file", ""), Image.FORMAT_RGBA8, id.begins_with("wilson")]
	elif id.begins_with("arm:"): out["arm"] = [arms.get("atlas", ""), Image.FORMAT_RGBA8, false]
	elif id.begins_with("facepalm:"):
		var frames: Array = arms.get("facepalm_frames", [])
		for i in frames.size(): out[str(i)] = [frames[i], Image.FORMAT_RGBA8, true]
	else:
		var entry: Dictionary = catalog.get(id, {})
		var cut_out := str(entry.get("role", "")) == "wilson"
		out["map"] = [entry.get("pbr_packed", ""), AS_IS, false]
		if not cut_out: out["map"].append(_close_holes)
		if entry.get("background") is String: out["station"] = [entry.background, Image.FORMAT_RGB8, false]
		if _face_key(id) == id:
			var plates: Dictionary = entry.get("expressions", {})
			for mood: String in plates:
				out["plate " + mood] = [plates[mood], Image.FORMAT_RGBA8 if cut_out else Image.FORMAT_RGB8, cut_out]
				var spot: Array = MENDS.get("%s %s %s" % [_pack, id, mood], [])
				if not spot.is_empty(): out["plate " + mood].append(_mend.bind(spot))
	for name: String in out.keys():
		out[name][0] = _base_dir.path_join(str(out[name][0]))
		if not FileAccess.file_exists(out[name][0]): out.erase(name)
	return out


## Runs on a worker thread as well, so it touches nothing but its arguments.
static func _decode(files: Dictionary, images: Dictionary) -> void:
	for name: String in files:
		var picture := Image.load_from_file(files[name][0])
		if picture != null: images[name] = _finish(picture, files[name])


static func _finish(picture: Image, file: Array) -> Image:
	if int(file[1]) != AS_IS:
		picture.convert(file[1])
		if file[2]: picture.premultiply_alpha()
	if file.size() > 3: file[3].call(picture)
	picture.generate_mipmaps()
	return picture


## A face mask leaves out the glasses and the microphone. It left out nostrils, brow ends and the line of a nose as well, for
## being as dark, and through those holes the neutral picture showed in every mood. What really lies over a face reaches past
## its edge, and these holes never do: a gap that ends within a few hundred points is face.
static func _close_holes(map: Image) -> void:
	var wide := map.get_width()
	var data := map.get_data()   # four bytes a point: the second is the face, the fourth the figure
	var known := PackedByteArray()   # 1: seen, 2: part of a real gap
	known.resize(wide * map.get_height())
	var face := Rect2i()
	for y in range(0, map.get_height(), 8):
		for x in range(0, wide, 8):
			if data[(y * wide + x) * 4 + 1] > 1: face = Rect2i(x, y, 8, 8).merge(face if face.has_area() else Rect2i(x, y, 8, 8))
	for y in range(face.position.y, face.end.y, 3):
		for x in range(face.position.x, face.end.x, 3):
			var gap := PackedInt32Array([y * wide + x])
			if known[gap[0]] > 0 or data[gap[0] * 4 + 1] * 250 >= maxi(data[gap[0] * 4 + 3], 1): continue
			known[gap[0]] = 1
			var at := 0
			var real := false
			while at < gap.size() and not real:
				for step: int in [1, -1, wide, -wide]:
					var next := gap[at] + step
					if next < 0 or next >= known.size(): continue
					if data[next * 4 + 1] * 250 >= maxi(data[next * 4 + 3], 1): continue
					if known[next] == 0: gap.append(next)
					elif known[next] == 2: real = true
					known[next] = maxi(known[next], 1)
				at += 1
				if gap.size() > 400: real = true
			for point in gap:
				if real: known[point] = 2
				else: data[point * 4 + 1] = data[point * 4 + 3]
	map.set_data(wide, map.get_height(), map.has_mipmaps(), map.get_format(), data)


static func _mend(picture: Image, spot: Array) -> void:
	var area: Rect2i = spot[0]
	for y in area.size.y:
		for x in area.size.x:
			var point := area.position + Vector2i(x, y)
			var at := Vector2(x, y) / Vector2(area.size - Vector2i.ONE)
			var skin: Color = spot[1].lerp(spot[2], at.x).lerp(spot[3].lerp(spot[4], at.x), at.y)
			var painted := picture.get_pixelv(point)
			var light := painted.get_luminance() / skin.get_luminance()
			var cover := smoothstep(0.60, 0.88, light) * (1.0 - smoothstep(0.62, 1.0, (at * 2.0 - Vector2.ONE).length()))
			picture.set_pixelv(point, painted.lerp(skin * (1.0 + 0.6 * clampf(light - 1.0, -0.4, 0.2)), cover))


## The pictures of an id, now. If prepare() is on them, this waits for its thread.
func _load(id: String) -> void:
	var images := {}
	var textures := {}
	if str(_work.get("id", "")) == id:
		images = _work.images
		textures = _work.textures
		_decode(_work.files, images)
		_end_work()
	else: _decode(_files(id), images)
	for name: String in images: textures[name] = ImageTexture.create_from_image(images[name])
	_store(id, textures)


func _store(id: String, textures: Dictionary) -> void:
	if id.contains("|"):
		if textures.has("sheet"): sheets[id] = textures.sheet
		while sheets.size() > MAX_SHEETS: sheets.erase(sheets.keys()[0])
	elif id.begins_with("arm:"): wilson_arm_atlases[id.get_slice(":", 1)] = textures.get("arm", fallback_atlas)
	elif id.begins_with("facepalm:"): wilson_fp_textures[id.get_slice(":", 1)] = textures.values()
	elif textures.has("map"):
		pbr_textures[id] = textures.map
		if textures.has("station"): bg_textures[id] = textures.station
		var plates := {}
		for name: String in textures:
			if name.begins_with("plate "): plates[name.trim_prefix("plate ")] = textures[name]
		if not plates.is_empty(): expr_textures[id] = plates
		if not _lazy_lru: return
		_loaded_order.append(id)
		while _loaded_order.size() > _room():
			var oldest: String = _loaded_order.pop_front()
			for held: Dictionary in [pbr_textures, expr_textures, bg_textures]: held.erase(oldest)


func _room() -> int:
	return 2 if DisplayServer.get_name() == "headless" else int(MAX_CACHED[_pack])


func _end_work() -> void:
	if int(_work.get("task", -1)) >= 0: WorkerThreadPool.wait_for_task_completion(_work.task)
	_work = {}


## The drawings of a face in a mood, loaded now if they are not in yet.
func _sheet(id: String) -> Texture2D:
	if not faces.has(id): return null
	if not sheets.has(id): _load(id)
	var sheet = sheets.get(id)
	if sheet != null and sheets.keys()[-1] != id:            # the ones not shown for longest go first
		sheets.erase(id)
		sheets[id] = sheet
	return sheet


## Load pictures before they are needed, in the order given. Decoding a man's pictures takes about a third of a second, and
## the game stood still for it when he first appeared. Here a worker thread decodes one set at a time, and each call hands the
## graphics card at most one picture. Call it on every frame; it costs nothing once the sets are in. It never pushes out a
## portrait that has been shown.
func prepare(ids: Array) -> void:
	if not loaded: return
	if _work.is_empty():
		for id: String in ids:
			if _prepared.has(id): continue
			_prepared[id] = true
			if _is_loaded(id) or (catalog.has(id) and _loaded_order.size() >= _room()) or (id.contains("|") and (not faces.has(id) or sheets.size() >= MAX_SHEETS)): continue
			var images := {}
			var files := _files(id)
			_work = {"id": id, "images": images, "textures": {}, "files": {} if threads else files, "task": WorkerThreadPool.add_task(_decode.bind(files, images)) if threads else -1}
			return
		return
	if int(_work.task) >= 0:
		if not WorkerThreadPool.is_task_completed(_work.task): return
		WorkerThreadPool.wait_for_task_completion(_work.task)
		_work.task = -1
	for name: String in _work.images:
		_work.textures[name] = ImageTexture.create_from_image(_work.images[name])
		_work.images.erase(name)
		return
	if not _work.files.is_empty():
		_decode_beside()
		return
	var done := _work
	_work = {}
	_store(done.id, done.textures)


## prepare() without a thread: a small step a call towards the next picture of the set. The page decodes it where it can. Data that
## must keep its exact values is decoded here, and so is everything on a page that cannot, with a rest after each picture.
func _decode_beside() -> void:
	var name: String = _work.files.keys()[0]
	var file: Array = _work.files[name]
	if int(file[1]) != AS_IS and PageScript.here() and not _work.has("failed"):
		if not _work.has("page"): _work.page = PageScript.new(file[0])
		elif not _work.page.done: _work.page.step()
		else:
			if _work.page.picture != null:
				_work.images[name] = _finish(_work.page.picture, file)
				_work.files.erase(name)
			else: _work.failed = true
			_work.erase("page")
		return
	var began := Time.get_ticks_msec()
	if began < int(_work.get("rest", 0)): return
	_decode({name: file}, _work.images)
	_work.files.erase(name)
	_work.rest = began + 5 * (Time.get_ticks_msec() - began)


func load_sources(root_path: String, only_keys: Array = [], lazy: bool = false, subdir: String = "local-art/pc-vance-v1") -> bool:
	loaded = false
	_end_work()
	_prepared.clear()
	catalog.clear()
	pbr_textures.clear()
	faces.clear()
	sheets.clear()
	expr_textures.clear()
	bg_textures.clear()
	wilson_arm_meta.clear()
	wilson_arm_atlases.clear()
	wilson_fp_textures.clear()
	_states.clear()
	_available_keys.clear()
	_loaded_order.clear()
	_lazy_lru = lazy
	_pack = "modern" if subdir.contains("modern") else "legacy"

	var base_dir := root_path.path_join(subdir)
	_base_dir = base_dir
	var cat_path := base_dir.path_join("catalog.json")
	if not FileAccess.file_exists(cat_path): return false
	var cat_parsed = JSON.parse_string(FileAccess.get_file_as_string(cat_path))
	if not cat_parsed is Dictionary or int(cat_parsed.get("schema", 0)) != 1: return false

	var blank := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	blank.fill(Color(0, 0, 0, 0))
	fallback_atlas = ImageTexture.create_from_image(blank)

	var portraits: Dictionary = cat_parsed.get("portraits", {})
	catalog = portraits
	var war_raw = cat_parsed.get("wilson_arms", {})
	if war_raw is Dictionary:
		wilson_arm_meta = war_raw
	var drawn = JSON.parse_string(FileAccess.get_file_as_string(base_dir.path_join("faces.json"))) if FileAccess.file_exists(base_dir.path_join("faces.json")) else null
	if drawn is Dictionary and int(drawn.get("schema", 0)) == 1:
		faces = drawn.get("faces", {})
	for key: String in portraits:
		if not only_keys.is_empty() and not (key in only_keys):
			continue
		var entry: Dictionary = portraits[key]
		var pbr_path := base_dir.path_join(str(entry.get("pbr_packed", "")))
		if not FileAccess.file_exists(pbr_path):
			continue
		_available_keys[key] = true
		if not lazy:
			_ensure_portrait_loaded(key)

	speech_timings = _read_table(base_dir.path_join("speech_timings.json"), "cues", CUE_FIELDS)
	line_phones = _read_table("res://data/pc_vance_phones.json", "cues")
	line_notes = _read_table("res://data/pc_vance_direction.json", "lines")
	# The director's reading of a line replaces the label the timing tool guessed from single words.
	for cue: String in speech_timings:
		var note := note_for(cue)
		if not note.has("emotion"): continue
		var info: Dictionary = speech_timings[cue]
		var turns: Array = note.get("turns", [])
		info["emotion"] = str(note.emotion)
		info["closing_emotion"] = str(turns[-1].emotion) if not turns.is_empty() else info.emotion
		# A crew line takes its plate from whoever says it, which only the portrait layer knows.
		info["expr_slot"] = emotion_to_expr_slot(info.emotion, "wilson") if cue.begins_with("wilson") else ""

	loaded = not _available_keys.is_empty() and not faces.is_empty()
	return loaded


func has_portrait(key: String) -> bool:
	return loaded and catalog.has(key) and _available_keys.has(key)


func _ensure_wilson_arm_atlas(style: String) -> Texture2D:
	if not wilson_arm_atlases.has(style): _load("arm:" + style)
	return wilson_arm_atlases[style]


func get_wilson_facepalm_frames(style: String) -> Array:
	if not wilson_fp_textures.has(style): _load("facepalm:" + style)
	return (wilson_fp_textures[style] as Array).duplicate()


## Wilson's pose behind his desk, or -1 for a crewman.
static func _pose_of(key: String) -> int:
	return key.get_slice(":", 2).to_int() if key.begins_with("wilson:") else -1


static func _state_key_for(key: String) -> String:
	# Share Wilson's continuous acting state (breath, blink, springs, arm cursor) across poses within each style!
	if key.begins_with("wilson:"):
		var parts := key.split(":")
		if parts.size() >= 2:
			return "wilson_shared:" + parts[1]
	return key


func reset_state(key: String = "") -> void:
	if key.is_empty(): _states.clear()
	else:
		_states.erase(key)
		_states.erase(_state_key_for(key))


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


## One field of a JSON table, with only the columns asked for. Four engines read the same tables, the timings are 7 MB, and
## both sets of drawings carry their own copy: a file with the same bytes is parsed once.
static func _read_table(path: String, field: String, columns: Array = []) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var id := FileAccess.get_md5(path)
	if _tables.has(id): return _tables[id]
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or int(parsed.get("schema", 0)) != 1 or not parsed.get(field) is Dictionary: return {}
	var table: Dictionary = parsed[field]
	if not columns.is_empty():
		for row: String in table:
			var kept := {}
			for column: String in columns:
				if table[row].has(column): kept[column] = table[row][column]
			table[row] = kept
	_tables[id] = table
	return table


func _get_state(key: String) -> Dictionary:
	var sk := _state_key_for(key)
	if not _states.has(sk):
		var dice := RandomNumberGenerator.new()
		dice.seed = sk.hash()
		_states[sk] = {
			"dice": dice, "side": 1.0 if dice.randf() < 0.5 else -1.0, "result": {},
			"fresh": true, "acc": 0.0, "t": dice.randf_range(0.0, 20.0), "frame": 0, "id": "", "covered": false, "blow": -1.0, "flinch": false,
			"line": {}, "last_speaking": false, "versions": 0, "closing": 0, "plate": "",
			"lids": -1, "blinked": -9.0, "next_blink": dice.randf_range(1.6, 3.6),
			"look": "", "look_left": 0, "finished": -1.0, "smile": 0.0, "grin": false, "glance": 0, "glance_to": "", "next_glance": dice.randf_range(3.0, 7.0),
			"breath": dice.randf_range(0.0, TAU), "depth": 1.0, "sigh": -1.0,
			"act": Vector4.ZERO, "carry": Vector4.ZERO, "carried": 9.0, "source": "",
			"arm_queue": [], "arm_tile": 0, "arm_step": 0.0,
		}
	return _states[sk]


## The director's notes for a recorded line. Wilson's two voices read the same script, so they share theirs.
func note_for(cue: String) -> Dictionary:
	if cue.begins_with("pc_hit_"): return line_notes.get("pc_hit_*", {})
	if cue.begins_with("wilson_"): return line_notes.get("wilson_" + cue.get_slice("_", 2), {})
	return line_notes.get(cue, {})


## The line being spoken: its phones and its acting, worked out once. A caption without a voice grows as its words appear.
func _line_for(state: Dictionary, speech: Dictionary, emotion: String) -> Dictionary:
	var id := str(speech.get("line_id", "line"))
	var pos := float(speech.get("position", 0.0))
	var frame := SheetScript.frame_at(pos)
	var line: Dictionary = state.line
	if line.is_empty() or str(line.id) != id or frame < int(line.frame) - 2:
		line = {"id": id, "recorded": id.begins_with("cue:"), "version": 0, "planned": 0, "phones": [], "acting": {}, "mouth": PackedInt32Array(),
			"blinks": 0, "words": 0, "end": 0.0, "text": "", "still": 0.0}
		state.line = line
	line.frame = frame
	var energy: Array = speech.get("energy", [])
	var words := str(speech.get("text", "")).split(" ", false)
	var duration := float(speech.get("duration", 0.0))
	var note := {}
	if not line.recorded:
		if not _extend_caption(line, words, pos, duration): return line
	else:
		if not line.phones.is_empty() or duration <= 0.05: return line
		var cue := id.trim_prefix("cue:")
		note = note_for(str(speech.get("cue", cue)))             # a report said in other words keeps the manner of the first
		line.phones = SheetScript.parse_track(str(speech.get("phones", line_phones.get(cue, {}).get("phones", ""))))
		if line.phones.is_empty():
			var voiced := _voiced_span(energy, duration)
			line.phones = SheetScript.text_phones(words, 0, voiced.x, voiced.y, phonetics)
	note = note.merged({"emotion": emotion})
	if not note.has("brow") and emotion_to_expr_slot(emotion) == "proud": note = note.merged({"brow": "smile"})
	line.acting = ActingScript.score(line.phones, energy, words, note, PhoneticsScript.light(), id)
	state.versions = int(state.versions) + 1
	line.version = state.versions
	return line


## The mouth drawing for this moment. The whole line is planned when it starts. A growing caption is planned on from what has
## been shown, which never changes.
func _mouth_at(line: Dictionary, speech: Dictionary) -> int:
	if int(line.planned) != int(line.version):
		var held := PackedInt32Array()
		if not line.recorded: held = (line.mouth as PackedInt32Array).slice(0, int(line.frame) + 1)
		line.mouth = SheetScript.plan(line.phones, speech.get("energy", []), maxf(float(speech.get("duration", 0.0)), float(line.end) + 0.15),
			line.acting.get("keys", {}), held)
		line.planned = line.version
	var sheet: PackedInt32Array = line.mouth
	return sheet[int(line.frame)] if int(line.frame) < sheet.size() else SheetScript.REST


## A caption without a voice: speak each word once it is complete, after the words already planned.
func _extend_caption(line: Dictionary, words: PackedStringArray, pos: float, duration: float) -> bool:
	var text := " ".join(words)
	if text != str(line.text):
		line.text = text
		line.still = pos
	var ready := words.size()
	if ready > 0 and not words[ready - 1].right(1) in SheetScript.PAUSES and pos - float(line.still) < 0.16: ready -= 1
	if ready <= int(line.words): return false
	if int(line.words) > 0 and float(line.end) - pos > 0.60: return false   # enough is planned; let more words arrive
	var from := maxf(float(line.end), pos + (0.20 if int(line.words) == 0 else 0.08))   # he is seen with his mouth shut before he speaks
	line.phones.append(["-", float(line.end), from, -1])
	line.phones.append_array(SheetScript.text_phones(words.slice(0, ready), int(line.words), from, duration - 0.06, phonetics))
	line.words = ready
	line.end = float(line.phones[-1][2])
	return true


static func _voiced_span(energy: Array, duration: float) -> Vector2:
	var first := 0.04
	var last := maxf(0.12, duration - 0.06)
	if energy.is_empty(): return Vector2(first, last)
	var floor_level := maxf(6.0, 0.12 * float(energy.max()))
	var a := 0
	while a < energy.size() - 1 and float(energy[a]) < floor_level: a += 1
	var b := energy.size() - 1
	while b > a and float(energy[b]) < floor_level: b -= 1
	return Vector2(float(a) / 25.0, maxf(float(a) / 25.0 + 0.10, float(b + 1) / 25.0))


## Film frames since the drawing on show: -1 while it still holds, 0 to draw it again in place. While a man speaks the frames
## are those of the recording, so his mouth never changes a fraction of a frame late.
func _ticks(state: Dictionary, dt: float, speech: Dictionary, covered: bool) -> int:
	var speaking := bool(speech.get("active", false))
	var id := str(speech.get("line_id", "line")) if speaking else ""
	var blow = speech.get("combat_impulse")
	var age := float(blow.get("age", 0.0)) if blow is Dictionary and not blow.is_empty() else -1.0
	var struck := age >= 0.0 and (float(state.blow) < 0.0 or age < float(state.blow))
	state.blow = age
	state.flinch = struck and age < 0.2 and str(blow.get("kind", "")) == "hit"
	var cut := bool(state.fresh) or dt <= 0.0 or struck or id != str(state.id) or covered != bool(state.covered) \
		or bool(speech.get("snap_emotion", false)) or bool(speech.get("pose_changed", false))
	state.id = id
	state.covered = covered
	state.acc = float(state.acc) + clampf(dt, 0.0, 0.125)
	var frame := SheetScript.frame_at(float(speech.get("position", 0.0)))
	var n := int((float(state.acc) + 0.0005) / ANIM_DT)
	if speaking: n = frame - int(state.frame) if frame > int(state.frame) else int(n >= 2)   # a stalled recording doesn't freeze him
	state.frame = frame
	if cut: n = 1 if dt > 0.0 else 0
	elif n <= 0: return -1
	state.acc = 0.0 if cut or speaking else float(state.acc) - float(n) * ANIM_DT
	return mini(n, 3)


## The plate for this moment: the mood the line was given, or the last turn of feeling the director marked in it.
func _plate_for(key: String, actor: String, emotion: String, slot: String, turns: Array, t: float) -> String:
	for turn in turns:
		if float(turn[0]) > t: break
		emotion = str(turn[1])
		slot = ""
	if slot.is_empty(): slot = emotion_to_expr_slot(emotion, actor)
	var plates: Dictionary = expr_textures.get(key, {})
	if slot == "alarmed" and not plates.has(slot): slot = "stern"
	return slot if plates.has(slot) else ""


## Whether a blink starts now: where the line's acting has one, or in his own time when he is silent.
func _blink_due(state: Dictionary, line: Dictionary, position: float, step: float) -> bool:
	if line.is_empty():
		state.next_blink = float(state.next_blink) - step
		return float(state.next_blink) <= 0.0
	var due := false
	var planned: Array = line.acting.get("blinks", [])
	while int(line.blinks) < planned.size() and position >= float(planned[int(line.blinks)]):
		line.blinks = int(line.blinks) + 1
		due = true
	return due


## What the tank does to a crewman: a slow sway on its suspension under way, and one heavy jolt from a blow or his own gun.
## x, y, roll, and the light of the flash.
func _hull(state: Dictionary, speech: Dictionary) -> Vector4:
	var out := Vector4.ZERO
	var motion = speech.get("tank_motion")
	if motion is Dictionary and not motion.is_empty():
		var t := float(state.t)
		var drive := smoothstep(2.0, 20.0, absf(float(motion.get("speed", 0.0))))
		out.x = (0.68 * sin(t * 0.92) + 0.32 * sin(t * 1.78 + 1.2)) * 0.0018 * drive
		out.y = (0.70 * sin(t * 1.18 + 0.7) + 0.30 * sin(t * 2.05 + 2.1)) * 0.0026 * drive
		out.z = sin(t * 1.05 + 0.4) * 0.0030 * drive
		var shift = motion.get("hull_shift")
		if shift is Vector2:
			var felt := smoothstep(0.03, 0.17, (shift as Vector2).length())
			out.x += clampf(shift.x * 0.0040, -0.0030, 0.0030) * felt
			out.y += clampf(shift.y * 0.0026, -0.0038, 0.0038) * felt
	var blow = speech.get("combat_impulse")
	if blow is Dictionary and BLOWS.has(str(blow.get("kind", ""))):
		var b: Array = BLOWS[str(blow.kind)]
		var age := float(blow.get("age", 99.0))
		if age >= 0.0 and age < float(b[6]):
			var side := float(state.side)
			var force := clampf(float(blow.get("strength", 1.0)), 0.0, 1.6)
			var push := force * sin(clampf(age / float(b[0]), 0.0, 1.0) * PI * 0.5) * exp(-maxf(0.0, age - float(b[0])) * float(b[1]))
			out += Vector4(float(b[2]) * side, float(b[3]), float(b[4]) * side, 0.0) * push
			out.w = float(b[5]) * force * exp(-age * 12.0)
	return out


## Wilson's right arm between two poses: its drawings two frames each, in an arc, then the pose's own hand.
func _arm(state: Dictionary, meta: Dictionary, pose: int, speech: Dictionary, step: float) -> int:
	var from := int(speech.get("prev_pose", -1))
	if bool(speech.get("pose_changed", false)) and from >= 0 and from != pose:
		var arc = meta.get("transitions", {}).get("%d-%d" % [from, pose])
		var queue: Array = []
		if arc is Array:
			for tile in arc: queue.append(int(tile))
			queue.append(0)
			# Interrupted on the way: turn back from the drawing on show.
			var at := queue.find(int(state.arm_tile)) if int(state.arm_tile) > 0 else 0
			if at > 0: queue = queue.slice(at)
		state.arm_queue = queue
		state.arm_step = 0.0
	else:
		state.arm_step = float(state.arm_step) + step
	var left: Array = state.arm_queue
	while not left.is_empty() and float(state.arm_step) >= 2.0 * ANIM_DT - 0.002:
		state.arm_step = float(state.arm_step) - 2.0 * ANIM_DT
		left.pop_front()
	state.arm_tile = int(left[0]) if not left.is_empty() else 0
	return int(state.arm_tile)


## One update: choose the drawings for this frame and hand them to the shader. Returns what is on show.
func apply_to_material(mat: ShaderMaterial, key: String, dt: float, speech: Dictionary = {}, enabled: bool = true) -> Dictionary:
	if mat == null: return {}
	var face := _face_key(key)
	if not enabled or not has_portrait(key) or not _ensure_portrait_loaded(key) or not _ensure_portrait_loaded(face):
		mat.set_shader_parameter("vance_enabled", false)
		return {"enabled": false}
	var entry: Dictionary = catalog[face]
	var state := _get_state(key)
	var moving_hands := bool(speech.get("fp_transition", false))
	var covered := moving_hands or bool(entry.get("face_occluded", false))
	var ticks := _ticks(state, dt, speech, covered)
	if ticks < 0:
		mat.set_shader_parameter("vance_enabled", true)
		return state.result
	var step := float(ticks) * ANIM_DT
	state.t = float(state.t) + step

	var actor := str(entry.get("actor", ""))
	var crew := actor != "wilson"
	var pose := _pose_of(key)
	var pose_changed := bool(speech.get("pose_changed", false))
	var entrance := bool(state.fresh) or pose_changed or bool(speech.get("snap_emotion", false))
	state.fresh = false
	var eyes := bool(faces.get(face + "|", {}).get("eyes", false)) and not covered   # not behind his hands or black glasses
	var speaking := bool(speech.get("active", false)) and (covered or faces.has(face + "|"))
	var position := float(SheetScript.frame_at(float(speech.get("position", 0.0)))) * ANIM_DT   # by film frames, so each one moves him equally far
	var emotion := str(speech.get("emotion", ""))
	if emotion.is_empty(): emotion = str(catalog[key].get("base_emotion", "firm"))
	var spoke := bool(state.last_speaking)
	state.last_speaking = speaking
	if not speaking: state.line = {}
	var line: Dictionary = _line_for(state, speech, emotion) if speaking else {}
	var acting: Dictionary = line.get("acting", {})

	# The plate and the lids. A new plate comes in behind a blink, unless his eyes don't show.
	var lids := -1 if covered or int(state.lids) < 0 else int(state.lids) + ticks
	if lids >= BLINK.size(): lids = -1
	var plate := "" if covered else _plate_for(face, actor, emotion, str(speech.get("expr_slot", "")), acting.get("turns", []),
		position + (float(LIDS_SWAP) * ANIM_DT if eyes else 0.0))
	if eyes:
		if spoke and not speaking and float(state.t) - float(state.blinked) > 1.5: state.next_blink = minf(float(state.next_blink), 0.2)
		var due := _blink_due(state, line, position, step)
		if bool(state.flinch): lids = mini(int(float(speech.combat_impulse.age) * SheetScript.FPS), LIDS_SWAP)
		elif lids < 0 and (due or (plate != str(state.plate) and not entrance)): lids = 0
		if lids == 0 or bool(state.flinch):
			state.blinked = state.t
			state.next_blink = state.dice.randf_range(2.4, 5.4)
	state.lids = lids
	if plate != str(state.plate) and (entrance or not eyes or lids >= LIDS_SWAP):
		state.plate = plate
	plate = state.plate

	# The mouth. A man who is pleased goes on smiling when he has said it, and one who is delighted shows his teeth.
	var mouth := SheetScript.REST
	if speaking:
		if not covered: mouth = _mouth_at(line, speech)
		state.closing = CUT_OFF if SheetScript.openness(mouth) > 0.3 else 0
		state.finished = position - float(acting.get("finish", 1.0e9))
		state.smile = LINGER if float(state.finished) > -1.0e8 else 0.0
		state.grin = bool(acting.get("grin", false))
	else:
		state.finished = maxf(0.0, float(state.finished)) + step
		state.smile = 0.0 if entrance else maxf(0.0, float(state.smile) - step)
		if int(state.closing) > 0:                           # the recording stopped in the middle of a word
			state.closing = 0 if entrance else int(state.closing) - ticks
			if int(state.closing) >= 0 and not entrance: mouth = SheetScript.EASY + int(state.closing)
	var smiling := float(state.smile) > 0.0 and float(state.finished) >= 0.0
	if bool(state.grin) and plate == "proud":
		var last := int(state.result.get("vis_a", SheetScript.REST))
		if smiling: mouth = SheetScript.GRIN if minf(float(state.finished), float(state.smile)) > float(PASS) * ANIM_DT - 0.001 else SheetScript.SPREAD
		elif speaking and mouth == SheetScript.REST and last >= SheetScript.EASY and last < SheetScript.HALF_ROUND and float(state.finished) > -0.2:
			mouth = SheetScript.EASY if last < SheetScript.SPREAD else SheetScript.SPREAD   # it grows out of his last sound: lips that shut and part again would snap

	# Brows and eyes. A strong look is reached and left through a lighter one, and the lids are drawn for each look.
	var want := ""
	if speaking: want = ActingScript.look_at(acting.get("looks", []), position)
	elif smiling: want = "beam"
	elif eyes:
		state.glance = int(state.glance) - ticks
		state.next_glance = float(state.next_glance) - step
		if float(state.next_glance) <= 0.0:
			state.next_glance = state.dice.randf_range(4.0, 9.0)
			state.glance = state.dice.randi_range(12, 24)
			state.glance_to = "left" if state.dice.randf() < 0.5 else "right"
		if int(state.glance) > 0: want = state.glance_to
	state.look_left = int(state.look_left) - ticks
	if entrance: state.look = want
	elif want != str(state.look) and int(state.look_left) <= 0:
		state.look = ActingScript.toward(state.look, want)
		state.look_left = PASS if state.look != want else 0
	var look := ActingScript.look_number(state.look, "" if lids < 0 else BLINK[lids])

	# The body: the acting of the line, what is left of the last gesture, breath, and the tank or the desk.
	var who: Dictionary = ActingScript.WHO.get(actor, ActingScript.WHO.wilson)
	var act := ActingScript.pose(acting, position, who) if not acting.is_empty() else Vector4.ZERO
	var source := "%s/%d" % [line.id, line.version] if speaking else ""
	if source != str(state.source):
		state.source = source
		state.carry = (state.act as Vector4) - act
		state.carried = 0.0
	if entrance and not covered and (crew or pose_changed) and float(state.blow) < 0.0:
		var side := float(state.side)
		state.carry = Vector4(0.0, 0.006, 0.004 * side, 0.0) if crew else Vector4(0.0, 0.0007, 0.0007 * side, 0.0)
		state.carried = 0.0
	act += (state.carry as Vector4) * (1.0 - smoothstep(0.0, float(who.settle), float(state.carried)))
	state.carried = float(state.carried) + step
	state.act = act
	state.breath = float(state.breath) + step * (1.6 if plate == "alarmed" else 1.2)
	state.depth = move_toward(float(state.depth), 0.35 if speaking else 1.0, step * 2.0)
	var rig := Vector3(act.x, act.y + sin(float(state.breath)) * float(state.depth) * (0.0026 if crew else 0.0012), act.z)
	var flash := 0.0
	var arm := 0
	if crew:
		var hull := _hull(state, speech)
		rig += Vector3(hull.x, hull.y, hull.z)
		flash = hull.w
		rig = rig.clamp(Vector3(-0.018, -0.018, -0.026), Vector3(0.018, 0.018, 0.026))
	else:
		if bool(speech.get("fp_sigh", false)) or (pose == 2 and pose_changed and not moving_hands): state.sigh = 0.0
		if float(state.sigh) >= 0.0:
			var s := float(state.sigh) + step
			rig.y += 0.0025 * smoothstep(0.0, 0.32, s) * (1.0 - 0.35 * smoothstep(0.32, 0.65, s)) * (1.0 - smoothstep(0.65, 1.35, s))
			state.sigh = s if s < 1.35 else -1.0
		rig = rig.clamp(Vector3(-0.0048, -0.0048, -0.0095), Vector3(0.0048, 0.0048, 0.0095))
		var style := key.get_slice(":", 1)
		var meta: Dictionary = wilson_arm_meta.get(style, {})
		if covered or meta.is_empty():
			state.arm_queue = []
			state.arm_tile = 0
			mat.set_shader_parameter("u_v_arm_meta", Vector4.ZERO)
		else:
			arm = _arm(state, meta, pose, speech, step)
			mat.set_shader_parameter("vance_arm_atlas", _ensure_wilson_arm_atlas(style))
			mat.set_shader_parameter("u_v_arm_rect", _vec4(meta.get("office_rect"), Vector4(74.0, 30.0, 78.0, 138.0)))
			var grid: Array = meta.get("grid", [8, 9])
			mat.set_shader_parameter("u_v_arm_meta", Vector4(float(arm), float(grid[0]), float(grid[1]), 1.0))

	# The plate: the mood painted for this face, or for Wilson the neutral one of the face he wears.
	var shown: Texture2D = expr_textures.get(face, {}).get(plate, null if covered else neutral_faces.get(face))
	var worn := Vector4.ZERO
	if _pack == "modern" and HEADS.has(key):
		var l: Array = entry.eye_l
		var r: Array = entry.eye_r
		var apart := float(r[0]) - float(l[0])
		var tall := float(entry.size[0]) / float(entry.size[1])
		worn = Vector4((float(l[0]) + float(r[0])) * 0.5, (float(l[1]) + float(r[1])) * 0.5 + 0.95 * apart * tall, 1.42 * apart, 1.95 * apart * tall)
	var shut := 0.0 if lids < 0 else float(BLINK_SHUT[lids])
	mat.set_shader_parameter("vance_enabled", true)
	mat.set_shader_parameter("vance_pbr_packed", pbr_textures[key])
	mat.set_shader_parameter("vance_expr_tex", shown if shown != null else fallback_atlas)
	mat.set_shader_parameter("u_v_expr_mix", 0.0 if shown == null else 1.0)
	mat.set_shader_parameter("u_comic_head", HEADS[key] if worn.z > 0.0 else Vector4(1.0, 1.0, 0.0, 0.0))
	mat.set_shader_parameter("u_comic_face", worn)
	mat.set_shader_parameter("u_comic_nose", NOSES.get(_pack + " " + key, Vector4.ZERO))
	mat.set_shader_parameter("u_comic_stray", 1.0 if STRAY_EDGES.has(_pack + " " + key) else 0.0)
	mat.set_shader_parameter("vance_bg_tex", bg_textures.get(key, fallback_atlas))
	mat.set_shader_parameter("u_comic_bg_enabled", 1.0 if crew and bg_textures.has(key) else 0.0)
	mat.set_shader_parameter("u_v_edge_lock", 1.0 if bool(speech.get("edge_lock", crew)) else 0.0)
	var drawn: Dictionary = faces.get("%s|%s" % [face, plate], {})
	var sheet: Texture2D = null if covered else _sheet("%s|%s" % [face, plate])
	mat.set_shader_parameter("vance_sheet", sheet if sheet != null else fallback_atlas)
	if sheet == null: mat.set_shader_parameter("u_sheet_show", -Vector2.ONE)
	else:
		var cell: Array = drawn.cell                         # width, height of a mouth drawing, height of a look
		var tall := float(sheet.get_height())
		mat.set_shader_parameter("u_sheet_grid", Vector4(sheet.get_width() / float(cell[0]), float(cell[1]) / tall, float(cell[2]) / tall,
			ceilf(float(SheetScript.COUNT) * float(cell[0]) / sheet.get_width()) * float(cell[1]) / tall))
		mat.set_shader_parameter("u_sheet_mouth", _vec4(drawn.mouth, Vector4.ZERO))
		mat.set_shader_parameter("u_sheet_look", _vec4(drawn.brow, Vector4.ZERO))
		mat.set_shader_parameter("u_sheet_show", Vector2(float(mouth) if mouth > 0 or bool(drawn.rest) else -1.0, float(look) if look > 0 or bool(drawn.get("calm", false)) else -1.0))
	mat.set_shader_parameter("u_comic_rig", Vector4(rig.x, rig.y, rig.z, 0.96))
	mat.set_shader_parameter("u_comic_lean", 1.0 + act.w)
	mat.set_shader_parameter("u_comic_flash", flash)
	mat.set_shader_parameter("u_comic_station", float(maxi(0, STATIONS.find(actor))))
	mat.set_shader_parameter("u_comic_glint", 0.0 if not eyes or lids >= 0 else (0.98 if plate == "proud" else 0.86))
	mat.set_shader_parameter("u_v3d_eye_l", _vec4(entry.get("eye_l"), Vector4(0.43, 0.36, 0.02, 0.012)))
	mat.set_shader_parameter("u_v3d_eye_r", _vec4(entry.get("eye_r"), Vector4(0.57, 0.36, 0.02, 0.012)))
	var glasses = entry.get("glasses")
	if glasses is Dictionary and not covered:
		mat.set_shader_parameter("u_v8_glass_l", _vec4(glasses.l, Vector4.ZERO))
		mat.set_shader_parameter("u_v8_glass_r", _vec4(glasses.r, Vector4.ZERO))
		mat.set_shader_parameter("u_v8_glass_meta", Vector4(float(glasses.get("p", 2.8)), float(glasses.get("roll", 0.0)), 1.0, 1.0 if bool(glasses.get("opaque", false)) else 0.0))
	else:
		mat.set_shader_parameter("u_v8_glass_meta", Vector4(2.8, 0.0, 0.0, 0.0))
	state.result = {
		"enabled": true, "key": key, "emotion": emotion, "speaking": speaking, "expr_slot": plate, "expr_mix": 0.0 if plate.is_empty() else 1.0,
		"vis_a": mouth, "jaw": SheetScript.openness(mouth), "blink": shut, "look": str(state.look), "brow": look,
		"rig_dx": rig.x, "rig_dy": rig.y, "rig_roll": rig.z, "arm_tile": arm,
	}
	return state.result


static func _vec4(raw: Variant, fallback: Vector4) -> Vector4:
	return Vector4(float(raw[0]), float(raw[1]), float(raw[2]), float(raw[3])) if raw is Array and raw.size() >= 4 else fallback
