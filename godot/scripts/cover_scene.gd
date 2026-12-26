extends Node3D
## Title-screen set dressed after the restored box cover: a backlit tank charging through
## churned earth under a burning, smoke-filled sky. Presentation only; hidden in play.

const CoverHero := preload("res://scripts/cover_hero.gd")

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

var _stones: Array[CPUParticles3D] = []
var _gusts: Array[CPUParticles3D] = []
var _gust_at := -9.0

var environment: Environment
var _particles: Array[CPUParticles3D] = []
var _dust_tiles: Array[ImageTexture] = []
var _dust_shader: Shader
var _wash: Image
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
var _wet_material: ShaderMaterial
var _dirt_material: ShaderMaterial
var _beam_material: ShaderMaterial
var _lamp_mount: Node3D
var _cheek: CPUParticles3D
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
	art.tooth = _strokes(false)
	art.hair = _strokes(true)
	# Every plate of the coat has weathered to a slightly different tone.
	var tones := _coat_plates(FastNoiseLite.RETURN_CELL_VALUE)
	tones.generate_mipmaps()
	art.tones = ImageTexture.create_from_image(tones)
	return art

# The small plates the hero's coat is broken into: one value to each, or the way across
# to the next one.
static func _coat_plates(kind: FastNoiseLite.CellularReturnType) -> Image:
	var plates := FastNoiseLite.new()
	plates.seed = 1988
	plates.noise_type = FastNoiseLite.TYPE_CELLULAR
	plates.cellular_return_type = kind
	plates.fractal_type = FastNoiseLite.FRACTAL_NONE
	plates.frequency = 14.0/256.0
	plates.domain_warp_enabled = true
	plates.domain_warp_fractal_type = FastNoiseLite.DOMAIN_WARP_FRACTAL_NONE
	plates.domain_warp_amplitude = 8.0
	plates.domain_warp_frequency = 0.04
	return plates.get_seamless_image(256,256,false,false,0.1,kind==FastNoiseLite.RETURN_CELL_VALUE)

# The raised strokes that all of the cover is worked in, as a wrapped height map. In the dust
# they are short curls. The hero's coat has longer ones, most of them faint, and a rim along
# some of the borders between its plates; a few end in bare metal (white), and a few pits go
# through to the primer (black).
static func _strokes(dust: bool) -> ImageTexture:
	const SIDE := 256
	var rows := 12 if dust else 21
	var longest := 38 if dust else 30
	var shortest := 14 if dust else 9
	var thick := 3.4 if dust else 6.0
	var curl := 0.10 if dust else 0.06
	var faint := 1.5 if dust else 2.1
	var ridge := 0.0 if dust else 24.0
	var drift := FastNoiseLite.new()
	drift.seed = 1988
	drift.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	drift.fractal_type = FastNoiseLite.FRACTAL_NONE
	drift.frequency = 0.045
	var rimmed := drift.get_seamless_image(SIDE,SIDE).get_data()
	var across := _coat_plates(FastNoiseLite.RETURN_DISTANCE2_SUB).get_data()
	var height := PackedByteArray()
	height.resize(SIDE*SIDE)
	for i in height.size():
		var rim := maxf(0.0,1.0-pow(across[i]/24.0,2.0))
		height[i] = int(124.0+ridge*rim*clampf((rimmed[i]-137)/32.0,0.0,1.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	var dab := func(at: Vector2, reach: int, level: Callable) -> void:
		var cell := Vector2i(at.floor())
		for y in range(cell.y-reach,cell.y+reach+2):
			for x in range(cell.x-reach,cell.x+reach+2):
				var i := posmod(y,SIDE)*SIDE+posmod(x,SIDE)
				height[i] = clampi(level.call(Vector2(x-at.x,y-at.y).length_squared(),height[i]),0,255)
	for stroke in rows*rows:
		var at := Vector2(stroke%rows+rng.randf(),stroke/rows+rng.randf())*SIDE/rows
		var turn := rng.randf()*TAU
		var bend := rng.randf_range(-curl,curl)
		var swing := rng.randf()*TAU
		var steps := rng.randi_range(shortest,longest)
		var tall := 118.0*lerpf(0.06,1.0,pow(rng.randf(),faint))
		for step in steps:
			# Strokes taper to a point at both ends.
			var crest := tall*minf(1.0,minf(step+1,steps-step)/maxf(2.0,0.36*steps))
			var cell := Vector2i(at.floor())
			for y in range(cell.y-2,cell.y+4):
				for x in range(cell.x-2,cell.x+4):
					var near := 1.0-Vector2(x-at.x,y-at.y).length_squared()/thick
					if near <= 0.0: continue
					var i := posmod(y,SIDE)*SIDE+posmod(x,SIDE)
					height[i] = maxi(height[i],mini(238,int(120.0+crest*near)))
			at += Vector2.from_angle(turn)*1.45
			turn += bend+0.09*sin(swing+0.42*step)
			bend += rng.randf_range(-0.02,0.02)
			if not dust and rng.randf() < 0.03: turn += rng.randf_range(-1.0,1.0)
		if dust: continue
		if stroke%19 == 0:
			var bright := rng.randf_range(0.9,1.7)
			for back in 3:
				dab.call(at-Vector2.from_angle(turn)*back*1.2,5,func(d: float, was: int) -> int: return maxi(was,int(255.0*clampf(2.1-sqrt(d)/bright,0.0,1.0))))
		elif stroke%30 == 7:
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
 // brown, and its reds hold a little green.
 vec3 rest=vec3(0.046,0.024,0.026);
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

# The painted sky on a grid, carried by rolling smoke: 37 colours across the widest frame, 13 from
# its top edge down to the horizon. They are kept as three sheets of 13 by 13, from left to right,
# and each sheet's last column is the next one's first. They allow for the smoke's own light and
# shade and the haze in front of it, so that the picture, over time, has the cover's colours.
const SKY_WASH := [
	"130909 150a09 180b0a 1c0c0b 240e0c 2e0f0c 3a100c 55140c 73180b 931c0b b7230d dd1d15 cb1e16",
	"140a09 180b0a 1c0c0b 210e0b 2b0f0c 36100c 45120b 62170b 811c0b a1220b c02c0c df3013 e83624",
	"160a09 1a0b0a 1f0d0b 260e0c 33100c 41120b 52140b 701a0b 91210a b1290a cb350a df370e f0330d",
	"180b0a 1e0d0b 240e0b 2c0f0b 3b110b 4c140b 60170b 7e1e0b 9e260b bd2e0a d2380a e03e0e ff390f",
	"1a0b0a 210e0b 280f0b 32100b 44130b 57150b 6c190b 8a210b a92a0b c6320b d7380b de3a10 f2522a",
	"1c0c0b 230e0b 2c0f0b 36110b 49140b 5d170b 721a0b 8e210b aa270b c42d0b cf2c0c d22711 c82f20",
	"1d0c0a 250e0a 2e100a 3a110a 4d140a 61180b 771b0b 90200b aa250b c1280b c7230d c62010 b8281c",
	"1e0d0a 260f0a 30100a 3b120a 4f150a 64190b 7a1d0b 94220b af270b c62b0c cb270d c62311 a7130f",
	"1e0d0a 270f0a 31110a 3d130a 51170a 671b0b 7e200b 99260b b42c0c cc300c d42f0e dc3416 cf271b",
	"200d0a 29100a 34120a 40140b 56190b 6e1f0b 87250c a22c0c bd330d d53a0d df3f0f e94118 ef402b",
	"220e0a 2c110a 37130b 44160b 5c1c0b 75230c 8f2a0c aa320d c53b0d dd430e e84d0f ee4416 f53423",
	"240e0b 2e120b 3a140b 47170c 601e0c 79260c 942e0d ae370d c8400e df4a0f ea5310 ed5115 ff5a32",
	"260f0b 30120b 3c160c 4a190c 62200d 7d290d 97310e b13b0e ca450f e14e0f eb5610 ec5414 ec5216",
	"cb1e16 d0241a c82218 ab0e0b 98110e 992318 8a1d15 8c1510 901611 a41a13 80140f 74140f 66140f",
	"e83624 af2419 ba2017 c62218 ba1c14 a9110d 98130f 951c15 8f1510 8f1410 821712 6e1510 57160a",
	"f0330d d22d1f cc2a1d d2251a b31711 b10b0a aa1410 b01d15 9c130f 85120e 8d1611 621712 40110e",
	"ff390f ff500f ff5b25 ed3424 ba1c15 df271c b21712 bd1812 a21a13 9c1c14 8c2017 97241a 3f110e",
	"f2522a e23725 ec3d29 d22e1f d02c1e ee3021 e72d1f bb2419 a82a1d 851d15 a0281c 8e2218 5c1711",
	"c82f20 b8130f b41b14 bb1b14 c82017 cb2e1f c52419 d22f20 b22a1d 9f2117 8d241a 852017 621912",
	"b8281c bc2c1e b41812 9a0b0a c8251a c61f16 ad1e15 c72b1e d42c1e aa1812 a92717 912319 781d15",
	"a7130f b51c15 921b14 b0130f c7241a bf241a cf2c1e d22b18 c83624 c12b1e be321a b12a1d 932318",
	"cf271b b01b14 ab1410 c42017 b31913 ff6642 bd2617 c52b17 c83018 c43218 c23419 8b2218 751d11",
	"ef402b ce2d1f c4281c c3261a 931611 db4d33 af2516 ba2a16 c02e17 c13118 c23419 c2371a c3381a",
	"f53423 e1412b b72a1d cb2c1e 811a13 971f14 aa2515 b52a16 bb2e16 be3117 c03318 c03519 c13719",
	"ff5a32 ee5922 99140f c32e14 a62514 a72514 ae2815 b52b15 b92d16 bc3017 bd3217 bd3418 bc3519",
	"ec5216 e44815 d63b14 c53114 b52b14 b02914 b22914 b52b15 b82e16 ba3016 bb3217 bb3318 b93318",
	"66140f 3d110e 41120e 3a100d 3f110e 40100d 340e0c 470b09 6e100d 610d0b 68160a 89130f 800f0b",
	"57160a 2c0d09 3d100d 3b100d 39100d 420e0b 3a0a09 490c0a 5c0f0c 6e110d 520b0a 4e0e0c 69100d",
	"40110e 48130f 290c0a 46120e 43120e 420e0c 2b0c0a 370b0a 620d0b 510d0b 500c0a 310c0a 200a09",
	"3f110e 641913 48130f 2b0c0b 210a0a 280c0a 310e0c 210909 590d0b 3e0e0b 340d0b 380f0c b11510",
	"5c1711 511510 48130f 330e0c 2a0c0b 220a0a 250b0a 1f0a09 1e0a09 320e0c 561611 530f0c 5d0c0a",
	"621912 300e0b 41110e 3d110d 46120f 43120e 1b0909 140808 0c0607 581711 260b0a 2c0d0b 240b0a",
	"781d15 591711 350e0c 4d130f 59170f 531510 200a09 1b0909 090506 170808 1f0a09 170808 170808",
	"932318 922313 9b2011 4e0e0c 601810 3c100b 42120e 430f0c 400b0a 350b0a 250b0a 300909 0e0607",
	"751d11 bf2d19 a22711 b9220f aa1d0e 631812 490c09 5e140e 310d0a 250b09 320909 340c0a 0b0506",
	"c3381a d03d1c da3e1c c62e18 a62214 d71e0c 741b0d 50150d 69150e 270c09 100707 0d0607 140708",
	"c13719 c4381a c2361a b62e18 a32716 ff3b11 721b0d 661913 3b1009 4a130a 2a0c09 190908 090506",
	"bc3519 ba3419 b53118 aa2c17 9a2616 8b2016 69150a 39100c 260b0a 300e09 51150a 110707 180808",
	"b93318 b53218 ad2f18 a22b17 932516 811e15 6a1611 992513 55130d 330d0b 090506 090506 350909"]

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
// The wash is kept as three sheets, one above the other; neighbours share the column where they meet.
vec3 wash(vec2 p){
 vec2 at=clamp((p+vec2(525.0,0.0))/vec2(43.45,38.33),vec2(0.0),vec2(36.0,12.0));
 float sheet=min(floor(at.x/12.0),2.0);
 at.x-=12.0*sheet;
 vec2 i=floor(at),f=fract(at);
 f=f*f*(3.0-2.0*f);
 return texture(palette,(i+f+vec2(0.5,0.5+13.0*sheet))/vec2(13.0,39.0)).rgb;
}
// Real billows, evened out: how much brighter each fold is than the cloud around it.
// The plate is laid face to face with its own mirror image, so the cloud never ends.
float fold(vec2 at){
 at=1.0-abs(1.0-mod(at,vec2(2.0)));
 vec3 k=vec3(0.45,0.50,0.05);
 float here=dot(textureLod(smoke_plate,at,1.3).rgb,k);
 float round=dot(textureLod(smoke_plate,at,6.0).rgb,k);
 return here/(round+0.06);
}
// Embers seen through torn soot: small splinters that overlap every way, each darker or lighter than
// the next and lit towards its point, with thorns across them, some glowing and some of soot. Here
// and there one holds a spark. Returns tone (about 1) and spark.
vec2 sky_embers(vec2 p,float t){
 p/=8.0;
 vec2 home=floor(p);
 float tone=0.0,sum=0.0,glow=0.0,soot=0.0,spark=0.0;
 for(int i=0;i<9;i++){
  vec2 cell=home+vec2(float(i%3-1),float(i/3-1));
  vec2 h=vec2(hash(cell),hash(cell+vec2(57.0,11.0)));
  float k=fract(h.x*9.7+h.y*5.3);
  vec2 d=p-cell-vec2(0.5)-0.95*(h-0.5)-0.10*sin(t*vec2(0.9,0.7)+6.283*vec2(k,h.x));
  vec2 lie=normalize(vec2(fract(k*13.7),fract(k*27.1))-0.4999);
  vec2 q=vec2(dot(d,lie),dot(d,vec2(-lie.y,lie.x)));
  // Three straight sides, so that it ends in points. Neighbours melt into each other over a pixel.
  float reach=max(-q.x,0.42*q.x+1.35*abs(q.y))*(0.75+0.60*fract(k*5.3));
  float share=exp(-14.0*reach);
  tone+=share*(fract(k*7.1)+0.45*clamp(0.5+0.9*q.x,0.0,1.0)+0.35*clamp(0.5+1.6*q.y,0.0,1.0));
  sum+=share;
  // A thorn is thick at one end and drawn out to nothing at the other. A quarter have none.
  float span=0.42+0.40*fract(k*23.0);
  float way=clamp((q.x+span)/(2.0*span),0.0,1.0);
  float off=q.y-0.18-0.8*(q.x*q.x-0.10)*(fract(k*41.0)-0.5);
  float thorn=smoothstep(0.0,0.12,way)*(1.0-smoothstep(0.80,1.0,way))*pc_gaussian(off/(0.16-0.07*way))*max(0.0,1.333*fract(k*3.1)-0.333);
  if(fract(k*17.0)<0.60)glow=max(glow,thorn); else soot=max(soot,thorn);
  spark=max(spark,step(0.95,k)*pc_gaussian(length(d*vec2(1.0,1.25))/0.16)*(0.35+0.65*fract(k*51.0)));
 }
 return vec2((0.08+tone/sum+0.85*glow)*(1.0-0.50*soot),spark);
}
// A coal that glows for a few seconds as it rises, then is lit again not far off. The first ones burn where the painter put them.
float sky_coal(vec2 p,vec2 at,float turn){
 float age=fract(turn),n=floor(turn);
 at+=step(0.5,abs(n))*vec2(200.0,90.0)*(vec2(hash(vec2(n,at.x)),hash(vec2(at.y,n)))-0.5);
 vec2 d=p-at+vec2(22.0,36.0)*(age-0.3);
 return smoothstep(0.0,0.18,age)*(1.0-smoothstep(0.55,1.0,age))*(pc_gaussian(length(d*vec2(0.62,1.0))/1.6)+0.30*pc_gaussian(length(d)/6.0));
}
vec3 smoke_sky(vec2 p,float t){
 vec2 q=p/230.0;
 vec2 climb=vec2(12.0,19.0)*t;
 // A slow swell bends everything that rises through it, so the cloud rolls instead of sliding.
 vec2 roll=vec2(smoke3(q*1.3+climb*0.0012),smoke3(q*1.3+vec2(5.2,1.3)+climb*0.0015))-0.5;
 vec2 at=(p+climb)/74.0+roll*0.9;
 float body=smoke6(at);
 float lee=smoke6(at+vec2(-0.17,0.11));
 float lit=clamp(0.5+2.3*(body-lee),0.0,1.0);
 float torn=smoke6((p+climb*1.4)/57.0+roll*1.2+vec2(4.1,8.8));
 vec2 tear=vec2(body,torn)-0.5;
 // Right of the gun the painted banks are small, and keep their places better.
 vec3 c=(1.16+0.42*pc_gaussian(length((p-vec2(585.0,282.0))/vec2(85.0,50.0))))*wash(p+(roll*vec2(44.0,38.0)+tear*vec2(46.0,40.0))*(1.0-0.45*smoothstep(690.0,790.0,p.x)));
 // Two depths of billow, each on its own way up; the swell shows now one, now the other.
 float cloud=1.0;
 if(has_smoke){
  // Laid so that the folds stand like the painted ones when the title opens.
  vec2 plate=vec2(1890.0,945.0);
  vec2 far=(p+roll*70.0)/plate;
  cloud=mix(fold(far+vec2(0.634,1.221)+climb*0.8/plate),fold(far*1.25+vec2(1.430,0.355)+climb*1.5/plate),smoothstep(-0.10,0.10,roll.x+0.5*roll.y));
 }
 float heat=clamp(dot(c,vec3(0.9,0.6,0.0))-0.10,0.0,1.0);
 float shade=(0.64+0.46*clamp(cloud,0.0,1.9))*(0.87+0.26*lit)*(0.86+0.29*smoothstep(0.28,0.72,body));
 // Where the fire is bright the painter blended it soft; only its smoke is torn.
 shade=mix(shade,mix(1.08,shade,0.60),smoothstep(0.22,0.55,c.r));
 // Flame turns from orange to red as it dims.
 c*=vec3(shade,shade*mix(1.0,shade,smoothstep(0.45,0.85,c.r)),shade);
 // Hot gas shows through the thinnest folds.
 float open=smoothstep(0.50,0.72,torn)*smoothstep(0.42,0.95,lit);
 c+=vec3(0.060,0.036,0.007)*open*heat;
 c=min(c,vec3(1.0,0.44,1.0));
 c.b*=1.0-0.65*smoothstep(0.55,0.95,c.r)*(1.0-smoothstep(430.0,540.0,p.x));
 // Right of the crew the cloud breaks up into splinters of ember, finest and hottest below the gun.
 float net=smoothstep(500.0,620.0,p.x)*smoothstep(110.0,210.0,p.y);
 if(net>0.0){
  vec2 drift=(p+climb*0.8)/7.0;
  vec2 bend=vec2(noise(drift),noise(drift+vec2(31.0,9.0)))-0.5;
  vec2 ember=sky_embers(p+vec2(3734.0,1506.0)+climb*1.15+roll*20.0+bend*1.6,t);
  float below=smoothstep(690.0,770.0,p.x)*smoothstep(225.0,275.0,p.y);
  // The hottest knot of the painting, where the splinters open like petals.
  float knot=pc_gaussian(length((p+tear*vec2(26.0,20.0)-vec2(938.0,392.0))/vec2(20.0,16.0)));
  float m=mix(1.0,ember.x,net*(0.30+0.32*below)*(0.55+0.65*smoothstep(0.40,0.62,torn))*(1.0-0.45*smoothstep(0.55,0.95,c.r)*(1.0-below))+0.25*knot);
  // Pockets of soot lie between the drifts, but never in open fire. When the title opens they are where the painted ones are.
  float pocket=net*smoothstep(640.0,740.0,p.x)*(1.0-smoothstep(0.35,0.75,c.r));
  c*=mix(1.0,mix(0.56,1.28,smoothstep(0.24,0.72,smoke3(TURN*(p+climb*1.15)/23.0+tear*2.0+vec2(15.18,57.28)))),pocket);
  c*=vec3(m,vec2(mix(sqrt(max(m,0.0)),m,smoothstep(0.30,0.80,c.r))));
  c+=vec3(0.72,0.02,0.0)*knot*smoothstep(0.60,1.50,ember.x);
  float coals=sky_coal(p,vec2(823.0,392.0),(t-42.0)/7.0)+0.7*sky_coal(p,vec2(907.0,395.0),(t-41.3)/9.4)+0.5*sky_coal(p,vec2(852.0,353.0),(t-42.5)/5.3);
  c+=vec3(1.70,0.20,0.03)*coals+vec3(0.50,0.45,0.15)*coals*coals*coals+vec3(0.90,0.20,0.09)*ember.y*net*(0.20+0.80*below)*smoothstep(0.05,0.35,c.r);
 }
 // Printed soot is never quite black.
 c+=vec3(0.006,0.016,0.014)*(1.0-smoothstep(0.10,0.78,c.r));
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
render_mode unshaded;
uniform sampler2D grit_tile : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D hole_tile : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float travel_distance = 0.0;
uniform float atmosphere_time = 14.0;
varying vec3 world;
varying vec3 own;
float hash(vec2 p){vec3 p3=fract(vec3(p.xyx)*0.1031);p3+=dot(p3,p3.yzx+33.33);return fract((p3.x+p3.y)*p3.z);}
float noise(vec2 p){vec2 i=floor(p);vec2 f=fract(p);vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);return mix(mix(hash(i),hash(i+vec2(1,0)),u.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),u.x),u.y);}
vec3 chance(vec2 p){vec3 q=fract(p.xyx*vec3(0.1031,0.1030,0.0973));q+=dot(q,q.yxz+33.33);return fract((q.xxy+q.yzz)*q.zyx);}
""" + LOW_DUST + """
void vertex(){
 own=VERTEX;
 world=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
}
// Churned mud: how far the nearest hollow is, and two chances of its own.
vec3 web(vec2 at){return texture(hole_tile,abs(2.0*fract(0.5*at)-1.0)).rgb;}
void fragment(){
 // The mud rides past; the light on it stands where the cover has it. `low` runs down
 // the picture and `side` to its left.
 vec2 ride=vec2(own.x,own.z-travel_distance);
 float low=own.z-0.825*own.x;
 float side=own.x+0.23*low+1.94;
 vec3 dust=mix(vec3(0.66,0.385,0.235),vec3(0.285,0.162,0.106),smoothstep(-4.65,-5.45,low));
 vec3 soil=dust;
 // Laid along the picture, not along the road, the mud is round to the eye.
 float down=ride.y-0.825*ride.x;
 vec2 plain=2.5*vec2(ride.x+0.23*down,0.098*down);
 float pixel=0.7*length(fwidth(plain));
 if(own.z<-3.4){
  vec2 wave=vec2(noise(ride*vec2(11.0,2.2)),noise(ride*vec2(11.0,2.2)+31.7))-0.5;
  // The pattern is mirrored, so it is turned and pushed about until no two halves match.
  vec2 push=vec2(noise(ride*vec2(2.3,0.24)+3.9),noise(ride*vec2(2.3,0.24)+17.3))-0.5;
  vec2 at=mat2(vec2(0.80,0.60),vec2(-0.60,0.80))*plain+0.16*push+0.03*wave;
  vec3 near=web(at);
  // At the bottom are hollows, each with a lit and a shaded side.
  float e=0.012;
  vec2 slope=(near.r-vec2(web(at+vec2(e,0.0)).r,web(at+vec2(0.0,e)).r))/e*0.12;
  float turned=dot(slope,vec2(0.78,-0.29)+1.1*(near.gb-0.5));
  float grit=texture(grit_tile,ride*vec2(3.1,0.62)).r-0.5;
  float tone=0.05+0.25*smoothstep(0.10,0.70,near.r)*(0.3+1.4*near.g)+0.16*turned+0.21*grit;
  // Over them the mud lies in curls: bent strokes that overlap every way, drawn out at both ends,
  // each lit from above and dark beneath. The long ones come first, the short ones over them.
  const vec2 UP=vec2(0.94,-0.34);
  float lip=0.0;
  for(int i=0;i<18;i++){
   float size=i<9 ? 4.2 : 8.0;
   vec2 g=at*size+(i<9 ? 0.0 : 19.7);
   vec2 cell=floor(g)+vec2(float(i%3-1),float((i/3)%3-1));
   vec3 h=chance(cell+0.7),k=chance(cell+53.1);
   vec2 d=g-cell-0.5-0.9*(h.xy-0.5);
   vec2 lie=normalize(vec2(-UP.y,UP.x)+UP*3.0*(h.z-0.5));
   vec2 q=vec2(dot(d,lie),dot(d,vec2(-lie.y,lie.x)));
   q.y*=sign(dot(vec2(-lie.y,lie.x),UP));
   float span=mix(0.45,0.90,k.x);
   float thin=max(1.0-q.x*q.x/(span*span),0.0);
   float wide=mix(0.09,0.40,k.y*k.y)*sqrt(thin)+0.001;
   float off=q.y-2.8*(k.z-0.5)*(q.x*q.x-0.3*span*span);
   float s=off/wide;
   float cover=step(0.001,thin)*smoothstep(0.0,max(0.60*wide,1.5*size*pixel),wide-abs(off));
   tone*=1.0-0.95*smoothstep(0.0,0.3,thin)*smoothstep(-2.2,-1.0,s)*(1.0-smoothstep(-1.0,-0.6,s));
   tone=mix(tone,0.20+1.05*(fract(k.y*7.3)-0.35)+0.38*s+0.24*grit,cover);
   lip=mix(lip,0.90*exp(-12.8*(s-0.62)*(s-0.62))*thin*fract(k.x*5.7),cover);
  }
  // Towards the lower edge the crust sinks into shade.
  float ridge=smoothstep(-6.60,-4.70,low+0.7*wave.x);
  tone=min((tone+0.22*ridge)*mix(0.86,1.0,ridge),mix(0.85,0.95,ridge));
  // Under the crust, at the lower edge, the earth is wet, with cold light on its lips.
  float wet=smoothstep(-5.20,-5.75,low+0.5*wave.x)*smoothstep(0.42,0.10,side);
  soil=mix(vec3(0.040,0.018,0.011),vec3(0.60,0.345,0.215),clamp(tone,0.0,1.0));
  soil+=mix(vec3(0.40,0.225,0.135),vec3(0.47,0.43,0.45),wet)*lip;
  // Here and there a wet grain catches the light.
  vec2 cell=at*vec2(13.0,13.0);
  vec3 grain=chance(floor(cell)+3.7);
  soil=mix(soil,vec3(0.90,0.68,0.54),step(0.76,grain.z)*(1.0-smoothstep(0.04,0.22,length(fract(cell)-0.28-0.44*grain.xy)))*(0.5+0.5*grain.x));
  // To the left, dust lies over all of it.
  soil=mix(soil,dust*(0.78+0.62*tone+0.35*lip),0.80*max(smoothstep(0.02,0.62,side),smoothstep(-4.75,-4.05,low+0.7*wave.y)));
 }
 // The hull keeps the fire off the earth beneath it. Under the nose the black runs on over the
 // ground and ends in torn patches, or its edge would be one straight line through the dust.
 soil*=1.0-0.45*(1.0-smoothstep(1.28,2.15,abs(own.x)))*(1.0-smoothstep(3.35,4.45,abs(own.z)));
 vec2 torn=vec2(noise(ride*vec2(4.6,1.7)+5.3),noise(ride*vec2(14.0,4.2)+11.9))-0.5;
 soil*=1.0-0.94*(1.0-smoothstep(1.00,1.36,abs(own.x)+0.5*torn.x+0.2*torn.y))*smoothstep(-3.98,-3.22,own.z+0.60*torn.x+0.34*torn.y);
 vec3 ray=normalize(world-CAMERA_POSITION_WORLD);
 if(ray.y>-0.064){
  vec4 cloud=low_dust(ray,atmosphere_time);
  soil=mix(soil,cloud.rgb,smoothstep(-0.043-0.021*cloud.a,-0.027,ray.y));
 }
 ALBEDO=soil;
}"""

# The loose crust before the tank: slabs that lie flat in the soil until the tracks come near, then
# break up and stand on edge against the light. The belt comes round again out of sight, under
# the bow. Wet, it draws a whole lump instead, black but for a few cold points along its top.
const CRUST_SHADER := """shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D billow_tile : filter_linear_mipmap, repeat_enable;
uniform float travel_distance = 0.0;
uniform bool wet = false;
varying vec3 pick;
varying vec3 own;
varying vec2 lie;
varying float inner;
void vertex(){
 float along=mod(INSTANCE_CUSTOM.x+travel_distance+8.0,6.4)-8.0-INSTANCE_CUSTOM.x;
 // UV2.y counts the slabs of a handful, and in its fraction runs from the rim to the middle.
 float which=floor(UV2.y);
 inner=(UV2.y-which)/0.9;
 pick=fract((INSTANCE_CUSTOM.y+0.618034*which)*vec3(7.31,3.77,11.93)+vec3(0.13,0.61,0.37));
 float x=MODEL_MATRIX[3].x;
 float low=INSTANCE_CUSTOM.x+along-0.825*x;
 lie=vec2(low,x+0.23*low+1.94);
 float broken=smoothstep(-5.95,-4.95,low+0.5*(pick.z-0.5));
 own=VERTEX;
 if(wet){
  // A lump sinks into the crust as that breaks up round it.
  VERTEX*=mix(1.0,0.40,broken);
 }else{
  float size=mix(0.012,0.050,pick.x)*mix(0.70,1.0,broken);
  float lean=mix(0.55,1.55,pick.y)*mix(0.55,1.0,broken);
  float way=mix(-1.5,1.5,fract(pick.z*5.3));
  vec3 n=vec3(sin(lean)*sin(way),cos(lean),-sin(lean)*cos(way));
  vec3 t=vec3(cos(way),0.0,sin(way));
  vec3 b=cross(t,n);
  float c=cos(TAU*pick.z);
  float s=sin(TAU*pick.z);
  vec2 p=mat2(vec2(c,s),vec2(-s,c))*VERTEX.xy;
  own=vec3(p,VERTEX.z);
  VERTEX=size*(t*p.x+b*p.y+n*VERTEX.z)+vec3(0.12*UV.x,0.45*size*sin(lean),0.17*UV2.x);
 }
 VERTEX+=inverse(mat3(MODEL_MATRIX))*vec3(0.0,0.0,along);
}
void fragment(){
 vec3 dust=mix(vec3(0.66,0.385,0.235),vec3(0.285,0.162,0.106),smoothstep(-4.65,-5.45,lie.x));
 float veil=smoothstep(0.02,0.62,lie.y);
 if(wet){
  vec3 n=normalize((INV_VIEW_MATRIX*vec4(NORMAL,0.0)).xyz);
  // The noise is read coarse, or the light would lie on the lump like hair.
  float torn=textureLod(billow_tile,own.xy*0.42+own.zx*0.31+pick.xy,2.0).r-0.5;
  float spot=textureLod(billow_tile,own.xz*0.16+pick.yz,3.0).r-0.5;
  float edge=1.0-abs(dot(normalize(NORMAL),VIEW));
  float gleam=smoothstep(0.55,0.85,edge)*smoothstep(0.10,0.50,n.y)*mix(0.09,1.0,smoothstep(0.04,0.11,spot));
  vec3 lump=vec3(0.050,0.026,0.024)+vec3(0.11,0.055,0.036)*max(0.0,dot(n,vec3(0.80,0.35,-0.48))-0.30+2.2*torn)+vec3(0.70,0.77,0.90)*gleam;
  ALBEDO=mix(lump,dust*0.72,0.72*veil);
 }else{
  // Dark at the foot, light towards the raised lip, and a hair of the fire along it.
  float torn=texture(billow_tile,own.xy*0.09+pick.xy).r-0.5;
  float face=smoothstep(-0.95,0.90,own.y);
  float tone=clamp(0.10+0.58*face+0.13*own.x+0.75*torn+0.22*(pick.y-0.5),0.0,1.0);
  float lip=(1.0-smoothstep(0.06,0.34,inner))*smoothstep(-0.05,0.60,own.y)*step(0.22,pick.z);
  vec3 slab=COLOR.rgb*mix(0.30,1.32,tone)+vec3(0.10,0.050,0.028)*lip;
  ALBEDO=mix(slab,dust*(0.48+0.55*tone+0.10*lip),0.55*veil);
 }
}"""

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
	_weave_tiles()
	_ground()
	_lamp_glow()
	_far_foot()
	_dust()
	_rising_smoke()
	_cheek_dust()
	_mud_spray()
	_mud_sheets()
	_mud_flakes()
	_plume()
	_debris()
	_grains()
	_wave_threads()
	_slam()
	_firelight()

# Set the seed before entering the tree. Preprocessing can populate
# a whole plume on entry, including when the opening pose is frozen.
func _add_particles(particles: CPUParticles3D) -> void:
	particles.use_fixed_seed = true
	particles.seed = 1988+_particles.size()*7919
	# The dust shader reads this as each puff's own patch of noise.
	particles.anim_offset_max = 1.0
	# Sort by where a bank stands. Its box changes with every puff, and two banks that
	# trade places for a frame make a whole patch of earth flash.
	particles.sorting_use_aabb_center = false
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
		for particles in _particles+_gusts:
			particles.speed_scale = 1.0 if visible and motion_enabled else 0.0
	if not visible or not motion_enabled:
		return
	atmosphere_time += delta
	motion_time += delta
	travel_distance = motion_time*TRAVEL_SPEED
	position.z = -travel_distance
	for earth: ShaderMaterial in [_dirt_material,_earth_material,_wet_material]: earth.set_shader_parameter("travel_distance",travel_distance)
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
		var impact := absf(vehicle.road_impulse(t-0.07))
		for stone in _stones:
			var kick := clampf(impact+0.48*maxf(0.0,signf(stone.position.x)*bank),0.0,1.0)
			stone.initial_velocity_max = 3.12+0.35*sin(2.35*t+stone.position.x)+1.63*kick
		# The bow slams when it drops this far in a tenth of a second. The last gust has blown
		# away by the time the next is due, so starting afresh cuts nothing short.
		if vehicle.road_impulse(t-0.1)-jolt > 0.3 and absf(t-_gust_at) > 2.6:
			_gust_at = t
			for gust in _gusts:
				gust.seed += 1
				gust.restart()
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
	var printed := Transform3D(Basis(Vector3.UP,COVER_TURN),vehicle.turret_root.position+Vector3.UP*RIDE_HEIGHT)
	_cheek.transform = Transform3D(Basis.IDENTITY,-position)*vehicle.transform*vehicle.turret_root.transform*printed.affine_inverse()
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

# The wet lumps the painter set at the frame's lower corner, as [where, turn, size]: a heap that steps
# down to the right, a low ridge to its left, and one more at the edge. All others lie by chance.
const LUMPS := [
	[Vector3(-0.810,0.02,-6.254),1.4,0.66],[Vector3(-0.811,0.02,-6.444),0.4,0.56],[Vector3(-0.811,0.02,-6.596),5.2,0.52],
	[Vector3(-0.736,0.02,-6.384),3.0,0.65],[Vector3(-0.686,0.02,-6.735),2.4,0.77],[Vector3(-0.564,0.02,-6.278),0.8,0.30],
	[Vector3(-0.613,0.02,-6.285),2.9,0.30],[Vector3(-0.665,0.02,-6.295),4.4,0.30],[Vector3(-0.912,0.02,-6.794),1.9,0.48]]

func _ground() -> void:
	_dirt_material = ShaderMaterial.new()
	_dirt_material.shader = Shader.new()
	_dirt_material.shader.code = DIRT_SHADER
	_dirt_material.set_shader_parameter("grit_tile",_dust_tiles[1])
	_dirt_material.set_shader_parameter("hole_tile",_dust_tiles[2])
	var plane := PlaneMesh.new()
	plane.size = Vector2(100,100)
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.material_override = _dirt_material
	ground.position = Vector3(0,0.03,0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)
	_earth_material = ShaderMaterial.new()
	_earth_material.shader = Shader.new()
	_earth_material.shader.code = CRUST_SHADER
	_earth_material.set_shader_parameter("billow_tile",_dust_tiles[0])
	_wet_material = _earth_material.duplicate()
	_wet_material.set_shader_parameter("wet",true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	# [mesh, how many, across, wet]: the ridge on the far side, stray slabs under the dust, wet lumps
	for field in [[_slabs(6),60,Vector2(-2.4,0.9),false],[_slabs(4),40,Vector2(0.9,6.4),false],[_lump(),150,Vector2(-2.2,0.7),true]]:
		# This throw leaves the painter's corner to his own lumps when the title opens, and strews the rest evenly.
		if field[3]: rng.seed = 263
		var crust := MultiMesh.new()
		crust.transform_format = MultiMesh.TRANSFORM_3D
		crust.use_colors = true
		crust.use_custom_data = true
		crust.mesh = field[0]
		crust.instance_count = field[1]
		for i in field[1]:
			var at := Vector3(rng.randf_range(field[2].x,field[2].y),0.03,rng.randf_range(-8.0,-1.6))
			var shape := Basis.IDENTITY
			if field[3]:
				var size: float = LUMPS[i][2] if i < LUMPS.size() else 0.16+0.62*pow(rng.randf(),2.5)
				var turn: float = LUMPS[i][1] if i < LUMPS.size() else rng.randf()*TAU
				if i < LUMPS.size(): at = LUMPS[i][0]
				shape = Basis(Vector3.UP,turn).scaled(Vector3(1.0,1.15,0.9)*0.1*size)
			crust.set_instance_transform(i,Transform3D(shape,at))
			crust.set_instance_color(i,Color("2e170d").lerp(Color("9c5e3b"),pow(rng.randf(),2.0)))
			crust.set_instance_custom_data(i,Color(at.z,rng.randf(),0,0))
		crust.custom_aabb = AABB(Vector3(-3,-0.3,-8.5),Vector3(10,1,7.5))
		var node := MultiMeshInstance3D.new()
		node.multimesh = crust
		node.material_override = _wet_material if field[3] else _earth_material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)

# A handful of slabs of dried mud: round and nearly flat, their edges curled up a little.
func _slabs(count: int) -> ArrayMesh:
	const ROUND := 14
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988+count
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var middle := PackedVector2Array()
	var chance := PackedVector2Array()
	for i in count:
		var at := Vector3(rng.randfn(),0.0,rng.randfn())
		var corners := rng.randi_range(2,4)
		var knock := rng.randf_range(0.03,0.12)
		var swing := rng.randf()*TAU
		var curl := rng.randf_range(0.15,0.55)
		var rim: Array[Vector2] = []
		for k in ROUND:
			var turn := TAU*k/ROUND
			rim.append(Vector2.from_angle(turn)*(1.0+knock*cos(corners*turn+swing)+rng.randf_range(-0.03,0.03))*Vector2(1.0,0.66))
		for k in ROUND:
			var a := rim[k]
			var b := rim[(k+1)%ROUND]
			# From the middle to a ring halfway, and from there to the rim.
			for corner in [[Vector2.ZERO,1.0],[a*0.6,0.4],[b*0.6,0.4],[a*0.6,0.4],[a,0.0],[b,0.0],[a*0.6,0.4],[b,0.0],[b*0.6,0.4]]:
				var p: Vector2 = corner[0]
				points.append(Vector3(p.x,p.y,curl*p.length_squared()))
				normals.append(Vector3(-2.0*curl*p.x,-2.0*curl*p.y,1.0).normalized())
				middle.append(Vector2(at.x,at.y))
				chance.append(Vector2(at.z,i+0.9*corner[1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = middle
	arrays[Mesh.ARRAY_TEX_UV2] = chance
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return out

# A wet lump, a metre in radius before it is scaled: a dome that is all knobs.
func _lump() -> ArrayMesh:
	const ROUND := 18
	const RINGS := 6
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	var knobs: Array[Vector3] = []
	for k in 11: knobs.append(Vector3(rng.randf_range(-1.0,1.0),rng.randf_range(0.05,1.0),rng.randf_range(-1.0,1.0)).normalized())
	var skin: Array[Vector3] = []
	for ring in RINGS+1: for k in ROUND:
		var out := 1.75*float(ring)/RINGS
		var turn := TAU*k/ROUND
		var way := Vector3(sin(out)*cos(turn),cos(out),sin(out)*sin(turn))
		var far := 0.70
		for knob in knobs: far = maxf(far,0.70+0.42*exp(-7.0*way.distance_squared_to(knob)))
		skin.append(way*far)
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	for ring in RINGS: for k in ROUND:
		var next := (k+1)%ROUND
		for corner in [[ring,k],[ring+1,k],[ring+1,next],[ring,k],[ring+1,next],[ring,next]]:
			var r: int = corner[0]
			var c: int = corner[1]
			var up := skin[maxi(r-1,0)*ROUND+(c if r else (c+ROUND/2)%ROUND)]
			var down := skin[mini(r+1,RINGS)*ROUND+c]
			var left := skin[r*ROUND+(c+ROUND-1)%ROUND]
			var right := skin[r*ROUND+(c+1)%ROUND]
			var at := skin[r*ROUND+c]
			var n := (down-up).cross(right-left)
			n = at if n.length_squared() < 0.000001 else (n if n.dot(at) > 0.0 else -n)
			points.append(at)
			normals.append(n.normalized())
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

# The air of the cover's lower half as a coarse wash: the colour of the earth hanging in it,
# and how much of it there is (the last two digits). A column to every 64 of the cover's
# pixels, from 560 left of its edge; a row to every 40 from 400 below the frame's top.
const EARTH_WASH := [
	"4c261e03 572c2403 63312b03 6e373203 7a3c3703 87423d03 95484203 a34d4703 ad504a03 cc2d2903 b3674503 a25b3f03 91513a03 7f473603 6d3e3303 5c373003 4c2f2b03 3f292603 35242103 2e201d03 2a1d1b03 8e605803 4d3c3703 24161403 21131103 21100f03",
	"4a261c03 562c2203 61312803 6c372f03 773c3503 85433d03 92494303 9f4e4803 d06a3416 b93f3a03 b4654403 9f593d03 8c4e3803 7a443403 683c3103 58353003 492e2a03 3d292603 34242103 2e201d03 2b1d1b03 92605803 8b5c5503 42322e03 09070703 1812112c",
	"4b271703 562d1b03 62331f03 6d382303 793e2703 87452c03 954c3103 c4622f20 cc704058 af411603 b8623f03 99533a03 84483503 703f3103 60372f03 52322e03 452d2903 3a282503 32242103 2e211e03 2b1e1c03 95675f03 92645c03 92645c03 18100f16 301e1ca7",
	"522c1903 5e321d03 6a392103 77402503 83462903 914e2e03 a0563303 ae5e3903 c8764ea0 b0643cac 6a382050 eb996003 78413103 64382d03 56322d03 4b2e2a03 422c2803 37282503 30242103 2c211e03 2b1f1d03 2b1d1b03 9d675f03 c4796a03 4d2c2534 080305e2",
	"2a170d03 301a1003 361e1203 3c211403 42251703 49291a03 502e1d03 eb905f52 6a4230c0 4a2a18d9 3a261d62 43322e33 eb813e10 542e2603 4b2c2803 462c2803 402c2803 34262303 2c211e03 2a1f1d03 2b1f1d03 2b1e1c03 0a070603 3e2a270a 4322171a 582a17e4",
	"20110a03 24140b03 29160d03 2e190e17 331b1019 381f1210 3e221431 88553aaa 503020e7 4c2a19fc 462b1bb5 3c1f0e5a 1404031a 351c1a03 40252203 5a30161a 5a30161f 201a1811 281b1903 4a221214 52240f24 4a1e0d1a 05030324 2819172e 532d2033 ab5224f4",
	"331b0f03 3b201203 43241418 4a28163e 522c194c 5b311c4f 64361e7c 6f3e29c8 703d21e7 9c522cfe b2673af2 452113ad 22100e31 93645c03 3e252203 5c31184c 6a3a1a57 4a241329 4a221224 5224102e 5e2a1242 5a281242 6a2e1652 62301d50 42201342 b05b31f7",
	"45251503 4f2b1808 59301b33 64361f5a 6e3c2274 7a43268e 864a2aa9 935c43c8 a35c36e7 eb9b60fe a05631fe 713c22f2 45281e2d 402a2701 714b3701 1a161409 834c342a 1d111040 0807072c 140f0e38 3a1e1450 5a321e6c 2c191356 3a1d175c 522c1d61 a9582ffb",
	"43241403 4d291715 572f1a3d 61341d5a 6b3a2074 7740248e 834728a9 ba714fc8 ab6138e7 c7723ffe 934e27fe 8f4b2afc 532f223b 0c05050a 85544612 4227231c 51322b37 3a221e57 3a1d1458 1c0d0a18 4824167c 4a2a1a74 46291f72 42221894 592f1da8 7a3f20fe",
	"3a1f1103 4223141f 4b28163d 542d195a 5d311c74 67371f8e 723c22a9 b2694cc8 86492be7 784023fe 854426fe 854729fe 592d1d51 1109083a 2012114b 2f1c1950 3a211858 23120f8a 6e3a22c8 6b3a22b4 5e321dbc 55301ca4 4d2414bd 633017e0 7b3d1cf2 924725fe",
	"2e180e03 351c101f 3c20123d 4324145a 4a271674 532c198e 5b301ba9 814b39c8 5f331de7 673723fe 482513fe 633019fe 582a1798 160c0b7f 1c15138a 45261898 74422bb0 7a462bd0 925230cc 7c4328e0 723c22cc 673519d6 a55d36fb a85d32fe b7693bfe a45f39fe",
	"2b160d03 311a0f1b 381d1136 3e211350 45241567 4c28177e 542c1997 653a2bb2 5b2e1acd 5f331ffd 60311cfd 3d1e10fd 462716f4 442112d5 6c381fbf 753f22d4 894c2ce2 8b502ff0 96532ef4 a9643df6 dd8754f9 d37f50fc b3714cfd a5694afd 553125fd 693326fd",
	"321b0f03 3a1f1118 42231430 49271646 512b185a 5a2f1b6e 63341e84 6d39219b 753920b3 6a3218c5 b05c38c5 b8613bc5 8b4424c5 9a5632c3 80492ebf 5f3823c3 55301ec5 563221c5 4b2c1fc5 3e2418c5 311d12c5 3e2519c5 43271bc5 3a2016c5 3c2219c5 4a2a1cc5"]

static func _earth_wash() -> Image:
	var wash := Image.create(26,EARTH_WASH.size(),false,Image.FORMAT_RGBA8)
	for y in EARTH_WASH.size():
		var row: PackedStringArray = EARTH_WASH[y].split(" ")
		for x in 26: wash.set_pixel(x,y,Color(row[x]))
	return wash

# How much earth hangs at a place of the picture.
func _thick(at: Vector2) -> float:
	return _wash.get_pixel(clampi(roundi((at.x+560.0)/64.0),0,25),clampi(roundi((at.y-400.0)/40.0),0,12)).a

# The place at depth `z` that the resting camera shows at a point of the cover.
static func _place(at: Vector2, z: float) -> Vector3:
	var ray := Basis.from_euler(CAMERA_ROT,EULER_ORDER_YXZ)*Vector3(at.x-AXIS.x,AXIS.y-at.y,-FOCAL)
	return CAMERA_POS+Vector3.UP*RIDE_HEIGHT+ray*((z-CAMERA_POS.z)/ray.z)

# The bank leans forward: the lower the earth hangs, the nearer it is. On the far side it
# stays behind the ridge of broken crust.
static func _depth(at: Vector2) -> float:
	return lerpf(lerpf(-4.9,-5.9,smoothstep(680.0,840.0,at.y)),-5.15,smoothstep(520.0,660.0,at.x)*smoothstep(700.0,800.0,at.y))

# Sow an emitter over many places, each [where, which way, colour]. What leaves from one
# passes it halfway through its life.
static func _sow(earth: CPUParticles3D, places: Array, life: float, speed: Vector2, spread: float, fall := 0.0) -> void:
	var points := PackedVector3Array()
	var ways := PackedVector3Array()
	var colours := PackedColorArray()
	for place in places:
		points.append(place[0]-place[1]*0.25*life*(speed.x+speed.y)+Vector3.UP*0.125*fall*life*life)
		ways.append(place[1])
		colours.append(place[2])
	earth.emission_shape = CPUParticles3D.EMISSION_SHAPE_DIRECTED_POINTS
	earth.emission_points = points
	earth.emission_normals = ways
	earth.emission_colors = colours
	earth.direction = Vector3(0,0,1)
	earth.spread = spread
	earth.gravity = Vector3.DOWN*fall
	earth.initial_velocity_min = speed.x
	earth.initial_velocity_max = speed.y
	earth.lifetime = life
	earth.preprocess = life
	earth.local_coords = true
	earth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# Out from the tracks and up beside the tank, towards the eye in front of it.
static func _outward(x: float) -> Vector3:
	var out := smoothstep(330.0,60.0,x)-smoothstep(880.0,1000.0,x)
	return Vector3(out,0.45*absf(out)+0.10,-1.0+absf(out)).normalized()

# Airborne earth, worked in the same facets and strokes as the hero's coat. The pattern
# belongs to the puff and keeps its own size. The light on it, and how thick it lies, stay
# where the cover has them: the earth streams through, and the picture holds.
const DUST_SHADER := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform sampler2D billow_tile : filter_linear_mipmap, repeat_enable;
uniform sampler2D relief_tile : filter_linear_mipmap, repeat_enable;
uniform sampler2D tooth_tile : filter_linear_mipmap, repeat_enable;
uniform sampler2D tone_tile : filter_linear_mipmap, repeat_enable;
uniform sampler2D wash : filter_linear, repeat_disable;
uniform bool washed = false;
uniform vec3 lens;
uniform float paint = 0.0;
uniform bool flat_card = false;
uniform bool full = false;
varying vec2 at;
varying vec2 lamp;
varying vec2 cover;
varying float chance;
void vertex(){
 float turn=INSTANCE_CUSTOM.x;
 mat2 roll=mat2(vec2(cos(turn),-sin(turn)),vec2(sin(turn),cos(turn)));
 vec2 metres=VERTEX.xy*length(MODEL_MATRIX[0].xyz);
 at=metres+8.0*fract(INSTANCE_CUSTOM.z*vec2(7.31,3.77)+vec2(0.13,0.61));
 lamp=vec2(0.0045,-0.0100)*roll;
 chance=fract(INSTANCE_CUSTOM.z*11.93+0.37);
 vec4 middle=VIEW_MATRIX*vec4(MODEL_MATRIX[3].xyz,1.0);
 middle.xy+=roll*metres;
 cover=lens.xy+lens.z*vec2(middle.x,-middle.y)/-middle.z;
 POSITION=PROJECTION_MATRIX*middle;
}
const mat2 TURN=mat2(vec2(0.62,0.71),vec2(-0.71,0.62));
float strokes(vec2 p,float pick){return mix(texture(tooth_tile,p,0.5).r,texture(tooth_tile,TURN*p+0.37,0.5).r,pick);}
float swell(vec2 p,float pick){return mix(textureLod(tooth_tile,p,2.0).r,textureLod(tooth_tile,TURN*p+0.37,2.0).r,pick);}
// The air at a place of the picture. Slow billows, which stand still with it, tear its borders;
// past the cover's edge the light runs on. In its shadows the dust is rust, never blue.
vec4 air_at(vec2 p){
 // Past the cover's edge its crest swells and sinks, so that it is no straight wall.
 float past=smoothstep(20.0,-190.0,p.x);
 p+=vec2(110.0,80.0+70.0*past)*(vec2(texture(billow_tile,p*0.0012).r,texture(billow_tile,p.yx*0.0012+0.37).r)-0.5);
 p.y-=30.0*past;
 p.x=max(p.x,24.0+0.16*(p.x-24.0));
 vec4 air=texture(wash,((p-vec2(-560.0,400.0))/vec2(64.0,40.0)+0.5)/vec2(26.0,13.0));
 air.gb=min(air.gb,air.r*vec2(0.70,0.46));
 air.rgb*=mix(1.0,mix(0.42,1.0,smoothstep(0.45,0.98,air.a)),past);
 return air;
}
void fragment(){
 float n=texture(billow_tile,at*0.30).r-0.5;
 float rim=1.0-2.0*length(UV-0.5);
 float pick=smoothstep(-0.025,0.025,texture(relief_tile,at*0.10+vec2(0.71,0.13)).r-0.55);
 vec2 s=at*1.12;
 vec2 p=at*2.8;
 float worm=strokes(s,pick);
 float tooth=0.35*(worm-strokes(s+lamp,pick))+0.65*(worm-swell(s,pick));
 float own=mix(texture(tone_tile,p,1.2).r,texture(tone_tile,TURN*p+0.37,1.2).r,pick)-0.5;
 float broad=texture(tone_tile,TURN*p*0.57+0.11,1.2).r-0.5;
 float hue=0.55*broad+0.55*(texture(tone_tile,p*0.77+vec2(0.23,0.61),1.2).r-0.5);
 vec4 air=COLOR;
 float worked=paint;
 if(washed){
  vec4 there=air_at(cover);
  // Where the dust is thin it is only air, and shows no brush.
  worked*=smoothstep(0.20,0.85,there.a);
  // Over bare steel the haze is thin and smooth: no stroke shows in it.
  air=vec4(there.rgb,COLOR.a*(full ? 0.72 : (flat_card ? 0.62*there.a*smoothstep(0.15,0.50,there.a) : 1.0-pow(1.0-there.a,0.16))));
 }
 float light=1.0+0.9*n;
 if(flat_card){
  // Ribbons of thick paint: crisp along one side and lost on the other, some lighter, some darker.
  float fold=4.0*textureLod(billow_tile,at*vec2(0.45,1.00),2.0).r+chance;
  float band=fract(fold);
  air.a*=smoothstep(0.0,0.30,band)*(1.0-smoothstep(0.45,1.0,band));
  light*=mix(0.74,1.26,fract(0.618*floor(fold)+chance));
 }
 // What is dark in the dust is redder too, and what is light is paler.
 ALBEDO=air.rgb*pow(vec3(light),vec3(1.0,1.25,1.55))*(1.0+worked*(0.35*(0.6*own+0.5*broad)+0.26*hue*vec3(0.45,-0.10,-0.85)))*(1.0+(2.9+4.0*n)*worked*tooth);
 ALPHA=clamp(air.a*smoothstep(0.0,flat_card ? 0.40 : 0.85,rim+1.4*n),0.0,1.0);
}"""

# The grain of everything that flies or lies here: soft billows, grit, and how far the nearest
# of many round holes is.
func _weave_tiles() -> void:
	for spec in [[88,0.0275,5],[7,0.30,2]]:
		var noise := FastNoiseLite.new()
		noise.seed = spec[0]
		noise.frequency = spec[1]
		noise.fractal_octaves = spec[2]
		_dust_tiles.append(_tile(noise.get_seamless_image(512,512,false,false,0.1,false)))
	var holes := FastNoiseLite.new()
	holes.seed = 1988
	holes.noise_type = FastNoiseLite.TYPE_CELLULAR
	holes.cellular_distance_function = FastNoiseLite.DISTANCE_HYBRID
	holes.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	holes.cellular_jitter = 1.0
	holes.fractal_type = FastNoiseLite.FRACTAL_NONE
	holes.frequency = 8.0/320.0
	holes.domain_warp_enabled = true
	holes.domain_warp_fractal_type = FastNoiseLite.DOMAIN_WARP_FRACTAL_NONE
	holes.domain_warp_amplitude = 24.0
	holes.domain_warp_frequency = 0.015
	var far := holes.get_image(320,320).get_data()
	holes.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	var chance := holes.get_image(320,320).get_data()
	holes.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	var fold := holes.get_image(320,320).get_data()
	var web := PackedByteArray()
	web.resize(4*far.size())
	for i in far.size():
		web[4*i] = far[i]
		web[4*i+1] = chance[i]
		web[4*i+2] = (chance[i]*137)%256
		web[4*i+3] = fold[i]
	_dust_tiles.append(_tile(Image.create_from_data(320,320,false,Image.FORMAT_RGBA8,web)))

static func _tile(image: Image) -> ImageTexture:
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

func _dust_material(paint := 1.0) -> ShaderMaterial:
	if _dust_shader == null:
		_dust_shader = Shader.new()
		_dust_shader.code = DUST_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = _dust_shader
	mat.set_shader_parameter("billow_tile",_dust_tiles[0])
	mat.set_shader_parameter("lens",Vector3(AXIS.x,AXIS.y,FOCAL))
	if not _finish.is_empty():
		mat.set_shader_parameter("relief_tile",_finish.detail)
		mat.set_shader_parameter("tooth_tile",_finish.hair)
		mat.set_shader_parameter("tone_tile",_finish.tones)
		mat.set_shader_parameter("paint",paint)
	return mat

# Past the cover's left edge the dust runs on as it is there: the place whose air a place has.
static func _run_on(at: Vector2) -> Vector2:
	return Vector2(maxf(at.x,24.0+0.16*(at.x-24.0)),at.y)

# The far track does not stand on a line: its foot is lost in dust that hangs over the soil, as
# on the cover. It belongs to the ground, not to the tank, so it stays while the tank rocks.
func _far_foot() -> void:
	var at := func(u: float, v: float) -> Vector3: return _place(Vector2(lerpf(796.0,1040.0,u),lerpf(686.0,822.0,v)),-5.15)
	CoverHero._melt(self,"FootVeil",[CoverHero._tail_tones(at,[
		"2c160e00 2b160e00 24120c00 1b0e0a00 1a0d0900 1e0f0b00 23110d00 27130d00 23100b00 210e0900 26100a00 2b140d00 30150d00 31170d00 361a1000 371b1100 361b1100 381c1100 3e1f1200 79442900 8b4f2e00 8f4f2c00 8e4c2900 8d482500 8c472500",
		"371d1300 31191002 25130c09 1b0e0a01 1a0e0a00 1d0f0b00 23120d00 27130e00 25110c00 210e0900 25100a00 28120b00 2e150b00 381a0f00 371b1000 351a1000 381c1000 3b1d110c 42221418 6a3b2421 7d462931 8a4a2828 8948250e 83422201 7f3f2000",
		"3a1e1400 32191001 26130c08 1c0f0a02 1a0e0a00 1e0f0b00 26130e00 28140f00 26130d00 26110b07 220f090f 26110902 33170d00 411f1100 3c1d1100 371b1000 3e1f1116 4121133e 4a26165a 6738215c 763f2361 8748264c 88472520 7c3f2003 773c1f00",
		"391f1400 341b1102 2b160e08 23120c06 1e0f0a00 21100b00 2a150e00 2e171000 2e170f01 2d160d26 26110a39 26110a1b 34170d00 43201200 3d1f1201 3c1e1117 41211242 46231370 4d271590 5f321c8b 6c392087 7e432573 81432437 743b1f06 6e381d00",
		"3b1f1400 381e1307 2e180f18 28140d2b 26120c2a 27130c1e 2b160f08 32191001 30180f13 2c150c49 2b140b60 2a130b3d 32170d05 401f1100 3a1d101c 391c0f46 3f1f1176 452211a8 4d2613c8 582e19c1 68371fb8 7a4225ae 7b402361 6d381d0b 6a351b00",
		"41221500 3a1f1412 311a114b 2f191097 32180f9a 31180e7a 331a1142 3b1f1322 3b1e1142 32180d76 32170c87 30160c69 36180d2a 4421111c 40201153 3d1e1083 432110b8 492412e5 542b16f9 63341cf8 723d22f6 7d4426ec 793f2187 6d361b10 6d351900",
		"46251600 3f23161e 3a201584 3d2115e2 3a1e12de 3a1d11c3 3f211393 4b281775 4d271590 432111b2 3c1c0fbd 36190daf 3f1d0f88 4d24126f 49251396 462211be 4b2411eb 552914ff 633119ff 6e3a1fff 773f22ff 7a4123d3 713a1e68 6f361a0c 75381a00",
		"502b1a00 4c2b1b25 49281a97 452517fa 3e2013f7 402012ea 4c2716d8 5b2f1ad3 572b16e2 502714ee 4a2312f2 492312ee 522814e2 592c15d0 582c15d6 582b14eb 622f16ff 683218ff 6e361aff 783d1eff 7d4121f8 7b4021ad 743b1d50 7c3e1e09 88421e00",
		"582f1b00 512c1b24 4a271886 492515ee 442213ff 482312ff 522915ff 5e3018ff 69351bff 68331bff 633018ff 5d2d17ff 5c2d16ff 5d2e15ff 602f16ff 673217ff 7a3d1dff 773c1eff 72391aff 80401fff 7e4222ee 8043229d 87462446 8b462308 92462100",
		"572c1900 51291723 46231375 4b2514d3 4e2714fd 552914ff 5e2e16ff 70391bff 844423ff 854424ff 783c1fff 6d351aff 623117ff 602f16ff 633117ff 763b1cff 884723ff 804422ff 7c4020ff 814322ff 804423f3 844523a1 8c492543 90492507 8f472200",
		"52291600 55291527 4f271475 552b16c2 5e2f18f5 602f17ff 71381aff 8e4a24ff 944e29ff 934d28ff 894725ff 7e4021ff 753d1eff 6b371aff 6e381bff 864623ff 8e4d27ff 8d4c27ff 914d29ff 8b4b29ff 8c4c28fc 8d4b26aa 8e4a2741 934b2506 934b2400",
		"5a2d1600 5f2e162f 602f1782 67351bc6 6e391cf6 763c1dff 8a4824ff 9a532bff 96502aff 904d28ff 8f4c27ff 8b4a26ff 884a26ff 824522ff 824422ff 8f4d28ff 9d562dff a3592fff a35a32ff 9d5730ff 9c552dfe 9b542bae 9a552f41 9f562e06 a2562b00",
		"68341900 6b361935 6f381996 7e4321da 8b4c29fe 914f2bff 995530ff 9b5630ff 934f29ff 8a4a25ff 924f28ff 96522cfd 9a552ef9 99532af3 98522ced 9b552ee5 a75c31dc ae6136d2 ac6239c7 ad6237bb aa5f34ae aa5f3575 ab623a2b b0653b04 b1643700",
		"793e1e00 8143203a 82441fa9 9c5a33e7 a7643ded a3603ae6 a35f38dd a25d37d3 995630c8 99562ebc 9d5a31b0 a76137a3 ab623796 a85c3088 a65e347b a35c336d 9d572e60 aa623953 b3693e47 b76a3e3b b56b4030 b36c441e b46c420a b76d4201 b86c4000",
		"96512a00 98542c2a a35d336d b46f4587 b470497c ad69436f ac663e61 ab653d54 a6663f48 ae6b403c ac683d31 b1693d26 ae65391d ae633715 ab63390d 9f593108 81442103 a25d3501 be744700 c3794a00 b26a3f00 ab633a00 af6b4100 ad694000 99522b00",
		"81452300 86492600 7f452500 854a2900 8a4e2c00 8e502e00 81472700 84482700 874a2800 884b2800 8a4b2900 96542e00 97542e00 97542e00 97542e00 904f2b00 92502c00 94522c00 96532d00 98542e00 9a552f00 9b552f00 9b552e00 4e2a1700 00000000"])])

func _dust() -> void:
	_wash = _earth_wash()
	var field := ImageTexture.create_from_image(_wash)
	var grow := Curve.new()
	grow.add_point(Vector2(0.0,0.55))
	grow.add_point(Vector2(1.0,1.0))
	var veil := Gradient.new()
	veil.colors = PackedColorArray([Color(1,1,1,0),Color.WHITE,Color.WHITE,Color(1,1,1,0)])
	veil.offsets = PackedFloat32Array([0.0,0.25,0.6,1.0])
	# First what hangs behind the tank: past the far track, where it shows the edge, and under
	# the turret's tail, where the fire would. Then the soft bank before the tank, then the
	# strokes the painter worked over it.
	for layer in 3:
		var behind: bool = layer == 0
		var strokes: bool = layer == 2
		var rng := RandomNumberGenerator.new()
		rng.seed = 1987+layer
		var places := []
		while places.size() < (384 if behind else 1024):
			if behind:
				var tail := places.size() >= 256
				var edge := Vector2(rng.randf_range(-15.0,140.0),rng.randf_range(515.0,615.0)) if tail else Vector2(rng.randf_range(955.0,1130.0),rng.randf_range(520.0,880.0))
				places.append([_place(edge,2.4 if tail else -3.0),Vector3(0.15 if tail else -0.5,0.85,0.0).normalized(),Color.WHITE])
				continue
			var at := Vector2(rng.randf_range(-620.0,1100.0),rng.randf_range(390.0,910.0))
			if _thick(_run_on(at)) < 0.02 or (at.y > 836.0 and at.x > 620.0): continue
			places.append([_place(at,_depth(at)-(0.1 if strokes else 0.0)),_outward(at.x),Color.WHITE])
		var dust := CPUParticles3D.new()
		_sow(dust,places,2.4,Vector2(0.25,0.59),18.0)
		var puff := QuadMesh.new()
		puff.size = Vector2.ONE*(0.62 if strokes else 0.42)
		var mat := _dust_material(0.0 if layer == 1 else 1.1)
		mat.set_shader_parameter("flat_card",strokes)
		mat.set_shader_parameter("full",behind)
		mat.set_shader_parameter("wash",field)
		mat.set_shader_parameter("washed",true)
		mat.render_priority = int(strokes)
		puff.material = mat
		dust.mesh = puff
		dust.amount = [135,1500,320][layer]
		dust.angle_min = -70.0 if strokes else -180.0
		dust.angle_max = -dust.angle_min
		dust.angular_velocity_min = -12.0
		dust.angular_velocity_max = 12.0
		dust.scale_amount_min = 0.7
		dust.scale_amount_max = 1.3
		dust.scale_amount_curve = grow
		dust.color_ramp = veil
		_add_particles(dust)

# Low-density practical smoke climbs from behind the flanks and drifts downwind.
# It shares the dust texture and explicit particle lifecycle, never a shader TIME clock.
func _rising_smoke() -> void:
	var soot := _dust_material(0.6)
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
		# Seen against the blaze behind the turret's tail, the haze is lit through, not dark. Beside the
		# gun it is soot, and thin: the fire behind the loader has to shine through it.
		var colour := Color(0.107,0.059,0.051,0.05) if side < 0.0 else Color(0.98,0.33,0.07,0.16)
		var ramp := Gradient.new()
		ramp.colors = PackedColorArray([Color(colour,0.0),colour,Color(colour.lightened(0.1),0.0)])
		ramp.offsets = PackedFloat32Array([0.0,0.22,1.0])
		smoke.color_ramp = ramp
		_add_particles(smoke)

# The far cheek is lost in a small tan cloud that rolls up off the deck, lit where it leaves
# the plate and redder as it thins into the smoke. It hangs behind the gun's mount and before
# the cheek, so the mount keeps its crisp edge, and turns with them, so the plate's own edge
# never swings out of it.
func _cheek_dust() -> void:
	var places := []
	for bank: Array in [
		[Color("ac6740"),731,868],[Color("a76340"),743,879],[Color("9e6140"),752,892],[Color("9b603e"),763,904],[Color("8f5c3c"),772,916],
		[Color("96603f"),784,926],[Color("7e5236"),790,938],[Color("7c4e30"),804,949],[Color("744529"),818,957],[Color("6e4128"),832,967],
		[Color("82502f"),846,977],[Color("7e492c"),864,984],[Color("5c2c1ab0"),886,986],[Color("7e422680"),794,925],[Color("743a2070"),808,938],
		[Color("642f1b78"),826,951],[Color("6a331f88"),848,964],[Color("60301e80"),872,973],[Color("50210f70"),896,980],[Color("9b4a2c70"),773,906],[Color("a0452a60"),760,890]]:
		places.append([_place(Vector2(bank[1],bank[2]-500.0),-2.1),Vector3(-0.62,0.76,0.0).normalized(),bank[0]])
	var dust := CPUParticles3D.new()
	_cheek = dust
	_sow(dust,places,2.6,Vector2(0.03,0.10),20.0)
	var puff := QuadMesh.new()
	puff.size = Vector2.ONE*0.25
	puff.material = _dust_material(0.6)
	dust.mesh = puff
	dust.amount = 84
	dust.angle_min = -180.0
	dust.angle_max = 180.0
	dust.angular_velocity_min = -10.0
	dust.angular_velocity_max = 10.0
	dust.scale_amount_min = 0.8
	dust.scale_amount_max = 1.3
	var veil := Gradient.new()
	veil.colors = PackedColorArray([Color(1,1,1,0),Color(1,1,1,0.38),Color(1,1,1,0.38),Color(1,1,1,0)])
	veil.offsets = PackedFloat32Array([0.0,0.3,0.6,1.0])
	dust.color_ramp = veil
	_add_particles(dust)

# A crumb of dry earth: five straight breaks, no two alike.
const CRUMB_SHADER := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
varying vec2 at;
varying vec2 pick;
void vertex(){
 float turn=INSTANCE_CUSTOM.x;
 pick=fract(INSTANCE_CUSTOM.z*vec2(7.31,3.77)+vec2(0.13,0.61));
 at=2.0*UV-1.0;
 vec4 middle=VIEW_MATRIX*vec4(MODEL_MATRIX[3].xyz,1.0);
 middle.xy+=mat2(vec2(cos(turn),-sin(turn)),vec2(sin(turn),cos(turn)))*VERTEX.xy*length(MODEL_MATRIX[0].xyz);
 POSITION=PROJECTION_MATRIX*middle;
}
void fragment(){
 float far=0.0;
 for(int i=0;i<5;i++){
  float k=float(i);
  float a=1.2566*(k+0.7*fract(pick.x*(13.0*k+5.0)));
  far=max(far,dot(at,vec2(cos(a),sin(a)))/mix(0.48,0.86,fract(pick.y*(17.0*k+3.0))));
 }
 // Worn a little round.
 far=mix(far,1.45*length(at),0.35);
 ALBEDO=COLOR.rgb;
 ALPHA=COLOR.a*(1.0-smoothstep(0.80,1.06,far));
}"""

func _grains() -> void:
	# Sand in the dust: black crumbs with hard edges, and here and there a grain that has caught
	# the fire, as the cover is peppered with them.
	var sand := ShaderMaterial.new()
	sand.shader = Shader.new()
	sand.shader.code = CRUMB_SHADER
	# Over the bank and the strokes in it: everything here stands at one place, so nothing else
	# would decide which is drawn last.
	sand.render_priority = 2
	var grain := QuadMesh.new()
	grain.size = Vector2(0.0125,0.0160)
	grain.material = sand
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	var glow := [Color("ffa45c"),Color("ff8038"),Color("ec6726"),Color("d2521c")]
	# [where, how many, smallest, largest, burning, fall]: 0 in the bank, 1 over the heap, 2 before the tracks
	for spec in [[0,1000,0.45,1.20,false,2.4],[0,150,1.4,3.5,false,2.8],[0,160,0.45,1.05,true,1.6],[1,430,0.40,0.85,true,2.4],[2,170,0.42,0.95,true,0.7]]:
		var places := []
		while places.size() < 384:
			var at := Vector2(rng.randf_range(-540.0,1100.0),rng.randf_range(520.0,880.0))
			var near := false
			match spec[0]:
				0:	# Thickest where the tracks throw, on both flanks.
					near = rng.randf() < _thick(_run_on(at))*(0.22+0.78*smoothstep(280.0,150.0,at.x)*smoothstep(-640.0,0.0,at.x)+1.3*smoothstep(700.0,860.0,at.x)*smoothstep(720.0,790.0,at.y)+0.6*smoothstep(960.0,1000.0,at.x))
				1: near = at.x > 195.0 and at.x < 850.0 and (_heaped(at) >= 0.0 or (at.x < 400.0 and at.y > 620.0 and at.y < _wave_at(at.x).y))
				2: near = (at.x > 190.0 and at.x < 390.0 and at.y > 630.0 and at.y < 800.0) or (at.x > 832.0 and at.x < 990.0 and at.y > 560.0 and at.y < 790.0)
			if not near: continue
			var way := Vector3(rng.randf_range(-0.5,0.5),1.0,-0.3).normalized() if spec[0] > 0 else (_outward(at.x)+Vector3(0,0.5,0)).normalized()
			# In the light of the near bank a grain that has caught the fire is almost white.
			var shade: Color = Color("1a0b05").lerp(Color("6a3118"),rng.randf()*rng.randf())
			if spec[4]: shade = Color("ffdcb2") if at.x < 150.0 and spec[0] == 0 and rng.randf() < 0.65 else glow[rng.randi()%4]
			places.append([_place(at,_depth(at)-0.4),way,shade])
		var grains := CPUParticles3D.new()
		_sow(grains,places,1.1,Vector2(0.1,0.45) if spec[0] == 2 else Vector2(0.3,1.1),34.0,spec[5])
		grains.mesh = grain
		grains.amount = spec[1]
		grains.angle_min = -180.0
		grains.angle_max = 180.0
		grains.scale_amount_min = spec[2]
		grains.scale_amount_max = spec[3]
		var hold := Curve.new()
		for p in [Vector2(0.0,0.0),Vector2(0.08,1.0),Vector2(0.85,1.0),Vector2(1.0,0.0)]: hold.add_point(p)
		grains.scale_amount_curve = hold
		_add_particles(grains)
	var haze := GradientTexture2D.new()
	haze.width = 32
	haze.height = 32
	haze.fill = GradientTexture2D.FILL_RADIAL
	haze.fill_from = Vector2(0.5,0.5)
	haze.fill_to = Vector2(1.0,0.5)
	haze.gradient = Gradient.new()
	haze.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0.78),Color(1,1,1,0)])
	haze.gradient.offsets = PackedFloat32Array([0,0.41,1])
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	lit.billboard_keep_scale = true
	lit.vertex_color_use_as_albedo = true
	lit.albedo_texture = haze
	lit.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lit.render_priority = 1
	var soft := QuadMesh.new()
	soft.size = Vector2(0.012,0.016)
	soft.material = lit
	# Light ash drifts across the backlight, above the heavier sand.
	var ash := CPUParticles3D.new()
	ash.mesh = soft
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
	sparks.mesh = soft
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
	# Wet earth sprayed off the front of each track in broken pieces, paler where the lamps reach them or the dust behind them is lit.
	var crumbs := [Color("140a07"),Color("341b11"),Color("7a452a")]
	# [centre, extents, direction, amount, top speed, which throw, shades]
	for spec in [
		[Vector3(0.0,0.087,-5.853),Vector3(2.15,0.029,0.39),Vector3(-0.11,0.37,-0.86),36,1.41,0,[Color("21120c"),Color("452616"),Color("7c4527")]],
		# Bursts of crumbs where the tracks bite.
		[Vector3(0.96,0.36,-5.02),Vector3(0.20,0.12,0.14),Vector3(-0.34,0.92,-0.30),40,2.31,1,[Color("1c0f0a"),Color("4a2816"),Color("90532f")]],
		[Vector3(1.45,0.26,-5.20),Vector3(0.30,0.09,0.14),Vector3(0.05,0.94,-0.35),46,2.31,1,crumbs],
		[Vector3(1.98,0.42,-4.92),Vector3(0.14,0.14,0.20),Vector3(0.30,0.92,-0.25),24,2.31,1,crumbs],
		[Vector3(-1.22,0.36,-4.55),Vector3(0.26,0.12,0.16),Vector3(0.36,0.90,-0.30),20,2.31,1,crumbs]]:
		var pieces := _spray(spec,spec[3],Vector2(0.24,spec[4]),4.0)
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
func _handful(crumbs: int, reach: float, lump := true) -> ArrayMesh:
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
		var piece := _clod(0.022*(1.0 if whole else rng.randf_range(0.26,0.66)),int(whole)).surface_get_arrays(0)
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
		_thrown = [_handful(4,0.062),_handful(18,0.085,false)]
		for mesh in _thrown: mesh.surface_set_material(0,mat)
	earth.mesh = _thrown[throw]
	var grow := Curve.new()
	for p in [Vector2(0.0,0.0),Vector2(0.10,1.0),Vector2(0.78,1.0),Vector2(1.0,0.0)]: grow.add_point(p)
	earth.scale_amount_curve = grow
	var mix := Gradient.new()
	mix.colors = PackedColorArray(shades)
	mix.offsets = PackedFloat32Array([0.0,0.62,1.0])
	earth.color_initial_ramp = mix

# Wet earth leaves the tracks in flakes: thin, bent, with a few long points and hollow sides.
# Each turns as it flies, so the light runs across it from the point to the root, and an edge
# that faces the fire draws a hair of it. They are solid: nothing has to be sorted.
const FLAKE_SHADER := """shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D billow_tile : filter_linear_mipmap, repeat_enable;
varying vec3 own;
varying vec2 leaf;
varying float inner;
void vertex(){
 // UV and UV2 hold where this flake lies in the handful, and its own chance.
 vec3 middle=vec3(UV,UV2.x);
 vec3 pick=fract((INSTANCE_CUSTOM.z+UV2.y)*vec3(7.31,3.77,11.93)+vec3(0.13,0.61,0.37));
 own=pick;
 leaf=VERTEX.xy;
 inner=dot(VERTEX.xy,VERTEX.xy)>0.0 ? 1.0 : 0.0;
 float age=INSTANCE_CUSTOM.y;
 // Many small ones, a few large.
 VERTEX*=mix(0.016,0.041,pick.x*pick.x)*vec3(1.0,mix(0.75,1.2,pick.y),mix(0.5,1.4,pick.z));
 vec3 axis=normalize(pick.yzx-vec3(0.41,0.23,0.57));
 float turn=TAU*(5.0*pick.y+age*mix(-0.8,0.8,pick.z));
 float s=sin(turn);
 float c=cos(turn);
 VERTEX=VERTEX*c+cross(axis,VERTEX)*s+axis*dot(axis,VERTEX)*(1.0-c);
 NORMAL=normalize(NORMAL*c+cross(axis,NORMAL)*s+axis*dot(axis,NORMAL)*(1.0-c));
 float swell=smoothstep(0.0,0.10,age)*(1.0-smoothstep(0.78,1.0,age));
 VERTEX+=middle*(0.6+1.2*age)/max(swell,0.05);
}
void fragment(){
 vec3 n=normalize(NORMAL);
 n*=sign(dot(n,VIEW));
 float torn=texture(billow_tile,leaf*0.05+own.xy).r-0.5;
 // Lit from the upper left, dying away towards the root.
 float lit=clamp(0.30+0.62*dot(n,vec3(-0.53,0.84,0.12))+0.42*leaf.x+0.8*torn,0.0,1.0);
 ALBEDO=COLOR.rgb*mix(0.16,1.35,lit*lit);
 float facing=dot(n,vec3(0.84,0.53,0.06))+0.6*leaf.x;
 ALBEDO+=vec3(0.42,0.18,0.07)*(1.0-smoothstep(0.03,0.20,inner))*smoothstep(-0.2,0.8,facing)*step(0.25,own.z);
}"""

func _flakes(count: int, reach: float, throw: int, blunt := false) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988+throw
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var middle := PackedVector2Array()
	var chance := PackedVector2Array()
	for i in count:
		var at := Vector3(rng.randfn(),rng.randfn(),rng.randfn())*reach if count>1 else Vector3.ZERO
		# Three to five corners, the first drawn out; the edge runs a little hollow from each to the next.
		var tips: Array[Vector2] = []
		var many := rng.randi_range(5,6) if blunt else rng.randi_range(3,5)
		for k in many: tips.append(Vector2.from_angle(TAU*(k+(rng.randf_range(-0.25,0.25) if k else 0.0))/many)*(rng.randf_range(0.8,1.05) if blunt else (rng.randf_range(0.7,1.1) if k else 1.3)))
		var bend := rng.randf_range(0.3,0.9)*(1.4 if blunt else 1.0)*signf(rng.randf()-0.5)
		var ring: Array[Vector3] = []
		for k in many:
			var a := tips[k]
			var b := tips[(k+1)%many]
			var hollow := (a+b)*(rng.randf_range(0.47,0.62) if blunt else rng.randf_range(0.22,0.48))
			for step in 4:
				var p := a.lerp(hollow,step*0.25).lerp(hollow.lerp(b,step*0.25),step*0.25)
				ring.append(Vector3(p.x,p.y,bend*(0.35*p.y*p.y-0.8*p.x*p.x)))
		for k in ring.size():
			for p: Vector3 in [Vector3.ZERO,ring[k],ring[(k+1)%ring.size()]]:
				points.append(p)
				normals.append(Vector3(1.6*bend*p.x,-0.7*bend*p.y,1.0).normalized())
				middle.append(Vector2(at.x,at.y))
				chance.append(Vector2(at.z,fposmod(0.618034*i,1.0)))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = middle
	arrays[Mesh.ARRAY_TEX_UV2] = chance
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return out

# The wave of earth at the foot of the near track as the cover has it: across, its crest and
# its foot, in the cover's pixels. It climbs beside the track, breaks and runs out under the bow.
const WAVE := [Vector4(-170,812,836,0.40),Vector4(-60,794,840,0.46),Vector4(60,772,842,0.52),Vector4(130,756,842,0.55),Vector4(172,720,842,0.52),Vector4(190,636,840,0.50),
	Vector4(215,640,840,0.55),Vector4(240,668,840,0.60),Vector4(262,702,840,0.70),Vector4(300,754,842,0.85),Vector4(365,756,848,1.0),Vector4(385,716,846,1.0),
	Vector4(420,680,840,1.0),Vector4(458,668,826,1.0),Vector4(474,646,820,1.0),Vector4(490,638,814,1.0),Vector4(508,660,806,1.0),Vector4(520,674,802,1.0),Vector4(580,702,790,1.0),Vector4(640,738,778,0.95),Vector4(700,756,766,0.80),
	Vector4(728,757,762,0.50),Vector4(748,728,786,0.50),Vector4(778,684,796,0.52),Vector4(806,652,792,0.55),Vector4(832,650,776,0.45),Vector4(856,700,750,0.40)]

# The wave at a place across the picture: its crest, its foot and how much light it takes.
static func _wave_at(x: float) -> Vector4:
	var k := 0
	while k < WAVE.size()-2 and WAVE[k+1].x < x: k += 1
	return WAVE[k].lerp(WAVE[k+1],clampf(inverse_lerp(WAVE[k].x,WAVE[k+1].x,x),0.0,1.0))

# How high in the wave a place lies, from 0 at its foot to 1 at its crest; -1 outside it.
static func _heaped(at: Vector2) -> float:
	var row := _wave_at(at.x)
	return inverse_lerp(row.z,row.y,at.y) if at.y > row.y and at.y < row.z else -1.0

# How much light the painter left on the mud: a figure to every 30 of the cover's pixels, across
# from 150 and down from 610 below the frame's top. A step is a twentieth of full light.
const MUD_LIGHT := ["763344544599653333433","97244334477f533464335","b824445446bc566332223","db53345e65a9786553344","fb93346fe576777853354","fd98316d865876ba44686","eea44334657ab7ac879aa","6996645ba7acfededdeef","9babaaddecdddecddbd9a"]

func _mud_light(at: Vector2) -> float:
	var x := clampf((at.x-150.0)/30.0,0.0,19.99)
	var y := clampf((at.y-610.0)/30.0,0.0,7.99)
	var rows := [MUD_LIGHT[int(y)],MUD_LIGHT[int(y)+1]]
	var ends := []
	for row: String in rows: ends.append(lerpf(row.substr(int(x),1).hex_to_int(),row.substr(int(x)+1,1).hex_to_int(),fposmod(x,1.0)))
	return lerpf(ends[0],ends[1],fposmod(y,1.0))/20.0

# The body of that wave is torn mud, drawn as the cover draws it. Between round holes there is left
# a web of plates with hollow sides, and every hole has a facet of its own about it. The plates are bowed:
# where two facets meet the light runs on, and it grows or dies towards the rim. A dark ground of such plates
# is cut out whole, never faded, so it needs no sorting and cannot flash; it tears from the outside in. Over it
# lie leaves of the same web that one can see through.
const SHEET_SHADER := """shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D hole_tile : filter_linear_mipmap, repeat_disable;
uniform sampler2D grit_tile : filter_linear_mipmap, repeat_enable;
uniform sampler2D wash : filter_linear, repeat_disable;
uniform sampler2D heap : filter_linear, repeat_disable;
uniform vec3 lens;
varying vec2 cover;
varying vec4 lie;
varying vec2 metres;
varying vec2 life;
void vertex(){
 lie=vec4(cos(INSTANCE_CUSTOM.x),sin(INSTANCE_CUSTOM.x),2.0*fract(INSTANCE_CUSTOM.z*vec2(7.31,3.77)+vec2(0.13,0.61)));
 life=INSTANCE_CUSTOM.yz;
 metres=VERTEX.xy*length(MODEL_MATRIX[0].xyz);
 vec4 middle=VIEW_MATRIX*vec4(MODEL_MATRIX[3].xyz,1.0);
 middle.xy+=metres;
 cover=lens.xy+lens.z*vec2(middle.x,-middle.y)/-middle.z;
 POSITION=PROJECTION_MATRIX*middle;
}
// How far the nearest hole is, two chances of its own, and how far the fold with the next one's facet.
// Mirrored at its borders, the pattern has no seam to show.
vec4 web(vec2 at){return texture(hole_tile,abs(2.0*fract(0.5*at)-1.0));}
void fragment(){
 mat2 turn=mat2(vec2(lie.x,-lie.y),lie.yx);
 float scale=mix(1.3,2.7,fract(life.y*11.93+0.37));
 float fine=scale/36.0;
 vec2 at=turn*metres*scale+lie.zw;
 float front=COLOR.a;
 vec4 own=web(at);
 // The holes widen from the outside in. No two sheets have the same outline.
 float drift=texture(grit_tile,UV*0.011+lie.zw*0.37).r-0.5;
 float leave=4.2*dot(UV-0.5,UV-0.5)+1.5*drift-0.05+0.9*(1.0-smoothstep(0.0,0.16,life.x))+0.9*smoothstep(0.60,1.0,life.x);
 // How far inside the wave, how high in it, how much light it takes there, how far the dust covers it.
 vec4 here=texture(heap,(cover-vec2(-180.0,620.0))/vec2(1060.0,240.0));
 leave+=1.3*smoothstep(0.95,0.25,here.r)+0.4*here.a;
 float up=own.r-mix(mix(0.16,0.47,front),0.97,clamp(leave,0.0,1.0));
 if(up<0.0) discard;
 vec3 dust=texture(wash,((cover-vec2(-560.0,400.0))/vec2(64.0,40.0)+0.5)/vec2(26.0,13.0)).rgb;
 // Each facet has a light and a dark side, and most are turned a little to the lamps.
 float e=0.010;
 vec2 slope=(own.r-vec2(web(at-vec2(e,0.0)).r,web(at-vec2(0.0,e)).r))/e*0.12;
 float bow=smoothstep(0.0,0.25,own.a);
 float side=0.8*bow*dot(slope,0.62*turn*vec2(-0.64,0.76)+1.9*(own.gb-0.5));
 float mood=texture(grit_tile,at*0.036+lie.zw*3.1).r-0.5;
 float tone=2.8*(front-0.7)+3.0*mood+2.6*bow*(own.g-0.5)+(2.9-2.0*smoothstep(0.0,0.18,up))*side+1.8*(COLOR.r-1.0);
 tone=exp(min(tone,1.3)*mix(0.82,0.34,smoothstep(0.12,0.45,here.b)));
 float light=0.70*here.b*tone;
 float hue=0.8*(own.b-0.5)+0.6*(fract(life.y*5.0)-0.5);
 vec3 mud=light*vec3(1.0,0.510+0.19*hue,0.290+0.27*hue);
 // The flame-coloured shard above the crest.
 mud*=mix(vec3(1.50,1.42,1.15),vec3(1.0),smoothstep(0.45,1.0,length((cover-vec2(487.0,653.0))/vec2(30.0,22.0))));
 ALBEDO=mix(mud,dust*min(0.62+0.36*tone,1.0),here.a);
//leaf
}"""
# A leaf is clear as smoke on its dark side and stands out on its light one, and the rim that
# faces the lamps is a thread of fire.
const LEAF := """
 float body=smoothstep(-0.7,0.7,side+1.2*(own.g-0.5)+0.9*mood);
 float rim=(1.0-smoothstep(0.7*fine,1.9*fine,up))*smoothstep(0.0,0.7,side)*smoothstep(-0.05,0.10,mood);
 float soft=fine*mix(2.8,8.0,pow(fract(life.y*23.71+0.19),2.0))*(1.0+2.0*here.a);
 ALBEDO=ALBEDO*mix(1.0,1.9,body)+rim*mix(0.34,0.12,here.a)*vec3(0.62,0.27,0.11)*smoothstep(0.0,0.35,here.b);
 ALPHA=smoothstep(0.0,soft,up)*clamp(mix(0.03,0.74,body)+0.5*rim,0.0,1.0)*(1.0-0.45*here.a);
"""

func _mud_sheets() -> void:
	var wash := ImageTexture.create_from_image(_wash)
	var heap := Image.create(106,24,false,Image.FORMAT_RGBA8)
	for y in 24: for x in 106:
		var at := Vector2(-175.0+10.0*x,625.0+10.0*y)
		var row := _wave_at(at.x)
		var inside := minf(minf(at.y-row.y,row.z-at.y),minf(at.x-WAVE[0].x,WAVE[-1].x-at.x)+20.0)
		# The plume by the far track is torn small, and so is the litter on the near side.
		inside = minf(inside,lerpf(-6.0,30.0,smoothstep(130.0,215.0,at.x)*smoothstep(735.0,665.0,at.x)))
		# At its foot and on its near flank the wave is the dust itself, and only the shapes are left.
		var veil := maxf(smoothstep(0.34,0.03,inverse_lerp(row.z,row.y,at.y)),smoothstep(222.0,176.0,at.x))
		heap.set_pixel(x,y,Color(0.5+inside/60.0,inverse_lerp(row.z,row.y,at.y),_mud_light(at) if at.x < 725.0 else 0.5*row.w,veil).clamp())
	var field := ImageTexture.create_from_image(heap)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	var sheet := func(code: String, priority: int) -> ShaderMaterial:
		var mat := ShaderMaterial.new()
		mat.shader = Shader.new()
		mat.shader.code = code
		mat.render_priority = priority
		for given in [["wash",wash],["heap",field],["grit_tile",_dust_tiles[1]],["hole_tile",_dust_tiles[2]],["lens",Vector3(AXIS.x,AXIS.y,FOCAL)]]: mat.set_shader_parameter(given[0],given[1])
		return mat
	var clear := SHEET_SHADER.replace("cull_disabled;","cull_disabled, depth_draw_never;")
	var ground: ShaderMaterial = sheet.call(SHEET_SHADER,0)
	# Multisampling cannot smooth what a shader cuts out. So the ground is drawn once more, clear, and only a hair of it outside each rim.
	ground.next_pass = sheet.call(clear.replace("up<0.0","up>=0.0||up<-2.6*fine").replace("//leaf"," ALPHA=1.0+up/(2.6*fine);"),-2)
	# [material, size, how many]
	for spec in [[ground,0.34,300],[sheet.call(clear.replace("//leaf",LEAF),-1),0.27,520]]:
		var sheets := CPUParticles3D.new()
		_sow(sheets,_heap_places(rng,0.0,Vector2(0.05,0.32)),1.9,Vector2(0.08,0.26),24.0,0.4)
		var card := QuadMesh.new()
		card.size = Vector2.ONE*spec[1]
		card.material = spec[0]
		sheets.mesh = card
		sheets.amount = spec[2]
		sheets.angle_min = -180.0
		sheets.angle_max = 180.0
		sheets.angular_velocity_min = -20.0
		sheets.angular_velocity_max = 20.0
		sheets.scale_amount_min = 0.65
		sheets.scale_amount_max = 1.25
		var shades := Gradient.new()
		shades.colors = PackedColorArray([Color(0.5,0.5,0.5),Color(1.5,1.5,1.5)])
		shades.offsets = PackedFloat32Array([0.0,1.0])
		sheets.color_initial_ramp = shades
		_add_particles(sheets)

# Places all over the wave, from `low` in it upwards, each with how far forward it stands (the
# colour's fourth figure): many deep, few before them. It rises beside the track and runs out
# along the bow.
func _heap_places(rng: RandomNumberGenerator, low: float, near: Vector2, start := -170.0) -> Array:
	var places := []
	while places.size() < 512:
		var at := Vector2(rng.randf_range(start,856.0),rng.randf_range(632.0,850.0))
		if _heaped(at) < low or (at.x > 700.0 and rng.randf() < 0.45): continue
		var along := smoothstep(330.0,600.0,at.x)*smoothstep(760.0,700.0,at.x)
		var front := pow(rng.randf(),1.5)
		places.append([_place(at,_depth(at)-lerpf(near.x,near.y,front)),Vector3(-0.15-0.95*along,1.0-1.1*along,-0.25).normalized(),Color(1,1,1,front)])
	return places

func _mud_flakes() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = FLAKE_SHADER
	mat.set_shader_parameter("billow_tile",_dust_tiles[0])
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	# Single rags and crumbs along the crest, and blunt chips on the near side.
	var rags := _heap_places(rng,0.72,Vector2(0.12,0.40),188.0)
	for place in rags: place[2] = Color("55301a")
	var chips := []
	while chips.size() < 256:
		var at := Vector2(rng.randf_range(-420.0,185.0),rng.randf_range(690.0,838.0))
		if rng.randf() < 0.35+0.65*smoothstep(-420.0,40.0,at.x): chips.append([_place(at,_depth(at)-0.3),Vector3(0.45,0.85,-0.2).normalized(),Color("1c0d07").lerp(Color("4a2614"),pow(rng.randf(),2.0))])
	# [places, flakes in a handful, how far apart, handfuls, size, blunt]
	for spec in [[rags,6,0.055,52,0.62,false],[chips,4,0.12,30,0.62,true]]:
		var flakes := CPUParticles3D.new()
		_sow(flakes,spec[0],1.15,Vector2(0.2,0.65),26.0,1.6)
		flakes.amount = spec[3]
		flakes.angle_min = -180.0
		flakes.angle_max = 180.0
		flakes.mesh = _flakes(spec[1],spec[2],_particles.size(),spec[5])
		flakes.mesh.surface_set_material(0,mat)
		flakes.scale_amount_min = 0.55*spec[4]
		flakes.scale_amount_max = 1.45*spec[4]
		var grow := Curve.new()
		for p in [Vector2(0.0,0.0),Vector2(0.10,1.0),Vector2(0.78,1.0),Vector2(1.0,0.0)]: grow.add_point(p)
		flakes.scale_amount_curve = grow
		var shades := Gradient.new()
		shades.colors = PackedColorArray([Color(0.45,0.45,0.45),Color(0.85,0.85,0.85),Color(1.35,1.30,1.25)])
		shades.offsets = PackedFloat32Array([0.0,0.60,1.0])
		flakes.color_initial_ramp = shades
		_add_particles(flakes)

# Threads of mud and root off the far track, on small cards: part of a ring, thinnest at its
# ends. Every fifth is a row of embers instead, struck off in one go.
const THREAD_SHADER := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
varying vec2 at;
varying vec3 pick;
varying vec2 lamp;
void vertex(){
 float turn=INSTANCE_CUSTOM.x;
 mat2 roll=mat2(vec2(cos(turn),-sin(turn)),vec2(sin(turn),cos(turn)));
 pick=fract(INSTANCE_CUSTOM.z*vec3(7.31,3.77,11.93)+vec3(0.13,0.61,0.37));
 at=vec2(2.0*UV.x-1.0,1.0-2.0*UV.y);
 lamp=vec2(-0.25,0.97)*roll;
 vec4 middle=VIEW_MATRIX*vec4(MODEL_MATRIX[3].xyz,1.0);
 middle.xy+=roll*VERTEX.xy*length(MODEL_MATRIX[0].xyz);
 POSITION=PROJECTION_MATRIX*middle;
}
void fragment(){
 float bend=mix(0.42,1.9,pick.x*pick.x);
 vec2 spoke=at+vec2(0.0,bend);
 float along=atan(spoke.x,spoke.y)*bend/0.85;
 float off=length(spoke)-bend+0.10*sin(4.0*along+TAU*pick.y);
 float row=step(0.80,pick.z);
 float bead=mix(1.0,smoothstep(0.35,0.80,0.5+0.5*cos(2.0*TAU*along)),row);
 ALBEDO=mix(COLOR.rgb*(0.45+0.75*max(0.0,dot(normalize(spoke),lamp))),vec3(0.82,0.43,0.20),row);
 ALPHA=bead*smoothstep(-0.02,0.07,0.13*(1.0-along*along)-abs(off));
}"""

# How much flies before the far track at a place of the picture: most at its outer edge and its
# foot, a little over the hull, and `beyond` the track as much as asked.
static func _flung(at: Vector2, beyond: float) -> float:
	if at.x > 990.0: return beyond*smoothstep(1050.0,990.0,at.x)*smoothstep(560.0,650.0,at.y)
	var share := lerpf(0.14,0.55,smoothstep(815.0,840.0,at.x))*smoothstep(560.0,620.0,at.y)
	share += 0.35*smoothstep(940.0,985.0,at.x)*smoothstep(600.0,650.0,at.y)
	return share+0.30*smoothstep(820.0,850.0,at.x)*smoothstep(670.0,710.0,at.y)*smoothstep(775.0,740.0,at.y)

func _plume() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	var card := QuadMesh.new()
	card.size = Vector2(0.085,0.085)
	var spark := QuadMesh.new()
	spark.size = Vector2(0.0105,0.0130)
	# [shader, mesh, how many, smallest, largest, share beyond the track, nearest and farthest before the dust, shades]:
	# flakes by the handful, threads, then embers, most of them small and dull and a few bright
	for spec in [
		[FLAKE_SHADER,_flakes(4,0.10,_particles.size()),26,0.55,1.0,0.45,Vector2(-0.25,0.35),Color("38201a"),Color("7a4830")],
		[THREAD_SHADER,card,34,0.6,1.2,0.12,Vector2(0.3,0.5),Color("4a2a1e"),Color("c98454")],
		[CRUMB_SHADER,spark,64,0.9,1.6,0.08,Vector2(0.3,0.5),Color("a8502a"),Color("ffa75e")],
		[CRUMB_SHADER,spark.duplicate(),8,1.3,1.8,0.05,Vector2(0.3,0.5),Color("e07438"),Color("ffc488")]]:
		var mat := ShaderMaterial.new()
		mat.shader = Shader.new()
		mat.shader.code = spec[0]
		if spec[0] == FLAKE_SHADER: mat.set_shader_parameter("billow_tile",_dust_tiles[0])
		else: mat.render_priority = 1
		var places := []
		while places.size() < 256:
			var at := Vector2(rng.randf_range(705.0,1039.0),rng.randf_range(548.0,775.0))
			if rng.randf() < _flung(at,spec[5]): places.append([_place(at,_depth(at)-rng.randf_range(spec[6].x,spec[6].y)),Vector3(0.24,0.94,-0.2).normalized(),spec[7].lerp(spec[8],rng.randf()*rng.randf())])
		_shed(spec[1],mat,places,spec[2],Vector2(spec[3],spec[4]))

# Pieces that fly off the tracks and are gone again within a second.
func _shed(mesh: Mesh, mat: Material, places: Array, amount: int, size: Vector2) -> void:
	var pieces := CPUParticles3D.new()
	_sow(pieces,places,0.95,Vector2(0.2,0.65),26.0,1.6)
	pieces.amount = amount
	pieces.angle_min = -180.0
	pieces.angle_max = 180.0
	pieces.mesh = mesh
	if mesh is QuadMesh: mesh.material = mat
	else: mesh.surface_set_material(0,mat)
	pieces.scale_amount_min = size.x
	pieces.scale_amount_max = size.y
	var hold := Curve.new()
	for p in [Vector2(0.0,0.0),Vector2(0.10,1.0),Vector2(0.78,1.0),Vector2(1.0,0.0)]: hold.add_point(p)
	pieces.scale_amount_curve = hold
	_add_particles(pieces)

# Threads of root and wet mud hang over the near wave as well.
func _wave_threads() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = THREAD_SHADER
	mat.render_priority = 1
	var card := QuadMesh.new()
	card.size = Vector2(0.085,0.085)
	var places := _heap_places(rng,0.12,Vector2(0.32,0.55),188.0)
	for place in places: place[2] = Color("3a1a10").lerp(Color("a05c34"),rng.randf()*rng.randf())
	_shed(card,mat,places,72,Vector2(0.6,1.3))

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

# What a slam shakes loose: dust that rolls out from under both tracks and swells, and a
# handful of clods within a few frames. Both lie idle until pose() sets them off.
func _slam() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	var places := []
	while places.size() < 96:
		var at := Vector2(rng.randf_range(-60.0,1010.0),rng.randf_range(660.0,790.0))
		if _thick(at) < 0.3 or (at.x > 330.0 and at.x < 800.0): continue
		var air := _wash.get_pixel(clampi(roundi((at.x+560.0)/64.0),0,25),clampi(roundi((at.y-400.0)/40.0),0,12))
		places.append([_place(at,-4.7),_outward(at.x),Color(air.lerp(Color("a5623c"),0.22),0.55)])
	var dust := CPUParticles3D.new()
	_sow(dust,places,2.1,Vector2(0.25,0.70),20.0)
	var puff := QuadMesh.new()
	puff.material = _dust_material(1.1)
	dust.mesh = puff
	dust.amount = 18
	dust.angle_min = -180.0
	dust.angle_max = 180.0
	dust.angular_velocity_min = -12.0
	dust.angular_velocity_max = 12.0
	dust.scale_amount_min = 0.6
	var grow := Curve.new()
	for p in [Vector2(0.0,0.40),Vector2(0.4,0.78),Vector2(1.0,1.0)]: grow.add_point(p)
	dust.scale_amount_curve = grow
	var veil := Gradient.new()
	veil.colors = PackedColorArray([Color(1,1,1,0),Color.WHITE,Color(1,1,1,0.8),Color(1,1,1,0)])
	veil.offsets = PackedFloat32Array([0.0,0.14,0.45,1.0])
	dust.color_ramp = veil
	# Over the soft bank, under the painter's strokes.
	dust.sorting_offset = 0.1
	# Each clod is back on the ground at its place, halfway through its life.
	var landings := []
	for i in 48:
		var side := -1.0 if i%3 == 0 else 1.0
		landings.append([Vector3(side*rng.randf_range(1.7,2.4),0.15,rng.randf_range(-5.3,-4.7)),Vector3(0.35*side,0.87,-0.35),Color.WHITE])
	var clods := CPUParticles3D.new()
	_sow(clods,landings,1.1,Vector2(1.8,4.4),30.0,9.8)
	_fly(clods,[Color("120a08"),Color("2d1912"),Color("5e3520")])
	clods.amount = 26
	clods.particle_flag_rotate_y = true
	clods.angle_min = -180.0
	clods.angle_max = 180.0
	clods.scale_amount_min = 0.35
	clods.scale_amount_max = 1.25
	for gust: CPUParticles3D in [dust,clods]:
		gust.preprocess = 0.0
		gust.one_shot = true
		gust.explosiveness = 0.8
		gust.emitting = false
		gust.use_fixed_seed = true
		gust.seed = 1988
		gust.anim_offset_max = 1.0
		gust.sorting_use_aabb_center = false
		_gusts.append(gust)
		add_child(gust)
