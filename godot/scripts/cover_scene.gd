extends Node3D
## Title-screen set dressed after the restored box cover: a backlit tank charging through
## churned earth under a burning, smoke-filled sky. Presentation only; hidden in play.

# Match the 1039-wide restored cover at rest. The two lamps establish
# the width and roll of the hull; the crew and the end of the diagonal
# constrain perspective. A longer lens keeps the two tracks in proportion.
const CAMERA_POS := Vector3(2.33,1.567,-17.194)
const CAMERA_ROT := Vector3(0.088,2.982,-0.076)
const FOCAL := 2954.0
const FRAME := Vector2(1039.0,880.0)
const AXIS := Vector2(535.8,214.1)
const RIDE_HEIGHT := 0.038
const ELEVATION := 0.29
# Lower the root of the long diagonal into the stepped brow, keeping
# the tip just inside the frame. Local to the cover, never the range.
const DIAGONAL_OFFSET := Vector3(-0.012,-0.218,-0.073)
const COVER_TURN := deg_to_rad(18.74)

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
const STEEL_LAYER := 4 # the tank, as vehicle.gd sets it
var _track_dust: Array[CPUParticles3D] = []
var _stones: Array[CPUParticles3D] = []

var environment: Environment
var _particles: Array[CPUParticles3D] = []
var puff_material: StandardMaterial3D

# The clock is explicit so reduced motion freezes the sky and practical firelight too.
var atmosphere_time := 14.0
var _motion_enabled := true
var _sky_material: ShaderMaterial
var _fire: OmniLight3D
var _steel_fire: OmniLight3D
var _rim: DirectionalLight3D
var motion_time := 0.0
var travel_distance := 0.0
const TRAVEL_SPEED := 0.85
var _earth_material: ShaderMaterial
var _dirt_material: ShaderMaterial
var _beam_material: ShaderMaterial
var _lamp_mount: Node3D
const FINISH := "res://assets/cover_finish_v1.json"
const FINISH_SHA := "b2b289c8ea6172f8b15eb72399ff7cb5bbe86a110092a6765a8fada50cd307f5"
var _finish: Dictionary = {}
var _dressed: Node3D
var _print: CanvasLayer
var _brush: ShaderMaterial

# The private artwork is optional. Keep the procedural scene for source-only builds.
static var _surface_plate: Texture2D

static func _verified_art(plate_only := false) -> Dictionary:
	if not FileAccess.file_exists(FINISH): return {}
	var bytes := FileAccess.get_file_as_bytes(FINISH)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(bytes)
	if digest.finish().hex_encode() != FINISH_SHA: return {}
	# FINISH_SHA pins these byte ranges in cover_finish_v1.json. The two
	# PNG strings are plain base64; avoid expanding the entire document to
	# UTF-32 a second time when only the shared surface is requested.
	var art := {}
	if not _surface_plate:
		art.surface = bytes.slice(2720660,7037764).get_string_from_ascii()
	if not plate_only:
		art.sky = bytes.slice(41511,2720647).get_string_from_ascii()
		art.visibility = JSON.parse_string(bytes.slice(14,41503).get_string_from_utf8())
		art.edges = JSON.parse_string(bytes.slice(7037774,8127945).get_string_from_utf8())
	return art

static func _plate(encoded: String) -> Texture2D:
	var img := Image.new()
	if img.load_png_from_buffer(Marshalls.base64_to_raw(encoded)) != OK: return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# Standalone previews need the same paint, without a sky or title scene.
static func surface_plate() -> Texture2D:
	if not _surface_plate:
		var art := _verified_art(true)
		if not art.is_empty(): _surface_plate = _plate(art.surface)
	return _surface_plate

func _load_finish() -> Dictionary:
	var art := _verified_art()
	if art.is_empty(): return {}
	if not _surface_plate: _surface_plate = _plate(art.surface)
	art.surface = _surface_plate
	art.sky = _plate(art.sky)
	if not art.surface or not art.sky: return {}
	# A single-channel relief tile, independent of the photographic colour
	# plates. Repeat at material scale and prefilter before minification.
	var grain := FastNoiseLite.new()
	grain.seed = 1988
	grain.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	grain.frequency = 0.061
	grain.fractal_octaves = 4
	var relief := grain.get_seamless_image(1024,1024)
	relief.generate_mipmaps()
	art.detail = ImageTexture.create_from_image(relief)
	return art

# Anchor a fine, stationary paper grain to the cover frame. Diffuse
# only the scene beneath the controls, with a broader stroke in the mud.
const PRINT_SHADER := """shader_type canvas_item;
render_mode unshaded;
uniform sampler2D scene : hint_screen_texture, filter_linear, repeat_disable;
uniform vec4 men[4]; // where each man is on the sheet, then each face: middle and reach; no reach, no man
float hash(vec2 p){
 vec3 t=fract(p.xyx*vec3(0.1031,0.1030,0.0973));
 t+=dot(t,t.yzx+33.33);
 return fract((t.x+t.y)*t.z);
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);
 f=f*f*(3.0-2.0*f);
 return mix(mix(hash(i),hash(i+vec2(1.0,0.0)),f.x),mix(hash(i+vec2(0.0,1.0)),hash(i+1.0),f.x),f.y);
}
void fragment(){
 vec2 p=SCREEN_UV;
 vec2 px=SCREEN_PIXEL_SIZE;
 float h=1.0/px.y;
 vec2 sheet=vec2((p.x-1.0)*px.y/px.x,p.y)*880.0;
 // Small angled dabs break up the cloud edges and the loose earth.
 // Keep the faces and the dark silhouette clear of the coarser grain.
 vec2 paper=mat2(vec2(0.819,0.574),vec2(-0.574,0.819))*sheet;
 // The brush is wide enough to paint out an eye or a seam, so it leaves the two men alone.
 float fine=0.0;
 float face=0.0;
 for(int i=0;i<2;i++){
  vec2 away=(p-men[i].xy)/max(men[i].zw,vec2(0.000001));
  fine=max(fine,1.0-smoothstep(0.62,1.0,dot(away,away)));
  away=(p-men[i+2].xy)/max(men[i+2].zw,vec2(0.000001));
  face=max(face,1.0-smoothstep(0.5,1.0,dot(away,away)));
 }
 float broad=1.0-fine;
 float brush=noise(paper*vec2(0.137,0.257));
 float dirt=smoothstep(0.681,0.959,p.y);
 vec2 q=(vec2(brush,noise(paper*vec2(0.212,0.14)+50.4))-0.5)*px*(0.217+2.63*dirt)*broad;
 float radius=clamp(h/880.0,0.64,2.0)*(0.748+0.23*dirt);
 vec2 d=px*max(radius,1.0);
 vec2 b=vec2(-d.x,d.y);
 vec2 at=p+q;
 vec3 c=texture(scene,at).rgb;
 vec3 diag_a=texture(scene,at+d).rgb+texture(scene,at-d).rgb;
 vec3 diag_b=texture(scene,at+b).rgb+texture(scene,at-b).rgb;
 float k=min(radius,1.0);
 vec3 lit=(texture(scene,p+3.1*k*d).rgb+texture(scene,p-3.1*k*d).rgb+
           texture(scene,p+3.1*k*b).rgb+texture(scene,p-3.1*k*b).rgb)*0.25;
 // Keep continuous rims and diagonal seams. Only roll off bright points
 // that lack support from two neighbours, before diffusing the ink.
 vec3 luma=vec3(0.31,0.60,0.09);
 float lum=dot(c,luma);
 vec2 x=vec2(px.x,0.0);
 vec2 y=vec2(0.0,px.y);
 vec3 left=texture(scene,at-x).rgb, right=texture(scene,at+x).rgb;
 vec3 up=texture(scene,at-y).rgb, down=texture(scene,at+y).rgb;
 vec2 lr=vec2(dot(left,luma),dot(right,luma));
 vec2 ud=vec2(dot(up,luma),dot(down,luma));
 float cross_pair=max(lr.x,lr.y)+max(ud.x,ud.y);
 float axial=max(cross_pair,max(lr.x+lr.y,ud.x+ud.y));
 vec2 diagonal=vec2(dot(diag_a,luma),dot(diag_b,luma))*0.5;
 float support=max(0.5*axial,max(diagonal.x,diagonal.y));
 float excess=max(0.0,lum-support-0.023);
 float limit=0.028+0.08*support;
 c*=1.0-excess*excess/((excess+limit)*max(lum,0.001));
 // For a subpixel brush, reconstruct the bilinear taps after limiting.
 // Otherwise the hot centre leaks back through each diagonal sample.
 vec3 axis=(left+right+up+down)*0.25;
 vec3 nearby=mix(mix(c,axis,k),mix(axis,(diag_a+diag_b)*0.25,k),k);
 // Keep midtone surface relief crisp. Restrain the wider stroke on
 // textured areas without sharpening high-contrast silhouette edges.
 // A thin rim can have the same mean as its backdrop. Check the
 // contrast across it and along both diagonals before adding detail.
 float hi=max(max(lr.x,lr.y),max(ud.x,ud.y));
 float lo=min(min(lr.x,lr.y),min(ud.x,ud.y));
 float span=max(max(hi,lum)-min(lo,lum),abs(diagonal.x-diagonal.y));
 float edge=smoothstep(0.075,0.235,span);
 float relief=smoothstep(0.043,0.15,lum)*(1.0-edge);
 relief*=1.0-smoothstep(0.07,0.19,abs(lum-dot(lit,luma)));
 vec3 wash=mix(c,nearby,(0.439+0.113*dirt-0.106*relief)*broad);
 wash+=(0.049+0.116*relief)*clamp(wash-lit,vec3(-0.24),vec3(0.24));
 // Cover subpixel strokes with a compact tent even at small sizes.
 // Keep this spatial: no trail on a moving silhouette or a paused frame.
 vec3 tent=0.25*c+0.5*axis+0.0625*(diag_a+diag_b);
 // Integrate narrow glints over two pixels. Bilinear half-texel
 // samples cover both sides of a moving line even when the centre
 // lands between pixels. Leave low-contrast paint at native scale.
 vec2 u=vec2(1.5,0.5)*px;
 vec2 v=vec2(-0.5,1.5)*px;
 vec3 ring=(texture(scene,at+u).rgb+texture(scene,at-u).rgb+
            texture(scene,at+v).rgb+texture(scene,at-v).rgb)*0.25;
 float glint=smoothstep(0.032,0.145,max(span,abs(lum-dot(ring,luma))));
 // On the men only edges are smoothed, where a point's neighbours are far apart in colour: not cloth, and
 // nothing on a face, or the eyes would lose their light.
 vec3 spread=max(max(left,right),max(up,down))-min(min(left,right),min(up,down));
 float outline=(1.0-face)*smoothstep(0.20,0.42,max(spread.r,max(spread.g,spread.b)));
 wash=mix(wash,mix(tent,ring,0.46),glint*mix(1.0,mix(0.25,1.0,outline),fine));
 wash+=vec3(0.129,0.081,0.057)*max(lit-wash,vec3(0.0));
 // The printed blacks carry a warm, faintly mottled base. Round off
 // the very bottom of the curve without lifting the painted midtones.
 float toe=1.0-smoothstep(0.0,0.073,dot(wash,vec3(0.31,0.60,0.09)));
 wash+=vec3(0.031,0.019,0.021)*toe*(0.73+0.54*brush);
 wash+=vec3(0.002,0.002,0.003)*(1.0-smoothstep(0.14,0.54,lum));
 // Dense lower midtones, warm paper through the lightest marks.
 float density=smoothstep(0.033,0.18,lum)*(1.0-smoothstep(0.18,0.48,lum));
 wash*=1.0-0.052*density;
 wash+=vec3(0.025,0.019,0.015)*smoothstep(0.27,0.58,lum);
 wash*=1.0-0.074*smoothstep(0.65,1.0,lum);
 wash+=vec3(0.011,0.009,0.006)*(hash(FRAGCOORD.xy)-0.5)*smoothstep(0.0,0.3,lum);
 COLOR=vec4(wash,1.0);
}"""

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

const LOW_DUST := """
// Wide frames reveal the far edge of the set. Both the soil and the
// smoke meet in this drifting bank, on the same pausable clock.
vec4 low_dust(vec3 ray,float t){
 vec2 p=ray.xy*vec2(34.0,56.0)-t*vec2(0.056,0.022);
 mat2 r=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
 float fold=0.38*noise(p)+0.28*noise(2.37*(r*p)+9.0)
           +0.20*noise(5.89*p+4.1)+0.14*noise(14.2*(r*p));
 float glow=smoothstep(-0.19,0.069,ray.x);
 vec3 umber=mix(vec3(0.177,0.085,0.046),vec3(0.313,0.129,0.069),glow);
 vec3 sun=mix(vec3(0.334,0.141,0.069),vec3(0.713,0.28,0.111),glow);
 return vec4(mix(umber,sun,fold),fold);
}
"""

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
 if(h1<0.955)return 0.0;
 vec2 ctr=vec2(0.22+0.56*h2,0.22+0.56*h3);
 vec2 offset=f-ctr;
 float d=length(vec2(offset.x-0.45*offset.y,offset.y*0.67));
 float pulse=0.62+0.38*sin(t*(4.5+h2*5.0)+h3*6.283);
 return (1.0-smoothstep(0.008,0.042+h2*0.035,d))*pulse;
}
""" + LOW_DUST + """
void sky(){
 vec3 d=EYEDIR;
 float az=pc_atan2(d.x,d.z)+view_az-0.213;
 vec2 sp_uv=vec2(az*4.6,d.y*6.1);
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
  vec2 wind=vec2(0.515-2.84*(az+0.213),0.535-3.35*d.y);
  vec2 sky_uv=vec2(0.23,0.145)+wind*vec2(0.724,1.39);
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
  // Three overlapping volumes in angular space. The backlit breaks
  // hang high on the left; the near soot rolls down over the far flank.
  vec2 q=wind+vec2(0.151,0.079)*(warp-0.5)+vec2(0.054,0.085)*(detail-0.5);
  float soot_bank=smoothstep(0.19,0.675,q.x-0.52*max(q.y-0.21,0.0)+0.18*(vapour-0.47));
  float ceiling=pc_gaussian((q.y-0.241)/0.141)*smoothstep(0.29,0.84,q.x);
  // Two ribbons curl around a darker fold, behind the near shoulder.
  float bloom=pc_gaussian((q.x+0.005)/0.132)*pc_gaussian((q.y-0.081-0.29*q.x)/0.099)
             +pc_gaussian((q.x+0.009)/0.119)*pc_gaussian((q.y-0.475)/0.102);
  float flare=pc_gaussian((q.x-0.56)/0.181)*pc_gaussian((q.y-0.347)/0.108);
  float banked=pc_gaussian((q.x-0.857)/0.131)*pc_gaussian((q.y-0.053)/0.141);
  float distant=pc_gaussian((q.x-0.827)/0.207)*pc_gaussian((q.y-0.436)/0.096);
  float turbulence=0.38*smoke+0.21*detail+0.26*vapour+0.15*lit;
  float transmission=0.74+0.39*fold+0.42*(turbulence-0.45);
  // The smoke plate supplies the larger billows. Keep their texture
  // through the red half-tones, without the orange wash on the horizon.
  vec3 red=vec3(0.668,0.111,0.086)+bank*vec3(0.19,0.136,0.128);
  vec3 wine=vec3(0.226,0.105,0.108)+bank*vec3(0.091,0.105,0.123);
  vec3 plume=mix(red,wine,soot_bank);
  plume*=mix(vec3(1.0),vec3(0.283,0.64,0.748),ceiling);
  plume+=vec3(0.469,0.323,0.033)*bloom+vec3(0.494,0.148,0.049)*flare;
  // Soot hangs from the top of the cloud. More light penetrates the
  // thin rolling edge just above the dusty ridge on the right.
  float roll=pc_gaussian((q.x-0.469)/0.121)*pc_gaussian((q.y-0.119)/0.102);
  plume*=1.0-0.21*roll;
  // Dense ash veils the left of the rising bank. The fold opens
  // into cooler shadows just above the backlit curl.
  float billow_lip=pc_gaussian((q.x-0.714)/0.113)*pc_gaussian((q.y-0.207)/0.105);
  plume*=1.0-0.288*billow_lip*(1.167-0.63*detail);
  plume+=vec3(0.056,0.018,0.017)*pc_gaussian((q.x-0.966)/0.094)*pc_gaussian((q.y-0.218)/0.074);
  plume+=vec3(0.252,0.049,0.023)*banked;
  float last_light=pc_gaussian((q.x-1.031)/0.085)*pc_gaussian((q.y-0.163)/0.068);
  plume+=vec3(0.37,0.013,0.01)*last_light;
  plume+=vec3(0.129,0.036,0.034)*distant*smoothstep(0.41,0.73,vapour);
  plume*=transmission;
  float wisp=fbm(uv*23.0+5.0*warp);
  float twist=fbm(uv*61.0+7.5*warp+vec2(3.83*detail,-3.54*wisp));
  plume+=vec3(0.16,0.056,0.031)*(wisp-0.5)+vec3(0.101,0.035,0.02)*(twist-0.5);
  // A hot gap backlights the far shoulder. The layer of cooler soot
  // just above it rolls across that light instead of flattening to red.
  float hollow=pc_gaussian((q.x-0.592)/0.097)*pc_gaussian((q.y-0.226)/0.09);
  plume*=1.0-0.229*hollow;
  plume+=vec3(0.147,0.073,0.032)*pc_gaussian((q.x-0.635)/0.122)*pc_gaussian((q.y-0.36)/0.083);
  plume+=vec3(0.104,0.025,0.012)*pc_gaussian((q.x-0.231)/0.155)*pc_gaussian((q.y-0.161)/0.076);
  plume+=vec3(0.19,0.064,0.019)*pc_gaussian((q.x-0.46)/0.113)*pc_gaussian((q.y-0.186)/0.078);
  float eddy=pc_gaussian((q.x-0.109)/0.087)*pc_gaussian((q.y-0.297)/0.054);
  float hot_rim=smoothstep(0.31,0.65,wisp+0.62*(twist-0.46));
  plume-=vec3(0.111,0.116,0.021)*pc_gaussian((q.x-0.025)/0.116)*pc_gaussian((q.y-0.218)/0.083);
  plume*=1.0-0.224*eddy;
  plume+=vec3(0.123,0.106,0.019)*bloom*(hot_rim-0.26);
  // A small opening low on the far side. Keep the soot on its lip
  // transparent in flakes, rather than tinting the whole bank red.
  vec2 split=mix(wind,q,0.42)+vec2(0.026,-0.028)*(twist-0.5);
  float fringe=pc_gaussian((split.x-0.881)/0.029)*pc_gaussian((split.y-0.486)/0.031);
  float coal_vein=smoothstep(0.30,0.82,0.62*wisp+0.38*twist+0.11*(detail-0.49));
  float depth=smoothstep(0.732,0.957,wind.x)*smoothstep(0.297,0.433,wind.y);
  plume*=1.0-0.39*depth-0.321*distant*(1.0-coal_vein);
  plume+=vec3(0.044,0.012,0.023)*distant+vec3(0.037,0.019,0.056)*depth;
  plume+=vec3(0.391,0.045,0.021)*coal_vein*(0.499*distant+0.35*fringe);
  plume+=vec3(0.466,0.028,0.02)*0.25*fringe;
  float foldover=pc_gaussian((q.x-0.935)/0.114)*pc_gaussian((q.y-0.419-0.17*(0.914-q.x))/0.053);
  plume*=vec3(1.0)-vec3(0.73,0.497,0.451)*foldover;
  plume+=vec3(0.129,0.016,0.024)*pc_gaussian((q.x-0.915)/0.087)*pc_gaussian((q.y-0.354)/0.048);
  plume+=vec3(0.073,0.029,0.012)*pc_gaussian((q.x-0.439)/0.114)*pc_gaussian((q.y-0.269)/0.079);
  // The translucent lip catches firelight ahead of the denser soot.
  float curl=0.55*wisp+0.28*twist+0.17*detail+0.064*sin(11.0*q.x-8.0*q.y+0.53*t);
  float core=smoothstep(0.49,0.72,curl);
  float lip=smoothstep(0.32,0.51,curl)*(1.0-core);
  float gap=pc_gaussian((wind.x-0.155)/0.254)*pc_gaussian((wind.y-0.222)/0.203);
  float soot=core*smoothstep(0.29,0.73,wind.x)*(1.0-smoothstep(0.25,0.5,wind.y));
  plume*=1.0-0.27*soot;
  // Behind the commander the light comes through in slow, soft billows. The lip's own edges cut hard dark flecks in it.
  float billows=smoothstep(0.30,0.62,0.6*vapour+0.4*billow);
  plume+=vec3(0.19,0.082,0.011)*gap*(0.34+0.62*billows);
  plume+=vec3(0.066,0.023,0.009)*lip*billow;
  c=mix(c,plume,smoothstep(-0.25,-0.055,wind.x)*0.969);
 }
 // Subtle airborne hot embers drifting up from the burning horizon (3 depth scales).
 float horizon_band=smoothstep(-0.02,0.08,d.y)*(1.0-smoothstep(0.22,0.58,d.y));
 float sparks=ember_layer(sp_uv,t,11.0,1.0)
             +ember_layer(sp_uv,t,19.0,2.7)*0.75
             +ember_layer(sp_uv+vec2(0.0,-t*0.18),t,31.0,5.3)*0.62;
 c+=vec3(0.352,0.157,0.078)*sparks*horizon_band*(0.63+0.52*heat);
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
 c+=vec3(0.055,0.026,0.017)*low_haze*haze_wisp*(0.55+0.45*heat);
 c+=vec3(0.36,0.17,0.04)*fireline*(0.55+0.45*plume_n)*(1.0-dark_plume*0.45);
 c=mix(vec3(0.115,0.05,0.041),c,smoothstep(-0.082,0.004,d.y));
 if(d.y<0.047){
  vec4 cloud=low_dust(d,atmosphere_time);
  float back=0.016+0.021*(vapour+0.34*billow-0.61)+0.029*(cloud.a-0.5);
  c=mix(cloud.rgb,c,smoothstep(-0.017,max(back,-0.009),d.y));
 }
 COLOR=c;
}"""

const DIRT_SHADER := """shader_type spatial;
uniform sampler2D relief_tile : filter_linear_mipmap_anisotropic, repeat_enable;
#include "res://scripts/cover_finish.gdshaderinc"
uniform bool has_finish = false;
uniform vec2 view_xz;
uniform float atmosphere_time = 14.0;
varying vec3 world;
varying float local_z;
float hash(vec2 p){vec3 p3=fract(vec3(p.xyx)*0.1031);p3+=dot(p3,p3.yzx+33.33);return fract((p3.x+p3.y)*p3.z);}
float noise(vec2 p){vec2 i=floor(p);vec2 f=fract(p);vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);return mix(mix(hash(i),hash(i+vec2(1,0)),u.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),u.x),u.y);}
""" + LOW_DUST + """
void vertex(){
 world=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
 local_z=VERTEX.z;
 float pressed=(1.0-smoothstep(0.35,0.95,abs(abs(world.x)-1.45)))*(1.0-smoothstep(3.3,4.1,abs(local_z)));
 VERTEX.y+=(noise(world.xz*3.0)-0.5)*mix(0.058,0.010,pressed);
 float berm=1.0-smoothstep(0.04,0.24,abs(abs(world.x)-1.81));
 VERTEX.y+=smoothstep(-4.28,-3.47,local_z)*(0.044*berm-0.018*pressed);
}
void fragment(){
 vec2 p=world.xz;
 mat2 r1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
 mat2 r2=mat2(vec2(0.28,0.96),vec2(-0.96,0.28));
 float broad=noise(p*0.72+9.0)*0.65+noise((r1*p)*1.85+3.4)*0.35;
 // Average unresolved soil back to its mean before it drives both the
 // puddle boundary and the relief normal. Keep coarse clods in focus.
 vec2 px=dFdx(p);
 vec2 py=dFdy(p);
 float span=length(abs(px)+abs(py));
 vec3 weight=1.0-smoothstep(vec3(0.42),vec3(1.25),span*vec3(8.0,22.0,68.0));
 float clod=0.5;
 if(weight.x>0.0)clod+=(noise(p*8.0)-0.5)*0.48*weight.x;
 if(weight.y>0.0)clod+=(noise((r1*p)*22.0)-0.5)*0.32*weight.y;
 if(weight.z>0.0)clod+=(noise((r2*p)*68.0)-0.5)*0.20*weight.z;
 // Keep detail near the tracks, letting the very near field fall soft.
 float focus=smoothstep(-8.4,-5.5,local_z);
 float grain_filter=1.0-smoothstep(0.42,1.25,span*165.0);
 float grit=mix(0.5,noise((r1*p)*165.0),focus*grain_filter);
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
  vec3 clay=finish_sample(p*vec2(0.21,0.42)+0.36,0.5);
  float chips=texture(relief_tile,p*0.69).r-0.5;
  relief=clod*0.42+clay.r*1.55+0.38*chips*focus;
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
  float footprint=lane*(1.0-smoothstep(3.32,4.23,abs(local_z)));
  float shelter=max(skirt,0.83*footprint);
  AO=1.0-0.83*shelter;
  EMISSION*=1.0-0.94*shelter;
  ALBEDO*=1.0-0.27*footprint;
  ALBEDO*=1.0-0.25*skirt;
 }
 vec3 ray=normalize(world-CAMERA_POSITION_WORLD);
 if(ray.y>-0.064){
  vec4 cloud=low_dust(ray,atmosphere_time);
  float mist=smoothstep(-0.043-0.021*cloud.a,-0.027,ray.y);
  ALBEDO*=1.0-mist;
  SPECULAR*=1.0-mist;
  EMISSION=mix(EMISSION,cloud.rgb,mist);
 }
}"""

# Recycle whole clods behind the tank; the wrap stays outside the camera view.
const EARTH_MOTION_SHADER := """shader_type spatial;
uniform float travel_distance = 0.0;
uniform vec4 soil : source_color = vec4(0.475,0.38,0.278,1.0);
varying vec2 lies_at;
void vertex(){
 float local_z=MODEL_MATRIX[3].z+travel_distance;
 float shift=mod(local_z+travel_distance+12.0,20.0)-12.0-local_z;
 VERTEX+=inverse(mat3(MODEL_MATRIX))*vec3(0.0,0.0,shift);
 lies_at=(MODEL_MATRIX*vec4(VERTEX,1.0)).xz;
}
void fragment(){
 // No fire reaches the stones under the tank, where lit rims looked like hairs in the dust.
 float lit=max(smoothstep(1.75,2.15,abs(lies_at.x)),max(1.0-smoothstep(-5.3,-4.4,lies_at.y),smoothstep(3.6,4.3,lies_at.y)));
 // Low wet facets catch the light between ridges of crumbled earth.
 float facet=clamp(dot(NORMAL,VIEW),0.0,1.0);
 ALBEDO=soil.rgb*COLOR.rgb*vec3(0.49,0.62,0.802);
 ROUGHNESS=mix(0.32,0.81,facet);
 SPECULAR=0.46*lit;
 EMISSION=vec3(0.399,0.312,0.245)*pow(1.0-facet,3.3)*lit;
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
		_print_finish()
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
	key.shadow_opacity = 0.88
	key.shadow_blur = 1.58
	# The entire moving set fits in one short, high-resolution shadow map.
	key.shadow_normal_bias = 1.6
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 25.0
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
	rim.light_cull_mask = 1|STEEL_LAYER
	add_child(rim)
	# A restrained cool bounce keeps the gun and shaded armour dimensional.
	var bounce := DirectionalLight3D.new()
	bounce.rotation_degrees = Vector3(-22,-123,0)
	bounce.light_color = Color("a2c7ff")
	bounce.light_energy = 0.46
	bounce.light_specular = 0.72
	bounce.light_cull_mask = 1
	add_child(bounce)
	# The same bounce on the tank, a little paler: at full blue its dark roof turns navy.
	var steel_bounce := bounce.duplicate() as DirectionalLight3D
	steel_bounce.light_color = Color("b5d0f9")
	steel_bounce.light_cull_mask = STEEL_LAYER
	add_child(steel_bounce)
	_fire = OmniLight3D.new()
	_fire.position = Vector3(4.5,3.3,3.0)
	_fire.light_color = Color("ff6c27")
	_fire.light_energy = 3.0
	_fire.omni_range = 11.0
	_fire.omni_attenuation = 1.5
	_fire.light_cull_mask = 0xFFFFF & ~STEEL_LAYER
	add_child(_fire)
	# The same fire on the tank at half strength: at full, the plain boxes on the roof look wooden.
	_steel_fire = _fire.duplicate()
	_steel_fire.light_color = Color("ff9e6b")
	_steel_fire.light_cull_mask = STEEL_LAYER
	add_child(_steel_fire)
	_ground()
	_lamp_glow()
	_dust()
	_rising_smoke()
	_mud_spray()
	_debris()
	_grains()
	_firelight()

# Set the seed before entering the tree. Preprocessing can populate
# a whole plume on entry, including when the opening pose is frozen.
func _add_particles(particles: CPUParticles3D) -> void:
	particles.use_fixed_seed = true
	particles.seed = 1988+_particles.size()*7919
	_particles.append(particles)
	add_child(particles)

# Layered halogen headlight bloom, hot tungsten core & practical beams.
func _lamp_glow() -> void:
	_lamp_mount = Node3D.new()
	_lamp_mount.position.y = RIDE_HEIGHT
	add_child(_lamp_mount)
	var glow := GradientTexture2D.new()
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5,0.5)
	glow.fill_to = Vector2(1.0,0.5)
	glow.gradient = Gradient.new()
	glow.gradient.colors = PackedColorArray([Color(1.0,0.96,0.82,1.0),Color(1.0,0.52,0.11,0.58),Color(1.0,0.255,0.04,0.145),Color(1.0,0.30,0.04,0.0)])
	glow.gradient.offsets = PackedFloat32Array([0.0,0.16,0.46,1.0])
	var halo := StandardMaterial3D.new()
	halo.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	halo.albedo_texture = glow
	halo.no_depth_test = false
	var quad := QuadMesh.new()
	quad.size = Vector2(0.302,0.302)
	quad.material = halo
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
	glacis_bounce.light_cull_mask = 1|STEEL_LAYER
	_lamp_mount.add_child(glacis_bounce)

func _print_finish() -> void:
	_print = CanvasLayer.new()
	_print.layer = 0
	add_child(_print)
	var shader := Shader.new()
	shader.code = PRINT_SHADER
	_brush = ShaderMaterial.new()
	_brush.shader = shader
	var paper := ColorRect.new()
	paper.color = Color.TRANSPARENT
	paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	paper.material = _brush
	_print.add_child(paper)
	paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

# Tell the printed brush where the two men are, from their collars to a little past their elbows, and their faces.
func _spare_men(vehicle: Node3D, camera: Camera3D, size: Vector2) -> void:
	if _brush == null: return
	var spots := PackedVector4Array([Vector4.ZERO,Vector4.ZERO,Vector4.ZERO,Vector4.ZERO])
	var marks: Array[Vector3] = vehicle.title_marks()
	for i in mini(marks.size(),spots.size()):
		var reach := Vector2(0.62,0.50) if i<2 else Vector2(0.075,0.085)
		var at := camera.global_transform.affine_inverse()*marks[i]-Vector3(0.0,0.02 if i<2 else 0.0,0.0)
		var depth := -at.z/camera.near
		if depth<=1.0: continue
		var sheet := Vector2(size.x/size.y,1.0)*camera.size*depth
		var middle := (Vector2(at.x,at.y)-camera.frustum_offset*depth)/sheet
		spots[i] = Vector4(0.5+middle.x,0.5-middle.y,reach.x/sheet.x,reach.y/sheet.y)
	_brush.set_shader_parameter("men",spots)

func set_active(active: bool) -> void:
	if not active and is_instance_valid(_dressed):
		_dressed.set_cover_finish({})
		_dressed = null
	visible = active
	if _print != null: _print.visible = active
	for particles in _particles:
		particles.emitting = active
		particles.speed_scale = 1.0 if active and _motion_enabled else 0.0

func _firelight() -> void:
	var glow := 0.3*sin(atmosphere_time*1.31)+0.2*sin(atmosphere_time*2.7)+0.14*sin(atmosphere_time*0.57)
	var veil := smoothstep(0.08,0.89,0.61*sin(atmosphere_time*0.53)+0.39*sin(atmosphere_time*0.87))
	_rim.light_energy = (2.06+0.52*glow)*(1.0-0.22*veil)
	_fire.light_energy = (3.22+0.71*glow+0.07*sin(atmosphere_time*5.7))*(1.0-0.29*veil)
	_steel_fire.light_energy = 0.5*_fire.light_energy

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
	_dirt_material.set_shader_parameter("atmosphere_time",atmosphere_time)
	if _beam_material != null:
		_beam_material.set_shader_parameter("atmosphere_time",atmosphere_time)
	_firelight()
	for i in _particles.size():
		var particles := _particles[i]
		if String(particles.name).begins_with("RisingSmoke"):
			particles.direction = Vector3(0.32+0.065*sin(motion_time*0.45+i),0.94,0.16+0.06*cos(motion_time*0.38+i))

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
		var impact := absf(vehicle.road_impulse(t-0.07))
		for stone in _stones:
			var kick := clampf(impact+0.48*maxf(0.0,signf(stone.position.x)*bank),0.0,1.0)
			stone.initial_velocity_max = 3.12+0.35*sin(2.35*t+stone.position.x)+1.63*kick
		for puff in _track_dust:
			var side := signf(puff.position.x)
			var churn := clampf(wake+0.56*maxf(0.0,side*trail),0.0,1.0)
			var eddy := sin(1.49*t+puff.position.z+side*1.38)
			puff.initial_velocity_max = 0.32+0.94*churn
			puff.direction = Vector3(side*(0.46+0.22*churn)+0.15*eddy,0.19+0.72*churn,0.71)
			puff.angular_velocity_max = 15.0+21.0*churn
			puff.angular_velocity_min = -16.0-15.0*churn
			puff.color = Color(1.0,0.977,0.948,0.9+0.24*churn+0.065*eddy)
	# A fine, uneven shudder under the slower suspension travel. Beat the
	# two rates against each other and let the rebound excite the body.
	var rumble := sin(27.5*t+0.76*sin(t*2.2))
	var chatter := sin(38.3*t+0.43*sin(t*4.8))
	var shake := 0.86+0.16*sin(t*3.7)+0.52*recovery*recovery+0.22*bank*bank
	var heave := 0.008*sin(t*2.4)+0.003*sin(t*4.1)+0.024*jolt+0.014*recovery
	var ride := Vector3(0.003*sin(t*1.7)+0.0132*(jolt-recovery),
		0.004*sin(t*0.37),0.003*sin(t*2.1)+0.016*bank+0.006*trail)
	vehicle.position = Vector3(0.012*sin(t*0.43),RIDE_HEIGHT+heave,-travel_distance)
	vehicle.rotation = ride+shake*Vector3(0.0012*rumble+0.0005*chatter,0.0,0.0014*chatter-0.0007*rumble)
	# Ease inward from the painted pose so the tip stays inside the frame.
	# Vary the pace independently of the suspension and crew loops.
	var sweep := 0.5-0.5*cos(0.52*t+0.28*sin(0.73*t))
	vehicle.update_pose(COVER_TURN-deg_to_rad(2.6)*sweep-vehicle.rotation.y,0.0,ELEVATION)
	vehicle.barrel.position += DIAGONAL_OFFSET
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
	var push := 0.0024*(1.0-cos(t*0.31))+0.0011*sin(t*0.63)-0.00085*recovery
	frame(camera,size,push)
	# Follow translation without orbiting or tilting the sky. At the
	# crest, pitch and roll can reinforce one another. Ease the film
	# gate sideways only when the diagonal passes its printed position.
	camera.position += vehicle.position
	# Frame the slow suspension arc only. Following the fine vibration here
	# would twitch the whole sky sideways and cancel part of the shudder.
	var mark := vehicle.to_local(vehicle.barrel.to_global(Vector3(0,0,-3.72)))
	var tip := camera.basis.inverse()*(Basis.from_euler(ride)*mark-CAMERA_POS)
	var focal := FOCAL*(1.0+push)
	var drift := maxf(0.0,AXIS.x+focal*tip.x/(-tip.z)-1014.0+0.75*recovery*recovery)
	camera.frustum_offset.x += camera.near/focal*drift*drift/(drift+2.2)
	_lamp_mount.transform = Transform3D(vehicle.basis,vehicle.position-position)
	_spare_men(vehicle,camera,size)

func _ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(100,100)
	plane.subdivide_width = 150
	plane.subdivide_depth = 150
	_dirt_material = ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = DIRT_SHADER
	_dirt_material.shader = shader
	_dirt_material.set_shader_parameter("view_xz",Vector2(CAMERA_POS.x,CAMERA_POS.z))
	if not _finish.is_empty():
		_dirt_material.set_shader_parameter("varnish",_finish.surface)
		_dirt_material.set_shader_parameter("relief_tile",_finish.detail)
		_dirt_material.set_shader_parameter("has_finish",true)
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.material_override = _dirt_material
	ground.position = Vector3(0,0.03,0)
	ground.layers = GROUND_LAYER
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)
	# Churned clods: big lumps across the visible foreground (the frame's lower edge meets
	# the ground about 5 m from the camera), smaller crumbs out to and around the tracks.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	var clod := _clod(0.1)
	_earth_material = ShaderMaterial.new()
	var earth_shader := Shader.new()
	earth_shader.code = EARTH_MOTION_SHADER
	_earth_material.shader = earth_shader
	_earth_material.set_shader_parameter("soil",Color("796147"))
	# [count, lateral range, size range]. Both bands wrap across the same depth.
	var fields := [[2820,Vector2(-1.86,3.582),Vector2(0.218,0.734)],
		[1380,Vector2(-6.0,10.0),Vector2(0.18,0.65)]]
	for field in fields:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = clod
		mm.instance_count = field[0]
		for i in range(mm.instance_count):
			var p := Vector3(rng.randf_range(field[1].x,field[1].y),0.0,rng.randf_range(-12.0,8.0))
			var s := rng.randf_range(field[2].x,field[2].y)*(1.76 if rng.randf() < 0.132 else 1.0)
			var tilt := Basis(Vector3(rng.randf_range(-1,1),0,rng.randf_range(-1,1)).normalized(),rng.randf_range(0.0,0.6))
			var basis := tilt*Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3(s*rng.randf_range(0.65,1.365),s*rng.randf_range(0.43,0.796),s))
			mm.set_instance_transform(i,Transform3D(basis,p+Vector3(0,0.026,0)))
			# Wet dark loam, with every few crumbs dry and dusty.
			var dry := rng.randf() < 0.109
			mm.set_instance_color(i,Color(0.85,0.68,0.52) if dry else Color(0.28,0.24,0.22).lerp(Color(0.5,0.43,0.37),rng.randf()))
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		mm.custom_aabb = AABB(Vector3(-6.5,-0.3,-12.5),Vector3(17.0,1.5,21.0))
		node.material_override = _earth_material
		node.layers = GROUND_LAYER
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)

# Billowing cloud sprite: fractal noise under a soft round falloff, so overlapping puffs
# read as lumpy dust rather than smooth fog.
func _cloud_texture(clods := false, wisp := false) -> ImageTexture:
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
			if wisp:
				# Sunlit tips with gaps between eddies in the airborne dust.
				var curl := smoothstep(0.452,0.646,n+0.29*(grain-0.5))
				a = (0.128+0.87*curl)*smoothstep(0.025,0.82,falloff)
				shade = 0.391+0.619*n+0.354*grain+0.143*curl
			elif clods:
				# Torn clumps of wet earth with smaller crumbs around them. No lit edges: they looked like hair.
				var crumb := 0.829*n+0.171*grain
				var fleck := smoothstep(0.688,0.796,grain)*smoothstep(0.52,0.83,n)
				a = smoothstep(0.544,0.628,crumb)*smoothstep(0.06,0.64,falloff)
				a = maxf(a,fleck*falloff)
				shade = 0.179+0.284*grain+0.407*n
			image.set_pixel(x,y,Color(shade,shade,shade,a))
	if clods: image.generate_mipmaps()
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
	var wisps := puff_material.duplicate() as StandardMaterial3D
	wisps.albedo_texture = _cloud_texture(false,true)
	# [centre, extents, amount, lifetime, size, colour]
	var plumes := [
		[Vector3(2.438,0.606,-3.52),Vector3(0.292,0.211,0.94),85,2.35,1.042,Color(0.56,0.315,0.206,0.533)],
		[Vector3(1.9,0.2,-1.0),Vector3(0.3,0.15,2.4),80,2.6,1.1,Color(0.28,0.18,0.12,0.75)],
		[Vector3(-1.9,0.2,-1.5),Vector3(0.3,0.15,2.2),70,2.6,1.1,Color(0.26,0.17,0.11,0.75)],
		[Vector3(-3.38,1.134,-0.8),Vector3(0.341,0.258,0.58),50,3.4,1.674,Color(0.087,0.058,0.059,0.343)],
		[Vector3(-2.24,1.27,-2.2),Vector3(0.34,0.129,0.25),52,2.4,0.957,Color(0.238,0.133,0.108,0.606)],
		[Vector3(3.4,0.45,0.25),Vector3(0.9,0.35,2.7),126,3.6,1.9,Color(0.66,0.43,0.29,0.66)],
		# Fire-lit dust billowing high behind the rear of the tank, left of the bustle.
		[Vector3(3.15,1.33,3.48),Vector3(0.44,0.21,0.57),64,3.5,1.72,Color(0.965,0.26,0.08,0.41)],
		# Dark, shadowed dust rolling along the right flank under the turret overhang.
		[Vector3(2.365,1.292,1.932),Vector3(0.313,0.139,1.292),122,3.6,1.018,Color(0.242,0.164,0.132,0.779)],
		[Vector3(2.67,0.698,-4.26),Vector3(0.318,0.156,0.55),70,2.1,0.704,Color(0.816,0.453,0.316,0.653)],
		[Vector3(2.61,1.509,-2.361),Vector3(0.179,0.063,0.31),61,1.93,0.595,Color(0.986,0.599,0.366,0.504)],
		[Vector3(2.297,1.321,-3.329),Vector3(0.186,0.089,0.39),73,1.885,0.579,Color(0.375,0.223,0.151,0.527)],
		# Break up the daylight under the nose without hiding the leading pads.
		[Vector3(0.0,0.14,-3.44),Vector3(1.46,0.09,0.38),108,2.6,1.18,Color(0.194,0.118,0.091,0.92)],
		[Vector3(0.0,0.135,-4.52),Vector3(2.1,0.085,0.3),92,2.2,0.91,Color(0.309,0.193,0.154,0.656)],
		[Vector3(-0.5,0.04,-5.9),Vector3(1.68,0.044,0.4),215,3.0,0.32,Color(0.83,0.50,0.28,0.35)],
		[Vector3(-0.368,0.137,-5.38),Vector3(1.591,0.043,0.279),140,2.4,0.392,Color(0.985,0.611,0.424,0.617)],
		[Vector3(0.475,0.212,-5.259),Vector3(0.662,0.059,0.23),78,1.73,0.385,Color(0.651,0.425,0.311,0.661)],
		[Vector3(0.761,0.486,-4.17),Vector3(0.204,0.128,0.224),66,1.67,0.492,Color(0.257,0.153,0.092,0.79)],
		[Vector3(2.281,0.647,-4.426),Vector3(0.236,0.153,0.282),55,1.66,0.588,Color(0.928,0.552,0.373,0.664)],
		[Vector3(-1.163,0.257,-5.733),Vector3(0.303,0.082,0.234),71,1.6,0.402,Color(0.858,0.544,0.379,0.657)],
		[Vector3(-2.067,0.433,-4.081),Vector3(0.267,0.171,0.328),99,2.4,1.136,Color(0.68,0.392,0.288,0.591)],
		[Vector3(-3.0,0.3,-3.0),Vector3(0.5,0.25,1.0),70,3.0,1.2,Color(0.8,0.5,0.32,0.7)],
		[Vector3(-3.664,1.0,0.0),Vector3(1.0,0.843,2.6),60,4.0,2.37,Color(0.116,0.07,0.073,0.245)],
		[Vector3(1.0,0.043,-5.6),Vector3(3.6,0.045,0.46),123,2.6,0.322,Color(0.594,0.389,0.254,0.5)],
		[Vector3(2.428,0.59,-4.503),Vector3(0.275,0.101,0.423),83,1.751,0.731,Color(0.648,0.387,0.265,0.66)],
		[Vector3(1.522,0.277,-4.708),Vector3(0.236,0.077,0.194),73,1.541,0.451,Color(0.129,0.081,0.089,0.805)],
		[Vector3(-0.532,0.144,-5.41),Vector3(0.491,0.039,0.241),107,1.621,0.383,Color(0.798,0.511,0.366,0.513)],
		[Vector3(0.831,0.544,-4.333),Vector3(0.211,0.083,0.15),78,1.444,0.403,Color(0.317,0.212,0.159,0.56)],
		[Vector3(1.788,0.143,-5.757),Vector3(0.684,0.038,0.179),124,2.076,0.407,Color(0.797,0.513,0.353,0.579)],
		[Vector3(2.239,1.105,-4.233),Vector3(0.197,0.124,0.344),66,2.2,0.71,Color(0.427,0.243,0.17,0.359)],
		[Vector3(0.175,0.261,-3.998),Vector3(0.812,0.086,0.176),90,2.172,0.594,Color(0.137,0.088,0.076,0.795)]]
	# Dense earth peels away from each leading track. The lighter
	# outer fans carry the backlight; these stay in the hull shadow.
	for side in [-1.0,1.0]:
		plumes.append([Vector3(side*1.494,0.124,-4.218),Vector3(0.31,0.086,0.281),
			78,1.73,0.714,Color(0.133,0.083,0.086,0.858)])
		plumes.append([Vector3(side*1.049,0.296,-4.127),Vector3(0.135,0.159,0.18),
			59,1.46,0.469,Color(0.229,0.145,0.103,0.723)])
	# Long ribbons of backlight skim the hollows between the fans.
	plumes.append([Vector3(0.056,0.111,-5.413),Vector3(0.421,0.023,0.102),
		89,1.419,0.308,Color(0.95,0.627,0.452,0.586)])
	plumes.append([Vector3(2.102,0.552,-4.861),Vector3(0.163,0.108,0.147),
		87,1.764,0.489,Color(0.75,0.433,0.283,0.531)])
	plumes.append([Vector3(2.578,0.914,-4.255),Vector3(0.218,0.097,0.283),
		89,2.031,0.489,Color(0.761,0.452,0.311,0.621)])
	# Across the wheel shadow, a bright pulse of earth curls back
	# over darker clumps near the ground.
	plumes.append([Vector3(1.689,0.287,-4.823),Vector3(0.27,0.104,0.18),
		72,1.683,0.579,Color(0.221,0.117,0.091,0.813)])
	plumes.append([Vector3(2.55,0.867,-4.61),Vector3(0.133,0.111,0.181),
		81,1.735,0.549,Color(0.964,0.615,0.424,0.671)])
	# Tight knots at contact open into a wide, thinning wake.
	var billow := Curve.new()
	billow.add_point(Vector2(0.0,0.42))
	billow.add_point(Vector2(0.37,0.90))
	billow.add_point(Vector2(1.0,1.0))
	for spec in plumes:
		var dust := CPUParticles3D.new()
		var puff := QuadMesh.new()
		puff.size = Vector2(spec[4],spec[4])
		var high: bool = spec[0].y > 1.5 and spec[0].z < -2.6 and spec[0].x < 0.0
		puff.material = wisps if high else puff_material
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
		dust.local_coords = dust.position.y < 0.5 or (low and dust.position.z < -2.0)
		if low and absf(dust.position.x)>1.0 and dust.position.y<0.5:
			_track_dust.append(dust)
		dust.direction = Vector3(0.6,0.08,-0.3) if low else Vector3(0.3,1.0,0.6)
		dust.spread = 45.0
		dust.gravity = Vector3(0,0.0 if low else -0.2,0)
		dust.initial_velocity_min = 0.05 if low else 0.3
		dust.initial_velocity_max = 0.2 if low else 0.8
		dust.angle_min = -180.0
		dust.angle_max = 180.0
		if high:
			# A thin diagonal trail across the far shoulder. Air peels
			# it up along the slope, exposing the dark folded corner.
			puff.size *= Vector2(1.136,0.791)
			dust.direction = Vector3(0.718,0.78,0.14)
			dust.spread = 22.0
			dust.initial_velocity_max = 0.19
			dust.angle_min = 12.0
			dust.angle_max = 66.0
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
		_add_particles(dust)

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
		var colour := Color(0.107,0.059,0.051,0.151) if side < 0.0 else Color(0.46,0.075,0.05,0.275)
		var ramp := Gradient.new()
		ramp.colors = PackedColorArray([Color(colour,0.0),colour,Color(colour.lightened(0.1),0.0)])
		ramp.offsets = PackedFloat32Array([0.0,0.22,1.0])
		smoke.color_ramp = ramp
		_add_particles(smoke)

func _grains() -> void:
	# Countless sand grains hanging in the dust: most dark, some glinting in the firelight, as
	# the cover's dust is peppered with tiny orange sparks of sand.
	var grain := QuadMesh.new()
	grain.size = Vector2(0.012,0.016)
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
	spray.size = Vector2(0.013,0.018)
	var silt := lit.duplicate() as StandardMaterial3D
	silt.render_priority = 1
	spray.material = silt
	var scatter := Gradient.new()
	scatter.colors = PackedColorArray([Color("110907"),Color("47231a"),Color("db7845"),Color("ffc382")])
	scatter.offsets = PackedFloat32Array([0.0,0.493,0.853,1.0])
	# [centre, extents, amount, tint or null for foreground spray]
	var clouds := [
		[Vector3(2.4,0.35,-3.2),Vector3(0.7,0.35,1.0),500,Color(1.0,0.55,0.2)],
		[Vector3(-2.4,0.35,-3.4),Vector3(0.7,0.35,1.0),400,Color(1.0,0.55,0.2)],
		[Vector3(2.8,0.6,-0.5),Vector3(0.7,0.6,3.0),500,Color(1.0,0.6,0.25)],
		[Vector3(0.25,0.1,-5.52),Vector3(2.9,0.065,0.61),1608,null],
		[Vector3(1.54,0.31,-4.22),Vector3(0.526,0.233,0.38),842,null],
		[Vector3(-1.54,0.31,-4.22),Vector3(0.526,0.233,0.38),842,null],
		[Vector3(2.38,0.447,-4.63),Vector3(0.535,0.337,0.39),790,null],
		[Vector3(0.49,0.208,-4.26),Vector3(0.614,0.15,0.21),710,null],
		[Vector3(1.4,0.517,-4.006),Vector3(0.412,0.213,0.12),541,null],
		[Vector3(2.352,0.847,-4.283),Vector3(0.427,0.241,0.338),528,null],
		[Vector3(-1.45,0.434,-4.071),Vector3(0.41,0.187,0.195),555,null],
		# Crumbs at the crest of the wave, crossing the lit edge.
		[Vector3(2.393,1.08,-3.538),Vector3(0.289,0.257,0.49),249,null]]
	for spec in clouds:
		var grains := CPUParticles3D.new()
		var near_spray: bool = spec[3] == null
		grains.mesh = spray if near_spray else grain
		grains.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		grains.amount = int(spec[2]*(0.596 if near_spray else 0.424))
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
			grains.local_coords = true
			grains.direction = Vector3(0.41*signf(grains.position.x),0.94,-0.63)
			grains.gravity = Vector3(0,-3.8,0)
			grains.initial_velocity_max = 2.09
			grains.scale_amount_max = 2.893
			if grains.position.y > 1.0:
				grains.direction = Vector3(0.81,1.0,0.35)
				grains.initial_velocity_max = 2.211
				grains.scale_amount_max = 2.382
				grains.color = Color(0.51,0.354,0.295,0.772)
			elif grains.position.z < -5.0:
				# The front lip of the cloud skims the ground. Dark grit
				# in silhouette breaks up this low stripe of reflected fire.
				grains.scale_amount_max = 3.72
				grains.direction = Vector3(-0.23,0.495,-0.82)
				grains.initial_velocity_max = 1.59
				grains.color = Color(0.36,0.28,0.27,1)
			grains.lifetime = 1.06
			grains.preprocess = grains.lifetime
		_add_particles(grains)
	# Light ash drifts across the backlight, above the heavier sand.
	var ash := CPUParticles3D.new()
	ash.mesh = grain
	ash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ash.amount = 56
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
	_add_particles(ash)
	# Spend twelve of the ash particles on soft foreground cinders.
	var sparks := CPUParticles3D.new()
	sparks.mesh = grain
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.amount = 12
	sparks.local_coords = true
	sparks.lifetime = 3.7
	sparks.preprocess = 3.7
	sparks.position = Vector3(0.46,0.49,-6.9)
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	sparks.emission_box_extents = Vector3(2.43,0.48,1.46)
	sparks.direction = Vector3(-0.79,1.0,0.04)
	sparks.spread = 22.0
	sparks.gravity = Vector3(0.09,-0.13,0.0)
	sparks.initial_velocity_min = 0.65
	sparks.initial_velocity_max = 1.29
	sparks.scale_amount_min = 1.1
	sparks.scale_amount_max = 2.45
	var glimmer := Gradient.new()
	glimmer.colors = PackedColorArray([Color(1,0.32,0.09,0),Color(1,0.58,0.22,0.57),Color(0.99,0.36,0.11,0.32),Color(0.57,0.15,0.05,0)])
	glimmer.offsets = PackedFloat32Array([0.0,0.28,0.52,1.0])
	sparks.color_ramp = glimmer
	_add_particles(sparks)

func _mud_spray() -> void:
	var crumbled := puff_material.duplicate() as StandardMaterial3D
	crumbled.albedo_texture = _cloud_texture(true)
	crumbled.render_priority = 1
	# Wet earth sprayed off the front of each track as clumpy dark mist, as on the cover.
	# [centre, extents, direction]
	var sprays := [
		[Vector3(1.423,0.156,-3.95),Vector3(0.349,0.102,0.165),Vector3(0.35,0.35,-1.0)],
		[Vector3(-1.45,0.25,-3.95),Vector3(0.35,0.15,0.15),Vector3(-0.35,0.35,-1.0)],
		[Vector3(2.0,0.3,-2.6),Vector3(0.15,0.25,1.0),Vector3(1.0,0.6,-0.4)],
		[Vector3(0.967,0.417,-4.295),Vector3(0.281,0.127,0.138),Vector3(-0.454,0.778,-0.707)],
		[Vector3(-0.847,0.381,-4.173),Vector3(0.262,0.149,0.271),Vector3(0.29,0.661,-0.851)],
		[Vector3(2.062,0.537,-4.243),Vector3(0.226,0.131,0.441),Vector3(0.67,0.699,-0.592)],
		[Vector3(0.0,0.087,-5.853),Vector3(2.15,0.029,0.39),Vector3(-0.11,0.37,-0.86)],
		[Vector3(1.447,0.364,-4.401),Vector3(0.239,0.085,0.177),Vector3(-0.418,0.743,-0.874)],
		[Vector3(-1.323,0.556,-4.329),Vector3(0.256,0.112,0.226),Vector3(0.42,0.67,-0.9)],
		[Vector3(2.274,0.279,-4.84),Vector3(0.261,0.121,0.24),Vector3(0.19,0.642,-0.57)]]
	for spec in sprays:
		var spray := CPUParticles3D.new()
		var clump := QuadMesh.new()
		var broken: bool = spec[0].z < -4.0
		var foreground: bool = spec[0].z < -5.0
		var backlit: bool = spec[0].x > 2.0 or foreground
		clump.size = Vector2(0.24,0.24)
		if broken:
			clump.size = Vector2.ONE*(0.33 if backlit else 0.37)
		clump.material = crumbled if broken else puff_material
		spray.mesh = clump
		spray.amount = (182 if foreground else 69) if broken else 85
		spray.local_coords = true
		spray.lifetime = 1.0
		spray.preprocess = 1.0
		spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		spray.emission_box_extents = spec[1]
		spray.position = spec[0]
		spray.direction = spec[2]
		spray.spread = 38.0
		spray.gravity = Vector3(0,-4.0,0)
		spray.initial_velocity_min = 0.24 if broken else 1.0
		spray.initial_velocity_max = (1.41 if foreground else 2.31) if broken else 3.3
		spray.angle_min = -180.0
		spray.angle_max = 180.0
		spray.scale_amount_min = 0.5
		spray.scale_amount_max = 1.696 if broken else 1.6
		var ramp := Gradient.new()
		ramp.colors = PackedColorArray([Color(0.16,0.1,0.07,0.0),Color(0.24,0.13,0.075,0.82),Color(0.54,0.29,0.13,0.0)])
		ramp.offsets = PackedFloat32Array([0.0,0.12,1.0])
		if broken:
			# Drier fragments catch the backlight at the edge of the wake.
			# Keep the wet spray in shadow until it clears the track.
			var clay := Color(0.188,0.128,0.115,0.842)
			if spray.position.x>1.2 and not backlit:
				# Fresh, dark fragments in front of the brighter fan of dust.
				clay = Color(0.097,0.067,0.064,0.812)
			if backlit:
				clay = Color(0.269,0.186,0.142,0.719) if foreground else Color(0.387,0.241,0.155,0.668)
			var sun := Color(0.691,0.464,0.378,0.0)
			ramp.colors = PackedColorArray([Color(clay,0.056),clay,Color(clay.lerp(sun,0.091),clay.a*0.635),sun])
			ramp.offsets = PackedFloat32Array([0.0,0.121,0.297,0.814])
		spray.color_ramp = ramp
		spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_add_particles(spray)

# A broken handful of earth, shared by the foreground and the spray.
# Recompute the facet normals after breaking the regular sphere profile.
# What the tracks throw is torn earth: deep bites out of it, and every face its own shade of wet or dry soil.
func _clod(radius: float, torn := false) -> ArrayMesh:
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius*1.51
	shape.radial_segments = 9 if torn else 6
	shape.rings = 5 if torn else 3
	var pieces := shape.surface_get_arrays(0)
	var lumps: PackedVector3Array = pieces[Mesh.ARRAY_VERTEX]
	for i in lumps.size():
		var p := lumps[i]
		var u := p/radius
		lumps[i] = p*(0.974+0.22*sin(u.dot(Vector3(4.21,9.37,3.06))))
		lumps[i].x += 0.19*p.y
		lumps[i].z += 0.18*p.x
		if torn: lumps[i] *= 0.9+0.3*sin(u.dot(Vector3(5.3,3.1,-2.7)))*sin(u.dot(Vector3(2.9,-4.3,6.7)))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var indices: PackedInt32Array = pieces[Mesh.ARRAY_INDEX]
	for i in range(0,indices.size(),3):
		var a := lumps[indices[i]]
		var b := lumps[indices[i+1]]
		var c := lumps[indices[i+2]]
		var face := (c-a).cross(b-a)
		if face.length_squared()<1e-16: continue
		# Round the wet edges without losing the broken facets. A
		# perfectly flat normal makes each crumb flash as it tumbles.
		face = face.normalized()
		if torn: st.set_color(Color.WHITE*(0.30+0.70*absf(sin((a+b+c).dot(Vector3(23.1,17.7,31.3))/radius))))
		for v: Vector3 in [a,b,c]:
			var outward := (v*Vector3(1.0,1.65,1.0)).normalized()
			st.set_normal(outward.lerp(face,0.6 if torn else 0.39).normalized())
			st.add_vertex(v)
	return st.commit()

func _debris() -> void:
	# Earth flung up by the tracks: small dark clods arcing out and falling back.
	var chunk := _clod(0.0127,true)
	var earth := StandardMaterial3D.new()
	earth.albedo_color = Color("2b241f")
	earth.roughness = 1.0
	earth.metallic_specular = 0.12
	earth.vertex_color_use_as_albedo = true
	chunk.surface_set_material(0,earth)
	var soil := Gradient.new()
	soil.colors = PackedColorArray([Color("3c302e"),Color("b5a59a"),Color.WHITE])
	# [centre, extents, direction]: along each track run, and ahead of each idler where the
	# tracks throw earth toward the camera.
	var throws := [
		[Vector3(1.6,0.3,0.4),Vector3(0.3,0.2,2.8),Vector3(0.6,1.0,0.7)],
		[Vector3(-1.6,0.3,0.4),Vector3(0.3,0.2,2.8),Vector3(-0.6,1.0,0.7)],
		[Vector3(1.434,0.405,-4.036),Vector3(0.364,0.178,0.24),Vector3(0.52,1.0,-0.8)],
		[Vector3(-1.434,0.405,-4.036),Vector3(0.364,0.178,0.24),Vector3(-0.52,1.0,-0.8)],
		[Vector3(0.0,0.15,-4.2),Vector3(2.2,0.1,0.3),Vector3(0.0,0.7,-1.0)],
		[Vector3(2.8,0.2,-2.5),Vector3(0.5,0.15,1.5),Vector3(0.8,0.8,-0.4)],
		[Vector3(2.274,0.614,-5.075),Vector3(0.404,0.235,0.192),Vector3(0.48,0.598,-0.35)],
		[Vector3(0.136,0.081,-6.07),Vector3(1.865,0.039,0.194),Vector3(-0.025,0.22,-0.93)]]
	for spec in throws:
		var debris := CPUParticles3D.new()
		debris.name = "Clods%d" % _particles.size()
		debris.mesh = chunk
		debris.color_initial_ramp = soil
		debris.local_coords = spec[0].z < -3.0
		debris.amount = 341 if debris.local_coords else 153
		debris.lifetime = 1.4
		debris.preprocess = 1.4
		debris.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		debris.emission_box_extents = spec[1]
		debris.position = spec[0]
		if debris.position.z > -5.0: _stones.append(debris)
		debris.direction = spec[2]
		debris.spread = 41.0
		debris.gravity = Vector3(0,-9.8,0)
		debris.initial_velocity_min = 1.5
		debris.initial_velocity_max = 3.8
		# Rotate the mesh itself. Billboard spin alone leaves each
		# airborne clod in the same orientation.
		debris.particle_flag_rotate_y = true
		debris.angle_min = -180.0
		debris.angle_max = 180.0
		debris.angular_velocity_min = -558.0
		debris.angular_velocity_max = 539.0
		debris.scale_amount_min = 0.25
		debris.scale_amount_max = 2.16 if debris.local_coords else 1.71
		# Shorter, lower arcs just in front of the translucent spray.
		if debris.position.z < -5.0:
			debris.amount = 403 if debris.position.z < -6.0 else 116
			debris.initial_velocity_min = 0.44
			debris.initial_velocity_max = 1.93
			debris.gravity = Vector3(0,-5.4,0)
			debris.lifetime = 0.79
			debris.preprocess = debris.lifetime
			debris.scale_amount_max = 1.94 if debris.position.z < -6.0 else 1.45
		debris.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_add_particles(debris)
