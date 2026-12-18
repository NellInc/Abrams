extends Node3D
## Snapshot-derived presentation, never a particle simulation or gameplay cue.
const Geometry = preload("res://scripts/pc_surface_geometry.gd")
const Modern = preload("res://scripts/pc_modern_assets.gd")
const ShaderSource = preload("res://scripts/pc_tactical_effects.gdshader")
const MAX_PUFFS := 512
const QUAD_CORNERS: Array[Vector2] = [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,-1),Vector2(1,1),Vector2(-1,1)]
# Catalogue class table: each vehicle class's intact shape and the replacement
# the original swaps into the same pool slot when it destroys that vehicle.
# Buildings, aircraft and bridges are excluded.
const KILL_WRECKS := {115:116,117:118,119:120,121:122,123:124,125:126,127:128,129:130,
	131:132,133:134,135:136,137:138,139:140,141:142,143:144,159:160}
# Matches DEBRIS_LIFE in the shader.
const DEBRIS_LIFE := 1.6
const BURN_SECONDS := 300.0

static func _lifetime(kill:Array) -> float:
	return BURN_SECONDS if kill.size()>2 else DEBRIS_LIFE
# Fragments from kills drawn smaller than this (source pixels) stay on the
# wreck and impact sprites; larger kills may also throw them over earlier
# terrain and sky. The blast itself may cover that ground at any size.
const DEBRIS_OPEN_PIXELS := 6.0
# A distant kill still gets a visible blast: the burst radius in source pixels
# is never below this, however small the wreck is drawn.
const BLAST_MIN_PIXELS := 6.0
# How many original passes may separate the last intact drawing from the
# wreck. SIM renders about 0.25 passes per guest frame (REA pilot stages), so
# 8 is about half a second: a brief undrawn gap around the swap still counts,
# but a vehicle that died long out of view never throws debris on return.
const KILL_WINDOW_PASSES := 8
var node: MeshInstance3D
var material: ShaderMaterial
var puffs: Array = []
var counts: Dictionary = {}
var _impact_births: Dictionary = {}
# Dynamic pointer -> [pass, intact shape] for its last intact drawing, and
# pointer -> [birth, wreck shape] for observed kills. _pass is the original
# pass sequence (or a prepare count when a pass carries none).
var _intact_seen: Dictionary = {}
var _kill_births: Dictionary = {}
const Toss=preload("res://scripts/wreck_toss.gd")
var sound:Node
var air=preload("res://scripts/field_layer.gd").new()
var tosses:Dictionary={}

var _pass := -1
## Set by the Play viewer on frames whose explicit Tactical clock runs. A kill
## then replaces its impact sprite and shows the blast's first frame on the
## kill frame itself. False in captures, tests and every clock-off mode.
var clock_enabled := false
var _dynamics_clock := 0.0
var _plume_phase := 0.0
var _plumes_live := false
var _frame: Dictionary
var _clip: Rect2
# Persistent GPU resources: one mesh and one fixed-width root table are
# rewritten in place; the owner whitelist is replaced only when it changes.
var _mesh := ArrayMesh.new()
var _roots := Image.create(MAX_PUFFS*2,1,false,Image.FORMAT_RGBAF)
var _roots_texture: ImageTexture
var _allowed_bytes := PackedByteArray()
var _allowed_texture: ImageTexture

func _retire_toss(pointer:int) -> void:
	var row:Dictionary=tosses[pointer]
	# An undrawn but loaded wreck still burns. Once its world identity is
	# gone, retire the matching heat, smoke and bounce source with the hull.
	for i in range(air.events.size()-1,-1,-1):
		if air.events[i].get("owner",-1)==pointer:air.events.remove_at(i)
	if is_instance_valid(row.node):
		if row.node.visible:row.hull.set_shader_parameter("open_wreck",false)
		row.node.hide()
		row.node.queue_free()
	tosses.erase(pointer)

func _clear_tosses() -> void:
	for pointer in tosses.keys():_retire_toss(pointer)

func place_toss(pointer:int,shape:int,view:Node3D,assets:RefCounted,instance:MeshInstance3D) -> void:
	var row:Dictionary=tosses[pointer]
	if row.kill[1]!=shape:return
	if not is_instance_valid(row.node):
		var node:=Toss.new()
		if not node.build(assets,shape,row.variant,row.side,row.tick):
			node.free()
			tosses.erase(pointer)
			return
		view.add_child(node)
		row.node=node
		node.advance(row.age)
		var ground:Vector3=air.metres(row.kill[2])-Vector3.UP*(29.0/32.0)
		node.field.soil(air.surface(ground))
		if row.age<0.5:air.burst(ground,pointer)
		node.field.start_audio(sound)
	var mat:ShaderMaterial=instance.material_override
	var basis:Basis=mat.get_shader_parameter("source_group_basis")
	var origin:Vector3=mat.get_shader_parameter("source_group_origin")
	row.node.transform=Transform3D((Toss.AXIS*basis)*(1.0/64.0),Toss.AXIS*origin/64.0)
	row.hull=mat
	row.node.show()
	view.visible_tosses.append(row.node)
	mat.set_shader_parameter("open_wreck",row.variant!=0)

func _init() -> void:
	add_child(air)
	material=ShaderMaterial.new()
	material.shader=ShaderSource
	material.render_priority=2
	_roots_texture=ImageTexture.create_from_image(_roots)
	material.set_shader_parameter("roots",_roots_texture)
	material.set_shader_parameter("root_width",float(_roots.get_width()))
	node=MeshInstance3D.new()
	node.material_override=material
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	clear()

func clear() -> void:
	node.mesh=null
	puffs.clear()
	_plumes_live=false
	counts={"smoke":0,"missile":0,"exhaust":0,"effect":0,"debris":0}
	visible=false

func reset_dynamics() -> void:
	air.reset()
	_clear_tosses()
	# A save or graphics switch does not rewind the guest: an impact already on
	# screen keeps its spent burst instead of replaying it from age zero.
	for key in _impact_births.keys():_impact_births[key]=-1.0
	# Kill debris is dropped, and the next pass cannot be read as a kill.
	_kill_births.clear()
	_intact_seen.clear()
	_pass=-1
	_dynamics_clock=0.0
	_plume_phase=0.0
	material.set_shader_parameter("dynamics_time",-1.0)
	material.set_shader_parameter("plume_phase",0.0)

## For frames that advance the guest without the explicit clock (fast forward,
## dynamics or motion turned off). A burst born then would sit frozen at age
## zero on a stale clock and play late, so live bursts are spent instead and
## the clock is hidden. Observed shapes stay, so a wreck cannot re-trigger.
## Returns true only when something on screen changes.
func rest_dynamics() -> bool:
	var field_changed:bool=air.visible
	if field_changed:air.reset()
	var shown=material.get_shader_parameter("dynamics_time") # null until first set
	var changed:=not _kill_births.is_empty() or (shown!=null and float(shown)>=0.0)
	for row in tosses.values():
		# Spend any remaining flight when motion is disabled mid-event.
		row.age=Toss.MAX_LIFETIME
		if is_instance_valid(row.node) and row.node.advance(Toss.MAX_LIFETIME):changed=true
	for key in _impact_births.keys():
		if float(_impact_births[key])>=0.0:_impact_births[key]=-1.0;changed=true
	if not changed:return field_changed
	_kill_births.clear()
	_dynamics_clock=0.0
	material.set_shader_parameter("dynamics_time",-1.0)
	return true

func advance_dynamics(delta: float) -> bool:
	if not is_finite(delta) or delta<=0.0:return false
	var elapsed:=minf(delta,0.05)
	var toss_changed:bool=air.advance(elapsed)
	for row in tosses.values():
		if row.age>=Toss.MAX_LIFETIME:continue
		row.age+=elapsed
		if is_instance_valid(row.node) and row.node.advance(elapsed):toss_changed=true
	var impact_live:=false
	for birth in _impact_births.values():
		if _dynamics_clock-float(birth)<0.55:impact_live=true;break
	var kill_live:=false
	for kill: Array in _kill_births.values():
		if _dynamics_clock-float(kill[0])<_lifetime(kill):kill_live=true;break
	var live:=impact_live or kill_live
	if live:
		_dynamics_clock+=elapsed
		material.set_shader_parameter("dynamics_time",_dynamics_clock)
	var plumes_active:=visible and _plumes_live
	if plumes_active:
		# A separate periodic colour clock cannot wrap or prolong impact ages.
		# The viewer alone advances it, under its pause/focus/menu/motion gates.
		_plume_phase=fposmod(_plume_phase+elapsed*0.8,TAU)
		material.set_shader_parameter("plume_phase",_plume_phase)
	var shown_live:=visible and (((puffs.is_empty() or counts.is_empty()) and live) or (impact_live and int(counts.get("effect",0))>0) or (kill_live and int(counts.get("debris",0))>0))
	return shown_live or plumes_active or toss_changed

static func world_position_ok(value) -> bool:
	# World positions include streamed cell offsets, exceeding the local mesh
	# coordinate bound. Keep the finite original world envelope separate.
	if not value is Array or value.size()!=3:return false
	for component in value:
		if not (component is int or component is float) or not is_finite(float(component)) or absf(float(component))>1048576.0:return false
	return true

# Pass a Modern.dynamic_index(data) built once per pass to avoid rescanning
# every dynamic actor for each object; both paths reject reused identities.
static func actor_for(object: Dictionary, data: Dictionary, actors = null) -> Dictionary:
	if not object.get("dynamic_instance",false): return {}
	var matched: Dictionary={}
	if actors is Dictionary:
		var entry = actors.get([int(object.get("pointer",-1)),int(object.get("shape_index",-1))])
		if entry==null or int(entry[1])!=1: return {} # absent or ambiguous/reused identity
		matched=entry[0]
	else:
		for actor: Dictionary in data.get("world",{}).get("dynamic",[]):
			if int(actor.get("pointer",-2))!=int(object.get("pointer",-1)) or int(actor.get("shape_index",-2))!=int(object.get("shape_index",-1)): continue
			if not matched.is_empty(): return {} # ambiguous/reused identity
			matched=actor
	if not world_position_ok(matched.get("world_position_raw",[])): return {}
	return matched

# Retain only inputs consumed by this presentation, excluding off-screen pools.
# Actor speed, heading and position never shape a puff: the original frame
# shows none of them beyond the drawn model, so they cannot dirty the batch.
static func inputs(data: Dictionary, actors = null) -> Array:
	var rows: Array=[data.get("world",{}).get("presentation_effects",{})]
	var indexed: Dictionary = actors if actors is Dictionary else Modern.dynamic_index(data)
	for object: Dictionary in data.get("objects",[]):
		var actor:=actor_for(object,data,indexed)
		rows.append([not actor.is_empty(),actor.get("shape_header_word")])
	return rows

# A stable per-actor noise phase. Pointer identity carries no world position,
# so a plume's texture cannot shimmer only while its actor travels.
static func identity_seed(object: Dictionary) -> float:
	return fposmod(float(int(object.get("pointer",0))&0xffff)*0.618034,1.0)

func _puff(raw: Vector3, radius: float, alpha: float, kind: float, seed: float, owner: int, root: Vector2, restrict: Rect2=Rect2(), impact_birth: float=-1.0, impact_phase: float=-1.0) -> void:
	if puffs.size()>=MAX_PUFFS or raw.y<=float(_frame.near_raw)+2.0 or radius<=0.0: return
	var at:=Geometry.project([raw.x,raw.y,raw.z],_frame)
	var screen_radius:=radius*float(_frame.focal_pixels)/raw.y
	if screen_radius<0.35 or not _clip.intersects(Rect2(at-Vector2.ONE*screen_radius,Vector2.ONE*screen_radius*2.0)): return
	# Optical LOD affects opacity, never original geometry or source visibility.
	alpha*=smoothstep(0.35,1.8,screen_radius)
	puffs.append([raw.y,at,screen_radius,alpha,kind,seed,owner,(root-_clip.position)/_clip.size,restrict,impact_birth,impact_phase])
	if kind<1.5:_plumes_live=true

# The screen rectangle the original drew this object into, near-clipped. Fumes
# are confined to it and, in the shader, to that object's own painted pixels,
# so a plume never extends a hull-down or tree-masked silhouette.
static func drawn_rect(object: Dictionary, frame: Dictionary) -> Rect2:
	var bounds:=Rect2()
	var first:=true
	for polygon: Dictionary in object.get("polygons",[]):
		for point: Array in Geometry.near_clip(polygon.get("camera_vertices",[]),float(frame.near_raw)):
			var at:=Geometry.project(point,frame)
			if not at.is_finite(): continue
			if first: bounds=Rect2(at,Vector2.ZERO);first=false
			else: bounds=bounds.expand(at)
	var clip:=Rect2(Vector2(frame.clip[0],frame.clip[1]),Vector2(frame.clip[2]-frame.clip[0]+1,frame.clip[3]-frame.clip[1]+1))
	return Rect2() if first else bounds.intersection(clip)

static func engine_anchor(object: Dictionary, assets: RefCounted, frame: Dictionary) -> Dictionary:
	var shape:=int(object.get("shape_index",-1))
	if shape not in Modern.EQUIPMENT_SHAPES or shape not in assets.models: return {}
	var model: Dictionary=assets.models[shape]
	var root:=int(object.get("root",-1))
	if root not in model.roots: return {}
	var root_pids: Array = model.roots[root]
	var faces: Dictionary = model.faces
	for polygon: Dictionary in object.get("polygons",[]):
		if int(polygon.get("fill_mode",0))!=1: continue
		var pid:=int(polygon.get("primitive",-1))
		var face = faces.get(pid)
		if face == null: continue
		var vent_center: Variant = null
		if face.has("vent_center"):
			vent_center = face.vent_center
			if vent_center == null: continue
		else:
			for triangle: Dictionary in face.triangles:
				if float(triangle.structure_kind)==Modern.EQUIPMENT_VENT:
					var pt:=Vector3.ZERO
					for raw: Array in triangle.vertices: pt+=Modern.vec(raw)/3.0
					vent_center = pt
					break
			if vent_center == null: continue
		if pid not in root_pids: continue
		var fit:=Modern.anchor_frame(face.source,polygon.get("camera_vertices",[]),frame)
		if fit.is_empty(): continue
		return {"engine":Modern.transform_point(vent_center,fit)}
	return {}

# A kill is a drawn actor whose pointer was last drawn with its class's intact
# shape at most KILL_WINDOW_PASSES original passes ago and is now drawn as its
# replacement (traced: BRDM-2 141 -> 142 at one pointer). Only drawn actors
# count: the allocated pool also holds vehicles the original is not showing.
# Any other drawn shape at the pointer (a reused slot, a wreck already seen)
# forgets it, and a pointer drawn twice in one pass is ambiguous.
## The draw pass observes a pass before drawing its objects, so the first
## frame of a kill can already replace that kill's impact sprite. Observing the
## same pass again in prepare() is harmless.
func observe_pass(data: Dictionary, assets: RefCounted, ready: bool = true) -> void:
	if not ready or not assets.supported_palette(data.get("palette_rgb",[])):
		_intact_seen.clear();_kill_births.clear()
		material.set_shader_parameter("dynamics_time",-1.0)
		return
	_observe_kills(data)

## A pass the refined view does not show (night, thermal, smoke, a flash, an
## unsupported palette) forgets every intact sighting, so a vehicle that died
## during it never throws debris afterwards. A burst already in flight keeps its
## birth and resumes with the next refined pass.
func unshown_pass() -> void:
	_intact_seen.clear()

## Object indices of impact sprites (shapes 168-185) that the original spawned
## at a kill's wreck, while that kill's blast is showing. The original places
## its explosion object at exactly the wreck's world position (traced: T-64
## and M60 kills), and its redrawn fireball burns low, in front of the tank.
## Tactical draws the ground there instead and lets the blast stand on the
## wreck. Ownership still keeps hidden anything the original's sprite hid.
## Ordinary hits, other effects, and any frame without the explicit clock
## (captures, motion off) keep the original sprite.
func blast_sprites(data: Dictionary, actors = null) -> Dictionary:
	var hidden: Dictionary={}
	var shown=material.get_shader_parameter("dynamics_time")
	if _kill_births.is_empty() or not (clock_enabled or (shown!=null and float(shown)>=0.0)): return hidden
	if actors==null: actors=Modern.dynamic_index(data)
	var wrecks: Dictionary={}
	var objects: Array=data.get("objects",[])
	for object: Dictionary in objects:
		var kill: Array=_kill_births.get(int(object.get("pointer",-1)),[])
		if kill.is_empty() or _dynamics_clock-float(kill[0])>=DEBRIS_LIFE: continue
		var actor:=actor_for(object,data,actors)
		if not actor.is_empty(): wrecks[_position_key(actor.world_position_raw)]=true
	if wrecks.is_empty(): return hidden
	for i in objects.size():
		var object: Dictionary=objects[i]
		var sh := int(object.get("shape_index",-1))
		if object.get("kind","")!="sprite" or sh<168 or sh>=186: continue
		var actor:=actor_for(object,data,actors)
		if not actor.is_empty() and _position_key(actor.world_position_raw) in wrecks: hidden[i]=true
	return hidden

static func _position_key(raw: Array) -> Vector3i:
	return Vector3i(int(raw[0]),int(raw[1]),int(raw[2]))

func _loaded_wreck(data:Dictionary,pointer:int,kill:Array) -> bool:
	var actor:=actor_for({"pointer":pointer,"dynamic_instance":true,"shape_index":kill[1]},data)
	return not actor.is_empty() and Modern.vec(actor.world_position_raw).distance_to(kill[2])<64.0

func _observe_kills(data: Dictionary) -> void:
	var sequence=data.get("sequence")
	var now:int=int(sequence) if (sequence is int or sequence is float) and is_finite(float(sequence)) else _pass+1
	if now<_pass:
		air.reset()
		_clear_tosses()
		_intact_seen.clear() # a rewound timeline is not the same scene
		_kill_births.clear()
	_pass=now
	for pointer in tosses.keys():
		if not _loaded_wreck(data,pointer,tosses[pointer].kill):_retire_toss(pointer)
	var drawn: Dictionary={}
	for object: Dictionary in data.get("objects",[]):
		var pointer:=int(object.get("pointer",-1))
		if not object.get("dynamic_instance",false) or pointer<0: continue
		drawn[pointer]=int(object.get("shape_index",-1)) if pointer not in drawn else -1
	var births: Dictionary={}
	# A burst outlives a pass where its wreck is undrawn; it simply isn't shown.
	for pointer: int in _kill_births:
		var prior:Array=_kill_births[pointer]
		if pointer in drawn or _dynamics_clock-float(prior[0])>=_lifetime(prior):continue
		if prior.size()==2 or _loaded_wreck(data,pointer,prior):births[pointer]=prior
	for pointer: int in drawn:
		var shape: int=drawn[pointer]
		var kill: Array=_kill_births.get(pointer,[])
		var seen: Array=_intact_seen.get(pointer,[])
		_intact_seen.erase(pointer)
		if shape<0: continue
		if not kill.is_empty() and int(kill[1])==shape:
			if _dynamics_clock-float(kill[0])<_lifetime(kill) and (kill.size()==2 or _loaded_wreck(data,pointer,kill)):
				births[pointer]=kill
		elif not seen.is_empty() and KILL_WRECKS[int(seen[1])]==shape and now-int(seen[0])<=KILL_WINDOW_PASSES:
			births[pointer]=[_dynamics_clock,shape]
			# Only live, world-backed swaps get a persistent fire. The slot
			# and its location must both survive a change of camera.
			if clock_enabled:
				var actor:=actor_for({"pointer":pointer,"dynamic_instance":true,"shape_index":shape},data)
				if not actor.is_empty():
					births[pointer].append(Modern.vec(actor.world_position_raw))
					var variant:=Toss.choose(shape,pointer,now)
					if not tosses.has(pointer):
						tosses[pointer]={"kill":births[pointer],"node":null,"variant":variant,"tick":now,"side":1.0 if now%2 else -1.0,"age":0.0}
			# With Play's clock running, the blast is visible from the kill
			# frame (age zero), before the first advance. The uniform already
			# equals the clock whenever it is shown.
			if clock_enabled: material.set_shader_parameter("dynamics_time",_dynamics_clock)
		elif shape in KILL_WRECKS: _intact_seen[pointer]=[now,shape]
	for pointer: int in _intact_seen.keys():
		if now-int(_intact_seen[pointer][0])>KILL_WINDOW_PASSES: _intact_seen.erase(pointer)
	_kill_births=births

# One screen-facing quad per kill, centred on the wreck's drawn rectangle and
# wide enough for every fragment's flight. The shader animates the fragments
# from the explicit dynamics clock and admits them pixel by pixel.
func _debris(object: Dictionary, owner: int, seed: float, birth: float, burning:bool) -> void:
	var hull:=drawn_rect(object,_frame)
	if not hull.has_area(): return
	var depth:=0.0
	var points:=0
	for polygon: Dictionary in object.get("polygons",[]):
		for point: Array in polygon.get("camera_vertices",[]):
			if float(point[1])>float(_frame.near_raw):depth+=float(point[1]);points+=1
	if points==0: return
	depth/=float(points)
	var size:=maxf(hull.size.x,hull.size.y)
	var centre:=hull.get_center()
	var raw:=Modern.vec(Geometry.unproject(centre,depth,_frame))
	var before:=puffs.size()
	var radius:=maxf(size*1.4,BLAST_MIN_PIXELS)
	# Anchor -4 lets fragments cross earlier terrain and sky; -3 keeps them on
	# the wreck and impact sprites.
	_puff(raw,radius*depth/float(_frame.focal_pixels),1.0,5.0 if burning else 4.0,seed,owner,centre,Rect2(),birth,-4.0 if size>=DEBRIS_OPEN_PIXELS else -3.0)
	if puffs.size()>before:
		# Fragments land on the wreck's drawn base, in quad units. A side-on
		# wreck is far wider than tall, so its width cannot set the ground.
		puffs[-1].append(hull.size.y*0.5/radius)
		# The wreck's share of the burst radius scales the visibility probe.
		puffs[-1].append(size*1.4/radius)
		counts.debris+=1

# effect_mappings, when supplied, holds art.mapping(object,camera,palette) for
# every pass object in order (the draw pass already computed them this frame).
## immersion_only: the pass was drawn inside the original's own smoke, where every
## surface is one colour. Only the immersed billows are queued, and they may cross
## every owner, so nothing the original hides there shows as a flat patch.
func prepare(data: Dictionary, mapping: Dictionary, ownership: Texture2D, assets: RefCounted, art: RefCounted, effect_mappings: Array = [], preindexed_actors = null, precomputed_replaced = null, immersion_only: bool = false) -> void:
	# Mesh clears happen on every moving-camera pass. Only the next original
	# observation prunes lifetimes; visibility still disappears immediately.
	var previous_births:=_impact_births
	clear()
	# For every other effect an immersion-only pass is an unshown pass: their
	# lifetimes stay exactly as unshown_pass() left them.
	if not immersion_only: _impact_births={}
	# A pass that cannot be presented forgets every intact sighting, so a
	# vehicle that died while unseen never throws debris when it reappears.
	if mapping.is_empty() or ownership==null or not assets.supported_palette(data.get("palette_rgb",[])):
		if immersion_only: return
		_intact_seen.clear();_kill_births.clear()
		material.set_shader_parameter("dynamics_time",-1.0)
		return
	if not immersion_only and not (precomputed_replaced is Dictionary):
		_observe_kills(data)
	_frame=data.camera
	_clip=Rect2(Vector2(_frame.clip[0],_frame.clip[1]),Vector2(_frame.clip[2]-_frame.clip[0]+1,_frame.clip[3]-_frame.clip[1]+1))
	var origin: Vector3=mapping.origin
	var to_view: Basis=mapping.inverse.inverse()
	var up_vec: Vector3=to_view*Vector3(0,0,1)
	# The source-local basis reverses world Y. In screen-facing coordinates,
	# +X is right, +Y down and +Z toward the optic, matching the puff dome.
	var sun:Vector3=(to_view*Vector3(-0.58,-0.34,0.74)).normalized()
	material.set_shader_parameter("plume_sun",Vector3(sun.x,-sun.z,-sun.y))
	material.set_shader_parameter("plume_world_up",up_vec.normalized())
	material.set_shader_parameter("plume_projection",Vector4(_clip.size.x,_clip.size.y,_clip.position.x-float(_frame.center[0]),float(_frame.center[1])-_clip.position.y)/float(_frame.focal_pixels))
	var effects: Dictionary=data.get("world",{}).get("presentation_effects",{})
	var smoke: Dictionary=effects.get("smoke",{})
	if effects.get("schema",0)==1 and smoke.get("active",false) and world_position_ok(smoke.get("world_position_raw",[])):
		var remaining:=float(smoke.get("remaining_raw",0))
		if remaining>0.0 and remaining<=30.0:
			var age:=clampf((30.0-remaining)/30.0,0.0,1.0)
			var position:=Modern.vec(smoke.world_position_raw)
			var background: Dictionary=data.background if data.get("background") is Dictionary else {}
			var colours: Array=background.colors if background.get("colors") is Array else []
			# Original smoke spawns at the player's position. When the source
			# paints its smoke background and the optic is inside that volume,
			# show immersed billows rather than projecting every root above it.
			var immersed: bool=origin.distance_to(position)<110.0+age*240.0 and background.get("kind","")=="horizon" and colours.size()==2 and int(colours[0])==2 and int(colours[1])==2
			if immersed:
				for i in 15:
					var at:=_clip.position+_clip.size*Vector2((float(i%5)+0.5)/5.0+sin(float(i)*2.3+age*2.0)*0.025,(float(i/5)+0.5)/3.0+cos(float(i)*1.7+age)*0.025)
					var raw:=Modern.vec(Geometry.unproject(at,256.0,_frame))
					_puff(raw,_clip.size.x*256.0/float(_frame.focal_pixels)*0.21,0.23*(1.0-smoothstep(0.85,1.0,age)),0.0,float(i)*0.37+age*0.9,0,at)
			for i in 24 if not immersed and not immersion_only else 0:
				var angle:=float(i)*2.399963
				var ring:=sqrt(float(i+1)/24.0)*(110.0+age*240.0)
				var point:=position+Vector3(cos(angle)*ring,sin(angle)*ring,38.0+float(i%5)*23.0+age*110.0)
				var raw: Vector3=to_view*Vector3(point.x-origin.x,origin.y-point.y,point.z-origin.z)
				_puff(raw,85.0+float(i%4)*13.0+age*65.0,0.30*(1.0-smoothstep(0.85,1.0,age)),0.0,float(i)*0.37,0,Geometry.project([raw.x,raw.y,raw.z],_frame))
			counts.smoke=puffs.size()
	var actors: Dictionary = preindexed_actors if preindexed_actors is Dictionary else Modern.dynamic_index(data)
	var replaced: Dictionary = precomputed_replaced if precomputed_replaced is Dictionary else blast_sprites(data,actors)
	var objects: Array = data.objects
	var obj_count := objects.size()
	var has_kills := not _kill_births.is_empty()
	for i in 0 if immersion_only else obj_count:
		var object: Dictionary=objects[i]
		var owner: int=i+1
		var actor:=actor_for(object,data,actors)
		var seed := -1.0
		if has_kills and object.get("dynamic_instance",false):
			var kill: Array=_kill_births.get(int(object.get("pointer",-1)),[])
			if not kill.is_empty() and int(object.get("shape_index",-1))==int(kill[1]) and _dynamics_clock-float(kill[0])<_lifetime(kill):
				seed = identity_seed(object)
				_debris(object,owner,seed,float(kill[0]),kill.size()>2)
		# A kill's own impact sprite is replaced by its blast: no ash or sparks.
		var effect: Dictionary={} if i in replaced else effect_mappings[i] if i<effect_mappings.size() else (art.mapping(object,_frame,data.palette_rgb) if art else {})
		if not effect.is_empty():
			# The original bitmap phase supplies the animation. Decorative ash
			# cannot escape its registered footprint or opaque ownership.
			var target: Rect2=effect.target
			var root: Vector2=target.get_center()
			var birth:=-1.0
			var impact_key: Array = []
			if int(effect.donor) in [0,1]:
				# Only the two registered impact donors, never every hot/motor puff.
				# Both impact phases of one source actor share a short burst. A
				# camera/mask rebuild cannot restart it. Unknown identities stay local.
				var pointer:=int(object.get("pointer",-1))
				impact_key=[pointer] if pointer>=0 else [owner,effect.index,target]
				birth=float(previous_births.get(impact_key,_dynamics_clock))
			var before_effect := puffs.size()
			for n in 5:
				var at:=target.position+target.size*Vector2(0.23+float(n)*0.13,0.35+sin(float(n)*2.1+float(effect.index))*0.22)
				var raw:=Modern.vec(Geometry.unproject(at,1024.0,_frame))
				_puff(raw,target.size.x*1024.0/float(_frame.focal_pixels)*0.14,0.17,2.0 if int(effect.donor)!=2 else 0.0,float(n)+float(effect.index)*0.29,owner,root,effect.rect,birth,float(effect.donor) if int(effect.donor) in [0,1] else -1.0)
			var added_effect := puffs.size() - before_effect
			if added_effect > 0 and not impact_key.is_empty():
				_impact_births[impact_key]=birth
				if clock_enabled and air.visible and not previous_births.has(impact_key) and not actor.is_empty():
					var contact_point:Vector3=air.metres(Modern.vec(actor.world_position_raw))
					if absf(contact_point.y)<0.25:
						contact_point.y=0.0
						air.contact(contact_point)
			counts.effect+=added_effect
		if actor.is_empty(): continue
		if seed < 0.0: seed = identity_seed(object)
		# AX 0000:2f04 and the enemy guided-launch path 0000:02c6
		# allocate base+47h, header 100, speed 250 through 0b4d:0214.
		# Original flight code alternates base+47h/48h flare shapes.
		var missile: bool=effects.get("schema",0)==1 and int(object.get("shape_index",-1))-int(effects.get("shape_base",-100)) in [71,72] and int(actor.get("shape_header_word",-1))==100 and not effect.is_empty()
		if missile:
			# The motor glow stays inside the drawn flare's registered footprint.
			# No wake is laid along the RAM travel axis toward its launcher.
			var target: Rect2=effect.target
			var root: Vector2=target.get_center()
			var before_missile := puffs.size()
			for n in 9:
				var at:=target.position+target.size*Vector2(0.5+cos(float(n)*2.4)*0.07*float(n%3),0.5+sin(float(n)*2.4)*0.07*float(n%3))
				var raw:=Modern.vec(Geometry.unproject(at,1024.0,_frame))
				# Negative phase -2 marks missile RGB only. Puff type, alpha,
				# geometry and existing plume clock retain their original values.
				_puff(raw,target.size.x*1024.0/float(_frame.focal_pixels)*(0.10+float(n%3)*0.035),0.42*(1.0-float(n)/10.0),3.0 if n<2 else 0.0,seed+float(n)*0.41,owner,root,effect.rect,-1.0,-2.0)
			counts.missile+=puffs.size() - before_missile
			continue
		var anchored:=engine_anchor(object,assets,_frame)
		if anchored.is_empty(): continue
		# Idle engine fumes rise from the observed vent face of every admitted,
		# visible vehicle alike. RAM speed and heading select nothing, so moving,
		# reversing and stationary vehicles look identical, as in the original.
		# Like the flare glow, they shade only pixels the original painted as
		# this vehicle: no sky halo, and no plume above a crest or tree line.
		var anchor: Vector3=anchored.engine
		var root:=Geometry.project([anchor.x,anchor.y,anchor.z],_frame)
		var hull:=drawn_rect(object,_frame)
		if not hull.has_area() or not hull.has_point(root): continue
		var before_exhaust := puffs.size()
		for n in 7:
			var raw:=anchor+up_vec*(8.0+float(n)*4.0)
			_puff(raw,6.0+float(n)*2.2,0.15*(1.0-float(n)/8.0),1.0,seed+float(n)*0.37,owner,root,hull)
		counts.exhaust+=puffs.size() - before_exhaust
	if puffs.is_empty(): return
	puffs.sort_custom(func(a,b):return a[0]>b[0])
	var puff_count := puffs.size()
	var vert_count := puff_count * 6
	var vertices:=PackedVector3Array(); vertices.resize(vert_count)
	var uv:=PackedVector2Array(); uv.resize(vert_count)
	var uv2:=PackedVector2Array(); uv2.resize(vert_count)
	var step_custom:=PackedFloat32Array(); step_custom.resize(vert_count * 2)
	var cx := float(_frame.center[0])
	var cy := float(_frame.center[1])
	var focal := float(_frame.focal_pixels)
	var clip_w := maxf(_clip.size.x, 1.0)
	var clip_h := maxf(_clip.size.y, 1.0)
	# Each source root gets two texels: packed owner, normalized root/opacity.
	# Texels past the current puff count are never addressed by a vertex.
	for i in puff_count:
		var p: Array=puffs[i]
		_roots.set_pixel(i*2,0,Color(float(p[6]),float(p[4]),float(p[5]),float(p[9])+1.0 if float(p[9])>=0.0 else 0.0))
		_roots.set_pixel(i*2+1,0,Color(p[7].x,p[7].y,float(p[3]),float(p[10])))
		var depth := float(p[0])
		var center_at: Vector2 = p[1]
		var radius_px := float(p[2])
		var restrict: Rect2 = p[8]
		var has_restrict := restrict.has_area()
		var step_x := radius_px / clip_w
		var step_y := radius_px / clip_h
		var uv2_val := Vector2(float(i)+(float(p[12])*0.5 if p.size()>12 else 0.0),2.0+float(p[11]) if p.size()>11 else 1.0 if has_restrict else 0.0)
		var vbase := i * 6
		for c_idx in 6:
			var at: Vector2 = center_at + QUAD_CORNERS[c_idx] * radius_px
			if has_restrict: at = at.clamp(restrict.position, restrict.end)
			var rx := (at.x - cx) * depth / focal
			var rz := (cy - at.y) * depth / focal
			vertices[vbase + c_idx] = Vector3(rx, rz, -depth) / 64.0
			# UV2.y: 1 confines to the restrict rectangle; debris carries 2 + ground.
			# UV2.x: index, plus half the wreck extent for a kill burst.
			uv[vbase + c_idx] = (at - center_at) / radius_px
			uv2[vbase + c_idx] = uv2_val
			var sbase := (vbase + c_idx) * 2
			step_custom[sbase] = step_x
			step_custom[sbase + 1] = step_y
	var arrays:=[];arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices;arrays[Mesh.ARRAY_TEX_UV]=uv;arrays[Mesh.ARRAY_TEX_UV2]=uv2;arrays[Mesh.ARRAY_CUSTOM0]=step_custom
	var surface_flags := Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	_mesh.clear_surfaces();_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},surface_flags);node.mesh=_mesh
	if DisplayServer.get_name()=="headless":
		_roots_texture.set_image(_roots)
	else:
		_roots_texture.update(_roots)
	material.set_shader_parameter("source_ownership",ownership)
	var allowed_bytes := PackedByteArray()
	allowed_bytes.resize((obj_count+1)*4)
	allowed_bytes[0]=255; allowed_bytes[3]=255 # background: open ground/sky
	for i in obj_count:
		# Original terrain may receive a translucent smoke deployment; actors,
		# trees and fallback commands always stay in front. Vehicle fumes and
		# source effects are confined to their own painted pixels instead.
		# Green marks original impact sprites (shapes 168-185, not guided
		# flares). Blue admits the burst over earlier, background trees only.
		var object: Dictionary = objects[i]
		var sh := int(object.get("shape_index",-1))
		var off := (i+1)*4
		if immersion_only or assets.is_terrain(object): allowed_bytes[off]=255
		if object.get("kind","")=="sprite" and sh>=168 and sh<186: allowed_bytes[off+1]=255
		if sh==103 and int(object.get("root",-1))==10523:allowed_bytes[off+2]=255
		allowed_bytes[off+3]=255
	# The whitelist only changes with the object list; identical bytes keep the
	# uploaded texture, and a changed list gets a fresh exact one.
	if _allowed_texture==null or allowed_bytes!=_allowed_bytes:
		_allowed_bytes=allowed_bytes
		var allowed_img := Image.create_from_data(obj_count+1,1,false,Image.FORMAT_RGBA8,allowed_bytes)
		if _allowed_texture!=null and DisplayServer.get_name()!="headless" and int(_allowed_texture.get_width())==obj_count+1:
			_allowed_texture.update(allowed_img)
		else:
			_allowed_texture=ImageTexture.create_from_image(allowed_img)
			material.set_shader_parameter("allowed_terrain",_allowed_texture)
	material.set_shader_parameter("owner_count",float(obj_count+1))
	visible=true
