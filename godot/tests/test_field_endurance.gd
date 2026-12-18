extends SceneTree
## Deterministic presentation-clock exercise, independent of local art or saves.
const Effects = preload("res://scripts/pc_tactical_effects.gd")
const Vehicle = preload("res://scripts/range_vehicle.gdshader")
var checks := 0
var errors: Array[String] = []

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: errors.append(label)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var fx := Effects.new()
	root.add_child(fx)
	var field = fx.air
	field.show()
	var mat := ShaderMaterial.new()
	mat.shader = Vehicle
	for cycle in 4:
		for i in 100:
			var pos := Vector3(i%10,0,i/10)
			field.contact(pos)
			field.drive(i,115,pos,Vector3.RIGHT,mat,0.025)
			field.drive(i,115,pos+Vector3.RIGHT,Vector3.RIGHT,mat,0.025)
			field.burst(pos)
		check(field.events.size()==12 and field.scuffs.size()==32,"bounded event histories")
		check(field.tracks.size()==96 and field.drivers.size()==64,"bounded tracks and drivers")
		field.drive(99,117,Vector3.ZERO,Vector3.RIGHT,mat,0.025)
		check(field.drivers.size()==64 and field.drivers.has(36),"pool reuse keeps unrelated driver")
		field.advance(0.05)
		check(field.lamp.visible,"ignition light")
		field.hide()
		field.advance(299.0)
		field.show()
		field.advance(0.1)
		check(not field.events.is_empty() and not field.lamp.visible,"no replay on late return")
		field.advance(6.0)
		check(field.drivers.is_empty() and field.events.is_empty(),"expired motion and fire")
		check(field.tracks.size()==96 and field.scuffs.size()==32,"ground scars retained")
	check(field.time>=1200,"twenty simulated minutes")
	fx.reset_dynamics()
	check(field.tracks.is_empty() and field.scuffs.is_empty() and field.time==0,"clean timeline")
	check_identity(fx)
	fx.free()
	check_lighting()
	for error in errors: printerr("FAIL: ",error)
	print("FIELD_ENDURANCE: %d checks, %d errors"%[checks,errors.size()])
	quit(0 if errors.is_empty() else 1)

func check_identity(fx: Node3D) -> void:
	var actor := {"dynamic_instance":true,"pointer":99,"shape_index":129,"world_position_raw":[120,40,20]}
	var packet := {"sequence":1,"objects":[actor],"world":{"dynamic":[actor]}}
	fx.clock_enabled=true
	fx._observe_kills(packet)
	actor.shape_index=130
	packet.sequence+=1
	fx._observe_kills(packet)
	check(fx.tosses.has(99),"observed wreck")
	fx.air.burst(Vector3.ZERO,99)
	fx.air.burst(Vector3.ZERO) # Independent disturbance at the same point.
	packet.objects=[]
	packet.sequence+=1
	fx._observe_kills(packet)
	check(fx.air.events.size()==2,"off-camera wreck still loaded")
	actor.world_position_raw=[300,40,20]
	packet.sequence+=1
	fx._observe_kills(packet)
	check(fx.air.events.size()==1 and fx.air.events[0].owner==-1 and fx.tosses.is_empty(),"reused slot loses only its own fire")

func check_lighting() -> void:
	var field := preload("res://scripts/field_layer.gd").new()
	var bounce = field.bounce
	bounce.quality=2
	field.trees.append(Vector3(-0.1,0,0))
	field.trees.append(Vector3(23.8,0,0))
	var box := BoxMesh.new()
	var parts: Array[MeshInstance3D]=[]
	for i in 2:
		var part := MeshInstance3D.new()
		part.mesh=box
		part.material_override=ShaderMaterial.new()
		part.material_override.shader=Vehicle
		field.add_child(part)
		parts.append(part)
	field.burst(Vector3(5,-1.9,0))
	var mat := parts[0].material_override as ShaderMaterial
	var original: Variant
	for i in 6:
		if i==1: bounce.index_forest(field.trees)
		parts[0].position.x=0.1 if i<4 else 16.0
		parts[1].position=Vector3(2,0,0 if i<2 else 4)
		if i==3:field.events[0].p=Vector3(-3,-1.9,0)
		bounce.clear()
		for part in parts: bounce.register(part,part.transform,Vector3.ZERO)
		bounce.illuminate(field)
		var tint: Vector4=mat.get_shader_parameter("return_tint")
		var lit: PackedFloat32Array=mat.get_shader_parameter("patch_light")
		if i==0:original=[tint,lit]
		if i==1:check(original==[tint,lit],"indexed canopy across negative boundary")
		if i==2:check(lit!=original[1],"moving blocker changes visibility")
		if i==4:check(tint.w>0,"adjacent positive canopy cell")
		# Re-evaluate all rays from a cold cache at the identical pose.
		if i>=2:
			bounce.reset()
			for part in parts:bounce.register(part,part.transform,Vector3.ZERO)
			bounce.illuminate(field)
			check(lit==mat.get_shader_parameter("patch_light"),"cached lighting matches fresh solve")
	field.free()
