extends Node3D
## Cosmetic animation in the wreck's Z-up art space. Source meshes and
## simulation state remain untouched. The viewers supply the clock and pose.
const TANK_WRECKS := [116,118,120,122,124,126,128]
const Paint = preload("res://scripts/range_vehicle.gdshader")
const AXIS := Basis(Vector3.RIGHT,Vector3.FORWARD,Vector3.UP)
const FLOOR_Z := -29.0
const HIGH_DURATION := 2.28
const DUST_DURATION := 1.35
const MAX_LIFETIME := 300.0
var field:=preload("res://scripts/wreck_field.gd").new()
var vent:MeshInstance3D
var flight:Node3D
var paint:=ShaderMaterial.new()
var shadow:MeshInstance3D
var dust:MeshInstance3D
var age:=0.0
var duration:float
var destination:Vector3
var spin:Vector3
var height:float
var kind:int
var wreck:int

static func choose(shape:int,slot:int,tick:int) -> int:
	if shape not in TANK_WRECKS:return 0
	var roll:=posmod(hash(Vector3i(shape,slot,tick)),100)
	return 2 if roll>=95 else 1 if roll>=75 else 0

func _part(parent:Node3D,mesh:Mesh,coat:Material) -> MeshInstance3D:
	var part:=MeshInstance3D.new()
	part.mesh=mesh
	part.material_override=coat
	part.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part

func _disc(parent:Node3D,radius:float,z:float,tint:Color) -> void:
	var disc:=CylinderMesh.new()
	disc.top_radius=radius
	disc.bottom_radius=radius
	disc.height=1.7
	var coat:=StandardMaterial3D.new()
	coat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	coat.albedo_color=tint
	var node:=_part(parent,disc,coat)
	node.rotation.x=PI/2.0
	node.position.z=z

# The deck is buckled, so the outer bevel sinks into the mesh and the
# dark inner liner continues right down to the exposed bay floor.
func _opening(seed:float) -> void:
	var metal:=SurfaceTool.new()
	metal.begin(Mesh.PRIMITIVE_TRIANGLES)
	var radii:=[26.0,19.0,16.8,16.0,15.0,0.0]
	var levels:=[-18.0,-11.0,-10.6,-13.0,-24.8,-25.0]
	var tones:=[Color("292321"),Color("47342a"),Color("796052"),Color("332521"),Color("211a17"),Color("140f0e")]
	var rng:=RandomNumberGenerator.new()
	rng.seed=int(seed)
	var previous:Array[Vector3]=[]
	var first:Array[Vector3]=[]
	for i in 49:
		var a:=TAU*i/48.0
		var lip:=rng.randf_range(-0.85,0.85)
		var ring:Array[Vector3]=[]
		for j in radii.size():
			var r:float=radii[j]+(lip if j<3 else 0.0)
			ring.append(Vector3(cos(a)*r,sin(a)*r,levels[j]+(lip if j in [1,2] else 0.0)))
		if i==0:first=ring
		if i==48:ring=first
		if i>0:
			var shade:=rng.randf_range(0.56,1.04)
			for j in radii.size()-1:
				for k in [0,1,2,2,1,3]:
					var n:int=j+k%2
					var tint:Color=tones[n]*shade
					tint.a=1.0
					metal.set_color(tint)
					metal.add_vertex(previous[n] if k<2 else ring[n])
		previous=ring
	var finish:=StandardMaterial3D.new()
	finish.vertex_color_use_as_albedo=true
	finish.vertex_color_is_srgb=true
	finish.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	finish.cull_mode=BaseMaterial3D.CULL_DISABLED
	_part(self,metal.commit(),finish)
	var sheet:=QuadMesh.new()
	sheet.size=Vector2(116,116)
	var flame:=ShaderMaterial.new()
	flame.shader=preload("res://scripts/range_breakup.gdshader")
	flame.set_shader_parameter("vent",true)
	flame.set_shader_parameter("variation",seed/4093.0)
	vent=_part(self,sheet,flame)
	vent.position.z=-12.5
	vent.extra_cull_margin=58.0

func build(roster:RefCounted,shape:int,variant:int,side:float,event_tick:int) -> bool:
	add_child(field)
	field.position.z=FLOOR_Z
	field.build(shape,event_tick,roster)
	if variant==0:return true
	var bank:Array=roster.bank_for_shape(shape-1)
	if bank.size()<3 or shape-1 not in roster.gpu_groups:return false
	var groups:Array=roster.gpu_groups[shape-1].values()
	# The pinned tank assemblies each have one broad chassis group. Reuse
	# the remaining rigid art as a single moving silhouette, including UVs.
	groups.sort_custom(func(a,b):return a.mesh.get_aabb().size.x>b.mesh.get_aabb().size.x)
	if groups.size()<2:return false
	var unit:float=80.0/groups[0].mesh.get_aabb().size.x
	var bounds:AABB=groups[1].mesh.get_aabb()
	var pivot:=Vector3(0,bounds.get_center().y,bounds.position.z)
	wreck=shape
	kind=variant
	var high:=kind==2
	duration=HIGH_DURATION if high else 1.12
	height=216.0 if high else 69.0
	spin=Vector3(0.0,-side*TAU if high else 0.0,-side*(TAU+1.10 if high else 0.84))
	destination=Vector3(side*(158.0 if high else 96.0),-42.0 if high else -23.0,FLOOR_Z)
	paint.shader=Paint
	# Bind scars in mesh coordinates so they follow every turn of the assembly.
	var seed:=float(posmod(hash(Vector3i(shape,event_tick,int(side))),4093))
	paint.set_shader_parameter("scars",Vector4(pivot.y,pivot.z,unit,seed))
	roster.bind_finish(paint,shape-1)
	paint.set_shader_parameter("tactical_vehicle_albedo",bank[0])
	paint.set_shader_parameter("tactical_vehicle_normal",bank[1])
	paint.set_shader_parameter("tactical_vehicle_orm",bank[2])
	flight=Node3D.new()
	add_child(flight)
	# A yaw-only landing preserves every Z bound, including the underside cap.
	var lowest:float=-1.75
	for i in range(1,groups.size()):
		var part:=_part(flight,groups[i].mesh,paint)
		part.transform=Transform3D(Basis.IDENTITY*unit,-pivot*unit)
		lowest=minf(lowest,(part.mesh.get_aabb().position.z-pivot.z)*unit)
	destination.z-=lowest
	_disc(flight,19.0,-0.9,Color("1e1b19"))
	_opening(seed)
	var patch:=QuadMesh.new()
	patch.size=Vector2(92,92)
	shadow=_part(self,patch,load("res://scripts/range_art.gd")._contact_material())
	var cloud:=QuadMesh.new()
	cloud.size=Vector2.ONE*174.0
	var soil:=ShaderMaterial.new()
	soil.shader=preload("res://scripts/range_breakup.gdshader")
	soil.set_shader_parameter("landing",true)
	soil.set_shader_parameter("variation",float(shape)*0.17)
	dust=_part(self,cloud,soil)
	dust.position=Vector3(destination.x,destination.y,FLOOR_Z+10.875)
	dust.extra_cull_margin=90.0
	advance(0.0)
	return true

func advance(delta:float) -> bool:
	if age>=MAX_LIFETIME:return false
	var settled:=age>=duration+DUST_DURATION
	age+=delta
	field.advance(age)
	if kind==0:return visible and not settled
	vent.visible=age<MAX_LIFETIME
	vent.material_override.set_shader_parameter("age",age)
	if settled:return visible
	# Keep the departing piece behind the opaque ignition flash.
	flight.visible=age>=0.10
	var t:=clampf(age/duration,0.0,1.0)
	var since:=age-duration
	var settle:=clampf(since/0.44,0.0,1.0)
	var bounce:=sin(PI*settle)*(1.0-settle)
	var p:=Vector3(0,0,-8).lerp(destination,t)
	p.z+=height*4.0*t*(1.0-t)+bounce*14.0
	var angles:=spin*t
	var arc:=sin(PI*t)
	angles.x=arc*(0.62 if kind==2 else 0.32)+0.075*bounce
	angles.y+=signf(spin.z)*(0.48*arc+0.11*bounce)
	if settle>=1.0:angles=Vector3(0,0,spin.z)
	flight.transform=Transform3D(Basis.from_euler(angles,EULER_ORDER_ZXY),p)
	shadow.position=Vector3(p.x,p.y,FLOOR_Z+0.45)
	shadow.scale=Vector3.ONE*maxf(0.001,smoothstep(0.58,1.0,t))
	dust.visible=since>=0.0 and since<DUST_DURATION
	if dust.visible:dust.material_override.set_shader_parameter("age",since)
	return visible
