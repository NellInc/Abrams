extends Node3D
## Title-screen set dressed after the restored box cover: a backlit tank charging through
## churned earth under a burning, smoke-filled sky. Presentation only; hidden in play.

# A sliver of deck separates the two dark masses. Match the rise of the
# lamp line in the painting without rolling the vehicle off its tracks.
const CAMERA_POS := Vector3(4.15,1.79,-10.7)
const CAMERA_ROT := Vector3(0.118,2.735,-0.074)
const FOCAL := 1540.0
const FRAME := Vector2(1039.0,880.0)
const AXIS := Vector2(484.0,230.0)
const RIDE_HEIGHT := 0.038
const ELEVATION := 0.2392
const COVER_TURN := deg_to_rad(4.0)

## Off-axis projection that places FRAME, scaled to the screen height, against the right edge.
static func frame(camera: Camera3D, size: Vector2, push := 0.0) -> void:
	if size.x <= 0.0 or size.y <= 0.0: return
	var s := size.y/FRAME.y
	var focal := FOCAL*s*(1.0+push)
	var axis := Vector2(size.x-FRAME.x*s+AXIS.x*s,AXIS.y*s)
	var near := 0.1
	camera.projection = Camera3D.PROJECTION_FRUSTUM
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.set_frustum(size.y/focal*near,Vector2((size.x*0.5-axis.x)/focal*near,(axis.y-size.y*0.5)/focal*near),near,camera.far)
	camera.transform = Transform3D(Basis.from_euler(CAMERA_ROT,EULER_ORDER_YXZ),CAMERA_POS)

# Render layer for the ground, which the rim light skips.
const GROUND_LAYER := 2
var _track_dust: Array[CPUParticles3D] = []

var environment: Environment
var _particles: Array[CPUParticles3D] = []
var puff_material: StandardMaterial3D

# The clock is explicit so reduced motion freezes the sky and practical firelight too.
var atmosphere_time := 14.0
var _motion_enabled := true
var _sky_material: ShaderMaterial
var _fire: OmniLight3D
var _rim: DirectionalLight3D
var motion_time := 0.0
var travel_distance := 0.0
const TRAVEL_SPEED := 0.85
var _earth_material: ShaderMaterial
var _beam_material: ShaderMaterial
var _lamp_mount: Node3D
const FINISH := "res://assets/cover_finish_v1.json"
const FINISH_SHA := "b2b289c8ea6172f8b15eb72399ff7cb5bbe86a110092a6765a8fada50cd307f5"
var _finish: Dictionary = {}
var _dressed: Node3D

# The private artwork is optional. Keep the procedural scene for source-only builds.
func _load_finish() -> Dictionary:
	if not FileAccess.file_exists(FINISH): return {}
	var bytes := FileAccess.get_file_as_bytes(FINISH)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(bytes)
	if digest.finish().hex_encode() != FINISH_SHA: return {}
	var art: Dictionary = JSON.parse_string(bytes.get_string_from_utf8())
	for key in ["sky","surface"]:
		var img := Image.new()
		if img.load_png_from_buffer(Marshalls.base64_to_raw(art[key])) != OK: return {}
		img.generate_mipmaps()
		art[key] = ImageTexture.create_from_image(img)
	return art

const BEAM_SHADER := """shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never;
uniform float atmosphere_time = 14.0;
varying vec3 local_pos;
float hash(vec2 p){vec3 p3=fract(vec3(p.xyx)*0.1031);p3+=dot(p3,p3.yzx+33.33);return fract((p3.x+p3.y)*p3.z);}
float noise(vec2 p){vec2 i=floor(p);vec2 f=fract(p);vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);return mix(mix(hash(i),hash(i+vec2(1,0)),u.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),u.x),u.y);}
void vertex(){local_pos=VERTEX;}
void fragment(){
 // UV.y runs 0 at headlight emitter tip -> 1 at far cone end.
 float along=clamp(UV.y,0.0,1.0);
 float entry=smoothstep(0.0,0.08,along);
 float axial=pow(1.0-along,1.65)*entry;
 // Soft volumetric cylinder-edge attenuation prevents any hard geometric cone silhouette.
 float edge=pow(abs(dot(normalize(NORMAL),normalize(VIEW))),1.95);
 // Swirling airborne dust turbulence illuminated by the halogen beam (deterministic with atmosphere_time).
 vec2 dust_uv=vec2(UV.x*6.0+atmosphere_time*0.08,along*3.4-atmosphere_time*0.18);
 float dust=0.62+0.38*(noise(dust_uv*2.2)*0.65+noise(dust_uv*5.1+vec2(4.7,9.2))*0.35);
 vec3 col=mix(vec3(1.0,0.88,0.60),vec3(0.96,0.58,0.20),smoothstep(0.05,0.78,along));
 ALBEDO=col;
 ALPHA=clamp(axial*edge*dust*0.44,0.0,0.62);
}"""

const SKY_SHADER := """shader_type sky;
uniform sampler2D smoke_plate : source_color, filter_linear_mipmap, repeat_disable;
uniform bool has_smoke = false;
uniform float view_az;
#include "res://scripts/pc_shader_math.gdshaderinc"
uniform float atmosphere_time = 14.0;
float hash(vec2 p){vec3 p3=fract(vec3(p.xyx)*0.1031);p3+=dot(p3,p3.yzx+33.33);return fract((p3.x+p3.y)*p3.z);}
float noise(vec2 p){vec2 i=floor(p);vec2 f=fract(p);vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);return mix(mix(hash(i),hash(i+vec2(1,0)),u.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),u.x),u.y);}
float fbm(vec2 p){mat2 r=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));float v=0.0;float a=0.5;for(int i=0;i<6;i++){v+=a*noise(p);p=r*p*2.04+vec2(1.7,9.2);a*=0.5;}return v;}
// Drifting glowing battlefield embers riding upward on the smoke plume (freezes cleanly with atmosphere_time).
float ember_layer(vec2 uv,float t,float scale,float seed){
 vec2 p=uv*scale+vec2(sin(uv.y*2.8+t*0.6+seed)*0.45,-t*0.42);
 vec2 cell=floor(p);vec2 f=fract(p);
 float h1=hash(cell+seed*13.7);
 float h2=hash(cell+vec2(17.3,9.1)+seed*7.1);
 float h3=hash(cell+vec2(4.9,29.4)+seed*3.3);
 if(h1<0.935)return 0.0;
 vec2 ctr=vec2(0.22+0.56*h2,0.22+0.56*h3);
 vec2 offset=f-ctr;
 float d=length(vec2(offset.x-0.45*offset.y,offset.y*0.67));
 float pulse=0.62+0.38*sin(t*(4.5+h2*5.0)+h3*6.283);
 return (1.0-smoothstep(0.008,0.042+h2*0.035,d))*pulse;
}
void sky(){
 vec3 d=EYEDIR;
 float az=pc_atan2(d.x,d.z)+view_az-0.213;
 vec2 sp_uv=vec2(az*2.2,d.y*4.0);
 vec2 uv=sp_uv;
 float t=atmosphere_time;
 // Advection carries the entire smoke field upward and downwind. The explicit
 // lifecycle clock freezes this motion exactly under reduced motion or hidden menus.
 uv-=vec2(0.026,0.085)*t;
 // Soft, turbulent orthonormal smoke volumes with backlit golden-orange fire rims.
 vec2 warp=vec2(fbm(uv*1.2+t*0.008),fbm(uv*1.2+vec2(5.2,1.3)-t*0.006));
 float billow=fbm(uv*2.4+warp*2.2);
 float detail=fbm(uv*9.2+warp*2.6);
 float smoke=billow*0.67+detail*0.33;
 float lit=fbm(uv*1.4-warp*1.3+3.0);
 float flank=smoothstep(-0.2,0.12,d.x);
 float band=1.0-smoothstep(0.09,0.26,d.y);
 float heat=clamp(max(flank*(0.5+0.5*smoothstep(0.05,0.25,d.y)),band*0.92*smoothstep(-0.5,-0.05,d.x)),0.0,1.0);
 vec3 soot=vec3(0.053,0.049,0.072);
 vec3 pall=vec3(0.23,0.056,0.069);
 vec3 ember=vec3(0.69,0.088,0.041);
 vec3 flame=vec3(1.16,0.23,0.046);
 vec3 core=vec3(1.42,0.62,0.16);
 vec3 c=mix(soot,pall,smoothstep(0.28,0.60,smoke));
 c=mix(c,ember,smoothstep(0.35,0.72,lit)*smoothstep(0.28,0.70,smoke)*(0.22+0.78*heat));
 c=mix(c,flame,smoothstep(0.24,0.60,smoke)*heat);
 c=mix(c,core,smoothstep(0.52,0.82,lit)*smoothstep(0.46,0.78,smoke)*flank*flank);
 float pocket=fbm(uv*3.6+warp*2.6+11.0);
 c*=mix(mix(0.44,1.0,smoothstep(0.26,0.54,pocket)),1.0,heat*0.42);
 float rim=smoothstep(0.40,0.52,smoke)*(1.0-smoothstep(0.52,0.64,smoke));
 c+=mix(flame,core,0.45)*rim*0.26*heat;
 // A second, faster curling sheet of red smoke. Keep the hot opening behind
 // the crew, tapering to cooler soot at the top and behind the lettering.
 vec2 curl=uv*vec2(4.2,2.9)+warp*2.9+vec2(detail,-billow)*0.6;
 float vapour=fbm(curl+vec2(0.0,-0.043*t));
 float window_light=pc_gaussian((az+0.246)/0.172)*pc_gaussian((d.y-0.14)/0.128);
 float backlight=smoothstep(0.23,0.73,vapour*0.55+smoke*0.45);
 c*=mix(0.64,1.12,backlight);
 c+=window_light*(vec3(0.22,0.024,0.012)+vec3(0.48,0.15,0.034)*backlight);
 c+=vec3(0.22,0.082,0.031)*window_light*(1.0-smoothstep(0.0,0.094,abs(vapour-0.54)));
 float fold=smoothstep(0.30,0.69,vapour*0.67+detail*0.33);
 c*=mix(vec3(0.59,0.50,0.57),vec3(1.14,1.06,0.96),fold);
 float hot=max(c.r-0.76,0.0);
 c.r=min(c.r,0.76)+hot/(1.0+hot*4.2);
 c.g*=0.78+0.22*smoothstep(0.26,0.59,c.g);
 c+=vec3(0.28,0.13,0.044)*window_light*smoothstep(0.51,0.77,vapour);
 // Anchor the large smoke forms to the horizon. The smaller folds drift
 // independently of the sparks; bounded flow keeps the plate in frame.
 if(has_smoke){
  vec2 sky_uv=vec2(0.55-(az+0.213)*1.46,0.52-(d.y-0.155)*2.8);
  // Keep refraction confined to hot air behind the subjects and lettering.
  float shimmer=window_light*heat*(1.0-smoothstep(0.11,0.29,d.y));
  sky_uv.x+=0.0026*shimmer*sin(d.y*167.0-t*3.7+8.0*detail+warp.y*5.0);
  sky_uv+=vec2(0.024,0.036)*(warp-0.5)+vec2(0.013*sin(t*0.22+2.2*d.y),0.022*sin(t*0.27+az*3.1)+0.014*vapour);
  // A soft distant bank and a nearer, faster ribbon moving over it.
  vec2 radius=vec2(0.0012,0.0021)*(0.7+0.7*billow);
  vec3 bank=texture(smoke_plate,sky_uv).rgb*0.44;
  bank+=0.14*(texture(smoke_plate,sky_uv+radius).rgb+texture(smoke_plate,sky_uv-radius).rgb+
              texture(smoke_plate,sky_uv+vec2(radius.x,-radius.y)).rgb+texture(smoke_plate,sky_uv+vec2(-radius.x,radius.y)).rgb);
  float veil=smoothstep(0.35,0.8,vapour+0.12*(warp.x-0.5))*smoothstep(0.39,0.73,billow);
  float coal=0.5+0.3*sin(t*1.31)+0.2*sin(t*2.7);
  bank*=1.0-0.34*veil;
  bank+=vec3(0.28,0.057,0.014)*coal*veil*backlight;
  // Animate light through the ridges separately from their slow drift.
  bank*=0.83+0.26*fold+0.11*(billow-0.27);
  float mask=smoothstep(0.0,0.085,d.y)*smoothstep(0.0,0.065,sky_uv.x)*(1.0-smoothstep(0.94,1.0,sky_uv.x));
  c=mix(c,bank,0.92*mask);
  // The painted cover carries hot vermilion behind the crew and a
  // charcoal smoke bank to the right. Keep the drifting shapes visible.
  float soot_bank=smoothstep(0.27,0.61,sky_uv.x+0.12*(vapour-0.5));
  float opening=pc_gaussian((sky_uv.x-0.23)/0.26)*pc_gaussian((d.y-0.157)/0.144);
  c*=mix(vec3(1.0,0.91,0.88),vec3(0.085,0.095,0.14),soot_bank);
  c+=vec3(0.66,0.186,0.046)*opening*(0.56+0.44*backlight);
  c+=vec3(0.118,0.054,0.067)*soot_bank*(0.45+0.55*fold);
 }
 // Subtle airborne hot embers drifting up from the burning horizon (3 depth scales).
 float horizon_band=smoothstep(-0.02,0.08,d.y)*(1.0-smoothstep(0.22,0.58,d.y));
 float sparks=ember_layer(sp_uv,t,11.0,1.0)
             +ember_layer(sp_uv,t,19.0,2.7)*0.75
             +ember_layer(sp_uv+vec2(0.0,-t*0.18),t,31.0,5.3)*0.62;
 c+=vec3(1.78,0.83,0.26)*sparks*horizon_band*(0.63+0.52*heat);
 // Distant burning battlefield oil-smoke columns silhouetted against a molten horizon fireline.
 float col1_w=0.14+max(d.y,0.0)*0.42;
 float col1_sway=sin(d.y*8.5-t*0.24)*0.035;
 float col1=pc_gaussian((az-0.28+col1_sway)/col1_w)*smoothstep(-0.02,0.06,d.y)*(1.0-smoothstep(0.28,0.68,d.y));
 float col2_w=0.18+max(d.y,0.0)*0.50;
 float col2_sway=cos(d.y*7.0-t*0.19+1.7)*0.04;
 float col2=pc_gaussian((az+0.46+col2_sway)/col2_w)*smoothstep(-0.02,0.07,d.y)*(1.0-smoothstep(0.22,0.62,d.y));
 float plume_n=fbm(vec2(az*4.8-t*0.03,d.y*9.0-t*0.12));
 float dark_plume=clamp((col1*0.62+col2*0.48)*smoothstep(0.28,0.72,plume_n),0.0,0.68);
 c=mix(c,vec3(0.048,0.022,0.018),dark_plume*0.62);
 // Luminous fiery dust-haze & horizon fire-line glow hugging the burning battlefield.
 float low_haze=smoothstep(-0.06,0.02,d.y)*(1.0-smoothstep(0.02,0.16,d.y));
 float fireline=pc_gaussian((d.y-0.015)/0.045)*smoothstep(-0.35,0.38,d.x);
 float haze_wisp=0.72+0.28*fbm(vec2(az*3.5-t*0.03,d.y*8.0));
 c+=vec3(0.46,0.145,0.032)*low_haze*haze_wisp*(0.55+0.45*heat);
 c+=vec3(0.88,0.34,0.065)*fireline*(0.55+0.45*plume_n)*(1.0-dark_plume*0.45);
 c=mix(vec3(0.16,0.065,0.035),c,smoothstep(-0.1,0.06,d.y));
 COLOR=c;
}"""

const DIRT_SHADER := """shader_type spatial;
uniform sampler2D varnish : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool has_finish = false;
uniform vec2 view_xz;
varying vec3 world;
varying float local_z;
float hash(vec2 p){vec3 p3=fract(vec3(p.xyx)*0.1031);p3+=dot(p3,p3.yzx+33.33);return fract((p3.x+p3.y)*p3.z);}
float noise(vec2 p){vec2 i=floor(p);vec2 f=fract(p);vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);return mix(mix(hash(i),hash(i+vec2(1,0)),u.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),u.x),u.y);}
void vertex(){
 world=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
 local_z=VERTEX.z;
 float pressed=(1.0-smoothstep(0.35,0.95,abs(abs(world.x)-1.45)))*(1.0-smoothstep(3.3,4.1,abs(local_z)));
 VERTEX.y+=(noise(world.xz*3.0)-0.5)*mix(0.058,0.010,pressed);
}
void fragment(){
 vec2 p=world.xz;
 mat2 r1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
 mat2 r2=mat2(vec2(0.28,0.96),vec2(-0.96,0.28));
 float broad=noise(p*0.72+9.0)*0.65+noise((r1*p)*1.85+3.4)*0.35;
 float clod=noise(p*8.0)*0.48+noise((r1*p)*22.0)*0.32+noise((r2*p)*68.0)*0.20;
 // Keep detail near the tracks, letting the very near field fall soft.
 float focus=smoothstep(-8.4,-5.5,local_z);
 float grit=mix(0.5,noise((r1*p)*165.0),focus);
 clod=mix(broad,clod,0.49+0.51*focus);
 float wet=smoothstep(0.46,0.74,broad);
 // Shallow torn ridges, pressed track ruts, and glossy rainwater puddles inside ruts.
 float lane=1.0-smoothstep(0.24,0.40,abs(abs(p.x)-1.45));
 float behind=smoothstep(1.6,3.6,local_z);
 float tread=pow(0.5+0.5*sin(p.y*32.0+p.x*3.5),8.0)*lane*behind;
 float puddle=smoothstep(0.56,0.78,broad+lane*behind*0.18-clod*0.26);
 vec3 loam=vec3(0.088,0.060,0.040);
 vec3 dry=vec3(0.305,0.222,0.150);
 vec3 soil=mix(loam,dry,smoothstep(0.32,0.74,clod)*(1.0-0.55*wet));
 soil*=0.82+0.34*grit;
 // Wet mud puddles darken and mirror the blazing orange battlefield sky at grazing angles.
 soil=mix(soil,soil*0.54,puddle*0.78);
 // The chassis screens the firelight. This footprint follows the cover rig,
 // while soil detail stays in world space as the surface travels beneath it.
 float shade=(1.0-smoothstep(1.28,2.15,abs(world.x)))*(1.0-smoothstep(3.35,4.45,abs(local_z)));
 ALBEDO=soil*(1.0-0.38*tread)*(1.0-0.62*shade);
 float contact=lane*(1.0-smoothstep(3.0,3.8,abs(local_z)));
 float relief=clod;
 float sheen=0.0;
 if(has_finish){
  vec2 tile=1.0-abs(2.0*fract(p*vec2(0.105,0.21)+0.18)-1.0);
  vec3 clay=texture(varnish,vec2(0.015,0.515)+tile*vec2(0.97,0.47)).rgb;
  relief=clod*0.42+clay.r*1.55;
  ALBEDO=mix(ALBEDO,clay*0.83*(1.0-0.89*shade),0.76);
  // Break each reflection across wet facets along the camera-to-lamp ray.
  float path=clamp((-local_z-3.93)/(-view_xz.y-3.93),0.0,0.96);
  float offset=abs((p.x-view_xz.x*path)/(1.0-path)-0.035)-0.90;
  offset+=0.23*(clod-0.5);
  float width=0.092+0.15*wet;
  float streak=exp(-offset*offset/(width*width));
  sheen=streak*smoothstep(0.10,0.35,path)*smoothstep(0.57,0.81,relief+0.23*grit);
 }
 vec2 slope=vec2(dFdx(relief),dFdy(relief));
 NORMAL=normalize(NORMAL+vec3(-slope.x,-slope.y,0.0)*mix(0.82,0.10,puddle));
 float fres=pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),2.6);
 float fire_bias=smoothstep(-4.0,5.0,world.x)*0.55+0.45;
 EMISSION=vec3(0.48,0.176,0.055)*puddle*(0.28+0.72*fres)*fire_bias*(1.0-0.92*shade);
 ROUGHNESS=mix(mix(0.95,0.48,wet)*(1.0-0.08*grit),0.11,puddle);
 ALBEDO*=1.0-0.59*contact;
 SPECULAR=mix(0.22+0.22*wet,0.86,puddle)*(1.0-0.84*contact);
 if(has_finish){
  EMISSION+=vec3(1.65,0.76,0.20)*sheen+vec3(0.18,0.052,0.01)*wet*relief*(1.0-shade);
  ROUGHNESS=mix(ROUGHNESS,0.24,sheen);
  float skirt=(1.0-smoothstep(0.24,0.60,abs(abs(p.x)-1.45)))*(1.0-smoothstep(2.91,3.84,abs(local_z)));
  AO=1.0-0.74*skirt;
  EMISSION*=1.0-0.87*skirt;
  ALBEDO*=1.0-0.25*skirt;
 }
}"""

# Recycle whole clods behind the tank; the wrap stays outside the camera view.
const EARTH_MOTION_SHADER := """shader_type spatial;
uniform float travel_distance = 0.0;
uniform vec4 soil : source_color = vec4(0.475,0.38,0.278,1.0);
void vertex(){
 float local_z=MODEL_MATRIX[3].z+travel_distance;
 float shift=mod(local_z+travel_distance+12.0,20.0)-12.0-local_z;
 VERTEX+=inverse(mat3(MODEL_MATRIX))*vec3(0.0,0.0,shift);
}
void fragment(){
 // Low wet facets catch the light between ridges of crumbled earth.
 float facet=clamp(dot(NORMAL,VIEW),0.0,1.0);
 ALBEDO=soil.rgb*COLOR.rgb;
 ROUGHNESS=mix(0.37,0.86,facet);
 SPECULAR=0.42;
 EMISSION=vec3(0.28,0.18,0.13)*pow(1.0-facet,3.2);
}
"""

func _ready() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	_sky_material = ShaderMaterial.new()
	var sky_shader := Shader.new()
	sky_shader.code = SKY_SHADER
	_sky_material.shader = sky_shader
	_sky_material.set_shader_parameter("view_az",PI-CAMERA_ROT.y)
	_finish = _load_finish()
	if not _finish.is_empty():
		_sky_material.set_shader_parameter("smoke_plate",_finish.sky)
		_sky_material.set_shader_parameter("has_smoke",true)
	sky.sky_material = _sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("829aba")
	environment.ambient_light_energy = 0.47
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	environment.tonemap_exposure = 1.0
	environment.glow_enabled = true
	environment.glow_intensity = 1.1
	environment.glow_bloom = 0.0
	environment.glow_hdr_threshold = 1.0
	# Low key light from the cover's left, over the photographer's shoulder: it rakes across
	# the turret slab and fender faces and leaves the glacis, roof and turret front dark.
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-29,132,0)
	key.light_color = Color("ffeae1")
	key.light_energy = 1.05
	key.light_specular = 0.36
	key.shadow_enabled = true
	key.shadow_opacity = 0.81
	key.shadow_blur = 1.8
	key.shadow_normal_bias = 1.45
	key.directional_shadow_max_distance = 35
	add_child(key)
	# Firelight from behind the tank on the cover's right rims the gun, turret and dust.
	var rim := DirectionalLight3D.new()
	_rim = rim
	rim.rotation_degrees = Vector3(-19,-30,0)
	rim.light_color = Color("ff9457")
	rim.light_specular = 0.054
	rim.light_energy = 1.88
	rim.shadow_enabled = false
	# The rim catches the tank, crew and dust, not the churned ground at the camera's feet.
	rim.light_cull_mask = 1
	add_child(rim)
	# A restrained cool bounce keeps the gun and shaded armour dimensional.
	var bounce := DirectionalLight3D.new()
	bounce.rotation_degrees = Vector3(-22,-123,0)
	bounce.light_color = Color("a2c7ff")
	bounce.light_energy = 0.52
	bounce.light_specular = 0.72
	bounce.light_cull_mask = 1
	add_child(bounce)
	_fire = OmniLight3D.new()
	_fire.position = Vector3(4.5,3.3,3.0)
	_fire.light_color = Color("ff6c27")
	_fire.light_energy = 3.0
	_fire.omni_range = 11.0
	_fire.omni_attenuation = 1.5
	add_child(_fire)
	_ground()
	_lamp_glow()
	_dust()
	_rising_smoke()
	_mud_spray()
	_debris()
	_grains()
	_firelight()
	# Fixed seeds: the title opens on the same arrangement of dust and earth every time.
	for i in range(_particles.size()):
		_particles[i].use_fixed_seed = true
		_particles[i].seed = 1988+i*7919

# Layered halogen headlight bloom, hot tungsten core, horizontal dust flare & practical beams.
func _lamp_glow() -> void:
	_lamp_mount = Node3D.new()
	_lamp_mount.position.y = RIDE_HEIGHT
	add_child(_lamp_mount)
	var glow := GradientTexture2D.new()
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5,0.5)
	glow.fill_to = Vector2(1.0,0.5)
	glow.gradient = Gradient.new()
	glow.gradient.colors = PackedColorArray([Color(1.0,0.96,0.82,1.0),Color(1.0,0.72,0.28,0.62),Color(1.0,0.42,0.08,0.18),Color(1.0,0.30,0.04,0.0)])
	glow.gradient.offsets = PackedFloat32Array([0.0,0.16,0.46,1.0])
	var halo := StandardMaterial3D.new()
	halo.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	halo.albedo_texture = glow
	halo.no_depth_test = false
	var quad := QuadMesh.new()
	quad.size = Vector2(0.385,0.385)
	quad.material = halo
	# Subtle horizontal anamorphic headlight streak slicing through airborne battlefield dust.
	var streak_mat := halo.duplicate() as StandardMaterial3D
	streak_mat.albedo_color = Color(1.0,0.68,0.32,0.32)
	var streak_quad := QuadMesh.new()
	streak_quad.size = Vector2(1.52,0.083)
	streak_quad.material = streak_mat
	# Volumetric 3D halogen dust-beam cone (Fresnel-faded so no polygon edge ever reads).
	_beam_material = ShaderMaterial.new()
	var beam_shader := Shader.new()
	beam_shader.code = BEAM_SHADER
	_beam_material.shader = beam_shader
	var cone := CylinderMesh.new()
	cone.top_radius = 0.09
	cone.bottom_radius = 0.92
	cone.height = 4.2
	cone.radial_segments = 24
	cone.rings = 4
	cone.cap_top = false
	cone.cap_bottom = false
	cone.material = _beam_material
	for side in [-1.0,1.0]:
		var lamp := MeshInstance3D.new()
		lamp.mesh = quad
		lamp.position = Vector3(0.865*side+(0.07 if side > 0.0 else 0.0),1.26,-3.93)
		_lamp_mount.add_child(lamp)
		var streak := MeshInstance3D.new()
		streak.mesh = streak_quad
		streak.position = lamp.position+Vector3(0,0,-0.02)
		_lamp_mount.add_child(streak)
		var beam := MeshInstance3D.new()
		beam.mesh = cone
		beam.rotation_degrees = Vector3(82.0,0.0,0.0)
		beam.position = lamp.position+Vector3(0.0,-0.32,-2.08)
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_lamp_mount.add_child(beam)
		# Practical halogen beams illuminate the foreground mud, clods, and dust plumes.
		var light := SpotLight3D.new()
		light.position = lamp.position+Vector3(0,-0.025,-0.12)
		light.rotation_degrees.x = -14.0
		light.light_color = Color("ffac51")
		light.light_energy = 1.55
		light.spot_range = 7.0
		light.spot_angle = 40.0
		light.spot_angle_attenuation = 1.4
		light.spot_attenuation = 1.3
		_lamp_mount.add_child(light)
	# Restrained warm mud-bounce fill reveals lower glacis armor, tow hooks & track sprockets.
	var glacis_bounce := OmniLight3D.new()
	glacis_bounce.position = Vector3(0.05,0.48,-4.55)
	glacis_bounce.light_color = Color("ff9e4a")
	glacis_bounce.light_energy = 0.48
	glacis_bounce.omni_range = 3.4
	glacis_bounce.omni_attenuation = 1.8
	glacis_bounce.light_cull_mask = 1
	_lamp_mount.add_child(glacis_bounce)

func set_active(active: bool) -> void:
	if not active and is_instance_valid(_dressed):
		_dressed.set_cover_finish({})
		_dressed = null
	visible = active
	for particles in _particles:
		particles.emitting = active
		particles.speed_scale = 1.0 if active and _motion_enabled else 0.0

func _firelight() -> void:
	var glow := 0.3*sin(atmosphere_time*1.31)+0.2*sin(atmosphere_time*2.7)+0.14*sin(atmosphere_time*0.57)
	_rim.light_energy = 1.88+0.49*glow
	_fire.light_energy = 3.0+0.65*glow+0.07*sin(atmosphere_time*5.7)

func advance(delta: float, motion_enabled := true) -> void:
	if _motion_enabled != motion_enabled:
		_motion_enabled = motion_enabled
		for particles in _particles:
			particles.speed_scale = 1.0 if visible and motion_enabled else 0.0
	if not visible or not motion_enabled:
		return
	atmosphere_time += delta
	motion_time += delta
	travel_distance = motion_time*TRAVEL_SPEED
	position.z = -travel_distance
	_earth_material.set_shader_parameter("travel_distance",travel_distance)
	_sky_material.set_shader_parameter("atmosphere_time",atmosphere_time)
	if _beam_material != null:
		_beam_material.set_shader_parameter("atmosphere_time",atmosphere_time)
	_firelight()
	for i in _particles.size():
		var particles := _particles[i]
		if String(particles.name).begins_with("RisingSmoke"):
			particles.direction = Vector3(0.32+0.065*sin(motion_time*0.45+i),0.94,0.16+0.06*cos(motion_time*0.38+i))
		elif String(particles.name).begins_with("Clods"):
			var burst := smoothstep(0.12,0.95,absf(sin(motion_time*2.35+0.51*i)*sin(motion_time*0.89)))
			particles.initial_velocity_max = 3.25+burst*1.35

func pose(vehicle: Node3D, camera: Camera3D, size: Vector2) -> void:
	var t := motion_time
	# The hull rises first, then settles as the rear crosses the same rut.
	# Sampling the motion clock avoids spring drift on pause or slow frames.
	var jolt: float = vehicle.road_impulse(t)
	var recovery: float = vehicle.road_impulse(t-0.38)
	var bank: float = vehicle.road_bank(t)
	var trail: float = vehicle.road_bank(t-0.24)
	if visible and _motion_enabled:
		var wake := absf(0.55*jolt+0.45*recovery)
		for puff in _track_dust:
			var side := signf(puff.position.x)
			var churn := clampf(wake+0.56*maxf(0.0,side*trail),0.0,1.0)
			puff.initial_velocity_max = 0.29+0.83*churn
			puff.direction = Vector3(side*(0.46+0.22*churn),0.17+0.63*churn,0.71)
	var heave := 0.008*sin(t*2.4)+0.003*sin(t*4.1)+0.021*jolt+0.012*recovery
	vehicle.position = Vector3(0.012*sin(t*0.43),RIDE_HEIGHT+heave,-travel_distance)
	vehicle.rotation = Vector3(0.003*sin(t*1.7)+0.014*(jolt-recovery),
		0.004*sin(t*0.37),0.003*sin(t*2.1)+0.017*bank+0.006*trail)
	# Hold the slight three-quarter turn as the body sways. Keep the whole
	# upper silhouette together, leaving both faces clear in the title frame.
	vehicle.update_pose(COVER_TURN-vehicle.rotation.y,0.0,ELEVATION)
	# Only the sprung body pitches and rolls. Keep the lower runs on the soil.
	var level := Basis(Vector3.UP,vehicle.rotation.y)
	var ground := Transform3D(vehicle.basis.inverse(),Vector3.ZERO)*Transform3D(level,Vector3.DOWN*heave)
	vehicle.update_cover_motion(t,travel_distance,ground)
	if visible and _dressed != vehicle and not _finish.is_empty():
		if is_instance_valid(_dressed): _dressed.set_cover_finish({})
		vehicle.set_cover_finish(_finish)
		_dressed = vehicle
	# A small optical push holds the crew in focus. No camera orbit, and
	# no motion when the cover clock is stopped.
	var push := 0.010*(1.0-cos(t*0.31))+0.0016*sin(t*0.63)-0.00085*recovery
	frame(camera,size,push)
	# Follow translation only, preserving the authored forward view and horizon.
	# Working if camera minus body stays CAMERA_POS, with no orbit or turret chase.
	camera.position += vehicle.position
	_lamp_mount.transform = Transform3D(vehicle.basis,vehicle.position-position)

func _ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(100,100)
	plane.subdivide_width = 150
	plane.subdivide_depth = 150
	var dirt := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = DIRT_SHADER
	dirt.shader = shader
	dirt.set_shader_parameter("view_xz",Vector2(CAMERA_POS.x,CAMERA_POS.z))
	if not _finish.is_empty():
		dirt.set_shader_parameter("varnish",_finish.surface)
		dirt.set_shader_parameter("has_finish",true)
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.material_override = dirt
	ground.position = Vector3(0,0.03,0)
	ground.layers = GROUND_LAYER
	add_child(ground)
	# Churned clods: big lumps across the visible foreground (the frame's lower edge meets
	# the ground about 5 m from the camera), smaller crumbs out to and around the tracks.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	var clod := SphereMesh.new()
	clod.radius = 0.1
	clod.height = 0.16
	clod.radial_segments = 6
	clod.rings = 3
	_earth_material = ShaderMaterial.new()
	var earth_shader := Shader.new()
	earth_shader.code = EARTH_MOTION_SHADER
	_earth_material.shader = earth_shader
	_earth_material.set_shader_parameter("soil",Color("796147"))
	# [count, lateral range, size range]. Both bands wrap across the same depth.
	var fields := [[2600,Vector2(-1.5,4.8),Vector2(0.18,0.57)],
		[1600,Vector2(-6.0,10.0),Vector2(0.18,0.65)]]
	for field in fields:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = clod
		mm.instance_count = field[0]
		for i in range(mm.instance_count):
			var p := Vector3(rng.randf_range(field[1].x,field[1].y),0.0,rng.randf_range(-12.0,8.0))
			var s := rng.randf_range(field[2].x,field[2].y)*(1.63 if rng.randf() < 0.10 else 1.0)
			var tilt := Basis(Vector3(rng.randf_range(-1,1),0,rng.randf_range(-1,1)).normalized(),rng.randf_range(0.0,0.6))
			var basis := tilt*Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3(s*rng.randf_range(0.7,1.3),s*rng.randf_range(0.4,0.75),s))
			mm.set_instance_transform(i,Transform3D(basis,p+Vector3(0,0.026,0)))
			# Wet dark loam, with every few crumbs dry and dusty.
			var dry := rng.randf() < 0.12
			mm.set_instance_color(i,Color(0.85,0.68,0.52) if dry else Color(0.28,0.24,0.22).lerp(Color(0.5,0.43,0.37),rng.randf()))
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		mm.custom_aabb = AABB(Vector3(-6.5,-0.3,-12.5),Vector3(17.0,1.5,21.0))
		node.material_override = _earth_material
		node.layers = GROUND_LAYER
		add_child(node)

# Billowing cloud sprite: fractal noise under a soft round falloff, so overlapping puffs
# read as lumpy dust rather than smooth fog.
func _cloud_texture() -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 88
	noise.frequency = 0.045
	noise.fractal_octaves = 5
	var grit := FastNoiseLite.new()
	grit.seed = 7
	grit.frequency = 0.45
	var size := 128
	var image := Image.create(size,size,false,Image.FORMAT_RGBA8)
	for y in range(size):
		for x in range(size):
			var d := Vector2(x-size*0.5+0.5,y-size*0.5+0.5).length()/(size*0.5)
			var falloff := clampf(1.0-d,0.0,1.0)
			var n := noise.get_noise_2d(x,y)*0.5+0.5
			# Fine grit through each puff, as the cover's dust is full of sand and crumbs.
			var grain := grit.get_noise_2d(x,y)*0.5+0.5
			var a := smoothstep(0.28,0.69,n+0.32*(grain-0.5))*pow(falloff,1.19)
			# Brighter, sunlit tops on each lump; darker undersides.
			var shade := (0.77+0.46*n-0.15*float(y)/size)*(0.86+0.28*grain)
			image.set_pixel(x,y,Color(shade,shade,shade,a))
	return ImageTexture.create_from_image(image)

func _dust() -> void:
	# Plumes thrown off the tracks, as on the cover: bright and fire-lit off the right flank,
	# dark brown under the nose, an orange haze behind the far side reaching turret height.
	puff_material = StandardMaterial3D.new()
	puff_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	puff_material.vertex_color_use_as_albedo = true
	puff_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff_material.albedo_texture = _cloud_texture()
	# [centre, extents, amount, lifetime, size, colour]
	var plumes := [
		[Vector3(2.26,0.48,-3.26),Vector3(0.48,0.42,0.94),100,2.6,1.22,Color(0.84,0.55,0.37,0.57)],
		[Vector3(1.9,0.2,-1.0),Vector3(0.3,0.15,2.4),80,2.6,1.1,Color(0.28,0.18,0.12,0.75)],
		[Vector3(-1.9,0.2,-1.5),Vector3(0.3,0.15,2.2),70,2.6,1.1,Color(0.26,0.17,0.11,0.75)],
		[Vector3(-3.0,1.75,-1.2),Vector3(0.6,0.45,0.9),50,4.0,2.6,Color(0.38,0.14,0.08,0.65)],
		[Vector3(-2.3,1.62,-2.2),Vector3(0.35,0.2,0.3),70,3.0,1.4,Color(0.45,0.25,0.15,0.8)],
		# Fire-lit dust rising across the far cheek, right of the gun root.
		[Vector3(-1.49,1.83,-3.05),Vector3(0.15,0.15,0.15),40,3.0,0.94,Color(0.79,0.48,0.31,0.47)],
		[Vector3(3.4,0.45,0.25),Vector3(0.9,0.35,2.7),126,3.6,1.9,Color(0.66,0.43,0.29,0.66)],
		# Fire-lit dust billowing high behind the rear of the tank, left of the bustle.
		[Vector3(2.8,2.2,3.6),Vector3(0.4,0.35,0.7),70,4.0,2.2,Color(1.0,0.56,0.26,0.6)],
		# Dark, shadowed dust rolling along the right flank under the turret overhang.
		[Vector3(2.4,1.3,1.4),Vector3(0.35,0.2,1.6),130,3.6,1.5,Color(0.24,0.15,0.1,0.9)],
		[Vector3(2.75,0.28,-4.31),Vector3(0.65,0.17,0.67),74,2.8,0.93,Color(0.84,0.56,0.38,0.56)],
		# Break up the daylight under the nose without hiding the leading pads.
		[Vector3(0.0,0.14,-3.44),Vector3(1.46,0.09,0.38),108,2.6,1.13,Color(0.185,0.106,0.066,0.9)],
		[Vector3(0.0,0.135,-4.52),Vector3(2.1,0.06,0.3),88,2.2,0.96,Color(0.45,0.27,0.18,0.74)],
		[Vector3(-0.5,0.04,-5.9),Vector3(1.4,0.02,0.4),200,3.0,0.29,Color(0.83,0.50,0.28,0.35)],
		[Vector3(0.6,0.105,-5.14),Vector3(2.4,0.065,0.42),160,2.4,0.47,Color(0.94,0.64,0.42,0.68)],
		[Vector3(-1.96,0.38,-4.14),Vector3(0.35,0.2,0.4),90,2.4,1.33,Color(0.69,0.44,0.32,0.83)],
		[Vector3(-3.0,0.3,-3.0),Vector3(0.5,0.25,1.0),70,3.0,1.2,Color(0.8,0.5,0.32,0.7)],
		[Vector3(-3.6,1.0,0.0),Vector3(1.0,0.9,2.6),60,4.0,2.6,Color(0.3,0.12,0.07,0.4)],
		[Vector3(1.0,0.05,-5.6),Vector3(3.6,0.045,0.46),160,2.6,0.38,Color(0.75,0.5,0.33,0.6)]]
	# Dense earth peels away from each leading track. The lighter
	# outer fans carry the backlight; these stay in the hull shadow.
	for side in [-1.0,1.0]:
		plumes.append([Vector3(side*1.49,0.25,-4.21),Vector3(0.33,0.18,0.32),
			78,1.65,0.77,Color(0.23,0.132,0.099,0.93)])
	# Tight knots at contact open into a wide, thinning wake.
	var billow := Curve.new()
	billow.add_point(Vector2(0.0,0.42))
	billow.add_point(Vector2(0.37,0.90))
	billow.add_point(Vector2(1.0,1.0))
	for spec in plumes:
		var dust := CPUParticles3D.new()
		var puff := QuadMesh.new()
		puff.size = Vector2(spec[4],spec[4])
		puff.material = puff_material
		dust.mesh = puff
		# Large overlapping cards dominate transparent fill. Keep the small
		# ground spray dense and carry the broad billows with fewer layers.
		var broad: bool = spec[4] >= 1.5
		dust.amount = maxi(16,int(spec[2]*(0.49 if broad else 0.65)))
		dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dust.lifetime = spec[3]
		dust.preprocess = spec[3]
		dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		dust.emission_box_extents = spec[1]
		dust.position = spec[0]
		# Low plumes roll along the ground; only the tall ones billow upward.
		var low: bool = spec[0].y < 0.5 or spec[1].y < 0.25
		# The contact layer travels with the scrolling ground patch. Keep
		# detached smoke and airborne debris free to trail behind it.
		dust.local_coords = dust.position.y < 0.5
		if low and absf(dust.position.x)>1.0 and dust.position.y<0.5:
			_track_dust.append(dust)
		dust.direction = Vector3(0.6,0.08,-0.3) if low else Vector3(0.3,1.0,0.6)
		dust.spread = 45.0
		dust.gravity = Vector3(0,0.0 if low else -0.2,0)
		dust.initial_velocity_min = 0.05 if low else 0.3
		dust.initial_velocity_max = 0.2 if low else 0.8
		dust.angle_min = -180.0
		dust.angle_max = 180.0
		dust.angular_velocity_min = -12.0
		dust.angular_velocity_max = 12.0
		dust.scale_amount_min = 0.7
		dust.scale_amount_max = 1.7
		if dust.local_coords:
			dust.scale_amount_curve = billow
		var colour: Color = spec[5]
		if broad: colour.a = 1.0-pow(1.0-colour.a,1.25)
		var ramp := Gradient.new()
		ramp.colors = PackedColorArray([Color(colour,0.0),Color(colour,colour.a),Color(colour.darkened(0.35),0.0)])
		ramp.offsets = PackedFloat32Array([0.0,0.15,1.0])
		dust.color_ramp = ramp
		# Per-puff variation between shadowed and fire-lit dust.
		var tint := Gradient.new()
		tint.colors = PackedColorArray([Color(0.7,0.66,0.62),Color(1.15,1.08,1.0)])
		dust.color_initial_ramp = tint
		add_child(dust)
		_particles.append(dust)

# Low-density practical smoke climbs from behind the flanks and drifts downwind.
# It shares the dust texture and explicit particle lifecycle, never a shader TIME clock.
func _rising_smoke() -> void:
	for side in [-1.0,1.0]:
		var smoke := CPUParticles3D.new()
		smoke.name = "RisingSmokeLeft" if side < 0.0 else "RisingSmokeRight"
		var puff := QuadMesh.new()
		puff.size = Vector2(1.65,1.65)
		puff.material = puff_material
		smoke.mesh = puff
		smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		smoke.amount = 56
		smoke.lifetime = 6.0
		smoke.preprocess = 6.0
		smoke.position = Vector3(side*2.8,0.65,2.6)
		smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		smoke.emission_box_extents = Vector3(0.45,0.2,0.65)
		smoke.direction = Vector3(0.42,1.0,0.12)
		smoke.spread = 16.0
		smoke.gravity = Vector3(0.025,0.035,0.0)
		smoke.initial_velocity_min = 0.55
		smoke.initial_velocity_max = 0.9
		smoke.angle_min = -180.0
		smoke.angle_max = 180.0
		smoke.angular_velocity_min = -10.0 if side<0 else -3.0
		smoke.angular_velocity_max = 3.0 if side<0 else 10.0
		smoke.scale_amount_min = 0.75
		smoke.scale_amount_max = 1.15
		var growth := Curve.new()
		growth.max_value = 2.0
		growth.add_point(Vector2(0.0,0.52))
		growth.add_point(Vector2(1.0,1.65))
		smoke.scale_amount_curve = growth
		var colour := Color(0.24,0.14,0.105,0.34) if side < 0.0 else Color(0.48,0.26,0.15,0.32)
		var ramp := Gradient.new()
		ramp.colors = PackedColorArray([Color(colour,0.0),colour,Color(colour.lightened(0.1),0.0)])
		ramp.offsets = PackedFloat32Array([0.0,0.22,1.0])
		smoke.color_ramp = ramp
		add_child(smoke)
		_particles.append(smoke)

func _grains() -> void:
	# Countless sand grains hanging in the dust: most dark, some glinting in the firelight, as
	# the cover's dust is peppered with tiny orange sparks of sand.
	var grain := QuadMesh.new()
	grain.size = Vector2(0.009,0.012)
	var fleck := GradientTexture2D.new()
	fleck.width = 32
	fleck.height = 32
	fleck.fill = GradientTexture2D.FILL_RADIAL
	fleck.fill_from = Vector2(0.5,0.5)
	fleck.fill_to = Vector2(1.0,0.5)
	fleck.gradient = Gradient.new()
	fleck.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0.78),Color(1,1,1,0)])
	fleck.gradient.offsets = PackedFloat32Array([0,0.41,1])
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	lit.vertex_color_use_as_albedo = true
	lit.albedo_texture = fleck
	lit.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	grain.material = lit
	# Draw the near spray after the translucent fans. Its emitter sits
	# inside the bank, but the leading grains fly clear of the dust.
	var spray := grain.duplicate() as QuadMesh
	var silt := lit.duplicate() as StandardMaterial3D
	silt.render_priority = 1
	spray.material = silt
	var scatter := Gradient.new()
	scatter.colors = PackedColorArray([Color("211610"),Color("643921"),Color("e39855")])
	scatter.offsets = PackedFloat32Array([0.0,0.78,1.0])
	# [centre, extents, amount, tint or null for foreground spray]
	var clouds := [
		[Vector3(2.4,0.35,-3.2),Vector3(0.7,0.35,1.0),500,Color(1.0,0.55,0.2)],
		[Vector3(-2.4,0.35,-3.4),Vector3(0.7,0.35,1.0),400,Color(1.0,0.55,0.2)],
		[Vector3(2.8,0.6,-0.5),Vector3(0.7,0.6,3.0),500,Color(1.0,0.6,0.25)],
		[Vector3(0.25,0.14,-5.22),Vector3(2.9,0.13,0.58),800,null],
		[Vector3(1.54,0.21,-4.18),Vector3(0.39,0.19,0.35),400,null],
		[Vector3(-1.54,0.21,-4.18),Vector3(0.39,0.19,0.35),400,null]]
	for spec in clouds:
		var grains := CPUParticles3D.new()
		var near_spray: bool = spec[3] == null
		grains.mesh = spray if near_spray else grain
		grains.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		grains.amount = int(spec[2]*0.49)
		grains.lifetime = 2.0
		grains.preprocess = 2.0
		grains.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		grains.emission_box_extents = spec[1]
		grains.position = spec[0]
		grains.direction = Vector3(0.2,0.6,-0.4)
		grains.spread = 60.0
		grains.gravity = Vector3(0,-1.5,0)
		grains.initial_velocity_min = 0.2
		grains.initial_velocity_max = 1.2
		grains.scale_amount_min = 0.5
		grains.scale_amount_max = 2.1
		grains.color = Color.WHITE if near_spray else spec[3]
		if near_spray:
			grains.color_initial_ramp = scatter
			grains.direction = Vector3(0.37*signf(grains.position.x),0.72,-0.87)
			grains.gravity = Vector3(0,-3.8,0)
			grains.initial_velocity_max = 2.25
			grains.scale_amount_max = 3.65
			grains.lifetime = 1.06
			grains.preprocess = grains.lifetime
		add_child(grains)
		_particles.append(grains)
	# Light ash drifts across the backlight, above the heavier sand.
	var ash := CPUParticles3D.new()
	ash.mesh = grain
	ash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ash.amount = 68
	ash.lifetime = 5.0
	ash.preprocess = 5.0
	ash.position = Vector3(0,3.95,1.8)
	ash.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	ash.emission_box_extents = Vector3(4.2,1.15,1.4)
	ash.direction = Vector3(0.8,-0.3,0.1)
	ash.gravity = Vector3(0.04,-0.14,0)
	ash.initial_velocity_min = 0.16
	ash.initial_velocity_max = 0.54
	ash.angular_velocity_min = -96
	ash.angular_velocity_max = 113
	ash.scale_amount_min = 0.65
	ash.scale_amount_max = 1.85
	ash.color = Color(0.82,0.64,0.48,0.54)
	add_child(ash)
	_particles.append(ash)

func _mud_spray() -> void:
	# Wet earth sprayed off the front of each track as clumpy dark mist, as on the cover.
	# [centre, extents, direction]
	var sprays := [
		[Vector3(1.45,0.25,-3.95),Vector3(0.35,0.15,0.15),Vector3(0.35,0.35,-1.0)],
		[Vector3(-1.45,0.25,-3.95),Vector3(0.35,0.15,0.15),Vector3(-0.35,0.35,-1.0)],
		[Vector3(2.0,0.3,-2.6),Vector3(0.15,0.25,1.0),Vector3(1.0,0.6,-0.4)]]
	for spec in sprays:
		var spray := CPUParticles3D.new()
		var clump := QuadMesh.new()
		clump.size = Vector2(0.29,0.29)
		clump.material = puff_material
		spray.mesh = clump
		spray.amount = 63
		spray.lifetime = 1.0
		spray.preprocess = 1.0
		spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		spray.emission_box_extents = spec[1]
		spray.position = spec[0]
		spray.direction = spec[2]
		spray.spread = 38.0
		spray.gravity = Vector3(0,-4.0,0)
		spray.initial_velocity_min = 1.0
		spray.initial_velocity_max = 3.3
		spray.angle_min = -180.0
		spray.angle_max = 180.0
		spray.scale_amount_min = 0.5
		spray.scale_amount_max = 1.6
		var ramp := Gradient.new()
		ramp.colors = PackedColorArray([Color(0.16,0.1,0.07,0.0),Color(0.24,0.13,0.075,0.82),Color(0.54,0.29,0.13,0.0)])
		ramp.offsets = PackedFloat32Array([0.0,0.12,1.0])
		spray.color_ramp = ramp
		add_child(spray)
		_particles.append(spray)

func _debris() -> void:
	# Earth flung up by the tracks: small dark clods arcing out and falling back.
	var chunk := SphereMesh.new()
	chunk.radius = 0.014
	chunk.height = 0.019
	# Coarse, angular clumps rather than smooth beads.
	chunk.radial_segments = 4
	chunk.rings = 1
	var earth := StandardMaterial3D.new()
	earth.albedo_color = Color("372015")
	earth.roughness = 0.48
	chunk.material = earth
	# [centre, extents, direction]: along each track run, and ahead of each idler where the
	# tracks throw earth toward the camera.
	var throws := [
		[Vector3(1.6,0.3,0.4),Vector3(0.3,0.2,2.8),Vector3(0.6,1.0,0.7)],
		[Vector3(-1.6,0.3,0.4),Vector3(0.3,0.2,2.8),Vector3(-0.6,1.0,0.7)],
		[Vector3(1.5,0.36,-4.02),Vector3(0.35,0.2,0.24),Vector3(0.52,1.0,-0.8)],
		[Vector3(-1.5,0.36,-4.02),Vector3(0.35,0.2,0.24),Vector3(-0.52,1.0,-0.8)],
		[Vector3(0.0,0.15,-4.2),Vector3(2.2,0.1,0.3),Vector3(0.0,0.7,-1.0)],
		[Vector3(2.8,0.2,-2.5),Vector3(0.5,0.15,1.5),Vector3(0.8,0.8,-0.4)]]
	for spec in throws:
		var debris := CPUParticles3D.new()
		debris.name = "Clods%d" % _particles.size()
		debris.mesh = chunk
		debris.amount = 260
		debris.lifetime = 1.4
		debris.preprocess = 1.4
		debris.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		debris.emission_box_extents = spec[1]
		debris.position = spec[0]
		debris.direction = spec[2]
		debris.spread = 41.0
		debris.gravity = Vector3(0,-9.8,0)
		debris.initial_velocity_min = 1.5
		debris.initial_velocity_max = 3.8
		debris.angular_velocity_min = -400.0
		debris.angular_velocity_max = 400.0
		debris.scale_amount_min = 0.25
		debris.scale_amount_max = 1.88
		add_child(debris)
		_particles.append(debris)
