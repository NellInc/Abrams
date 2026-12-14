extends RefCounted
## Research transport only. The child runs the original PC executable.
## This class never instantiates the authored range simulation.
const Keyboard = preload("res://scripts/pc_keyboard.gd")

var process: Dictionary = {}
var pending := true
var failure := ""
var buffered := PackedByteArray()
var _last_rgb := PackedByteArray()
var log_file: FileAccess
var next_id := 0
var waiting_id := -1
var expected_reply := "ready"
var request_started := 0
# Frames answer within milliseconds; a checkpoint (capture or restore plus a
# disk write) measured 3 to 8 s and gets more room on a slow or busy machine.
const STEP_DEADLINE_MSEC := 30000
const STATE_DEADLINE_MSEC := 120000
var response_deadline_msec := STEP_DEADLINE_MSEC
var closing := false
var expected_protocol := 2
var python_path := ""
var host_log_path := ""
var killed := false
## Wall-clock cap on one poll's pipe drain; an idle host never stalls a frame.
var read_budget_usec := 2000
## Play only: ask the trace host to omit allocated-object pools it never draws.
## A property, not a start() argument, so harness overrides keep their signature.
var slim_samples := false

## Same interpreter rule as PC Bridge.command: ABRAMS_PYTHON, else python3 on PATH.
static func default_python() -> String:
	var python := OS.get_environment("ABRAMS_PYTHON")
	return "python3" if python.is_empty() else python

func start(python: String, state_path: String, save_path: String, log_path: String, backend: String = "reference", frame_audit := false) -> bool:
	var project_root := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	host_log_path = log_path
	log_file = FileAccess.open(log_path, FileAccess.WRITE)
	if log_file == null:
		failure = "Cannot open PC bridge log: %s (%s)" % [log_path, error_string(FileAccess.get_open_error())]
		return false
	expected_protocol = 4 if backend == "trace" else 2
	var arguments := ["-u",project_root.path_join("tools/pc_bridge_host.py"),"--saves",save_path,"--backend",backend]
	if not state_path.is_empty(): arguments.append_array(["--state",state_path])
	if frame_audit: arguments.append("--frame-audit")
	if slim_samples and backend == "trace": arguments.append_array(["--slim-samples","--raw-video"])
	python_path = python
	process = OS.execute_with_pipe(python, arguments, false)
	if process.is_empty():
		failure = start_failure(python)
		return false
	request_started = Time.get_ticks_msec()
	return true

func step(frames: int, keys: Array) -> bool:
	if pending or closing or not failure.is_empty() or process.is_empty() or frames < 1 or frames > 600:
		return false
	expected_reply = "sample"
	waiting_id = next_id
	next_id += 1
	# Safety net for every caller: the host treats an oversized key set as fatal.
	_write({"op": "step", "id": waiting_id, "frames": frames, "keys": keys.slice(0, Keyboard.MAX_KEYS)})
	pending = true
	request_started = Time.get_ticks_msec()
	response_deadline_msec = STEP_DEADLINE_MSEC
	return failure.is_empty()

func state_command(operation: String, slot: int) -> bool:
	if pending or closing or not failure.is_empty() or process.is_empty(): return false
	if operation not in ["save_state","load_state","load_previous"] or slot<0 or slot>5 or (operation!="load_state" and slot==0): return false
	expected_reply="state_result"
	waiting_id=next_id
	next_id+=1
	_write({"op":operation,"id":waiting_id,"slot":slot})
	pending=true
	request_started=Time.get_ticks_msec()
	response_deadline_msec=STATE_DEADLINE_MSEC
	return failure.is_empty()

func _write(message: Dictionary) -> void:
	var pipe: FileAccess = process.stdio
	pipe.store_buffer((JSON.stringify(message) + "\n").to_utf8_buffer())
	# Keep the first, most specific failure; a later pipe error is its consequence.
	if pipe.get_error() != OK and failure.is_empty():
		failure = "PC bridge command write failed: %s" % pipe.get_error()

func _is_raw_header(buf: PackedByteArray) -> bool:
	return buf.size() >= 4 and buf[0] == 0 and buf[1] == 65 and buf[2] == 66 and buf[3] == 82

func _is_raw_prefix(buf: PackedByteArray) -> bool:
	var header := PackedByteArray([0, 65, 66, 82])
	var n := mini(buf.size(), 4)
	for i in n:
		if buf[i] != header[i]: return false
	return n > 0

const MAX_BUFFER_BYTES := 2 * 1024 * 1024
const RGB_BYTES := 320 * 200 * 3

# Total wire budget includes the header and any pixels, or the line ending.
# A checkpoint also carries the restored sample, slot metadata and a PNG.
func _frame_size(buf: PackedByteArray) -> int:
	if buf.size() < 12: return 0
	var json_len := buf.decode_u32(4)
	var rgb_len := buf.decode_u32(8)
	var total := 12 + json_len + rgb_len
	if json_len == 0 or rgb_len not in [0, RGB_BYTES] or total > MAX_BUFFER_BYTES:
		return -1
	return total

func _has_complete_frame(buf: PackedByteArray, offset: int) -> bool:
	if _is_raw_header(buf):
		var size := _frame_size(buf)
		return size != 0 and buf.size() >= size
	return buf.size() >= MAX_BUFFER_BYTES or buf.find(10, offset) >= 0

static func _exact_id(raw: Variant, expected: int) -> bool:
	return (raw is int or raw is float) and is_finite(float(raw)) and float(raw) == floorf(float(raw)) and int(raw) == expected

func poll() -> Array[Dictionary]:
	var messages: Array[Dictionary] = []
	if process.is_empty():
		return messages
	# Always drain stderr into host.log so post-failure tracebacks are preserved.
	var errors: PackedByteArray = process.stderr.get_buffer(65536)
	if log_file and not errors.is_empty():
		log_file.store_buffer(errors)
		log_file.flush()
	# A latched failure is final: the first specific reason stays, and no
	# further replies are parsed or delivered from a stream already rejected.
	if not failure.is_empty():
		buffered = PackedByteArray()
		return messages
	# A nonblocking pipe read can return only 512 bytes even when a full reply
	# is ready. Drain available fragments here instead of spending a rendered
	# frame on each fragment. A full tiny pipe can briefly read empty while its
	# blocked writer replenishes it. Yield only after progress, within read_budget_usec.
	# Bound both work and bytes; an idle host never makes the renderer wait.
	var total_read := 0
	var read_started := Time.get_ticks_usec()
	for _read in 256:
		var chunk: PackedByteArray = process.stdio.get_buffer(mini(65536, MAX_BUFFER_BYTES - buffered.size()))
		if chunk.is_empty():
			if total_read == 0 or Time.get_ticks_usec()-read_started >= read_budget_usec: break
			OS.delay_usec(50)
		else:
			buffered.append_array(chunk)
			total_read += chunk.size()
			if _has_complete_frame(buffered, buffered.size() - chunk.size()): break
		if total_read >= MAX_BUFFER_BYTES or Time.get_ticks_usec()-read_started >= read_budget_usec: break
	if buffered.size() > MAX_BUFFER_BYTES:
		failure = "Oversized PC bridge response."
		return messages
	while not buffered.is_empty():
		var value = null
		var binary := _is_raw_header(buffered)
		var rgb := PackedByteArray()
		if binary:
			var total := _frame_size(buffered)
			if total < 0:
				failure = "Malformed PC bridge binary frame."
				break
			if total == 0 or buffered.size() < total: break
			var end := 12 + buffered.decode_u32(4)
			value = JSON.parse_string(buffered.slice(12, end).get_string_from_utf8())
			rgb = buffered.slice(end, total)
			buffered = buffered.slice(total)
		else:
			if buffered[0] == 0:
				if _is_raw_prefix(buffered): break
				failure = "Malformed PC bridge binary frame."
				break
			var end := buffered.find(10)
			if end < 0:
				if buffered.size() >= MAX_BUFFER_BYTES: failure = "Oversized PC bridge response."
				break
			value = JSON.parse_string(buffered.slice(0, end).get_string_from_utf8())
			buffered = buffered.slice(end + 1)
		if not value is Dictionary or not value.get("type") is String:
			failure = "Malformed PC bridge response."
			break
		if value.get("type") == "error":
			failure = str(value.get("message", "PC core error"))
			if failure.is_empty(): failure = "PC core error"
			break
		if not pending or value.get("type") != expected_reply or not _exact_id(value.get("id"), waiting_id):
			failure = "Unexpected PC bridge response sequence."
			break
		if value.get("type") == "ready" and not _exact_id(value.get("protocol"), expected_protocol):
			failure = "Unsupported original-PC bridge protocol."
			break
		if value.has("restored"):
			var restored: Variant = value.restored
			if expected_reply != "state_result" or not restored is Dictionary or not restored.get("type") is String or restored.get("type") != "sample" or not _exact_id(restored.get("id"), waiting_id):
				failure = "Malformed PC bridge restore."
				break
		if binary:
			var same := rgb.is_empty()
			var marker: Variant = value.get("rgb_same" if same else "rgb_raw")
			if expected_reply != "sample" or not marker is bool or not marker or value.has("rgb_raw" if same else "rgb_same"):
				failure = "Malformed PC bridge binary frame."
				break
			if same and _last_rgb.size() != RGB_BYTES:
				failure = "Missing previous raw framebuffer."
				break
			if not same: _last_rgb = rgb
			value["rgb_bytes"] = _last_rgb
		elif value.has("rgb_same") or value.has("rgb_raw"):
			failure = "Malformed PC bridge binary frame."
			break
		elif expected_reply != "state_result" or value.has("restored"):
			_last_rgb = PackedByteArray()
		pending = false
		messages.append(value)
	# Keep the first, most specific failure (a host error line precedes its exit).
	if failure.is_empty() and pending and not closing and Time.get_ticks_msec() - request_started > response_deadline_msec:
		failure = "The game's PC core stopped responding. " + _log_hint()
	if failure.is_empty() and not closing and not OS.is_process_running(int(process.pid)):
		failure = "The game's PC core stopped unexpectedly. " + _log_hint()
	return messages

func close() -> void:
	if closing or process.is_empty():
		return
	closing = true
	if OS.is_process_running(int(process.pid)):
		_write({"op": "quit"})

## Test harnesses only: end our own wedged host after a bounded quit. The viewer
## never signals it (exit closes the pipes and the supervisor shuts down on EOF).
## Godot reaps a killed child and forgets its pid, so later queries use the flag.
func kill() -> void:
	if not has_exited() and OS.kill(int(process.pid)) == OK: killed = true

func has_exited() -> bool:
	return process.is_empty() or killed or not OS.is_process_running(int(process.pid))

func exit_code() -> int:
	return OS.get_process_exit_code(int(process.pid)) if not process.is_empty() and not killed else -1

## Where the player can find the host's own account of a failure.
func _log_hint() -> String:
	return "Details are in the host log." if host_log_path.is_empty() else "Details are in " + ProjectSettings.globalize_path(host_log_path) + "."

## The bundled runtime is the application's own; only a checkout needs the
## interpreter hint.
static func start_failure(python: String) -> String:
	return "Could not start the game's PC core." + ("" if python.get_file().begins_with("AbramsRuntime") else " Set ABRAMS_PYTHON to a Python 3 interpreter (tried %s)." % python)
