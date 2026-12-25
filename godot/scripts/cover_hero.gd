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
// The strokes come from one tile and a turned copy of it, in patches, so that no figure
// comes round again across a plate.
const mat2 TURN=mat2(vec2(0.62,0.71),vec2(-0.71,0.62));
float strokes(vec2 at,float pick){return mix(texture(tooth_tile,at,0.7).r,texture(tooth_tile,TURN*at+0.37,0.7).r,pick);}
float swell(vec2 at,float pick){return mix(textureLod(tooth_tile,at,2.0).r,textureLod(tooth_tile,TURN*at+0.37,2.0).r,pick);}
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
 // The coat is rough to stop boots slipping. The cover draws it as soft strokes on flat
 // plates, each with a dark crease beside it.
 vec2 at=vec2(UV.x,-UV.y)*1.6;
 float pick=smoothstep(-0.025,0.025,texture(relief_tile,UV*0.061+vec2(0.71,0.13)).r-0.55);
 float worm=strokes(at,pick);
 float wide=swell(at,pick);
 float lean=wide-swell(at+vec2(0.0055,0.0125),pick);
 float tooth=0.55*(worm-strokes(at+vec2(0.0034,0.0078),pick))+0.46*(worm-wide)+0.54*(worm-0.545)+0.10*lean;
 tooth*=1.0+0.35*step(tooth,0.0);
 vec3 colour=coat*(1.0+0.56*broad+0.36*stain+0.05*grit);
 // Bare olive-grey where it has been scrubbed, brown where the earth has baked on.
 colour*=mix(vec3(0.995,1.0,1.008),vec3(1.012,0.995,0.98),smoothstep(-0.17,0.17,0.8*broad-0.7*stain));
 // It is broken into small plates, the paler ones a little cooler.
 float plate=mix(texture(patch_tile,at,1.0).r,texture(patch_tile,TURN*at+0.37,1.0).r,pick)-0.5;
 colour*=1.0+coat_tooth*0.34*plate;
 colour*=mix(vec3(1.0),mix(vec3(1.09,0.978,0.895),vec3(0.985,0.998,1.045),0.5+plate),0.8*coat_tooth);
 // Whatever their tone, they wander a little between pink and green, and gold and blue.
 float pink=0.45*(texture(patch_tile,at*0.71+vec2(0.23,0.61),1.0).r-0.5)+1.5*(texture(relief_tile,UV*0.094+vec2(0.19,0.47)).r-0.55);
 float gold=0.45*(texture(patch_tile,at*0.63+vec2(0.57,0.09),1.0).r-0.5)+1.5*(texture(relief_tile,UV*0.083+vec2(0.77,0.21)).r-0.55);
 colour*=1.0+coat_tooth*(clamp(pink,-0.4,0.4)*vec3(0.060,-0.020,0.010)+clamp(gold,-0.4,0.4)*vec3(0.035,0.0,-0.19));
 float upright=1.0-smoothstep(0.25,0.60,abs(n.y));
 float lies=smoothstep(0.30,0.95,n.y);
 colour*=1.0-0.05*coat_wear*upright*smoothstep(-0.10,0.26,runs)*smoothstep(-0.16,0.10,broad);
 // A few chips to bright metal and pinholes to the primer.
 float chip=smoothstep(0.235,0.275,grit)*smoothstep(-0.02,0.10,stain);
 colour+=vec3(0.26,0.225,0.18)*coat_wear*chip;
 colour*=1.0-0.55*coat_wear*(1.0-smoothstep(0.06,0.36,worm));
 // The cast side turns its tooth away from the lens, and is less red than the fire.
 float flank=smoothstep(0.80,0.92,n.x)*smoothstep(0.24,0.35,n.y);
 float bite=coat_tooth*(1.0-0.42*flank);
 colour*=mix(vec3(1.0),vec3(0.96,1.017,0.972),flank*coat_tooth);
 // Dry field dust films everything a little, and lies on upturned faces.
 float dusty=coat_dust*(0.30+0.95*lies+0.50*(1.0-smoothstep(0.42,1.30,height)));
 dusty*=clamp(0.95+0.75*stain+0.75*broad-0.10*runs*upright,0.0,1.6);
 vec3 powder=mix(vec3(0.490,0.425,0.370),vec3(0.610,0.590,0.590),lies);
 colour=mix(colour,powder*(1.0+0.24*grit),clamp(dusty,0.0,0.80));
 // Dried splashes low down, and rubbed edges.
 float splash=smoothstep(0.13,0.24,grit+0.35*stain)*(1.0-smoothstep(0.75,1.75,height));
 colour=mix(colour,vec3(0.20,0.150,0.12),0.45*splash);
 float worn=(1.0-COLOR.g)*clamp(0.66+1.6*stain+1.1*grit,0.0,1.0)*mix(0.22,1.0,smoothstep(0.0,0.8,coat_wear));
 colour=mix(colour,coat*1.25+vec3(0.22,0.175,0.125),0.80*worn);
 // The strokes are grey on the pale plates and rusty on the brown ones. One worn to bare
 // metal ends in a glint.
 colour*=1.0+bite*tooth*(1.0-0.55*lies);
 colour+=bite*0.50*max(tooth,0.0)*mix(vec3(0.44,0.33,0.27),vec3(0.24,0.36,0.46),smoothstep(-0.22,0.22,plate));
 float spark=smoothstep(0.93,1.0,worm)*step(0.05,coat_tooth);
 colour=mix(colour,vec3(1.0,0.93,0.80),bite*spark);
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
 EMISSION=1.35*spark*COLOR.r*coat*vec3(1.14,1.0,0.80)+gloss*shelter*(vec3(0.80,0.83,0.92)*above+vec3(0.86,0.40,0.17)*burn)*(0.35+1.3*graze)*(1.0+2.0*coat_tooth*tooth);
 // The burning sky draws a thin bright line round every edge that turns to it.
 float round_steel=smoothstep(2.0,4.0,coat_rim);
 float halo=pow(turned,4.0)*smoothstep(-0.10,0.70,dot(n,vec3(0.50,0.72,0.48)));
 halo*=clamp(1.0+1.6*stain+0.25*grit,0.35,1.7)*(1.0-round_steel);
 EMISSION+=min(coat_rim*halo,0.56)*COLOR.r*mix(vec3(0.95,0.60,0.39),vec3(0.91,0.84,0.72),smoothstep(0.05,0.62,n.y));
 // Along the gun it is a hair of cream right on the edge, melting into a broad sheen that
 // browns as it dies away round the barrel. Neither is ever quite even.
 float crest=round_steel*smoothstep(0.15,0.75,dot(n,vec3(0.48,0.87,0.10)))*COLOR.r;
 float sheen=pow(max(turned-0.20,0.0),1.3)*clamp(0.98+0.30*stain+0.40*broad+0.10*grit,0.6,1.3);
 vec3 steel=sheen*mix(vec3(1.0,0.72,0.58),vec3(1.0,0.89,0.86),smoothstep(0.35,0.68,turned));
 vec3 hair=0.92*clamp(0.96+0.35*stain+0.70*broad,0.50,1.08)*vec3(1.0,0.93,0.81);
 EMISSION+=crest*mix(steel,hair,smoothstep(0.74,0.90,turned));
 // Painted light carries the tooth and the staining as well.
 EMISSION+=coat*coat_glow*COLOR.r*clamp(1.0+bite*(0.85*tooth+0.55*plate)+0.55*broad*step(0.05,coat_tooth),0.3,1.7);
 // Smooth sheet rolled up to the sky gives back the pale opening, broken by wear.
 EMISSION+=coat_sheen*smoothstep(0.46,0.82,n.y)*clamp(0.86+1.3*stain+0.25*grit+0.55*plate,0.25,1.5)*mix(0.35,1.0,COLOR.r)*vec3(0.90,0.97,1.04);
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

# What melts into the dust: painted colours, each with its own cover.
const VEIL := """shader_type spatial;
render_mode unshaded, depth_draw_never;
void fragment(){
 ALBEDO=COLOR.rgb;
 ALPHA=COLOR.a;
}"""

static var _paint_shader: Shader
static var _lamp_shader: Shader
static var _veil_shader: Shader
static func paint_shader() -> Shader:
	if _paint_shader == null:
		_paint_shader = Shader.new()
		_paint_shader.code = PAINT
	return _paint_shader

# Pigments of the title view: colour, dust, roughness, gloss, own light, wear, edge
# light, how much of the anti-slip tooth they show and, for smooth sheet, the sky on it.
const PIGMENT := {
	"armour": [Color("938470"),0.22,0.74,0.07,0.0,1.0,0.22,0.70],
	"far": [Color("d8ab80"),0.10,0.86,0.00,0.92,0.15,0.0,0.30],
	"ledge": [Color("a57c55"),0.05,0.74,0.05,0.08,0.6,0.30,0.40],
	"shade": [Color("2b2622"),0.10,0.82,0.03,0.0,0.3,0.14,0.4],
	"black": [Color("141110"),0.02,0.95,0.00,0.0,0.1,0.0,0.2],
	"case": [Color("272525"),0.03,0.50,0.14,0.0,0.3,0.30,0.3],
	"inset": [Color("1d2025"),0.02,0.40,0.20,0.0,0.15,0.10,0.2],
	"panel": [Color("7f5a47"),0.10,0.76,0.05,0.0,0.6,0.20,0.26],
	"steel": [Color("3a3531"),0.08,0.50,0.20,0.0,0.25,0.40,0.2],
	"wall": [Color("574539"),0.10,0.74,0.06,0.0,0.6,0.14,0.22],
	"throat": [Color("6a2c22"),0.00,0.80,0.00,0.40,0.0,0.0,0.0],
	"worn": [Color("978a78"),0.10,0.50,0.22,0.0,0.4,0.40,0.0],
	"ring": [Color("4b585f"),0.00,0.40,0.38,0.0,0.0,0.60,0.0],
	"copper": [Color("b4622c"),0.00,0.60,0.04,0.40,0.0,0.0,0.0],
	"cup": [Color("6e5a55"),0.00,0.60,0.10,0.10,0.0,0.30,0.0],
	"machine": [Color("1b1a1b"),0.02,0.44,0.20,0.0,0.05,0.42,0.1],
	"coat": [Color("a88f6d"),0.12,0.94,0.00,0.0,0.0,0.24,0.06],
	"sleeve": [Color("ffd8c0"),0.02,0.95,0.00,0.60,0.0,0.62,0.03],
	"face": [Color("80493a"),0.00,0.70,0.06,0.0,0.0,0.10,0.0],
	"pack": [Color("2a2422"),0.04,0.48,0.24,0.0,0.0,0.34,0.2],
	"mark": [Color("cf9d4c"),0.02,0.86,0.00,0.34,0.4,0.0,0.3],
	"brass": [Color("8a6a3c"),0.02,0.60,0.10,0.20,0.0,0.0,0.0],
	"gleam": [Color("e8c493"),0.00,0.60,0.00,0.46,0.0,0.0,0.0],
	"gilt": [Color("f3bf78"),0.00,0.60,0.00,0.74,0.0,0.0,0.0],
	"straw": [Color("d39a62"),0.03,0.80,0.02,0.46,0.4,0.20,0.12],
	"bone": [Color("dcd2c8"),0.00,0.60,0.00,0.46,0.0,0.0,0.0],
	"lid": [Color("dcd6db"),0.00,0.60,0.06,0.50,0.0,0.2,0.0],
	"gun_gilt": [Color("473420"),0.0,0.60,0.0,3.6,0.0,0.0,0.0],
	"gun_cream": [Color("473e35"),0.0,0.60,0.0,3.6,0.0,0.0,0.0],
	"gun_sand": [Color("d2b18a"),0.03,0.80,0.03,0.25,0.5,0.0,0.12],
	"gun_tube": [Color("655b55"),0.02,0.55,0.08,0.0,0.2,0.50,0.10],
	"gun_throat": [Color("553229"),0.0,0.80,0.0,0.45,0.0,0.0,0.0],
	"gun_shield": [Color("4a4648"),0.02,0.70,0.03,0.0,0.5,0.0,0.10],
	"gun_steel": [Color("4c4f52"),0.02,0.50,0.05,0.0,0.5,4.40,0.10],
	"commander_crest": [Color("333233"),0.00,0.80,0.02,2.60,0.0,0.10,0.0],
	"commander_amber": [Color("5d461c"),0.00,0.80,0.00,2.40,0.0,0.00,0.0],
	"commander_slit": [Color("5d583d"),0.00,0.80,0.00,2.40,0.0,0.00,0.0],
	"commander_stud": [Color("595654"),0.00,0.80,0.00,2.40,0.0,0.00,0.0],
	"commander_ledge": [Color("1e100e"),0.00,0.80,0.00,2.60,0.0,0.00,0.0],
	"commander_ember": [Color("56432f"),0.00,0.80,0.00,2.60,0.0,0.00,0.0],
	"commander_rim": [Color("322925"),0.00,0.60,0.04,2.60,0.0,0.10,0.0],
	"commander_shirt": [Color("827471"),0.00,0.95,0.00,2.40,0.0,0.00,0.0],
	"commander_helmet": [Color("2b241f"),0.00,0.80,0.03,2.60,0.0,0.10,0.0],
	"commander_rubber": [Color("2f2825"),0.00,0.60,0.05,2.60,0.0,0.06,0.0],
	"commander_face": [Color("391c15"),0.00,0.80,0.02,2.60,0.0,0.00,0.0],
	"commander_skin": [Color("361c15"),0.00,0.80,0.00,2.60,0.0,0.00,0.0],
	"commander_cord": [Color("090605"),0.00,0.80,0.02,2.60,0.0,0.05,0.0],
	"commander_vest": [Color("221a17"),0.00,0.90,0.00,2.60,0.0,0.00,0.0],
	"commander_iron": [Color("1e1815"),0.00,0.70,0.04,2.60,0.0,0.08,0.0],
	"commander_steel": [Color("1d1918"),0.00,0.60,0.05,2.60,0.0,0.10,0.0],
	"commander_pack": [Color("1d1513"),0.00,0.90,0.02,2.60,0.0,0.06,0.0],
	"commander_flap": [Color("362b26"),0.00,0.90,0.02,2.60,0.0,0.10,0.0],
	"commander_buckle": [Color("324b40"),0.00,0.70,0.05,0.40,0.0,0.10,0.0],
	"crew_drill": [Color("b3885f"),0.02,0.94,0.00,0.50,0.0,0.06,0.10],
	"crew_ochre": [Color("b88d5a"),0.02,0.94,0.00,0.50,0.0,0.06,0.10],
	"crew_sand": [Color("b38c6c"),0.02,0.94,0.00,0.50,0.0,0.06,0.10],
	"crew_umber": [Color("ba7f55"),0.02,0.94,0.00,0.50,0.0,0.06,0.10],
	"crew_linen": [Color("ffd4bc"),0.02,0.94,0.00,0.62,0.0,0.06,0.10],
	"crew_felt": [Color("a49084"),0.02,0.94,0.00,0.50,0.0,0.06,0.10],
	"crew_moss": [Color("ab8b64"),0.02,0.94,0.00,0.50,0.0,0.06,0.10],
	"crew_ink": [Color("3a2a2c"),0.02,0.94,0.00,0.50,0.0,0.06,0.10],
	"crew_plum": [Color("4a2228"),0.02,0.94,0.00,0.50,0.0,0.06,0.10],
	"crew_gold": [Color("ffb93c"),0.02,0.94,0.00,0.90,0.0,0.06,0.10],
	"crew_cream": [Color("ffe9c4"),0.02,0.94,0.00,0.95,0.0,0.06,0.10],
	"roof_case": [Color("2f2825"),0.00,0.80,0.02,0.70,0.0,0.0,0.0],
	"roof_inset": [Color("232528"),0.00,0.80,0.02,0.70,0.0,0.0,0.0],
	"roof_edge": [Color("6a605e"),0.00,0.70,0.04,0.60,0.0,0.0,0.0],
	"roof_copper": [Color("7d503d"),0.00,0.85,0.00,0.70,0.0,0.0,0.0],
	"roof_olive": [Color("56483a"),0.00,0.90,0.00,0.60,0.0,0.0,0.04],
	"roof_mauve": [Color("6a463e"),0.00,0.85,0.02,0.60,0.0,0.0,0.0],
	"roof_dusk": [Color("302620"),0.00,0.90,0.00,0.60,0.0,0.0,0.0],
	"roof_sail": [Color("9f8669"),0.00,0.94,0.00,0.50,0.0,0.0,0.04],
	"roof_wrap": [Color("6a5238"),0.00,0.94,0.00,0.50,0.0,0.0,0.04],
	"roof_lid": [Color("e8decc"),0.00,0.80,0.02,0.95,0.0,0.0,0.0],
	"roof_glass": [Color("8e755d"),0.00,0.60,0.04,0.70,0.0,0.0,0.04],
	"roof_ash": [Color("7c6d5e"),0.00,0.60,0.04,0.65,0.0,0.0,0.04],
	"roof_blue": [Color("3c80b4"),0.00,0.50,0.06,0.70,0.0,0.0,0.0],
	"roof_tongue": [Color("836a56"),0.00,0.94,0.00,2.20,0.0,0.0,0.0],
	"roof_tan": [Color("a5805f"),0.00,0.85,0.02,0.50,0.0,0.0,0.04],
	"roof_shield": [Color("68513f"),0.00,0.85,0.02,0.55,0.0,0.0,0.04],
	"roof_gold": [Color("f2a04c"),0.00,0.60,0.00,0.85,0.0,0.0,0.0],
	"roof_ember": [Color("d8623c"),0.00,0.70,0.00,0.70,0.0,0.0,0.0],
	"roof_spark": [Color("e8a066"),0.00,0.60,0.00,0.80,0.0,0.0,0.0],
	"roof_dull": [Color("2c2725"),0.00,0.80,0.02,0.75,0.0,0.0,0.0],
	"roof_cord": [Color("bb977a"),0.00,0.85,0.00,0.62,0.0,0.0,0.0],
	"turret_box": [Color("1b110b"),0.02,0.72,0.02,4.40,0.0,0.03,0.04],
	"turret_deep": [Color("140d0b"),0.00,0.80,0.02,1.60,0.0,0.03,0.04],
	"turret_lip": [Color("2e1e13"),0.02,0.84,0.00,5.00,0.0,0.0,0.04],
	"turret_bin": [Color("26180e"),0.02,0.84,0.00,5.40,0.0,0.0,0.04],
	"turret_under": [Color("120b08"),0.00,0.90,0.00,3.00,0.0,0.0,0.04],
	"turret_lee": [Color("1b110b"),0.02,0.80,0.02,5.20,0.0,0.0,0.04],
	"turret_ember": [Color("945830"),0.00,0.60,0.00,1.20,0.0,0.0,0.0],
	"turret_pale": [Color("ae917a"),0.00,0.60,0.00,1.00,0.0,0.0,0.0],
	"turret_frost": [Color("55606e"),0.00,0.50,0.10,0.90,0.0,0.0,0.0],
	"turret_peach": [Color("4c3526"),0.00,0.60,0.00,3.20,0.0,0.0,0.0],
	"turret_rim": [Color("46392e"),0.00,0.60,0.00,3.00,0.0,0.0,0.0],
	"turret_fold": [Color("443020"),0.00,0.60,0.00,3.00,0.0,0.0,0.0],
	"turret_smudge": [Color("613720"),0.00,0.80,0.00,0.95,0.0,0.0,0.0],
	"turret_rust": [Color("2c1710"),0.00,0.80,0.00,0.90,0.0,0.0,0.0],
	"turret_knob": [Color("1c1212"),0.00,0.60,0.06,1.30,0.0,0.10,0.0],
	"turret_sign": [Color("a5622c"),0.00,0.86,0.00,1.12,0.0,0.0,0.0],
	"turret_amber": [Color("985418"),0.00,0.86,0.00,1.02,0.0,0.0,0.0],
	"turret_ochre": [Color("844e26"),0.00,0.86,0.00,1.02,0.0,0.0,0.0],
	"hull_nose": [Color("17120f"),0.00,0.95,0.00,2.0,0.0,0.0,0.60],
	"hull_hollow": [Color("1f0a07"),0.00,0.95,0.00,0.16,0.0,0.0,0.0],
	"hull_rose": [Color("504139"),0.00,0.80,0.02,2.5,0.0,0.0,0.22],
	"hull_tan": [Color("423227"),0.00,0.80,0.02,2.5,0.0,0.0,0.30],
	"hull_slate": [Color("483b34"),0.00,0.80,0.02,2.5,0.0,0.0,0.16],
	"hull_lip": [Color("5e564e"),0.00,0.60,0.00,2.5,0.0,0.0,0.0],
	"hull_dirt": [Color("331f14"),0.00,0.95,0.00,2.5,0.0,0.0,0.50],
	"hull_crust": [Color("3c2b1f"),0.00,0.90,0.00,2.5,0.0,0.0,0.26],
	"hull_olive": [Color("2c231a"),0.00,0.80,0.02,2.5,0.0,0.0,0.20],
	"hull_rim": [Color("503524"),0.00,0.70,0.00,2.5,0.0,0.0,0.0],
	"hull_amber": [Color("301907"),0.00,0.80,0.00,2.5,0.0,0.0,0.10],
	"hull_pit": [Color("120a07"),0.00,0.95,0.00,0.0,0.0,0.0,0.0],
	"fenders_0": [Color("130a07"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_1": [Color("331d12"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_2": [Color("521c07"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_3": [Color("5c432e"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_4": [Color("6d482f"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_5": [Color("7e6147"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_6": [Color("a25c2f"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_7": [Color("906343"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_8": [Color("7a6b58"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_9": [Color("a28369"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_10": [Color("e4823e"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_11": [Color("a1a19f"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_12": [Color("dba581"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_13": [Color("e3c5b4"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_14": [Color("e1dad9"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
	"fenders_15": [Color("ffffd4"),0.00,0.86,0.00,0.60,0.0,0.0,0.95],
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
	var _page := 0
	func _init(owner: Node3D, seen_from: Basis, stands: Vector4, from: Vector3) -> void:
		hero = owner
		view = seen_from
		level = stands
		eye = from
	# Each group of parts takes its grain from its own pages of the tile, so that work on
	# one never moves the paint on another.
	func page(number: int) -> void:
		_page = 97*number
		for shell: Shell in shells.values(): shell._patches = _page
	func on(pigment: String) -> Shell:
		if not shells.has(pigment):
			shells[pigment] = Shell.new()
			shells[pigment].view = view
			shells[pigment].level = level
			shells[pigment]._patches = _page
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

const FENDERS_STEP := 1.7
const FENDERS_INKS := 16
const FENDERS_FACE := Vector3(0,0.25,-0.97)
const FENDERS_PLATES := {
	"near_roll": {"seat": [-3.895,-3.985,1], "deep": 0.1,
		"top": [181,1063,185,1060.4,189,1058.4,200,1056.2,214,1053.4,232,1050.4,245,1047.2,257,1044.2,266,1044.6,285,1043.4,301,1042.6,318,1039.9,340,1037.4,352,1036.8,357,1038.4,361,1043,364,1049.4],
		"foot": [181,1108,209,1105,222,1102.8,240,1100,256,1097.6,268,1095.7,285,1092.7,310,1088.7,330,1086,345,1084,355,1083.4,362,1086.4,364,1089],
		"left": [1062,181,1067.4,184,1068.4,202,1078,204,1086,207.6,1108,209],
		"right": [1049.4,364,1050.6,356,1060,358.8,1072,361.4,1085,363.6,1090,364],
		"rows": [0,0.035,0.08,0.16,0.26,0.36,0.48,0.62,0.8,1],
		"wash": ["8c6e49 fff6c1 d48c48 ce8651 722b05 875525 905d22 050505 331605 291206 82481b 814822 4b1505 bb5f2c 904327", "65300b a8949b a88974 aa8f7a a8968c 715124 765520 be8651 bf926f 65310d d4b296 c89f9d fbd2de d57e76 3c1d17", "3c1305 8c7a8b cebab6 ad9388 a7a5a6 9e9185 847266 b9a69d 9c8e86 a59684 a19891 baa7ac e2b6b9 8a5a5e d79c8d", "875b35 7f5745 dbc0bd b5968b bcb0a6 ab988a b8948a a79088 9b989a a1a4a9 9b9ca2 8a8c9a b39b9f a66a63 f3c7bf", "74472e 72513b e1a798 d4ac98 aaa19d 938581 beb1c0 c3a5a5 9c8989 8f8e8f 768691 6e747f a78173 5d4239 b3978b", "3a2213 050606 775546 9c8a6d 818c94 616164 7e797e 8c9093 68584a 647067 58707e 665142 6e594d 8b6655 846657", "361d10 251109 8b5841 7d7056 77684e 5d5344 726d59 69624d 6c604a 706c4f 675942 75634c 634d3c 82776a 1b1512", "422415 432212 884931 957655 755e43 85684a 736247 58442a 6c6656 5f5843 4b4330 574838 664c32 564533 202427", "4f2d1b 552e1b 89442a 694f35 5b4c31 846042 8b765a 5e4937 4a3b27 574a33 4d3821 51422c 66523b 594d3a 3a3534", "553522 5b3d29 7e7862 3e3126 615230 755b3e 836951 897d62 6b5e44 443c2c 664c35 5f4f38 4d4239 584842 252425"],
		"marks": []},
	"near_foot": {"seat": [-3.983,-3.977,0], "deep": 0.1,
		"top": [209,1107.4,222,1105.2,240,1102.4,256,1100,268,1098.1,285,1095.2,310,1091.2,330,1088.5,345,1086.4,355,1085.6,360,1087.6,365,1093],
		"foot": [209,1144.5,216,1140.8,222,1138.6,230,1136.8,240,1134.6,250,1132,262,1130.6,280,1128.4,300,1126.2,320,1124,336,1121.4,347,1119,357,1118.6,364,1117,368,1118.4],
		"left": [1106,209,1145,210.4],
		"right": [1086,359,1093,364.6,1119,367.6],
		"rows": [0,0.12,0.3,0.5,0.7,0.88,1],
		"wash": ["412a15 4c2a0d 96673c 180606 442415 4e280d 150706 0d0b0e 150c05 140505 0d0c10 230606 47311d 051534", "52391f 996b44 ad8863 8e6d51 7c5b41 a2795f 735846 8c7055 6f583a 5d432e 634a36 754a42 8d6654 05050d", "a36835 b3875a 7d6346 947757 624931 80614c 8f725d 5b5549 544835 735b42 715646 6a473f 6a4c38 0f1012", "7b4115 977048 765940 b28a5f 8d6140 936f57 7f5e4c 695545 745a40 6f4e36 6f5648 765a4f 5c432d 131513", "9b5731 7a562e 7a5231 b7885d 8c6853 976e5b 835e4a 876556 7f6149 705141 aa785c 7e6052 665442 2a251b", "533928 644a32 5e3c27 b88661 906d5c 6f5046 8b6d5b 8f7864 967e6a 8a604b 9d7864 a48974 5f534b 453a37", "070909 69533e 4d3525 955c36 d29567 402f2e 7a6a61 8c7d6f 988776 9d7863 927362 7f6f65 55463e 4a3e3e"],
		"marks": []},
	"far_roll": {"seat": [-3.805,-3.965,1], "deep": 0.1,
		"top": [813,998.2,822,997.6,840,996.8,860,996,880,995.2,900,994.4,920,993.4,940,992.7,948,993.1,955,994.8,962,998.2,968,1002.2,973,1006.4,976,1011.8,979.5,1020,982.6,1030,984,1035],
		"foot": [813,1036,836,1036.8,842,1042.4,846,1044.4,860,1042.8,880,1040.8,900,1038.8,920,1037.4,940,1035.8,960,1034.2,970,1033.4,976,1032.2,984,1035],
		"left": [996,813,1003.4,816,1005,829,1010,830.6,1020,833.2,1030,835.6,1040,838.4],
		"rows": [0,0.04,0.1,0.2,0.32,0.45,0.6,0.8,1],
		"wash": ["965c32 87451a 451205 6d2205 632806 904d1f 602405 762406 621705 7c2807 772608 7c4733 a45e40 9f684a 794f32", "d0c5dd cb9877 c1814c dfa77b e8a18f d4abb2 d5bdb5 f09969 ffcbaf d18469 c3797a 9f5747 b16a56 906c4d 1d1a07", "be9b92 c4a293 d9b59d cdb0ac d49e96 ddaca3 d09e8e dea78c ffd9dd b6948e eebcc6 ffbaaf f5a99b 9a7150 27210b", "ffce7f e29763 e2e2f1 d5e4ff dacac9 dbd5e0 ffffff e7cabb d1c2d8 ab8d7b d4c6cf ffebe6 97775f a8895a 272009", "8c5f43 e1a392 9f7661 8c837f 92938f 776c59 9b9ba1 968b76 9d8e87 7d6e5e 67736a 706a59 8a6d47 998551 3b3015", "6c4d3b 77615b 62453b 654f47 5b5243 56543e 66614c 564637 6a5240 878271 5c583e 765736 806440 715f32 746a3f", "3d2b25 2f273b 674f3f 715347 584c45 474235 3a2e1d 5b3a22 62462e 514825 72643d 82643f 8a6436 74602e 8b7a52", "2e201d 251919 5e443a 664132 5b4236 4f3c2a 4a3d25 423020 6f5c3c 4c4521 645a36 6b5843 684d2c 775e37 866f5d", "281b18 221614 393440 422f36 442f33 4c3530 4f3d2e 433222 55462e 4f4424 534427 372c27 574231 49342a 352624"],
		"marks": []},
	"far_foot": {"seat": [-3.963,-3.957,0], "deep": 0.1,
		"top": [836.6,1038,842,1044,846,1046.8,860,1045.2,880,1043.1,900,1041.1,920,1039.7,940,1038.1,960,1036.5,970,1035.6,976,1034.4,980,1036.4,983,1041,986,1050,988.5,1060,990,1066.6],
		"foot": [836.6,1079.4,845,1078.6,852,1077.6,868,1076,880,1074.6,900,1072.8,920,1071,940,1069.2,960,1067.6,975,1066.2,985,1065.8,990,1067.2],
		"left": [1038,836.6,1060,841.8,1079,845],
		"rows": [0,0.12,0.3,0.5,0.7,0.88,1],
		"wash": ["312e3c 654035 392722 392721 100a06 1d140d 442e27 462a11 744d32 5c452c 4b3422 6e5037 3e1d1a c16942", "161112 6c4844 543b2e 543f30 4b352b 674c44 6d493d 6b4732 774f36 8d684b 675438 71553e 522c25 d28250", "050505 48414f 634835 4d3727 4a3123 674437 4d3727 785b45 62412b 765033 6f5b3e 6c4b34 5a3728 dd944e", "120805 322326 5c3c2f 4f3120 754f3b 6e4939 60402e 634a38 664b35 65402a 856240 825837 533b29 5d391d", "301605 6e4632 775545 694232 7b4d37 694d38 744f38 895b3e 755740 7f513a ab6e4c 825638 684132 24130d", "4b1e07 6d4c35 754f41 6b4437 904e34 654d40 805439 69503d 7f5d40 80513b 956148 623f2e 774d35 1a0f09", "68341f 6b423d 452b28 56332c 6c4d4f 634b52 654a3d 463837 81664a 5a3c2d 765644 402a21 5e3f2b 0f0705"],
		"marks": []},
	"far_leaf": {"seat": [-3.7,-3.9,0], "deep": 0.03,
		"top": [976,1007.6,986,1007.8,988,1018],
		"foot": [976,1012,979.5,1022,983,1036,985,1043,987.4,1050.6,989.6,1049.6],
		"right": [1008,985.6,1016,987.4,1034,989,1040,990.2,1050,989.6],
		"rows": [0,0.25,0.45,0.6,0.8,1],
		"wash": ["7c6958 694638 2a0c07",
			"39271e 2a150e 472c1d",
			"1a0d0d 6e4c2d 4f3222",
			"150a07 64462f 2b180f",
			"030303 321f14 1e0f0c",
			"030303 311c12 140705"],
		"marks": [4,21,23,40,23,-63,-72,-61,16,58,61,70,16,30,39,34,34,99,18,92,33,39,48,52,23,7,44,3,10,-96,-64,-51,51,110,43,119,41,-31,-37,-14,20,45,49,49,12,33,42,37,
			21,18,33,21,10,-57,-64,-65,15,46,21,65,10,38,38,18,0,9,42,5,10,-74,-91,-93,45,103,46,109,10,-70,-67,-67,34,-2,27,20,13,-50,-56,-60,40,37,38,55,11,-16,-20,-24]},
	"far_brim": {"seat": [-3.72,-3.72,0], "deep": 0.03,
		"top": [970,1005,978,1004.8,985.6,1005.6],
		"foot": [970,1007.8,978,1008,985.6,1008.2],
		"rows": [0,0.5,1],
		"wash": ["844d32 773f24 3c1103 471c10",
			"9b6848 b47955 d99e7c c6856c",
			"8f6348 9b7255 b39783 937768"],
		"marks": [56,11,52,18,13,-129,-130,-131,37,2,44,3,10,-32,-43,-51,22,12,33,9,16,12,15,21]},
	"cage": {"seat": [-3.872,-3.872,0], "deep": 0.04,
		"top": [365,1045,375,1043.6,386,1042,400,1040.4,420,1038.8,436,1037.6,443,1040,447,1043.6],
		"foot": [365,1083.4,370.6,1083.4,372,1078.4,400,1077,424,1074.4,425.4,1070.6,440,1068.6,449,1067.6],
		"left": [1044,364.8,1060,367.8,1070,369.4,1076,368,1083,365],
		"right": [1040,444,1046,446.6,1067,449],
		"rows": [0,0.15,0.35,0.55,0.75,0.9,1],
		"wash": ["857751 ffffd9 c5c691 fbffb7 fff68c ead659 eddc6e fce081 ffe588 eedfaa ce8c5f 241e13",
			"0f1c18 a38f42 511a03 bd2d04 ffb258 942b09 1f0503 25120a 14140f 8c4930 120303 432c1b",
			"1a0303 98956d 804003 ff9a0e ff9020 ff4805 561303 130903 82431d af8b74 2b1b18 b4a27c",
			"240303 412e22 360b04 fe7704 fead13 f76e0d 460f03 4a1804 d25d2e 957276 382e25 fb9454",
			"442418 271813 110603 190b04 ca5306 380d03 0d0303 100303 8f6b59 a18777 353032 340f03",
			"4c2115 030303 130703 2b1003 491e03 280f03 2d160e 2c170b 392215 362117 4b3d37 0b0303",
			"030303 0d0806 1b120c 352111 3e1d09 221511 251d19 281e1a 39271e 76523c 694a38 130c08"],
		"marks": [205,21,253,20,17,-85,-94,-84,292,38,291,107,21,97,97,93,140,22,219,17,10,-182,-182,-133,265,60,228,83,33,-168,-222,-244,29,64,46,64,14,110,110,110,226,15,300,11,10,-196,-199,-170,
			96,26,197,23,12,-34,-139,-170,39,32,91,27,10,-155,-109,-87,301,37,308,121,16,-166,-225,-235,2,80,39,85,37,-71,-125,-127,239,54,249,35,50,-199,-218,-232,308,14,330,100,24,-208,-257,-261,
			30,39,132,24,14,-76,-147,-168,53,29,3,67,25,-112,-144,-141,278,68,219,117,10,51,68,61,61,68,89,116,16,-73,-197,-35,140,18,238,11,10,47,59,83,120,150,182,144,13,91,103,107,
			224,13,291,4,11,27,48,68,62,112,122,135,31,-83,-125,-29,267,69,278,60,10,98,110,93,200,143,235,140,10,88,97,106,298,103,318,114,13,-140,-137,-135,158,108,130,111,29,82,90,46,
			22,46,42,137,30,-50,-74,-95,48,25,87,26,10,87,110,110,250,43,277,53,11,102,110,98,221,121,236,117,12,-49,-65,-80,197,148,191,144,10,74,82,79,73,32,74,79,22,-24,-101,-70,
			288,78,287,94,10,-23,-23,-21,8,35,25,32,10,-116,-97,-86,270,42,271,32,24,75,58,54,210,124,223,125,16,60,61,53,325,40,328,71,10,110,110,110,272,71,279,85,22,27,28,22,
			25,134,27,130,12,74,69,58,10,40,69,62,24,-39,-123,-141,252,44,250,44,10,110,110,110,18,152,21,151,10,93,88,69,158,107,224,104,17,-42,-71,-106,172,120,175,132,13,64,75,46,
			278,105,279,104,19,42,48,54,244,9,254,8,12,39,40,51,237,38,281,25,13,-79,-97,-106,216,97,225,98,17,65,41,-73,17,165,16,179,11,80,75,69,95,22,131,20,10,7,54,78,
			93,101,110,114,18,48,18,-22,260,76,234,98,10,-42,-91,-158]},
	"cage_bar": {"seat": [-3.95,-3.952,0], "deep": 0.03,
		"top": [365.4,1043.6,372,1042.4,386,1040.4,400,1038.6,420,1036.9,436,1035.4,441,1036.6,447,1041.4],
		"foot": [365.4,1046.4,374,1045.6,386,1044,400,1042,420,1040,436,1038.6,441,1039.6,446,1043.4],
		"rows": [0,0.33,0.66,1],
		"wash": ["662f10 d37321 973703 3e0303 460d03 030309 03030a 03030b 030309 030303 150a0a 260f08",
			"df8d54 ffe393 ffef92 ebbb4e ef9420 b75f03 733003 542003 591d03 8c4512 340f08 563724",
			"6a3f22 88927f e7e6c0 eff0b2 efdb7b ffee5e ffe35b f4c44c ffcc69 ffec9d 773e25 4e2916",
			"030303 0a0303 080606 724941 d6ae71 d8d68e e8ffbf ffffca fffff4 c4f1e3 645241 100303"],
		"marks": [30,30,58,45,16,-62,-94,-116,311,14,318,22,10,110,110,97,275,13,291,12,10,46,42,45,32,49,30,34,10,87,89,87,115,18,167,10,10,-113,-154,-170,70,36,84,34,10,33,28,26,
			45,32,42,32,10,46,67,80,102,24,120,21,10,28,41,51,101,19,107,20,10,-36,-61,-59,323,33,324,26,10,-74,-84,-66]},
	"shelf": {"seat": [-3.72,-3.86,0], "deep": 0.02,
		"top": [353.6,1036.6,360,1033.6,365.4,1029.8,371,1028,377,1026,385,1028.4,394,1029.6,404,1027.6,411,1025.4,414,1023.8,430,1022.2,445,1020.6,456.5,1020],
		"foot": [353.6,1037.6,357,1039.8,362,1040.6,370,1040,380,1039,400,1036.8,415,1035.6,430,1034.8,443,1033.6,448,1030.4,452,1025,456.5,1021.2],
		"rows": [0,0.33,0.66,1],
		"wash": ["1d0603 0a0303 6a4027 311304 471e0b 2f1b12 6d3b1f 1c0b05 291109 371a0b 351807 57321c 260d03 280e07",
			"923916 dc8e56 7a5640 633c26 89532f aa7551 321b11 4c2a16 794e31 8f6645 7e5b43 845f42 775236 5c3520",
			"d26835 805f44 7a5a45 886149 8b654d 76523f 66442f 77553b 87644a 8a664b 9e7859 9f7654 83644d 613f27",
			"bf6f44 8e6e58 8c6a56 af8469 936f5a aa8169 b5896a 97745a 6c4c37 433026 684c3c 776153 4d4a4a 241103"],
		"marks": [133,56,151,57,16,44,55,63,261,27,283,28,11,-146,-176,-176,178,38,190,48,21,70,74,72,386,25,384,24,12,79,95,103,47,45,50,36,15,94,95,51,231,34,251,53,13,74,86,93,
			26,69,6,77,12,-221,-230,-212,274,55,333,49,10,41,44,46,172,51,172,46,14,-45,-64,-76,227,30,187,36,12,-173,-179,-142,273,31,253,63,19,-79,-90,-93,306,51,310,64,11,-79,-93,-98,
			262,22,336,13,11,50,58,66,374,40,360,54,14,47,38,25,300,53,311,53,10,32,44,52,85,22,77,59,20,15,19,21,236,38,243,47,11,-60,-71,-77,345,12,376,10,10,38,45,51,
			88,83,92,75,10,-82,-86,-88,228,23,254,27,10,-60,-70,-70,350,7,314,40,13,-11,-16,-20,51,51,10,78,10,-48,-43,-38,381,38,383,33,10,-83,-93,-90,226,65,238,61,10,24,24,18,
			339,50,359,48,10,28,29,25,67,57,81,59,18,12,14,17,288,24,333,48,16,-12,-14,-16,261,52,268,38,16,60,62,55,384,8,404,6,10,26,28,30,107,34,128,36,10,-35,-39,-44,
			339,17,339,19,10,-23,-28,-32,149,42,159,41,10,-25,-36,-52]},
	"hood_top": {"seat": [-3.45,-3.56,0], "deep": 0.02,
		"top": [374,1008.6,380,1004.8,386,1001,398,1001,401,1000.4,407,1002.6,414,1006],
		"foot": [374,1010.8,390,1012.6,400,1013.8,406,1013.2,409,1010.6,414,1007.4],
		"rows": [0,0.3,0.65,1],
		"wash": ["190503 230303 321303 391303 240803 2c0e03 4c3122",
			"7d4622 976134 7b5c3f a47a59 785a44 8d725c 4b3221",
			"9c613d 4d3d34 83664c d2a078 e7b489 664c3b 442f1f",
			"2e0a03 16161e 1c1b23 060914 030511 292930 3b2314"],
		"marks": [115,43,132,42,13,98,100,92,23,37,109,47,10,67,76,78,76,21,155,36,15,-36,-28,-17,39,10,12,25,10,-158,-127,-119,143,41,132,29,16,-119,-149,-151,66,18,62,25,21,20,28,35,
			118,41,115,41,10,-33,-30,-22,10,41,63,49,10,-155,-124,-118,63,20,83,16,11,-34,-38,-44,143,27,132,30,17,-101,-119,-121,95,6,103,1,10,-93,-83,-88,57,34,74,38,10,-11,-19,-25]},
	"hood_face": {"seat": [-3.55,-3.55,0], "deep": 0.06,
		"top": [374,1010.4,390,1012.2,400,1013.4,406,1012.8,409.4,1011,413,1023],
		"foot": [374,1026.4,388,1028.8,398,1030.4,406,1028.6,413,1024.6],
		"left": [1010,374,1026,377],
		"right": [1010,409.4,1024,413],
		"rows": [0,0.33,0.66,1],
		"wash": ["5c3118 080303 080404 110705 1e0f0c 3f3024",
			"442518 281911 0e0303 210e08 120808 0b0303",
			"422211 2c1911 25140a 1e0e08 0e0607 532210",
			"281103 764427 50321d 694b2a 070303 1a0c06"],
		"marks": [99,86,95,73,12,110,110,110,36,32,38,35,10,96,110,110,77,60,112,65,38,-61,-91,-79,11,53,45,59,11,-50,-55,-57,125,6,153,40,15,-137,-107,-85,113,23,94,57,21,52,70,65,
			36,20,63,38,20,-63,-110,-91,107,68,118,74,19,-87,-92,-62,139,44,141,57,16,-104,-78,-44,15,4,30,3,16,-76,-82,-49,75,82,89,67,15,-44,-51,-44,40,64,63,71,10,27,27,27]},
	"hood_side": {"seat": [-3.52,-3.54,0], "deep": 0.05,
		"top": [403.6,1003.6,412,1005.8,420,1009,430,1014.6,438.6,1019.4],
		"foot": [403.6,1006.4,408,1011,413,1024.4,430,1023,438.6,1021],
		"rows": [0,0.33,0.66,1],
		"wash": ["694532 634834 423020 1c0f08 1b0d06 5a2d17",
			"81624c 1b0d09 312217 231813 5a3523 3b1b0c",
			"6c503f 0f0705 140c09 140b09 2e2019 030303",
			"785a4a 0f0907 140303 1d0904 271508 0b0403"],
		"marks": [13,18,17,19,27,-142,-152,-142,58,29,112,53,10,77,74,64,101,54,135,73,11,-89,-85,-76,37,29,43,37,27,-88,-99,-91,4,11,17,3,10,69,86,91,96,44,97,60,24,29,33,33,
			120,67,118,71,16,-65,-75,-69,46,74,85,72,13,-109,-63,-42,60,25,91,32,14,-72,-71,-54,50,59,72,36,19,22,24,31]},
	"stop": {"seat": [-3.7,-3.72,0], "deep": 0.05,
		"top": [446,1031.4,449.4,1026,454,1022.2,458,1019.6,465,1018.4,466,1024],
		"foot": [446,1032.6,452,1036.4,458,1037.8,463,1036.6,466,1033],
		"rows": [0,0.33,0.66,1],
		"wash": ["c9a186 ffcea5 c4ab80 a7aeb8 51331b",
			"967259 665147 523324 35231d 0b0a0a",
			"211615 211513 211613 1a0c0a 130a09",
			"030303 0a0303 301d17 190a08 080403"],
		"marks": [79,11,29,26,20,-221,-221,-212,30,45,34,23,21,-59,-84,-84,50,8,70,22,10,110,110,110,14,41,31,35,20,-154,-163,-151,68,6,56,14,10,97,110,110,61,8,71,27,12,80,67,52,
			44,8,47,17,12,-132,-141,-141,19,32,9,31,10,72,91,93]},
	"far_cheek": {"seat": [-3.966,-3.966,0], "deep": 0.02,
		"top": [752,1012.6,758,1009.4,762,1013,766,1010.4,773.4,1010],
		"foot": [752,1014,756.4,1030.6,760,1034,766,1037.4,773.4,1042],
		"left": [1012,752,1016,755.8,1022,757.4,1028,757,1042,770],
		"rows": [0,0.2,0.45,0.7,1],
		"wash": ["997963 7f6250 d0b492 fffff5",
			"6d503f 291e1c 21140f c3420f",
			"320403 291d19 873b14 230303",
			"2c0703 3a2a22 5c290e 471403",
			"381a09 362013 0c0708 391608"],
		"marks": [59,15,87,13,10,-180,-176,-141,28,35,57,25,12,100,97,73,78,23,85,19,23,-139,-176,-188,54,54,51,88,28,-84,-69,-25,25,15,9,37,23,-145,-171,-182,58,10,57,11,10,66,77,83,
			41,27,71,15,14,-58,-100,-115,80,45,90,126,13,-137,-136,-68,12,15,19,9,10,75,86,86,61,84,58,82,10,80,87,64,25,9,33,23,11,-76,-97,-102,63,90,70,112,13,-56,-43,-1]},
	"far_cage": {"seat": [-3.872,-3.872,0], "deep": 0.04,
		"top": [771.6,1010.4,800,1008.4,829,1005.4,833,1010,838,1032],
		"foot": [771.6,1042.8,781,1044.6,800,1043,814,1041.6,838,1038.6],
		"right": [1005,829.6,1015,832,1038,837.6],
		"rows": [0,0.15,0.35,0.55,0.75,0.9,1],
		"wash": ["fbeed3 fde0b8 ffe1a3 dddcb1 fee19b fff0b8 eee2c3 f9f5e8 fcbb94 b88367",
			"4e210f 71220c a44b2a 631e07 1e0803 290e04 31180f 211410 4c3125 724c3a",
			"270503 74270b 7f2a0f 6d0f03 411305 160303 190903 1b100d 473834 39241e",
			"310903 2c0504 752705 8d2803 340f03 2d1605 2f1c15 190f0d 342019 040c0e",
			"5e1c07 1d0803 49200f 8c3a04 2a0904 120a05 372d2b 180c0a 1c0e0b 100d0d",
			"311306 080303 070403 331707 4e2615 503021 28120b 1d0f08 371d11 090303",
			"190c07 402414 401605 5d3929 1b1619 4c352d 19100b 21150e 422c22 030303"],
		"marks": [218,40,234,41,12,108,110,102,162,102,180,105,19,110,88,48,-6,32,39,27,23,-252,-294,-267,48,23,102,21,10,-207,-235,-204,108,20,225,10,10,-230,-193,-137,11,57,11,44,20,110,97,0,
			152,139,168,137,12,106,103,84,242,56,253,110,31,-147,-176,-178,224,29,225,13,25,-124,-163,-156,161,102,173,97,15,108,110,71,73,145,143,140,12,93,97,83,221,36,230,37,10,95,97,52,
			135,112,175,112,10,-87,-125,-132,91,108,68,117,10,82,88,-16,116,71,118,72,11,87,110,44,116,125,171,122,14,57,75,86,198,17,208,44,13,94,98,93,130,132,169,128,23,-78,-74,-68,
			155,28,158,27,11,110,85,25,173,91,129,107,21,-64,-79,-75,94,122,94,160,21,-47,-62,-54,234,71,236,66,13,92,94,94,114,49,112,58,15,57,64,-13,147,75,174,76,20,53,40,-2,
			165,55,171,61,12,110,82,3,59,145,42,151,11,86,68,29,10,119,15,139,18,-88,-108,-40,202,134,223,130,10,64,63,51,164,138,161,136,15,64,58,27,10,71,11,112,24,-171,-114,-29,
			2,23,50,19,10,91,110,100,225,39,195,72,17,41,41,38,207,14,72,30,17,-98,-187,-213,101,110,74,136,20,-43,-57,9]},
	"far_bar": {"seat": [-3.95,-3.952,0], "deep": 0.03,
		"top": [764.6,1009.4,768,1008,800,1005.4,829.4,1002.8],
		"foot": [764.6,1012.8,768,1012.2,800,1009.4,829.4,1006.4],
		"rows": [0,0.33,0.66,1],
		"wash": ["784c30 4f2725 381a21 ab722a 81680e 83540c 6e3403 844b30 70472b 92624c",
			"b79668 c78b4e 93592c ffd24b dfa426 c98014 d87c10 af6522 ab815d 8d593c",
			"c4b69b ffffd1 ffe6a6 ffd78d ffe496 ffd97b ffe78c ffdb8c fddabf b27c5e",
			"766a6b 292c46 473443 261827 4b3e4d 6b635f 7b6e6e 7b737d 8a8282 755e58"],
		"marks": [13,27,19,42,12,-12,-38,-56,216,7,227,5,10,27,40,67,74,17,155,10,10,-176,-235,-194,126,12,190,7,10,-191,-188,-93,209,8,210,7,10,-54,-65,-72,5,31,10,35,10,25,30,35]},
	"far_shelf": {"seat": [-3.75,-3.86,0], "deep": 0.02,
		"top": [740,1006.2,760,1004.4,780,1002.6,789,1000.8,800,1000.4,806,998.8,812,997.2,817,1000],
		"foot": [740,1010.8,750,1010.8,754,1013.4,757.6,1010,761,1014.2,765,1011.4,778,1007.6,789,1005,800,1004,810,1004,817,1005],
		"rows": [0,0.33,0.66,1],
		"wash": ["1d0f0a 21130b 51311f 593520 2c1003 290e03 291305 030303 241208 030303 341808 e7a985",
			"140303 4e2f1d 543725 724c34 9d7156 8e664e 8e5538 643723 614433 49301c 815436 ebc4b3",
			"35180a 3a1f10 9a7157 7f5f49 6b412a 81614e 8e4b2f 8d4c33 7d6554 89654c 674128 9f5d35",
			"66371e 865536 6d5341 60524a efa663 774a30 6b311c 250d09 6b5245 3c291f 090303 ec944b"],
		"marks": [292,34,296,26,11,74,66,52,37,48,46,42,14,-79,-86,-85,104,53,102,54,10,35,58,70,233,33,240,23,15,-61,-70,-73,283,-1,294,18,13,-26,-50,-74,164,18,192,19,13,-110,-140,-140,
			165,50,162,36,10,17,33,40,76,54,79,60,10,-40,-52,-62,306,27,305,28,10,-148,-148,-117,31,46,67,41,11,-40,-57,-84,171,35,182,35,10,-135,-120,-94,27,52,29,51,10,56,54,29,
			155,38,152,38,10,-57,-51,-46,281,32,287,25,10,-53,-58,-69,3,42,14,43,12,-68,-61,-49,57,59,65,57,10,22,28,33]},
	"hinge": {"seat": [-3.955,-3.998,0], "deep": 0.04,
		"top": [180.6,1063.3,185,1060.4,189,1058.4,200,1056.2,207.6,1054.7],
		"foot": [180.6,1078,186.4,1087.4,191,1088,206,1085.4,207.6,1084],
		"rows": [0,0.1,0.2,0.35,0.5,0.65,0.8,1],
		"wash": ["62300f 675542 c8a78b ffe9bc ffdfac f7bc7b a85510",
			"c56f34 ab734e aa7a61 9e8074 9f867a cbb5ac bc9d8f",
			"6e3911 7f4d2e 73442b 734831 a78072 c3a39a c0aaa7",
			"5d2f0a 8a5939 7e5032 5a331d 523323 be8c76 bd9787",
			"623310 9d6b49 8e5f40 75482d 37251d 5b331e 88533e",
			"693c1c b78560 895f47 936245 2e1a12 623522 684534",
			"6d4a3a 765136 674836 a0765a 37261e 35231d a05937",
			"bd9076 84624f 614739 8f634e 2e1f19 111215 6c321d"],
		"marks": [46,94,60,102,13,49,67,87,-10,91,41,106,43,-39,-51,-65,87,55,111,51,12,24,30,36,15,24,34,19,13,-83,-111,-139,10,15,6,88,15,-43,-61,-96,43,96,37,91,10,56,62,66,
			81,51,102,120,13,-61,-60,-55,69,33,76,39,10,-43,-64,-76,99,99,105,130,10,-112,-91,-74,12,23,39,21,12,-66,-88,-113,60,52,63,83,14,44,55,65,51,96,42,112,10,-43,-66,-92,
			38,28,64,23,10,24,34,41,90,86,94,85,16,63,54,36,2,92,21,111,10,53,70,96,31,94,36,99,10,-61,-71,-77,77,42,87,57,10,70,64,52,75,94,59,104,20,41,25,12,
			40,32,74,34,10,-21,-30,-38,25,13,1,83,18,-25,-34,-56,38,126,48,114,13,37,36,36,70,27,80,35,10,20,21,26,79,55,90,64,10,-53,-66,-72,47,79,7,103,17,13,17,19,
			34,104,93,109,28,-24,-26,-26,63,116,65,125,13,28,24,20,22,126,18,132,10,37,43,57,80,20,72,21,13,14,18,19,100,75,97,65,10,14,19,23,40,18,42,14,10,38,34,30,
			66,32,67,102,10,-36,-41,-51,104,9,81,16,10,-9,-14,-14,61,99,53,101,11,31,41,37,32,35,25,37,10,-10,-12,-19,50,21,74,16,10,-6,-14,-13,42,52,43,70,11,8,10,12,
			74,37,83,81,14,-30,-45,-62,46,101,47,109,10,-57,-63,-55,3,84,16,98,10,-27,-44,-65,80,79,75,124,15,-12,-3,4]},
	"hinge_leaf": {"seat": [-4.005,-4.005,0], "deep": 0.02,
		"top": [189.4,1090.4,203.6,1087.4,205,1088],
		"foot": [189.4,1107.4,191.4,1108.4,197,1107.4,205,1104.8],
		"rows": [0,0.33,0.66,1],
		"wash": ["090504 271308 2d1a0f 030303",
			"110903 5b341b 51301d 050303",
			"1c0d05 53311b 563520 0f0805",
			"663a24 3e2d23 281f18 2f201a"],
		"marks": [50,11,56,69,16,40,49,51,16,57,13,74,16,34,35,37,6,25,7,20,19,64,64,53,27,58,29,57,11,-39,-40,-35,22,38,26,50,10,36,39,45,48,65,19,75,11,41,40,41,
			20,35,18,52,11,-42,-46,-48,-1,22,50,10,12,28,29,30]},
	"hinge_post": {"seat": [-3.994,-3.996,0], "deep": 0.02,
		"top": [184,1087,190,1089.6,209.4,1083],
		"foot": [184,1146,209.4,1146],
		"left": [1087,184.6,1100,188,1110,190,1146,188],
		"rows": [0,0.15,0.3,0.5,0.75,1],
		"wash": ["030303 190f09 030303 0c090b 9b5737",
			"543120 231307 60371f 432c1a 4c2f1a",
			"402013 59331f 503220 4f3828 532b13",
			"251208 733c21 79470f 030303 381b09",
			"221309 3d2010 2b1208 160905 251007",
			"994a26 3a1708 4b210e 231309 0e0907"],
		"marks": [85,104,45,105,30,-221,-233,-181,48,186,27,248,13,67,60,57,98,204,69,226,10,110,110,107,91,10,96,65,11,-171,-164,-132,54,127,52,167,38,-263,-279,-158,84,17,91,84,20,-188,-198,-177,
			82,175,46,188,11,110,110,101,71,28,31,40,19,72,64,52,38,216,27,223,10,61,74,76,38,94,50,93,16,94,110,110,66,199,51,252,16,-155,-148,-92,28,222,22,237,12,-123,-113,-92,
			94,205,97,212,15,72,61,40,88,128,93,172,17,-114,-140,-59]},
}

# The fenders and the lamp housings are painted plate by plate, as the cover paints them.
# A plate is cut to its edges in cover pixels and stands at `seat`: how far forward its top
# and its foot are, and 1 where a quarter roll joins them. It carries a thin wash of colours,
# read across and then down at the heights in `rows`, and over it the marks of the brush: a
# line of four quarter pixels from the plate's corner, its half width in tenths and how much
# lighter or darker it turns red, green and blue, in hundredths.
static func _fenders_paint(kit: Kit, name: String) -> void:
	var plate: Dictionary = FENDERS_PLATES[name]
	var top := _v2(plate["top"])
	var foot := _v2(plate["foot"])
	var from: float = top[0].x
	var wide: float = top[-1].x-from
	var tall := 0.0
	var high := 9999.0
	for p: Vector2 in top: high = minf(high,p.y)
	for i in 9: tall = maxf(tall,_fenders_edge(foot,from+wide*(i+0.5)/9.0)-_fenders_edge(top,from+wide*(i+0.5)/9.0))
	var across := maxi(3,int(wide/FENDERS_STEP+0.5))
	var down := maxi(2,int(tall/FENDERS_STEP+0.5))
	var wash := []
	for line: String in plate["wash"]:
		var row := []
		for hex in line.split(" "): row.append(Color(hex))
		wash.append(row)
	var steps: Array = plate["rows"]
	var inks: int = wash[0].size()-1
	# Every corner of the mesh: where the cover has it, and its colour in the wash.
	var spots := []
	var hues := []
	for j in down+1:
		var v := float(j)/down
		var k := 0
		while k < steps.size()-2 and steps[k+1] < v: k += 1
		var b: float = clampf((v-steps[k])/(steps[k+1]-steps[k]),0.0,1.0)
		var spot := PackedVector2Array()
		var hue := PackedVector3Array()
		for i in across+1:
			var x := from+wide*i/across
			var y := lerpf(_fenders_edge(top,x),_fenders_edge(foot,x),v)
			for turn in 3:
				var left := from
				var right := from+wide
				if plate.has("left"): left = _fenders_side(plate["left"],y)
				if plate.has("right"): right = _fenders_side(plate["right"],y)
				x = lerpf(left,right,float(i)/across)
				y = lerpf(_fenders_edge(top,x),_fenders_edge(foot,x),v)
			spot.append(Vector2(x,y))
			var u := clampf((x-from)/wide,0.0,1.0)*inks
			var q := mini(int(u),inks-1)
			var c: Color = wash[k][q].lerp(wash[k][q+1],u-q).lerp(wash[k+1][q].lerp(wash[k+1][q+1],u-q),b)
			hue.append(Vector3(c.r,c.g,c.b))
		spots.append(spot)
		hues.append(hue)
	var marks: Array = plate["marks"]
	for m in range(0,marks.size(),8):
		var a := Vector2(from+marks[m]*0.25,high+marks[m+1]*0.25)
		var b := Vector2(from+marks[m+2]*0.25,high+marks[m+3]*0.25)
		var soft: float = marks[m+4]*0.1
		var reach := soft*2.2
		for j in down+1:
			var spot: PackedVector2Array = spots[j]
			var step := (spot[across].x-spot[0].x)/across
			if step <= 0.0: continue
			for i in range(maxi(0,int((minf(a.x,b.x)-reach-spot[0].x)/step)),mini(across,int((maxf(a.x,b.x)+reach-spot[0].x)/step)+1)+1):
				var d := spot[i].distance_to(Geometry2D.get_closest_point_to_segment(spot[i],a,b))
				if d > reach: continue
				var press := 0.01*exp(-d*d/(soft*soft))
				hues[j][i] = hues[j][i]*Vector3(exp(press*marks[m+5]),exp(press*marks[m+6]),exp(press*marks[m+7]))
	# Then the plate itself. Each small piece takes the nearest pigment, and its corners the
	# tone that brings it to the wash.
	var points := []
	for j in down+1:
		var v := float(j)/down
		var lean: float = 1.0-sqrt(1.0-(1.0-v)*(1.0-v)) if plate["seat"][2] > 0 else 1.0-v
		var line := PackedVector3Array()
		for p: Vector2 in spots[j]: line.append(kit.point(p.x,p.y,lerpf(plate["seat"][1],plate["seat"][0],lean)))
		points.append(line)
	var shells := []
	var full := []
	for i in FENDERS_INKS:
		var shell := kit.on("fenders_%d" % i)
		shell.part()
		shells.append(shell)
		var coat: Color = PIGMENT["fenders_%d" % i][0]
		full.append(Vector3(coat.r*1.16,coat.g*1.06,coat.b*1.02))
	for j in down:
		for i in across:
			var want: Vector3 = (hues[j][i]+hues[j][i+1]+hues[j+1][i]+hues[j+1][i+1])*0.25
			var best := 0
			var least := 99.0
			for k in FENDERS_INKS:
				var ink: Vector3 = full[k]
				var miss: float = (want-ink*clampf(want.dot(ink)/ink.dot(ink),0.44,1.0)).length_squared()
				if miss < least:
					least = miss
					best = k
			var shell: Shell = shells[best]
			var ink: Vector3 = full[best]
			for c: Array in [[0,0],[0,1],[1,1],[0,0],[1,1],[1,0]]:
				var at: Vector3 = points[j+c[0]][i+c[1]]
				var tone := clampf(hues[j+c[0]][i+c[1]].dot(ink)/ink.dot(ink),0.44,1.0)
				shell.points.append(at)
				shell.normals.append(FENDERS_FACE)
				shell.colours.append(Color((0.71-sqrt(maxf(0.0,0.5041-0.6*(tone-0.44))))/0.3,1.0,0.6))
				shell.grain.append(Vector2(at.dot(kit.view.x),at.dot(kit.view.y))+shell._patch)
	# The plate has a thickness: its edges turn back into the dark.
	var back := -kit.view.z*float(plate["deep"])
	var dark := kit.on("black")
	dark.part()
	dark.sky = 0.3
	for i in across:
		for j in [0,down]:
			var out := kit.view.y if j==0 else -kit.view.y
			dark.quad(points[j][i],points[j][i+1],points[j][i+1]+back,points[j][i]+back,out,out,out,out)
	for j in down:
		for i in [0,across]:
			var out := -kit.view.x if i==0 else kit.view.x
			dark.quad(points[j][i],points[j+1][i],points[j+1][i]+back,points[j][i]+back,out,out,out,out)
	dark.sky = 1.0

# The height of an edge at x, and where the end of a plate stands at y.
static func _fenders_edge(line: Array, x: float) -> float:
	for i in line.size()-1:
		if x <= line[i+1].x: return lerpf(line[i].y,line[i+1].y,clampf((x-line[i].x)/maxf(line[i+1].x-line[i].x,0.001),0.0,1.0))
	return line[-1].y
static func _fenders_side(flat: Array, y: float) -> float:
	for i in range(0,flat.size()-2,2):
		if y <= flat[i+2]: return lerpf(flat[i+1],flat[i+3],clampf((y-flat[i])/maxf(flat[i+2]-flat[i],0.001),0.0,1.0))
	return flat[-1]

# Each fender is one pressed plate: a round roll over the front, a groove, and a flat panel
# below it. At the near end stand the hinge and its hanging leaf; at the far end the front
# leaf of the skirt shows past the curve.
static func _fender(kit: Kit, side: float) -> void:
	kit.page(1 if side > 0.0 else 2)
	var near := side > 0.0
	for name: String in (["near_roll","near_foot","hinge","hinge_leaf","hinge_post"] if near else ["far_roll","far_foot","far_leaf","far_brim"]): _fenders_paint(kit,name)
	# The dark inside, seen in the groove and past the ends.
	if near: kit.cut("black",kit.point(280,1090,FACE+0.17),[190,1066,357,1052,368,1056,373,1118,350,1117,200,1140],0.02,0.0,0.002,0.2)
	else:
		kit.cut("black",kit.point(900,1040,FACE+0.17),[829,1008,972,1008,983,1036,986,1064,850,1074,832,1060],0.02,0.0,0.002,0.2)
		# A torn flap hangs from the leaf behind the track, so that the dark falls straight from its corner.
		var out := Vector3(0,0,-1)
		_hull_flake(kit,"hull_dirt",[950,1062,988.6,1062,990.4,1068,989.2,1071.5,990.8,1075,988.2,1078.5,989.4,1083,986.8,1087,988.4,1091.6,984.6,1093.4,983.4,1098,986.6,1103,983.6,1108,985.6,1113,984,1119,986.4,1124.4,983,1129,984.2,1136,981.4,1143,983,1150,978,1156,950,1150],out,3.300,0.26)
		_hull_flake(kit,"black",[950,1062,988.8,1062,990.2,1068.6,987.4,1072,988,1075.6,983.4,1074,979.6,1078.6,974,1074.6,968,1077.6,950,1078],out,3.303,0.5)
		_hull_flake(kit,"hull_dirt",[972.6,1106.4,978.6,1103.8,984,1106.2,990.8,1108.4,985.4,1110.2,981.6,1113.4,975.6,1112.4],out,3.306,0.46)
		for strand in [[971,1081,976.5,1088,975,1096],[981,1083,984,1090.6],[967,1096,974,1101,977,1099],[981,1117,976.6,1125,978,1133],[969,1111,975,1118],[974,1138,980,1141]]: _hull_stroke(kit,"hull_dirt",strand,0.9,out,3.306,0.40)
		_hull_stroke(kit,"hull_rim",[974.4,1104.4,979,1107,985,1108.6],0.8,out,3.309,0.55)

# Each lamp sits in a dark pressed cup behind an open cage bent from one steel strip.
static func _lamp(kit: Kit, side: float) -> void:
	kit.page(3 if side > 0.0 else 4)
	var black := kit.on("black")
	black.sky = 0.35
	if side > 0.0:
		# Behind it a folded shelf, the driver's hooded periscope with its fairing, and a rubber stop.
		for name: String in ["cage","cage_bar","shelf","hood_top","hood_face","hood_side","stop"]: _fenders_paint(kit,name)
	else:
		for name: String in ["far_cage","far_cheek","far_bar","far_shelf"]: _fenders_paint(kit,name)
	black.sky = 1.0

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

# The lower front of the hull is drawn like the fittings, in cover pixels, but on soft skins:
# a grid laid on the plane n.p = d, pressed and shaded where the painting is.
static func _hull_line(line: Array, x: float) -> float:
	for i in range(2,line.size(),2):
		if x <= line[i]: return lerpf(line[i-1],line[i+1],clampf((x-line[i-2])/maxf(line[i]-line[i-2],0.001),0.0,1.0))
	return line[-1]

# How dark or light a skin is at a spot. Each wash is [x, y, x, y, width, gain]: a soft streak.
static func _hull_wash(at: Vector2, washes: Array) -> float:
	var tone := 1.0
	for w: Array in washes:
		var d: float = at.distance_to(Geometry2D.get_closest_point_to_segment(at,Vector2(w[0],w[1]),Vector2(w[2],w[3])))/w[4]
		if d < 2.4: tone *= 1.0+w[5]*exp(-d*d)
	return tone

# A skin between two lines that run left to right. `bow` rounds it out toward the viewer.
# Folds are [x, y, x, y, depth, width], with a dark crease between two paler lips.
static func _hull_skin(kit: Kit, pigment: String, top: Array, bottom: Array, n: Vector3, d: float, step: float, high: int, sky: float, washes := [], folds := [], bow := 0.0) -> void:
	var columns := [maxf(top[0],bottom[0]),minf(top[-2],bottom[-2])]
	var count := int((columns[1]-columns[0])/step)+1
	for i in range(1,count): columns.append(lerpf(columns[0],columns[1],float(i)/count))
	for line: Array in [top,bottom]:
		for i in range(0,line.size(),2): if line[i] > columns[0] and line[i] < columns[1]: columns.append(line[i])
	columns.sort()
	var pressed := []
	for f: Array in folds: pressed.append([Vector2(f[0],f[1]),Vector2(f[2],f[3]),f[4],f[5]])
	var tones := {}
	var rows := []
	var last := -9999.0
	for x: float in columns:
		if x-last < 0.25: continue
		last = x
		var row := PackedVector3Array()
		for j in high+1:
			var v := float(j)/high
			var at := Vector2(x,lerpf(_hull_line(top,x),_hull_line(bottom,x),v))
			var dent := Shell.pressed(at,pressed)
			var p := kit.cast(at.x,at.y,n,d)
			p += n*(bow*sqrt(maxf(0.0,1.0-(2.0*v-1.0)*(2.0*v-1.0)))+dent/220.0)
			row.append(p)
			var tone := _hull_wash(at,washes)*(1.0+0.42*clampf(dent,-1.6,0.9))
			tones[row[j]] = minf(tone,1.0/sky)
		rows.append(row)
	_hull_lay(kit,pigment,rows,tones,n,sky)
static func _hull_lay(kit: Kit, pigment: String, rows: Array, tones: Dictionary, n: Vector3, sky := 1.0) -> void:
	var shell := kit.on(pigment)
	shell.sky = sky
	shell.shade = func(p: Vector3, _n: Vector3) -> float: return tones[p]
	shell.sheet(rows,n)
	shell.shade = Callable()
	shell.sky = 1.0

# A crisp patch, and a brush stroke that thins out toward both ends.
static func _hull_flake(kit: Kit, pigment: String, flat: Array, n: Vector3, d: float, sky := 1.0) -> void:
	var shell := kit.on(pigment)
	shell.part()
	shell.sky = sky
	var cut := Geometry2D.triangulate_polygon(PackedVector2Array(_v2(flat)))
	var p := []
	for i in range(0,flat.size(),2): p.append(kit.cast(flat[i],flat[i+1],n,d))
	for i in range(0,cut.size(),3): shell.tri(p[cut[i]],p[cut[i+1]],p[cut[i+2]],n,n,n)
	shell.sky = 1.0
static func _hull_stroke(kit: Kit, pigment: String, flat: Array, px: float, n: Vector3, d: float, sky := 1.0, blunt := 0.0) -> void:
	var count := maxi(5,flat.size()+1)
	var path := Shell.even(_v2(flat),count)
	var was := path.duplicate()
	for i in range(1,count-1): path[i] = was[i]*0.5+(was[i-1]+was[i+1])*0.25
	var shell := kit.on(pigment)
	shell.part()
	shell.sky = sky
	var held := []
	for i in count:
		var side := (path[mini(i+1,count-1)]-path[maxi(i-1,0)]).normalized().orthogonal()
		var half := px*maxf(blunt,pow(sin(PI*(i+0.15)/(count-0.7)),0.7))
		var a := path[i]+side*half
		var b := path[i]-side*half
		held.append([kit.cast(a.x,a.y,n,d),kit.cast(b.x,b.y,n,d)])
	for i in count-1: shell.quad(held[i][0],held[i+1][0],held[i+1][1],held[i][1],n,n,n,n)
	shell.sky = 1.0
# A wrinkle: lit along one side, dark along the other, melting into a ground of tone `sky`
# and dying away toward both ends.
static func _hull_creases(kit: Kit, pigment: String, lines: Array, px: float, n: Vector3, d: float, sky: float, lit: float, dark: float, washes := []) -> void:
	for line: Array in lines:
		var count := maxi(5,line.size()+1)
		var path := Shell.even(_v2(line),count)
		var was := path.duplicate()
		for i in range(1,count-1): path[i] = was[i]*0.5+(was[i-1]+was[i+1])*0.25
		var tones := {}
		var rows := []
		for i in count:
			var side := (path[mini(i+1,count-1)]-path[maxi(i-1,0)]).normalized().orthogonal()
			if side.x*0.4+side.y < 0.0: side = -side
			var live := sin(PI*(i+0.1)/(count-0.8))
			var ground := sky*_hull_wash(path[i],washes)
			var row := PackedVector3Array()
			for j in 4:
				var at: Vector2 = path[i]+side*px*[-1.7,-0.5,0.5,1.8][j]*(0.35+0.65*live)
				row.append(kit.cast(at.x,at.y,n,d))
				tones[row[j]] = minf(1.0,ground*(1.0+live*[0.0,lit,-dark,0.0][j]))
			rows.append(row)
		_hull_lay(kit,pigment,rows,tones,n)
# Pinholes, scabs and rivets lost to rust: [x, y, radius].
static func _hull_pits(kit: Kit, pigment: String, spots: Array, n: Vector3, d: float, sky := 1.0) -> void:
	for s: Array in spots:
		var flat := []
		for k in 7:
			var u: Vector2 = Vector2.from_angle(TAU*k/7.0+s[0])*s[2]*(1.0+0.28*sin(2.3*k+s[1]))
			flat.append_array([s[0]+u.x*1.15,s[1]+u.y*0.9])
		_hull_flake(kit,pigment,flat,n,d,sky)

static func _hull(hero: Node3D, root: Node3D) -> void:
	var kit := _hull_kit(hero)
	for side in [1.0,-1.0]:
		_fender(kit,side)
		_lamp(kit,side)
	_lamp_glass(root)
	kit.page(0)
	_hull_strip(kit)
	_hull_nose(kit)
	# Deck, sponsons and the walls behind the skirts close the body in black.
	var black := kit.on("black")
	black.sky = 0.22
	black.slab([Vector2(-3.74,1.318),Vector2(-3.30,1.325),Vector2(3.70,1.325),Vector2(3.80,0.60),Vector2(-3.05,0.60),Vector2(-3.05,1.16),Vector2(-3.74,1.16)],-1.098,1.098,0.01)
	for side in [1.0,-1.0]:
		black.slab([Vector2(-3.42,1.310),Vector2(3.70,1.318),Vector2(3.70,1.02),Vector2(-3.42,1.02)],1.098*side,1.760*side,0.01)
		# These reach the ground, so no lit wheel shows in the black under the hull.
		black.slab([Vector2(-3.62,1.04),Vector2(3.70,1.04),Vector2(3.70,0.02),Vector2(-3.52,0.02)],1.098*side,1.130*side,0.01)
	black.sky = 1.0
	_skirt(kit)
	_hull_clods(kit)
	kit.emit(root,"Hull")

# Where the near track leans away it would bare the wheel it runs over. Wet clods hang there
# instead, a dark tangle with the fire along a strand here and there, and a hem of torn mud
# hangs from the skirt above it and shades the track's head.
static func _hull_clods(kit: Kit) -> void:
	const OUT := Vector3(0,0,-1)
	kit.plate("black",Vector3(1.55,0.55,-3.650),OUT,[229,1148,236,1159,247,1169.5,268,1191,290,1213,305,1234,307,1302,238,1302,228,1220],0.004,0.0,0.001,0.5)
	# Scraps at the skirt's corner, lighter toward the dust, so that the black has no straight edge.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1988
	for i in 16:
		var down := rng.randf()
		var off := rng.randf_range(-13.0,20.0)
		var at := Vector2(lerpf(190.0,201.0,down)+off,lerpf(1140.0,1176.0,down))
		var size := rng.randf_range(4.0,9.0)
		var many := rng.randi_range(3,5)
		var turn := rng.randf()*TAU
		var scrap := []
		for k in 2*many:
			var p := at+Vector2.from_angle(turn+PI*(k+rng.randf_range(-0.3,0.3))/many)*size*(rng.randf_range(0.35,0.6) if k%2 else rng.randf_range(0.8,1.3))
			scrap.append_array([p.x,p.y])
		_hull_flake(kit,"hull_dirt" if i%3 else "hull_crust",scrap,OUT,4.03,lerpf(0.95,0.22,clampf((off+13.0)/28.0,0.0,1.0))*rng.randf_range(0.6,1.15))
	# Its borders, as places down the page and across it.
	const LEFT := [1139,207,1160,203,1180,200,1200,198,1230,200,1260,204,1306,212]
	const RIGHT := [1139,235.5,1150,241,1162,247,1177,252,1192,265,1208,281,1224,293,1241,299,1257,300,1306,300]
	# The skirt's lower edge, and how far the hem hangs down.
	const FOOT := [205,1142.5,214,1141.7,228,1137.9,250,1132.3,275,1129.1,300,1126.5,330,1123.7,352,1121.5,366,1119.5,374,1118.9]
	const SAG := [211,1152,228,1156,240,1156,262,1153,285,1153,310,1157,340,1165,371,1169]
	var tangle := func(u: float, v: float) -> Vector3:
		var y := lerpf(1139.0,1306.0,v)
		return kit.cast(lerpf(_fenders_side(LEFT,y),_fenders_side(RIGHT,y),u),y,OUT,3.660)
	var strips := [_tail_tones(tangle,[
		"170b0600 160a0616 1409054a 12070497 0f0603e6 0a0302ff 050101ff 060101ff 090201ff 0d0302ff 1d0a04ff 1d0904ff 1a0a05ff",
		"1b0a0500 15080322 0702016f 0b0302cf 110504ff 160705ff 170705ff 160603ff 1c0804ff 1b0804ff 160706ff 1e0c09ff 200c07ff",
		"180a0500 220e071b 210c0761 1f0b05c4 140705ff 0f0605ff 0e0504ff 0c0403ff 1e0b06ff 411b0dff 411c0fff 38180dff 281109ff",
		"32170d00 23110b1c 1d0f0a63 1d0d08c4 230e08ff 2a120aff 230f09ff 110603ff 1b0a04ff 281009ff 27110bff 120805ff 1e0c06ff",
		"3f201200 391d102b 371a0f88 27110aea 1f0d08ff 140805ff 110806ff 100604ff 2b0e06ff 240b06ff 190905ff 240b06ff 1e0a06ff",
		"401f1100 3e1e114f 33180ed0 2b120aff 1a0d09ff 130a08ff 24110bff 200a06ff 190804ff 1a0906ff 1a0a05ff 27120bff 1a0906ff",
		"59301d00 582c1974 391c0ffd 24110bff 190d09ff 37150bff 260e08ff 200b07ff 200c07ff 1f0b07ff 0e0403ff 130706ff 120705ff",
		"4c261600 4e2a1a7c 381d11ff 422113ff 2f160cff 260f09ff 27110aff 250e08ff 1b0b07ff 0c0403ff 170503ff 140605ff 090202ff",
		"371d1200 2e170e72 27130bfc 2f150cfc 33160bfe 36170cff 37170cff 230e08ff 240e08fd 1a0a06fb 1a0a08fa 0e0404fa 0b0303fb",
		"3a1c0d00 4c241338 35180b74 2d140974 2d160c78 23110a7d 2611097f 270f087c 240e0777 210f0a71 1f0e086f 1e0d096f 0f050471",
		"6f371b00 582b1500 4a220f00 36160a00 30140a00 2c140a00 1f0e0800 210f0a00 250e0800 220d0600 220e0700 160b0700 0d070400"])]
	for text: String in [
		"6c2f18 268.3,1205,268.4,1208,267.5,1210.9", "682713 234.7,1169.1,237.4,1172.5,238.6,1176.9",
		"30160c 270.4,1301.5,274.4,1299.8,279,1301.5", "502916 284.3,1289.9,288.2,1286,293.2,1283.5",
		"3a180b 242.8,1193,244.4,1197.9,247.8,1200.7,251,1204,253.5,1208.8,256.1,1213", "4c1e0e 204,1169.8,204.6,1174.4,205.4,1179.4,205.3,1184.2",
		"3e150a 212.8,1149.4,215.3,1146.1,218.4,1143.4", "33150d 288.7,1228.9,286.1,1225.6,284.5,1221.9",
		"491a0d 257.6,1193.1,257.4,1197.6,256.1,1201.9", "562a18 199.7,1259.6,204.9,1259.1,209.5,1262.4,213.5,1266.2,218.8,1266.3,223.9,1268.8,227.9,1272.7,232.3,1275.5",
		"4e2616 245.9,1191.3,250.2,1190.2,253.7,1187.4", "4a1e0d 203.9,1166.2,201.9,1161.7,204.3,1157.7",
		"30190f 237.2,1225.7,242.8,1222.1,248.4,1218.8", "5f2d19 201.5,1218.5,204.9,1219.9,208.5,1217.8",
		"432b28 237,1157.5,238.5,1160.3,239.9,1163.1", "572513 235.6,1251.5,233.4,1257.4,236.8,1261.5,239.4,1255.9",
		"72361b 199.6,1287.4,202.2,1282.2,206.4,1282,211.3,1284.9,214.2,1290,215.7,1296.1,218.4,1301", "3c1a0d 224.2,1207,227.2,1203.5,229.6,1199.7",
		"2c130a 213.1,1211.4,218.4,1212.4,219.8,1218.7", "431a0e 259.3,1254.3,260.4,1257,261.1,1260",
		"6d3a1d 199.9,1299.7,202.5,1299.5,205.1,1299.1", "2b1009 221.6,1158.2,223.8,1156.4,226.7,1156.4",
		"3d1b0f 256.4,1301,259.6,1295.9,265.3,1293.8,271.5,1292.9,275.7,1290.3", "421c11 274.8,1285.3,278,1285.6,281.2,1285.6",
		"4c271a 201.9,1276.4,204.7,1272.8,209.5,1272.6,211.5,1268.8", "431e11 223.6,1239,224.9,1235.7,227.7,1233.7",
		"5a2a15 211,1233.7,215.6,1232.5,219.4,1229.8", "3b1b0f 287.9,1291.4,291.6,1292.7,293.8,1296.1",
		"4a1e0f 259.4,1283.6,261.8,1281.6,263,1278.9", "5c2715 215.3,1228.4,217.8,1225.1,219.6,1221.4",
		"36120a 250.7,1240.1,254.8,1236,255.3,1230,254.8,1224.1", "4d2314 246.1,1301.7,244.6,1296.5,239.3,1294,235.5,1288.9,232.4,1283.8",
		"4c2012 233.3,1265.1,237.3,1269.4,242.3,1272.3,248.3,1271.9,253.4,1274.1", "5a301e 222.1,1264.4,226,1263.1,230.1,1262.3",
		"32170e 241.4,1235.4,243.7,1230.5,244.5,1225", "411b0f 243.2,1258.5,247.5,1255.5,251,1251,253.7,1246.8",
		"3a190f 214.5,1189.7,216.3,1186,217.8,1182.1", "5f2b15 201.2,1289.8,205.4,1292.7,211,1291",
		"4d2316 202.7,1215.6,205,1214.6,207.5,1215.2", "643923 210.1,1256.9,211,1254.4,212.4,1252.2",
		"502718 225.8,1260.4,227.3,1256.6,230.5,1254", "4a2717 201.4,1202.2,207.1,1204.5,213.3,1207.1",
		"2b0f08 280.1,1233.3,282.5,1231.9,284.7,1230.5", "2b1610 235,1198.4,237.6,1197.9,240,1196.8",
		"38150b 263.2,1284.5,267.3,1286.2,270.4,1289.4", "32140d 255,1263.2,258.5,1264.4,262.2,1264.6",
		"2b0f07 269.3,1216.3,271.9,1218.4,275.7,1217.8", "2e130b 267.1,1273,270,1274.9,273.2,1276.4",
		"301309 263,1252.8,266.8,1249.8,268.9,1245.2", "2a0f09 261.3,1222.9,262.9,1227.6,265,1232,270.1,1232.4,273.2,1229.7",
		"4a1e10 243.9,1261.6,247,1262.9,250.2,1263.2", "4c1b0e 238.3,1243.5,239.7,1241.5,240.2,1239",
		"532111 225.9,1296.8,228.2,1293.7,231.9,1293.5", "291209 236.7,1186.5,240.3,1183.6,243.4,1180.1",
		"2c0f09 272.5,1236.5,272.8,1241.9,275.6,1247.3", "472010 248.5,1282,249.3,1279,249.7,1275.9",
		"672e18 218.1,1287.8,219.7,1292.1,220.7,1296.7", "441d0e 223,1291.6,226.8,1288.8,228.4,1284",
		"4b2010 222.1,1224.6,225.6,1227,229.3,1228.9", "300c06 286.4,1252,287.3,1254.7,287.9,1257.3",
		"331209 207.6,1174.5,212.2,1172.7,216.4,1173.5", "290e07 285,1265.8,286.4,1263.5,287.2,1260.9",
		"36170b 259.1,1268.4,261.3,1269.7,263.1,1271.8", "37160c 212.3,1176.9,212.7,1180,214.7,1181.7",
		"3b1c0d 230.1,1299.2,233.6,1298.1,237,1296.8", "3c1c11 212.1,1218.6,214.2,1220.2,216,1222.1",
		"4b2313 212.8,1242.6,217,1245.3,221.1,1248.4,224.3,1252.3", "34170c 249.2,1284.9,254,1288.5,259.4,1291.5",
		"22100a 233.3,1200.9,233.8,1204.5,235.2,1207.8", "1a0a06 206.7,1165.4,209.3,1163.5,212.1,1162.4",
		"472315 207.5,1277.9,212.6,1275.6,217.8,1277.5", "9e3e1c 252,1202.4,255,1208.6,256.6,1214,255.8,1221,257.4,1229,255.6,1237",
		"925234 258,1197.4,262.4,1201,266.4,1206,267.6,1212.4"]:
		var flat := text.get_slice(" ",1).split_floats(",")
		strips.append(_soft_stroke(kit,flat,1.5,Color(text.get_slice(" ",0)),OUT,3.664))
	var foot := PackedVector2Array(_v2(FOOT))
	var sag := PackedVector2Array(_v2(SAG))
	var hem := func(u: float, v: float) -> Vector3:
		var x := lerpf(211.0,371.0,u)
		return kit.cast(x,lerpf(_height(foot,x),_height(sag,x),v),OUT,3.975)
	strips.append(_tail_tones(hem,[
		"130a0600 090301ff 0c0402ff 442011ff 542813ff 2b1209ff 230d06ff 120603ff 160905ff 100704ff 210f07ff 220d05ff 160906ff 190b0aff 1d0e0cff 150807ff 140707ff 0c0403ff 130705ff 150907ff 110704e6",
		"130a0600 0c0402ff 170703ff 452213ff 5b3019ff 66351dff 3c1b0dff 120705ff 1d0d08ff 1d0d08ff 28130dff 1c0c08ff 150907ff 120707ff 160908ff 1b0a09ff 140807ff 110605ff 120604ff 1b0a06ff 140905a6",
		"13090500 0b0302ff 260c05ff 251009ff 31180dff 63341eff 3d2013ff 0f0606ff 0f0605ff 190a08ff 1c0e0dff 100605ff 100606ff 0e0606ff 170907ff 170a09ff 1a0c0aff 100504ff 130705ff 140604ff 1a0b07a6",
		"14090500 090201dd 280c05e2 1c0804e3 160704df 1e0d08d9 21100ad3 1c0f0dd0 100705cf 1b0b09d1 160908d4 1e0a09da 1a0b09de 170a09df 1b0c0add 1b0c0ada 1c0e0dd8 0e0505d9 100404dd 250c09e0 16070591",
		"11070400 0a020254 1b080356 1a070356 16070554 190a0850 22120f4c 23161449 1c110f48 2c181547 2414124a 311a194f 25131254 26161557 25151457 25131156 2c161256 1e0d0c58 0e03035b 1305055c 1e0a063b",
		"0b040300 0f040300 16060300 16070500 2b191600 311d1b00 44323100 3c2f2d00 4a373600 442d2a00 402d2c00 48333200 2c181500 2c181500 24141200 2c151200 25131100 26151400 190a0900 0b010300 0d040400"],[
		"hpplcd87666077dfdgdefchc9bb89cee969fha9beiljgcbfhhghhhffggdf50hgiil96jiiiiiijjjjiiiihh82iiiiiiiiikigh",
		"hosi48654320030daad5d77b000350025103870017hhc404effcacgghg3i00iiiiia4iiiiiiiiiijkkjigff71iiiiiiinmjc9",
		"eqsbg754210006hkjjijkkmja0000agd58ekjllfcfhh9a8jkllmmnppppkiiiiiiiiiiiiiiiiiighghghhikkiiiiiiiiihmf0a",
		"csmcql4241003lspnmmmmnppk237enrja8hnnqtqnquvfhfhiklkjjiiijjiiiiiiiiiiiiiiiiiihhkliiijnoliiiinniiigi1c",
		"aqggzn314230hrqonmlkklmnnjlllnmj70cjjlnnkmpskjijjkkkjiihigfiiimmiiiiiiiiiiiirpnnmciiilmiiii9gkni7iiih",
		"8o8pzm3012d7oqgjnnlkkkkmoopqpmjg009ghllkijiiijjkjkmnnnljebbikmmoiiiiiiiiiiiiefeeec400iiiiii006fmqiiif",
		"4jfvw82001jmqmablpkhjkkmnopqrpj7005aeljhhggfbfjkkkkjjkgc538mkjjjjiiiiiiiiiefffcbbi452fiiiisliiimlmljg",
		"0clzn72001irqia8hnf9emmlnnpqrqj40006bkiffecmiejkkkifffca449ojihddoiiiiiiijjgfjjniiii9fnoppj8001llklij",
		"06uyb71001hsrf9acf71aomhekpqrsl6001cekgbbcbojejkkkjfgfedbcbdbeheagjbiiiijjjhghffgiiccdmjgiii003gilmfi",
		"00yw482001jtvj79a9305lj80bosttm901chijd5bdc97fjjjkkigeeeefhf7bggfea6ciihijihilnolkkgkhbdiiiiuti4358dj",
		"06zs592000mtxp489731289100hsuqig04gkkha5cfa57gjjjjihedegffknhgfegecfjkhfjjiijkkkihhfdj968dkloqk0037di",
		"0bzo6a3000nvup5797687114535psldid09hlic8cfdibhiiihfeeeghghhgjlkklkjolhhiklljihjjijjjcde52dkllnoka6dfl",
		"0eym6b3000kxvn67abbhh66cdc8jne8hmd9ionkhkhlrfihhhfeefhhiijligijjiiiiiggiinkffgijkkllhae82akjgjmmomiii",
		"0gvk6b4000btzrbd9agnmcbdfe9bd7aghnoqrpkgfedchigedcccghghiimiffdiiiiiiigiiifdfghhiijjfcac13efglnlmiii7",
		"adqk6b40300czztk78dmoieeffcc32bg5fnonh700ccaiigfdbbchhgghjmhgfedifiiijiiiigggihiiiiiiged41aeionfhkb9i",
		"gdmj8a546123qzyk3549gheeeda005ch605a90000fedjihgfcbdjhghjlligifgggffhijjijkkkkiiiilmmljf717ehiiiedcbf",
		"ggii8a58acnacrra00006bdeed9337dhb53479bbejhhmkjiheegjiiijlkiiiiiihhhhijjhikkkiiiiklkjihd937afbdmjd9fr",
		"ggih68accgqe288000004bdefea658dgffffghhhhfgjmlkihggghhhhijkiiiiiijjiiikkgfgggfimjiigedcbcb5bm7chikkno",
		"ffji87egefja4g5000108eghhifbacfjkkkjjjiiiijlnjijihhhhhhhikliiiiiklnighjjgdeeegjjkqspnopqyzi5037dgiife",
		"cbkj99gkhaa5lzg00147dikkhjhfefilmmmljihiklllljhjjiiiiiijjkliilllkonhgfhhgdeefhgfb76dllmlmpoc01afiifbd",
		"94ll9bjnkmj4rzi5878chkmmiiigghknnnmkhfgjkkkkjigiiijjjikjkkkjjjjjijjjicdge9mniiiiiiijjiiihhig11aihdeef"]))
	# What hangs out of it toward the hull: [half its width, colour, path].
	for scrap: Array in [
		[5.4,"2c1816",[356,1125,360,1128,361,1131]],
		[5.2,"291613",[349,1136,352,1137,355,1137]],
		[4.2,"24110e",[361,1133,365,1133,369,1134]],
		[4.4,"431c15",[355,1141.6,360,1143.4,364,1147,368,1151]],
		[2.9,"66361f",[321.2,1127.4,324.4,1127.2,328.4,1127.6,332.6,1127.4]],
		[3.6,"683720",[327.8,1126.8,327.4,1129.2,326.4,1132,325.4,1135]],
		[2.5,"603118",[308.4,1130,311.6,1128.6,315.6,1129.4,319.4,1132]],
		[2.8,"412317",[312,1132.4,315.6,1132.8,319,1135.4]],
		[2.6,"5c311a",[327,1134.6,323.6,1135.6,321,1138]],
		[2.9,"4d2513",[321.4,1136.8,320.4,1139.6,321.4,1142.6]],
		[2.2,"4d170d",[312.2,1147.4,314.6,1145.8,317,1146,318,1149]],
		[3.8,"66331b",[351,1127.2,353.8,1124.8,357,1123.2,359.6,1123.4]],
		[2.5,"6d371e",[353,1122,357.4,1121.6,360.8,1124.2,362.2,1127.4,362,1131]],
		[2.6,"4f2717",[347.2,1135,350.2,1133,355,1131.8]],
		[2.3,"442011",[361.2,1137.8,364.6,1137.4,368.4,1138.2]],
		[2.8,"592c18",[351.4,1142,354,1140.8,357.6,1141,361.2,1143.4]],
		[2,"4f2213",[365,1152,367.4,1150,369.8,1148.6]],
		[1.8,"421e12",[368.4,1161.4,371,1157.6,373.2,1153.8]],
		[1.9,"341d17",[333,1136.8,337,1137.6,342,1137.4]]]:
		strips.append(_soft_stroke(kit,PackedFloat64Array(scrap[2]),scrap[0],Color(scrap[1]),OUT,3.979))
	# The skirt's dark foot and the track's rear corner are lost in the dust that rolls by.
	var lost := func(u: float, v: float) -> Vector3: return kit.cast(lerpf(84.0,384.0,u),lerpf(1156.0,1348.0,v),OUT,4.06)
	strips.append(_tail_tones(lost,[
		"a65d3500 97543000 894b2c00 7a432700 6c3a2200 6e3a2000 703b2100 67371f00 5a2f1b00 4e291700 46251400 3b1d1000 180a0600 12070400 14070500 1c0c0800 29171400 37242200 3f2d2b00 422e2d00 422c2a00 3f292700 38242200 2f1c1a00 27151400 23121000 1d0d0c00 16080700 15060500 14070500 16090600",
		"a55e3600 9c573200 94522f00 88492b00 7e432600 7a402300 763e2300 6e3a2100 62331d00 572e1b00 4f2b1900 3f201104 1e0c0705 15080504 13070501 1c0c0900 2d191500 37232000 402b2900 48302d00 4c312d00 49302c00 412a2700 38242100 301d1c00 2a171600 25131100 1b0c0b00 13060600 13070500 170a0600",
		"a55e3700 9f593300 98533000 904e2d00 8e4c2a00 88482800 7b412400 753e2300 6c3a2100 63362000 5b311d00 43221318 28110a1d 1d0c0718 1709060a 1d0c0700 26110c00 26130f00 2c191500 3b211c00 44292400 442b2800 422c2900 422c2900 3c282600 33211f00 2e1b1900 25121100 170a0800 15090700 1a0c0700",
		"a55e3700 a15b3500 9a553100 99532f00 9a522d00 944e2b00 86482900 7c422500 743e2300 6d3b2200 5e331e00 44221339 2d150c45 230f0938 1c0b071b 1b0b0603 1d0c0700 1a0b0700 1f0d0900 2b140f00 351e1a00 3c272500 422d2a00 452f2c00 422e2b00 3c282600 36221f00 2d181500 200f0c00 190c0800 1c0d0800",
		"a05b3500 9e5a3600 9a553100 9a543000 9e542e00 9b522d00 914d2c00 86472800 7c432600 76402600 62351f00 46241460 33190e75 26110b5e 1d0d0832 190b070c 190b0600 190a0600 1a0a0600 1e0c0800 25131000 321f1c00 39262400 3b272400 3b282500 3a252200 38211c00 31191500 27130f00 1c0d0a00 1c0d0800",
		"a0593200 9b563200 96522f00 98522e00 9e542f00 9e542e00 96502d00 8e4c2b00 84482a00 7a432800 66382100 49251588 361b0fa7 27120b87 1b0c074f 1509061c 16090603 19090500 1b090500 1d0b0700 23100b00 2b191600 34232100 3c282500 3f292500 3e272200 3a211b00 311a1500 2a151100 23110d00 200f0a00",
		"a2572e00 9b532e00 944f2c00 98512d00 9d532e00 9d532d00 9a522d00 96512e00 8a4b2c00 7b442900 67382100 4d2817ab 391c10d3 2b140caf 1f0e086f 170a072d 160a0706 18090600 1a090500 1d0b0700 220f0a00 27151100 311e1b00 3d272400 432b2600 43292300 3d231d00 341c1600 2f191300 2e181100 2a150e00",
		"9d522b00 98502c2d 954f2c22 9b522d07 9d522d00 9c522d00 9d542f00 9a522f00 8c4c2c00 7a432900 67382203 512a19c4 442113f1 371a0ecb 29130b82 1e0e0935 1b0c0806 1a0a0700 1a090600 1a090600 1c0b0800 200f0b00 29151100 311c1800 39211d00 3f252000 3b221c00 331c1500 2e171000 31180f00 33191000",
		"9c522d00 9a532fad 99532fee 9d542fbe 9d532f80 9b522e52 9a522e42 944f2c4a 85472967 7540269b 653721d6 572e1bf9 4f2817fb 411f12d0 2d150c80 24100a33 230f0905 1f0c0800 1c0a0600 19080500 17080600 1d0d0a00 27141100 2e1a1700 37201c00 41262000 3e241b00 351d1400 2c160f00 31170e00 3e1d1200",
		"9f552f00 a15832ae a25933ff a15732ff 9c542fff 98512dff 904d2cff 89492aff 7e4428ff 723d24ff 65351fff 5a2f1bfd 522a18df 4422139a 32190f45 2a130c0e 28100a00 240e0800 1e0b0700 18080500 16070500 16090700 1a0e0c00 23131100 2d1a1600 351f1900 371f1600 351c1300 331a1100 381b1100 3d1d1200",
		"9e553000 a35933ae a45b35ff a15833ff 9b532fff 934e2cff 88492aff 814528ff 794026ff 713b23ff 66341eff 592d19fd 4c2716de 4221139d 3a1d1150 35180e16 2e140b00 27100900 1e0c0700 17080500 14060400 11060500 13080600 1a0c0900 23100b00 24120c00 29140d00 2b140d00 2c140c00 2d150d00 26110b00",
		"914d2b00 95512e8e 975330e2 9b5431f1 99522ff7 8f4d2bfb 884828fe 824425fe 783f23fb 733b21fc 6c361dff 5c2e18ff 482414ec 3b1d11b4 371b106c 36190e29 34160c01 2b120a00 200d0800 190a0600 14070500 11060400 15080500 1c0b0700 220f0900 26110a00 2a130b00 2a140b00 25100900 1f0d0700 180a0600",
		"84462600 86482850 8a4b2b96 93502ea9 95502daa 8e4d2bab 8c4a28b5 874625ba 7e4021a9 7a3c1eed 73391cff 643018ff 4e2613f8 3a1c0fc6 2f160c7e 2d140b35 2d140b02 2a120a00 220e0800 1c0b0700 17090600 12060500 13060500 18090600 1d0c0700 220f0900 24110a00 22100900 200e0800 1c0c0700 170a0600",
		"7b412200 7d422314 7f44263d 88492951 8d4b294b 8c4a2741 8d492641 87452340 8241207b 813f1ed8 793c1cfe 6a3318ff 542814ff 442111dc 381a0d96 2f150b49 2b140b08 27110a00 230f0800 1e0d0800 190b0700 14080600 12070500 15080500 1a0b0600 1a0b0700 190b0700 190b0700 1f0e0800 22100900 1f0f0800",
		"6f391d00 743c1f00 733b1f00 783f2200 773d2000 7b3e1e00 783b1d00 753a1c28 74391b7d 753a1bc3 70381bf4 633119ff 592c16ff 532814f3 452010bc 36180c70 2e150b23 27120a00 24100900 200e0800 1b0c0700 160a0600 13090500 1a0b0701 1f0d080b 1c0c0706 1b0c0701 1b0d0800 23110a00 32190e00 381d0f00",
		"66331a00 68351b00 60311900 562d1800 5d301900 60301700 5b2d1505 5d2d1437 5f2e157b 5b2d16b3 5b2d17e1 5a2d17ff 5e2f18ff 5e2e17fe 4c2412dd 36180c9c 2d130a51 29120a2a 2611091d 240f0805 200e0800 180b0600 160b0618 1f0f084c 26120a64 27110a47 27120a22 2c160d0d 361c1003 47261500 502b1700",
		"66331b00 62311900 5a2d1800 562c1800 552c1700 532a1500 52291301 55291323 56291360 5328149a 522915cc 552b17f6 5b2f18ff 5c2f18ff 4e2713f4 3a1b0dc2 35170b94 35180c95 32170c92 30160b83 2b140b6a 23110969 2311098e 28150baf 2f170db8 34190d8c 3c1d0f56 4624142c 4d2a1710 522c1801 552e1900",
		"66351d00 68351b00 67331a00 60301900 592d1700 532a1500 53291300 57291302 57291425 5529156a 532916b2 542b17e8 572e19ff 572e19ff 512915fe 492312f7 482110f7 462010f6 421f10f7 422010f7 3e1f11f5 391e10f3 3c1f11f5 3e2011f8 3c1e11f4 432112c8 51291687 572e194b 582f1a1e 58301a03 5b311a00",
		"6d382000 71391e00 71391e00 6a361d00 63321a00 60301800 5f2f1900 5e2e1700 5c2d1702 5a2d183a 592d188b 582d18be 59301bcf 5b301acf 5a2e18cf 5a2d17cf 5b2c16cf 542914cf 4d2513cf 4f2814cf 4f2916cf 4d2917cf 512b19cf 522b19cf 502918cf 562d19bd 60331c87 63341c4c 5f331b1f 5c321b03 5f331c00",
		"783e2300 7d402300 7f422500 773f2400 6e381e00 6c351c00 6e371e00 69351d00 65341c00 65341c00 65341b00 64341c00 61341d00 62341c00 64331b00 69351c00 68351c00 60311900 5a2e1800 5c301900 5c311a00 5a301b00 5e331d00 64362000 66372000 67382000 6b3b2200 6f3d2200 6d3b2100 6b3a2000 6d3b2000"]))
	_melt(kit.hero.cover_hull,"TrackVeil",strips)

# One stroke with soft sides, as a strip for `_melt`: it thins out towards both ends.
static func _soft_stroke(kit: Kit, flat: PackedFloat64Array, px: float, tone: Color, n: Vector3, d: float) -> Array:
	var count := flat.size()
	var path := Shell.even(_v2(Array(flat)),count)
	var clear := Color(tone,0.0)
	var out := []
	for i in count:
		var side := (path[mini(i+1,count-1)]-path[maxi(i-1,0)]).normalized().orthogonal()*px*lerpf(0.35,1.0,sin(PI*(i+0.5)/count))
		out.append([[kit.cast(path[i].x-side.x,path[i].y-side.y,n,d),clear],[kit.cast(path[i].x,path[i].y,n,d),tone],[kit.cast(path[i].x+side.x,path[i].y+side.y,n,d),clear]])
	return out

# The brow: a narrow plate between the lamps, leaning back into the light. It is pink and
# clean beside the near lamp, brown and crumpled toward the far one, where it rounds off.
static func _hull_strip(kit: Kit) -> void:
	var n := Vector3(0,0.4988,-0.8667)
	var d := n.dot(Vector3(0,1.246,-3.924))
	kit.on("hull_hollow").slab([Vector2(-3.930,1.184),Vector2(-3.900,1.25),Vector2(-3.72,1.316),Vector2(-3.72,1.18)],-0.775,0.80,0.0)
	var foot := [446.6,1048.4,448.6,1067.4,475,1064.6,500,1061.6,550,1056.6,600,1052.6,650,1049.2,700,1045.2,740,1042,770.6,1041]
	var brown := [[592,1018,700,1010,5.5,-0.40],[589,1021,668,1012.6,3.6,-0.42],[589,1021,590,1031,4.5,-0.38],[626,1039,700,1041,3.0,0.18],[600,1029,668,1022,4.0,-0.14],[668,1020,694,1023.4,1.7,-0.50],[691,1014.6,703,1013,1.6,-0.45],[727,1015,737,1015,1.2,-0.30],[640,1040,680,1040,1.3,-0.24],
			[656,1030,664,1028,6.0,-0.10],[708,1032,726,1034,7.0,-0.06],[734,1022,742,1026,7.0,0.18],[718,1019,722,1019,3.5,0.22],[690,1040,730,1038,5.0,0.12],[745,1017,745,1021,2.0,-0.50],[700,1026.6,726,1025.6,1.0,-0.40],[684,1024.6,712,1024.2,1.3,0.32],
			[752,1013,757,1029,1.6,0.34],[758,1033,770,1039,2.2,-0.20]]
	_hull_skin(kit,"hull_tan",[560,1033,586,1031,590.6,1020.6,612,1018.8,640,1016.2,700,1010.4,748,1009.4,752,1012.4,755.4,1018,757,1024,757.6,1031.4,763,1036,770.6,1040.4],foot,n,d,5.0,8,0.62,brown)
	_hull_creases(kit,"hull_tan",[[652,1027,657,1033,668,1036],[662,1031,665.6,1027],[670,1023,682,1034],[638,1037,656,1039.4],[697,1034,699,1043],[706,1028,714,1038],[704,1019,703,1027],[690,1034,694,1029],[725,1026,735,1030.4,745,1033,738,1036.4,718,1034.6],[745.4,1033,752,1037.6],[630,1026,637,1034],[599,1022,598.6,1034],[645,1021,646,1028]],1.0,n,d+0.007,0.60,0.14,0.40,brown)
	# The clean end runs on as a pale band under the dents.
	var clean := [[598,1031.6,624,1040,3.6,-0.30],[624,1040.4,713,1043.4,3.0,-0.30],[628,1048,672,1045,7.0,0.14],[570,1034,640,1038,8.0,-0.26],[455,1040,590,1031,3.6,-0.26],[650,1044,715,1043,6.0,-0.10],[450,1060,458,1062,4.0,-0.14],[455,1052,462,1046,5.0,0.10],[464,1053,476,1050,5.0,0.12],[500,1040,524,1038,3.0,-0.12],[474,1062,480,1061,2.2,-0.22],[512,1057,535,1055,3.0,0.10],[560,1052,650,1046,4.0,0.16],[560,1048.4,590,1047,1.0,-0.18],
			[590,1040,622,1041,4.0,-0.14],[455,1064,600,1050,2.0,0.10],[578,1041,584,1040,5.0,-0.12]]
	_hull_skin(kit,"hull_rose",[446.6,1047.8,449.5,1043.4,454,1040,460,1038,467,1037.2,500,1036.4,555,1033.4,586,1031.4,598,1031.6,612,1033.6,625,1040.2,640,1040.6,672,1041.2,700,1042.4,713,1043.4],foot.slice(0,16)+[713,1044.2],n,d+0.005,5.0,9,0.63,clean)
	_hull_creases(kit,"hull_rose",[[472,1058,476,1064],[477,1062,484,1058],[483,1054.6,488.6,1060],[489.6,1057,493,1053,501,1052,506,1055.6],[519,1052.4,529,1053.4],[530.4,1049,530.6,1060],[541,1050,547,1046],[540,1056.6,551,1055],[556,1049,592,1047.4],[584,1036,589,1040],[609,1043,609.6,1052],[626,1042,629,1050],[482,1048,490,1042]],0.9,n,d+0.010,0.64,0.10,0.24,clean)
	var skim := d+0.009
	for patch: Array in [[499,1050,503,1045,512,1043.4,522,1045,519,1050,508,1050.6],[549,1053.4,553,1047,562,1045.6,569,1048,566,1052.6],[462,1064.4,466,1060.4,474,1059.4,482,1060.6,480,1063]]:
		_hull_flake(kit,"hull_slate",patch,n,skim,0.60)
	_hull_flake(kit,"hull_crust",[592,1023,612,1021.6,640,1019.6,668,1019.4,660,1024,648,1027.4,639,1033,633,1031.6,622,1030.6,614,1031.4,606,1030,592,1031],n,d+0.005,0.62)
	for patch: Array in [[607,1038,612,1034.4,619,1032.4,625,1033.6,628.4,1036,625.6,1039.4,616,1039.6],[629,1037.6,631,1032.4,634,1030.4,638,1036,636,1038.4,630,1039.2],[639,1034,646,1029,651.6,1027.4,654,1030,650,1032,644,1034.4]]:
		_hull_flake(kit,"hull_slate",patch,n,skim,0.52)
	var near := d+0.012
	# The lower lip is worn bright. It thins toward the far end and comes back in scraps.
	_hull_stroke(kit,"hull_slate",[540,1058.8,600,1054.6,650,1051.4,700,1047.4,752,1042.4],1.0,n,near,0.30)
	_hull_stroke(kit,"hull_lip",[449,1067,456.8,1066.4],1.0,n,near,0.70,0.8)
	_hull_stroke(kit,"hull_lip",[459.4,1065.6,475,1064.2,500,1061.2,525,1058.8,556,1055.8],1.5,n,near,0.86,0.5)
	_hull_stroke(kit,"hull_lip",[545,1056.8,575,1054.2,612,1051.4],1.3,n,near+0.001,0.74)
	_hull_stroke(kit,"hull_lip",[616,1051.2,652,1048.6],0.9,n,near,0.56)
	_hull_stroke(kit,"hull_lip",[656,1048.4,684,1046.4],0.8,n,near,0.40)
	_hull_stroke(kit,"hull_rim",[709,1044,724,1042.4],1.2,n,near,0.92)
	_hull_stroke(kit,"hull_lip",[730,1041.8,740,1041],1.2,n,near,0.80,0.4)
	_hull_stroke(kit,"hull_lip",[746,1040.6,752,1039.6],0.9,n,near,0.76,0.4)
	_hull_stroke(kit,"hull_rim",[447.2,1048.6,448,1058,449.6,1066],0.9,n,near,0.70)
	# The fire's line along the top, bitten by shadow and scraps.
	_hull_stroke(kit,"hull_rim",[452,1041.4,460,1038.4,472,1037.4],0.7,n,near,0.46)
	_hull_stroke(kit,"hull_rim",[478,1037.4,503,1036.8],0.8,n,near,0.62,0.4)
	_hull_stroke(kit,"hull_rim",[506,1036.8,530,1035.2,549,1034],0.8,n,near,0.60,0.4)
	_hull_stroke(kit,"hull_rim",[558,1033.4,590,1031.2],0.9,n,near,0.70,0.3)
	_hull_stroke(kit,"hull_rim",[614,1031.4,619,1030.8,626,1032.4],0.9,n,near,0.66)
	_hull_stroke(kit,"hull_rim",[752,1012,756,1019,757.4,1029],0.7,n,near,0.50)
	for bite: Array in [[474,1036.4,479,1036,478,1038.8,475.4,1038.4],[548,1032.6,556,1032.6,555,1034.8,551,1034.4],[622,1016.4,634,1015.4,630,1018.2,625,1018.6],[664,1012.8,680,1011.2,676,1013.8,668,1014.6],[702,1009,724,1008,718,1010.8,708,1011.4],[456.6,1063.4,459.4,1063,459.2,1068,457,1068]]:
		_hull_flake(kit,"hull_pit",bite,n,near+0.002)
	# A drain slot, a plugged hole and what splinters have left.
	_hull_flake(kit,"hull_pit",[508,1055.4,509.4,1051.6,517.6,1051.8,518.6,1053.4,517.8,1055.2],n,near)
	_hull_stroke(kit,"hull_rim",[508,1056,513,1056.2,518,1055.6],0.6,n,near,0.90,0.5)
	_hull_flake(kit,"hull_pit",[478.6,1052.6,480.6,1050.8,482.6,1051.4,484.2,1053,482,1053.4,479.4,1053.6],n,near)
	_hull_pits(kit,"hull_pit",[[504,1038.4,0.9],[491.4,1041.8,0.9],[496.6,1043.6,1.0],[510.2,1046.8,1.0],[524.6,1045,0.8],[549.8,1042,1.2],[561.8,1040,1.0],[570.8,1046,1.2],[560.8,1053,1.0],[453,1053.6,0.8],[596,1041,1.0],[597,1050.8,0.9],[619.4,1047.4,1.1],[657.6,1022,1.1],[685,1019.4,1.1],[736.4,1019.4,1.4],[751,1022.2,1.0],[744.4,1027.2,1.0],[710.6,1040.2,1.2],[683,1041.6,1.0],[688,1044.4,0.8]],n,near)
	_hull_stroke(kit,"hull_pit",[698,1043.4,705,1042.2],0.8,n,near)
	_hull_pits(kit,"hull_rim",[[489.6,1041.4,1.0],[470.4,1044.6,1.0],[518,1046.2,1.0],[610,1023,1.1],[658,1015.2,1.2],[718,1012.4,1.2],[746.6,1010.2,1.3]],n,near,0.62)
	_hull_deck(kit)

# The deck runs back under the turret in near darkness: a few plate edges, a box, a flap.
static func _hull_deck(kit: Kit) -> void:
	var n := kit.view.z
	var d := n.dot(kit.point(600,1010,-3.46))
	_hull_skin(kit,"hull_nose",[556,1012,600,1007.6,660,1001,700,998.4,704,1006],[556,1022.6,600,1019,640,1016,700,1010.4,704,1010],n,d,8.0,4,0.42,[[556,1022,704,1010,5.0,-0.5],[600,1005,690,1000,4.0,0.5]])
	_hull_stroke(kit,"hull_rim",[560,1012,580,1010.4,602,1008],0.7,n,d+0.004,0.16)
	_hull_stroke(kit,"hull_rim",[606,1008,640,1005.4,680,1001],0.6,n,d+0.004,0.07)
	# The flap that lies on the deck beside the brow, and the box with one lit edge.
	_hull_skin(kit,"hull_tan",[558,1023.4,566,1023,575,1021.6,590,1020.4],[558,1024.6,566,1025.4,573,1029.4,588,1029.4,590,1027],n,d+0.012,3.0,3,0.36,[[574,1029,588,1029.4,1.6,-0.4]])
	_hull_stroke(kit,"hull_rim",[572,1028.6,576,1030,586,1029.8,589,1027.4],0.6,n,d+0.015,0.42)
	_hull_stroke(kit,"hull_rim",[558,1023.8,565,1024.6],0.7,n,d+0.015,0.50)
	kit.cut("shade",kit.point(540,1016,-3.50),[524.4,1010.6,554,1009.4,556,1030.6,526,1031.6],0.06,0.0,0.0,0.16)
	_hull_stroke(kit,"hull_lip",[523,1011.6,532,1010.6,540,1010.4,554.4,1009.4],1.2,n,d+0.07,0.72,0.7)
	_hull_flake(kit,"hull_pit",[538.6,1008.8,543.6,1008.6,542,1010.4,540,1010.6],n,d+0.072)
	# Splinters of light along the foot of the shadow.
	for s: Array in [[503,1030.4,508,1029,519,1028.8,0.7,0.30],[486,1029.4,491,1033,0.6,0.22],[530,1030.6,538,1032,548,1031.4,0.6,0.30],[466,1022,480,1020.8,496,1019.4,0.5,0.10],[700,1003,703,1007,0.6,0.40]]:
		_hull_stroke(kit,"hull_rim",s.slice(0,-2),s[-2],n,d+0.036,s[-1])
	_hull_pits(kit,"hull_rim",[[467,1035.6,1.1],[481.6,1034.6,1.1],[532.6,1027.6,1.0],[541,1026,0.7],[516.4,1033,0.7],[576.6,1010.8,0.8],[619,1013.6,1.0],[692,992,1.2],[697,992,0.8]],n,d+0.036,0.5)
	# Folded sheet beside the far lamp.
	_hull_skin(kit,"hull_nose",[700,1004,708,1001,717,999.6,721,1002,742,1005,750,1007],[700,1008,710,1009.6,722,1010,742,1010,750,1010.4],n,d+0.02,5.0,3,0.40)
	_hull_stroke(kit,"hull_rim",[705.4,1002.4,711,1000,717.4,999.4],1.0,n,d+0.026,0.62)
	_hull_stroke(kit,"hull_rim",[720,1001,730,1002.6,744,1005.4],0.8,n,d+0.026,0.46)
	_hull_stroke(kit,"hull_rim",[696,1000.4,700,1004.6,704,1008],0.7,n,d+0.026,0.30)

# Below it one slab of cold charcoal rakes back to a straight edge, and hangs over a hollow.
static func _hull_nose(kit: Kit) -> void:
	var n := Vector3(0,-0.4921,-0.8705)
	var d := n.dot(Vector3(0,1.178,-3.880))
	var top := [366,1077.4,446,1069,600,1053.8,700,1046,770,1041.6,829,1040]
	var foot := [366,1181,495,1171.6,560,1166,620,1160.6,660,1157,752,1150,764,1154.6,782,1166,799,1176.4,806,1168,817.6,1148,822,1118,826,1080,829,1041]
	var soot := [[446,1070,770,1043,5.0,-0.40],[495,1166,752,1145,12.0,0.40],[380,1165,480,1160,18.0,0.25],[765,1060,800,1120,22.0,-0.26],[517,1110,520,1140,14.0,-0.22],[545,1075,640,1085,20.0,-0.06],[690,1075,745,1072,14.0,0.16],[560,1150,600,1120,9.0,0.10],[655,1130,665,1100,9.0,0.16],[790,1165,800,1172,8.0,-0.30],[610,1110,625,1100,10.0,-0.18],[367,1084,372,1176,9.0,-0.55],[515,1125,528,1140,9.0,-0.34],[626,1100,632,1118,10.0,-0.28],[588,1106,594,1110,9.0,0.22],[470,1090,480,1104,10.0,-0.20],[700,1120,716,1112,11.0,0.24],[738,1100,746,1092,9.0,-0.20],[560,1072,572,1086,9.0,-0.16],[660,1086,672,1078,9.0,0.14],[592,1140,606,1146,9.0,0.16],[672,1142,690,1138,9.0,0.18]]
	_hull_skin(kit,"hull_nose",top,foot,n,d+0.004,8.0,13,0.54,soot)
	_hull_creases(kit,"hull_nose",[[508,1100,509.4,1160],[628,1132,628.4,1160],[763,1044,761,1150],[446,1072,447,1120]],1.6,n,d+0.007,0.56,0.05,0.28,soot)
	# The painter's weave: hundreds of short crossing strokes, dim and grey under the
	# glacis, longer and redder toward the edge, a few of them catching the fire.
	var rng := RandomNumberGenerator.new()
	rng.seed = 88
	var weave := [[],[],[],[]]
	for j in 440:
		var x := rng.randf_range(374,820)
		var low := pow(rng.randf(),0.80)
		var y := lerpf(1064,1160,low)-0.08*(x-600)
		var turn := Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(2.6,5.0+4.0*low)
		var bend := turn.orthogonal()*pow(rng.randf(),2.2)*(0.62 if rng.randf()<0.5 else -0.62)
		var kind := int(rng.randf()<0.15+0.75*low)*2+int(rng.randf()<0.24)
		weave[kind].append([x-turn.x,y-turn.y,x+bend.x,y+bend.y,x+turn.x,y+turn.y])
	_hull_creases(kit,"hull_nose",weave[0],0.75,n,d+0.0076,0.62,0.42,0.40,soot)
	_hull_creases(kit,"hull_nose",weave[1],0.60,n,d+0.0080,0.70,0.95,0.40,soot)
	_hull_creases(kit,"hull_dirt",weave[2],0.75,n,d+0.0084,0.19,0.40,0.35,soot)
	_hull_creases(kit,"hull_dirt",weave[3],0.60,n,d+0.0088,0.24,1.35,0.30,soot)
	var near := d+0.010
	# The edge itself is rubbed here and there, and scarred by stones above it.
	for s: Array in [[512,1169.6,540,1167.2,562,1165.4,0.9,0.09],[566,1165,590,1162.8,622,1159.8,0.9,0.13],[628,1159.4,646,1157.8,0.8,0.10],[650,1157.2,676,1155,700,1153,0.9,0.14],[708,1152.6,736,1150.6,0.8,0.07]]:
		_hull_stroke(kit,"hull_crust",s.slice(0,-2),s[-2],n,near,s[-1])
	var hollow := kit.on("hull_hollow")
	hollow.slab([Vector2(-3.868,1.178),Vector2(-3.600,0.702),Vector2(-3.42,0.67),Vector2(-3.32,0.02),Vector2(-3.05,0.02),Vector2(-3.05,1.20),Vector2(-3.860,1.20)],-1.098,1.098,0.0)

# The near skirt stands open at the front: a dirty wedge of plate with a falling lip, the
# crumpled end of the panels behind it, and the bracket and hinge between them and the fender.
static func _skirt(kit: Kit) -> void:
	kit.page(5)
	var out := Vector3(0.955,0,-0.2955)
	var frame := Basis(Vector3(-0.2955,0,-0.955),Vector3.UP,out)
	var on := func(p: Vector3) -> Vector2: return Vector2(p.dot(frame.x),p.y)
	var face := out.dot(Vector3(1.835,1.3,-3.82))
	var shape := []
	for p: Vector3 in [Vector3(2.014,1.290,-3.240),Vector3(1.891,1.197,-3.641),Vector3(1.888,1.040,-3.650),Vector3(1.880,0.580,-3.672),
			Vector3(2.10,0.36,-3.00),Vector3(2.60,0.36,-1.35),Vector3(2.590,0.850,-1.38),Vector3(2.362,1.022,-2.116),Vector3(2.188,1.144,-2.680)]:
		shape.append(on.call(p)-Vector2(0,0.012))
	var leaf := kit.on("hull_dirt")
	leaf.sky = 0.40
	leaf.prism(shape,face-0.082,face-0.004,0.0,Transform3D(frame,Vector3.ZERO))
	leaf.sky = 1.0
	var caked := [[177,1086,180,1140,3.4,-0.58],[165,1086,170,1130,8.0,-0.18],[112,1104,119,1122,5.0,0.22],[126,1100,150,1078,5.0,0.12],[143,1104,148,1128,4.0,-0.30],[133,1125,150,1135,7.0,-0.10],[120,1140,124,1150,8.0,-0.14],[104,1106,107,1122,3.0,-0.30],[84,1150,96,1200,16.0,0.40],[110,1200,160,1200,20.0,0.30],[104,1150,112,1175,6.0,0.16],
			[138,1176,142,1181,5.0,-0.36],[172,1170,176,1180,5.0,-0.26],[132,1158,140,1163,3.4,-0.24],[156,1190,160,1196,4.0,-0.26],[187,1140,189,1220,4.0,-0.30],[158,1080,150,1088,6.0,0.10]]
	_hull_skin(kit,"hull_dirt",[60,1152,76,1136,86,1123.6,95,1110.6,103,1102.3,120,1089.5,131,1082,141,1075.8,155,1067.4,160,1069.5,172,1080,185,1088.4,188,1096,190,1110],[60,1236,190,1236],out,face+0.004,6.0,18,0.60,caked)
	_hull_creases(kit,"hull_dirt",[[139,1098,147,1095,151,1088],[163,1099,168,1107,176,1112],[152,1122,156,1113,165,1107],[109,1103,111.4,1130],[128.4,1098,126.6,1112],[112,1112,117,1130],[118,1089.8,116,1110],[141,1138,138,1146,143,1156],[117,1140,121,1151,131,1144],[133,1172,141,1165,152,1163],[158,1132,170,1138,176,1150],[156,1147,167,1151,173,1146],[113,1154,115,1182,127,1180],[153,1172,156,1184],[151,1186,146,1202],[178,1160,179,1180,172,1194],[96,1155,106,1152],[104,1176,112,1168],[122,1196,130,1204],[160,1204,170,1208],[162,1090,172,1093],[133,1090,137,1096]],1.1,out,face+0.007,0.60,0.42,0.50,caked)
	var near := face+0.012
	# Its top edge is a rolled seam that catches the fire, worn through toward the back.
	_hull_stroke(kit,"hull_rim",[101,1104,112,1095.8,124,1087.2],0.8,out,near,0.48)
	_hull_stroke(kit,"hull_rim",[120,1090,132,1081.8,144,1074.6,155.6,1067.8],0.9,out,near,0.66)
	_hull_stroke(kit,"hull_pit",[104,1103.6,109,1101],0.9,out,near)
	_hull_stroke(kit,"hull_pit",[88,1121.6,91,1117.4,96,1112],0.8,out,near)
	_hull_pits(kit,"hull_rim",[[100,1107,1.1],[95,1110.6,1.2],[89.4,1117,1.2],[102.6,1122.4,1.2],[128.6,1111.2,1.1],[142,1108.4,1.2],[168.6,1160.6,1.1],[193,1181,1.1]],out,near,0.80)
	# A slot with a bent pin through it.
	_hull_flake(kit,"hull_pit",[142.4,1102.4,144.6,1103,146,1112,147.6,1123,146.8,1126.6,145,1121,143,1112],out,near)
	_hull_stroke(kit,"hull_pit",[118,1130.4,129,1124,143,1117.6],1.0,out,near)
	_hull_stroke(kit,"hull_rim",[115,1129.6,121,1126,128.6,1122],0.8,out,near+0.002,0.56)
	_hull_stroke(kit,"hull_rim",[128,1122,135,1118.4,143,1115.2],0.9,out,near+0.002,0.74,0.3)
	_hull_stroke(kit,"hull_rim",[119,1122,124,1119,127.4,1116.6],0.9,out,near+0.002,0.56)
	_hull_stroke(kit,"hull_rim",[131.4,1115.8,136,1112.8,142,1110.4],1.0,out,near+0.002,0.74,0.3)
	_hull_flake(kit,"hull_crust",[130,1184.6,132,1177.6,135,1177,139,1184],out,near,0.30)
	_hull_flake(kit,"hull_crust",[136,1174,140,1172,145,1175,146.4,1179.4,140,1183.6],out,near,0.52)
	for patch: Array in [[110,1100,120,1092.6,126,1098,128,1111,122,1120,114.6,1118,111,1109],[131,1130,150,1127,157,1133,152,1147,140,1151,131,1143],[158,1096,170,1094,173,1106,166,1113,157,1108],[118,1154,130,1150,136,1160,128,1166,119,1163]]:
		_hull_flake(kit,"hull_crust",patch,out,face+0.006,0.48)
	_hull_flake(kit,"hull_pit",[173.4,1164,177.4,1161.4,177.8,1168,177.4,1172],out,near)
	_hull_pits(kit,"hull_pit",[[131.4,1086,1.2],[152,1090,1.0],[153.6,1071,1.1],[117.6,1104,0.8],[109,1111,1.0],[136.6,1097.4,0.8],[127.6,1094.6,1.0],[165.4,1106,1.1],[122.6,1134.8,1.1],[129,1142,1.2],[150,1139,1.0],[167.4,1137,1.4],[147,1130.4,0.9],[115.4,1140,0.9],[111,1127.4,1.0],[106,1133.6,1.2],[98.6,1134,1.0],[85,1133,1.0],
		[122,1157,1.3],[123.4,1161.2,1.0],[145,1167,1.7],[153,1167,1.3],[150,1152.4,1.0],[155,1158,1.0],[141,1135,1.0],[182.6,1172.2,1.4],[186,1175,1.1],[118,1190,1.1],[95,1187,1.2],[99,1190.4,1.1],[91,1176.4,1.2],[102.4,1162.4,1.0],[102.4,1203.4,1.2],[85,1211,1.5],[152.6,1210.6,1.1],[122,1212.6,1.2],[167,1203.6,0.9]],out,near)
	# Behind it the panels run on, crumpled and caked, to where the dust takes them.
	var back := kit.view.z
	var far := back.dot(kit.point(120,1085,-1.25))
	var smoked := [[104,1069,142,1064,7.0,-0.55],[108,1078,140,1072,7.0,-0.40],[104,1091,122,1086,6.0,-0.45],[92,1100,88,1108,6.0,-0.34],[128,1074,142,1072,4.0,0.20],[148,1056,190,1060,9.0,-0.80],[72,1068,96,1064,6.0,0.14],[68,1072,69,1110,3.0,-0.30],[102.6,1080,102,1090,2.2,-0.55],[84,1080,94,1086,5.0,0.12]]
	_hull_skin(kit,"hull_dirt",[63,1102,65,1090,69,1074,74,1066,80,1059.4,86,1055.2,100,1052,140,1049,150,1046,190,1052],[63,1102,67,1116,75,1130,86,1144,190,1130],back,far,6.0,12,0.66,smoked)
	_hull_creases(kit,"hull_dirt",[[90,1082,99,1091],[92,1059.4,100,1062],[92,1060,91,1068],[84,1108,92,1097],[98,1078,101,1073,107,1072],[107,1078,120,1083],[117,1083,115,1092],[131,1067,133,1076],[80,1094,88,1100]],1.2,back,far+0.005,0.66,0.34,0.50,smoked)
	# The fender's own end: a rolled lip, pale above and olive in its own shade below.
	var end := back.dot(kit.point(120,1055,-2.5))
	_hull_skin(kit,"hull_crust",[87.6,1052.4,108,1050.6,125,1047.8,137,1044.6,148,1041.8,157,1040.2],[87.6,1057.4,94,1060.6,101,1064.4,106,1066.2,113,1065.8,124,1063.2,134,1060,143,1055.8,146,1049.6,157,1042.4],back,end,3.6,7,0.80,
		[[88,1057,100,1062,3.0,-0.20],[104,1064,142,1055,3.2,-0.46],[106,1054,130,1051,3.0,0.18],[139,1050,143,1048,4.0,-0.20],[120,1059,128,1057,2.2,-0.24]],[[108.6,1054,104,1060,1.0,1.6],[139,1049,138,1056,0.8,1.8]],0.030)
	_hull_skin(kit,"hull_olive",[103.6,1061,108,1058.4,120,1058.8,131,1056,140,1052.4,144,1050.4],[103.6,1064.8,106,1065.6,113,1065,124,1062.4,134,1059.2,142.6,1055.4,144,1053],back,end+0.033,4.0,2,0.46,[[108,1064,130,1060,2.0,-0.24]])
	_hull_stroke(kit,"hull_rim",[104,1066.4,113,1066.2,124,1063.6,134,1060.4,142.6,1056.4],0.8,back,end+0.036,0.34)
	_hull_stroke(kit,"hull_rim",[88,1052.6,100,1051.8,112,1050.4],0.7,back,end+0.036,0.52)
	_hull_stroke(kit,"hull_rim",[116,1049.6,128,1047.4,140,1044.2],0.6,back,end+0.036,0.36)
	_hull_stroke(kit,"hull_rim",[109,1054.4,104.6,1060,100.6,1065.6,102.4,1070.4],0.8,back,end+0.036,0.40)
	_hull_stroke(kit,"hull_rim",[121,1064.2,114.6,1066,112.4,1069,110.8,1074],0.8,back,end+0.036,0.44)
	_hull_stroke(kit,"hull_pit",[123,1065.8,116,1067.4,113.8,1070,112.6,1074],0.9,back,end+0.034)
	_hull_pits(kit,"hull_lip",[[111.4,1052.2,1.4],[125.6,1049.2,1.3]],back,end+0.038,0.66)
	_hull_pits(kit,"hull_rim",[[101.6,1055.8,1.0],[139,1074,1.6]],back,end+0.038,0.50)
	# The bracket over the gap: a bent top plate, a tongue hanging in the black below it.
	var hook := back.dot(kit.point(160,1048,-2.9))
	kit.cut("black",kit.point(160,1056,-2.72),[144,1058,146,1047,153,1042.6,174,1042,192,1052,200,1061,186,1086,160,1066,146,1068],0.10,-0.03,0.0,0.12)
	_hull_skin(kit,"hull_crust",[148,1043.6,157,1040,166,1039.2,173,1039.2,179,1041.2,187.6,1047.4],[148,1044.6,153,1042.2,158,1042.2,161,1044,166,1044.2,171,1045.8,176,1049,181,1051.4,187.6,1048.4],back,hook,3.0,5,0.62,[[158,1041,176,1041,1.6,0.16],[172,1043,176,1044,2.0,-0.24]],[],0.006)
	_hull_stroke(kit,"hull_pit",[144.4,1056,146,1050,149.6,1045.4,154,1043,161,1043.6],0.9,back,hook+0.010)
	_hull_stroke(kit,"hull_rim",[170.6,1046,175,1049.2,179,1051],0.6,back,hook+0.010,0.40)
	_hull_pits(kit,"hull_lip",[[178.8,1050.2,1.3]],back,hook+0.012,0.72)
	_hull_flake(kit,"hull_olive",[180.6,1051.4,187,1047.8,190,1050.6,193,1055,186,1052.8],back,hook+0.004,0.10)
	_hull_skin(kit,"hull_crust",[147.4,1049,151,1046.6,156.4,1045.8],[147.4,1063.6,153.4,1064,154.4,1058,156.4,1047],back,hook-0.02,1.8,8,0.30,[[148,1050,148,1063,1.4,-0.40],[153,1050,152,1062,1.4,0.30]])
	_hull_pits(kit,"hull_rim",[[147,1064.4,1.1],[156.6,1064.6,1.3]],back,hook,0.62)
	# The strap down to the fender, amber with the lamp's light.
	var strap := back.dot(kit.point(180,1062,-3.60))
	_hull_skin(kit,"hull_amber",[164.4,1064.6,170,1059.6,176,1054.6,181,1052,187,1054.6],[164.4,1066,168,1067,176,1063.4,184,1059.4,187,1057],back,strap,2.5,5,0.42,[[176,1054,186,1056,3.0,-0.5]])
	_hull_stroke(kit,"gilt",[164.6,1064.8,169,1061,174.4,1058.6],0.9,back,strap+0.004,0.86)
	# The lip: the plate's thickness, turned up to the sky, with one hole through it.
	var lip := back.dot(kit.point(168,1076,-3.68))
	_hull_skin(kit,"hull_rose",[154.6,1067.4,159,1065.6,163.5,1066,171,1070.2,179,1077.6,187.6,1085.8],[154.6,1068.4,160,1070.6,166,1074.6,173,1080.6,180,1085.6,184.5,1088.2,187.6,1087.2],back,lip,2.0,5,0.92,[[156,1068,165,1070,2.0,-0.24],[170,1074,185,1086,1.4,0.10]])
	_hull_stroke(kit,"hull_lip",[160,1070.4,166,1074.2,173,1080,180,1085.2,185.6,1087.8],0.9,back,lip+0.004,0.62)
	_hull_flake(kit,"hull_pit",[172,1077.6,174.4,1074.6,177.4,1075.6,175.6,1078.4,173.4,1079],back,lip+0.004)
	# Under it the edge stands away from the wheel arch in a long curved rib.
	var gap := kit.point(196,1100,-3.93)
	var rib := back.dot(kit.point(186,1110,-3.74))
	kit.cut("black",gap,[190,1062,204,1060,209.4,1084,211.4,1104,213.4,1142,206,1160,196,1200,190.6,1140],0.08,-0.012,0.0,0.12)
	kit.cut("black",kit.point(212,1200,-3.46),[200,1124,227,1124,229,1296,200,1296],0.02,0.0,0.002,0.15)
	_hull_flake(kit,"hull_pit",[181.6,1097,184,1091,187,1100,188.4,1112,188,1128,186.6,1132,184,1121,181.4,1110],back,rib)
	_hull_skin(kit,"hull_dirt",[184,1087.4,188,1090,193.4,1106],[184,1090,186.4,1096,188.4,1112,189,1150,186,1184,193.4,1184],back,rib+0.006,2.4,8,0.52,[[191.6,1096,193.4,1180,1.6,0.40],[187,1096,187.4,1180,1.4,-0.30]])
	# Between the leaf and the fender: the roll's end plate, its shelf and a square tab.
	var front := back.dot(gap)
	_hull_skin(kit,"hull_amber",[170,1069.6,176,1066,182,1063.2,185.4,1062.4],[170,1070.8,176,1076,182,1082,185.4,1083],back,front,2.5,7,0.40,[[178,1066,184,1064,2.0,0.4],[176,1068,176,1068,2.6,-0.8]])
	_hull_skin(kit,"hull_crust",[184,1063,190,1061.6,197,1061.6,201,1064.6,204,1071,205.4,1078],[184,1085.4,188,1083,192,1081,198,1080,205.4,1079],back,front+0.004,2.0,8,0.60,[[199.6,1064,201,1080,2.0,-0.62],[191,1066,190,1080,3.0,0.12],[186,1064,185,1084,1.6,-0.24],[197,1064,197.4,1078,0.9,0.30]],[],0.010)
	_hull_skin(kit,"hull_nose",[186,1086.6,190,1082,196,1079.6,204,1077.4,206.4,1079.6],[186,1088,192,1088.4,199,1087.4,206.4,1086],back,front+0.018,2.5,4,0.6,[[187,1086,194,1084,3.0,0.6]])
	_hull_stroke(kit,"gilt",[170,1069.8,176,1066.4,183,1063.4,192,1061.6],0.8,back,front+0.022,0.62)
	_hull_flake(kit,"hull_rim",[188.6,1078.4,190,1076.4,193.4,1079.4,192,1080.4],back,front+0.022,0.90)
	_hull_pits(kit,"hull_lip",[[195,1079.8,1.6]],back,front+0.024,0.90)
	_hull_pits(kit,"hull_pit",[[191.4,1081.6,1.4]],back,front+0.022)
	_hull_skin(kit,"hull_crust",[189.6,1090.6,203.4,1088],[189.6,1107.4,204,1104.2],back,front+0.004,2.4,7,0.50,[[190,1090,190.4,1108,1.6,-0.34],[196,1094,197,1102,4.0,0.14],[202,1090,203,1104,1.6,-0.20]],[[195.6,1097,196.4,1101,0.9,1.0]])
	_hull_stroke(kit,"hull_slate",[190,1107.8,197,1106.4,204.4,1104.2],0.8,back,front+0.010,0.50)
	_hull_stroke(kit,"hull_pit",[186.6,1089.6,196,1089.4,205,1087],0.9,back,front+0.020)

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
	# back, deepest beside the strap. The cheek is brightest beside the seam and falls away
	# towards the gun, but its corner there takes the light again.
	skin.shade = func(p: Vector3, n: Vector3) -> float:
		var low := lerpf(0.74,1.0,smoothstep(0.05,0.50,p.y))
		var front := low*lerpf(0.46,1.0,smoothstep(0.84,1.34,p.x))*lerpf(1.0,0.86,smoothstep(1.50,1.74,p.x))
		front *= 1.0+0.62*smoothstep(0.92,0.56,p.x)*smoothstep(0.62,0.40,p.y)
		var edge := lerpf(-0.84,-1.28,smoothstep(0.26,0.38,p.y))
		var side := lerpf(0.26,0.78,smoothstep(edge+0.26,edge-0.26,p.z))*lerpf(1.0,1.27,smoothstep(-1.55,-1.85,p.z))*lerpf(0.45,1.0,smoothstep(-0.50,-0.95,p.z))
		side *= lerpf(1.0,0.34,smoothstep(edge-0.14,edge+0.20,p.z)*smoothstep(0.58,0.51,p.y))
		return lerpf(front,side,smoothstep(0.55,0.90,n.x))
	skin.solid(corners,[[0,1,2,3,4],[0,4,5,6,7,8]],0.007,4)
	var plain := skin.shade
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
	kit.trail("worn",[568.6,867,579,888,588,907],CHEEK,2.46,0.32,0.004,0.40)
	kit.trail("gleam",[588,907,595,921,601.4,933],CHEEK,2.46,0.42,0.004,0.55)
	kit.trail("gleam",[601.8,933.4,588,942.4,574,951.6],CHEEK,2.46,0.60,0.004,0.62)
	kit.trail("worn",[574,951.6,556,963.2,531,979.2],CHEEK,2.46,0.50,0.004,1.0)
	kit.trail("worn",[530,979.4,470,982.6,410,985,350,987.4],CHEEK,2.46,0.40,0.004,0.9)
	# The side again in finer grain, so that the rails, the strap and the box can lay their soft
	# shadows on it. It takes the same page of the paint, and lies a hair proud.
	const SKIN := 1.8456
	var shaded := func(q: Vector2) -> float: return lerpf(0.45,1.0,smoothstep(204.0,236.0,q.x))
	var casts := _turret_tone(kit,shaded,[[206,987,243,980,4.4,-0.85],[246,980,234,1000,4.6,-0.8],[204,995,222,990,6.0,-0.4],
		[279,928,268,944,5.4,-0.97],[268,944,259,962,5.0,-0.7],[236,934,277,929,3.6,-0.6],[262,886,246,924,4.0,-0.35],[240,935,230,958,4.0,-0.45],[222,960,206,985,4.0,-0.5],
		[284,884,285,902,3.6,-0.3],[290,886,318,882,2.4,-0.2],[250,996,274,1006,7.0,-0.35],[208,1019,222,1012,5.0,0.3]])
	skin.shade = func(p: Vector3, n: Vector3) -> float: return float(plain.call(p,n))*float(casts.call(p,n))
	skin._patches = 1
	_turret_patch(kit,"armour",SIDE,SKIN+0.0024,[205.4,881.8,300,880.8,343.2,880.4],[201,1024.6,240,1016.8,299.6,1000,323.6,989.8],46,34)
	skin.shade = Callable()
	# Behind the strap and its stay the plate lies in the box's shadow, which thins toward them.
	var lee := kit.on("turret_lee")
	var hidden := func(q: Vector2) -> float:
		var high := 0.60*smoothstep(884.0,906.0,q.y)*lerpf(0.75,1.0,smoothstep(208.0,226.0,q.x))
		var low := 0.62*smoothstep(0.25,1.05,(q.x-202.0)/44.0+(q.y-936.0)/62.0)*lerpf(1.0,0.62,smoothstep(984.0,992.0,q.y))
		return lerpf(high,low,smoothstep(927.0,931.0,q.y))
	lee.shade = _turret_tone(kit,hidden,[[222,886,232,908,5.0,-0.6],[206,897,214,908,4.0,-0.5],[236,934,204,938,3.6,-0.5],[207,990,234,980,3.6,-0.5],[244,884,238,900,4.0,-0.35],[236,908,230,924,2.6,0.25],[214,915,218,923,4.0,0.2]])
	_turret_patch(kit,"turret_lee",SIDE,SKIN+0.0050,[200,881,203,927,199,960,196,1000,194,1025],[252,881,234,927,223.6,957,206,989,196.8,1012,197.4,1025],36,14)
	_turret_brush(kit,"turret_lee",SIDE,SKIN+0.0072,lee.shade,[[249.4,889,242,906,234.6,923,1.5,0.9],[214,900,212,912,213.6,922,1.8,-0.35],[222,911,219,918,222,925,1.6,0.35],[204,991,201,1000,196.6,1008,1.5,1.0],[228,912,231,917,1.6,-0.4],[209,962,206,968,1.6,0.5],[212,975,208,979,1.4,0.7]])
	lee.shade = Callable()
	# The seam between cheek and side.
	kit.wire("armour",Vector3(1.88,0.27,-2.066),[327.4,975,331.5,952,336.5,926,341.2,898],0.9,0.0,0.9)
	# The far cheek runs back into drifting dust: a pale plate, crisp along its lower
	# edge, that fades out towards the upper one.
	const REACH := 2.543
	var far := kit.on("far")
	# Its outer edge, read down the page, rounds off at the top and is eaten into lumps by the dust.
	var lost := func(y: float) -> float:
		var lump := 5.0*sin(0.19*y+0.6)+3.4*sin(0.47*y+2.0)+1.6*sin(1.03*y)
		return lerpf(712.6,742.0+0.80*(y-870.0)+0.6*lump*smoothstep(874.0,900.0,y),sqrt(clampf((y-867.2)/30.0,0.0,1.0)))
	var fade := func(p: Vector3, _n: Vector3) -> float:
		var c := kit.print_at(p)
		var inside: float = 0.78*(lost.call(c.y)-c.x)
		# The dust is brightest along a ridge. Behind the turret's front the plate is bare, and in shadow.
		return lerpf(0.48,0.92,smoothstep(2.0,15.0,inside))*lerpf(1.0,0.25,smoothstep(16.0,37.0,inside))*lerpf(1.0,0.86,smoothstep(772.0,800.0,c.x))
	far.shade = fade
	const EDGE := [Vector2(712.6,867.2),Vector2(712.4,913.0),Vector2(712.8,921.6),Vector2(715.8,930.4),Vector2(728.0,938.2),Vector2(744.2,951.2),Vector2(745.6,953.6),Vector2(751.2,955.2),Vector2(766.6,966.0),Vector2(771.6,973.0),Vector2(849.0,975.6)]
	# Its inner edge follows the mantlet, then runs on a little under the dark plate below, so
	# that nothing opens between them when the hull drops.
	var inner := func(y: float) -> float:
		var k := 0
		while k < EDGE.size()-2 and EDGE[k+1].y < y: k += 1
		return lerpf(EDGE[k].x,EDGE[k+1].x,(y-EDGE[k].y)/(EDGE[k+1].y-EDGE[k].y))
	var rows := []
	for y: float in [867.2,870.0,873.0,877.0,882.0,888.0,895.0,902.0,909.0,913.0,916.5,920.0,924.0,928.0,931.5,935.4,940.0,944.0,948.4,951.0,952.4,956.0,960.0,963.4,968.0,972.0,973.6,975.6]:
		var near: float = inner.call(y)
		if y < 914.0: near -= 8.0*smoothstep(867.0,873.0,y)
		var away: float = lost.call(y)
		var row := PackedVector3Array()
		for i in 15: row.append(kit.cast(lerpf(minf(near,away),away,i/14.0),y,FAR_CHEEK,REACH))
		rows.append(row)
	far.sheet(rows,FAR_CHEEK)
	far.shade = Callable()
	# Below the dust the plate is bare: scraped pale beside its lower edge, with a dark hollow
	# and a few folds further in. Its tones lie soft, under the strokes, out to the dust.
	var bare := []
	for line: Array in [[869,"b17957b17957b17957b17957b17957b17957b17957b17957b17957b17957b17957"], [873,"a97150a97150a97150a97150ab7250b07552b37752b57753b27451af714fac6e4d"],
		[877,"975f43975f43975f439860449a61449a60449c6042a46140ae643eb5653bba6539"], [881,"90543a90543a8f52389052379253379b5636aa5d35b36136b66438b66639b9693d"],
		[885,"854d33864d338f5436965837834a2a8d502ca66139af683ebf764bc67b4ecd8053"], [888.5,"74452e7a4b32a8704aa96f459f643b9d6139b37147bb784ec47e53c47d53bd764c"],
		[892,"653d2871472fb37e55bc8457a66e45b0754db87952c07d55ba754db86f45b5653a"], [895.5,"67402b7049328e5f42a8734da7724cb17750b4754ebd784fbd764cb4653aaf5c34"],
		[899,"6a45306e4b356e4933815539936343b2754eb4734bbe7b51b56e43b96c42af6239"], [903,"704d376c4c385e402e6c4832956447a66a46a76b45ab6e46ba764cb97045be6e42"],
		[907,"8260467f624b64483460422e895d42996543a86e46b77b52b97a51b7734abc6a40"], [911,"967152997b5e6f533d644735835c43a06a46a36a40b5764cad734db9744bb2653e"],
		[915,"a17b58a080627d604a5f4637634432825436945f3ba86943b6764dad6a42995b3a"], [918.5,"a68160a280628d6f566e5644573d2e7b5135935d3aa66844bb784cb16d44a86942"],
		[922,"99785c9a7a5e987a61765d4c553b2d6e48328c5738a76c47af724ab47148b5754b"], [926,"94775e977a60a48971705849573c2e774e37956141cd8c60b67950bb7c52b3734a"],
		[930,"a2846aa2846a967b666c53456345367e543aa86e4abb7b4fbe7f53ab734db67549"], [934,"937762937762715849694b3b6c4b368c5a3c9d6542b5784eaf774fa16a459f623b"],
		[938,"7b5f4d7b5f4d7051406345326e49357f5237a56f4ab27549a46c45955f3d935733"], [942,"6a4b3b6a4b3b765644614332734f3a7e5539a86f47b26e3f9a603c8e5534985632"],
		[946,"775a48775a487557456647366a4832885b3c9a5d3790532f8f522f965430a95f36"], [950,"7257457257456b4e3c60412e724b336c452c784a2e9c5c369b5831a55f37a26037"],
		[954,"7d5b447d5b447a5942704d3861402a66432c885536a4653e995d36935b37a4643b"], [958,"7a573f7a573f714f395a3b286b452e875537905837975c378d56339b5f39ac6a3f"],
		[962,"66412b66412b64402b66422d6d462e794c318753348b55358e5735945a36a0643d"], [966,"4e33244e33244d33244f33236a452d74492d8755358251327b4c2e9059379b5c39"],
		[970,"2e1f182e1f182f1f17492e1f643f28815233815133754a2e7b4d309457348f5432"]]:
		var y: float = line[0]
		var near: float = inner.call(y)
		var away := maxf(near+1.0,lerpf(712.6,742.0+0.80*(y-870.0),sqrt(clampf((y-867.2)/30.0,0.0,1.0)))-7.0)
		# Behind the mantlet it runs on, as the plate does.
		var row := [[kit.cast(near-(8.0*smoothstep(867.0,873.0,y) if y < 914.0 else 0.0),y,FAR_CHEEK,REACH+0.0012),Color(line[1].left(6))]]
		for i in 11: row.append([kit.cast(lerpf(near,away,i/10.0),y,FAR_CHEEK,REACH+0.0012),Color(Color(line[1].substr(6*i,6)),smoothstep(10.0,7.0,i))])
		bare.append(row)
	# Over that edge lies a strip of the painting's own dust, tan to dark red, so that the plate
	# melts away at every moment and not only where a cloud happens to pass. Each row lists its
	# place down the page and its colours, going outward.
	var strip := []
	for line: Array in [[868,"a56342","bc5e36","c5441d","b83816","a4321c",0.0],[868,"a56342","bc5e36","c5441d","b83816","a4321c"],[880,"bc7246","d07a49","ce6d3a","b05228","9f3119"],[890,"b76c42","ad532b","a34321","882814","942b17"],
		[902,"b96b42","a24b2a","8f371d","661f0f","8e2614"],[915,"aa6a44","9e5633","904226","832915","7f2112"],[930,"9f633d","a45f37","7d4124","622615","4f190d"],
		[945,"a46038","924e2b","8c4627","672815","4a160c"],[960,"985d3a","955936","955530","612d19","5f2515"],[976,"6a4228","7a4a2e","844c2b","62331d","672f1b"],
		[990,"6e4026","7e4627","884c2e","6d3a23","57301d"],[1006,"6e4026","7e4627","884c2e","6d3a23","57301d",0.0]]:
		var y: float = line[0]
		var x := lerpf(712.6,742.0+0.80*(y-870.0),sqrt(clampf((y-867.2)/30.0,0.0,1.0)))
		var whole: float = line[6] if line.size() > 6 else 1.0
		# At its head the strip fades out up the page, behind the gun.
		if strip.is_empty(): y -= 14.0
		var row := []
		for i in 7:
			var out: float = [-18.0,-8.0,0.0,8.0,18.0,30.0,44.0][i]
			row.append([kit.cast(x+0.78*out,y-0.62*out,FAR_CHEEK,REACH+0.0034),Color(line[clampi(i,1,5)],whole*[0.0,0.80,0.97,0.94,0.62,0.25,0.0][i])])
		strip.append(row)
	# The shadow below it ends the same way.
	var smoke := []
	for line: Array in [[969,0.0],[974,0.55],[981,1.0],[1000,1.0],[1040,1.0]]:
		var row := []
		for i in 6:
			row.append([kit.cast([774.0,792.0,812.0,828.0,841.0,858.0][i],line[0],FAR_CHEEK,REACH+0.0036),
				Color(["0a0504","0d0705","140b08","21130d","3c2416","5a3520"][i],line[1]*[0.0,1.0,0.98,0.80,0.36,0.0][i])])
		smoke.append(row)
	_melt(kit.hero.cover_turret,"TurretVeil",[bare,strip,smoke])
	# The dark plate under it reaches up to that edge.
	var panel := kit.depth(740,955,TURRET_VIEW.z.dot(kit.point(655,885,-2.175))-0.1975)
	kit.cut("gun_shield",panel,[712,912.4,715.6,919.6,718.6,927.6,730,935,746,948,747.4,950.6,753,952,768.6,963,774.6,971.6,776,975,752,961,718.4,936,711.8,920],0.002,0.0,0.0002,0.52)
	# The edge itself catches the light, brightest where the plate is chipped. It is drawn on the
	# dark plate, whose upper edge is the one that shows.
	var rim: float = kit.view.z.dot(panel)+0.0010
	for run: Array in [[[712.8,912.6,0.35,713.8,916,0.70,716.2,921,0.45,718.8,927.6,0.45],0.80],[[718.8,927.6,0.45,724,931,0.50,730,934.8,0.60,736,939.6,0.45],0.90],[[736,939.6,0.45,741,943.8,0.35,746,947.8,0.35,747.4,950.4,0.40,753,951.9,0.40],0.60],
		[[753,951.9,0.40,758,955.4,0.55,764,959.6,0.50,767,961.7,0.40],0.74],[[767,961.7,0.40,770,964.4,0.35,772.4,968.2,0.10],0.44]]:
		_turret_dash(kit,"turret_rim",kit.view.z,rim,run[0],run[1])
	_turret_dash(kit,"turret_pale",kit.view.z,rim,[746.7,950.8,0.4,747,953.6,0.7,746.7,956.8,0.4],0.46)
	# Folds and scrapes in the bare paint, the pale curl at its head, and creases in the dust.
	_turret_dash(kit,"turret_ember",FAR_CHEEK,REACH+0.0042,[712.4,866.8,0.2,716,865.5,0.4,720.6,865.7,0.45,725.4,867.5,0.35,727.2,868.4,0.1],1.0)
	_turret_dash(kit,"turret_ember",FAR_CHEEK,REACH+0.0042,[728.2,868.5,0.15,729.8,869.4,0.5,731.6,870.7,0.15],0.95)
	for fold: Array in [[[718.4,890.8,0.2,721,892.3,0.7,724.4,894.5,0.5,727.4,896.4,0.1],0.92],[[768.6,941.4,0.1,773,945.2,0.35,779.6,949.7,0.1],0.80],[[780.6,960,0.1,783.4,957.1,0.35,787.4,956.1,0.45,791.4,957.3,0.35,795.4,960.6,0.1],0.80]]:
		_turret_dash(kit,"turret_fold",FAR_CHEEK,REACH+0.0042,fold[0],fold[1])
	_turret_dash(kit,"turret_rim",FAR_CHEEK,REACH+0.0042,[732.2,912.6,0.1,733.5,910.2,0.5,735.8,907.7,0.15],0.86)
	_turret_dash(kit,"turret_pale",FAR_CHEEK,REACH+0.0024,[726.6,925.8,0.1,728.6,923.6,0.35,731.4,920.8,0.1],0.94)
	_turret_flecks(kit,"turret_smudge",FAR_CHEEK,REACH+0.0042,[[722.7,883.7,1.4,1.0],[759.2,944,1.1,0.9],[758.8,949,0.8,0.8]],0.86)
	_turret_flecks(kit,"turret_smudge",FAR_CHEEK,REACH+0.0042,[[735.4,886.8,0.8,0.8],[749,893.2,0.8,0.8],[766.6,926.9,0.9,0.9],[779,914.2,0.9,1.0],[752.6,933.6,0.9,0.8],[780,937.4,0.8,0.8],
		[786.8,945,1.4,0.8],[794.2,957.4,0.9,0.7],[789,965.2,0.7,0.8],[800.4,964.8,0.7,0.9]],1.12)
	# Everything under the cheeks is lost in shadow, but not in one flat black: a warm breath
	# of the dust lies along the deck, and streaks run back beneath the turret. Its upper edge
	# is tucked behind the side plate and the lip, so that no sky opens between them on the move.
	var under := kit.on("black")
	under.sky = 0.14
	var dim := kit.on("turret_under")
	var gloom := func(q: Vector2) -> float: return lerpf(0.10,0.20,smoothstep(300.0,420.0,q.x))*lerpf(1.0,0.4,smoothstep(500.0,580.0,q.x))+0.75*smoothstep(190.0,60.0,q.x)
	dim.shade = _turret_tone(kit,gloom,[[200,1026,324,991.6,2.4,-0.7],[324,991.6,531,980.6,2.4,-0.6],[374,990,386,1001,5.0,-0.6],[384,993,404,997,5.0,0.8],[276,1024,296,1028,5.0,-0.4],[304,1030,350,1026,6.0,1.4],[440,1006,500,1000,5.0,0.4],[250,1030,290,1018,5.0,0.3]])
	var hull_side := [[Vector3(0.468,0.338,-2.290),Vector3(0.50,-0.16,-1.98),Vector3(0.50,-0.16,-1.2)],
		[Vector3(0.864,0.138,-2.262),Vector3(0.78,-0.16,-1.95),Vector3(0.78,-0.16,-1.2)],
		[Vector3(1.905,0.166,-2.070),Vector3(1.56,-0.16,-1.72),Vector3(1.50,-0.16,-1.1)],
		[Vector3(1.908,0.150,-1.810),Vector3(1.64,-0.16,-1.55),Vector3(1.55,-0.16,-1.0)],
		[Vector3(1.930,0.095,-1.062),Vector3(1.72,-0.16,-1.00),Vector3(1.60,-0.16,-0.8)],
		[Vector3(1.925,0.080,-0.509),Vector3(1.76,-0.16,-0.45),Vector3(1.60,-0.16,-0.4)],
		[Vector3(1.905,0.055,0.60),Vector3(1.76,-0.16,0.60),Vector3(1.60,-0.16,0.6)],
		[kit.cast(40,1020.5,FLANK,1.905),kit.cast(44,1034,FLANK,1.90),kit.cast(56,1036,FLANK,1.80)],
		[kit.cast(-13,1013.5,FLANK,1.905),kit.cast(-13,1020.4,FLANK,1.930),kit.cast(-8,1021,FLANK,1.80)]]
	var slope := []
	for i in 33:
		var k := mini(i/4,7)
		var row := []
		for j in 10:
			var a: Vector3 = hull_side[k][0].lerp(hull_side[k][1],j/7.0) if j < 8 else hull_side[k][1].lerp(hull_side[k][2],(j-7)/2.0)
			var b: Vector3 = hull_side[k+1][0].lerp(hull_side[k+1][1],j/7.0) if j < 8 else hull_side[k+1][1].lerp(hull_side[k+1][2],(j-7)/2.0)
			row.append(a.lerp(b,i/4.0-k))
		slope.append(row)
	dim.sheet(slope,Vector3(1.0,-0.6,-1.0))
	dim.shade = Callable()
	# A dim plate hangs in the corner beside the gun, and sparks drift through the dark.
	dim.sky = 0.30
	dim.prism(kit.trace(kit.point(570,965,-2.25),[533,982.4,601,937,602,985.6,548,989.6]),-0.01,0.0,0.001,kit.frame(kit.point(570,965,-2.25)))
	dim.sky = 1.0
	var drift := kit.point(500,1000,-2.30).dot(kit.view.z)
	_turret_flecks(kit,"turret_ember",kit.view.z,drift,[[531,1001,1.0,0.9],[574,978,1.3,1.0],[596,986,0.8,0.7],[307.6,1032.4,1.0,0.7],[365,1023.6,1.0,0.9],[267,1041,1.3,1.0],[273.6,1041.6,1.0,0.8],[483,1034.6,1.2,1.0],[505,1005,0.7,0.6],[446,996,0.7,0.6],[352,1015,0.6,0.6]],0.7)
	# On the far side its top follows the lower edge of the plate.
	var hem := []
	for p: Vector2 in _v2([712,912,717.6,927,735,939,752.4,951,773.4,969,800,971.4]):
		var top := kit.cast(p.x,p.y,FAR_CHEEK,REACH-0.012)
		hem.append([top,Vector3(top.x*0.94,-0.24,top.z+0.06)])
	under.sheet(hem,Vector3(-0.6,0,-1))
	under.box(Vector3(2.35,0.34,3.4),Transform3D(Basis(),Vector3(0.275,-0.03,0.10)),0.02)
	under.box(Vector3(0.60,0.24,3.0),Transform3D(Basis(),Vector3(-1.18,-0.09,0.32)),0.02)
	under.slab([Vector2(-1.55,0.70),Vector2(0.05,0.78),Vector2(0.05,0.0),Vector2(-1.55,0.0)],-0.42,1.58,0.01)
	under.sky = 1.0
	# No daylight between the rear box, the side plate and the lip below them.
	kit.cut("black",kit.cast(190,1000,SIDE,1.66),[171,976,214,976,214,1030,171,1030],0.05,0.0,0.004,0.3)
	# Down the side plate run a long strap, pale along its worn edge, and a thin stay below it.
	var at := kit.cast(245,920,SIDE,SKIN)
	kit.plate("black",at,SIDE,[252.6,882.6,262.6,882.6,263.6,888,257,903,250.4,918,245.4,929,239.2,942,232.8,953,229.4,957.6,222.2,952.4,226.8,942,235.2,926,241.8,911,247.8,898],0.0,0.014,0.003,0.9)
	_turret_dash(kit,"turret_box",SIDE,SKIN+0.0162,[258.6,887,0.8,255.4,897,1.4,251,907,0.4],0.17)
	# Fittings of the rail's bracket stand in its shadow.
	kit.plate("shade",at,SIDE,[220,932.8,231,932.2,230.6,936,221,936.6],0.0,0.010,0.002,0.8)
	kit.plate("turret_lee",at,SIDE,[211.4,947.8,219,943.8,220.4,955],0.0,0.010,0.002,0.42)
	kit.plate("shade",at,SIDE,[220.4,937,226.4,936,228.4,941,224.4,948,221.8,954.8,219.4,950],0.0,0.014,0.002,0.9)
	_turret_dash(kit,"turret_pale",SIDE,SKIN+0.0146,[225.6,943.6,0.3,223.4,948.6,0.8,221.8,953.4,0.5],0.42)
	kit.trail("black",[226,957,219,968,212,980.6,205,995,196.4,1011],SIDE,SKIN,1.5,0.012,0.6)
	_turret_dash(kit,"turret_ember",SIDE,SKIN+0.021,[218.8,969.6,0.5,216,974.6,0.9,213.4,979.4,0.7],0.90)
	# Two hooded cups hang under the top rail, with a post between them.
	kit.plate("case",Vector3(1.795,0.7,-0.2),FLANK,[204.6,886,215.6,885,218.6,890,218,899,213.4,906,209,908.4,206,903],0.0,0.012,0.008,0.8)
	kit.plate("shade",Vector3(1.795,0.7,-0.2),FLANK,[218.6,884,225,883,224.6,893.6,220.4,895.4],0.0,0.006,0.002,0.8)
	kit.plate("black",at,SIDE,[224,883.4,230,880.4,237.4,881.6,238.6,890,236.8,898,233,905.8,228.8,908,224.8,903,222.2,894],0.0,0.024,0.008,0.9)
	_turret_dash(kit,"turret_box",SIDE,SKIN+0.0246,[222.8,892.6,0.3,224.8,899.6,0.8,228.6,903.4,0.9,232.6,902.8,0.8,235.6,899,0.3],0.42)
	_turret_flecks(kit,"turret_ember",SIDE,SKIN+0.0250,[[233.4,889.2,0.9,1.3]],0.7)
	_turret_flecks(kit,"turret_ember",FLANK,1.812,[[216.2,894.6,1.1,0.8],[220.4,894.8,0.9,1.0]])
	_turret_flecks(kit,"turret_ember",SIDE,SKIN+0.0250,[[244,882.4,1.7,1.0]],0.9)
	# The lifting hook: a slim lever, the bar that joins it to a round knob, one glint above.
	kit.plate("black",at,SIDE,[248.6,986,250.4,984.6,252.8,988.4,250.6,991.6,250,997,247.4,1003.6,240.6,1003.6,240,1002,243.4,999.6,241.8,995,246,997.4,246.6,990],0.0,0.007,0.002,0.7)
	kit.plate("black",at,SIDE,[249,995.8,262,996.4,262,999.2,259.6,1004.4,256.8,1007,253.4,1006.8,252.6,1004.4,254.6,998.8,249,998.8],0.0,0.007,0.002,0.7)
	_turret_dash(kit,"turret_box",SIDE,SKIN+0.010,[249.6,993.4,1.0,256,993.6,1.3,263,993.8,0.8],0.70)
	kit.plate("turret_knob",at,SIDE,[262.4,997,265,994.6,269,994.4,272.6,996,274.4,993,274,1001,270.6,1006,266.4,1008.4,263,1005],0.0,0.014,0.006,0.40)
	_turret_dash(kit,"turret_pale",SIDE,SKIN+0.0150,[261.4,996.4,0.4,263.2,995,0.9,266,993.8,0.3],0.7)
	_turret_flecks(kit,"turret_rust",SIDE,SKIN+0.0080,[[243.2,1000.6,1.6,2.0]])
	_turret_flecks(kit,"turret_ember",SIDE,SKIN+0.0088,[[242.4,998,1.2,1.0]],0.55)
	kit.on("gleam").bolt(kit.cast(268.4,990.2,SIDE,SKIN+0.004),SIDE.normalized(),0.0070,0.004,7)
	for p: Vector2 in _v2([263.6,915.4]): kit.on("worn").bolt(kit.cast(p.x,p.y,SIDE,SKIN+0.004),SIDE.normalized(),0.0075,0.006,8)
	# The cheek's far edges, turned to the fire above and to the lamps below.
	_turret_dash(kit,"turret_ember",CHEEK,2.4668,[569.8,868,0.2,579,887,0.35,590,909.6,0.30,601,932.4,0.2],0.30)
	_turret_dash(kit,"turret_pale",CHEEK,2.4668,[600.6,934.6,0.4,588,943,0.7,574,952.2,0.6,556,963.6,0.6,534,977.4,0.3],0.80)
	# Pits in the plate, and beads of bare metal along its foot.
	_turret_flecks(kit,"turret_rust",SIDE,SKIN+0.0036,[[263.4,917.2,1.0,0.8],[242,900.4,1.1,0.8],[301,895,1.1,0.9],[313.6,883.2,0.7,1.3],[316.4,888.6,0.8,0.8],[290,917,1.2,0.7],[294.6,921,0.8,0.9],
		[300.6,928,0.8,0.8],[308.4,929,0.9,0.9],[320.4,925.6,0.9,0.7],[328.4,932,0.8,0.8],[323.4,933.6,0.9,1.2],[291,960.6,1.0,0.9],[297,963.6,1.3,0.7],[322.6,960.4,0.9,0.8],[325.6,949,0.7,1.1],
		[284.6,980.6,1.2,0.7],[256.4,976,1.2,0.8],[273,970.4,0.9,0.9],[291.4,973.4,0.7,0.9],[261,964,0.8,1.0]],0.4)
	_turret_dash(kit,"turret_pale",SIDE,SKIN+0.005,[204,1023.4,0.2,222,1020,0.4,240,1016,0.3,262,1011.2,0.4],0.55)
	_turret_dash(kit,"turret_pale",SIDE,SKIN+0.005,[270,1009.4,0.2,280,1006.4,0.7,290,1003.2,0.4,302,999.4,0.7,316,992.4,0.8,323,989,0.5],0.90)
	_turret_flecks(kit,"turret_pale",SIDE,SKIN+0.006,[[279.6,1006.4,1.6,1.0]])
	_turret_flecks(kit,"turret_pale",CHEEK,2.466,[[348.6,987.6,0.9,0.9],[374,985.8,1.4,0.9],[384.6,985.4,0.8,0.8],[433,983.2,2.0,1.0],[456,982.6,1.0,0.8],[331.4,988.4,1.2,0.7],[552.4,964.6,1.0,1.1]])
	_turret_flecks(kit,"black",CHEEK,2.467,[[325.4,989.4,1.3,1.5],[550,966.8,1.4,0.8]])
	# Torn earth thrown up at the far corner breaks the line of the shadow.
	kit.plate("turret_deep",kit.cast(800,980,FAR_CHEEK,REACH),FAR_CHEEK,[770,969,776,970.4,781,969.6,786,971.4,790,970.4,792.6,973,796.4,971.6,802.6,973.4,800.6,976,806,975.2,812,975.8,818,977.4,823,977.4,827,980,824,983.4,816,986,808,987.4,801,986.4,797,989,796.6,995,800,998,770,1000],0.0,0.004,0.002,0.30)
	_turret_flecks(kit,"turret_deep",FAR_CHEEK,REACH+0.0034,[[832.6,989,1.3,1.6],[843.6,993.4,1.4,1.0],[843.8,976.4,1.4,0.8],[803,974.4,1.8,1.1],[788.8,980.6,1.2,1.0],[810.4,971.6,1.4,0.6]],0.9)
	_turret_flecks(kit,"turret_pale",FAR_CHEEK,REACH+0.0220,[[819.6,979.8,1.8,1.2],[807,987.4,1.2,0.7]],0.5)

# Washes for the shield: its upper step, the flap below, the plate beside it, the pale apron on
# top and the sheet behind that, the side wall and the underside of the near cheek.
const GUN_STEP := [
	"o92310001581000139dfecbacimorsz 6300000003300000033333333333333 4444444444544444444444444444446",
	"tc0b100008i0000149dgfdb9aeilnlz 6336000003300000033333333333339 5555544455544444444444444444347",
	"sflpkb000486000139dfec8a9ceejsz 6366300000000000033333333333339 5666554455554444444444444443237",
	"kj7itkh45550000137acc869ca7dqkg 3366330000000000033333033030333 5555555545544444444444444432225",
	"eolywsc403400000146876399c8eek1 3366663300000000000330000000300 5555555544544444444444443322234",
	"msqyyxt800000000012353548i52000 3666663300000000000000000000000 5555566544444444444444443113444",
	"kysyvoh800300000001114431a00700 6669663300000000000000300000000 5555666544444444444444444112344",
	"lmlxpief79mk3000000012b30jeclb1 6666363363300000000003300000000 6554666576665555444444644111244",
	"ornk2stlsikg6000000000gksog79f7 6663633333030000000000633000003 6556677666655544444444622111224",
	"rustmrtjsmcn3000000001omiso0000 6333666330303000000003333300000 5566677766455574444442222213444",
	"njsvukkccbnq70000400821jszm0000 3033333333330030000000333300000 4455555444545878888442555324444",
	"sruutmjedflm0141eigr5ijeuo00000 3333333333330003663333333000000 4444444444455556887644456444444",
	"puwvpe978efa22a54500b9iqk100000 3333333333333003660003333000000 4444444444446532344543465444444",
]
const GUN_FLAP := [
	"0000001100198410000000000000123 0000000000033330000000000000330 4445665444444444444444444444444",
	"0000000000088310000000000000126 0000000000033300000000000000003 4445886544555444444444444444444",
	"1000000000007100000000000000008 0000000000000000000000000000003 4455887755886544444444444444443",
	"5000000000000000000000000000000 0000000000000000000000000000000 4555588878885444444444444444444",
	"hf007eg3gf700000000000000000000 3300000033000000000000000000000 4545555555664444444444444444444",
	"ddadaeb2iha90000000000000000000 3330000033300000000000000000000 4434555444555444444444444444444",
	"85accb62hdg90000000000000000000 0003000033300000000000000000000 4334555544455444444444444444444",
	"8a8b5784nje50000000000000000006 3333333333330000000000000000000 4444555544454444444444444444444",
	"74986963hkd30000000000000000004 3333333333330000000000000000000 4555555544454444444444444444444",
	"aaijfc58ief00000000000000000000 3333333333330000000000000000000 4555455544454444554444444444444",
	"bad99dlioea00000030000000000000 3333333333330000000000000000000 4553345544554444554444444444444",
	"e90hakhdl8e800007a0510040000000 3303333636330000303300000000000 5606345544455444455554564444444",
	"gfb000gn8dk5b73il4fa00060000000 6660336663333303363300300000000 5670004433455564444544665444444",
	"pnvvtztdk4gg4iuzni8ab0000000000 6666666636636330633330000000000 5766553333444545456766854444444",
	"qjnqrlngmmxrssyoka6bb9a12831000 6666666336363633333663333330000 5776664444545434446666765544444",
	"uplqsuurswxxutsnhabdc9954531000 6666666333333333333663333330000 5666554444444444445555554444444",
]
const GUN_BESIDE := [
	"yzyvssvwyzzzz 3333333333333 2366433333333", "wyzwrusxxzzzy 3333333333333 1236433333333", "zzzuupttxyzyy 6333333333333 1234444433433",
	"vxvvorouwzyzy 0000303333333 2344444433333", "zwwqposuxzyxx 0003033333333 3334444444433", "zxzihrtwzzxvu 0000003333333 3344444433334",
	"utwyzzwxzxtqn 3000000333333 3334454333334", "zpzzzsvzzumif 9630000633300 3343344233444", "zszzyuutzsib9 9666000000000 3343343234444",
	"zxyzzyvzxub76 9699330300000 3333553334444", "eukzzzyto0039 9999366630003 2323453344444", "jzxsuzxz000dk 9993396630033 2333333487443",
	"fzzwnpsyod6hj 9963669636033 6554223357544",
]
const GUN_APRON := [
	"89a89aa766322035113789b5446666 333333333333000000333333033333 444444444566787765444444444444",
	"89a86787432350000059ba84245555 333333333330000000333330033333 444444444666788766444454544444",
	"7886457353256000007cca81346643 333333330300000000333330033333 444444445567778866445556444444",
	"56543571210473000159c142246643 333333300000000003330000003333 444455444577766886555766544444",
	"541227e41161462209834642145665 330003300000069003330000003333 444466544578766677667766544444",
	"30014hrl200a5d990klc0421234566 300003330000066303699300033333 444566544446755587788666444444",
	"20000gzu3000dcedijtj9523223466 300003630000393333366333333333 444488534444542246887665444444",
	"00000kzyg0005aikjnljea45323356 000003300000030000333333333333 444446323444442222566665444444",
	"00000uzzq38mijgi00blpl74231346 000000003000000000333333303333 444442223443222244456654444444",
	"00000rsuqllsrfp00012cc84424245 000000003330030000003333330333 888842225665322444444444444444",
	"00000fsulo0pkmll00019a75442333 000006009600333000003333303003 888886776887432344444444444444",
	"070007gdjs0kwkgj00009965644333 000009939600396000003333333003 478887676888432344444444444444",
	"01000ba9rp0kzwtk00008867985543 000009939600000000003333333333 448886676888222384444444444444",
	"100015bgkhaiwxug30006788aa8754 000003336633333300003333333333 444466665676433444444444444444",
]
const GUN_REAR := [
	"79fkzk019efmj 3300909966333 3222024333344", "53dgog05ffffe 3300009636333 3222222244344", "50c4933345hbd 3339336633333 3222466666344",
	"9ajc9a4a9199c 3303069603333 3325767676544", "cfh8bgbbhdb9c 3336696633333 3346536665444", "hikheoovmleaj 3336963333333 3344222454444",
	"ijljkrutsneeh 3336600333333 3444322444444",
]
const GUN_WALL := [
	"77lrvzzmmb 3336699696 4455577776", "57fmvqr07d 0333699699 4445688888", "47biz3c9zz 0333666999 4445767870", "468100fozz 0333306999 4444445877",
	"4666d0wzzz 0300306999 4445657777", "6940qlbszz 0333999999 4457877877", "9ea49ldkqt 3333999999 4456786688", "ejfa6imqyr 3333699999 4455687888",
	"kmib14wyuz 3333366999 4455678888", "nnjd60bpzz 3333306999 4444567887", "omgd800vqu 3333336999 4444557888", "plebc8gzq3 3333336999 4444457788",
	"omhcda0000 3333330000 4444556788", "oliffc7700 3333330030 4444445777", "omjhfeb625 3333333333 4444445777", "pnkifgea70 3333333300 4444445675",
	"roljhgfc81 3333333330 4444444554", "rolmkidca7 3333333330 4444444444", "pnllliebba 3333333333 4444444444", "mllmmjgdcc 3333333333 4444444444",
]
const GUN_UNDER := [
	"bba888acedb 33333333333 44444444444", "9aa87678cfa 33333333333 44444444555", "89a8544408a 33333330336 44444445676",
	"9a98310500b 33333000036 44444456677", "99955400007 33330000003 44444445577", "aaa84040006 33000000003 44455544466",
	"acc5c970574 00000000033 44455544555", "f664bb84ida 00003333333 45567755555", "b982b8065ai 00033333336 55556665565",
	"26affd72ahn 00366333366 55555676565",
]

# Soft strips as one mesh. Each strip is rows of [point, colour], and every row runs outward.
static func _melt(parent: Node3D, name: String, strips: Array) -> void:
	if _veil_shader == null:
		_veil_shader = Shader.new()
		_veil_shader.code = VEIL
	var points := PackedVector3Array()
	var colours := PackedColorArray()
	for rows: Array in strips:
		for i in rows.size()-1:
			for j in rows[i].size()-1:
				for corner: Array in [rows[i][j],rows[i][j+1],rows[i+1][j+1],rows[i][j],rows[i+1][j+1],rows[i+1][j]]:
					points.append(corner[0])
					colours.append(corner[1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colours
	var out := MeshInstance3D.new()
	out.name = name
	out.mesh = ArrayMesh.new()
	out.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var mat := ShaderMaterial.new()
	mat.shader = _veil_shader
	# Laid down before any dust, mud or smoke, which then drift over it.
	mat.render_priority = -3
	out.material_override = mat
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(out)

# Between the cheeks: a dark shield in two steps under a pale sloping sheet, and the
# short tube that stands on it.
static func _mantlet(kit: Kit) -> void:
	kit.page(1)
	var step := kit.point(655,885,-2.175)
	var facing := TURRET_VIEW.z
	# An upper plate, dented and paler on the left, and the collar round the root of the gun.
	kit.cut("black",step,[604.4,869.4,650,867.6,712.2,866,712.2,911.8,651.4,913,645.2,910.4,641.6,906.4,640.6,902,622,902.8,603.8,903.2],0.55,-0.002,0.0,0.3)
	_gun_face(kit,"gun_shield",step,facing,[[604.4,869.4,650,867.6,712.2,866],[603.8,902.6,622,902.2,640.6,901.2,712.2,901.2]],GUN_STEP,Vector2(604,868),Vector2(3.6,3.6))
	_gun_face(kit,"gun_shield",step+facing*0.0015,facing,[[640.6,901.2,676,901.2,712.2,901.2],[641.6,906.2,712.2,906.2],[645.4,910.0,712.2,909.6],[651.6,912.6,680,912.2,712.2,911.4]],GUN_STEP,Vector2(604,868),Vector2(3.6,3.6))
	# Below them hangs one tall flap, streaked with soot and rust, uneven along its hem.
	var flap := kit.point(655,945,-2.125)
	kit.cut("black",flap,[604,898,713,898,714,990,602,990],0.55,-0.002,0.0,0.12)
	_gun_face(kit,"gun_shield",flap,facing,[[604.4,900,713,900],[605.6,985.4,618,984.2,631.6,981.4,650,980.2,658,980.4,685,979.2,713.4,978.4]],GUN_FLAP,Vector2(604,902),Vector2(3.6,5.6))
	# The far plate's edge shines beside it.
	_turret_dash(kit,"turret_rim",facing,facing.dot(flap)+0.0010,[713.3,899,0.1,713.5,904.5,0.30,713.5,910,0.40,713.3,914.2,0.45],0.62)
	kit.cut("black",flap,[603.2,920,605.0,920,605.6,986,600.6,986,601.6,950],0.02,0.004,0.0,0.1)
	# The foot of the far cheek, and what can be seen of the near one's underside.
	_gun_face(kit,"gun_shield",kit.cast(740,955,FAR_CHEEK,2.553),FAR_CHEEK,[[712.2,914.6,712.8,914.7],[712.4,922.0,715.9,922.1],[712.6,931.4,719.8,931.5],[713.0,956.4,754.0,956.6],[713.2,971.8,776.4,972.0],[713.6,979.4,740,978.4,775.2,976.6]],GUN_BESIDE,Vector2(712,914),Vector2(5.4,5.4))
	# This hangs from the lower edge of the cheek, just before the shadow behind.
	_gun_face(kit,"gun_shield",Vector3(0.4672,0.3359,-2.2933),Vector3(-0.2076,-0.5265,-0.8244),[[534,977.6,551.4,966.2,602.2,934.2],[533,988.8,575,987.6,600.8,986.4]],GUN_UNDER,Vector2(545,934),Vector2(6.0,6.0))
	# A dull lip where the light just catches the rim of the socket.
	kit.wire("panel",step,[649.8,881.3,651.2,886.4,653.8,890.4,657.0,893.8,660.8,896.2],0.80,0.003,0.26)
	kit.wire("panel",step,[660.8,896.2,666,898,671.2,898.5,676,898.0,680.4,896.7],0.70,0.003,0.12)
	var skin := facing.dot(step)
	for p: Vector2 in _v2([667.8,911.2,632.6,893.6]): kit.on("worn").bolt(kit.depth(p.x,p.y,skin+0.003),facing,0.0050,0.004,7)
	# Sparks of firelight on the collar.
	for p: Vector2 in _v2([654.7,903.6,667.8,907,671.4,906.4,647,909.8,684.4,896.6,679.6,903]): kit.on("brass").bolt(kit.depth(p.x,p.y,skin+0.007),TURRET_VIEW.z,0.0044,0.003,7)
	# Dull bolt heads deep in the shadow under the turret.
	for q: Array in [[573.9,977.9,2.160],[606.9,974.2,1.917],[613.1,986.1,1.885],[631.7,981.4,1.885],[684.6,977.6,1.885],[693.8,992.0,1.206],[578.9,1010.9,2.059],[621.5,1013.4,1.425],[673.9,1009.9,1.275]]:
		kit.on("brass").bolt(kit.depth(q[0],q[1],q[2]),TURRET_VIEW.z,0.0042,0.003,7)
	# The strip of side wall beside the near cheek, with its row of bolt heads.
	var wall := kit.point(590,890,-2.235)
	kit.cut("black",wall,[569.6,866.8,580,858.4,602.4,862.4,603.8,902,603.4,935],0.30,-0.002,0.0,0.4)
	_gun_face(kit,"gun_shield",wall,facing,[[569.4,866.6,580,858,602.8,862.2],[569,902.4,592,902.8,604.2,902.0],[569,903.4,592,903.8,604.2,903.0],[600,935,603.8,935.4]],GUN_WALL,Vector2(568,858),Vector2(4.0,4.0))
	for p: Vector2 in _v2([597,878.4,596.6,888.8,596.4,899]): kit.on("gleam").bolt(kit.depth(p.x,p.y,TURRET_VIEW.z.dot(wall)+0.002),TURRET_VIEW.z,0.0052,0.006,8)
	kit.cut("black",kit.point(588,864,-2.26),[578.6,860,585,852.6,592.6,856,592,868,589,873.6,584.6,874.8,581,868],0.10,0.0,0.004,0.6)
	for p: Vector2 in _v2([585.6,864.6,586,868.4]): kit.on("gleam").bolt(kit.point(p.x,p.y,-2.275),TURRET_VIEW.z,0.0066,0.010,8)
	# The pale apron over the shield: it leans back, with a third sheet beyond it towards
	# the gun and a second standing behind the tube.
	var tilt := Vector3(0.10,0.72,-0.69)
	var fold := kit.point(628,868,-2.20)
	kit.plate("panel",fold,tilt,[600.4,864,609,869.6,651,867.2,668,862,686,846,686,842,661.4,842,650,836.8,643,833,636,836.4,612,852],0.02,-0.0015,0.0,0.5)
	_gun_face(kit,"gun_sand",fold,tilt,[[600,863.8,612,852,636,836,643.4,832.6,650,836.4,661.4,842,686,842.4],[600.2,864.2,609,869.9,630,868.8,651.4,867.4,668,862,686,846]],GUN_APRON,Vector2(600,832),Vector2(3.0,3.0))
	var beyond := kit.point(666,838,-1.98)
	kit.plate("straw",beyond,Vector3(0.05,0.55,-0.83),[654.4,841,655.2,833.8,659,832,670,830.6,675.6,836.4,690,836.4,690,850,656,850],0.02,0.0,0.002)
	kit.cut("black",kit.point(672,834,-2.02),[670.2,831.6,671.8,831.2,675.6,835.8,672.6,836.8],0.01,0.0,0.001)
	var rear := kit.point(600,840,-1.90)
	kit.plate("panel",rear,Vector3(0.05,0.55,-0.83),[567.4,832,606,831.4,611.6,832.6,586,850.8],0.02,-0.0015,0.0,0.5)
	_gun_face(kit,"gun_sand",rear,Vector3(0.05,0.55,-0.83),[[567,831.8,606,831.2,612,832.4],[585.6,850.8,586.6,851.2]],GUN_REAR,Vector2(566,830),Vector2(4.0,3.6))
	# Pressed creases, the lit edges and a glint or two at their corners.
	kit.trail("panel",[639.8,833.2,643.0,837.0,645.6,841.4,649.6,845.6,653.0,848.6],tilt,tilt.dot(fold),0.62,0.0006,0.70)
	kit.trail("panel",[643.0,834.0,646.0,837.6,648.6,841.0,652.4,843.6],tilt,tilt.dot(fold),0.45,0.0006,0.5)
	kit.wire("panel",kit.point(592,842,-1.915),[586.4,836.4,589.4,840.2,593.4,843.4,596.4,847.4],0.36,0.0,0.7)
	# The worn front lip catches the light in places only.
	var lip_at := kit.point(628,868,-2.206)
	for glint: Array in [[[600.8,864.6,604.6,867.2,608.8,869.5],0.95,1.0],[[608.8,869.5,614,869.2,619.4,868.9],0.80,0.74],[[624.0,868.7,630.0,868.5,634.6,868.1],0.72,0.52],[[638.4,867.9,645,867.6,650.8,867.1],0.75,0.68]]: kit.wire("gleam",lip_at,glint[0],glint[1],0.0,glint[2])
	kit.wire("gleam",kit.point(600,840,-1.91),[568,832.0,590,831.6,608,831.4],0.5,0.0,0.7)
	kit.on("bone").bolt(kit.point(583.6,833.0,-1.93),TURRET_VIEW.z,0.0070,0.005,8)
	kit.on("bone").bolt(kit.point(601.4,865.0,-2.215),TURRET_VIEW.z,0.0066,0.005,8)
	# The launcher tube: three collars, each wider than the last towards the foot, and a black
	# muzzle whose throat holds a little of the firelight.
	var from := kit.point(598,856,-1.700)
	var to := kit.depth(650.4,807.4,TURRET_VIEW.z.dot(from)+0.205)
	var along := (to-from).normalized()
	var across := along.cross(Vector3.UP).normalized()
	var frame := Transform3D(Basis(across,along.cross(across).normalized(),along),from)
	var reach := from.distance_to(to)
	var tube := kit.on("gun_tube")
	tube.shade = func(p: Vector3, n: Vector3) -> float:
		var up := (p-from).dot(along)
		var lit := 0.16+0.84*smoothstep(-0.25,0.95,n.dot(TURRET_VIEW*Vector3(-0.50,0.55,0.67)))
		return lit*lerpf(1.0,0.10,smoothstep(0.17,0.33,up))
	tube.lathe([Vector2(0.0600,-0.07),Vector2(0.0595,0.060),Vector2(0.0580,0.118),Vector2(0.0560,0.128),Vector2(0.0500,0.130)],frame,36,0.0)
	tube.lathe([Vector2(0.0500,0.128),Vector2(0.0522,0.137),Vector2(0.0518,0.180),Vector2(0.0500,0.190),Vector2(0.0440,0.192)],frame,36,0.0)
	tube.lathe([Vector2(0.0440,0.190),Vector2(0.0462,0.199),Vector2(0.0456,0.300),Vector2(0.0436,0.308),Vector2(0.0432,reach-0.008),Vector2(0.0430,reach),Vector2(0.0408,reach),Vector2(0.0400,reach-0.006)],frame,36,0.0)
	var throat := kit.on("gun_throat")
	throat.shade = func(p: Vector3, _n: Vector3) -> float:
		var at := kit.print_at(p)
		return lerpf(0.10,1.0,smoothstep(1.0,7.0,-0.10*(at.x-650.4)+0.99*(at.y-807.4)))
	throat.lathe([Vector2(0.0400,reach-0.005),Vector2(0.0394,reach-0.075)],frame,28,0.0)
	throat.shade = Callable()
	var bore := kit.on("black")
	bore.sky = 0.1
	bore.lathe([Vector2(0.0396,reach-0.070),Vector2(0.0394,reach-0.18),Vector2(0.0,reach-0.18)],frame,24,0.0)
	kit.on("bone").bolt(kit.point(611.0,832.2,-1.99),TURRET_VIEW.z,0.0066,0.005,8)
	# A deep port in its side, its bevel lit at the lower right, with a small clip above.
	var port := Transform3D(TURRET_VIEW,kit.point(627.4,827.8,-1.965))
	tube.shade = func(p: Vector3, n: Vector3) -> float:
		var side := (p-port.origin).dot(TURRET_VIEW*Vector3(0.78,-0.60,0.0))/0.045
		return lerpf(0.07,0.95,smoothstep(-0.55,0.95,side))*lerpf(0.35,1.0,smoothstep(0.2,0.9,n.dot(TURRET_VIEW.z)))
	tube.lathe([Vector2(0.046,-0.10),Vector2(0.0460,-0.008),Vector2(0.0440,0.000),Vector2(0.0405,0.004),Vector2(0.0360,0.002),Vector2(0.0290,-0.010),Vector2(0.0270,-0.020)],port,32,0.0)
	bore.lathe([Vector2(0.0275,-0.016),Vector2(0.0,-0.022)],port,22,0.0)
	kit.cut("steel",kit.depth(624.0,820.6,TURRET_VIEW.z.dot(port.origin)+0.010),[622.2,823.0,622.4,820.4,624.4,819.4,625.8,820.8,625.2,823.2],0.01,0.0,0.001,0.8)
	tube.shade = Callable()
	kit.cut("black",kit.point(642,829,-1.90),[640.6,826.6,642.6,826.2,642.8,829.2,644.4,831.8,642,833,640,830.6],0.03,0.0,0.002)
	# A stubby second tube on the apron, open wide, and the handle bent round its foot.
	var seat := kit.cast(622.6,860.0,tilt,tilt.dot(fold))
	var mouth := kit.depth(629.8,850.4,TURRET_VIEW.z.dot(seat)+0.052)
	var lead := (mouth-seat).normalized()
	var stub := Transform3D(Basis(lead.cross(Vector3.UP).normalized(),lead.cross(lead.cross(Vector3.UP).normalized()),lead),seat)
	var long := seat.distance_to(mouth)
	tube.shade = func(p: Vector3, _n: Vector3) -> float: return lerpf(0.10,1.0,smoothstep(621.0,632.5,kit.print_at(p).x))
	tube.lathe([Vector2(0.0420,-0.04),Vector2(0.0415,long-0.012),Vector2(0.0385,long-0.002),Vector2(0.0340,long),Vector2(0.0290,long-0.003),Vector2(0.0275,long-0.010)],stub,30,0.0)
	tube.shade = Callable()
	bore.lathe([Vector2(0.0280,long-0.007),Vector2(0.0270,long-0.05),Vector2(0.0,long-0.05)],stub,22,0.0)
	bore.sky = 1.0
	kit.wire("black",kit.depth(630,862,TURRET_VIEW.z.dot(seat)+0.060),[620.4,861.4,623.6,863.6,627.8,864.9,632.4,864.2,635.8,862.8,637.6,861.0],0.70,0.0)

# Painted form on the turret's plates. A patch is a stretch of the surface n.p = d between two
# lines of cover pixels, with corners close enough for light to run softly across it.
static func _turret_patch(kit: Kit, pigment: String, n: Vector3, d: float, upper: Array, lower: Array, wide: int, high: int) -> void:
	var a := Shell.even(_v2(upper),wide)
	var b := Shell.even(_v2(lower),wide)
	var rows := []
	for i in high:
		var row := PackedVector3Array()
		for j in wide:
			var q := a[j].lerp(b[j],i/(high-1.0))
			row.append(kit.cast(q.x,q.y,n,d))
		rows.append(row)
	kit.on(pigment).sheet(rows,n)

# Soft strokes of light and dark, each [from x, y, to x, y, reach, weight] in cover pixels.
static func _turret_tone(kit: Kit, ground: Callable, strokes: Array) -> Callable:
	var tone := func(p: Vector3, _n: Vector3) -> float:
		var c := kit.print_at(p)
		var q := Vector2(c.x,c.y)
		var open: float = ground.call(q)
		for s: Array in strokes:
			var far: float = q.distance_to(Geometry2D.get_closest_point_to_segment(q,Vector2(s[0],s[1]),Vector2(s[2],s[3])))/s[4]
			if far < 3.0: open *= 1.0+s[5]*exp(-far*far)
		return clampf(open,0.0,1.0)
	return tone

# Single strokes of the brush on such a patch, each [x, y, x, y .., half width, weight]: the
# spine takes the weight, and the edges melt into the tone that is already there. The spine
# of a fold is a crisp edge instead, and melts to one side only: right of a line that runs
# down the page, or left of it where the width is negative.
static func _turret_brush(kit: Kit, pigment: String, n: Vector3, d: float, tone: Callable, strokes: Array, fold := false) -> void:
	var out := n.normalized()
	var shell := kit.on(pigment)
	shell.part()
	var hold := shell.sky
	var shade := shell.shade
	shell.shade = Callable()
	for k in strokes.size():
		var s: Array = strokes[k]
		var line := Shell.even(_v2(s.slice(0,s.size()-2)),8)
		var rows := []
		var opens := []
		for i in 8:
			var swell := sqrt(sin(PI*(0.02+0.96*i/7.0)))
			var side := (line[mini(i+1,7)]-line[maxi(i-1,0)]).normalized().orthogonal()*float(s[-2])*swell
			var row := []
			var open := []
			for j in 3:
				var q := line[i]+side*(j*0.5 if fold else j-1.0)
				var p := kit.cast(q.x,q.y,n,d+0.0008*(k%4))
				var full := 1.0-0.5*j if fold else 1.0-absf(j-1.0)
				row.append(p)
				open.append(clampf(float(tone.call(p,out))*(1.0+float(s[-1])*full*sin(PI*i/7.0)),0.0,1.0))
			rows.append(row)
			opens.append(open)
		for i in 7:
			for j in 2:
				var a := [i,i+1,i+1,i,i+1,i]
				var b := [j,j,j+1,j,j+1,j+1]
				var flip: bool = (rows[i+1][j]-rows[i][j]).cross(rows[i][j+1]-rows[i][j]).dot(out) > 0.0
				for m in ([0,2,1,3,5,4] if flip else [0,1,2,3,4,5]):
					shell.sky = hold*float(opens[a[m]][b[m]])
					shell._corner(rows[a[m]][b[m]],out,1.0)
	shell.sky = hold
	shell.shade = shade

# A brushed line that swells and thins: x, y and half its width, over and over.
static func _turret_dash(kit: Kit, pigment: String, n: Vector3, d: float, flat: Array, sky := 1.0) -> void:
	var out := n.normalized()
	var one := []
	var two := []
	for i in range(0,flat.size(),3):
		var here := Vector2(flat[i],flat[i+1])
		var back := Vector2(flat[maxi(i-3,0)],flat[maxi(i-3,0)+1])
		var next := Vector2(flat[mini(i+3,flat.size()-3)],flat[mini(i+3,flat.size()-3)+1])
		var side: Vector2 = (next-back).normalized().orthogonal()*flat[i+2]
		one.append(kit.cast(here.x+side.x,here.y+side.y,n,d))
		two.append(kit.cast(here.x-side.x,here.y-side.y,n,d))
	var shell := kit.on(pigment)
	var hold := shell.sky
	shell.sky = hold*sky
	for i in one.size()-1: shell.quad(one[i],one[i+1],two[i+1],two[i],out,out,out,out)
	shell.sky = hold

# Pits, chips and sparks: small uneven spots, each [x, y, half width, half height].
static func _turret_flecks(kit: Kit, pigment: String, n: Vector3, d: float, spots: Array, sky := 1.0) -> void:
	var out := n.normalized()
	var shell := kit.on(pigment)
	var hold := shell.sky
	shell.sky = hold*sky
	for s: Array in spots:
		var ring := []
		for k in 7:
			var a: float = TAU*k/7.0+s[0]
			var r := 1.0+0.22*sin(2.0*a+s[1])
			ring.append(kit.cast(s[0]+s[2]*r*cos(a),s[1]+s[3]*r*sin(a),n,d))
		var middle := kit.cast(s[0],s[1],n,d)
		for k in 7: shell.tri(middle,ring[k],ring[(k+1)%7],out,out,out)
	shell.sky = hold

# The height of a line that runs across the page, at `x`.
static func _height(path: PackedVector2Array, x: float) -> float:
	for i in path.size()-1:
		if path[i+1].x >= x: return lerpf(path[i].y,path[i+1].y,clampf((x-path[i].x)/maxf(path[i+1].x-path[i].x,0.01),0.0,1.0))
	return path[-1].y

# Tones for the crumpled cloth and metal at the turret's tail, as a strip for `_melt`. `line`
# gives the point at a share across and a share down. `wash` is rows of colours; `grain`, where
# there is any, rows of single steps on them: 18 leaves the wash alone, and nine more double it.
static func _tail_tones(line: Callable, wash: Array, grain := []) -> Array:
	var field := []
	for text: String in wash:
		var tones := []
		for tone in text.split(" "): tones.append(Color(tone))
		field.append(tones)
	var high := maxi(grain.size(),field.size())
	var wide: int = grain[0].length() if grain else field[0].size()
	var out := []
	for i in high:
		var v := i/(high-1.0)
		var y := v*(field.size()-1.0)
		var b := mini(int(y),field.size()-2)
		var row := []
		for j in wide:
			var u := j/(wide-1.0)
			var x: float = u*(field[0].size()-1.0)
			var a := mini(int(x),field[0].size()-2)
			var tone: Color = field[b][a].lerp(field[b][a+1],x-a).lerp(field[b+1][a].lerp(field[b+1][a+1],x-a),y-b)
			if grain:
				var step := pow(2.0,(GUN_STEPS.find(grain[i][j])-18)/9.0)
				tone = Color(tone.r*step,tone.g*step,tone.b*step,tone.a)
			row.append([line.call(u,v),tone])
		out.append(row)
	return out

# Rear box, stowage rack and rails. The box carries the three painted marks.
static func _bustle(kit: Kit) -> void:
	kit.page(2)
	const BOX := 1.800
	const LID := BOX+0.014
	var at := Vector3(BOX,0.5,0.9)
	# The box itself, and behind its right-hand end the dark it throws on the turret.
	kit.plate("shade",at,FLANK,[84,903.6,108,896.4,164,882.6,172,993.4,89,997],0.45,-0.004,0.004,0.3)
	kit.plate("black",Vector3(BOX-0.030,0.5,0.9),FLANK,[164,884,208,877,212,985,172,996],0.01,0.0,0.004,0.5)
	var box := kit.on("turret_box")
	# Its front is brownest beside the marks and along the foot, and dies away under each rail.
	var box_light := func(q: Vector2) -> float: return lerpf(0.46,0.57,smoothstep(930.0,966.0,q.y))
	box.shade = _turret_tone(kit,box_light,[[108.4,897,112.2,994,1.3,-0.72],[105.4,905,109,994,1.6,0.22],[86,908,93,996,2.6,-0.6],[88,993,172,990,3.6,-0.42],
		[88,911,166,893,3.4,-0.42],[90,953,170,941,3.6,-0.5],[160,908,163,928,4.6,0.42],[116,913,117,920,2.4,0.45],[112,926,136,922,7.0,0.12],[118,941,128,943,4.0,0.32],
		[152,956,153,982,2.6,0.28],[130,970,146,984,6.0,0.14],[116,985,118,990,2.4,-0.4],[128,909,126,917,2.0,0.2],
		[156,985,168,989,3.0,0.18],[120,900,150,893,3.0,-0.2],[166,942,172,990,1.8,-0.35]])
	_turret_patch(kit,"turret_box",FLANK,BOX+0.004,[84,903.6,108,896.4,164,882.6,167,882],[89,997,109,995.6,172,993.4,173,993.4],30,26)
	_turret_brush(kit,"turret_box",FLANK,BOX+0.006,box.shade,[[134,967,140,962.4,150,959,1.3,0.30],[136,976,133.6,970,136.6,965,1.2,0.25],[96,966.6,104,967.4,1.2,0.30],[103.4,986,107.6,980,1.1,0.30],[161,973,166,977,169.6,983,1.2,0.35],
		[115.4,967,116.6,974,1.7,0.5],[145,948.6,144.2,954,1.4,0.4],[115,911,116.4,920,2.0,0.32],[113,985,118.6,990,3.2,-0.45],[145,974.6,148,979.6,1.4,-0.45],[151.4,973.4,153,979.4,1.3,-0.45],[153,966,158,968.4,163,967.6,1.1,-0.35],
		[149,911.6,152.6,917,2.4,-0.32],[127,907,125,919,3.0,0.20],[141,927,146,921,152,918,2.6,-0.25],[96.6,940,97.4,951,2.0,0.35]])
	_turret_brush(kit,"turret_box",FLANK,BOX+0.0095,box.shade,[[158,908,160,920,163,932,-9.0,0.18],[130,949,127,958,131,968,7.0,0.14],[152,955,154,968,152,984,-7.0,0.16],[139,984,150,988,162,987,-4.0,-0.25],[113,956,116,966,114,980,6.0,-0.12],[143,900,139,910,141,922,6.0,-0.14],[95,914,99,924,96,934,-5.0,0.14]],true)
	# The recess for its handle, and the end of the box falling away into shadow.
	box_light = func(q: Vector2) -> float:
		var high := lerpf(0.30,0.09,smoothstep(186.0,202.0,q.x-0.05*(q.y-900.0)))
		return lerpf(high,lerpf(0.22,0.05,smoothstep(172.0,182.0,q.x)),smoothstep(932.0,948.0,q.y))
	box.shade = _turret_tone(kit,box_light,[[176.6,905,179.4,936,1.4,-0.6],[186,906,190,926,5.0,0.35],[180,942,182,968,3.0,0.2],[196,968,204,960,5.0,0.8],[176,966,180,988,1.6,0.35]])
	_turret_patch(kit,"turret_box",FLANK,BOX-0.024,[164,884,208,877],[171,995,212,985],16,20)
	box.shade = Callable()
	kit.plate("turret_deep",Vector3(BOX+0.0045,0.5,0.9),FLANK,[165.6,904,176,904.4,178,930,177,936,168.6,937],0.002,0.0,0.001,0.60)
	_turret_dash(kit,"turret_box",FLANK,BOX+0.007,[164.8,904,0.5,165.8,914,0.8,167.4,928,0.4],0.50)
	_turret_dash(kit,"turret_box",FLANK,BOX+0.007,[163,902.8,0.3,168,902.4,0.8,176,902.6,0.7,182,903.8,0.2],0.42)
	_turret_dash(kit,"black",FLANK,BOX+0.007,[169.4,961,0.5,170.8,974,1.2,173,993.4,1.2],0.3)
	# Its lid catches a cold line of sky, and a paler chip where the corner is bent.
	kit.plate("shade",Vector3(BOX+0.012,0.8,0.9),FLANK,[80,908.6,86.4,901,112,893.6,140,885.6,163,880.8,205,877.4,232,872.4,232,877,205,882.4,164,886.4,140,891.6,112,899.4,88,906.6],0.5,0.0,0.003)
	box_light = func(q: Vector2) -> float: return lerpf(0.34,0.24,smoothstep(160.0,190.0,q.x))
	box.shade = _turret_tone(kit,box_light,[[86,902,140,886.8,2.4,-0.6],[140,886.8,163,882,2.4,-0.6],[163,882,226,875,2.0,-0.4],[126,896.6,158,889,2.6,0.5],[88,903,97,902,5.0,-0.55],[108.4,895,109,905,1.3,-0.6],
		[159.6,884,160.4,892,1.8,-0.8],[163.2,884,164,891,1.1,1.8],[176,881,178,890,1.2,-0.4],[96,903,104,902,2.0,0.3]])
	_turret_patch(kit,"turret_box",FLANK,LID+0.002,[80.4,908.6,86.6,901.4,112,894,140,886,163,881.2,205,877.8,228,873.8],[80.4,911,88,911,112,905.6,140,899.4,164,893,205,888,228,884],40,7)
	box.shade = Callable()
	_turret_dash(kit,"turret_pale",FLANK,LID+0.006,[80.6,908.6,0.5,82.4,905,1.4,85.4,902.6,1.0,86,900.8,0.4],0.40)
	_turret_dash(kit,"turret_frost",FLANK,LID+0.006,[86,901.2,0.4,97,897.8,0.55,107,894.9,0.4,124,890.6,0.55,139.6,886.4,0.4,141,885.6,0.6,155,883.2,0.6,163,881.2,0.7,180,879.9,0.5,204,877.9,0.45,226,874.2,0.4],0.62)
	_turret_flecks(kit,"turret_pale",FLANK,LID+0.007,[[107.2,893.8,1.2,0.7],[160.6,881.6,1.4,0.6],[188.4,879.8,1.2,0.6]],0.62)
	_turret_flecks(kit,"bone",FLANK,LID+0.007,[[176.4,880.4,1.5,0.9]])
	_turret_flecks(kit,"turret_ember",FLANK,LID+0.007,[[205.8,884.6,0.9,1.4],[199,884,0.8,0.8],[189.8,892.4,1.1,0.9],[221,881.4,1.0,0.8]],0.8)
	# Angle iron up the left-hand corner.
	kit.plate("black",Vector3(BOX+0.016,0.5,0.9),FLANK,[79.2,910,83,909,84.8,952,89.4,999.6,86.4,999,82.6,952],0.10,0.0,0.002)
	_turret_dash(kit,"turret_box",FLANK,BOX+0.018,[82.6,914,0.4,84.4,950,0.5,86.4,974,0.7,88.4,992,0.4],0.26)
	# A broken catch, bright at one corner over its own shadow.
	_turret_dash(kit,"black",FLANK,BOX+0.010,[172,960.4,0.9,181.6,960.2,1.6,182.4,967,0.6],0.4)
	_turret_dash(kit,"turret_pale",FLANK,BOX+0.018,[172.8,956.2,0.6,176,957.4,1.0,180,959,0.9],0.92)
	_turret_flecks(kit,"turret_ember",FLANK,BOX+0.018,[[174.4,954.6,1.2,0.6]],0.6)
	# Arch, disc and triangle, brighter round the rim than within.
	var sign := func(outline: Array, middle: Vector2, inner: float, fill: String) -> void:
		var small := []
		for i in range(0,outline.size(),2): small.append_array([lerpf(middle.x,outline[i],inner),lerpf(middle.y,outline[i+1],inner)])
		kit.plate("turret_sign",Vector3(BOX+0.0140,0.6,1.1),FLANK,outline,0.002,0.0,0.0006)
		kit.plate(fill,Vector3(BOX+0.0165,0.6,1.1),FLANK,small,0.002,0.0,0.0006)
	var arch := [97.2,937.8]
	for i in 11: arch.append_array([101.8-5.1*cos(PI*i/10.0),932.6-5.5*sin(PI*i/10.0)])
	arch.append_array([106.9,938.2,104.4,937.4,102,938,100,940,98,939.4])
	sign.call(arch,Vector2(101.8,932.6),0.76,"turret_amber")
	var disc := []
	for i in 22: disc.append_array([116.4+5.8*cos(TAU*i/22.0),930.3+6.5*sin(TAU*i/22.0)])
	sign.call(disc,Vector2(116.4,930.3),0.78,"turret_ochre")
	sign.call([130.2,923.6,136.8,933.4,125.2,934.8],Vector2(130.6,931),0.62,"turret_ochre")
	_turret_flecks(kit,"gleam",FLANK,BOX+0.0190,[[100.2,938.2,1.4,1.0]])
	_turret_flecks(kit,"turret_ember",FLANK,BOX+0.0130,[[170,896,0.9,0.9],[163,927,1.0,1.2],[161.6,931,1.2,0.8],[124.4,971.6,1.1,0.8],[122.6,983.4,1.3,0.7],[100,984,0.9,0.9],[105.6,963,0.8,0.9],[138,941.4,1.2,0.6]],0.36)
	# Pale bins and rolled kit fill the open rack behind its post, stained and shot about.
	kit.plate("turret_deep",Vector3(1.735,0.5,2.2),FLANK,[41,923,60,918,80.4,914,85.6,995.6,46,996.6],0.30,0.0,0.004,0.3)
	kit.plate("turret_deep",Vector3(1.720,0.5,3.0),FLANK,[21,931.4,37,926,43,996.6,-13.6,998,-15.6,984,-14.2,974,-10.6,965,-4.6,957.4,1.4,951,8,944.6,17,938],0.12,0.0,0.004,0.3)
	var bin := kit.on("turret_bin")
	bin.sky = 0.62
	_turret_patch(kit,"turret_bin",FLANK,1.739,[42,922.6,60,918,80.8,914],[46.4,996.4,60,996.2,86,995.6],6,6)
	_turret_patch(kit,"turret_bin",FLANK,1.724,[-16,984,-14.6,974,-11,965,-5,957.4,1,951,8,944.6,17,938,21,931.4,37,926],[-14,998,43,996.6],12,6)
	bin.sky = 1.0
	# Sun and dust have left them patchy, and the fire lies on every crease.
	var across := func(upper: Array, lower: Array, d: float) -> Callable:
		var a := Shell.even(_v2(upper),60)
		var b := Shell.even(_v2(lower),60)
		return func(u: float, v: float) -> Vector3:
			var k := mini(int(u*59.0),58)
			var q := a[k].lerp(a[k+1],u*59.0-k).lerp(b[k].lerp(b[k+1],u*59.0-k),v)
			return kit.cast(q.x,q.y,FLANK,d)
	var cloth := _tail_tones(across.call([-16,984,-14.6,974,-11,965,-5,957.4,1,951,8,944.6,17,938,21,931.4,37,926],[-14,998,43,996.6],1.7255),[
		"c36b3a c06837 b66739 b46a3d a5633a 99613e a86338 8c4f28 884f29 83421b",
		"c36b3a bf6635 b86233 ab6337 a8653b 975d38 915f3a 86512c 5a3920 52341e",
		"c16a3a bd6535 b66031 a75b30 a05d35 9a5f38 835230 7b4c2a 6f482a 4d3320",
		"c0693a bd6636 b45d2e aa552a 9c542b 915a35 85512e 7b4a28 7b4f2d 614026",
		"bd6839 bb6536 b25c2e a75226 a35127 a6592c 8c4f26 824e2a 865431 784c2b",
		"bb6738 b86336 b15d30 a55126 9f4e24 aa5a2c 955429 9b6033 915b33 7b4e2c",
		"b96638 b26034 ad5a30 a4532a 8e4620 914c24 9b5a30 835330 815534 674126",
		"b76437 ac5c32 a3552d 9d502a 954b25 924e27 97562c 7f4c28 6f4323 6d4224",
		"b66336 a75930 994f2a 964d29 9e512a 974f28 a65d31 8b532b 85502a 7a4926",
		"b86335 a9582d 9a4d26 974a24 984a24 8d4621 7f401c 7e4420 844a26 8b512d"],[
		"iiiiiiiiiiijjjijiiihnmjkhiigfilgfi", "iiiiiiiiihiijjiihhihlmiihijh7kppei",
		"iiiiiiiiiiiijjjihhhiikihijkk0gln3i", "iiiiiiiiiihijjjihhhjhiiiijlh3hii7g",
		"iiiiiiiiiiiiijjjhhhjhiijjikc9iki9h", "iiiiiiiiiiihiijjjhiiiiijkhjbchjhbi",
		"iiiiiiiiiiiihijjjiiijiiikiklgeefdh", "iiiiiiiiiiiihhiijjijihiijhhmihhkeh",
		"iiiiiiiiiiiiihiiiijjhhiiigemiikk8i", "iijiiiiiiiiiiihhhikjhgiihfdliikj9i",
		"iijiiiiiiiiiiihhhjkihhhihffkiikibi", "iijiiiiiiiiiiiiiikjhghiiigijjikiei",
		"iiiiiiiiiiiiiiiiijhhhiihhgjijhkjfi", "iiijiiiiiiiiiiijjihhjljhgghhhhjjgi",
		"iiiiiiiiiiiiiiiiiihijmjgfjiijijjei", "iiiijiiiiiiiiihhiiiijkjggjkikkji9h",
		"iiiijjiiiiiiiihhiiiiijjhhjjhhkjhbg", "iiiijjjiiiiiiiiihiiiiijjiiihhjjhdi",
		"iiiiijjiiiiiiiiiijiiiihjjjihiiighi", "iiiiijjjiiiihiiiijjhihghjjiiiiihhi",
		"iiiiijjjjiiihhiijkjjjifeikkkkjihhi", "iiiiiijjjjiiihhijjjjjighkkkjklifgi",
		"iiiiiijjjjjiihhijjjjjihijkkkkkifai", "iiiiiiijjjjjihhijiijjiihiijiiijfdh",
		"iiiiiiiijjjjjhhiiihijiihgghhhjkfei", "iiiiiiiijjjjjihihhhhijihggggilkggi",
		"ihhiiiiiijjjjighghhhijjjihhhjlkggj", "ihhhiiiiiijjjifgfhihijkkkkjhijifdi",
		"ihhhhiiiiiijjhfgfhihhjjkkkhefhgdch", "iihhhhiiiiiijhfhghjhgiiijjgdeffcdh",
		"iihhhhhhiiiijihihijighiiiigggghgfi", "iiihhhhhhhhijjjiijjifhijjihhiillii",
		"iiiihhhhhhhijjjiijjifgjjjhhiijmiii", "iiiiihhhhggijjjijkjigijjkhiiijkihi",
		"iiiiiihhhgghijjiiiiihjjjkihiiijhgi", "iiiiiiiihgghiijiihhijkjkkjiiiijhgi",
		"iiiiiiihhhhiiijiighhjlkjlkiiijkihi", "iiiiiiiihhhiijiiiiijklllkkjjjjkjii",
		"iiiiiiiiiiiiiiiiiiijjjjjjjjjjjjiii", "iiiiiiiiiiiiiiiiiiiiijjjjjiiiiiiii"])
	var roll := _tail_tones(across.call([42,922.6,60,918,80.8,914],[46.4,996.4,60,996.2,86,995.6],1.7405),[
		"905329 8c582e 8f5a2e ab6233 a9592c 924f29 8d512e 925835 b54a21",
		"9e6335 a46c3e a87041 a56d3f 895934 744b2d 794e30 875736 845737",
		"a66b3d 9a643a 935f36 8f5d37 815432 774e2f 794e30 7f5233 7a5032",
		"965b2f 905930 8e572f 804f2c 7c4e2c 7a4e2d 7a4e2e 774c2e 68442a",
		"8c5228 875129 8a542c 8a562f 885531 875530 83512e 764929 583620",
		"985628 8b5228 8a542b 915b33 98613a 9b633a 935c33 84522e 6e472a",
		"935326 8e5328 8f562c 935b31 966038 9e653a 996036 7f502e 6b4529",
		"8f5229 8f5127 894f27 895029 8d532c 8f542c 8d522b 88522d 7c4b29",
		"9a5025 985128 8c5029 7e4520 864c26 97572e 91522b 8a502b 623b21",
		"974e23 935027 90542d 814925 844b25 97572e 8b4e28 7e4724 59341b",
		"8d4b21 8a4d25 92562e 925730 8a522d 8a502a 7d4723 6d3e1f 492b16",
		"8f4e24 915128 94572e 995c34 985d36 88502b 713f1e 643a1c 51321b",
		"8b4c23 915128 95572e 9b5d33 985d35 8a522c 6b3d1d 5c351a 4b2e19",
		"8a4e28 7b4421 89502a 935830 8f5730 794726 64381a 61391c 5d3920",
		"894c28 723c1c 733f1f 6f4021 693d21 60361c 62371b 6a3e22 663d22"],[
		"ihhhhhhhhhhiiiiiiiiiiiiiiii", "iijkllklkkjjjihhiiiiiiiikji", "idillllljkjkkjhhiihhiiijjji",
		"ieikkkjkjjjjjjhghhgghiijjji", "iijjjihjjjjjjigfgiiihiijjgi", "ijjihhhijjkkjhffhiiihijjjei",
		"jjjihghijjjjjihhiiiihijjiei", "jjkjhhhijiiiiiiiiiiiiiiiiii", "jkkjihhhihggghiijjiiijjjjhi",
		"jjjjiihhhgeegiiiiiiiijjjjhi", "ijihijjijhghiiiihhhhijjihhi", "iigehjkjkiiihhhihhhhjjiih9i",
		"iihhiihhhiiigghhhhghjjiih4f", "iiiiijihhiiihhjiiighjjiih8f", "iihhhhiiiiijiijiijhhjjihgbg",
		"ijihihiiiiiiiiiiiijijjjjkhi", "ijihiihiiiiiiijjijkiiiijkii", "jjjhhiiiiiiijjjjijjiiiiijfi",
		"jkjihhiiiiijjjijjjjiijiij8h", "ijjiiiiiiiijihhjjijiiiiij9g", "iigiijijjiiihgijiijiiiiijcj",
		"iihiiijjjjiiiiijjjjiiiiiiik", "iiiiiijiijiiiiiiiiiiiiiiiij", "iiiiiiiiiiiiiiiijjiiiijihhi",
		"iiiihhihghiiihhhhhghiiijjei", "iiigghfdghhghhghhihhijklk8f", "igjjhiijjigfhhiikkhhijjlk7f",
		"iijjijjkihgghiijkkihiiikl8g", "ijjjjjjjighghiijkkihijjjl9h", "iijiijjjighghiijkjiiiijjkbh",
		"iiiggiiijigfgiikjiiiiijjjad", "ihiggjjjjjhffhijjjiiiiiij8b", "ihihhjjjjjjhghiiijihhijjk9d",
		"ihiggijjijjjhghijihijjjjk9f", "iijiggijiijkihhiiiihiiijkag", "iiijiiihiiikjhijihgghhijkei",
		"iihjhijihiikkikjiihhijijmkg", "ihfjiijjiihjkkjiijjhgffilf9", "ihejiiiiiihikjiijkjhfffilga",
		"ihdjiiiiihhjjhhijjjiffghlgd", "iihjiiiiihjljiiijkjjffhjlgf", "iijkjiijjjjkkjjjkljjhijijhh",
		"igilkjkkjjjjjjkjjkihihggkji", "ig8ahigghijjiilhefefffgillg", "iicdhhcefhhhggmiegiiiiijlja",
		"ijkiiiiiiijjjkkjihhihhijjii", "ijkiiiiiiiiiiiiiiiiiiiiiiii"])
	for crease: Array in [["turret_deep",1.7275,[25.8,928.6,0.6,25,933.6,0.8,23.6,939.2,0.5],0.7],["turret_deep",1.7275,[21.2,941.4,0.1,22,945.4,0.40,25,949.6,0.30,28,952.4,0.1],0.9],
		["turret_fold",1.7280,[22.6,941.4,0.1,24.8,945.6,0.40,28,950.8,0.30,28.6,951.8,0.1],0.62],["turret_fold",1.7280,[37.6,981.6,0.2,38.4,988,0.45,39,994,0.4],0.80],
		["turret_fold",1.7430,[60.4,971.8,0.1,62.4,977.4,0.25,64.3,982.4,0.45,66.6,978.2,0.30,69.6,974.8,0.1],0.70],["turret_fold",1.7430,[67.6,989.8,0.2,67.8,995,0.5],0.78]]:
		_turret_dash(kit,crease[0],FLANK,crease[1],crease[2],crease[3])
	kit.plate("black",Vector3(1.60,0.5,2.6),FLANK,[-9,972,-5,962,6,950,24,934,40,926,88,912,90,1002,-9,1004],0.05,0.0,0.003,0.4)
	kit.plate("black",Vector3(1.892,0.5,2.3),FLANK,[34,913,41,911.6,44.4,952,48.4,994,41,994.6,37,950],0.006,0.0,0.002)
	# The fire runs down one side of the post.
	_turret_dash(kit,"turret_ember",FLANK,1.7435,[42.4,926,0.2,43.8,938,0.5,45,952,0.6,46.8,966,0.8,48.8,980,0.7,50.2,990,0.3],0.78)
	_turret_flecks(kit,"black",FLANK,1.748,[[77.4,927.4,1.0,1.1],[73.2,950,1.3,1.0],[76,950.2,0.7,0.5],[66.2,970.8,0.9,1.0],[53.2,991.6,1.8,1.0]])
	_turret_flecks(kit,"black",FLANK,1.734,[[30.4,977,1.2,2.2],[34.4,985.2,1.0,1.0],[27.8,990.2,0.9,1.3]])
	_turret_flecks(kit,"turret_pale",FLANK,1.748,[[61,953.8,1.2,1.4],[67.2,972.8,0.9,0.7],[62,960.6,1.5,0.9]],0.9)
	_turret_flecks(kit,"bone",FLANK,1.734,[[14.8,976.6,1.0,1.1],[12.6,992,1.2,1.2]])
	# The flat drum of the aerial's mount stands on the post between two rolls.
	kit.plate("turret_deep",kit.cast(31,921,FLANK,1.80),FLANK,[26.4,927,27,920,29.6,916,33.4,914.6,34.8,916,34,922,31,928],0.004,0.012,0.008,0.8)
	kit.plate("black",kit.cast(40,918,FLANK,1.84),FLANK,[35.6,914.8,37,912.8,41.6,912.2,43,914,43.2,925,35.8,926],0.004,0.012,0.005)
	kit.plate("turret_deep",kit.cast(48,916,FLANK,1.80),FLANK,[43.4,922,44,916,47.6,911.8,51.4,911.4,53,913.6,52.2,919.4,48,922],0.004,0.010,0.006,0.7)
	_turret_dash(kit,"turret_ember",FLANK,1.822,[44.4,918.6,0.5,47.6,917.6,1.0,50.4,916,0.5],0.6)
	kit.plate("turret_box",kit.cast(56,917,FLANK,1.76),FLANK,[50,920,53,915.8,58,915.2,62.4,917,60,920],0.004,0.0,0.002,0.7)
	# Beads of light where the rails are nicked.
	_turret_flecks(kit,"gleam",FLANK,1.948,[[104.4,993.2,1.6,0.9],[171.2,991.8,1.5,1.1],[23,962.6,1.8,0.8],[153.4,894.6,1.4,0.7],[143,897,1.2,0.7]])
	# Three rails, bent in to the armour at the front; the fire runs along their tops.
	var rail := Vector3(1.930,0.6,1.4)
	for line in [
		["8889ab9d8667898aaacabeb87",1.55,[-19,945.8,0,937.6,17,931.6,35,924.4,58,917.8,80,911.6,108,905.6,140,898.2,164,892.4,190,888.4,212,885.4,222,884.2,227,880.4]],
		["999adbbbdcb66aafdfcfbfdefbba9a",1.65,[-19,971.9,0,967.6,20,964.4,35,961.4,58,957.2,80,953.2,120,947.4,165,939.8,190,934.4,212,929.8,240,928,277,924.4]],
		["88899a78aac678ccbdecbbce996",1.60,[-19,997.8,0,997.2,40,996.6,85,996,130,993.6,165,992.8,174,992.4,190,987.4,210,981.8,228,978.6,243,977]]]:
		var path := []
		var lit := []
		for i in range(0,line[2].size(),2):
			var x: float = line[2][i]
			var y: float = line[2][i+1]
			var bend := smoothstep(205.0,270.0,x)
			# Beyond the box the rails turn in and end on the sloping side.
			path.append(kit.cast(x,y,FLANK,1.930).lerp(kit.cast(x,y,SIDE,1.8456+0.055),bend))
			lit.append(kit.cast(x,y-line[1]*0.62,FLANK,1.942).lerp(kit.cast(x,y-line[1]*0.62,SIDE,1.8456+0.066),bend))
		var k := kit.print_at(rail).z
		kit.on("black").tube(path,line[1]/k,8)
		# The light runs along the top in broken lengths: a digit to every ten pixels says how bright.
		var bright := kit.on("gilt")
		bright.shade = func(p: Vector3, _n: Vector3) -> float:
			var place := clampf(kit.print_at(p).x/10.0+2.0,0.0,line[0].length()-1.001)
			return lerpf(line[0][int(place)].hex_to_int(),line[0][int(place)+1].hex_to_int(),fposmod(place,1.0))/15.0
		var fine := []
		for i in lit.size()-1:
			for j in 6: fine.append(lit[i].lerp(lit[i+1],j/6.0))
		fine.append(lit[-1])
		bright.tube(fine,0.50/k,5)
		bright.shade = Callable()
	# They end on a post at the rack's corner, black against the fire and lit down its far side.
	kit.on("black").tube([kit.cast(-18.4,944.6,FLANK,1.930),kit.cast(-19.2,972,FLANK,1.930),kit.cast(-19.0,1000,FLANK,1.930)],1.9/kit.print_at(rail).z,8)
	_turret_dash(kit,"turret_ember",FLANK,1.9445,[-19.8,946,0.3,-20.5,960,0.5,-20.6,984,0.5,-20.2,999,0.3],0.9)
	kit.cut("black",kit.cast(279,925,SIDE,1.90),[275.6,923.6,281.4,921.8,282.8,923.2,281.2,925.8,276.2,927],0.02,0.006,0.002)
	kit.cut("black",kit.cast(245,977,SIDE,1.90),[241,976.4,246.8,975.2,248,976.8,243.6,979,241,978.8],0.02,0.006,0.002)
	# The lower lip: a flared skirt, burnt orange where the fire reaches it, black under the box.
	var lip := kit.on("turret_lip")
	var lip_light := func(q: Vector2) -> float:
		var hot := lerpf(1.0,0.52,smoothstep(58.0,88.0,q.x))*lerpf(1.0,0.78,smoothstep(98.0,120.0,q.x))
		var left := 88.0+1.7*(q.y-1003.0)
		var under := smoothstep(left-5.0,left+5.0,q.x)*(1.0-smoothstep(188.0,214.0,q.x+0.9*(q.y-1000.0)))
		# The rack throws its shade on the top of the lip.
		var shaded := lerpf(lerpf(0.50,0.86,smoothstep(1002.0,1015.0,q.y)),0.78,smoothstep(64.0,80.0,q.x))
		return hot*shaded*lerpf(1.0,lerpf(0.05,1.0,smoothstep(1003.0,1023.0,q.y)),under)
	lip.shade = _turret_tone(kit,lip_light,[[57,1008,58,1022,2.0,-0.35],[69,1009,66,1020,2.6,-0.3],[34,1008,30,1018,2.0,-0.2],[84,1008,80,1020,3.0,0.2],[88,1031,96,1029,2.4,0.6],
		[109,1019,119,1029,6.0,-0.45],[124,1014,130,1022,4.0,0.2],[140,1018,148,1026,5.0,0.2],[167,1008,162,1022,4.0,-0.6],[168,1026,175,1017,2.6,0.4],[176,1028,184,1024,2.0,0.3],[186,1023,190,1026,2.4,0.7],[194,1010,197,1024,3.4,-0.55]])
	const TOP := [-17,994.6,0,995,42,997,88,994,130,992,170,991.6,206,990]
	const FOOT := [-20,1015,-18.4,1019.6,-13,1021.8,0,1022.4,20,1024.6,50,1028,76,1031.6,92,1033.4,130,1034.6,150,1034,170,1031.4,185,1028.4,204,1024.8]
	var top := Shell.even(_v2(TOP),70)
	var foot := Shell.even(_v2(FOOT),70)
	var folds := []
	for i in 17:
		var fold := PackedVector3Array()
		for j in 70:
			if i == 0: fold.append(kit.cast(top[j].x,top[j].y-3.0,FLANK,1.70))
			elif i == 16: fold.append(kit.cast(foot[j].x,foot[j].y+0.5,FLANK,1.76))
			else:
				var q := top[j].lerp(foot[j],(i-1)/14.0)
				fold.append(kit.cast(q.x,q.y,FLANK,lerpf(1.865,1.955,sqrt((i-1)/14.0))))
		folds.append(fold)
	lip.sheet(folds,Vector3(1.0,0.7,0))
	_turret_brush(kit,"turret_lip",FLANK,1.9595,lip.shade,[[109,1007.6,104,1012,101,1017,1.6,1.1],[106.4,1020,105.4,1026,106.6,1031,2.6,0.45],[127,1033.2,138,1033.4,150,1032.6,1.3,0.5],[136.6,1021.6,139.6,1028.4,1.8,0.45],
		[131.6,1024,126.8,1030.2,1.3,-0.6],[108,1017.4,112,1021.4,1.3,-0.6],[121,1011,118,1016,116.4,1021,1.4,-0.5],[176,1026,170,1030.4,1.4,0.4],[156,1028,153.6,1031.6,1.6,0.8]])
	_turret_brush(kit,"turret_lip",FLANK,1.963,lip.shade,[[108,1008,102.6,1013,100.8,1019,102.4,1026,103,1031,7.0,-0.62],[108,1008,102.6,1013,100.8,1019,102.4,1026,103,1031,-4.0,0.30],
		[120,1008,117.6,1014,115.6,1021,-3.0,0.9],[120,1008,117.6,1014,116,1022,118,1031,6.0,-0.45],[163,1008.4,157.4,1016,152,1025,-3.6,1.15],[163,1008.4,157.4,1016,152,1025,8.0,-0.70],[177,1007,171,1017,165,1029.6,-4.0,-0.40],[177,1007,171,1017,165,1029.6,6.0,0.35],
		[187,1003,182,1011,177,1020,-6.0,0.55],[187,1003,182,1011,177,1020,5.0,-0.35],[195.6,1001,190,1008,184.6,1016,-4.0,0.7],[138,1007,134,1016,136,1026,-6.0,-0.22],[149,1010,146,1020,149,1031,-6.0,0.25]],true)
	lip.shade = Callable()
	const LIP := 1.968
	# Behind the box it is crumpled, and the fire lights every fold; it runs on into a haze of lit
	# dust that takes the end of the whole rack. Below it the shade is brown and has no edge.
	var skirt := _tail_tones(func(u: float, v: float) -> Vector3:
		var x := lerpf(-20.0,104.0,u)
		return kit.cast(x,lerpf(_height(top,x),_height(foot,x),v),FLANK,lerpf(1.865,1.955,sqrt(v))+0.0046),[
		"c66f3d b66436 a75930 974e29 914a27 994e29 8d4622 8c4721 80421d 7e4522 7b411f 47200b 48210b 5f3217 693c20 673c20 63371b 663b20 372113 2a190e 352013 3e2616",
		"c66d3b b76233 a9562b 9a4b23 90431d 96451f 8c3e1b 753514 7b3e1c 7a4020 97522c 944d26 7f411e 623217 472512 3d2010 58311a 6f4125 5e3721 28140b 1e0e08 1a0c08",
		"c76e3c bd6636 b25d30 a7542a a14f26 a85127 a55129 a45830 a35c35 9c5d39 a2603c a25b35 b96b40 8d4e2b 7a4121 824825 754426 633c24 53301c 542f1a 59321c 331b10",
		"ca713e c56c3c bd673a b66137 b55f35 c06436 bd6538 c97547 cb7c4f c67e55 b46e46 bd7043 cb7948 b96c40 b96c3d bc7547 9e633e 714428 64391f 764424 855130 603921",
		"cd7340 cd713f ca6c3d c7683a c76638 d1713f cb7343 d08154 c57d53 9b5f3c ae693e d2885b db8f60 d68f64 c7865f a56b47 805032 7b4726 754526 8c5938 72492f 7a4b2c",
		"d17542 d1713d cf6d3a cd6a38 cd6938 d07746 c8794a bb764f a16442 8d5434 9d5d37 b17450 9b6545 976040 8b593c 623720 482311 5d341c 5f3c27 5b3d2d 331f15 392013"],[
		"iiiiiiiiiiihhiiiiiiiiiijiijjiiiiiiijjkklmmlkkjjiiiiiiiiijjjjmleosrqqpqy", "iiiiiiiiiiiiiiihhiiiigffeeffggghijjgedcdgggfedcccbcegijlllka7ia36433002",
		"iiiiiiiiiiihhhggghiihhggffefgfgehjigb649fgggfd7hfcdfhiklmnpo9a70012339f", "iiiiiiiiiiihhhgehijihgfeefgjihffgikqokfefghjkkgjdccaehikkjlmnnd00059bje",
		"iiiiiiiiihhhhhhhhiiihhfffgjighgfgikmllmmljfddcegbdfdeghighkklnlddfggcfe", "iiiiiiiiiiiihhhiiiiihhgggijgggggiihgfffikligfdeeabefggggfghhiijllmlmnhb",
		"iiiiiiiiiiiiiiiiiiiiiiihhihgggghjjhhhghijkjiiggfeehkkeeghhjkgeghjkjknoe", "iiiiiiiiiiiiiiiiiiiiiiiijjjjighjkjhhhfkmllihiijjjkkkljikkiigeghighjjkg8",
		"iiiiiiiiiiiiihijjiiiiiijjjjkljjlkihiidjllkgghhijkljjkjjjhkkgghiiihjkkhd", "iiiiiiiiiiiiighijiihiiijjjjikllkjiijigjkkifhhffhkljjjiifbfjkihhijijmoce",
		"iiiiiiiiiijiiiijjihhiiijjjiijjkkjijjhhjjighjjhghlljjjilpihggihhikikmmdh", "iiiiiiiijjjjiijjjihhiiiijjjihillfekjghjigfikkjjilljjjlpigieegghiijklmej",
		"iiiiiiiiiiiiiijjiiihiiiijjjijlkg0dljgjkjhgjkjjkjkjiiloleiieeghhhklkjjei", "iiiiiiiiiiiiiiihijihiiiijjjjki452jmjhjkkjijjjkkjihgjmjfhkkjgghjklmjehil",
		"iiiiiiiiiiiiihgijjjiigikkkiikkhcfnmkilmmmkkklmlkjinpc00kmllmllmmoph0jop", "iiiiiiiiiiihhggjjkjijklllkhjklkhmmlkknppljjjlmlkjje200dpommnnqmoqslfrsq",
		"iiiiiiiiiiiiihhijjjijkkkkjjkkljgjiiijmmnjfiilmljhmoc9anmjijijmgnpi00163"])
	for row: Array in skirt:
		for i in 6: row[-1-i][1].a = i/6.0
	var brown := _tail_tones(func(u: float, v: float) -> Vector3:
		var x := lerpf(-10.0,142.0,u)
		return kit.cast(x,_height(foot,x)+lerpf(-2.5,31.1,v),FLANK,1.9475),[
		"d06d3a00 d1703d4d cb7140d0 c37445ff a3613eff 875032ff 834826ff 975d3dff 703f24ff 73442aff 4a2210ff 452110ff 402416ff 331e15ff 220f08ff 2b1309ff 36170be4 26140d8c 3720152d 2d191100",
		"d4784500 d47a474d cc7746d0 c57445ff 985532ff 7f4629ff 7e4221ff 8a4e2dff 67361dff 67361eff 4c210fff 431e0fff 3e1e11ff 2e150cff 261008ff 33150aff 39180ce4 27130b8c 34180e2d 2f150d00",
		"d47f4b00 d47f4b4d d4804cd0 c46f3fff 8e4b29ff 7a4023ff 793c1cff 774021ff 603119ff 562a15ff 4a2312ff 3f1e10ff 391a0eff 4b2010ff 39180fff 2d160fff 321a12e4 5327178c 5d2b182d 53291900",
		"ce7b4800 cd7a484a c77343c8 a8552af5 914b28f5 6c371ef5 673419f5 713e23f5 5f321bf5 432212f5 412111f5 391b0ef5 3b1b0ef5 3f1c0ff5 31160ef5 2c160ff5 371b11db 67351d87 7344292b 7b513600",
		"bf6d3f00 be6c3e3d ab5c32a7 8e4724cc 793d20cc 62331ccc 512a16cc 5f351fcc 522b17cc 442110cc 4a2411cc 431f0fcc 401c0dcc 411c0dcc 33170dcc 422214cc 63361fb7 95614170 8a5a3d24 6c493100",
		"a65b3400 a45a3325 8c492864 8444257a 753d227a 532b177a 552e197a 4f2b1a7a 4923127a 49210f7a 421f0f7a 3c1b0c7a 401c0d7a 411c0d7a 33170d7a 4222147a 63361f6e 95614143 8a5a3d15 6c493100",
		"9f583400 9e58340e 8e4d2c26 7b40242e 8949292e 582c172e 552b182e 4825162e 3f1e102e 3c1c0e2e 33180c2e 5128122e 401c0d2e 411c0d2e 33170d2e 4222142e 63361f29 95614119 8a5a3d08 6c493100",
		"8b4e2d00 894c2c00 7a432600 793c1f00 753c1f00 4f261300 542a1600 41211300 361b1000 32190d00 361a0c00 703b1e00 401c0d00 411c0d00 33170d00 42221400 63361f00 95614100 8a5a3d00 6c493100"])
	var haze := _tail_tones(func(u: float, v: float) -> Vector3: return kit.cast(lerpf(-84,36,u),lerpf(908,1068,v),FLANK,1.990),[
		"e56d2800 e16a2700 de692600 dd6a2900 d3682c00 d16a3100 cf6c3700 ca6b3900 c6693900 c2673700 c0663700 c5693800 c5693800 ce6d3b00 d3703c00 c86a3900",
		"d8672500 d9672600 de692600 ef732c00 f2773200 e2723500 d7703900 cd6c3a00 c5693800 b5603405 b15e3307 b4603403 bd643600 c5693800 cc6c3a00 c5683800",
		"ce622400 d2642400 cd612400 df6b2900 e16f2f00 d36b3200 d66f3800 d4703c00 cd6d3b00 c6693903 ca6b3a00 c86a3901 cc6c3a00 cb6c3a00 cc6c3a00 cc6c3a00",
		"cc612300 d4652500 e06a2700 e36d2a00 da6b2d02 d1693106 d06c3704 d16e3b02 d4703d01 d7723d01 d4713d02 d5713d01 d6723d00 cb6b3a00 cb6c3a00 c76a3900",
		"dd692600 f1722a00 ec702900 db69280c d76a2d13 d46b3217 ce6b361f c86a382a cc6c3a27 cf6e3b26 cd6d3b23 d06e3b12 cc6c3a09 ba633505 bf653700 c4683800",
		"f1722a00 f9762b00 f8762b00 e06b2916 cc642a37 d76d3333 d66f3937 d06e3b44 d8723e3b de763f2f e3784118 d9733e18 c86a3915 b7613409 b9623500 ba633500",
		"f9762b00 ee712900 ee712906 f5762d0c db6c2d40 d26a325f d66f3969 db743e65 d3703c7a d16f3c7f d9733e56 d06e3b3e c5683822 c4683804 c4683800 bb633500",
		"e96e2800 e96e2800 ef722909 f0732c1f e571304f dc6f347c d26d389f d16f3bab d2703caf cf6e3bb0 ca6b3a95 ce6e3b59 c96b3a27 c6693905 c3673800 bb643600",
		"f2732a00 f2732a00 e96f2917 d7682851 d96c2e76 e173369f db733bcb d0703dd5 c96c3bd1 c76b3bd0 c36939b5 c168397d c46a3a37 c56a3a07 bc663700 b9643700",
		"e76e2900 e56e2904 ed722a15 e56f2c4b de6f3083 dd7337b8 df783feb d47440ed c26b3cd6 ba6639c8 bc673ac0 c06a3b8a c56c3c40 c56d3c0a bc673a00 bb673900",
		"e76f2a00 dc6a280f de6b292d e4702d51 e2733384 e77a3cbc ef8347ed e58149ed cc7342e4 b8683bc2 bb6a3cbf c36e3f8c ca72413e d0754306 d87a4500 d97b4600",
		"fc7a2f00 e9712b03 e46f2a27 de6e2d59 db713389 db763bb9 da7b43e3 d37a46e8 d07846e3 d47b47ea ce7745c7 c974448b d078463c d57b4805 e1824c00 e7864e00",
		"e7712c00 e46f2b08 e7712c23 e5722f53 dd733589 d6753cb5 db7d46e0 e0844ded da814ced dc824ded e1854ec7 e6885072 e6885025 e7895100 ed8c5300 e0844e00",
		"de6d2a00 e6712c07 ef762e18 f0793244 e87a3984 e07c40ba da7e47db da824de9 d9824ee8 cf7c4ad9 c47546bf c978488e d17d4b42 d6804d08 db834e00 d27e4b00",
		"e5712c00 eb742d03 e5712c28 ec77324a ee7d3b7f e57f42bb d87e48d8 cc7a49d1 d17e4cda d4804ddf cf7d4bc5 d8824e85 dc844f36 e3895201 e78b5300 df865000",
		"e36f2c00 e5712c08 ee752e1a f77d3436 ed7d3a80 d8783fb5 c47241bd c77747ca da834fe8 d6814de2 d5804dc7 db844f83 df865033 e98c5400 ec8e5500 e2885200",
		"dd6d2b00 e26f2b0b ea732d20 f57c343a f2803c7a e57f42bb d07945cd cb7a48d0 cf7c4bd6 cd7b4ad3 d37f4cc7 e288527b e1885130 e4895201 eb8d5500 de865000",
		"cd652700 c25f2528 d4682938 e774314d e3783880 df7c41af db7f48cf d27e4bce d5804dd4 dc844fde e08751bd e4895272 df865130 df865003 de865000 d6814d00",
		"e06e2b00 c9632716 d3682925 e8753131 e4783852 d8783f6e ce78447a c979487c d5804d87 d27e4c85 d37f4c78 d6814d52 ce7c4a2a da834f04 dd855000 df865000",
		"d76a2900 d76a2904 d569290b de702f12 d972361b cf733c22 c9754326 bf724425 c1744626 d07d4b2b de855027 e0875119 d6814d0c c8794803 c8784800 cf7d4b00",
		"dc6c2a00 db6b2a00 d4682900 de702f00 dd743600 d0743c00 bd6e3f00 b66d4100 ba704300 d8824e00 e4895200 e4895200 e68b5300 d27f4c00 c7784800 cf7c4b00"])
	_melt(kit.hero.cover_turret,"TailVeil",[cloth,roll,brown,skirt,haze])
	# The ledge of the rack above it.
	_turret_dash(kit,"black",FLANK,LIP+0.004,[40,996.8,0.5,56,997.2,1.0,85,997,1.0,89,1000,0.5])
	_turret_dash(kit,"turret_box",FLANK,LIP+0.001,[41,999.4,0.6,62,999.4,0.9],0.35)
	kit.plate("shade",Vector3(1.936,0.2,1.7),FLANK,[84.8,993.6,88,993,91.4,997,91,1003,87,999.8],0.02,0.0,0.002,0.7)
	# Shot has torn the lower edge into tongues: two curled lips catch the fire above dark rents.
	_turret_dash(kit,"turret_peach",FLANK,LIP,[78.8,1015.4,0.3,76,1018.8,0.75,71,1024.8,0.75,68.6,1026.8,0.3],0.94)
	_turret_dash(kit,"turret_peach",FLANK,LIP,[40.6,1003.8,0.3,42.6,1002.4,0.8,46.6,1002.6,0.55,51,1004.2,0.35,53.6,1006.8,0.1],0.92)
	_turret_dash(kit,"turret_peach",FLANK,LIP,[45.6,1025.8,0.2,48.4,1026.4,0.5,51.4,1027,0.1],1.0)
	kit.plate("turret_rust",Vector3(LIP,0.1,2.0),FLANK,[68.6,1028,71,1025.4,75,1023.8,77,1025.4,76.4,1028.6,74.8,1032.8,70.6,1031.8],0.004,0.002,0.0006,0.45)
	kit.plate("black",Vector3(LIP,0.1,1.7),FLANK,[97,1027.6,98.6,1025.8,100.2,1027.4,99.4,1030,100.8,1034.6,96,1034.6,97.6,1030],0.004,0.002,0.0006,0.3)
	kit.plate("turret_deep",Vector3(LIP,0.1,1.5),FLANK,[107.4,1026.2,111,1024.6,110,1022,113,1023,114,1020,116,1022.4,119,1018,118.6,1022.6,120.4,1022.6,118.6,1026,118,1029.6,116,1029.4,113,1031,110.6,1028.6],0.004,0.002,0.0006,0.6)
	kit.plate("turret_deep",Vector3(LIP,0.1,1.1),FLANK,[152,1023.4,157,1023.8,160,1021,165,1018.6,163.8,1024,161,1029,158.4,1032.6,156.6,1030,157.6,1026.8,153.6,1025.6],0.004,0.002,0.0006,0.4)
	kit.plate("black",Vector3(LIP,0.1,1.1),FLANK,[150.4,1029.6,151.6,1031.6,155,1034.6,148.6,1035.4],0.004,0.002,0.0006,0.3)
	kit.plate("turret_rust",Vector3(LIP,0.1,0.9),FLANK,[178.6,1019.4,181.4,1021.6,184.6,1021.2,182.4,1025,179,1027.4,180.4,1023.4],0.004,0.002,0.0006,0.6)
	kit.plate("turret_rust",Vector3(LIP,0.1,0.7),FLANK,[203.6,1010.4,204,1015,202.2,1020.4,199.4,1025,198.2,1021,200,1014],0.004,0.002,0.0006,0.55)
	kit.plate("turret_rust",Vector3(LIP,0.1,2.6),FLANK,[31.6,1019.4,33.4,1018.2,36,1019,38,1016.2,39,1017,37.6,1021.4,35.4,1024.4,35.6,1021.6,33,1021.4],0.004,0.002,0.0006,0.35)
	_turret_flecks(kit,"turret_rust",FLANK,LIP,[[11,1011,1.1,1.0],[51.6,1025.4,1.1,1.0],[3.6,1023.8,1.5,0.8],[144.2,1033,1.2,1.1],[144.6,1012,1.0,1.4]],0.4)
	# The stay ends in a round nut, brassy on top.
	kit.plate("turret_deep",Vector3(LIP,0.1,0.7),FLANK,[190.6,1016.4,191.8,1013,196.4,1012.8,198.4,1017,197,1021.6,193,1021],0.004,0.014,0.006,0.6)
	_turret_flecks(kit,"gleam",FLANK,LIP+0.018,[[193.6,1011.8,1.7,1.2]],0.72)
	_turret_flecks(kit,"gleam",FLANK,LIP+0.004,[[179,1027.8,1.4,1.2],[33.4,999.2,1.5,1.0]],0.8)
	_turret_flecks(kit,"turret_pale",FLANK,LIP+0.004,[[133,1013.6,1.1,1.0],[144.4,1014.2,0.9,0.7],[128.8,1019.8,0.8,1.0],[110.4,1022,0.8,0.9],[88.6,1030.6,1.4,1.2]],0.62)
	_turret_flecks(kit,"bone",FLANK,LIP+0.004,[[12.4,999.6,1.4,1.2],[19,1005.4,1.0,1.2]])

# ---- Roof --------------------------------------------------------------------------------

# The painter's light on a small flat face: a ground tone with soft strokes laid over it.
# Each stroke is [x, y, x, y, reach, amount], in cover pixels and in shares of the pigment.
# One more value makes it a stain with a firm edge.
static func _roof_light(p: Vector2, ground: float, strokes: Array) -> float:
	var out := ground
	for s: Array in strokes:
		var d: float = p.distance_to(Geometry2D.get_closest_point_to_segment(p,Vector2(s[0],s[1]),Vector2(s[2],s[3])))/s[4]
		out += s[5]*exp(-d*d if s.size()<7 else -d*d*d*d)
	return clampf(out,0.0,1.0)

static func _roof_shade(kit: Kit, ground: float, strokes: Array) -> Callable:
	var lit := func(p: Vector3, _n: Vector3) -> float:
		var c := kit.print_at(p)
		return _roof_light(Vector2(c.x,c.y),ground,strokes)
	return lit

# A face between an upper and a lower edge, standing `proud` of the plane through `at`,
# with corners enough to carry those strokes.
static func _roof_face(kit: Kit, pigment: String, at: Vector3, out: Vector3, proud: float, top: Array, foot: Array, ground: float, strokes := [], cols := 16, high := 12) -> void:
	var n := out.normalized()
	var one := Shell.even(_v2(top),cols)
	var two := Shell.even(_v2(foot),cols)
	var rows := []
	for i in high:
		var row := PackedVector3Array()
		for j in cols:
			var q := one[j].lerp(two[j],float(i)/(high-1))
			row.append(kit.cast(q.x,q.y,n,n.dot(at)+proud))
		rows.append(row)
	var shell := kit.on(pigment)
	shell.shade = _roof_shade(kit,ground,strokes)
	shell.sheet(rows,n)
	shell.shade = Callable()

# A drawn line that swells and thins: `flat` holds x, y and half its width there.
static func _roof_line(kit: Kit, pigment: String, at: Vector3, flat: Array, near := 0.0, sky := 1.0, sides := 6) -> void:
	var c := kit.print_at(at)
	var seat := kit.frame(at)
	var path := []
	var radii := []
	for i in range(0,flat.size(),3):
		path.append(seat*Vector3((flat[i]-c.x)/c.z,(c.y-flat[i+1])/c.z,near))
		radii.append(flat[i+2]/c.z)
	var shell := kit.on(pigment)
	shell.sky = sky
	shell.tube(path,radii,sides)
	shell.sky = 1.0

# Cloth wound or folded between two edges, with its creases pressed in and its light painted on.
static func _roof_cloth(kit: Kit, pigment: String, at: Vector3, one: Array, two: Array, deep: float, folds: Array, ground: float, strokes := [], high := 34, sides := 18) -> void:
	var shell := kit.on(pigment)
	shell.shade = _roof_shade(kit,ground,strokes)
	shell.loft(kit.trace(at,one),kit.trace(at,two),deep,kit.frame(at),kit._folds(at,folds),0.0,0.0,high,sides)
	shell.shade = Callable()

# ---- Roof --------------------------------------------------------------------------------

# The weapon station: a ring of blocks round the commander, near-black at the front.
static func _station(kit: Kit) -> void:
	kit.page(3)
	var at := kit.point(400,845,-0.42)
	var front := STATION.z
	# Shadow behind and below the blocks, so no sky leaks between them and the roof.
	kit.cut("black",kit.depth(364,814,-0.16),[355,797,374,796,376,830,340,832,344,818],0.02,0.0,0.004,0.3)
	kit.cut("black",kit.point(400,860,-0.20),[284,846,322,838,366,828,466,826,468,862,484,866,484,896,284,900],0.10,0.0,0.004,0.3)
	# The great box: a broad frame, and a panel let into it that gives back a little grey light.
	kit.plate("roof_case",at,front,[363.6,819.8,381,819.6,384.6,819,400,817.4,418,816.4,434.4,816,436.8,817.2,435.4,819.4,432.6,820.4,432.8,864.6,416,866.4,390,870.2,368.6,872,366,867,364.6,830],0.30,0.0,0.003,0.2)
	_roof_face(kit,"roof_case",at,front,0.003,[364.4,820.6,384,819.8,433.6,817.2],[367,870.6,390,869.4,432.4,864],0.13,[[367.4,838,368.6,868,1.6,0.34],[371,858,374,868,7,0.40],[377,863.4,431,858.6,2.4,0.34],[386,867,432,863,3.5,0.34],[432,822,432.2,862,1.4,0.42],[372,830,373.6,856,3,0.14],[400,818.6,414,818,2,0.2],[420,866,432,864,4,0.25]],26,18)
	_roof_face(kit,"roof_case",at,front,0.0055,[375.6,823.6,400,821.2,429.8,820.4],[376.8,861.6,404,859.6,430.4,856.6],0.05,[],10,6)
	_roof_face(kit,"roof_inset",at,front,0.0075,[376.6,824.4,400,822.4,428.6,821.6],[377.2,861.2,404,859.2,429,856.4],0.26,[[404,846,410,843,14,0.52],[394,853,414,851,8,0.16],[384,844,385,851,6,0.26],[405,832,409,834,10,0.14],[377,823,429,820.6,5,-0.30],[430,824,430.6,856,5,-0.50],[377,826,377.6,842,4,-0.22],[389,846,390,850,3.4,-0.10],[398,838,399,840,4,-0.07],[419,842,420,848,4.5,-0.08]],26,20)
	_roof_line(kit,"roof_edge",at,[377,861.8,0.2,388,860.9,0.45,396,860.2,0.7,404,859.6,0.3,412,858.9,0.6,422,857.8,0.75,431,857,0.5],0.010,0.34)
	_roof_line(kit,"gleam",at,[410.8,854.4,0.5,412.2,854.3,0.8],0.012,0.42)
	_roof_line(kit,"roof_edge",at,[370,819.4,0.3,384,819,0.5,400,817.8,0.6,418,816.8,0.6,434,816.4,0.4],0.002,0.26)
	# The second box: a lid with its lip, a recess with an upright handle, a shelf bent under it.
	kit.plate("roof_case",at,front,[433.2,821.4,446,820,463,819.4,466.2,820.6,467.6,823.6,468,858.4,463,862,433,865.2],0.28,0.010,0.004,0.2)
	_roof_face(kit,"roof_case",at,front,0.013,[433.6,821.8,448,820.6,466.4,820.8],[433.2,864.4,448,863.2,467.4,859.4],0.12,[[437,827.2,450,826.8,1.0,0.42],[450,826.8,463,825.6,1.2,0.44],[462.6,828,463.2,840,2.6,0.30],[433.6,824,434,862,1.4,0.34],[464.6,844,465.6,858,1.3,0.22],[436,862,458,859.6,3.5,0.34],[461,860,465,861,2.5,0.45]],26,22)
	_roof_face(kit,"roof_inset",at,front,0.016,[436.4,829.6,460,828.4],[436.6,843.4,460,842.4],0.42,[[437,831,439.6,842,3.4,-0.55],[451,831,452,838,5,0.20],[446,840,456,840,4,0.12],[444,832,444.4,842,1.4,-0.25],[459.4,830,459.6,842,1.4,-0.15]],18,12)
	_roof_face(kit,"roof_inset",at,front,0.016,[435.4,846,446,846.6,461,845],[435.4,860,461,858],0.40,[[446,851,452,853,8,0.14],[436,859.8,460,858,2.5,-0.2]],10,8)
	_roof_face(kit,"black",at,front,0.0165,[461.6,842,463.8,842],[461.6,858,463.8,858],0.2,[],2,2)
	_roof_line(kit,"roof_edge",at,[441.7,833.2,0.4,441.8,835.4,0.9,441.6,839.6,0.85,441.4,843,0.3],0.026,0.75)
	_roof_line(kit,"roof_edge",at,[430.4,841.4,0.4,433,842.8,0.7,437,844.2,0.85,441,844.9,0.95,445,845,0.9,447.4,843.9,0.7,453,843.4,0.7,460,843,0.4],0.026,0.55)
	_roof_line(kit,"straw",at,[432.6,820.4,0.35,440,819.6,0.5,450,818.8,0.5,458,818.2,0.7,463,817.9,1.0,465.6,818.6,0.6,467.2,820.6,0.3],0.010,0.8)
	# Brass on it and at the corner.
	_roof_line(kit,"roof_copper",at,[460.8,840.2,0.5,463,839.8,1.0,465.4,839.6,0.6],0.026,0.55)
	_roof_line(kit,"roof_spark",at,[454.8,854.5,0.5,456,854.7,0.9,457,855.2,0.5],0.026,0.62)
	_roof_line(kit,"roof_gold",at,[460.6,860.2,0.4,461.6,861.2,0.9,462.4,862,0.4],0.026,0.6)
	# Copper-brown blocks to the left turn away round the ring, stained and chipped.
	var near := kit.point(352,846,-0.40)
	var turned := STATION*Vector3(-0.41,0,0.91)
	kit.plate("roof_copper",near,turned,[339.2,827.6,350,826,364,824.8,365.4,840,366,866,356,866.6,345.6,868.4,341,868.4,339.6,850],0.02,0.0,0.002,0.4)
	_roof_face(kit,"roof_copper",near,turned,0.003,[339.2,828,350,826.4,363.8,825.2],[340.8,868,350,867.2,365.8,865.8],0.54,[[346.4,831.6,350.2,836.2,3.6,-0.21,1],[359.6,833,360.6,847,2.7,-0.21,1],[349.6,857,351,864,4.6,-0.21,1],[343,834,343.4,841,1.8,-0.14,1],[353.2,843.6,357.6,830,1.6,0.26],[343.4,846.4,349,848.4,2.2,0.30],[357.4,852,359.6,864,2.0,0.22],[362.6,850,363.8,860,1.4,0.22],[340.2,830,341,864,1.2,-0.24],[354,828,362,827.4,1.4,0.18],[341,827,363,825,1.0,-0.2]],26,36)
	kit.plate("black",near,turned,[340,860.4,344.4,859.8,345.8,863,345.6,868.8,340.4,869],0.0,0.006,0.001,0.3)
	kit.plate("black",near,turned,[340.6,830.2,343.6,830,343.2,831.4,341,832],0.0,0.005,0.001,0.4)
	kit.plate("black",near,turned,[359.6,860.2,361.8,861,362,862.4,360.4,862],0.0,0.005,0.0005,0.4)
	kit.plate("black",near,turned,[361.6,864.2,364.2,863.6,365.2,866.6,362,867],0.0,0.005,0.0005,0.4)
	var far := kit.point(329,846,-0.30)
	turned = STATION*Vector3(-0.50,0,0.86)
	kit.plate("roof_copper",far,turned,[320.8,833,328,831,335.2,829.4,335.8,845,336.2,859.6,328,860.6,321.4,861.4],0.02,0.0,0.002,0.4)
	_roof_face(kit,"roof_copper",far,turned,0.003,[319.6,833.8,328,831.4,336,829.6],[320.6,861.2,328,860.2,336.6,859.2],0.54,[[334.4,831,335,840,1.7,0.40],[333.6,840,334.8,858,2.2,0.20],[320.4,835,321.4,858,1.6,-0.26],[327,851,329,857,3.0,0.30],[326.4,836,327.6,843,3.0,-0.20,1],[323.4,844,324,850,1.6,0.18],[331,846,331.6,850,1.6,-0.14,1]],14,26)
	kit.cut("black",kit.point(338,846,-0.37),[336.4,828.2,339.2,827,339.8,846,340.8,868.4,336.8,869.4],0.10,-0.02,0.001,0.5)
	# Under them a rounded lug with a stud.
	_roof_cloth(kit,"roof_shield",kit.point(327,865,-0.37),[320.6,861.6,325,860.2,330,860,334,861],[321,869.4,325,870.6,330,870.8,334.6,870],0.5,[],0.40,[[327,863,331,863,3,0.25],[321,862,321.4,869,1.6,-0.2]],12,12)
	_roof_line(kit,"roof_lid",kit.point(331.4,860,-0.42),[330,861,0.4,331.4,860,0.8,332.6,860.4,0.4],0.0,0.8)
	# The olive block, softer, with its foot in the light.
	var olive := kit.point(300,850,-0.24)
	turned = STATION*Vector3(-0.66,0,0.75)
	kit.plate("roof_olive",olive,turned,[297,834.8,308,833.6,318.2,831.8,318.6,848,318.8,864.4,308,865,297,866],0.02,0.0,0.002,0.4)
	_roof_face(kit,"roof_olive",olive,turned,0.003,[297,835,308,834,318,832.2],[297,865.6,308,864.8,318.6,864.2],0.44,[[304,838,315,838,4,0.10],[301,847.6,309,849,1.2,0.22],[310,847.4,317,843.6,1.4,-0.18],[303,855,303.6,860,3,-0.14],[313,854,314,860,3,0.10],[306,857.6,306.6,861.6,0.9,0.22],[299,835,299.6,866,2.6,-0.40],[317.8,834,318.4,860,1.2,-0.2]],20,26)
	kit.cut("black",kit.point(320,848,-0.32),[317.6,831.6,320,830.8,321,862,318.2,865],0.06,0.0,0.001,0.1)
	kit.cut("black",olive,[300.4,837,302.8,836.2,303,842,301.4,843.6,300.2,841.4],0.0,0.012,0.001,0.3)
	# A bracket with a bite out of it, and the leather tongue that hangs from it in a crook.
	var hook := kit.point(292,860,-0.36)
	_roof_face(kit,"roof_mauve",hook,TURRET_VIEW.z,0.0,[279,838.6,286,839,293,838.8,300.4,837],[281.6,846.4,285,849.6,290,850.4,294,849,300,845],0.58,[[281,840,284,844,2.6,0.20],[285,845,290,847,2.6,0.34],[295,840,298,844,3.4,-0.24],[292,846,292.6,848,1.6,-0.2]],16,12)
	_roof_face(kit,"black",hook,TURRET_VIEW.z,0.004,[284.8,838.4,293.8,838],[286,842,291.6,841.6],0.25,[],3,3)
	_roof_face(kit,"black",hook,TURRET_VIEW.z,-0.004,[284.6,850,292,850,297.4,852.4,298.8,860],[286.4,870,291,871.4,297,869.6,298.8,863],0.25,[],8,5)
	_roof_face(kit,"roof_mauve",hook,TURRET_VIEW.z,0.004,[287.2,851.8,290,851.4,293.6,852.4,296.4,856,297.4,861],[288.6,861,289.6,866.8,292.4,868.4,296,866.4,297.4,862.6],0.50,[[289,854,290.4,858,2,0.16],[294.4,853,297,861,1.4,0.34]],12,10)
	_roof_line(kit,"wall",hook,[293.4,852.6,0.3,295.8,855.8,0.7,297,860.4,0.95,296.6,864.4,1.0,294.6,867.2,1.05,292,868.2,0.9,289.6,866.6,0.4],0.010,1.0)
	_roof_line(kit,"black",hook,[290.6,855.6,0.5,292,856.6,1.0,293.8,858,0.5],0.010,0.3)
	_roof_line(kit,"black",hook,[288,859.6,0.6,291,860.4,0.8,293.4,861.6,0.95,294.4,864,0.9,293.4,866.2,0.9,291.4,866.8,0.4],0.016,0.3)
	# Behind them dark cloth, and a brown roll with the fire under it.
	var back := kit.point(272,850,-0.10)
	_roof_cloth(kit,"roof_dusk",back,[259,839,264,838,272,838,281,837.4,286,838],[260,851,266,853,274,852,281,850.6,287,850.4],0.5,[],0.62,[[264,846,270,848,5,0.3],[279,844,281,850,4,-0.4]],16,12)
	_roof_cloth(kit,"roof_shield",kit.point(274,856,-0.12),[261,853.4,266,851.4,272,849.8,279,850,287,850.8],[261.6,859.8,268,861.6,276,862,282,861.6,288,860.6],0.6,[],0.40,[[279,852,281,856,3.4,0.24],[262,857,268,859.6,2.6,-0.34],[269,853,272,856,2.6,0.14],[274.4,851,275,858,1.0,-0.16],[276,860.4,287,859.4,1.4,-0.3],[261,852.6,272,849.8,1.5,-0.26],[272,849.8,287,850.8,1.5,-0.26]],22,14)
	# The worn rim over all of them, gold where it catches the fire, with its shadow under it.
	var rim := kit.point(320,829,-0.45)
	_roof_line(kit,"black",rim,[266,835.6,0.7,274,837.2,1.2,284,836.8,1.4,300,834.2,1.5,320,829.4,1.6,336,826,1.6,349,821.6,1.3,364,820.4,0.8],-0.006,0.3)
	kit.cut("black",rim,[296,834.6,320,829.4,336,825.8,349,821.6,363.4,820.4,364,825,350,826.4,339,828.2,335.4,829.4,328,831.2,320.6,833.2,308,836.4,297,838],0.0,0.0,0.0005,0.3)
	_roof_line(kit,"roof_dusk",rim,[338,825.6,0.8,349,821.8,1.4,364,820.6,1.5],0.0,0.8)
	_roof_line(kit,"straw",rim,[289,834,0.3,294,832.2,0.9,304,830.4,0.75,312,828.4,1.0,320,826.6,1.15,330,824,1.25,340,821.4,1.1,349.4,819.4,0.6],0.010,1.0)
	_roof_line(kit,"roof_spark",rim,[292,833.4,0.2,300,831.2,0.5,308,828.6,0.2,316,826.7,0.6,326,824.2,0.7,334.6,822.2,0.9,342,820.4,0.5,348,819,0.2],0.017,1.0)
	_roof_line(kit,"straw",rim,[269,835.8,0.3,275,834.6,0.6,281,834.8,0.5,285,836,0.2],0.010,0.8)
	_roof_line(kit,"roof_lid",rim,[333,824.2,0.5,334.8,823.2,1.1,336.6,822.6,0.4],0.022,1.0)
	# Folded canvas on the roof edge, half under the blocks, and the strap beside it.
	_roof_cloth(kit,"roof_sail",kit.point(268,866,-0.10),[247,866,254,863.4,266,860.6,277,859.4,286.4,859.4],[248,873,256,871.4,264,870.6,273,871.8,286,866.2],0.45,[[250,868,278,862.8,1.6,1.2],[272,865.2,286,863.2,1.2,0.9]],0.40,[[254,864.4,284,860.8,1.2,0.72],[262,867.6,276,863.8,1.5,-0.38],[270,865.8,286,863.4,0.9,-0.42],[256,869,264,866.8,1.2,0.22],[274,868,284,865,1.3,0.12],[262,870,272,871,1.2,-0.2],[262,866,267,865.4,0.8,0.16]],34,28)
	_roof_line(kit,"roof_spark",kit.point(268,866,-0.13),[257,862.8,0.2,266,860.8,0.6,276,859.6,0.7,284,859.6,0.5,286.4,860.4,0.2],0.0,0.8)
	_roof_cloth(kit,"roof_sail",kit.depth(250,870,1.396),[227.6,873.2,231,870.2,237,867.4,245,865,252,865.4,257.6,869.4],[228.4,875.4,233,876.8,240,878,248,879.2,253.6,878.6,257,876.6],0.5,[[232,874.6,254,875.4,1.1,1.0],[236,870.6,250,868,1.2,1.1]],0.74,[[228.6,873,231,871.4,1.8,0.2],[255,867,259,874,2.4,-0.55],[240,878.4,256,879,1.6,-0.45],[243,866,251,866,1.3,0.26],[231,873.6,246,869.6,0.9,-0.24],[236,876,252,874.6,0.8,-0.22],[232,871.4,243,868,0.9,0.22],[238,873.6,250,872,1.0,0.12]],28,24)
	_roof_line(kit,"straw",kit.depth(255,872,1.41),[256.6,877.4,0.4,259.6,877.2,0.9,264.6,876.8,0.3],0.0,0.7)
	kit.cut("black",kit.depth(255,872,1.42),[252.4,871,254.6,870.6,255.4,872.4,254,873.8,252.6,873],0.0,0.004,0.0005,0.3)
	var ledger := kit.depth(300,872,1.36)
	_roof_line(kit,"roof_shield",ledger,[299,868,0.8,304,867.6,1.8,318,867.4,2.0,330,867.8,1.6,338,868.6,0.6],-0.030,0.55)
	_roof_line(kit,"roof_tan",ledger,[298.6,864,0.3,303,863.8,0.9,311,863.4,0.8,317.8,862.8,0.4],-0.020,0.40)
	_roof_line(kit,"roof_cord",ledger,[265.4,870.2,0.4,267,871.8,1.1,269.6,873.6,1.4,275,874.2,1.4,280.4,874,1.3,282.4,872.4,0.6],0.0,1.0)
	_roof_line(kit,"gleam",ledger,[282.4,871.6,0.5,283.8,870,1.2,285,868.8,0.4],0.0,1.0)
	_roof_line(kit,"roof_cord",ledger,[285.4,871.8,0.9,291,872.6,1.6,298.6,873.4,1.6,302,871.4,1.4,305.4,869.6,1.3,310,870.8,1.4,316,871.6,1.5,322,872.2,1.2,324.8,875.4,0.6],0.0,1.0)
	_roof_line(kit,"roof_cord",ledger,[325.4,871.6,0.4,329,870.8,1.0,333,871.2,0.8,336,872.6,0.3],0.0,0.9)
	_roof_line(kit,"gleam",ledger,[287,871.8,0.3,293,872.2,0.6,298.6,872.4,0.6,305.4,868.7,0.7,311,870,0.6,321.4,871,0.4],0.007,0.7)
	kit.cut("black",kit.point(300,872,-0.05),[249,877,258,872.6,262,871,290,869,346,868.6,346,900,249,902],0.04,0.0,0.003,0.5)
	# The wrapped post at the back corner leans, lit from the left, in long slanting turns.
	var post := kit.point(204,840,0.55)
	_roof_cloth(kit,"roof_wrap",post,[193.2,800.6,194,810,195.6,828,197.4,846,199.8,870,200.6,882],[208.8,799.4,209,810,209.6,828,210.8,846,213,870,214,882],0.9,[],0.68,
		[[209,802,214,880,5.0,-0.55],[193.4,802,200,874,1.2,-0.25],[198.6,804,203,868,2.6,0.12],[202,846,203,852,4,0.14],[202,828,203,834,4,-0.10]],40,20)
	for turn in [[195.4,814.6,200.6,812.6,206,809.6,0.7],[196.6,827.2,201.6,825,206.8,821,0.4],[198,831.4,201.6,830,204.6,828.2,0.3],[198,841.8,202.6,839.6,207.4,836.2,0.8],[199,851.8,203,850.6,206,849.4,0.55],[201,863,205,861.8,208.6,860,0.3]]:
		var strong: float = turn[6]
		_roof_line(kit,"roof_wrap",post,[turn[0],turn[1],0.2,turn[2],turn[3],0.35+0.5*strong,turn[4],turn[5],0.2],0.036,0.55+0.3*strong)
		_roof_line(kit,"roof_wrap",post,[turn[0],turn[1]+1.5,0.2,turn[2],turn[3]+1.7,0.4+0.6*strong,turn[4],turn[5]+1.5,0.2],0.036,0.26-0.2*strong)
	_roof_line(kit,"straw",post,[206.2,803.4,0.4,207,806,0.9,206.8,809.6,0.9,206.2,812.6,0.3],0.036,0.75)
	kit.cut("wall",kit.point(200,800,0.50),[191.8,801,194,798.8,198,799.8,200.4,798.4,204,799.4,208.4,797.8,209.6,800.6,203,802.2,197,801.8,193,803.2],0.03,0.0,0.002,0.7)
	_roof_line(kit,"roof_gold",post,[201.6,873.9,0.4,203.6,873.6,0.9,205.6,873.5,0.4],0.040,0.7)

# A slumped canvas pack hangs behind him: a lit, creased flap over its shoulder, straps
# that fall unevenly from it, and a torn lower edge.
static func _lid(kit: Kit) -> void:
	kit.page(4)
	_commander_paint(kit,"commander_pack","pack",[247,761,236,764,226,767,217,771,213,777.4,212.2,782,212,795,208.6,797,208,806,208.4,816,209.2,825,215,829.8,220.6,836,220.4,839.6,227,842,230.6,841,234,845.4,238,847.2],[262,759,272,759.2,276,760.6,284,762.2,290,764,284,772,276,790,274,810,272,830,262,838.4,250,840.4,245,846.6,238,847.2],64,34,_commander_seat(kit,[[210,800,0.150],[212,825,0.140],[238,765,0.030],[238,800,0.050],[238,845,0.080],[262,800,-0.130],[284,765,-0.190],[262,836,-0.060]]),0.020,0.012,0.060)
	_commander_paint(kit,"commander_flap","flap",[264,758,247,760.8,236,763.8,226,766.8,217,770.8,213,777,212,782,212.4,795.4],[268,759.4,256,762.6,244,766.8,238,772,233,780,229.8,790,228.6,798],40,20,_commander_seat(kit,[[212,785,0.170],[214,775,0.160],[238,765,0.066],[230,785,0.090],[266,759,-0.060]]),0.010,0.012,0.010)
	_commander_paint(kit,"commander_crest","crest",[244,769.6,248.6,767,258.6,763.4,270,759.6],[241.6,767.4,247.6,763.4,257.6,760.2,270,757.6],20,5,_commander_seat(kit,[[244,767,0.090],[268,759,-0.045]]),0.004,0.004,0.008)
	# Frayed corners.
	for torn: Array in [[207.6,794.4,211.6,796.6,213,800,209,802],[213.4,773.4,214.8,769.4,217.4,770.2,216.6,773.4],[219.4,838.6,220.4,834.8,224,836,223,841],[228.4,839,232.6,840,235.4,846.0,234.2,848.4,238.4,847.0,242,847.8,247,846.0,246,842,236,837]]:
		kit.cut("black",kit.depth(torn[0],torn[1],0.120),torn,0.02,0.0,0.002,0.4)
	# The buckle on top, a few studs, scuffs and a copper pull.
	kit.cut("commander_buckle",kit.depth(255.0,756,-0.020),[250.8,753.8,253,755,255.4,754.6,258.8,753.6,258.6,756.4,256.4,758.4,252.4,758.2],0.03,0.0,0.002)
	kit.cut("gleam",kit.depth(255,759,-0.016),[254.2,757.6,256.4,757.4,256.6,759.4,254.0,760.2],0.03,0.0,0.001,0.9)
	for q: Array in [["bone",230.9,782.4,0.190,0.0066],["bone",227.8,792.2,0.200,0.0054],["bone",212.6,801.0,0.200,0.0052],["brass",224.4,817.4,0.180,0.0050],["copper",224.0,825.2,0.170,0.0046],["brass",256.6,814.6,0.0,0.0046],["brass",251.4,827.4,0.050,0.0050]]:
		kit.on(q[0]).bolt(kit.depth(q[1],q[2],q[3]),TURRET_VIEW.z,q[4],0.004,8)
	kit.wire("black",kit.depth(237,803,0.108),[234.4,802.6,236.8,804.0,239.6,807],1.5,0.0,0.3)
	kit.wire("commander_ember",kit.depth(237,803,0.114),[234.8,801.4,237.0,802.6,238.6,804.4],0.95,0.0,0.62)
	kit.wire("commander_crest",kit.depth(229,811,0.150),[227.6,806.4,229.6,811.2,231.4,815.2],0.95,0.0,0.85)
	kit.wire("commander_crest",kit.depth(226,812,0.160),[223.6,805.4,225.6,812.2,227.8,818.2],0.85,0.0,0.42)
	# Firelight on the post beyond its edge.
	kit.wire("commander_ember",kit.depth(206,806,0.140),[207.2,800.6,206.0,804,206.0,808,207.2,811.6],0.80,0.0,0.5)
	# The brown post that carries it, red sky to its left.
	kit.cut("wall",kit.point(252,844,0.38),[238.6,843.4,250,840.8,261.8,838.8,261,843.2,240.4,846.8],0.05,0.004,0.003,1.0)
	kit.cut("wall",kit.point(252,856,0.40),[245.4,843.0,261,840.4,262,870,246.6,872],0.05,0.0,0.003,0.46)
	kit.cut("shade",kit.point(280,850,0.42),[259,838,300,832,302,874,260,876],0.20,0.0,0.006,0.6)

# The heavy gun stands muzzle up. Daylight shows through the gap beside its belt.
static func _heavy_gun(kit: Kit) -> void:
	kit.page(5)
	var at := kit.point(408,750,-0.433)
	kit.cut("black",at,[388,716,407,714,428,714,420,745,413,772,423,775,424,788,404,814,386,814,382,796,381,770],0.09,0.010,0.006,0.5)
	# The receiver, the jacket that runs up beside it into a hooked shroud, and the foot:
	# rounded dark steel that melts from one into the next.
	_commander_paint(kit,"commander_steel","receiver",[386.8,714,384.6,729,381.6,746,379,759,377.6,771,376,785,384,800],[409.6,712,408.4,722,405,738,402,758,399.6,778,398,790,392,802],50,18,_commander_seat(kit,[[396,750,0.578]]),0.014,0.006,0.050)
	_commander_paint(kit,"commander_steel","jacket",[422.6,669,417,680,409.8,696.6,411.4,700,409.6,712,408.4,722,405,738,402,758,399.6,778,398,790],[429.4,668.6,430.6,679.8,436,680.4,432,699,428.6,713,425,730,421.4,745,418,758,416.4,772,416,790],60,16,_commander_seat(kit,[[412,740,0.590]]),0.018,0.006,0.060)
	_commander_paint(kit,"commander_steel","foot",[400,776,397,788,391,800.4,383.6,808.6,381,817.8],[413,771.6,427.4,771,429.4,772.6,429.4,778,428.6,786.6,423.8,794.8,417.4,798.8,410.4,806,407.6,817.8],34,22,_commander_seat(kit,[[405,795,0.604]]),0.012,0.006,0.060)
	_commander_paint(kit,"commander_steel","catch",[390,699.4,384.6,702.4,381.6,708.4,379.6,711,385,716,387,719.6],[396,699.4,396.4,703.4,411,703.8,411,712,410.6,717,409,719.6],24,24,_commander_seat(kit,[[396,708,0.606]]),0.006,0.006,0.030)
	kit.cut("machine",at,[401.8,699.5,411.4,699.4,411.6,705,402.4,705],0.02,0.076,0.003)
	kit.cut("ring",at,[402.4,699.9,410.2,699.8,406.4,701.0,403.0,703.2],0.0,0.0766,0.0004,0.45)
	kit.cut("commander_rubber",at,[417.2,684.8,416.4,688,413.8,692,412.6,691.6,414.4,687.6],0.0,0.0905,0.0004,0.62)
	# The sight post, and one slot of daylight in the shroud.
	kit.cut("machine",at,[428.4,669.6,429,665,430,662.6,432,662.6,434.2,663.8,436.6,662.3,435.2,665.6,433.8,668.8,432.6,671.4,434.6,673,433.4,673.6,431.8,673.4,430.4,680.6,427.4,680],0.03,0.060,0.002)
	kit.cut("black",at,[424.2,672.6,426.6,670.4,429,671.4,429.4,675,427.6,678.8,425.2,679.4,423.6,677.6],0.0,0.0840,0.001,0.3)
	kit.cut("commander_amber",at,[428.3,672.6,427.9,674.8,426.6,677.6,425.1,678.0,424.7,676.4,426.0,673.4,427.2,672.2],0.0,0.0848,0.0003)
	kit.cut("commander_ember",at,[429.8,661.8,430.2,660.8,431.4,660.6,432.2,661.4,431.8,662.8,430.2,663.0],0.0,0.062,0.0005,0.85)
	# Light through the catch, and the charging loop on its strap.
	kit.cut("commander_stud",at,[395.6,705.2,401.6,705.0,400.6,707.4,398.9,709.2,396.8,707.4],0.0,0.0900,0.0004)
	kit.cut("panel",at,[397.4,713.9,403,714.6,409.8,715.6,409.4,717.4,404,717.0,397.8,717.4],0.0,0.0904,0.0004,0.85)
	kit.on("lid").bolt(kit.depth(409.2,719.3,0.620),TURRET_VIEW.z,0.0046,0.003,7)
	var loop := []
	for i in 15: loop.append_array([378.9+3.2*cos(TAU*i/14.0),712.6+3.6*sin(TAU*i/14.0)])
	kit.wire("machine",at,loop,0.9,0.050)
	kit.wire("machine",at,[379.8,716.4,381,722,382.6,727.6,385,726.4],1.0,0.050)
	# Daylight down the belt, whiter towards one end, and a dull glint from the links beyond.
	for run: Array in [[398.2,738.4,395.0,754.2,0.55],[394.0,761.4,390.8,781.0,0.35],[389.6,786.4,388.4,791.0,0.40],[387.8,797.8,387.5,799.4,0.70]]:
		var a := Vector2(run[0],run[1])
		var b := Vector2(run[2],run[3])
		var c := a.lerp(b,run[4])
		kit.wire("black",at,[a.x+0.3,a.y-1.4,b.x-0.3,b.y+1.4],2.2,0.066,0.3)
		kit.wire("commander_amber",at,[a.x-0.2,a.y,b.x-0.2,b.y],1.15,0.079)
		kit.wire("commander_slit",at,[a.x+0.15,a.y,b.x+0.15,b.y],1.10,0.0805,0.94)
		kit.wire("commander_stud",at,[c.x+0.2,c.y,b.x+0.2,b.y],0.80,0.0825)
	for run: Array in [[406.9,747.0,406.5,748.8],[405.7,750.3,405.4,751.8],[403.9,767.6,403.6,769.0],[403.3,770.6,403.1,772.0],[402.8,773.6,402.5,775.2]]: kit.wire("commander_amber",at,run,0.80,0.0870,0.58)
	kit.wire("copper",at,[402.6,783.0,400.8,785.4,399.4,789.8],0.60,0.0850,0.36)

# The sight head: a dark box seen on its corner under a pale lid, with one lit pane.
static func _sight(kit: Kit) -> void:
	kit.page(6)
	var at := kit.point(446,732,-0.779)
	var toward := TURRET_VIEW.z
	kit.cut("black",at,[430,711.8,438,715.4,450,717.4,469.8,717,464.8,746.2,450,747.6,434.4,749.8,422.6,741],0.16,-0.004,0.003,0.5)
	# Two dull faces, each a little lighter towards its outer edge.
	var left := kit.point(431,731,-0.775)
	kit.plate("roof_case",left,STATION*Vector3(-0.60,0.05,0.80),[428.8,712.8,438.2,717.2,433.2,746.6,422,740.8],0.003,0.0,0.0006,0.3)
	_roof_face(kit,"roof_dull",left,STATION*Vector3(-0.60,0.05,0.80),0.0015,[428.6,713.2,437.6,717.2],[422.2,740.6,432.6,746],0.58,[[430,719,436,721,2.4,0.26],[424,740,432,744,2.0,0.42],[437.4,718,432.8,745,1.3,-0.3],[424,734,427,738,2.6,0.16]],12,16)
	_roof_face(kit,"roof_dull",at,toward,0.0,[455,720.2,462,720,468.4,719.6],[451.4,746.4,458,745.6,463.2,744.6],0.40,[[457,721,467,720.2,1.3,0.42],[466.6,722,462.4,743,1.1,0.22],[461.4,726,460.6,738,2.2,0.2],[455.2,722,452,745,1.3,-0.2],[453,744,462,743.2,1.4,0.3]],14,16)
	# The lid, cream above and cold along its front edge, with two snags of light behind.
	kit.cut("roof_lid",at,[428.7,710,436,710.5,442.3,711.2,446,710.8,449.6,712.2,455,713,460.6,713.2,463,712.8,466,714.6,470.2,716.2,469.4,717.8,462,718.4,455,718.4,449,717.8,443,716.8,437,715.2,431,712.6],0.12,0.008,0.0012,0.5)
	_roof_face(kit,"roof_lid",at,toward,0.010,[429,710.4,442,711.6,446,711.4,456,713.4,470,716.2],[429.6,711.8,437,715,449,717.4,456,718,469.4,717.8],0.78,[[430,711,440,712.8,1.4,0.22],[445,711.8,447.6,712.2,1.2,0.3],[454,714.4,463,715,1.4,-0.24],[438,713.4,446,714.4,1.2,-0.10],[442,716,468,717.4,1.0,0.2]],24,7)
	_roof_line(kit,"gilt",at,[451,712.8,0.2,456,713.3,0.5,461,713.4,0.6,466,714.9,0.3],0.0125,0.85)
	_roof_line(kit,"lid",at,[437,714.8,0.3,444,716.2,0.7,450,717,0.9,456,717.4,0.9,464,717.3,0.8,469,717,0.4],0.0125,1.0)
	_roof_line(kit,"roof_blue",at,[430,712.6,0.3,436,715.6,0.7,443,717.7,0.6,450,718.7,0.5,458,718.9,0.45,469,718.4,0.35],0.0125,0.66)
	# The pane: amber glass, a line of white across it, grey below and gold at the foot.
	_roof_face(kit,"roof_glass",at,toward,0.004,[439.4,718.8,446,719.8,453.6,720.2],[437,733,443,734.6,450.8,736],0.66,[[440,720,453,721,1.2,0.14],[439.2,722,437.4,732,1.5,0.5],[441,723,447,724,2.6,-0.10],[449,724,451.6,734,2.0,-0.20],[443,731,449,733.4,1.6,0.20],[443.6,726,449.4,731,0.9,-0.14],[452.8,722,451.2,733,0.9,0.14]],16,18)
	_roof_face(kit,"roof_ash",at,toward,0.0042,[437.2,732.6,443,734.2,451,735.8],[434.3,746.4,442,746.8,449.4,745.6],0.62,[[436,736,434.8,742,1.2,0.34],[438,740,446,742,1.8,0.18],[438,735,446,737,1.3,-0.12],[450,737,448.8,743,1.2,0.26]],14,12)
	_roof_line(kit,"roof_lid",at,[436.8,731.6,0.75,439,732.5,0.65,443,734,0.35,446.4,735,0.5,450.6,735.6,0.25],0.0052,1.0)
	_roof_face(kit,"roof_gold",at,toward,0.0050,[434.8,741.8,440,742.5,447,743.8],[434.3,745.8,441,746.4,446.8,746.4],0.92,[[446,744,447.4,746.4,1.8,-0.45],[435,742,444,743,0.8,-0.14]],12,5)
	kit.cut("roof_blue",at,[434.2,746.2,441,746.8,444.8,746.5,447.2,745.4,448.6,743.4,449.3,741.0,451.0,741.2,450.7,744.4,449.7,746.9,448,748.6,445.6,749.5,441.6,749.8,434,749.4],0.0,0.0060,0.0004,0.95)
	_roof_line(kit,"roof_blue",at,[450.1,741.8,0.85,451.7,731,0.7,453.5,720.2,0.45],0.0056,0.85)
	kit.cut("black",at,[454.0,719.8,455.4,719.8,451.8,747,450.8,747],0.0,0.0062,0.0004)
	# A tongue of light cloth and its strap below the box, with nothing but dark behind.
	var under := kit.point(426,757,-0.62)
	kit.cut("black",kit.point(428,758,-0.56),[424,742,434.6,744.6,434.8,752,430,762,427.6,771.6,416,772.6,417,768,419,757],0.02,0.0,0.004,0.4)
	kit.cut("roof_tongue",under,[421.8,741.4,433,747,427.6,759.6,423,768.2,415.8,769.4,417.8,759,419.4,751],0.004,0.0,0.001,0.3)
	_roof_face(kit,"roof_tongue",under,toward,0.002,[421.8,741.4,427,743.8,432.8,747],[416,769,419.6,768.6,422.8,768],0.015,[[422,744,430,748,2.6,0.22],[420.4,748,424,749.4,2.2,0.16],[419.6,754,430,750.6,1.1,-0.10],[419,762.4,425,759,2.8,0.08],[416.8,766.4,421.4,767.2,2.2,0.40],[418.4,752,416.8,764,0.8,0.14]],16,26)
	_roof_line(kit,"roof_spark",under,[421.6,741.6,0.3,424.4,743,0.8,428.6,745,0.7,432.6,747,0.3],0.006,0.42)
	_roof_line(kit,"roof_gold",under,[415.8,766.8,0.5,417.6,767.4,1.1,419.8,767.6,0.8,421.8,767.6,0.3],0.006,0.42)
	_roof_line(kit,"black",under,[432.6,748.8,0.5,427,760.4,1.0,422,769.6,0.9,415.6,770.4,0.5],0.008,0.3)
	_roof_line(kit,"black",under,[435,749.6,0.5,432.6,756,0.9,427,767.4,1.0,423.6,772.4,0.9,417,773.2,0.6],0.014,0.3)
	_roof_line(kit,"roof_tongue",under,[433.2,749,0.4,430.2,756,0.75,425.2,765.4,0.8,422,770.2,0.95,418.4,771.5,0.9,414.8,771.8,0.4],0.012,0.22)
	_roof_line(kit,"black",at,[434,750.6,0.6,441.6,750.8,0.8,447.8,750.2,0.8,451,747,0.7],0.0062,0.3)

# Cloth as the painter broke it up, in planes. `net` names the corners: [x, y, cover pixels
# toward the viewer, light]. A plane is [pigment, its corners in order, how much of their light].
# `seat` turns the first three into a place. The corners in `hem` lie on the silhouette: there
# the cloth turns away. Every open edge is closed behind.
static func _crew_quilt(kit: Kit, seat: Callable, net: Dictionary, planes: Array, hem := "") -> void:
	const BACK := 7.0
	var spots := {}
	var flat := {}
	var turn := {}
	for key: String in net:
		var c: Array = net[key]
		spots[key] = seat.call(c[0],c[1],c[2])
		flat[key] = Vector3(c[0],-c[1],c[2])
		turn[key] = Vector3.ZERO
	var rings := []
	var faces := []
	var shared := {}
	for plane: Array in planes:
		var ring := []
		for key in plane[1]: ring.append(key)
		var middle := Vector3.ZERO
		for key in ring: middle += flat[key]/ring.size()
		var n := Vector3.ZERO
		for i in ring.size():
			var a: String = ring[i]
			var b: String = ring[(i+1)%ring.size()]
			n += (flat[a]-middle).cross(flat[b]-middle)
			for edge: String in [a+b,b+a]: shared[edge] = shared.has(edge)
		if n.z < 0.0: n = -n
		for key in ring: turn[key] += n
		rings.append(ring)
		faces.append(n.normalized())
	var rim := []
	for key in hem: rim.append(key)
	for i in rim.size():
		var along: Vector3 = flat[rim[mini(i+1,rim.size()-1)]]-flat[rim[maxi(i-1,0)]]
		turn[rim[i]] = turn[rim[i]].normalized()+Vector3(-along.y,along.x,0).normalized()*0.8
	var begun := {}
	for i in planes.size():
		var plane: Array = planes[i]
		var ring: Array = rings[i]
		var shell := kit.on(plane[0])
		var share: float = plane[2] if plane.size()>2 else 1.0
		if not plane[0] in begun: shell.part()
		begun[plane[0]] = true
		var normals := []
		var lights := []
		var core := Vector3.ZERO
		var mean := 0.0
		for key in ring:
			normals.append((kit.view*(faces[i]*0.35+turn[key].normalized())).normalized())
			lights.append(minf(1.0,share*net[key][3]))
			core += spots[key]/ring.size()
			mean += lights[-1]/ring.size()
		var out: Vector3 = (kit.view*faces[i]).normalized()
		for k in ring.size():
			var l := (k+1)%ring.size()
			var one: Vector3 = spots[ring[k]]
			var two: Vector3 = spots[ring[l]]
			_crew_face(shell,kit.view.z,[core,one,two],[out,normals[k],normals[l]],[mean,lights[k],lights[l]])
			if shared[ring[k]+ring[l]]: continue
			var deep := kit.view.z*BACK/174.0
			var side := (two-one).cross(kit.view.z)
			if side.dot(one-core) < 0.0: side = -side
			side = side.normalized()
			_crew_face(shell,side,[one,two,two-deep],[side,side,side],[lights[k]*0.6,lights[l]*0.6,0.1])
			_crew_face(shell,side,[one,two-deep,one-deep],[side,side,side],[lights[k]*0.6,0.1,0.1])

static func _crew_face(shell: Shell, facing: Vector3, spots: Array, normals: Array, lights: Array) -> void:
	var turned: bool = (spots[1]-spots[0]).cross(spots[2]-spots[0]).dot(facing) > 0.0
	var hold := shell.sky
	for i in ([0,2,1] if turned else [0,1,2]):
		shell.sky = lights[i]
		shell._corner(spots[i],normals[i],1.0)
	shell.sky = hold

# One stroke of the brush: a low ridge along [x, y, half its width] that swells and thins.
static func _crew_stroke(kit: Kit, seat: Callable, pigment: String, line: Array, near: float, light: float) -> void:
	var knots := []
	for i in range(0,line.size(),3): knots.append(Vector3(line[i],line[i+1],line[i+2]))
	var path := []
	for i in knots.size()-1:
		var a: Vector3 = knots[i]
		var b: Vector3 = knots[i+1]
		var before: Vector3 = (b-knots[maxi(i-1,0)])*0.5
		var after: Vector3 = (knots[mini(i+2,knots.size()-1)]-a)*0.5
		for step in (4 if i==knots.size()-2 else 3):
			var t := step/3.0
			path.append(a*(1.0+t*t*(2.0*t-3.0))+b*(t*t*(3.0-2.0*t))+before*(t*(1.0-t)*(1.0-t))-after*(t*t*(1.0-t)))
	var rows := []
	for i in path.size():
		var p: Vector3 = path[i]
		var along: Vector3 = path[mini(i+1,path.size()-1)]-path[maxi(i-1,0)]
		var side := Vector3(-along.y,along.x,0).normalized()*maxf(p.z,0.1)
		rows.append([seat.call(p.x-side.x,p.y-side.y,near-0.7),seat.call(p.x,p.y,near),seat.call(p.x+side.x,p.y+side.y,near-0.7),
			(kit.view*Vector3(-side.x,side.y,2.2*maxf(p.z,0.1))).normalized(),(kit.view*Vector3(side.x,-side.y,2.2*maxf(p.z,0.1))).normalized()])
	var shell := kit.on(pigment)
	shell.part()
	var front := kit.view.z
	for i in rows.size()-1:
		var a: Array = rows[i]
		var b: Array = rows[i+1]
		for k in 2:
			var edge: int = 2*k
			_crew_face(shell,front,[a[1],b[1],b[edge]],[front,front,b[3+k]],[light,light,light*0.8])
			_crew_face(shell,front,[a[1],b[edge],a[edge]],[front,b[3+k],a[3+k]],[light,light*0.8,light*0.8])

# Behind the gun a third man turns away in webbing and a cloth hood, one pale sleeve
# stretched across the roof to a heavy glove. He sways on his own from the waist.
const THIRD_HIP := Vector3(0.28,1.02,-0.16)
static func _third_man(hero: Node3D, root: Node3D) -> void:
	var man := Node3D.new()
	man.name = "ThirdMan"
	var kit := _turret_kit(hero)
	var at := kit.point(440,762,-0.227)
	var seat := func(x: float, y: float, near: float) -> Vector3: return kit.depth(x,y,0.212+near/174.0)
	# The torn hem and the clip at his side hang in front of the gun's mount.
	var rail := func(x: float, y: float, near: float) -> Vector3: return kit.depth(x,y,0.540+near/174.0)
	# Past the elbow the arm runs away from us, as far as the loader's shoulder.
	var arm := func(x: float, y: float, near: float) -> Vector3: return kit.depth(x,y,lerpf(0.17,-0.44,clampf((x-494.0)/36.0,0.0,1.0))+near/174.0)
	_crew_quilt(kit,seat,{
		"a": [423,774,2,0.97], "b": [440,774,4,0], "c": [456,776.4,2,0], "d": [427.4,781.4,7,0.19], "e": [440,780.6,9,0.09], "f": [455.6,779.8,7,0.34], "g": [459.6,779.2,4,1],
		"h": [426,788,8,0.11], "i": [429,787.6,9,0.08], "j": [436.8,793.2,12,0.17], "k": [444.8,793.6,13,0.33], "l": [453.8,793.2,11,0.26], "m": [447.3,794.4,12,0.76],
		"n": [443.4,805,13,0.02], "o": [445.6,805.4,14,0.74], "p": [453.2,795,12,0.33], "q": [452,803,12,0.55], "r": [450.4,811,12,0.55], "s": [446.6,808.4,14,1],
		"u": [462,788,9,0.25], "v": [466.4,796,9,0], "w": [470.8,803,8,0.63], "x": [474.6,810,7,0.95], "y": [478,817.4,6,0], "z": [482,824,4,1], "A": [460,795,11,0.35],
		"B": [458,803,13,0.3], "C": [466.6,804,12,0.51], "D": [453.4,812,12,0.5], "E": [459.6,811.6,13,0.64], "F": [466,811.6,12,0.77], "G": [473,812.4,10,1],
		"H": [476.4,820,7,0.61], "I": [462,819,12,1], "J": [455.6,819.4,11,0.44], "K": [448.6,820,9,0], "L": [448.4,812,11,0.77], "M": [424.8,791.6,8,1],
		"N": [423,798.6,9,0.63], "O": [419,799.8,8,0.24], "P": [425.6,800,11,0.91], "Q": [431.4,802,10,0.24], "R": [437,805.4,12,0.22], "S": [434,807.4,10,0.18],
		"T": [426,810.6,11,0.65], "U": [436,813.6,11,0.86], "V": [421,814.6,9,0.94], "W": [419,816.8,7,0.69], "X": [437.4,818.2,10,0.63], "Y": [444.4,815,12,1],
		"Z": [445.8,820.4,10,1], "6": [482,832,2,1], "7": [468,832,6,0], "8": [440.4,808,13,1], "9": [436,822,6,1],
	},[
		["crew_drill","abed",0.6], ["crew_drill","bcgfe",0.45], ["crew_drill","deflkji"], ["crew_umber","fgu"], ["crew_drill","ful"], ["crew_drill","luAp"],
		["crew_drill","pABq"], ["crew_drill","uvA"], ["crew_drill","vCBA"], ["crew_drill","vwC"], ["crew_drill","BCFE"], ["crew_drill","qBED"], ["crew_drill","DEIJ"],
		["crew_ink","qDr",1.44], ["crew_drill","rDJKL",0.18], ["crew_drill","EFGHI"], ["crew_drill","CwxGF"], ["crew_drill","GxyH",0.56], ["crew_drill","Hyz67I"],
		["crew_drill","jkn8"], ["crew_drill","hij"], ["crew_ink","kmon",0.04], ["crew_drill","mpqrso"], ["crew_drill","hj8R",1.18], ["crew_drill","MhRQP"],
		["crew_drill","PQST"], ["crew_drill","QRS",1.38], ["crew_drill","RSTU"], ["crew_drill","NMP"], ["crew_drill","ONPT"], ["crew_drill","OTV"], ["crew_drill","VTUW",0.95],
		["crew_drill","R8n"], ["crew_drill","8on"], ["crew_drill","R8osLYU"], ["crew_drill","UYX"], ["crew_drill","UXW"], ["crew_ink","XYZ9",1.6], ["crew_drill","YLKZ"],
		["crew_drill","OVW"]
	],"cg")
	_crew_quilt(kit,seat,{
		"a": [431,745,6,0], "b": [444.5,745,12,0], "c": [451.2,746,8,0.1], "A": [453.4,750.6,7,0.65], "d": [456.6,755.6,6,1], "e": [459.4,760,5,1], "f": [460,763.6,4,1],
		"g": [459.4,767.4,3,0.02], "h": [457.2,771.4,3,0.65], "i": [455.2,777.5,3,0.17], "j": [449,777,9,0.44], "k": [446,775.4,12,0.43], "l": [436,775.4,13,1],
		"m": [425,775.4,8,1], "n": [424,769,6,1], "o": [428,763,7,1], "p": [431.4,757,8,0.69], "q": [433,757.2,9,0.29], "r": [440.6,761.8,12,0.8], "s": [431.6,759.6,10,0.6],
		"t": [444.5,752.6,14,0.32], "u": [450,756.4,14,0.95], "v": [453.6,759.9,12,1], "w": [451.8,762.6,11,1], "x": [450.3,766,12,0.86], "y": [445.6,766.2,14,0.69],
		"z": [443,768,15,0.51], "1": [438.6,769.8,14,0.99], "2": [442.7,763.2,14,0.93], "3": [436.2,771.9,12,0.47], "4": [438.6,754.6,12,0.16], "5": [449.4,770.4,12,0.58],
		"6": [455.4,762.4,8,0.68], "7": [454.4,766.6,7,0.49], "8": [452.8,777.3,6,0.06], "9": [432.6,769,12,1],
	},[
		["crew_ochre","apq4"], ["crew_ochre","ab4"], ["crew_ochre","bt4"], ["crew_ochre","tr4"], ["crew_ochre","q4r"], ["crew_ochre","qrs",0.65], ["crew_ochre","tu2r"],
		["crew_ochre","uvwxy2"], ["crew_ochre","osr29"], ["crew_ochre","23l9"], ["crew_sand","onm9"], ["crew_sand","ml9"], ["crew_ochre","2yz1"], ["crew_ochre","213",0.59],
		["crew_ochre","31zyx5"], ["crew_sand","35kl"], ["crew_ochre","5jk"], ["crew_drill","x5j8",0.51], ["crew_umber","wx87",0.67], ["crew_umber","vw76",0.85],
		["crew_umber","btuc",0.62], ["crew_umber","cuA"], ["crew_umber","Aud"], ["crew_umber","udv"], ["crew_umber","dev"], ["crew_umber","e6v"], ["crew_umber","ef76"],
		["crew_umber","fgh7"], ["crew_umber","7hi8"]
	],"cAdefghi")
	_crew_quilt(kit,rail,{
		"e": [419.2,799.6,1,0.1], "a": [411,806,0,0.2], "c": [418.6,808.6,1,0], "d": [408.6,817.4,0,0.69], "f": [419.4,817.4,1,0.24], "g": [414.6,813,1,0.11],
		"h": [413.6,803.2,1,0.59],
	},[
		["crew_sand","ehc"], ["crew_sand","hac"], ["crew_sand","acg"], ["crew_sand","cfg"], ["crew_sand","fdg"], ["crew_sand","dag"]
	])
	_crew_stroke(kit,rail,"crew_gold",[424.6,791.4,0.4,424.3,795.4,0.8,423,797.8,0.8],2,0.9)
	_crew_stroke(kit,rail,"crew_gold",[418.4,797.8,0.5,421,798.7,1,423.4,797.9,0.7],2,1)
	_crew_stroke(kit,rail,"crew_sand",[406.6,807.8,0.4,410.6,806.2,0.9,418,808.8,0.6],2,1)
	_crew_stroke(kit,rail,"crew_gold",[410.6,807,0.7,410,812,0.9,407.4,817,0.8],2,0.75)
	_crew_stroke(kit,seat,"crew_ochre",[455,765.6,0.4,456.8,764.6,0.8,458.8,763.4,0.7],7,0.6)
	_crew_stroke(kit,seat,"crew_ink",[426,781,0.7,440,780,0.9,450,779.3,0.8,456,779.2,0.6],10,0.3)
	_crew_stroke(kit,seat,"crew_ochre",[448.6,777.6,0.4,452,777.5,0.8,456,777.7,0.8,460,779.4,0.4],9,0.8)
	_crew_stroke(kit,seat,"crew_sand",[455.8,781,0.4,454.8,787,0.7,453.6,793,0.8],10,0.7)
	_crew_stroke(kit,seat,"crew_ink",[444,793.6,0.5,449,793.8,0.7,453.6,793.8,0.5],12,0.4)
	_crew_stroke(kit,seat,"crew_umber",[458.6,782,0.4,461.4,789,0.8,465,795.4,0.4],11,0.22)
	_crew_stroke(kit,seat,"crew_sand",[458.6,780.4,0.4,462,787,0.7,466.4,795,0.6,470,801,0.3],11,0.6)
	_crew_stroke(kit,seat,"crew_ink",[459.8,779.8,0.7,463.6,786.6,1,468,795,1.3,473.4,804.4,1.3,477.4,812.4,1.1,481.4,820,1,484.4,827,0.9],10,0.5)
	_crew_stroke(kit,seat,"crew_sand",[470.6,803.4,0.3,474,809.4,0.8,478,817,0.8,481.6,824,0.7],9,0.75)
	_crew_stroke(kit,seat,"crew_ochre",[427.6,788.6,0.6,434,797,0.9,440,804,1,445.2,808.4,0.7],14,0.1)
	_crew_stroke(kit,seat,"crew_ochre",[426.2,789.4,0.6,431.8,797.2,0.7,437.6,804,0.8,442.6,809.4,0.6],14.5,0.8)
	_crew_stroke(kit,seat,"crew_ochre",[428.8,787.6,0.6,432,793,0.7,437,799.4,0.9,442.2,805.2,0.9,447.4,807,0.7],14.5,0.9)
	_crew_stroke(kit,seat,"crew_sand",[419.4,800,0.8,419.4,807,1,419.8,815.6,0.9],13,0.9)
	_crew_stroke(kit,seat,"crew_sand",[419,815.8,0.7,428,815.3,0.8,436,814.4,0.7],13,1)
	_crew_stroke(kit,seat,"crew_ochre",[444,810,0.7,445.4,814.4,1.1,446.4,818,1.1,448.4,820.4,0.8],13,1)
	_crew_stroke(kit,seat,"crew_cream",[468.4,809,0.6,470,809.8,1.4,471.4,810.6,1.4,472.6,811.4,0.6],12,0.95)
	_crew_stroke(kit,seat,"crew_cream",[477.6,795.2,0.3,481,797.4,0.9,486,800.6,1,490.4,803.6,1,493.4,806.4,1.2,495.6,810,0.8],4,1)
	_crew_stroke(kit,seat,"crew_cream",[485,810.6,0.8,488,808.9,0.9,492.4,806.6,0.7],6.5,0.95)
	_crew_stroke(kit,seat,"crew_linen",[492.2,813.4,0.3,491.2,816,0.6,490.2,818.8,0.3],4.5,0.6)
	_crew_stroke(kit,seat,"crew_linen",[484,823.8,0.3,487,825.5,0.8,491.4,825.2,0.8,495.4,822.6,0.6],0,0.8)
	_crew_quilt(kit,seat,{
		"a": [459,778.8,2,1], "b": [464,782.6,3,1], "c": [469,786.6,3,0.56], "d": [474,791.2,2,0.38], "e": [479,795.2,1,0.14], "f": [485,799.2,0,1], "g": [491,803.4,-2,1],
		"h": [495,808.2,-4,1], "i": [496.4,811.6,-5,1], "j": [495.4,819,-3,0.85], "k": [494.4,823.4,-3,0.09], "l": [490,826,-3,0], "m": [486,825.6,-3,0],
		"n": [482,823.8,-2,0], "o": [480.4,819,0,1], "p": [477,811.6,1,1], "q": [473.6,805,3,1], "r": [469.6,798,4,0.05], "s": [465,790,4,1], "t": [461.6,783.6,4,1],
		"u": [474.6,797.6,6,0.25], "v": [476.6,794.4,5,0.46], "w": [479.6,798.4,6,0.61], "x": [474.6,801.4,6,0.5], "y": [485.5,801.6,5,0.97], "z": [491.4,806.6,3,0.92],
		"1": [477.6,806.2,5,0.48], "2": [486,806,6,0.74], "3": [484.8,810.6,5,0.8], "4": [478.6,810,4,0.41], "5": [487.6,812.4,4,0.55], "6": [494,810,1,0.8],
		"7": [482,816.5,3,0.48], "8": [489.5,817,3,0.49], "9": [493.6,815.4,0,1], "0": [487,821.8,1,0.11],
	},[
		["crew_linen","tabcs",0.92], ["crew_linen","scdur",0.73], ["crew_linen","dvu"], ["crew_linen","dev"], ["crew_linen","evw"], ["crew_linen","uvw"],
		["crew_linen","ruwx"], ["crew_linen","rxq",1.58], ["crew_linen","wefy"], ["crew_linen","xwy"], ["crew_linen","yfgz"], ["crew_linen","xy21"], ["crew_linen","yz2"],
		["crew_linen","qx1",1.6], ["crew_linen","1234"], ["crew_linen","q14p",1.25], ["crew_linen","2z653"], ["crew_linen","4357"], ["crew_linen","p47o"],
		["crew_linen","5698"], ["crew_linen","578"], ["crew_linen","o70n"], ["crew_linen","780"], ["crew_linen","89jk0"], ["crew_linen","nm0"], ["crew_linen","ml0"],
		["crew_linen","lk0"], ["crew_linen","zgh6"], ["crew_linen","hi96"], ["crew_linen","9ij"]
	],"abcdefghi")
	_crew_quilt(kit,arm,{
		"a": [495.6,810,0,1], "b": [500,808.8,2,0], "c": [504,807.6,2,0.49], "d": [508,805.4,1,0.75], "e": [514,802.8,0,1], "f": [514,807,1,1], "g": [494,813.4,1,1],
		"h": [493.8,818,1,0.74], "i": [495.4,823,2,0.21], "j": [500,813,6,0.85], "k": [505,812.4,6,1], "l": [509,812,4,0.64], "m": [510,818,3,1], "n": [506.8,816.4,5,0.8],
		"o": [502.6,818.2,5,0.37], "p": [498.8,821.6,4,0.43],
	},[
		["crew_linen","abjg"], ["crew_linen","bckj"], ["crew_linen","cdlk"], ["crew_linen","defl"], ["crew_linen","gjoh"], ["crew_linen","hopi"], ["crew_linen","jkno"],
		["crew_linen","klmn"]
	],"abcde")
	_crew_quilt(kit,arm,{
		"a": [496.2,825.6,4,0.51], "b": [499.4,821,5,0.73], "c": [503,818,6,0.99], "d": [507.6,816.6,5,0.85], "e": [507.4,820.4,4,0.94], "f": [504.2,826.4,4,1],
		"g": [500.4,831,3,0.42], "h": [496.4,834.2,1,0.5], "i": [492.2,833.6,1,0.98], "j": [493.8,829.6,3,1], "k": [500.6,825,7,0.4], "l": [510,819.4,2,1],
		"m": [511.4,826,1,0.57], "n": [510.6,830.4,0,0], "o": [503,834,-1,0], "p": [514.4,823.4,2,0.35], "q": [519.6,827,1,0.76], "r": [524,829.4,0,0.59],
	},[
		["crew_linen","abk",0.59], ["crew_linen","bcdk",0.6], ["crew_linen","dek",0.7], ["crew_linen","efk",0.7], ["crew_linen","fghk",0.7], ["crew_umber","hijk"],
		["crew_umber","jak"], ["crew_umber","del",1.6], ["crew_ochre","elmf",0.12], ["crew_ochre","fmnog",0.26], ["crew_umber","lpqm"], ["crew_umber","qrnm",1.6]
	])
	_crew_quilt(kit,arm,{
		"A": [508.6,806.2,1,0], "B": [512.6,805,3,0.76], "C": [513.4,810,5,0.29], "D": [515.6,816,6,0.54], "E": [519.8,822.6,5,0.3], "F": [523.8,828,3,0.22],
		"G": [516.8,824,2,0.16], "H": [511.4,819,2,0.17], "I": [509,813,1,0], "J": [513.4,803.8,1,0.79], "K": [516,800.4,2,1], "L": [520,797.8,3,0.39],
		"M": [526,794.6,5,0.69], "N": [532,794.2,6,0.02], "O": [538,796.4,6,0.06], "P": [521.2,806,6,0.13], "Q": [522.4,801,7,0.12], "R": [526,797.8,7,0.25],
		"S": [531,796.6,7,0.02], "T": [520.4,813,6,0.06], "U": [522.6,820,5,0], "V": [525.4,826.6,3,0.92], "a": [523.4,808,8,0.43], "b": [525,802.6,10,0.04],
		"c": [529,799,11,0.62], "d": [533.6,798,11,0.56], "e": [537.4,799.6,9,0.69], "f": [536,803.6,10,1], "g": [532,804.4,12,0.78], "h": [529.4,809.6,10,0.16],
		"i": [533,809.4,8,1], "j": [526.6,815,8,0.42], "k": [525.6,819.4,6,1], "l": [530.6,815.6,6,1], "m": [519.8,797.4,1,0], "n": [521.4,793.4,2,0.72],
		"o": [526,791.2,3,0.86], "p": [530,789.2,4,0.15], "q": [533.4,788.2,4,0.19], "r": [537.6,787.8,4,0.29], "s": [540,789.4,3,0.39], "t": [543,791.4,2,0.56],
		"u": [548,792.4,1,0.62], "v": [534.6,792.4,7,0], "w": [540,793.2,6,0.65], "x": [547,795.4,3,1], "y": [542,797.4,3,1], "z": [537.6,802.6,3,1], "0": [526.6,824,4,1],
	},[
		["crew_umber","ABCI"], ["crew_umber","CDHI"], ["crew_umber","DEGH"], ["crew_umber","EFG"], ["crew_felt","BJPTC"], ["crew_felt","JKQP"], ["crew_felt","KLRQ"],
		["crew_felt","LMSR"], ["crew_felt","CTUD",0.41], ["crew_felt","DUVFE",0.34], ["crew_felt","MNOS"], ["crew_felt","nopNM"], ["crew_felt","mnML",0.14],
		["crew_umber","pqvN"], ["crew_umber","qrsv"], ["crew_umber","swv"], ["crew_umber","NvwO"], ["crew_umber","stw"], ["crew_drill","tuxw"], ["crew_drill","wxyO"],
		["crew_umber","PQba",1.16], ["crew_umber","QRcb",0.23], ["crew_umber","RSOdc",0.4], ["crew_ink","PakUT",1.6], ["crew_drill","abgh"], ["crew_drill","bcg"],
		["crew_drill","cdefg"], ["crew_drill","ghif"], ["crew_drill","ahj"], ["crew_drill","hilj"], ["crew_umber","jlk"], ["crew_drill","Oyed",0.46],
		["crew_drill","yzfe",1.6], ["crew_drill","zif",1.6], ["crew_umber","kl0",1.6], ["crew_umber","Uk0V",1.6]
	],"JKLmnopqrstu")
	_crew_stroke(kit,arm,"crew_cream",[495.4,809.6,0.6,501,808.6,0.8,506,806.6,0.8,510.6,804.4,0.8,513.4,803,0.4],4,1)
	_crew_stroke(kit,arm,"crew_linen",[495.4,809.8,0.6,494.6,813.6,0.7,494.8,818,0.4],5,0.95)
	_crew_stroke(kit,arm,"crew_umber",[501,810.2,0.7,502,810.3,0.9,503,810,0.6],6,0.5)
	_crew_stroke(kit,arm,"crew_linen",[508.4,806.6,0.5,508.2,811,0.7,509,816,0.7,511.4,819.4,0.5],7,0.95)
	_crew_stroke(kit,arm,"crew_sand",[510.4,818.6,0.5,515,822.8,0.8,519.6,826,0.7,524,828,0.4],7,0.85)
	_crew_stroke(kit,arm,"crew_sand",[493,832.8,0.6,496,826,0.8,499.2,821,0.7,503,818,0.6,507,816.8,0.3],9,1)
	_crew_stroke(kit,arm,"crew_gold",[522.4,810.6,0.5,522.6,813,1,523.8,817,0.8,525,820,1.2,524.6,822.8,0.7],12,0.8)
	_crew_stroke(kit,arm,"crew_gold",[530.4,814.4,0.4,529.4,816.4,1,527,819,0.7,525.4,820.8,0.8],12,0.75)
	_crew_stroke(kit,arm,"crew_ochre",[528.4,808.2,0.4,530,810,0.8,532,810.6,0.5],13,0.7)
	_crew_stroke(kit,arm,"crew_umber",[520.6,796,0.5,524,794.8,0.8,530,793,0.4],8,0.15)
	# Shadow behind him, under the arm and behind the glove, so that no sky shows through.
	kit.cut("black",kit.depth(440,810,0.110),[428,783,455,781,480,818,484,828,484,836,410,836,412,814,426,796],0.0,0.0,0.001,0.3)
	kit.cut("black",kit.depth(508,824,-0.33),[482,820,494,815,520,812,532,818,532,832,508,834.6,494,834.4,484,830],0.0,0.0,0.001,0.3)
	kit.cut("black",kit.depth(541,809,-0.50),[516,804,524,798,534,792,546,796,554,804,554,814,547,821,535,824,524,823],0.0,0.0,0.001,0.3)
	kit.emit(man,"ThirdMan")
	root.add_child(man)
	hero.cover_third_man = man

# Armour flaps and clutter on the roof between the station and the gun.
static func _roof(kit: Kit) -> void:
	kit.page(7)
	kit.cut("black",kit.point(510,850,-0.05),[466,822,484,830,520,826,540,846,590,852,590,872,466,876],0.06,0.0,0.004,0.3)
	# Dark stops behind the seams between the men, the gun and the flaps: she sways, and
	# no sky may show through her.
	kit.cut("black",kit.depth(428,786,0.15),[422,762,438,762,440,800,434,812,414,812,414,790],0.0,0.0,0.001,0.3)
	kit.cut("black",kit.depth(576,848,0.30),[560,837,572,835,588,839,594,860,560,860],0.0,0.0,0.001,0.3)
	kit.cut("black",kit.depth(508,826,-0.50),[466,828,476,822,482,817,492,814,506,813,526,811.5,540,811.5,548,816,548,838,508,842,466,842],0.0,0.0,0.001,0.3)
	# The near flap goes from shade beside the station to a burning edge along the strap.
	var near := kit.point(487,842,-0.70)
	var lean := Vector3(0.35,0.35,-0.86)
	kit.plate("roof_tan",near,lean,[466.6,820.8,474,821.4,482.6,823,484,829.6,494,835.6,500.4,846,506.4,856.4,466.6,857],0.02,0.0,0.002,0.3)
	_roof_face(kit,"roof_tan",near,lean,0.003,[467,821.2,474,821.6,482.4,823.4,484,830,493.8,835.8],[467,856.6,486,856.4,505.8,856],0.60,[[467,822,484,823.6,2.0,-0.48],[473.4,824,474,852,2.6,-0.20],[486,833,494,838,1.6,0.36],[495,840,504,855,1.5,0.24],[480,827,481,842,2.6,0.12],[487,846,495,853,4,0.12],[479,848,482,855,3.4,-0.12],[475.4,853.4,478,853.6,1.3,-0.4],[469.4,827,469.8,836,1.4,0.16],[486,840,489,843,3,-0.08,1]],32,26)
	_roof_line(kit,"roof_spark",kit.point(494,840,-0.80),[483.6,829.6,0.3,488.4,832.8,0.7,492.8,836.8,1.0,496.6,842.6,0.8,500.8,849.6,0.8,504.4,855.6,0.3],0.0,0.8)
	_roof_line(kit,"straw",near,[470,855.6,0.3,478,855.2,0.6,488,855,0.5,500,855.8,0.3],0.010,0.62)
	kit.on("black").bolt(kit.point(484.2,845.8,-0.72),TURRET_VIEW.z,0.0050,0.004,8)
	# The latch of the station box, with the sun on the far side of it.
	var latch := kit.point(468,840,-0.73)
	kit.cut("black",latch,[465.6,831.2,466.8,831.2,469.8,834.4,471.8,838.8,471.2,840.8,468.4,841.4,465.6,841],0.02,0.0,0.002,0.3)
	_roof_line(kit,"roof_spark",latch,[467,833.4,0.5,467.6,835.2,1.25,468.5,837.2,1.3,469.6,839,0.5],0.008,1.0)
	_roof_line(kit,"roof_spark",latch,[468.8,849.4,0.4,468.9,851.4,1.4,468.4,853.6,1.4,467.8,855.6,0.5],0.004,1.0)
	# The far one lies flatter, red where the fire looks over it.
	var beyond := kit.point(515,842,-0.72)
	lean = Vector3(-0.10,0.62,-0.78)
	kit.plate("roof_tan",beyond,lean,[497.6,835,505,832,512,829.8,521.8,828.2,528,838.6,535.4,849.6,530,855,511.6,856.2],0.003,0.0,0.001,0.4)
	_roof_face(kit,"roof_tan",beyond,lean,0.003,[498,835.2,505,832.4,512,830.2,521.4,828.6],[511.8,855.8,522,855.4,530,854.6,535,849.6],0.47,[[499,835,512,830.6,1.3,0.22],[522,830,534,848,1.6,0.26],[513,833,518,833,2.6,0.12],[500,838,510,853,2.0,-0.10],[521,843,525,848,1.0,-0.14],[513,854,529,853.4,1.6,0.12],[524,850,528,853,3,-0.10]],22,22)
	_roof_line(kit,"straw",beyond,[498.4,835,0.3,504,832.6,0.6,511,830.2,0.5,517,828.8,0.3],0.006,0.85)
	_roof_line(kit,"roof_ember",beyond,[515,829.2,0.3,520.4,828.2,1.0,523.6,831,1.2,526.6,835.6,1.0,529.4,840.2,0.4],0.006,0.95)
	_roof_line(kit,"straw",beyond,[528,838,0.3,531.6,844,0.7,534.6,849.2,0.5],0.006,0.9)
	_roof_line(kit,"straw",beyond,[512,854.8,0.4,520,854,0.7,529,853.6,0.5],0.006,0.7)
	# The strap between them, and the gap they leave above the sunlit roof.
	kit.cut("black",kit.point(503,846,-0.76),[482.6,828.4,488,828.6,493.6,832,498.4,835.4,503.4,842.2,508.6,849.6,513.2,856.2,507,858,502.8,851.6,498.2,844.2,494,837.8,489.8,833.8,485.2,830.6],0.02,0.0,0.001,0.4)
	_roof_line(kit,"roof_shield",kit.point(503,846,-0.76),[489,832,0.3,496,836.8,0.6,502.6,845,0.6,508.4,853.4,0.4],0.004,0.5)
	kit.cut("straw",kit.point(495,860,-0.70),[470,857.6,480,857,500,857,528,857,532,860,500,864,470,866],0.02,0.0,0.001,0.62)
	kit.cut("black",kit.point(500,857,-0.80),[467,856.4,476,856,486,855.2,495.8,855,496.4,857.4,488,858.2,467,858.8],0.01,0.0,0.001,0.3)
	kit.cut("black",kit.point(520,857,-0.80),[504.6,857,512,855,522,854.8,533,854.2,536,858.4,520,858.6,505,858.4],0.01,0.0,0.001,0.3)
	# The dark shield of the loader's hatch stands in front of him, folded back at its near end.
	var shield := kit.point(562,846,-0.62)
	lean = Vector3(0.10,0.42,-0.90)
	kit.plate("roof_shield",shield,lean,[527.6,861.6,531,856,535,852.4,541,849.6,547,844.8,553,840,560,835.8,568.2,830.4,570,834.4,574,840.8,580,846.4,587,852.6,584,862,556,861.8],0.05,0.0,0.004,0.4)
	_roof_face(kit,"roof_shield",shield,lean,0.003,[540.6,850.2,547,845,553,840.4,560,836.2,568,831],[540.4,861.4,556,861.6,572,861.8,586,857,586.4,852.8,568.6,831.8],0.50,[[544,850,556,844,5,0.34],[554,840,560,837,2.6,0.12],[570,842,582,854,6,-0.16],[541,860.6,584,861,3.0,-0.32],[540.8,851,540.6,861,1.4,-0.3],[556,850,558,852,4,0.12],[546,847,566,833,1.1,-0.16],[549,848,549.6,858,1.1,-0.10],[556,841,557.4,850,1.5,0.10],[566,848,570,858,3,0.08],[577,844,580,846,2.5,0.12]],26,18)
	_roof_face(kit,"roof_shield",shield,lean,0.003,[531.6,856,535,853,540,850.4],[528.4,861.4,534,861.4,539.6,861.4],0.24,[[537,852,538.4,860,1.6,0.14]],8,6)
	kit.cut("black",kit.depth(546,838,-0.50),[521,826,530,822,568,826,571,834,576,850,520,850],0.02,0.0,0.003,0.3)
	_roof_line(kit,"roof_lid",kit.point(537.4,846.8,-0.72),[535.6,848.6,0.4,536.6,846.8,1.3,538.4,846.6,1.4,539.6,847.6,0.5],0.0,0.9)
	_roof_line(kit,"roof_ember",kit.point(542,846,-0.71),[539.8,846.8,0.5,541.6,845.2,1.5,543.8,844.8,1.2,545.4,844.6,0.3],0.0,0.85)
	_roof_line(kit,"inset",kit.point(537.4,848,-0.73),[533.6,850.4,0.6,537.4,849.2,1.0,541.6,847.6,0.7],0.0,1.0)
	# A brass hook over a slot, a nick at the top and a rubbed place on the far edge.
	kit.plate("black",shield,lean,[559.8,853.4,563.4,853,563.8,861,560,861],0.0,0.006,0.001,0.3)
	kit.plate("black",shield,lean,[562.4,834.6,565.4,834.2,564.2,837],0.0,0.006,0.0005,0.3)
	_roof_line(kit,"roof_spark",kit.point(561,850,-0.70),[558.6,851.4,0.6,560.2,849.8,0.9,562.6,848.8,1.0,564.8,849.6,1.0,565.4,851.6,1.0,564,853.2,0.7],0.0,0.78)
	_roof_line(kit,"gleam",kit.point(576,846,-0.68),[575.2,843.4,0.3,576.8,845,0.8,578.8,847.2,0.4],0.0,1.0)

# ---- Crew --------------------------------------------------------------------------------

# The light on the commander, his guns and his pack, as strokes: see _commander_tone.
const COMMANDER_PAINT := {
	"sleeve": [0.55,[[1,0,1,13.9,6.4,281.1,800,268.8,782.3],[1,1,0.35,11.6,7.3,274.8,778.2,275.1,783],
		[0.01,0,0.42,5.3,3.9,267.2,783,269.2,783.8,274.2,797.8,278,792.7],[0.03,1,0.13,1.1,5.1,267.6,784.5,270.7,784.2,276.2,786.6,282.3,792.4],
		[1,1,1,1.7,2,265.1,797.3,274.9,793.1,278.6,793.5,288.8,798.9],[0,0.49,0.36,4,6,279,799.7,277.2,794.9,282,795.5,282.7,800.1],
		[1,1,1,1.1,3.9,260.1,802.7,275.6,802.1,288.1,799.4],[0.59,1,0.36,3.3,8.1,274.1,799.8,271.1,798],[1,1,1,4.1,1.3,276.6,802.7,261.5,821.2],
		[0,1,1,5.4,1,281.6,802.2,278.9,803.8,274.2,808.8],[0.08,0.09,0.91,3.5,2.1,281.3,785.9,292.8,795.8],
		[0,0.93,1,14.2,1.5,273.1,769.8,287.3,776.7,291.4,791.9],[0.03,0.65,0,15.1,12.9,264.5,770.9,259.5,784.2,261.4,786.8],
		[0.79,0.01,0.45,1.2,7.4,260.3,806.5,272.1,803.6,261.3,817.5],[0,0.85,1,2.7,8.6,267.7,814,268.9,811.2],[1,1,1,5,1.2,271,809.7,266.3,816.7],
		[0.25,1,1,1,1.7,288.5,787.8,295.5,797.9],[0,0.96,1,1.4,15.1,274.4,774.6,270.9,777.1,269.7,778.2],
		[0,0.56,0,2.5,7.5,281,814.3,267.6,816.9,267.5,816.9]]],
	"forearm": [0.93,[[0.07,1,0.76,12.2,10.4,303,811.5,305.4,830.6,279.2,821.8],[0,0.34,1,2.4,8,301.3,801.6,295.8,809.6,296.8,821.2,270,836.3],
		[0,1,1,26,1.7,268.2,825,276.7,811.9],[0.01,0.24,1,7.8,1,278.2,799.1,276.9,833.3,282.7,833.4],[0.05,1,0.71,1,19.7,286.1,827.3,291.6,814.1],
		[0.97,0.37,0.36,4.6,2.9,280.6,815.1,280.5,828.1],[0,0.91,0,1,9.2,286.6,811.7,285.3,834.5],[0.48,1,0.09,2.7,1,285.8,823.9,271.5,819.1],
		[1,0,1,1,6.6,275.8,830.1,275.2,832],[0.42,1,1,1,9.4,270.8,802.1,273.9,825.2],[1,0.74,0.04,1,21.6,285.4,807.1,292,808.5],
		[0.76,1,0,14.4,8.7,283,804.9,281.7,799.7],[0.29,1,0.53,1,1,276.1,838.3,280.4,836],[0.07,0.48,1,20,6,304.9,802.9,286.6,837.5],
		[0,0.97,1,3.6,1,290.4,813.9,289.1,814],[0,1,0.42,2.9,1,281.2,802.9,291.4,794.3,305.5,790.6],[1,0.93,1,11.2,2.6,276.1,838.4,272.5,835],
		[0.99,1,0.74,4,2.2,271.5,815.1,276.1,811.3]]],
	"shirt": [0.78,[[0,0.55,0.96,6.1,16.6,301.4,781.9,301.7,780.4,299.5,770.1],[0,1,1,20.7,1,277.9,772.7,297.2,762],[0,1,1,4,1,302.3,784.4,308.2,781.5],
		[0.46,0.33,1,5.4,3.9,286.1,788.2,291.2,775.2,298.1,769.2],[1,0.59,1,21.1,2.3,313.2,777.8,305.6,784.7,294.3,789.6],
		[0.3,0.21,0.77,3,8.9,281.5,786.2,298.9,790.8],[0,1,0.57,6.7,1.4,294.8,768.1,298.5,774.8,299.7,779.8],
		[0.35,0.91,0.61,2.9,4.7,295.3,782.7,294.1,774.1],[0,0.08,0.01,10.4,7.8,285.3,787.1,298.8,775.1],[0.27,0.71,0,9.7,1.5,289.8,780.6,292.8,772],
		[1,1,0.88,1,1.9,292.9,785.4,287.3,788.1,290,791],[0.43,1,0,6.6,1.6,287.4,781.1,276.3,768.3,287.5,791],[1,1,0.95,1.4,4.8,276.3,775.1,287,768.3],
		[0,0,1,4.4,10.2,292.1,769.4,277.9,767.9,276.4,775.2],[0.09,0.37,1,1,9.6,312,783.3,300.9,777.5],[0.58,0.94,0.81,2.8,5.2,291.2,774.6,285.2,773.6],
		[0.63,1,0.22,6.7,2.3,305.7,773.5,302.7,773.5]]],
	"collar": [0,[[0.8,0.98,1,2,21.1,338.1,768.5,354.5,775.5,350.6,772],[1,0.53,1,2,2.5,336.1,783.2,331.4,786.9],
		[0.65,1,0.5,3.8,1,320.6,786.2,328.4,782.5],[0,1,0.43,8.7,2.7,329.5,773.3,329.4,778.6,325,779.3],[0,1,1,5.6,1,350.1,778.9,341.2,783.8],
		[0.69,1,0.6,3.3,1,339.7,770.1,322.8,763.7],[1,1,0.03,5.6,2.2,350.2,779.6,350.4,777.7,338.7,784],[0,0.96,1,1.2,3.6,331.3,761,334.9,768.6],
		[0,0.2,0.4,5.9,5.1,332.8,790.5,341.6,777.1],[0.58,0.67,1,2.4,4.3,354.4,775.2,343.3,776.4],
		[1,0.92,0.09,12.4,5.3,319.3,787.1,322.8,785.1,323.7,784.9],[0.71,0.36,0.27,3.8,3.1,337.1,773.5,342,766.5],
		[0.98,1,1,1.3,1.2,346.5,788.8,338.2,781.4],[0,1,0.99,1.3,1.1,323.4,779.3,327.5,775.5,327.9,777.1]]],
	"throat": [0.35,[[1,0.97,1,17.6,1,322.8,786.2,314.7,780],[0,1,1,3.4,16.4,323.3,774,304.5,778.7],[1,1,0.67,9.1,1,323.3,770.9,324.4,781.6,307.5,785.5],
		[0,1,1,14.1,1,319.9,786.8,308.6,779.6],[0,0.54,0.98,2.8,8.1,302.1,771.1,307.1,770.3],[1,0.83,0.27,1.2,11.9,304.6,785.6,316.8,785.4,326.9,774.5]]],
	"dome": [0.16,[[1,0.91,0.89,3,23.8,304.6,714.6,327.9,716.6,337.9,721.9],[1,1,1,4.7,16.4,323.1,721.6,316.1,722.7,301.1,720.1],
		[0.68,0.43,0.43,10,5.4,338.1,736,329.6,745.6],[0.88,0.36,1,23.8,3.9,296,724,299.5,726.1],[0.76,0.03,0.99,3,3,302.9,740.4,302.4,735.3],
		[0.76,0.25,0.02,8.7,17.7,317.6,733.8,322.7,746.5,328.2,746.1],[0.53,0,1,3,4.6,315.9,731,303.1,734.8,297.5,732.9],
		[0.47,1,1,9.1,3,337.2,746.4,331.3,745.3,314.5,741.7],[0.55,0.21,0,10.3,4.2,310.8,745.3,306.2,740.4,290.5,738.5],
		[0.02,0.43,0.18,3.6,8.8,316.2,743.8,316.1,743.9,319.1,742.4],[1,0.97,0.97,11.1,3,291.3,725.5,294.5,720.6,310.1,722.5],
		[0.03,0.8,1,2.2,1.6,300,742,312,743.4,325,745.6,335,747.4]]],
	"headset": [0,[[0.4,0.89,0,2.4,6.5,294.4,741.5,298.5,747.9,296.8,758.2],[0,1,0,14,25.4,299.1,752.9,306.3,764.4],[1,1,0.07,1,1,297.8,750.4,294.2,752],
		[1,1,0,6,1,293.2,759.1,288.7,756.6],[1,1,0.14,1.1,1,299.9,765.5,299.9,765.5],[1,1,0,1.9,1,301.9,762.6,302.9,765.5,306.1,765.5],
		[0.79,0,0.21,1.6,1.6,287.9,744.8,287.1,740.8,294.7,748.1],[1,0.85,0.54,2,12,298.2,764.9,305,762.8,303,754.7],
		[1,1,0.04,1,1,285.8,747.5,288,740,297.9,737.3],[0,0.11,0,1,3.8,289.8,737.3,301.1,745.9]]],
	"visor": [0,[[1,1,0,10.6,19.3,328.5,760.9,330.9,759.6,335,750.3],[1,0.92,0.15,3.7,1,331.4,749.9,319.4,747.5],[0,1,1,10.3,1,335.5,742.5,328.5,765],
		[0.49,0.81,0.33,3.3,4.3,316.2,748.8,314.1,758.9,314.5,764.8],[0,1,1,4.1,8,303.2,756.1,314.1,749.8],[0.16,0.59,0.9,8,1,317.9,763.5,329.4,755.6],
		[0,0.84,0.86,1.8,1,307.5,754.6,295.5,748.4],[0,0.33,0.32,1,6,296.7,744.8,295.5,749,297.3,755.2],
		[0.62,1,0.67,7.4,2.1,320.2,742.1,328.1,743.9,336,747],[0,0.69,1,9.1,1.2,306.8,738.2,303.6,742.6,300,747.5],
		[0.09,0,0.59,1,2.8,299.2,755,305.4,757.1,315.9,765],[0.18,0.58,0,4.4,4.6,296.5,739,299.2,747.4],[0,1,1,2.4,3.2,307.6,746.2,296.7,739.6],
		[0,0,0.14,1,5.4,299.8,742.9,304.2,744.4,304.3,749.9],[0,0.86,1,2.3,5.2,307,753.8,310.5,753,313.8,751.9],
		[0,0.94,1,1,1.9,295.6,751.1,304.2,751.7,313.2,746.9]]],
	"cup": [0.16,[[0,1,1,1,16.9,337.5,758.2,340.2,741.9],[0,1,1,5,5.3,330.2,763.2,342.2,766.1],[0,0.12,1,12.2,7.9,333.3,741,331.5,744.9,334.8,740.9],
		[0,1,1,1.7,1.5,339.4,755.3,334.2,764.9,328.3,767.1],[0.8,0.93,0.41,1,7.3,340.9,745.4,340.4,739.8,332.2,739],
		[0.35,0.02,0.42,1,1.1,328.5,756.1,332.1,754.8,334.3,755.3]]],
	"face": [0.2,[[1,1,0.69,3.7,8.7,306.4,771.5,311.3,765.9,312.4,759.8],[1,1,1,1,19.1,303.7,758,307.5,763.5],[0,1,1,3.9,3.7,311.9,776.9,318.9,777.2],
		[1,1,0.59,1,3.7,324.5,762.2,325.5,762.5,325.7,764.6],[0.23,1,0.51,9.6,6,315,766.2,312.4,766,313,765.9],
		[1,1,0.25,1.7,4.9,329.1,759.5,323.4,758,322.8,763.6],[0.86,0.82,0.99,6,3.2,320.4,776.8,317.6,780.5,314.2,780.5],
		[0.23,0.8,0,3.7,3.4,318.9,766.4,328.8,768.6,329.9,761.7],[0,1,0.46,5.3,7.3,325.8,770.4,329.1,764.3,320,759.1]]],
	"vest": [0.05,[[1,1,1,4.7,1.2,289,831.3,305,831.5,305.3,814.4],[1,1,0,1,15.7,306.5,803.7,306.3,802.5],
		[1,1,0.87,1,2.2,325.7,822.9,323.9,823.7,320.3,825.2],[0.65,0.47,0.45,5.1,26,312,789.1,289,785.3],[1,1,0,1.6,26,338.2,808.1,337.7,807.5],
		[1,1,0,1.6,12.3,334.7,801.4,319.8,810.9],[0.89,1,1,1,7,311.6,822.2,298.8,824.1],[0.97,0,1,3.8,1.2,315.6,800.1,324.4,791],
		[0.4,1,1,19.8,5.8,312.9,807.5,311.1,812.5],[0,1,1,1,7.1,311.8,821.3,308.4,828.7],[0.68,1,1,1,11.3,299.4,823,309.4,829.9],
		[1,0.99,0.33,1,6.2,323.9,805.6,325,817.6,327.5,824.5],[1,1,1,1,1.5,316.5,797.1,311.4,798.8,306.2,798.6],[0,1,0,12.8,4.1,324.2,813.4,318.7,787.4],
		[0.38,0.41,0,1,1,297.1,792.4,295.9,793.2],[0.97,1,0.61,1,1,331.1,788.5,329.5,789.7],[1,0.24,0.44,4.1,7.4,306.2,800.9,297.3,787.8,296.9,782.7],
		[0.18,0,1,1.2,11.2,329.3,794.6,324.4,804.2],[0.3,1,1,1.5,3.5,317.4,799.4,319.3,797.3,319.8,794.4],[0,1,0.06,6.8,5.3,309.2,797.3,306.5,791.2],
		[0.25,1,1,3,6.3,327.3,807.5,331.2,803.5,330.2,793],[1,1,1,2.8,1.3,303.7,828.6,301,829.3],[0.43,0,0.98,1.6,2,339.5,828,334.7,828.5,329.9,817.9],
		[0.49,1,1,2.2,1,333.2,802.4,340.1,803.8],[1,1,0.86,1.3,1.3,327,793,324.2,798.2],[0.18,1,0,6.6,10.4,336.1,813.3,344.2,811.7],
		[1,0,1,1.4,2.9,291.7,787.6,294.1,789],[0.21,1,1,2.2,2,346.6,809.9,328,812.8],[0.19,1,1,3,1,333.4,806.4,326.9,817.5,323,819.1],
		[0.21,1,1,2.5,3,342.7,789.7,336.5,796.3,328.4,791.1]]],
	"stock": [0.07,[[1,0,1,7,8.3,347.2,806.8,366.4,775.3],[1,0,0.34,1,26,344,802.8,376,795.1,376.1,794.7],[0,1,1,6.4,7.1,371.7,782.7,376.9,774.6],
		[0.54,0.69,1,13.1,6.6,329.2,809.7,329,799.4,333.4,799.1],[1,0.99,1,7.9,1,341.1,783.3,349.5,778.8],[1,0.92,0.03,1,3.7,352.5,795,350.8,790.2],
		[1,1,1,1,1.9,368.2,790.1,371.6,792.4,376,796.1],[0.35,0.92,1,1.4,10.5,329.8,798.9,321.1,788.6],[1,1,0.99,1,1.6,340.8,806,344,803.8,346.6,801.6],
		[0.63,0.55,1,2.6,13.9,346.5,789.1,359,781.3],[1,1,1,1,1,365.7,785.6,362.8,806.7,362.4,804.2],[0.34,1,0.16,7.9,2.9,384.6,777.3,376.8,768.5],
		[1,0.95,1,1,5.3,354.3,797.6,361,799.9],[1,1,0.58,1.1,8.9,358.3,799.7,368.6,795.9],[0.24,1,1,2.4,1.2,334.5,779.8,320.8,810],
		[0.37,0.99,0.45,4.1,7.1,359.4,770.7,358.1,787.9],[0.51,1,0.11,2.5,1.9,335.3,800.6,339.6,803.2,333.3,805.8],
		[0.01,0.8,0.89,8.6,5,365.8,782,363.1,790],[0,1,1,6.8,1.6,389.6,796.9,385,798.4,372.2,796.1],[0.3,1,0.74,3.9,6,382.1,771.2,368.2,775.5,366.3,772.7],
		[1,1,0.17,1.1,5.3,335,785.4,332.7,786.9,329.4,789.4],[0.41,0.93,0,1.8,11.4,388.7,784,386.5,774.6,379.7,770.2],
		[0.02,0,1,1,3.2,352.9,768,335.8,782.1,339.9,785.8],[0.22,0.1,1,4.3,7.6,388.6,801.9,379.2,782.4],[0.38,0,1,1,3.6,368.9,768,361.4,770.9,359.4,798.3],
		[0.39,1,1,1.3,4.7,364.9,787.3,361.4,782.7]]],
	"glove": [0.31,[[0,1,0.49,1.9,5.8,348.7,812,347,798.2],[0.04,0.57,0.51,3.8,3.2,350.5,813,365.4,795.5],[0,1,1,2.7,3.5,353.3,796.8,351.2,804.5],
		[1,1,1,1.4,6.7,354.3,797.9,353.2,797.7,347.5,797.2],[1,1,0.47,2.8,1.6,360.7,800.7,366.6,798.4,368.7,796.6],[0.31,1,1,3.4,1,368.9,802.1,352,811.9],
		[0.17,0,1,1,6.5,354.9,811.1,356.2,810.1,364.4,799.8],[0.53,0.82,0.32,1.3,12,363.3,812.5,369.5,800.5,366.7,795.3]]],
	"cuff": [1,[[0,0.65,1,1.6,7.4,390.9,818.1,370.9,816.4],[0.11,0.69,0.55,13.1,17.3,368.9,806.8,367.5,803,368,804.5],
		[0.22,0.8,1,2.2,4.5,364.2,803.3,366.3,799.8,365.7,819.5],[0,1,0,2,4.6,375.9,796.6,374.3,797,372.4,796],[1,1,0,14,1,365,796.8,367.7,797.8],
		[0,1,0,4,5.5,371.3,820.3,385.8,822.5,391.5,794.1],[1,0.11,0.38,4.4,5.6,363.1,793.9,363.2,792.9,363.4,788],
		[0,1,0.21,1.1,1.2,365.9,792.4,367.8,793.6],[0.86,0.49,1,6.7,2.4,383.4,805.5,380.9,813.1,387.2,813.6],
		[0.01,0.35,0.73,2.9,4.5,384.4,790.9,363,788.6,363.4,795.3],[0,0.71,0.38,9,1.5,381.6,812.3,380.8,809.4],[0.9,0.14,1,7.3,1,385.1,811.3,379,790.1]]],
	"jacket": [0.13,[[1,0.97,0.26,2.7,7.4,410.9,690,403.2,671.8,433.2,683.5],[1,1,1,1,1.5,402.6,775.1,405.7,755.3],
		[1,1,0.05,1,7.1,406.1,750.9,410.1,738.3],[1,1,0.93,2,1.8,416.7,686.8,411.9,695.9],[0,1,1,13,8.8,414.8,770.3,415.1,755.9],
		[0.89,0.81,0,12.1,1.4,412.4,769.6,410.7,786.7],[0,1,1,9.5,1,428.1,706.9,430.3,695.8],[0.39,1,0.05,14.8,14.7,423.4,734.8,422.6,739.8,408.8,730.4],
		[0.23,0.38,1,1.2,11.8,416.6,771.4,401.7,767,401.1,763.8],[0.22,1,0.47,4.7,1,406.6,743.7,408.5,747.9,398.9,769.3],
		[0.51,1,0.23,6.4,1,412.9,693.8,412.9,701.6,416.8,717.5],[0.63,0.37,0.99,26,5.7,407.8,678.6,419.6,676.5,417.8,667.5],
		[0.85,0.66,0.61,2.3,1.2,437.2,683.5,437,681.2,428.3,681.3],[0.41,0,0.72,1.6,7.4,395.9,776.4,401.5,785.6],
		[0.27,1,0.42,6.7,2.8,428.3,713,427.2,712.1,419.5,722.8],[0.23,1,0.01,7.4,11,418.5,704.6,397.3,723.7],[1,1,0.2,1,1,404,768.9,402.5,769,405.9,767.2],
		[1,1,0,3.9,4.9,406.3,719.4,396.5,720.9,404.8,728.1],[0,1,1,1.3,5,405.7,712.5,411.3,729.5,395.5,731.3],[0,1,0.98,18.3,2.3,404.6,783.8,396.4,790.4],
		[1,0.04,1,2.3,1,431.5,683.7,417.1,674.4],[0.34,0.11,1,3.9,6.9,402.6,738.9,407.8,740,408.6,737.6]]],
	"receiver": [0.01,[[0.89,1,1,20.2,12,382.6,741.8,390.8,746.3,400.3,723.5],[0.01,1,1,13.5,17.5,412.5,746.8,394.2,744.8,394.2,732.4],
		[0,1,0.79,23.6,3.5,394.2,718,394.4,722.4],[1,1,1,1,1.7,400.1,789.4,396.6,793.6,390.5,799],[0.66,0.96,0.37,7,3.1,405.7,758.2,395.9,761.7,400.8,753],
		[0.36,0.3,1,1.6,20,387,740.8,387.9,761.1,393.8,768.1],[1,1,0.96,1.1,1.8,381.9,772.7,373.5,773.8],[0.49,1,0.05,21.6,8.7,378.8,795.4,388.6,783.8],
		[1,0.97,1,1,6.8,384,799.8,384.9,798.5,387.7,800.6],[0,1,1,3.8,1,407.8,746.5,407.3,722.1,403.1,710.8],
		[0.49,0.88,0.85,1.3,4.4,393,790.6,393.3,776.1,395.1,780],[0,1,1,1,5.2,388.1,781.8,390.6,764.9],
		[0.47,0.52,0.42,2.5,7.7,381.9,777.6,388.6,774,395.3,776.2],[0,0.76,1,1,4.3,384,733.8,379.7,767],[0.29,1,0.62,6.3,5.7,380.6,793.9,400.6,778.9],
		[0.27,1,0.24,4.2,3.9,374.8,768.8,398,766.7],[0.23,0.7,0.94,4.4,1,409.7,766.9,400.6,757.8,401,741.5],
		[0,1,1,1.3,4.9,392.8,750.7,396.7,737,411.1,741.8],[0.48,0.86,1,1.6,7.3,411.5,709.7,408.5,713.2,404.8,715.1],
		[0.25,0.71,0.98,2.4,6.4,394.4,730.3,396.2,723.1]]],
	"foot": [0.07,[[1,1,1,1.5,2.5,407.3,807,414.8,804.3,407.1,819.5],[0.75,0.99,0.24,8.7,5,426.9,791.7,421.6,792.9,422.1,783.8],
		[0.57,0.74,1,4.5,9.1,404.8,772.7,417.7,776.4,417.5,776.5],[0.98,0.7,0,6.1,1.4,402.5,818.9,413.8,816.4],
		[0.51,0.52,0.64,11.5,2.1,387.2,806,381.3,808.4,387.1,812.8],[0.54,1,1,1.9,1,402.9,778.2,400.1,788.2,393.2,796.6],
		[0.36,0.74,0.12,6.9,5.9,405.3,806.1,409,798.5,405.8,806.7],[1,1,0.9,1.1,2.1,420.9,771.3,406.6,772.7],[0.39,0.65,1,6.1,2,431,772.2,415.7,776.3],
		[0.24,0.95,0.19,3.8,6.7,404.1,792.5,410.6,790.2],[0.18,0.64,1,3,1.1,416.2,784.6,421.5,779.8,422,776.5],
		[0.04,0.86,1,1.1,7.2,402.9,781.9,398.2,783.3],[0.19,1,1,4.1,6,401.2,779.9,404.1,775.9,409.1,774.5],[0,0,1,12.7,10.1,389.7,788.7,396.4,788.5],
		[0.2,0.36,1,1.6,12.2,429.2,804.5,430.5,778.8,427.1,771],[0,1,1,3.1,2.8,423.9,776.3,427.5,777,430.8,776]]],
	"catch": [0.02,[[0.89,0,1,7.1,9.1,386.8,700.5,384,708.5],[0.28,1,0.93,6.3,10.5,410.3,711.9,403.3,711.8],
		[0,0.86,0.09,1.9,5.7,383.2,708.9,388,707.6,388.4,721.7],[0.64,0.98,0.39,2.7,1.3,396.5,710.7,395.2,711.3,392.8,706.5],
		[1,0.69,0,1.4,1,404.1,705.8,389.7,706.6],[0.57,1,0,8.2,3.4,388.4,716.9,383.7,716],[0,0.93,1,1.2,1.2,390.5,721.3,381.2,716.8,380.2,696.8],
		[1,0.07,1,1.8,6.7,397.4,699.6,390.3,698],[0.09,1,1,1.4,1,399.7,710.5,406,703],[1,1,0,1.2,6.6,380.5,714.2,387.1,721.8,394.6,718.2],
		[0.12,0,1,6.5,5.8,381.9,720.7,392.5,712.2],[1,0.32,1,3.5,1.8,381.7,703.3,388.1,700.8,388.8,697.7],
		[0,1,0,1.2,2.3,394.6,718.2,396.5,714.9,402.1,717.8],[0.15,0.61,1,4.5,1,384.5,721.8,382.9,712.7,379.3,697]]],
	"pack": [0.09,[[0.52,0.58,0.88,18.2,18.5,242.6,787.1,275.9,771.9],[1,0.54,1,2.5,1.6,235.2,779.2,243.7,767.9],
		[1,1,0.16,13.7,4.5,263.2,798.3,267.8,799.6,261.8,806.6],[0.55,0.5,1,8.2,12.3,207.6,807.2,220.7,831.5],[0.69,0,0,12.1,1,290.9,758.6,280,786.5],
		[0.97,0.69,1,1.6,1.4,254.7,839.8,230.9,843.6],[0.55,0.2,0.97,6.7,15.2,273,834,255.6,826],[0.4,0.92,0.58,14.1,3.2,225.2,816.2,228.7,789.2],
		[0.52,0.62,0.72,5.6,18.5,258.8,804.2,256.6,809.9,253.4,820.6],[0.76,1,0.01,1.5,13.2,257.2,770.7,252.6,782.6,254.1,784.3],
		[0.66,1,0,3.3,5.1,284.2,762.4,273.1,760],[0,0.83,0.65,6.4,4.5,268,801.7,265.6,788,244.2,765.9],[0,1,0.76,3.7,10.2,284.7,770.7,269.5,766.7],
		[0.3,1,1,17.4,7.3,232.8,833.3,221.3,833.2,217.1,831.5],[1,0,0.16,1.6,1,217.7,783.8,209.3,809.9],
		[0.88,0.21,0.21,12.7,3.5,216.2,797.6,234.4,805.5,224.4,827.9],[0,0.98,1,2.6,3.2,267.4,764.7,268,774.4],
		[0.22,1,1,11.6,1,229.9,832.8,251.9,826.4,257,820.7],[0.87,0,0.82,3.7,1.2,222.7,817.5,225.3,819.3],
		[0,1,0,4.6,11.2,267,776.3,265.2,767.6,262.6,759.1],[0.61,0.62,0.88,14.3,5.3,272.6,788.5,268,756.7],[0.04,0.12,0.05,1.3,1,271.1,768,262.4,777.3],
		[0,1,1,2.9,3.1,264.6,782.5,276.3,768.9],[0.97,0.24,0,2.4,6.1,281.9,762.9,259.2,785.9]]],
	"flap": [0,[[1,0.92,1,19.3,2.2,254,760.7,232.7,768.1],[0,1,1,2.2,1.5,231.2,770.3,218.9,784.6],
		[0.62,0.59,0.68,7.2,6.7,220,790.2,227.9,787.1,232.6,798.1],[0.88,0.92,0.54,6.4,2.9,219.9,784.5,227.2,769.9,219.9,760.5],
		[0.11,0.09,0.92,5.2,13.4,233.9,762.8,234,765.3,233.2,764.9],[0.62,0.5,1,3.4,1.3,213.8,779.9,224.7,773],[0,1,0,1,6.1,238.1,771.9,249.2,757],
		[0,1,0.81,2.2,1.8,236,776.2,253.8,758],[0.54,1,1,1.8,3.4,231.4,775.1,230.5,777,240.3,784.4],[1,1,0.22,2.1,4.7,227.3,768.1,217.4,770.7,214,778.4],
		[0.75,0.74,0.65,1,5,230.4,783.3,228.4,783.7],[1,1,0.77,1.8,1,255.9,767,237.2,762.9],[0.91,0,0.33,1,2.6,226.6,799.9,226.4,784.7],
		[0,0.55,1,11.7,5.1,215.4,783.2,210.3,781.6],[1,0.44,0.38,4.1,1,234.7,765.6,243.1,763.3,245.3,766.3],
		[0.43,1,1,2.2,2.5,239,761.8,237,765.1,233.8,766.4],[0.22,1,0.93,1,2.5,224.1,800.5,228.6,793.2,239.1,769.3],
		[0.64,0.54,0.13,5.2,5.8,236.9,791.4,230.9,796.6,209.9,797.2]]],
	"crest": [1,[[0.31,0,0.4,1.1,2.2,242,767,255.4,762.9],[0,0.91,1,26,1.5,265.6,760.8,245.3,766.9],[0,1,0,1,3.5,265.5,771,271.5,759.1],
		[1,0,0.64,6.6,1.4,268.8,764,266.7,756.1],[0.52,0.41,1,7.5,1.4,259.3,760.6,262.3,758.8,269.4,758.1]]],
}

# How lit a painted part is at one cover pixel. Each stroke is [tone, its strength where it
# starts and where it ends, its reach to the left and to the right, x, y, x, y...]. It pulls
# what lies under it towards its tone: fully on its line, less and less out to its reach.
static func _commander_tone(at: Vector2, base: float, strokes: Array) -> float:
	var tone := base
	for s: Array in strokes:
		var near := 1e9
		var side := 0.0
		var way := 0.0
		var run := 0.0
		for i in range(5,s.size()-2,2):
			var a := Vector2(s[i],s[i+1])
			var d := Vector2(s[i+2],s[i+3])-a
			var length := maxf(d.length(),1e-3)
			var t := clampf((at-a).dot(d)/(length*length),0.0,1.0)
			var e := at-a-d*t
			var far := e.length()
			if far < near:
				near = far
				side = d.cross(e)/maxf(length*far,1e-6)
				way = run+t*length
			run += length
		var reach := lerpf(s[3],s[4],0.5+0.5*side)
		if near < reach: tone = lerpf(tone,s[0],(1.0-smoothstep(0.0,reach,near))*lerpf(s[1],s[2],way/run))
	return tone

# Cloth or metal between two edges read off the cover, left and right, top to bottom, with
# its light painted on. `seat` gives the point behind a cover pixel; `swell` rounds the part
# across, and what is lit stands `lift` prouder than what is dark.
static func _commander_paint(kit: Kit, pigment: String, part: String, one: Array, two: Array, high: int, wide: int, seat: Callable, swell := 0.0, lift := 0.004, thick := 0.012) -> void:
	var left := Shell.even(_v2(one),high+1)
	var right := Shell.even(_v2(two),high+1)
	var base: float = COMMANDER_PAINT[part][0]
	# Only the strokes that come near a row are asked about it.
	var strokes: Array = COMMANDER_PAINT[part][1]
	var spans := []
	for s: Array in strokes:
		var low := 1e9
		var top := -1e9
		for i in range(6,s.size(),2):
			low = minf(low,s[i])
			top = maxf(top,s[i])
		var reach := maxf(s[3],s[4])
		spans.append(Vector2(low-reach,top+reach))
	var rows := []
	var tones := []
	for i in high+1:
		var above := minf(left[i].y,right[i].y)
		var below := maxf(left[i].y,right[i].y)
		var close := []
		for k in strokes.size():
			if spans[k].x < below and spans[k].y > above: close.append(strokes[k])
		var row := PackedVector3Array()
		var lit := PackedFloat32Array()
		for j in wide+1:
			var u := float(j)/wide
			var q := left[i].lerp(right[i],u)
			var t := _commander_tone(q,base,close)
			row.append(seat.call(q)+kit.view.z*(swell*4.0*u*(1.0-u)+lift*(t-0.5)))
			lit.append(t)
		rows.append(row)
		tones.append(lit)
	var shell := kit.on(pigment)
	var hold := shell.sky
	shell.part()
	var normals := []
	for i in high+1:
		var line := PackedVector3Array()
		for j in wide+1:
			var down: Vector3 = rows[mini(i+1,high)][j]-rows[maxi(i-1,0)][j]
			var over: Vector3 = rows[i][mini(j+1,wide)]-rows[i][maxi(j-1,0)]
			var n := down.cross(over).normalized()
			line.append(n if n.dot(kit.view.z)>0.05 else kit.view.z)
		normals.append(line)
	for i in high:
		for j in wide:
			for c: Array in [[i,j],[i,j+1],[i+1,j+1],[i,j],[i+1,j+1],[i+1,j]]:
				shell.sky = hold*tones[c[0]][c[1]]
				shell._corner(rows[c[0]][c[1]],normals[c[0]][c[1]],1.0)
	# Its thickness, and a plain back.
	var back := kit.view.z*-thick
	var rim := []
	for j in wide: rim.append([0,j])
	for i in high: rim.append([i,wide])
	for j in wide: rim.append([high,wide-j])
	for i in high: rim.append([high-i,0])
	for k in rim.size():
		var c: Array = rim[k]
		var d: Array = rim[(k+1)%rim.size()]
		var a: Vector3 = rows[c[0]][c[1]]
		var b: Vector3 = rows[d[0]][d[1]]
		if a.distance_to(b) < 1e-5: continue
		var out := kit.view.z.cross(b-a).normalized()
		shell.sky = hold*0.7*tones[c[0]][c[1]]
		for p: Vector3 in [a,a+back,b+back,a,b+back,b]: shell._corner(p,out,1.0)
	shell.sky = hold*0.3
	for i in range(0,high,4):
		var j := mini(i+4,high)
		for p: Vector3 in [rows[i][0],rows[j][wide],rows[i][wide],rows[i][0],rows[j][0],rows[j][wide]]: shell._corner(p+back,-kit.view.z,1.0)
	shell.sky = hold

# A seat for cloth: how near the viewer it lies, eased between a few pins [x, y, near].
static func _commander_seat(kit: Kit, pins: Array) -> Callable:
	var seat := func(q: Vector2) -> Vector3:
		var sum := 0.0
		var near := 0.0
		for pin: Array in pins:
			var d := Vector2(pin[0],pin[1]).distance_to(q)
			var w := 1.0/(1.0+d*d*d*0.004)
			sum += w
			near += w*pin[2]
		return kit.depth(q.x,q.y,near/sum)
	return seat

# ---- Crew --------------------------------------------------------------------------------

# The rig keeps its bodies, faces and acting. These pieces ride on its joints: each is
# drawn in place for the resting pose and follows the bone from there.
const CHIEF_HEAD := Basis(Vector3(-0.8906,-0.1756,-0.4195),Vector3(0.0019,0.9210,-0.3895),Vector3(0.4548,-0.3477,-0.8199))
const CHIEF_AT := Vector3(0.8153,1.5842,0.3401)
# The loader stands a hand's breadth nearer the third man than on the range.
const LOADER_SEAT := Vector3(0.1504,0.0128,0.0783)

static func _commander(hero: Node3D) -> void:
	var kit := _turret_kit(hero)
	var head := Transform3D(CHIEF_HEAD,CHIEF_AT)
	# A close helmet, warm grey on the crown and darker down to its brim.
	var cap := kit.on("commander_helmet")
	cap.shade = func(p: Vector3, _n: Vector3) -> float:
		var at := kit.print_at(p)
		return _commander_tone(Vector2(at.x,at.y),COMMANDER_PAINT["dome"][0],COMMANDER_PAINT["dome"][1])
	kit.dome("commander_helmet",head.translated_local(Vector3(-0.0095,0.041,-0.004)),Vector3(0.1235,0.1375,0.1290),0.026,-0.090,0.0045,0.92,0.0012)
	cap.shade = Callable()
	# Under the brim everything is black rubber: the headset's band and shell, the goggles'
	# mask, and one cup at each ear, broken by mounts and wires.
	var brow := head.translated_local(Vector3(0.0,-0.010,-0.004))
	var round := Vector3(0.112,0.130,0.128)
	var skin_of := func(q: Vector2) -> Vector3:
		var p := kit.on_ball(q.x,q.y,brow,round)
		return brow*(p+(p/(round*round)).normalized()*0.022)
	kit.on("black").bundle(head.translated_local(Vector3(0.0,-0.020,-0.006)),Vector3(0.112,0.092,0.108),0.0,0.0,28,14)
	_commander_paint(kit,"commander_rubber","headset",[293.6,735.2,288.8,737.8,288.2,740.6,287,742.6,287,744.6,285.6,747,286,751.8,290,756.4,293.6,760,296,764],[299.4,735.2,301.6,741,302,745,299,749,299,753,301,758,304,762,303,764],46,14,_commander_seat(kit,[[286,750,-0.06],[290,740,-0.06],[300,740,0.03],[300,755,0.045],[296,764,-0.02]]),0.020,0.006,0.050)
	_commander_paint(kit,"commander_rubber","visor",[299.4,739.6,298,746,298,752,300,758.4,304,762.6,308,763.2],[334.4,744.8,334.4,751,332.4,757.6,327,761.4,316,759,308,763.2],30,40,skin_of,0.0,0.004,0.010)
	_commander_paint(kit,"commander_rubber","cup",[336,740.6,333.8,746,333.4,753,332,759,329.6,764,332,765.6],[337.4,740.8,340.4,743.6,341.4,750,340.8,757,338,760.4,335,765,332,765.6],30,8,_commander_seat(kit,[[334,752,0.03],[341,750,-0.05],[332,764,0]]),0.022,0.004,0.050)
	for lug: Array in [[288.0,737.2,291.4,735.6,293.4,738,290,740.4],[286.4,740.4,289.6,739.8,290,743.4,287,743.2],[285.0,747.4,287.4,745.8,288,752.8,285.6,751.6],[338,739.8,340.6,742.8,341.4,745.6,338.4,744.6],[340.2,756.4,341.6,752,341.4,757.4,338.6,760.8]]:
		kit.cut("black",kit.depth(lug[0],lug[1],-0.075),lug,0.03,0.010,0.002,0.4)
	kit.wire("black",kit.depth(291,758,-0.050),[289.6,755,290.2,759,291.6,763.4],0.75)
	# Dark lenses, and the pale line of their rims.
	kit.cord("commander_rim",[315.6,751.2,313.0,749.2,308.7,747.8,305.4,747.8,301.9,749.0,299.4,750.4,300.8,753.4],brow,round,0.55,0.0265,false,1.1)
	kit.cord("commander_rim",[300.8,753.4,303.4,756.6,307.6,758.1,311.7,757.1,314.8,754.2,315.6,751.2],brow,round,0.55,0.0265,false,0.45)
	kit.cord("commander_rim",[315.6,750.8,321,750.9,326,751.4,331.4,752.0],brow,round,0.60,0.0265,false,0.85)
	kit.cord("commander_rim",[315.2,754.4,318,757.0,321.6,759.0,325.6,759.8],brow,round,0.50,0.0265,false,0.42)
	# Below them the lit side of a jaw; the goggles keep the rest dark.
	var jaw := head.translated_local(Vector3(0.0,-0.078,0.040))
	var cheek := Vector3(0.074,0.092,0.082)
	var flesh := kit.on("face")
	flesh.sky = 0.25
	flesh.bundle(jaw,cheek,0.0,0.0,28,16)
	flesh.sky = 1.0
	var skin := func(q: Vector2) -> Vector3:
		var p := kit.on_ball(q.x,q.y,jaw,cheek)
		return jaw*(p+(p/(cheek*cheek)).normalized()*0.004)
	_commander_paint(kit,"commander_face","face",[301,760.6,302,766,305.4,772,311,777.4,316,778.8],[327.6,759.6,328.4,764,326.6,769,322,776,316,778.8],24,22,skin,0.0,0.006,0.006)
	kit.emit(hero.cover_rider(2),"Chief")
	# The shirt lies over his own sleeve and shoulders: an open collar with the throat in
	# shadow, and pleats drawn tight from the crook of the arm.
	var chest := _turret_kit(hero)
	_commander_paint(chest,"commander_skin","throat",[303,765,304,772,308,777,314,783,319,790],[328,765,327.6,768,325,774,323.4,782,319,790],12,12,_commander_seat(chest,[[316,786,0.02],[316,776,-0.03]]),0.0,0.0,0.006)
	_commander_paint(chest,"commander_shirt","shirt",[286,764.9,277.6,769.8,282.6,775,286,780.4,289.4,786.6,291,789.4],[286,764.9,293.6,762.8,297,770,302.4,775.4,307.6,780.6,314,788],24,22,_commander_seat(chest,[[280,774,-0.06],[293,766,-0.085],[292,778,-0.045],[291,787,0.01],[298,785,0.04],[312,787,0.05]]),0.010,0.010,0.012)
	_commander_paint(chest,"commander_shirt","collar",[329,763.2,326,770.6,322,778,318.4,785,321,789.4],[335,764.2,341,767.2,347,771.2,352.6,777,340,787.4],24,24,_commander_seat(chest,[[330,766,-0.06],[322,784,0.035],[340,770,-0.02],[350,776,0.03],[338,785,0.05]]),0.010,0.010,0.012)
	_commander_paint(chest,"commander_shirt","sleeve",[280,770.4,277,769.8,270.2,775.6,264.4,784,265.2,787.5,264.4,794,262,802,264,804.6,264.4,810,266.4,816.5,268.6,820.4],[280,770.4,282.6,775,286,780.4,289.4,786.6,293.2,791.6,291.6,794.4,286.6,797.4,282,802,277,806.4,272.4,812,269.6,819,268.6,820.4],48,26,_commander_seat(chest,[[266,785,0],[264,800,0.01],[266,815,0.06],[276,776,-0.05],[290,790,0],[285,797,0.02],[272,812,0.06]]),0.030,0.014,0.020)
	_commander_paint(chest,"commander_shirt","forearm",[297.6,792,293,794.2,286.6,797.6,282,802.2,277,806.6,272,812.2,269.4,820,267.6,826,266.6,831,267.4,834.8,271,838.4],[297.6,792,303.2,794,303.4,801,303.2,808,302.4,814,300,820.4,296,826.4,291.6,832,289,836,281,837,271,838.4],44,30,_commander_seat(chest,[[274,812,0.14],[270,826,0.12],[270,836,0.08],[288,800,0.28],[302,794,0.27],[302,812,0.25],[290,826,0.17],[284,834,0.12]]),0.030,0.012,0.030)
	chest.cut("commander_cord",chest.depth(306,775,0.030),[294.6,760.6,300.6,762.6,304,768.6,310,775.6,318.6,784.6,320.6,790,315,788,306,779,298,769.6],0.02,0.0,0.001,0.7)
	chest.cut("black",chest.depth(300,812,0.262),[302.8,795,306,794,306,812,303,822,296,832,289,836,292.6,831.4,296.8,826,300.4,819.8,302.6,813,303.2,806],0.02,0.0,0.001,0.5)
	chest.cut("black",chest.depth(281,837,0.200),[271.6,836.8,276,836.0,282,835.4,290,834.0,293,837,284,840,272,840.4],0.02,0.0,0.001,0.5)
	# The cord of his headset hangs across the collar.
	chest.wire("commander_cord",chest.depth(306,775,0.040),[295.0,760,296.6,764.6,300.4,769.4,306.6,775.8,313.0,782.4,317.4,787,319,790],1.75)
	chest.cut("commander_cord",chest.depth(331,776,0.052),[330.8,764.6,334.8,765.4,334.4,771,332.4,779,330.4,787.6,328.6,786,328.6,777,330.2,770],0.02,0.0,0.003)
	chest.cut("commander_cord",chest.depth(326,774,0.036),[329.6,768.4,329.0,771.6,326,775.6,322.8,778.8,325,774.2],0.01,0.0,0.001,0.8)
	# The fire catches the outside of the cloth.
	chest.wire("commander_ember",chest.depth(271,777,0.004),[277.2,771.2,270.4,776.4,264.8,784.0],0.50,0.0,0.8)
	chest.wire("commander_ember",chest.depth(289,766,-0.060),[280.4,771.0,286,767.2,292.4,764.8],0.50,0.0,0.75)
	chest.wire("commander_ember",chest.depth(287,798,0.290),[282.4,801.6,287,797.6,293,794.2,297,792.2],0.45,0.0,0.6)
	for glint: Vector2 in _v2([329.6,766.0,338.2,781.4]): chest.on("commander_ember").bolt(chest.depth(glint.x,glint.y,0.056),TURRET_VIEW.z,0.0055,0.003,7)
	chest.on("commander_stud").bolt(chest.depth(285.3,824.0,0.225),TURRET_VIEW.z,0.0062,0.005,8)
	chest.emit(hero.cover_rider(1),"Collar")
	# What he holds stays with the gun, and he moves behind it. A dark vest and the stock cut
	# across the near sleeve; the other cuff stands up in two points below the receiver.
	var grip := _turret_kit(hero)
	_commander_paint(grip,"commander_vest","vest",[293,785.4,290.6,788.6,294,792.2,302.6,793.2,303,800,302.8,808,304,815,299.6,824,291.6,832.6],[331,787,339,797,342,806,349,811,349,820],48,34,_commander_seat(grip,[[312,806,0.335]]),0.0,0.008,0.030)
	_commander_paint(grip,"commander_iron","stock",[322,806,340,808,352,801,366,801,380,801,391,801],[322,789,330,788.4,338,783.4,351.4,777,352,772.8,357,773.6,361,775,367,771.8,371,771.4,374,774.4,380,772.2,391,769],46,26,_commander_seat(grip,[[326,792,0.37],[345,790,0.44],[362,788,0.502],[385,785,0.51]]),0.012,0.008,0.030)
	grip.cut("commander_shirt",grip.depth(344,805,0.500),[337.6,809.2,343.6,804.4,350.4,799.0,352.6,800,350.4,804,349.6,809.4],0.01,0.0,0.001)
	_commander_paint(grip,"commander_shirt","glove",[348.8,809.6,355,810.4,361,808.8,367,810.8],[350.6,800.4,352.6,796.4,357,800,361,801,367,797],18,12,_commander_seat(grip,[[357,804,0.528]]),0.010,0.006,0.020)
	_commander_paint(grip,"commander_shirt","cuff",[365.4,789.8,364.6,797,365.4,809,366.8,819.6],[368.6,790.2,374.4,796.2,389.6,801,383.4,809.4,381,814,380.4,819.4],28,20,_commander_seat(grip,[[373,804,0.536]]),0.012,0.008,0.020)
	grip.wire("commander_ember",grip.depth(344,804,0.503),[338.4,808.4,344,804.0,350.2,799.2],0.45,0.0,0.7)
	grip.wire("brass",grip.depth(312,798,0.352),[307.6,799.2,312,798.2,314.6,797.0],0.50,0.0,0.9)
	for spark: Vector2 in _v2([314.8,796.9,304.6,813.8,312.8,821.2,324.8,816.0]): grip.on("mark").bolt(grip.depth(spark.x,spark.y,0.352),TURRET_VIEW.z,0.0056,0.005,8)
	grip.on("commander_stud").bolt(grip.depth(303.6,824.2,0.352),TURRET_VIEW.z,0.0062,0.005,8)
	grip.cut("black",grip.depth(357,814,0.470),[348,808.8,366,808.4,368,814,368,824,349.4,824,350.4,814],0.02,0.0,0.002,0.5)
	grip.cut("commander_ledge",grip.depth(364,814,0.474),[362.8,811,365.4,811.4,366.2,820,363.2,820],0.0,0.0,0.0004)
	grip.on("copper").bolt(grip.depth(352.8,794.2,0.545),TURRET_VIEW.z,0.0060,0.004,7)
	grip.emit(hero.cover_rider(0),"Grip")

static func _loader(hero: Node3D) -> void:
	var kit := _turret_kit(hero)
	# He bends to the hatch with his face in shadow, a cloth cover over his helmet and a
	# strap across that. A fold of the same cloth stands up behind him.
	var seat := func(x: float, y: float, near: float) -> Vector3: return kit.depth(x,y,-0.335+near/174.0)
	var drape := func(x: float, y: float, near: float) -> Vector3: return kit.depth(x,y,-0.44+near/174.0)
	_crew_quilt(kit,drape,{
		"a": [549,792.2,-2,0.69], "b": [556,789.8,0,0.2], "c": [562,788.7,1,0.23], "d": [569,787.6,1,0.09], "e": [571,790,0,0], "f": [575.4,791.8,-1,0], "g": [579,794.6,-2,0],
		"h": [580.2,799.2,-2,0.15], "i": [585.4,799,-4,0.39], "j": [588,804,-5,0.94], "k": [590.6,808.4,-6,0.79], "l": [591.4,812.6,-7,0.66], "m": [589.4,817,-7,0.41],
		"n": [585,820,-7,0.07], "o": [578,822.6,-7,0], "p": [568,824.6,-7,0.03], "q": [560,816,2,0.51], "r": [562,804,4,0.07], "s": [556,798,3,0.7], "t": [562,796,5,0.69],
		"v": [565,793.6,6,0.4], "w": [571.4,796.8,8,1], "x": [577.6,797.6,6,0.85], "y": [583.6,802.6,4,0.97], "1": [574,803.6,8,0.8], "2": [577,809.6,6,0.55],
		"3": [584,809.4,2,0.72], "4": [573.6,815,3,0.19], "5": [582,815,1,0.62], "6": [569.4,804,5,0.15], "7": [570.6,811,4,0], "8": [571,820,0,0], "9": [568,798.6,7,1],
	},[
		["crew_moss","abts"], ["crew_moss","bcvt"], ["crew_moss","cdv"], ["crew_moss","dewv"], ["crew_moss","efxw"], ["crew_moss","fghx"], ["crew_moss","hiyx"],
		["crew_moss","ijy"], ["crew_moss","jk3y"], ["crew_moss","tv9"], ["crew_moss","vw9"], ["crew_moss","w169"], ["crew_moss","wxy1"], ["crew_moss","1y32"],
		["crew_moss","kl53"], ["crew_moss","2354"], ["crew_moss","lm5"], ["crew_moss","mno5"], ["crew_moss","o845"], ["crew_moss","st96r",0.88], ["crew_moss","r67q",0.23],
		["crew_moss","6127"], ["crew_moss","7248"], ["crew_moss","q78p",0.38], ["crew_moss","8op",1.6]
	],"abcdefghijklmno")
	_crew_quilt(kit,seat,{
		"A": [546.8,793.4,8,0.66], "Y": [551,791.8,8,0.4], "X": [555.6,791.2,8,0.2], "W": [560,793.6,9,0.32], "B": [541.4,798.4,8,1], "C": [537,803.4,8,0.71],
		"D": [532.4,809.8,8,0.32], "E": [529.6,815.6,8,0.75], "F": [527.4,819.6,9,0.27], "b": [541.6,800,14,0.24], "c": [547.2,803.2,18,0.65], "d": [551,799.4,19,1],
		"e": [556,798.2,20,0.99], "f": [561.8,799.8,19,0], "g": [566,804.4,16,0], "h": [568.6,810,13,0.53], "i": [570.2,817,10,0], "j": [568.6,825,9,0.25],
		"k": [566,831,8,0.93], "l": [548.6,796.4,14,0.49], "m": [555.6,795.4,16,0.45], "n": [561.6,797,15,0], "o": [567,801.6,12,0], "p": [570.2,808.4,9,0],
		"q": [547.4,805.2,20,0.32], "r": [551.4,801.6,22,0.5], "s": [556,800.2,23,0], "t": [561,801.4,22,0.63], "u": [565,805.6,19,0.88], "v": [567.4,812,16,0.43],
		"w": [567.6,819,14,0.4], "x": [560,820.6,21,0.09], "y": [553,820.8,23,0], "z": [546.4,820.2,22,0], "1": [545.6,812,20,0.06], "2": [555,804.6,25,0],
		"3": [554.6,810.6,26,0], "4": [562.4,811.4,22,0.33], "5": [560.4,816,23,0.26], "6": [551.4,815.6,25,0], "7": [538.4,807,14,0.35], "8": [542.6,806,17,0.3],
		"9": [535.4,814,14,0.35], "0": [541.6,813.6,17,0.18], "G": [534,818.6,14,0.44], "H": [541,819.4,18,0.34], "I": [562,828,16,1],
	},[
		["crew_felt","AYml"], ["crew_felt","YXm"], ["crew_felt","XWnm"], ["crew_felt","AlbB"], ["crew_felt","lcb"], ["crew_felt","lmedc"], ["crew_felt","mnfe"],
		["crew_felt","Won"], ["crew_felt","nogf"], ["crew_felt","ophg"], ["crew_felt","cdrq",1.6], ["crew_felt","desr",0.73], ["crew_felt","efts",0.39],
		["crew_felt","fgut",1.6], ["crew_felt","ghvu",1.6], ["crew_felt","hiwv",0.77], ["crew_felt","hpi",0.07], ["crew_felt","BbC"], ["crew_felt","b87C"],
		["crew_felt","bcq8",1.24], ["crew_felt","C7D"], ["crew_felt","D79E"], ["crew_felt","7809"], ["crew_felt","8q10"], ["crew_felt","E9GF"], ["crew_felt","90HG"],
		["crew_felt","01zH"], ["crew_felt","q231"], ["crew_felt","qrst2"], ["crew_felt","tu432"], ["crew_felt","uv4"], ["crew_felt","3456"], ["crew_felt","4vw5"],
		["crew_felt","5wxy6"], ["crew_felt","16yz"], ["crew_felt","136"], ["crew_felt","wijIx",1.16], ["crew_felt","Ijk",0.5]
	],"AYXWopijk")
	_crew_quilt(kit,seat,{
		"a": [526.6,819,10,1], "b": [534,818.4,19,1], "c": [541,819.2,22,1], "d": [547,820,26,1], "e": [554,820.6,27,1], "f": [561,820.4,25,1], "g": [567.4,819,13,1],
		"h": [567,830.6,10,0.84], "i": [560,838,19,0], "j": [552,844,19,0.09], "k": [545,850,19,0.94], "l": [536,848,12,0], "m": [528,838,9,0], "n": [522.6,830.4,7,0],
		"o": [523.8,827,8,0.08], "p": [531.4,827,12,0.51], "q": [535,823.4,20,1], "r": [541,822,23,1], "s": [547,823.2,25,1], "t": [556,824,24,0.28], "u": [562,827.6,21,0.32],
		"v": [532.4,836,12,0], "w": [537.6,829,19,0], "x": [543,827,20,0], "y": [548.6,829,20,0.01], "z": [550.4,834.6,20,0.34], "1": [547.6,840,19,0.48],
		"2": [542.4,842,19,1], "3": [537.6,839,13,0.32], "4": [536,834,13,0.49], "5": [543,834.4,21,1],
	},[
		["crew_ink","abpo"], ["crew_ink","bcrqp"], ["crew_ink","cdsr"], ["crew_ink","dets"], ["crew_ink","efut"], ["crew_ink","fghu"], ["crew_ink","opvn"], ["crew_ink","nvm"],
		["crew_ink","mv3l"], ["crew_ink","l321k"], ["crew_ink","1jk"], ["crew_ink","1zij"], ["crew_ink","zuhi"], ["crew_ink","ytuz"], ["crew_ink","rsxw"], ["crew_ink","styx"],
		["crew_ink","qrw"], ["crew_ink","pqw"], ["crew_ink","pw4v"], ["crew_ink","v43"], ["crew_plum","wx5"], ["crew_plum","xy5"], ["crew_plum","yz5"], ["crew_plum","z15"],
		["crew_plum","125"], ["crew_plum","235"], ["crew_plum","345"], ["crew_plum","4w5"]
	])
	_crew_stroke(kit,seat,"crew_sand",[547.4,794.6,0.4,541.4,798.4,0.7,536.2,804.2,0.7,532,810.6,0.6,529.4,816,0.4],10,0.9)
	_crew_stroke(kit,seat,"crew_ink",[541,799.8,0.3,544,801.6,0.7,547.2,803.2,1.1,549.4,800.8,1,552.4,798.9,0.8,557,798.3,0.8,562,800.2,1,566,804.4,1.1,568.6,809.6,1,570,815.6,0.6],20,0.1)
	_crew_stroke(kit,seat,"crew_sand",[547.6,805.4,0.3,549.4,803,0.7,552.4,800.8,0.7,557,799.9,0.5,561,801.2,0.3],24,0.75)
	_crew_stroke(kit,seat,"crew_felt",[553,796,0.3,559,796.3,0.7,564.4,799.2,0.8,568.4,804,0.8,570.4,809,0.5],16,0.8)
	_crew_stroke(kit,seat,"crew_ink",[553,793.6,0.5,555.6,793.6,1.1,558,794.4,1,561,796.2,0.4],18,0.05)
	_crew_stroke(kit,seat,"crew_umber",[540.6,821.8,0.3,544.6,821.2,0.8,548.2,822.2,0.6,550,823,0.3],22,0.8)
	_crew_stroke(kit,seat,"crew_ink",[531.4,826,0.3,534.6,823,0.6,540,821.6,0.4],17,0.8)
	_crew_stroke(kit,seat,"crew_ink",[554.6,826.4,0.3,556.6,829,0.7,558,831.2,0.6],18,0.8)
	_crew_stroke(kit,seat,"crew_ink",[556,803.6,0.3,561.4,806.8,0.6,565.4,811.6,0.6,568,816,0.3],24,0.6)
	kit.emit(hero.cover_rider(4),"Loader")


# ---- Gun ---------------------------------------------------------------------------------

# The painter's tones on the gun, read off the cover: a row every 6 cm from the root to the
# muzzle seam, a letter for each of GUN_TURNS. First how much light lies there, in 36 steps;
# then how far the steel is worn from grey to warm brown, in ten; then how it is dented,
# from 0, turned to the pale sky overhead, to 8, turned to the fire.
const GUN_STEPS := "0123456789abcdefghijklmnopqrstuvwxyz"
const GUN_SKY := Vector3(-0.0754,0.9931,-0.0873)
const GUN_FIRE := Vector3(-0.9358,0.0499,-0.3490)
const GUN_FROM := 0.30
const GUN_EVERY := 0.06
const GUN_TURNS := [-68.0,-58.0,-50.0,-40.0,-22.0,0.0,22.0,44.0,62.0,84.0]
const GUN_WASH := [
	"s94212ta77 6000030333 5444453764", "rvc310g056 6300033333 5655554754", "dtr000d058 3330003333 5668844544", "87lu00008b 3039000333 6564844454",
	"up80006kfd 9600003333 8548844565", "nmqf00ckea 0000003333 1221843454", "slf3000fk0 3330003333 1342444544", "kwzu00cfu0 9993000333 2344444655",
	"k0640171bq 9990000633 8073423756", "tvyld7atz6 9996000336 2544543657", "nk9500ewcj 9999000066 8475843565", "tnjf05e9ei 9999000336 8664443655",
	"oxnh0586a4 9999300669 8464742656", "rqi1005k01 9699009666 8267857566", "rusa0000k0 6303006663 5220447652", "qkhh000z56 9336006999 8264847677",
	"zko900dgee 9366006999 8266845666", "0wwp00a9d0 9936003993 0516144665", "00su000600 9999000933 7047543644", "xi0000300q 9990000339 8588844442",
	"ykda900f00 9696000366 8677443574", "vpf000030o 9030000333 8238424654", "rqpna4c5b0 9336000636 8214523768", "ttm600966m 9033003963 8265435775",
	"mqoec08490 9399000996 8344346765", "tae8b519b6 9966300699 8752447666", "time830peb 9999303996 8644326676", "npjl43ooc0 6666000666 6666124665",
	"ll987mbigf 6633633366 6555533456", "0nonk0mmml 0999633333 8667434565", "npnojefijm 6363633333 6446224555", "tmqh00lc8m 9303000333 8233344556",
	"kjb0000nvg 9003003963 8200444655", "wol000hq70 9003003963 8320444665", "vutu00lnep 9039003930 8324444644", "soa7000vxq 9336003900 8314443445",
	"v7dc002zsz 6369003303 8104444434", "wzn300czt0 3609000003 8325844444", "tpn3001dqz 9006000300 8320244444", "u600000xtv 9693000000 8000344454",
	"teud00bomt 9669000000 8244234454", "ue05002nry 9339000000 8204243454", "tfi300dxw0 9003000003 8221443444", "olsj000rvq 9003000033 8224842456",
	"qhd602mif7 9006000333 8225443665", "qg9100a8fl 9006003663 8205444666", "qh85000ed0 9066003333 8204844565", "tna000cly0 9099000333 8200844444",
	"tdjs000lpl 9066003333 8243243444", "tkk6000no0 9039003333 8235844444", "tmkj000fo0 9036003333 8234444455", "supj00fghm 9003003333 8224444566",
	"rk8p059kfy 6096003366 5304444566", "jms005bae0 9066006666 0240444675", "flkv00bo0y 0000003366 4213444455",
]
# Degrees round the gun: 0 faces the painter, -90 is its upper outline, 90 the lower.
const GUN_ROUND := [-150.0,-120.0,-100.0,-90.0,-80.0,-73.0,-67.0,-62.0,-57.0,-52.0,-46.0,-40.0,-31.0,-22.0,-11.0,0.0,11.0,22.0,33.0,44.0,53.0,62.0,71.0,79.0,87.0,98.0,130.0]

# Light and wear at a place in a wash, counted in rows and letters.
static func _gun_read(wash: Array, row: float, column: float) -> Vector3:
	var wide: int = wash[0].find(" ")
	var y := clampf(row,0.0,wash.size()-1.001)
	var x := clampf(column,0.0,wide-1.001)
	var i := int(y)
	var k := int(x)
	var out := Vector3.ZERO
	for cell: Array in [[i,k,(1.0-y+i)*(1.0-x+k)],[i,k+1,(1.0-y+i)*(x-k)],[i+1,k,(y-i)*(1.0-x+k)],[i+1,k+1,(y-i)*(x-k)]]:
		var text: String = wash[cell[0]]
		out += Vector3(GUN_STEPS.find(text[cell[1]])/35.0,GUN_STEPS.find(text[cell[1]+wide+1])/9.0,GUN_STEPS.find(text[cell[1]+2*wide+2])/4.0-1.0)*cell[2]
	return Vector3(out.x*out.x,out.y,out.z)

# A worn dent turns a little to the pale sky overhead, or to the fire.
static func _gun_dent(kit: Kit, n: Vector3, lean: float) -> Vector3:
	return n.lerp(kit.view*(GUN_FIRE if lean > 0.0 else GUN_SKY),0.9*absf(lean)).normalized()

static func _gun_tone(along: float, turn: float) -> Vector3:
	var k := 0
	while k < 8 and turn > GUN_TURNS[k+1]: k += 1
	return _gun_read(GUN_WASH,(along-GUN_FROM)/GUN_EVERY,k+clampf((turn-GUN_TURNS[k])/(GUN_TURNS[k+1]-GUN_TURNS[k]),0.0,1.0))

# A plate through `at` that faces `out`, between lines of cover pixels from its upper edge
# to its lower one. Its light and wear come from `wash`, whose first cell lies at `corner`
# and whose cells are `cell` pixels apart.
static func _gun_face(kit: Kit, pigment: String, at: Vector3, out: Vector3, lines: Array, wash: Array, corner: Vector2, cell: Vector2) -> void:
	var shell := kit.on(pigment)
	shell.part()
	var n := out.normalized()
	var rows := []
	for i in lines.size()-1:
		var one := Shell.even(_v2(lines[i]),int(1.1*wash[0].find(" ")))
		var two := Shell.even(_v2(lines[i+1]),int(1.1*wash[0].find(" ")))
		var drop := 0.0
		for k in one.size(): drop = maxf(drop,one[k].distance_to(two[k]))
		var steps := maxi(1,int(drop/cell.y+0.5))
		for s in steps+(1 if i==lines.size()-2 else 0):
			var row := []
			for k in one.size():
				var p: Vector2 = one[k].lerp(two[k],float(s)/steps)
				var see := _gun_read(wash,(p.y-corner.y)/cell.y,(p.x-corner.x)/cell.x)
				row.append([kit.cast(p.x,p.y,n,n.dot(at)),see.x,1.0-see.y,_gun_dent(kit,n,see.z)])
			rows.append(row)
	for i in rows.size()-1:
		for k in rows[i].size()-1:
			for v: Array in [rows[i][k],rows[i][k+1],rows[i+1][k+1],rows[i][k],rows[i+1][k+1],rows[i+1][k]]:
				shell.sky = v[1]
				shell._corner(v[0],v[3],v[2])
	shell.sky = 1.0

# A brushed line round the gun, seated at [distance, radius, lift, lean]. It is read as a
# turn, half the width and a tone, over and over. On a `face` that looks forward its width
# runs outward, not along the gun.
static func _gun_stroke(kit: Kit, pigment: String, seat: Array, flat: Array, face := false) -> void:
	var near := (kit.eye*Vector3(1,1,0)).normalized()
	var up := near.cross(Vector3.FORWARD)
	var rows := []
	for i in range(0,flat.size()-3,3):
		var steps := maxi(1,int(absf(flat[i+3]-flat[i])/5.0))
		for k in steps+(1 if i == flat.size()-6 else 0):
			var u := float(k)/steps
			var q := deg_to_rad(lerpf(flat[i],flat[i+3],u))
			var out := near*cos(q)-up*sin(q)
			var middle: Vector3 = Vector3.FORWARD*(seat[0]+seat[3]*sin(q))+up*seat[2]+out*seat[1]
			var half: Vector3 = (-out if face else Vector3.FORWARD)*lerpf(flat[i+1],flat[i+4],u)
			rows.append([middle-half,middle+half,Vector3.FORWARD if face else out,lerpf(flat[i+2],flat[i+5],u)])
	var shell := kit.on(pigment)
	shell.part()
	for i in rows.size()-1:
		for v: Array in [[i,0],[i+1,1],[i+1,0],[i,0],[i,1],[i+1,1]]:
			shell.sky = rows[v[0]][3]
			shell._corner(rows[v[0]][v[1]],rows[v[0]][2],1.0)
	shell.sky = 1.0

# A length of the gun. Each station is [distance from the trunnion, radius, how far its
# middle is lifted, how far it leans, how much light the upper side keeps there]. `tone`
# gives light and wear where they don't come from the cover's wash.
static func _gun_round(kit: Kit, pigment: String, line: Array, tone := Callable()) -> void:
	var shell := kit.on(pigment)
	shell.part()
	var last := line.size()-1
	var rings := []
	for i in last+1:
		var s: Array = line[i]
		var before: Array = line[maxi(i-1,0)]
		var after: Array = line[mini(i+1,last)]
		var slope := Vector2(after[0]-before[0],before[1]-after[1]).normalized()
		var near := (kit.eye*Vector3(1,1,0)).normalized()
		var up := near.cross(Vector3.FORWARD)
		var ring := []
		for turn: float in GUN_ROUND:
			var q := deg_to_rad(turn)
			# The last few pixels of the upper edge are rolled square to the painter: that is
			# where the cream line lies.
			var lit := deg_to_rad(-88.0 if turn < -65.0 and turn > -104.0 else turn)
			var see: Vector3 = _gun_tone(s[0]+s[3]*sin(q),turn) if tone.is_null() else tone.call(s[0],turn)
			ring.append([Vector3.FORWARD*(s[0]+s[3]*sin(q))+up*(s[2]-s[1]*sin(q))+near*s[1]*cos(q),
				_gun_dent(kit,(near*cos(lit)-up*sin(lit))*slope.x+Vector3.FORWARD*slope.y,see.z),see.x*lerpf(s[4],1.0,smoothstep(-40.0,30.0,turn)),1.0-see.y])
		rings.append(ring)
	for i in last:
		for k in GUN_ROUND.size():
			var j := (k+1)%GUN_ROUND.size()
			for v: Array in [rings[i][k],rings[i+1][j],rings[i][j],rings[i][k],rings[i+1][k],rings[i+1][j]]:
				shell.sky = v[2]
				shell._corner(v[0],v[1],v[3])
	shell.sky = 1.0


# ---- Gun ---------------------------------------------------------------------------------

static func _barrel(hero: Node3D, root: Node3D) -> void:
	var kit := Kit.new(hero,GUN_VIEW,GUN_LEVEL,GUN_EYE)
	var ahead := Transform3D(Basis(Vector3.UP,PI),Vector3.ZERO)
	# The painter drew the open end a little rounder than the lens would, and higher.
	var open := Transform3D(ahead.basis.scaled(Vector3(1.10,0.905,1.0)),GUN_VIEW*Vector3(0.014,0.013,0))
	var bore := kit.on("black")
	bore.sky = 0.08
	bore.lathe([Vector2(0.0537,3.696),Vector2(0.0530,3.30),Vector2(0.0,3.30)],open,40,0.0)
	bore.sky = 1.0
	# The root, a crease where its casing ends, and the bare tube.
	_gun_round(kit,"gun_steel",[[0.05,0.1280,0.0,0.0,1.0],[0.18,0.1282,0.0,0.0,1.0],[0.30,0.1285,0.0,0.0,1.0],[0.38,0.1288,0.0,0.0,1.0],[0.46,0.1290,0.0,0.0,1.0],[0.52,0.1278,0.0,0.0,1.0],[0.58,0.1262,0.0,0.0,1.0],[0.64,0.1234,0.0,0.0,1.0],
		[0.70,0.1200,0.0,0.0,1.0],[0.76,0.1176,0.0,0.0,1.0],[0.805,0.1160,0.0,0.0,1.0],[0.828,0.1142,0.0,0.0,0.70],[0.840,0.1126,0.0,0.0,0.36],[0.852,0.1130,0.0,0.0,0.80],[0.88,0.1136,0.0,0.0,1.0],[0.94,0.1136,0.0,0.0,1.0],[1.00,0.1131,-0.001,0.0,1.0],
		[1.06,0.1125,-0.003,0.0,1.0],[1.12,0.1117,-0.0045,0.0,1.0],[1.18,0.1108,-0.006,0.0,1.0],[1.24,0.1106,-0.007,0.0,1.0],[1.27,0.1105,-0.008,0.0,0.8],[1.295,0.1105,-0.008,0.0,0.25],[1.33,0.1105,-0.008,0.0,0.1]])
	# The thick sleeve: a rounded shoulder, a pressed seam, a flared lip.
	_gun_round(kit,"gun_steel",[[1.283,0.1080,-0.006,0.0,0.10],[1.288,0.1130,-0.005,0.0,0.18],[1.303,0.1165,-0.004,0.0,0.22],[1.318,0.1200,-0.002,0.0,0.5],[1.335,0.1228,0.0,0.0,1.0],[1.365,0.1276,0.004,0.0,1.0],[1.39,0.1310,0.006,0.0,1.0],[1.42,0.1332,0.0073,0.0,1.0],
		[1.46,0.1347,0.0073,0.0,0.9],[1.50,0.1357,0.0073,0.0,0.7],[1.525,0.1362,0.0070,0.0,0.50],[1.540,0.1358,0.0066,0.0,0.36],[1.550,0.1350,0.0062,0.0,0.45],[1.562,0.1358,0.0068,0.0,0.9],[1.60,0.1362,0.0073,0.0,1.0],[1.66,0.1346,0.0073,0.0,1.0],[1.72,0.1338,0.0078,0.0,1.0],
		[1.78,0.1335,0.0085,0.0,1.0],[1.82,0.1334,0.0095,0.0,1.0],[1.85,0.1345,0.0108,0.005,1.0],[1.875,0.1372,0.0124,0.012,0.6],[1.895,0.1392,0.0134,0.018,0.85],[1.915,0.1402,0.0137,0.024,1.0],[1.940,0.1402,0.0137,0.026,1.0],[1.953,0.1395,0.0137,0.026,1.0]])
	# The recess behind it is black, a little less so lower down.
	_gun_round(kit,"black",[[1.953,0.1395,0.0137,0.026,1.0],[1.957,0.1378,0.0137,0.026,1.0],[1.940,0.1100,0.0125,0.010,1.0]],func(_s: float, t: float) -> Vector3: return Vector3(0.02+0.40*smoothstep(-35.0,5.0,t)*(1.0-smoothstep(35.0,60.0,t)),0.0,0.0))
	# The neck between the sleeve and the front tube.
	_gun_round(kit,"gun_steel",[[1.935,0.1105,0.0123,0.0,0.5],[1.955,0.1118,0.0120,0.0,0.8],[1.98,0.1124,0.0112,0.002,1.0],[2.02,0.1126,0.0100,0.006,1.0],[2.06,0.1126,0.0085,0.012,1.0],[2.085,0.1122,0.0075,0.015,0.7],[2.100,0.1110,0.0070,0.017,0.3]])
	_gun_round(kit,"black",[[2.100,0.1110,0.0070,0.017,1.0],[2.109,0.1092,0.0070,0.017,1.0],[2.112,0.0940,0.0040,0.008,1.0]],func(_s: float, _t: float) -> Vector3: return Vector3(0.12,0.0,0.0))
	var tube := [[2.105,0.0974,0.0045,0.0,0.6],[2.122,0.0988,0.0040,0.0,0.9],[2.138,0.1003,0.0030,0.0,1.0],[2.160,0.1018,0.0020,0.0,1.0]]
	for i in 21: tube.append([2.20+0.06*i,lerpf(0.1026,0.0862,pow(i/20.0,1.6)),lerpf(0.0010,0.0,i/20.0),0.0,1.0])
	tube.append_array([[3.46,0.0842,0.0005,0.0,1.0],[3.51,0.0818,0.0010,0.0,1.0],[3.538,0.0812,0.0015,0.0,0.9],[3.550,0.0804,0.0015,0.0,0.5]])
	_gun_round(kit,"gun_steel",tube)
	_gun_round(kit,"black",[[3.550,0.0804,0.0015,0.0,1.0],[3.554,0.0520,0.0015,0.0,1.0]],func(_s: float, _t: float) -> Vector3: return Vector3(0.10,0.0,0.0))
	var steel := kit.on("gun_steel")
	steel.shade = func(p: Vector3, n: Vector3) -> float: return lerpf(0.05,0.22,smoothstep(-0.4,0.6,n.dot(GUN_VIEW*Vector3(-0.80,0.55,0.25))))*smoothstep(-3.54,-3.62,p.z)
	steel.lathe([Vector2(0.0786,3.545),Vector2(0.0775,3.590),Vector2(0.0758,3.630),Vector2(0.0732,3.654),Vector2(0.0708,3.672),Vector2(0.0694,3.697)],open,48,0.0)
	steel.shade = Callable()
	# The fire finds the edges of the recess. On the neck it is one short bright stroke that dies
	# away downward, with a black line beside it; on the sleeve a pale hair overhead, then a dull
	# brown one. The pressed seam barely shows, and the neck ends in another pale hair.
	_gun_stroke(kit,"black",[1.943,0.1130,0.0125,0.0],[-120,0.030,0.0,-90,0.032,0.0,-60,0.0345,0.0,-34,0.0380,0.04,-20,0.0365,0.08,-8,0.0320,0.12,4,0.0255,0.18,14,0.0190,0.25,24,0.0115,0.3,34,0.004,0.35,42,0.001,0.4])
	_gun_stroke(kit,"gun_gilt",[1.973,0.1137,0.0125,0.015],[-114,0.001,0.20,-100,0.0050,0.36,-90,0.0055,0.46,-80,0.0060,0.74,-70,0.0066,1.0,-62,0.0066,0.70,-50,0.0068,0.45,-40,0.0068,0.36,-30,0.0064,0.29,-20,0.0058,0.19,-10,0.0050,0.13,4,0.0036,0.07,16,0.001,0.03])
	_gun_stroke(kit,"gun_cream",[1.9585,0.1396,0.0137,0.026],[-150,0.001,0.12,-128,0.0036,0.28,-115,0.0040,0.31,-105,0.0043,0.36,-95,0.0045,0.50,-85,0.0045,0.58,-75,0.0045,0.62,-65,0.0045,0.58,-55,0.0042,0.44,-46,0.0036,0.26,-36,0.001,0.12],true)
	_gun_stroke(kit,"gun_gilt",[1.9585,0.1396,0.0137,0.026],[-46,0.001,0.24,-35,0.0034,0.27,-25,0.0034,0.24,-15,0.0030,0.15,-5,0.0028,0.12,5,0.0030,0.14,15,0.0034,0.17,25,0.0038,0.22,33,0.0034,0.16,44,0.0026,0.07,56,0.001,0.03],true)
	_gun_stroke(kit,"gun_gilt",[1.549,0.1364,0.0062,0.004],[-28,0.001,0.06,-16,0.0045,0.11,0,0.0040,0.07,10,0.0045,0.09,20,0.0052,0.13,31,0.0045,0.08,46,0.0030,0.04,56,0.001,0.02])
	_gun_stroke(kit,"gun_cream",[2.1015,0.1108,0.0070,0.017],[-140,0.001,0.20,-125,0.0036,0.52,-112,0.0044,0.56,-100,0.0044,0.48,-88,0.0042,0.43,-76,0.0038,0.39,-66,0.0032,0.30,-58,0.0020,0.16,-48,0.0008,0.05],true)
	_gun_stroke(kit,"gun_cream",[2.086,0.1130,0.0076,0.014],[-4,0.001,0.25,0,0.0055,0.40,4,0.002,0.25])
	# The bare lip of the muzzle shines a cold blue.
	kit.on("ring").lathe([Vector2(0.0694,3.697),Vector2(0.0680,3.703),Vector2(0.0652,3.707),Vector2(0.0614,3.708),Vector2(0.0576,3.705),Vector2(0.0549,3.698),Vector2(0.0537,3.686)],open,48,0.0)
	# Reference sight on its clamp at the top, the small cup beside it and the clamp screw.
	var clamp := kit.point(1000,597,-3.60)
	kit.cut("case",clamp,[979.9,599.8,980.5,597.0,991.9,589.8,994.9,589.6,999.9,586.1,1001.4,586.8,1003.4,592.6,1000.4,596.6,997,600.6,990.5,603.4,984.2,605.4,987.4,602.2,986.1,599.9,983.1,599.3,981.1,601.3],0.045,0.018,0.0)
	kit.cut("ring",clamp,[980.5,596.9,991.9,589.7,994.9,589.5,999.9,586.0,1001.4,586.8,1000.8,588.2,995.2,591.4,992.2,591.6,981.2,598.6],0.0,0.021,0.0,0.75)
	kit.cut("cup",clamp,[1016.8,591.4,1019.3,587.6,1022.1,586.7,1024.6,588.0,1028.9,596.3,1033,601.3,1032.1,603.2,1029.8,602.7,1027.4,598.3,1023.8,594.2,1020.1,592.8],0.030,0.008,0.0,0.75)
	kit.cut("lid",clamp,[1016.8,591.4,1019.3,587.6,1022.1,586.7,1024.6,588.0,1024.4,589.3,1022,588.0,1019.9,588.8,1017.8,591.8],0.0,0.011,0.0,0.42)
	kit.cut("black",clamp,[1027.6,598.0,1029.6,597.6,1033.2,601.4,1032.2,603.6,1029.6,603.0],0.030,0.010,0.002)
	_turret_flecks(kit,"gun_gilt",kit.view.z,kit.view.z.dot(clamp)+0.125,[[996.0,601.7,1.2,2.1]],0.74)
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
