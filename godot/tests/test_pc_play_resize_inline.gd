extends "res://tests/test_pc_play_resize.gd"
## Window systems with an in-canvas menu reserve the top strip for controls.
## Keep the full-window native-menu test separate, including its pixel checks.
const HEADER := Vector2i(0,32)

func _inline_layout() -> bool:
	return not audio_menu.is_native_menu() and audio_menu.is_visible_in_tree() \
		and audio_menu.position==Vector2.ZERO and audio_menu.size.y==HEADER.y \
		and play_display.position==Vector2(HEADER) and play_display.size==Vector2(root.size-HEADER)

func _black_bars(image: Image, content: Rect2i) -> bool:
	for y in range(HEADER.y,image.get_height()):
		for x in image.get_width():
			if not content.has_point(Vector2i(x,y)) and image.get_pixel(x,y).to_rgba32()!=Color.BLACK.to_rgba32():
				return false
	return true

func _capture() -> void:
	if not play_mode or not audio_menu or audio_menu.is_native_menu():
		bridge.failure="Inline resize acceptance requires Play with an in-window menu"
		_close()
		return
	var original := picture.texture.get_image().get_data()
	var state := previous.duplicate(true)
	var presentation := previous_presentation.duplicate(true)
	var count := samples
	var unchanged := func()->bool:
		return previous==state and previous_presentation==presentation and samples==count and picture.texture.get_image().get_data()==original
	for requested in [Vector2i(1440,900),Vector2i(1280,960),Vector2i(900,1200),Vector2i(1920,1080),Vector2i.ZERO,Vector2i(1440,900)]:
		_choose_hud_style("restored")
		var mode := Window.MODE_FULLSCREEN if requested==Vector2i.ZERO else Window.MODE_WINDOWED
		if root.mode!=mode:
			root.mode=mode
			await _settled(mode)
		if mode==Window.MODE_WINDOWED:root.size=requested
		await _settled(mode,requested)
		RenderingServer.force_draw(false)
		RenderingServer.force_sync()
		var extent := root.size
		var available := extent-HEADER
		var image := root.get_texture().get_image()
		var frame := tandem_viewport.get_texture().get_image()
		var rect: Rect2i=PlayDisplay.fitted_rect(available)
		rect.position+=HEADER
		var restored := {
			"window":root.mode==mode and (requested==Vector2i.ZERO or requested==extent) and image.get_size()==extent,
			"layout":_inline_layout() and play_display.hud_style=="restored",
			"pixels":frame.get_size()==rect.size and image.get_region(rect).get_data()==frame.get_data(),
			"bars":_black_bars(image,rect),"unchanged":unchanged.call(),
			"capture":image.save_png(output.path_join("window-%d.png"%resize_samples.size()))==OK}
		var first: Dictionary=play_display.description()
		_choose_hud_style("tactical")
		await process_frame
		RenderingServer.force_draw(false)
		RenderingServer.force_sync()
		var wide: Rect2i=PlayDisplay.wide_fitted_rect(available)
		var chrome=play_display.tactical_chrome
		var tactical := {
			"window":root.mode==mode and root.size==extent,
			"layout":_inline_layout() and play_display.hud_style=="tactical" and play_display._wide_station==1,
			"display":play_display.display.get_rect()==Rect2(wide),
			"chrome":chrome.get_rect()==Rect2(wide) and chrome.frame_rect==Rect2i(Vector2i.ZERO,wide.size),
			"source":tandem_viewport.size==Vector2i(wide.size.x,wide.size.x*3/4),
			"unchanged":unchanged.call(),
			"capture":root.get_texture().get_image().save_png(output.path_join("tactical-%d.png"%resize_samples.size()))==OK}
		var valid := (restored.values()+tactical.values()).all(func(value):return value==true)
		if not valid:resize_errors.append("%s: %s"%[requested,JSON.stringify([restored,tactical])])
		resize_samples.append({"requested":[requested.x,requested.y],"mode":root.mode,"passed":valid,
			"restored_checks":restored,"tactical_checks":tactical,"restored_display":first,"display":play_display.description()})
	var file := FileAccess.open(output.path_join("resize-report.json"),FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({"samples":resize_samples,"errors":resize_errors,"guest_samples":count,
			"unchanged_guest_state":unchanged.call(),"header_pixels":HEADER.y},"  "))
		file.close()
	else:resize_errors.append("Cannot write inline resize report")
	if not resize_errors.is_empty():bridge.failure="; ".join(resize_errors)
	print("PC_PLAY_RESIZE_INLINE: %d samples, %d errors"%[resize_samples.size(),resize_errors.size()])
	_close()
