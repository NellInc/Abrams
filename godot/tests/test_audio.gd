extends SceneTree
## Load the actual generated crew samples and compare their imported metadata.

func _initialize() -> void:
	call_deferred("run_checks")

func run_checks() -> void:
	var script_data = JSON.parse_string(FileAccess.get_file_as_string("res://data/crew_voice_script.json"))
	var receipt = JSON.parse_string(FileAccess.get_file_as_string("res://assets/audio/provenance.json"))
	var checked := 0
	for cue in script_data.cues:
		var path := "res://assets/audio/voice_%s.wav" % cue
		var stream = load(path) as AudioStreamWAV
		if stream == null or not receipt.voices.has(cue):
			push_error("Missing generated voice: " + cue)
			quit(1)
			return
		var entry: Dictionary = receipt.voices[cue]
		if stream.mix_rate != int(entry.sample_rate) or stream.stereo or stream.data.is_empty():
			push_error("Imported voice metadata mismatch: " + cue)
			quit(1)
			return
		if absf(stream.get_length() - float(entry.duration_seconds)) > 0.001:
			push_error("Imported voice duration mismatch: " + cue)
			quit(1)
			return
		if entry.generator not in [script_data.preferred_model, script_data.fallback_model] or entry.text != script_data.cues[cue].caption:
			push_error("Voice script/provider mismatch: " + cue)
			quit(1)
			return
		stream = null
		checked += 1
	# Two of the range's calls were recorded much quieter than the others. They are played louder, also after a volume slider has moved.
	var sound: Node = load("res://scripts/audio.gd").new()
	root.add_child(sound)
	var lift := func() -> float: return snappedf(sound.voice.volume_db - linear_to_db(sound.volume * sound.voice_volume * 0.8), 0.01)
	for cue: String in ["hit", "target", "moving"]:
		var first: AudioStream = sound.get_stream("voice_" + cue)
		var wanted: float = {"hit": 3.6, "moving": 3.3, "target": 0.0}[cue]
		sound.speak(cue)
		var spoken: bool = sound.voice.playing and (sound.voice.stream != first or is_equal_approx(lift.call(), wanted))
		sound.voice.stream = first
		sound.refresh_effect_gains()
		if not spoken or not is_equal_approx(lift.call(), wanted):
			push_error("The range plays this call %.1f dB louder instead of %.1f: %s" % [lift.call(), wanted, cue])
			quit(1)
			return
	sound.stop_all()
	await sound.drain_for_shutdown()
	sound.queue_free()
	await process_frame
	print("AUDIO: %d generated crew samples loaded with matching format, duration and captions" % checked)
	quit(0)
