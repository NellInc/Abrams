extends SceneTree
## Reproduce the observed native 512-byte pipe fragmentation without a guest.
const Bridge=preload("res://scripts/pc_bridge.gd")
var errors: Array[String]=[]
var checks:=0
class WebHost extends RefCounted:
	var reply: String
	func take() -> String:
		var result:=reply
		reply=""
		return result
	func takeFrame(): return null

class Pipe extends RefCounted:
	var raw:=PackedByteArray()
	var read_count:=0
	var width:=512
	var replenish:=false
	var was_read:=false
	func get_buffer(_maximum: int) -> PackedByteArray:
		read_count+=1
		if replenish and was_read:
			was_read=false
			return PackedByteArray()
		var result:=raw.slice(0,width)
		raw=raw.slice(result.size())
		was_read=not result.is_empty()
		return result
func check(ok: bool, why: String) -> void:
	checks+=1
	if not ok: errors.append(why)
func _initialize() -> void:
	var bridge:=Bridge.new()
	var pipe:=Pipe.new()
	bridge.process={"stdio":pipe,"stderr":Pipe.new(),"pid":OS.get_process_id()}
	bridge.expected_protocol=4
	# This fixture exercises parsing, not native child liveness or deadlines.
	bridge.closing=true
	bridge.request_started=Time.get_ticks_msec()
	# The production 2 ms budget is wall clock, so a loaded machine would need
	# more polls. Widen it here: the bounds below count drain work, not time.
	bridge.read_budget_usec=200000
	var value: Dictionary={"type":"ready","id":-1,"protocol":4,"payload":"a".repeat(54000)}
	pipe.raw=(JSON.stringify(value)+"\n").to_utf8_buffer()
	var messages:=bridge.poll()
	var polls:=1
	while messages.is_empty() and polls<16:
		messages.append_array(bridge.poll())
		polls+=1
	check(messages.size()==1 and messages[0].payload==value.payload and messages[0].type=="ready" and int(messages[0].id)==-1,"54 KB reply drains within bounded polls despite 512-byte fragmentation")
	check(polls<16,"available fragments drain faster than one read per poll")
	check(pipe.read_count>100 and pipe.read_count<=polls*256,"drain uses bounded available fragments")
	check(not bridge.pending and bridge.failure.is_empty(),"ordinary pending/sequence contract preserved")
	check(bridge.poll().is_empty(),"consumed reply never delivered twice")
	# Match the observed empty-after-each-fragment writer backpressure.
	bridge.pending=true;pipe.replenish=true;pipe.was_read=false
	pipe.raw=(JSON.stringify(value)+"\n").to_utf8_buffer()
	messages.clear();polls=0
	var fragments:=ceili(pipe.raw.size()/float(pipe.width))
	# Drain fully even on failure so later checks never see a stale partial line.
	while messages.is_empty() and polls<fragments:
		messages.append_array(bridge.poll());polls+=1
	check(messages.size()==1 and messages[0].payload==value.payload,"brief empty reads preserve and complete the exact reply")
	check(polls<16,"writer replenishment cannot force one frame per fragment")
	pipe.replenish=false
	# A Windows host may end lines with CRLF. Place the CR as the last byte of
	# a 512-byte fragment so the LF arrives in the next one.
	bridge.expected_reply="sample"
	var sample: Dictionary={"type":"sample","id":-1,"payload":""}
	var base_size:=JSON.stringify(sample).to_utf8_buffer().size()
	sample.payload="c".repeat(posmod(511-base_size,512)+1024)
	var line:=JSON.stringify(sample).to_utf8_buffer()
	check(line.size()%512==511,"CRLF fixture splits CR and LF across fragments")
	var lf_parsed: Array[Dictionary]=[]
	var crlf_parsed: Array[Dictionary]=[]
	for ending in ["\n","\r\n"]:
		bridge.pending=true
		pipe.raw=line.duplicate()
		pipe.raw.append_array(ending.to_utf8_buffer())
		var parsed: Array[Dictionary]=lf_parsed if ending=="\n" else crlf_parsed
		for _poll in 16:
			parsed.append_array(bridge.poll())
			if not parsed.is_empty() or not bridge.failure.is_empty(): break
	check(lf_parsed.size()==1 and crlf_parsed.size()==1 and crlf_parsed[0].recursive_equal(lf_parsed[0],8),"CRLF reply parses exactly as LF")
	check(bridge.failure.is_empty() and not bridge.pending and bridge.buffered.is_empty(),"CRLF leaves no failure or partial line")
	# Binary raw-video envelope: 320x200 RGB8 bytes (including 0x0a newlines) and zero-byte rgb_same delta.
	var raw_rgb := PackedByteArray()
	raw_rgb.resize(320 * 200 * 3)
	for i in raw_rgb.size(): raw_rgb[i] = (i + 10) & 255
	var raw_json := JSON.stringify({"type":"sample","id":7,"rgb_raw":true}).to_utf8_buffer()
	var hdr := PackedByteArray()
	hdr.resize(12)
	hdr[0] = 0; hdr[1] = 65; hdr[2] = 66; hdr[3] = 82
	hdr.encode_u32(4, raw_json.size())
	hdr.encode_u32(8, raw_rgb.size())
	bridge.pending = true; bridge.waiting_id = 7
	pipe.width = 4096
	pipe.raw = PackedByteArray()
	pipe.raw.append_array(hdr); pipe.raw.append_array(raw_json); pipe.raw.append_array(raw_rgb)
	var raw_parsed: Array[Dictionary] = []
	for _poll in 64:
		raw_parsed.append_array(bridge.poll())
		if not raw_parsed.is_empty() or not bridge.failure.is_empty(): break
	check(raw_parsed.size()==1 and raw_parsed[0].get("rgb_bytes") is PackedByteArray and raw_parsed[0].rgb_bytes == raw_rgb,"binary raw-video frame delivers exact 320x200 RGB8 bytes")
	var same_json := JSON.stringify({"type":"sample","id":8,"rgb_same":true}).to_utf8_buffer()
	var same_hdr := PackedByteArray(); same_hdr.resize(12)
	same_hdr[0] = 0; same_hdr[1] = 65; same_hdr[2] = 66; same_hdr[3] = 82
	same_hdr.encode_u32(4, same_json.size()); same_hdr.encode_u32(8, 0)
	bridge.pending = true; bridge.waiting_id = 8
	pipe.raw = PackedByteArray(); pipe.raw.append_array(same_hdr); pipe.raw.append_array(same_json)
	var same_parsed := bridge.poll()
	check(same_parsed.size()==1 and same_parsed[0].get("rgb_bytes") == raw_rgb and bridge.buffered.is_empty(),"zero-byte rgb_same reuses previous raw RGB framebuffer")
	pipe.width = 512
	bridge.pending=true
	bridge.waiting_id=1
	pipe.raw="{\"type\":\"sample\",\"id\":0}\n".to_utf8_buffer()
	check(bridge.poll().is_empty() and bridge.failure=="Unexpected PC bridge response sequence.","wrong sequence remains fatal")
	bridge.failure="";pipe.width=65536
	pipe.raw="a".repeat(2*1024*1024+1).to_utf8_buffer()
	for _poll in 64:
		bridge.poll()
		if not bridge.failure.is_empty(): break
	check(bridge.failure=="Oversized PC bridge response.","oversized fragmented reply remains rejected")
	for size in [0,Bridge.MAX_BUFFER_BYTES-11]:
		var header:=hdr.duplicate()
		header.encode_u32(4,size); header.encode_u32(8,0)
		rejected(header,"Malformed PC bridge binary frame.")
	rejected(PackedByteArray([0,65,88]),"Malformed PC bridge binary frame.")
	rejected("a".repeat(Bridge.MAX_BUFFER_BYTES).to_utf8_buffer(),"Oversized PC bridge response.")
	rejected(packet({"type":"sample","id":7,"rgb_same":true}),"Missing previous raw framebuffer.")
	rejected(packet({"type":"sample","id":7,"rgb_same":"yes"}),"Malformed PC bridge binary frame.")
	rejected(packet({"type":"sample","id":7,"rgb_raw":true,"rgb_same":true},raw_rgb),"Malformed PC bridge binary frame.")
	rejected(packet({"type":"sample","id":7},raw_rgb),"Malformed PC bridge binary frame.")
	rejected(line_for({"type":42,"id":7}),"Malformed PC bridge response.")
	rejected(line_for({"type":"state_result","id":7}),"Unexpected PC bridge response sequence.")
	rejected(line_for({"type":"sample","id":7,"rgb_raw":true}),"Malformed PC bridge binary frame.")
	rejected(line_for({"type":"state_result","id":7,"restored":{"type":"sample","id":6}}),"Malformed PC bridge restore.","state_result")
	for restored in [false,true]:
		var test:=Bridge.new()
		var input:=Pipe.new()
		test.process={"stdio":input,"stderr":Pipe.new(),"pid":OS.get_process_id()}
		test.closing=true;test.waiting_id=7;test.expected_reply="state_result";test._last_rgb=raw_rgb
		var state:={"id":7,"type":"state_result","success":false}
		if restored:state.restored={"type":"sample","id":7}
		input.raw=line_for(state)
		check(test.poll().size()==1 and test._last_rgb.is_empty()==restored,"only a restored timeline invalidates previous pixels")
	var bad_log:=Bridge.new()
	check(not bad_log.start("unused","","",ProjectSettings.globalize_path("res://")) and bad_log.process.is_empty() and bad_log.failure.begins_with("Cannot open PC bridge log"),"log open failure prevents launch")
	var web:=preload("res://scripts/pc_bridge_web.gd").new()
	web.host=WebHost.new()
	web.connected=true
	web.host.reply=JSON.stringify({"type":"state_result","id":-1})
	check(web.poll().is_empty() and web.failure=="Unexpected original PC browser response sequence.","web response must answer the pending operation")
	web.failure="";web.expected_reply="state_result";web.waiting_id=3
	web.host.reply=JSON.stringify({"type":"state_result","id":3,"restored":{"type":"sample","id":4}})
	check(web.poll().is_empty() and web.failure=="Malformed original PC browser restore.","web restore must belong to this response")
	web.failure=""
	web.host.reply=JSON.stringify({"type":"state_result","id":3,"restored":{"type":"sample","id":"3"}})
	check(web.poll().is_empty() and web.failure=="Malformed original PC browser restore.","web restore ID must be numeric")
	for error in errors: printerr("FAIL: "+error)
	print("PC_BRIDGE_TRANSPORT: %d checks, %d errors"%[checks,errors.size()])
	quit(0 if errors.is_empty() else 1)

func line_for(value:Dictionary) -> PackedByteArray:
	return (JSON.stringify(value)+"\n").to_utf8_buffer()

func packet(value:Dictionary,rgb:=PackedByteArray()) -> PackedByteArray:
	var data:=JSON.stringify(value).to_utf8_buffer()
	var wire:=PackedByteArray([0,65,66,82])
	wire.resize(12)
	wire.encode_u32(4,data.size());wire.encode_u32(8,rgb.size())
	wire.append_array(data);wire.append_array(rgb)
	return wire

func rejected(data:PackedByteArray,reason:String,expected:="sample") -> void:
	var test:=Bridge.new()
	var input:=Pipe.new()
	test.process={"stdio":input,"stderr":Pipe.new(),"pid":OS.get_process_id()}
	test.closing=true;test.waiting_id=7;test.expected_reply=expected
	input.raw=data;input.width=65536
	for i in 64:
		if not test.poll().is_empty() or not test.failure.is_empty() or input.raw.is_empty():break
	check(test.pending and test.failure==reason,"bad frame rejected immediately: "+reason)
	input.raw=line_for({"type":"sample","id":7})
	check(test.poll().is_empty() and test.failure==reason and test.buffered.is_empty(),"bad stream stays closed")
