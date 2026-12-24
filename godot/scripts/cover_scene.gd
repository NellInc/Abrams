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
var _track_dust: Array[CPUParticles3D] = []
var _stones: Array[CPUParticles3D] = []

var environment: Environment
var _particles: Array[CPUParticles3D] = []
var _dust_tiles: Array[ImageTexture] = []
var _dust_shader: Shader
var _thrown := []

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
var _dirt_material: ShaderMaterial
var _beam_material: ShaderMaterial
var _lamp_mount: Node3D
const FINISH := "res://assets/cover_finish_v1.json"
const FINISH_SHA := "b2b289c8ea6172f8b15eb72399ff7cb5bbe86a110092a6765a8fada50cd307f5"
var _finish: Dictionary = {}
var _dressed: Node3D
var _print: CanvasLayer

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
	art.tooth = _tooth()
	# Patches of slightly different tone, one value to a cell.
	var cells := FastNoiseLite.new()
	cells.seed = 1988
	cells.noise_type = FastNoiseLite.TYPE_CELLULAR
	cells.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	cells.fractal_type = FastNoiseLite.FRACTAL_NONE
	cells.frequency = 0.22
	var tones := cells.get_seamless_image(64,64)
	tones.generate_mipmaps()
	art.tones = ImageTexture.create_from_image(tones)
	return art

# The hero's anti-slip coat as a wrapped height map: short raised strokes on faint grit.
# A few strokes end in bare metal (white) and a few pits go through to the primer (black).
static func _tooth() -> ImageTexture:
	const SIDE := 256
	const ROW := 20
	var grit := FastNoiseLite.new()
	grit.seed = 1988
	grit.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	grit.fractal_type = FastNoiseLite.FRACTAL_NONE
	grit.frequency = 0.17
	var soft := grit.get_seamless_image(SIDE,SIDE)
	soft.adjust_bcs(1.0,0.18,1.0)
	var height := soft.get_data()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	var dab := func(at: Vector2, reach: int, level: Callable) -> void:
		var cell := Vector2i(at.floor())
		for y in range(cell.y-reach,cell.y+reach+2):
			for x in range(cell.x-reach,cell.x+reach+2):
				var i := posmod(y,SIDE)*SIDE+posmod(x,SIDE)
				height[i] = clampi(level.call(Vector2(x-at.x,y-at.y).length_squared(),height[i]),0,255)
	for stroke in ROW*ROW:
		var at := Vector2(stroke%ROW+rng.randf(),stroke/ROW+rng.randf())*SIDE/ROW
		var turn := rng.randf()*TAU
		var bend := rng.randf_range(-0.16,0.16)
		var steps := rng.randi_range(6,20)
		var tall := 118.0*lerpf(0.10,1.0,pow(rng.randf(),1.5))
		for step in steps:
			# Strokes taper to a point at both ends.
			var crest := tall*minf(1.0,minf(step+1,steps-step)/maxf(2.0,0.36*steps))
			var cell := Vector2i(at.floor())
			for y in range(cell.y-1,cell.y+3):
				for x in range(cell.x-1,cell.x+3):
					var near := 1.0-Vector2(x-at.x,y-at.y).length_squared()/3.4
					if near <= 0.0: continue
					var i := posmod(y,SIDE)*SIDE+posmod(x,SIDE)
					height[i] = maxi(height[i],mini(238,int(120.0+crest*near)))
			at += Vector2.from_angle(turn)*1.45
			turn += bend
			bend += rng.randf_range(-0.03,0.03)
		if stroke%16 == 0:
			var bright := rng.randf_range(0.9,1.5)
			dab.call(at,3,func(d: float, was: int) -> int: return maxi(was,int(255.0*clampf(2.1-sqrt(d)/bright,0.0,1.0))))
		elif stroke%44 == 7:
			var deep := rng.randf_range(1.0,1.9)
			dab.call(at,3,func(d: float, was: int) -> int: return mini(was,int(255.0*clampf(sqrt(d)/deep-0.6,0.0,1.0))))
	var coat := Image.create_from_data(SIDE,SIDE,false,Image.FORMAT_L8,height)
	coat.generate_mipmaps()
	return ImageTexture.create_from_image(coat)

# Anchor a fine, stationary paper grain to the cover frame. Diffuse
# only the scene beneath the controls, with a broader stroke in the mud.
const PRINT_SHADER := """shader_type canvas_item;
render_mode unshaded;
uniform sampler2D scene : hint_screen_texture, filter_linear, repeat_disable;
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
 float brush=noise(paper*vec2(0.137,0.257));
 float dirt=smoothstep(0.681,0.959,p.y);
 vec2 q=(vec2(brush,noise(paper*vec2(0.212,0.14)+50.4))-0.5)*px*(2.63*dirt);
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
 vec3 wash=mix(c,nearby,0.10+0.06*dirt);
 wash+=(0.12+0.08*relief)*clamp(wash-lit,vec3(-0.20),vec3(0.20));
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
 float glint=smoothstep(0.10,0.28,max(span,abs(lum-dot(ring,luma))));
 wash=mix(wash,mix(tent,ring,0.46),glint);
 wash+=vec3(0.129,0.081,0.057)*max(lit-wash,vec3(0.0));
 // Ink is never quite pure: the cover's blacks are a warm, faintly mottled
 // brown, and its reds hold a little green and blue.
 vec3 rest=vec3(0.046,0.024,0.025+0.028*wash.r);
 wash+=rest*exp(-wash*vec3(14.0,9.0,14.0))*(0.80+0.40*brush);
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

# The painted sky on a coarse grid, carried by rolling smoke: thirteen colours across the widest
# frame, seven from its top edge down to the horizon. They allow for the smoke's own light and
# shade and the haze in front of it, so that the picture, over time, has the cover's colours.
const SKY_WASH := [
	"120c0d 1a0d0d 330f0c 8e1a0b ff360d cf1309 821608 b0170b 711009 490e0a 570d08 79120b a8160f",
	"150c0c 240e0c 4e130b b4280a ff5905 e42808 c10e08 cc1e0d 63130a 3d0f0c 490e0a 7d130d 420e09",
	"190d0b 30100b 6c180b cc350b ff4707 ff3d0c ff280d bc2514 772011 3c130d 290d0d 2b0807 68120d",
	"1b0d0a 38110a 761b0b c4280b c70e0e c21410 db2910 ff3117 8f2517 571a0e 40110c 240e0f 200c0b",
	"1c0d0a 3a120a 7c1f0b d0310c dc220c c61b0c d43011 e23713 ff5929 ff3617 702e1a 401312 1c0808",
	"200e0a 42150b 902a0c e2440e ff710e e02911 af230f cc3313 e04a1c ce4d18 9a351a 901b0f 140c0b",
	"24110b 48180c 98320e e4500f ff6d11 ec380e cc3010 b83012 a03418 6a2214 38140d 5f100d 3b0c11"]

static func _sky_wash() -> ImageTexture:
	var wash := Image.create(13,SKY_WASH.size(),false,Image.FORMAT_RGB8)
	for y in SKY_WASH.size():
		var row: PackedStringArray = SKY_WASH[y].split(" ")
		for x in 13: wash.set_pixel(x,y,Color(row[x]))
	return ImageTexture.create_from_image(wash)

const SKY_SHADER := """shader_type sky;
#include "res://scripts/pc_shader_math.gdshaderinc"
uniform sampler2D palette : filter_linear, repeat_disable;
uniform sampler2D smoke_plate : filter_linear_mipmap, repeat_disable;
uniform bool has_smoke = false;
uniform mat3 gate;
uniform float atmosphere_time = 14.0;
float hash(vec2 p){vec3 p3=fract(vec3(p.xyx)*0.1031);p3+=dot(p3,p3.yzx+33.33);return fract((p3.x+p3.y)*p3.z);}
float noise(vec2 p){vec2 i=floor(p);vec2 f=fract(p);vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);return mix(mix(hash(i),hash(i+vec2(1.0,0.0)),u.x),mix(hash(i+vec2(0.0,1.0)),hash(i+vec2(1.0,1.0)),u.x),u.y);}
const mat2 TURN=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
float smoke3(vec2 p){float v=0.5*noise(p);p=TURN*p*2.03+vec2(1.7,9.2);v+=0.25*noise(p);p=TURN*p*2.01+vec2(8.3,2.8);v+=0.125*noise(p);return v/0.875;}
float smoke6(vec2 p){float v=0.0;float a=0.5;for(int i=0;i<6;i++){v+=a*noise(p);p=TURN*p*2.04+vec2(1.7,9.2);a*=0.54;}return v/1.06;}
vec3 wash(vec2 p){
 vec2 at=clamp(vec2((p.x+525.0)/130.4,p.y/75.0),vec2(0.0),vec2(12.0,6.0));
 vec2 i=floor(at),f=fract(at);
 f=f*f*(3.0-2.0*f);
 return texture(palette,(i+f+0.5)/vec2(13.0,7.0)).rgb;
}
// Real billows, evened out: how much brighter each fold is than the cloud around it.
float fold(vec2 at){
 vec3 k=vec3(0.45,0.50,0.05);
 float here=dot(texture(smoke_plate,at).rgb,k);
 float round=dot(textureLod(smoke_plate,at,6.0).rgb,k);
 return here/(round+0.06);
}
// Two overlapping passes hide the return of a cloud that never stops rising.
float billows(vec2 at,float t){
 float a=fract(t),b=fract(t+0.5);
 vec2 drift=vec2(-0.02,0.06);
 float w=abs(2.0*a-1.0);
 return mix(fold(at+drift*(a-0.5)),fold(at+vec2(0.37,0.11)+drift*(b-0.5)),w);
}
float band(vec2 p,vec2 a,vec2 b,float w){vec2 d=b-a;p-=a+d*clamp(dot(p-a,d)/dot(d,d),0.0,1.0);return pc_gaussian(length(p)/w);}
vec3 smoke_sky(vec2 p,float t){
 vec2 q=p/230.0;
 vec2 rise=vec2(0.010,0.036)*t;
 vec2 roll=vec2(smoke3(q*1.3+rise*0.6),smoke3(q*1.3+vec2(5.2,1.3)+rise*0.7))-0.5;
 vec2 at=q*3.1+roll*0.9+rise*1.6;
 float body=smoke6(at);
 float lee=smoke6(at+vec2(-0.17,0.11));
 float lit=clamp(0.5+2.3*(body-lee),0.0,1.0);
 float torn=smoke6(at*1.3+vec2(4.1,8.8));
 vec2 tear=vec2(body,torn)-0.5;
 vec3 c=wash(p+roll*vec2(120.0,88.0)+tear*vec2(112.0,88.0));
 float cloud=!has_smoke ? 1.0 : billows(vec2(0.18,0.10)+(p+vec2(525.0,0.0)+roll*60.0)/vec2(1890.0,945.0),t*0.021);
 float heat=clamp(dot(c,vec3(0.9,0.6,0.0))-0.10,0.0,1.0);
 // The far side burns in scraps, so the gun stands against red and black by turns.
 float broken=smoothstep(560.0,820.0,p.x)*(1.0-0.5*smoothstep(230.0,330.0,p.y));
 c*=mix(0.76,0.50,broken)+mix(0.26,0.56,broken)*clamp(cloud,0.0,1.9);
 c*=0.87+0.26*lit;
 c*=0.86+0.29*smoothstep(0.28,0.72,body);
 // Hot gas shows through the thinnest folds.
 float open=smoothstep(0.50,0.72,torn)*smoothstep(0.42,0.95,lit);
 c+=vec3(0.11,0.066,0.012)*open*heat;
 // Below the gun the cloud breaks up small: scraps of red over soot.
 vec2 e=p+roll*vec2(64.0,44.0)+tear*vec2(120.0,92.0);
 float scraps=smoothstep(640.0,790.0,e.x)*smoothstep(170.0,290.0,e.y);
 float scrap=smoke6(at*2.9+vec2(2.0,5.0)+0.9*tear);
 c*=mix(vec3(1.0),vec3(1.0,0.84,0.84)*(0.36+1.08*smoothstep(0.29,0.73,scrap)),0.88*scraps);
 // There it tears open in ragged bands over buried coals.
 float coal=0.56*band(e,vec2(800.0,266.0),vec2(1016.0,290.0),36.0)+0.84*band(e,vec2(746.0,344.0),vec2(846.0,376.0),48.0)
           +1.12*band(e,vec2(884.0,376.0),vec2(958.0,410.0),40.0)+0.52*band(e,vec2(842.0,432.0),vec2(930.0,452.0),32.0);
 coal=min(coal,1.15);
 coal*=0.88+0.12*sin(t*1.9+5.0*body);
 float knots=smoke6(at*2.7+vec2(3.9,11.5)+1.1*tear);
 float crumbs=smoke3(at*7.3+vec2(3.0,6.0)+1.4*tear);
 float open_fold=smoothstep(0.34,0.68,knots);
 c*=1.0-0.30*clamp(coal,0.0,1.0)*(1.0-open_fold);
 c+=vec3(0.40,0.034,0.016)*coal*(0.18+0.82*open_fold)*(0.62+0.38*lit);
 c+=vec3(0.74,0.105,0.034)*coal*coal*smoothstep(0.44,0.72,knots)*(0.45+1.10*smoothstep(0.34,0.70,crumbs));
 // At the root of the gun the fire stands close behind the dust.
 c+=vec3(0.24,0.070,0.022)*band(e,vec2(704.0,362.0),vec2(764.0,336.0),22.0)*(0.35+0.85*open_fold);
 // Fine threads of flame run through the scraps, thickest over the coals.
 float thread=pow(1.0-abs(2.0*crumbs-1.0),7.0)*smoothstep(0.32,0.66,scrap);
 c+=vec3(0.27,0.024,0.011)*thread*(0.30*scraps+0.90*min(coal,1.0))*(0.30+0.70*lit);
 // Printed soot is never quite black.
 c+=vec3(0.006,0.026,0.024)*(1.0-smoothstep(0.10,0.78,c.r));
 return c;
}

// Sparks ride up with the smoke, in cover pixels. Each breathes on the scene's own clock.
float sparks(vec2 p,float t,float size,float seed){
 vec2 q=p/size+vec2(0.45*sin(p.y*0.011+t*0.6+seed),t*0.42);
 vec2 cell=floor(q),f=fract(q);
 float pick=hash(cell+seed*13.7);
 if(pick<0.957)return 0.0;
 float a=hash(cell+vec2(17.3,9.1)+seed*7.1),b=hash(cell+vec2(4.9,29.4)+seed*3.3);
 vec2 o=f-vec2(0.22+0.56*a,0.22+0.56*b);
 float d=length(vec2(o.x+0.45*o.y,o.y*0.67))*size;
 return (1.0-smoothstep(0.35,1.5+0.9*a,d))*(0.62+0.38*sin(t*(4.5+a*5.0)+b*6.283));
}
""" + LOW_DUST + """
void sky(){
 // Back through the title lens, so the cloud is painted in the cover's own pixels.
 vec3 v=EYEDIR*gate;
 float w=max(-v.z,0.05);
 vec2 p=vec2(535.8+2954.0*v.x/w,214.1-2954.0*v.y/w);
 float t=atmosphere_time;
 // The smoke starts at a moment when its clouds stand most like the painted ones.
 vec3 c=smoke_sky(p,t+30.0);
 float glint=sparks(p,t,58.0,1.0)+0.8*sparks(p,t,34.0,2.7)+0.6*sparks(p+vec2(0.0,t*9.0),t,21.0,5.3);
 c+=vec3(0.62,0.30,0.10)*glint*smoothstep(-40.0,140.0,p.y);
 // The set's far edge dissolves in the same drifting bank as the soil.
 if(EYEDIR.y<0.047){
  vec4 cloud=low_dust(EYEDIR,t);
  c=mix(cloud.rgb,c,smoothstep(-0.017,0.004+0.029*(cloud.a-0.5),EYEDIR.y));
 }
 COLOR=c;
}"""

const DIRT_SHADER := """shader_type spatial;
uniform sampler2D relief_tile : filter_linear_mipmap_anisotropic, repeat_enable;
#include "res://scripts/cover_finish.gdshaderinc"
uniform bool has_finish = false;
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
// Broken earth as a height: rounded lumps with dark creases between them.
float earth(vec2 q,vec3 weight){
 float h=0.5;
 if(weight.x>0.0)h+=(abs(2.0*noise(q*7.0)-1.0)-0.38)*0.62*weight.x;
 if(weight.y>0.0)h+=(abs(2.0*noise(mat2(vec2(0.8,0.6),vec2(-0.6,0.8))*q*17.0+5.2)-1.0)-0.38)*0.46*weight.y;
 if(weight.z>0.0)h+=(abs(2.0*noise(mat2(vec2(0.28,0.96),vec2(-0.96,0.28))*q*41.0+1.7)-1.0)-0.38)*0.30*weight.z;
 return h;
}
void fragment(){
 vec2 p=world.xz;
 // Seen from this low, round clods would close up into bright streaks, like water.
 // The pattern is drawn out along the line of sight, so a lump stands as tall as it is wide.
 vec2 q=p*vec2(1.0,0.19);
 float broad=noise(q*0.9+9.0)*0.62+noise(q*2.6+3.4)*0.38;
 // Average unresolved soil back to its mean before it drives the colour.
 float span=length(vec2(length(dFdx(q)),length(dFdy(q))));
 vec3 weight=1.0-smoothstep(vec3(0.38),vec3(1.10),span*vec3(7.0,17.0,41.0));
 float height=earth(q,weight);
 float lane=1.0-smoothstep(0.24,0.40,abs(abs(p.x)-1.45));
 // The fire stands behind the field: it lights each crest where the ground drops away beyond.
 float beyond=earth(q+vec2(-0.006,0.017),weight);
 float lit=clamp((height-beyond)*2.6,0.0,1.0);
 float hollow=clamp((beyond-height)*2.2,0.0,1.0);
 float crest=smoothstep(0.34,0.92,height+0.42*(broad-0.5)-0.10*lane);
 vec3 soil=mix(vec3(0.120,0.079,0.056),vec3(0.300,0.206,0.146),crest);
 soil*=(1.0+0.85*lit)*(1.0-0.55*hollow);
 if(has_finish){
  // The same baked clay as the mud on the tank keeps the two of a piece.
  vec3 clay=finish_sample(q*vec2(0.21,0.42)+0.36,0.5);
  soil*=0.70+0.75*clamp(clay.r*1.25,0.0,1.0);
 }
 // The hull screens the firelight. This footprint follows the cover rig,
 // while soil detail stays in world space as the surface travels beneath it.
 float shade=(1.0-smoothstep(1.28,2.15,abs(world.x)))*(1.0-smoothstep(3.35,4.45,abs(local_z)));
 float skirt=(1.0-smoothstep(0.24,0.60,abs(abs(p.x)-1.45)))*(1.0-smoothstep(2.91,3.84,abs(local_z)));
 float footprint=lane*(1.0-smoothstep(3.32,4.23,abs(local_z)));
 float shelter=max(0.80*shade,max(skirt,0.83*footprint));
 ALBEDO=clamp(soil,0.0,1.0)*(1.0-0.42*shelter);
 ROUGHNESS=0.97;
 SPECULAR=0.0;
 AO=1.0-0.86*shelter;
 IRRADIANCE=vec4(0.250,0.190,0.165,1.0);
 float glow=smoothstep(-4.0,5.0,world.x)*0.55+0.45;
 EMISSION=vec3(0.170,0.078,0.036)*lit*crest*glow*(1.0-shelter);
 vec3 ray=normalize(world-CAMERA_POSITION_WORLD);
 if(ray.y>-0.064){
  vec4 cloud=low_dust(ray,atmosphere_time);
  float mist=smoothstep(-0.043-0.021*cloud.a,-0.027,ray.y);
  ALBEDO*=1.0-mist;
  IRRADIANCE*=1.0-mist;
  EMISSION=mix(EMISSION,cloud.rgb,mist);
 }
}"""

# Recycle whole clods behind the tank; the wrap stays outside the camera view.
const EARTH_MOTION_SHADER := """shader_type spatial;
uniform float travel_distance = 0.0;
uniform vec4 soil : source_color = vec4(0.475,0.38,0.278,1.0);
varying float lift;
varying vec3 crumb;
float hash(vec3 p){p=fract(p*0.1031);p+=dot(p,p.zyx+31.32);return fract((p.x+p.y)*p.z);}
float grain(vec3 p){
 vec3 i=floor(p);vec3 f=fract(p);f=f*f*(3.0-2.0*f);
 return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x),mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x),f.y),
  mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x),mix(hash(i+vec3(0,1,1)),hash(i+vec3(1,1,1)),f.x),f.y),f.z);
}
void vertex(){
 float local_z=MODEL_MATRIX[3].z+travel_distance;
 float shift=mod(local_z+travel_distance+12.0,20.0)-12.0-local_z;
 lift=(MODEL_MATRIX*vec4(VERTEX,1.0)).y;
 crumb=mat3(MODEL_MATRIX)*VERTEX*62.0+MODEL_MATRIX[3].xyz*vec3(9.0,0.0,0.0);
 VERTEX+=inverse(mat3(MODEL_MATRIX))*vec3(0.0,0.0,shift);
}
void fragment(){
 // Damp crumbling earth, broken small; firelight lies along the upper edges.
 vec3 n=normalize((INV_VIEW_MATRIX*vec4(NORMAL,0.0)).xyz);
 float broken=0.62*grain(crumb)+0.38*grain(crumb*2.7+4.0);
 float top=smoothstep(0.20,0.95,n.y+0.9*(broken-0.5));
 float seat=smoothstep(0.012,0.060,lift);
 ALBEDO=soil.rgb*COLOR.rgb*mix(0.55,1.25,top)*(0.55+0.90*broken);
 ROUGHNESS=0.96;
 SPECULAR=0.0;
 AO=mix(0.25,1.0,seat);
 IRRADIANCE=vec4(mix(vec3(0.060,0.036,0.027),vec3(0.360,0.275,0.235),0.5+0.5*n.y),1.0);
 float facet=clamp(dot(NORMAL,VIEW),0.0,1.0);
 EMISSION=vec3(0.36,0.175,0.085)*pow(1.0-facet,2.6)*smoothstep(-0.05,0.55,n.y)*seat*(0.5+broken);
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
	_sky_material.set_shader_parameter("gate",Basis.from_euler(CAMERA_ROT,EULER_ORDER_YXZ))
	_sky_material.set_shader_parameter("palette",_sky_wash())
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
	key.shadow_normal_bias = 0.71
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
	rim.light_cull_mask = 1
	add_child(rim)
	# A restrained cool bounce keeps the gun and shaded armour dimensional.
	var bounce := DirectionalLight3D.new()
	bounce.rotation_degrees = Vector3(-22,-123,0)
	bounce.light_color = Color("a2c7ff")
	bounce.light_energy = 0.46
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
	_mud_sheets()
	_debris()
	_grains()
	_firelight()

# Set the seed before entering the tree. Preprocessing can populate
# a whole plume on entry, including when the opening pose is frozen.
func _add_particles(particles: CPUParticles3D) -> void:
	particles.use_fixed_seed = true
	particles.seed = 1988+_particles.size()*7919
	# The dust shader reads this as each puff's own patch of noise.
	particles.anim_offset_max = 1.0
	_particles.append(particles)
	add_child(particles)

# The glow of the headlamps in the dust, and their practical beams.
func _lamp_glow() -> void:
	_lamp_mount = Node3D.new()
	_lamp_mount.position.y = RIDE_HEIGHT
	add_child(_lamp_mount)
	var glow := GradientTexture2D.new()
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5,0.5)
	glow.fill_to = Vector2(1.0,0.5)
	glow.gradient = Gradient.new()
	glow.gradient.colors = PackedColorArray([Color(1.0,0.60,0.20,0.05),Color(1.0,0.50,0.12,0.12),Color(1.0,0.30,0.05,0.30),Color(1.0,0.26,0.04,0.10),Color(1.0,0.26,0.04,0.0)])
	glow.gradient.offsets = PackedFloat32Array([0.0,0.31,0.39,0.60,1.0])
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
	glacis_bounce.light_cull_mask = 1
	_lamp_mount.add_child(glacis_bounce)

func _print_finish() -> void:
	_print = CanvasLayer.new()
	_print.layer = 0
	add_child(_print)
	var shader := Shader.new()
	shader.code = PRINT_SHADER
	var surface := ShaderMaterial.new()
	surface.shader = shader
	var paper := ColorRect.new()
	paper.color = Color.TRANSPARENT
	paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	paper.material = surface
	_print.add_child(paper)
	paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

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

func _ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(100,100)
	plane.subdivide_width = 150
	plane.subdivide_depth = 150
	_dirt_material = ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = DIRT_SHADER
	_dirt_material.shader = shader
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
	_earth_material = ShaderMaterial.new()
	var earth_shader := Shader.new()
	earth_shader.code = EARTH_MOTION_SHADER
	_earth_material.shader = earth_shader
	_earth_material.set_shader_parameter("soil",Color("5f4330"))
	# Clods lie in drifts, thick along the ruts and thin where the pads have pressed.
	var drift := FastNoiseLite.new()
	drift.seed = 12
	drift.frequency = 0.55
	drift.fractal_octaves = 3
	# [count, lateral range, size range, cuts]: a few lumps, then crumbs between the
	# tracks and across the field. All of them wrap across the same depth.
	var fields := [[900,Vector2(-6.0,10.0),Vector2(0.30,0.72),1],[7000,Vector2(-1.86,3.582),Vector2(0.07,0.30),0],
		[4000,Vector2(-6.0,10.0),Vector2(0.09,0.34),0]]
	for field in fields:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _clod(0.1,field[3])
		mm.instance_count = field[0]
		for i in range(mm.instance_count):
			var p := Vector3.ZERO
			for attempt in 6:
				p = Vector3(rng.randf_range(field[1].x,field[1].y),0.0,rng.randf_range(-12.0,8.0))
				if drift.get_noise_2d(p.x,p.z*1.4) > rng.randf_range(-0.42,0.30): break
			var s := lerpf(field[2].x,field[2].y,pow(rng.randf(),1.7))
			var tilt := Basis(Vector3(rng.randf_range(-1,1),0,rng.randf_range(-1,1)).normalized(),rng.randf_range(0.0,0.8))
			var basis := tilt*Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3(s*rng.randf_range(0.72,1.45),s*rng.randf_range(0.55,0.95),s))
			mm.set_instance_transform(i,Transform3D(basis,p+Vector3(0,0.022+0.030*s,0)))
			var dry := rng.randf() < 0.12
			mm.set_instance_color(i,Color(0.98,0.86,0.76) if dry else Color(0.40,0.33,0.29).lerp(Color(0.74,0.62,0.53),rng.randf()))
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		mm.custom_aabb = AABB(Vector3(-6.5,-0.3,-12.5),Vector3(17.0,1.5,21.0))
		node.material_override = _earth_material
		node.layers = GROUND_LAYER
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)

# Airborne earth. Each puff is cut from one of two endless noise tiles, so no two are
# alike and the sand in them keeps its own size however large the puff. `torn` picks a
# curling wisp over a soft bank; the random patch comes from the particle.
const DUST_SHADER := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform sampler2D billow_tile : filter_linear_mipmap, repeat_enable;
uniform sampler2D grit_tile : filter_linear_mipmap, repeat_enable;
uniform int torn = 0;
varying vec2 metres;
varying vec2 pick;
void vertex(){
 float size=length(MODEL_MATRIX[0].xyz);
 float turn=INSTANCE_CUSTOM.x;
 pick=fract(vec2(INSTANCE_CUSTOM.z*7.31+0.13,INSTANCE_CUSTOM.z*3.77+0.61));
 metres=VERTEX.xy*size;
 vec2 rolled=mat2(vec2(cos(turn),-sin(turn)),vec2(sin(turn),cos(turn)))*metres;
 vec4 middle=VIEW_MATRIX*vec4(MODEL_MATRIX[3].xyz,1.0);
 POSITION=PROJECTION_MATRIX*vec4(middle.xyz+vec3(rolled,0.0),1.0);
}
void fragment(){
 vec2 q=UV-0.5;
 float falloff=clamp(1.0-2.0*length(q),0.0,1.0);
 float n=texture(billow_tile,q*0.41+pick,1.2).r;
 float sand=texture(grit_tile,metres*0.62+pick.yx).r;
 float body;
 float shade;
 if(torn==1){
  // Sunlit tips with gaps between eddies.
  float curl=smoothstep(0.40,0.70,n+0.05*(sand-0.5));
  body=(0.16+0.84*curl)*smoothstep(0.0,0.90,falloff);
  shade=0.50+0.72*n+0.10*sand+0.12*curl;
 }else{
  // Lumpy banks: lit crowns over darker undersides, with a little sand in them.
  float lee=texture(billow_tile,q*0.41+pick+vec2(0.012,0.020),1.2).r;
  body=smoothstep(0.24,0.72,n+0.11*(sand-0.5))*pow(falloff,1.19);
  shade=(0.66+0.54*n)*(0.91+0.18*sand)+1.5*(n-lee);
 }
 // Ochre rather than rose: the cover's dust holds little blue.
 ALBEDO=COLOR.rgb*vec3(0.90,0.85,0.73)*clamp(shade,0.0,1.7);
 ALPHA=clamp(COLOR.a*body,0.0,1.0);
}"""

func _dust_material(torn: int, order := 0) -> ShaderMaterial:
	if _dust_tiles.is_empty():
		for spec in [[88,0.0275,5],[7,0.30,2]]:
			var noise := FastNoiseLite.new()
			noise.seed = spec[0]
			noise.frequency = spec[1]
			noise.fractal_octaves = spec[2]
			var tile := noise.get_seamless_image(512,512,false,false,0.1,false)
			tile.generate_mipmaps()
			_dust_tiles.append(ImageTexture.create_from_image(tile))
		_dust_shader = Shader.new()
		_dust_shader.code = DUST_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = _dust_shader
	mat.render_priority = order
	mat.set_shader_parameter("billow_tile",_dust_tiles[0])
	mat.set_shader_parameter("grit_tile",_dust_tiles[1])
	mat.set_shader_parameter("torn",torn)
	return mat

func _dust() -> void:
	# Plumes thrown off the tracks, as on the cover: bright and fire-lit off the right flank,
	# dark brown under the nose, an orange haze behind the far side reaching turret height.
	var banks := _dust_material(0)
	var wisps := _dust_material(1)
	# [centre, extents, amount, lifetime, size, colour]
	var plumes := [
		[Vector3(2.438,0.606,-3.52),Vector3(0.292,0.211,0.94),85,2.35,1.042,Color(0.56,0.315,0.206,0.533)],
		[Vector3(1.9,0.2,-1.0),Vector3(0.3,0.15,2.4),80,2.6,1.1,Color(0.28,0.18,0.12,0.75)],
		[Vector3(-1.9,0.2,-1.5),Vector3(0.3,0.15,2.2),70,2.6,1.1,Color(0.26,0.17,0.11,0.75)],
		[Vector3(-3.38,1.134,-0.8),Vector3(0.341,0.258,0.58),50,3.4,1.674,Color(0.087,0.058,0.059,0.343)],
		[Vector3(-2.24,1.27,-2.2),Vector3(0.34,0.129,0.25),52,2.4,0.957,Color(0.238,0.133,0.108,0.606)],
		# Fire-lit dust rising across the far cheek, right of the gun root.
		[Vector3(-1.147,1.659,-3.09),Vector3(0.128,0.062,0.088),48,1.79,0.401,Color(0.75,0.47,0.32,0.30)],
		[Vector3(-1.088,1.774,-2.991),Vector3(0.073,0.049,0.055),52,1.66,0.369,Color(0.77,0.50,0.34,0.26)],
		[Vector3(-1.125,2.072,-1.99),Vector3(0.10,0.028,0.04),44,1.7,0.28,Color(1.0,0.43,0.18,0.44)],
		[Vector3(-1.047,1.906,-2.81),Vector3(0.117,0.084,0.105),38,1.56,0.479,Color(0.98,0.62,0.41,0.34)],
		[Vector3(3.4,0.45,0.25),Vector3(0.9,0.35,2.7),126,3.6,1.9,Color(0.66,0.43,0.29,0.66)],
		# Fire-lit dust billowing high behind the rear of the tank, left of the bustle.
		[Vector3(3.15,1.33,3.48),Vector3(0.44,0.21,0.57),64,3.5,1.72,Color(0.965,0.26,0.08,0.41)],
		# Dark, shadowed dust rolling along the right flank under the turret overhang.
		[Vector3(2.365,1.292,1.932),Vector3(0.313,0.139,1.292),122,3.6,1.018,Color(0.242,0.164,0.132,0.779)],
		[Vector3(2.67,0.698,-4.26),Vector3(0.318,0.156,0.55),70,2.1,0.704,Color(0.816,0.453,0.316,0.653)],
		[Vector3(2.61,1.509,-2.361),Vector3(0.179,0.063,0.31),61,1.93,0.595,Color(0.986,0.599,0.366,0.95)],
		[Vector3(2.297,1.321,-3.329),Vector3(0.186,0.089,0.39),73,1.885,0.579,Color(0.375,0.223,0.151,0.184)],
		# Break up the daylight under the nose without hiding the leading pads.
		[Vector3(0.74,0.90,-4.62),Vector3(0.22,0.13,0.08),40,1.8,0.50,Color(0.42,0.215,0.110,0.34)],
		[Vector3(-1.24,0.62,-4.50),Vector3(0.30,0.24,0.08),60,1.9,0.62,Color(0.29,0.150,0.090,0.40)],
		[Vector3(0.0,0.14,-3.44),Vector3(1.46,0.09,0.38),108,2.6,1.18,Color(0.105,0.058,0.044,0.92)],
		[Vector3(0.0,0.135,-4.52),Vector3(2.1,0.085,0.3),92,2.2,0.91,Color(0.200,0.116,0.086,0.60)],
		[Vector3(-0.5,0.04,-5.9),Vector3(1.68,0.044,0.4),215,3.0,0.32,Color(0.83,0.50,0.28,0.35)],
		[Vector3(-0.368,0.137,-5.38),Vector3(1.591,0.043,0.279),140,2.4,0.392,Color(0.985,0.611,0.424,0.617)],
		[Vector3(0.475,0.212,-5.259),Vector3(0.662,0.059,0.23),78,1.73,0.385,Color(0.651,0.425,0.311,0.661)],
		[Vector3(0.761,0.486,-4.17),Vector3(0.204,0.128,0.224),66,1.67,0.492,Color(0.257,0.153,0.092,0.79)],
		[Vector3(2.281,0.647,-4.426),Vector3(0.236,0.153,0.282),55,1.66,0.588,Color(0.928,0.552,0.373,0.664)],
		[Vector3(-1.163,0.257,-5.733),Vector3(0.303,0.082,0.234),71,1.6,0.402,Color(0.858,0.544,0.379,0.657)],
		[Vector3(-2.52,0.52,-3.30),Vector3(0.30,0.24,0.30),104,2.4,1.136,Color(0.80,0.45,0.30,0.62)],
		[Vector3(-3.0,0.3,-3.0),Vector3(0.5,0.25,1.0),70,3.0,1.2,Color(0.8,0.5,0.32,0.7)],
		[Vector3(-3.664,1.0,0.0),Vector3(1.0,0.843,2.6),60,4.0,2.37,Color(0.116,0.07,0.073,0.245)],
		[Vector3(1.0,0.043,-5.6),Vector3(3.6,0.045,0.46),123,2.6,0.322,Color(0.594,0.389,0.254,0.5)],
		[Vector3(2.428,0.59,-4.503),Vector3(0.275,0.101,0.423),83,1.751,0.731,Color(0.648,0.387,0.265,0.66)],
		[Vector3(1.522,0.277,-4.708),Vector3(0.236,0.077,0.194),73,1.541,0.451,Color(0.129,0.081,0.089,0.805)],
		[Vector3(-0.532,0.144,-5.41),Vector3(0.491,0.039,0.241),107,1.621,0.383,Color(0.798,0.511,0.366,0.513)],
		[Vector3(0.831,0.544,-4.333),Vector3(0.211,0.083,0.15),78,1.444,0.403,Color(0.317,0.212,0.159,0.56)],
		[Vector3(1.788,0.143,-5.757),Vector3(0.684,0.038,0.179),124,2.076,0.407,Color(0.797,0.513,0.353,0.579)],
		[Vector3(2.239,1.105,-4.233),Vector3(0.197,0.124,0.344),66,2.2,0.71,Color(0.427,0.243,0.17,0.126)],
		[Vector3(0.175,0.261,-3.998),Vector3(0.812,0.086,0.176),90,2.172,0.594,Color(0.080,0.046,0.038,0.795)]]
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
	plumes.append([Vector3(-1.458,1.472,-3.196),Vector3(0.169,0.047,0.064),
		77,1.586,0.419,Color(0.62,0.37,0.24,0.42)])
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
		puff.material = wisps if high else banks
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
	var soot := _dust_material(0)
	for side in [-1.0,1.0]:
		var smoke := CPUParticles3D.new()
		smoke.name = "RisingSmokeLeft" if side < 0.0 else "RisingSmokeRight"
		var puff := QuadMesh.new()
		puff.size = Vector2(1.65,1.65)
		puff.material = soot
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
		# Seen against the blaze behind the turret's tail, the haze is lit through, not dark.
		var colour := Color(0.107,0.059,0.051,0.151) if side < 0.0 else Color(0.98,0.33,0.07,0.16)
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
	lit.billboard_keep_scale = true
	lit.vertex_color_use_as_albedo = true
	lit.albedo_texture = fleck
	lit.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	grain.material = lit
	# Draw the near spray after the translucent fans. Its emitter sits
	# inside the bank, but the leading grains fly clear of the dust.
	var spray := grain.duplicate() as QuadMesh
	spray.size = Vector2(0.0074,0.0096)
	var silt := lit.duplicate() as StandardMaterial3D
	silt.render_priority = 1
	spray.material = silt
	var scatter := Gradient.new()
	scatter.colors = PackedColorArray([Color("0f0806"),Color("341a12"),Color("8f4423"),Color("ffa552")])
	scatter.offsets = PackedFloat32Array([0.0,0.60,0.88,1.0])
	# [centre, extents, amount, tint or null for foreground spray, size]
	var clouds := [
		[Vector3(2.4,0.35,-3.2),Vector3(0.7,0.35,1.0),500,Color(1.0,0.55,0.2)],
		[Vector3(-2.4,0.35,-3.4),Vector3(0.7,0.35,1.0),400,Color(1.0,0.55,0.2)],
		[Vector3(2.8,0.6,-0.5),Vector3(0.7,0.6,3.0),500,Color(1.0,0.6,0.25)],
		# Embers in the heap at the foot of the near track, finer than the rest.
		[Vector3(1.30,0.42,-5.20),Vector3(0.62,0.30,0.12),420,Color(1.0,0.60,0.28),0.70],
		[Vector3(0.25,0.1,-5.52),Vector3(2.9,0.065,0.61),1400,null],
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
		grains.amount = int(spec[2]*(0.392 if near_spray else 0.424))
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
		if spec.size() > 4:
			grains.scale_amount_min *= spec[4]
			grains.scale_amount_max *= spec[4]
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
	# Wet earth sprayed off the front of each track: first as a clumpy dark mist.
	var puff := QuadMesh.new()
	puff.size = Vector2(0.24,0.24)
	puff.material = _dust_material(0)
	# [centre, extents, direction]
	for spec in [
		[Vector3(1.423,0.156,-3.95),Vector3(0.349,0.102,0.165),Vector3(0.35,0.35,-1.0)],
		[Vector3(-1.45,0.25,-3.95),Vector3(0.35,0.15,0.15),Vector3(-0.35,0.35,-1.0)],
		[Vector3(2.0,0.3,-2.6),Vector3(0.15,0.25,1.0),Vector3(1.0,0.6,-0.4)]]:
		var mist := _spray(spec,85,Vector2(1.0,3.3),4.0)
		mist.mesh = puff
		mist.scale_amount_min = 0.5
		var ramp := Gradient.new()
		ramp.colors = PackedColorArray([Color(0.16,0.1,0.07,0.0),Color(0.24,0.13,0.075,0.82),Color(0.54,0.29,0.13,0.0)])
		ramp.offsets = PackedFloat32Array([0.0,0.12,1.0])
		mist.color_ramp = ramp
		_add_particles(mist)
	# Then as broken pieces: near black against the tracks, drier and paler where the
	# lamps reach them or the dust behind them is lit.
	var wet := [Color("160b08"),Color("301910"),Color("623721")]
	var lamplit := [Color("140a07"),Color("2e180e"),Color("5c331d")]
	var backlit := [Color("21120c"),Color("452616"),Color("7c4527")]
	var crumbs := [Color("140a07"),Color("341b11"),Color("7a452a")]
	# [centre, extents, direction, amount, top speed, which throw, shades]
	for spec in [
		[Vector3(0.80,0.44,-5.05),Vector3(0.30,0.15,0.20),Vector3(-0.454,0.778,-0.707),60,2.31,0,lamplit],
		[Vector3(-0.847,0.381,-4.173),Vector3(0.262,0.149,0.271),Vector3(0.29,0.661,-0.851),14,2.31,0,lamplit],
		[Vector3(1.86,0.55,-4.95),Vector3(0.14,0.16,0.25),Vector3(-0.12,0.90,-0.42),40,2.31,0,wet],
		[Vector3(0.0,0.087,-5.853),Vector3(2.15,0.029,0.39),Vector3(-0.11,0.37,-0.86),36,1.41,0,backlit],
		[Vector3(1.45,0.34,-5.35),Vector3(0.30,0.09,0.20),Vector3(-0.418,0.743,-0.874),110,2.31,0,wet],
		[Vector3(-1.323,0.556,-4.329),Vector3(0.256,0.112,0.226),Vector3(0.42,0.67,-0.9),40,2.31,0,wet],
		[Vector3(2.274,0.279,-4.84),Vector3(0.261,0.121,0.24),Vector3(0.19,0.642,-0.57),12,2.31,0,backlit],
		# Bursts of crumbs where the tracks bite.
		[Vector3(0.96,0.36,-5.02),Vector3(0.20,0.12,0.14),Vector3(-0.34,0.92,-0.30),40,2.31,1,[Color("1c0f0a"),Color("4a2816"),Color("90532f")]],
		[Vector3(1.45,0.26,-5.20),Vector3(0.30,0.09,0.14),Vector3(0.05,0.94,-0.35),46,2.31,1,crumbs],
		[Vector3(1.98,0.42,-4.92),Vector3(0.14,0.14,0.20),Vector3(0.30,0.92,-0.25),24,2.31,1,crumbs],
		[Vector3(-1.22,0.36,-4.55),Vector3(0.26,0.12,0.16),Vector3(0.36,0.90,-0.30),20,2.31,1,crumbs],
		# Slow lumps in the heap each track pushes ahead of it.
		[Vector3(1.66,0.66,-4.92),Vector3(0.10,0.20,0.12),Vector3(-0.05,0.96,-0.25),34,1.15,2,[Color("0c0605"),Color("1c0f0a"),Color("38200f")]],
		[Vector3(1.24,0.34,-5.10),Vector3(0.30,0.10,0.12),Vector3(-0.12,0.96,-0.25),44,1.15,2,[Color("0c0605"),Color("1c0f0a"),Color("38200f")]],
		[Vector3(0.84,0.46,-5.00),Vector3(0.16,0.16,0.12),Vector3(-0.30,0.94,-0.20),20,1.15,2,[Color("120907"),Color("2c180e"),Color("5e371e")]],
		[Vector3(-1.30,0.66,-4.35),Vector3(0.22,0.18,0.08),Vector3(0.16,0.96,-0.20),16,1.15,2,[Color("0e0706"),Color("21120b"),Color("432713")]]]:
		var pieces := _spray(spec,spec[3],Vector2(0.24,spec[4]),2.2 if spec[5] == 2 else 4.0)
		pieces.scale_amount_min = 0.45
		_fly(pieces,spec[6],spec[5])
		_add_particles(pieces)

func _spray(spec: Array, amount: int, speed: Vector2, fall: float) -> CPUParticles3D:
	var spray := CPUParticles3D.new()
	spray.amount = amount
	spray.local_coords = true
	spray.lifetime = 1.0
	spray.preprocess = 1.0
	spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	spray.emission_box_extents = spec[1]
	spray.position = spec[0]
	spray.direction = spec[2]
	spray.spread = 38.0
	spray.gravity = Vector3(0,-fall,0)
	spray.initial_velocity_min = speed.x
	spray.initial_velocity_max = speed.y
	spray.angle_min = -180.0
	spray.angle_max = 180.0
	spray.scale_amount_max = 1.6
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return spray

# A broken lump of earth, shared by the foreground and the spray: a twenty-sided die
# with every corner knocked in or out, lit face by face. Each `cut` splits every face
# in four and roughens it again.
func _clod(radius: float, cut := 0) -> ArrayMesh:
	var knock := FastNoiseLite.new()
	knock.seed = 7+cut
	knock.frequency = 1.6
	knock.fractal_octaves = 1+2*cut
	var g := 0.5+0.5*sqrt(5.0)
	var corners: Array[Vector3] = []
	for a in [-1.0,1.0]: for b in [-g,g]:
		corners.append_array([Vector3(0,a,b),Vector3(a,b,0),Vector3(b,0,a)])
	var faces: Array[Vector3] = []
	for i in 12: for j in range(i+1,12): for k in range(j+1,12):
		# Three corners make a face when all of them are neighbours.
		if corners[i].distance_to(corners[j])>2.1 or corners[j].distance_to(corners[k])>2.1 or corners[i].distance_to(corners[k])>2.1: continue
		faces.append_array([corners[i].normalized(),corners[j].normalized(),corners[k].normalized()])
	for pass_ in cut:
		var finer: Array[Vector3] = []
		for f in range(0,faces.size(),3):
			var ab := (faces[f]+faces[f+1]).normalized()
			var bc := (faces[f+1]+faces[f+2]).normalized()
			var ca := (faces[f+2]+faces[f]).normalized()
			finer.append_array([faces[f],ab,ca,ab,faces[f+1],bc,ca,bc,faces[f+2],ab,bc,ca])
		faces = finer
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for f in range(0,faces.size(),3):
		var at: Array[Vector3] = []
		for d in 3: at.append(faces[f+d]*radius*clampf(0.94+(0.72 if cut else 1.20)*knock.get_noise_3dv(faces[f+d]),0.42,1.45)*Vector3(1.0,0.72,0.88))
		var face := (at[2]-at[0]).cross(at[1]-at[0]).normalized()
		if face.dot(at[0]+at[1]+at[2]) < 0.0:
			face = -face
			at.reverse()
		for v in at:
			# A little of the round keeps a tumbling crumb from flashing.
			st.set_normal((v.normalized()*0.28+face).normalized())
			st.add_vertex(v)
	return st.commit()

# Earth in flight: dark lumps, no two stretched or tumbling alike, each with the crumbs
# that came away with it. The fire stands behind them, so it draws only the edges that
# turn to it.
const CLUMP_SHADER := """shader_type spatial;
render_mode unshaded;
uniform sampler2D grit_tile : filter_linear_mipmap, repeat_enable;
uniform sampler2D billow_tile : filter_linear_mipmap, repeat_enable;
varying vec3 place;
void vertex(){
 // UV and UV2 hold where this piece lies in the handful, and its own chance.
 vec3 middle=vec3(UV,UV2.x);
 vec3 pick=fract((INSTANCE_CUSTOM.z+UV2.y)*vec3(7.31,3.77,11.93)+vec3(0.13,0.61,0.37));
 vec3 shape=mix(vec3(0.45,0.40,0.50),vec3(1.50,1.05,1.40),pick);
 vec3 axis=normalize(pick.yzx-vec3(0.41,0.23,0.57));
 float turn=TAU*(5.0*pick.y+INSTANCE_CUSTOM.y*mix(-1.7,1.7,pick.x));
 float s=sin(turn);
 float c=cos(turn);
 // Broken ground comes in all sizes: crumbs by the hundred, a few whole lumps. Only the
 // lump of a handful grows large, since a crumb has too few faces to be seen close.
 float whole=fract(INSTANCE_CUSTOM.z*17.7+0.29);
 float size=0.42+(dot(middle,middle)>0.0 ? 0.36 : 0.86)*whole*whole*whole;
 place=VERTEX*mix(30.0,72.0,smoothstep(0.42,1.0,size))+7.0*pick;
 VERTEX*=shape*size;
 VERTEX=VERTEX*c+cross(axis,VERTEX)*s+axis*dot(axis,VERTEX)*(1.0-c);
 NORMAL/=shape;
 NORMAL=normalize(NORMAL*c+cross(axis,NORMAL)*s+axis*dot(axis,NORMAL)*(1.0-c));
 // The handful parts as it flies. Undo the particle's own swelling and shrinking,
 // or the crumbs would run back together at the end.
 float age=INSTANCE_CUSTOM.y;
 float swell=smoothstep(0.0,0.10,age)*(1.0-smoothstep(0.78,1.0,age));
 VERTEX+=middle*(0.5+2.1*age)/max(swell,0.05);
}
void fragment(){
 // Damp earth breaks rough: its faces are never flat.
 vec3 torn=vec3(texture(billow_tile,place.yz*0.17).r,texture(billow_tile,place.zx*0.17+0.37).r,texture(billow_tile,place.xy*0.17+0.71).r)-0.5;
 vec3 facing=normalize(NORMAL+1.9*torn);
 vec3 n=normalize((INV_VIEW_MATRIX*vec4(facing,0.0)).xyz);
 float turned=1.0-clamp(dot(facing,VIEW),0.0,1.0);
 float lit=clamp(dot(n,vec3(0.864,0.151,0.480)),0.0,1.0);
 float grain=0.55*texture(grit_tile,place.xy*0.13+place.z*0.07).r+0.45*texture(grit_tile,place.zy*0.31).r;
 ALBEDO=COLOR.rgb*(0.55+0.70*max(0.0,n.y))*(0.45+1.10*grain)*(0.72+1.5*max(0.0,0.24+torn.x));
 ALBEDO+=vec3(0.90,0.42,0.18)*lit*(0.07+0.93*turned*turned)*(0.40+1.20*grain);
}"""

# One throw: a lump and the crumbs scattered about it, or a burst of pieces alone.
func _handful(crumbs: int, reach: float, lump := true, size := 0.022) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var middle := PackedVector2Array()
	var chance := PackedVector2Array()
	for i in crumbs+int(lump):
		var whole := lump and i == 0
		var at := Vector3.ZERO if whole else Vector3(rng.randfn(),rng.randfn(),rng.randfn())*reach
		var piece := _clod(size*(1.0 if whole else rng.randf_range(0.26,0.66)),int(whole)).surface_get_arrays(0)
		points.append_array(piece[Mesh.ARRAY_VERTEX])
		normals.append_array(piece[Mesh.ARRAY_NORMAL])
		for v in piece[Mesh.ARRAY_VERTEX].size():
			middle.append(Vector2(at.x,at.y))
			chance.append(Vector2(at.z,fposmod(0.618034*i,1.0)))
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = middle
	arrays[Mesh.ARRAY_TEX_UV2] = chance
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return out

# Lumps come and go by growing and shrinking, so none of them pops or fades.
func _fly(earth: CPUParticles3D, shades: Array, throw := 0) -> void:
	if _thrown.is_empty():
		var shader := Shader.new()
		shader.code = CLUMP_SHADER
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("billow_tile",_dust_tiles[0])
		mat.set_shader_parameter("grit_tile",_dust_tiles[1])
		_thrown = [_handful(4,0.062),_handful(18,0.085,false),_handful(14,0.078,false,0.062)]
		for mesh in _thrown: mesh.surface_set_material(0,mat)
	earth.mesh = _thrown[throw]
	var grow := Curve.new()
	for p in [Vector2(0.0,0.0),Vector2(0.10,1.0),Vector2(0.78,1.0),Vector2(1.0,0.0)]: grow.add_point(p)
	earth.scale_amount_curve = grow
	var mix := Gradient.new()
	mix.colors = PackedColorArray(shades)
	mix.offsets = PackedFloat32Array([0.0,0.62,1.0])
	earth.color_initial_ramp = mix

# Wet earth leaves the tracks in torn sheets, as mud does. Each card is one sheet: its
# folds and holes are cut from the dust's own noise, and it tears apart as it ages. The
# pattern turns, not the card, so the fire always lies on the same side.
const SHEET_SHADER := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform sampler2D billow_tile : filter_linear_mipmap, repeat_enable;
uniform sampler2D grit_tile : filter_linear_mipmap, repeat_enable;
varying vec4 lie;
varying float age;
void vertex(){
 lie=vec4(cos(INSTANCE_CUSTOM.x),sin(INSTANCE_CUSTOM.x),fract(INSTANCE_CUSTOM.z*vec2(7.31,3.77)+vec2(0.13,0.61)));
 age=INSTANCE_CUSTOM.y;
 vec4 middle=VIEW_MATRIX*vec4(MODEL_MATRIX[3].xyz,1.0);
 POSITION=PROJECTION_MATRIX*vec4(middle.xyz+vec3(VERTEX.xy*length(MODEL_MATRIX[0].xyz),0.0),1.0);
}
float mud(vec2 at,vec4 how){
 // Every sheet has its own grain as well as its own lie.
 at=mat2(vec2(how.x,-how.y),how.yx)*at*(0.55+0.55*how.z);
 float broad=textureLod(billow_tile,at*0.14+how.zw,1.0).r;
 float folds=abs(2.0*textureLod(billow_tile,at*0.23+how.wz,1.0).r-1.0);
 return 0.55*broad+0.45*(1.6*folds+0.18)+0.09*(texture(billow_tile,at*1.7+how.zw).r-0.5);
}
void fragment(){
 vec2 at=UV-0.5;
 float height=mud(at,lie);
 float torn=0.36+0.40*pow(2.0*length(at),2.4)+0.5*(1.0-smoothstep(0.0,0.14,age))+0.12*age+0.55*smoothstep(0.62,1.0,age);
 float up=height-torn;
 // Rising away from the upper left, where the fire is, means turning to it.
 float slope=(height-mud(at-vec2(0.0165,0.0252),lie))*26.0;
 float grain=texture(grit_tile,at*1.3+lie.wz).r;
 float edge=smoothstep(0.0,0.032,up)*(1.0-smoothstep(0.032,0.08,up));
 ALBEDO=COLOR.rgb*(0.70+0.60*grain)*mix(0.55,1.15,smoothstep(0.0,0.20,up))*(1.0-0.55*clamp(slope,0.0,1.0))*(1.0+0.9*clamp(-slope,0.0,1.0));
 ALBEDO+=vec3(0.95,0.44,0.18)*edge*clamp(0.25-slope,0.0,1.0)*COLOR.a*(0.4+1.2*grain);
 // The brightest flake is still earth.
 ALBEDO/=1.0+max(0.0,ALBEDO.r-0.19);
 ALPHA=smoothstep(0.0,0.12,up);
}"""

func _mud_sheets() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = SHEET_SHADER
	mat.set_shader_parameter("billow_tile",_dust_tiles[0])
	mat.set_shader_parameter("grit_tile",_dust_tiles[1])
	# The heap at the foot of the near track, the lit spill beside it that slopes away
	# under the hull, and a little at the far one. [centre, extents, direction, amount,
	# size, light]
	for spec in [
		[Vector3(1.47,0.20,-5.10),Vector3(0.44,0.10,0.10),Vector3(-0.05,0.96,-0.25),44,0.40,0.28],
		[Vector3(1.04,0.40,-5.02),Vector3(0.15,0.20,0.10),Vector3(-0.12,0.96,-0.25),28,0.36,0.38],
		[Vector3(1.92,0.52,-4.94),Vector3(0.08,0.26,0.12),Vector3(0.10,0.96,-0.25),18,0.32,0.32],
		[Vector3(0.58,0.50,-4.92),Vector3(0.24,0.09,0.08),Vector3(-0.30,0.94,-0.20),26,0.32,0.80],
		[Vector3(0.32,0.34,-4.94),Vector3(0.22,0.10,0.08),Vector3(-0.30,0.94,-0.20),20,0.32,0.45],
		[Vector3(-0.72,0.42,-4.40),Vector3(0.13,0.16,0.08),Vector3(0.24,0.94,-0.20),12,0.30,0.25]]:
		var sheet := _spray(spec,spec[3],Vector2(0.25,0.95),2.0)
		var card := QuadMesh.new()
		card.size = Vector2.ONE*spec[4]
		card.material = mat
		sheet.mesh = card
		sheet.lifetime = 1.1
		sheet.preprocess = 1.1
		sheet.spread = 30.0
		sheet.angular_velocity_min = -34.0
		sheet.angular_velocity_max = 34.0
		sheet.scale_amount_min = 0.6
		sheet.scale_amount_max = 1.35
		# Every sheet has its own brown; the paler ones also catch more fire.
		var browns := Gradient.new()
		browns.colors = PackedColorArray([Color(0.050,0.024,0.017,0.25),Color(Color(0.125,0.061,0.037).lerp(Color(0.25,0.125,0.070),spec[5]),0.45),Color(Color(0.23,0.115,0.065).lerp(Color(0.42,0.215,0.120),spec[5]),1.0)])
		browns.offsets = PackedFloat32Array([0.0,0.55,1.0])
		sheet.color_initial_ramp = browns
		_add_particles(sheet)

func _debris() -> void:
	# Earth flung up by the tracks: small dark clods arcing out and falling back.
	# [centre, extents, direction, amount]: along each track run, and ahead of each idler where the
	# tracks throw earth toward the camera.
	var throws := [
		[Vector3(1.6,0.3,0.4),Vector3(0.3,0.2,2.8),Vector3(0.6,1.0,0.7),44],
		[Vector3(-1.6,0.3,0.4),Vector3(0.3,0.2,2.8),Vector3(-0.6,1.0,0.7),36],
		[Vector3(1.434,0.405,-4.036),Vector3(0.364,0.178,0.24),Vector3(0.52,1.0,-0.8),60],
		[Vector3(-1.434,0.405,-4.036),Vector3(0.364,0.178,0.24),Vector3(-0.52,1.0,-0.8),44],
		[Vector3(0.0,0.15,-4.2),Vector3(2.2,0.1,0.3),Vector3(0.0,0.7,-1.0),7],
		[Vector3(2.8,0.2,-2.5),Vector3(0.5,0.15,1.5),Vector3(0.8,0.8,-0.4),14],
		[Vector3(2.274,0.614,-5.075),Vector3(0.404,0.235,0.192),Vector3(0.48,0.598,-0.35),12],
		[Vector3(0.136,0.081,-6.07),Vector3(1.865,0.039,0.194),Vector3(-0.025,0.22,-0.93),22]]
	for spec in throws:
		var debris := CPUParticles3D.new()
		debris.name = "Clods%d" % _particles.size()
		debris.local_coords = spec[0].z < -3.0
		_fly(debris,[Color("120a08"),Color("2d1912"),Color("5e3520")])
		debris.amount = spec[3]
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
		# Each throw lies its own way round; its pieces tumble by themselves.
		debris.particle_flag_rotate_y = true
		debris.angle_min = -180.0
		debris.angle_max = 180.0
		debris.scale_amount_min = 0.13
		debris.scale_amount_max = 1.2 if debris.local_coords else 1.0
		# Shorter, lower arcs just in front of the translucent spray.
		if debris.position.z < -5.0:
			debris.initial_velocity_min = 0.44
			debris.initial_velocity_max = 1.93
			debris.gravity = Vector3(0,-5.4,0)
			debris.lifetime = 0.79
			debris.preprocess = debris.lifetime
			debris.scale_amount_max = 0.85
		debris.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_add_particles(debris)
