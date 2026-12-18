extends Node3D
## One local mark and a bounded, deterministic scatter in Z-up art space.
## Each viewer owns the clock, visibility, effects channels and lifetime.
const Ground=preload("res://scripts/wreck_ground.gdshader")
const RATE:=16000
const AIR:=4
const CRACKLE:=5
static var samples:Dictionary={}
var chunks:Array[Dictionary]=[]
var patch:ShaderMaterial
var family:int
var sound:Node
var last_age:=-1.0
var next_fire:=3.0

static func profile(shape:int) -> int:
	if shape==163:return AIR
	if shape==160:return 3
	if shape in [142,144]:return 2
	return 1 if shape in [130,132,136,138,140] else 0

# A short PCM score shared by the game's existing bounded effect players.
# The tail is a separate quiet cue, so no looping player survives a reset.
static func score(style:int) -> AudioStreamWAV:
	if samples.has(style):return samples[style]
	var rng:=RandomNumberGenerator.new()
	rng.seed=9311+style
	var bed:=style==CRACKLE
	var hz:float=[46,57,74,63,38,0][style]
	var frames:=RATE*3
	var mix:=PackedFloat32Array()
	mix.resize(frames)
	var bass:=0.0
	var grit:=0.0
	for i in frames:
		var t:=float(i)/RATE
		var n:=rng.randf_range(-1.0,1.0)
		bass=lerpf(bass,n,0.026)
		grit=lerpf(grit,n,0.32)
		var fire:float=0.11*bass+0.035*grit
		if not bed:
			var pitch:=TAU*(hz*t+3.1*(1.0-exp(-t*30.0)))
			fire+=0.55*sin(pitch)*exp(-t*6.0)+bass*2.5*exp(-t*2.3)+grit*0.79*exp(-t*13.0)
		mix[i]=fire
	for j in 74:
		var clang:=j<10 and not bed
		var pop:=j in [11,12] and not bed
		var at:=int(RATE*(rng.randf_range(0.31,1.58) if clang else rng.randf_range(0.02,2.95)))
		var freq:=rng.randf_range(360,1600) if clang else rng.randf_range(72,159)
		var gain:=0.145 if clang else 0.26 if pop else 0.065
		for k in mini(frames-at,4800 if clang or pop else 510):
			var t:=float(k)/RATE
			var phase:=TAU*freq*t
			var noise:=rng.randf_range(-1.0,1.0)
			var note:float=0.48*sin(phase)+0.22*sin(phase*2.73) if clang else sin(phase) if pop else noise
			mix[at+k]+=gain*(noise*exp(-t*180.0)+note*exp(-t*(17.0 if clang else 32.0 if pop else 170.0)))
	var pcm:=PackedByteArray()
	pcm.resize(frames*2)
	for i in frames:
		var edge:=minf(1.0,minf(i/32.0,(frames-i)/320.0))
		pcm.encode_s16(i*2,roundi(28700.0*tanh(mix[i]*1.3)*edge))
	var wave:=AudioStreamWAV.new()
	wave.mix_rate=RATE
	wave.format=AudioStreamWAV.FORMAT_16_BITS
	wave.data=pcm
	samples[style]=wave
	return wave

func _mesh(mesh:Mesh,coat:Material) -> MeshInstance3D:
	var node:=MeshInstance3D.new()
	node.mesh=mesh
	node.material_override=coat
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end=190.0
	node.visibility_range_end_margin=8.0
	add_child(node)
	return node

# Each string is one rigid cluster of painted faces. A leading + selects
# just one copy of a mirrored assembly. Keep trims with the part they decorate.
const WHEEL := "+roadwheel_0_tyre roadwheel_0_dish roadwheel_0_hub"
const COG := "+drive_sprocket drive_sprocket_hub"
const IDLER := "+track_idler track_idler_hub"
const LID := "driver_hatch driver_hatch_handle driver_hatch_hinge"
const CAP := "commander_hatch commander_hatch_handle commander_hatch_hinge"
const LAMP := "+headlight headlight_guard"
const BIN := "turret_rear_stowage_bin turret_stowage_bin_clasp"
const DOOR := "+rear_door bmp_rear_door_fuel_cap bmp_rear_door_visor bmp_rear_door_vision bmp_rear_door_port bmp_rear_door_rib"
const BRDM_STEP := "+brdm_boarding_step_plate brdm_boarding_step_bracket brdm_boarding_step_rung"
const BRDM_LID := "+brdm_crew_hatch brdm_crew_hatch_handle brdm_crew_hatch_hinge"
const PARTS := {
	115:["+rear_fuel_drum drum_strap",COG,WHEEL,LID,LAMP,CAP,"t62_unditching_beam t62_unditching_beam_strap"],
	117:[WHEEL,BIN,LID,"opposed_diesel_rear_exhaust",COG,CAP,LAMP],
	119:[COG,"left_diesel_exhaust diesel_exhaust_slot",CAP,WHEEL,LID,BIN,LAMP],
	121:["gas_turbine_exhaust_frame turbine_exhaust_vane",WHEEL,LID,COG,CAP,BIN,LAMP],
	123:["molot_driver_hatch molot_driver_hatch_handle molot_driver_hatch_hinge",COG,WHEEL,"+molot_crew_hatch molot_crew_hatch_handle molot_crew_hatch_hinge","+molot_headlight_platform molot_headlight_housing molot_headlight_lens molot_lamp_guard",IDLER,"fst_engine_louvre"],
	125:["bustle_rack",LID,WHEEL,COG,CAP,LAMP,"loader_hatch loader_hatch_handle loader_hatch_hinge"],
	127:["bustle_rack bustle_rack_upright bustle_rack_gusset",COG,LID,WHEEL,CAP,"+long_fender_toolbox",LAMP],
	129:["m113_ramp_personnel_door m113_ramp_door_handle m113_ramp_door_vision",WHEEL,"m113_side_bedroll m113_bedroll_strap",COG,LID,"m113_exhaust_muffler m113_exhaust_tailpipe"],
	131:["bradley_raised_engine_intake bradley_intake_louvre",COG,WHEEL,LID,"bradley_ramp_personnel_door bradley_ramp_door_handle",CAP],
	133:[DOOR,COG,WHEEL,LID,"bmp_unditching_log bmp_log_strap",CAP,IDLER],
	135:[WHEEL,DOOR,"bmp_hull_cmdr_hatch bmp_hull_cmdr_hatch_handle bmp_hull_cmdr_hatch_hinge",COG,LID,"bmp_unditching_log bmp_log_strap"],
	137:["btr_1_axle_0_tyre btr_1_axle_0_hub","+btr_roof_hatch btr_roof_hatch_handle btr_roof_hatch_hinge","+btr_exhaust_muffler btr_exhaust_tailpipe btr_exhaust_heat_shield","+btr_window_shutter btr_shutter_strut","+headlight_housing headlight_lens lamp_guard","btr_-1_axle_3_tyre btr_-1_axle_3_hub"],
	139:["acrv_cable_reel_flange acrv_cable_reel_drum",WHEEL,COG,"acrv_exhaust_muffler acrv_exhaust_shield acrv_exhaust_slot acrv_exhaust_tailpipe",LID,"acrv_side_stowage_rail acrv_rail_standoff"],
	141:["brdm_1_wheel_0_tyre brdm_1_wheel_0_rim brdm_1_wheel_0_hub brdm_1_wheel_0_lug",BRDM_STEP,BRDM_LID,"+brdm_exhaust_muffler brdm_exhaust_pipe brdm_exhaust_heat_shield"],
	143:["brdm_1_wheel_1_tyre brdm_1_wheel_1_rim brdm_1_wheel_1_hub brdm_1_wheel_1_lug",BRDM_LID,"+brdm_armoured_window_shutter brdm_shutter_prop brdm_shutter_hinge",BRDM_STEP],
	159:["truck_grille_return truck_grille_recess truck_grille_bar truck_grille_surround","truck_1_axle_2_tyre truck_1_axle_2_vented_dish truck_1_axle_2_vent_return truck_1_axle_2_hub","+truck_cab_step truck_cab_step_bracket truck_cab_step_tread","+truck_front_fender","truck_chassis_stowage_box truck_chassis_stowage_lid","truck_front_bumper truck_front_blackout_lamp"],
	163:["+intake_lip hind_intake_red_rim recessed_engine_intake hind_intake_cone","+hind_tailplane hind_tailplane_tip","hind_tail_gearbox hind_tail_gearbox_hub","+hind_exhaust_collar exhaust_lip hind_exhaust_red_rim exhaust_opening hind_exhaust_centerbody","+main_gear_door","stationary_hub_fairing hind_rotor_hub_cap","+hind_gear_bay_fairing","hind_cabin_step"]
}

# Compile once, while the streamed roster still has the original UVs.
static func compile(model:Dictionary) -> Array:
	var spec:Array=PARTS[int(model.shape_index)]
	var by_name:Dictionary={}
	var sets:Array=[]
	for group:String in spec:
		for key in group.trim_prefix("+").split(" "):by_name[key]=sets.size()
		sets.append([])
	for tri:Dictionary in model.triangles:
		var index:int=by_name.get(tri.component,-1)
		if index<0:continue
		var v:Array=tri.vertices
		if spec[index].begins_with("+") and v[0][0]+v[1][0]+v[2][0]<0:continue
		sets[index].append(tri)
	var meshes:Array=[]
	for i in sets.size():
		var points:=PackedVector3Array()
		var uv:=PackedVector2Array()
		var bounds:AABB
		for tri:Dictionary in sets[i]:
			for k in 3:
				var v:Array=tri.vertices[k]
				var point:=Vector3(v[0],v[1],v[2])
				bounds=AABB(point,Vector3.ZERO) if points.is_empty() else bounds.expand(point)
				points.append(point)
				uv.append(Vector2(tri.uvs[k][0],tri.uvs[k][1]))
		if points.is_empty():continue
		# Rest on the broad face. Wheel dishes face up instead of sinking.
		var axis:=bounds.size.min_axis_index()
		var level:=Basis.IDENTITY
		if axis==0:level=Basis(Vector3.UP,-PI/2.0)
		if axis==1:level=Basis(Vector3.RIGHT,PI/2.0)
		var span:=bounds.size[bounds.size.max_axis_index()]
		var scale_factor:=clampf(span,17.0,40.0 if model.shape_index==163 else 34.0)/maxf(span,0.01)
		for k in points.size():points[k]=level*(points[k]-bounds.get_center())*scale_factor
		var arrays:=[]
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX]=points
		arrays[Mesh.ARRAY_TEX_UV]=uv
		var mesh:=ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		mesh.resource_name=spec[i]
		meshes.append(mesh)
	return meshes

func build(shape:int,tick:int,roster:RefCounted) -> void:
	family=profile(shape)
	var rng:=RandomNumberGenerator.new()
	rng.seed=hash(Vector2i(shape,tick))
	patch=ShaderMaterial.new()
	patch.shader=Ground
	patch.set_shader_parameter("variation",rng.randf()*91.0)
	var ground:=QuadMesh.new()
	ground.size=Vector2.ONE*(620.0 if family==AIR else 420.0)
	_mesh(ground,patch).position.z=0.75
	var source:=163 if family==AIR else shape-1
	var parts:Array=roster.fragment_sets.get(source,[])
	if parts.is_empty():
		advance(0.0)
		return
	var coat:=ShaderMaterial.new()
	coat.shader=preload("res://scripts/wreck_fragment.gdshader")
	coat.set_shader_parameter("paint",roster.bank_for_shape(source)[0])
	coat.set_shader_parameter("scratch_seed",rng.randf()*43.0)
	var contact:StandardMaterial3D=load("res://scripts/range_art.gd")._contact_material()
	var count:=parts.size()
	var angle:=rng.randf()*TAU
	for mesh:ArrayMesh in parts:
		var piece:=_mesh(mesh,coat)
		var footprint:=QuadMesh.new()
		var extent:=mesh.get_aabb().size
		footprint.size=Vector2(extent.x+8.0,extent.y+8.0)*1.52
		var shade:=_mesh(footprint,contact)
		angle+=TAU/count+rng.randf_range(-0.31,0.31)
		var at:=Vector3(cos(angle),sin(angle),0)*rng.randf_range(82,186)
		at.z=-mesh.get_aabb().position.z
		var lift:float=[74,91,102,124,138][family]*rng.randf_range(0.62,1.19)
		chunks.append({"part":piece,"shade":shade,"end":at,"yaw":angle,"lift":lift,"time":0.36+lift*0.008,"turn":rng.randi_range(1,3)})
	advance(0.0)

func start_audio(mixer:Node) -> void:
	sound=mixer
	if is_instance_valid(sound) and last_age<0.14:
		sound.play("impact",score(family))

func advance(t:float) -> void:
	if t<0:return
	if last_age<2.0:
		patch.set_shader_parameter("age",t)
		for c in chunks:
			var u:=minf(1.0,t/c.time)
			var settle:=clampf((t-c.time)/0.36,0,1)
			var hop:=sin(PI*settle)*(1.0-settle)
			var p:Vector3=Vector3(0,0,21).lerp(c.end,u)
			p.z+=4.0*c.lift*u*(1.0-u)+hop*19.0
			c.part.position=p
			c.part.rotation=Vector3(u*TAU*c.turn+hop*0.48,0.58*sin(PI*u),c.yaw+u*TAU)
			c.part.visible=t>0.055
			c.shade.position=Vector3(p.x,p.y,0.52)
			c.shade.rotation.z=c.yaw
			c.shade.scale=Vector3.ONE*maxf(0.001,smoothstep(0.48,1.0,u))
	if is_instance_valid(sound) and visible and is_inside_tree():
		if last_age<0.0 and t<0.14:sound.play("impact",score(family))
		if t>=next_fire and t<245.0:
			next_fire=t+3.0
			var eye:=get_viewport().get_camera_3d()
			if eye and is_visible_in_tree() and eye.global_position.distance_squared_to(global_position)<900.0:
				sound.play("impact",score(CRACKLE))
	last_age=t

# A discontinuous strip of uplifted sod around the cosmetic scorch.
func soil(kind:int) -> void:
	patch.set_shader_parameter("ground_type",kind)
	if kind==1:return
	var lip:=SurfaceTool.new()
	lip.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tint:=Color("66503a") if kind==0 else Color("423025") if kind==2 else Color("b0bac1")
	for i in 60:
		if i%11 in [2,3]:continue
		var strip:Array[Vector3]=[]
		for j in [i,i+1]:
			var a:float=TAU*j/60.0
			var radial:=Vector3(cos(a)*0.92,sin(a)*1.06,0)
			var r:=77+6*sin(7*a)+4*sin(19*a)
			strip.append(radial*(r-18)+Vector3.BACK*1.1)
			strip.append(radial*r+Vector3.BACK*(5+3*cos(a*13)+2*sin(a*9)))
			strip.append(radial*(r+14+7*sin(a*15))+Vector3.BACK)
		for k in [0,1,3,1,4,3,1,2,4,2,5,4]:
			lip.set_color(tint*(0.61+0.29*(k%3)+0.14*sin(i*41)))
			lip.add_vertex(strip[k])
	lip.generate_normals()
	var material:=StandardMaterial3D.new()
	material.vertex_color_use_as_albedo=true
	material.cull_mode=BaseMaterial3D.CULL_DISABLED
	material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	_mesh(lip.commit(),material)
