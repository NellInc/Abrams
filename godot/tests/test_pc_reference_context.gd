extends SceneTree
## Reader-only fixture. No PC files, emulator or external guide data required.

func _initialize() -> void:
	root.gui_embed_subwindows=true
	_run.call_deferred()

func _run() -> void:
	var reader := preload("res://scripts/pc_reference_library.gd").new()
	root.add_child(reader)
	reader.content={
		"missions":[{"name":"Nuremberg Highway","description":"Two convoys."},{"name":"Convoy","restriction":"Protect all five trucks."}],
		"joystick":{"name":"Joystick"},
		"keyboard_controls":[{"name":"Keypad 5"},{"name":"Q"},{"name":"Esc"}],
		"campaign":{"name":"Full campaign"}
	}
	reader._add_field_notes()
	var errors: Array[String]=[]
	for style in ["restored","tactical"]:
		reader.set_hud_style(style)
		reader.show_section("Controls")
		for query in ["brake","numpad","quit mission","original PC manual","red cross","target lock"]:
			reader.search.text=query
			if reader._count_section_matches("Controls")!=1: errors.append(style+" "+query)
		for query in ["NUREMBURG HIGHWAY","Nuremberg Highway","Return To Base"]:
			reader.search.text=query
			if reader._count_section_matches("Scenarios")!=1: errors.append(style+" "+query)
		reader.show_mission("CONVOY")
		if not _contains(reader.body,"all five trucks") or not _contains(reader.body,"governor") or _contains(reader.body,"Two convoys"):
			errors.append(style+" exact mission")
		reader.set_clock_status("8× muted")
		reader.show_service_record([{"title":"Review","text":"Delivered text"}])
		if reader.byline.text!="8× muted" or not _contains(reader.body,"Delivered text"): errors.append(style+" session")
		reader.show_service_record([])
		if _contains(reader.body,"Delivered text"): errors.append(style+" stale entry")
	reader.close_reader()
	reader.queue_free()
	for error in errors: printerr(error)
	print("PC_REFERENCE_CONTEXT: %d errors"%errors.size())
	quit(0 if errors.is_empty() else 1)

func _contains(node: Node, words: String) -> bool:
	if node is Label and node.text.contains(words): return true
	for child in node.get_children():
		if _contains(child,words): return true
	return false
