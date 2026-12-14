extends SceneTree
## Tactical conifer atlas contract (headless): pinned loader, mip-strip
## assembly, per-cell coverage preservation, shader/atlas layout agreement and
## variant distribution. Modern's pinned illustration is never touched.
## ./tools/godot.sh --headless --script res://tests/test_pc_tactical_trees.gd
const Modern = preload("res://scripts/pc_modern_assets.gd")
var checks := 0
var failures: Array[String] = []

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures.append(label)

func _initialize() -> void:
	var root := ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	check(Modern.TREE_HASH=="4570dea75ccd1f72c7675fc94773aed0495056d2798753dfdbaa4d9f3d131ed7","Modern illustration pin unchanged")
	layout_contract(root)
	variant_contract()
	check(Modern.tactical_tree_chain_bytes()==33554428,"mip chain is 33554428 bytes")
	check(Modern.tactical_tree_image(PackedByteArray())==null,"empty chain rejected")
	var short := PackedByteArray(); short.resize(4096*1536*4)
	check(Modern.tactical_tree_image(short)==null,"chain without mips rejected")
	var spec := {"schema":2.0,"shape_index":103.0,"file":"atlas.rgba.zst","sha256":Modern.TACTICAL_TREE_HASH,
		"atlas_size":[4096.0,1536.0],"alpha_cutoff":0.5,"bytes":33554428.0}
	check(Modern.valid_tree_manifest(spec),"exact atlas contract accepted")
	for field in ["schema","shape_index","bytes","alpha_cutoff"]:
		for wrong in [null,str(spec[field]),spec[field]+0.25]:
			var malformed:=spec.duplicate()
			malformed[field]=wrong
			check(not Modern.valid_tree_manifest(malformed),"malformed "+field+" field falls back")
	for field in ["file","sha256","atlas_size"]:
		var malformed:=spec.duplicate()
		malformed[field]=42
		check(not Modern.valid_tree_manifest(malformed),"wrong type for "+field+" falls back")
	var art := Modern.new()
	check(art.ensure_tactical_trees()==null,"no load before load_assets names a root")
	var present := FileAccess.file_exists(root.path_join(Modern.TACTICAL_TREE_DIR).path_join("manifest.json"))
	if present:
		var started := Time.get_ticks_usec()
		check(art.load_tactical_trees(root),"pinned Tactical tree atlas loads")
		print("PC_TACTICAL_TREES: load %.0f ms"%((Time.get_ticks_usec()-started)/1000.0))
		var texture := art.tactical_tree_texture
		check(texture!=null and texture.get_size()==Vector2(Modern.TACTICAL_TREE_SIZE),"atlas is 4096x1536")
		if texture!=null:
			var image: Image = texture.get_image()
			check(image.has_mipmaps() and image.get_mipmap_count()==12,"full authored mip chain (12 levels)")
			coverage_contract(image)
		check(not art.load_tactical_trees(root.path_join("missing")) and art.tactical_tree_texture==null,"failed load clears the atlas")
		check(art.tree_texture==null,"Tactical loader leaves the Modern tree slot alone")
	else:
		print("PC_TACTICAL_TREES: atlas not present locally; loader/coverage checks skipped")
	for failure in failures: printerr("FAIL: "+failure)
	print("PC_TACTICAL_TREES: %d checks, %d errors%s"%[checks,failures.size(),"" if present else "; atlas absent"])
	quit(0 if failures.is_empty() else 1)

## The include's layout constants must equal the loader's and the builder's.
func layout_contract(root: String) -> void:
	var source := FileAccess.get_file_as_string("res://scripts/pc_tactical_trees.gdshaderinc")
	check(source.contains("const vec2 TACTICAL_TREE_ATLAS = vec2(4096.0,1536.0);"),"shader atlas size matches loader")
	check(source.contains("const vec2 TACTICAL_TREE_CELL = vec2(512.0,768.0);"),"shader cell size matches builder")
	check(source.contains("const float TACTICAL_TREE_GUTTER = 8.0;"),"shader gutter matches builder")
	check(source.contains("const float TACTICAL_TREE_CUTOFF = 0.5;"),"shader cutoff matches builder")
	check(source.contains("if(!tactical_tree_atlas_ready)return textureGrad(atlas,legacy_uv,dx,dy);"),"unbound atlas samples the illustration unchanged")
	check(not source.contains("TIME"),"no clock in tree shading")
	var builder := FileAccess.get_file_as_string(root.path_join("tools/build_tactical_trees.py"))
	check(builder.contains("CELL = (512, 768)") and builder.contains("GUTTER = 8") and builder.contains("CUTOFF = 0.5"),"builder layout matches shader")

# Double-precision mirror of tactical_tree_hash / tactical_tree_variant. The GPU
# evaluates float32, so only distribution properties are asserted.
static func hash2(p: Vector2) -> float:
	var p3 := Vector3(p.x,p.y,p.x)*0.1031
	p3 = Vector3(p3.x-floorf(p3.x),p3.y-floorf(p3.y),p3.z-floorf(p3.z))
	p3 += Vector3.ONE*p3.dot(Vector3(p3.y,p3.z,p3.x)+Vector3.ONE*33.33)
	var v := (p3.x+p3.y)*p3.z
	return v-floorf(v)

static func cell(placement: float, plane: float) -> Vector2i:
	var k := floorf(clampf(placement,0.0,1.0)*256.0+0.5)
	var tree := floorf(hash2(Vector2(k,17.0))*3.9999)
	var turn := floorf(hash2(Vector2(k,53.0))*3.9999)
	var o := fmod(turn+plane,4.0)
	return Vector2i(int(tree*2.0+fmod(o,2.0)),1 if o>=2.0 else 0)

func variant_contract() -> void:
	var seen := {}
	var same_plane := 0
	var twins := 0
	var pairs := 0
	for k in 257:
		var a := cell(k/256.0,0.0)
		var b := cell(k/256.0,1.0)
		seen[a]=true;seen[b]=true
		if a.x==b.x: same_plane += 1
		# Trees sit on a 4096-unit grid: neighbours differ by 18 or 15 in k.
		for step in [18,15,257-18,257-15]:
			var n := cell(posmod(k+step,257)/256.0,0.0)
			pairs += 1
			if n==a: twins += 1
	check(seen.size()==16,"all 8 cells, mirrored and not, are reachable (%d)"%seen.size())
	check(same_plane==0,"the two crossed planes of one tree never show the same view")
	check(float(twins)/pairs<0.12,"grid neighbours rarely twins (%.3f)"%(float(twins)/pairs))

## Opaque crown fraction at the shader cutoff, per cell and mip level, against level 0
## and against the pinned illustration's 0.74 (HEAD Tactical 0.737 to 0.743). Species
## differ (the open spruce is airier), so each cell has a wider band than the mean.
func coverage_contract(image: Image) -> void:
	var worst := 0.0
	var total := 0.0
	for level in 7:
		var size := Vector2i(maxi(4096>>level,1),maxi(1536>>level,1))
		var offset := image.get_mipmap_offset(level)
		var bytes := image.get_data().slice(offset,offset+size.x*size.y*4)
		var cw := 512>>level
		var ch := 768>>level
		var stride := maxi(1,cw/128)
		for c in 8:
			var inside := 0
			var opaque := 0
			for y in range(0,ch,stride):
				var v := ((y+0.5)/ch*768.0-8.0)/752.0
				if v<0.005 or v>0.805: continue
				var half := 0.5*(v-0.005)/0.8
				for x in range(0,cw,stride):
					var u := ((x+0.5)/cw*512.0-8.0)/496.0
					if absf(u-0.5)>half: continue
					inside += 1
					if bytes[((y*size.x)+c*cw+x)*4+3]>=128: opaque += 1
			var fraction := float(opaque)/maxi(inside,1)
			if level==0:
				total += fraction/8.0
				check(fraction>0.60 and fraction<0.82,"cell %d crown opaque fraction %.3f near the illustration's 0.74"%[c,fraction])
			else: worst = maxf(worst,absf(fraction-_level0(image,c)))
	check(total>0.66 and total<0.80,"mean crown opaque fraction %.3f near the illustration's 0.74"%total)
	check(worst<0.03,"mips preserve each cell's opaque crown fraction (worst %.3f)"%worst)

var _level0_cache := {}
func _level0(image: Image, c: int) -> float:
	if _level0_cache.has(c): return _level0_cache[c]
	var bytes := image.get_data()
	var inside := 0
	var opaque := 0
	for y in range(0,768,4):
		var v := ((y+0.5)-8.0)/752.0
		if v<0.005 or v>0.805: continue
		var half := 0.5*(v-0.005)/0.8
		for x in range(0,512,4):
			var u := ((x+0.5)-8.0)/496.0
			if absf(u-0.5)>half: continue
			inside += 1
			if bytes[((y*4096)+c*512+x)*4+3]>=128: opaque += 1
	_level0_cache[c] = float(opaque)/maxi(inside,1)
	return _level0_cache[c]
