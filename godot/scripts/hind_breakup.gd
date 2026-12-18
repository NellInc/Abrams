extends Node3D
## Cosmetic wreck in the aircraft's local, Z-up art coordinates. Both viewers
## supply their own world transform and clock; nothing advances the simulation.
const Flame = preload("res://scripts/range_breakup.gdshader")
const BURN := 300.0
const SPREAD := [Vector3(34,104,0),Vector3(-106,-148,0),Vector3(-190,8,0),Vector3(186,52,0),Vector3(84,-96,0)]
const SPIN := [Vector3(0.012,-0.21,0.03),Vector3(0.51,0.25,-0.46),Vector3(0.49,0.99,0.41),Vector3(-0.51,-0.98,0.25),Vector3(0.37,0.45,1.4)]
var age:=0.0
var drop:=0.0
var pieces:Array[Dictionary]=[]
const Field=preload("res://scripts/wreck_field.gd")
var field:=Field.new()
var atmosphere:Node3D
var sound:Node
var vapour:Array[MeshInstance3D]=[]
var trail:MeshInstance3D
var flash:MeshInstance3D
var fire:MeshInstance3D
var origin_raw:=Vector3.ZERO

# Save only the painted exterior, not the crew, transparency or working parts.
# Each region has a local pivot. Do this once before the streaming loader
# releases the source faces, never by cloning a whole aircraft on destruction.
static func compile(model:Dictionary) -> Array:
	var batches:Array=[]
	for i in SPREAD.size():batches.append([PackedVector3Array(),PackedVector2Array()])
	for t:Dictionary in model.triangles:
		var part:String=t.component
		var v:Array=t.vertices
		var mid:=Vector3.ZERO
		for p in v:mid+=Vector3(p[0],p[1],p[2])/3.0
		var slot:int
		match part:
			"sculpted_fuselage","dorsal_fairing":slot=1 if mid.y < -155.0 else 0
			"pilot_canopy","gunner_canopy","hind_canopy_bridge","cabin_door_handle","chin_fairing","main_gear_door":slot=0
			"swept_tail_fin","hind_tailplane","hind_tailplane_tip","hind_tail_warning_band","hind_tail_skid":slot=1
			"stub_wing","stub_wing_piebald","hind_wing_root_strake","hind_wing_leading_edge","hind_wingtip_plate":slot=2 if mid.x<0 else 3
			"engine_nacelle","intake_lip","exhaust_lip","hind_intake_red_rim":slot=4
			_:continue
		for i in 3:
			batches[slot][0].append(Vector3(v[i][0],v[i][1],v[i][2]))
			batches[slot][1].append(Vector2(t.uvs[i][0],t.uvs[i][1]))
	var result:Array=[]
	for batch in batches:
		var points:PackedVector3Array=batch[0]
		if points.is_empty():return []
		var box:=AABB(points[0],Vector3.ZERO)
		for p in points:box=box.expand(p)
		var centre:=box.get_center()
		for i in points.size():points[i]-=centre
		var arrays:=[]
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX]=points
		arrays[Mesh.ARRAY_TEX_UV]=batch[1]
		var mesh:=ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		result.append({"mesh":mesh,"centre":centre})
	return result

func _plume(air:bool) -> MeshInstance3D:
	var node:=MeshInstance3D.new()
	var quad:=QuadMesh.new()
	quad.size=Vector2.ONE*(630.0 if air else 870.0)
	node.mesh=quad
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin=480.0
	var mat:=ShaderMaterial.new()
	mat.shader=Flame
	mat.set_shader_parameter("airborne",air)
	mat.set_shader_parameter("variation",0.73)
	node.material_override=mat
	add_child(node)
	return node

func assemble(roster:RefCounted,height:float,attitude:Basis) -> void:
	drop=clampf(height,0.0,12000.0)
	if is_instance_valid(sound):sound.play("impact",Field.score(2))
	var shade:StandardMaterial3D=load("res://scripts/range_art.gd")._contact_material()
	var coat:=StandardMaterial3D.new()
	coat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	coat.cull_mode=BaseMaterial3D.CULL_DISABLED
	coat.albedo_texture=roster.bank_for_shape(163)[0]
	coat.albedo_color=Color(0.49,0.43,0.37)
	for i in roster.hind_shell.size():
		var shell:Dictionary=roster.hind_shell[i]
		var part:=MeshInstance3D.new()
		part.mesh=shell.mesh
		part.material_override=coat
		part.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(part)
		var spin:Vector3=SPIN[i]*TAU
		var yaw:=atan2(attitude.x.y,attitude.x.x)
		var level:=Basis(Vector3.BACK,yaw)
		var final_basis:=level*Basis.from_euler(spin)
		var lowest:=INF
		for p:Vector3 in part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			lowest=minf(lowest,(final_basis*p).z)
		var start:Vector3=attitude*shell.centre
		var end:=start+Vector3(SPREAD[i])
		end.z=-drop-lowest
		var duration:float=clampf(sqrt(maxf(1.0,start.z-end.z)/175.0),0.64,5.0)+i*0.085
		var shadow:=MeshInstance3D.new()
		var patch:=QuadMesh.new()
		patch.size=Vector2(225,520) if i==0 else Vector2(145,300) if i==1 else Vector2(155,95)
		shadow.mesh=patch
		shadow.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shadow.material_override=shade
		shadow.rotation.z=yaw+spin.z
		add_child(shadow)
		var contact:=_plume(false)
		contact.position=Vector3(end.x,end.y,-drop+13)
		contact.scale=Vector3.ONE*(0.4 if i==1 else 0.24)
		contact.material_override.set_shader_parameter("landing",true)
		contact.material_override.set_shader_parameter("variation",0.17*i)
		contact.hide()
		pieces.append({"contact":contact,"node":part,"shadow":shadow,"start":start,"end":end,"spin":spin,"basis":attitude,"level":level,"duration":duration})
	add_child(field)
	field.position=Vector3(pieces[0].end.x,pieces[0].end.y,-drop)
	field.build(163,roundi(drop),roster)
	field.hide()
	for i in 6:
		var wisp:=_plume(true)
		wisp.material_override.set_shader_parameter("trail",true)
		wisp.material_override.set_shader_parameter("variation",0.37*i)
		vapour.append(wisp)
	trail=_plume(true)
	trail.scale=Vector3.ONE*0.53
	trail.material_override.set_shader_parameter("trail",true)
	flash=_plume(true)
	flash.scale=Vector3.ONE*1.32
	fire=_plume(false)
	fire.position=Vector3(pieces[0].end.x,pieces[0].end.y,-drop+54.375)
	advance(0.0)

func advance(delta:float) -> bool:
	age+=delta
	var burn_age:float=age-pieces[0].duration
	if burn_age>=0.0:
		field.show()
		if burn_age<delta and burn_age<0.15:
			field.start_audio(sound)
			if atmosphere and atmosphere.visible and is_inside_tree():
				var at:Vector3=atmosphere.to_local(field.global_position)
				field.soil(atmosphere.surface(at))
				atmosphere.burst(at)
		field.advance(burn_age)
	if age<8.0 or age-delta<8.0:
		for piece in pieces:
			var since:float=age-piece.duration
			piece.contact.visible=since>=0.0 and since<1.35
			if piece.contact.visible:piece.contact.material_override.set_shader_parameter("age",since)
			var t:=minf(1.0,age/piece.duration)
			var p:Vector3=piece.start.lerp(piece.end,t)
			p.z=lerpf(piece.start.z,piece.end.z,t*t)+95.0*t*(1.0-t)
			var bounce:=clampf((age-piece.duration)/0.44,0.0,1.0)
			p.z+=sin(PI*bounce)*18.0*(1.0-bounce)
			var facing:Basis=piece.basis.slerp(piece.level,t)
			var roll:Vector3=piece.spin*(t+0.025*sin(PI*bounce))
			roll.x+=(0.68+0.24*sin(piece.spin.z))*sin(PI*t)
			roll.z+=sin(TAU*t)*0.26*piece.spin.y
			piece.node.transform=Transform3D(facing*Basis.from_euler(roll),p)
			piece.shadow.position=Vector3(p.x,p.y,-drop+0.8)
			piece.shadow.scale=Vector3.ONE*maxf(0.001,smoothstep(0.45,1.0,t))
		# Sample the earlier path instead of attaching the entire column to the nose.
		var core:Dictionary=pieces[0]
		for i in vapour.size():
			var delay:=0.17*(i+1)
			var wisp:=vapour[i]
			wisp.visible=age>=delay and burn_age<delay
			if not wisp.visible:continue
			var u:=clampf((age-delay)/core.duration,0.0,1.0)
			var pos:Vector3=core.start.lerp(core.end,u)
			pos.z=lerpf(core.start.z,core.end.z,u*u)+95.0*u*(1.0-u)
			wisp.position=pos+Vector3(delay*78,-22,44+delay*66)
			wisp.scale=Vector3.ONE*(0.38+delay*0.27)
			wisp.material_override.set_shader_parameter("age",age)
			wisp.material_override.set_shader_parameter("drift",delay)
		trail.visible=burn_age<0.0
		trail.position=pieces[0].node.position+Vector3(0,-22,65)
		trail.material_override.set_shader_parameter("age",age)
		flash.visible=age<1.6
		flash.material_override.set_shader_parameter("age",age)
	fire.visible=burn_age>=0.0 and burn_age<BURN
	if fire.visible:fire.material_override.set_shader_parameter("age",burn_age)
	return burn_age<BURN

# The bridge calls this only after accepting the source sample. Both rotor
# poses are live. Losing sight alone never authorises an aircraft crash.
class Watch:
	const Terrain=preload("res://scripts/pc_terrain_style.gd")
	const Effects=preload("res://scripts/pc_tactical_effects.gd")
	const Axis=Basis(Vector3.RIGHT,Vector3.FORWARD,Vector3.UP)
	var sightings:Dictionary={}
	var falls:Array=[]
	var confirmed_until:=-1
	var last_frame:=-1

	func reset() -> void:
		for fall in falls:fall.queue_free()
		falls.clear()
		sightings.clear()
		confirmed_until=-1
		last_frame=-1

	func observe(draw:Node3D,data:Dictionary,audio:Dictionary) -> void:
		var frame:=int(audio.get("frame",-1))
		if frame<last_frame:reset()
		last_frame=frame
		if frame<0 or draw.tactical_vehicle_assets.hind_shell.is_empty():return
		for event in audio.get("events",[]):
			if event.get("kind")=="crew_visible" and event.get("voice")=="pc_destroyed_r":
				confirmed_until=frame+45
		var mapping:=Terrain.camera_basis(data.get("camera",{}))
		if mapping.is_empty():return
		var local:Basis=mapping.inverse
		var eye:Vector3=mapping.origin
		var active:Dictionary={}
		for actor in data.get("world",{}).get("dynamic",[]):
			if int(actor.get("shape_index",-1)) in [163,164]:active[int(actor.pointer)]=true
		for obj in data.get("objects",[]):
			if int(obj.get("shape_index",-1)) not in [163,164]:continue
			var actor:=Effects.actor_for(obj,data)
			var m:Array=obj.get("matrix",[])
			if actor.is_empty() or m.size()!=9 or obj.get("polygons",[]).is_empty():continue
			var rot:Basis=local*Basis(Vector3(m[0],m[1],m[2]),Vector3(m[3],m[4],m[5]),Vector3(m[6],m[7],m[8]))*(1.0/16384.0)
			if not rot.is_finite() or absf(rot.determinant())<0.5:continue
			var p:Array=actor.world_position_raw
			sightings[int(actor.pointer)]={"at":Vector3(p[0],p[1],p[2]),"basis":rot.orthonormalized(),"frame":frame}
		var gone:Array=[]
		for key in sightings.keys():
			if frame-sightings[key].frame>60:sightings.erase(key)
			elif not active.has(key):gone.append(key)
		if frame<=confirmed_until and gone.size()==1:
			var entry:Dictionary=sightings[gone[0]]
			sightings.erase(gone[0])
			confirmed_until=-1
			var fall=load("res://scripts/hind_breakup.gd").new()
			fall.sound=draw.tactical_effects.sound
			fall.atmosphere=draw.tactical_effects.air
			fall.origin_raw=entry.at
			fall.assemble(draw.tactical_vehicle_assets,entry.at.z,entry.basis)
			draw.add_child(fall)
			falls.append(fall)
		for fall in falls.duplicate():
			var offset:Vector3=fall.origin_raw-eye
			if offset.length_squared()>16384.0*16384.0:
				falls.erase(fall)
				fall.queue_free()
				continue
			offset.y=-offset.y
			var view:Basis=Axis*local.inverse()
			fall.transform=Transform3D(view*(1.0/64.0),view*offset/64.0)
			fall.visible=draw.tactical_landscape and draw._modern_active

	func advance(delta:float) -> bool:
		var changed:=false
		for fall in falls.duplicate():
			changed=changed or fall.visible
			if not fall.advance(delta):
				falls.erase(fall)
				fall.queue_free()
		return changed
