extends "res://scripts/audio.gd"
const PrivateAudio = preload("res://scripts/pc_private_audio.gd")
var private_audio_root: String = PrivateAudio.root_directory()
## Original PC sound requests only. No keyboard, ammo-delta or range simulation.
## Batched diagnostic steps retain all events, but stale audio is never replayed.
const MAX_AGE_FRAMES := 6
const SAMPLES := ["cannon", "machinegun", "smoke", "impact", "switch", "radio", "pc_request_07", "pc_request_09", "pc_request_10", "pc_request_15", "pc_request_16"]
# Mirror the source-qualified Python dispatcher; names alone are not authority.
const REQUEST_CALLS := {1:[0x33c4],2:[0x32fa],3:[0x7c07],6:[0x6b25,0x74e5,0x7547],
	7:[0x19d1],8:[0x6b25,0x74e5,0x7547],9:[0x0527],10:[0x0974,0x7790],
	11:[0x3c97,0x3cdb],14:[0x15e4,0x15ff,0x1640,0x814d,0x81cf,0x81f3],
	15:[0x034f],16:[0x8219,0x8256]}
const REQUEST_SAMPLES := {1:"cannon",2:"machinegun",3:"smoke",6:"impact",7:"pc_request_07",
	8:"impact",9:"pc_request_09",10:"pc_request_10",11:"radio",14:"switch",15:"pc_request_15",16:"pc_request_16"}
const VOICES := {"cannon": "on_the_way", "smoke": "smoke"}
var crew_catalogue: Dictionary = {}
var last_crew_message := 0
var last_radio_message := 0
var radio_catalogue: Dictionary = {}
var active_voice_cue := ""
var active_voice_speaker := -1
var active_voice_text := ""
var last_combat_impulse_kind := ""
var last_combat_impulse_ms := -1
var last_combat_impulse_strength := 0.0
# The browser has a smaller copy of his recordings (tools/build_wilson_web_voices.py).
var wilson_directory: String = "/local-audio/pc-wilson-voices-web-v1" if OS.has_feature("web") else PrivateAudio.bank_directory(private_audio_root, "pc-wilson-voices-v1")
var wilson_manifest: Dictionary = {}
var wilson_lookup: Dictionary = {} # canonical_text -> cue_id
var wilson_prefixes: Array[Dictionary] = [] # [{id, canon}]
var wilson_streams: Dictionary = {} # "style:cue_id" -> AudioStreamWAV
var wilson_player: AudioStreamPlayer
var active_wilson_cue := ""
var active_wilson_style := ""
var active_wilson_text := ""
var last_wilson_spoken_key := ""
var _wilson_due := false     # a recording of the line on screen is coming, but not yet known which
var _heard: Dictionary = {}  # player -> the recording last asked about, and how far the listener has got
var _wilson_fade_tween: Tween = null
var turret: AudioStreamPlayer
var loop_transitions: Array[Dictionary] = []
var loop_states := {"engine":false,"turret":false}
var last_event_id := 0
var last_frame := -1
var epoch := 0
var failure := ""
var delivered := 0
var suppressed := 0
var receipts: Array[Dictionary] = []
const FrontendMusic = preload("res://scripts/pc_frontend_music.gd")
const SunoMusic = preload("res://scripts/pc_suno_music.gd")
var music_bank := FrontendMusic.new()
var prefer_independent_music := true
var music_source_program := ""
var music: AudioStreamPlayer
var music_tail: AudioStreamPlayer
var music_completed := false
var music_started := false
var music_transition := 0.0
var music_tail_gain := 0.0
const MUSIC_DUCK_ATTACK := 0.01
const MUSIC_DUCK_RELEASE := 0.35
var _music_duck_gain := 1.0
var focus_muted := false
# Program changes pass through up to about 3 s of unrecognised frames (210 at
# END to START in the combat-loss trace). The score holds across that gap, so
# the next screen crossfades and a matching screen (a result stinger's ending)
# continues instead of restarting.
const MUSIC_GAP_HOLD_MSEC := 4000
var music_gap_until := 0
# A crisis interlude returns to the same encounter arrangement where it left
# off, not from its opening bars.
var crisis_return_track := ""
var crisis_return_position := 0.0
var music_mix := 70
var music_context := ""
var music_track := ""
var music_allowed := false
var music_context_enabled := false
var music_starts := 0
var music_resume_position := 0.0
var transport_muted := false
var source_paused := false
var mix := {"master":100,"effects":100,"voice":100,"motors":100}
var motor_volume := 1.0
var current_loops: Dictionary = {}
# Set by continue_timeline() until the resumed worker reports active again.
var continuing_timeline := false
# Whether the last accepted packet came from an attached SIM. Only a save made
# there resumes into the same program; a menu save's next SIM is a new mission.
var source_attached := false
const LIMITER_CEILING_DB := -1.0
var presentation_bus := ""
var hands_bus := ""   # Wilson with his hands over his face
# Optional private recordings never enter tracked assets or web bundles.
const RECORDED_EFFECT_FRAMES := {"cannon":115200,"machinegun":10560,"impact":134400,"smoke":62400,"engine":96000,"turret":96000}
var recorded_effect_directory := PrivateAudio.bank_directory(private_audio_root,"pc-recorded-effects-v1")
var recorded_effect_failure := ""
var recorded_effect_streams: Dictionary = {}
var recorded_effects_checked := false
const WorldAudio = preload("res://scripts/pc_world_audio.gd")
var world_audio = WorldAudio.new()
const SupplementalAudio = preload("res://scripts/pc_supplemental_audio.gd")
var supplemental = SupplementalAudio.new()
const AudioPolish = preload("res://scripts/pc_audio_polish.gd")
var polish = AudioPolish.new()

func _recorded_effect_error(reason:String) -> bool:
	if recorded_effect_failure.is_empty():
		recorded_effect_failure=reason
		push_warning("Private effects ignored: "+reason)
	return false

func _prewarm_recorded_effects() -> bool:
	if OS.has_feature("web") or recorded_effect_directory.is_empty():return false
	if recorded_effects_checked:return not recorded_effect_streams.is_empty()
	recorded_effects_checked=true
	var manifest_path:=recorded_effect_directory.path_join("manifest.json")
	if not FileAccess.file_exists(manifest_path):return false
	if FileAccess.get_size(manifest_path)>65536:return _recorded_effect_error("manifest too large")
	var parser:=JSON.new()
	if parser.parse(FileAccess.get_file_as_string(manifest_path))!=OK:return _recorded_effect_error("invalid manifest JSON")
	var manifest=parser.data
	if not manifest is Dictionary or manifest.get("schema")!=1 or manifest.get("kind")!="private authored recording effects" or not manifest.get("cues") is Dictionary:
		return _recorded_effect_error("invalid manifest")
	if manifest.cues.size()!=RECORDED_EFFECT_FRAMES.size():return _recorded_effect_error("six fixed effects required")
	for cue in manifest.cues:
		if cue not in RECORDED_EFFECT_FRAMES:return _recorded_effect_error("unsupported effect")
	var pending:Dictionary={}
	for cue:String in RECORDED_EFFECT_FRAMES:
		var entry=manifest.cues.get(cue)
		if not entry is Dictionary or entry.get("file")!=cue+".wav" or not entry.get("sha256") is String:
			return _recorded_effect_error("invalid entry: "+cue)
		var path:=recorded_effect_directory.path_join(cue+".wav")
		if not FileAccess.file_exists(path) or FileAccess.get_size(path)>2097152:return _recorded_effect_error("missing or oversized PCM: "+cue)
		if FileAccess.get_sha256(path)!=entry.sha256:return _recorded_effect_error("hash mismatch: "+cue)
		var stream:=AudioStreamWAV.load_from_file(path)
		if stream==null or stream.format!=AudioStreamWAV.FORMAT_16_BITS or stream.mix_rate!=48000 or stream.stereo or stream.data.size()!=int(RECORDED_EFFECT_FRAMES[cue])*2:
			return _recorded_effect_error("PCM format or duration differs: "+cue)
		stream.loop_mode=AudioStreamWAV.LOOP_FORWARD if cue in ["engine","turret"] else AudioStreamWAV.LOOP_DISABLED
		stream.loop_begin=0
		stream.loop_end=int(RECORDED_EFFECT_FRAMES[cue])
		pending[cue]=stream
	# Publish atomically, so a bad last file cannot leave a mixed partial bank.
	recorded_effect_streams=pending
	return true

func get_stream(cue:String) -> AudioStream:
	if polish.streams.has(cue): return polish.streams[cue]
	return recorded_effect_streams[cue] if recorded_effect_streams.has(cue) else super.get_stream(cue)

func _create_presentation_bus() -> void:
	# Limit only this PC presentation. Never modify Master or the range mixer.
	presentation_bus="PCPresentation_%s" % get_instance_id()
	AudioServer.add_bus()
	var index:=AudioServer.bus_count-1
	AudioServer.set_bus_name(index,presentation_bus)
	AudioServer.set_bus_send(index,"Master")
	var limiter:=AudioEffectHardLimiter.new()
	limiter.ceiling_db=LIMITER_CEILING_DB
	limiter.pre_gain_db=0.0
	limiter.release=0.1
	AudioServer.add_bus_effect(index,limiter)
	for player in [engine,voice,turret,music,music_tail,wilson_player]+effects:
		if is_instance_valid(player):
			player.bus=presentation_bus

## Behind his hands Wilson is muffled, by a low-pass made the first time he hides his face.
func _wilson_bus(pose: int) -> StringName:
	if pose != 2 or presentation_bus.is_empty(): return presentation_bus
	if hands_bus.is_empty():
		hands_bus=presentation_bus+"_hands"
		AudioServer.add_bus()
		var index:=AudioServer.bus_count-1
		AudioServer.set_bus_name(index,hands_bus)
		AudioServer.set_bus_send(index,presentation_bus)
		var palms:=AudioEffectLowPassFilter.new()
		palms.cutoff_hz=1800.0
		AudioServer.add_bus_effect(index,palms)
	return hands_bus

func _exit_tree() -> void:
	super._exit_tree()
	for bus in [hands_bus,presentation_bus]:
		var index:=AudioServer.get_bus_index(bus)
		if index>0: AudioServer.remove_bus(index)
	hands_bus=""
	presentation_bus=""

func set_mix(settings: Dictionary) -> bool:
	for key in ["master","effects","voice","motors"]:
		if not settings.has(key): return false
	for key in settings:
		if key not in ["master","effects","voice","motors","music"] and key not in EFFECT_CUES and key not in WorldAudio.CUES and key not in SupplementalAudio.CHANNELS: return false
		if not _integer(settings[key]) or settings[key]<0 or settings[key]>100: return false
	if settings.has("music"): music_mix=int(settings.music)
	# Legacy four/five-channel callers retain individual choices already made.
	# Old preference files acquire 100% cue defaults in pc_audio_menu.gd.
	for key in settings: mix[key]=int(settings[key])
	for cue in EFFECT_CUES: cue_volumes[cue]=float(mix.get(cue,100))/100.0
	volume=0.65*float(mix.master)/100.0
	effects_volume=float(mix.effects)/100.0
	voice_volume=float(mix.voice)/100.0
	motor_volume=float(mix.motors)/100.0
	if voice==null or turret==null: return true # launch preferences precede _ready
	# Adjust existing streams immediately, without replaying consumed events or
	# changing the original mute gate, frame sequence, source channels or clocks.
	refresh_effect_gains()
	_level_voice()
	if is_instance_valid(wilson_player):
		wilson_player.volume_db=_wilson_volume_db()
	if volume*voice_volume==0:
		_remember_playback(voice)
		voice.stop()
		stop_wilson()
	_sync_loops(current_loops)
	_sync_music()
	world_audio.refresh()
	supplemental.refresh()
	return true

func _ready() -> void:
	super._ready()
	if _prewarm_recorded_effects():engine.stream=recorded_effect_streams.engine
	radio_catalogue=JSON.parse_string(FileAccess.get_file_as_string("res://data/pc_radio_voice_script.json")).cues
	crew_catalogue = JSON.parse_string(FileAccess.get_file_as_string("res://data/pc_crew_voice_script.json")).cues
	crew_catalogue.merge(JSON.parse_string(FileAccess.get_file_as_string("res://data/pc_bearing_voice_script.json")).cues)
	crew_catalogue.merge(JSON.parse_string(FileAccess.get_file_as_string("res://data/pc_damage_voice_script.json")).cues)
	crew_catalogue.merge(JSON.parse_string(FileAccess.get_file_as_string("res://data/pc_warning_voice_script.json")).cues)
	crew_catalogue.merge(JSON.parse_string(FileAccess.get_file_as_string("res://data/pc_remaining_voice_script.json")).cues)
	turret = AudioStreamPlayer.new()
	add_child(turret)
	var loaded_turret: Variant = recorded_effect_streams.turret if recorded_effect_streams.has("turret") else load("res://assets/audio/turret.wav")
	if loaded_turret is AudioStreamWAV:
		var stream := (loaded_turret if recorded_effect_streams.has("turret") else loaded_turret.duplicate()) as AudioStreamWAV
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		# Imported WAV data can be QOA, so byte count is not a PCM frame count.
		stream.loop_end = roundi(stream.get_length()*stream.mix_rate)
		turret.stream = stream
	music=AudioStreamPlayer.new()
	add_child(music)
	music.finished.connect(func(): music_completed=true)
	music_tail=AudioStreamPlayer.new()
	add_child(music_tail)
	wilson_player=AudioStreamPlayer.new()
	# The browser plays sounds as samples by default, and no bus effect reaches a sample: nothing would muffle him behind his hands.
	if OS.has_feature("web"): wilson_player.playback_type=AudioServer.PLAYBACK_TYPE_STREAM
	add_child(wilson_player)
	_load_wilson_bank()
	_create_presentation_bus()
	world_audio.setup(self)
	supplemental.setup(self)
	polish.setup(self)
	set_mix(mix)
	# Verify and decode local frontend music before the first frontend frame.
	var independent_bank:=SunoMusic.new()
	if prefer_independent_music and FileAccess.file_exists(independent_bank.directory.path_join("manifest.json")):
		music_bank=independent_bank
	music_bank.prewarm()
	if not music_bank.failure.is_empty(): push_warning(music_bank.failure)
	if OS.has_feature("web") and music_bank.independent and music_bank.failure.is_empty() and music_bank.failures.is_empty():
		print("PC_SCORE_READY: %d verified PCM streams"%music_bank.streams.size())

## The original's own sounds. Colonel Wilson's voice is not one of them: he speaks between battles, when every frame of the
## original reports its sound off, and he ends with his page.
func _stop_source_audio() -> void:
	world_audio.stop()
	supplemental.stop()
	active_voice_cue=""
	active_voice_speaker=-1
	active_voice_text=""
	super.stop_all()
	if is_instance_valid(turret):
		_remember_playback(turret)
		turret.stop()

func stop_all() -> void:
	_stop_source_audio()
	stop_wilson()
	music_allowed=false
	music_context_enabled=false
	music_started=false
	if is_instance_valid(music_tail):
		_remember_playback(music_tail)
		music_tail.stop()
	music_transition=0.0
	if is_instance_valid(music):
		_remember_playback(music)
		music.stop()

func set_music_mix(value: int) -> bool:
	if value<0 or value>100: return false
	music_mix=value
	if mix.has("music"): mix.music=value
	_sync_music()
	return true

func music_context_for_frame(source: Image, program: Dictionary, presentation: Dictionary, state: Variant=null) -> String:
	if source==null or source.get_size()!=Vector2i(320,200) or source.get_format()!=Image.FORMAT_RGB8: return ""
	music_source_program=str(program.get("name",""))
	var context:=music_bank.context_for_frame(source,program,presentation)
	if context.is_empty() and program.get("name")=="SIM": context=music_bank.gameplay_context(state,program)
	return context

func apply_music_context(context: String, enabled: bool, paused: bool=false) -> void:
	# Source-visible screen or accepted event only, never hidden world state.
	var caller_enabled := enabled and not paused
	music_context_enabled = caller_enabled
	var selected := context if context in music_bank.contexts else ""
	if music_bank.independent and music_source_program=="SIM" and not music_bank.game_enabled and (selected!="death" or music_bank.source_active): enabled=false
	if not selected.is_empty() or not enabled or paused: music_gap_until=0
	elif not music_context.is_empty() and music_allowed:
		if music_gap_until==0: music_gap_until=Time.get_ticks_msec()+MUSIC_GAP_HOLD_MSEC
		if Time.get_ticks_msec()<music_gap_until:
			_sync_music()
			return
	if selected!=music_context:
		if is_instance_valid(music_tail): music_tail.stop()
		music_transition=0.0
		if music_bank.independent and is_instance_valid(music) and is_instance_valid(music_tail) and music.playing and music_allowed and enabled and not paused and not selected.is_empty() and not transport_muted and not focus_muted:
			music_tail.stream=music.stream
			var current_duck := _music_duck_gain if music_bank.independent else 1.0
			music_tail_gain=db_to_linear(music.volume_db)/maxf(0.00001,current_duck)
			music_tail.volume_db=music.volume_db
			music_tail.play(music.get_playback_position())
			_remember_playback(music_tail)
			music_transition=0.6
		var leaving_track := music_track
		var leaving_position := music.get_playback_position() if is_instance_valid(music) and music.playing else music_resume_position
		if is_instance_valid(music):
			_remember_playback(music)
			music.stop()
		music_context=selected
		music_track=music_bank.track_for_context(selected) if not selected.is_empty() else ""
		music_resume_position=0.0
		if selected=="crisis" and leaving_track in ["battle","battle_flank","battle_pressure"]:
			crisis_return_track=leaving_track
			crisis_return_position=leaving_position
		elif selected!="crisis":
			if music_track==crisis_return_track and not music_track.is_empty(): music_resume_position=crisis_return_position
			crisis_return_track=""
			crisis_return_position=0.0
		music_completed=false
		music_started=false
	music_allowed=enabled and not paused and not selected.is_empty()
	_sync_music()

func _sync_music() -> void:
	if not is_instance_valid(music): return
	var active := music_allowed and not transport_muted and not focus_muted and failure.is_empty() and volume*music_mix>0
	if not active:
		music_tail.stop()
		music_transition=0.0
		if music.playing:
			music_resume_position=music.get_playback_position()
			music_started=false
			_remember_playback(music)
			music.stop()
		return
	# AudioServer can report stopped before the finished signal is delivered.
	# Latch a naturally completed one-shot instead of restarting it that frame.
	if not music.playing and music_started and music.stream is AudioStreamWAV and music.stream.loop_mode==AudioStreamWAV.LOOP_DISABLED:
		music_completed=true
	if not music.playing and music_completed:
		var next:=music_bank.followup_track(music_track)
		if next.is_empty(): return
		music_track=next
		music_completed=false
		music_started=false
		music_resume_position=0.0
		music_transition=0.6
	var duck:=_music_duck_gain if music_bank.independent else 1.0
	var fade:=clampf(1.0-music_transition/0.6,0.0,1.0)
	# Equal-power crossfade avoids the -3 dB midpoint dip while keeping the exact 0.6 s window.
	var attack:=1.0 if music_track.begins_with("stinger_") else sin(fade*PI*0.5)
	music.volume_db=linear_to_db(maxf(0.00001,volume*float(music_mix)/100.0*0.30*duck*attack))
	if music_tail.playing:
		var release:=cos(fade*PI*0.5)
		music_tail.volume_db=linear_to_db(maxf(0.00001,minf(music_tail_gain,volume*float(music_mix)/100.0*0.30)*duck*release))
	if music.playing: return
	var stream := music_bank.get_stream(music_track)
	if stream==null: return
	var length := stream.get_length()
	if not is_finite(length) or length <= 0.0: return
	var resume_at := maxf(0.0, music_resume_position) if is_finite(music_resume_position) else 0.0
	if stream is AudioStreamWAV and stream.loop_mode == AudioStreamWAV.LOOP_DISABLED:
		if resume_at >= length:
			music_completed = true
			var next := music_bank.followup_track(music_track)
			if next.is_empty(): return
			music_track = next
			music_completed = false
			music_started = false
			music_resume_position = 0.0
			music_transition = 0.6
			stream = music_bank.get_stream(music_track)
			if stream == null: return
			length = stream.get_length()
			if not is_finite(length) or length <= 0.0: return
			resume_at = 0.0
	elif stream is AudioStreamWAV and stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and stream.mix_rate > 0 and resume_at >= length:
		var loop_start := clampf(float(stream.loop_begin) / float(stream.mix_rate), 0.0, maxf(0.0, length - 0.001))
		var loop_span := length - loop_start
		resume_at = loop_start + fmod(resume_at - loop_start, loop_span) if loop_span > 0.0 else 0.0
	elif resume_at >= length:
		resume_at = fmod(resume_at, length)
	music.stream=stream
	music.play(resume_at)
	music_started=true
	_remember_playback(music)
	music_starts+=1
	if OS.has_feature("web") and music_bank.independent:
		print("PC_SCORE_PLAYING: context=%s track=%s playing=%s"%[music_context,music_track,music.playing])

func _process(delta: float) -> void:
	world_audio.maintain()
	supplemental.refresh()
	if not music_bank.independent: return
	var step := minf(delta,0.05)
	music_transition=maxf(0.0,music_transition-step)
	if music_transition==0.0 and music_tail.playing: music_tail.stop()
	var speaking := (voice.playing or (is_instance_valid(wilson_player) and wilson_player.playing)) and volume*voice_volume>0.0
	var duck_target := 0.32 if speaking else 1.0
	var rate := (1.0-0.32)/(MUSIC_DUCK_ATTACK if speaking else MUSIC_DUCK_RELEASE)
	_music_duck_gain=move_toward(_music_duck_gain,duck_target,rate*maxf(delta,0.0))
	_sync_music()

func set_focus_muted(value: bool) -> void:
	if focus_muted==value: return
	focus_muted=value
	if value:
		_stop_source_audio()
		stop_wilson()
	_sync_loops(current_loops)
	_sync_music()

func set_transport_muted(value: bool) -> void:
	if transport_muted==value: return
	transport_muted=value
	if value:
		_stop_source_audio()
		stop_wilson()
	_sync_loops(current_loops)
	_sync_music()

func set_source_paused(value: bool) -> void:
	if source_paused==value: return
	source_paused=value
	if value:
		_stop_source_audio()
		stop_wilson()
	_sync_loops(current_loops)

func reset_timeline() -> void:
	# Use only after a successful host restore, before applying its first packet.
	stop_all()
	world_audio.reset_source_timeline()
	last_event_id=0
	last_frame=-1
	epoch=0
	last_crew_message=0
	last_radio_message=0
	last_voice=""
	active_voice_cue=""
	active_voice_speaker=-1
	active_voice_text=""
	last_wilson_spoken_key=""
	delivered=0
	suppressed=0
	receipts.clear()
	loop_transitions.clear()
	loop_states={"engine":false,"turret":false}
	current_loops={}
	muted=true
	music_context=""
	music_track=""
	music_allowed=false
	music_context_enabled=false
	music_resume_position=0.0
	music_completed=false
	_music_duck_gain=1.0
	music_started=false
	music_source_program=""
	music_bank.reset_score()
	music_gap_until=0
	crisis_return_track=""
	crisis_return_position=0.0
	continuing_timeline=false
	source_attached=false
	# A protocol failure remains latched. Restore is not a validation bypass.

func continue_timeline() -> void:
	# A save restarts the original worker without rewinding the guest. Its
	# audio observer restarts at epoch 0 / id 0, so the bookkeeping resets,
	# but sounds already started present frames already played and keep
	# playing. Loops, mute, music and counters stay as the source left them.
	last_event_id=0
	last_frame=-1
	epoch=0
	last_crew_message=0
	last_radio_message=0
	receipts.clear()
	loop_transitions.clear()
	continuing_timeline=source_attached
	# The score keeps its holds and outcome: the resumed worker continues the
	# original frame count from the checkpoint, so nothing is rebased.
	# The resumed worker restarts event ids either way, so rocket identity always
	# resets; a menu save also starts the next mission's cow timeline afresh.
	if continuing_timeline: world_audio.continue_source_timeline()
	else: world_audio.reset_source_timeline()

func play(cue: String, override_stream: AudioStream = null) -> void:
	if not transport_muted and not focus_muted and not source_paused:
		var low := cue.to_lower()
		if low in ["cannon", "maingun", "fire", "sabot", "heat", "rocketlaunch"]:
			last_combat_impulse_kind = "cannon"
			last_combat_impulse_ms = Time.get_ticks_msec()
			last_combat_impulse_strength = 1.0
		elif "hit" in low or "explo" in low or "impact" in low or "damage" in low or "boom" in low:
			last_combat_impulse_kind = "hit"
			last_combat_impulse_ms = Time.get_ticks_msec()
			last_combat_impulse_strength = 1.15
		elif "mg" in low or "coax" in low or "machine" in low:
			last_combat_impulse_kind = "mg"
			last_combat_impulse_ms = Time.get_ticks_msec()
			last_combat_impulse_strength = 0.85
		super.play(cue,override_stream)

func effect_gain(cue: String) -> float:
	if cue=="rocketlaunch": return volume*effects_volume*0.6*float(mix.get("missileflight",100))/100.0
	return super.effect_gain(cue)

## Of the 452 recordings the crew speak in the original game, thirteen lie 4 to 8 dB under the middle one ("we are out of fuel"). Each is
## played this much louder, in dB, which leaves it 2.5 dB under the middle. tests/test_pc_crew_voice.py measures them all.
const QUIET_CALLS := {"pc_out_of_fuel": 5.4, "pc_slope_too_steep": 4.7, "pc_not_amphibious": 3.7, "pc_radio_complete": 2.8, "pc_mission_n": 2.8,
	"pc_destroyed_e": 2.6, "pc_destroyed_k": 2.6, "pc_destroyed_q": 2.6, "pc_speed_a": 2.5, "pc_radio_abort": 2.3, "loaded": 2.2,
	"pc_destroyed_r": 2.0, "pc_main_gun_damaged": 1.9}

func _level_voice() -> void:
	if not is_instance_valid(voice): return
	# Only the recording that was measured: another reading of the same line has a level of its own.
	var quiet: bool = QUIET_CALLS.has(last_voice) and voice.stream == get_stream("voice_" + last_voice)
	voice.volume_db = linear_to_db(maxf(0.00001, volume * voice_volume * 0.8)) + (float(QUIET_CALLS[last_voice]) if quiet else 0.0)

func speak(cue: String) -> void:
	if not transport_muted and not focus_muted and not source_paused:
		active_voice_cue=cue
		active_voice_speaker=-1
		active_voice_text=""
		super.speak(cue)
		_level_voice()

func speak_attributed(cue: String, speaker: int, text: String = "") -> void:
	if not transport_muted and not focus_muted and not source_paused:
		active_voice_cue=cue
		active_voice_speaker=speaker
		active_voice_text=text
		var low := cue.to_lower()
		var now_ms := Time.get_ticks_msec()
		var recent_hit := last_combat_impulse_ms >= 0 and (now_ms - last_combat_impulse_ms) < 350 and last_combat_impulse_kind == "hit"
		if not recent_hit:
			if low.begins_with("pc_hit_") or low == "hit":
				last_combat_impulse_kind = "hit"
				last_combat_impulse_ms = now_ms
				last_combat_impulse_strength = 1.15
			elif "damaged" in low or "destroyed" in low or "really_bad" in low or "overheat" in low or "inoperable" in low:
				if not low.begins_with("pc_destroyed_") and not low.begins_with("pc_convoy_"):
					last_combat_impulse_kind = "damage"
					last_combat_impulse_ms = now_ms
					last_combat_impulse_strength = 0.95
		super.speak(cue)
		_level_voice()

func active_combat_impulse() -> Dictionary:
	if last_combat_impulse_ms < 0 or last_combat_impulse_kind.is_empty():
		return {}
	var age := float(Time.get_ticks_msec() - last_combat_impulse_ms) * 0.001
	if age < 0.0 or age > 0.60:
		return {}
	return {"kind": last_combat_impulse_kind, "age": age, "strength": last_combat_impulse_strength}

func active_engine_motion() -> Dictionary:
	var eng: Dictionary = current_loops.get("engine", {})
	if eng.is_empty():
		return {}
	var active_e := bool(eng.get("active", false))
	var amp_ref := maxf(1.0, float(eng.get("amplitude_reference", 1.0)))
	var lvl := clampf(float(eng.get("amplitude", 0.0)) / amp_ref, 0.0, 1.0) if active_e else 0.0
	return {"engine_active": active_e, "engine_level": lvl}

## How far into a recording the listener will be when a picture drawn now is on the screen, one refresh later. The mixer works
## ahead of the loudspeaker and reports in steps, so a mouth that follows get_playback_position() alone moves early and unevenly.
func _heard_position(player: AudioStreamPlayer, cue: String) -> float:
	var raw := player.get_playback_position()
	var last: Dictionary = _heard.get(player.name, {})
	if last.get("cue", "") != cue or raw < float(last.raw) - 0.05:
		var refresh := DisplayServer.screen_get_refresh_rate()       # 0 or less where there is no screen
		last = {"cue": cue, "at": 0.0, "ahead": (1.0 / refresh if refresh > 0.0 else 0.0) - AudioServer.get_output_latency()}
		_heard[player.name] = last
	last.raw = raw
	last.at = clampf(raw + AudioServer.get_time_since_last_mix() + float(last.ahead), float(last.at), player.stream.get_length())
	return last.at

func active_voice_state() -> Dictionary:
	var c_imp := active_combat_impulse()
	var eng_m := active_engine_motion()
	var playing := not muted and voice_enabled and not transport_muted and not focus_muted and not source_paused and volume * voice_volume > 0.0 and is_instance_valid(voice) and voice.playing
	if not playing:
		return {"playing": false, "cue": "", "position": 0.0, "duration": 0.0, "speaker": -1, "text": "", "combat_impulse": c_imp, "engine_motion": eng_m}
	var dur := voice.stream.get_length() if voice.stream != null else 0.0
	return {
		"playing": true,
		"cue": active_voice_cue if not active_voice_cue.is_empty() else last_voice,
		"position": _heard_position(voice, active_voice_cue),
		"duration": dur,
		"speaker": active_voice_speaker,
		"text": active_voice_text,
		"combat_impulse": c_imp,
		"engine_motion": eng_m,
	}

static func _canonical_wilson_text(text: String) -> String:
	var s := text.strip_edges()
	while s.begins_with("\""): s = s.substr(1).strip_edges()
	while s.ends_with("\""): s = s.substr(0, s.length() - 1).strip_edges()
	var parts := s.split(" ", false)
	s = " ".join(parts).to_lower()
	s = s.replace("all all three", "all three")
	s = s.replace("this a mission", "this is a mission")
	s = s.replace("communcations", "communications")
	s = s.replace("compelete", "complete")
	s = s.replace("recieved", "received")
	s = s.replace("in tact", "intact")
	s = s.replace("there's on thing", "there's one thing")
	s = s.replace("what are you..an idiot", "what are you... an idiot")
	# Two lines of one page run to the edge of the screen, past the last column that is read.
	s = s.replace("good guys hel other", "good guys help other").replace("don't blast the into", "don't blast them into")
	return s

func _load_wilson_bank() -> void:
	wilson_manifest.clear()
	wilson_lookup.clear()
	wilson_prefixes.clear()
	if wilson_directory.is_empty(): return
	var mpath := wilson_directory.path_join("manifest.json")
	if not FileAccess.file_exists(mpath): return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(mpath))
	if not parsed is Dictionary or int(parsed.get("schema", 0)) != 1 or not parsed.get("banks") is Dictionary:
		return
	wilson_manifest = parsed
	var classic_bank: Dictionary = parsed.banks.get("classic", {})
	var seen_canon := {}
	for cue_id: String in classic_bank:
		var entry: Dictionary = classic_bank[cue_id]
		var texts: Array = entry.get("match_texts", [])
		for raw_t in texts:
			var canon := _canonical_wilson_text(str(raw_t))
			if canon.is_empty(): continue
			wilson_lookup[canon] = cue_id
			if not seen_canon.has(canon):
				seen_canon[canon] = true
				wilson_prefixes.append({"id": cue_id, "canon": canon})

func wilson_cue_for_dialogue(dialogue: String) -> String:
	if wilson_manifest.is_empty(): return ""
	var canon := _canonical_wilson_text(dialogue)
	if canon.is_empty(): return ""
	if wilson_lookup.has(canon):
		return str(wilson_lookup[canon])
	if canon.length() < 14:
		return ""
	var matched_id := ""
	for row in wilson_prefixes:
		if str(row.canon).begins_with(canon):
			var cid := str(row.id)
			if matched_id.is_empty():
				matched_id = cid
			elif matched_id != cid:
				return ""
	return matched_id

func _get_wilson_stream(cue_id: String, style: String) -> AudioStream:
	var bank_name := "ega" if style == "ega" else "classic"
	var cache_key := bank_name + ":" + cue_id
	if wilson_streams.has(cache_key):
		return wilson_streams[cache_key]
	if wilson_directory.is_empty() or wilson_manifest.is_empty(): return null
	var bank: Dictionary = wilson_manifest.get("banks", {}).get(bank_name, {})
	if not bank.has(cue_id): return null
	var entry: Dictionary = bank[cue_id]
	var rel := str(entry.get("file", ""))
	if rel.is_empty() or ".." in rel: return null
	var full_path := wilson_directory.path_join(rel)
	if not FileAccess.file_exists(full_path): return null
	var expected_sha := str(entry.get("sha256", ""))
	if not expected_sha.is_empty() and FileAccess.get_sha256(full_path) != expected_sha:
		return null
	var stream: AudioStream = AudioStreamOggVorbis.load_from_file(full_path) if rel.ends_with(".ogg") else AudioStreamWAV.load_from_file(full_path)
	if stream == null: return null
	if wilson_streams.size() >= 24:
		wilson_streams.erase(wilson_streams.keys()[0])
	wilson_streams[cache_key] = stream
	return stream

func _cancel_wilson_fade() -> void:
	if _wilson_fade_tween != null and is_instance_valid(_wilson_fade_tween):
		_wilson_fade_tween.kill()
	_wilson_fade_tween = null

func speak_wilson(cue_id: String, style: String) -> bool:
	if cue_id.is_empty() or not is_instance_valid(wilson_player): return false
	if not _wilson_may_speak(): return false
	var bank_name := "ega" if style == "ega" else "classic"
	var stream := _get_wilson_stream(cue_id, bank_name)
	if stream == null: return false
	var bank: Dictionary = wilson_manifest.get("banks", {}).get(bank_name, {})
	var spoken_text := str(bank.get(cue_id, {}).get("spoken_text", ""))
	_cancel_wilson_fade()
	wilson_player.stop()
	wilson_player.stream = stream
	active_wilson_cue = cue_id
	active_wilson_style = bank_name
	active_wilson_text = spoken_text
	wilson_player.volume_db = _wilson_volume_db()
	wilson_player.play()
	_remember_playback(wilson_player)
	return true

## His lines were recorded anywhere from -26 to -12 dB, and a soft one was lost after a loud one. Each comes six tenths of the
## way to the middle of the two voices, which leaves the acting in.
func _wilson_volume_db() -> float:
	var line: Dictionary = wilson_manifest.get("banks", {}).get(active_wilson_style, {}).get(active_wilson_cue, {})
	return linear_to_db(maxf(0.00001, volume * voice_volume)) + clampf(0.6 * (-16.4 - float(line.get("rms_dbfs", -16.4))), -3.0, 7.0)

func stop_wilson(soft := false) -> void:
	_cancel_wilson_fade()
	if is_instance_valid(wilson_player) and wilson_player.playing:
		_remember_playback(wilson_player)
		if soft and is_inside_tree():
			var tw := create_tween()
			_wilson_fade_tween = tw
			tw.tween_property(wilson_player, "volume_db", -48.0, 0.035)
			tw.tween_callback(func():
				if is_instance_valid(wilson_player):
					wilson_player.stop()
				_wilson_fade_tween = null
			)
		else:
			wilson_player.stop()
	active_wilson_cue = ""
	active_wilson_style = ""
	active_wilson_text = ""

func _wilson_may_speak() -> bool:
	return voice_enabled and not transport_muted and not focus_muted and not source_paused and volume * voice_volume > 0.0

func sync_wilson_dialogue(dialogue: String, style: String, pose: int) -> void:
	if is_instance_valid(wilson_player) and not presentation_bus.is_empty(): wilson_player.bus = _wilson_bus(pose)
	var cue_id := wilson_cue_for_dialogue(dialogue)
	_wilson_due = cue_id.is_empty() and _wilson_line_begins(dialogue)
	if cue_id.is_empty():
		return
	var bank_name := "ega" if style == "ega" else "classic"
	var trigger_key := bank_name + ":" + cue_id
	if trigger_key == last_wilson_spoken_key or not _wilson_may_speak():   # a page that comes up while he is muted is spoken later
		return
	last_wilson_spoken_key = trigger_key
	speak_wilson(cue_id, bank_name)

## True while the typed words could still be several recorded lines: his lips wait for the voice.
func _wilson_line_begins(dialogue: String) -> bool:
	if not _wilson_may_speak(): return false
	var canon := _canonical_wilson_text(dialogue)
	return not canon.is_empty() and wilson_prefixes.any(func(row): return str(row.canon).begins_with(canon))

func clear_wilson_dialogue() -> void:
	_wilson_due = false
	stop_wilson(true)
	last_wilson_spoken_key = ""

func active_wilson_voice_state() -> Dictionary:
	var playing := _wilson_may_speak() and is_instance_valid(wilson_player) and wilson_player.playing
	if not playing or active_wilson_cue.is_empty():
		return {"playing": false, "due": _wilson_due, "cue": "", "position": 0.0, "duration": 0.0, "speaker": -1, "text": ""}
	var dur := wilson_player.stream.get_length() if wilson_player.stream != null else 0.0
	var timing_key := "wilson_%s_%s" % [active_wilson_style, active_wilson_cue.trim_prefix("wilson_")]
	return {
		"playing": true,
		"cue": timing_key,
		"cue_id": active_wilson_cue,
		"style": active_wilson_style,
		"position": _heard_position(wilson_player, timing_key),
		"duration": dur,
		"speaker": 99,
		"text": active_wilson_text,
	}

func release_streams() -> void:
	world_audio.release()
	supplemental.release()
	polish.release()
	super.release_streams()
	if is_instance_valid(turret): turret.stream = null
	if is_instance_valid(music): music.stream=null
	if is_instance_valid(music_tail): music_tail.stop();music_tail.stream=null
	music_allowed=false
	music_context_enabled=false
	music_context=""
	music_track=""
	music_bank.streams.clear()
	recorded_effect_streams.clear()
	stop_wilson()
	if is_instance_valid(wilson_player): wilson_player.stream=null
	wilson_streams.clear()

func _valid_loops(loops) -> bool:
	if not loops is Dictionary: return false
	for name in loops:
		if name not in ["engine", "turret"]: return false
		var loop = loops[name]
		if not loop is Dictionary or not loop.get("active") is bool: return false
		for key in ["channel", "ticks", "program", "period", "amplitude", "idle_period", "amplitude_reference"]:
			if not _integer(loop.get(key)) or int(loop[key]) < 0 or int(loop[key]) > 65535: return false
		if int(loop.channel) > 3 or int(loop.idle_period) < 1 or int(loop.amplitude_reference) < 1: return false
		if loop.active and (int(loop.ticks) == 0 or int(loop.period) == 0 or int(loop.amplitude) == 0): return false
	return true

func _sync_loops(loops: Dictionary) -> void:
	current_loops=loops
	if engine == null or turret == null: return
	for name in ["engine", "turret"]:
		var player: AudioStreamPlayer = engine if name == "engine" else turret
		var source: Dictionary = loops.get(name,{})
		var active := not muted and not transport_muted and not focus_muted and not source_paused and volume*motor_volume*cue_gain(name)>0 and bool(source.get("active",false))
		if active != bool(loop_states[name]):
			loop_transitions.append({"name":name,"active":active,"frame":last_frame,"epoch":epoch})
			if loop_transitions.size() > 64: loop_transitions.pop_front()
		loop_states[name] = active
		if not active:
			_remember_playback(player)
			player.stop()
			continue
		# Presentation-only timbre: actual original tone period and amplitude,
		# never speed, input keys, tank pose or substitute acceleration rules.
		player.pitch_scale = clampf(float(source.idle_period)/float(source.period),0.25,4.0)
		var level := clampf(float(source.amplitude)/float(source.amplitude_reference),0.0,1.0)
		player.volume_db = linear_to_db(maxf(0.00001,volume*motor_volume*cue_gain(name)*level*(0.08 if name == "engine" else 0.10)))
		if not player.playing:
			player.play()
			_remember_playback(player)

func _integer(value) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value))

func _valid_sound(event: Dictionary) -> bool:
	if int(event.ip)!=0x9107: return false
	var request:=int(event.value)
	var mapped: bool = request in REQUEST_CALLS and int(event.return_ip) in REQUEST_CALLS[request]
	var expected = REQUEST_SAMPLES[request] if mapped else null
	return event.get("sample")==expected and event.get("voice")==VOICES.get(expected)

func _valid_readiness(event: Dictionary) -> bool:
	for key in ["completion_frame", "text_sequence", "text_draw_sequence", "text_return_ip", "text_pointer"]:
		if not _integer(event.get(key)) or int(event[key]) < 0: return false
	if int(event.ip) != 0x35ee or int(event.value) != 0 or int(event.text_return_ip) != 0x55df or int(event.text_pointer) != 0x0aca:
		return false
	if int(event.text_draw_sequence) <= int(event.text_sequence): return false
	var delay := int(event.frame)-int(event.completion_frame)
	if delay < 0 or delay > MAX_AGE_FRAMES: return false
	var digest = event.get("text_pixel_sha256")
	if not digest is String or digest.length() != 64: return false
	for i in digest.length():
		if digest[i] not in "0123456789abcdef": return false
	return true

func _valid_crew(event: Dictionary) -> bool:
	if not _integer(event.get("message_id")) or int(event.message_id) < 1: return false
	if event.get("voice") not in crew_catalogue: return false
	var cue: Dictionary=crew_catalogue[event.voice]
	var warning := cue.has("assignment_ip")
	if not _integer(event.get("speaker")) or int(event.speaker)!=(int(cue.speaker) if warning else 3): return false
	if event.get("text") != cue.caption: return false
	var bearing: bool = event.voice.begins_with("pc_hit_")
	var expected_ip: int=int(cue.assignment_ip) if warning else (0x3d6a if bearing else 0x3dd2)
	if int(event.ip) != expected_ip or int(event.return_ip) != 0 or int(event.value) != 0:
		return false
	var count: int=int(cue.get("parts_count",2))
	if warning and cue.has("source_variants"): count=cue.source_variants[0].size()
	return _valid_message_parts(event.get("parts"),count,cue.get("source_variants"))

func _valid_radio(event: Dictionary) -> bool:
	if not _integer(event.get("message_id")) or int(event.message_id)<1: return false
	if event.get("voice") not in radio_catalogue or event.get("speaker")!=null: return false
	var cue: Dictionary=radio_catalogue[event.voice]
	if event.get("text")!=cue.caption or not cue.assignment_ips.any(func(ip):return int(ip)==int(event.ip)): return false
	if int(event.return_ip)!=0 or int(event.value)!=0: return false
	return _valid_message_parts(event.get("parts"),1,cue.get("source_variants"))

func _valid_message_parts(parts, count: int, variants) -> bool:
	if not parts is Array or parts.size()!=count: return false
	var previous: Array = []
	var pointers: Array = []
	for part in parts:
		if not part is Dictionary: return false
		for field in ["draw_sequence", "source_pointer"]:
			if not _integer(part.get(field)) or int(part[field]) < 1: return false
		if int(part.source_pointer) > 65535: return false
		pointers.append(int(part.source_pointer))
		var rect = part.get("rect")
		if not rect is Array or rect.size() != 4: return false
		for value in rect:
			if not _integer(value) or int(value) < 0: return false
		if int(rect[2]) < 1 or int(rect[3]) < 1 or int(rect[0])+int(rect[2]) > 320 or int(rect[1])+int(rect[3]) > 200:
			return false
		if not previous.is_empty() and (int(rect[0]) != int(previous[0])+int(previous[2]) or int(rect[1]) != int(previous[1]) or int(rect[3]) != int(previous[3])):
			return false
		previous = rect
		var digest = part.get("pixel_sha256")
		if not digest is String or digest.length() != 64: return false
		for i in digest.length():
			if digest[i] not in "0123456789abcdef": return false
	if variants!=null and not variants.any(func(variant): return variant.map(func(p): return int(p))==pointers): return false
	return true

func _reject(reason: String) -> bool:
	failure = reason
	muted = true
	stop_all()
	return false

func apply_audio(packet: Dictionary) -> bool:
	if not failure.is_empty(): return false
	# Validate the entire envelope before allowing any audible side effect.
	for key in ["schema", "frame", "epoch", "last_id"]:
		if not _integer(packet.get(key)) or int(packet[key]) < 0: return _reject("Invalid audio envelope: " + key)
	if int(packet.schema) != 3 or not packet.get("active") is bool or not packet.get("enabled") is bool:
		return _reject("Unsupported original audio envelope")
	if not packet.get("events") is Array or packet.events.size() > 4096:
		return _reject("Invalid original audio event list")
	if not _valid_loops(packet.get("loops", {})): return _reject("Invalid original sound-channel state")
	var next_id := last_event_id
	var next_crew_id := last_crew_message if int(packet.epoch) == epoch else 0
	var next_radio_id := last_radio_message if int(packet.epoch)==epoch else 0
	var prior_frame := -1
	var prior_id := -1
	for event in packet.events:
		if not event is Dictionary: return _reject("Invalid audio event")
		for key in ["id", "frame", "epoch", "ip", "return_ip", "value", "backend"]:
			if not _integer(event.get(key)) or int(event[key]) < 0: return _reject("Invalid audio event: " + key)
		if int(event.id) <= prior_id or int(event.frame) < prior_frame or int(event.frame) > int(packet.frame):
			return _reject("Unordered original audio events")
		if int(event.epoch) > int(packet.epoch) or not event.get("enabled") is bool:
			return _reject("Invalid original audio epoch or gate")
		if event.get("kind") not in ["sound", "gate", "reload_complete", "engine_parameter", "readiness_visible", "crew_visible", "radio_visible"]:
			return _reject("Unknown original audio event kind")
		var sample = event.get("sample")
		var speech = event.get("voice")
		if sample != null and (event.kind != "sound" or sample not in SAMPLES):
			return _reject("Unknown remastered sample")
		if event.kind == "sound" and not _valid_sound(event):
			return _reject("Invalid original sound request identity")
		if event.enabled and int(event.backend) not in [0,1]:
			return _reject("Unsupported enabled original sound backend")
		if event.kind == "readiness_visible":
			if sample != null or speech != "loaded" or not _valid_readiness(event):
				return _reject("Invalid visible original readiness")
		elif event.kind == "radio_visible":
			if sample != null or not _valid_radio(event): return _reject("Invalid visible original radio message")
			if int(event.id)>last_event_id and int(event.epoch)==int(packet.epoch):
				if int(event.message_id)<=next_radio_id: return _reject("Repeated original radio assignment")
				next_radio_id=int(event.message_id)
		elif event.kind == "crew_visible":
			if sample != null or not _valid_crew(event): return _reject("Invalid visible original crew message")
			if int(event.id) > last_event_id and int(event.epoch) == int(packet.epoch):
				if int(event.message_id) <= next_crew_id: return _reject("Repeated original crew assignment")
				next_crew_id = int(event.message_id)
		elif speech != null and speech != VOICES.get(sample, ""):
			return _reject("Unknown original-event crew voice")
		prior_frame = int(event.frame)
		prior_id = int(event.id)
		if int(event.id) > last_event_id:
			if int(event.id) != next_id + 1: return _reject("Missing original audio event")
			next_id = int(event.id)
	if int(packet.last_id) > last_event_id and next_id != int(packet.last_id):
		return _reject("Incomplete original audio delivery")
	if next_id > maxi(last_event_id, int(packet.last_id)):
		return _reject("Audio event exceeds acknowledged sequence")
	# Old envelopes cannot reset gates, epochs or replay voices.
	if int(packet.frame) <= last_frame:
		if int(packet.last_id) > last_event_id: return _reject("New audio in an old frame")
		return true
	if int(packet.epoch) < epoch or int(packet.last_id) < last_event_id:
		return _reject("Original audio timeline moved backwards")
	if continuing_timeline and not packet.active and packet.events.is_empty() and last_frame < 0:
		# The resumed worker's primer carries no source change: nothing stops.
		# Its held frames repeat the primer's frame and stop at the guard above.
		epoch = int(packet.epoch)
		last_frame = int(packet.frame)
		last_event_id = next_id
		return true
	world_audio.begin_packet()
	supplemental.begin_packet()
	# The resumed worker reattaches before its first frame, so a first advancing
	# packet without SIM means the original left SIM at the save: its loops and
	# voices stop, and the next mission starts a fresh score.
	if continuing_timeline and not packet.active: continuing_timeline = false
	# Adopting the resumed worker's epoch is not a program change. Its source
	# gates (inactive with events, or sound disabled) still stop everything.
	# Read before the flag clears: the first active resumed packet adopts the
	# new epoch without resetting the score (holds, battle cue, outcome).
	var adopting := continuing_timeline
	if (int(packet.epoch) != epoch and not adopting) or not packet.active or not packet.enabled: _stop_source_audio()
	if packet.active: continuing_timeline = false
	if int(packet.epoch)!=epoch and not adopting: music_bank.reset_score()
	music_bank.update_source(packet)
	if music_bank.independent and packet.active and music_source_program=="SIM":
		music_allowed=music_context_enabled and packet.enabled and not music_context.is_empty()
		_sync_music()
	if packet.active and not music_bank.independent: apply_music_context("",false)
	epoch = int(packet.epoch)
	last_frame = int(packet.frame)
	source_attached = bool(packet.active)
	muted = not packet.active or not packet.enabled
	for event in packet.events:
		if int(event.id) <= last_event_id: continue
		if event.kind == "gate" and not event.enabled: _stop_source_audio()
		var reason := ""
		if int(event.epoch) != epoch: reason = "previous-program"
		elif not packet.active or not packet.enabled or not event.enabled: reason = "original-sound-gate"
		elif transport_muted or focus_muted or source_paused: reason = "presentation-transport-muted"
		elif last_frame - int(event.frame) > MAX_AGE_FRAMES: reason = "stale-diagnostic-step"
		elif event.kind not in ["readiness_visible", "crew_visible", "radio_visible"] and (event.kind != "sound" or event.get("sample") == null): reason = "unmapped-original-request"
		var rocket: AudioStreamWAV
		if event.kind=="sound" and int(event.ip)==0x9107 and int(event.return_ip)==0x034f and int(event.value)==15 and event.get("sample")=="pc_request_15":
			rocket=world_audio.rocket_variant(event.get("guided_launch"),last_frame,epoch,true,reason.is_empty())
		# Fast forward silences presentation, not the game: the score still
		# follows its shots, damage and result while sound is muted.
		if reason.is_empty() or reason=="presentation-transport-muted": music_bank.observe_event(event)
		if reason.is_empty():
			if rocket!=null: play("rocketlaunch",rocket)
			elif event.get("sample") != null: play(event.sample)
			if event.get("voice") != null:
				var voice_speaker := -1
				if event.kind == "crew_visible": voice_speaker = int(event.get("speaker", -1))
				elif event.kind == "radio_visible": voice_speaker = -2
				elif event.kind == "readiness_visible": voice_speaker = 3
				elif event.kind == "sound":
					var sname := str(event.get("sample", ""))
					if sname == "cannon": voice_speaker = 1
					elif sname == "smoke": voice_speaker = 0
				speak_attributed(event.voice, voice_speaker, str(event.get("text", "")))
			supplemental.observe_event(event)
			delivered += 1
		else:
			suppressed += 1
		var receipt := {"id": event.id, "frame": event.frame, "epoch": event.epoch,
			"sample": event.get("sample"), "voice": event.get("voice"), "reason": reason,
			"kind": event.kind, "message_id": event.get("message_id")}
		receipts.append(receipt)
		if receipts.size() > 64: receipts.pop_front()
	# Other-target launches have no original sound request. Their separate once-
	# only tokens cannot renumber or replay the original event sequence.
	var launches: Variant=packet.get("guided_launches",[])
	if launches is Array:
		# Bounded, but never dropped whole: the first 64 still play.
		for launch: Variant in launches.slice(0,64):
			var rocket: AudioStreamWAV=world_audio.rocket_variant(launch,last_frame,epoch,false,packet.active and packet.enabled and not transport_muted and not focus_muted and not source_paused)
			if rocket!=null: play("rocketlaunch",rocket)
	last_event_id = next_id
	last_crew_message = next_crew_id
	last_radio_message = next_radio_id
	_sync_loops(packet.get("loops",{}))
	return true
