extends RefCounted
## The hero tank as the box cover shows it. Everything here exists only in the title
## view: shapes read off the cover, plain pigments and one light field shared by all of
## them. The practice range keeps its own model, and no Blender-matched batch changes.

# ---- Light and paint ---------------------------------------------------------------------

# The painted sky as a light. World space; the set never turns. A cold pale opening
# straight overhead, warm light from the photographer's side, the fire behind and to
# the left, soot to the right.
const LIGHT := """
vec3 cover_irradiance(vec3 n){
 float open=clamp(n.y,0.0,1.0);
 float lens=smoothstep(0.34,1.08,dot(n,vec3(0.10,0.45,-0.888)));
 float fire=clamp((dot(n,vec3(0.864,0.151,0.480))+0.32)/1.32,0.0,1.0);
 vec3 light=mix(vec3(0.046,0.029,0.022),vec3(0.040,0.029,0.029),0.5+0.5*n.y);
 light+=vec3(0.78,0.86,1.02)*open*open*open;
 light+=vec3(0.350,0.246,0.182)*lens;
 light+=vec3(0.66,0.375,0.232)*fire*sqrt(fire);
 // The lit dust throws a little of the fire back up from below.
 light+=vec3(0.075,0.040,0.026)*max(0.0,-n.y);
 return light;
}
"""

# One worn coat. Form comes from the light field and the shelter in COLOR.r;
# COLOR.g falls to zero along rubbed edges and COLOR.b is height off the ground.
# UV lies in the picture plane, in metres, so the tooth of the paint stays round on
# a plate seen edge-on. This renderer reads albedo and emission as display values,
# so pigment is mixed by eye; only the light field is linear.
const PAINT := """shader_type spatial;
uniform sampler2D relief_tile : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tooth_tile : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D patch_tile : filter_linear_mipmap, repeat_enable;
uniform vec3 coat = vec3(0.52,0.46,0.38);
uniform float coat_dust = 0.35;
uniform float coat_satin = 0.70;
uniform float coat_gloss = 0.10;
uniform float coat_glow = 0.0;
uniform float coat_wear = 1.0;
uniform float coat_rim = 0.2;
uniform float coat_tooth = 1.0;
uniform float coat_sheen = 0.0;
""" + LIGHT + """
varying float ground;
void vertex(){ ground=(MODEL_MATRIX*vec4(VERTEX,1.0)).y; }
void fragment(){
 float height=COLOR.b*3.2;
 vec3 n=normalize((INV_VIEW_MATRIX*vec4(NORMAL,0.0)).xyz);
 vec3 eye=normalize((INV_VIEW_MATRIX*vec4(-VIEW,0.0)).xyz);
 // Slow fading, hand-sized staining, and runs that rain has drawn down the plates.
 float broad=texture(relief_tile,UV*0.043+0.31).r-0.55;
 float stain=texture(relief_tile,UV*0.17+vec2(0.37,0.83)).r-0.55;
 float runs=texture(relief_tile,UV*vec2(0.57,0.030)+vec2(0.62,0.05),1.5).r-0.55;
 float grit=texture(relief_tile,UV*1.55+0.47).r-0.55;
 // The coat is rough to stop boots slipping: short raised strokes, lit from above,
 // on hand-sized patches that have weathered to slightly different tones.
 vec2 at=vec2(UV.x,-UV.y)*1.6;
 float worm=texture(tooth_tile,at).r;
 float tooth=1.35*(worm-texture(tooth_tile,at+vec2(0.0026,0.0060)).r)+1.05*(worm-0.532);
 vec3 colour=coat*(1.0+0.46*broad+0.36*stain+0.16*grit);
 // Bare olive-grey where it has been scrubbed, brown where the earth has baked on.
 colour*=mix(vec3(0.985,1.0,1.02),vec3(1.03,0.99,0.95),smoothstep(-0.17,0.17,0.8*broad-0.7*stain));
 colour*=1.0+coat_tooth*0.40*(texture(patch_tile,at).r-0.5);
 colour*=mix(vec3(1.0),mix(vec3(0.97,1.0,1.045),vec3(1.06,0.98,0.93),texture(patch_tile,at*0.73+vec2(0.31,0.77)).r),0.9*coat_tooth);
 float upright=1.0-smoothstep(0.25,0.60,abs(n.y));
 float lies=smoothstep(0.30,0.95,n.y);
 colour*=1.0-0.10*coat_wear*upright*smoothstep(-0.10,0.26,runs)*smoothstep(-0.16,0.10,broad);
 // A few chips to bright metal and pinholes to the primer.
 float chip=smoothstep(0.235,0.275,grit)*smoothstep(-0.02,0.10,stain);
 colour+=vec3(0.26,0.225,0.18)*coat_wear*chip;
 colour*=1.0-0.75*coat_wear*(1.0-smoothstep(0.06,0.30,worm));
 // The cast side turns its tooth away from the lens.
 float bite=coat_tooth*(1.0-0.42*smoothstep(0.80,0.92,n.x)*smoothstep(0.24,0.35,n.y));
 // Dry field dust films everything a little, and lies on upturned faces.
 float dusty=coat_dust*(0.30+0.95*lies+0.50*(1.0-smoothstep(0.42,1.30,height)));
 dusty*=clamp(0.95+0.75*stain+0.75*broad-0.35*runs*upright,0.0,1.6);
 vec3 powder=mix(vec3(0.490,0.425,0.370),vec3(0.610,0.590,0.590),lies);
 colour=mix(colour,powder*(1.0+0.24*grit),clamp(dusty,0.0,0.80));
 // Dried splashes low down, and rubbed edges.
 float splash=smoothstep(0.13,0.24,grit+0.35*stain)*(1.0-smoothstep(0.75,1.75,height));
 colour=mix(colour,vec3(0.20,0.150,0.12),0.45*splash);
 float worn=(1.0-COLOR.g)*clamp(0.66+1.6*stain+1.1*grit,0.0,1.0)*mix(0.22,1.0,smoothstep(0.0,0.8,coat_wear));
 colour=mix(colour,coat*1.25+vec3(0.22,0.175,0.125),0.80*worn);
 // Dust that has settled fills the tooth. A stroke worn to bare metal ends in a glint.
 colour*=1.0+bite*tooth*(1.0-0.55*lies);
 colour+=bite*0.14*max(tooth,0.0)*vec3(0.30,0.36,0.40);
 colour=mix(colour,vec3(0.96,0.85,0.68),0.9*bite*smoothstep(0.945,1.0,worm));
 // Churned earth closes in under the fenders and takes the sky away.
 float shelter=mix(0.06,1.0,COLOR.r)*mix(0.30,1.0,smoothstep(0.30,1.10,ground));
 ALBEDO=clamp(colour,0.0,1.0);
 ROUGHNESS=clamp(coat_satin+0.20*stain+0.10*clamp(dusty,0.0,1.0),0.25,0.98);
 SPECULAR=0.0;
 AO=shelter;
 IRRADIANCE=vec4(cover_irradiance(n),1.0);
 // A soft return of the pale opening and the fire in the satin coat.
 vec3 back=reflect(eye,n);
 float sharp=mix(0.36,0.10,coat_gloss);
 float above=smoothstep(1.0-2.4*sharp,1.0,dot(back,vec3(0.16,0.94,-0.30)));
 float burn=smoothstep(1.0-3.0*sharp,1.0,dot(back,vec3(0.78,0.26,0.57)));
 float turned=clamp(1.0+dot(eye,n),0.0,1.0);
 float graze=0.05+0.95*pow(turned,4.0);
 float gloss=coat_gloss*(1.0-0.7*clamp(dusty,0.0,1.0))+0.05*worn;
 EMISSION=gloss*shelter*(vec3(0.80,0.83,0.92)*above+vec3(0.86,0.40,0.17)*burn)*(0.35+1.3*graze)*(1.0+2.0*coat_tooth*tooth);
 // The burning sky draws a thin bright line round every edge that turns to it.
 float round_steel=smoothstep(2.0,4.0,coat_rim);
 float halo=pow(turned,4.0)*smoothstep(-0.10,0.70,dot(n,vec3(0.50,0.72,0.48)));
 halo*=clamp(1.0+1.6*stain+0.25*grit,0.35,1.7)*(1.0-round_steel);
 EMISSION+=min(coat_rim*halo,0.56)*COLOR.r*mix(vec3(0.95,0.60,0.39),vec3(0.91,0.84,0.72),smoothstep(0.05,0.62,n.y));
 // Along the gun it is a hair of cream just inside the edge, over a broad sheen that
 // browns as it dies away round the barrel and is nowhere quite even.
 float crest=round_steel*smoothstep(0.15,0.75,dot(n,vec3(0.48,0.87,0.10)))*COLOR.r;
 float hair=0.82*smoothstep(0.665,0.775,turned)*clamp(0.96+0.35*stain+0.70*broad,0.50,1.08);
 float sheen=pow(max(turned-0.20,0.0),1.3)*clamp(0.98+0.30*stain+0.40*broad+0.10*grit,0.6,1.3);
 EMISSION+=crest*max(hair*vec3(1.0,0.93,0.81),sheen*mix(vec3(1.0,0.72,0.58),vec3(1.0,0.89,0.86),smoothstep(0.35,0.68,turned)));
 // Painted light carries the tooth and the staining as well.
 EMISSION+=coat*coat_glow*COLOR.r*clamp(1.0+bite*(0.85*tooth+0.55*(texture(patch_tile,at).r-0.5))+0.55*broad*step(0.05,coat_tooth),0.3,1.7);
 // Smooth sheet rolled up to the sky gives back the pale opening, broken by wear.
 EMISSION+=coat_sheen*smoothstep(0.46,0.82,n.y)*clamp(0.86+1.3*stain+0.25*grit+0.55*(texture(patch_tile,at).r-0.5),0.25,1.5)*mix(0.35,1.0,COLOR.r)*vec3(0.90,0.97,1.04);
}
void light(){
 // The field already holds the sky's own light. Of the shadowed key keep
 // enough to draw its shadows; let some of the flicker of the fire through.
 float fire=(LIGHT_COLOR.r-LIGHT_COLOR.b)/max(LIGHT_COLOR.r,0.001);
 float share=mix(0.105,0.34,smoothstep(0.42,0.8,fire));
 DIFFUSE_LIGHT+=share*clamp(dot(NORMAL,LIGHT),0.0,1.0)*ATTENUATION*LIGHT_COLOR/PI;
}"""

# The two lamps, as painted: amber glass, redder toward the top, over a cracked
# reflector whose pieces burn white. COLOR.r is 0 for the near lamp, 1 for the far.
const LAMP := """shader_type spatial;
render_mode unshaded, cull_disabled;
float shard(vec2 p,vec2 a,vec2 b,float w){vec2 d=b-a;p-=a+d*clamp(dot(p-a,d)/dot(d,d),0.0,1.0);return 1.0-smoothstep(w-0.07,w+0.07,length(p));}
void fragment(){
 vec2 p=vec2(UV.x,-UV.y);
 float r=length(p);
 vec3 hot=vec3(1.0,0.985,0.91);
 float top=smoothstep(0.80,1.12,r+0.42*dot(p,vec2(-0.10,-0.995)))*(1.0-0.55*smoothstep(0.30,0.75,p.x));
 vec3 near=mix(vec3(1.0,0.77,0.12),vec3(1.0,0.90,0.24),smoothstep(0.10,0.70,p.x));
 near=mix(near,vec3(1.0,0.92,0.63),shard(p,vec2(-0.40,-0.16),vec2(0.24,0.10),0.40));
 near=mix(near,vec3(0.97,0.47,0.02),top);
 near=mix(near,vec3(1.0,0.97,0.86),max(shard(p,vec2(-0.56,0.00),vec2(-0.40,-0.36),0.22),shard(p,vec2(-0.40,-0.36),vec2(-0.24,-0.22),0.22)));
 near=mix(near,hot,max(shard(p,vec2(0.38,-0.54),vec2(0.02,0.16),0.17),shard(p,vec2(0.72,-0.54),vec2(0.42,0.20),0.10)));
 near=mix(near,vec3(1.0),max(shard(p,vec2(-0.40,0.44),vec2(0.24,0.66),0.27),shard(p,vec2(-0.12,0.32),vec2(-0.02,0.72),0.26)));
 vec3 far=mix(vec3(1.0,0.66,0.06),vec3(1.0,0.85,0.30),shard(p,vec2(-0.20,0.20),vec2(0.10,0.06),0.52));
 far=mix(far,hot,max(shard(p,vec2(-0.04,-0.24),vec2(0.10,0.14),0.36),max(shard(p,vec2(0.20,-0.10),vec2(0.52,0.10),0.24),shard(p,vec2(0.06,0.20),vec2(0.28,0.56),0.15))));
 far=mix(far,vec3(0.99,0.33,0.02),smoothstep(0.86,1.10,r+0.44*dot(p,vec2(-0.52,-0.85))));
 vec3 glass=mix(near,far,step(0.5,COLOR.r));
 // The bowl reddens and dies away at the rim.
 glass=mix(glass,vec3(1.0,0.47,0.02),0.85*smoothstep(0.74,0.93,r));
 ALBEDO=glass*mix(vec3(1.0),vec3(0.62,0.34,0.20),smoothstep(0.90,1.0,r));
}"""

static var _paint_shader: Shader
static var _lamp_shader: Shader
static func paint_shader() -> Shader:
	if _paint_shader == null:
		_paint_shader = Shader.new()
		_paint_shader.code = PAINT
	return _paint_shader

# Pigments of the title view: colour, dust, roughness, gloss, own light, wear, edge
# light, how much of the anti-slip tooth they show and, for smooth sheet, the sky on it.
const PIGMENT := {
	"armour": [Color("938470"),0.22,0.74,0.07,0.0,1.0,0.22,0.72],
	"far": [Color("d8ab80"),0.10,0.86,0.00,0.92,0.15,0.0,0.30],
	"sheet": [Color("7e6e5e"),0.34,0.72,0.09,0.0,0.85,0.22,0.50],
	"crown": [Color("7a6f60"),0.30,0.70,0.09,0.0,0.85,0.30,0.66,0.48],
	"brow": [Color("a39182"),0.04,0.70,0.09,0.0,0.60,0.20,0.36],
	"ledge": [Color("a57c55"),0.05,0.74,0.05,0.08,0.6,0.30,0.40],
	"bin": [Color("a88f72"),0.24,0.80,0.04,0.06,0.7,0.24,0.45],
	"apron": [Color("76695a"),0.26,0.84,0.03,0.0,0.8,0.12,0.60],
	"bustle": [Color("43372f"),0.08,0.66,0.09,0.0,0.45,0.16,0.5],
	"mantlet": [Color("3a312d"),0.05,0.78,0.06,0.0,0.35,0.08,0.16],
	"shade": [Color("2b2622"),0.10,0.82,0.03,0.0,0.3,0.14,0.4],
	"hull": [Color("3a322b"),0.14,0.90,0.02,0.20,0.5,0.0,0.46],
	"black": [Color("141110"),0.02,0.95,0.00,0.0,0.1,0.0,0.2],
	"case": [Color("272525"),0.03,0.50,0.14,0.0,0.3,0.30,0.3],
	"inset": [Color("1d2025"),0.02,0.40,0.20,0.0,0.15,0.10,0.2],
	"panel": [Color("7f5a47"),0.10,0.76,0.05,0.0,0.6,0.20,0.26],
	"block": [Color("594b3e"),0.10,0.80,0.04,0.0,0.5,0.18,0.35],
	"steel": [Color("3a3531"),0.08,0.50,0.20,0.0,0.25,0.40,0.2],
	"rod": [Color("2f2b28"),0.04,0.44,0.30,0.0,0.0,1.0,0.0],
	"wall": [Color("574539"),0.10,0.74,0.06,0.0,0.6,0.14,0.22],
	"tan": [Color("ab8460"),0.05,0.80,0.03,0.08,0.5,0.26,0.12],
	"cream": [Color("bfa283"),0.05,0.80,0.03,0.10,0.5,0.26,0.12],
	"tube": [Color("393434"),0.02,0.50,0.14,0.0,0.15,1.40,0.10],
	"throat": [Color("6a2c22"),0.00,0.80,0.00,0.40,0.0,0.0,0.0],
	"worn": [Color("978a78"),0.10,0.50,0.22,0.0,0.4,0.40,0.0],
	"gun": [Color("23252a"),0.02,0.50,0.08,0.0,0.15,6.40,0.10],
	"ring": [Color("4b585f"),0.00,0.40,0.38,0.0,0.0,0.60,0.0],
	"copper": [Color("b4622c"),0.00,0.60,0.04,0.40,0.0,0.0,0.0],
	"cup": [Color("6e5a55"),0.00,0.60,0.10,0.10,0.0,0.30,0.0],
	"machine": [Color("1b1a1b"),0.02,0.44,0.20,0.0,0.05,0.42,0.1],
	"clay": [Color("6e3f2b"),0.02,0.95,0.00,0.22,0.0,0.0,0.0],
	"soil": [Color("33271f"),0.05,0.96,0.00,0.0,0.0,0.0,0.0],
	"mud": [Color("5f4a3a"),0.05,0.96,0.00,0.0,0.2,0.0,0.0],
	"canvas": [Color("958672"),0.16,0.94,0.00,0.0,0.0,0.16,0.08],
	"scrim": [Color("a8916c"),0.08,0.96,0.00,0.0,0.0,0.22,0.06],
	"coat": [Color("a88f6d"),0.12,0.94,0.00,0.0,0.0,0.24,0.06],
	"mitten": [Color("877258"),0.08,0.94,0.00,0.0,0.0,0.22,0.06],
	"hood": [Color("675e55"),0.08,0.90,0.03,0.0,0.0,0.24,0.06],
	"fall": [Color("8b7b5d"),0.08,0.94,0.00,0.0,0.0,0.24,0.06],
	"sleeve": [Color("ffd8c0"),0.02,0.95,0.00,0.60,0.0,0.62,0.03],
	"linen": [Color("e9dfe4"),0.00,0.95,0.00,0.24,0.0,0.30,0.0],
	"face": [Color("80493a"),0.00,0.70,0.06,0.0,0.0,0.10,0.0],
	"pack": [Color("2a2422"),0.04,0.48,0.24,0.0,0.0,0.34,0.2],
	"helmet": [Color("5a5750"),0.05,0.70,0.10,0.0,0.15,0.30,0.16],
	"frame": [Color("857263"),0.00,0.50,0.18,0.06,0.0,0.30,0.0],
	"gloom": [Color("3b2227"),0.00,0.60,0.05,0.16,0.0,0.10,0.0],
	"lens": [Color("0d0b0d"),0.00,0.24,0.55,0.0,0.0,0.30,0.0],
	"mark": [Color("cf9d4c"),0.02,0.86,0.00,0.34,0.4,0.0,0.3],
	"brass": [Color("8a6a3c"),0.02,0.60,0.10,0.20,0.0,0.0,0.0],
	"gleam": [Color("e8c493"),0.00,0.60,0.00,0.46,0.0,0.0,0.0],
	"daylight": [Color("ffbc3e"),0.00,0.60,0.00,0.92,0.0,0.0,0.0],
	"glaze": [Color("4c8fb8"),0.00,0.40,0.10,0.62,0.0,0.0,0.0],
	"gilt": [Color("f3bf78"),0.00,0.60,0.00,0.74,0.0,0.0,0.0],
	"parch": [Color("eacda4"),0.00,0.60,0.00,0.52,0.0,0.2,0.0],
	"straw": [Color("d39a62"),0.03,0.80,0.02,0.46,0.4,0.20,0.12],
	"slit": [Color("ffe89c"),0.00,0.60,0.00,1.00,0.0,0.0,0.0],
	"bone": [Color("dcd2c8"),0.00,0.60,0.00,0.46,0.0,0.0,0.0],
	"lid": [Color("dcd6db"),0.00,0.60,0.06,0.50,0.0,0.2,0.0],
	"pane": [Color("a28f7a"),0.00,0.60,0.14,0.36,0.0,0.0,0.4],
}

static func tint(mat: ShaderMaterial, spec: Array) -> void:
	const KNOBS := ["coat","coat_dust","coat_satin","coat_gloss","coat_glow","coat_wear","coat_rim","coat_tooth","coat_sheen"]
	for i in spec.size(): mat.set_shader_parameter(KNOBS[i],spec[i])

# ---- Mesh building -----------------------------------------------------------------------

# The cover is seen from one fixed place. Each rigid group knows the picture's own
# right, up and toward-the-viewer axes in its rest pose, and how high it stands.
const HULL_VIEW := Basis(Vector3(-0.9855,-0.0755,-0.1521),Vector3(-0.0610,0.9933,-0.0982),Vector3(0.1585,-0.0875,-0.9835))
const HULL_LEVEL := Vector4(0,1,0,0.042)
const TURRET_VIEW := Basis(Vector3(-0.8845,-0.0755,-0.4604),Vector3(-0.0262,0.9933,-0.1126),Vector3(0.4658,-0.0875,-0.8806))
const TURRET_LEVEL := Vector4(0,1,0,1.442)
const GUN_VIEW := Basis(Vector3(-0.8845,-0.2040,-0.4196),Vector3(-0.0262,0.9196,-0.3919),Vector3(0.4658,-0.3356,-0.8188))
const GUN_LEVEL := Vector4(0,0.915,-0.286,1.963)
# Upright, facing the viewer: the attitude of the weapon station.
const STATION := Basis(Vector3(-0.8870,0,-0.4617),Vector3(0,1,0),Vector3(0.4617,0,-0.8870))
# Where the painter stood, in each group's own space, and the lens in cover pixels.
const HULL_EYE := Vector3(2.33333,1.57405,-17.1929)
const TURRET_EYE := Vector3(7.69666,0.17405,-15.43934)
const GUN_EYE := Vector3(7.7087,-4.2499,-13.0249)
const FOCAL := 2954.0
const AXIS := Vector2(535.8,714.1)

# Collects faces with explicit normals. Every bevel borrows the normals of the
# two faces beside it, so a flat plate stays flat and only its edge turns.
class Shell:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var grain := PackedVector2Array()
	var view := Basis()
	var level := Vector4(0,1,0,0)
	var sky := 1.0
	var shade := Callable()
	var place := Transform3D()
	var _patch := Vector2()
	var _patches := 0

	# Neighbouring parts take their grain from different places on the tile.
	func part() -> void:
		_patches += 1
		_patch = Vector2(fposmod(_patches*0.7549,1.0),fposmod(_patches*0.5698,1.0))*3.7

	func _corner(p: Vector3, n: Vector3, rub: float) -> void:
		var at := place*p
		points.append(at)
		grain.append(Vector2(at.dot(view.x),at.dot(view.y))+_patch)
		var out := (place.basis*n).normalized()
		var open := sky if shade.is_null() else sky*float(shade.call(at,out))
		normals.append(out)
		colours.append(Color(open,rub,clampf((level.x*at.x+level.y*at.y+level.z*at.z+level.w)/3.2,0.0,1.0)))

	func tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, rub := 1.0) -> void:
		var n := (b-a).cross(c-a)
		if n.length_squared() < 1e-16: return
		# Godot front faces wind clockwise when seen from outside.
		var turned := n.dot(na+nb+nc) > 0.0
		_corner(a,na,rub)
		_corner(c if turned else b,nc if turned else nb,rub)
		_corner(b if turned else c,nb if turned else nc,rub)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3, rub := 1.0) -> void:
		tri(a,b,c,na,nb,nc,rub)
		tri(a,c,d,na,nc,nd,rub)

	# A polygon in local XY carried along local Z, with every edge turned over.
	func prism(shape: Array, z0: float, z1: float, bevel := 0.008, frame := Transform3D()) -> void:
		var hold := place
		place = place*frame
		part()
		var outline := PackedVector2Array(shape)
		if Geometry2D.is_polygon_clockwise(outline): outline.reverse()
		var n := outline.size()
		# Each corner is cut across; its inset stands off both edges alike. A traced
		# outline may be finer than the bevel, so ease that off until the cap closes.
		var ring := PackedVector2Array()
		var facing := PackedVector2Array()
		var inset := PackedVector2Array()
		var caps := PackedInt32Array()
		for attempt in 6:
			ring.clear()
			facing.clear()
			inset.clear()
			for i in n:
				var p := outline[i]
				var before := outline[(i+n-1)%n]-p
				var after := outline[(i+1)%n]-p
				var cut := minf(bevel,0.4*minf(before.length(),after.length()))
				before = before.normalized()
				after = after.normalized()
				ring.append(p+before*cut)
				facing.append(Vector2(-before.y,before.x))
				ring.append(p+after*cut)
				facing.append(Vector2(after.y,-after.x))
				var bend := after.cross(before)
				inset.append(p+((before+after)*bevel/bend if absf(bend)>0.16 else Vector2(-after.y,after.x)*bevel))
			caps = Geometry2D.triangulate_polygon(inset)
			if not caps.is_empty() and not Geometry2D.is_polygon_clockwise(inset): break
			bevel *= 0.5
		if caps.is_empty(): push_error("Cover part has a tangled outline: %s" % [shape])
		var m := ring.size()
		var lo := Vector3(0,0,z0+bevel)
		var hi := Vector3(0,0,z1-bevel)
		for k in m:
			var j := (k+1)%m
			var na := Vector3(facing[k].x,facing[k].y,0)
			var nb := Vector3(facing[j].x,facing[j].y,0)
			var a := Vector3(ring[k].x,ring[k].y,0)
			var b := Vector3(ring[j].x,ring[j].y,0)
			quad(a+lo,b+lo,b+hi,a+hi,na,nb,nb,na,1.0 if k%2==1 else 0.0)
			var c := inset[k/2]
			var d := inset[(j/2)%n]
			for end in 2:
				var z := z0 if end==0 else z1
				var up := Vector3.FORWARD if end==0 else Vector3.BACK
				var edge := lo if end==0 else hi
				quad(a+edge,b+edge,Vector3(d.x,d.y,z),Vector3(c.x,c.y,z),na,nb,up,up,0.0)
		part()
		for i in range(0,caps.size(),3):
			for end in 2:
				var z := z0 if end==0 else z1
				var up := Vector3.FORWARD if end==0 else Vector3.BACK
				var a := inset[caps[i]]
				var b := inset[caps[i+1]]
				var c := inset[caps[i+2]]
				tri(Vector3(a.x,a.y,z),Vector3(b.x,b.y,z),Vector3(c.x,c.y,z),up,up,up)
		place = hold

	func box(size: Vector3, frame: Transform3D, bevel := 0.008) -> void:
		var h := size*0.5
		prism([Vector2(-h.x,-h.y),Vector2(h.x,-h.y),Vector2(h.x,h.y),Vector2(-h.x,h.y)],
			-h.z,h.z,minf(bevel,0.3*minf(size.x,minf(size.y,size.z))),frame)

	# Side profile (z, y) carried across x, as the older armour helpers take it.
	func slab(profile: Array, x0: float, x1: float, bevel := 0.008) -> void:
		# Local X is +z, local Y is +y, so local Z runs along -x.
		prism(profile,-maxf(x0,x1),-minf(x0,x1),bevel,Transform3D(Basis(Vector3.BACK,Vector3.UP,Vector3.LEFT),Vector3.ZERO))

	# A flat bar from a to b, lying against a surface that faces `up`.
	func bar(a: Vector3, b: Vector3, wide: float, deep: float, up: Vector3, bevel := 0.004) -> void:
		var along := (b-a).normalized()
		var side := along.cross(up).normalized()
		box(Vector3(wide,a.distance_to(b),deep),Transform3D(Basis(side,along,side.cross(along)),(a+b)*0.5),bevel)

	# A flat triangle in pieces small enough for `shade` to run smoothly across it.
	func _spread(a: Vector3, b: Vector3, c: Vector3, n: Vector3, fine: int) -> void:
		if fine == 0:
			tri(a,b,c,n,n,n)
			return
		var ab := (a+b)*0.5
		var bc := (b+c)*0.5
		var ca := (c+a)*0.5
		for t: Array in [[a,ab,ca],[ab,b,bc],[ca,bc,c],[ab,bc,ca]]: _spread(t[0],t[1],t[2],n,fine-1)

	# A faceted body from corners and faces. Faces that share an edge are turned
	# over into one another; an edge with a single face stays open.
	func solid(corners: Array, faces: Array, bevel := 0.008, fine := 0) -> void:
		var middle := Vector3.ZERO
		for c: Vector3 in corners: middle += c/corners.size()
		var edges := {}
		var around := {}
		for face: Array in faces:
			var m := face.size()
			var wound := Vector3.ZERO
			for i in m: wound += (corners[face[i]] as Vector3).cross(corners[face[(i+1)%m]])
			wound = wound.normalized()
			var n := wound if wound.dot(corners[face[0]]-middle)>0.0 else -wound
			var rim := PackedVector3Array()
			for i in m:
				var v: Vector3 = corners[face[i]]
				var a: Vector3 = (corners[face[(i+m-1)%m]]-v).normalized()
				var b: Vector3 = (corners[face[(i+1)%m]]-v).normalized()
				var bend := b.cross(a).dot(wound)
				# Stand off both edges by the same distance, or square to a straight run.
				rim.append(v+((a+b)*bevel/bend if absf(bend)>0.16 else wound.cross(b).normalized()*bevel))
			for i in m:
				var from: int = face[i]
				var to: int = face[(i+1)%m]
				var key := Vector2i(mini(from,to),maxi(from,to))
				if not edges.has(key): edges[key] = []
				edges[key].append([rim[i],rim[(i+1)%m],n] if from<to else [rim[(i+1)%m],rim[i],n])
				if not around.has(from): around[from] = []
				around[from].append([rim[i],n])
			part()
			var right := (rim[1]-rim[0]).normalized()
			var up := wound.cross(right)
			var flat := PackedVector2Array()
			for p in rim: flat.append(Vector2(p.dot(right),p.dot(up)))
			var cut := Geometry2D.triangulate_polygon(flat)
			for i in range(0,cut.size(),3): _spread(rim[cut[i]],rim[cut[i+1]],rim[cut[i+2]],n,fine)
		for key in edges:
			if edges[key].size() < 2: continue
			var p: Array = edges[key][0]
			var q: Array = edges[key][1]
			quad(p[0],p[1],q[1],q[0],p[2],p[2],q[2],q[2],0.0)
		for v in around:
			if around[v].size() < 3: continue
			var n := Vector3.ZERO
			for item in around[v]: n += item[1]
			n = n.normalized()
			var right := n.cross(Vector3.UP if absf(n.y)<0.9 else Vector3.RIGHT).normalized()
			var up := n.cross(right)
			var ring: Array = around[v].duplicate()
			ring.sort_custom(func(s, t) -> bool:
				return Vector2(s[1].dot(right),s[1].dot(up)).angle() < Vector2(t[1].dot(right),t[1].dot(up)).angle())
			for i in range(1,ring.size()-1): tri(ring[0][0],ring[i][0],ring[i+1][0],ring[0][1],ring[i][1],ring[i+1][1],0.0)

	# Rows of points, lit from the side that faces `out`. Columns listed in
	# `creases` start a new, separately lit fold.
	func sheet(rows: Array, out: Vector3, creases := [], shelter := []) -> void:
		part()
		var high := rows.size()
		var wide: int = rows[0].size()
		var fold := PackedInt32Array()
		for j in wide-1: fold.append(0 if j==0 else fold[j-1]+(1 if j in creases else 0))
		var faces := []
		var total := Vector3.ZERO
		for i in high-1:
			var line := PackedVector3Array()
			for j in wide-1:
				var n: Vector3 = (rows[i+1][j+1]-rows[i][j]).cross(rows[i][j+1]-rows[i+1][j])
				line.append(n)
				total += n
			faces.append(line)
		var sense := 1.0 if total.dot(out)>0.0 else -1.0
		var at_corner := func(i: int, j: int, cell: int) -> Vector3:
			var sum := Vector3.ZERO
			for ii in [i-1,i]:
				if ii<0 or ii>=high-1: continue
				for jj in [j-1,j]:
					if jj<0 or jj>=wide-1 or fold[jj]!=fold[cell]: continue
					sum += faces[ii][jj]
			return sum.normalized()*sense
		var hold := sky
		for i in high-1:
			for j in wide-1:
				if not shelter.is_empty(): sky = hold*float(shelter[j])
				quad(rows[i][j],rows[i+1][j],rows[i+1][j+1],rows[i][j+1],
					at_corner.call(i,j,j),at_corner.call(i+1,j,j),at_corner.call(i+1,j+1,j),at_corner.call(i,j+1,j))
		sky = hold

	# Closed rings joined into a skin: sleeves, bags, rolls, cloth over a helmet.
	func skin(rings: Array, caps := true) -> void:
		part()
		var high := rings.size()
		var sides: int = rings[0].size()
		var normal := []
		for i in high:
			var line := PackedVector3Array()
			for k in sides:
				var along: Vector3 = rings[mini(i+1,high-1)][k]-rings[maxi(i-1,0)][k]
				var over: Vector3 = rings[i][(k+1)%sides]-rings[i][(k+sides-1)%sides]
				line.append(along.cross(over).normalized())
			normal.append(line)
		var middle := Vector3.ZERO
		for p: Vector3 in rings[high/2]: middle += p/sides
		var sense := 0.0
		for k in sides: sense += normal[high/2][k].dot(rings[high/2][k]-middle)
		if sense < 0.0:
			for line: PackedVector3Array in normal: for k in sides: line[k] = -line[k]
		for i in high-1:
			for k in sides:
				var j := (k+1)%sides
				quad(rings[i][k],rings[i][j],rings[i+1][j],rings[i+1][k],normal[i][k],normal[i][j],normal[i+1][j],normal[i+1][k])
		if not caps: return
		for end in [0,high-1]:
			var centre := Vector3.ZERO
			for p: Vector3 in rings[end]: centre += p/sides
			var up: Vector3 = (centre-middle).normalized()
			for k in sides: tri(centre,rings[end][k],rings[end][(k+1)%sides],up,up,up)

	# A round or oval bar along a path. Radii may differ from point to point.
	func tube(path: Array, radius: Variant, sides := 10, squash := 1.0) -> void:
		var n := path.size()
		var along := PackedVector3Array()
		for i in n: along.append((path[mini(i+1,n-1)]-path[maxi(i-1,0)]).normalized())
		var side := along[0].cross(Vector3.UP if absf(along[0].y)<0.9 else Vector3.RIGHT).normalized()
		var rings := []
		for i in n:
			side = (side-along[i]*side.dot(along[i])).normalized()
			var up := side.cross(along[i])
			var r: float = radius[i] if radius is Array else radius
			var ring := PackedVector3Array()
			for k in sides: ring.append(path[i]+(side*cos(TAU*k/sides)+up*sin(TAU*k/sides)*squash)*r)
			rings.append(ring)
		skin(rings)

	# (radius, distance) pairs turned about local Z. Steps shorter than
	# `soft` are edges: they carry the normals of the bands beside them.
	func lathe(profile: Array, frame: Transform3D, sides := 32, soft := 0.012) -> void:
		var hold := place
		place = place*frame
		part()
		var n := profile.size()
		var slope := []
		for i in n-1:
			var d: Vector2 = profile[i+1]-profile[i]
			slope.append(Vector2(d.y,-d.x).normalized())
		for i in n-1:
			var a: Vector2 = profile[i]
			var b: Vector2 = profile[i+1]
			var edge: bool = a.distance_to(b)<soft and i>0 and i<n-2
			var na: Vector2 = slope[i-1] if edge else slope[i]
			var nb: Vector2 = slope[i+1] if edge else slope[i]
			if not edge:
				if i>0 and slope[i-1].dot(slope[i])>0.86: na = (slope[i-1]+slope[i]).normalized()
				if i<n-2 and slope[i+1].dot(slope[i])>0.86: nb = (slope[i+1]+slope[i]).normalized()
			for k in sides:
				var u := Vector2.from_angle(TAU*k/sides)
				var v := Vector2.from_angle(TAU*(k+1)/sides)
				quad(Vector3(u.x*a.x,u.y*a.x,a.y),Vector3(v.x*a.x,v.y*a.x,a.y),
					Vector3(v.x*b.x,v.y*b.x,b.y),Vector3(u.x*b.x,u.y*b.x,b.y),
					Vector3(u.x*na.x,u.y*na.x,na.y),Vector3(v.x*na.x,v.y*na.x,na.y),
					Vector3(v.x*nb.x,v.y*nb.x,nb.y),Vector3(u.x*nb.x,u.y*nb.x,nb.y),0.0 if edge else 1.0)
		place = hold

	# A lump of folded cloth: a rounded body with soft creases and a hem.
	func bundle(frame: Transform3D, size: Vector3, folds := 0.06, turn := 0.0, sides := 28, high := 16) -> void:
		var rings := []
		for i in range(1,high):
			var phi := PI*i/high
			var ring := PackedVector3Array()
			for k in sides:
				var a := TAU*k/sides
				var p := Vector3(sin(phi)*cos(a),cos(phi),sin(phi)*sin(a))
				var crease := sin(5.0*a+3.1*p.y+turn)+0.6*sin(9.0*a-5.3*p.y+2.3*turn)+0.5*sin(7.0*p.y+3.0*a+1.7*turn)
				ring.append(frame*(p*size*(1.0+folds*crease*sin(phi))))
			rings.append(ring)
		skin(rings)

	# An irregular crumb of earth, broken rather than smooth.
	func crumb(at: Vector3, size: Vector3, rng: RandomNumberGenerator) -> void:
		const SIDES := 6
		var turn := Basis.from_euler(Vector3(rng.randf()*TAU,rng.randf()*TAU,rng.randf()*TAU))
		var rows := []
		for i in 4:
			var phi := PI*i/3.0
			var row := PackedVector3Array()
			for k in SIDES:
				var a := TAU*(k+0.5*(i%2))/SIDES
				var r := rng.randf_range(0.62,1.12) if i in [1,2] else 0.9
				row.append(at+turn*(Vector3(sin(phi)*cos(a),cos(phi),sin(phi)*sin(a))*r)*size)
			rows.append(row)
		for i in 3:
			for k in SIDES:
				var j := (k+1)%SIDES
				var a: Vector3 = rows[i][k]
				var b: Vector3 = rows[i][j]
				var c: Vector3 = rows[i+1][j]
				var d: Vector3 = rows[i+1][k]
				var flat := ((a+b+c+d)*0.25-at).normalized()
				# Half facet, half round: crumbs catch light in small planes.
				quad(a,b,c,d,flat+(a-at).normalized(),flat+(b-at).normalized(),flat+(c-at).normalized(),flat+(d-at).normalized())

	# Evenly spaced points along a line, or round a closed outline.
	static func even(line: Array, count: int, closed := false) -> PackedVector2Array:
		var path := PackedVector2Array(line)
		if closed: path.append(path[0])
		var run := PackedFloat32Array([0.0])
		for i in path.size()-1: run.append(run[i]+path[i].distance_to(path[i+1]))
		var out := PackedVector2Array()
		var k := 0
		for i in count:
			var s := run[-1]*i/(count if closed else count-1)
			while k < path.size()-2 and run[k+1] < s: k += 1
			out.append(path[k].lerp(path[k+1],clampf((s-run[k])/maxf(run[k+1]-run[k],1e-6),0.0,1.0)))
		return out

	# How far cloth stands off its form at `p`. Each fold is [from, to, depth, width]:
	# a pressed line between two raised lips, dying away towards its ends.
	static func pressed(p: Vector2, folds: Array) -> float:
		var out := 0.0
		for f: Array in folds:
			var a: Vector2 = f[0]
			var b: Vector2 = f[1]
			var near := Geometry2D.get_closest_point_to_segment(p,a,b)
			var d: float = p.distance_to(near)/f[3]
			if d > 4.0: continue
			var t := a.distance_to(near)/maxf(a.distance_to(b),1e-6)
			var ease := smoothstep(0.0,0.24,t)*smoothstep(0.0,0.24,1.0-t)
			out += f[2]*ease*(0.42*exp(-(d-1.9)*(d-1.9))-exp(-d*d))
		return out

	static var _weave: FastNoiseLite
	static func rumpled(p: Vector2) -> float:
		if _weave == null:
			_weave = FastNoiseLite.new()
			_weave.seed = 1951
			_weave.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
			_weave.fractal_type = FastNoiseLite.FRACTAL_RIDGED
			_weave.fractal_octaves = 3
			_weave.frequency = 9.0
		return _weave.get_noise_2d(p.x,p.y)

	# A padded body raised behind and in front of an outline in local XY.
	func pillow(shape: Array, middle: Vector2, deep: float, frame: Transform3D, folds := [], rumple := 0.0, firm := 2.3, back := 0.5, sides := 60, high := 15) -> void:
		var rim := even(shape,sides,true)
		for turn in 2:
			var was := rim.duplicate()
			for k in sides: rim[k] = was[k]*0.5+(was[(k+1)%sides]+was[(k+sides-1)%sides])*0.25
		var rings := []
		for i in range(1,high+5):
			var front := i <= high
			var t := sin(PI*0.5*i/high) if front else cos(PI*0.5*(i-high)/5.0)
			var rise := pow(maxf(0.0,1.0-pow(t,firm)),1.0/firm)*deep
			var ring := PackedVector3Array()
			for k in sides:
				var q := middle+(rim[k]-middle)*t
				var z := -back*rise
				if front: z = rise+(pressed(q,folds)+rumple*rumpled(q+middle*7.0))*(1.0-pow(t,6.0))
				ring.append(frame*Vector3(q.x,q.y,z))
			rings.append(ring)
		skin(rings)

	# Cloth or pipe between two edges read off the cover, round in section.
	func loft(one: Array, two: Array, deep: float, frame: Transform3D, folds := [], rumple := 0.0, lean := 0.0, high := 26, sides := 22) -> void:
		var a := even(one,high)
		var b := even(two,high)
		var rings := []
		for i in high:
			var m := (a[i]+b[i])*0.5
			var h := (a[i]-b[i])*0.5
			var ring := PackedVector3Array()
			for k in sides:
				var u := TAU*k/sides
				var q := m+h*cos(u)
				var z := h.length()*deep*sin(u)
				if sin(u) > 0.0: z += (pressed(q,folds)+rumple*rumpled(q+m*0.2))*sin(u)
				ring.append(frame*Vector3(q.x,q.y,z+lean*i/(high-1)))
			rings.append(ring)
		skin(rings)

	# A domed bolt head on a face that looks along `out`.
	func bolt(at: Vector3, out: Vector3, radius: float, proud := 0.006, sides := 9) -> void:
		var side := out.cross(Vector3.UP if absf(out.y)<0.9 else Vector3.RIGHT).normalized()
		lathe([Vector2(radius,-0.002),Vector2(radius,proud*0.55),Vector2(radius*0.6,proud),Vector2(0.0,proud*1.08)],
			Transform3D(Basis(side,out.cross(side),out),at),sides,0.0)

	func node(parent: Node3D, name: String, mat: Material) -> MeshInstance3D:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colours
		arrays[Mesh.ARRAY_TEX_UV] = grain
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		var out := MeshInstance3D.new()
		out.name = name
		out.mesh = mesh
		out.material_override = mat
		parent.add_child(out)
		return out

# One shell per pigment, emitted together under a single node. The painter's own
# viewpoint comes along, so the small fittings can be drawn in cover pixels.
class Kit:
	var hero: Node3D
	var view: Basis
	var level: Vector4
	var eye: Vector3
	var shells := {}
	func _init(owner: Node3D, seen_from: Basis, stands: Vector4, from: Vector3) -> void:
		hero = owner
		view = seen_from
		level = stands
		eye = from
	func on(pigment: String) -> Shell:
		if not shells.has(pigment):
			shells[pigment] = Shell.new()
			shells[pigment].view = view
			shells[pigment].level = level
		return shells[pigment]
	func emit(parent: Node3D, prefix: String) -> void:
		for pigment: String in shells:
			if shells[pigment].points.is_empty(): continue
			shells[pigment].node(parent,prefix+pigment.capitalize(),hero.cover_pigment(pigment))

	# Where a point falls on the cover: x, y, and pixels to the metre there.
	func print_at(p: Vector3) -> Vector3:
		var d := p-eye
		var k := FOCAL/-d.dot(view.z)
		return Vector3(AXIS.x+k*d.dot(view.x),AXIS.y-k*d.dot(view.y),k)
	# The point of the plane n.p = d that the cover shows at x, y.
	func cast(x: float, y: float, n: Vector3, d: float) -> Vector3:
		var ray := view.x*((x-AXIS.x)/FOCAL)+view.y*((AXIS.y-y)/FOCAL)-view.z
		return eye+ray*((d-n.dot(eye))/n.dot(ray))
	func point(x: float, y: float, z: float) -> Vector3: return cast(x,y,Vector3.BACK,z)
	# A frame in the picture plane: x to the right, y up, z toward the viewer.
	func frame(at: Vector3) -> Transform3D: return Transform3D(view,at)
	func trace(at: Vector3, flat: Array) -> Array:
		var c := print_at(at)
		var out := []
		for i in range(0,flat.size(),2): out.append(Vector2(flat[i]-c.x,c.y-flat[i+1])/c.z)
		return out
	func _folds(at: Vector3, folds: Array) -> Array:
		var c := print_at(at)
		var out := []
		for f: Array in folds: out.append([Vector2(f[0]-c.x,c.y-f[1])/c.z,Vector2(f[2]-c.x,c.y-f[3])/c.z,f[4]/c.z,f[5]/c.z])
		return out

	# A part cut to an outline at the depth of `at`, from `back` metres behind to `front` before.
	func cut(pigment: String, at: Vector3, flat: Array, back: float, front: float, bevel := 0.006, sky := 1.0) -> void:
		var shell := on(pigment)
		var hold := shell.sky
		shell.sky = hold*sky
		shell.prism(trace(at,flat),-back,front,bevel,frame(at))
		shell.sky = hold
	# The same, lying on a surface through `at` that faces `out`.
	func plate(pigment: String, at: Vector3, out: Vector3, flat: Array, back: float, front: float, bevel := 0.003, sky := 1.0) -> void:
		var n := out.normalized()
		var right := (view.x-n*view.x.dot(n)).normalized()
		var basis := Basis(right,n.cross(right),n)
		var d := n.dot(at)
		var shape := []
		for i in range(0,flat.size(),2):
			var p := cast(flat[i],flat[i+1],n,d)
			shape.append(Vector2(p.dot(right),p.dot(basis.y)))
		var shell := on(pigment)
		var hold := shell.sky
		shell.sky = hold*sky
		shell.prism(shape,-back,front,bevel,Transform3D(basis,n*d))
		shell.sky = hold
	# A rod or wire along a line of cover pixels; `px` is half its width there.
	func wire(pigment: String, at: Vector3, flat: Array, px: float, near := 0.0, sky := 1.0, sides := 8) -> void:
		var seat := frame(at)
		var path := []
		for p: Vector2 in trace(at,flat): path.append(seat*Vector3(p.x,p.y,near))
		var shell := on(pigment)
		var hold := shell.sky
		shell.sky = hold*sky
		shell.tube(path,px/print_at(at).z,sides)
		shell.sky = hold
	# The same line lying on the surface n.p = d, standing a little proud of it.
	func trail(pigment: String, flat: Array, n: Vector3, d: float, px: float, proud := 0.0, sky := 1.0, sides := 6) -> void:
		var out := n.normalized()
		var path := []
		for i in range(0,flat.size(),2): path.append(cast(flat[i],flat[i+1],n,d)+out*proud)
		var radii := []
		for p: Vector3 in path: radii.append(px/print_at(p).z)
		var shell := on(pigment)
		var hold := shell.sky
		shell.sky = hold*sky
		shell.tube(path,radii,sides)
		shell.sky = hold
	# The hollow of a fold sees little of the sky.
	func _hollow(shell: Shell, seat: Transform3D, folds: Array) -> void:
		if folds.is_empty(): return
		var back := seat.affine_inverse()
		shell.shade = func(p: Vector3, _n: Vector3) -> float:
			var q := back*p
			return 1.0-clampf(-60.0*Shell.pressed(Vector2(q.x,q.y),folds),0.0,0.62)
	# Soft things: a padded outline round `mid`, and cloth drawn between two edges.
	func pad(pigment: String, at: Vector3, flat: Array, mid: Vector2, px: float, folds := [], rumple := 0.0, near := 0.0, firm := 2.3, sky := 1.0) -> void:
		var c := print_at(at)
		var shell := on(pigment)
		var hold := shell.sky
		shell.sky = hold*sky
		var seat := frame(at)*Transform3D(Basis.IDENTITY,Vector3(0,0,near))
		var lines := _folds(at,folds)
		_hollow(shell,seat,lines)
		var fine := 0 if folds.is_empty() else 6
		shell.pillow(trace(at,flat),Vector2(mid.x-c.x,c.y-mid.y)/c.z,px/c.z,seat,lines,rumple/c.z,firm,0.5,60+4*fine,15+fine)
		shell.shade = Callable()
		shell.sky = hold
	func cloth(pigment: String, at: Vector3, one: Array, two: Array, deep: float, folds := [], rumple := 0.0, near := 0.0, lean := 0.0, sky := 1.0) -> void:
		var shell := on(pigment)
		var hold := shell.sky
		shell.sky = hold*sky
		var seat := frame(at)*Transform3D(Basis.IDENTITY,Vector3(0,0,near))
		var lines := _folds(at,folds)
		_hollow(shell,seat,lines)
		shell.loft(trace(at,one),trace(at,two),deep,seat,lines,rumple/print_at(at).z,lean,40)
		shell.shade = Callable()
		shell.sky = hold

	# The point the cover shows at x, y at a chosen nearness to the viewer.
	func depth(x: float, y: float, near: float) -> Vector3: return cast(x,y,view.z,near)
	# Where a cover pixel lands on an ellipsoid, in the ellipsoid's own frame. A ray
	# that just misses takes the nearest point of the rim.
	func on_ball(x: float, y: float, seat: Transform3D, radii: Vector3) -> Vector3:
		var into := seat.affine_inverse()
		var a := (into*eye)/radii
		var ray := (into.basis*(view.x*((x-AXIS.x)/FOCAL)+view.y*((AXIS.y-y)/FOCAL)-view.z))/radii
		var aa := ray.length_squared()
		var b := a.dot(ray)/aa
		var h := b*b-(a.length_squared()-1.0)/aa
		return (a-ray*(b+sqrt(maxf(h,0.0)))).normalized()*radii
	# A padded outline that follows the curve of a head: goggles, masks, patches.
	func swell(pigment: String, flat: Array, mid: Vector2, seat: Transform3D, radii: Vector3, rise: float, firm := 2.4, folds := [], rumple := 0.0, sky := 1.0, sides := 44, high := 9) -> void:
		var outline := []
		for i in range(0,flat.size(),2): outline.append(Vector2(flat[i],flat[i+1]))
		var rim := Shell.even(outline,sides,true)
		var was := rim.duplicate()
		for k in sides: rim[k] = was[k]*0.6+(was[(k+1)%sides]+was[(k+sides-1)%sides])*0.2
		var marks := []
		for f: Array in folds: marks.append([Vector2(f[0],f[1]),Vector2(f[2],f[3]),f[4]*0.0058,f[5]])
		var rings := []
		for i in range(1,high+2):
			var t := minf(1.0,sin(PI*0.5*i/high))
			var ring := PackedVector3Array()
			for k in sides:
				var q := mid+(rim[k]-mid)*t
				var p := on_ball(q.x,q.y,seat,radii)
				var up := rise*pow(maxf(0.0,1.0-pow(t,firm)),1.0/firm)
				up += (Shell.pressed(q,marks)+rumple*0.0058*Shell.rumpled(q*0.0058+mid*0.04))*(1.0-pow(t,6.0))
				if i > high: up = -0.012
				ring.append(seat*(p+(p/(radii*radii)).normalized()*up))
			rings.append(ring)
		var shell := on(pigment)
		var hold := shell.sky
		shell.sky = hold*sky
		shell.skin(rings)
		shell.sky = hold
	# A cord laid over the same curve.
	func cord(pigment: String, flat: Array, seat: Transform3D, radii: Vector3, px: float, proud: float, closed := false, sky := 1.0) -> void:
		var path := []
		for i in range(0,flat.size(),2):
			var p := on_ball(flat[i],flat[i+1],seat,radii)
			path.append(seat*(p+(p/(radii*radii)).normalized()*proud))
		if closed: path.append(path[0])
		var shell := on(pigment)
		var hold := shell.sky
		shell.sky = hold*sky
		shell.tube(path,px/print_at(path[0]).z,7)
		shell.sky = hold
	# A helmet or hood: the top of an ellipsoid, open below a tilted brim with a rolled hem.
	func dome(pigment: String, seat: Transform3D, radii: Vector3, front: float, back: float, hem: float, square := 1.0, slack := 0.0, sky := 1.0) -> void:
		const SIDES := 48
		const HIGH := 18
		var rings := []
		for i in range(1,HIGH+5):
			var ring := PackedVector3Array()
			for k in SIDES:
				var a := TAU*k/SIDES
				var edge := lerpf(back,front,0.5+0.5*sin(a))/radii.y
				var last := acos(clampf(edge,-0.95,0.95))
				var phi := last*minf(1.0,float(i)/HIGH)
				var across := pow(sin(phi),square)
				var p := Vector3(across*cos(a)*radii.x,cos(phi)*radii.y,across*sin(a)*radii.z)
				var out := Vector3(p.x/(radii.x*radii.x),p.y/(radii.y*radii.y),p.z/(radii.z*radii.z)).normalized()
				p += out*slack*(sin(3.0*a+2.6*cos(phi))*0.5+0.42*sin(7.0*a-6.1*cos(phi))+0.9*Shell.rumpled(Vector2(a*0.055,phi*0.09)+Vector2(radii.x,radii.z)*9.0))*sin(phi)
				var roll := i-HIGH
				if roll > 0:
					# Out over the hem, round it and back inside.
					var turn := PI*roll/4.0
					p += out*hem*sin(turn)+Vector3.DOWN*hem*(1.0-cos(turn))*0.8
					if roll == 4: p -= out*hem*1.6
				ring.append(seat*p)
			rings.append(ring)
		var shell := on(pigment)
		var hold := shell.sky
		shell.sky = hold*sky
		shell.skin(rings,true)
		shell.sky = hold

static func _hull_kit(hero: Node3D) -> Kit: return Kit.new(hero,HULL_VIEW,HULL_LEVEL,HULL_EYE)
static func _turret_kit(hero: Node3D) -> Kit: return Kit.new(hero,TURRET_VIEW,TURRET_LEVEL,TURRET_EYE)

static func _v2(flat: Array) -> Array:
	var out := []
	for i in range(0,flat.size(),2): out.append(Vector2(flat[i],flat[i+1]))
	return out

# ---- Hull --------------------------------------------------------------------------------

const FACE := -3.965

# One pressed plate per fender: a round roll over the front, a groove and a flat
# lower panel. The near one ends in a tight lip; the far one curves away.
static func _fender(kit: Kit, side: float) -> void:
	var near := side > 0.0
	var plate := kit.on("crown")
	const ROLL := 0.186
	var rows := []
	for t: float in [0.0,0.004,0.012,0.024,0.042,0.065,0.10,0.19,0.29,0.39,0.49,0.59,0.68,0.76,0.82,0.87,0.905,0.935,0.958,0.975,0.988,0.996,1.0]:
		var x := lerpf(1.104,1.800 if near else 1.7685,t)
		var seam: float = lerpf(1.147,1.114,t) if near else lerpf(1.146,1.149,t)
		var foot: float = lerpf(0.996,0.951,t) if near else lerpf(0.992,0.997,t)
		# Outer end: a short turned lip on the near side, a broad curve on the far.
		var start := 1.764 if near else 1.580
		var reach := (1.800 if near else 1.7685)-start
		var u := clampf((x-start)/reach,0.0,1.0)
		var turn := 1.0-sqrt(maxf(0.0,1.0-u*u))
		var v := clampf((1.150-x)/0.046,0.0,1.0)
		var inner := 1.0-sqrt(maxf(0.0,1.0-v*v))
		var crest: float
		if near: crest = 1.342+0.013*smoothstep(1.34,1.18,x)-0.016*smoothstep(1.60,1.80,x)-0.034*turn-0.050*inner
		else: crest = lerpf(1.362,1.347,smoothstep(1.15,1.65,x))-0.086*turn-0.018*inner
		var back := FACE+(0.036 if near else 0.030)*turn+0.030*inner
		var roll := minf(ROLL,crest-seam-0.010)
		# Below the seam the far plate is set in, then swings out to its foot.
		var set_in := 0.0 if near else smoothstep(0.72,1.0,t)
		var dish := 0.0028*sin(PI*t)*sin(7.1*t+1.7*side)
		var row := PackedVector3Array()
		row.append(Vector3(side*x,crest-0.040,FACE+0.62))
		row.append(Vector3(side*x,crest-0.007,FACE+0.40))
		for j in 11:
			var a := PI*0.5*j/10.0
			row.append(Vector3(side*x,crest-roll+roll*cos(a),back+roll*(1.0-sin(a))+dish*sin(a)))
		row.append(Vector3(side*x,seam+0.0068,back))
		row.append(Vector3(side*x,seam+0.0050,back+0.016))
		row.append(Vector3(side*x,seam-0.0050,back+0.016))
		row.append(Vector3(side*(x-0.028*set_in),seam-0.0070,back+0.001))
		row.append(Vector3(side*(x+0.002*set_in),lerpf(seam,foot,0.24),back+0.002+0.3*dish))
		row.append(Vector3(side*(x+0.018*set_in),lerpf(seam,foot,0.56),back+0.003+0.5*dish))
		row.append(Vector3(side*(x+0.029*set_in),foot+0.005,back+0.006))
		row.append(Vector3(side*(x+0.030*set_in),foot,back+0.011))
		row.append(Vector3(side*(x+0.030*set_in),foot,back+0.030))
		row.append(Vector3(side*x,seam,back+0.046))
		rows.append(row)
	# The far one turns away into the smoke.
	if not near: plate.shade = func(p: Vector3, _n: Vector3) -> float: return lerpf(0.54,0.92,smoothstep(-1.86,-1.22,p.x))
	plate.sheet(rows,Vector3(0,0.4,-1),[13,14,15,16,20,21],
		[0.9,1.0,1.0,1.0,1.0,1.0,0.98,0.94,0.90,0.87,0.85,0.84,0.82,0.10,0.05,0.10,1.0,1.0,1.0,0.94,0.3,0.12])
	plate.shade = Callable()
	# The lower plate tucks under the roll along a crisp black line.
	var tuck := []
	for row: PackedVector3Array in rows:
		tuck.append(PackedVector3Array([row[14]+Vector3(0,-0.0010,-0.0030),row[15]+Vector3(0,0.0012,-0.0030)]))
	kit.on("black").sheet(tuck,Vector3.FORWARD)
	if not near:
		# Past its curved end: the hanging corner of the roll, and beyond it a pale
		# strip and the skirt's front leaf with its bright top edge.
		kit.cut("shade",kit.point(984,1041,-3.945),[971.6,1031.8,977,1032.2,983,1032.4,990,1035,990.8,1040,990,1048,988,1051,986,1049.4,984,1043.6,981,1038.6,977,1035.6,971.6,1035],0.02,0.0,0.0,0.5)
		kit.cut("black",kit.point(980,1020,-3.62),[968,1005.6,985,1008.6,986,1013,983,1016,985,1036,972,1036],0.03,0.0,0.002,0.4)
		kit.cut("block",kit.point(984,1028,-3.64),[978,1022,988.2,1022.4,989.8,1037,979,1037],0.03,0.0,0.002,0.8)
		kit.cut("bin",kit.point(984,1021,-3.65),[977,1017.8,987.2,1018.2,988.2,1024.2,980,1024.4],0.03,0.0,0.002,0.7)
		kit.cut("linen",kit.point(978,1007,-3.66),[969,1005.2,982.4,1006.6,982.6,1008.2,969,1008.6],0.02,0.0,0.0,0.62)
		kit.cut("black",kit.point(984,1007.6,-3.67),[981.6,1006.8,985.4,1005.8,986.4,1008.6,982,1009.6],0.02,0.0,0.0)
		kit.cut("linen",kit.point(985,1006.4,-3.68),[984.6,1005.8,986,1005.6,986.2,1007.2,984.9,1007.4],0.01,0.0,0.0,0.55)
	# The wall behind the plate, seen past its inner edge from the camera's side.
	var dark := kit.on("shade")
	for end in 2:
		var x := (1.112 if end==0 else (1.790 if near else 1.722))*side
		dark.sky = 0.42 if end==0 else 0.30
		dark.slab([Vector2(FACE+0.045,1.01),Vector2(FACE+0.045,1.18),Vector2(FACE+0.10,1.27),Vector2(FACE+0.24,1.312 if end==0 else 1.25),Vector2(FACE+0.60,1.29),Vector2(FACE+0.60,1.01)],x-0.006,x+0.006,0.003)
	dark.sky = 1.0
	# Flush bolts above the groove, the size of a fingertip.
	for j in 6:
		var t := 0.09+0.155*j
		var y: float = (lerpf(1.147,1.114,t) if near else 1.148)+0.024
		plate.bolt(Vector3(lerpf(1.104,1.80 if near else 1.768,t)*side,y,FACE+0.001),Vector3.FORWARD,0.0082,0.0055,8)
	# Wet earth clings under the lower edge: a ragged dark line with a few heavy clots.
	var mud := kit.on("mud")
	var soil := kit.on("soil")
	var rng := RandomNumberGenerator.new()
	rng.seed = 41 if near else 97
	var torn := FastNoiseLite.new()
	torn.seed = 7 if near else 23
	torn.frequency = 1.0
	torn.fractal_octaves = 4
	var foot := func(t: float) -> float: return lerpf(0.996,0.951,t) if near else lerpf(0.992,0.997,t)
	for layer in 3:
		var fringe := []
		for j in 161:
			var t := j/160.0
			var x := lerpf(1.112,1.790 if near else 1.832,t)
			var clot := smoothstep(-0.08,0.42,torn.get_noise_2d(t*(4.6+1.7*layer),layer*9.0))
			var hang := 0.0025+clot*(0.017+0.008*layer)+(0.004+0.016*clot)*maxf(0.0,torn.get_noise_2d(t*26.0,layer*5.0+2.0))+0.006*maxf(0.0,torn.get_noise_2d(t*70.0,layer*3.0+8.0))
			var z := FACE+0.010+0.016*layer+0.010*torn.get_noise_2d(t*21.0,40.0+layer)
			var slip := 0.010*torn.get_noise_2d(t*30.0,70.0+layer)
			fringe.append(PackedVector3Array([Vector3(side*x,foot.call(t)+0.008,z),Vector3(side*x,foot.call(t)-0.35*hang,z-0.35*minf(0.02,hang)),
				Vector3(side*(x+slip),foot.call(t)-0.80*hang,z-0.15*minf(0.02,hang)),Vector3(side*(x+slip),foot.call(t)-hang,z+0.010)]))
		var lump := mud if layer==1 else soil
		lump.sky = [0.62,0.95,0.34][layer]
		lump.sheet(fringe,Vector3(0,0,-1))
	for j in 70:
		var t := rng.randf()
		var r := rng.randf_range(0.0020,0.0065)
		var lump := mud if j%4==0 else soil
		lump.sky = rng.randf_range(0.20,0.62)
		lump.crumb(Vector3(side*lerpf(1.11,1.80,t),foot.call(t)-0.040*pow(rng.randf(),1.8),FACE+rng.randf_range(0.004,0.050)),
			Vector3(r*rng.randf_range(0.8,1.8),r*rng.randf_range(0.9,2.0),r),rng)
	soil.sky = 1.0
	mud.sky = 1.0
	# Where the fire reaches in under the plate the clay glows amber.
	var clay := kit.on("clay")
	for j in 30:
		var t := pow(rng.randf(),1.4)
		var r := 0.0032+0.0098*pow(rng.randf(),1.8)
		clay.sky = rng.randf_range(0.18,1.0)
		clay.crumb(Vector3(side*lerpf(1.10,1.78,t),foot.call(t)-rng.randf_range(0.004,0.052),FACE+rng.randf_range(0.004,0.040)),
			Vector3(r*rng.randf_range(0.9,2.1),r*rng.randf_range(0.5,1.1),r),rng)
	clay.sky = 1.0

# Each lamp sits in a dark pressed cup behind an open bracket bent from one steel
# strip. The brow plate shows through the inboard end of the near bracket.
static func _lamp(kit: Kit, side: float) -> void:
	var black := kit.on("black")
	var steel := kit.on("steel")
	if side > 0.0:
		var eye := Vector3(0.940,1.259,-3.876)
		black.sky = 0.35
		black.prism([Vector2(1.075,1.176),Vector2(1.068,1.310),Vector2(0.835,1.318),Vector2(0.812,1.290),Vector2(0.822,1.246),Vector2(0.850,1.190)],-3.868,-3.70,0.006)
		black.sky = 1.0
		# The glass stands in a lamp-black cup.
		black.lathe([Vector2(0.0605,-0.02),Vector2(0.0605,0.006),Vector2(0.0535,0.002)],
			Transform3D(Basis(Vector3.UP,PI),Vector3(eye.x,eye.y,-3.872)),36,0.0)
		var strip := kit.point(400,1040,-3.955)
		kit.cut("rod",strip,[366,1046.5,373,1042.2,434,1035.4,441,1036.4,446.8,1041.2,444.6,1044,440,1040.4,434,1039.4,374,1046,367.6,1049],0.060,0.0,0.004)
		kit.wire("gleam",strip,[371,1043.6,400,1040.2,434,1036.4,440,1037.2,444,1040],1.05,0.003)
		kit.wire("slit",strip,[384,1041.7,400,1039.9,432,1036.3],0.75,0.009)
		kit.cut("shade",strip,[366,1047,371,1046.5,373.5,1075,369.5,1077.5],0.06,0.0,0.004)
		kit.cut("shade",strip,[438.5,1041,445.5,1041.5,448,1065.5,441.5,1067],0.055,0.0,0.004)
		kit.wire("steel",strip,[369.5,1077,400,1074.2,425,1071.8,447,1066.4],1.1,-0.004,0.8)
		kit.wire("worn",strip,[380,1075.8,425,1071.6],0.55,0.005,0.7)
		# The lamp's grey cap, the bright edge of the gusset and a dull inner plate.
		kit.pad("steel",kit.point(376,1056,-3.90),[370,1050,378,1048.5,381.5,1053,381,1061,376,1064,371,1062],Vector2(376,1056),4.0,[],0.0,0.0,3.0,0.9)
		kit.plate("brow",kit.point(430,1058,-3.928),Vector3(0.12,0.55,-0.83),[430.5,1042.5,439,1042,441.5,1066.5,420,1067.5,424,1062,431,1056.5,428.5,1052.5,432.5,1048.5],0.012,0.0,0.002,0.95)
		kit.wire("gleam",kit.point(430,1058,-3.932),[420.5,1066.8,426,1062,431.4,1056.6],0.5,0.004)
		# The folded shelf over the cup, the driver's hooded periscope and its fairing.
		kit.plate("sheet",kit.point(400,1036,-3.84),Vector3(0.05,0.80,-0.60),[343,1043,352,1040.4,357.5,1036.4,366,1031.6,372,1030.2,400,1030.8,412,1026.6,447,1022.6,452.5,1027.6,444,1033.4,420,1035.6,380,1038.8,360,1041.8],0.012,0.0,0.002)
		var hood := kit.point(395,1018,-3.56)
		kit.cut("shade",hood,[374.5,1009.5,405.5,1012,412,1010.5,411.5,1026,404,1029,378,1031,375,1020],0.20,0.0,0.005)
		kit.cut("mantlet",hood,[411,1009.5,420,1009.8,438,1020.8,430,1025,411.5,1027],0.18,-0.01,0.005)
		kit.wire("worn",hood,[413,1009.8,420,1009.9,437.6,1020.6],0.6,-0.006)
		kit.plate("sheet",kit.point(393,1009,-3.545),Vector3(0.04,0.80,-0.60),[373,1009.6,383,1004,392,1002.6,407,1003.6,413,1008,406,1012.6,392,1012.4,378,1011],0.012,0.0,0.002)
		kit.wire("gleam",kit.point(393,1009,-3.548),[376,1010.6,392,1012.4,405.4,1012.8],0.5,0.006,0.8)
		# Rubber stop with a wet highlight.
		kit.pad("pack",kit.point(458,1028,-3.70),[449.5,1027,452,1020.5,458,1018.6,464.5,1020.6,466,1028,463.6,1034,457,1036.4,451,1033.6],Vector2(458,1027.5),7.0)
		kit.cut("bone",kit.point(460,1020,-3.755),[457.4,1019.6,464.2,1018.4,463.2,1022.2,460.8,1021.6],0.01,0.0,0.001)
		return
	var glow := Vector3(-0.866,1.263,-3.876)
	black.sky = 0.35
	black.prism([Vector2(-0.752,1.196),Vector2(-0.744,1.290),Vector2(-0.772,1.318),Vector2(-1.058,1.324),Vector2(-1.076,1.306),Vector2(-1.080,1.200),Vector2(-1.058,1.182),Vector2(-0.772,1.180)],-3.868,-3.70,0.008)
	black.sky = 1.0
	black.lathe([Vector2(0.0605,-0.02),Vector2(0.0605,0.006),Vector2(0.0535,0.002)],
		Transform3D(Basis(Vector3.UP,PI),Vector3(glow.x,glow.y,-3.872)),36,0.0)
	var bar := kit.point(800,1009,-3.955)
	kit.cut("rod",bar,[757,1013.4,765,1009.2,828,1004.8,833,1007.6,832.4,1011.6,828,1009,765,1013.2,758.6,1016],0.060,0.0,0.004)
	kit.wire("gleam",bar,[765,1011,790,1009.2,828,1006.2],1.0,0.003)
	kit.wire("slit",bar,[768,1010.6,790,1009,816,1006.9],0.75,0.009)
	kit.cut("shade",bar,[754.5,1014.5,761.5,1013.8,764.5,1037,768.5,1040.4,758,1040],0.055,0.0,0.004)
	kit.cut("shade",bar,[827.4,1009,833.5,1009.8,840.6,1036,840,1041,833,1038.6],0.055,0.0,0.004)
	kit.wire("steel",bar,[766,1041.4,781,1043,814,1039.6,838,1036.2],1.1,-0.004,0.8)
	kit.wire("gleam",bar,[781,1043,813.6,1039.4],0.6,0.005,0.8)
	kit.cut("gleam",kit.point(814,1031,-3.90),[811,1030.4,817.6,1029.4,817.8,1032.4,811.4,1033.2],0.02,0.0,0.001)
	kit.cut("gleam",kit.point(828,1015,-3.93),[825.4,1014.4,830.4,1013.8,830.8,1015.8,826,1016.4],0.01,0.0,0.001)
	kit.plate("sheet",kit.point(790,1004,-3.86),Vector3(0.0,0.82,-0.57),[742,1009.6,768,1007.4,800,1004.2,812,999.4,838,997.8,836,1003,828,1004.4,766,1008.8,756,1012],0.012,0.0,0.002)

# The glass itself: a shallow dome, lit from behind.
static func _lamp_glass(root: Node3D) -> void:
	if _lamp_shader == null:
		_lamp_shader = Shader.new()
		_lamp_shader.code = LAMP
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for eye: Vector3 in [Vector3(0.940,1.259,-3.882),Vector3(-0.866,1.263,-3.882)]:
		for ring in 3:
			for k in 32:
				for c in [[ring,k],[ring+1,k],[ring+1,k+1],[ring,k],[ring+1,k+1],[ring,k+1]]:
					var r: float = c[0]/3.0
					var u := Vector2.from_angle(TAU*c[1]/32.0)*r
					st.set_uv(u)
					st.set_color(Color.BLACK if eye.x > 0.0 else Color.WHITE)
					st.set_normal(Vector3.FORWARD)
					st.add_vertex(eye+Vector3(-u.x*0.0530,u.y*0.0530,-0.012*(1.0-r*r)))
	var lens := ShaderMaterial.new()
	lens.shader = _lamp_shader
	var glass := MeshInstance3D.new()
	glass.name = "FrontLamps"
	glass.mesh = st.commit()
	glass.material_override = lens
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(glass)

static func _hull(hero: Node3D, root: Node3D) -> void:
	var kit := _hull_kit(hero)
	for side in [1.0,-1.0]:
		_fender(kit,side)
		_lamp(kit,side)
	_lamp_glass(root)
	# The brow: a narrow plate between the lamps, leaning back into the light, with
	# a crisp lower edge over the black of the lower hull. Its near end is cut
	# along the gusset of the lamp cup.
	var rows := []
	for t: float in [0.0,0.003,0.14,0.32,0.50,0.68,0.86,0.997,1.0]:
		var up := 0.012*(1.0-t)
		var row := PackedVector3Array()
		for p: Vector3 in [Vector3(0.0,1.318,-3.70),Vector3(0.0,1.306,-3.884),Vector3(0.0,1.299,-3.893),Vector3(0.036,1.246,-3.924),
				Vector3(0.072,1.193,-3.954),Vector3(0.076,1.186,-3.956),Vector3(0.076,1.180,-3.951),Vector3(0.076,1.174,-3.90)]:
			row.append(Vector3(lerpf(-0.800,0.772+p.x,t),p.y+up*(0.4+0.6*smoothstep(1.18,1.30,p.y)),p.z))
		rows.append(row)
	var brow := kit.on("brow")
	brow.shade = func(p: Vector3, _n: Vector3) -> float: return lerpf(0.56,1.0,smoothstep(-0.60,0.62,p.x))
	brow.sheet(rows,Vector3(0,0.6,-1),[6],[0.10,0.30,0.66,0.86,1.0,0.7,0.1])
	brow.shade = Callable()
	# Its lower edge catches the lens: bright beside the near lamp, gone before the far one.
	var glint := []
	for row: PackedVector3Array in rows.slice(1,8):
		var down := (row[4]-row[3]).normalized()
		glint.append(PackedVector3Array([row[4]-down*0.0062+Vector3(0,0.0006,-0.0012),row[4]+Vector3(0,0.0006,-0.0012)]))
	var edge := kit.on("lid")
	edge.shade = func(p: Vector3, _n: Vector3) -> float: return 0.12+0.80*smoothstep(-0.25,0.74,p.x)
	edge.sheet(glint,Vector3(0,0.6,-1))
	edge.shade = Callable()
	# A drain slot, a plugged hole and the rounded inboard corner.
	kit.cut("black",kit.point(513,1053,-3.935),[508.4,1055,509.6,1052,518.4,1051.4,518.2,1054.8],0.02,0.004,0.0)
	kit.cut("gleam",kit.point(513,1055,-3.937),[508.6,1055,518.2,1054.8,518.2,1055.7,508.8,1056],0.02,0.004,0.0,0.7)
	kit.cut("black",kit.point(481,1052,-3.935),[479.4,1052.2,480.6,1051,483,1051.4,484,1052.8,482,1053.6,480.2,1053.4],0.02,0.004,0.0)
	kit.cut("black",kit.point(450,1040,-3.95),[443.8,1035.4,466,1035,461,1037.4,455.6,1038.9,450.4,1042.4,446.4,1047.4,443.8,1047.4],0.03,0.0,0.0,0.4)
	# Below it the lower plate rakes back out of the light under a sharp chin.
	var hull := kit.on("hull")
	hull.shade = func(p: Vector3, n: Vector3) -> float: return lerpf(0.45,0.95,smoothstep(0.62,1.12,p.y))*(1.0-0.9*absf(n.x))
	hull.slab([Vector2(-3.880,1.178),Vector2(-3.590,0.665),Vector2(-3.420,0.520),Vector2(-3.05,0.500),Vector2(-3.05,1.200),Vector2(-3.870,1.200)],-1.125,1.080,0.012)
	hull.shade = Callable()
	# Deck, sponsons and the walls behind the skirts close the body in black.
	var black := kit.on("black")
	black.sky = 0.22
	black.slab([Vector2(-3.74,1.318),Vector2(-3.30,1.325),Vector2(3.70,1.325),Vector2(3.80,0.60),Vector2(-3.05,0.60),Vector2(-3.05,1.16),Vector2(-3.74,1.16)],-1.098,1.098,0.01)
	for side in [1.0,-1.0]:
		black.slab([Vector2(-3.42,1.310),Vector2(3.70,1.318),Vector2(3.70,1.02),Vector2(-3.42,1.02)],1.098*side,1.760*side,0.01)
		black.slab([Vector2(-3.10,1.04),Vector2(3.70,1.04),Vector2(3.70,0.30),Vector2(-2.70,0.30)],1.098*side,1.130*side,0.01)
	black.sky = 1.0
	# A periscope box on the deck, deep in the turret's shadow, with one lit edge.
	kit.cut("shade",kit.point(540,1016,-3.42),[524.4,1009,552.4,1007.4,555,1026,525.6,1028],0.06,0.0,0.005,0.8)
	kit.wire("worn",kit.point(538,1007,-3.43),[523.6,1008.4,532,1007.2,545,1007.4,552.6,1006.6],0.75,0.0,0.7)
	_skirt(kit)
	kit.emit(root,"Hull")

# The near skirt stands open at the front: a thick leaf with a bright, falling lip,
# a second leaf behind it, and the hinge between them and the fender.
static func _skirt(kit: Kit) -> void:
	var leaf := kit.on("apron")
	var out := Vector3(0.955,0,-0.2955)
	var frame := Basis(Vector3(-0.2955,0,-0.955),Vector3.UP,out)
	var on := func(p: Vector3) -> Vector2: return Vector2(p.dot(frame.x),p.y)
	var face := out.dot(Vector3(1.835,1.3,-3.82))
	var shape := []
	for p: Vector3 in [Vector3(2.014,1.290,-3.240),Vector3(1.891,1.197,-3.641),Vector3(1.888,1.040,-3.650),Vector3(1.880,0.580,-3.672),
			Vector3(2.10,0.36,-3.00),Vector3(2.60,0.36,-1.35),Vector3(2.590,0.850,-1.38),Vector3(2.362,1.022,-2.116),Vector3(2.188,1.144,-2.680)]:
		shape.append(on.call(p))
	leaf.shade = func(p: Vector3, _n: Vector3) -> float: return lerpf(0.34,0.95,smoothstep(0.62,1.25,p.y))
	leaf.prism(shape,face-0.082,face,0.007,Transform3D(frame,Vector3.ZERO))
	leaf.shade = Callable()
	var dark := kit.on("shade")
	for p: Vector3 in [Vector3(1.952,1.243,-3.44),Vector3(2.079,1.075,-3.031),Vector3(1.93,1.05,-3.51),Vector3(2.20,1.03,-2.64)]:
		dark.bolt(p+out*(face-out.dot(p)),out,0.017,0.014,10)
	kit.cut("sheet",kit.point(168,1076,-3.63),[153.4,1067.2,160,1065.6,184.6,1082.4,185.4,1087.6,180,1087.6,155,1070.6],0.03,0.004,0.003)
	# Mud thrown up the leaf in ridges, and a bent hinge pin.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1951
	var mud := kit.on("mud")
	for j in 190:
		var u := pow(rng.randf(),0.8)
		var p := Vector3(lerpf(1.90,2.30,u),lerpf(0.60,1.14-0.16*u,pow(rng.randf(),1.5)),lerpf(-3.60,-2.30,u))
		p += out*(face-out.dot(p))
		var r := rng.randf_range(0.0020,0.0075)
		mud.sky = rng.randf_range(0.30,0.75)
		mud.crumb(p,Vector3(r*rng.randf_range(0.9,1.8),r*rng.randf_range(1.0,2.6),r),rng)
	mud.sky = 1.0
	kit.wire("worn",kit.point(130,1112,-3.0),[111,1121.5,124,1112.6,136,1108.4,144.6,1103.4],1.0,0.02,0.85)
	# The second leaf and the arch of the hinge over a black recess.
	kit.cut("apron",kit.point(120,1055,-2.5),[86.6,1051.4,95,1048,145.5,1042.6,142,1058.4,123,1063.4,104,1066.4],0.04,0.0,0.004,0.92)
	kit.cut("black",kit.point(160,1056,-2.75),[143,1058,146,1046,153,1042.6,174,1043,186,1056,183,1078,160,1064,146,1068],0.10,-0.03,0.004,0.3)
	kit.cut("apron",kit.point(160,1048,-2.9),[142,1057.6,144.6,1045.4,152,1040.6,176,1039.6,187.6,1052.4,178.6,1053.6,171.6,1045,156,1044.6,149.4,1050],0.05,0.0,0.004)
	kit.wire("gleam",kit.point(160,1048,-2.92),[172,1045.4,178.6,1053.4],0.5,0.004,0.8)
	dark.sky = 0.25
	dark.box(Vector3(0.05,0.30,0.95),Transform3D(Basis(Vector3.UP,0.30),Vector3(1.86,1.215,-2.95)),0.01)
	dark.sky = 1.0
	# Between the leaf and the fender: the roll's end plate, a square tab and a black slot.
	var gap := kit.point(196,1100,-3.93)
	kit.cut("black",gap,[186,1062,204,1060,209.4,1084,211.4,1104,213.4,1142,206,1160,196,1200,188,1140],0.08,-0.012,0.003,0.2)
	kit.cut("black",kit.point(212,1200,-3.46),[200,1124,227,1124,229,1296,200,1296],0.02,0.0,0.002,0.15)
	kit.cut("sheet",gap,[183.4,1084,182.6,1069,187,1061.4,194,1057.6,200.6,1059.4,203,1066.6,203,1081.4],0.12,0.0,0.005,0.86)
	kit.cut("sheet",gap,[185.6,1088.8,200.4,1086.4,202,1104,188.4,1107.8],0.03,0.0,0.004,0.74)
	kit.wire("gleam",gap,[185,1079.6,192,1078.4,198.6,1078.8],0.8,0.008,0.9)
	kit.cut("gleam",gap,[189.4,1080,193.6,1079.4,194,1084.6,190.6,1085.2],0.002,0.010,0.001)
	kit.wire("steel",gap,[186.4,1090,188.6,1108,191.4,1136,195.4,1180],1.5,-0.004,0.7)

# ---- Turret ------------------------------------------------------------------------------

# The planes of the cast turret: near cheek, near side and far cheek.
const CHEEK := Vector3(0.1774,0.2143,-1.0)
const SIDE := Vector3(0.931,0.366,0.0)
const FAR_CHEEK := Vector3(-0.943,0.32,-1.0)
# The rear box stands square to the hull line; its face, and the rails outside it.
const FLANK := Vector3.RIGHT

static func _armour(kit: Kit) -> void:
	var corners := [Vector3(1.729,0.713,-2.000),Vector3(0.573,0.706,-2.207),Vector3(0.463,0.346,-2.304),Vector3(0.864,0.142,-2.276),
		Vector3(1.917,0.171,-2.083),Vector3(1.931,0.131,-1.810),Vector3(1.957,0.065,-1.062),Vector3(1.969,0.035,-0.509),Vector3(1.655,0.833,0.084)]
	var skin := kit.on("armour")
	# The side is bright beside the seam and lies in the shadow of its strap and rails further
	# back, deepest high up. The cheek is brightest beside the seam and falls away towards the gun.
	skin.shade = func(p: Vector3, n: Vector3) -> float:
		var low := lerpf(0.74,1.0,smoothstep(0.05,0.50,p.y))
		var front := low*lerpf(0.46,1.0,smoothstep(0.84,1.34,p.x))*lerpf(1.0,0.86,smoothstep(1.50,1.74,p.x))
		var edge := lerpf(-0.84,-1.28,smoothstep(0.26,0.38,p.y))
		var side := lerpf(0.26,0.78,smoothstep(edge+0.26,edge-0.26,p.z))*lerpf(1.0,1.27,smoothstep(-1.55,-1.85,p.z))*lerpf(0.45,1.0,smoothstep(-0.50,-0.95,p.z))
		return lerpf(front,side,smoothstep(0.55,0.90,n.x))
	skin.solid(corners,[[0,1,2,3,4],[0,4,5,6,7,8]],0.007,3)
	skin.shade = Callable()
	# The roof slopes up from the front edge: a sunlit wedge from this low, drawn out to
	# a single bright line where the station's shadow meets it.
	kit.plate("black",Vector3(1.15,0.712,-2.08),Vector3(0.10,0.80,-0.60),[254,876.8,300,876.2,331,875.4,347,870.8,365,867.6,390,864,416,861,441,858.6,470,855,470,866,345,876,330,881.4,254,882],0.002,0.0,0.0006,0.4)
	kit.cut("black",kit.point(420,874,-1.70),[322,874,347,871,416,869,470,866,524,863,566,865,572,884,322,884],0.02,0.0,0.002,0.4)
	kit.plate("ledge",Vector3(1.15,0.712,-2.10),Vector3(0.10,0.80,-0.60),[321,878.6,347,874.4,365,871.8,390,869.2,416,866.9,441.6,865.2,467,863,500,859.8,524,859.6,545,862.2,569.6,864.2,569.6,866,
		532,868.2,500,870.2,477,871.4,454,873,428.8,874.6,403,876,377.7,877.6,352,879,321,880.4],0.002,0.0,0.0006,0.95)
	const EAVE := Vector3(0.10,0.80,-0.60)
	kit.trail("copper",[284,879.2,304,878.6,321,877.9,335,876.0,349,873.6,365,871.2,378,869.8],EAVE,1.945,0.85,0.004,0.95)
	kit.trail("copper",[378,869.8,390,868.6,402,867.6],EAVE,1.945,0.62,0.004,0.8)
	kit.trail("copper",[402,867.6,416,866.4,441,864.8],EAVE,1.945,0.40,0.004,0.6)
	kit.trail("gleam",[257,881.2,290,880.6,316,880.2],EAVE,1.945,0.95,0.006,0.9)
	kit.trail("lid",[314,880.2,344.6,879.8],EAVE,1.945,1.05,0.006,0.95)
	kit.trail("lid",[344.6,879.8,365,878.9,390,877.2,416,875.4,456,872.7,490,870.4],CHEEK,2.46,1.0,0.008,0.90)
	kit.trail("lid",[490,870.4,520,868.6,545,867.2,569,865.6],CHEEK,2.46,0.72,0.008,0.85)
	# Rubbed edges, bright where the fire looks along them.
	kit.trail("worn",[568.6,867,579,888,590,911,601.4,933],CHEEK,2.46,0.45,0.004,0.9)
	kit.trail("gleam",[601.8,933.4,588,942.4,574,951.6],CHEEK,2.46,0.60,0.004,0.62)
	kit.trail("worn",[574,951.6,556,963.2,531,979.2],CHEEK,2.46,0.50,0.004,1.0)
	kit.trail("worn",[530,979.4,470,982.6,410,985,350,987.4],CHEEK,2.46,0.40,0.004,0.9)
	# The seam between cheek and side.
	kit.wire("armour",Vector3(1.88,0.27,-2.066),[327.4,975,331.5,952,336.5,926,341.2,898],0.9,0.0,0.9)
	# The far cheek runs back into drifting dust: a pale plate, crisp along its lower
	# edge, that fades out towards the upper one.
	const REACH := 2.543
	var far := kit.on("far")
	# Its outer edge, read down the page, rounds off at the top.
	var lost := func(y: float) -> float: return lerpf(712.6,756.0+0.8868*(y-870.0),sqrt(clampf((y-867.2)/30.0,0.0,1.0)))
	var fade := func(p: Vector3, _n: Vector3) -> float:
		var c := kit.print_at(p)
		var inside: float = 0.749*(lost.call(c.y)-c.x)
		# The dust is thickest along a ridge; behind the turret front it thins to bare paint.
		var lee := smoothstep(29.0,49.0,inside)*(1.0-0.45*smoothstep(54.0,63.0,inside))
		return lerpf(0.10,1.0,smoothstep(1.0,24.0,inside))*(1.0-0.50*lee)*lerpf(0.72,1.0,smoothstep(712.0,728.0,c.x))*lerpf(1.0,0.86,smoothstep(772.0,800.0,c.x))
	far.shade = fade
	var rows := []
	for y: float in [867.2,870.0,873.0,877.0,882.0,888.0,895.0,902.0,909.0,915.0,921.0,927.0,932.0,937.0,942.0,947.0,952.0,957.0,962.0,967.0,972.0,973.6,975.6]:
		# Its inner edge follows the mantlet, then the shadow below.
		var near := lerpf(712.6,711.6,(y-867.2)/47.8)
		if y > 915.0: near = lerpf(711.6,718.0,(y-915.0)/17.0)
		if y > 932.0: near = lerpf(718.0,752.0,(y-932.0)/25.0)
		if y > 957.0: near = lerpf(752.0,775.0,(y-957.0)/15.0)
		if y > 972.0: near = lerpf(775.0,849.0,(y-972.0)/3.6)
		if y < 933.0: near -= 8.0*smoothstep(867.0,873.0,y)
		var away: float = lost.call(y)
		var row := PackedVector3Array()
		for i in 15: row.append(kit.cast(lerpf(near,away,i/14.0),y,FAR_CHEEK,REACH))
		rows.append(row)
	far.sheet(rows,FAR_CHEEK)
	far.shade = Callable()
	# The edge itself catches the light.
	var brink := kit.on("gleam")
	brink.sky = 0.92
	var run := []
	for q: Array in [[712.0,890.0,0.5,0.0],[711.6,915.0,0.7,-0.2],[718.0,932.0,0.7,-0.7],[735.0,944.6,0.6,-0.8],[752.0,957.2,0.6,-0.8],[764.0,965.0,0.5,-0.8],[775.0,972.2,0.5,-0.7]]:
		run.append(PackedVector3Array([kit.cast(q[0],q[1],FAR_CHEEK,REACH+0.0012),kit.cast(q[0]+q[2],q[1]+q[3],FAR_CHEEK,REACH+0.0012)]))
	brink.sheet(run,FAR_CHEEK)
	brink.sky = 1.0
	# Everything under the cheeks is lost in shadow.
	var under := kit.on("black")
	under.sky = 0.14
	under.sheet([[Vector3(0.468,0.338,-2.290),Vector3(0.50,-0.16,-1.98),Vector3(0.50,-0.16,-1.2)],
		[Vector3(0.864,0.138,-2.262),Vector3(0.78,-0.16,-1.95),Vector3(0.78,-0.16,-1.2)],
		[Vector3(1.905,0.166,-2.070),Vector3(1.56,-0.16,-1.72),Vector3(1.50,-0.16,-1.1)],
		[Vector3(1.920,0.126,-1.810),Vector3(1.64,-0.16,-1.55),Vector3(1.55,-0.16,-1.0)],
		[Vector3(1.946,0.060,-1.062),Vector3(1.72,-0.16,-1.00),Vector3(1.60,-0.16,-0.8)],
		[Vector3(1.957,0.030,-0.509),Vector3(1.76,-0.16,-0.45),Vector3(1.60,-0.16,-0.4)],
		[Vector3(1.940,0.006,0.60),Vector3(1.76,-0.16,0.60),Vector3(1.60,-0.16,0.6)],
		[Vector3(1.940,0.055,2.40),Vector3(1.76,-0.12,2.40),Vector3(1.60,-0.12,2.4)]],Vector3(1.0,-0.6,-1.0))
	# On the far side its top follows the lower edge of the plate.
	var hem := []
	for p: Vector2 in _v2([712,914,718.4,930.4,735,942.8,752.4,955.4,775.4,970.2,812,972.4,850,974.6]):
		var top := kit.cast(p.x,p.y,FAR_CHEEK,REACH-0.012)
		hem.append([top,Vector3(top.x*0.94,-0.10,top.z+0.06)])
	under.sheet(hem,Vector3(-0.6,0,-1))
	under.box(Vector3(2.35,0.34,3.4),Transform3D(Basis(),Vector3(0.275,-0.03,0.10)),0.02)
	under.box(Vector3(0.60,0.24,3.0),Transform3D(Basis(),Vector3(-1.18,-0.09,0.32)),0.02)
	under.slab([Vector2(-1.55,0.70),Vector2(0.05,0.78),Vector2(0.05,0.0),Vector2(-1.55,0.0)],-0.42,1.58,0.01)
	under.sky = 1.0
	# No daylight between the rear box, the side plate and the lip below them.
	kit.cut("black",kit.cast(190,1000,SIDE,1.66),[171,976,214,976,214,1030,171,1030],0.05,0.0,0.004,0.3)
	# A long strap down the side plate and its stay, a hooded cup, the lifting hook.
	var at := kit.cast(245,920,SIDE,1.8456)
	kit.plate("black",at,SIDE,[253.6,882.4,263.4,882.4,262,890,250,914,243,928,229,957.6,219,951.6,236,921],0.02,0.012,0.004,0.9)
	kit.plate("shade",at,SIDE,[211,947.6,222,943.6,226.6,956,218.6,957.4],0.01,0.010,0.003,0.9)
	# Behind the stay the plate falls into the shadow of the box.
	kit.plate("bustle",at,SIDE,[203,932.6,229.6,930.6,219,951.6,222,955,216,966,206,985,203.6,990,203,990],0.0,0.005,0.0,0.24)
	kit.trail("shade",[222,955,216,966,206,985,197.6,1012],SIDE,1.8456,1.35,0.012,0.9)
	kit.trail("worn",[219.6,958.4,214.4,967.6,205.6,984.6],SIDE,1.8456,0.45,0.026,0.8)
	kit.pad("shade",kit.cast(228,898,SIDE,1.86),[222,881,238,883,240,897,236,908,229,915.6,223,908,217.6,897,216.6,888],Vector2(228,897),7.0,[],0.6,0.0,2.3,0.55)
	kit.plate("black",kit.cast(255,998,SIDE,1.86),SIDE,[249,985.4,252.8,988.6,250.8,995.6,256,998.6,262,998,266,994.8,273.6,995.4,272.6,1002.4,265,1007.4,258.6,1007,255,1003.4,250,1002.6,246.4,1006,240.4,1003.8,241.6,999,247,995.4],0.01,0.014,0.003)
	kit.plate("shade",kit.cast(266,1000,SIDE,1.87),SIDE,[262.6,998,266,996,271.6,997.2,270.4,1002,266,1006.2,262,1003],0.0,0.015,0.003)
	kit.plate("panel",kit.cast(243,999,SIDE,1.87),SIDE,[242,996.4,244.8,998.6,243.4,1000.4,241.6,999.4],0.0,0.015,0.001,0.7)
	kit.trail("worn",[204,1022.8,220,1019.6,240,1015.2,260,1010.8,280,1006.6,300,1001.4],SIDE,1.8456,0.40,0.004,0.8)
	kit.on("gleam").bolt(kit.cast(268.4,990.2,SIDE,1.866),SIDE.normalized(),0.0062,0.004,7)
	for p: Vector2 in _v2([243.6,881.4,215.6,894.8,262.6,915,232.4,933.6]): kit.on("worn").bolt(kit.cast(p.x,p.y,SIDE,1.862),SIDE.normalized(),0.0075,0.006,8)

# Between the cheeks: a dark shield in two steps under a pale sloping sheet, and the
# short tube that stands on it.
static func _mantlet(kit: Kit) -> void:
	var step := kit.point(655,885,-2.175)
	kit.cut("mantlet",step,[602.6,870.6,712.4,866,712.8,909.6,700,910.8,652,912.6,645.4,910,641,900,604,902],0.55,0.0,0.006,1.45)
	# The collar round the root of the gun, a shade paler where the light gets in.
	kit.cut("mantlet",step,[645.4,884,650.4,896,659,902,672,904,686,900.4,695,891,704,881,712.6,872,712.8,909,700,910.2,652.4,912,646,909.4,643,898],0.02,0.0012,0.0003,2.2)
	kit.wire("panel",step,[650.6,893,656,898.4,664,901.6,673,902.4,683,900,691,894.4,697,887],0.42,0.003,0.32)
	var shield := kit.on("mantlet")
	var low := kit.point(655,990,-2.235).y
	shield.shade = func(p: Vector3, _n: Vector3) -> float: return smoothstep(low-0.03,low+0.34,p.y)
	kit.cut("mantlet",kit.point(655,945,-2.125),[603,898,713,903,714,944,605,944],0.55,0.0,0.003,0.40)
	kit.cut("mantlet",kit.point(655,945,-2.125),[605,944,714,944,714,990,605,990],0.55,0.0,0.003,0.40)
	shield.shade = Callable()
	kit.cut("mantlet",kit.depth(740,955,TURRET_VIEW.z.dot(step)-0.200),[711.6,914.6,718.4,931.4,752,956.6,775.4,972.0,775.2,976.6,713.6,979.4],0.004,0.0,0.001,1.45)
	# Edges the light still finds: the step, the seam at the left and a lamp glint.
	kit.wire("black",step,[604.4,872,605.4,901,604.8,935,606,984],0.9,0.012)
	var skin := TURRET_VIEW.z.dot(step)
	for p: Vector2 in _v2([667.8,911.2,632.6,893.6]): kit.on("worn").bolt(kit.depth(p.x,p.y,skin+0.003),TURRET_VIEW.z,0.0050,0.004,7)
	# Sparks of firelight on the collar.
	for p: Vector2 in _v2([654.7,903.6,667.8,907,671.4,906.4,647,909.8,684.4,896.6,679.6,903]): kit.on("brass").bolt(kit.depth(p.x,p.y,skin+0.007),TURRET_VIEW.z,0.0044,0.003,7)
	# Dull bolt heads deep in the shadow under the turret.
	for q: Array in [[573.9,977.9,2.160],[606.9,974.2,1.917],[613.1,986.1,1.885],[631.7,981.4,1.885],[684.6,977.6,1.885],[693.8,992.0,1.206],[578.9,1010.9,2.059],[621.5,1013.4,1.425],[673.9,1009.9,1.275]]:
		kit.on("brass").bolt(kit.depth(q[0],q[1],q[2]),TURRET_VIEW.z,0.0042,0.003,7)
	# The strip of side wall beside the near cheek, with its row of bolt heads.
	var wall := kit.point(590,890,-2.235)
	kit.cut("wall",wall,[569.4,866.6,580,858,602.6,862,604,902,603.6,935.4],0.30,0.0,0.004,1.0)
	for p: Vector2 in _v2([597,878.4,596.6,888.8,596.4,899]): kit.on("gleam").bolt(kit.depth(p.x,p.y,TURRET_VIEW.z.dot(wall)+0.002),TURRET_VIEW.z,0.0052,0.006,8)
	kit.cut("black",kit.point(588,864,-2.26),[578.6,860,585,852.6,592.6,856,592,868,589,873.6,584.6,874.8,581,868],0.10,0.0,0.004,0.6)
	for p: Vector2 in _v2([585.6,864.6,586,868.4]): kit.on("gleam").bolt(kit.point(p.x,p.y,-2.275),TURRET_VIEW.z,0.0066,0.010,8)
	# The pale apron over the shield: it leans back, with a third sheet beyond it towards
	# the gun and a second standing behind the tube.
	var tilt := Vector3(0.10,0.72,-0.69)
	var fold := kit.point(628,868,-2.20)
	kit.plate("cream",fold,tilt,[600,864,609,869.8,651,867.4,668,862,686,846,686,842,661.4,842,650,836.6,643,832.6,636,836,612,852],0.02,0.0,0.002,0.90)
	var beyond := kit.point(666,838,-1.98)
	kit.plate("straw",beyond,Vector3(0.05,0.55,-0.83),[654.4,841,655.2,833.8,659,832,670,830.6,675.6,836.4,690,836.4,690,850,656,850],0.02,0.0,0.002)
	kit.cut("black",kit.point(672,834,-2.02),[670.2,831.6,671.8,831.2,675.6,835.8,672.6,836.8],0.01,0.0,0.001)
	var rear := kit.point(600,840,-1.90)
	kit.plate("cream",rear,Vector3(0.05,0.55,-0.83),[567,831.8,606,831.2,612,832.4,586,851],0.02,0.0,0.002,0.80)
	# Pressed creases, the lit edges and a glint or two at their corners.
	kit.trail("panel",[639.4,833.8,643.4,837.4,646.4,841.6,651,845.4,653.8,848.4],tilt,tilt.dot(fold),0.45,0.0006,0.75)
	kit.trail("panel",[642.6,834.4,646.6,837.6,650,841.6,655,845.0],tilt,tilt.dot(fold),0.32,0.0006,0.6)
	kit.wire("panel",kit.point(592,842,-1.915),[586.4,836.4,589.4,840.2,593.4,843.4,596.4,847.4],0.36,0.0,0.7)
	kit.wire("gleam",kit.point(628,868,-2.206),[600.6,864.8,609.2,869.4,630,868.4,650.6,867],0.7,0.0,0.9)
	kit.wire("gleam",kit.point(600,840,-1.91),[568,832.0,590,831.6,608,831.4],0.5,0.0,0.7)
	kit.on("bone").bolt(kit.point(583.6,833.0,-1.93),TURRET_VIEW.z,0.0070,0.005,8)
	kit.on("bone").bolt(kit.point(601.4,865.0,-2.215),TURRET_VIEW.z,0.0066,0.005,8)
	# The tube: dark at the muzzle, greyer at its clamps, its throat red with firelight.
	var from := kit.point(598,856,-1.700)
	var to := kit.depth(650.4,807.4,TURRET_VIEW.z.dot(from)+0.205)
	var along := (to-from).normalized()
	var across := along.cross(Vector3.UP).normalized()
	var frame := Transform3D(Basis(across,along.cross(across).normalized(),along),from)
	var reach := from.distance_to(to)
	var tube := kit.on("tube")
	tube.shade = func(p: Vector3, _n: Vector3) -> float: return lerpf(0.20,1.0,smoothstep(824.0,840.0,kit.print_at(p).y))
	tube.lathe([Vector2(0.066,-0.07),Vector2(0.066,0.066),Vector2(0.060,0.074),Vector2(0.0585,0.124),Vector2(0.063,0.131),Vector2(0.063,0.152),Vector2(0.0575,0.159),
		Vector2(0.0555,0.226),Vector2(0.061,0.233),Vector2(0.061,0.250),Vector2(0.0535,0.259),Vector2(0.0525,reach-0.012),Vector2(0.0535,reach-0.004),
		Vector2(0.0525,reach),Vector2(0.0500,reach),Vector2(0.0490,reach-0.006)],frame,36,0.0)
	var throat := kit.on("throat")
	throat.shade = func(p: Vector3, _n: Vector3) -> float:
		var at := kit.print_at(p)
		return lerpf(0.16,1.0,smoothstep(-5.0,8.0,0.86*(at.x-650.4)+0.50*(at.y-807.4)))
	throat.lathe([Vector2(0.0490,reach-0.005),Vector2(0.0484,reach-0.075)],frame,28,0.0)
	throat.shade = Callable()
	var bore := kit.on("black")
	bore.sky = 0.1
	bore.lathe([Vector2(0.0486,reach-0.070),Vector2(0.0484,reach-0.18),Vector2(0.0,reach-0.18)],frame,24,0.0)
	# A black gap behind each clamp and a lit lip in front of it.
	for ring: Vector2 in [Vector2(0.0606,0.077),Vector2(0.0580,0.162),Vector2(0.0542,0.262)]:
		bore.lathe([Vector2(ring.x-0.001,ring.y-0.004),Vector2(ring.x+0.0012,ring.y),Vector2(ring.x-0.001,ring.y+0.004)],frame,30,0.0)
	var lip := kit.on("worn")
	lip.shade = func(p: Vector3, n: Vector3) -> float: return 0.62*smoothstep(0.30,0.90,n.dot(TURRET_VIEW*Vector3(-0.70,0.70,0.10)))*smoothstep(824.0,836.0,kit.print_at(p).y)
	for ring: Vector2 in [Vector2(0.0657,0.066),Vector2(0.0627,0.152),Vector2(0.0607,0.250)]:
		lip.lathe([Vector2(ring.x,ring.y-0.003),Vector2(ring.x+0.0010,ring.y),Vector2(ring.x-0.001,ring.y+0.002)],frame,30,0.0)
	lip.shade = Callable()
	kit.on("bone").bolt(kit.point(611.0,832.2,-1.99),TURRET_VIEW.z,0.0066,0.005,8)
	# Its sight: a black glass in a round collar, with a small clip above.
	var sight := Transform3D(TURRET_VIEW,kit.point(626.0,826.6,-1.965))
	tube.lathe([Vector2(0.041,-0.10),Vector2(0.041,-0.006),Vector2(0.0385,0.002),Vector2(0.0325,0.005),Vector2(0.0305,0.003),Vector2(0.0295,-0.004)],sight,28,0.0)
	bore.lathe([Vector2(0.0297,-0.002),Vector2(0.0,-0.006)],sight,22,0.0)
	kit.wire("worn",kit.depth(626,826.6,TURRET_VIEW.z.dot(sight.origin)+0.006),[632.6,827.6,631.8,830.2,629.6,832.4,626.6,833.2,623.4,832.6,621,830.8],0.52,0.0,0.42)
	kit.cut("steel",kit.depth(624.4,821.6,TURRET_VIEW.z.dot(sight.origin)+0.010),[622.8,823.4,623,820.8,625,819.8,626.2,821.2,625.4,823.6],0.01,0.0,0.001,1.0)
	tube.shade = Callable()
	kit.cut("black",kit.point(642,829,-1.90),[640.6,826.6,642.6,826.2,642.8,829.2,644.4,831.8,642,833,640,830.6],0.03,0.0,0.002)
	# A stubby second tube on the apron, open wide, and the handle bent round its foot.
	var seat := kit.cast(622.6,860.0,tilt,tilt.dot(fold))
	var mouth := kit.depth(629.8,850.4,TURRET_VIEW.z.dot(seat)+0.052)
	var lead := (mouth-seat).normalized()
	var stub := Transform3D(Basis(lead.cross(Vector3.UP).normalized(),lead.cross(lead.cross(Vector3.UP).normalized()),lead),seat)
	var long := seat.distance_to(mouth)
	tube.sky = 0.62
	tube.lathe([Vector2(0.0385,-0.03),Vector2(0.0375,long-0.006),Vector2(0.0360,long),Vector2(0.0318,long),Vector2(0.0310,long-0.005)],stub,28,0.0)
	tube.sky = 1.0
	bore.lathe([Vector2(0.0312,long-0.004),Vector2(0.0310,long-0.05),Vector2(0.0,long-0.05)],stub,22,0.0)
	kit.wire("lid",kit.depth(625,849,TURRET_VIEW.z.dot(seat)+0.062),[621.6,852.0,623.2,849.4,625.8,847.4,628.6,846.6],0.85,0.0,0.62)
	bore.sky = 1.0
	kit.wire("black",kit.depth(630,862,TURRET_VIEW.z.dot(seat)+0.060),[620.6,861.8,624.6,863.8,629.6,864.6,633.8,863.8,637.2,861.6],0.80,0.0)

# Rear box, stowage rack and rails. The box carries the three painted marks.
static func _bustle(kit: Kit) -> void:
	const BOX := 1.800
	var at := Vector3(BOX,0.5,0.9)
	var box := kit.on("bustle")
	box.shade = func(p: Vector3, _n: Vector3) -> float: return lerpf(0.62,1.0,smoothstep(0.22,0.80,p.y))*lerpf(0.72,1.0,smoothstep(0.2,1.1,p.z))
	kit.plate("bustle",at,FLANK,[84,903.6,108,896.4,108.6,995,89,997],0.45,0.0,0.004)
	kit.plate("bustle",at,FLANK,[108.8,896.2,140,888,164.6,882.6,170.6,993.4,109.6,995],0.45,0.004,0.004)
	box.shade = Callable()
	# Its lid catches a cold line of sky, the corners are angle iron.
	kit.plate("shade",Vector3(BOX+0.012,0.8,0.9),FLANK,[80,908.6,86.4,901,112,893.6,140,885.6,163,880.8,205,877.4,232,872.4,232,877,205,882.4,164,886.4,140,891.6,112,899.4,88,906.6],0.5,0.0,0.003)
	kit.trail("ring",[84,903,112,893.8,140,885.8,163,881,205,877.6,226,873.8],FLANK,BOX+0.014,0.5,0.002,0.9)
	kit.plate("black",Vector3(BOX+0.016,0.5,0.9),FLANK,[79.4,908.6,87,902,92.4,999.4,85,999],0.10,0.0,0.004)
	kit.plate("shade",Vector3(BOX+0.012,0.5,0.9),FLANK,[164,902.6,177,903.4,179.6,952,174,993.6,170,993.6],0.05,0.0,0.003)
	kit.plate("black",Vector3(BOX-0.030,0.5,0.9),FLANK,[164,884,215,877,222,985,172,996],0.40,0.0,0.004)
	kit.plate("shade",Vector3(BOX-0.018,0.5,0.9),FLANK,[181,887,197,884.6,201,988,184,991.6],0.05,0.0,0.004,0.8)
	kit.cut("gleam",Vector3(BOX+0.020,0.46,0.21),[173.4,954.6,180.4,957.4,179.8,960,172.8,957.6],0.004,0.0,0.001)
	# Square, circle, triangle.
	var paint := Vector3(BOX+0.0052,0.6,1.1)
	kit.plate("mark",paint,FLANK,[96.6,927.8,99,924.6,104.6,924.2,106.8,927,107,938.4,103.6,937.8,100.6,939.6,97.2,938],0.004,0.0,0.001)
	var disc := []
	for i in 26: disc.append_array([116.2+5.8*cos(TAU*i/26.0),929.4+6.6*sin(TAU*i/26.0)])
	kit.plate("mark",paint,FLANK,disc,0.004,0.0,0.001)
	kit.plate("mark",paint,FLANK,[130.2,920.6,137.4,933.6,125,935],0.004,0.0,0.001)
	# Pale bins and rolled kit fill the open rack behind its post.
	var bin := kit.on("bin")
	bin.shade = func(p: Vector3, _n: Vector3) -> float: return lerpf(0.66,1.0,smoothstep(0.26,0.72,p.y))
	kit.plate("bin",Vector3(1.735,0.5,2.2),FLANK,[41,923,60,918,80.4,914,85.6,993.6,46,994.6],0.30,0.0,0.012)
	kit.plate("bin",Vector3(1.720,0.5,3.0),FLANK,[21,929,37,925,43,994.6,-14,996,-14,944],0.30,0.0,0.012)
	bin.shade = Callable()
	kit.plate("black",Vector3(1.60,0.5,2.6),FLANK,[-20,944,40,922,88,908,90,1002,-20,1004],0.05,0.0,0.003,0.4)
	kit.plate("black",Vector3(1.892,0.5,2.3),FLANK,[33.4,913,41,911.6,44.6,952,48.6,993.6,41,994.4,36.8,950],0.03,0.0,0.003)
	# The flat drum of the aerial's mount stands on the post.
	kit.on("case").lathe([Vector2(0.076,-0.030),Vector2(0.082,-0.024),Vector2(0.082,0.008),Vector2(0.074,0.016),Vector2(0.030,0.020),Vector2(0.022,0.044),Vector2(0.0,0.050)],
		Transform3D(Basis(Vector3.RIGHT,Vector3.FORWARD,Vector3.UP),kit.cast(40,919,FLANK,1.80)),28,0.012)
	# Three rails, bent in to the armour at the front; the fire runs along their tops.
	var rail := Vector3(1.930,0.6,1.4)
	for line in [
		[1.55,[-24,948,0,937.6,17,931.6,35,924.4,58,917.8,80,911.6,108,905.6,140,898.2,164,892.4,190,888.4,212,885.4,222,884.2,227,880.4]],
		[1.65,[-24,973,0,967.6,20,964.4,35,961.4,58,957.2,80,953.2,120,947.4,165,939.8,190,934.4,212,929.8,240,928,277,924.4]],
		[1.60,[-24,998,0,997.2,40,996.6,85,996,130,993.6,165,992.8,174,992.4,190,987.4,210,981.8,228,978.6,243,977]]]:
		var path := []
		var lit := []
		for i in range(0,line[1].size(),2):
			var x: float = line[1][i]
			var y: float = line[1][i+1]
			var bend := smoothstep(205.0,270.0,x)
			# Beyond the box the rails turn in and end on the sloping side.
			path.append(kit.cast(x,y,FLANK,1.930).lerp(kit.cast(x,y,SIDE,1.8456+0.055),bend))
			lit.append(kit.cast(x,y-line[0]*0.62,FLANK,1.942).lerp(kit.cast(x,y-line[0]*0.62,SIDE,1.8456+0.066),bend))
		var k := kit.print_at(rail).z
		kit.on("black").tube(path,line[0]/k,8)
		# The light runs along the top in broken lengths and gives out towards the front.
		var bright := kit.on("gilt")
		bright.shade = func(p: Vector3, _n: Vector3) -> float:
			var x := kit.print_at(p).x
			return lerpf(1.0,0.10,smoothstep(170.0,262.0,x))*(0.34+0.66*smoothstep(-0.5,0.5,sin(0.171*x+line[0]*40.0)+0.7*sin(0.063*x+line[0]*9.0)))
		var fine := []
		for i in lit.size()-1:
			for j in 6: fine.append(lit[i].lerp(lit[i+1],j/6.0))
		fine.append(lit[-1])
		bright.tube(fine,0.50/k,5)
		bright.shade = Callable()
	kit.cut("black",kit.cast(279,925,SIDE,1.90),[275.6,923.6,281.4,921.8,282.8,923.2,281.2,925.8,276.2,927],0.02,0.006,0.002)
	kit.cut("black",kit.cast(245,977,SIDE,1.90),[241,976.4,246.8,975.2,248,976.8,243.6,979,241,978.8],0.02,0.006,0.002)
	# Sloping lower lip, pale with dust where the fire reaches it, dark under the box.
	var lip := kit.on("sheet")
	lip.shade = func(p: Vector3, _n: Vector3) -> float:
		var x := kit.print_at(p).x
		var under := smoothstep(70.0,112.0,x)*(1.0-smoothstep(226.0,250.0,x))
		return lerpf(0.36,0.90,smoothstep(1.05,2.05,p.z))*(1.0-under*(0.72 if p.x < 1.90 else 0.22))
	lip.sheet([[Vector3(1.86,0.281,4.55),Vector3(1.88,0.262,4.55),Vector3(1.955,0.148,4.55),Vector3(1.945,0.13,4.55),Vector3(1.75,0.12,4.55)],
		[Vector3(1.86,0.271,3.292),Vector3(1.88,0.252,3.292),Vector3(1.955,0.117,3.077),Vector3(1.945,0.10,3.077),Vector3(1.75,0.09,3.077)],
		[Vector3(1.86,0.249,2.464),Vector3(1.88,0.230,2.464),Vector3(1.955,0.066,2.069),Vector3(1.945,0.05,2.069),Vector3(1.75,0.04,2.069)],
		[Vector3(1.86,0.268,1.597),Vector3(1.88,0.249,1.597),Vector3(1.955,0.025,1.150),Vector3(1.945,0.008,1.150),Vector3(1.75,0.00,1.150)],
		[Vector3(1.86,0.251,0.805),Vector3(1.88,0.232,0.805),Vector3(1.955,0.011,-0.012),Vector3(1.945,-0.006,-0.012),Vector3(1.75,-0.01,-0.012)],
		[Vector3(1.86,0.218,-0.36),Vector3(1.88,0.199,-0.36),Vector3(1.960,0.036,-0.480),Vector3(1.950,0.019,-0.480),Vector3(1.75,0.00,-0.480)]],
		Vector3(1.0,0.7,0),[1,2])
	lip.shade = Callable()
	# Clods of dried earth cling along it.
	var rng := RandomNumberGenerator.new()
	rng.seed = 808
	for spot: Vector3 in [Vector3(35,1018.6,3.2),Vector3(73,1026.4,3.6),Vector3(97,1028.4,3.0),Vector3(114.6,1025.6,4.6),Vector3(157,1023.4,4.6),Vector3(196.6,1016.6,5.2),Vector3(136,1027,2.2),Vector3(178,1021,2.4)]:
		for j in 9:
			var clod := kit.on("mud" if j%4==0 else "soil")
			var r := spot.z*rng.randf_range(0.22,0.62)/186.0
			clod.sky = rng.randf_range(0.25,0.85)
			clod.crumb(kit.cast(spot.x+rng.randfn(0.0,0.50)*spot.z,spot.y+rng.randfn(0.0,0.42)*spot.z,FLANK,1.972+0.012*rng.randf()),Vector3(r,r*rng.randf_range(0.7,1.5),r),rng)
	kit.on("mud").sky = 1.0
	kit.on("soil").sky = 1.0
	# Aerial behind the rack.
	kit.wire("black",Vector3(1.20,1.0,4.44),[38,914,36.6,884,35.6,853],0.65,0.0)

# ---- Roof --------------------------------------------------------------------------------

# The weapon station: a ring of blocks round the commander, near-black at the front.
static func _station(kit: Kit) -> void:
	var at := kit.point(400,845,-0.42)
	var front := STATION.z
	# Shadow behind and below the blocks, so no sky leaks between them and the roof.
	kit.cut("black",kit.depth(364,814,-0.16),[355,797,374,796,376,830,340,832,344,818],0.02,0.0,0.004,0.3)
	kit.cut("black",kit.point(400,860,-0.20),[284,846,322,838,366,828,466,826,468,862,484,866,484,896,284,900],0.10,0.0,0.004,0.3)
	kit.plate("case",at,front,[363.5,818.4,400,816.6,430.5,816.6,431.6,862,427,865.8,390,870.4,366,872.4,363.8,868],0.30,0.0,0.006)
	kit.plate("inset",at,front,[376,828.4,430,821.8,430.4,857,404,859.8,377,862.4],0.02,0.0042,0.002)
	kit.wire("steel",kit.point(400,845,-0.436),[375.6,862.6,404,860.2,430.4,857.4],0.5,0.0,0.9)
	kit.wire("steel",kit.point(400,845,-0.436),[364.6,819,400,817.2,430.4,817.2],0.5,0.0,0.9)
	# The second box: a lid with its ledge, a slot, a handle and brass at the corner.
	kit.plate("case",at,front,[431.6,821,445,819.4,464,819,467,821.6,467.4,858,462,861.8,431.8,865.2],0.28,0.012,0.006)
	kit.plate("case",at,front,[431.6,820.4,464.6,818.4,467.8,821,468,826,431.6,829.4],0.02,0.024,0.004)
	kit.wire("steel",kit.point(450,842,-0.450),[431.6,843.2,446,842.4,462,841],0.55,0.0,0.9)
	kit.plate("inset",at,front,[436.4,832,443.4,831.4,443.6,843.2,436.6,843.6],0.0,0.016,0.001)
	kit.wire("steel",kit.point(450,842,-0.456),[441,833.6,441,841.8],0.7,0.0)
	kit.cut("black",kit.point(470,836,-0.42),[466,824,470,826,470.6,834,469,840,466.6,841],0.06,0.0,0.003)
	for p: Vector2 in _v2([468.4,835.6,468.8,852.6,456,854.4,411,854.4]): kit.on("gleam").bolt(kit.point(p.x,p.y,-0.470),TURRET_VIEW.z,0.0052,0.006,8)
	# Painted blocks to the left turn away round the ring.
	kit.plate("panel",kit.point(352,846,-0.40),STATION*Vector3(-0.41,0,0.91),[339.8,826.4,363.4,824.6,364.4,866,341.2,868.4],0.26,0.0,0.006,0.86)
	kit.plate("panel",kit.point(329,846,-0.33),STATION*Vector3(-0.50,0,0.86),[320.6,832.4,335.4,829.6,336,858,322.2,861],0.22,0.0,0.006,0.78)
	kit.cut("black",kit.point(338,846,-0.37),[335.2,827.6,340,826.8,341.4,868.4,337,869],0.10,-0.02,0.003,0.6)
	kit.plate("block",kit.point(300,850,-0.24),STATION*Vector3(-0.66,0,0.75),[286.8,838.4,300,835.6,318.4,832.4,319,861,300,867,288,863.6],0.22,0.0,0.006,1.0)
	kit.plate("panel",kit.point(283,842,-0.18),STATION*Vector3(-0.82,0,0.57),[274,841,280,837.8,288,836.8,288.4,850,281,849],0.12,0.0,0.004,0.80)
	kit.pad("black",kit.point(270,850,-0.10),[258,840,268,836,283,838,286,850,285,863,270,868,258,866],Vector2(271,851),12.0,[],0.6,0.0,2.4,0.8)
	kit.cut("shade",kit.point(326,866,-0.40),[317.6,861.8,333,860,334.4,872,319,874.4],0.08,0.0,0.004)
	kit.on("gleam").bolt(kit.point(331.6,861.4,-0.43),TURRET_VIEW.z,0.0052,0.006,7)
	# A coil of cable hung on the blocks, and the worn rim over all of them.
	var hook := kit.point(292,860,-0.34)
	kit.cut("black",hook,[286.4,851,291,849.6,296,851.6,298.8,857,299,864,296.6,868.8,292,870.4,287.6,868.4,285.8,860],0.02,0.004,0.002,0.4)
	kit.wire("wall",hook,[287.8,853.8,291.2,852.0,294.8,853.4,297.2,857.6,297.8,862.8,296.2,867.0,292.8,868.8,289.4,867.2],1.15,0.012,0.95)
	kit.wire("wall",hook,[289.8,856.6,292.6,857.4,294.6,860.4,294.6,863.6,292.6,865.6],0.80,0.012,0.7)
	var rim := kit.point(320,829,-0.36)
	kit.wire("steel",rim,[268,841.4,283,837.4,300,833.6,320,827.8,336,824,349,820.8,364,819.4],1.5,0.0)
	kit.wire("gleam",rim,[284,836.4,300,832.2,312,828.9],0.62,0.010,0.80)
	kit.wire("gleam",rim,[310,829.4,320,826.8,330,824.4,340,821.6,348.6,819.6],0.95,0.010,1.0)
	kit.on("bone").bolt(kit.point(334.6,823.6,-0.385),TURRET_VIEW.z,0.0062,0.005,8)
	# Folded canvas and rope on the roof edge, half under the blocks.
	kit.pad("cream",kit.depth(250,870,1.396),[227.6,875.6,230.4,870.4,240,866.4,254,863.8,257.6,866,258.6,870,256.6,878,245,877.4,232,876.6],Vector2(246,871),4.0,[[232,874.6,256,868,1.5,1.3],[233,876,255,873,1.0,1.1]],0.8,0.0,2.2,0.86)
	kit.pad("cream",kit.point(268,866,-0.10),[250,864.4,262,863,286,859.6,288,861.6,287.6,865.4,276,868.6,262,870.4,252,871],Vector2(268,865.4),5.0,[[252,868.6,284,862.4,1.7,1.4]],0.8,0.03,2.2,0.92)
	kit.cut("shade",kit.point(266,866,0.02),[256,867.4,268,864.6,278,863,276,865.2,266,867.6,257,869.4],0.0,0.0,0.001,0.7)
	var ledger := kit.depth(300,872,1.36)
	kit.wire("steel",ledger,[262,874.8,285,874.2,288,871.6,294,871.2,299,874,306,873.2,321.4,871.4,324,875,336,875],1.3,0.0,0.8)
	kit.wire("gleam",ledger,[262,873.8,272,873.4,284.6,873.0],0.75,0.008,0.7)
	kit.wire("gleam",ledger,[287.4,870.6,293.4,870.3,298.6,873.0,306,872.2,313,871.2,321.4,870.4],0.85,0.008,0.8)
	kit.wire("panel",ledger,[322,870.6,325,873.8,331,874.4],0.7,0.008,0.9)
	kit.cut("black",kit.point(300,872,-0.40),[249,876,262,869,300,866,346,868,346,900,249,902],0.04,0.0,0.003,0.5)
	# Wrapped post at the back corner.
	var post := kit.on("canvas")
	var foot := kit.point(205.4,882,0.56)
	var head := kit.point(203.4,798,0.54)
	post.sky = 0.62
	post.tube([foot,foot.lerp(head,0.18),foot.lerp(head,0.36),foot.lerp(head,0.55),foot.lerp(head,0.74),foot.lerp(head,0.92),head],[0.046,0.044,0.046,0.044,0.047,0.045,0.040],12)
	for t in [0.12,0.30,0.48,0.66,0.84]: post.tube([foot.lerp(head,t-0.014),foot.lerp(head,t),foot.lerp(head,t+0.014)],[0.045,0.051,0.045],12)
	post.sky = 1.0

# The hatch lid stands open behind him: a shallow blackened drum, its rolled rim
# catching the sky, with a latch on top and a bent hinge below.
static func _lid(kit: Kit) -> void:
	var out := Vector3(0.545,0.06,0.838).normalized()
	var right := Vector3.UP.cross(out).normalized()
	var seat := Transform3D(kit.view*Basis(right,out.cross(right),out),kit.depth(262,799.6,-0.120))
	kit.on("pack").lathe([Vector2(0,-0.180),Vector2(0.190,-0.178),Vector2(0.222,-0.166),Vector2(0.236,-0.146),Vector2(0.2385,-0.120),Vector2(0.2385,-0.036)],seat,56,0.0)
	kit.on("case").lathe([Vector2(0.2385,-0.036),Vector2(0.2435,-0.032),Vector2(0.2455,-0.022),Vector2(0.2455,-0.012),Vector2(0.2425,0.000),Vector2(0.2360,0.005),Vector2(0.2240,0.004),Vector2(0.2160,-0.002),Vector2(0.2120,-0.016)],seat,56,0.0)
	kit.on("pack").lathe([Vector2(0.2120,-0.016),Vector2(0.2020,-0.024),Vector2(0.1500,-0.026),Vector2(0.1460,-0.022),Vector2(0.1380,-0.022),Vector2(0.1340,-0.027),Vector2(0.0,-0.030)],seat,56,0.0)
	kit.on("case").lathe([Vector2(0.2400,-0.092),Vector2(0.2440,-0.088),Vector2(0.2440,-0.078),Vector2(0.2400,-0.074)],seat,56,0.0)
	# Behind it the torn edge of its padding, right down to the hinge.
	kit.cut("pack",kit.depth(236,806,-0.215),[211.4,781,212.4,776.6,215,772,217.6,769.6,222,768,230,764.6,236,763,240,761,250,759,266,757.8,270,800,262,840,250,844,240,847,236,847.6,230.6,841.6,228,843,220.6,840.4,220.6,836,213,829,208.8,824,207.4,812,208,800,209,796,211.8,796],0.03,0.0,0.003,0.55)
	# Overlapping plates round its shoulder, pale where the sky catches them.
	var rib := kit.on("block")
	rib.shade = func(p: Vector3, _n: Vector3) -> float: return lerpf(1.0,0.34,smoothstep(768.0,786.0,kit.print_at(p).y))
	kit.cut("block",kit.depth(218,774,0.030),[213,779.4,215.8,773,219,770,225,767.4,222.4,773,219,779.4,216,783],0.02,0.0,0.004)
	kit.cut("block",kit.depth(225,775,0.036),[220.6,784.6,221.4,777,225.4,769.6,231.6,765.6,235,764.8,230.6,770.4,226.8,777.4,224,785],0.02,0.0,0.004)
	kit.cut("block",kit.depth(234,772,0.042),[227.4,785,228.6,777,232.6,769.4,238.2,764.2,243.8,763.4,239.4,768.8,235.2,775.4,232.4,783],0.02,0.0,0.004)
	rib.shade = Callable()
	kit.wire("worn",kit.depth(248,764,0.050),[266,758.6,256,761.4,247,764.4,242.6,766.4,238.6,771.4,234.8,778,232.2,784.6],0.80,0.0,0.86)
	kit.cut("machine",kit.depth(255.6,756,-0.17),[250.6,753.8,255,754.8,259.8,753.6,258.8,757,256.8,760,252.8,760],0.05,0.0,0.003)
	# Studs, scratches and a copper pull.
	for q: Array in [["bone",231.0,782.4,0.0072],["gleam",227.8,792.2,0.0066],["steel",212.6,801.0,0.0075],["brass",224.4,817.4,0.0050],["brass",224.0,825.2,0.0046],["brass",256.6,814.6,0.0046]]:
		kit.on(q[0]).bolt(kit.depth(q[1],q[2],0.060),TURRET_VIEW.z,q[3],0.005,8)
	kit.wire("copper",kit.depth(237,803,0.060),[235.0,801.8,237.0,802.8,238.8,804.6],0.85,0.0,1.4)
	kit.wire("worn",kit.depth(229,811,0.060),[227.8,806.8,229.6,811.4,231.4,815.6],0.55,0.0,0.62)
	kit.wire("steel",kit.depth(225,812,0.060),[223.6,806.4,225.6,812.6,227.8,818.6],0.50,0.0,0.9)
	# The brown post that carries it, red sky to its left.
	kit.cut("wall",kit.point(252,844,0.38),[238.6,843.4,250,840.8,261.8,838.8,261,843.2,240.4,846.8],0.05,0.0,0.003,0.72)
	kit.cut("wall",kit.point(252,856,0.40),[245.4,846.6,261,843.4,262,870,246.6,872],0.05,0.0,0.003,0.46)
	kit.cut("shade",kit.point(280,850,0.42),[259,832,300,828,302,874,260,876],0.20,0.0,0.006,0.6)

# The heavy gun stands muzzle up. Daylight shows through the gap beside its belt, and
# its stock reaches back to the grips in the commander's gloves.
static func _heavy_gun(kit: Kit) -> void:
	var at := kit.point(408,750,-0.433)
	kit.cut("machine",at,[386,714,430,711,424,776,415,812,390,812,379,776,381,746],0.055,-0.010,0.006,0.7)
	kit.cut("machine",at,[386.6,716.9,384.4,729.7,381,746.4,378.8,759.7,377.5,772,380,790,388.3,800.8,392,800,395.5,785,398,765,401,738,403.5,716,396,712],0.05,0.052,0.006)
	kit.cut("machine",at,[403,712,401,738,398.5,765,395,790,392,803,388.3,808,381,817,407.2,818,410.5,804.2,418.3,798.6,424.9,793.1,428.8,786.4,430,773,423.8,770.8,415,772.5,418.3,758.6,421.6,740.9,423.8,730.8,428,713],0.09,0.030,0.007)
	# A cover plate, a feed tray and two rails, a shade lighter than the black.
	for part in [[383.8,743,388.4,721,391.6,720.6,387,744],[380.8,787,382.6,760,386,759.6,384.6,789],[408.6,766,414.4,727,419.4,727,414,767],[404,798,407.6,776,412.6,776,408.6,800],[413,792,423,785,424.6,776,415,777]]:
		var right: bool = part[0]>400
		kit.cut("case",at,part,-0.028 if right else -0.050,0.037 if right else 0.059,0.003)
	# The jacket runs up into a hooked shroud with one slot of daylight in it.
	kit.cloth("machine",at,[404,722,407,704,409.6,696.4,412.4,689.4,415,684.4,418,677.6,421.4,671.8],[427,722,430,706,432.4,696.4,434.6,690,436.2,683,431.4,680.6,430,676],0.9,[],0.0,-0.022)
	kit.cut("machine",at,[415,684.4,418,677.4,421,672,423.4,669.4,428.2,668.2,429,665,430,662.6,432,662.3,434.4,663.7,437,662.3,435.6,665.6,434.4,668.8,433,672,435.2,673,433.6,674.8,432,676.4,430.8,680.2,436.4,680.2,436,686,430,692,418,692],0.03,0.030,0.003)
	kit.cut("daylight",at,[428.2,672.8,427.9,674.6,426.6,677.4,425.2,677.9,424.8,676.6,426.2,673.4,427.2,672.4],-0.030,0.0325,0.0003)
	kit.cut("bone",at,[429.8,661.8,430.2,660.8,431.4,660.6,432.2,661.4,431.8,662.8,430.2,663.0],0.01,0.012,0.0005,0.85)
	kit.cut("lid",at,[416.8,685.2,416.2,687.6,413.6,691.6,412.6,691.4,414.4,687.2],-0.030,0.036,0.0004,0.40)
	kit.trail("steel",[409.6,697,412.8,689,416.2,682,420.4,673.6,423.4,669.6],TURRET_VIEW.z,TURRET_VIEW.z.dot(at)+0.028,0.42,0.0,0.9)
	# Top cover with its catch, the charging loop and its strap.
	kit.cut("machine",at,[382.7,707.4,384.9,703,388.8,701.9,389.6,699.4,396,699.4,396,703,401.4,702.4,401.6,699.4,409.4,699,408,712,403,718,387,718,385.5,714,380.5,716.5,378.5,710],0.05,0.066,0.004)
	kit.cut("bone",at,[395.6,705.4,401.4,705.2,401,707,399,708.8,396,707.6],-0.060,0.0672,0.0004)
	kit.cut("panel",at,[397.6,714.6,404.4,716.2,408.6,718.4,408,720.2,402,718.6,397.4,716.6],-0.060,0.0676,0.0004,0.9)
	kit.cut("ring",at,[401.8,702,402.2,699.9,409.2,699.5,408.6,701,404.6,701.8],-0.060,0.0672,0.0004,0.9)
	kit.on("lid").bolt(kit.depth(409.2,719.4,TURRET_VIEW.z.dot(at)+0.068),TURRET_VIEW.z,0.0050,0.004,8)
	var loop := []
	for i in 15: loop.append_array([378.8+3.5*cos(TAU*i/14.0),712.6+4.0*sin(TAU*i/14.0)])
	kit.wire("machine",at,loop,0.9,0.050)
	kit.wire("machine",at,[379.8,716.4,381,722,382.6,727.6,385,726.4],1.0,0.050)
	# Daylight down the belt, and a dull glint or two from the links beyond it.
	for run in [[398.4,738,394.9,754.4],[394.2,760.8,390.7,781],[389.4,785.4,388.1,791.8]]:
		var a := Vector2(run[0],run[1])
		var b := Vector2(run[2],run[3])
		var side := (b-a).orthogonal().normalized()*1.0
		kit.cut("slit",at,[a.x+side.x,a.y+side.y,b.x+side.x,b.y+side.y,b.x-side.x,b.y-side.y,a.x-side.x,a.y-side.y],-0.050,0.0535,0.0006)
	for run in [[406.4,746.4,405.2,752.6],[403.8,767.4,402.6,774.8]]: kit.wire("brass",at,run,0.7,0.033)
	# The stock runs back from the receiver to a bar across his chest.
	var back := kit.view*Vector3(-0.57,0.05,0.82)
	var stock := kit.depth(346,788,0.34)
	kit.plate("machine",stock,back,[388,771,376,772.6,367,771.4,362,773,357.6,771.6,352,773,344,778,335,783.4,328,787.2,318,786.8,310,787.2,301,788.4,290.6,789.4,290.8,791.6,300,793.2,310,794.2,316,801,324,806.6,331,808.4,337,806.6,346,800.6,352,796.4,362,795.6,372,795,390,798],0.050,0.0,0.006)
	kit.plate("case",stock,back,[330,789.6,345,781.4,355,776.6,384,775.4,384,778.6,356,780,346,785.2,332,792.8],0.0,0.012,0.003)
	kit.plate("case",stock,back,[329,802.6,338,799.4,352,791.6,385,790.4,385,793,353,794.2,340,802.6,331,806],0.0,0.010,0.003)
	kit.cut("machine",kit.depth(348,814,0.300),[327,811,336,808.8,360,808.8,362.4,812,362.4,824,326,824],0.06,0.0,0.004)
	for post in [[303.6,785,308.6,808,0.245],[357.4,770,363.8,795,0.440]]:
		kit.on("machine").tube([kit.depth(post[0],post[1],post[4]),kit.depth(post[2],post[3],post[4])],0.0135,10)

# The sight head: a dark box seen on its corner under a pale lid, with one lit pane.
static func _sight(kit: Kit) -> void:
	var at := kit.point(446,732,-0.779)
	kit.cut("black",at,[430,713,438,718,469,718,464.4,745.6,450,747,434.4,746.4,422.6,741],0.16,-0.004,0.003,0.5)
	kit.plate("case",kit.point(431,731,-0.775),STATION*Vector3(-0.60,0.05,0.80),[428.8,712.4,438.6,717.2,433.8,746.6,422,741.2],0.003,0.0,0.0006,0.95)
	kit.plate("inset",kit.point(460,732,-0.760),STATION*Vector3(0.45,0.05,0.89),[454.6,719,469.8,718,464.4,745.8,451.2,747.2],0.003,0.0,0.0006)
	kit.cut("parch",at,[428.6,712.8,429.2,710.4,437,710.2,452,711.9,465,715.2,470.2,717.8,462,719.2,448,719.2,437,716.4],0.12,0.010,0.0015)
	kit.cut("pane",at,[439.2,718,453.8,719.8,449.9,747.2,434.2,746.6],0.0,0.004,0.001)
	kit.cut("block",at,[437.0,734.2,450.8,736.8,449.4,745.0,435.0,743.6],0.0,0.0046,0.0004,1.3)
	kit.cut("bone",at,[437.4,731.4,444,733.2,451.2,734.6,450.9,736.4,443.6,735.2,437.0,733.2],0.0,0.0050,0.0004,0.86)
	kit.cut("mark",at,[435.2,741.8,441,742.6,448.6,744.2,447.4,746.2,441,746.0,434.8,745.4],0.0,0.0050,0.0004,1.5)
	kit.cut("glaze",at,[434.5,745.8,441,746.6,446.6,746.4,448.4,744.6,449.3,741.0,450.9,741.2,450.0,746.4,447.4,749.4,441,749.8,434.2,749.2],0.0,0.0054,0.0004,0.92)
	kit.wire("glaze",at,[450.1,741.4,451.7,731,453.4,720.4],0.55,0.0050,0.62)
	kit.cut("black",at,[454.0,719.8,455.2,719.8,451.6,747,450.6,747],0.0,0.0056,0.0004)
	# A corner of light cloth and its strap below the box, with nothing but dark behind.
	kit.cut("black",kit.point(428,758,-0.56),[424,742,434.6,744.6,434.4,752,430,762,427.6,771.6,417,771.6,419,757],0.02,0.0,0.004,0.4)
	kit.pad("canvas",kit.point(426,757,-0.62),[421.8,741,427,743.8,432,747.4,427.4,757,421.4,767.4,415.8,769,418.4,756],Vector2(424,756),2.6,[],0.3,0.0,2.4)
	kit.cut("gleam",kit.point(419,767,-0.655),[416.6,763.6,422.2,764.2,420.8,768.4,415.9,768.8],0.004,0.0,0.0006,0.72)
	kit.wire("black",kit.point(428,760,-0.66),[433.6,748.4,428.2,759.6,421.4,771.4],1.2,0.0)
	kit.wire("panel",kit.point(428,760,-0.668),[432.8,750.6,427.8,760.4,423,769.0,415.4,771.6],0.50,0.0,0.85)
	kit.wire("glaze",at,[435,714.8,442,717.4,450,719.0,459,719.4,468.6,718.2],0.42,0.0125,0.55)

# Behind the gun a third man turns away, a cloth hood drawn tight over his helmet and
# one pale sleeve stretched across the roof. He sways on his own from the waist.
const THIRD_HIP := Vector3(0.28,1.02,-0.16)
static func _third_man(hero: Node3D, root: Node3D) -> void:
	var man := Node3D.new()
	man.name = "ThirdMan"
	var kit := _turret_kit(hero)
	var at := kit.point(440,762,-0.227)
	# A heavy smock with a yoke, hanging from the shoulders in long folds under a sling.
	kit.pad("coat",at,[428,783,434,780.4,446,779.2,456,779.4,463,783,470,789,476,797,480,808,483,824,486,840,482,856,466,868,440,870,415,866,404,846,404,818,411,806,419,797,425,790],Vector2(444,824),19.0,
		[[430,795,455,793.4,1.1,1.3],[452,797,449.6,823,1.9,2.4],[462,789,474,825,2.2,2.4],[437,799,430.6,823,1.7,2.2],[421,804,427.4,823,1.6,2.0]],0.6,-0.02,3.4)
	kit.trail("shade",[461,785.4,468,795.6,475,809,481,826],TURRET_VIEW.z,TURRET_VIEW.z.dot(at)+0.098,0.62,0.0,0.7)
	kit.trail("canvas",[462.6,785.2,469.6,795.2,476.6,808.6,482.6,825.4],TURRET_VIEW.z,TURRET_VIEW.z.dot(at)+0.096,0.42)
	for sling in [[425.6,788.6,433,797.4,441,805.4,447.4,811.6],[428.4,787.4,435.6,796,443,803.6,449.6,809.2]]: kit.wire("canvas",at,sling,0.55,0.106)
	kit.wire("canvas",at,[447.6,810,447,815,448.6,820],0.8,0.106)
	# The hood: a cloth crown in broken folds, pulled in at the neck where it falls into shadow.
	kit.pad("shade",at,[429.6,773,442,772,456,773.4,458.6,778,452,781.4,440,782.4,430,781.4],Vector2(443,777.4),7.0,[],0.3,0.010,2.2,0.42)
	kit.pad("scrim",at,[432.4,749,438,746.8,446,746.6,451.4,748.6,455.4,754.8,459,762,460.2,768,458.4,773.4,455.4,777,448,778.6,437,778.8,429.6,776.6,426.4,771,427.4,764,430,756],Vector2(443,762.4),17.0,
		[[428.6,760,444,765.4,1.8,2.2],[444,765.4,452,751.6,1.8,2.0],[440.6,778,447,765.6,1.5,2.0],[455.4,755,457,771,1.4,1.8]],0.45,0.034,2.4)
	# The sleeve: down from the shoulder to a bent elbow, creased across, and a turned cuff
	# that runs away into a banded mitten.
	var arm := kit.on("sleeve")
	arm.shade = func(p: Vector3, _n: Vector3) -> float:
		var c := kit.print_at(p)
		return lerpf(1.0,0.40,smoothstep(-9.0,11.0,0.50*(c.x-484.0)+0.86*(c.y-812.0)))
	kit.cloth("sleeve",at,[464,783.6,474,791.4,480,796.0,486,800.0,492,804.2,495.6,808.2,497.8,811.6],[469,801,473,806.4,478,814.8,483,823.2,488,827.0,493,826.4,497.4,821.6],0.95,[],0.25,0.02,-0.17)
	arm.shade = func(p: Vector3, _n: Vector3) -> float: return lerpf(1.0,0.55,smoothstep(809.0,823.0,kit.print_at(p).y))
	kit.cloth("sleeve",at,[494.0,811.6,496.6,810.0,500,809.2,504,807.4,508,805.2,512.6,803.2],[495.0,822.8,498,822.6,501.6,820.4,504.6,818.2,508,817.0,512.6,818.0],0.95,[],0.2,-0.13,-0.10)
	kit.wire("linen",kit.depth(488,810,0.250),[484.4,811.8,487.6,809.6,491.0,808.0,493.8,806.4],0.42,0.0,1.3)
	kit.wire("linen",kit.depth(488,825,0.225),[482.8,822.0,485.0,825.2,488.4,826.6,492.6,826.0,495.4,823.2],0.34,0.0,0.9)
	kit.pad("clay",kit.depth(513,814,0.075),[508.8,805.6,513.6,803.2,512.8,809,514.8,816,519.4,822.8,521.4,828,515,824.2,510.4,819,508.2,812],Vector2(512.4,813.6),2.0,[],0.2,0.0,2.4,2.2)
	kit.pad("hood",kit.depth(517,808,0.055),[513.2,803.4,517.6,797.8,522.6,794.2,520.4,800,519,807,520,814,523.4,821,520,823.6,515,816.4,512.9,809.4],Vector2(517.4,807.6),2.4,[],0.2,0.0,2.4,0.95)
	kit.wire("linen",kit.depth(512,816,0.105),[508.8,805.6,507.8,810,508.8,815.4,511.8,820.4,516.2,824.6,521.2,827.8],0.36,0.0,0.62)
	# Under the arm the roof falls into shadow, all the way to the loader.
	kit.pad("shade",kit.point(488,826,-0.12),[474,813,482,823,491,829,499,827.6,506,822,506,826,498,832,489,833,480,828],Vector2(490,828),3.0,[],0.3,0.0,2.2,0.7)
	kit.pad("shade",kit.depth(508,824,-0.33),[482,816,492,812,506,811,513,812,518,818,524,821,531,819,533,831,524,833.6,508,834.6,494,834.4,484,830],Vector2(507,823),3.0,[],0.3,0.0,2.4,0.55)
	kit.pad("straw",kit.depth(502,825,-0.08),[509.4,817.8,509.2,820,505.6,826,500.6,831,494.4,833.4,494.2,831,497.6,826.6,500.4,821.6,504.6,818.4],Vector2(502.2,825.2),2.4,[],0.2,0.0,2.4,1.0)
	kit.wire("canvas",kit.depth(502,825,-0.05),[494.0,832.6,497.4,827.2,500.6,821.8,504.8,818.4,509.4,817.6],0.40,0.0,1.3)
	# Shadow behind the mitten, for when the loader's head turns away from it.
	kit.pad("shade",kit.depth(541,809,-0.50),[528,802,536,798.5,544,797.6,550,799,554,804,554,814,547,821,535,822.5,527,815],Vector2(541,810),2.0,[],0.0,0.0,2.4,0.5)
	kit.pad("mitten",kit.point(526,808,0.17),[507,803.6,513,797,520,792.6,528,789,535,787.4,541,789,545,793,543.6,800,538,807,533,815,527,821,520,823,513,820,508,812.6],Vector2(525,806),9.0,
		[[513.6,797,523.6,821,1.9,2.2],[526,791,532.6,812,2.0,2.2],[540,790,536,807,1.2,1.6]],0.5,0.0,2.3)
	for strap in [[522.4,811.4,523.4,816,524.6,822.8],[530.8,812.8,527.8,817.2,525,822.2]]: kit.wire("mark",kit.depth(526,817,-0.392),strap,0.95,0.0,1.0)
	kit.emit(man,"ThirdMan")
	root.add_child(man)
	hero.cover_third_man = man

# Armour flaps and clutter on the roof between the station and the gun.
static func _roof(kit: Kit) -> void:
	kit.cut("black",kit.point(510,850,-0.05),[466,822,484,830,520,826,540,846,590,852,590,872,466,876],0.06,0.0,0.004,0.3)
	# Dark stops behind the seams between the men, the gun and the flaps: she sways, and
	# no sky may show through her.
	kit.cut("black",kit.depth(428,786,0.15),[422,762,438,762,440,800,434,812,414,812,414,790],0.0,0.0,0.001,0.3)
	kit.cut("black",kit.depth(576,848,0.30),[560,837,572,835,588,839,594,860,560,860],0.0,0.0,0.001,0.3)
	kit.cut("black",kit.depth(508,826,-0.50),[466,828,476,822,482,817,492,814,506,813,526,811.5,540,811.5,548,816,548,838,508,842,466,842],0.0,0.0,0.001,0.3)
	var lean := Vector3(-0.10,0.62,-0.78)
	kit.plate("tan",kit.point(487,842,-0.70),Vector3(0.35,0.35,-0.86),[466.6,820.6,482.4,829.4,494.4,843.0,505.4,856.4,466.6,857.4],0.02,0.0,0.003,0.96)
	kit.plate("tan",kit.point(515,842,-0.72),lean,[495.6,834.8,517,830.6,522,830.6,535.6,850.6,533,854.8,511.6,856.0],0.02,0.0,0.003,0.78)
	kit.cut("black",kit.point(503,846,-0.74),[493.6,834.6,497.6,835.6,512.6,856,506.4,858],0.02,0.006,0.002)
	kit.wire("black",kit.point(500,857,-0.80),[466,858.4,494,857.4,512,857.2,536,856.4],1.2,0.0)
	kit.on("black").bolt(kit.point(483.4,845.4,-0.72),TURRET_VIEW.z,0.0070,0.004,8)
	kit.wire("worn",kit.point(515,842,-0.74),[498.4,835.6,517,829.2,522,829],0.5,0.0,0.9)
	# The dark shield of the loader's hatch stands in front of him.
	kit.plate("wall",kit.point(562,846,-0.62),Vector3(0.10,0.42,-0.90),[528,857.6,540,850,552,840.6,561,833,567.6,830,573,834,580,845,586.6,857,584,862,556,861.6,536,862],0.05,0.0,0.005,0.95)
	kit.cut("black",kit.depth(546,838,-0.50),[521,826,530,822,568,826,571,834,576,850,520,850],0.02,0.0,0.003,0.3)
	kit.on("bone").bolt(kit.point(537.4,846.8,-0.72),TURRET_VIEW.z,0.0082,0.006,8)
	kit.on("copper").bolt(kit.point(542.2,845.8,-0.71),TURRET_VIEW.z,0.0078,0.006,8)
	# A brass hook on it, bent over at the top.
	kit.wire("gleam",kit.point(561,850,-0.70),[557.4,851.6,558.4,849.4,561,848.6,563.4,849.6,563.6,852.6,562.6,855.4],0.75,0.0,0.9)
	kit.wire("worn",kit.point(576,846,-0.66),[568,831.4,574,836.6,585.6,856],0.5,0.0,0.7)

# ---- Crew --------------------------------------------------------------------------------

# The rig keeps its bodies, faces and acting. These pieces ride on its joints: each is
# drawn in place for the resting pose and follows the bone from there.
const CHIEF_HEAD := Basis(Vector3(-0.8906,-0.1756,-0.4195),Vector3(0.0019,0.9210,-0.3895),Vector3(0.4548,-0.3477,-0.8199))
const CHIEF_AT := Vector3(0.8153,1.5842,0.3401)
const LOADER_HEAD := Basis(Vector3(-0.5209,-0.0380,-0.8528),Vector3(0.5172,0.7807,-0.3506),Vector3(0.6791,-0.6237,-0.3870))
# The loader stands a hand's breadth nearer the third man than on the range.
const LOADER_SEAT := Vector3(0.1504,0.0128,0.0783)
const LOADER_AT := Vector3(-0.6927,1.0723,-0.0491)+LOADER_SEAT

static func _commander(hero: Node3D) -> void:
	var kit := _turret_kit(hero)
	var head := Transform3D(CHIEF_HEAD,CHIEF_AT)
	# A smooth, close helmet with its cups pulled in tight over the ears.
	kit.dome("helmet",head.translated_local(Vector3(0.0,0.046,-0.004)),Vector3(0.1245,0.1400,0.1290),0.012,-0.100,0.0055,0.92,0.0022)
	for side in [-1.0,1.0]:
		var ear := head*Transform3D(Basis(Vector3.BACK,0.10*side),Vector3(0.1235*side,-0.026,0.006))
		kit.on("pack").bundle(ear,Vector3(0.036,0.088,0.070),0.018,1.3+side,24,14)
		kit.on("case").bundle(ear*Transform3D(Basis(),Vector3(0.022*side,0.004,0.004)),Vector3(0.024,0.058,0.046),0.0,0.0,20,10)
		kit.on("black").bar(ear*Vector3(0.004*side,0.076,0.012),ear*Vector3(-0.018*side,0.150,0.006),0.030,0.012,(CHIEF_HEAD.x*side).normalized(),0.003)
	# Goggles: a black rubber mask, two dark panes and the pale line of their rims.
	var brow := head.translated_local(Vector3(0.0,-0.010,-0.004))
	var round := Vector3(0.112,0.130,0.128)
	kit.swell("pack",[296.8,747.8,302,745.6,311,745.2,316,746.8,322,747.6,329,747.6,334,749.2,332.8,756.6,328,761,321.6,760.2,317.6,758.4,314.2,759,310.6,761.6,304.4,762,299.4,758.6],Vector2(315.6,753.6),brow,round,0.018,3.2)
	var near := [298.9,749.4,301.9,747.3,305.4,746.7,308.7,746.8,313.4,748.3,315.8,750.2,315,754.2,311.7,757.3,306.6,757.7,302.4,755.8,300.2,752.6]
	var far := [317,750.6,321,750.8,325.8,750.7,331.6,749.6,332.2,753.1,330.6,756.3,327,758.9,321.6,758.2,318,756.4,316.4,753.8]
	kit.swell("lens",near,Vector2(307.5,752.4),brow,round,0.022,3.0)
	kit.swell("lens",far,Vector2(324.4,754.2),brow,round,0.022,3.0)
	kit.cord("frame",near,brow,round,0.50,0.0235,true)
	kit.cord("frame",[316,750.3,321,750.4,326,750.2,331.8,749.2],brow,round,0.62,0.0235)
	kit.cord("frame",[331.8,749.4,332.4,753.1,330.8,756.6,327,759.3,321.6,758.6,318,756.8,315.6,753.8],brow,round,0.34,0.0230,false,0.75)
	kit.cord("case",[298.4,746.2,306,744.8,316,744.6,326,745.6,334.6,748.6],head.translated_local(Vector3(0.0,0.044,-0.004)),Vector3(0.126,0.141,0.131),0.95,0.004)
	# Below them the weathered half of a face, plain as the painter left it.
	# The goggles and the cups keep the light off all but the chin and one cheek.
	var skin := kit.on("face")
	var home := head.affine_inverse()
	skin.shade = func(p: Vector3, _n: Vector3) -> float:
		var at := home*p
		return lerpf(1.0,0.30,smoothstep(-0.115,-0.055,at.y))*lerpf(1.0,0.45,smoothstep(0.020,0.070,absf(at.x-0.012)))
	skin.bundle(head.translated_local(Vector3(0.0,-0.078,0.040)),Vector3(0.074,0.092,0.082),0.0,0.0,36,20)
	skin.bundle(head.translated_local(Vector3(0.0,-0.146,0.066)),Vector3(0.040,0.034,0.040),0.0,0.0,24,14)
	skin.shade = Callable()
	kit.emit(hero.cover_rider(2),"Chief")
	# An open collar, the throat in shadow, and the cord that hangs from his headset.
	var chest := _turret_kit(hero)
	chest.pad("face",kit.depth(316,779,-0.060),[303,772,328,769,325.6,776,321.4,784,318.6,787,313.6,787,307.4,781],Vector2(316,779),2.0,[],0.0,0.0,2.4,0.40)
	chest.pad("linen",kit.depth(300,776,-0.075),[293,765.4,296.4,765.2,299.6,769.8,304.6,776.6,310.4,783,314.4,788.4,304,790,297.4,788.6,293.4,781,291.8,772],Vector2(300,779),3.4,[],0.3,0.0,2.6)
	chest.pad("linen",kit.depth(328,776,-0.050),[331.4,766,334.6,766.6,336.6,772,333.4,780,329.6,787.4,322,789.6,318,788,320.6,782.6,324.6,776,328,770.4],Vector2(328,778.4),3.4,[],0.3,0.0,2.6)
	chest.wire("pack",kit.depth(306,775,0.005),[296.8,760,298.2,765.6,301,770.8,306.6,777.8,313.8,785.4,317,789],1.55)
	# The near sleeve carries on behind the vest, so there is no hand to end it.
	var bend := kit.depth(282.0,811.6,0.124)
	var wrist := kit.depth(311.0,792.6,0.262)
	var reach := bend.distance_to(wrist)
	var along := (wrist-bend)/reach
	var across := along.cross(Vector3.UP).normalized()
	var sleeve := chest.on("linen")
	sleeve.shade = func(_p: Vector3, n: Vector3) -> float: return lerpf(0.34,1.0,smoothstep(-0.55,0.45,n.dot(TURRET_VIEW*Vector3(-0.46,0.86,0.10))))
	sleeve.lathe([Vector2(0.012,-0.020),Vector2(0.028,0.004),Vector2(0.0350,0.22*reach),Vector2(0.0385,0.45*reach),Vector2(0.0420,0.72*reach),Vector2(0.0430,reach)],Transform3D(Basis(across,along.cross(across).normalized(),along),bend),40,0.0)
	sleeve.shade = Callable()
	chest.emit(hero.cover_rider(1),"Collar")
	# What he holds stays with the gun, and he moves behind it.
	var grip := _turret_kit(hero)
	# His hands are lost behind the gun. Its stock and a dark vest cut across the near
	# sleeve; the other cuff stands up in two points below the receiver.
	grip.cut("pack",kit.depth(312,806,0.324),[303.3,794.2,304,801,303.4,810,299.5,820.5,293.5,829.5,300,831,312,828,328,823,333,815,334,803,328,792.6,318,788.4,303,788,292,786.8,297.3,792.8],0.03,0.0,0.002,0.62)
	grip.pad("shade",kit.depth(310,812,0.324),[306,802.6,313,803.2,316.4,806,315.6,812,313,817.6,308.6,821.4,306.4,812],Vector2(310.6,811),1.6,[],0.2,0.0,3.2,0.72)
	grip.wire("brass",kit.depth(312,798,0.326),[307.6,798.9,312,798.2,314.6,797.2],0.50,0.0,0.9)
	for spark: Vector2 in _v2([315.2,796.9,304.8,814.2,312.8,821.2,324.6,816.0]): grip.on("mark").bolt(kit.depth(spark.x,spark.y,0.326),TURRET_VIEW.z,0.0056,0.005,8)
	grip.on("bone").bolt(kit.depth(303.6,824.4,0.326),TURRET_VIEW.z,0.0062,0.005,8)
	grip.cut("machine",kit.depth(366,786,0.490),[350.8,776.6,352,773,356,772.6,360.4,773.2,361.8,774.8,364.4,773,370,771.4,373.6,773.4,380,772,381.6,797.6,376,796.6,371.4,791.4,366.2,790.4,364.8,796,361.6,799.6,354,797.2,349.4,799,347.4,793,348,784],0.02,0.0,0.002)
	grip.pad("linen",kit.depth(356,804,0.486),[338.6,809.4,345,804.4,350.4,799.4,353,796.6,356.6,799.4,361.6,800,368,797.4,371,802,369,810,364,811.4,358,809.8,352.4,811],Vector2(356,804.6),2.8,[],0.0,0.0,2.8)
	grip.pad("linen",kit.depth(373,804,0.489),[363.8,799.4,365.6,790.6,370.4,791.2,374.4,796.2,381,797.8,389,801,386.4,805,383.2,809.6,381,819,367,819,366.2,811.4,363.6,806],Vector2(373,804.4),3.4,[],0.0,0.0,2.8)
	grip.wire("machine",kit.depth(350,805,0.511),[350.9,798.8,349.9,804,349.6,810.4],0.95)
	grip.wire("pack",kit.depth(370,815,0.511),[369.6,812.8,370.8,816.8],0.70)
	grip.emit(hero.cover_rider(0),"Grip")

static func _loader(hero: Node3D) -> void:
	var kit := _turret_kit(hero)
	var head := Transform3D(LOADER_HEAD,LOADER_AT)
	# A cloth hood pulled low over the helmet. It darkens towards the brim and the gun, a
	# rolled seam runs over the crown and a loose fall hangs behind.
	var seat := head.translated_local(Vector3(0.012,0.040,-0.004))
	var bowl := Vector3(0.1210,0.1270,0.1200)
	var hood := kit.on("hood")
	hood.shade = func(p: Vector3, _n: Vector3) -> float:
		var at := kit.print_at(p)
		return 1.0-0.40*smoothstep(548.0,571.0,at.x)-0.30*smoothstep(803.0,820.0,at.y)-0.22*smoothstep(817.5,821.5,at.y)
	kit.dome("hood",seat,bowl,0.040,-0.100,0.0075,0.94,0.0060)
	kit.cord("hood",[541.6,800.4,545.6,797.0,550.0,794.8,555.0,794.8,560.0,797.2,564.4,801.0,567.6,805.6,569.6,811.4],seat,bowl,1.7,0.004)
	hood.shade = Callable()
	kit.cord("black",[541.2,801.2,544.0,803.0,547.0,804.8,549.2,800.8,552.6,798.4,556.6,798.0,560.6,799.4,564.2,802.6,567.0,807.0,568.8,812.6],seat,bowl,0.65,0.0085)
	kit.pad("fall",kit.depth(568,806,-0.440),[540,799,541,792.4,548,790.8,554,790.4,561,788.6,569,787,574,790.4,578.6,793,582.6,798,587.6,800.6,590.6,806.6,592,812,589.4,817,583.4,821,576,823.4,568,825,560,818,551,808],Vector2(568,806),17.0,
		[[547,796.6,562,792.4,1.3,1.7],[562,792.4,575,806,2.1,2.3],[577,794,589,808,1.9,2.2],[574,812,590,814,1.6,2.0]],0.6,0.0,2.4)
	# Its side comes down past his cheek to the armour.
	kit.pad("hood",kit.depth(566,819,-0.268),[560,806,564,803.6,568,806,570.4,812,570.6,820,568.6,825,568.8,832,566,834.6,562.6,831,561,824,559,816],Vector2(565.4,819),4.0,[],0.3,0.0,2.2,0.40)
	# One wide pair of dust goggles, all but lost under the brim, gives back the fire.
	var brow := head.translated_local(Vector3(0.0,-0.006,0.0))
	var round := Vector3(0.112,0.128,0.130)
	kit.swell("black",[526.4,823,530,819.8,537,819.4,545,820.4,554,822.6,562,825,567,829.6,563,834,556,838,549,842,541,843,533,840,528,833],Vector2(546,830.6),brow,round,0.018,3.0)
	kit.swell("gloom",[532,828.6,536.6,825.8,543,825.2,550,826.2,557,828,560.6,830.4,557.6,834.6,551,838.4,544.6,840.4,538.6,839.6,534,835],Vector2(546,832),brow,round,0.023,2.0)
	kit.on("black").bundle(head*Transform3D(Basis(Vector3.BACK,-0.10),Vector3(-0.120,-0.030,0.004)),Vector3(0.034,0.080,0.066),0.018,-0.3,24,14)
	kit.emit(hero.cover_rider(4),"Loader")


# ---- Gun ---------------------------------------------------------------------------------

# (radius, distance from the trunnion), read off the cover along the bore line.
static func _barrel(hero: Node3D, root: Node3D) -> void:
	var kit := Kit.new(hero,GUN_VIEW,GUN_LEVEL,GUN_EYE)
	var ahead := Transform3D(Basis(Vector3.UP,PI),Vector3.ZERO)
	# The painter drew the open end a little rounder than the lens would, and higher.
	var open := Transform3D(ahead.basis.scaled(Vector3(1.10,0.905,1.0)),GUN_VIEW*Vector3(0.014,0.013,0))
	var bore := kit.on("black")
	bore.sky = 0.08
	bore.lathe([Vector2(0.0537,3.696),Vector2(0.0530,3.30),Vector2(0.0,3.30)],open,40,0.0)
	# Where one sleeve slides into the next there is only shadow.
	for step: Array in [[0.1385,0.1200,1.850],[0.1262,0.1070,1.962],[0.0944,0.0500,3.472]]:
		bore.lathe([Vector2(step[0],step[2]),Vector2(step[1],step[2]-0.004)],ahead,48,0.0)
	bore.sky = 1.0
	var steel := kit.on("gun")
	steel.shade = func(p: Vector3, _n: Vector3) -> float: return smoothstep(-0.30,-0.80,p.z)*0.5+0.5
	for sleeve: Array in [
		[Vector2(0.1235,0.100),Vector2(0.1225,0.36),Vector2(0.1200,0.560),Vector2(0.1170,0.80),Vector2(0.1130,1.05),Vector2(0.1110,1.278),Vector2(0.1260,1.290),Vector2(0.1330,1.302),Vector2(0.1362,1.325),
			Vector2(0.1366,1.55),Vector2(0.1366,1.780),Vector2(0.1392,1.794),Vector2(0.1412,1.808),Vector2(0.1414,1.834),Vector2(0.1404,1.846),Vector2(0.1385,1.850)],
		[Vector2(0.1225,1.840),Vector2(0.1262,1.866),Vector2(0.1282,1.900),Vector2(0.1282,1.944),Vector2(0.1276,1.957),Vector2(0.1262,1.962)],
		[Vector2(0.1100,1.950),Vector2(0.1085,2.10),Vector2(0.1040,2.60),Vector2(0.0990,3.05),Vector2(0.0956,3.380),Vector2(0.0956,3.462),Vector2(0.0944,3.472)]]:
		steel.lathe(sleeve,ahead,56,0.0)
	steel.lathe([Vector2(0.0806,3.452),Vector2(0.0786,3.550),Vector2(0.0758,3.630),Vector2(0.0732,3.654),Vector2(0.0708,3.672),Vector2(0.0694,3.697)],open,48,0.0)
	steel.shade = Callable()
	# Two pressed seams, one round the thick sleeve and one near the root.
	bore.sky = 0.3
	for seam: Array in [[0.13685,1.425],[0.11690,0.842]]:
		bore.lathe([Vector2(seam[0],seam[1]-0.0030),Vector2(seam[0]+0.0004,seam[1]),Vector2(seam[0],seam[1]+0.0030)],ahead,56,0.0)
	bore.sky = 1.0
	# The fire finds the inner edge of each sleeve.
	var lit := kit.on("copper")
	lit.shade = func(_p: Vector3, n: Vector3) -> float: return smoothstep(0.05,0.75,n.dot(GUN_VIEW*Vector3(-0.80,0.55,0.25)))
	for band: Array in [[0.1256,1.861,0.0017],[0.1112,1.966,0.0011],[0.1409,1.847,0.0010]]:
		lit.lathe([Vector2(band[0],band[1]-band[2]),Vector2(band[0]+band[2],band[1]),Vector2(band[0],band[1]+band[2])],ahead,56,0.0)
	lit.shade = Callable()
	var bright := kit.on("gleam")
	bright.shade = func(_p: Vector3, n: Vector3) -> float: return smoothstep(0.55,0.95,n.dot(GUN_VIEW*Vector3(-0.80,0.55,0.25)))
	bright.lathe([Vector2(0.1252,1.8580),Vector2(0.1274,1.8612),Vector2(0.1258,1.8650)],ahead,56,0.0)
	bright.shade = Callable()
	# The bare lip of the muzzle shines a cold blue.
	kit.on("ring").lathe([Vector2(0.0694,3.697),Vector2(0.0680,3.703),Vector2(0.0652,3.707),Vector2(0.0614,3.708),Vector2(0.0576,3.705),Vector2(0.0549,3.698),Vector2(0.0537,3.686)],open,48,0.0)
	# Reference sight on its clamp at the top, the small cup beside it and the clamp screw.
	var clamp := kit.point(1000,597,-3.60)
	kit.cut("case",clamp,[979.9,599.8,980.5,597.0,991.9,589.8,994.9,589.6,999.9,586.1,1001.4,586.8,1003.4,592.6,1000.4,596.6,997,600.6,990.5,603.4,984.2,605.4,987.4,602.2,986.1,599.9,983.1,599.3,981.1,601.3],0.045,0.018,0.0)
	kit.cut("ring",clamp,[980.5,596.9,991.9,589.7,994.9,589.5,999.9,586.0,1001.4,586.8,1000.8,588.2,995.2,591.4,992.2,591.6,981.2,598.6],0.0,0.021,0.0,0.75)
	kit.cut("cup",clamp,[1016.8,591.4,1019.3,587.6,1022.1,586.7,1024.6,588.0,1028.9,596.3,1033,601.3,1032.1,603.2,1029.8,602.7,1027.4,598.3,1023.8,594.2,1020.1,592.8],0.030,0.008,0.0,0.75)
	kit.cut("lid",clamp,[1016.8,591.4,1019.3,587.6,1022.1,586.7,1024.6,588.0,1024.4,589.3,1022,588.0,1019.9,588.8,1017.8,591.8],0.0,0.011,0.0,0.42)
	kit.cut("black",clamp,[1027.6,598.0,1029.6,597.6,1033.2,601.4,1032.2,603.6,1029.6,603.0],0.030,0.010,0.002)
	kit.on("brass").bolt(kit.depth(996.6,602.4,GUN_VIEW.z.dot(clamp)+0.024),GUN_VIEW.z,0.0085,0.006,9)
	# The clamp's tail breaks the lower outline.
	kit.cut("black",kit.point(1006,633,-3.60),[1002.6,634.6,1004.6,631.6,1008.6,631.0,1011.8,626.4,1013.2,626.8,1012.6,630.4,1009,633.6,1005,636],0.03,0.010,0.002)
	kit.emit(root,"Gun")

# ---- Assembly ----------------------------------------------------------------------------

# The running-gear batches also carry fixed fittings of the range hull, all bound to
# the first bone. This is the same mesh with only what turns or rolls.
static func turning(mesh: Mesh) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var corners: int = arrays[Mesh.ARRAY_VERTEX].size()
	var each := bones.size()/corners
	var index := PackedInt32Array(range(corners)) if arrays[Mesh.ARRAY_INDEX] == null else arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
	var kept := PackedInt32Array()
	for i in range(0,index.size(),3):
		if bones[index[i]*each]+bones[index[i+1]*each]+bones[index[i+2]*each] > 0:
			kept.append_array([index[i],index[i+1],index[i+2]])
	if kept.size() == index.size(): return null
	var out := ArrayMesh.new()
	if kept.is_empty(): return out
	arrays[Mesh.ARRAY_INDEX] = kept
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},mesh.surface_get_format(0)&(Mesh.ARRAY_FORMAT_CUSTOM_MASK<<Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT))
	return out

static func build(hero: Node3D) -> void:
	_hull(hero,hero.cover_hull)
	var kit := _turret_kit(hero)
	_armour(kit)
	_mantlet(kit)
	_bustle(kit)
	_station(kit)
	_lid(kit)
	_heavy_gun(kit)
	_sight(kit)
	_roof(kit)
	kit.emit(hero.cover_turret,"Turret")
	_third_man(hero,hero.cover_turret)
	_commander(hero)
	_loader(hero)
	_barrel(hero,hero.cover_gun)
