extends SceneTree
## Bounded Blender presentation assets, independent of placement/admission logic.
const Foliage=preload("res://scripts/pc_tactical_foliage.gd")
var checks:=0
var errors:Array[String]=[]
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:errors.append(label)
## Revision 2 vertex stream: per variant (1..3) leaf/stem/blossom triangle
## counts and leaf bounds, decoded from UV = (2+occlusion, 2+id+0.9*t).
func variant_census(mesh:ArrayMesh)->Dictionary:
	var arrays:=mesh.surface_get_arrays(0)
	var vertices:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var uv:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
	var tags:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV2]
	var census:={"leaf":[0,0,0,0],"stem":[0,0,0,0],"blossom":[0,0,0,0],"occlusion_min":INF,"occlusion_max":-INF,"half_width":[0.0,0.0,0.0,0.0],"height":[0.0,0.0,0.0,0.0],"near_only":0}
	for i in range(6,vertices.size(),3):
		var id:=int(floorf(uv[i].y-2.0+0.001))
		var variant:=id%4
		var kind:=floorf(tags[i].x*2.0)/2.0
		var key:="blossom" if (id&4)!=0 else "leaf" if kind==0.0 else "stem"
		if (id&8)!=0:census.near_only+=1
		census[key][variant]+=1
		for j in 3:
			var p:=vertices[i+j]
			census.occlusion_min=minf(census.occlusion_min,uv[i+j].x-2.0)
			census.occlusion_max=maxf(census.occlusion_max,uv[i+j].x-2.0)
			census.half_width[variant]=maxf(census.half_width[variant],maxf(absf(p.x),absf(p.z)))
			census.height[variant]=maxf(census.height[variant],p.y)
	return census
func _initialize()->void:
	# GLSL ES leaves smoothstep undefined for equal or descending edges.
	# A driver that happens to invert those ramps can hide this in GPU tests.
	var ramp:=RegEx.create_from_string(r"smoothstep\s*\(\s*(-?[0-9.]+)\s*,\s*(-?[0-9.]+)\s*,")
	for layer:String in ["groundlight","polish"]:
		var source:=FileAccess.get_file_as_string("res://scripts/pc_tactical_"+layer+".gdshaderinc")
		var ramps:=ramp.search_all(source)
		check(not ramps.is_empty(),layer+": found terrain and vegetation ramps")
		for hit:RegExMatch in ramps:
			check(hit.get_string(1).to_float()<hit.get_string(2).to_float(),layer+": unordered "+hit.get_string())
		if layer=="groundlight":
			# Both inner grass limits are strictly inside the outer lip, even
			# on the narrowest strip. These ramps have no literal endpoints.
			for edge:String in ["lip_dist","shore_dist"]:
				var reversed:=RegEx.create_from_string(r"smoothstep\s*\(\s*"+edge+r"\s*,\s*grass_reach\s*,")
				check(reversed.search(source)==null,"descending grass fringe at "+edge)
	# A desktop compiler can fold pow(signed_offset, 2.0) to a multiply
	# while WebGL receives a negative base. Check callers as well as the GPU probe.
	for path:String in ["pc_tactical_groundlight.gdshaderinc","pc_tactical_field.gdshaderinc","pc_tactical_effects.gdshader","cover_scene.gd"]:
		var code := FileAccess.get_file_as_string("res://scripts/"+path)
		check("pc_gaussian(" in code and "exp(-pow(" not in code,path+": signed highlight and shadow offsets")
	var foliage := FileAccess.get_file_as_string("res://scripts/pc_tactical_foliage.gdshader")
	check("pow(1.0-abs(dot(" not in foliage and not foliage.is_empty(),"roundoff-safe grazing angles")
	for name:String in ["shrub","grass"]:
		var mesh:=Foliage._authored_mesh(name)
		if not ResourceLoader.exists("res://assets/tactical_world_v1/"+name+".tres"):
			var fallback:=Foliage._shrub() if name=="shrub" else Foliage._grass()
			check(mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]==fallback.surface_get_arrays(0)[Mesh.ARRAY_VERTEX],name+": source-only kit retains exact optional fallback")
			continue
		check(Foliage._valid_authored_mesh(mesh,name),name+": installed native mesh validates author, geometry and exact footprint")
		check(mesh.get_meta("author_sha256","")==Foliage.WORLD_AUTHOR_SHA,name+": genuine authored resource selected")
		var census:=variant_census(mesh)
		for variant in [1,2,3]:
			check(census.leaf[variant]>=(240 if name=="shrub" else 60),name+": silhouette variant %d carries a full leaf mass"%variant)
		check(census.leaf[0]==0 and census.blossom[0]==0 and census.blossom[1]==0,name+": every leaf belongs to exactly one variant")
		check(census.near_only>0,name+": near-only parts are tagged for distance flattening")
		check(census.occlusion_min>=0.0 and census.occlusion_max<=1.0 and census.occlusion_max-census.occlusion_min>0.4,name+": baked occlusion spans shade to light")
		if name=="shrub":
			# Rounded, low bushes: never wider than the footprint, never a pancake.
			for variant in [1,2,3]:
				check(census.stem[variant]>0,"shrub variant %d keeps rooted stems"%variant)
				check(census.half_width[variant]<=15.0 and census.height[variant]/census.half_width[variant]>0.65,"shrub variant %d is a rounded mound, not a flat pile"%variant)
			check(census.blossom==[0,0,0,0],"shrubs carry no separate head geometry")
		else:
			check(census.blossom[2]>0 and census.blossom[3]>0,"grass seed heads and wildflowers exist in their own variants")
			for variant in [1,2,3]:
				check(census.height[variant]<=11.0 and census.half_width[variant]<=6.5,"grass variant %d stays a low tuft"%variant)
		var stale:ArrayMesh=mesh.duplicate()
		stale.set_meta("author_sha256","stale")
		check(not Foliage._valid_authored_mesh(stale,name),name+": stale author rejected")
		stale=mesh.duplicate();stale.set_meta("tactical_world_revision",Foliage.WORLD_REVISION+1)
		check(not Foliage._valid_authored_mesh(stale,name),name+": unsupported revision rejected")
		var arrays:=mesh.surface_get_arrays(0)
		var vertices:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX].duplicate()
		vertices[0]=vertices[0]+Vector3.RIGHT;arrays[Mesh.ARRAY_VERTEX]=vertices
		var shifted:=ArrayMesh.new();shifted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		shifted.set_meta("author_sha256",Foliage.WORLD_AUTHOR_SHA);shifted.set_meta("tactical_world_revision",Foliage.WORLD_REVISION)
		check(not Foliage._valid_authored_mesh(shifted,name),name+": modified footprint rejected")
		arrays=mesh.surface_get_arrays(0)
		var coded:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV].duplicate()
		coded[6]=Vector2(0.5,0.5);arrays[Mesh.ARRAY_TEX_UV]=coded
		var uncoded:=ArrayMesh.new();uncoded.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		uncoded.set_meta("author_sha256",Foliage.WORLD_AUTHOR_SHA);uncoded.set_meta("tactical_world_revision",Foliage.WORLD_REVISION)
		check(not Foliage._valid_authored_mesh(uncoded,name),name+": leaf without occlusion/variant code rejected")
	check(not Foliage._valid_authored_mesh(ArrayMesh.new(),"shrub"),"empty resource rejected safely")
	check(Foliage._authored_mesh("unavailable").surface_get_arrays(0)[Mesh.ARRAY_VERTEX]==Foliage._grass().surface_get_arrays(0)[Mesh.ARRAY_VERTEX],"absent resource uses exact incumbent fallback")
	var plants:=Foliage.new()
	check(plants.plants.size()==2,"exact two foliage MultiMesh batches retained")
	for layer in 2:
		var cells:int=2*ceili(Foliage.LAYERS[layer][1]/Foliage.LAYERS[layer][0])+1
		check(plants.plants[layer].multimesh.instance_count==cells*cells,"original grid allocation retained")
	# Grass skirts read shrub sites through _shrub_site, which must mirror the
	# shrub grid exactly or rings would circle bushes that are not there.
	var spacing:float=Foliage.LAYERS[0][0]
	var reach:int=ceili(Foliage.LAYERS[0][1]/spacing)
	plants._update_planting_grid(0,Vector2i(363,679),spacing,reach)
	var mirrored:=0;var mismatched:=0
	for cy in range(679-reach,679+reach+1):
		for cx in range(363-reach,363+reach+1):
			var slot:=posmod(cy,plants._grid_side[0])*plants._grid_side[0]+posmod(cx,plants._grid_side[0])
			var site:Vector3=Foliage._shrub_site(cx,cy)
			var planted:bool=plants._cell_active[0][slot]==1
			if planted!=(site.z>0.0):mismatched+=1
			elif planted:
				mirrored+=1
				if absf(site.x-plants._cell_gx[0][slot])>0.01 or absf(site.y-plants._cell_gy[0][slot])>0.01:mismatched+=1
	check(mirrored>50 and mismatched==0,"shrub sites mirror the shrub planting grid (%d planted, %d mismatched)"%[mirrored,mismatched])
	plants.free()
	print("PC_TACTICAL_WORLD: %d checks, %d errors"%[checks,errors.size()])
	for error in errors:printerr("FAIL: "+error)
	quit(0 if errors.is_empty() else 1)
