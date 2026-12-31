extends Node
## Event-driven presentation only. Never sends commands back to simulation.
var muted := false
var voice_enabled := true
var volume := 0.65
var engine_volume := 1.0
var effects_volume := 1.0
var voice_volume := 1.0
const EFFECT_CUES := ["cannon", "machinegun", "impact", "smoke", "engine", "turret", "radio", "switch"]
var cue_volumes: Dictionary = {}
var field_air: AudioStreamPlayer
var engine: AudioStreamPlayer
var voice: AudioStreamPlayer
var effects: Array[AudioStreamPlayer] = []
var cursor := 0
var last_voice := ""
var cache: Dictionary = {}
var playback_lifetimes: Array[WeakRef] = []

func _ready() -> void:
	engine = AudioStreamPlayer.new()
	add_child(engine)
	var stream := load("res://assets/audio/engine.wav") as AudioStreamWAV
	if stream != null:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		# Imported WAV data can be QOA, so byte count is not a PCM frame count.
		stream.loop_end = roundi(stream.get_length()*stream.mix_rate)
		engine.stream = stream
	engine.volume_db = -28
	voice = AudioStreamPlayer.new()
	add_child(voice)
	for i in range(8):
		var p := AudioStreamPlayer.new()
		add_child(p)
		effects.append(p)

func bind_range_audio(recordings: Dictionary, air: AudioStream) -> void:
	for cue in recordings:
		if cue in EFFECT_CUES: cache[cue] = recordings[cue]
	if cache.has("engine"): engine.stream = cache.engine
	if air:
		field_air = AudioStreamPlayer.new()
		field_air.stream = air
		add_child(field_air)

func get_stream(cue: String) -> AudioStream:
	if not cache.has(cue):
		var path := "res://assets/audio/%s.wav" % cue
		if not ResourceLoader.exists(path):
			return null
		cache[cue] = load(path)
	return cache[cue]

func play(cue: String, override_stream: AudioStream = null) -> void:
	var level := effect_gain(cue)
	if muted or level<=0 or effects.is_empty():
		return
	var stream := override_stream if override_stream != null else get_stream(cue)
	if stream == null:
		return
	var p := effects[_effect_slot()]
	if not is_instance_valid(p):
		return
	p.stream = stream
	p.set_meta("effect_cue",cue)
	p.volume_db = linear_to_db(level)
	p.play()
	_remember_playback(p)

func cue_gain(cue: String) -> float:
	return float(cue_volumes.get(cue,1.0))

func effect_gain(cue: String) -> float:
	return volume*effects_volume*0.6*cue_gain(cue)

func refresh_effect_gains() -> void:
	# A mix change reaches a line already being spoken; 0% silences it.
	var spoken := volume*voice_volume*0.8
	if is_instance_valid(voice):
		_level_voice()
		if spoken<=0 and voice.playing:
			_remember_playback(voice)
			voice.stop()
	for player in effects:
		if not is_instance_valid(player): continue
		var level := effect_gain(str(player.get_meta("effect_cue","")))
		player.volume_db=linear_to_db(maxf(0.00001,level))
		if level<=0:
			_remember_playback(player)
			player.stop()

func _effect_slot() -> int:
	# Prefer an idle player. When all are sounding, end the one closest to its
	# natural end, so a burst of short cues cannot cut a long cannon/impact tail.
	# The rotating cursor only breaks ties; cursor-1 is always the chosen slot.
	var count := effects.size()
	var chosen := -1
	var least := INF
	for i in count:
		if not effects[i].playing:
			chosen = i
			break
	if chosen<0:
		for offset in count:
			var i := (cursor+offset) % count
			var p := effects[i]
			var left := 0.0 if p.stream==null else p.stream.get_length()-p.get_playback_position()
			if left<least:
				least = left
				chosen = i
	cursor = chosen+1
	return chosen

## Of the 458 recordings of the crew, fifteen lie 4 to 8 dB under the middle one ("we are out of fuel", "Good hit."). Each is played this much
## louder, in dB, which leaves it 2.5 dB under the middle. tests/test_pc_crew_voice.py measures them all.
const QUIET_CALLS := {"pc_out_of_fuel": 5.4, "pc_slope_too_steep": 4.7, "pc_not_amphibious": 3.7, "hit": 3.6, "moving": 3.3, "pc_radio_complete": 2.8,
	"pc_mission_n": 2.8, "pc_destroyed_e": 2.6, "pc_destroyed_k": 2.6, "pc_destroyed_q": 2.6, "pc_speed_a": 2.5, "pc_radio_abort": 2.3, "loaded": 2.2,
	"pc_destroyed_r": 2.0, "pc_main_gun_damaged": 1.9}

func _level_voice() -> void:
	# By recording and not by line: another reading of the same line has a level of its own.
	var recording := "" if voice.stream == null else voice.stream.resource_path.get_file().get_basename().trim_prefix("voice_")
	voice.volume_db = linear_to_db(maxf(0.00001, volume * voice_volume * 0.8)) + float(QUIET_CALLS.get(recording, 0.0))

func speak(cue: String) -> void:
	last_voice = cue
	if muted or not voice_enabled or volume*voice_volume<=0 or not is_instance_valid(voice):
		return
	var stream := get_stream("voice_"+cue)
	if stream == null:
		return
	voice.stream = stream
	_level_voice()
	voice.play()
	_remember_playback(voice)

func update_engine(speed: float, active: bool) -> void:
	if not is_instance_valid(engine):
		return
	if field_air:
		var gain := volume*effects_volume*cue_gain("field")*0.08
		if muted or not active or gain <= 0.0:
			field_air.stop()
		else:
			field_air.volume_db = linear_to_db(gain)
			if not field_air.playing:
				field_air.play()
				_remember_playback(field_air)
	if muted or not active or volume*engine_volume*cue_gain("engine")<=0:
		engine.stop()
		return
	engine.pitch_scale = 0.85 + absf(speed)*0.032
	engine.volume_db = linear_to_db(volume*engine_volume*cue_gain("engine")*(0.055+minf(absf(speed)*0.003,0.09)))
	if not engine.playing:
		engine.play()
		_remember_playback(engine)

func _remember_playback(player: AudioStreamPlayer) -> void:
	playback_lifetimes = playback_lifetimes.filter(func(reference): return reference.get_ref() != null)
	if is_instance_valid(player) and player.has_stream_playback():
		playback_lifetimes.append(weakref(player.get_stream_playback()))

func stop_all() -> void:
	for p in [engine, voice, field_air] + effects:
		if not is_instance_valid(p): continue
		_remember_playback(p)
		p.stop()

func release_streams() -> void:
	stop_all()
	if is_instance_valid(field_air): field_air.stream = null
	if is_instance_valid(engine): engine.stream = null
	if is_instance_valid(voice): voice.stream = null
	for p in effects:
		if is_instance_valid(p): p.stream = null
	cache.clear()

func drain_for_shutdown() -> bool:
	# AudioServer can retain stopped playback until its next mixing pass. Track
	# actual playback lifetime instead of relying on one fast scene-tree frame.
	muted = true
	release_streams()
	var tree := get_tree()
	if tree == null:
		playback_lifetimes.clear()
		return true
	var deadline := Time.get_ticks_msec() + 1000
	while playback_lifetimes.any(func(reference): return reference.get_ref() != null):
		if Time.get_ticks_msec() >= deadline:
			push_error("Audio playback did not drain before the shutdown deadline")
			return false
		await tree.create_timer(0.01, true, false, true).timeout
	playback_lifetimes.clear()
	return true

func _exit_tree() -> void:
	release_streams()
