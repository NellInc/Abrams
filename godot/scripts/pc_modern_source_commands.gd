extends RefCounted
## Original command order and captured ellipse spans, no inferred silhouette.
static func _exact_int(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		var num: float = float(value)
		return is_finite(num) and floor(num) == num and num >= -2147483648.0 and num <= 2147483647.0
	return false

static func ordered(object: Dictionary) -> Array:
	var result: Array = []
	var raw_order: Variant = object.get("draw_order")
	if raw_order is Array:
		var order_list: Array = raw_order
		for entry_item: Variant in order_list:
			if not entry_item is Dictionary: continue
			var entry: Dictionary = entry_item
			var kind: String = str(entry.get("kind",""))
			var raw_index: Variant = entry.get("index")
			if not _exact_int(raw_index): continue
			var index: int = int(raw_index)
			var raw_items: Variant = object.get("polygons") if kind=="polygon" else object.get("round_forms") if kind=="round_form" else null
			if not raw_items is Array: continue
			var items: Array = raw_items
			if index>=0 and index<items.size() and items[index] is Dictionary:
				result.append({"kind":kind,"data":items[index]})
	else:
		var raw_polygons: Variant = object.get("polygons")
		if raw_polygons is Array:
			var polygons: Array = raw_polygons
			for polygon: Variant in polygons:
				if polygon is Dictionary:
					result.append({"kind":"polygon","data":polygon})
	return result

static func round_runs(form: Dictionary, frame: Dictionary) -> Array:
	var result: Array = []
	var raw_spans: Variant = form.get("spans")
	if form.get("status","")!="observed" or not raw_spans is Array: return result
	var raw_clip: Variant = frame.get("clip")
	if not raw_clip is Array: return result
	var clip: Array = raw_clip
	if clip.size()!=4: return result
	for i in 4:
		if not _exact_int(clip[i]): return result
	var clip_left: int = int(clip[0])
	var clip_top: int = int(clip[1])
	var clip_max_x: int = int(clip[2])
	var clip_bottom: int = int(clip[3])
	if clip_left<0 or clip_top<0 or clip_max_x>=320 or clip_bottom>=200 or clip_left>clip_max_x or clip_top>clip_bottom: return result
	var clip_right: int = clip_max_x + 1
	var spans: Array = raw_spans
	for span_item: Variant in spans:
		if not span_item is Dictionary: continue
		var span: Dictionary = span_item
		var raw_y: Variant = span.get("y")
		var raw_left: Variant = span.get("left")
		var raw_right: Variant = span.get("right")
		if not _exact_int(raw_y) or not _exact_int(raw_left) or not _exact_int(raw_right): continue
		var y: int = int(raw_y)
		if y<clip_top or y>clip_bottom: continue
		var left: int = maxi(int(raw_left),clip_left)
		var right: int = mini(int(raw_right),clip_right)
		if right<=left: continue
		var pattern: Variant = span.get("colors",null)
		if pattern != null:
			# A dithered span: colors are [even x, odd x] by absolute screen x.
			if not pattern is Array: continue
			var pair: Array = pattern
			if pair.size()!=2 or not _exact_int(pair[0]) or not _exact_int(pair[1]): continue
			var even: int = int(pair[0])
			var odd: int = int(pair[1])
			if even<0 or even>15 or odd<0 or odd>15: continue
			for x in range(left,right):
				result.append({"points":[Vector2(x,y),Vector2(x+1,y),Vector2(x+1,y+1),Vector2(x,y+1)],"color":even if (x&1)==0 else odd})
			continue
		var raw_color: Variant = span.get("color")
		if not _exact_int(raw_color): continue
		var color: int = int(raw_color)
		if color<0 or color>15: continue
		result.append({"points":[Vector2(left,y),Vector2(right,y),Vector2(right,y+1),Vector2(left,y+1)],"color":color})
	return result

static func crew_head(object: Dictionary, form: Dictionary) -> bool:
	# This paints only a witnessed source head. It never invents a missing
	# command, ellipse, pose or radius, and does not affect radar/dish commands.
	var raw_shape: Variant = object.get("shape_index")
	if not _exact_int(raw_shape): return false
	var shape: int = int(raw_shape)
	if shape not in [161,162] or form.get("status","")!="observed": return false
	var raw_offset: Variant = form.get("command_offset")
	if not _exact_int(raw_offset) or int(raw_offset)!=(30996 if shape==161 else 31422): return false
	var raw_command: Variant = form.get("command",[])
	if not raw_command is Array: return false
	var command: Array = raw_command
	if command.size()!=4: return false
	var expected_command: Array[int] = [170,15,2,171]
	for i in 4:
		if not _exact_int(command[i]) or int(command[i])!=expected_command[i]: return false
	var raw_fill_mode: Variant = form.get("fill_mode")
	if not _exact_int(raw_fill_mode) or int(raw_fill_mode)!=1: return false
	for key: String in ["radius","horizontal_radius"]:
		var value: Variant = form.get(key,0)
		if not (value is int or value is float) or not is_finite(float(value)): return false
		var num: float = float(value)
		if num<1.0 or num>128.0: return false
	var raw_center: Variant = form.get("center",[])
	if not raw_center is Array: return false
	var center: Array = raw_center
	if center.size()!=2: return false
	for value: Variant in center:
		if not (value is int or value is float) or not is_finite(float(value)): return false
	return true
