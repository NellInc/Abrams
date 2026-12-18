extends Node3D
## Independent, metre-space presentation journal. The two viewers own separate
## instances. Only the transform changes when Tactical moves the observer.
const Style=preload("res://scripts/pc_terrain_style.gd")
const Axis=Basis(Vector3.RIGHT,Vector3.FORWARD,Vector3.UP)
const Chimneys={147:Vector3(36,25,127),151:Vector3(67,44,120)}
const MAX_MARKS=96
const MAX_EVENTS=12
enum {TURF, PAVED, MUD, SNOW}
var bounce=preload("res://scripts/surface_bounce.gd").new()
var time:=0.0
var eye:=Vector3.ZERO
var right:=Vector3.RIGHT
var forward:=Vector3.FORWARD
var events:Array=[]
var scuffs:Array[Dictionary]=[]
var tracks:Array=[]
var drivers:Dictionary={}
var trees:Array[Vector3]=[]
var houses:Array[Vector3]=[]
var roads:Array[PackedVector2Array]=[]
var farms:Dictionary={}
var foliage:ShaderMaterial
var sound:Node
var tactical:=false
var climate:=TURF
var paint:=ImmediateMesh.new()
var canvas:=MeshInstance3D.new()
var last_draw:=-1.0
var next_call:=12.0
var batch:=false
var lamp:=OmniLight3D.new()
var weather:=ShaderMaterial.new()
var veil:=MeshInstance3D.new()
var crush:=Vector4.ZERO
var receivers:Dictionary={}
var wheel:=Vector4.ZERO

func _init() -> void:
	var ink:=ShaderMaterial.new()
	ink.shader=preload("res://scripts/field_layer.gdshader")
	ink.render_priority=1
	canvas.mesh=paint
	canvas.material_override=ink
	canvas.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(canvas)
	lamp.hide()
	add_child(lamp)
	# Depth-tested air perspective. Kept in the world viewport, behind the HUD.
	var sheet:=QuadMesh.new()
	sheet.size=Vector2(2,2)
	weather.shader=preload("res://scripts/field_air.gdshader")
	weather.render_priority=5
	veil.mesh=sheet
	veil.material_override=weather
	veil.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	veil.extra_cull_margin=8192
	add_child(veil)
	hide()

func reset() -> void:
	bounce.reset()
	# A range owns its permanent landscape. Tactical lists belong only to
	# the last guest camera and must not be reused after a timeline change.
	if tactical:
		trees.clear()
		roads.clear()
		houses.clear()
	weather.set_shader_parameter("heat",Vector4.ZERO)
	for mat in receivers:mat.set_shader_parameter("fire_glow",Vector4.ZERO)
	receivers.clear()
	drivers.clear()
	tracks.clear()
	events.clear()
	scuffs.clear()
	for mat in farms:mat.set_shader_parameter("startle",0.0)
	farms.clear()
	paint.clear_surfaces()
	lamp.hide()
	hide()
	time=0
	last_draw=-1
	next_call=12
	crush=Vector4.ZERO
	wheel=Vector4.ZERO
	_grass()

func _grass() -> void:
	if foliage:
		foliage.set_shader_parameter("crushed",crush)
		foliage.set_shader_parameter("passing",wheel)

static func metres(raw:Vector3) -> Vector3:
	return Vector3(raw.x,raw.z,raw.y)/32.0

func frame(camera:Dictionary,objects:Array) -> void:
	var cam:=Style.camera_basis(camera)
	if cam.is_empty():
		hide()
		return
	tactical=true
	eye=metres(cam.origin)
	var view:Basis=Axis*cam.inverse.inverse()*Axis.inverse()
	transform=Transform3D(view*0.5,-(view*eye)*0.5)
	right=view.inverse().x.normalized()
	forward=-view.inverse().z.normalized()
	trees.clear()
	roads.clear()
	houses.clear()
	farms.clear()
	receivers.clear()
	show()
	for o:Dictionary in objects:
		var shape:=int(o.get("shape_index",-1))
		if shape==103 and o.get("world_delta",[]).size()==3:
			var d:Array=o.world_delta
			trees.append(eye+metres(Vector3(d[0],-d[1],d[2])))
		if shape<49 or shape>54:continue
		for poly:Dictionary in o.get("polygons",[]):
			if Style.surface_kind(o,poly)!=2:continue
			var path:=PackedVector2Array()
			for p in poly.camera_vertices:
				var v:Vector3=cam.inverse*Vector3(p[0],p[1],p[2])
				path.append(Vector2(eye.x,eye.z)+Vector2(v.x,-v.y)/32.0)
			roads.append(path)

func building(shape:int,pose:Transform3D,mat:ShaderMaterial) -> void:
	if mat:receivers[mat]=pose.origin
	if shape in Chimneys:houses.append(pose*Chimneys[shape])
	if shape==157:farms[mat]=pose*Vector3(-344,-75,35)

func surface(p:Vector3) -> int:
	if climate==SNOW:return SNOW
	for path in roads:
		if Geometry2D.is_point_in_polygon(Vector2(p.x,p.z),path):return PAVED
	if not tactical and absf(p.x)<2.6 and p.z<220:return MUD
	return climate

# Ground contact alone leaves a small impression, never a fire. Repeated
# observations of the same point do not replay the dust on a camera cut.
func contact(p:Vector3) -> void:
	if not visible or not p.is_finite():return
	for mark in scuffs:
		if mark.p.distance_squared_to(p)<0.16:return
	if scuffs.size()>=32:scuffs.pop_front()
	scuffs.append({"p":p,"soil":surface(p),"born":time})
	crush=Vector4(p.x,p.z,1.7,1)
	_grass()

func burst(p:Vector3,owner:int=-1) -> void:
	if events.size()>=MAX_EVENTS:events.pop_front()
	var branches:Array=[]
	var walls:Array=[]
	for tree in trees:
		if p.distance_squared_to(tree)<22*22:branches.append(tree)
		if branches.size()==3:break
	for roof in houses:
		if p.distance_squared_to(roof)<26*26:walls.append(Vector3(roof.x,p.y,roof.z))
		if walls.size()==3:break
	events.append({"p":p,"born":time,"branches":branches,"walls":walls,"soil":surface(p),"owner":owner})
	crush=Vector4(p.x,p.z,6.5,1)
	_grass()
	if p.distance_squared_to(eye)<110*110:_call()

func _call() -> void:
	if sound and time>=next_call-12:
		sound.play("impact",birdsong())
		next_call=time+26.0

static var song:AudioStreamWAV
static func birdsong() -> AudioStreamWAV:
	if song:return song
	song=AudioStreamWAV.new()
	song.mix_rate=22050
	song.format=AudioStreamWAV.FORMAT_16_BITS
	var bytes:=PackedByteArray()
	bytes.resize(44100)
	for i in 22050:
		var t:=float(i)/22050
		var u:=fmod(t,0.32)
		var pitch:=1990.0-170*floorf(t/0.32)
		var phase:=TAU*(pitch*u+360*u*u)+4*sin(53*u)
		var level:=smoothstep(0,0.04,u)*(1-smoothstep(0.04,0.20,u))
		bytes.encode_s16(2*i,roundi(1250*level*(sin(phase)+0.16*sin(2*phase))))
	song.data=bytes
	return song

func drive(key:int,shape:int,p:Vector3,heading:Vector3,mat:ShaderMaterial,unit:float) -> void:
	receivers[mat]=p
	var state:Dictionary=drivers.get(key,{})
	var fresh:bool=state.is_empty() or state.shape!=shape or time-state.seen>0.65 or p.distance_squared_to(state.p)>25
	if fresh:
		if not drivers.has(key) and drivers.size()>=64:drivers.erase(drivers.keys()[0])
		state={"p":p,"trail":p,"phase":0.0,"seen":time,"motion":-10.0,"shape":shape}
		drivers[key]=state
	var delta:Vector3=p-state.p
	if delta.length_squared()>0.00001:
		state.phase+=delta.length()*signf(delta.dot(heading))/unit
		state.motion=time
		var step:Vector3=p-state.trail
		if step.length()>0.46 and p.distance_squared_to(eye)<85*85:
			if tracks.size()>=MAX_MARKS:tracks.pop_front()
			tracks.append({"p":(p+state.trail)*0.5,"step":step,"born":time,"soil":surface(p),"span":unit*31})
			wheel=Vector4(p.x,p.z,2.0,1)
			state.trail=p
		elif step.length()>1:state.trail=p
	state.p=p
	state.seen=time
	state.back=-heading
	mat.set_shader_parameter("travel",Vector2(state.phase,1-smoothstep(0.05,0.28,time-state.motion)))

func advance(dt:float) -> bool:
	if dt<=0 or not is_finite(dt):return false
	time+=dt
	# Immersion or a thermal view may hide the layer while the play clock
	# continues. Retain permanent marks without freezing a plume for later.
	if not visible:return false
	if time-last_draw<0.039:return false
	last_draw=time
	if tactical:bounce.illuminate(self)
	paint.clear_surfaces()
	batch=false
	lamp.hide()
	var breeze:=Vector3(1,0,0.52)*(1.0+0.14*sin(time*1.3))
	var daylight_clock:=fposmod(time,1500.0)
	var dusk:=smoothstep(540,810,daylight_clock)*(1-smoothstep(990,1290,daylight_clock))
	veil.position=eye
	weather.set_shader_parameter("evening",dusk)
	weather.set_shader_parameter("mist",0.12+0.09*sin(time*0.018)+(0.32 if climate==SNOW else 0.0))
	weather.set_shader_parameter("heat",Vector4.ZERO)
	for mat in farms:mat.set_shader_parameter("startle",0.0)
	for mat in receivers:mat.set_shader_parameter("fire_glow",Vector4.ZERO)
	while events.size() and time-events[0].born>302:events.pop_front()
	for mark in scuffs:
		var p:Vector3=mark.p
		if p.distance_squared_to(eye)>115*115:continue
		var shade:=Color([0x483323da,0x26232aa0,0x302210d0,0x859298cb][mark.soil])
		_quad(p+Vector3.UP*0.025,Vector3.RIGHT*1.25,Vector3.BACK,shade,1,p.x)
		var age:float=time-mark.born
		if age<1.4:
			var dust:=Color("c8b695") if mark.soil<SNOW else Color("e4eef4")
			dust.a=0.58*(1-smoothstep(0.12,1.4,age))
			_cloud(p+(breeze+Vector3.UP)*age,0.4+age,dust,p.z)
	for e in events:
		var age:float=time-e.born
		if age<12:
			for mat in farms:
				if farms[mat].distance_squared_to(e.p)<55*55:mat.set_shader_parameter("startle",age)
		if eye.distance_squared_to(e.p)<560*560:_wake(e,age,breeze)
	for r in tracks:
		if eye.distance_squared_to(r.p)>85*85:continue
		var side:Vector3=r.step.cross(Vector3.UP).normalized()
		for sign_x in [-1,1]:
			var pos:Vector3=r.p+side*r.span*sign_x+Vector3.UP*0.034
			_quad(pos,side*0.32,r.step*0.54,Color([0x35291489,0x27242a44,0x24180dc2,0x8191a288][r.soil]),2)
			var age:float=time-r.born
			if age<1.6:
				var wet:bool=r.soil>=MUD
				var puff:=Color("b5c1bd") if wet else Color("bfaa82")
				puff.a=(0.5 if wet else 0.37)*(1-age/1.6)
				_cloud(pos+breeze*age*0.58+Vector3.UP*(sin(age*1.96) if wet else age*0.6),0.22+age*0.84,puff,r.born)
	for key in drivers.keys():
		var car:Dictionary=drivers[key]
		if time-car.seen>1:
			drivers.erase(key)
			continue
		if eye.distance_squared_to(car.p)>45*45 or eye.distance_squared_to(car.p)<4:continue
		for i in 4:
			var f:=fposmod(time*1.36+i*0.25,1.0)
			var exhaust:Vector3=car.p+car.back*(2.45+f)+Vector3.UP*(0.92+f*0.66)
			_cloud(exhaust+breeze*f*0.55,0.13+0.48*f,Color(0.38,0.38,0.37,(0.22 if time-car.motion<0.4 else 0.08)*(1-f)),i)
	for roof in houses:
		if roof.distance_squared_to(eye)>180*180:continue
		for i in 13:
			var u:=fposmod(time*0.16+i/13.0,1)
			_cloud(roof+Vector3.UP*u*4+breeze*u*u*6,0.22+u,Color(0.79,0.78,0.74,0.28*(1-u)),i)
	var meadow:=false
	for point in farms.values():
		if point.distance_squared_to(eye)<90*90:meadow=true;break
	if not meadow:
		for tree in trees:
			if tree.distance_squared_to(eye)<90*90:meadow=true;break
	if meadow:
		if time>=next_call:_call()
		for i in 36:
			var p:=eye.snapped(Vector3.ONE*6)+Vector3(fposmod(i*4.75+time*0.41,16)-8,sin(i*11.0+time)+0.3,fposmod(i*5.34+time*0.21,16)-8)
			var a:=0.48*(1-smoothstep(3,7,p.distance_to(eye)))
			if a>0:_quad(p,right*0.008,Vector3.UP*0.009,Color(1,0.93,0.69,a),1)
	if batch:paint.surface_end()
	_grass()
	return true

func _wake(e:Dictionary,t:float,wind:Vector3) -> void:
	var p:Vector3=e.p
	if bounce.quality and t<300 and eye.distance_squared_to(p)<80*80:
		var ember:float=(1.0-smoothstep(160,300,t))*(0.32+0.03*sin(9.7*t))
		_quad(p+Vector3.UP*0.062,Vector3.RIGHT*5.2,Vector3.BACK*5.2,Color(1.0,0.38,0.085,ember),1,3.0)
	if t<1.3:
		lamp.position=p+Vector3.UP*2
		lamp.omni_range=17 if not tactical else 8
		lamp.light_color=Color(1,0.46,0.12)
		lamp.light_energy=13*exp(-t*4)
		lamp.show()
		# Unshaded vehicle skins cannot see a scene light. Apply the same
		# pulse in their camera-relative art space, never to the HUD.
		var light_offset:Vector3=(lamp.position-eye)*(32.0 if tactical else 16.0)
		var glow:=Vector4(light_offset.x,light_offset.z,light_offset.y,0.74*exp(-t*3.8))
		for mat in receivers:
			if receivers[mat].distance_squared_to(p)<20*20:mat.set_shader_parameter("fire_glow",glow)
	# The heat pass samples opaque colour. Never reintroduce the hull
	# through the transparent ignition sheet.
	if t>1.0 and t<295 and p.distance_to(eye)<65:
		var relative:=transform*(p+Vector3.UP*2.9) if tactical else to_global(p+Vector3.UP*2.9)
		weather.set_shader_parameter("heat",Vector4(relative.x,relative.y,relative.z,time))
	for i in 16:
		var f:=fposmod(t/12.0+i/16.0,1)
		if t<12*f:continue
		var alpha:=0.31*(1-f)*smoothstep(0,1,t)*(1-smoothstep(210,300,t))
		var origin:=p+Vector3.UP*(2+16*f)+wind*(15*f*f)+right*0.54*sin(i*8+f*8)
		_cloud(origin,1.1+f*4.7,Color(0.22+0.23*f,0.21+0.22*f,0.2+0.22*f,alpha),i)
	if t>9:return
	for i in 9:
		var s:=float(i)
		var perch:Vector3=p if e.branches.is_empty() else e.branches[i%e.branches.size()]+Vector3.UP*4.3
		var b:=perch+Vector3(sin(s*81)*3,1.0+sin(s)*0.38,cos(s*63)*3)
		var u:=maxf(0,t-0.26-s*0.06)
		if u<=0:continue
		b+=Vector3(2.2+sin(s)*1.8,2.7+s*0.22,-2.4+cos(s)*1.4)*u+Vector3.UP*sin(u*2+s)*0.56
		var flap:=0.18*sin(u*19+s*2)
		var ink:=Color(0.14,0.125,0.11,1-smoothstep(5,8,u))
		for wing in [-1,1]:
			_tri(b-Vector3.UP*0.05,b+Vector3.UP*0.055,b+right*0.32*wing+Vector3.UP*flap,ink)
	if t>4:return
	for a in [p]+e.walls:
		for i in 12:
			var ray:=Vector3(cos(i*2.4),0,sin(i*2.4))
			var q:Vector3=a+ray*(1.0+5.7*(1-exp(-2*t)))+wind*t+Vector3.UP*(0.25+0.42*t)
			var dust:=Color([0xb69970ff,0xafa599ff,0x806349ff,0xe2e7ecff][e.soil])
			dust.a=0.62*(1-smoothstep(0.35,3.8,t))
			_cloud(q,0.45+t*(0.87+0.22*sin(i)),dust,i)
	for tree in e.branches:
		for i in 30:
			var u:=t*(1+0.16*sin(i))
			var q:Vector3=tree+wind*u+Vector3(sin(i)*u,maxf(0.05,4+sin(i*43)*1.5+u*(2-1.85*u)),cos(i)*u)
			var stick:=i%5==0
			var axis:=right*cos(u*7+i)+Vector3.UP*sin(u*7+i)
			var c:=Color("5a3924") if stick else Color("7d8131")
			c.a=1-smoothstep(3,4,t)
			_quad(q,axis*(0.29 if stick else 0.08),axis.cross(forward)*0.033,c,0)

func _cloud(p:Vector3,r:float,c:Color,seed_value:float) -> void:
	if c.a>0.006:_quad(p,right*r,forward.cross(-right).normalized()*r,c,1,seed_value)

func _quad(p:Vector3,x:Vector3,y:Vector3,c:Color,kind:int,seed_value:=0.0) -> void:
	var param:=Vector2(kind,seed_value)
	_tri(p-x-y,p+x-y,p+x+y,c,param)
	_tri(p+x+y,p-x+y,p-x-y,c,param,true)

func _tri(a:Vector3,b:Vector3,c:Vector3,tint:Color,param:=Vector2.ZERO,flip:=false) -> void:
	if not batch:
		paint.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		batch=true
	paint.surface_set_color(tint)
	paint.surface_set_uv2(param)
	paint.surface_set_uv(Vector2.ONE if flip else Vector2.ZERO)
	paint.surface_add_vertex(a)
	paint.surface_set_uv(Vector2.DOWN if flip else Vector2.RIGHT)
	paint.surface_add_vertex(b)
	paint.surface_set_uv(Vector2.ZERO if flip else Vector2.ONE)
	paint.surface_add_vertex(c)
