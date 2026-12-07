extends Node3D
## Decorative geometry only. Same-frame source ownership always wins.
const Surface = preload("res://scripts/pc_surface_geometry.gd")
const Terrain = preload("res://scripts/pc_terrain_style.gd")
const ShaderSource = preload("res://scripts/pc_tactical_foliage.gdshader")
# Shrub and grass planting: grid spacing and radius in source units.
const LAYERS := [[220.0,3200.0],[34.0,1250.0]]
# 12 transform floats (3x4 row-major) plus 4 custom floats per instance.
const STRIDE := 16
var plants: Array[MultiMeshInstance3D] = []
var material: ShaderMaterial
var instance_count := 0
var _grid_centers: Array[Vector2i] = [Vector2i.ZERO,Vector2i.ZERO]
var _grid_ready: Array[bool] = [false,false]
# Pre-allocated toroidal 2D cell tables per layer: O(perimeter) zero-copy updates
# when driving across cell boundaries and analytical frustum-wedge culling without
# scanning out-of-view quadrants or copying through an intermediate scratch buffer.
var _grid_side: Array[int] = [0,0]
var _cell_active: Array[PackedByteArray] = [PackedByteArray(),PackedByteArray()]
var _cell_gx: Array[PackedFloat32Array] = [PackedFloat32Array(),PackedFloat32Array()]
var _cell_gy: Array[PackedFloat32Array] = [PackedFloat32Array(),PackedFloat32Array()]
var _cell_seed: Array[PackedFloat32Array] = [PackedFloat32Array(),PackedFloat32Array()]
var _cell_basis0: Array[Basis] = []
var _cell_basis1: Array[Basis] = []
var _grid_build_count := 0
var _buffers: Array[PackedFloat32Array] = []
var _sort_keys: Array[PackedInt64Array] = []
var _vis_slot: Array[PackedInt32Array] = []
var _vis_rx: Array[PackedFloat32Array] = []
var _vis_ry: Array[PackedFloat32Array] = []
var _vis_rz: Array[PackedFloat32Array] = []
var _vis_px: Array[PackedFloat32Array] = []
var _vis_py: Array[PackedFloat32Array] = []
var _vis_sf: Array[PackedFloat32Array] = []
var _allowed_bytes := PackedByteArray()
var _allowed_texture: ImageTexture

func _init() -> void:
	material = ShaderMaterial.new()
	material.shader = ShaderSource
	material.render_priority = 1
	var meshes := [_authored_mesh("shrub"),_authored_mesh("grass")]
	for layer in 2:
		var node := MultiMeshInstance3D.new()
		node.multimesh = MultiMesh.new()
		node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		node.multimesh.use_custom_data = true
		node.multimesh.mesh = meshes[layer]
		# Allocate the whole planting grid once. Each rebuild uploads one buffer
		# and draws its leading visible_instance_count, never reallocating.
		var cells: int = 2*ceili(LAYERS[layer][1]/LAYERS[layer][0])+1
		var total_cells: int = cells*cells
		_grid_side[layer] = cells
		_cell_active[layer].resize(total_cells)
		_cell_gx[layer].resize(total_cells)
		_cell_gy[layer].resize(total_cells)
		_cell_seed[layer].resize(total_cells)
		if layer==0: _cell_basis0.resize(total_cells)
		else: _cell_basis1.resize(total_cells)
		node.multimesh.instance_count = total_cells
		node.multimesh.visible_instance_count = 0
		var buffer := PackedFloat32Array()
		buffer.resize(total_cells*STRIDE)
		_buffers.append(buffer)
		var keys := PackedInt64Array()
		keys.resize(total_cells)
		_sort_keys.append(keys)
		var slots := PackedInt32Array(); slots.resize(total_cells); _vis_slot.append(slots)
		var rx := PackedFloat32Array(); rx.resize(total_cells); _vis_rx.append(rx)
		var ry := PackedFloat32Array(); ry.resize(total_cells); _vis_ry.append(ry)
		var rz := PackedFloat32Array(); rz.resize(total_cells); _vis_rz.append(rz)
		var px := PackedFloat32Array(); px.resize(total_cells); _vis_px.append(px)
		var py := PackedFloat32Array(); py.resize(total_cells); _vis_py.append(py)
		var sf := PackedFloat32Array(); sf.resize(total_cells); _vis_sf.append(sf)
		node.material_override = material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		plants.append(node)
	visible = false

# Optional Blender-authored presentation meshes. Every absent or malformed asset
# falls back independently, without changing the source admission/planting path.
const WORLD_AUTHOR_SHA := "5e6109af1daa46154797bf7417f880e287cfef5a065634a54c92a1abff209d08"
static func _authored_mesh(name: String) -> ArrayMesh:
	var path := "res://assets/tactical_world_v1/"+name+".tres"
	if ResourceLoader.exists(path):
		var candidate: Resource = load(path)
		if candidate is ArrayMesh and _valid_authored_mesh(candidate,name): return candidate
	return _shrub() if name=="shrub" else _grass()

static func _valid_authored_mesh(mesh: ArrayMesh, name: String) -> bool:
	if mesh.get_meta("tactical_world_revision",0)!=1 or mesh.get_meta("author_sha256","")!=WORLD_AUTHOR_SHA: return false
	if mesh.get_surface_count()!=1 or mesh.surface_get_primitive_type(0)!=Mesh.PRIMITIVE_TRIANGLES: return false
	var arrays:=mesh.surface_get_arrays(0)
	if not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array or not arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array or not arrays[Mesh.ARRAY_TEX_UV] is PackedVector2Array or not arrays[Mesh.ARRAY_TEX_UV2] is PackedVector2Array: return false
	if arrays[Mesh.ARRAY_INDEX]!=null and not arrays[Mesh.ARRAY_INDEX].is_empty(): return false
	var vertices: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array=arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
	var tags: PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV2]
	if vertices.size()<6 or vertices.size()>(2100 if name=="shrub" else 480) or vertices.size()%3!=0: return false
	if normals.size()!=vertices.size() or tags.size()!=vertices.size() or uv.size()!=vertices.size(): return false
	var radius:=25.0 if name=="shrub" else 5.0
	var height:=12.5 if name=="shrub" else 11.0
	var footprint: Array[Vector3]=[Vector3(-radius,.08,-radius),Vector3(radius,.08,-radius),Vector3(radius,.08,radius),Vector3(-radius,.08,-radius),Vector3(radius,.08,radius),Vector3(-radius,.08,radius)]
	for i in vertices.size():
		var p:=vertices[i];var n:=normals[i];var tag:=tags[i]
		if not p.is_finite() or not n.is_finite() or not uv[i].is_finite() or not tag.is_finite(): return false
		if absf(p.x)>radius+.001 or absf(p.z)>radius+.001 or p.y<-.001 or p.y>height: return false
		if n.length_squared()<.90 or n.length_squared()>1.10: return false
		var kind:=floorf(tag.x*2.0)/2.0
		if kind not in [0.0,0.5,1.0] or tag.y<.7 or tag.y>1.1: return false
		var axis:float=(tag.x-kind)*16.0
		if not is_equal_approx(axis,roundf(axis)) or axis<0.0 or axis>2.0: return false
		if i<6:
			if not p.is_equal_approx(footprint[i]) or kind!=1.0: return false
		elif kind==1.0:return false
	return true

func set_material_atlas(atlas: Texture2D) -> void:
	material.set_shader_parameter("tactical_realism_ready",atlas!=null)
	material.set_shader_parameter("tactical_realism_atlas",atlas)

# UV2 selects leaves, bark or the soft ground footprint without the instance
# colour modulation used by MultiMesh. All three
# share the same two batches and the same source-ownership gate.
static func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, kind: float, tone: float=1.0, round_center: Vector3=Vector3.ZERO, roundness: float=0.0) -> void:
	var face_normal:=(c-a).cross(b-a).normalized()
	var dominant:=face_normal.abs()
	var axis:int=0 if dominant.x>dominant.y and dominant.x>dominant.z else 1 if dominant.y>dominant.z else 2
	# Fractional axis bits stay within the incumbent leaf/bark/footprint bands.
	st.set_uv2(Vector2(kind+float(axis)/16.0,tone))
	for point: Vector3 in [a,b,c]:
		# Leaf clusters retain facets, with a soft transition over their volume.
		st.set_normal(face_normal.lerp((point-round_center).normalized(),roundness).normalized())
		st.set_uv(Vector2(point.x,point.z)/25.0)
		st.add_vertex(point)

static func _footprint(st: SurfaceTool, radius: float) -> void:
	var a:=Vector3(-radius,0.08,-radius)
	var b:=Vector3(radius,0.08,-radius)
	var c:=Vector3(radius,0.08,radius)
	var d:=Vector3(-radius,0.08,radius)
	_triangle(st,a,b,c,1.0)
	_triangle(st,a,c,d,1.0)

static func _shrub() -> ArrayMesh:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_footprint(st,25.0)
	var offsets: Array[Vector3]=[Vector3(-9,11,0),Vector3(7,13,3),Vector3(0,17,-4),Vector3(-2,10,8),Vector3(5,8,-9)]
	for lobe in offsets.size():
		var at: Vector3=offsets[lobe]
		# Low, rooted scrub rather than raised miniature trees. Retain each
		# footprint and horizontal lobe position; shorten the stems and crown.
		at.y=at.y*0.38+0.8
		var lower:=PackedVector3Array()
		var upper:=PackedVector3Array()
		var height:=(5.0+float(lobe%3))*0.72
		for i in 6:
			var angle:=TAU*float(i)/6.0+float(lobe)*1.7
			var radius:=5.0+float((i*3+lobe)%5)*0.85
			lower.append(at+Vector3(cos(angle)*radius,-height*0.35,sin(angle)*radius))
			upper.append(at+Vector3(cos(angle)*radius*0.84,height*0.48,sin(angle)*radius*0.84))
		for i in 6:
			var next: int=(i+1)%6
			# Two shoulder rings break the old pointed diamond silhouette.
			for face: Array in [[at+Vector3(0.6,height,-0.5),upper[i],upper[next]],
					[upper[i],lower[i],lower[next]],[upper[i],lower[next],upper[next]],
					[at-Vector3(0,height*0.8,0),lower[next],lower[i]]]:
				_triangle(st,face[0],face[1],face[2],0.0,0.92+float(lobe%3)*0.035,at,0.55)
		# Thin forked stems meet the ground and remain visible below the canopy.
		var base:=Vector3(at.x*0.3,0,at.z*0.3)
		for i in 5:
			var angle:=TAU*float(i)/5.0
			var next:=TAU*float(i+1)/5.0
			var a:=base+Vector3(cos(angle)*0.8,0,sin(angle)*0.8)
			var b:=base+Vector3(cos(next)*0.8,0,sin(next)*0.8)
			_triangle(st,a,b,at,0.5)
	return st.commit()

static func _grass() -> ArrayMesh:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_footprint(st,5.0)
	for blade in 5:
		var angle:=float(blade)*2.4
		var height:=5.0+float((blade*3)%7)
		var base:=Vector3(cos(angle)*2.5,0,sin(angle)*2.5)
		var side:=Vector3(cos(angle+1.2),0,sin(angle+1.2))*0.72
		var mid:=base+Vector3(cos(angle)*1.3,height*0.64,sin(angle)*1.3)
		var tip:=base+Vector3(cos(angle)*4.4,height*0.86,sin(angle)*4.4)+side*float(blade%3-1)*0.65
		for face: Array in [[base-side,base+side,mid+side*0.45],[base-side,mid+side*0.45,mid-side*0.45],[mid-side*0.45,mid+side*0.45,tip]]:
			_triangle(st,face[0],face[1],face[2],0.0,0.86+float(blade%3)*0.06)
			_triangle(st,face[2],face[1],face[0],0.0,0.86+float(blade%3)*0.06)
	return st.commit()

static func seed_at(cell: Vector2i, salt: int) -> float:
	var value: int = (cell.x*73856093) ^ (cell.y*19349663) ^ salt
	value = ((value ^ (value>>13))*1274126177) & 0x7fffffff
	return float(value%65536)/65535.0

func clear() -> void:
	visible = false
	instance_count = 0
	for node in plants: node.multimesh.visible_instance_count = 0

static func _drift_field(cell: Vector2i, layer: int) -> float:
	# Smooth bilinear two-scale meadow drift envelope (eliminates harsh 3x3 square patch steps).
	var p := Vector2(cell) / (3.2 if layer == 0 else 4.2)
	var i := Vector2i(floori(p.x), floori(p.y))
	var f := p - Vector2(i)
	f = f * f * (Vector2.ONE * 3.0 - f * 2.0)
	var s := 719 + layer * 37
	var a := lerpf(seed_at(i, s), seed_at(i + Vector2i(1, 0), s), f.x)
	var b := lerpf(seed_at(i + Vector2i(0, 1), s), seed_at(i + Vector2i(1, 1), s), f.x)
	return lerpf(a, b, f.y)

static func _seed_xy(cx: int, cy: int, salt: int) -> float:
	var value: int = (cx*73856093) ^ (cy*19349663) ^ salt
	value = ((value ^ (value>>13))*1274126177) & 0x7fffffff
	return float(value & 65535)/65535.0

func _fill_strip(layer: int, x0: int, x1: int, y0: int, y1: int, spacing: float, inv_scale: float, d_min_x: int, d_min_y: int, dw: int, dlattice: PackedFloat32Array) -> void:
	if x0>x1 or y0>y1: return
	var side: int = _grid_side[layer]
	var active: PackedByteArray = _cell_active[layer]
	var gx_arr: PackedFloat32Array = _cell_gx[layer]
	var gy_arr: PackedFloat32Array = _cell_gy[layer]
	var seed_arr: PackedFloat32Array = _cell_seed[layer]
	var basis_arr: Array[Basis] = _cell_basis0 if layer==0 else _cell_basis1
	var salt_main: int = 198803+layer
	var salt_w: int = 97+layer
	var salt_h: int = 131+layer
	var is_grass: bool = layer==1
	var inv65535 := 1.0/65535.0
	var inv64 := 1.0/64.0
	var sway_axis := Vector3(0.45,0.0,0.893)
	for cy in range(y0,y1+1):
		var sy := cy%side
		if sy<0: sy+=side
		var row_base := sy*side
		var py := float(cy)*inv_scale
		var iy := floori(py)
		var fy := py-float(iy)
		fy = fy*fy*(3.0-2.0*fy)
		var row0 := (iy-d_min_y)*dw
		var row1 := row0+dw
		var cy_hash := cy*19349663
		var cly := cy>>1
		var cly_hash := cly*19349663
		var sx := x0%side
		if sx<0: sx+=side
		for cx in range(x0,x1+1):
			var slot := row_base+sx
			sx+=1
			if sx==side: sx=0
			var cx_hash := cx*73856093
			var v0: int = cx_hash ^ cy_hash ^ salt_main
			v0 = ((v0 ^ (v0>>13))*1274126177) & 0x7fffffff
			var seed := float(v0 & 65535)*inv65535
			var px := float(cx)*inv_scale
			var ix := floori(px)
			var fx := px-float(ix)
			fx = fx*fx*(3.0-2.0*fx)
			var lx := ix-d_min_x
			var a0 := dlattice[row0+lx]
			var a := a0+(dlattice[row0+lx+1]-a0)*fx
			var b0 := dlattice[row1+lx]
			var b := b0+(dlattice[row1+lx+1]-b0)*fx
			var drift := a+(b-a)*fy
			var cutoff := (0.14+(1.0-drift)*0.62) if is_grass else (0.20+(1.0-drift)*0.56)
			if seed<cutoff:
				active[slot] = 0
				continue
			var v1: int = cx_hash ^ cy_hash ^ 17
			v1 = ((v1 ^ (v1>>13))*1274126177) & 0x7fffffff
			var gx := (float(cx)+float(v1 & 65535)*inv65535)*spacing
			var v2: int = cx_hash ^ cy_hash ^ 53
			v2 = ((v2 ^ (v2>>13))*1274126177) & 0x7fffffff
			var gy := (float(cy)+float(v2 & 65535)*inv65535)*spacing
			if is_grass:
				var clx := cx>>1
				var clx_hash := clx*73856093
				var v3: int = clx_hash ^ cly_hash ^ 311
				v3 = ((v3 ^ (v3>>13))*1274126177) & 0x7fffffff
				var v4: int = clx_hash ^ cly_hash ^ 389
				v4 = ((v4 ^ (v4>>13))*1274126177) & 0x7fffffff
				var tx := (float(clx)*2.0+0.5+float(v3 & 65535)*inv65535)*spacing
				var ty := (float(cly)*2.0+0.5+float(v4 & 65535)*inv65535)*spacing
				var w := 0.34*drift
				gx = gx+(tx-gx)*w
				gy = gy+(ty-gy)*w
			var vw: int = cx_hash ^ cy_hash ^ salt_w
			vw = ((vw ^ (vw>>13))*1274126177) & 0x7fffffff
			var w_seed := float(vw & 65535)*inv65535
			var vh: int = cx_hash ^ cy_hash ^ salt_h
			vh = ((vh ^ (vh>>13))*1274126177) & 0x7fffffff
			var h_seed := float(vh & 65535)*inv65535
			var shape: Vector3
			if is_grass:
				shape = Vector3((0.68+w_seed*0.64)*(0.86+drift*0.32),(0.62+h_seed*0.78)*(0.82+drift*0.38),(0.72+(1.0-w_seed)*0.54)*(0.86+drift*0.32))
			else:
				var size_mult := 0.72+w_seed*0.56
				var z_mult := 0.78+h_seed*0.56
				shape = Vector3((0.86+seed*0.28)*size_mult,(0.90+seed*0.20)*size_mult,(0.86+(1.0-seed)*0.28)*z_mult)
			var orient := Basis(Vector3.UP,seed*TAU)
			if is_grass:
				var sway := (0.04+0.12*h_seed)*drift
				orient = Basis(sway_axis,sway)*orient
			active[slot] = 1
			gx_arr[slot] = gx
			gy_arr[slot] = gy
			seed_arr[slot] = seed
			basis_arr[slot] = orient*Basis.from_scale(shape*inv64)

func _update_planting_grid(layer: int, center: Vector2i, spacing: float, reach: int) -> void:
	# Toroidal 2D cell tables hold only deterministic world placement. Camera
	# projection, distance fade and same-frame ownership are never cached.
	if _grid_ready[layer] and _grid_centers[layer]==center: return
	var min_x := center.x-reach; var max_x := center.x+reach
	var min_y := center.y-reach; var max_y := center.y+reach
	var inv_scale := 1.0/(3.2 if layer==0 else 4.2)
	var dsalt := 719+layer*37
	# Precompute the coarse drift lattice once (~20x20 instead of 4x per cell).
	var d_min_x := floori(float(min_x)*inv_scale)
	var d_max_x := floori(float(max_x)*inv_scale)+1
	var d_min_y := floori(float(min_y)*inv_scale)
	var d_max_y := floori(float(max_y)*inv_scale)+1
	var dw := d_max_x-d_min_x+1
	var dh := d_max_y-d_min_y+1
	var dlattice := PackedFloat32Array(); dlattice.resize(dw*dh)
	for ly in dh:
		var wy := d_min_y+ly
		var lrow := ly*dw
		for lx in dw:
			dlattice[lrow+lx] = _seed_xy(d_min_x+lx,wy,dsalt)
	var prev_center := _grid_centers[layer]
	var reuse := _grid_ready[layer] and absi(center.x-prev_center.x)<=reach and absi(center.y-prev_center.y)<=reach
	if reuse:
		# Toroidal indexing keeps every surviving cell in place with zero copies;
		# only the newly entered perimeter strips are generated.
		var pmin_x := prev_center.x-reach; var pmax_x := prev_center.x+reach
		var pmin_y := prev_center.y-reach; var pmax_y := prev_center.y+reach
		if min_y<pmin_y: _fill_strip(layer,min_x,max_x,min_y,pmin_y-1,spacing,inv_scale,d_min_x,d_min_y,dw,dlattice)
		if max_y>pmax_y: _fill_strip(layer,min_x,max_x,pmax_y+1,max_y,spacing,inv_scale,d_min_x,d_min_y,dw,dlattice)
		var oy0 := maxi(min_y,pmin_y); var oy1 := mini(max_y,pmax_y)
		if min_x<pmin_x: _fill_strip(layer,min_x,pmin_x-1,oy0,oy1,spacing,inv_scale,d_min_x,d_min_y,dw,dlattice)
		if max_x>pmax_x: _fill_strip(layer,pmax_x+1,max_x,oy0,oy1,spacing,inv_scale,d_min_x,d_min_y,dw,dlattice)
	else:
		_fill_strip(layer,min_x,max_x,min_y,max_y,spacing,inv_scale,d_min_x,d_min_y,dw,dlattice)
	_grid_centers[layer]=center
	_grid_ready[layer]=true
	_grid_build_count+=1

static func _finite_num(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

## ground_owners: object indices drawn as open ground this frame although the
## original painted them (a kill's impact sprite replaced by its blast, see
## pc_tactical_effects.blast_sprites). Plants grow there as on the ground
## around them; without this the grass under the sprite's footprint vanished
## and left a bald patch in front of the wreck.
func prepare(data: Dictionary, mapping: Dictionary, ownership: Texture2D, ground_owners: Dictionary = {}) -> void:
	clear()
	if mapping.is_empty() or ownership==null: return
	var background: Dictionary = data.background if data.get("background") is Dictionary else {}
	var colors: Array = background.colors if background.get("colors") is Array else []
	if background.get("kind","")!="horizon" or colors.size()!=2 or int(colors[0])!=5 or int(colors[1])!=8: return
	var raw_camera: Variant = data.get("camera")
	var raw_objects: Variant = data.get("objects")
	if not raw_camera is Dictionary or not raw_objects is Array: return
	var frame: Dictionary = raw_camera
	var objects: Array = raw_objects
	var raw_origin: Variant = mapping.get("origin")
	var raw_inverse: Variant = mapping.get("inverse")
	if not raw_origin is Vector3 or not raw_inverse is Basis: return
	var origin: Vector3 = raw_origin
	if not origin.is_finite() or origin.z<=0.0: return
	var line_val: Variant = background.get("line")
	if not line_val is Array or line_val.size()!=2: return
	var line: Array = line_val
	if not line[0] is Array or line[0].size()<2 or not line[1] is Array or line[1].size()<2: return
	if not _finite_num(line[0][0]) or not _finite_num(line[0][1]) or not _finite_num(line[1][0]) or not _finite_num(line[1][1]): return
	var a := Vector2(float(line[0][0]),float(line[0][1]))
	var b := Vector2(float(line[1][0]),float(line[1][1]))
	if a.x>b.x:
		var swap := a; a=b; b=swap
	var delta := b-a
	if absf(delta.x)<0.001 or not delta.is_finite(): return
	var near_val: Variant = frame.get("near_raw")
	var focal_val: Variant = frame.get("focal_pixels")
	if not _finite_num(near_val) or not _finite_num(focal_val): return
	var near_raw: float = float(near_val)
	var focal: float = float(focal_val)
	if near_raw<=0.0 or focal<=0.0: return
	var center_val: Variant = frame.get("center")
	if not center_val is Array or center_val.size()!=2 or not _finite_num(center_val[0]) or not _finite_num(center_val[1]): return
	var cx: float = float(center_val[0])
	var cy: float = float(center_val[1])
	var clip_val: Variant = frame.get("clip")
	if not clip_val is Array or clip_val.size()!=4: return
	for k in 4:
		if not _finite_num(clip_val[k]): return
	var clip_x0: float = float(clip_val[0])
	var clip_y0: float = float(clip_val[1])
	var clip_w: float = float(clip_val[2])-clip_x0+1.0
	var clip_h: float = float(clip_val[3])-clip_y0+1.0
	if not is_finite(clip_w) or not is_finite(clip_h) or clip_w<=0.0 or clip_h<=0.0: return
	var inv_basis: Basis = raw_inverse
	if not inv_basis.is_finite(): return
	var inv_det: float = inv_basis.determinant()
	if not is_finite(inv_det) or absf(inv_det)<=1e-6: return
	var view: Basis = inv_basis.inverse()
	if not view.is_finite(): return
	var axis := Basis(Vector3.RIGHT,Vector3.FORWARD,Vector3.UP)
	var orientation := axis*view*axis.inverse()
	var clip := Rect2(Vector2(clip_x0,clip_y0),Vector2(clip_w,clip_h))
	# Only positively identified, flat field surfaces join the ground backdrop.
	# No actor, road, water, slope or uncertain source polygon is admitted.
	var obj_count := objects.size()
	var allowed_bytes := PackedByteArray()
	allowed_bytes.resize((obj_count+1)*4)
	allowed_bytes[0]=255; allowed_bytes[1]=255; allowed_bytes[2]=255; allowed_bytes[3]=255
	var origin_z := origin.z
	for i in obj_count:
		var flat: bool = i in ground_owners
		if not flat:
			var object: Dictionary = objects[i]
			if int(object.get("root",-1))==5109 and not object.has("sprite"):
				var polys: Array = object.get("polygons",[])
				if polys.size()==1 and object.get("round_forms",[]).is_empty():
					var polygon: Dictionary = polys[0]
					if Terrain.surface_kind(object,polygon)==1:
						flat = true
						for raw: Array in polygon.camera_vertices:
							var local: Vector3 = inv_basis*Vector3(raw[0],raw[1],raw[2])
							if not local.is_finite() or absf(local.z+origin_z)>=1.0:
								flat = false
								break
		if flat:
			var off := (i+1)*4
			allowed_bytes[off]=255; allowed_bytes[off+1]=255; allowed_bytes[off+2]=255; allowed_bytes[off+3]=255
	material.set_shader_parameter("source_ownership",ownership)
	# The whitelist only changes with the object list; identical bytes keep the
	# uploaded texture, and a changed list gets a fresh exact one.
	if _allowed_texture==null or allowed_bytes!=_allowed_bytes:
		_allowed_bytes=allowed_bytes
		var allowed_img := Image.create_from_data(obj_count+1,1,false,Image.FORMAT_RGBA8,allowed_bytes)
		if _allowed_texture!=null and DisplayServer.get_name()!="headless" and int(_allowed_texture.get_width())==obj_count+1:
			_allowed_texture.update(allowed_img)
		else:
			_allowed_texture=ImageTexture.create_from_image(allowed_img)
			material.set_shader_parameter("allowed_ground",_allowed_texture)
	material.set_shader_parameter("owner_count",float(obj_count+1))
	material.set_shader_parameter("source_origin",clip.position)
	material.set_shader_parameter("source_dimensions",clip.size)
	material.set_shader_parameter("source_center",Vector2(cx,cy))
	material.set_shader_parameter("source_focal",focal)
	material.set_shader_parameter("camera_to_local",inv_basis)
	material.set_shader_parameter("source_eye_height",origin_z)
	material.set_shader_parameter("horizon",Vector3(-delta.y,delta.x,delta.y*a.x-delta.x*a.y)/delta.length())
	var ox := origin.x
	var oy := origin.y
	var near_cutoff := near_raw+32.0
	var clip_x1 := clip.end.x
	var clip_y1 := clip.end.y
	var inv_clip_w := 1.0/clip_w
	var inv_clip_h := 1.0/clip_h
	var neg_origin_z := -origin_z
	var vxx := view.x.x; var vyx := view.y.x; var vzx_z := view.z.x*neg_origin_z
	var vxy := view.x.y; var vyy := view.y.y; var vzy_z := view.z.y*neg_origin_z
	var vxz := view.x.z; var vyz := view.y.z; var vzz_z := view.z.z*neg_origin_z
	var inv64 := 1.0/64.0
	# Exact ground-plane linear half-planes (valid for arbitrary 3D view rotation):
	# 0: near plane  (raw_y >= near_cutoff)
	# 1: left clip   (raw_x*focal - (clip_x0 - cx)*raw_y >= 0)
	# 2: right clip  ((clip_x1 - cx)*raw_y - raw_x*focal >= 0)
	# 3: bottom clip (raw_z*focal + (clip_y1 - cy)*raw_y >= 0)
	var hp0_a := vxy; var hp0_b := vyy; var hp0_c := vzy_z-near_cutoff
	var kx0 := clip_x0-cx
	var hp1_a := vxx*focal-kx0*vxy; var hp1_b := vyx*focal-kx0*vyy; var hp1_c := vzx_z*focal-kx0*vzy_z
	var kx1 := clip_x1-cx
	var hp2_a := kx1*vxy-vxx*focal; var hp2_b := kx1*vyy-vyx*focal; var hp2_c := kx1*vzy_z-vzx_z*focal
	var ky1 := clip_y1-cy
	var hp3_a := vxz*focal+ky1*vxy; var hp3_b := vyz*focal+ky1*vyy; var hp3_c := vzz_z*focal+ky1*vzy_z
	for layer in 2:
		var spacing: float = LAYERS[layer][0]
		var inv_spacing := 1.0/spacing
		var radius: float = LAYERS[layer][1]
		var radius_sq: float = radius*radius
		var fade_start: float = radius*0.76
		var fade_start_sq: float = fade_start*fade_start
		var center := Vector2i(floori(ox*inv_spacing),floori(oy*inv_spacing))
		var reach := ceili(radius*inv_spacing)
		_update_planting_grid(layer,center,spacing,reach)
		var side: int = _grid_side[layer]
		var active: PackedByteArray = _cell_active[layer]
		var gx_arr: PackedFloat32Array = _cell_gx[layer]
		var gy_arr: PackedFloat32Array = _cell_gy[layer]
		var seed_arr: PackedFloat32Array = _cell_seed[layer]
		var basis_arr: Array[Basis] = _cell_basis0 if layer==0 else _cell_basis1
		var keys: PackedInt64Array = _sort_keys[layer]
		var vis_slot: PackedInt32Array = _vis_slot[layer]
		var vis_rx: PackedFloat32Array = _vis_rx[layer]
		var vis_ry: PackedFloat32Array = _vis_ry[layer]
		var vis_rz: PackedFloat32Array = _vis_rz[layer]
		var vis_px: PackedFloat32Array = _vis_px[layer]
		var vis_py: PackedFloat32Array = _vis_py[layer]
		var vis_sf: PackedFloat32Array = _vis_sf[layer]
		var flayer := float(layer)
		var count := 0
		var min_x := center.x-reach; var max_x := center.x+reach
		var min_y := center.y-reach; var max_y := center.y+reach
		var pad0 := (absf(hp0_a)+absf(hp0_b))*spacing*1.02
		var pad1 := (absf(hp1_a)+absf(hp1_b))*spacing*1.02
		var pad2 := (absf(hp2_a)+absf(hp2_b))*spacing*1.02
		var pad3 := (absf(hp3_a)+absf(hp3_b))*spacing*1.02
		for cell_y in range(min_y,max_y+1):
			var dy_mid := oy-(float(cell_y)+0.5)*spacing
			var dy_near := maxf(0.0,absf(dy_mid)-spacing)
			if dy_near>=radius: continue
			var chord := sqrt(maxf(0.0,radius_sq-dy_near*dy_near))+spacing
			var dx_lo := -chord; var dx_hi := chord
			var rhs0 := hp0_b*dy_mid+hp0_c+pad0
			if hp0_a>1e-6: dx_lo=maxf(dx_lo,-rhs0/hp0_a)
			elif hp0_a<-1e-6: dx_hi=minf(dx_hi,-rhs0/hp0_a)
			elif rhs0<0.0: continue
			if dx_lo>dx_hi: continue
			var rhs1 := hp1_b*dy_mid+hp1_c+pad1
			if hp1_a>1e-6: dx_lo=maxf(dx_lo,-rhs1/hp1_a)
			elif hp1_a<-1e-6: dx_hi=minf(dx_hi,-rhs1/hp1_a)
			elif rhs1<0.0: continue
			if dx_lo>dx_hi: continue
			var rhs2 := hp2_b*dy_mid+hp2_c+pad2
			if hp2_a>1e-6: dx_lo=maxf(dx_lo,-rhs2/hp2_a)
			elif hp2_a<-1e-6: dx_hi=minf(dx_hi,-rhs2/hp2_a)
			elif rhs2<0.0: continue
			if dx_lo>dx_hi: continue
			var rhs3 := hp3_b*dy_mid+hp3_c+pad3
			if hp3_a>1e-6: dx_lo=maxf(dx_lo,-rhs3/hp3_a)
			elif hp3_a<-1e-6: dx_hi=minf(dx_hi,-rhs3/hp3_a)
			elif rhs3<0.0: continue
			if dx_lo>dx_hi: continue
			var cx_lo := maxi(min_x,floori((ox+dx_lo)*inv_spacing-0.5))
			var cx_hi := mini(max_x,ceili((ox+dx_hi)*inv_spacing-0.5))
			if cx_lo>cx_hi: continue
			var sy := cell_y%side
			if sy<0: sy+=side
			var row_base := sy*side
			var sx := cx_lo%side
			if sx<0: sx+=side
			for cell_x in range(cx_lo,cx_hi+1):
				var slot := row_base+sx
				sx+=1
				if sx==side: sx=0
				if active[slot]==0: continue
				var dx := gx_arr[slot]-ox
				var dy := oy-gy_arr[slot]
				var raw_y := vxy*dx+vyy*dy+vzy_z
				if raw_y<near_cutoff: continue
				var dist_sq := dx*dx+dy*dy
				if dist_sq>=radius_sq: continue
				var inv_y := focal/raw_y
				var raw_x := vxx*dx+vyx*dy+vzx_z
				var proj_x := cx+raw_x*inv_y
				if proj_x<clip_x0 or proj_x>=clip_x1: continue
				var raw_z := vxz*dx+vyz*dy+vzz_z
				var proj_y := cy-raw_z*inv_y
				if proj_y<clip_y0 or proj_y>=clip_y1: continue
				var seed := seed_arr[slot]
				var sf := (0.7+seed*0.9) if dist_sq<=fade_start_sq else (0.7+seed*0.9)*(1.0-smoothstep(fade_start,radius,sqrt(dist_sq)))
				if sf<=0.001: continue
				# Pack descending depth (1/1024 source-unit precision) + visit index into a
				# 64-bit integer so C++ PackedInt64Array.sort() replaces GDScript lambdas.
				var depth_key := 0x7fffffff-mini(int(raw_y*1024.0),0x7fffffff)
				keys[count] = (depth_key<<16)|count
				vis_slot[count] = slot
				vis_rx[count] = raw_x
				vis_ry[count] = raw_y
				vis_rz[count] = raw_z
				vis_px[count] = proj_x
				vis_py[count] = proj_y
				vis_sf[count] = sf
				count+=1
		# Transparent draw order is far to near; convex lobes have backface culling.
		var mm: MultiMesh = plants[layer].multimesh
		if count>0:
			var active_keys := keys.slice(0,count)
			active_keys.sort()
			var buffer: PackedFloat32Array = _buffers[layer]
			for i in count:
				var vi := active_keys[i]&0xffff
				var slot := vis_slot[vi]
				var sf := vis_sf[vi]
				var mb: Basis = orientation*basis_arr[slot]
				var mx := mb.x*sf; var my := mb.y*sf; var mz := mb.z*sf
				var dst := i*STRIDE
				buffer[dst]=mx.x; buffer[dst+1]=my.x; buffer[dst+2]=mz.x; buffer[dst+3]=vis_rx[vi]*inv64
				buffer[dst+4]=mx.y; buffer[dst+5]=my.y; buffer[dst+6]=mz.y; buffer[dst+7]=vis_rz[vi]*inv64
				buffer[dst+8]=mx.z; buffer[dst+9]=my.z; buffer[dst+10]=mz.z; buffer[dst+11]=-vis_ry[vi]*inv64
				buffer[dst+12]=(vis_px[vi]-clip_x0)*inv_clip_w; buffer[dst+13]=(vis_py[vi]-clip_y0)*inv_clip_h; buffer[dst+14]=seed_arr[slot]; buffer[dst+15]=flayer
			# Instances past visible_instance_count keep stale data and are not drawn.
			mm.buffer = buffer
		mm.visible_instance_count = count
		instance_count += count
	visible = instance_count>0
