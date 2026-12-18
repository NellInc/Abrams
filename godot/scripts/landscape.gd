extends Node3D
## Presentation-only range landscape. Seed isolated from gameplay state.

var materials: Array[StandardMaterial3D] = []
var terrain_atlas: Texture2D
var canopy:Array[Vector3]=[]
var grass_material: ShaderMaterial
var grass_sway_time := 0.0

func advance_grass(delta: float) -> void:
	if grass_material == null or not is_finite(delta) or delta <= 0.0:
		return
	grass_sway_time += delta
	grass_material.set_shader_parameter("sway_time", grass_sway_time)

const NOISE := """
// Reserve headroom for the range's warm sun and filmic shoulder.
vec3 range_colour(vec3 c){
 vec3 diffuse=c*vec3(0.48,0.54,0.65);
 return OUTPUT_IS_SRGB ? pow(max(diffuse,vec3(0.0)),vec3(1.0/2.2)) : diffuse;
}
float hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float noise(vec2 p){vec2 i=floor(p);vec2 f=fract(p);f=f*f*(3.0-2.0*f);return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);}
"""

# Fragment only. Fade each scale to its mean so the meadow keeps its
# broad colour patches after the finer blades and clumps stop resolving.
const FILTERED_NOISE := NOISE + """
float filtered_noise(vec2 p){
 float span=max(length(dFdx(p)),length(dFdy(p)));
 if(span>=1.0)return 0.5;
 return mix(noise(p),0.5,smoothstep(0.35,1.0,span));
}
"""

static func height_at(x: float, z: float) -> float:
	# The complete simulation bounds are flat. Decorative hills cannot bury actors.
	var outside := Vector2(maxf(absf(x)-1250.0,0.0),maxf(absf(z+750.0)-1100.0,0.0)).length()
	var outer := smoothstep(0.0,500.0,outside)
	return outer * (32.0 + sin(x*0.004)*cos(z*0.003)*26.0 + sin(z*0.011+x*0.008)*8.0)

func mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 1.0
	return m

func shader_material(code: String) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = code
	var m := ShaderMaterial.new()
	m.shader = shader
	return m

func _ready() -> void:
	# Meadow: broad lush and dry patches, mid-scale clumping and fine speckle; the rut term draws the lane.
	var ground_mat := shader_material("""shader_type spatial;
#include "res://scripts/pc_tactical_materials.gdshaderinc"
varying vec3 ground;
""" + FILTERED_NOISE + """
void vertex(){ground=VERTEX;}
void fragment(){
 float macro=filtered_noise(ground.xz*0.012)*0.6+filtered_noise(ground.xz*0.035)*0.4;
 float patch=filtered_noise(ground.xz*0.09)*0.55+filtered_noise(ground.xz*0.7)*0.3+filtered_noise(ground.xz*6.0)*0.15;
 vec3 lush=mix(vec3(0.085,0.125,0.045),vec3(0.20,0.25,0.09),patch);
 vec3 dry=mix(vec3(0.22,0.21,0.10),vec3(0.36,0.32,0.16),patch);
 vec3 grass=mix(lush,dry,smoothstep(0.52,0.78,macro));
 grass*=0.85+0.3*filtered_noise(ground.xz*2.3);
 // Broken turf along the shoulders, compressed earth in the two lanes.
 // Keep the lane centres fixed; only the grass margins encroach.
 float shoulder=filtered_noise(ground.xz*vec2(2.8,0.74))-0.5;
 float across=abs(abs(ground.x)-1.72);
 float wear=across+shoulder*0.35+(patch-0.5)*0.32;
 float blur=min(fwidth(ground.x)*0.5,1.0);
 float rut=(1.0-smoothstep(0.37-blur,0.88+blur,wear))*(1.0-smoothstep(200.0,220.0,ground.z));
 float packed=1.0-smoothstep(0.12,0.53+blur,across);
 vec3 earth=mix(vec3(0.24,0.19,0.12),vec3(0.145,0.115,0.080),packed);
 ALBEDO=range_colour(mix(grass,earth*(0.60+patch*0.74+shoulder*0.25),rut));
 vec2 turf_uv=ground.xz*16.0/realism_period(8.0);
 vec2 dx=dFdx(turf_uv), dy=dFdy(turf_uv);
 if(tactical_realism_ready){
  ALBEDO*=realism_gain(turf_uv,dx,dy,rut>0.5 ? 10.0 : 8.0,length(VERTEX)*16.0);
 }
 ROUGHNESS=0.97;
 SPECULAR=0.15;
}""")
	if terrain_atlas:
		ground_mat.set_shader_parameter("tactical_realism_atlas",terrain_atlas)
		ground_mat.set_shader_parameter("tactical_realism_ready",true)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 198803
	var n := 100
	var step := 60.0
	for zi in range(n):
		for xi in range(n):
			var x := (float(xi)-n/2.0)*step
			var z := (float(zi)-n/2.0)*step
			# The ground shader ignores vertex colour (its rut term draws the lane); keep this draw so the seeded placement below stays stable.
			rng.randf_range(-0.028,0.028)
			for v in [Vector2(0,0),Vector2(1,0),Vector2(0,1),Vector2(1,0),Vector2(1,1),Vector2(0,1)]:
				var xx: float = x+v.x*step
				var zz: float = z+v.y*step
				st.add_vertex(Vector3(xx,height_at(xx,zz)-0.05,zz))
	st.generate_normals()
	var terrain := MeshInstance3D.new()
	terrain.mesh = st.commit()
	terrain.material_override = ground_mat
	add_child(terrain)
	# Trees grow in groves rather than an even scatter, with a dense belt on the outer hills.
	# The range lane (|x| < 450) stays open so trees never screen the practice targets.
	var groves: Array[Vector2] = []
	for i in range(70):
		groves.append(Vector2(rng.randf_range(-1250,1250),rng.randf_range(-2300,650)))
	var broadleaf: Array[Vector3] = []
	var conifer: Array[Vector3] = []
	for i in range(1100):
		var p: Vector2
		if i < 760:
			var grove: Vector2 = groves[i%groves.size()]
			var spread := rng.randf_range(0.0,1.0)
			p = grove + Vector2.from_angle(rng.randf()*TAU)*spread*spread*110.0
		else:
			# Outer belt on the decorative hills frames the horizon.
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			p = Vector2(side*rng.randf_range(1320,2100),rng.randf_range(-2600,900))
		if absf(p.x) < 450:
			continue
		var at := Vector3(p.x,height_at(p.x,p.y)-0.05,p.y)
		if rng.randf() < 0.36:
			conifer.append(at)
		else:
			broadleaf.append(at)
	canopy.append_array(broadleaf)
	canopy.append_array(conifer)
	var broadleaf_scales: Array[float] = []
	var broadleaf_yaws: Array[float] = []
	for i in range(broadleaf.size()):
		broadleaf_scales.append(rng.randf_range(0.8,1.3))
		broadleaf_yaws.append(rng.randf()*TAU)
	var conifer_scales: Array[float] = []
	var conifer_yaws: Array[float] = []
	for i in range(conifer.size()):
		conifer_scales.append(rng.randf_range(0.8,1.3))
		conifer_yaws.append(rng.randf()*TAU)
	var trunks: Array[Vector3] = []
	trunks.append_array(broadleaf)
	trunks.append_array(conifer)
	var trunk_scales: Array[float] = []
	trunk_scales.append_array(broadleaf_scales)
	trunk_scales.append_array(conifer_scales)
	var trunk_yaws: Array[float] = []
	trunk_yaws.append_array(broadleaf_yaws)
	trunk_yaws.append_array(conifer_yaws)
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.17
	trunk.bottom_radius = 0.28
	trunk.height = 5.0
	trunk.radial_segments = 6
	_instances_fixed(trunk,mat(Color("2f2a20")),trunks,Vector3(0,2.5,0),trunk_scales,trunk_yaws)
	var foliage := shader_material("""shader_type spatial;
uniform vec3 shade_color;
uniform vec3 light_color;
varying vec3 world;
varying float variant;
""" + FILTERED_NOISE + """
void vertex(){
 world=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
 variant=hash(MODEL_MATRIX[3].xz*0.37);
}
void fragment(){
 float leaf=filtered_noise(world.xz*1.7+world.y*1.3)*0.6+filtered_noise(world.xy*4.1)*0.4;
 vec3 base=mix(shade_color,light_color,leaf*0.7+variant*0.3);
 base*=mix(0.8,1.15,variant);
 // Self-shadowed underside gives the crowns volume under the low sun.
 float up=clamp((INV_VIEW_MATRIX*vec4(NORMAL,0.0)).y*0.5+0.5,0.0,1.0);
 ALBEDO=range_colour(base*mix(0.45,1.05,up));
 ROUGHNESS=0.95;
 SPECULAR=0.1;
}""")
	foliage.set_shader_parameter("shade_color",Vector3(0.10,0.15,0.06))
	foliage.set_shader_parameter("light_color",Vector3(0.27,0.33,0.12))
	_instances_fixed(_broadleaf_crown(),foliage,broadleaf,Vector3(0,7.0,0),broadleaf_scales,broadleaf_yaws)
	# Orchard beyond the rear boundary. Separate streams leave all earlier
	# vegetation, scales and rotations unchanged.
	var orchard:Array[Vector3]=[Vector3(17,0,323),Vector3(20,0,336),Vector3(36,0,339),Vector3(54,0,321)]
	var sizes:Array[float]=[0.87,1.1,0.9,1.2]
	var yaw:Array[float]=[1.1,0.5,2.8,1.6]
	canopy.append_array(orchard)
	_instances_fixed(trunk,mat(Color("2f2a20")),orchard,Vector3(0,2.5,0),sizes,yaw)
	_instances_fixed(_broadleaf_crown(),foliage,orchard,Vector3(0,7,0),sizes,yaw)
	# Near-field meadow: swaying grass clumps covering both cover (z = 0) and range spawn (z = 180).
	var grass_positions: Array[Vector3] = []
	for i in range(30000):
		# Bias density towards the cover and spawn corridor, thinning outward.
		var radius := pow(rng.randf(),0.85)*130.0
		var p := Vector3.ZERO
		var angle := rng.randf()*TAU
		p.x = cos(angle)*radius
		p.z = sin(angle)*radius*1.65 + 40.0
		if absf(p.x)<3.0 and p.z > -60.0:
			continue
		p.y = height_at(p.x,p.z)-0.05
		grass_positions.append(p)
	var grass := shader_material("""shader_type spatial;
render_mode cull_disabled;
#include "res://scripts/field_wind.gdshaderinc"
uniform float sway_time = 0.0;
varying float tip;
varying float dryness;
varying float shade;
""" + NOISE + """
void vertex(){
 vec3 origin=MODEL_MATRIX[3].xyz;
 tip=UV.y;
 VERTEX.y*=field_standing(origin.xz);
 float sway=field_wind(origin.xz,sway_time);
 VERTEX.xz+=vec2(0.03,0.016)*sway*tip*tip;
 // Light grass as a canopy so blade backsides never read as black slivers.
 NORMAL=vec3(0.0,1.0,0.0);
 dryness=smoothstep(0.45,0.8,noise(origin.xz*0.05)*0.7+noise(origin.xz*0.4)*0.3);
 shade=0.75+0.35*hash(origin.xz);
}
void fragment(){
 vec3 base=vec3(0.06,0.09,0.03);
 vec3 green=vec3(0.20,0.27,0.07);
 vec3 straw=vec3(0.46,0.40,0.18);
 vec3 tipc=mix(green,straw,dryness);
 ALBEDO=range_colour(mix(base,tipc,pow(clamp(tip,0.0,1.0),0.8))*shade);
 ROUGHNESS=0.85;
 SPECULAR=0.25;
}""")
	var field_rng:=RandomNumberGenerator.new()
	field_rng.seed=24681357
	var barley:Array[Vector3]=[]
	for i in 1700:
		var stalk:=Vector3(8+(i%65)*0.33+field_rng.randf()*0.17,-0.05,299+floorf(i/65.0)*0.42+field_rng.randf()*0.15)
		barley.append(stalk)
	instances(_grass_clump(),grass,barley,Vector3.ZERO,field_rng)
	grass_material = grass
	instances(_grass_clump(),grass,grass_positions,Vector3.ZERO,rng)
	var needles := foliage.duplicate()
	needles.set_shader_parameter("shade_color",Vector3(0.05,0.09,0.06))
	needles.set_shader_parameter("light_color",Vector3(0.13,0.21,0.11))
	_instances_fixed(_conifer_crown(),needles,conifer,Vector3(0,3.2,0),conifer_scales,conifer_yaws)
	# Wildflower heads sit inside the grass so they read as blooms, not floating dots.
	for colour in [Color("c9a23a"),Color("b9b49c"),Color("94667c")]:
		var heads: Array[Vector3] = []
		for i in range(900):
			var p := Vector3(rng.randf_range(-70,70),0,rng.randf_range(-90,210))
			if absf(p.x)<3.5 and p.z > -60.0:
				continue
			p.y = height_at(p.x,p.z)-0.05+rng.randf_range(0.12,0.26)
			heads.append(p)
		var head := SphereMesh.new()
		head.radius = 0.028
		head.height = 0.05
		head.radial_segments = 6
		head.rings = 3
		var bloom := mat(colour)
		bloom.roughness = 0.7
		instances(head,bloom,heads,Vector3.ZERO,rng)
	# Weathered boulders give the foreground scale and shadow detail.
	var rocks: Array[Vector3] = []
	for i in range(90):
		var p := Vector3(rng.randf_range(-160,160),0,rng.randf_range(-260,220))
		if absf(p.x) < 8.0:
			continue
		p.y = height_at(p.x,p.z)-0.15
		rocks.append(p)
	var rock := SphereMesh.new()
	rock.radius = 0.6
	rock.height = 0.55
	rock.radial_segments = 5
	rock.rings = 2
	var stone := mat(Color("3d3c34"))
	stone.roughness = 0.92
	instances(rock,stone,rocks,Vector3.ZERO,rng)
	# Range stakes and lateral lane markings are decorative, never hit blockers.
	for z in [-80,-160,-260,-400]:
		for x in [-30,30]:
			var stake := MeshInstance3D.new()
			var b := BoxMesh.new()
			b.size = Vector3(0.18,1.8,0.18)
			stake.mesh = b
			stake.material_override = mat(Color("c2b58b"))
			stake.position = Vector3(x,0.85,z)
			add_child(stake)

# Seven to nine tapered blades fanned around the root, each leaning outward.
func _grass_clump() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := RandomNumberGenerator.new()
	r.seed = 4417
	var blades := 9
	for b in range(blades):
		var angle := TAU*b/blades + r.randf_range(-0.35,0.35)
		var dir := Vector3(cos(angle),0,sin(angle))
		var side := Vector3(-dir.z,0,dir.x)
		var height := r.randf_range(0.16,0.44)
		var width := r.randf_range(0.011,0.022)
		var root := dir*r.randf_range(0.0,0.05)
		var lean := dir*r.randf_range(0.03,0.13)
		var mid := root+lean*0.35+Vector3(0,height*0.55,0)
		var top := root+lean+Vector3(0,height,0)
		var quad := [[root-side*width,0.0],[root+side*width,0.0],[mid+side*width*0.65,0.55],[mid-side*width*0.65,0.55]]
		for index in [0,1,2,0,2,3]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(0,quad[index][1]))
			st.add_vertex(quad[index][0])
		for v in [[mid-side*width*0.65,0.55],[mid+side*width*0.65,0.55],[top,1.0]]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(0,v[1]))
			st.add_vertex(v[0])
	return st.commit()

# Several overlapping lobes read as a leafy canopy instead of a single ball.
func _broadleaf_crown() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lobe := SphereMesh.new()
	lobe.radial_segments = 8
	lobe.rings = 5
	for spec in [[Vector3(0,0,0),2.7],[Vector3(1.5,-0.9,0.6),1.9],[Vector3(-1.4,-0.6,-0.8),2.0],[Vector3(0.3,1.4,-0.4),1.8],[Vector3(-0.5,-1.3,1.4),1.7]]:
		lobe.radius = spec[1]
		lobe.height = spec[1]*1.8
		st.append_from(lobe,0,Transform3D(Basis(),spec[0]))
	st.generate_normals()
	return st.commit()

# Stacked cones give a fir silhouette that breaks up the broadleaf groves.
func _conifer_crown() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.radial_segments = 8
	cone.rings = 1
	for spec in [[0.0,2.4,4.2],[2.6,1.9,3.6],[4.9,1.3,3.0]]:
		cone.bottom_radius = spec[1]
		cone.height = spec[2]
		st.append_from(cone,0,Transform3D(Basis(),Vector3(0,spec[0]+spec[2]*0.5,0)))
	return st.commit()

func _instances_fixed(mesh: Mesh, material: Material, points: Array[Vector3], offset: Vector3, scales: Array[float], yaws: Array[float]) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = points.size()
	for i in range(points.size()):
		var scale_factor := scales[i]
		var basis := Basis(Vector3.UP,yaws[i]).scaled(Vector3.ONE*scale_factor)
		mm.set_instance_transform(i,Transform3D(basis,points[i]+offset*scale_factor))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = material
	add_child(node)

func instances(mesh: Mesh, material: Material, points: Array[Vector3], offset: Vector3, rng: RandomNumberGenerator) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = points.size()
	for i in range(points.size()):
		var scale_factor := rng.randf_range(0.8,1.3)
		var basis := Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*scale_factor)
		mm.set_instance_transform(i,Transform3D(basis,points[i]+offset*scale_factor))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = material
	add_child(node)
