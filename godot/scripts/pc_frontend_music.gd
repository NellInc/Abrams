extends RefCounted
## Local sample-based authored score. Proprietary percussion never enters res://.
const CONTEXTS := ["intro", "menu", "briefing", "debrief"]
var contexts: Array = CONTEXTS.duplicate()
var independent := false
var game_enabled := false
var source_active := false
const IntroArt = preload("res://scripts/pc_intro_art.gd")
var directory := ""
var streams: Dictionary = {}
var failure := "" # Manifest failure: disables every context.
var failures: Dictionary = {} # context -> reason; one bad track silences only itself.
var manifest: Dictionary = {}
# path -> [sha256, size, modified time] of a track already hashed this session,
# so a reload after release_streams() decodes without re-hashing unchanged files.
# Trust boundary: each track is hashed once per session; later reloads trust the
# manifest sha plus file size and (1 s resolution) mtime. A same-size replacement
# within the same second would decode unverified until the next session.
static var verified: Dictionary = {}
static var decoded_independent: Dictionary = {}
var hash_count := 0
var full_frame_hashes := 0

func _init() -> void:
	directory = ("/" if OS.has_feature("web") else ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()).path_join("local-audio/frontend-music-v1")

func get_stream(context: String) -> AudioStreamWAV:
	if context not in contexts or not failure.is_empty() or failures.has(context): return null
	if streams.has(context): return streams[context]
	if manifest.is_empty():
		var path := directory.path_join("manifest.json")
		if not FileAccess.file_exists(path): return null # optional local assets
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not data is Dictionary or data.get("schema")!=1 or not data.get("tracks") is Dictionary:
			failure="Invalid local frontend music manifest"
			push_warning(failure)
			return null
		manifest=data
	var track = manifest.tracks.get(context)
	if not track is Dictionary or track.get("file")!=context+".wav" or not track.get("sha256") is String:
		return _fail(context,"Invalid local frontend music track: "+context)
	var path := directory.path_join(context+".wav")
	if not FileAccess.file_exists(path): return _fail(context,"Local frontend music file missing: "+context)
	var stamp := [track.sha256,FileAccess.get_size(path),FileAccess.get_modified_time(path)]
	if verified.get(path)!=stamp:
		hash_count+=1
		if FileAccess.get_sha256(path)!=track.sha256: return _fail(context,"Local frontend music hash mismatch: "+context)
		verified[path]=stamp
	var loop_val: Variant = track.get("loop", true)
	var loop_begin_val: Variant = track.get("loop_begin", 0)
	if not (loop_val is bool) or not (loop_begin_val is int or loop_begin_val is float) or not is_finite(float(loop_begin_val)) or float(loop_begin_val) != floorf(float(loop_begin_val)):
		return _fail(context, "Invalid local music loop: " + context)
	var loop_begin: int = int(loop_begin_val)
	var decode_stamp: Array = [stamp, loop_val, loop_begin]
	if independent and decoded_independent.has(path) and decoded_independent[path][0]==decode_stamp:
		streams[context]=decoded_independent[path][1]
		return streams[context]
	var stream := AudioStreamWAV.load_from_file(path)
	if stream==null or stream.mix_rate!=24000 or not stream.stereo:
		return _fail(context,"Invalid local frontend music PCM: "+context)
	stream.loop_mode=AudioStreamWAV.LOOP_FORWARD if loop_val else AudioStreamWAV.LOOP_DISABLED
	stream.loop_begin=loop_begin
	stream.loop_end=roundi(stream.get_length()*stream.mix_rate)
	if stream.loop_begin<0 or stream.loop_begin>=stream.loop_end: return _fail(context,"Invalid local music loop: "+context)
	streams[context]=stream
	if independent: decoded_independent[path]=[decode_stamp,stream]
	return stream

func prewarm() -> void:
	# Hash and decode every local track once at startup, so the first briefing
	# or debrief frame never stalls on a multi-megabyte WAV. Main thread only:
	# _sync_music reads streams synchronously.
	_load_intro_fingerprints()
	for context in contexts:
		get_stream(context)
		if manifest.is_empty() or not failure.is_empty(): return # optional local assets absent

func _fail(context: String, reason: String) -> AudioStreamWAV:
	failures[context]=reason
	push_warning(reason)
	return null

var intro_frames: Dictionary = {}
var intro_checked := false
var intro_phase := ""
var _last_start_bytes := PackedByteArray()
var _last_start_intro := ""
var _verified_text_bytes := PackedByteArray()
var _verified_text_runs: Array = []
var _verified_text_result: Array[String] = []

func context_for_frame(source: Image, program: Dictionary, presentation: Dictionary) -> String:
	intro_phase=""
	if source==null or source.get_size()!=Vector2i(320,200) or source.get_format()!=Image.FORMAT_RGB8: return ""
	var name: String=program.get("name","")
	if name not in ["START","BRIEF","END"]: return ""
	if name=="START":
		_load_intro_fingerprints()
		# Without pinned intro fingerprints no full-frame hash can match.
		if not intro_frames.is_empty():
			# An unchanged START frame reuses its own exact-byte result.
			var bytes := source.get_data()
			if bytes!=_last_start_bytes:
				full_frame_hashes+=1
				var hash := HashingContext.new()
				hash.start(HashingContext.HASH_SHA256);hash.update(bytes)
				_last_start_intro=intro_frames.get(hash.finish().hex_encode(),"")
				_last_start_bytes=bytes
			if not _last_start_intro.is_empty():
				intro_phase=_last_start_intro
				return "intro"
	if presentation.get("frontend_program")!=program: return ""
	if not verified_text(source,presentation).is_empty():
		return {"START":"menu","BRIEF":"briefing","END":"debrief"}[name]
	return ""

func verified_text(source: Image, presentation: Dictionary) -> Array[String]:
	var found: Array[String] = []
	var runs= presentation.get("text_runs")
	if source == null or source.get_size() != Vector2i(320, 200) or source.get_format() != Image.FORMAT_RGB8 or not runs is Array or runs.is_empty(): return found
	var src_bytes := source.get_data()
	if not src_bytes.is_empty() and src_bytes == _verified_text_bytes and runs == _verified_text_runs:
		return _verified_text_result.duplicate()
	var hash := HashingContext.new()
	for run in runs:
		if not run is Dictionary or not run.get("text") is String or run.text.strip_edges().is_empty(): continue
		var box=run.get("rect")
		if not box is Array or box.size()!=4 or not run.get("pixel_sha256") is String: continue
		var valid := true
		for value in box:
			if not (value is int or value is float) or not is_finite(float(value)) or float(value)!=floorf(float(value)): valid=false
		if not valid: continue
		var rect:=Rect2i(int(box[0]),int(box[1]),int(box[2]),int(box[3]))
		if rect.size.x<=0 or rect.size.y<=0 or not Rect2i(0,0,320,200).encloses(rect): continue
		hash.start(HashingContext.HASH_SHA256);hash.update(source.get_region(rect).get_data())
		if hash.finish().hex_encode()!=run.pixel_sha256: continue
		found.append(run.text)
	if not src_bytes.is_empty():
		_verified_text_bytes = src_bytes
		_verified_text_runs = runs.duplicate(true)
		_verified_text_result = found.duplicate()
	return found

func gameplay_context(_state: Variant, _program: Dictionary) -> String:
	return ""

func track_for_context(context: String) -> String:
	return context

func followup_track(_track: String) -> String:
	return ""

func update_source(_packet: Dictionary) -> void:
	pass

func observe_event(_event: Dictionary) -> void:
	pass

func reset_score() -> void:
	_last_start_bytes.clear();_last_start_intro=""
	_verified_text_bytes.clear();_verified_text_runs.clear();_verified_text_result.clear()

func _load_intro_fingerprints() -> void:
	if intro_checked: return
	intro_checked=true
	var root_path := directory.get_base_dir().get_base_dir()
	var path := root_path.path_join("local-art/pc-intro-v2/intro.json")
	if not FileAccess.file_exists(path): return # optional local art
	if FileAccess.get_sha256(path)!=IntroArt.CATALOG_SHA:
		push_warning("Local intro catalogue does not match the pinned intro art; intro music disabled")
		return
	var data: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path))
	for name in data.sources:
		var original := root_path.path_join("GAME/"+name)
		if not FileAccess.file_exists(original) or FileAccess.get_sha256(original)!=data.sources[name]: return
	for entry in data.entries: intro_frames[entry.rgb_sha256]=entry.name
