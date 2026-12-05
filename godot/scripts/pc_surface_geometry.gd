extends RefCounted
## Presentation-only geometry. Original clipping/raster integer rounding remains
## a separate parity question; these surfaces never feed gameplay decisions.
static func _is_num(v: Variant) -> bool:
	return (v is int or v is float) and is_finite(float(v))

static func near_clip(points: Array, near_y: float) -> Array:
	var result: Array = []
	if points.is_empty() or not is_finite(near_y): return result
	for p in points:
		if not p is Array or p.size() < 3: return result
		for k in p.size():
			if not _is_num(p[k]): return result
	var a: Array = points[-1]
	for b: Array in points:
		var a_in := float(a[1]) >= near_y
		var b_in := float(b[1]) >= near_y
		if a_in != b_in:
			var denom := float(b[1]) - float(a[1])
			if absf(denom) > 0.0:
				var t := (near_y - float(a[1])) / denom
				var cut: Array=[lerpf(a[0], b[0], t), near_y, lerpf(a[2], b[2], t)]
				# Optional surface UVs follow the exact same clipping intersection.
				if a.size()==5 and b.size()==5:
					cut.append_array([lerpf(a[3],b[3],t),lerpf(a[4],b[4],t)])
				result.append(cut)
		if b_in: result.append(b)
		a = b
	return result

static func project(p: Array, camera: Dictionary) -> Vector2:
	var center: Array = camera.center
	var focal := float(camera.focal_pixels)
	var depth := float(p[1])
	if not is_finite(focal) or not is_finite(depth) or depth <= 0.0:
		return Vector2(NAN, NAN)
	return Vector2(float(center[0]) + float(p[0]) * focal / depth,
		float(center[1]) - float(p[2]) * focal / depth)

static func unproject(p: Vector2, depth: float, camera: Dictionary) -> Array:
	var center: Array = camera.center
	var focal := float(camera.focal_pixels)
	if not is_finite(focal) or focal <= 0.0 or not is_finite(depth):
		return [0.0, 0.0, 0.0]
	return [(p.x - float(center[0])) * depth / focal, depth,
		(float(center[1]) - p.y) * depth / focal]

static func triangle_vertices(points: Array, camera: Dictionary) -> Array:
	var near_y := float(camera.near_raw)
	var focal := float(camera.focal_pixels)
	if not is_finite(near_y) or near_y <= 0.0 or not is_finite(focal) or focal <= 0.0: return []
	var clipped := near_clip(points, near_y)
	var count := clipped.size()
	if count < 3: return []
	var center: Array = camera.center
	var cx := float(center[0])
	var cy := float(center[1])
	var screen := PackedVector2Array()
	screen.resize(count)
	for i in count:
		var p: Array = clipped[i]
		var depth := float(p[1])
		if depth <= 0.0: return []
		screen[i] = Vector2(cx + float(p[0]) * focal / depth, cy - float(p[2]) * focal / depth)
	var indices := Geometry2D.triangulate_polygon(screen)
	var output: Array = []
	output.resize(indices.size())
	for i in indices.size(): output[i] = clipped[indices[i]]
	return output

static func line_vertices(a: Array, b: Array, camera: Dictionary) -> Array:
	var near_y := float(camera.near_raw)
	var focal := float(camera.focal_pixels)
	if not is_finite(near_y) or near_y <= 0.0 or not is_finite(focal) or focal <= 0.0: return []
	if a.size() < 3 or b.size() < 3: return []
	for k in 3:
		if not _is_num(a[k]) or not _is_num(b[k]): return []
	if float(a[1]) < near_y and float(b[1]) < near_y: return []
	if float(a[1]) < near_y:
		var denom := float(b[1]) - float(a[1])
		if absf(denom) <= 0.0: return []
		var t := (near_y - float(a[1])) / denom
		a = [lerpf(a[0], b[0], t), near_y, lerpf(a[2], b[2], t)]
	elif float(b[1]) < near_y:
		var denom := float(a[1]) - float(b[1])
		if absf(denom) <= 0.0: return []
		var t := (near_y - float(b[1])) / denom
		b = [lerpf(b[0], a[0], t), near_y, lerpf(b[2], a[2], t)]
	var pa := project(a, camera)
	var pb := project(b, camera)
	if not pa.is_finite() or not pb.is_finite() or pa.is_equal_approx(pb): return []
	var perpendicular := (pb - pa).orthogonal().normalized() * 0.5
	var q := [unproject(pa + perpendicular, a[1], camera), unproject(pa - perpendicular, a[1], camera),
		unproject(pb - perpendicular, b[1], camera), unproject(pb + perpendicular, b[1], camera)]
	return [q[0], q[1], q[2], q[0], q[2], q[3]]

static func textured_triangles(points: Array, uv: Array, camera: Dictionary) -> Array:
	if points.size()!=uv.size(): return []
	var attributed: Array=[]
	for i in points.size():
		attributed.append([points[i][0],points[i][1],points[i][2],uv[i].x,uv[i].y])
	return triangle_vertices(attributed,camera)

static func background_polygons(background: Dictionary, camera: Dictionary) -> Array:
	var clip: Array = camera.clip
	var corners := [Vector2(clip[0], clip[1]), Vector2(clip[2] + 1, clip[1]),
		Vector2(clip[2] + 1, clip[3] + 1), Vector2(clip[0], clip[3] + 1)]
	if background.kind == "solid": return [{"points": corners, "material": background.color}]
	var a := Vector2(background.line[0][0], background.line[0][1])
	var b := Vector2(background.line[1][0], background.line[1][1])
	if a.x > b.x:
		var swap := a
		a = b
		b = swap
	if is_equal_approx(a.x, b.x): return [] # vertical split requires separate original evidence
	var result: Array = []
	for half in 2:
		var polygon: Array = []
		var p: Vector2 = corners[-1]
		var sign := 1.0 if half == 0 else -1.0
		for q: Vector2 in corners:
			var pd := (b - a).cross(p - a) * sign
			var qd := (b - a).cross(q - a) * sign
			if (pd <= 0.0) != (qd <= 0.0): polygon.append(p.lerp(q, pd / (pd - qd)))
			if qd <= 0.0: polygon.append(q)
			p = q
		if polygon.size() >= 3:
			result.append({"points": polygon, "material": background.colors[half]})
	return result

static func sprite_runs(sprite: Dictionary, camera: Dictionary) -> Array:
	# Original bitmap pixels, not a guessed billboard scale. Transparent pixels
	# emit no triangles, preserving earlier original surfaces in painter order.
	var result: Array = []
	var sprite_clip: Variant = sprite.get("clip")
	var cam_clip: Variant = camera.get("clip")
	var origin: Variant = sprite.get("origin")
	var opaque: Variant = sprite.get("opaque")
	var pixels: Variant = sprite.get("pixels")
	if not sprite_clip is Array or sprite_clip.size() != 4 or not cam_clip is Array or cam_clip.size() != 4 or not origin is Array or origin.size() != 2 or not opaque is Array or not pixels is Array:
		return result
	for k in 4:
		if not _is_num(sprite_clip[k]) or not _is_num(cam_clip[k]): return result
	if not _is_num(origin[0]) or not _is_num(origin[1]): return result
	var raw_width: Variant = sprite.get("width", 0)
	var raw_height: Variant = sprite.get("height", 0)
	if not _is_num(raw_width) or not _is_num(raw_height): return result
	var left: int = maxi(int(sprite_clip[0]), int(cam_clip[0]))
	var top: int = maxi(int(sprite_clip[1]), int(cam_clip[1]))
	var right: int = mini(int(sprite_clip[2]), int(cam_clip[2]))
	var bottom: int = mini(int(sprite_clip[3]), int(cam_clip[3]))
	var width: int = int(raw_width)
	var height: int = int(raw_height)
	if width <= 0 or height <= 0 or opaque.size() < width * height or pixels.size() < width * height:
		return result
	var ox: int = int(origin[0])
	var oy: int = int(origin[1])
	var col_start: int = maxi(0, left - ox)
	var col_end: int = mini(width, right - ox + 1)
	if col_start >= col_end: return result
	for row in height:
		var y: int = oy + row
		if y < top or y > bottom: continue
		var row_offset: int = row * width
		var col: int = col_start
		while col < col_end:
			var at: int = row_offset + col
			if not opaque[at]:
				col += 1
				continue
			if not _is_num(pixels[at]): return []
			var color: int = int(pixels[at])
			var start := col
			col += 1
			while col < col_end and opaque[row_offset + col]:
				if not _is_num(pixels[row_offset + col]): return []
				if int(pixels[row_offset + col]) != color: break
				col += 1
			var x: int = ox + start
			result.append({"points": [Vector2(x, y), Vector2(x + col - start, y),
				Vector2(x + col - start, y + 1), Vector2(x, y + 1)], "color": color})
	return result
