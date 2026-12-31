extends Node3D
## Original authored procedural M1A1 presentation model, built to published M1A1 proportions
## (7.9 m hull, 3.66 m over skirts, 2.44 m to the turret roof). Never participates in simulation.
## Geometry is batched per frame and material, so a vehicle costs a few draw calls.

var turret_root: Node3D
var barrel: Node3D
var paint: ShaderMaterial
var turret_paint: ShaderMaterial
var bustle_paint: ShaderMaterial
var fender_paint: ShaderMaterial
var dark: ShaderMaterial
var metal: StandardMaterial3D
var crew: Node3D
var _skin_face_mesh: ArrayMesh
# Only the title's hero gets sub-centimetre edge machining and extra hardware.
# Range targets retain their cheaper geometry batches.
var cover_detail := false
var recoil := 0.0
var authored_cover_batches := 0
const COVER_BLENDER_ASSET := "res://assets/cover_blender_v1.json"
var _batches: Dictionary = {}
var _sleeve_rows: Dictionary = {}
var _tailor_panels: Array = []
var _collar_pattern: Dictionary = {}
var running_rig: Skeleton3D
var crew_rig: Skeleton3D
var _portrait_skin: Skin
var _running_bone := 0
var _anatomy_active := false
var _fitting_head := false
var _loader_portrait: Transform3D
var _commander_portrait: Transform3D
var _gloves: ShaderMaterial
var _uniforms: Array[ShaderMaterial] = []
const PORTRAITS := "res://assets/crew_portraits_v1.json"
const PORTRAIT_SHA := "6cf4f537b10eba16c9e26571f88c2c5b379888d7a5a5a8e05966e1979e2e63b4"
var sculpted_crew_surfaces := 0
var baked_crew_surfaces := 0
var tailored_crew_surfaces := 0
var _eyes: Array[ShaderMaterial] = []
const TitleCrew := preload("res://scripts/title_crew.gd")
var _title_crew: TitleCrew
var _running_parts: Array[Dictionary] = []
var _shoe_path: Array = []
var _shoe_stations: Array[float] = []
var _shoe_length := 0.0
var _shoe_rebind: Dictionary = {}
static var _shared_paint_shader: Shader
static var _shared_cloth_shader: Shader
static var _shared_crew_cloth_shader: Shader
static var _shared_skin_shader: Shader
var _last_hull_transform := Transform3D()
var _last_turret_transform := Transform3D()
var _last_cover_time := NAN
var _last_cover_distance := NAN
var _last_ground := Transform3D.IDENTITY
var _cover_motion_dirty := true
var _transforms_initialized := false
const CREW_HIPS := [Vector3(0.7,0.98,0.48),Vector3(-0.72,0.96,0.56)]
const CREW_NECKS := [Vector3(0.77,1.49,0.39),Vector3(-0.68,1.26,-0.04)]
const WINDOW_CENTRE := Vector3(0.64,1.62,-0.66)
const BRACE := Vector3(-0.071,-0.066,-0.022)
const LOW_SEAT := Vector3(-0.161,0.005,0.004)
static var _cast_turn: Array[Basis] = [Basis.from_euler(Vector3(0.105,0.15,-0.035)),Basis.from_euler(Vector3(0.15,-0.048,-0.09))]
const CAST_RAISE := [Vector3(0.01,0.026,-0.006),Vector3(-0.025,0.059,-0.034)]
const CAST_SCALE := 1.085
const CREW_LEAN := [Vector3(0.033,-0.037,0.02),Vector3(0.082,-0.32,0.034)]
const CREW_HANDS := [[Vector3(0.98,1.34,0.3),Vector3(0.74,1.36,0.02)],
	[Vector3(-0.58,0.858,-0.12),Vector3(-0.96,0.858,-0.13)]]

# Hull roof, and the turret ring plane raised on its bearing above it. From the low box-cover
# camera the roof sits just below the nose line, so only the dark ring gap shows.
const DECK := 1.3
const RING_Y := 1.4
const RING_Z := -0.1
# Where the gun leaves the mantlet, in the turret frame.
const GUN_ROOT := Vector3(0,0.74,-1.67)
# Front plane of the fenders and nose.
const NOSE := -3.86
# Outward splay of the front skirt plates.
const FLARE := 0.3
const STATION := "res://assets/title_station_v1.json"
const STATION_SHA := "14555f480835f2c46d9358a770ed9b06e7b859d10af13bed1073cd73fa54d524"
var _station: Array[Node3D] = []

# Box-cover finish: a single coat of worn olive drab under heavy field dust, grime and
# rain streaks. Weathering lives in the hull (or turret) frame through to_local, so it rides
# with the vehicle instead of swimming across it as the tank moves.
const GRAIN := """
// Fine grit in the anti-slip paint, as on the box. Each axis of the plate picks its own
// scale from the picture, so the grains stay round and even on a plate seen at a slant,
// where one shared scale smeared them into wood grain.
float seed(vec2 p){vec3 q=fract(p.xyx*0.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
float grains(vec2 p){
 vec2 i=floor(p),f=fract(p);
 f*=f*(3.0-2.0*f);
 return mix(mix(seed(i),seed(i+vec2(1,0)),f.x),mix(seed(i+vec2(0,1)),seed(i+vec2(1,1)),f.x),f.y);
}
float speckle(vec2 p){
 vec2 level=-log2(1.5*max(fwidth(p),vec2(0.0002)));
 vec2 low=floor(level),t=smoothstep(0.0,1.0,level-low);
 vec2 a=p*exp2(low)+17.0*low, b=p*exp2(low+1.0)+17.0*(low+1.0);
 float g=mix(mix(grains(a),grains(vec2(b.x,a.y)),t.x),mix(grains(vec2(a.x,b.y)),grains(b),t.x),t.y);
 // Blending evens the grains out. Restore the contrast, so no band shows between scales.
 vec2 k=t*t+(1.0-t)*(1.0-t);
 return (g-0.5)/sqrt(k.x*k.y);
}
"""

const PAINT_SHADER := """shader_type spatial;
uniform sampler2D relief_tile : filter_linear_mipmap_anisotropic, repeat_enable;
uniform mat4 to_local;
// Dedicated batches already carry rigid, frame-local vertices.
uniform bool rigid_local = false;
uniform bool trim = false;
uniform bool blued = false;
uniform bool smoked_enamel = false;
uniform bool rail_steel = false;
uniform bool outer_skirt = false;
uniform bool charcoal = false;
uniform bool apron = false;
uniform bool lower_plate = false;
uniform bool has_finish = false;
#include "res://scripts/cover_finish.gdshaderinc"
uniform bool side_plate = false;
uniform float height_offset = 0.0;
uniform vec3 base_color : source_color = vec3(0.30,0.29,0.21);
uniform vec3 grime : source_color = vec3(0.10,0.09,0.07);
uniform vec3 dust : source_color = vec3(0.41,0.37,0.30);
uniform vec3 mud : source_color = vec3(0.17,0.13,0.1);
uniform float dust_reach = 1.4;
uniform float dust_amount = 1.0;
varying vec3 local_place;
varying vec3 paint_normal;
varying mat3 local_view;
// Bare light on steel: the sky's glow without its colour.
vec3 neutral(vec3 c){return dot(c,vec3(0.40,0.45,0.15))*vec3(1.12,0.98,0.82);}
float hash(vec2 p){vec3 p3=fract(vec3(p.xyx)*0.1031);p3+=dot(p3,p3.yzx+33.33);return fract((p3.x+p3.y)*p3.z);}
float noise(vec2 p){vec2 i=floor(p);vec2 f=fract(p);vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);return mix(mix(hash(i),hash(i+vec2(1,0)),u.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),u.x),u.y);}
// The same cloud, with its finer octaves faded by how squarely the plate is seen.
float cloud(vec2 p,float fine){mat2 r=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));return noise(p)*0.56+mix(0.22,noise(r*p*2.05+7.3)*0.29+noise(r*p*4.25-3.1)*0.15,fine);}
float fbm(vec2 p){mat2 r=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));return noise(p)*0.56+noise(r*p*2.05+7.3)*0.29+noise(r*p*4.25-3.1)*0.15;}
""" + GRAIN + """

// Mud thrown up by the tracks. Each cell of a grid holds at most one drop, its size drawn so that most are small. A drop
// lands round, or runs out into a tail along its flight. x: how much of this point it covers, y: light on its raised
// edge, z: how wet it still is, 0 to 1.
vec3 splat(vec2 p,float share,vec2 flight,float px){
 vec2 cell=floor(p);
 float a=hash(cell+3.7);
 if(a>=share) return vec3(0.0);
 vec3 h=vec3(hash(cell+17.3),hash(cell+41.9),hash(cell+71.1));
 float size=0.050+0.19*h.x*h.x*h.x*h.x;
 vec2 d=p-cell-0.5-(h.yz-0.5)*(0.96-3.0*size);
 float turn=(fract(h.x*7.31+h.y)-0.5)*1.7;
 vec2 way=vec2(flight.x*cos(turn)-flight.y*sin(turn),flight.x*sin(turn)+flight.y*cos(turn));
 vec2 q=vec2(dot(d,way),dot(d,vec2(-way.y,way.x)))/size;
 float long_=h.z*h.z;
 float tail=max(q.x,0.0);
 float r=length(vec2(q.x*(q.x>0.0 ? mix(0.95,0.48,long_) : 1.05),q.y*(1.0+0.6*long_*tail)));
 float turned=atan(q.y,q.x);
 r+=0.13*sin(3.0*turned+6.3*h.x)+0.10*sin(5.0*turned+6.3*h.y)+0.5*(noise(q*1.9+37.0*h.yz)-0.5);
 float aa=clamp(0.8*px/size,0.05,1.6);
 float cover=(1.0-smoothstep(1.0-aa,1.0+aa,r))*clamp(1.4*size/px,0.0,1.0);
 float lift=clamp((-0.35*d.x+0.94*d.y)/size,-1.0,1.0)*smoothstep(0.20,0.95,r);
 return vec3(cover,lift,fract(h.y*13.7+h.z));
}

// The mudguards' own flecks for any other plate. x: how much of this point they cover, y: how red.
vec2 flecks(vec2 at,float wash,float grit,float more){
 vec2 skew=mat2(vec2(0.82,0.572),vec2(-0.572,0.82))*at;
 float crust=fbm(skew*vec2(28.0,39.0)+vec2(wash)*1.41);
 float spot=noise(skew*vec2(66.0,83.0)+vec2(crust,wash)*2.051);
 float iron=smoothstep(0.605,0.745,0.52*crust+0.376*spot+0.104*grit+more);
 float oxide=smoothstep(0.640,0.735,spot+more)*smoothstep(0.36,0.58,crust+more);
 return vec2(clamp(0.82*iron+0.56*oxide,0.0,1.0),max(iron,oxide));
}
void vertex(){
 local_view=rigid_local ? mat3(MODELVIEW_MATRIX) : mat3(VIEW_MATRIX)*transpose(mat3(to_local));
 local_place=rigid_local ? VERTEX : (to_local*(MODEL_MATRIX*vec4(VERTEX,1.0))).xyz;
 paint_normal=rigid_local ? NORMAL : normalize((to_local*(MODEL_MATRIX*vec4(NORMAL,0.0))).xyz);
}
void fragment(){
 // MSAA can shade just outside a thin triangle. Extrapolated normals
 // longer than one turn the powered highlights into white pinpricks.
 // Keep the authored interpolation everywhere inside the unit sphere.
 vec3 ln=paint_normal;
 if(has_finish) ln*=inversesqrt(max(1.0,dot(ln,ln)));
 vec3 lp=local_place;
 float spread=length(fwidth(ln));
 // The two swept faces at the front of the turret. The far one is one flat plate, right out to its end.
 bool swept=side_plate && lp.z < (has_finish && lp.x<0.0 ? -0.75 : -1.206) && abs(ln.z)>0.42 && ln.y>0.075 && abs(lp.x)>0.32;
 bool far_cheek=has_finish && swept && lp.x<0.0;
 float upturned=smoothstep(0.075,0.17,ln.y);
 if(far_cheek){
  // On the title it is seen at a slant. Draw it as another piece of the near cheek, laid out the way
  // the picture shows it, so that its mud and grain look the same there instead of like bark.
  vec2 sheet=vec2(-0.365*lp.x-0.218*lp.y,0.891*lp.y)+vec2(0.70,0.060);
  lp=vec3(sheet.x+26.50,sheet.y,0.1774*sheet.x+0.2143*sheet.y-2.46);
  ln=vec3(0.171,0.206,-0.963);
 }
 vec3 colour=base_color;
 // Sun-faded and touched-up panels mottled with grime, projected onto each face's own
 // plane, then fine rolled-armour steel micro-pitting on every face orientation.
 vec3 w=abs(ln);
 float wsum=max(w.x+w.y+w.z,0.001);
 float mott=(fbm(lp.zy*1.8+3.0)*w.x+fbm(lp.xy*1.8+7.0)*w.z+fbm(lp.xz*1.8)*w.y)/wsum;
 colour*=0.60+0.76*mott;
 float grit=(noise(lp.zy*55.0)*w.x+noise(lp.xy*55.0+3.0)*w.z+noise(lp.xz*55.0)*w.y)/wsum;
 colour*=0.94+0.12*grit;
 // Spattered mud flecks, dried dust specks, and chipped steel edge-wear glints.
 float fleck=(noise(lp.zy*90.0)*w.x+noise(lp.xy*90.0+7.0)*w.z+noise(lp.xz*90.0+1.0)*w.y)/wsum;
 float speck=(noise(lp.zy*70.0+3.0)*w.x+noise(lp.xy*70.0+9.0)*w.z+noise(lp.xz*70.0+5.0)*w.y)/wsum;
 // A glancing view smears fine grain into streaks. Let it settle to its mean there.
 float quiet=1.0;
 float glance=1.0;
 if(has_finish){
  quiet=smoothstep(0.08,0.60,dot(normalize(local_view*ln),VIEW));
  grit=mix(0.5,grit,quiet);
  fleck=mix(0.5,fleck,quiet);
  speck=mix(0.5,speck,quiet);
  mott=mix((noise(lp.zy*1.8+3.0)*w.x+noise(lp.xy*1.8+7.0)*w.z+noise(lp.xz*1.8)*w.y)/wsum,mott,quiet);
  // Almost edge-on, even a broad cloud is squeezed into planks. Leave those plates plain.
  glance=smoothstep(0.05,0.22,dot(normalize(local_view*ln),VIEW));
  mott=mix(0.5,mott,glance);
 }
 float pixel=length(fwidth(lp));
 // A small radius can turn through most of a highlight in one pixel.
 // Measure the geometric normal before any paint or grain perturbation.
 float unresolved=has_finish ? smoothstep(0.035,0.23,spread) : 0.0;
 float resolve=1.0-smoothstep(0.004,0.018,pixel);
 float wet_splat=smoothstep(0.85,0.98,fleck)*resolve;
 colour=mix(colour,mud*0.58,wet_splat*0.52);
 colour=mix(colour,dust*1.28,smoothstep(0.89,0.99,speck)*0.30*resolve);
 // A plate lying edge-on to a projection smears it into wood grain. Lean the
 // projections over on the title, so every plate gets even, cast pitting.
 float lean=has_finish ? 1.0 : 0.0;
 vec2 side_grain=lp.zy+lean*vec2(0.67,0.59)*lp.x;
 vec2 face_grain=lp.xy+lean*vec2(-0.61,0.73)*lp.z;
 vec2 deck_grain=lp.xz+lean*vec2(0.71,-0.53)*lp.y;
 colour*=0.95+0.05*noise(face_grain*26.0)+0.05*noise(side_grain*26.0+5.0)-0.05*noise(deck_grain*26.0);
 // Oily grime and rain streaks running down the flanks.
 float streak=smoothstep(0.54,0.94,noise(vec2(lp.x*6.0+lp.z*4.5,lp.y*0.7)));
 colour=mix(colour,grime,streak*0.17*(1.0-abs(ln.y)));
 colour=mix(colour,grime,smoothstep(0.62,0.8,fbm(lp.xz*3.1-lp.y*1.4))*0.28);
 // Faces turned to the ground pick up subtle churned-earth bounce while keeping deep shadow.
 colour*=mix(0.76,1.0,smoothstep(-0.6,0.2,ln.y));
 // Road dust kicked up from the tracks: caked low on the hull, settled on upward faces.
 float height=lp.y+height_offset;
 float caked=(1.0-smoothstep(0.0,dust_reach,height))*(0.46+0.46*fbm(lp.xz*2.4+lp.y*3.0));
 float settled=smoothstep(0.55,0.95,ln.y)*0.26*fbm(lp.xz*1.3);
 float film=0.14*fbm(lp.xz*3.4-lp.y*2.0)+0.10*smoothstep(0.4,0.9,fbm(lp.xz*0.6));
 // Wet mud cakes the lowest plates; dry dust settles on top faces and films the rest.
 colour=mix(colour,mud,clamp(caked*dust_amount,0.0,0.84));
 colour=mix(colour,dust,clamp((settled+film)*dust_amount,0.0,0.58));
 // Subtle worn-gunmetal edge burnish where bevel normals break across panel seams.
 float worn_steel=smoothstep(0.68,0.92,mott)*(1.0-clamp(caked*1.4,0.0,1.0))*smoothstep(0.2,0.8,1.0-abs(ln.y));
 colour=mix(colour,colour*vec3(1.18,1.16,1.12)+vec3(0.035),worn_steel*0.32);
 // Rain cuts through settled dust in long, interrupted vertical runs. Sample
 // the side and front in the same units so the wear holds up across the folds.
 float along=mix(lp.x,lp.z,smoothstep(0.42,0.85,w.x));
 // Keep to one side of each fold: sweeping across it would crowd the grain into stripes.
 if(has_finish) along=w.x>0.62 ? lp.z : lp.x;
 vec2 panel=vec2(along,lp.y);
 float runs=noise(panel*vec2(58.0,5.8)+mott*0.7);
 float drip=has_finish ? mix(0.5,runs,0.25) : runs;
 float wash=fbm(panel*vec2(16.0,6.5)+grit*0.25);
 vec3 axis=w*w*w*w;
 axis/=max(dot(axis,vec3(1.0)),0.001);
 if(has_finish) {
  // Weather each plate in its own plane, so a slope is not streaked down its fall.
  vec2 soft=vec2(grit*0.25);
  wash=0.0;
  if(axis.x>0.01) wash+=axis.x*cloud(lp.zy*vec2(4.0,8.0)+soft,quiet);
  if(axis.z>0.01) wash+=axis.z*cloud(lp.xy*vec2(11.0,8.0)+soft,quiet);
  if(axis.y>0.01) wash+=axis.y*cloud(lp.xz*9.0+soft,quiet);
  wash=mix(0.5,wash,glance);
 }
 float stain=smoothstep(0.51,0.82,wash*0.65+drip*0.35)*(1.0-w.y);
 colour*=1.015-0.155*stain;
 // A soft roll of light along the long curved surfaces, rather than bands
 // across their circumference.
 if(rigid_local && !lower_plate) {
  colour=mix(colour,base_color,0.46);
  if(!trim) colour*=0.84+0.34*noise(vec2(lp.z*2.6,lp.y*21.0+lp.x*8.0));
 }
 float edge=0.0;
 float occlusion=0.0;
 if(side_plate && w.x>0.94 && abs(lp.x)>1.67) {
  // Follow the outline of the original casting, including the diagonal return.
  float top=0.75+0.013*(lp.z+2.36)-lp.y;
  float foot=lp.y-max(0.15-0.012*(lp.z+1.92),0.15-0.458*(lp.z+1.92));
  float end=lp.x>0.0 ? lp.z+2.077-0.135*(lp.y-0.182) : lp.z+1.43-0.30*(lp.y-0.11);
  float border=min(min(foot,top),min(end,0.3-lp.z-(lp.y-0.3)*0.667));
  edge=1.0-smoothstep(0.002,0.021,abs(border));
  float lip=1.0-smoothstep(0.0,0.010,abs(end));
  NORMAL=normalize(NORMAL-local_view[2]*0.62*lip);
  // Stippled, slightly raised weld just inside the exposed ends.
  float join_line=abs(min(end,foot)-0.031-0.003*(grit-0.5));
  float seam=1.0-smoothstep(0.002,0.006+pixel*0.3,join_line);
  colour*=1.0-seam*(0.16+0.23*runs)*resolve;
  colour*=0.91+0.14*smoothstep(-1.30,-0.18,lp.z);
  vec2 bolt=vec2(abs(lp.z+0.66)-0.52,abs(lp.y-0.47)-0.19);
  float runoff=length(vec2(bolt.x*4.5,bolt.y));
  occlusion=0.48*(1.0-smoothstep(0.018,0.051,length(bolt)))
            +0.24*(1.0-smoothstep(0.03,0.17,runoff))*runs
            +0.36*(1.0-smoothstep(0.0,0.060,top));
  colour=mix(colour,dust*1.13,(1.0-smoothstep(0.0,0.16,foot))*wash*0.32);
 }
 if(swept) {
  vec3 at=local_place;
  float throat=at.x>0.0 ? 0.401+0.272*(at.y-0.124) : 0.32;
  float top=at.x>0.0 ? 0.706+at.x*0.01 : 0.75;
  float foot=at.x>0.0 ? 0.109+at.x*0.038 : 0.096;
  float width=min(1.70+0.435*(top-at.y)-abs(at.x),abs(at.x)-throat);
  float depth=min(top-at.y,at.y-foot);
  float bevel=1.0-smoothstep(0.0,0.018,width);
  float roll=1.0-smoothstep(0.0,0.019,depth);
  NORMAL=normalize(NORMAL+local_view[0]*(sign(at.x)*sign(abs(at.x)-1.125)*bevel*0.83)
                         +local_view[1]*(sign(at.y-0.56)*roll*0.74));
  edge=0.7*max(roll,bevel);
  occlusion=0.34*(1.0-smoothstep(0.0,0.24,abs(at.x)-throat));
 }
 if(lower_plate) {
  // A broken tide mark, damp at its base, with splash fans beside either track.
  float shoulder=smoothstep(0.45,1.08,abs(lp.x));
  float dirt=fbm(panel*9.0+vec2(0.0,lp.x*lp.x*3.0));
  float level=lp.y-0.46-0.24*shoulder-0.45*dirt-0.11*(grit-0.5);
  float crust=1.0-smoothstep(-0.08,0.09,level);
  float spray=smoothstep(0.65,0.84,0.47*speck+0.33*dirt+0.2*wash);
  colour=mix(colour,dust*(0.48+0.64*grit),0.55*spray+0.34*crust);
  colour=mix(colour,mud*(0.42+0.9*grit),0.79*(1.0-smoothstep(-0.18,-0.025,level)));
  float border=min(1.10-abs(lp.x),abs(lp.y-0.62));
  edge=(1.0-smoothstep(0.002,0.017,border))*0.67;
  occlusion=0.54*smoothstep(1.02,1.20,lp.y)+0.42*smoothstep(0.96,1.1,abs(lp.x));
  wet_splat=max(wet_splat,crust*smoothstep(0.45,0.79,grit)*0.64);
 }
 float scuff=edge*smoothstep(0.31,0.81,grit*0.68+wash*0.32);
 colour=mix(colour,vec3(0.49,0.48,0.42),scuff*0.68);
 // Three projections keep runoff vertical across seams and hold the
 // same physical scale over foreshortened and horizontal surfaces.
 // The sight housing, hatch ring and lid standing on the turret roof.
 bool roof_box=has_finish && side_plate && lp.y>0.79;
 float exposure=1.0;
 float chip=0.0; // worn through to metal
 float tooth=0.0;
 float mudded=0.0; // how much of its own colour the dirt keeps on the dark steel
 if(has_finish){
  vec3 q=lp*vec3(0.31,-0.62,0.31)+vec3(0.41,0.94,0.67);
  vec3 coat=finish_sample(q.zy,0.0)*axis.x+finish_sample(q.xy,0.0)*axis.z+
            finish_sample(q.xz*vec2(1.0,2.0),0.0)*axis.y;
  coat=mix(vec3(0.103,0.087,0.024),coat,glance*(0.25+0.75*quiet)*(apron ? 1.0 : (swept ? 0.75 : 0.5)));
  // The roof fittings keep whole paint.
  if(roof_box) coat=mix(coat,vec3(0.103,0.089,0.034),0.7);
  float crust=1.0-smoothstep(0.36,0.99,height+0.57*(mott-0.5)+0.18*(speck-0.5)*resolve);
  vec3 clay=finish_sample(panel*vec2(0.5,-1.0)+vec2(0.42,0.27),0.5);
  vec3 patina=mix(coat*vec3(0.88,0.865,0.87),clay*0.80,crust*0.88);
  // Fine cast texture follows the metal, including the return under
  // the prow. Fade to the coarser patina where the surface recedes.
  vec3 fine_uv=lp*1.25;
  float pits=dot(axis,vec3(texture(relief_tile,fine_uv.zy).r,
      texture(relief_tile,fine_uv.xz).r,texture(relief_tile,fine_uv.xy).r));
  float prow=smoothstep(1.32,1.94,-lp.z)*(1.0-smoothstep(0.28,0.69,abs(lp.x)));
  // Resolve relief on broad faces only. A tight curve can turn through
  // several normals inside one pixel, amplifying the fine height slope.
  float flatness=1.0-smoothstep(0.022,0.14,spread);
  tooth=(pits-0.5)*(0.55+0.91*prow+(swept ? 0.56 : 0.0))*(1.0-0.62*crust);
  tooth*=flatness*(1.0-smoothstep(0.012,0.035,pixel))*(charcoal ? 1.0 : (swept ? 0.7 : 0.4));
  float pigment=smoothstep(0.035,0.26,base_color.g);
  // Softer colour breaks beneath the rain streaks on the long panels.
  float faded=smoothstep(0.34,0.64,mott*0.49+wash*0.22+noise(lp.xz*1.84+lp.y*0.84)*0.29);
  patina*=mix(vec3(0.72,0.70,0.76),vec3(1.14,1.08,1.0),faded);
  float value=trim ? (0.11+0.39*pigment) : (0.33+0.66*pigment);
  colour=mix(colour,patina*value,0.79);
  colour*=0.88+0.24*mott-0.29*stain;
  // Darken sheltered seams while keeping worn ridges warm.
  float shelter=1.0-COLOR.r;
  exposure=1.0-0.64*shelter;
  colour*=mix(vec3(1.0),vec3(0.64,0.72,0.77),shelter*stain);
  colour+=vec3(0.063,0.047,0.026)*max(ln.y,0.0)*smoothstep(0.42,0.8,wash)*grit;
  chip=max(scuff,smoothstep(0.49,0.69,coat.r)*(1.0-crust));
  // Pressed sheet and fittings dent; they do not flake like the cast armour.
  if(roof_box || apron) chip*=0.2;
  colour=mix(colour,vec3(0.55,0.47,0.37),chip*(trim ? 0.3 : 0.61));
  wet_splat=max(wet_splat,crust*smoothstep(0.22,0.50,clay.r));
  if(!(side_plate || smoked_enamel || trim || rail_steel || outer_skirt)) mudded=max(0.85*crust,0.5*wet_splat);
 }
 AO=clamp(exposure*(1.0-occlusion),0.24,1.0);
 AO_LIGHT_AFFECT=0.12;
 ALBEDO=colour*(1.0-occlusion)*mix(1.0,exposure,0.79);
 // Machined gun steel is smooth and small fittings nearly so; only armour is rough cast.
 float coarse_cast=blued ? 0.22 : (trim ? 0.5 : (roof_box ? 0.4 : (apron ? 0.32 : 1.0)));
 coarse_cast*=quiet*(!has_finish || charcoal ? 1.0 : (swept ? 0.7 : 0.4)); // the barrel keeps all its cast grain
 if(has_finish){
  float score=dot(colour,vec3(0.45,0.45,0.1));
  vec2 ridge=vec2(dFdx(score),dFdy(score));
  vec3 dx=dFdx(VERTEX), dy=dFdy(VERTEX);
  vec3 tx=cross(dy,NORMAL), ty=cross(NORMAL,dx);
  float area=dot(dx,tx);
  vec3 slope=sign(area)*(ridge.x*tx+ridge.y*ty)/max(abs(area),0.000001);
  vec2 pit=vec2(dFdx(tooth),dFdy(tooth));
  vec3 relief=sign(area)*(pit.x*tx+pit.y*ty)/max(abs(area),0.000001);
  NORMAL=normalize(NORMAL-clamp(slope*0.006+relief*0.0037,vec3(-0.24),vec3(0.24))*resolve*(1.0-unresolved)*coarse_cast);
 }
 // Fine sand-cast steel and rolled armour, with broad satin reflections across the plates.
 vec3 bump=vec3(noise(side_grain*125.0)-0.5,noise(deck_grain*125.0+2.0)-0.5,noise(face_grain*125.0+4.0)-0.5);
 NORMAL=normalize(NORMAL+local_view*bump*(0.067*resolve*(1.0-unresolved)*coarse_cast));
 float ndotv=clamp(dot(NORMAL,VIEW),0.0,1.0);
 float fres=pow(1.0-ndotv,3.2);
 // Restrained fiery-battlefield grazing bounce keeps dark lower glacis & turret cheeks
 // sculpted and readable as heavy painted steel rather than crushing to flat black.
 float fire_side=smoothstep(-0.55,0.65,ln.x+ln.z*0.35);
 vec3 fire_sheen=vec3(0.28,0.105,0.035)*(0.25+0.75*fire_side)*fres*(1.0-0.55*caked);
 vec3 ground_glow=vec3(0.095,0.048,0.022)*(1.0-smoothstep(-0.55,0.25,ln.y))*(0.4+0.6*mott);
 EMISSION=fire_sheen*0.72+ground_glow*0.38;
 if(side_plate) {
  float height_to_rim=abs(lp.y-(0.75+0.013*(lp.z+2.36)));
  float glint=(1.0-smoothstep(0.001,0.013,height_to_rim))*smoothstep(0.60,0.88,w.z);
  EMISSION+=vec3(0.50,0.18,0.045)*glint*(0.5+0.5*wash);
 }
 if(rigid_local && !lower_plate) {
  float crown=pow(max(0.0,dot(ln,normalize(vec3(0.72,0.69,0.0)))),18.0);
  EMISSION+=vec3(0.22,0.25,0.28)*crown*(0.48+0.52*wash);
  EMISSION+=vec3(0.29,0.105,0.044)*fres*smoothstep(0.52,0.98,ln.y);
 }
 METALLIC=clamp(0.12+0.38*worn_steel+0.48*scuff-0.10*caked,0.0,0.70);
 ROUGHNESS=clamp(mix(0.49+0.29*caked+0.19*wash-0.17*worn_steel-0.22*scuff,0.32,wet_splat*0.72),0.24,0.98);
 if(has_finish){
  ROUGHNESS=clamp(0.67+0.21*(wash-0.5)-0.33*chip-0.39*wet_splat,0.24,0.88);
  METALLIC=0.04+0.68*chip;
  float burnish=0.4*resolve*chip*smoothstep(0.26,0.78,speck);
  ROUGHNESS=mix(ROUGHNESS,0.29,burnish);
  EMISSION+=vec3(0.105,0.092,0.078)*burnish;
  EMISSION=EMISSION*exposure+vec3(0.72,0.29,0.07)*(0.25+0.75*mott)*fres*exposure;
  if(roof_box) EMISSION=mix(EMISSION,neutral(EMISSION),0.75);
  if(blued){
   // The cover paints the roof hardware as ink shapes with a fine silver
   // edge. A broad reflected sky band survives reduction to menu scale.
   float rub=clamp(chip+0.34*fres*grit,0.0,1.0);
   // Broaden the painted sky reflection with the same footprint as
   // the specular lobe. Reduce the peak as the band widens.
   float width=1.0+3.0*unresolved;
   float band=pow(max(dot(ln,vec3(0.866,0.46,-0.196)),0.0),12.0/width)*inversesqrt(width);
   float edge_light=smoothstep(0.14,0.74,ln.x-ln.z*0.38)*fres;
   float sky=0.28+0.72*smoothstep(-0.38,0.65,ln.y);
   ALBEDO=mix(ALBEDO*vec3(0.46,0.58,0.84),vec3(0.19,0.18,0.17),rub);
   ROUGHNESS=clamp(0.52+0.14*(wash-0.5)-0.21*rub,0.29,0.63);
   METALLIC=0.49+0.31*rub;
   EMISSION=(vec3(0.032,0.039,0.054)*sky+vec3(0.13,0.15,0.18)*band+
             vec3(0.48,0.252,0.102)*edge_light)*(0.74+0.42*mott)*exposure;
  }else if(!trim){
   // Separate the warm, dusty side planes from the cool front shadow.
   float face=smoothstep(0.33,0.95,-ln.z)*(1.0-w.y);
   float under=1.0-smoothstep(-0.78,0.12,ln.y);
   float shade=lower_plate ? 0.54 : (rigid_local ? 0.46 : 0.33*face);
   ALBEDO*=mix(vec3(0.79,0.78,0.86),vec3(0.42,0.43,0.49),shade+0.41*under);
   EMISSION*=0.77-0.40*under-0.24*shade;
   float flank=smoothstep(0.76,0.96,w.x)*smoothstep(-1.3,-0.38,lp.z);
   ALBEDO*=mix(vec3(1.0),vec3(0.57,0.62,0.68),flank);
   EMISSION*=1.0-0.59*flank;
   if(lower_plate){
    // The projecting brow screens this plane from the orange sky.
    float splash=1.0-smoothstep(0.65,0.93,lp.y-0.18*(wash-0.5));
    ALBEDO*=mix(vec3(0.39,0.40,0.47),vec3(0.63,0.53,0.45),splash);
    float loam=fbm(panel*12.0+0.76*wash);
    float earth=smoothstep(0.517,0.777,loam*0.715+0.125*grit+0.16*drip);
    float outboard=smoothstep(0.57,0.99,abs(lp.x)+0.44*(loam-0.5))*splash;
    ALBEDO*=0.64+0.51*loam;
    EMISSION=EMISSION*0.29+vec3(0.023,0.034,0.051)*(0.61+0.45*loam);
    // Clumps catch a little of the orange reflected sky. Retain the
    // long dark band directly beneath the bright folded strip.
    EMISSION+=vec3(0.218,0.108,0.045)*earth*(0.245+0.224*outboard+splash*0.417);
    // A low broken reflection on the lip beneath the overhang.
    float deck=smoothstep(1.198,1.251,lp.y);
    ALBEDO*=mix(vec3(1.0),vec3(0.084,0.094,0.108),deck);
    EMISSION=mix(EMISSION,vec3(0.052,0.037,0.033)*(0.176+0.58*loam+0.812*wash),deck);
    METALLIC*=1.0-deck;
    mudded=clamp(1.6*earth*(1.0-deck),0.0,1.0);
    ROUGHNESS=max(ROUGHNESS,0.78+0.19*deck);
   }
   if(side_plate && !swept && lp.y<0.79){
    // The continuous weld turns down under the folded cheek. Close
    // the warm reflected band where the overhang blocks the sky.
    float gap=1.0-smoothstep(0.162,0.204,lp.y+0.044*(lp.z+1.9));
    float side=smoothstep(0.54,0.85,ln.x);
    ALBEDO*=mix(vec3(1.0),vec3(0.68,0.665,0.64),side)*(1.0-0.94*gap);
    EMISSION*=1.0-0.93*gap;
    EMISSION+=vec3(0.038,0.035,0.032)*gap;
    // The brighter return between the face and the projecting rack, held down to match the steel beside it.
    float fold=0.7*side*smoothstep(1.43,1.66,lp.x)*(1.0-0.45*smoothstep(-1.35,-0.53,lp.z));
    float scale=fbm(lp.zy*vec2(5.0,14.0)+1.72*mott);
    float scuff_edge=smoothstep(0.45,0.77,scale+0.21*grit);
    EMISSION+=vec3(0.109,0.111,0.099)*fold*(0.49+wash)*(1.0-gap);
    ALBEDO+=vec3(0.051,0.047,0.045)*fold*(0.57+0.84*mott)*(1.0-gap);
    ALBEDO*=1.0-fold*(0.187+0.344*scale);
    EMISSION+=vec3(0.084,0.079,0.065)*fold*scuff_edge*(1.0-gap)*(0.41+0.69*wash);
   }
   if(side_plate && lp.x>0.2 && lp.x<1.035 && lp.z< -1.827){
    // The face ends in a sharp diagonal above a deep, cold undercut.
    float turn=smoothstep(0.004,0.039,lp.z+2.46-0.1774*lp.x-0.2143*lp.y);
    ALBEDO*=1.0-0.82*turn;
    EMISSION=mix(EMISSION,vec3(0.064,0.043,0.049),turn*0.88);
   }
   if(side_plate && lp.x< -0.2) EMISSION=mix(EMISSION,0.8*neutral(EMISSION),0.7*smoothstep(0.80,0.95,ln.y));
   if(side_plate && lp.x< -0.2 && lp.z< -0.94){
    // A narrow, raking highlight on the far plane, above a dark wedge below the fold.
    float reach=smoothstep(0.01,0.19,ln.y);
    float glaze=0.71+0.287*mott+0.179*wash;
    EMISSION+=vec3(0.080,0.073,0.065)*reach*glaze;
    EMISSION+=vec3(0.026,0.022,0.018)*(1.0-reach)*glaze;
   }
   if(swept){
    // A dark lower return, a dusty upper edge and the warm reflected
    // earth on the side facing the viewer, as in the painted cover.
    float crown=smoothstep(0.20,0.74,lp.y);
    ALBEDO*=mix(vec3(0.62,0.45,0.39),vec3(0.841,0.604,0.507),crown);
    float dust_edge=smoothstep(0.693,0.722,lp.y);
    ALBEDO+=vec3(0.168,0.138,0.125)*dust_edge*grit;
    float pock=fbm(lp.xy*14.0+fbm(lp.xy*4.0)*2.0);
    // Dried mud on the cast surface, turned off the vertical.
    vec2 slant=mat2(vec2(0.85,0.52),vec2(-0.52,0.85))*lp.xy;
    slant+=vec2(0.044,0.027)*(vec2(pock,wash)-0.5);
    float clay=fbm(slant*vec2(11.0,38.0)+1.76*pock);
    float broken=noise((slant*vec2(47.0,79.0))+2.34*clay);
    float crumb=smoothstep(0.652,0.793,0.55*broken+0.45*clay);
    ALBEDO*=0.752+0.305*clay+0.127*broken;
    float return_light=far_cheek ? 0.0 : smoothstep(1.314,1.762,lp.x+0.088*clay);
    EMISSION+=vec3(0.099,0.081,0.059)*return_light*(0.52+0.65*clay);
    EMISSION+=vec3(0.072,0.064,0.059)*crumb*resolve;
    EMISSION+=vec3(0.059,0.039,0.015)*(0.57+0.455*pock);
    ALBEDO*=vec3(1.04,1.045,0.932);
    ALBEDO*=0.79+0.30*pock+0.096*grit;
    EMISSION+=vec3(0.124,0.106,0.088)*smoothstep(0.73,0.933,grit)*smoothstep(0.39,0.72,pock)*resolve;
    // Fine, crossing dragged marks are anchored to the sloping
    // sheet. A film of dried clay gathers on the lee side of each.
    float scrape=noise(vec2(slant.y-0.12*slant.x,slant.x)*vec2(18.0,115.0)+0.511*clay);
    float stroke=smoothstep(0.702,0.871,scrape)*(1.0-smoothstep(0.36,0.65,broken));
    float nick=1.0-smoothstep(0.025,0.097,abs(broken-0.67));
    EMISSION+=vec3(0.069,0.064,0.051)*(stroke+nick*0.221)*resolve;
    ALBEDO*=0.94+0.099*scrape;
    EMISSION+=vec3(0.078,0.077,0.079)*dust_edge*clay;
    float skyline=smoothstep(0.684,0.728,lp.y)*smoothstep(0.41,0.61,lp.x);
    EMISSION+=vec3(0.137,0.113,0.106)*skyline*(0.41+0.98*pock);
    // Cooler rubbed metal at the join, above the sharply shaded bend.
    float rub=smoothstep(1.21,1.62,lp.x)*(1.0-smoothstep(1.7,1.961,lp.x));
    ALBEDO+=vec3(0.035,0.04,0.046)*rub*clay;
    EMISSION+=vec3(0.021,0.027,0.031)*rub*grit;
    // Pale, curling cracks where the mud has dried and shrunk.
    vec2 drag=slant*vec2(14.0,18.0)+vec2(mott,clay)*0.77;
    float mark=noise(drag*vec2(3.0,1.0));
    float cross_mark=noise(vec2(drag.x-0.34*drag.y,3.41*drag.y+0.62*drag.x)+drip*0.73);
    float cut=abs(mix(mark,cross_mark,smoothstep(0.41,0.58,pock))-0.561);
    float exposed=smoothstep(0.306,0.723,0.69*grit+0.31*clay);
    float dash=(1.0-smoothstep(0.013,0.102,cut))*resolve*exposed;
    // A little cooler at the folded return, warmer low on the sloping face.
    float return_stain=far_cheek ? 0.0 : smoothstep(1.41,1.714,lp.x+0.249*(pock-0.5));
    float lowlight=smoothstep(0.12,0.176,lp.y)*(1.0-smoothstep(0.281,0.69,lp.y));
    float body=lowlight*(1.0-return_stain)*smoothstep(0.227,0.471,lp.x);
    EMISSION+=vec3(0.106,0.093,0.075)*dash;
    float curls=resolve*max(crumb,max(stroke,smoothstep(0.73,0.933,grit)*smoothstep(0.39,0.72,pock)));
    mudded=max(0.42*smoothstep(0.50,0.64,0.55*pock+0.45*clay),0.95*max(dash,curls));
    EMISSION+=vec3(0.042,0.023,0.009)*body*(0.57+clay);
    EMISSION*=vec3(1.022,0.996,0.982)*(1.0-0.16*return_stain);
    ALBEDO*=vec3(0.925,0.904,0.857)*(1.0-0.149*dash-0.12*return_stain);
   }
  }
 }
 SPECULAR=0.46;
 if(has_finish){
  ROUGHNESS=max(ROUGHNESS,0.69*unresolved);
  SPECULAR*=1.0-0.62*unresolved;
 }
 if(has_finish && lower_plate){
  float under_lip=smoothstep(1.198,1.251,lp.y);
  float line=lp.y+0.017*(grit-0.5)+0.033*(wash-0.5);
  float bottom=1.0-smoothstep(0.647,0.702,line);
  SPECULAR=0.11;
  ALBEDO=ALBEDO*vec3(0.813,0.91,1.06)+vec3(0.028,0.019,0.015);
  EMISSION+=mix(vec3(0.062,0.036,0.025),vec3(0.052,0.046,0.042),under_lip);
  // Broken reflected earth catches the outside corners but fades
  // quickly under the centre of the overhang.
  float outer=smoothstep(0.49,1.085,abs(lp.x)+0.167*(grit-0.5))*(1.0-smoothstep(0.625,0.962,lp.y));
  EMISSION+=vec3(0.118,0.068,0.041)*outer*(0.29+0.735*wash+0.29*grit);
  EMISSION+=vec3(0.039,0.021,0.014)*under_lip*max(ln.y,0.0)*(wash-0.512);
  // Below this crease the reflected light is cut off by the ground.
  ALBEDO*=1.0-0.62*bottom;
  EMISSION=(EMISSION+vec3(0.015,0.013,0.006)*(1.0-under_lip)*grit)*(1.0-0.448*bottom);
 }
 if(has_finish && apron){
  // The bent lip catches a long pale reflection. A second, much
  // narrower highlight glances off the returned metal at the fold.
  float centre=1.0-smoothstep(0.642,0.761,abs(lp.x));
  float top=lp.y-0.014*(wash-0.5)-0.008*(grit-0.5);
  float slope=smoothstep(1.1,1.76,abs(lp.x));
  float rise=top+0.017*slope;
  float roll=smoothstep(1.191,1.321,rise)*(1.0-smoothstep(1.341,1.402,rise));
  float hem=1.0-smoothstep(1.118,1.144,top);
  float strip=smoothstep(1.278,1.327,rise)*(1.0-smoothstep(1.326,1.37,rise));
  float flow=fbm(panel*vec2(11.0,17.0)+0.48*wash);
  float drift=0.027+0.348*grit+0.49*wash+0.348*mott+0.726*flow;
  vec2 skew=mat2(vec2(0.82,0.572),vec2(-0.572,0.82))*panel;
  float crust=fbm(skew*vec2(28.0,39.0)+vec2(wash,wash)*1.41);
  float spot=noise(skew*vec2(66.0,83.0)+vec2(crust,wash)*2.051);
  float iron=smoothstep(0.605,0.745,0.52*crust+0.376*spot+0.104*grit)*resolve;
  float runnel=smoothstep(0.63,0.89,runs)*smoothstep(0.37,0.61,wash);
  float bright=mix(roll*0.523+0.394*strip,0.543+0.27*roll,centre);
  // The shadow of the overhang thins towards the far lamp.
  float sky_wrap=1.0-smoothstep(-0.642,0.314,lp.x+0.096*(wash-0.5));
  float skyline=1.0-smoothstep(1.246,1.316,top-0.029*wash);
  float sky_edge=0.186+0.589*sky_wrap;
  float shade=mix(1.0,mix(sky_edge,1.0,skyline),centre);
  float wrapped=smoothstep(0.065,0.467,-ln.z);
  bright*=wrapped*drift;
  ALBEDO=mix(ALBEDO*vec3(1.05,0.85,0.76),vec3(0.42,0.365,0.341)*drift,0.28*bright);
  EMISSION*=0.68;
  EMISSION+=vec3(0.32,0.304,0.284)*bright;
  EMISSION+=vec3(0.034,0.036,0.042)*smoothstep(0.60,1.13,lp.x)*wrapped;
  EMISSION*=1.0+0.34*(crust-0.55);
  EMISSION+=vec3(0.076,0.106,0.148)*smoothstep(0.32,0.91,lp.x)*roll*wrapped*drift;
  float hood=1.0-smoothstep(0.156,0.23,abs(abs(lp.x)-0.92));
  float paint_light=hood*smoothstep(1.309,1.373,lp.y);
  EMISSION+=vec3(0.299,0.218,0.153)*paint_light*(0.41+0.64*crust+0.33*flow);
  float corner=smoothstep(1.352,1.758,lp.x)*roll;
  EMISSION*=1.0-0.112*corner;
  float face=smoothstep(1.18,1.36,abs(lp.x))*wrapped;
  EMISSION+=vec3(0.024,0.021,0.019)*face*(0.44+crust)*(0.53+hem);
  float lamp_tip=smoothstep(0.63,0.96,-lp.x);
  EMISSION*=1.0-0.51*lamp_tip*paint_light;
  float underside=smoothstep(0.43,0.77,flow)*(1.0-0.796*roll);
  EMISSION+=vec3(0.053,0.029,0.012)*underside*wrapped;
  // Dried rivulets break the long, pale fold at the lamp ends.
  float dirt_line=smoothstep(0.48,0.72,runs)*(1.0-smoothstep(0.28,0.68,crust));
  EMISSION*=1.0-0.183*dirt_line*wrapped;
  EMISSION+=vec3(0.032,0.034,0.043)*centre*wrapped*shade*(0.41+flow);
  EMISSION+=vec3(0.098,0.075,0.053)*smoothstep(0.41,0.78,flow)*hem;
  EMISSION+=vec3(0.129,0.108,0.107)*drift*(0.49+0.71*hem)*wrapped;
  float cove=1.0-smoothstep(0.015,0.068,abs(rise-1.15));
  float lip_tint=1.0-smoothstep(0.0,0.696,abs(lp.x));
  EMISSION+=vec3(0.081,0.049,0.024)*wrapped*flow*(cove+0.57*hem);
  EMISSION*=1.0-0.33*centre*smoothstep(0.038,0.62,-lp.x);
  EMISSION+=vec3(0.102,0.064,0.037)*lip_tint*smoothstep(1.211,1.32,top)*(wash+0.34);
  EMISSION+=vec3(0.04,0.068,0.075)*strip*wrapped*flow;
  float cool=smoothstep(1.081,1.28,lp.x)*roll;
  EMISSION*=mix(vec3(1.0),vec3(0.79,0.783,0.704),cool);
  EMISSION+=vec3(0.064,0.052,0.058)*smoothstep(1.06,1.32,lp.x)*hem*(0.4+wash);
  EMISSION+=vec3(0.062,0.043,0.031)*centre*wrapped*smoothstep(0.1,0.54,lp.x);
  float corner_rust=smoothstep(0.742,0.94,slope)*smoothstep(0.59,0.88,spot);
  EMISSION*=1.0-0.41*corner_rust;
  EMISSION*=1.0-0.205*hem*smoothstep(0.39,0.66,flow);
  // A ragged line of damp earth clings to the bottom hem.
  float lift=lp.x>0.0 ? 0.019*smoothstep(1.13,1.35,lp.x) : 0.0;
  float wet=1.0-smoothstep(0.967,1.012,top-lift+0.063*(flow-0.43)+0.042*(spot-0.46));
  EMISSION=mix(EMISSION,vec3(0.143,0.077,0.061)*(0.37+0.63*crust),wet);
  ALBEDO*=1.0-0.37*wet;
  float oxide=smoothstep(0.640,0.735,spot)*smoothstep(0.36,0.58,crust);
  float dark=clamp(0.66*iron+0.168*runnel+0.176*smoothstep(0.56,0.79,mott)+0.446*oxide,0.0,1.0);
  dark*=1.0-0.246*centre;
  float drag=1.0-smoothstep(0.014,0.068,min(abs(crust-0.486),abs(flow-0.632)));
  float crack=drag*resolve*smoothstep(0.32,0.702,spot)*(0.493+0.51*centre);
  EMISSION+=vec3(0.117,0.106,0.105)*crack*wrapped;
  float patina=1.0-centre*(0.052+0.093*skyline+0.084*(spot-0.56));
  EMISSION*=patina;
  ALBEDO*=shade*patina;
  EMISSION*=shade;
  EMISSION*=mix(vec3(1.0),vec3(0.967,0.919,0.805),hem);
  EMISSION*=vec3(1.0)-vec3(0.347,0.284,0.124)*smoothstep(0.861,1.5,-lp.x)*(1.0-0.59*strip);
  ALBEDO=mix(ALBEDO,vec3(0.168,0.077,0.042),dark);
  mudded=clamp(max(max(1.25*dark,0.9*wet),0.41*corner_rust),0.0,1.0);
  EMISSION=EMISSION*(1.0-0.78*dark)+vec3(0.087,0.023,0.01)*max(iron,oxide);
  ROUGHNESS=clamp(0.67+0.32*dark-0.126*bright,0.4,0.9);
  float folded_edge=1.0-smoothstep(0.004,0.013,abs(top-1.202));
  EMISSION+=vec3(0.159,0.134,0.107)*centre*folded_edge*wrapped*(0.42+0.73*crust+0.33*spot);
  SPECULAR=0.33;
 }
 if(charcoal && has_finish){
  // A near-black silhouette with a narrow, continuous edge of sky.
  float rim=pow(1.0-ndotv,1.53)*smoothstep(-0.08,0.82,ln.y);
  ALBEDO*=vec3(0.29,0.32,0.36);
  EMISSION=vec3(0.099,0.092,0.105)*(0.56+0.39*mott+0.28*ln.y);
  EMISSION+=vec3(0.423,0.364,0.272)*rim*(0.56+0.65*wash);
  // Reflected amber on the turned edge; the recess stays in shadow.
  float band=1.0-smoothstep(0.016,0.062,abs(lp.z+1.851));
  float worn=1.0-smoothstep(0.006,0.028,abs(lp.z+1.797));
  EMISSION*=1.0-0.82*band;
  float arc=1.0-smoothstep(0.007,0.022,abs(lp.z+1.929));
  EMISSION+=vec3(0.266,0.142,0.061)*arc*smoothstep(-0.16,0.531,ln.y)*(0.56+wash);
  EMISSION+=vec3(0.563,0.427,0.277)*worn*smoothstep(-0.19,0.651,ln.y)*(0.51+0.65*wash);
  SPECULAR=0.24;
  ROUGHNESS=0.66;
 }
 if(smoked_enamel && has_finish){
  // Seen at a slant the finest noise draws upright lines, like planks.
  grit=mix(0.5,grit,0.2);
  // Keep the recesses matte even when the backlight grazes the panel.
  float patina=0.44+0.56*mott+0.38*wash+0.18*grit;
  float front=1.0-smoothstep(0.57,0.92,abs(lp.x));
  float shelf=smoothstep(0.49,0.54,lp.y);
  float bounce=front*(0.225+0.26*shelf);
  float bevel_light=smoothstep(0.18,0.42,ln.y);
  float recess=front*(1.0-smoothstep(0.0,0.095,abs(lp.y-0.514)));
  float lip=(1.0-smoothstep(0.13,0.23,lp.y))*smoothstep(1.75,1.88,lp.x)
            *smoothstep(0.012,0.062,lp.y);
  float edge_dust=lip*(0.35+0.65*bevel_light)*(0.64+0.36*drip);
  ALBEDO=((0.32+0.46*bounce)*ALBEDO+vec3(0.033,0.024,0.019))*patina;
  EMISSION=(0.12+0.28*bounce)*EMISSION+vec3(0.052,0.037,0.027)*patina;
  EMISSION+=vec3(0.072,0.071,0.079)*bounce*patina;
  ALBEDO+=vec3(0.087,0.065,0.047)*edge_dust;
  // Grime accumulates in the return under the lid and behind the rails.
  float shadow=1.0-0.38*smoothstep(0.63,0.83,lp.y)*(1.0-front);
  // Water streaks under the three stays, warm dust along the folded rim.
  float rack=smoothstep(1.73,1.80,lp.x);
  // The rear panel catches the sky beyond the second stay.
  float skylight=rack*smoothstep(1.713,1.78,lp.z)*smoothstep(0.12,0.19,lp.y);
  ALBEDO+=vec3(0.18,0.14,0.105)*skylight*patina*(0.70+0.45*wash);
  EMISSION+=vec3(0.11,0.083,0.057)*skylight*patina;
  float rib=min(abs(lp.z-0.331),min(abs(lp.z-1.734),abs(lp.z-2.524)));
  shadow*=1.0-rack*0.38*(1.0-smoothstep(0.02,0.09,rib))*wash;
  float return_light=rack*(1.0-smoothstep(0.11,0.22,lp.y))*smoothstep(-0.04,0.03,lp.y);
  EMISSION+=vec3(0.124,0.094,0.068)*return_light*(0.31+wash);
  EMISSION+=vec3(0.025,0.043,0.067)*rack*(0.65+0.35*grit);
  // Amber bounce tapers away from the dusty rear corner. Leave the
  // forward stay silhouetted against the dark centre of the bin.
  float amber=smoothstep(0.43,1.93,lp.z+0.15*(wash-0.5))*rack;
  float skirt=1.0-smoothstep(0.10,0.20,lp.y);
  // Broken highlights along the exposed fold, screened by the stays.
  float rub_line=1.0-smoothstep(0.0,0.018,abs(lp.y-0.15+0.009*(lp.z-0.39)));
  EMISSION+=vec3(0.105,0.063,0.032)*rack*rub_line*grit;
  EMISSION+=vec3(0.255,0.148,0.085)*amber*(0.19+skirt)*patina;
  ALBEDO+=vec3(0.16,0.087,0.043)*amber*skirt*(0.5+drip);
  shadow*=1.0-0.24*rack*(1.0-smoothstep(0.08,0.77,lp.z));
  // The exposed top catches firelight. Carry only a broken sliver
  // around the rim, with a cool reflected half-tone under the step.
  if(lp.z < -1.70 && abs(lp.x)<0.56){
   float top_light=smoothstep(0.71,0.749,lp.y)*smoothstep(0.12,0.85,ln.y);
   float ridge=1.0-smoothstep(0.001,0.012,abs(lp.y-0.68-0.026*lp.x));
   EMISSION+=vec3(0.098,0.077,0.056)*(top_light+ridge*0.395)*patina*(0.42+grit);
   float step_light=smoothstep(0.451,0.485,lp.y)*(1.0-smoothstep(0.53,0.56,lp.y));
   EMISSION+=vec3(0.071,0.057,0.061)*step_light*patina;
   float plane=smoothstep(0.12,0.35,lp.x);
   float cheek=smoothstep(0.55,0.59,lp.y)*(1.0-smoothstep(0.69,0.74,lp.y));
   shadow*=0.91+0.12*plane-0.188*cheek*plane;
   // Keep the broad lower face quiet against the chipped cheeks.
   float low=1.0-smoothstep(0.39,0.47,lp.y);
   ALBEDO=mix(ALBEDO,vec3(0.028,0.021,0.02),low*0.48);
   EMISSION=mix(EMISSION,vec3(0.057,0.036,0.041),low*0.52);
   float reflected=(1.0-smoothstep(0.053,0.145,lp.y))*smoothstep(0.022,0.048,lp.y);
   EMISSION+=vec3(0.029,0.021,0.019)*reflected*(0.31+wash);
   // Soft contact along the lower edge, following the offset of the step.
   float sill=0.46+0.054*smoothstep(0.147,0.194,lp.x);
   shadow*=1.0-0.33*(1.0-smoothstep(0.0,0.051,abs(lp.y-sill+0.016)));
  }
  // Dabs of dried dirt along the outer fold, spaced to look round from where the title is seen.
  vec2 dab=mat2(vec2(0.79,0.61),vec2(-0.61,0.79))*(lp.zy*vec2(11.0,31.0))+1.3*vec2(wash,mott);
  float flake=fbm(dab+1.9*vec2(fbm(dab*0.7+4.1),fbm(dab*0.7-2.3)));
  float dabs=smoothstep(0.50,0.68,flake)*rack;
  EMISSION+=vec3(0.058,0.042,0.033)*dabs*resolve*(0.52+skirt);
  float flare=skirt*rack*smoothstep(1.73,2.67,lp.z);
  EMISSION+=vec3(0.197,0.109,0.059)*flare*(0.43+0.54*wash);
  // Worn edges of the projecting latch plates below the crew.
  float latch=smoothstep(0.871,0.974,lp.x)*(1.0-smoothstep(1.38,1.476,lp.x))*smoothstep(0.796,0.869,lp.y);
  EMISSION+=vec3(0.136,0.092,0.067)*latch*patina*(0.39+0.85*wash+0.81*bevel_light);
  shadow*=1.0-0.31*recess;
  shadow*=1.0-0.115*front*(1.0-shelf);
  ALBEDO*=shadow;
  EMISSION*=shadow;
  EMISSION+=vec3(0.036,0.031,0.029)*front*(1.0-shelf)*patina;
  float raking=rack*smoothstep(0.11,0.194,lp.y)*(1.0-smoothstep(0.205,0.286,lp.y));
  EMISSION+=vec3(0.102,0.064,0.037)*raking*patina;
  // Drier paint along the folded box edges, above the muted umber of the flat panel.
  float bar=smoothstep(0.369,0.707,lp.z)*rack;
  float lower_rim=exp(-abs(lp.y-0.187-0.015*lp.z)*93.0);
  float rub=smoothstep(0.42,0.74,fbm(dab*2.3+flake)+0.16*(wash-0.5));
  float body=smoothstep(0.222,0.293,lp.y);
  float low_gloss=bar*(1.0-skylight)*body;
  EMISSION+=vec3(0.08,0.06,0.043)*bar*patina*(0.35+0.38*rub+1.28*lower_rim);
  ALBEDO*=1.0-0.409*low_gloss-0.294*skylight;
  EMISSION*=1.0-0.217*low_gloss;
  EMISSION+=vec3(0.058,0.039,0.012)*skylight*(0.88+wash-0.31*drip);
  EMISSION+=vec3(0.023,0.019,0.017)*low_gloss*(0.26+0.83*mott);
  EMISSION+=vec3(0.104,0.083,0.071)*front*(1.0-smoothstep(0.08,0.521,abs(lp.x)))*smoothstep(0.643,0.69,lp.y)*patina;
  // Reflected sky at the join is cooler than the lamp-warmed edge.
  float far_edge=smoothstep(0.318,0.578,-lp.x)*smoothstep(0.068,0.244,lp.y);
  EMISSION+=vec3(0.023,0.022,0.033)*far_edge*(0.73+0.43*wash);
  float rail_shadow=exp(-abs(lp.y-0.268+0.01*lp.z)*21.0);
  EMISSION*=1.0-0.324*rack*rail_shadow;
  float bend=rack*(1.0-smoothstep(-1.48,-0.68,lp.z))*smoothstep(0.07,0.153,lp.y);
  EMISSION+=vec3(0.152,0.109,0.073)*bend*(0.45+0.73*wash);
  ALBEDO+=vec3(0.083,0.064,0.052)*bend*(0.33+grit);
  // Cast shadow of the marked bin on the bevel below it. Let
  // reflected fire wrap around the rear corner beyond the stay.
  float edge_shadow=rack*(1.0-smoothstep(0.165,0.228,lp.y))*(1.0-smoothstep(1.43,1.87,lp.z));
  edge_shadow*=smoothstep(-0.48,0.72,lp.z+0.25*(grit-0.5));
  EMISSION*=1.0-0.72*edge_shadow;
  ALBEDO*=1.0-0.57*edge_shadow;
  float rail=smoothstep(0.57,0.663,lp.x)*smoothstep(0.688,0.735,lp.y)*(1.0-smoothstep(0.745,0.826,lp.y));
  rail*=smoothstep(1.66,1.963,-lp.z)*(1.0-smoothstep(1.22,1.616,lp.x));
  EMISSION+=vec3(0.378,0.298,0.249)*rail*(0.48+grit)*(0.57+bevel_light);
  METALLIC=0.07;
  ROUGHNESS=0.85;
  SPECULAR=0.12;
 }
 // The cheek's dried mud runs on along the turret's side, the bins and the skirts. They are seen at a slant, so
 // it is spaced wider along a plate than down it, and looks the same size there as on the cheek.
 vec3 dried=vec3(1.0);
 bool fitting=lp.y>1.1 && ((lp.z< -3.2 && (abs(lp.x)>1.12 || lp.y>1.33)) || lp.x>2.4); // the small parts of the near front corner, and the lamps' hoods
 if(has_finish && abs(ln.x)>0.3 && ((side_plate && !swept && lp.y<0.79) || (smoked_enamel && lp.x>1.73) || (outer_skirt && !fitting))){
  bool foot=ln.y>0.25; // the plate below the bins slopes outwards
  float fine=1.0-smoothstep(0.004,0.015,0.52*pixel);
  vec2 sheet=vec2(0.52*lp.z,1.2*(lp.y-(foot ? 0.6*lp.x : 0.0)))+vec2(1.7,0.4);
  float pock=fbm(sheet*14.0+fbm(sheet*4.0)*2.0);
  vec2 slant=mat2(vec2(0.85,0.52),vec2(-0.52,0.85))*sheet+vec2(0.044,0.027)*(vec2(pock,wash)-0.5);
  float clay=fbm(slant*vec2(11.0,38.0)+1.76*pock);
  float broken=mix(0.5,noise(slant*vec2(47.0,79.0)+2.34*clay),fine);
  vec2 drag=slant*vec2(14.0,18.0)+vec2(mott,clay)*0.77;
  float cross_mark=noise(vec2(drag.x-0.34*drag.y,3.41*drag.y+0.62*drag.x)+drip*0.73);
  float cut=abs(mix(noise(drag*vec2(3.0,1.0)),cross_mark,smoothstep(0.41,0.58,pock))-0.561);
  float crack=(1.0-smoothstep(0.013,0.102,cut))*smoothstep(0.306,0.723,0.69*grains(sheet*55.0)+0.31*clay);
  float crumb=smoothstep(0.652,0.793,0.55*broken+0.45*clay);
  float cake=foot ? 0.6 : (smoked_enamel ? 0.7 : 1.0);
  mudded=max(0.42*smoothstep(0.50,0.64,0.55*pock+0.45*clay),0.95*fine*max(crack,crumb));
  vec3 soil=outer_skirt ? vec3(1.16,1.13,1.10) : vec3(0.87,0.78,0.77);
  dried=mix(vec3(1.0),soil*(0.5+0.45*clay+0.30*pock+0.25*broken),cake)*(1.0+cake*fine*(0.38*crack+0.16*crumb));
 }
 if(!outer_skirt){
  ALBEDO*=dried;
  EMISSION*=dried;
 }
 // On the box the plate that slopes out below the bins is plain, gritty dark steel, darker towards the rear.
 bool under=has_finish && smoked_enamel && lp.y<0.3 && ln.y< -0.8;
 bool ledge=under || (has_finish && smoked_enamel && lp.y<0.3 && ln.y>0.25 && abs(ln.x)>0.3);
 if(ledge){
  float lit=(0.62+0.62*smoothstep(-1.75,-1.0,dot(lp,vec3(-0.892,-0.062,-0.447))))*(0.88+0.24*mott);
  ALBEDO=vec3(0.052,0.048,0.047)*lit;
  EMISSION=vec3(0.092,0.088,0.086)*lit;
  if(under){ALBEDO*=0.35;EMISSION*=0.35;}
  METALLIC=0.2;
  ROUGHNESS=0.75;
  SPECULAR=0.2;
 }
 // Paint directly on the bin. Let the chipped silhouette soften as the
 // marks recede, with the same runs and shadows as the surrounding enamel.
 if(smoked_enamel && lp.x>1.80 && ln.x>0.97){
  vec2 uv=vec2((lp.z-0.809)*0.36,lp.y-0.622+0.027*(lp.z-0.809));
  float disc=length(uv-vec2(0.098,0.0))-0.039;
  float tile=max(abs(uv.x),abs(uv.y))-0.036;
  float tri=max(-0.037-uv.y,0.447*(uv.y-0.045+2.0*abs(uv.x+0.098)));
  float ink=min(min(disc,tile),tri)+0.003*(grit-0.5);
  float aa=clamp(pixel*0.55,0.002,0.014);
  float stamp=(1.0-smoothstep(-aa,aa,ink))*(1.0-0.22*smoothstep(0.81,0.96,fleck)*resolve);
  ALBEDO=mix(ALBEDO,vec3(0.4,0.231,0.094)*(0.88+0.12*grit),stamp);
  EMISSION+=vec3(0.154,0.073,0.023)*stamp;
  mudded=max(mudded,stamp);
 }
 if(has_finish && rail_steel){
  // Satin edges worn clean on the sky side. The thin interruptions
  // are in metal space so the glints slide with a change of angle.
  float dusted=0.49*wash+0.31*mott+0.2*grit;
  float high=smoothstep(0.1,0.83,ln.y);
  float rub=noise(lp.zy*vec2(21.0,49.0)+1.7*runs);
  float glint=high*smoothstep(0.18,0.8,ln.x+0.34*ln.z)*(0.19+0.81*rub);
  float pit=smoothstep(0.48,0.79,rub)*grit;
  ALBEDO=vec3(0.074,0.054,0.045)*(0.69+0.6*dusted+0.55*high);
  EMISSION=vec3(0.037,0.028,0.021)*(0.55+dusted)+vec3(0.094,0.053,0.021)*high;
  EMISSION+=vec3(0.46,0.392,0.284)*glint+vec3(0.107,0.078,0.046)*pit*resolve;
  ROUGHNESS=0.75-0.33*glint;
  METALLIC=0.25+0.25*high;
  SPECULAR=0.19;
 }
 if(has_finish && outer_skirt){
  // Light grazes the bent top edge, fading into the dust shadow
  // below the hinge. Dried dust lies in even patches across the plate.
  float edge=smoothstep(0.25,0.78,ln.y);
  float stain=fbm(vec2(13.0*lp.z+3.0*lp.y,15.0*lp.y)+wash);
  float graze=smoothstep(-0.574,-0.027,lp.y+0.109*(wash-0.5));
  float outboard=smoothstep(0.05,0.57,lp.z);
  float scratch=smoothstep(0.24,0.88,stain)*(0.66+0.34*grit);
  float dirt=smoothstep(0.5,0.85,drip+0.23*grit);
  EMISSION+=vec3(0.169,0.113,0.076)*(0.37+0.42*outboard+0.25*graze)*scratch;
  EMISSION+=vec3(0.079,0.072,0.064)*(0.66+0.57*edge)*(0.43+0.97*wash)*(0.71+0.29*graze);
  EMISSION+=vec3(0.172,0.131,0.135)*edge*(0.39+0.38*scratch)*graze;
  float cheek=smoothstep(0.032,0.06,lp.x);
  float fold=1.0-smoothstep(0.0,0.081,abs(lp.y+0.026+0.32*abs(lp.z-0.343)));
  float shade=fitting ? 0.0 : step(0.5,lp.y); // the overhang shades the lamps' brackets
  EMISSION+=vec3(0.1,0.076,0.062)*cheek*(0.35+0.63*wash+0.451*fold+0.45*scratch);
  EMISSION*=1.0-0.46*shade-0.21*edge;
  ALBEDO*=1.0-0.42*dirt;
  ROUGHNESS=0.81-0.23*edge;
  ALBEDO*=dried;
  EMISSION*=dried;
 }
 // On the box the whole body is the dark steel of that plate below the bins. The light and shade on each part stay,
 // and so do the shapes and most of the colour of the mud.
 bool steel=has_finish && !ledge;
 if(steel){
  const vec3 grey=vec3(0.30,0.59,0.11);
  float lit=0.95*max(dot(ln,normalize(vec3(0.65,0.48,-0.59))),0.0)+0.22;
  float tone=1.0;
  if(side_plate && lp.y<0.79 && (swept || abs(ln.x)>0.3)) tone=1.6;
  if(lower_plate) tone=mix(1.15,0.7,smoothstep(1.19,1.25,lp.y)); // the deck lies in the turret's shade
  if(charcoal) tone=1.7;
  if(apron) tone=mix(1.0,mix(0.8,1.25,smoothstep(1.10,1.15,lp.y)),smoothstep(0.75,1.10,abs(lp.x)));
  if(outer_skirt) tone=fitting ? 1.35 : mix(1.0,mix(1.45,3.0,smoothstep(0.74,0.92,ln.y)),smoothstep(0.35,0.70,ln.y)*step(lp.y,0.5));
  if(trim && fitting) tone=2.9;
  float body=dot(ALBEDO,grey)*tone;
  float glow=dot(EMISSION,grey)*tone+0.65*lit*body;
  // Its warm tint pales where the light on it is strong.
  vec3 hue=mix(vec3(1.09,0.97,0.93),vec3(1.035,0.985,0.955),smoothstep(0.10,0.40,glow));
  ALBEDO=mix(hue*0.35*body,ALBEDO,mudded);
  EMISSION=mix(hue*glow,EMISSION*(lower_plate ? 1.35 : 1.0),mudded); // the front plate's mud must still show on its lighter steel
  if(!(charcoal || blued || lower_plate)){
   METALLIC=mix(0.2,METALLIC,mudded);
   SPECULAR=mix(0.2,SPECULAR,mudded);
  }
 }

 if(has_finish && !blued && !rail_steel){
  vec2 plate=axis.x>0.5 ? lp.zy : (axis.y>0.5 ? lp.xz : lp.xy);
  float glow=dot(EMISSION,vec3(0.30,0.59,0.11));
  // Thickest low down and in bursts, with cleaner paint between them.
  float turret=side_plate || smoked_enamel || charcoal ? 1.0 : 0.0;
  float burst=smoothstep(0.42,0.66,fbm(plate*2.2+vec2(7.1*turret,3.3)));
  float thrown=turret>0.5 ? mix(1.0,0.75,smoothstep(0.10,0.72,lp.y)) : 1.0;
  if(charcoal) thrown*=0.4;
  if(trim) thrown*=0.35;
  if(lower_plate) thrown*=1.0-0.8*smoothstep(1.19,1.23,lp.y);
  if(!side_plate && lp.y>2.0) thrown*=0.12; // the commander's hatch ring: on so thin a strip drops string together like beads
  thrown*=mix(turret>0.5 || lower_plate ? 0.50 : 0.32,1.0,burst);
  vec2 flight=axis.x>0.5 ? vec2(0.80,0.60) : (axis.y>0.5 ? vec2(0.0,1.0) : normalize(vec2(sign(lp.x)*-0.35,0.94)));
  // Plates seen at a slant get theirs spaced wider along than down, so that they look the same size there.
  vec2 even=plate;
  if(axis.x>0.5) even=vec2(0.52*lp.z,1.2*lp.y);
  else if(axis.y>0.5) even=vec2(lp.x,0.45*lp.z);
  float veiled=smoothstep(0.10,0.34,dot(normalize(local_view*ln),VIEW));
  const mat2 turn_b=mat2(vec2(0.84,0.54),vec2(-0.54,0.84));
  const mat2 turn_c=mat2(vec2(0.42,-0.91),vec2(0.91,0.42));
  vec3 m=splat(plate*12.5,thrown*0.88,flight,pixel*12.5);
  vec3 s=splat(turn_b*plate*26.0+31.7,thrown*0.95,turn_b*flight,pixel*26.0);
  if(s.x>m.x) m=s;
  s=splat(turn_c*plate*56.0+77.1,thrown*0.95,turn_c*flight,pixel*56.0);
  if(s.x>m.x) m=s;
  float cover=m.x*veiled*0.95;
  // From wet umber through the red-brown of the flecks on the mudguards to dry earth.
  vec3 soil=mix(vec3(0.080,0.051,0.038),vec3(0.158,0.090,0.060),smoothstep(0.10,0.45,m.z));
  soil=mix(soil,vec3(0.215,0.163,0.126),1.0*smoothstep(0.55,0.95,m.z));
  soil*=(0.78+0.44*grit)*(1.0+0.38*m.y);
  float light=(0.26+2.4*glow)*exposure;
  if(!apron){
   vec2 own=flecks(even*mix(1.0,0.80,turret)+vec2(3.1*turret,1.7),wash,grit,0.040+0.034*turret-0.11*(1.0-burst))*resolve*veiled*thrown*0.95;
   // Brown earth, redder in some clots than in others, lit as the plate under it is.
   vec3 loam=mix(vec3(0.200,0.134,0.095),vec3(0.176,0.089,0.056),smoothstep(0.38,0.62,noise(even*9.0+5.0)))*(0.80+0.40*grit);
   ALBEDO=mix(ALBEDO,loam,own.x);
   EMISSION=mix(EMISSION,loam*(0.28+2.6*glow)*exposure,own.x);
   ROUGHNESS=mix(ROUGHNESS,0.95,own.x);
   METALLIC*=1.0-own.x;
   mudded=max(mudded,own.x);
  }
  ALBEDO=mix(ALBEDO,soil,cover);
  EMISSION=mix(EMISSION,soil*light,cover);
  ROUGHNESS=mix(ROUGHNESS,mix(0.60,0.95,m.z),cover);
  METALLIC*=1.0-cover;
  mudded=max(mudded,cover);
 }
 if(has_finish){
  ALBEDO*=1.0+0.36*tooth;
  EMISSION*=1.0+0.23*tooth;
  ROUGHNESS=clamp(ROUGHNESS-0.24*tooth,0.23,1.0);
  // Fine, even grain on every plate, whichever way it is turned.
  float facing=dot(normalize(local_view*ln),VIEW);
  bool turret=side_plate || smoked_enamel;
  bool sheltered=lower_plate ? lp.y>1.205 : !(turret || trim || charcoal || apron || outer_skirt);
  float grain=blued || rail_steel ? 0.0 : (ledge ? 0.8 : mix(sheltered || trim ? 0.15 : (apron ? 0.35 : 0.5),0.1,mudded));
  grain*=smoothstep(turret ? 0.02 : 0.30,turret ? 0.45 : 0.80,facing);
  float value=1.0+grain*speckle(axis.x>0.5 ? lp.zy : (axis.y>0.5 ? lp.xz : lp.xy));
  if(lower_plate && w.x>0.9 && lp.y<1.17) value*=0.25; // its ends stand in the shade of the tracks
  ALBEDO*=value;
  EMISSION*=value;
 }
 if(far_cheek){
  // It stands in the shade: the near cheek as it looks in its own light, but darker.
  EMISSION=0.72*upturned*(EMISSION+vec3(0.87,0.86,0.99)*ALBEDO);
  ALBEDO*=0.10;
 }
 RIM=lower_plate && has_finish ? 0.0 : 0.055;
 RIM_TINT=0.78;
}"""

# In Compatibility, skinning each of the small costume and track meshes
# separately stalls the render thread. Share the same evaluated 3x4 rows
# across the visible passes. Keep the original weights, Skin and Skeleton3D
# for other renderers, the range and the unadorned fallback.
const MENU_POSE := """
uniform highp sampler2D joint_rows : filter_nearest, repeat_disable;
uniform int first_joint = -1;
mat4 joint_matrix(uint joint){
 int i=first_joint+int(joint);
 return transpose(mat4(texelFetch(joint_rows,ivec2(0,i),0),
  texelFetch(joint_rows,ivec2(1,i),0),texelFetch(joint_rows,ivec2(2,i),0),vec4(0.,0.,0.,1.)));
}
void menu_pose(inout vec3 p,inout vec3 n,uvec4 ids,vec4 weights){
 if(first_joint<0){return;}
 mat4 m=joint_matrix(ids.x);
 if(weights.x<1.0){
  m=m*weights.x+joint_matrix(ids.y)*weights.y+joint_matrix(ids.z)*weights.z+joint_matrix(ids.w)*weights.w;
 }
 p=(m*vec4(p,1.)).xyz;
 n=normalize(mat3(m)*n);
}
"""

# Crew cloth: creased fabric with soft fold shadows, and an optional three-colour desert
# camouflage. Bind-space coordinates keep the weave attached while the crew move.
const CLOTH_SURFACE := """
uniform vec3 base_color : source_color = vec3(0.9);
uniform vec3 camo_a : source_color = vec3(0.6,0.5,0.36);
uniform vec3 camo_b : source_color = vec3(0.46,0.36,0.25);
uniform float camo = 0.0;
uniform float surface_roughness = 0.94;
uniform bool canvas_cover = false;
uniform bool leather = false;
uniform bool bedroll = false;
uniform sampler2D relief_tile : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float flutter = 0.0;
uniform bool vest_panel = false;
uniform bool harness = false;
uniform bool sleeve_cap = false;
uniform bool headset = false;
uniform bool has_plate = false;
uniform sampler2D field_plate : source_color, filter_linear_mipmap, repeat_disable;
uniform mat4 cover_frame;
uniform mat3 glove_turn = mat3(1.0);
uniform mat3 near_wrist = mat3(1.0);
uniform mat3 far_wrist = mat3(1.0);
uniform vec2 flex = vec2(0.0);
uniform vec2 support = vec2(0.0);
uniform vec2 spread = vec2(0.0);
uniform vec2 inhale = vec2(0.0);
varying float access_light;
varying float cloth_height;
uniform float use_bind_pos = 0.0;
varying vec3 wp;
varying vec3 wn;
varying mat3 obj_to_view;
float hash(vec3 p){p=fract(p*0.1031);p+=dot(p,p.yzx+33.33);return fract((p.x+p.y)*p.z);}
float noise(vec3 p){vec3 i=floor(p);vec3 f=fract(p);f=f*f*f*(f*(f*6.0-15.0)+10.0);
 return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x),mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x),f.y),
  mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x),mix(hash(i+vec3(0,1,1)),hash(i+vec3(1,1,1)),f.x),f.y),f.z);}
void vertex(){
#ifdef CREW_CLOTH
 menu_pose(VERTEX,NORMAL,BONE_INDICES,BONE_WEIGHTS);
#endif
 cloth_height=VERTEX.y;
 wp=mix(VERTEX,CUSTOM0.xyz,use_bind_pos);
 wn=normalize(NORMAL);
 obj_to_view=mat3(MODELVIEW_MATRIX);
 access_light=mix(1.0,CUSTOM0.w,use_bind_pos);
 // The commander's bake was made under his vest and behind the old gun mount. Both are gone
 // on the title, so only a trace of their shade stays on his white shirt.
 if(has_plate && !leather && camo<0.5 && wp.x>0.0 && dot(base_color,vec3(0.299,0.587,0.114))>0.65)
  access_light=mix(1.0,access_light,0.2);
 if(bedroll){
  // Only the unsupported fabric moves; both straps stay seated.
  float free_cloth=smoothstep(0.04,0.21,abs(abs(wp.z-0.835)-0.415));
  VERTEX+=NORMAL*flutter*free_cloth*smoothstep(0.85,1.02,wp.y);
 }
 if(has_plate && !leather && !canvas_cover && use_bind_pos>0.5){
  // Ease the cloth over the ribs, tapering to zero at collar and wrists.
  float lift=wp.x>0.0 ? inhale.x : inhale.y;
  float chest=smoothstep(0.95,1.15,wp.y)*(1.0-smoothstep(1.22,1.35,wp.y));
  float centre=wp.x>0.0 ? 0.78 : -0.70;
  chest*=1.0-smoothstep(0.13,0.29,abs(wp.x-centre));
  VERTEX+=vec3(0.0,0.0016,-0.0034)*lift*chest;
 }
 // Blender supplied the curl around each joint. Load the fingers in
 // succession, holding the contact patch and wrist at their rest positions.
 if(leather && has_plate){
  vec2 hands=wp.x>0.0 ? flex : support;
  float effort=mix(hands.x,hands.y,COLOR.b);
  float lag=0.29*(1.0-COLOR.a);
  float grip=smoothstep(lag,0.76+lag,effort);
  // Rotate the curl with the planted wrists. Use the baked creases;
  // normal extrusion turns the inside of a clenched finger inside out.
  mat3 wrist=wp.x>0.0 ? glove_turn : (COLOR.b<0.5 ? near_wrist : far_wrist);
  VERTEX+=(wrist*CUSTOM1.xyz)*(grip*(1.21-0.13*grip));
  if(wp.x<0.0 && COLOR.b<0.5){
   // Free the thumb, fan the fingertips and tuck the little finger
   // under. The planted hand and the sewn wrist never pick up this curl.
   vec2 side=vec2(0.775,-0.632);
   vec2 back=vec2(0.632,0.775);
   vec2 q=wp.xz-vec2(-0.58,-0.12);
   float x=dot(q,side), z=dot(q,back);
   float end=smoothstep(0.012,0.057,-z);
   float pinky=end*smoothstep(0.012,0.031,x);
   float middle=end*(1.0-smoothstep(0.0,0.012,abs(x+0.009)));
   float web=smoothstep(0.026,0.050,-x);
   float thumb=web*(1.0-smoothstep(0.008,0.041,z))*(1.0-smoothstep(0.010,0.036,-z));
   float outside=end*smoothstep(-0.006,0.019,x);
   vec3 open=vec3(0.105*x*end-0.005*pinky,-0.007*pinky-0.004*middle,0.008*pinky+0.002*middle);
   open.yz+=vec2(-0.005,0.006)*outside;
   open-=vec3(0.013,0.008,0.009)*thumb;
   vec3 hold=vec3(-0.003,-0.005,0.002)*pinky-vec3(0.010,0.010,0.007)*thumb;
   hold.y-=0.0016*(middle+end*smoothstep(0.018,0.033,x));
   vec3 flexed=open*spread.x+hold*spread.y+vec3(0.003,-0.003,0.0)*web*smoothstep(0.007,0.036,z);
   vec2 offset=side*flexed.x+back*flexed.z;
   VERTEX+=wrist*vec3(offset.x,flexed.y,offset.y);
  }
  NORMAL=normalize(NORMAL+(wrist*CUSTOM2.xyz)*grip);
  wn=NORMAL;
 }
}
void fragment(){
 vec3 colour=base_color*COLOR.r;
 float knuckles=1.0;
 if(has_plate){
  vec2 fibre_uv=vec2(wp.x+0.62*wp.z,wp.y-0.31*wp.z);
  float thread=texture(relief_tile,fibre_uv*(leather ? vec2(3.6) : vec2(1.95,4.1))).r-0.5;
  colour*=1.0+thread*(leather ? 0.31 : 0.07);
 }
 // Large soft camouflage blotches.
 float blot=noise(wp*11.0)*0.65+noise(wp*24.0+3.1)*0.35;
 colour=mix(colour,camo_a,camo*0.8*smoothstep(0.44,0.52,blot));
 colour=mix(colour,camo_b,camo*0.7*smoothstep(0.64,0.72,blot));
 // Tailored folds, field-dust weathering, and fiery battlefield rim integration keep crew uniforms grounded.
 float fold=noise(wp*vec3(26.0,12.0,26.0))*0.65+noise(wp*vec3(54.0,26.0,54.0)+4.1)*0.35;
 float light_shirt=smoothstep(0.55,0.75,dot(base_color,vec3(0.299,0.587,0.114)))*(1.0-camo);
 vec3 q=wp*220.0;
 // Fade sub-pixel fibres instead of letting them sparkle in the full menu view.
 float resolved=1.0-smoothstep(0.25,1.2,length(fwidth(q)));
 float weave=0.5;
 vec3 grain=vec3(0.0);
 if(resolved>0.0){
 weave=mix(0.5,noise(q),resolved);
 grain=vec3(noise(q+vec3(0.17,0,0))-noise(q-vec3(0.17,0,0)),
  noise(q+vec3(0,0.17,0))-noise(q-vec3(0,0.17,0)),
  noise(q+vec3(0,0,0.17))-noise(q-vec3(0,0,0.17)));
 NORMAL=normalize(NORMAL-obj_to_view*grain*(0.036*resolved));
 }
 colour=mix(colour,colour*vec3(0.53,0.448,0.346),light_shirt);
 colour*=mix(vec3(1.0),vec3(0.744,0.70,0.65),camo);
 // Broad creases must survive the small menu render. Filter only the fine
 // weave; vary the dye and keep dust on outward-facing ridges.
 float ridge=noise(wp*vec3(18.0,57.0,22.0)+fold*1.8);
 float crease=smoothstep(0.51,0.81,ridge)*(1.0-smoothstep(0.22,0.71,fold));
 // Even dye on the white cotton. Clouds of it look like stains on an open chest.
 float blotch=1.0-0.7*light_shirt;
 colour*=mix(0.81,0.60,light_shirt)+mix(0.26,0.36,light_shirt)*mix(0.5,fold,blotch)+0.055*weave;
 // Broken, compressed folds in the drill fabric, with dusty high points.
 float fabric=max(camo,light_shirt);
 // At each bent elbow the fabric gathers diagonally on the upper arm.
 // A broad falloff keeps the torso clear of the folded sleeve pattern.
 bool left=wp.x>(wp.x>0.0 ? 0.705 : -0.7);
 vec3 elbow=wp.x>0.0 ? (left ? vec3(0.96,1.17,0.58) : vec3(0.52,1.24,0.02))
                    : (left ? vec3(-0.36,1.04,0.15) : vec3(-1.02,1.035,0.19));
 vec3 local=wp-elbow;
 float gather=(1.0-smoothstep(0.12,0.26,length(local)))*fabric;
 if(wp.x<0.0 && has_plate){gather*=0.57;}
 float pleat=local.y+0.28*local.z+0.19*local.x+0.051*fold;
 float roll=sin(148.0*pleat+sin(63.0*local.x)+0.65*sin(79.0*pleat));
 float valley=smoothstep(0.22,0.94,-roll);
 colour*=1.0+gather*(0.095*roll-0.17*valley);
 float crimp=noise(wp*vec3(38.0,108.0,51.0)+2.8*fold+0.48*ridge);
 float welt=smoothstep(0.27,0.74,crimp);
 colour*=1.0-0.15*crease*blotch+fabric*(mix(0.136,0.092*welt+0.18*ridge,blotch)-0.17);
 colour*=0.935+0.13*weave;
 if(bedroll){
  float strap=abs(abs(wp.z-0.835)-0.415);
  float band=1.0-smoothstep(0.029,0.038,strap);
  float stitch=1.0-smoothstep(0.002,0.006,abs(0.023-strap));
  float pleats=sin(52.0*wp.z+5.0*fold+3.0*wp.y);
  colour*=0.88+0.19*pleats+0.27*weave-0.23*valley;
  float thread=1.0-smoothstep(0.003,0.008,fwidth(wp.y));
  colour+=vec3(0.14,0.106,0.065)*stitch*(0.61+0.39*thread*sin(480.0*wp.y));
  colour*=1.0-0.28*band;
 }
 // Worn leather catches at the tips; keep the finger valleys dark.
 if(leather){
  colour+=vec3(0.11,0.079,0.054)*smoothstep(0.45,0.96,COLOR.r)*(0.56+0.44*weave);
 }
 if(canvas_cover){
  // Broad crown folds, bound edge and twin rows of felled seams.
  vec3 h=(cover_frame*vec4(wp,1.0)).xyz;
  float u=abs(h.x)-0.38*length(h.xz+vec2(0.0,0.016));
  float seam=1.0-smoothstep(0.002,0.005,abs(u));
  float cord=1.0-smoothstep(0.0005,0.002,abs(abs(u)-0.005));
  float peak=smoothstep(0.005,0.052,h.y);
  float picket=0.5+0.5*cos(960.0*(h.y-h.z));
  float channel=h.y+0.016*fold+0.004*weave;
  float pinch=sin(245.0*channel+2.5*blot)*smoothstep(0.34,0.66,ridge);
  colour=vec3(0.326,0.270,0.192)*(0.62+0.35*fold+0.15*blot+0.14*(weave-0.5));
  colour*=1.0+0.13*pinch+peak*(-0.28*seam+0.24*cord*picket);
  colour*=0.57+0.43*peak;
  if(has_plate){
   // Register the folded cover between the welt and crown, with a
   // narrowing field towards the pole. No painted silhouette or sky.
   float cap=clamp((h.y-0.018)*7.6,0.0,1.0);
   float a=atan(h.x,h.z+0.016);
   float strip=clamp(a*1.15,-1.0,1.0);
   vec2 patch=vec2(1305.0+strip*(154.0-108.0*cap),
    154.0-129.0*cap+32.0*strip*strip-0.12*strip);
   vec3 canvas=texture(field_plate,patch/vec2(1672.0,941.0)).rgb;
   // Switch to a side panel before the frontal weave starts to stretch.
   vec2 panel=vec2(384.0+490.0*h.z,61.0-260.0*h.y+2.0*fold);
   vec3 gusset=texture(field_plate,panel/vec2(1672.0,941.0)).rgb;
   canvas=mix(canvas,gusset,smoothstep(0.51,0.85,abs(a)));
   vec3 drab=canvas*vec3(0.79,0.86,0.84);
   colour=mix(colour,drab*(1.0-0.17*seam+0.22*cord*picket),0.88*peak);
   vec2 cup=vec2(631.0-360.0*h.z,267.0-1370.0*h.y);
   float shell=smoothstep(0.10,0.14,abs(h.x))*(1.0-smoothstep(0.0,0.042,h.y));
   colour=mix(colour,texture(field_plate,cup/vec2(1672.0,941.0)).rgb,0.70*shell);
   colour*=wp.x>0.0 ? vec3(0.62,0.66,0.67) : vec3(0.88,0.93,0.90);
  }
 }else if(has_plate){
  // Wrap small areas of the original drill and vest along the rest
  // coordinates. Mirrored repeats keep seams out of the tiling.
  vec2 st=vec2(wp.x*0.72+wp.z*0.69,-wp.y+wp.z*0.20);
  vec2 uv=1.0-abs(2.0*fract(st*vec2(5.6,3.5))-1.0);
  vec2 cloth=vec2(970.0,510.0)+uv*vec2(116.0,211.0);
  float vest=1.0-smoothstep(0.102,0.15,base_color.r);
  cloth=mix(cloth,vec2(203.0,594.0)+uv*vec2(132.0,153.0),vest);
  // Soften the scan: sharp, its mirrored repeats drew wood grain and diamonds on the cotton.
  vec3 drill=texture(field_plate,cloth/vec2(1672.0,941.0),3.5*fabric).rgb;
  vec2 bias=vec2(0.36*st.y+st.x,st.y-0.21*st.x);
  vec2 dart=1.0-abs(2.0*fract(bias*vec2(4.4,3.6)+0.42)-1.0);
  vec2 flap=vec2(762.0,611.0)+dart*vec2(94.0,179.0);
  drill=mix(drill,texture(field_plate,flap/vec2(1672.0,941.0),3.5*fabric).rgb,0.38*fabric);
  colour=mix(colour,drill*(0.85+0.21*roll*gather),0.79*fabric+0.56*vest);
  // Preserve the light shirt against the commander's dark vest. Keep the
  // scanned folds, but pull the orange cast out of the sunlit cotton.
  if(light_shirt>0.0 && !leather && wp.x>0.0){
   float value=dot(colour,vec3(0.30,0.59,0.11));
   vec3 cotton=vec3(1.0,0.947,0.86)*(1.84*value+0.066*mix(0.5,fold,blotch));
   colour=mix(colour,cotton,light_shirt*0.87);
  }
  colour*=1.0-0.19*gather*valley-0.12*crease*blotch;
  if(leather){
   vec3 hide=texture(field_plate,UV).rgb;
   hide=min(hide,vec3(0.49,0.417,0.32))*vec3(0.81,0.73,0.64);
   // The sculpt carries the seams and creases, independent of finger timing.
   float wear=smoothstep(0.56,0.92,COLOR.r)*(0.65+0.35*weave);
   colour=mix(colour,hide*(0.28+0.91*COLOR.r),0.75);
   colour*=0.91+0.16*welt+0.08*(crimp-0.5)*resolved;
   // Follow each wrist in bind space. The rolled seam bows around the
   // knuckles, with a waxed saddle stitch just inside its shadow.
   vec3 palm;
   if(wp.x>0.0){
    vec3 d=wp-mix(vec3(0.98,1.34,0.3),vec3(0.74,1.36,0.02),COLOR.b);
    palm=vec3(dot(d.xz,vec2(0.692,0.722))*(2.0*COLOR.b-1.0),d.y,dot(d.xz,vec2(0.722,-0.692)));
   }else{
    vec3 d=wp-mix(vec3(-0.58,0.858,-0.12),vec3(-0.96,0.858,-0.13),COLOR.b);
    vec2 axis=mix(vec2(-0.632,-0.775),vec2(0.184,-0.983),COLOR.b);
    palm=vec3(dot(d.xz,axis),dot(d.xz,vec2(-axis.y,axis.x)),d.y);
   }
   float seam=palm.x+0.021+7.0*palm.y*palm.y+0.002*(fold-0.5);
   float back=smoothstep(-0.005,0.016,palm.z);
   float border=1.0-smoothstep(0.0006,0.0028,abs(seam));
   float thread=(1.0-smoothstep(0.0003,0.0011,abs(seam+0.003)))*smoothstep(-0.6,0.1,cos(1480.0*palm.y));
   float scuff=mix(0.5,noise(610.0*palm+crimp),resolved);
   colour*=vec3(0.81,0.87,0.86)*(0.92+0.14*scuff-0.38*border*back*resolved);
   colour+=vec3(0.157,0.125,0.087)*thread*back*resolved;
   colour+=vec3(0.084,0.061,0.039)*wear*(0.32+0.40*scuff);
   if(wp.x<0.0){
    // The leather gathers just behind each knuckle. Stagger the
    // creases with the length of the fingers rather than striping them.
    float channel=palm.y/(0.019+0.091*max(0.0,palm.x));
    float crown=0.5-0.5*cos(6.283*channel);
    float joint=palm.x+11.8*palm.y*palm.y+0.003*fold-0.003*crown;
    float pinch=min(abs(joint-0.018),abs(joint-0.045));
    float high=min(abs(joint-0.022),abs(joint-0.049));
    float pad=back*crown*(1.0-smoothstep(0.036,0.047,abs(palm.y)));
    float crease_light=-0.27*(1.0-smoothstep(0.0,0.0035,pinch))+0.25*(1.0-smoothstep(0.0,0.006,high));
    knuckles+=pad*crease_light*resolved;
    knuckles+=0.13*pad-0.21*(1.0-crown)*smoothstep(-0.005,0.023,palm.x)*back;
    knuckles-=border*back*resolved*0.32;
   }
   NORMAL=normalize(NORMAL-obj_to_view*grain*(0.31*resolved));
  }
 }
 NORMAL=normalize(NORMAL-obj_to_view*grain*((0.11-0.07*light_shirt)*resolved));
 colour+=vec3(0.025,0.022,0.014)*smoothstep(0.52,0.85,blot)*max(0.0,wn.y);
 ALBEDO=colour;
 float fres=pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),2.8);
 float fire_side=smoothstep(-0.45,0.65,wn.x+wn.z*0.4);
 EMISSION=vec3(1.04,0.386,0.106)*(0.36+0.64*fire_side)*fres*smoothstep(-0.6,0.23,wn.y);
 if(has_plate){
  float fuzz=pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),2.12);
  EMISSION+=vec3(0.69,0.33,0.095)*fuzz*smoothstep(-0.12,0.58,wn.y+0.24*fire_side);
  // Warm bounce on the port jacket, keeping seams and elbow folds dark.
  if(camo>0.5 && wp.x<0.0 && !canvas_cover && !leather){
   float shoulder_light=smoothstep(-0.52,0.75,wn.y-0.46*wn.z+0.19*wn.x);
   float fall=1.0-smoothstep(0.0,0.31,distance(wp,vec3(-0.42,1.215,0.12)));
   float shaded=1.0-smoothstep(0.092,0.28,distance(wp,vec3(-0.904,1.197,0.041)));
   float under=smoothstep(0.893,1.078,max(wp.y,cloth_height-0.061));
   EMISSION*=0.26+0.74*under;
   ALBEDO*=0.29+0.71*under;
   EMISSION+=vec3(0.132,0.116,0.099)*fall*access_light;
   ALBEDO*=1.11+0.287*shoulder_light;
   EMISSION+=colour*vec3(0.27,0.21,0.16)*shoulder_light*access_light;
   ALBEDO*=1.0-0.45*shaded;
   EMISSION*=1.0-0.59*shaded;
   float shadow=(1.0-smoothstep(0.905,1.091,cloth_height))*(1.0-smoothstep(0.122,0.292,abs(wp.x+0.663)));
   ALBEDO*=1.0-0.62*shadow;
   EMISSION*=1.0-0.744*shadow;
   // The inside of the sleeve sees the torso, even at grazing angles.
   float armhole=smoothstep(0.085,0.1525,abs(wp.x+0.69));
   float overlap=armhole*smoothstep(0.02,0.51,sign(wp.x+0.69)*(-wn.x));
   overlap*=1.0-smoothstep(1.145,1.274,wp.y);
   EMISSION*=1.0-0.82*overlap;
   ALBEDO*=1.0-0.19*overlap;
  }
  if(vest_panel){
   ALBEDO=dot(ALBEDO,vec3(0.30,0.59,0.11))*vec3(0.80,0.79,0.76);
   EMISSION*=0.252;
   // Warm light bounces off the rim into the black vest below the wrists.
   float bounce=1.0-smoothstep(1.127,1.264,wp.y);
   float lay=0.49+0.51*fold;
   EMISSION+=vec3(0.064,0.059,0.053)*lay*(0.46+0.54*access_light);
   EMISSION+=vec3(0.082,0.066,0.052)*bounce*(0.44+0.71*ridge)*access_light;
  }
  if(harness){
   float shoulder=smoothstep(1.307,1.415,wp.y);
   if(wp.x<0.71) shoulder=smoothstep(1.342,1.405,wp.y);
   ALBEDO=mix(ALBEDO,vec3(0.52,0.424,0.336)*(0.66+0.28*fold+0.13*weave),shoulder);
   EMISSION=EMISSION*0.28+vec3(0.326,0.301,0.277)*shoulder*(wp.x<0.71?1.5:1.03);
  }
  if(headset){
   ALBEDO*=0.82;
   EMISSION=EMISSION*0.177+vec3(0.023,0.021,0.027);
  }
  if(canvas_cover){
   // One soft strip of warm sky along the upper silhouette. The
   // band and ear cups fall into the same shadow as the goggles.
   vec3 cap=(cover_frame*vec4(wp,1.0)).xyz;
   float dome=smoothstep(0.027,0.137,cap.y);
   float nap=smoothstep(0.12,0.89,wn.y);
   ALBEDO*=0.80+0.12*dome;
   EMISSION*=0.095+0.096*dome;
   EMISSION+=vec3(0.049,0.04,0.045)*smoothstep(0.26,0.86,access_light);
   EMISSION+=vec3(0.092,0.083,0.067)*dome*(0.35+0.65*nap);
   if(wp.x<0.0) EMISSION+=vec3(0.046,0.043,0.036)*smoothstep(-0.015,0.091,cap.y);
  }else if(light_shirt>0.0 && !leather && wp.x>0.0){
   float collar=smoothstep(1.296,1.413,wp.y)*(1.0-smoothstep(0.047,0.095,abs(wp.x-0.768)));
   float neck_shadow=(1.0-smoothstep(0.051,0.104,abs(wp.x-0.768)+0.46*(1.412-wp.y)))
                      *smoothstep(1.287,1.387,wp.y)*smoothstep(0.14,0.3,wp.z);
   EMISSION*=1.0-0.22*collar;
   ALBEDO*=1.0-0.22*collar;
   // White cotton: the pale sky above and ahead fills each fold by the way it faces.
   float open_sky=smoothstep(-0.35,0.90,dot(wn,vec3(0.33,0.60,-0.73)));
   ALBEDO*=0.92*vec3(0.985,1.0,1.03);
   EMISSION=EMISSION*0.42+0.42*vec3(0.95,0.98,1.06)*open_sky*light_shirt*(0.45+0.55*access_light);
   EMISSION*=1.0-0.3*neck_shadow;
   ALBEDO*=1.0-0.3*neck_shadow;
   // The underside of the raised arm stays in its own shade.
   float underarm=(1.0-smoothstep(0.911,0.985,wp.x))*smoothstep(0.37,0.49,wp.z);
   ALBEDO*=1.0-0.23*underarm;
   EMISSION*=1.0-0.23*underarm;
   float tuck=smoothstep(0.16,0.80,-wn.y)*smoothstep(0.81,0.964,wp.x);
   EMISSION*=1.0-0.37*tuck;
   // The opposite cuff is shadowed below the hands.
   float inner=smoothstep(0.48,0.611,wp.x)*(1.0-smoothstep(0.60,0.691,wp.x));
   float shadow=inner*(1.0-smoothstep(1.325,1.427,wp.y))*smoothstep(0.064,0.174,wp.z)*(1.0-smoothstep(0.19,0.28,wp.z));
   EMISSION*=1.0-0.27*shadow;
   ALBEDO*=1.0-0.31*shadow;
   // The hem is in the shadow of the wrist. Carry the falloff in
   // cloth space so it stays on the inside as the elbow flexes.
   float shade=smoothstep(0.886,0.967,wp.x)*(1.0-smoothstep(0.408,0.538,wp.z));
   float forearm=shade*(1.0-smoothstep(1.225,1.38,wp.y));
   // The folded cotton darkens under the hand. Break the broad
   // highlight with a pair of diagonal wrinkles tightening into the cuff.
   float tuck_line=wp.x+0.36*wp.y-0.52*wp.z+0.013*(fold-0.5)-1.283;
   float pinch=min(abs(tuck_line),abs(tuck_line+0.036+0.17*(wp.y-1.27)));
   float crook_shadow=1.0-smoothstep(0.0,0.011,pinch);
   float gather_light=1.0-forearm*(0.216+0.223*crook_shadow);
   EMISSION*=gather_light;
   ALBEDO*=gather_light;
   float inside=shade*smoothstep(0.123,0.54,-wn.y);
   ALBEDO*=1.0-0.43*inside;
   EMISSION*=1.0-0.433*inside;
   float far_cuff=smoothstep(0.52,0.679,wp.x)*(1.0-smoothstep(0.028,0.106,wp.z));
   float foldback=smoothstep(1.301,1.36,wp.y)*far_cuff;
   float crook=far_cuff*(1.0-smoothstep(1.215,1.302,wp.y));
   ALBEDO*=1.0-0.48*foldback;
   EMISSION*=1.0-0.53*foldback;
   EMISSION*=1.0-0.86*crook;
   ALBEDO*=1.0-0.66*crook;
   // His shirt buttons down the front, as the loader's does.
   vec3 torso=wp-vec3(0.70,0.98,0.48);
   vec3 across=vec3(0.643,0.050,0.764);
   vec2 breast=vec2(dot(torso,across),dot(torso,vec3(0.056,0.992,-0.112)));
   float reach=dot(torso,vec3(0.764,-0.114,-0.635));
   float open_front=smoothstep(0.0,0.03,reach)*(1.0-smoothstep(0.19,0.21,reach));
   float px=max(fwidth(breast.x),0.0002);
   float hem=abs(breast.x)-0.0145;
   float lip=open_front*(1.0-smoothstep(0.0,max(0.0022,1.3*px),abs(hem)));
   float sewn=open_front*(1.0-smoothstep(0.0,max(0.0008,px),abs(hem+0.0042)))*min(1.0,0.0011/px);
   vec2 at=vec2(breast.x,(fract(breast.y/0.078+0.22)-0.5)*0.078);
   float button=open_front*(1.0-smoothstep(0.0056-0.7*px,0.0056+0.7*px,length(at)));
   float under_button=open_front*(1.0-smoothstep(0.0056,0.0098,length(at+vec2(0.0,0.0026))));
   NORMAL=normalize(NORMAL+obj_to_view*across*(lip*sign(breast.x)*0.55));
   float sewing=(1.0-0.30*lip*step(0.0,breast.x))*(1.0-0.20*lip)*(1.0-0.17*sewn)*(1.0-0.34*under_button);
   ALBEDO=mix(ALBEDO*sewing,vec3(0.46,0.44,0.41),button);
   EMISSION=mix(EMISSION*sewing,EMISSION*0.62,button);
   if(sleeve_cap && wp.x>0.76){
    float dart=wp.y-1.42-0.88*(wp.x-0.89)+0.23*(wp.z-0.52)+0.0019*(fold-0.5);
    float edge=max(0.0009,0.63*fwidth(dart));
    float thread=1.0-smoothstep(edge,2.9*edge,abs(dart));
    float ridge_light=1.0-smoothstep(edge,3.2*edge,abs(dart-0.005));
    float press=1.0+resolved*(0.135*ridge_light-0.323*thread);
    EMISSION*=press;
    ALBEDO*=press;
   }
   // Short curved compression folds die out toward the open shoulder.
   float drape=wp.y-1.369+0.19*(wp.z-0.532)-2.13*pow(abs(wp.x-0.899),2.0)+0.008*(fold-0.5);
   float front=smoothstep(0.869,0.936,wp.x)*(1.0-smoothstep(1.445,1.478,wp.y));
   float fold_line=min(abs(drape),abs(drape-0.029+0.27*(wp.x-0.932)));
   float groove=1.0-smoothstep(0.0,0.009,fold_line);
   float upper=smoothstep(1.274,1.355,wp.y)*smoothstep(0.486,0.527,wp.z)*front;
   ALBEDO*=1.0-0.36*upper*groove;
   EMISSION*=1.0-0.42*upper*groove;
  }
  if(leather){
   ALBEDO*=0.60+0.32*COLOR.r;
   EMISSION*=0.119+0.142*COLOR.r;
   EMISSION+=vec3(0.017,0.019,0.024)*access_light;
   EMISSION+=vec3(0.064,0.028,0.012)*COLOR.r*smoothstep(0.12,0.9,wn.y);
   if(wp.x<0.0){
    // Raking light follows the knuckles out of the shade of the rim.
    float clear=smoothstep(0.916,1.122,cloth_height);
    float sky=smoothstep(-0.56,0.73,dot(wn,vec3(0.63,0.57,-0.49)));
    float wear=COLOR.r*(0.72+0.43*weave+0.25*ridge);
    EMISSION+=clear*wear*(vec3(0.047,0.043,0.041)+vec3(0.173,0.121,0.075)*sky);
    EMISSION+=vec3(0.23,0.102,0.035)*fuzz*sky*clear;
    EMISSION*=knuckles;
    ALBEDO*=knuckles;
   }
  }
 }
 ROUGHNESS=clamp(surface_roughness+0.045*(weave-0.5),0.0,1.0);
 if(leather && has_plate){
  float knap=smoothstep(0.38,0.88,COLOR.r)*access_light;
  ROUGHNESS=mix(ROUGHNESS,0.48+0.12*weave,knap);
  ALBEDO*=0.84+0.16*access_light;
  EMISSION+=vec3(0.048,0.026,0.012)*knap*smoothstep(-0.15,0.72,wn.y);
 }
 SPECULAR=mix(0.24,0.14,light_shirt);
 RIM=mix(0.035,0.022,light_shirt);
 RIM_TINT=0.82;
 AO=mix(0.28,1.0,access_light);
 AO_LIGHT_AFFECT=0.36;
 ALBEDO*=0.72+0.28*access_light;
 EMISSION*=mix(0.25,1.0,access_light);
}"""

# WebGL checks the integer bone input before running vertex(). A uniform
# branch alone cannot make this input optional on unskinned canvas.
const CLOTH_SHADER := "shader_type spatial;\n" + CLOTH_SURFACE
const CREW_CLOTH_SHADER := "shader_type spatial;\n#define CREW_CLOTH\n" + MENU_POSE + CLOTH_SURFACE

func cloth_material(base: Color, camouflage := false, roughness := 0.94) -> ShaderMaterial:
	if _shared_cloth_shader == null:
		_shared_cloth_shader = Shader.new()
		_shared_cloth_shader.code = CLOTH_SHADER
	var m := ShaderMaterial.new()
	m.shader = _shared_cloth_shader
	m.set_shader_parameter("base_color",base)
	m.set_shader_parameter("camo",1.0 if camouflage else 0.0)
	m.set_shader_parameter("surface_roughness",roughness)
	return m

# Skin carries low-contrast colour variation and a broad, broken-up highlight.
# Pores fade below pixel size; the face's authored vertex colours supply lips and stubble.
const SKIN_SHADER := """shader_type spatial;""" + MENU_POSE + """
uniform vec3 base_color : source_color = vec3(0.64,0.49,0.39);
uniform mat4 left_head;
uniform mat4 right_head;
uniform mat3 left_turn = mat3(1.0);
uniform mat3 right_turn = mat3(1.0);
uniform bool eye_surface = false;
uniform bool studio_face = false;
varying float skin_light;
varying float under_cover;
uniform bool has_plate = false;
uniform sampler2D field_plate : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 tension = vec2(0.0);
uniform vec3 reaction = vec3(0.0); // brow lift, parted lips, pressure against the ear
uniform vec2 expression = vec2(0.0); // blink and horizontal gaze in millimetres
uniform float gaze_height = 0.0; // vertical gaze in the same portrait coordinates
uniform float chief_release = 0.0;
uniform float use_bind_pos = 0.0;
varying vec3 wp;
varying vec3 wn;
varying mat3 obj_to_view;
float hash(vec3 p){p=fract(p*0.1031);p+=dot(p,p.yzx+33.33);return fract((p.x+p.y)*p.z);}
float noise(vec3 p){vec3 i=floor(p);vec3 f=fract(p);f=f*f*f*(f*(f*6.0-15.0)+10.0);
 return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x),mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x),f.y),
  mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x),mix(hash(i+vec3(0,1,1)),hash(i+vec3(1,1,1)),f.x),f.y),f.z);}
void vertex(){
 menu_pose(VERTEX,NORMAL,BONE_INDICES,BONE_WEIGHTS);
 wp=mix(VERTEX,CUSTOM0.xyz,use_bind_pos);
 wn=normalize(NORMAL);
 obj_to_view=mat3(MODELVIEW_MATRIX);
 skin_light=mix(1.0,CUSTOM0.w,use_bind_pos);
 under_cover=1.0-smoothstep(0.976,1.175,VERTEX.y);
 if(studio_face){
  bool chief=wp.x>0.0;
  mat3 head_turn=chief ? left_turn : right_turn;
  if(!chief && !eye_surface){
   VERTEX+=(head_turn*CUSTOM1.xyz)*expression.x;
   NORMAL=normalize(NORMAL+(head_turn*CUSTOM2.xyz)*expression.x);
   wn=NORMAL;
  }
  // Jaw release on exhale and a quick brow pinch before refocusing.
  // The motion is in the skull's frame, never in camera coordinates.
  mat4 frame=chief ? left_head : right_head;
  vec3 face=(frame*vec4(wp,1.0)).xyz;
  float front=smoothstep(0.042,0.069,face.z);
  float lower=smoothstep(0.071,0.082,-face.y)*(1.0-smoothstep(0.105,0.14,-face.y));
  float brow=exp(-pow(abs(face.y-0.006)*85.0,2.0))*(1.0-smoothstep(0.018,0.052,abs(face.x)));
  float jaw=lower*(chief ? chief_release : tension.x);
  vec3 delta=jaw*(chief ? vec3(-0.0008,-0.0031,-0.0016) : vec3(0.0,-0.0019,-0.0011));
  if(!chief && !eye_surface){
   float side=smoothstep(-0.013,0.013,face.x);
   float cheek=exp(-pow(abs(face.y+0.026)*69.0,2.0))*smoothstep(0.015,0.044,abs(face.x));
   delta.y+=brow*(reaction.x*(0.0041-0.0013*side)-tension.y*(0.0019+0.001*side));
   delta.y+=0.0018*reaction.z*cheek*(1.0-side);
   delta.x-=face.x*0.044*brow*tension.y;
   delta.y+=0.0012*lower*tension.y*smoothstep(0.006,0.025,face.x);
   float part=lower*reaction.y*(1.0-smoothstep(0.016,0.05,abs(face.x)));
   delta.y-=0.0034*part;
   delta.z-=0.0012*part;
   delta.x-=0.0011*lower*reaction.z;
  }
  VERTEX+=head_turn*transpose(mat3(frame))*delta*front;
 }
}
void fragment(){
 float variation=noise(wp*38.0);
 vec3 q=wp*460.0;
 float resolved=1.0-smoothstep(0.25,1.2,length(fwidth(q)));
 float pore=0.5;
 if(resolved>0.0){
 pore=mix(0.5,noise(q),resolved);
 vec3 grain=vec3(noise(q+vec3(0.15,0,0))-noise(q-vec3(0.15,0,0)),
  noise(q+vec3(0,0.15,0))-noise(q-vec3(0,0.15,0)),
  noise(q+vec3(0,0,0.15))-noise(q-vec3(0,0,0.15)));
 NORMAL=normalize(NORMAL-obj_to_view*grain*(0.105*resolved));
 }
 // Shade the neck and face in the original portrait frame, before skinning.
 // This keeps the hairline, beard and helmet shadow attached during a glance.
 bool commander=wp.x>0.0;
 vec3 p=((commander ? left_head : right_head)*vec4(wp,1.0)).xyz;
 float side=abs(p.x);
 float front=smoothstep(0.012,0.052,p.z);
 float jaw=1.0-smoothstep(-0.102,-0.035,p.y-0.45*side);
 float neck=1.0-smoothstep(-0.134,-0.103,p.y);
 float visor=smoothstep(-0.031,0.018,p.y+side*0.11);
 float mid=1.0-smoothstep(0.0,0.022,abs(p.y+0.074));
 float lip=mid*(1.0-smoothstep(0.014,0.036,side))*front;
 float whisker=mix(0.5,noise(wp*495.0),1.0-smoothstep(0.7,2.2,length(fwidth(q))));
 float stubble=jaw*(1.0-neck)*(1.0-0.57*lip)*(commander ? 0.69 : 0.19);
 vec3 pigment=studio_face ? mix(COLOR.rgb,vec3(dot(COLOR.rgb,vec3(0.26,0.56,0.18))),0.52) : COLOR.rgb;
 // Around the nostrils, let the sculpt provide its own shadow. The
 // concept's camera was lower and its projected nostrils sit off-axis.
 if(studio_face){
  vec2 nose=vec2(side,p.y+0.047)/vec2(0.024,0.016);
  pigment=mix(pigment,vec3(0.83,0.80,0.79),front*(1.0-smoothstep(0.36,1.16,length(nose)))*0.86);
 }
 vec3 skin=base_color*pigment*(commander ? vec3(0.89,0.83,0.78) : vec3(0.96,0.91,0.87));
 float mottling=noise(wp*115.0);
 skin*=0.84+0.17*variation+0.095*pore+0.078*mottling;
 skin*=mix(vec3(1.0),vec3(0.67,0.74,0.78),stubble*(0.73+0.55*whisker));
 skin*=mix(vec3(1.0),vec3(0.58,0.53,0.52),max(visor,neck*0.84));
 skin*=1.0-0.12*lip;
 // Softer shadow under the lower lid and along the sides of the nose.
 float eye_y=studio_face && !commander ? -0.006 : 0.006;
 vec2 socket=vec2(side-0.032,p.y-eye_y)/vec2(0.022,0.011);
 float orbit=exp(-dot(socket,socket))*front*0.83;
 vec2 trough=vec2(side-0.034,p.y-eye_y+0.011)/vec2(0.018,0.005);
 float lid=exp(-dot(trough,trough))*front;
 skin*=1.0-0.23*orbit-0.17*lid;
 // Half tones: cooler temples, warm cheek caps, creases in the smile
 // muscles and a small occlusion at each corner of the mouth.
 vec2 mm=vec2(side,p.y)*1000.0;
 vec2 malar=(mm-vec2(46.0,-23.0))/vec2(22.0,15.0);
 float flush=exp(-dot(malar,malar))*front;
 vec2 beard_line=(mm-vec2(15.0,-62.0))/vec2(18.0,7.0);
 float moustache=exp(-dot(beard_line,beard_line))*front;
 float wrinkle=(mm.x-25.0+0.36*(mm.y+48.0)+1.4*(mottling-0.5))/2.7;
 float fold=exp(-wrinkle*wrinkle-pow(abs(mm.y+60.0)/17.0,2.0))*front;
 vec2 corner=(mm-vec2(29.0,-73.0))/vec2(4.0,3.1);
 float dimple=exp(-dot(corner,corner))*front;
 skin*=1.0-(commander ? 0.12 : 0.035)*fold-0.12*dimple;
 skin*=mix(vec3(1.0),vec3(0.60,0.68,0.74),moustache*(commander ? 0.84 : 0.29));
 skin*=mix(vec3(1.0),vec3(0.985,0.958,0.95),flush);
 skin*=mix(vec3(1.0),vec3(0.90,0.98,1.05),smoothstep(48.0,78.0,mm.x));
 float lower=exp(-pow(abs(mm.y+79.0)/3.6,2.0))*lip;
 skin*=mix(vec3(1.0),vec3(1.035,0.99,0.995),lower);
 if(!commander && !studio_face){
  float taper=smoothstep(9.0,21.0,mm.x)*(1.0-smoothstep(44.0,58.0,mm.x));
  float arc=21.0-0.010*(mm.x-37.0)*(mm.x-37.0)+sign(p.x);
  float hair=abs(mm.y-arc+(whisker-0.5)*1.7);
  float brow=1.0-smoothstep(0.6,1.5+3.1*taper,hair);
  skin*=mix(vec3(1.0),vec3(0.23,0.16,0.12),brow*taper*front*0.90);
 }
 float sun=front*smoothstep(0.019,0.053,side)*(1.0-visor);
 skin*=mix(vec3(1.0),vec3(0.96,0.885,0.80),sun);
 if(studio_face){
  // Lift shadow-side half tones without flattening the sculpted planes.
  skin*=vec3(0.90,0.97,0.98);
  float fuzz=noise(wp*vec3(680.0,530.0,660.0));
  float strand=noise(wp*vec3(550.0,245.0,530.0));
  if(!commander){
   // Stray dark hair catches under the front edge of the cloth cover.
   float line=21.0-0.0021*mm.x*mm.x+3.6*sin(98.0*p.x)+6.1*(strand-0.5);
   float fringe=smoothstep(line-2.5,line+2.0,mm.y)*front;
   skin=mix(skin,vec3(0.112,0.076,0.051)*(0.66+0.6*strand),fringe);
   skin*=1.0-0.115*jaw*(1.0-neck);
  }
  float rough=0.43*(fuzz-0.5)+0.57*(strand-0.5);
  float dirt=0.52*mottling+0.3*variation+0.18*strand;
  skin*=1.0+(0.13+0.14*jaw)*rough*resolved+0.055*(mottling-0.5);
  skin*=mix(vec3(1.0),vec3(0.78,0.80,0.82),smoothstep(0.54,0.85,dirt)*front);
  if(commander){
   float hair=(1.0-smoothstep(4.0,9.0,abs(mm.y+60.0+0.012*mm.x*mm.x)));
   hair*=front*(1.0-smoothstep(30.0,42.0,mm.x));
   skin=mix(skin,vec3(0.161,0.132,0.108)+vec3(0.12,0.117,0.104)*smoothstep(0.45,0.86,strand),hair*0.90);
  }
  float shadow=exp(-pow(abs(mm.y+12.0)/7.5,2.0)-pow(abs(mm.x-34.0)/17.0,2.0));
  skin*=mix(vec3(1.0),vec3(0.91,0.88,0.86),shadow*front);
 }
 // Blender's landmark UVs track the deforming surface. Vertex alpha
 // excludes the corneas, mic, helmet edge and receding jaw silhouette.
 vec3 bounce=vec3(0.0);
 if(has_plate && studio_face && !eye_surface){
  vec2 texel=UV*vec2(1672.0,941.0);
  // Opposite-side stubble continues behind the live microphone. Use a
  // wide clearance band so the painted boom never doubles the real one.
  float boom=commander ? smoothstep(475.0,492.0,texel.x)*smoothstep(310.0,323.0,texel.y)
                       : smoothstep(1372.0,1388.0,texel.x)*smoothstep(494.0,506.0,texel.y);
  vec2 cheek=commander ? vec2(883.0-texel.x,texel.y) : vec2(2674.0-texel.x,texel.y+14.0);
  vec3 ref=mix(texture(field_plate,UV).rgb,texture(field_plate,cheek/vec2(1672.0,941.0)).rgb,boom);
  float registration=COLOR.a*front*smoothstep(0.005,0.12,UV.x);
  float socket_clear=1.0-smoothstep(4.5,11.0,abs(mm.y+6.0)+max(0.0,abs(mm.x-32.0)-12.0));
  if(!commander){
   registration*=1.0-socket_clear;
   registration*=1.0-smoothstep(14.0,26.0,mm.y);
  }
  float luminance=dot(ref,vec3(0.31,0.56,0.13));
  vec3 dye=mix(ref,vec3(luminance),0.19)*vec3(0.89,0.925,0.94);
  skin=mix(skin,dye,registration*0.93);
  skin*=vec3(0.935,0.974,0.97);
  bounce=dye*registration*0.034;
  if(!commander){
   // The jaw opens the painted lip seam. Keep both corners closed.
   float seam=mm.y+76.9-0.0018*mm.x*mm.x;
   float gap=reaction.y*(1.0-smoothstep(7.0,24.0,mm.x));
   float inner=(1.0-smoothstep(0.15,1.25,abs(seam)))*gap*front;
   skin*=1.0-0.86*inner;
   bounce*=1.0-inner;
  }
 }
 ALBEDO=skin;
 float fres=pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),3.0);
 float fire_side=smoothstep(-0.4,0.65,wn.x+wn.z*0.35);
 EMISSION=bounce+vec3(0.35,0.13,0.042)*(0.25+0.75*fire_side)*fres*0.34*(1.0-orbit);
 ROUGHNESS=0.78+0.10*pore+0.045*variation-0.09*lower;
 SPECULAR=0.125-0.05*stubble-0.06*orbit;
 BACKLIGHT=ALBEDO*vec3(0.16,0.061,0.034);
 if(has_plate && studio_face){
  // Cheekbone glints stop short of the eye socket and the beard.
  float cheekbone=exp(-pow(abs(mm.x-41.0)/21.0,2.0)-pow(abs(mm.y+24.0)/12.0,2.0))*front;
  float tissue=(1.0-stubble)*(1.0-orbit);
  SPECULAR+=0.11*cheekbone*tissue;
  ROUGHNESS-=0.19*cheekbone*tissue;
  float sheen=cheekbone*tissue*smoothstep(0.43,0.77,pore);
  ROUGHNESS-=0.08*sheen;
  // The cover catches only the cheek and nose below the visor;
  // preserve warm reflected light rather than erasing the features.
  ALBEDO*=(commander ? 0.92 : 0.98)*(1.0+0.045*(variation-0.5)*tissue);
  if(commander){
   float visor=smoothstep(-0.082,0.005,p.y);
   ALBEDO*=1.0-0.16*visor;
   EMISSION*=0.80-0.20*visor;
   EMISSION+=vec3(0.087,0.028,0.021)*(0.46+0.54*cheekbone)*(1.0-0.55*visor);
  }
  EMISSION+=vec3(0.46,0.147,0.046)*fres*(0.31+0.69*fire_side)*tissue;
 }
 AO=mix(0.55,1.0,skin_light);
 AO_LIGHT_AFFECT=0.12;
 ALBEDO*=mix(vec3(0.85,0.75,0.69),vec3(1.0),skin_light);
 EMISSION*=0.55+0.45*skin_light;
 float eye_filter=clamp(fwidth(mm.y)*0.52,0.35,1.45);
 if(eye_surface || (!commander && front>0.5 && abs(mm.y-eye_y*1000.0)<10.0 && abs(mm.x-32.0)<16.0)){
  // Both curved eye surfaces use one portrait-space aperture. The upper
  // lid sweeps over the iris, leaving a curved lash line at full closure.
  vec2 uv=mm-vec2(32.0,eye_y*1000.0);
  float arch=max(0.0,1.0-uv.x*uv.x/196.0);
  // The lids follow a vertical glance partway. Both still meet on the
  // sculpted lash line, even if he blinks while looking down.
  float track=gaze_height*arch*(1.0-expression.x);
  float squint=(p.x<0.0 ? 0.73 : 0.52)*tension.y+reaction.z*(p.x<0.0 ? 0.73 : 0.21);
  float low=-3.55*arch+0.11*uv.x+0.12*track+squint*arch*(1.0-expression.x);
  float aperture=8.05+0.65*reaction.x-1.19*tension.y-0.34*abs(expression.y)-squint;
  float high=low+aperture*arch*(1.0-expression.x)+0.46*track;
  float aa=eye_filter;
  float opening=smoothstep(-aa,aa,min(high-uv.y,uv.y-low))*(1.0-expression.x)*smoothstep(0.0,0.2,arch);
  if(eye_surface && opening<0.45){discard;}
  vec2 pupil=uv-vec2(sign(p.x)*expression.y,0.95+0.42*tension.y+gaze_height);
  float r=length(pupil);
  float iris=1.0-smoothstep(5.25-aa,5.25+aa,r);
  float centre=1.0-smoothstep(1.8-aa,1.8+aa,r);
  vec3 white=vec3(0.369,0.341,0.287)*(0.47+0.53*smoothstep(0.0,4.0,high-uv.y));
  vec3 hazel=vec3(0.178,0.172,0.135)*(1.0-0.52*smoothstep(3.4,5.1,r));
  float spokes=sin(14.0*atan(pupil.y,pupil.x+0.001)+r*0.68);
  hazel*=1.0+0.12*spokes*(1.0-smoothstep(0.3,1.0,aa));
  vec3 eye=mix(white,hazel*(1.0-0.92*centre),iris);
  eye*=0.43+0.57*smoothstep(0.0,3.7,high-uv.y);
  eye+=vec3(0.16,0.086,0.042)*exp(-abs(uv.y-low-0.5)*2.5);
  float lash=(1.0-smoothstep(0.3,0.9+aa,abs(uv.y-high)))*smoothstep(0.0,0.39,arch);
  // Keep the lit cheek and socket right up to the lid. Switching to
  // unshaded skin over the whole eye rectangle leaves a visible box.
  ALBEDO=mix(ALBEDO,eye,opening)*(1.0-lash*0.52);
  // The corneal highlight travels less than the iris underneath it.
  vec2 sparkle=pupil-vec2(sign(p.x)*(-1.3-0.54*expression.y),1.2-0.54*gaze_height);
  vec3 reflection=vec3(0.59,0.52,0.39)*exp(-dot(sparkle,sparkle)/0.85)+eye*0.13;
  EMISSION=mix(EMISSION,reflection,opening);
  float meniscus=opening*(1.0-smoothstep(0.12,0.75+aa,abs(uv.y-low-0.52)));
  EMISSION+=vec3(0.16,0.105,0.064)*meniscus*arch;
  SPECULAR=mix(SPECULAR,0.24,opening);
  ROUGHNESS=mix(ROUGHNESS,0.36,opening)-0.10*meniscus;
 }
 // The bowed face falls into the same shade as the jacket. Release
 // the shadow as the man lifts his head, including on the wet eyes.
 if(!commander && studio_face && has_plate){
  ALBEDO*=1.0-0.18*under_cover;
  EMISSION*=1.0-0.35*under_cover;
  SPECULAR*=1.0-0.35*under_cover;
 }
}"""

func skin_material() -> ShaderMaterial:
	if _shared_skin_shader == null:
		_shared_skin_shader = Shader.new()
		_shared_skin_shader.code = SKIN_SHADER
	var m := ShaderMaterial.new()
	m.shader = _shared_skin_shader
	m.set_shader_parameter("base_color",Color("a47c64"))
	return m

func paint_material(base: Color, offset := 0.0, dust_reach := 1.4, dust_amount := 1.0) -> ShaderMaterial:
	if _shared_paint_shader == null:
		_shared_paint_shader = Shader.new()
		_shared_paint_shader.code = PAINT_SHADER
	var m := ShaderMaterial.new()
	m.shader = _shared_paint_shader
	m.set_shader_parameter("base_color",base)
	m.set_shader_parameter("height_offset",offset)
	m.set_shader_parameter("dust_reach",dust_reach)
	m.set_shader_parameter("dust_amount",dust_amount)
	return m

func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	# Keep the weathering anchored to the hull and turret frames (five uniforms per vehicle).
	var hull_xform := global_transform
	if not _transforms_initialized or hull_xform != _last_hull_transform:
		_last_hull_transform = hull_xform
		var hull_inverse := Projection(hull_xform.affine_inverse())
		paint.set_shader_parameter("to_local",hull_inverse)
		dark.set_shader_parameter("to_local",hull_inverse)
		fender_paint.set_shader_parameter("to_local",hull_inverse)
	var turret_xform := turret_root.global_transform
	if not _transforms_initialized or turret_xform != _last_turret_transform:
		_last_turret_transform = turret_xform
		var turret_inverse := Projection(turret_xform.affine_inverse())
		turret_paint.set_shader_parameter("to_local",turret_inverse)
		bustle_paint.set_shader_parameter("to_local",turret_inverse)
	_transforms_initialized = true

func material(color: Color, roughness := 0.85, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m

# ---- Batched geometry -------------------------------------------------------------------

func _add(frame: Node3D, mesh: Mesh, xform: Transform3D, mat: Material, tag := "") -> void:
	# Faceted custom geometry carries no UVs, so it batches apart from primitive meshes.
	var key := "%d:%d:%s" % [frame.get_instance_id(), mat.get_instance_id(), tag]
	if not _batches.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_batches[key] = {"st":st,"frame":frame,"mat":mat,"moving":{},"anatomy":false,"head":_fitting_head,"portrait":tag=="anatomy"}
	var batch: Dictionary = _batches[key]
	if _anatomy_active: batch.anatomy = true
	if cover_detail and not has_meta("cover_export_source") and (mesh is SphereMesh or mesh is CapsuleMesh):
		batch.poles = true
	batch.st.append_from(mesh,0,xform)
	if _running_bone > 0:
		for vertex in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			batch.moving[(xform*vertex).snapped(Vector3.ONE*0.00001)] = _running_bone

# The UV poles of Godot's rounded primitives collapse a half-quad at
# each longitude. Drop only these invisible faces, keeping the split
# vertices, normals, weights and UVs. Run after all Blender lookups.
func _trim_poles(arrays: Array) -> void:
	if arrays[Mesh.ARRAY_INDEX] == null: return
	var p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var at := 0
	for i in range(0,ids.size(),3):
		var a := p[ids[i]]
		var b := p[ids[i+1]]
		var c := p[ids[i+2]]
		if a==b or b==c or c==a: continue
		if at!=i:
			ids[at] = ids[i]
			ids[at+1] = ids[i+1]
			ids[at+2] = ids[i+2]
		at += 3
	ids.resize(at)
	arrays[Mesh.ARRAY_INDEX] = ids

func _cover_authored_batches(path := COVER_BLENDER_ASSET) -> Dictionary:
	if not cover_detail or has_meta("cover_export_source") or not FileAccess.file_exists(path):
		return {}
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK:
		return {}
	var asset = parser.data
	if not asset is Dictionary:
		return {}
	var schema = asset.get("schema",0)
	if not (schema is int or schema is float) or schema != 1:
		return {}
	var batches = asset.get("batches",{})
	return batches if batches is Dictionary else {}

func _cover_batch_selector(arrays: Array) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(var_to_bytes([arrays[Mesh.ARRAY_VERTEX],arrays[Mesh.ARRAY_NORMAL],arrays[Mesh.ARRAY_TEX_UV],arrays[Mesh.ARRAY_INDEX]]))
	return hash.finish().hex_encode()

func _authored_cover_mesh(source: Mesh, role: String, authored: Dictionary) -> Mesh:
	var arrays: Array = source.surface_get_arrays(0)
	var replacement = authored.get(_cover_batch_selector(arrays),{})
	if not replacement is Dictionary:
		return source
	var frame = replacement.get("frame","")
	if not frame is String or frame != role:
		return source
	var source_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var count = replacement.get("count",0)
	if not (count is int or count is float) or count != source_vertices.size():
		return source
	var positions = replacement.get("vertices",[])
	var normals = replacement.get("normals",[])
	if not positions is Array or not normals is Array:
		return source
	if positions.size() != source_vertices.size()*3 or normals.size() != positions.size():
		return source
	for components in [positions,normals]:
		for component in components:
			if not (component is int or component is float) or not is_finite(float(component)):
				return source
	var vertices := PackedVector3Array()
	var authored_normals := PackedVector3Array()
	for i in range(source_vertices.size()):
		var point := Vector3(positions[i*3],positions[i*3+1],positions[i*3+2])
		var normal := Vector3(normals[i*3],normals[i*3+1],normals[i*3+2])
		if point.distance_to(source_vertices[i]) > 0.01 or absf(normal.length()-1.0)>0.01:
			return source
		vertices.append(point)
		authored_normals.append(normal)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = authored_normals
	var refined := ArrayMesh.new()
	refined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return refined

# Match the fitted vertices and their topology, before the GPU packs the
# normals. Fallback portraits and unmatched surfaces stay fully exposed.
func _crew_relief(arrays: Array, bank: Dictionary) -> PackedByteArray:
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(arrays[Mesh.ARRAY_VERTEX].to_byte_array())
	if arrays[Mesh.ARRAY_INDEX] != null:
		digest.update(arrays[Mesh.ARRAY_INDEX].to_byte_array())
	var row: Dictionary = bank.get(digest.finish().hex_encode(),{})
	if row.is_empty(): return PackedByteArray()
	var access := Marshalls.base64_to_raw(row.access)
	if access.size()!=arrays[Mesh.ARRAY_VERTEX].size(): return PackedByteArray()
	if row.has("normal"):
		var raw := Marshalls.base64_to_raw(row.normal)
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in normals.size():
			var j := i*6
			normals[i] = Vector3(raw.decode_s16(j),raw.decode_s16(j+2),raw.decode_s16(j+4)).normalized()
		arrays[Mesh.ARRAY_NORMAL] = normals
	if row.has("bend"):
		var raw := Marshalls.base64_to_raw(row.bend)
		var bend := PackedFloat32Array()
		bend.resize(raw.size())
		for i in raw.size(): bend[i] = raw.decode_s8(i)/127.0
		arrays[Mesh.ARRAY_CUSTOM2] = bend
	baked_crew_surfaces += 1
	return access

# Both gloves and the object in their grasp share one pivot. Rotate the
# pair together rather than sliding the palms across the finger contacts.
const GRIP_CENTRE := Vector3(0.86,1.35,0.16)
const GRIP_TURN := 0.85

func _hand_contact() -> Transform3D:
	var turn := Basis(Vector3.RIGHT,0.033)*Basis(Vector3.BACK,-0.044)*Basis(Vector3.UP,-0.18)
	return Transform3D(turn,GRIP_CENTRE+Vector3(0.036,-0.033,-0.218)-turn*GRIP_CENTRE)

func _rest_glance() -> Basis:
	return Basis.from_euler(Vector3(-0.346,-0.777,-0.125))

# A sleeve is one continuous sewn surface. Use the actual rows of the
# Blender pattern as a bendy arm, so its lining, band and stitching follow
# the same wrist. Row zero belongs to the torso; its slot holds the glove.
class CoverSleeve:
	var first: int
	var centres := PackedVector3Array()
	var grain := PackedVector3Array()
	var unwind: Array[Basis] = []

	func _init(skin: Skin, count: int):
		first = skin.get_bind_count()
		for i in count:
			skin.add_bind(0,Transform3D(Basis.IDENTITY,BRACE if i==0 else CREW_LEAN[1]))

	func fit(rows: Array, lookup: Dictionary, points: PackedVector3Array) -> void:
		for row in rows:
			var centre := Vector3.ZERO
			for p in row: centre += points[lookup[p]]
			centres.append(centre/row.size())
			var a: Vector3 = points[lookup[row[0]]]-points[lookup[row[16]]]
			var b: Vector3 = points[lookup[row[8]]]-points[lookup[row[24]]]
			var axis := a.cross(b).normalized()
			var rotation := Basis.IDENTITY
			if not grain.is_empty():
				rotation = unwind[-1]*Basis(Quaternion(axis,grain[-1]))
			grain.append(axis)
			unwind.append(rotation)

	# With the shoulder and cuff fixed, bend a constant length of cloth
	# around a rounded elbow. A small radius lets the arm fold back on
	# itself at the ear without shearing the inside of the elbow flat.
	func pose(skin: Skin, body: Transform3D, hand: Transform3D, pole: Vector3, roll: Vector3, heel: Vector3, lift: float) -> void:
		skin.set_bind_pose(first,hand)
		var shoulder := body*centres[0]
		var cuff := hand*(centres[-1]+CREW_LEAN[1]-BRACE+heel)
		var palm := hand.basis*(-heel.normalized())
		var chord := cuff-shoulder
		var span := chord.length()
		var axis := chord/span
		var side := pole.slide(axis).normalized()
		# Ease into the tighter bend at the ear. A hard minimum here
		# snaps the shoulder forward as the hand comes away.
		const RADIUS := 0.106
		const BLEND := 0.018
		var allowed := span*0.46
		var knee := maxf(0.0,1.0-absf(allowed-RADIUS)/BLEND)
		var radius := minf(RADIUS,allowed)-0.25*BLEND*knee*knee
		const HALF := 0.263
		# Solve the half-span of the arc and its two tangent segments.
		var lo := 0.0
		var hi := PI*0.5
		for iteration in 17:
			var mid := (lo+hi)*0.5
			if radius*sin(mid)+(HALF-radius*mid)*cos(mid)>span*0.5: lo = mid
			else: hi = mid
		var angle := (lo+hi)*0.5
		var height := (HALF-radius*angle)*sin(angle)-radius*cos(angle)
		var turn := body.basis
		var root := turn*grain[0]
		var prev := root
		for i in range(1,centres.size()):
			var t := float(i)/(centres.size()-1)
			var length := HALF*(2.0*t-1.0)
			var bend := clampf(-length/radius,-angle,angle)
			var tangent := axis*cos(bend)+side*sin(bend)
			var at := (shoulder+cuff)*0.5+side*(height+radius*cos(bend))-axis*(radius*sin(bend))
			at += tangent*(length+radius*bend)
			var cap := minf(1.0,t*2.6)
			at += roll*(4.0*cap*pow(1.0-cap,1.6))
			# Parallel transport keeps the seam from flipping even when
			# the forearm and the original pattern point opposite ways.
			var next := root.lerp(tangent,smoothstep(0.0,0.333+0.155*lift,t)).normalized()
			next = next.lerp(palm,0.46*smoothstep(0.718,1.0,t)).normalized()
			turn = Basis(Quaternion(prev,next))*turn
			prev = next
			var basis := turn*unwind[i]
			skin.set_bind_pose(first+i,Transform3D(basis,at-basis*centres[i]))

var _sleeves: Array[CoverSleeve] = []
var _chief_wrist := -1
var _adjusting := false
const ARM_STEPS := 32

func _near_palm(p: Vector3) -> bool:
	return p.distance_squared_to(CREW_HANDS[1][0]) < p.distance_squared_to(CREW_HANDS[1][1])

# Keep the sculpt, packed relief and portrait UVs in Blender bind space.
# One shared skin retargets the crew into the painted crouch. Both head
# joints follow their collars, so a glance still pivots about the neck.
func _braced_skin() -> Skin:
	var turn := [Basis.from_euler(Vector3(-0.463,0.202,-0.061)),
		_rest_glance()]
	var skin := crew_rig.create_skin_from_rest_transforms()
	# The original anchors stay on the stationary parent. The loader's
	# two additional chains run from the moving shoulders to the palms.
	skin.set_bind_pose(0,Transform3D(Basis.IDENTITY,BRACE))
	for offset in CREW_LEAN: skin.add_bind(0,Transform3D(Basis.IDENTITY,offset))
	skin.add_bind(0,_hand_contact())
	_chief_wrist = skin.get_bind_count()
	skin.add_bind(0,_hand_contact())
	for row in ARM_STEPS+1:
		skin.add_bind(0,Transform3D(Basis.IDENTITY,CREW_LEAN[0]))
	_sleeves.resize(2)
	for panel in _tailor_panels:
		if not panel.yoke and panel.rows[0][0].x<0.0:
			_sleeves[0 if panel.left else 1] = CoverSleeve.new(skin,panel.rows.size())
	for person in 2:
		var torso := 1+person*2
		var neck := torso+1
		var bind := skin.get_bind_pose(torso)
		var pivot := crew_rig.get_bone_rest(neck)
		# Bind the resting posture here so a zero pose restores the crouch.
		var posture: Vector3 = CREW_LEAN[person]
		if person==1: posture += LOW_SEAT
		pivot.origin += posture
		pivot.origin += Vector3(0.006,-0.009,-0.021) if person==0 else Vector3(0.011,-0.02,0.007)
		crew_rig.set_bone_rest(neck,pivot)
		crew_rig.reset_bone_pose(neck)
		skin.set_bind_pose(torso,bind*Transform3D(Basis.IDENTITY,posture))
		skin.set_bind_pose(neck,Transform3D(turn[person],Vector3.ZERO)*skin.get_bind_pose(neck))
	return skin

var _joint_texture: ImageTexture
var _joint_rows: Image
var _pose_sources: Dictionary = {}
var _pose_batches: Array[Dictionary] = []
var _using_rows := false

# Small rigid details use the same opaque surface as their standard material.
const BOUND_TRIM := """shader_type spatial;""" + MENU_POSE + """
uniform vec3 pigment : source_color;
uniform float scuff;
uniform float exposed;
uniform bool brushed;
void vertex(){
 menu_pose(VERTEX,NORMAL,BONE_INDICES,BONE_WEIGHTS);
}
void fragment(){
 ALBEDO=pigment*(brushed ? COLOR.rgb : vec3(1.0));
 ROUGHNESS=scuff;
 METALLIC=exposed;
}"""

func _prepare_rows() -> void:
	var trim := Shader.new()
	trim.code = BOUND_TRIM
	var rows := 0
	for node: MeshInstance3D in find_children("*","MeshInstance3D",true,false):
		if node.skin == null: continue
		var rig := node.get_node(node.skeleton) as Skeleton3D
		if rig != crew_rig and rig != running_rig: continue
		for i in node.mesh.get_surface_count():
			var surface := node.get_active_material(i)
			var mat := surface as ShaderMaterial
			if surface is StandardMaterial3D:
				mat = ShaderMaterial.new()
				mat.shader = trim
				mat.set_shader_parameter("pigment",surface.albedo_color)
				mat.set_shader_parameter("scuff",surface.roughness)
				mat.set_shader_parameter("exposed",surface.metallic)
				mat.set_shader_parameter("brushed",surface.vertex_color_use_as_albedo)
			elif mat and mat.shader == _shared_cloth_shader:
				if _shared_crew_cloth_shader == null:
					_shared_crew_cloth_shader = Shader.new()
					_shared_crew_cloth_shader.code = CREW_CLOTH_SHADER
				mat.shader = _shared_crew_cloth_shader
			elif not mat or (mat.shader not in [_shared_crew_cloth_shader,_shared_skin_shader,_shared_tread_shader] and not mat.has_meta("eyewear")):
				# Shared body paint also appears on stationary meshes.
				continue
			if not _pose_sources.has(rig):
				_pose_sources[rig] = {"skin":node.skin,"first":rows}
				rows += node.skin.get_bind_count()
			_pose_batches.append({"node":node,"path":node.skeleton,"index":i,"original":node.material_override,
				"mat":mat,"first":_pose_sources[rig].first})
	if rows>0:
		_joint_rows = Image.create(3,rows,false,Image.FORMAT_RGBAF)
		_joint_texture = ImageTexture.create_from_image(_joint_rows)

func _bind_rows(active: bool) -> void:
	if _using_rows==active or RenderingServer.get_current_rendering_method()!="gl_compatibility": return
	if not _joint_texture: _prepare_rows()
	if not _joint_texture: return
	_using_rows = active
	if active: _upload_rows()
	for batch in _pose_batches:
		var node: MeshInstance3D = batch.node
		node.skeleton = NodePath("") if active else batch.path
		batch.mat.set_shader_parameter("first_joint",batch.first if active else -1)
		batch.mat.set_shader_parameter("joint_rows",_joint_texture if active else null)
		if batch.original:
			node.material_override = batch.mat if active else batch.original
		else:
			node.set_surface_override_material(batch.index,batch.mat if active else null)

func _upload_rows() -> void:
	for rig: Skeleton3D in _pose_sources:
		var source: Dictionary = _pose_sources[rig]
		var skin: Skin = source.skin
		for i in skin.get_bind_count():
			var t := rig.get_bone_global_pose(skin.get_bind_bone(i))*skin.get_bind_pose(i)
			var j: int = source.first+i
			_joint_rows.set_pixel(0,j,Color(t.basis.x.x,t.basis.y.x,t.basis.z.x,t.origin.x))
			_joint_rows.set_pixel(1,j,Color(t.basis.x.y,t.basis.y.y,t.basis.z.y,t.origin.y))
			_joint_rows.set_pixel(2,j,Color(t.basis.x.z,t.basis.y.z,t.basis.z.z,t.origin.z))
	_joint_texture.update(_joint_rows)

func _commit() -> void:
	var portrait_bytes := PackedByteArray()
	var studio := {}
	var plate: ImageTexture
	if crew_rig != null and FileAccess.file_exists(PORTRAITS):
		var bytes := FileAccess.get_file_as_bytes(PORTRAITS)
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		digest.update(bytes)
		if digest.finish().hex_encode() == PORTRAIT_SHA:
			# PORTRAIT_SHA pins all slices below to this exact export. Keep the
			# sculpts encoded until their batch; never expand the full JSON plus
			# the PNG and both geometry streams together.
			portrait_bytes = bytes
			studio.tailoring = JSON.parse_string(bytes.slice(9573227,10572544).get_string_from_utf8())
			studio.relief = JSON.parse_string(bytes.slice(10572554,11245985).get_string_from_utf8())
			# One mip chain shared by both portraits and every garment. The
			# digest covers the packed plate, UVs and sculpt data as a unit.
			var image := Image.new()
			if image.load_png_from_buffer(Marshalls.base64_to_raw(bytes.slice(5916045,9573213).get_string_from_ascii())) == OK:
				image.generate_mipmaps()
				plate = ImageTexture.create_from_image(image)
				_portrait_skin = _braced_skin()
				_gloves.set_shader_parameter("glove_turn",_hand_contact().basis)
	var authored := _cover_authored_batches()
	# Fixed cuff and hand anchors precede the articulated sleeve rows.
	# The regular skeleton stays unchanged.
	var first_cuff := crew_rig.get_bone_count() if _portrait_skin else 0
	var grip := first_cuff+CREW_LEAN.size() if _portrait_skin else 0
	var shirts := {}
	for entry in _batches.values():
		var node := MeshInstance3D.new()
		var original: Mesh = entry.st.commit()
		entry.st = null
		node.mesh = original
		if not authored.is_empty():
			var role := "hull" if entry.frame == self else ("turret" if entry.frame == turret_root or entry.frame == _far_portrait else ("barrel" if entry.frame == barrel else "crew"))
			node.mesh = _authored_cover_mesh(original,role,authored)
			if node.mesh != original:
				node.set_meta("blender_source_batch",_cover_batch_selector(original.surface_get_arrays(0)))
				authored_cover_batches += 1
		if entry.frame==turret_root and entry.mat==dark: _seat_coax(node)
		node.material_override = entry.mat
		# The box shows him in a plain white shirt. Between two raised hands the black vest
		# read as a box he was holding, so it and its webbing stay fitted but unseen.
		node.visible = not (entry.mat.has_meta("outer_layer") or entry.mat.has_meta("webbing") or entry.mat.has_meta("cap"))
		if entry.frame==crew and entry.mat==dark and not entry.anatomy:
			_chest_guard = node
		if _portrait_skin and entry.mat.has_meta("hand_contact"):
			node.transform = _hand_contact()
		entry.frame.add_child(node)
		# Add runtime skin weights after matching the unchanged Blender buffers.
		# Working if all authored batches still match and the rest pose is exact.
		var rig: Skeleton3D = crew_rig if entry.anatomy else running_rig
		if rig != null and (entry.anatomy or not entry.moving.is_empty()):
			var arrays: Array = node.mesh.surface_get_arrays(0)
			var pattern: PackedVector3Array = original.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var source := pattern
			if entry.head:
				_fit_headwear(arrays,entry.mat.has_meta("chin_webbing"),entry.mat.has_meta("eyewear"))
			if entry.anatomy and not studio.is_empty():
				# The lining, shell and seams have different index streams.
				# Fit each only to the exact rest geometry used in Blender.
				var digest := HashingContext.new()
				digest.start(HashingContext.HASH_SHA256)
				digest.update(arrays[Mesh.ARRAY_VERTEX].to_byte_array())
				if arrays[Mesh.ARRAY_INDEX] != null:
					digest.update(arrays[Mesh.ARRAY_INDEX].to_byte_array())
				var fit: Dictionary = studio.tailoring.get(digest.finish().hex_encode(),{})
				if not fit.is_empty():
					arrays[Mesh.ARRAY_VERTEX] = _studio_vectors(fit.position)
					arrays[Mesh.ARRAY_NORMAL] = _studio_vectors(fit.normal)
					source = arrays[Mesh.ARRAY_VERTEX]
					tailored_crew_surfaces += 1
			var lid_fit := []
			var pose_delta := PackedFloat32Array()
			if entry.mat == _gloves or entry.portrait:
				var sculpt := {}
				if not portrait_bytes.is_empty():
					var payload := portrait_bytes.slice(8,4310426) if entry.portrait else portrait_bytes.slice(4310435,5916031)
					sculpt = JSON.parse_string(payload.get_string_from_utf8())
				if not sculpt.is_empty() and node.get_meta("blender_source_batch","") == sculpt.basis:
					arrays = _studio_surface(sculpt)
					source = arrays[Mesh.ARRAY_VERTEX]
					pose_delta = Marshalls.base64_to_raw(sculpt.lid if entry.portrait else sculpt.curl).to_float32_array()
					if entry.portrait:
						for mat in _eyes: mat.set_shader_parameter("studio_face",true)
					sculpted_crew_surfaces += 1
			elif entry.head and entry.mat is ShaderMaterial and _eyes.has(entry.mat) and entry.mat != _eyes[0] and _eyes[0].get_shader_parameter("studio_face"):
				# Fit the existing corneas under the new orbital shelf.
				var eyes: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				for i in eyes.size():
					eyes[i] += _loader_portrait.basis*Vector3(0,-0.012,0.003)
				source = eyes
				arrays[Mesh.ARRAY_VERTEX] = eyes
			elif entry.anatomy and not entry.head and entry.mat is ShaderMaterial and entry.mat.shader == _shared_skin_shader:
				# The bake used a spherical fit that also caught part of the
				# neck. Preserve its lookup positions but recess only the lids.
				var lids: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var seated := lids.duplicate()
				var frame := _loader_portrait.affine_inverse()
				for i in lids.size():
					if lids[i].x < 0.0 and lids[i].distance_to(_loader_portrait.origin) < 0.10:
						lids[i] -= _loader_portrait.basis.z*0.019
						if (frame*seated[i]).z>0.044: seated[i] = lids[i]
				arrays[Mesh.ARRAY_VERTEX] = lids
				if plate:
					lid_fit = arrays.duplicate()
					lid_fit[Mesh.ARRAY_VERTEX] = seated
					lid_fit[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL].duplicate()
			if entry.anatomy and plate != null:
				_fit_cast(arrays,source,entry.head,entry.mat==_gloves)
			var bones := PackedInt32Array()
			var weights := PackedFloat32Array()
			var bind_pos := PackedFloat32Array()
			var access := PackedByteArray()
			var cuffs := PackedFloat32Array()
			if entry.anatomy:
				bind_pos.resize(source.size()*4)
				if studio.has("relief"): access = _crew_relief(arrays,studio.relief)
				if not lid_fit.is_empty():
					_fit_cast(lid_fit,source,false,false)
					arrays[Mesh.ARRAY_VERTEX] = lid_fit[Mesh.ARRAY_VERTEX]
				if not pose_delta.is_empty():
					_ease_sculpt(arrays,entry.portrait,source)
				if _portrait_skin and entry.mat.has_meta("sleeves"):
					var seams := _tailor_shirt(arrays,pattern,source,entry.mat,shirts)
					source = seams.bind
					cuffs = seams.cuffs
				if _portrait_skin and (entry.mat.has_meta("outer_layer") or entry.mat.has_meta("yoke")):
					# Keep the vest, seams and shoulder patches on the same
					# sloped shoulder, with clearance for the shirt beneath.
					var outer: bool = entry.mat.has_meta("outer_layer")
					var cloth: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
					for j in cloth.size():
						var p := source[j]
						cloth[j] += _shoulder_fit(p)
						if entry.mat.has_meta("cap") and p.x>0.76:
							# The upper sleeve rolls over the armhole from
							# shoulder to bicep, with a soft underarm tuck.
							var ease := clampf((1.453-p.y)/0.128,0.0,1.0)
							var round_top := smoothstep(1.395,1.459,p.y)
							cloth[j] += Vector3(0.027-0.014*ease,-0.108*ease-0.008*round_top,-0.03-0.145*ease)
							cloth[j].x += (p.x-0.875)*(0.12+0.43*ease-0.37*round_top)
						if outer:
							var axis: Vector3 = p-CREW_HIPS[0]
							axis -= axis.project(Vector3(0.025,0.445,-0.05))
							# Allow for the thickness of the folded shirt at the
							# armhole and keep the webbing seated over the vest.
							cloth[j] += axis*(0.046+0.13*smoothstep(1.096,1.324,p.y))*(1.0-0.75*smoothstep(0.795,0.909,p.x))
					_carry_normals(arrays,arrays[Mesh.ARRAY_VERTEX],cloth)
			var throat: bool = entry.mat is ShaderMaterial and entry.mat.shader==_shared_skin_shader
			var idx := 0
			for point in source:
				if entry.anatomy:
					var person := 0 if point.x > 0.0 else 1
					# Keep both entire torsos on their own hips. In the deep
					# crouch, blending the waist to a fixed root folds the shirt
					# inside out. Only sleeves can inherit a wrist contact.
					var blend := Vector2(1.0,0.0)
					if entry.head:
						blend.y = 1.0
					elif not _portrait_skin:
						blend = crew_weights(point,person)
					elif entry.mat == _gloves:
						blend.x = 0.0
					elif person==0 and not cuffs.is_empty():
						blend.x = 1.0-cuffs[idx]
					elif throat:
						blend.y = crew_weights(point,person).y
					var anchor := grip if cuffs.is_empty() else first_cuff+person
					if _portrait_skin and person==0:
						if entry.mat==_gloves and point.distance_squared_to(CREW_HANDS[0][0])<point.distance_squared_to(CREW_HANDS[0][1]):
							anchor = _chief_wrist
						elif not cuffs.is_empty() and cuffs[idx]>0.0:
							var row: float = _sleeve_rows.get(pattern[idx],0.0)
							if row==0.0 and pattern[idx].distance_to(CREW_HANDS[0][0])<0.086: row = 1.0
							if row>0.0: anchor = _chief_wrist+1+roundi(row*ARM_STEPS)
					var wrist := 1.0-blend.x if _portrait_skin and (person==0 or not cuffs.is_empty()) else 0.0
					var fixed := 0
					if _portrait_skin and person==1:
						if entry.mat==_gloves:
							fixed = _sleeves[0 if _near_palm(point) else 1].first
						elif not cuffs.is_empty() and cuffs[idx]!=0.0:
							var arm := _sleeves[0 if cuffs[idx]>0.0 else 1]
							fixed = arm.first+roundi(absf(cuffs[idx])*(arm.centres.size()-1))
							blend.x = 0.0
					bones.append_array(PackedInt32Array([fixed,1+person*2,2+person*2,anchor]))
					weights.append_array(PackedFloat32Array([1.0-blend.x-wrist,blend.x*(1.0-blend.y),blend.x*blend.y,wrist]))
					bind_pos[idx*4] = point.x
					bind_pos[idx*4+1] = point.y
					bind_pos[idx*4+2] = point.z
					bind_pos[idx*4+3] = 1.0 if access.is_empty() else access[idx]/255.0
				else:
					bones.append_array(PackedInt32Array([entry.moving.get(point.snapped(Vector3.ONE*0.00001),0),0,0,0]))
					weights.append_array(PackedFloat32Array([1.0,0.0,0.0,0.0]))
				idx += 1
			arrays[Mesh.ARRAY_BONES] = bones
			arrays[Mesh.ARRAY_WEIGHTS] = weights
			var surface_flags := 0
			if entry.anatomy:
				arrays[Mesh.ARRAY_CUSTOM0] = bind_pos
				surface_flags = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
				if arrays[Mesh.ARRAY_CUSTOM2] != null:
					surface_flags |= Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT
				if not pose_delta.is_empty():
					arrays[Mesh.ARRAY_CUSTOM1] = pose_delta
					surface_flags |= Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
				if node.material_override is ShaderMaterial:
					var sm: ShaderMaterial = node.material_override
					if sm.shader == _shared_cloth_shader or sm.shader == _shared_skin_shader:
						if sm.shader == _shared_cloth_shader and not _uniforms.has(sm):
							_uniforms.append(sm)
						sm.set_shader_parameter("use_bind_pos",1.0)
						if plate != null:
							sm.set_shader_parameter("field_plate",plate)
							sm.set_shader_parameter("has_plate",true)
					elif sm.has_meta("eyewear") and plate != null:
						sm.set_shader_parameter("field_plate",plate)
						sm.set_shader_parameter("has_plate",true)
						sm.set_shader_parameter("frame",Projection(_commander_portrait.affine_inverse()))
			elif entry.mat is ShaderMaterial and entry.mat.shader == _shared_tread_shader:
				# A stable grain offset per shoe, even as it rounds the wheels.
				var offsets := PackedFloat32Array()
				offsets.resize(source.size())
				for i in offsets.size():
					offsets[i] = bones[i*4]*1.731
				arrays[Mesh.ARRAY_CUSTOM0] = offsets
				surface_flags = Mesh.ARRAY_CUSTOM_R_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
			if entry.has("poles"): _trim_poles(arrays)
			var skinned := ArrayMesh.new()
			skinned.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},surface_flags)
			node.mesh = skinned
			if not entry.anatomy and _space_shoes(arrays,bones):
				# Keep the original stationary mesh when leaving the cover.
				var moving := ArrayMesh.new()
				moving.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},surface_flags)
				_cover_panels.append({"node":node,"original":skinned,"rounded":moving})
				node.mesh = moving
			node.skin = _portrait_skin if entry.anatomy and _portrait_skin != null else rig.create_skin_from_rest_transforms()
			node.skeleton = node.get_path_to(rig)
			# Joint-texture poses bypass the skeleton bounds. Include the
			# full duck and lean so a tight crop cannot cull a visible cap.
			node.extra_cull_margin = 0.64 if entry.anatomy else 8.0
		elif entry.has("poles") and not node.has_meta("blender_source_batch"):
			var arrays := original.surface_get_arrays(0)
			_trim_poles(arrays)
			var trimmed := ArrayMesh.new()
			trimmed.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			node.mesh = trimmed
	_batches.clear()
	_sleeve_rows.clear()
	_tailor_panels.clear()
	_collar_pattern.clear()
	_shoe_rebind.clear()

# The coaxial gun fires from the gunner's side, the tank's right. The port was drawn on the
# left; move it after the Blender lookup and keep the key of the mesh as it was exported.
func _seat_coax(node: MeshInstance3D) -> void:
	var arrays: Array = node.mesh.surface_get_arrays(0)
	node.set_meta("cover_key",_cover_batch_selector(arrays))
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in points.size():
		if absf(points[i].x+0.34)<0.04 and absf(points[i].y-0.59)<0.04 and absf(points[i].z+1.79)<0.035: points[i].x += 0.68
	arrays[Mesh.ARRAY_VERTEX] = points
	var seated := ArrayMesh.new()
	seated.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	node.mesh = seated

# The Blender batches are keyed to the original sample points. Move each
# rigid island to its evenly spaced rest frame only after matching the mesh.
func _space_shoes(arrays: Array, bones: PackedInt32Array) -> bool:
	var changed := false
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in points.size():
		var bone := bones[i*4]
		if not _shoe_rebind.has(bone): continue
		changed = true
		var shift: Transform3D = _shoe_rebind[bone]
		points[i] = shift*points[i]
		normals[i] = shift.basis*normals[i]
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	return changed

# Blender studio export. The fingerprint above covers both vertex streams and
# topology; the original Blender batch selector additionally binds the rig pose.
func _studio_vectors(encoded: String) -> PackedVector3Array:
	var values := Marshalls.base64_to_raw(encoded).to_float32_array()
	var vectors := PackedVector3Array()
	vectors.resize(values.size()/3)
	for i in vectors.size():
		vectors[i] = Vector3(values[i*3],values[i*3+1],values[i*3+2])
	return vectors

# Sculpt in rest space. Keep the original landmark positions for the cloth
# and portrait shaders so that colour, lids and seam lines follow the mesh.
# The relief bake matches this exact rest pose; direct glances through
# the neck joints in _braced_skin() so that all 30 surfaces still bind.
func _fit_cast(arrays: Array, bind: PackedVector3Array, rigid_head: bool, glove: bool) -> void:
	# Packed arrays alias the bind stream on the Blender batches.
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in vertices.size():
		var p := bind[i]
		var person := 0 if p.x>0.0 else 1
		var neck: Vector3 = CREW_NECKS[person]
		var head := 1.0 if rigid_head else crew_weights(p,person).y
		var tilt: Basis = _cast_turn[person]
		var reach := vertices[i]-neck
		var high: Vector3 = CAST_RAISE[person]
		var crown: Vector3 = neck+high+tilt*reach*CAST_SCALE
		var hands: Array = CREW_HANDS[person]
		var near_hand: Vector3 = hands[0] if p.distance_squared_to(hands[0]) < p.distance_squared_to(hands[1]) else hands[1]
		var wrist := 1.0 if glove else 1.0-smoothstep(0.065,0.19,p.distance_to(near_hand))
		var chest := smoothstep(0.99,1.35,p.y)
		var shift := high*chest
		if person==0: shift.y += 0.013*chest
		shift.x += (p.x-neck.x)*0.16*chest
		# Raise one shoulder and soften the other. Keep the cuffs attached.
		shift.y += (p.x-neck.x)*(0.058 if person==0 else -0.14)*chest
		var palm := Vector3(0,-0.006,0) if person==0 else Vector3.ZERO
		var body := vertices[i]+shift.lerp(palm+(vertices[i]-near_hand)*0.15,wrist)
		vertices[i] = body.lerp(crown,head)
		normals[i] = normals[i].lerp(tilt*normals[i],head).normalized()
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals

# Two pinches in the SHA-bound portrait sculpt, under the jaw and in
# the glove fold. Relax just their one-rings after the relief lookup.
# PORTRAIT_SHA pins these triangle ordinals and the closed index stream.
func _ease_sculpt(arrays: Array, face: bool, pattern: PackedVector3Array) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var start := (11217 if face else 6281)*3
	var fitted := points.duplicate()
	for i in ids.slice(start,start+3):
		var at := ids.find(i)
		var total := Vector3.ZERO
		var count := 0
		while at>=0:
			# One outgoing edge per neighbour on a closed manifold.
			var next := at-2 if at%3==2 else at+1
			total += points[ids[next]]
			count += 1
			at = ids.find(i,at+1)
		fitted[i] = points[i].lerp(total/count,0.38 if face else 0.45)
	if not face:
		# The old crouch hid the web of the thumb and little finger. Ease
		# those two folds once in bind space, clear of the contact pads.
		var seams := {}
		var weights := {}
		for i in points.size():
			var p: Vector3 = pattern[i]-CREW_HANDS[1][0]
			if p.length_squared()>0.01: continue
			var side := 0.775*p.x-0.632*p.z
			var back := 0.632*p.x+0.775*p.z
			var weight := smoothstep(0.01,0.03,absf(side))*(1.0-smoothstep(0.009,0.028,absf(back)))
			if weight>0.0:
				seams[i] = []
				weights[i] = 0.44*weight
		for i in ids.size():
			if seams.has(ids[i]):
				seams[ids[i]].append(ids[i-2 if i%3==2 else i+1])
		var before := fitted.duplicate()
		for pass_idx in 6:
			var source := fitted.duplicate()
			for i: int in seams:
				var centre := Vector3.ZERO
				for j: int in seams[i]: centre += source[j]
				fitted[i] = source[i].lerp(centre/seams[i].size(),weights[i])
		_carry_normals(arrays,before,fitted)
	arrays[Mesh.ARRAY_VERTEX] = fitted

func _studio_surface(data: Dictionary) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _studio_vectors(data.position)
	arrays[Mesh.ARRAY_NORMAL] = _studio_vectors(data.normal)
	arrays[Mesh.ARRAY_INDEX] = Marshalls.base64_to_raw(data.index).to_int32_array()
	var dye := Marshalls.base64_to_raw(data.colour)
	var colors := PackedColorArray()
	colors.resize(arrays[Mesh.ARRAY_VERTEX].size())
	for i in colors.size():
		colors[i] = Color8(dye[i*4],dye[i*4+1],dye[i*4+2],dye[i*4+3])
	arrays[Mesh.ARRAY_COLOR] = colors
	var uv := Marshalls.base64_to_raw(data.uv).to_float32_array()
	var coords := PackedVector2Array()
	coords.resize(colors.size())
	for i in coords.size():
		coords[i] = Vector2(uv[2*i],uv[2*i+1])
	arrays[Mesh.ARRAY_TEX_UV] = coords
	return arrays

# Roll the front lip up off the eyes, tapering to zero at the ear cups.
# Do this in portrait space after the original mesh and normals have been
# matched. The soft falloff carries the bound trim and seams with the shell.
func _fit_headwear(arrays: Array, webbing: bool, eyewear: bool) -> void:
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if webbing:
		var portrait := _commander_portrait if positions[0].x > 0.0 else _loader_portrait
		var local := portrait.inverse()
		for i in positions.size():
			var jaw := local*positions[i]
			if absf(jaw.x) > 0.105 or jaw.y > -0.062: continue
			var fit := smoothstep(0.062,0.098,-jaw.y)
			jaw.x *= 1.0+fit*0.065
			jaw.y -= fit*0.003
			jaw.z += fit*0.006
			positions[i] = portrait*jaw
	# Fit the boom below the lip and keep it clear of the animated cheeks.
	# Restrict the adjustment to the capsule and its lead. Use the same
	# portrait coordinates on both characters before bone weights are added.
	for i in positions.size():
		var commander := positions[i].x > 0.0
		var portrait := _commander_portrait if commander else _loader_portrait
		var p := portrait.inverse()*positions[i]
		if p.y < -0.047 and p.z > 0.045 and p.x > 0.0:
			var drop := smoothstep(0.051,0.108,p.z)*(1.0-smoothstep(0.048,0.124,p.x))
			p.x += 0.017*drop
			p.y -= 0.014*drop
			p.z -= 0.009*drop
		if eyewear and commander and p.z > 0.070 and absf(p.y) < 0.034:
			# Narrow the wrap at the temples, leaving the crown untouched.
			var wrap := smoothstep(0.070,0.095,p.z)*(1.0-smoothstep(0.018,0.032,p.y))
			p.x *= 1.0-0.14*wrap
		if not commander:
			var radius := (p+Vector3(0,0,0.016)).length()
			var lip := smoothstep(0.111,0.128,radius)*smoothstep(-0.012,0.014,p.y)
			var rise := smoothstep(0.008,0.116,p.z)*(1.0-smoothstep(0.045,0.146,p.y))
			p.y += 0.024*lip*rise
		positions[i] = portrait*p
	arrays[Mesh.ARRAY_VERTEX] = positions

func _new_motion_rig(parent: Node3D, label: String) -> Skeleton3D:
	var rig := Skeleton3D.new()
	rig.name = label
	parent.add_child(rig)
	rig.add_bone("Fixed")
	rig.set_bone_rest(0,Transform3D.IDENTITY)
	rig.reset_bone_pose(0)
	return rig

func _motion_bone(rig: Skeleton3D, rest: Transform3D, label: String, parent := 0) -> int:
	var bone := rig.add_bone(label)
	rig.set_bone_parent(bone,parent)
	rig.set_bone_rest(bone,rest)
	rig.reset_bone_pose(bone)
	return bone

func _wheel_bone(at: Vector3, radius: float) -> void:
	if running_rig == null: return
	_running_bone = _motion_bone(running_rig,Transform3D(Basis(),at),"Wheel%d" % _running_parts.size())
	_running_parts.append({"bone":_running_bone,"radius":radius})

# A raised yoke slopes down towards the elbow. Anchor it at the
# neckline and fade it out before the glove and the lower chest.
static func _shoulder_fit(p: Vector3) -> Vector3:
	var height := smoothstep(1.341,1.47,p.y)
	var across := 1.0-smoothstep(0.159,0.31,absf(p.x-0.74))
	var shoulder := smoothstep(0.027,0.098,absf(p.x-0.744))
	shoulder *= 1.0-smoothstep(0.116,0.239,absf(p.z-0.414))
	# The shirt falls from the collar rather than standing up at
	# the shoulders. The vest and the stitched yoke share this arc.
	var edge := smoothstep(0.061,0.217,absf(p.x-0.742))
	var far := 1.0-smoothstep(0.50,0.688,p.x)
	var lift := smoothstep(0.789,0.84,p.x)*(1.0-smoothstep(0.865,0.956,p.x))
	return Vector3(-0.004+0.059*far,0.012+shoulder*(0.045-0.063*edge)-0.038*far+0.024*lift,-0.013)*height*across

# The two sides were tailored independently in Blender. Keep their own
# dye and occlusion, but share the sewn surface, weights and breathing
# coordinates. Even 1 mm of drift lets the lining glint through a fold.
func _tailor_shirt(arrays: Array, pattern: PackedVector3Array, source: PackedVector3Array, mat: Material, shirts: Dictionary) -> Dictionary:
	if mat.has_meta("lining_for"):
		var shell: Dictionary = shirts.get(mat.get_meta("lining_for"),{})
		if not shell.is_empty():
			var start: int = shell.pattern.find(pattern[0])
			var end := start+pattern.size()
			if start>=0 and shell.pattern.slice(start,end)==pattern:
				arrays[Mesh.ARRAY_VERTEX] = shell.vertices.slice(start,end)
				var back: PackedVector3Array = shell.normals.slice(start,end)
				for i in back.size(): back[i] = -back[i]
				arrays[Mesh.ARRAY_NORMAL] = back
				return {"bind":shell.bind.slice(start,end),"cuffs":shell.cuffs.slice(start,end)}
	var cuffs := _fit_sleeves(arrays,pattern,mat is ShaderMaterial)
	if mat.has_meta("folded_collar"):
		_turn_collar(arrays,pattern)
		shirts[mat] = {"pattern":pattern,"bind":source,"cuffs":cuffs,
			"vertices":arrays[Mesh.ARRAY_VERTEX],"normals":arrays[Mesh.ARRAY_NORMAL]}
	return {"bind":source,"cuffs":cuffs}

# Follow the stitched rows, not distance from the palm. At the closest
# point the cloth of the chest sits almost against the near cuff. Fitting
# them together pulls a deep crease through both layers of the shirt.
func _fit_sleeves(arrays: Array, pattern: PackedVector3Array, fabric: bool) -> PackedFloat32Array:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
	var contact := _hand_contact()
	var cuffs := PackedFloat32Array()
	cuffs.resize(points.size())
	for i in points.size():
		var p := pattern[i]
		var person := 0 if p.x > 0.0 else 1
		if person==0: points[i] += _shoulder_fit(p)
		var row: float = _sleeve_rows.get(p,0.0)
		var phase := absf(row)
		if phase == 0.0:
			# Only the separate folded band and its stitching lie
			# inside the cuff radius outside the sewn surface.
			if minf(p.distance_to(CREW_HANDS[person][0]),p.distance_to(CREW_HANDS[person][1])) > 0.086: continue
			phase = 1.0
		var weight := smoothstep(0.54,0.94,phase)
		var end: Vector3 = contact*points[i] if person==0 else points[i]+BRACE
		var elbow := smoothstep(0.09,0.51,phase)
		if person==0:
			var bend := Vector3(0.035,-0.044,-0.173) if row>0.0 else Vector3(-0.029,-0.081,-0.161)
			points[i] += bend*elbow
			if row>0.0:
				# Taper into the elbow and shorten the light side of the
				# forearm. Keep the wrist itself on its contact.
				var pinch := smoothstep(0.23,0.48,phase)
				points[i].x -= (p.x-0.96)*0.18*pinch
				points[i].y += 0.031*pinch*smoothstep(0.525,0.69,phase)
		points[i] = points[i].lerp(end-CREW_LEAN[person],weight)
		if person==0:
			# Spread the turn over the upper arm and forearm, leaving the
			# elbow fold intact. The far arm takes up the pull earlier.
			# Keep this separate from the rest fit and the fixed wrist.
			var near := row>0.0
			var upper := smoothstep(0.23,0.48,phase) if near else smoothstep(0.06,0.42,phase)
			cuffs[i] = lerpf(weight,upper,0.62 if near else 0.74)
		else:
			# Signed row of the moving sleeve, with the band on the last row.
			cuffs[i] = row if row!=0.0 else (1.0 if _near_palm(p) else -1.0)
	if fabric: _drape_panels(pattern,points)
	_carry_normals(arrays,arrays[Mesh.ARRAY_VERTEX],points,fabric)
	if fabric and pattern[0].x<0.0:
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in cuffs.size():
			var t := absf(cuffs[i])
			var ease := smoothstep(0.10,0.33,t)*(1.0-smoothstep(0.82,1.0,t))
			if ease==0.0: continue
			var arm := _sleeves[0 if cuffs[i]>0.0 else 1]
			var k := roundi(t*(arm.centres.size()-1))
			# Ease out the old elbow's baked pinch before bending it again.
			var radial := (points[i]-arm.centres[k]).slide(arm.grain[k]).normalized()
			normals[i] = normals[i].lerp(radial,0.75*ease).normalized()
		arrays[Mesh.ARRAY_NORMAL] = normals
	return cuffs

# Fair the cloth along the sewn grain in the new pose, leaving the
# armhole, wrist, darts and the radial folds of each cross-section intact.
# Use the original pattern to pair the shell and its independently indexed lining.
func _drape_panels(pattern: PackedVector3Array, points: PackedVector3Array) -> void:
	var lookup := {}
	# The folded collar duplicates one neck-hem point later in the batch.
	# Keep the first index here, which belongs to the continuous yoke.
	for i in pattern.size():
		if not lookup.has(pattern[i]): lookup[pattern[i]] = i
	for panel in _tailor_panels:
		var rows: Array = panel.rows
		if not lookup.has(rows[0][0]): continue
		var end := rows.size()-1
		for col in rows[0].size():
			var strand := PackedVector3Array()
			for r in range(end+1):
				var p := points[lookup[rows[r][col]]]
				var t := float(r)/end
				if not panel.yoke:
					var flex := smoothstep(0.27,0.49,t)*(1.0-smoothstep(0.52,0.83,t))
					var gather := smoothstep(0.0,0.23,t)*(1.0-smoothstep(0.23,0.56,t))
					if p.x>0.0:
						p.y -= (0.064 if panel.near else 0.048)*flex
						if panel.near:
							p += Vector3(0.048,0.0,0.054)*gather*(1.0-smoothstep(0.875,1.032,p.x))
							p.z -= 0.039*gather*smoothstep(0.995,1.068,p.x)
							p.x += 0.026*flex*smoothstep(0.43,0.62,t)
							p.y += 0.023*flex*smoothstep(0.53,0.7,t)
							p.y += 0.015*gather
						else:
							# Let the far forearm fall into the crook of the
							# elbow. Keep its cuff seated on the same wrist.
							p.y -= 0.032*flex*smoothstep(0.4,0.6,t)
							var crook := smoothstep(0.32,0.599,t)*(1.0-smoothstep(0.636,0.937,t))
							p += Vector3(0.075,-0.039,0.047)*crook
							p.x += 0.016*flex
					else:
						var side := 1.0 if panel.left else -1.0
						p += Vector3(0.031*side,0,-0.035)*gather
						p += Vector3(0.027*side,-0.041,0.028)*flex
				strand.append(p)
			if not panel.yoke:
				var slope := strand[5]
				for r in range(1,10):
					var u := r/10.0
					strand[r] = strand[0].lerp(slope,u).lerp(slope.lerp(strand[10],u),u)
			var arc := strand.duplicate()
			for r in range(1,end):
				var t := float(r)/end
				var p := strand[r]
				if panel.yoke:
					# Roll the turned neckline under the collar.
					p = p.lerp(strand[0].lerp(strand[end],t),0.96)
					p += Vector3(0,0.005,-0.003)*sin(PI*t)
				else:
					var bend := smoothstep(0.21,0.46,t)*(1.0-smoothstep(0.70,0.94,t))
					var close_pair := strand[maxi(0,r-3)]+strand[mini(end,r+3)]
					var wide_pair := strand[maxi(0,r-7)]+strand[mini(end,r+7)]
					p += (0.24*close_pair+0.125*wide_pair-0.73*p)*bend
					if p.x<0.0:
						close_pair = strand[maxi(0,r-4)]+strand[mini(end,r+4)]
						wide_pair = strand[maxi(0,r-8)]+strand[mini(end,r+8)]
						var ease := smoothstep(0.07,0.236,t)*(1.0-smoothstep(0.72,0.95,t))
						p += (0.191*close_pair+0.134*wide_pair-0.65*p)*ease
				arc[r] = p
			for r in range(1,end):
				var p := arc[r]
				if not panel.yoke and panel.near:
					# Flat fold against the vest when the commander turns.
					# Leave the armhole, outer silhouette and cuff alone.
					var t := float(r)/end
					var fold := smoothstep(0.20,0.32,t)*(1.0-smoothstep(0.35,0.56,t))
					p.x += 0.018*fold*(1.0-smoothstep(0.945,1.05,p.x))
				elif not panel.yoke and p.x<0.0 and r>10 and r<29:
					# The crouching man's forearm turns back towards the
					# shoulder. Ease the inside of this tighter elbow.
					var compress := pow(sin(PI*(r-10)/19.0),2)
					p += 0.24*compress*(arc[r-6]+arc[r+6]-2.0*p)
				points[lookup[rows[r][col]]] = p
		if not panel.yoke and rows[0][0].x<0.0:
			_sleeves[0 if panel.left else 1].fit(rows,lookup,points)

# The Blender tailoring and AO are bound to the unmodified pattern. Turn
# the panels once after fitting, so both faces of the fold light correctly.
func _turn_collar(arrays: Array, pattern: PackedVector3Array) -> void:
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in pattern.size():
		var spot: Vector3 = _collar_pattern.get(pattern[i],Vector3.ZERO)
		# Seat the band deeper round the back of the neck, or sky shows below it.
		if spot.y<-0.9: v[i] += Vector3.DOWN*0.02*(1.0-smoothstep(0.55,0.9,absf(spot.x)))
	var shell := {}
	var outer := {}
	var faces := PackedInt32Array()
	for i in range(0,ids.size(),3):
		var a := ids[i]
		if not _collar_pattern.has(pattern[a]): continue
		var b := ids[i+1]
		var c := ids[i+2]
		# The hem and yoke meet at the nape.
		if not _collar_pattern.has(pattern[b]) or not _collar_pattern.has(pattern[c]): continue
		var pa: Vector3 = _collar_pattern[pattern[a]]
		var pb: Vector3 = _collar_pattern[pattern[b]]
		var pc: Vector3 = _collar_pattern[pattern[c]]
		if pa.dot(pb.cross(pc))<0.0:
			ids[i+1] = c
			ids[i+2] = b
		faces.append(i)
		if pa.z+pb.z+pc.z == -3.0:
			var outward := (v[ids[i+2]]-v[a]).cross(v[ids[i+1]]-v[a]).normalized()
			for j in [a,b,c]:
				outer[j] = outer.get(j,Vector3.ZERO)+outward
				shell[_collar_pattern[pattern[j]]] = j
	# Offset the lining from the final fold, also at the return where
	# the radial direction reverses. Equal face weights keep its thin hem.
	for i in pattern.size():
		if not _collar_pattern.has(pattern[i]): continue
		var uv: Vector3 = _collar_pattern[pattern[i]]
		if uv.z>0.0 and shell.has(Vector3(uv.x,uv.y,-1)):
			var front: int = shell[Vector3(uv.x,uv.y,-1)]
			v[i] = v[front]-outer[front].normalized()*0.0014
	var sums := {}
	for i in faces:
		var a := ids[i]
		var b := ids[i+1]
		var c := ids[i+2]
		var face := (v[c]-v[a]).cross(v[b]-v[a]).normalized()
		for j in [a,b,c]: sums[j] = sums.get(j,Vector3.ZERO)+face
	for j in sums: n[j] = sums[j].normalized()
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_INDEX] = ids
	arrays[Mesh.ARRAY_NORMAL] = n

static func crew_weights(point: Vector3, person: int) -> Vector2:
	var hip: Vector3 = CREW_HIPS[person]
	var neck: Vector3 = CREW_NECKS[person]
	var axis := (neck-hip).normalized()
	var body := smoothstep(0.015,0.22,(point-hip).dot(axis))
	for hand in CREW_HANDS[person]:
		body *= smoothstep(0.105,0.25,point.distance_to(hand))
	var head := smoothstep(-0.045,0.055,(point-neck).dot(axis))
	return Vector2(body,head)

# Short compression, rebound and a smaller settling motion. The two
# shoulders respond to the same terrain at slightly different delays.
func road_impulse(time: float) -> float:
	var t := fposmod(time,9.35)
	var rut := fposmod(time,37.4)
	var drop := -1.12*_gesture(rut,17.93,18.26,18.31,18.65)+0.46*_gesture(rut,18.54,18.79,18.86,19.31)
	return drop+_gesture(t,1.34,1.63,1.68,2.05)-0.43*_gesture(t,1.86,2.12,2.18,2.59) \
		-0.63*_gesture(t,5.41,5.64,5.72,6.07)+0.38*_gesture(t,5.89,6.18,6.24,6.63) \
		+0.52*_gesture(t,7.92,8.16,8.22,8.65)

# A rut catches one side first. Its slower return moves the shoulders
# and the loose soil on that side together, even after a pause or seek.
func road_bank(time: float) -> float:
	var t := fposmod(time,9.35)
	return _gesture(t,1.22,1.58,1.72,2.28)-0.31*_gesture(t,2.04,2.38,2.49,2.98) \
		-0.81*_gesture(t,5.19,5.66,5.79,6.34)+0.24*_gesture(t,6.17,6.52,6.61,7.11)

# Sample the same closed curve for binding and playback. Endpoint tangents
# ease the pads around the bends without cutting across the wheel profile.
func _shoe_frame(x: float, station: float) -> Transform3D:
	var along := fposmod(station,_shoe_length)
	var at := clampi(_shoe_stations.bsearch(along,false)-1,0,_shoe_stations.size()-1)
	var next := (at+1)%_shoe_path.size()
	var end: float = _shoe_stations[next] if next > 0 else _shoe_length
	var span := end-_shoe_stations[at]
	var u := (along-_shoe_stations[at])/span
	var a: Dictionary = _shoe_path[at]
	var b: Dictionary = _shoe_path[next]
	var start: Vector2 = a.p
	var finish: Vector2 = b.p
	var c1 := start+Vector2.from_angle(-a.pitch)*(span/3.0)
	var c2 := finish-Vector2.from_angle(-b.pitch)*(span/3.0)
	var p := start.bezier_interpolate(c1,c2,finish,u)
	var pitch := lerp_angle(a.pitch,b.pitch,u)
	return Transform3D(Basis(Vector3.RIGHT,pitch),Vector3(x,p.y,p.x))

func update_cover_motion(time: float, distance: float, ground := Transform3D.IDENTITY) -> void:
	if running_rig == null: return
	if not is_visible_in_tree():
		_cover_motion_dirty = true
		return
	if not _cover_motion_dirty and time == _last_cover_time and distance == _last_cover_distance and ground == _last_ground:
		return
	_last_cover_time = time
	if _blanket != null:
		var flap := 0.003*sin(5.4*time+0.7*sin(time*2.1))+0.008*(road_impulse(time-0.14)-road_impulse(time))
		_blanket.material_override.set_shader_parameter("flutter",flap)
	for pane in _panes: pane.set_shader_parameter("drift",time)
	_last_cover_distance = distance
	_last_ground = ground
	_cover_motion_dirty = false
	for part in _running_parts:
		var frame: Transform3D
		if part.has("radius"):
			frame = running_rig.get_bone_rest(part.bone)
			frame.basis = Basis(Vector3.RIGHT,-distance/part.radius)
		else:
			frame = _shoe_frame(part.x,part.station+distance)
		frame = ground*frame
		running_rig.set_bone_pose_position(part.bone,frame.origin)
		running_rig.set_bone_pose_rotation(part.bone,frame.basis.get_rotation_quaternion())
	_pose_crew(time)
	if _using_rows: _upload_rows()

# The cover clock is seekable. Give each action its own lead and follow-through
# without springs, random timers or frame history that could drift on pause.
func _grip_load(time: float) -> float:
	# Keep the shoulder velocity continuous where a bump reverses.
	var force := absf(road_impulse(time))
	return force*force*(2.0-force)

# The sculpted men take their moves from the fitted figures' joints. Those figures stay built,
# and stay in view when the new file is missing or altered.
func _seat_title_crew() -> void:
	var men := TitleCrew.new()
	if not men.load_men(crew): return
	_title_crew = men
	_eyes.append_array(men.materials)
	for node in crew.get_children():
		if node is MeshInstance3D and node.skin == _portrait_skin: node.visible = false

# Where the two sculpted men's collars, then their faces are in the world, for the cover's printed brush.
func title_marks() -> Array[Vector3]:
	var at: Array[Vector3] = []
	if _title_crew != null:
		for mark: Vector3 in _title_crew.collars+_title_crew.faces: at.append(crew.global_transform*mark)
	return at

func _title_joints() -> Array:
	var move := func(bind: int) -> Transform3D:
		return crew_rig.get_bone_global_pose(_portrait_skin.get_bind_bone(bind))*_portrait_skin.get_bind_pose(bind)
	var near := _sleeves[0].first
	var far := _sleeves[1].first
	return [[1,2,_chief_wrist,_chief_wrist-1,_chief_wrist+20].map(move),[3,4,near,far,near+20,far+20].map(move)]

func _pose_crew(time: float) -> void:
	var watch := fposmod(time,13.7)
	var beat := fposmod(time,17.8)
	var check_time := fposmod(time,23.6)
	# The men share one clock. On the second pass the loader waits a
	# little longer to look across and keeps both hands down.
	const PASS_TIME := 11.4
	var pair := fposmod(time,2.0*PASS_TIME)
	var later := pair>=PASS_TIME
	var look := pair-PASS_TIME if later else pair
	var mark := look-(0.41 if later else 0.0)
	# Vary the pauses between glances, keeping the clock continuous at wrap.
	var drift := 0.14*sin(0.31*time)*_gesture(look,2.1,3.25,4.2,5.1)
	mark += drift
	var second_lift := _gesture(look,7.84,8.73,10.28,11.30)
	# Even at his lowest the loader keeps his whole face above the armour, and his eyes up. Time zero is still the rest pose.
	var clear := smoothstep(0.0,0.5,time)
	var lift := lerpf(0.18*clear,1.0,_gesture(look,1.0,1.92,5.76,6.79)+second_lift)
	var first_chin := _gesture(look,0.98,1.75,5.54 if later else 5.85,6.60)
	var chin := lerpf(0.35*clear,1.0,first_chin+_gesture(look,7.76,8.62,10.13,11.13))
	var plant := _gesture(look,0.68,0.97,1.02,1.40)+0.72*_gesture(look,7.51,7.81,7.88,8.24)
	var reach := _gesture(look,0.76,1.22,1.31,1.93)-0.74*_gesture(look,7.54,8.04,8.16,8.68)
	var fold := _gesture(look,5.41,5.92,6.12,6.82)+0.76*_gesture(look,9.98,10.46,10.69,11.33)
	var settle := _gesture(look,1.73,1.96,1.99,2.43)+0.71*_gesture(look,8.58,8.78,8.82,9.23)
	# Press through one palm, then let the other take the weight as he
	# settles. He pushes off the opposite side the second time.
	var push := _gesture(look,0.71,1.16,1.60,2.48)+0.53*_gesture(look,8.05,8.53,8.79,9.42)
	var rest := _gesture(look,7.54,8.09,8.45,9.29)+0.49*_gesture(look,1.24,1.71,2.04,2.80)
	push += 0.79*_gesture(look,9.96,10.39,10.84,11.36)
	rest += 0.92*_gesture(look,5.38,5.95,6.29,7.16)
	var catch := _grip_load(time+0.08)
	var brace := _grip_load(time-0.11)
	var adjust := _gesture(pair,10.03,10.91,11.66,12.49) if _portrait_skin else 0.0
	var first := _gesture(watch,3.57,3.88,4.02,4.49)+0.58*_gesture(watch,10.44,10.82,10.95,11.52)+0.16*_gesture(watch,4.47,4.64,4.67,4.96)
	var second := _gesture(watch,7.49,7.91,8.13,8.56)+0.63*_gesture(watch,3.71,4.06,4.27,4.80)
	var grip := Vector2(first,second) + Vector2((1.0-first)*0.82*catch,(1.0-second)*0.64*brace)
	grip.x = lerpf(grip.x,0.26+0.41*_gesture(pair,10.93,11.13,11.22,11.49),adjust)
	grip.y += (1.0-grip.y)*0.58*adjust
	_gloves.set_shader_parameter("flex",grip)
	var listen := 0.0 if later or not _portrait_skin else _gesture(look,2.27,3.08,4.09,4.91)
	var shrug := 0.0 if later or not _portrait_skin else _gesture(look,2.13,2.62,2.72,3.36)+0.53*_gesture(look,3.88,4.17,4.23,4.86)
	var ear := listen*_gesture(look,2.82,3.27,3.71,4.18)
	var release := _gesture(look,4.09,4.31,4.97,5.26) if not later else 0.0
	var pressure := Vector2(push,rest)+Vector2((1.0-push)*0.67*brace,(1.0-rest)*0.72*catch)
	if listen>0.0:
		pressure.x = lerpf(pressure.x,0.31+0.16*_gesture(look,2.94,3.21,3.46,3.94),listen)
		# Uncurl as the hand peels off and reclose on the earpiece.
		pressure.x += (0.52-0.26*release)*4.0*listen*(1.0-listen)
		pressure.y += (1.0-pressure.y)*0.79*listen
	if not later:
		pressure.x += (1.0-pressure.x)*0.76*_gesture(look,4.71,4.98,5.07,5.48)
		pressure.y += (1.0-pressure.y)*0.42*_gesture(look,2.09,2.51,2.77,3.07)
	_gloves.set_shader_parameter("support",pressure)
	_gloves.set_shader_parameter("spread",Vector2(4.0*listen*(1.0-listen),smoothstep(0.64,1.0,listen)))

	# A point of interest, then a second, shorter look on the way back up.
	# The eye travels first, the head catches up, the chest follows last.
	var high := _gesture(look,8.44,9.07,9.43,10.14)
	var turn := _gesture(mark,2.43,3.06,4.37,4.97)+_gesture(look,8.04,8.84,9.69,10.50)
	var carry := _gesture(mark,2.65,3.46,4.56,5.32)+_gesture(look,8.26,9.15,9.90,10.66)
	var dip := _gesture(look,9.99,10.33,10.62,11.07)
	dip += _gesture(look,5.32,5.72,6.0,6.57) if later else _gesture(look,5.82,6.09,6.12,6.57)

	# Follow the horizon in steps. When the loader lowers his hand,
	# the commander turns in, gives a small nod and waits for a reply.
	var scan := _gesture(pair,1.21,2.17,6.42,7.46)
	scan += 0.81*_gesture(pair,12.14,13.07,14.02,15.06)+_gesture(pair,18.13,19.15,20.61,21.67)
	var across := 0.65*_gesture(pair,0.24,0.93,1.21,2.08)+_gesture(pair,7.04,7.86,8.89,9.98)
	across += 0.88*_gesture(pair,15.62,16.45,17.33,18.28)
	var chief_lift := _gesture(pair,0.19,1.03,8.97,10.21)
	chief_lift += 0.79*_gesture(pair,11.93,12.67,14.42,15.19)+_gesture(pair,15.58,16.22,20.81,21.84)
	var timing := 0.19*sin(0.143*time)
	var seek := _gesture(pair,3.57+timing,4.34,5.84,6.66+timing)
	var cue := _gesture(pair,4.36,4.59,4.63,4.98)-0.17*_gesture(pair,4.85,5.06,5.1,5.39)
	var reply := _gesture(pair,4.77-0.77*timing,5.48,5.91,6.65-timing)
	var acknowledge := _gesture(pair,5.55,5.77,5.8,6.09)
	var meet := _gesture(pair,4.54,4.67,5.79,5.94)
	# The independent idle looks mustn't pull either face off the other.
	var idle := 1.0-_gesture(pair,3.11,3.81,6.38,7.34)
	var down := _gesture(check_time,10.79,11.32,11.93,12.74)*chin*idle
	var glance_back := _gesture(check_time,14.53,14.97,15.66,16.39)*idle

	# A quick eye shift is taken up by the neck. The eyes lead down as
	# well as across; the lids follow without a second blink on landing.
	var find := _gesture(mark,2.29,2.38,4.18,4.27)+_gesture(look,7.96,8.04,9.53,9.64)
	var above := _gesture(look,8.28,8.37,9.34,9.43)
	var gaze := 3.18*(find-turn)+0.47*turn+0.82*(above-high)
	gaze += 1.81*(_gesture(look,0.93,1.05,5.42,5.54)-first_chin)
	gaze += 0.44*_gesture(look,1.94,2.02,2.18,2.26)-0.53*_gesture(mark,3.67,3.75,3.98,4.07)
	var up := _gesture(look,0.96,1.09,5.21,5.33)+_gesture(look,7.70,7.83,9.86,9.97)
	var height := 1.64*(up-chin)+0.37*chin-0.63*down+0.46*dip
	height += 1.28*(above-high)+0.42*high
	height -= ear*0.64
	gaze += ear*0.57
	# A quick refixation as the chest settles; don't sweep through the
	# second look at the speed of the head.
	gaze -= 0.62*_gesture(look,8.72,8.79,9.01,9.12)
	height += 0.38*_gesture(look,1.83,1.94,2.07,2.19)-0.31*_gesture(mark,3.65,3.74,4.00,4.12)
	# He catches the commander's eye as the free hand lands. Hold the
	# sightline through the nod, then look down before folding forward.
	gaze = lerpf(gaze,-4.21+0.33*reply,meet)
	height = lerpf(height,2.24-1.64*reply+0.82*acknowledge,meet)
	var grit := _gesture(fposmod(time,28.05),8.26,8.45,8.66,9.17)*chin
	_crew_expression(look,mark,watch,gaze,height,ear,meet,seek,grit)

	var breathing := Vector2.ZERO
	var jolt := road_impulse(time)
	var bank := road_bank(time)
	for person in 2:
		var commander := person == 0
		var phase := 0.0 if commander else 1.7
		var settle_lag := road_impulse(time-(0.14 if commander else 0.09))
		var shoulder := settle_lag-jolt
		var weight := road_bank(time-(0.19 if commander else 0.11))
		var sway := weight-bank
		var lean := first-second if commander else rest-push
		# A small acknowledgement, staggered so the men never nod in unison.
		var nod_at := beat if commander else beat-0.79
		var answer := (_gesture(nod_at,6.82,7.07,7.10,7.47)-0.21*_gesture(nod_at,7.32,7.52,7.55,7.88))*idle
		var ease_back := _gesture(nod_at,6.93,7.34,7.48,8.25)*idle
		if not commander:
			answer *= chin
			ease_back *= lift
		var cycle := time*(1.42 if commander else 1.76)+phase
		cycle += 0.18*sin(time*0.84)-0.41*(scan if commander else lift)+0.26*sin(time*(0.41 if commander else 0.57))
		var breath := sin(cycle)-sin(phase)+0.17*(sin(2.0*cycle)-sin(2.0*phase))
		breathing[person] = breath
		var follow := _gesture(pair,1.88,2.23,2.31,2.85) if commander else settle
		var shift := scan-0.86*across if commander else -0.91*lift+1.25*carry+0.21*high
		var glance: float
		var pitch: float
		if commander:
			glance = 0.61*scan-0.58*across+0.034*follow+0.315*seek
			pitch = 0.41*chief_lift-0.051*scan+0.034*across+0.044*seek
		else:
			glance = -0.428*chin+(0.44 if later else 0.535)*turn+0.208*high
			pitch = 0.408*chin+0.024*settle-0.087*dip
		pitch += 0.032*(road_impulse(time-0.24)-settle_lag)
		var nod := 0.012*(sin(time*1.09+phase)-sin(phase))-0.012*breath
		nod -= answer*(0.088 if commander else 0.064)
		nod -= 0.034*glance_back if commander else 0.093*down
		glance += -0.14*glance_back if commander else 0.084*down
		glance += (0.076 if commander else -0.095*chin)*_gesture(beat,6.42,6.76,7.95,8.56)*idle
		nod += 0.019*(road_impulse(time-0.33)-road_impulse(time-0.22))
		var body := 1+person*2
		var offset := Vector3(0.017*shift+0.004*shoulder,breath*0.006-0.007*shift-0.009*follow+0.016*shoulder,0.014*shift+0.004*breath)
		offset += Vector3(0.007*lean,-0.006*lean*lean,-0.004*lean)
		offset += Vector3(0.0,-0.008,0.011)*ease_back
		offset += Vector3(-0.009,0.004,0.006)*glance_back if commander else Vector3(0.006,-0.014,-0.009)*down
		var bow := 0.0
		var tilt := 0.0
		if not commander:
			var posed := sculpted_crew_surfaces>0
			var tuck := smoothstep(0.12,1.19,time)*(1.0-0.79*lift)*(0.11 if posed else 1.0)
			offset += (Vector3(-0.183,0.217,-0.062)-LOW_SEAT if posed else Vector3(-0.008,0.024,-0.012))*lift
			offset += (Vector3(0.088,0.037,-0.047) if posed else Vector3(0.082,-0.103,-0.055))*tuck
			# Compress, arc over the loaded wrist, then let the back straighten.
			# The return folds forward instead of retracing the same diagonal.
			offset += Vector3(0.020*reach-0.013*fold,-0.006*plant+0.014*settle,-0.021*absf(reach)-0.027*fold)
			bow = -0.011*smoothstep(0.0,1.22,time)*(1.0-0.85*lift)-0.015*plant-0.018*fold+0.023*settle
			tilt = -0.054*reach+0.038*fold+0.054*listen+0.064*shrug
			# Transfer the weight before the near palm leaves the rim.
			offset += Vector3(-0.025,0.003,0.017)*maxf(0.0,reach)+Vector3(-0.011,0.014,0.016)*fold
			offset += Vector3(-0.018,-0.006,-0.012)*listen
			# Raise and protract the shoulder just before the elbow comes up.
			offset += Vector3(-0.006,0.009,-0.014)*shrug
			offset.y += 0.012*(smoothstep(0.04,0.65,time)+plant)*(1.0-lift)+0.014*second_lift
			bow -= 0.024*ear
			pitch -= 0.31*tuck
			glance -= 0.29*tuck
			glance -= 0.54*reply
			pitch += 0.253*reply-0.086*acknowledge
			pitch -= 0.044*grit
			tilt -= 0.028*grit
		else:
			var brace_in := smoothstep(0.0,1.02,time)*(1.0-0.58*scan)
			offset += Vector3(0.014,0.024,-0.026)*brace_in
			pitch -= (0.048 if sculpted_crew_surfaces else 0.20)*brace_in
			tilt = 0.033*chief_lift-0.029*follow+0.013*cue
			nod -= 0.068*cue
			tilt -= 0.038*adjust
			offset += Vector3(0.006,0.014,-0.014)*adjust
		# Turn about the upper spine. Blending a little of the hip pivot
		# back in lets the shoulder follow without swinging the head sideways.
		offset.x -= (0.021 if commander else 0.014)*sway
		offset.y -= (0.009 if commander else -0.009)*bank
		var counter := 0.046*sway-0.016*weight
		nod += 0.027*(road_impulse(time-0.29)-road_impulse(time-0.12))
		var twist := 0.078*shift
		# Share the turn with the shoulders a beat after each head starts.
		twist += 0.38*_gesture(pair,3.73,4.56,5.97,6.91) if commander else -0.26*_gesture(pair,4.92,5.62,5.97,6.71)
		var spine := crew_rig.get_bone_rest(body+1).origin
		offset += (spine-spine.rotated(Vector3.UP,twist))*0.68
		crew_rig.set_bone_pose_position(body,CREW_HIPS[person]+offset)
		var torso := Vector3(bow+0.014*breath-0.022*shift+0.018*shoulder,twist,counter+0.031*shift-0.014*settle_lag+0.024*lean+tilt)
		crew_rig.set_bone_pose_rotation(body,Quaternion.from_euler(torso))
		# Stabilise the gaze as the shoulder catches up beneath it.
		var roll := -0.11*glance-0.024*shift+0.015*follow-0.61*counter-0.015*bank-0.62*tilt
		roll -= 0.082*chief_lift if commander else 0.104*chin
		if commander: roll -= 0.107*adjust
		if not commander:
			glance += 0.025*turn-0.084*carry
			pitch += 0.026*turn-0.074*(turn-carry)+0.092*high-0.046*fold
			roll -= 0.108*ear
			pitch -= 0.051*ear+0.045*listen*_gesture(look,3.46,3.68,3.72,4.06)
			glance += 0.053*ear
		var head := Quaternion.from_euler(Vector3(pitch+nod,glance,roll))
		if not commander and sculpted_crew_surfaces>0:
			var unwind := Basis.from_euler(Vector3(-0.192,0.048,0.049))*_rest_glance().inverse()
			head = head*Quaternion.IDENTITY.slerp(unwind.get_rotation_quaternion(),chin)
		crew_rig.set_bone_pose_rotation(body+1,head)
		# The expression deltas are in the rest frame. Apply the same
		# rotation on the joint-texture and built-in skinning paths.
		if _portrait_skin:
			var pose := crew_rig.get_bone_global_pose(body+1)*_portrait_skin.get_bind_pose(body+1)
			if commander: _adjust_headset(pose,adjust,pair)
			else: _pose_sleeves(pose,lift,listen,release,pressure)
			for eye in _eyes:
				eye.set_shader_parameter("left_turn" if commander else "right_turn",pose.basis)

	for cloth in _uniforms:
		cloth.set_shader_parameter("inhale",breathing)
	if _title_crew != null:
		_title_crew.pose(time,_title_joints(),grip,pressure,Vector2(4.0*listen*(1.0-listen),smoothstep(0.64,1.0,listen)),breathing)

# Carry the near glove on the fitted ear cup. The cuff shares its transform;
# the elbow leads out and falls back towards the ribs on the return.
func _adjust_headset(head: Transform3D, reach: float, pair: float) -> void:
	if reach==0.0 and not _adjusting: return
	_adjusting = reach>0.0
	var rest := _hand_contact()
	var frame := _cast_turn[0]*_commander_portrait.basis
	var centre: Vector3 = CREW_NECKS[0]+CAST_RAISE[0]+_cast_turn[0]*(_commander_portrait.origin-CREW_NECKS[0])*CAST_SCALE
	var cap := head*Transform3D(frame,centre)
	var press := _gesture(pair,10.93,11.13,11.22,11.49)
	var target := cap*Vector3(-0.181+0.006*press,-0.046+0.011*press,0.002)
	var start: Vector3 = rest*CREW_HANDS[0][0]
	var arc := reach*(1.0-reach)
	var peel := smoothstep(11.4,11.92,pair)
	var palm := start.lerp(target,reach)+Vector3(0.30,0.08-0.18*peel,-0.29)*arc
	var raise := Basis(Vector3.RIGHT,1.18)*Basis(Vector3.UP,-0.19)
	var turn := Basis.IDENTITY.slerp(raise,reach)
	var delta := Transform3D(turn,palm-turn*start)
	_portrait_skin.set_bind_pose(_chief_wrist,delta*rest)
	var elbow := Vector3(0.11*reach+0.18*arc,0.11*reach,-0.053*reach-0.20*arc)
	for i in ARM_STEPS+1:
		var t := float(i)/ARM_STEPS
		var hinge := smoothstep(0.36,0.73,t)
		var swivel := Basis.IDENTITY.slerp(turn,hinge)
		var shift := elbow*smoothstep(0.0,0.42,t)*(1.0-hinge)
		var at: Vector3 = swivel*CREW_LEAN[0]+start-swivel*start+(palm-start)*hinge+shift
		_portrait_skin.set_bind_pose(_chief_wrist+1+i,Transform3D(swivel,at))

# The loader bears weight against the rim, frees his nearer hand and
# listens. Pin the palm to the fitted ear cup during the hold, so even the
# small head tilt and bumps in the road carry his fingertips with them.
func _pose_sleeves(head: Transform3D, lift: float, listen: float, release: float, pressure: Vector2) -> void:
	var torso := crew_rig.get_bone_global_pose(3)*_portrait_skin.get_bind_pose(3)
	for i in 2:
		var near := i==0
		var across := Basis(Vector3.UP,0.684 if near else -0.182)
		var turn := Basis(across.x,-0.102+0.038*pressure[i] if near else -0.084+0.033*pressure[i])
		if not near: turn = Basis(Vector3.UP,-0.68)*turn
		var palm := Vector3(-0.599,0.883,-0.256) if near else Vector3(-0.939,0.881,-0.190)
		var side := 1.0 if near else -1.0
		var pole := Vector3(0.80,0.415,-0.47).lerp(Vector3(0.87,-0.25,-0.16),lift)
		if not near: pole = Vector3(-0.85,0.285,0.49).lerp(Vector3(-0.95,0.075,0.18),lift)
		# In the crouch the far shoulder has to roll up further to
		# clear the lip. The two shoulders level as he straightens.
		var roll := Vector3(0.009*side,lerpf(0.014 if near else 0.027,0.017,lift),-0.012)
		roll += Vector3(0.005*side,0.014*lift,-0.022)*pressure[i]
		pole.y += 0.037*pressure[i]
		if near and listen>0.0:
			var frame := _cast_turn[1]*_loader_portrait.basis
			var offset: Vector3 = CREW_NECKS[1]+CAST_RAISE[1]+_cast_turn[1]*(_loader_portrait.origin-CREW_NECKS[1])*CAST_SCALE
			var cap := head*Transform3D(frame,offset)
			var cupped := Basis(Vector3.RIGHT,0.16)*Basis(Vector3.BACK,Vector3.LEFT,Vector3.DOWN)
			cupped *= Basis(Vector3.BACK,-0.19)*Basis(Vector3.RIGHT,-0.161)*across.transposed()
			var arc := listen*(1.0-listen)
			palm = palm.lerp(cap*Vector3(-0.1865,-0.056,-0.001),listen)
			palm += Vector3(0.052,0.112,-0.483).lerp(Vector3(0.045,-0.074,-0.463),release)*arc
			# Peel away from the cup along its normal before easing down.
			palm -= cap.basis.x*0.04*(1.0-exp(-18.0*(1.0-listen)))*smoothstep(0.50,0.85,listen)
			turn = turn.slerp(cap.basis*cupped,listen+arc*(0.61-0.37*release))
			# Turn the forearm over as the elbow leads, unwinding into contact.
			turn *= Basis(across.z,-2.45*arc)
			# The elbow falls closer to the ribs on the way back down.
			var tuck := Vector3(-0.12,0.29,-1.19).lerp(Vector3(-0.25,-0.18,-1.75),release)
			pole = pole.lerp(Vector3(0.96,-0.52,-0.43),listen)+tuck*arc
		var hand := Transform3D(turn,palm-turn*CREW_HANDS[1][i])
		var heel := across.z*(0.021 if near else 0.009)
		_sleeves[i].pose(_portrait_skin,torso,hand,pole,roll,heel,lift)
		_gloves.set_shader_parameter("near_wrist" if near else "far_wrist",turn)

func _crew_expression(look: float, mark: float, watch: float, gaze: float, height: float, ear: float, meet: float, seek: float, grit: float) -> void:
	var blink := _gesture(look,0.82,0.89,0.92,1.04)+_gesture(mark,4.14,4.21,4.24,4.38)+_gesture(look,9.46,9.53,9.56,9.70)
	blink += 0.78*_gesture(look,1.38,1.46,1.48,1.62)
	var focus := _gesture(look,1.48,1.84,2.04,2.64)*0.31+_gesture(mark,2.82,3.39,4.05,4.38)
	focus += 0.74*_gesture(look,8.49,8.99,9.29,9.71)
	blink = maxf(blink,0.79*grit*_gesture(look,8.33,8.41,8.47,8.63))
	focus += (1.0-focus)*grit
	var release := _gesture(look,3.28,3.93,4.12,4.66)+0.48*_gesture(look,8.96,9.26,9.35,9.81)
	# Brows open as the light reaches his eyes, then draw together.
	# Let the jaw go a beat after the push and again after listening.
	var notice := _gesture(look,1.28,1.79,2.14,2.78)+0.72*_gesture(look,7.83,8.45,8.65,9.14)
	notice += 0.51*_gesture(mark,4.06,4.54,4.79,5.37)
	notice += 0.46*meet
	var part := 0.67*_gesture(look,1.49,1.98,2.12,2.58)+release
	var chief := 0.94*_gesture(watch,1.64,2.01,2.13,2.76)+_gesture(watch,7.96,8.41,8.62,9.53)
	chief += (1.0-chief)*0.68*seek
	for eye in _eyes:
		eye.set_shader_parameter("expression",Vector2(blink,gaze))
		eye.set_shader_parameter("gaze_height",height)
		eye.set_shader_parameter("tension",Vector2(release,focus))
		eye.set_shader_parameter("chief_release",chief)
		eye.set_shader_parameter("reaction",Vector3(notice,part,ear))

func _gesture(t: float, start: float, peak: float, release: float, end: float) -> float:
	return smoothstep(start,peak,t)-smoothstep(release,end,t)

func box(frame: Node3D, size: Vector3, at: Vector3, mat: Material, rot := Vector3.ZERO) -> void:
	var mesh: Mesh
	var bevel := minf(0.016,minf(size.x,minf(size.y,size.z))*0.12)
	if cover_detail and minf(size.x,minf(size.y,size.z)) > 0.075:
		mesh = _chamfer_box(size,bevel)
	else:
		var cube := BoxMesh.new()
		cube.size = size
		mesh = cube
	_add(frame,mesh,Transform3D(Basis.from_euler(rot),at),mat,"machined" if cover_detail else "")

# Six inset faces, twelve edge strips and eight corner facets. Tiny bevels catch the
# key and firelight without softening the Abrams' characteristic slab silhouette.
func _chamfer_box(size: Vector3, bevel: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	st.set_uv(Vector2.ZERO)
	var h := size*0.5
	var inner := h-Vector3.ONE*bevel
	for axis in range(3):
		var a := (axis+1)%3
		var b := (axis+2)%3
		for sign_at in [-1.0,1.0]:
			var pts: Array[Vector3] = []
			for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
				var p := Vector3.ZERO
				p[axis] = h[axis]*sign_at
				p[a] = inner[a]*corner.x
				p[b] = inner[b]*corner.y
				pts.append(p)
			var normal := Vector3.ZERO
			normal[axis] = sign_at
			_quad(st,pts[0],pts[1],pts[2],pts[3],normal)
		for sa in [-1.0,1.0]:
			for sb in [-1.0,1.0]:
				var pts: Array[Vector3] = []
				for end in [-1.0,1.0]:
					for face in range(2):
						var p := Vector3.ZERO
						p[axis] = inner[axis]*end
						p[a] = (h[a] if face == 0 else inner[a])*sa
						p[b] = (inner[b] if face == 0 else h[b])*sb
						pts.append(p)
				_quad(st,pts[0],pts[1],pts[3],pts[2],(pts[0]+pts[3])*0.5)
	for sx in [-1.0,1.0]:
		for sy in [-1.0,1.0]:
			for sz in [-1.0,1.0]:
				var sign_at := Vector3(sx,sy,sz)
				_tri(st,Vector3(h.x,inner.y,inner.z)*sign_at,Vector3(inner.x,h.y,inner.z)*sign_at,Vector3(inner.x,inner.y,h.z)*sign_at,sign_at)
	st.index()
	st.generate_normals()
	return st.commit()

func cylinder(frame: Node3D, radius: float, height: float, at: Vector3, mat: Material, rot := Vector3.ZERO, segments := 16, top := -1.0) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius if top < 0.0 else top
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	_add(frame,mesh,Transform3D(Basis.from_euler(rot),at),mat)

func sphere(frame: Node3D, radius: float, scale_by: Vector3, at: Vector3, mat: Material) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius*2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	_add(frame,mesh,Transform3D(Basis().scaled(scale_by),at),mat)

# Flat-shaded solid between a bottom and a top ring of points (same count, same order).
func loft(frame: Node3D, bottom: Array, top: Array, mat: Material, xform := Transform3D()) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	st.set_uv(Vector2.ZERO)
	var n := bottom.size()
	var centre_b := Vector3.ZERO
	var centre_t := Vector3.ZERO
	for i in range(n):
		centre_b += bottom[i]
		centre_t += top[i]
	centre_b /= n
	centre_t /= n
	for i in range(n):
		var j := (i+1)%n
		_quad(st,bottom[i],bottom[j],top[j],top[i],(bottom[i]+bottom[j])*0.5-centre_b)
		_tri(st,centre_t,top[i],top[j],Vector3.UP)
		_tri(st,centre_b,bottom[j],bottom[i],Vector3.DOWN)
	st.generate_normals()
	_add(frame,st.commit(),xform,mat,"facet")

# Side-profile polygon in (z, y) extruded across x from x0 to x1.
func extrude_x(frame: Node3D, profile: Array, x0: float, x1: float, mat: Material) -> void:
	if cover_detail and x1-x0 > 0.3:
		_bevel_plate(frame,profile,x0,x1,mat)
		return
	var bottom: Array = []
	var top: Array = []
	for p in profile:
		bottom.append(Vector3(x0,p.y,p.x))
		top.append(Vector3(x1,p.y,p.x))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	st.set_uv(Vector2.ZERO)
	var n := profile.size()
	var centre := Vector3.ZERO
	for p in bottom:
		centre += p
	centre /= n
	for i in range(n):
		var j := (i+1)%n
		var mid: Vector3 = (bottom[i]+bottom[j])*0.5
		_quad(st,bottom[i],bottom[j],top[j],top[i],Vector3(0,mid.y-centre.y,mid.z-centre.z))
		_tri(st,Vector3(x0,centre.y,centre.z),bottom[j],bottom[i],Vector3.LEFT)
		_tri(st,Vector3(x1,centre.y,centre.z),top[i],top[j],Vector3.RIGHT)
	st.generate_normals()
	_add(frame,st.commit(),Transform3D(),mat,"facet")

# Chamfered outline with properly triangulated concave caps.
func _bevel_plate(frame: Node3D, profile: Array, x0: float, x1: float, mat: Material, bevel := 0.014) -> void:
	var outline := PackedVector2Array(profile)
	var centre := Vector2.ZERO
	for p in outline:
		centre += p
	centre /= outline.size()
	var inset := PackedVector2Array()
	for p in outline:
		inset.append(p.move_toward(centre,bevel))
	var indices := Geometry2D.triangulate_polygon(inset)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	st.set_uv(Vector2.ZERO)
	for i in range(outline.size()):
		var j := (i+1)%outline.size()
		var a := Vector3(0,outline[i].y,outline[i].x)
		var b := Vector3(0,outline[j].y,outline[j].x)
		var ai := Vector3(0,inset[i].y,inset[i].x)
		var bi := Vector3(0,inset[j].y,inset[j].x)
		var outward := (a+b)*0.5-Vector3(0,centre.y,centre.x)
		_quad(st,a+Vector3(x0+bevel,0,0),b+Vector3(x0+bevel,0,0),b+Vector3(x1-bevel,0,0),a+Vector3(x1-bevel,0,0),outward)
		for side in [x0,x1]:
			var sign_at := -1.0 if side == x0 else 1.0
			var edge := Vector3(side-sign_at*bevel,0,0)
			var face := Vector3(side,0,0)
			_quad(st,a+edge,b+edge,bi+face,ai+face,outward+Vector3(sign_at,0,0))
	for i in range(0,indices.size(),3):
		for side in [x0,x1]:
			var pts: Array[Vector3] = []
			for k in range(3):
				var p := inset[indices[i+k]]
				pts.append(Vector3(side,p.y,p.x))
			_tri(st,pts[0],pts[1],pts[2],Vector3.LEFT if side == x0 else Vector3.RIGHT)
	st.generate_normals()
	_add(frame,st.commit(),Transform3D(),mat,"facet")

# Godot front faces wind clockwise when seen from outside.
func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
	var normal := (b-a).cross(c-a)
	if normal.dot(outward) < 0.0:
		for v in [a,b,c]:
			st.add_vertex(v)
	else:
		for v in [a,c,b]:
			st.add_vertex(v)

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3) -> void:
	_tri(st,a,b,c,outward)
	_tri(st,a,c,d,outward)

# ---- Model -------------------------------------------------------------------------------

func _ready() -> void:
	paint = paint_material(Color("4a483c"),0.0,1.2,0.4)
	# Fenders and front skirts wear the thickest coat of pale road dust.
	fender_paint = paint_material(Color("6b6352"),0.0,1.5,0.7)
	turret_paint = paint_material(Color("525441"),RING_Y,1.2,0.15)
	turret_paint.set_shader_parameter("side_plate",true)
	# Running gear: dark rubber and steel under the heaviest coat of road dust.
	dark = paint_material(Color("1f1e1a"),0.0,1.5,0.55)
	metal = material(Color("1d1e1b"),0.55,0.5)
	var rubber := material(Color("151513"),0.95)
	var glass := material(Color("1d2422"),0.12,0.8)
	glass.set_meta("cover_pane",false)
	var lamp := material(Color("ff9a3a"),0.3)
	if cover_detail: lamp.set_meta("tungsten",true)
	lamp.emission_enabled = true
	lamp.emission = Color("ffad36")
	lamp.emission_energy_multiplier = 1.8
	if cover_detail and not has_meta("cover_export_source"):
		running_rig = _new_motion_rig(self,"RunningGearMotion")
	_hull(rubber,lamp)
	turret_root = Node3D.new()
	turret_root.name = "Turret"
	add_child(turret_root)
	turret_root.position = Vector3(0,RING_Y,RING_Z)
	barrel = Node3D.new()
	turret_root.add_child(barrel)
	barrel.position = GUN_ROOT
	_turret(rubber,glass)
	_gun(rubber)
	if cover_detail:
		_hero_hardware()
	crew = Node3D.new()
	crew.visible = false
	turret_root.add_child(crew)
	if running_rig != null:
		crew_rig = _new_motion_rig(crew,"CrewMotion")
		for person in 2:
			var body := _motion_bone(crew_rig,Transform3D(Basis(),CREW_HIPS[person]),"Body%d" % person)
			_motion_bone(crew_rig,Transform3D(Basis(),CREW_NECKS[person]-CREW_HIPS[person]),"Head%d" % person,body)
	if cover_detail:
		_crew()
	_commit()
	if _portrait_skin != null: _seat_title_crew()

func _hull(rubber: Material, lamp: Material) -> void:
	# Main hull between the tracks: rear plate, long deck, almost flat upper glacis ending
	# in a shallow nose lip, then the lower glacis raking back under the nose to the belly.
	var body := [Vector2(3.9,0.5),Vector2(3.95,1.2),Vector2(3.88,DECK),Vector2(-2.2,DECK),
		Vector2(-3.8,1.34),Vector2(NOSE+0.02,1.2),Vector2(-3.3,0.95),Vector2(-3.0,0.48),Vector2(3.7,0.48)]
	extrude_x(self,body,-1.1,1.1,paint)
	# Upper glacis caked dark with wet earth thrown up by the tracks.
	extrude_x(self,[Vector2(-2.2,DECK+0.01),Vector2(-3.8,1.35),Vector2(-3.8,1.33),Vector2(-2.2,DECK-0.01)],-1.08,1.08,dark)
	# Lower glacis: a mud-blackened plate raking back under the nose lip.
	var lower := paint_material(Color("45453c"),0.0,1.24,0.54)
	lower.set_shader_parameter("rigid_local",true)
	lower.set_shader_parameter("lower_plate",true)
	extrude_x(self,[Vector2(NOSE+0.02,1.2),Vector2(-3.35,0.62),Vector2(-3.0,0.48),Vector2(-3.3,0.95)],-1.1,1.1,lower)
	# Rounded, dust-coated nose lip between the headlights, which catches the key light as a
	# bright band across the cover's hull front.
	cylinder(self,0.075,2.2,Vector3(0,1.235,NOSE+0.05),fender_paint,Vector3(0,0,PI/2),14)
	for side in [-1.0,1.0]:
		# Sponson and front fender over each track: a square-faced fender whose lower band
		# rakes back below a seam, carried the full length of the hull.
		# The fender top falls slightly toward the rear, so from the low cover camera only its
		# rolled front edge catches the light.
		var fender := [Vector2(NOSE+0.09,1.36),Vector2(NOSE,1.28),Vector2(NOSE,1.13),Vector2(NOSE+0.07,0.97),
			Vector2(3.92,0.97),Vector2(3.92,1.14),Vector2(3.8,1.18),Vector2(-2.6,1.33)]
		extrude_x(self,fender,minf(1.1*side,1.76*side),maxf(1.1*side,1.76*side),fender_paint)
		box(self,Vector3(0.66,0.012,0.012),Vector3(1.43*side,1.13,NOSE-0.004),dark)
		_running_gear(side,rubber)
		_skirts(side)
		_headlight(side,lamp)
		# Rear grille louvre per side.
		box(self,Vector3(0.95,0.6,0.05),Vector3(0.62*side,0.92,3.95),dark)
		# Fender stowage boxes behind the turret.
		box(self,Vector3(0.5,0.2,1.1),Vector3(1.45*side,1.2,2.7),paint)
	# Driver's hatch and periscopes at the front centre of the deck.
	cylinder(self,0.34,0.06,Vector3(0,DECK+0.02,-2.45),paint,Vector3.ZERO,16)
	for px in [-0.22,0.0,0.22]:
		box(self,Vector3(0.14,0.07,0.06),Vector3(px,DECK+0.05,-2.78),dark)
	# Engine deck: grille doors and the exhaust louvre.
	for i in range(9):
		box(self,Vector3(2.0,0.03,0.07),Vector3(0,DECK+0.015,1.6+i*0.24),dark)
	box(self,Vector3(2.2,0.28,0.08),Vector3(0,1.22,3.96),metal)

func _headlight(side: float, lamp: Material) -> void:
	# Armoured headlight cluster on the glacis, tucked against the inside of each fender:
	# recessed dark housing, amber lamp with bezel ring, sloped hood and crisp brush-guard cage.
	# The cover shows the right-hand cluster set further outboard than the left one.
	var lx: float = 0.885*side+(0.07 if side > 0.0 else 0.0)
	_add(self,_chamfer_box(Vector3(0.35,0.15,0.30),0.012),Transform3D(Basis(),Vector3(lx,1.24,-3.72)),dark)
	# Recessed lamp bezel ring and warm amber dome matching the cover photograph.
	cylinder(self,0.058,0.028,Vector3(lx-0.02*side,1.255,NOSE-0.008),metal,Vector3(PI/2,0,0),18)
	sphere(self,0.048,Vector3(1,1,0.48),Vector3(lx-0.02*side,1.255,NOSE-0.014),lamp)
	# Secondary blackout marker lamp inboard/outboard of the main beam.
	cylinder(self,0.026,0.024,Vector3(lx+0.105*side,1.255,NOSE-0.006),dark,Vector3(PI/2,0,0),12)
	_add(self,_chamfer_box(Vector3(0.20,0.08,0.24),0.008),Transform3D(Basis(Vector3.RIGHT,-0.32),Vector3(lx+0.05*side,1.355,-3.74)),dark)
	# Crisp tubular brush-guard cage around the cluster.
	for gy in [1.322,1.162]:
		cylinder(self,0.009,0.40,Vector3(lx,gy,NOSE-0.042),metal,Vector3(0,0,PI/2),10)
	for gx in [-0.19,0.05*side,0.19]:
		cylinder(self,0.009,0.165,Vector3(lx+gx,1.242,NOSE-0.042),metal,Vector3.ZERO,10)
	for gx in [-0.19,0.19]:
		for gy in [1.322,1.162]:
			cylinder(self,0.009,0.07,Vector3(lx+gx,gy,NOSE-0.01),metal,Vector3(PI/2,0,0),8)

# The original box UVs follow each moving pad through the whole cycle. Use
# those, rather than chassis position, for a rounded lip and embedded grit.
const TREAD_SHADER := """shader_type spatial;""" + MENU_POSE + """
uniform bool rubber = false;
uniform bool crown = false;
uniform bool has_finish = false;
#include "res://scripts/cover_finish.gdshaderinc"
varying float across;
varying vec2 lane;
float hash(vec2 p) {
 vec3 s=fract(p.xyx*0.1031);
 s+=dot(s,s.yzx+33.33);
 return fract((s.x+s.y)*s.z);
}
float grit(vec2 p) {
 vec2 i=floor(p), f=fract(p);
 f=f*f*(3.0-2.0*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);
}
void vertex(){
 menu_pose(VERTEX,NORMAL,BONE_INDICES,BONE_WEIGHTS);
 across=VERTEX.x+(crown ? UV2.x : CUSTOM0.r);
 lane=vec2(abs(VERTEX.x)-1.45,sign(VERTEX.x));
}
void fragment(){
 vec2 p=UV*vec2(6.0,4.0)+vec2(across*3.7,0.0);
 float coarse=grit(p);
 float fine=grit(p*4.0+coarse);
 float grain=mix(0.5,grit(p*9.0),1.0-smoothstep(0.4,1.6,length(fwidth(p))*9.0));
 vec2 inset=0.5-abs(UV-0.5);
 float dist=min(inset.x,inset.y);
 float lip=1.0-smoothstep(0.0,0.052,dist);
 float mud=smoothstep(0.27,0.79,coarse*0.61+fine*0.39+lip*0.16);
 vec3 base=rubber ? vec3(0.138,0.134,0.123) : vec3(0.22,0.205,0.17);
 vec3 earth=vec3(0.25,0.21,0.16)*(0.66+0.41*fine+0.17*grain);
 ALBEDO=mix(base,earth,mud*(rubber ? 0.68 : 0.89))*(0.84+0.32*grain);
 ALBEDO*=1.0-lip*0.47;
 ALBEDO+=vec3(0.11,0.10,0.09)*lip*smoothstep(0.32,0.85,fine);
 ROUGHNESS=mix(rubber ? 0.94 : 0.55,0.79,mud);
 ALBEDO*=mix(0.35,1.0,smoothstep(0.0,0.20,(INV_VIEW_MATRIX*vec4(VERTEX,1.0)).y));
 METALLIC=rubber ? 0.0 : 0.46*(1.0-mud);
 SPECULAR=rubber ? 0.20 : 0.42;
 if(has_finish){
  vec3 clay=finish_sample(p*vec2(0.162,0.184),0.5);
  ALBEDO*=mix(vec3(0.78),clay*3.35+0.12,0.45+0.43*mud);
  float gloss=smoothstep(0.27,0.55,clay.r+0.12*grain);
  ALBEDO*=0.71+0.21*fine;
  float edge=lip*smoothstep(0.26,0.78,0.6*fine+0.4*coarse);
  ALBEDO+=vec3(0.21,0.18,0.14)*edge*(rubber ? 0.22 : 1.0);
  // Occlude the upward faces underneath the wheels. Otherwise the sky
  // reflection draws a bright line of daylight along the contact patch.
  float height=(INV_VIEW_MATRIX*vec4(VERTEX,1.0)).y;
  float occlusion=(1.0-smoothstep(0.17,0.39,height))*smoothstep(0.35,0.89,(INV_VIEW_MATRIX*vec4(NORMAL,0.0)).y);
  AO=1.0-0.76*occlusion-0.16*lip;
  // Scale the relief in surface space, so wet ridges move with the links.
  float relief=0.002*coarse+0.0009*fine-0.0014*lip;
  vec3 tx=cross(dFdy(VERTEX),NORMAL),ty=cross(NORMAL,dFdx(VERTEX));
  float area=dot(dFdx(VERTEX),tx);
  vec3 slope=(tx*dFdx(relief)+ty*dFdy(relief))*sign(area)/max(abs(area),0.000001);
  NORMAL=normalize(NORMAL-clamp(slope,vec3(-0.19),vec3(0.19)));
  ALBEDO*=1.0-0.84*occlusion;
  float packed_mud=mud*(1.0-edge)*smoothstep(0.32,0.82,coarse+0.22*grain);
  ALBEDO=mix(ALBEDO,clay*0.39*(1.0-occlusion),0.52*packed_mud);
  float polished=edge*(1.0-occlusion)*(rubber ? 0.0 : 1.0);
  METALLIC=mix(METALLIC,0.67,polished);
  ROUGHNESS=mix(ROUGHNESS,0.31,polished);
  SPECULAR*=1.0-occlusion;
  ROUGHNESS=mix(mix(ROUGHNESS,0.36,gloss),1.0,occlusion);
  if(rubber) ROUGHNESS=max(ROUGHNESS,0.79-0.22*packed_mud);
  EMISSION=vec3(0.069,0.04,0.037)*gloss*(1.0-lip)*(1.0-occlusion);
  ALBEDO*=vec3(0.61,0.605,0.60);
  if(crown){
   // The rearmost corner of each lug traps clay. The centre
   // ridge breaks into two short, slanting reflective facets.
   float diagonal=UV.y-abs(UV.x-0.5)*0.328+0.166*(coarse-0.5);
   float bevel=smoothstep(0.076,0.183,diagonal)*(1.0-smoothstep(0.23,0.55,diagonal));
   float relief_edge=1.0-smoothstep(0.017,0.077,abs(diagonal-0.209));
   float body=smoothstep(0.01,0.18,dist)*(1.0-0.48*mud);
   float patina=clamp(0.66*coarse+0.22*fine+0.12*grain,0.0,1.0);
   float catchlight=smoothstep(0.414,0.79,patina)*body*(0.51+1.53*bevel);
   ALBEDO=mix(vec3(0.112,0.107,0.100),vec3(0.203,0.17,0.15),mud*0.81)*(0.59+0.29*body+0.21*grain);
   ALBEDO*=vec3(0.941,0.81,0.735)*(0.87+0.19*bevel+0.23*fine);
   EMISSION=(vec3(0.060,0.052,0.046)*body+vec3(0.121,0.117,0.108)*catchlight)*(1.0-occlusion);
   EMISSION+=vec3(0.15,0.114,0.082)*relief_edge*body*smoothstep(0.39,0.656,fine);
   EMISSION+=vec3(0.078,0.027,0.017)*mud*(1.0-body)*grain;
   // A narrow pool of reflected sky under each rolled fender.
   // It stays on the curved run as the pads move through it.
   float shoulder=1.0-smoothstep(0.113,0.289,abs(lane.x+0.01));
   float arch=1.0-smoothstep(0.071,0.236,abs(height-0.782));
   float shaded=smoothstep(0.004,0.288,lane.x)*(1.0-0.321*arch);
   ALBEDO*=1.0-0.65*shaded;
   EMISSION*=1.0-0.55*shaded;
   EMISSION+=vec3(0.073,0.070,0.066)*shoulder*(0.51+0.49*lane.y)*arch*(0.55+0.69*body+0.34*bevel);
   EMISSION+=vec3(0.042,0.040,0.037)*shoulder*(1.0-occlusion)*smoothstep(0.21,0.48,height)*(1.0-arch)*body;
   // The middle split fills with earth, while the short worn
   // ends catch the warm reflected light from adjacent links.
   float key=1.0-smoothstep(0.017,0.099,abs(lane.x));
   float packed=smoothstep(0.22,0.62,fine+0.41*coarse)*(0.39+0.61*lip);
   float wear=1.0-smoothstep(0.06,0.203,abs(diagonal-0.261));
   EMISSION+=vec3(0.102,0.053,0.024)*packed*(0.33+0.51*key+0.31*wear);
   EMISSION*=mix(vec3(1.0),vec3(0.787,0.726,0.677),smoothstep(0.441,0.831,height));
   // Narrow rim of wet clay and a few scuffs on the leading edge.
   // UVs and breakup are carried with the animated blocks.
   float wet=grit(vec2(9.5*UV.x+across,3.85*UV.y+fine+coarse));
   float nick=smoothstep(0.61,0.88,wet+0.081*fine)*smoothstep(0.38,0.65,coarse);
   float groove=abs(UV.x-0.47+0.226*(UV.y-0.5)+0.06*(fine-0.5)+0.21*(coarse-0.5));
   float bite=(1.0-smoothstep(0.009,0.061,groove))*smoothstep(0.246,0.613,wet);
   float gleam=smoothstep(0.31,0.85,wet)*(1.0-smoothstep(0.024,0.181,abs(UV.y-0.81)));
   ALBEDO*=(0.88+0.11*mud)*(1.0-0.36*bite);
   EMISSION*=1.0-0.29*bite;
   EMISSION+=vec3(0.097,0.081,0.069)*(0.37*gleam+1.15*nick+0.18*body)*(1.0-occlusion);
   EMISSION+=vec3(0.051,0.026,0.012)*key*(0.46+fine)*(1.0-occlusion);
   // The lip above each moving run traps damp soil and screens
   // direct sky. The small flashes stay on the clumps as they roll.
   float shelter=smoothstep(0.901,0.974,height);
   float earthlight=smoothstep(0.51,0.782,wet+0.28*fine);
   EMISSION+=vec3(0.097,0.047,0.027)*shelter*(0.25+0.94*earthlight);
   // A muted flash of sky traces the roll into the foreground.
   float roll=smoothstep(0.376,0.585,height)*(1.0-smoothstep(0.59,0.69,height));
   EMISSION+=vec3(0.069,0.066,0.062)*roll*shoulder*(0.62+0.38*lane.y)*(0.23+0.65*body+0.38*gleam);
   EMISSION*=1.0-0.22*smoothstep(0.238,0.442,height)*(1.0-smoothstep(0.645,0.743,height));
   // Cool reflected sky on the turning run, soot and packed soil
   // in the lee of each mudguard. Keep the far run in deeper shade.
   float outer=smoothstep(0.039,0.304,lane.x-0.095*arch);
   float cover=1.0-smoothstep(0.015,0.186,abs(height-0.994));
   float depth=mix(0.858,1.0,step(0.0,lane.y))*(1.0-0.326*cover)*(1.0-0.371*outer);
   ALBEDO*=depth*(0.814+0.176*arch);
   EMISSION*=depth;
   float sill=smoothstep(0.818,0.974,height)*(0.57+0.43*lane.y);
   EMISSION+=vec3(0.067,0.044,0.029)*sill*(0.10+0.98*earthlight+0.55*nick);
   ROUGHNESS=0.67+0.155*mud-0.18*catchlight;
   METALLIC=0.04;
  }
 }
}"""
static var _shared_tread_shader: Shader
var _coats: Array[ShaderMaterial] = []
var baked_coats := 0
var _cover_trim: Array[Dictionary] = []
var _cover_panels: Array[Dictionary] = []

var _blanket: MeshInstance3D
var _link_edges: MeshInstance3D

func _track_blocks() -> Array:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_weights(PackedFloat32Array([1,0,0,0]))
	# A worn, cambered face with rolled shoulders. Sweep an octagonal
	# section over each half-chevron; share vertices along the bevels.
	const STOPS := [-1.0,-0.921,-0.43,0.25,0.921,1.0]
	const BEVEL := [Vector2(-1,0.78),Vector2(-0.44,1),Vector2(0.44,1),Vector2(1,0.78),
		Vector2(1,-0.78),Vector2(0.44,-1),Vector2(-0.44,-1),Vector2(-1,-0.78)]
	var first := 0
	for part in _running_parts:
		if not part.has("station"): continue
		var rest := running_rig.get_bone_rest(part.bone)
		st.set_bones(PackedInt32Array([part.bone,0,0,0]))
		for side in [-1.0,1.0]:
			for z in [-0.11,0.0,0.11]:
				# The clay breaks differently on each pad. Its UV origin
				# rides the same bone as the tread, including on the return.
				var phase: float = part.bone*1.731+z*5.74+side*0.37
				st.set_uv2(Vector2(phase,0.0))
				var bend := 0.011+0.003*sin(phase*2.6)
				var rake: float = side*0.011
				for j in STOPS.size():
					var u: float = STOPS[j]
					var end := absf(u) == 1.0
					var rim := 0.006 if end else 0.0
					var arch := 1.0-u*u
					var step := first+8*j
					for k in BEVEL.size():
						var e: Vector2 = BEVEL[k]
						var p := Vector3(0.158*side+0.152*u,-0.081-0.005*arch+e.x*(0.019-rim),
							z+u*rake-bend*arch+e.y*(0.052-1.52*rim))
						var n := Vector3(0.0,e.x,e.y)
						if absf(e.x)==1.0: n.z *= 0.315
						else: n.y *= 0.71
						n.x = (1.8*u if end else 0.0)-(0.01*u*n.y+(rake+2.0*bend*u)*n.z)/0.152
						st.set_normal((rest.basis*n).normalized())
						st.set_uv(Vector2(0.5+0.5*u,0.5+0.5*e.y))
						st.add_vertex(rest*p)
						if j>0:
							var a := step+k
							var b := step+(k+1)%8
							for index in [a-8,b-8,b,a-8,b,a]: st.add_index(index)
					if end:
						for k in range(1,7):
							st.add_index(step)
							st.add_index(step+k+(1 if u<0.0 else 0))
							st.add_index(step+k+(0 if u<0.0 else 1))
				first += STOPS.size()*8
	return st.commit_to_arrays()

# A single skinned pass gives the thin edge of each link a stepped silhouette.
# Both the worn cheek and the round pin follow the existing shoe bone.
func _track_edges() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	st.set_weights(PackedFloat32Array([1,0,0,0]))
	for part in _running_parts:
		if not part.has("station"): continue
		var rest := running_rig.get_bone_rest(part.bone)
		st.set_bones(PackedInt32Array([part.bone,0,0,0]))
		for sign_x in [-1.0,1.0]:
			var out := rest.basis.x*float(sign_x)
			var hub := rest.origin+out*0.345
			var depth := out*0.049
			var tint := 0.82+0.12*sin(part.bone*4.18)
			for i in 10:
				var a := TAU*i/10.0
				var b := TAU*(i+1)/10.0
				var u := rest.basis*Vector3(0,0.054*cos(a),0.149*sin(a))
				var v := rest.basis*Vector3(0,0.054*cos(b),0.149*sin(b))
				var inset := hub-out*0.009
				st.set_color(Color("322b27")*Color(tint,tint,tint))
				_tri(st,hub,hub+u*0.81,hub+v*0.81,out)
				st.set_color(Color("514436")*Color(tint,tint,tint))
				_quad(st,hub+u*0.81,hub+v*0.81,inset+v,inset+u,out)
				st.set_color(Color("302a22"))
				_quad(st,inset+u,inset+v,hub+v-depth,hub+u-depth,u+v)
				var p := rest.basis*Vector3(0,0.032*cos(a),0.032*sin(a))
				var q := rest.basis*Vector3(0,0.032*cos(b),0.032*sin(b))
				var cap := hub+out*0.014
				st.set_color(Color("2d2824"))
				_quad(st,hub+p,hub+q,cap+q,cap+p,p+q)
				st.set_color(Color("605346")*Color(tint,tint,tint))
				_tri(st,cap,cap+p,cap+q,out)
	st.generate_normals()
	var edges := MeshInstance3D.new()
	edges.name = "LinkEdges"
	edges.extra_cull_margin = 0.22
	edges.mesh = st.commit()
	var steel := material(Color.WHITE,0.8,0.46)
	steel.vertex_color_use_as_albedo = true
	edges.mesh.surface_set_material(0,steel)
	var blocks := _tread_material(true) as ShaderMaterial
	blocks.set_shader_parameter("crown",true)
	_coats.append(blocks)
	edges.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,_track_blocks())
	edges.mesh.surface_set_material(1,blocks)
	add_child(edges)
	edges.skin = running_rig.create_skin_from_rest_transforms()
	edges.skeleton = edges.get_path_to(running_rig)
	return edges

# The commander's gun, the hatch and the muzzle's sight, modelled in Blender for the title. Each kind of part is one
# mesh, hung on the turret or on the barrel, with its close shade and worn edges measured there.
const STATION_TONES := {"steel":["111112",0.9],"can":["2e2d2b",1.0],"lid":["8a8884",1.0],"worn":["6a675f",1.0],
	"pad":["0c0c0d",0.7],"grip":["131312",0.8],"dark":["040404",0.2],"bore":["020202",0.0],"strap":["0c0c0d",0.5]}

func _weapon_station() -> void:
	if not FileAccess.file_exists(STATION) or FileAccess.get_sha256(STATION) != STATION_SHA: return
	_station_parts(JSON.parse_string(FileAccess.get_file_as_string(STATION)))

func _station_parts(file: Dictionary) -> void:
	var homes := {"turret":turret_root,"barrel":barrel}
	for home: String in homes:
		var top := Node3D.new()
		top.name = "TitleStation"
		homes[home].add_child(top)
		homes[home] = top
		_station.append(top)
	var block := func(b: Array) -> PackedByteArray: return Marshalls.base64_to_raw(b[0]).decompress(int(b[1]),FileAccess.COMPRESSION_DEFLATE)
	for part: Dictionary in file.parts:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = block.call(part.points).to_vector3_array()
		arrays[Mesh.ARRAY_NORMAL] = block.call(part.normals).to_vector3_array()
		arrays[Mesh.ARRAY_INDEX] = block.call(part.index).to_int32_array()
		var open: PackedByteArray = block.call(part.shade)
		var worn: PackedByteArray = block.call(part.edge)
		var colours := PackedColorArray()
		for i in open.size(): colours.append(Color8(open[i],255-worn[i],255))
		arrays[Mesh.ARRAY_COLOR] = colours
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		var kind: PackedStringArray = ("turret:"+part.kind).split(":").slice(-2)
		var node := MeshInstance3D.new()
		node.name = kind[1]
		node.mesh = mesh
		var tone: Array = STATION_TONES[kind[1]]
		node.material_override = _plain_steel(Color(tone[0]),tone[1])
		# The gun is so tall that its shadow would darken the loader's face each time he comes up.
		if part.kind=="steel": node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		homes[kind[0]].add_child(node)

# One stitched canvas roll. Compress the cloth at two straps and gather
# the folds into the bindings, rather than laying stripes on a cylinder.
func _stowed_canvas() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var last := PackedVector3Array()
	const SIDES := 32
	for j in 73:
		var u := j/72.0
		var ring := PackedVector3Array()
		var band := absf(absf(u-0.5)-0.29)
		var strap := band<0.023
		var rim := smoothstep(0.0,0.074,minf(u,1.0-u))
		var cinch := 1.0-smoothstep(0.026,0.084,band)
		var z := 0.12+1.43*u
		var center := Vector3(1.65,0.886-0.034*u+0.02*sin(PI*u),z)
		for i in SIDES:
			var a := TAU*i/SIDES
			var crimp := sin(a*7.0+3.0*u)+0.45*sin(a*13.0-8.0*u)
			var fold := crimp*0.034+0.04*sin(23.0*u+2.0*sin(a*3.0))
			var radius := (0.69+0.31*rim)*(1.0-0.18*cinch+fold*(1.0-0.72*cinch))
			if strap: radius+=0.041
			ring.append(center+Vector3(0.205*radius*cos(a),0.168*radius*sin(a),0.012*crimp*(1.0-rim)))
		var dye := 0.42 if strap else 0.72+0.13*rim-0.20*cinch
		st.set_color(Color(dye,dye,dye))
		for i in SIDES:
			var k := (i+1)%SIDES
			if j>0:
				_quad(st,last[i],last[k],ring[k],ring[i],ring[i]-center)
			if j==0 or j==72:
				var end := Vector3.FORWARD if j==0 else Vector3.BACK
				_tri(st,center-end*0.025,ring[i],ring[k],end)
		last = ring
	st.generate_normals()
	st.index()
	var bundle := MeshInstance3D.new()
	bundle.name = "WaxedCanvas"
	bundle.mesh = st.commit()
	var waxed := cloth_material(Color("43392b"))
	waxed.set_shader_parameter("bedroll",true)
	bundle.material_override = waxed
	# Stow across the rear instead of breaking the long top edge.
	bundle.transform = _canvas_stow()
	turret_root.add_child(bundle)
	return bundle

# The title's light layer for everything steel. cover_scene.gd lights it.
const STEEL_LAYER := 4

# The cover's panes reflect the same painted sky as the backdrop. Two
# reflections at different depths slide past one another as the body rocks.
const COVER_GLASS := """shader_type spatial;
uniform sampler2D sky_plate : source_color, filter_linear_mipmap, repeat_disable;
uniform float drift = 0.0;
void fragment(){
 // Each BoxMesh face occupies one tile of Godot's 3 by 2 atlas.
 vec2 p=fract(UV*vec2(3.0,2.0))*2.0-1.0;
 vec2 edge=abs(p)-vec2(0.88,0.84);
 float d=length(max(edge,vec2(0.0)))+min(max(edge.x,edge.y),0.0)-0.085;
 float aa=clamp(fwidth(d),0.006,0.12);
 float opening=1.0-smoothstep(-aa,aa,d);
 vec3 ray=reflect(-VIEW,NORMAL);
 vec2 view=ray.xy*vec2(0.29,-0.55);
 // Late-eighties cover art: smoked, almost opaque glass behind a
 // blackened metal lip. The sky is reflected, never a luminous overlay.
 float fine=1.0-smoothstep(0.025,0.105,length(fwidth(p)));
 vec2 sky=vec2(0.68,0.44)+p*vec2(0.17,0.22)+view*0.53;
 sky+=vec2(0.035*sin(0.39*drift),0.047*sin(0.31*drift+0.7*p.x));
 vec3 smoke=texture(sky_plate,sky).rgb;
 float fleck=texture(sky_plate,vec2(0.52,0.43)+p*vec2(0.31,0.24)).g;
 float top=1.0-smoothstep(-0.45,0.19,p.y+0.18*p.x);
 float ledge=1.0-smoothstep(0.53,0.98,-p.y);
 float seal=smoothstep(0.0,0.25,-d);
 vec3 glass=mix(vec3(0.039,0.043,0.044),vec3(0.116,0.151,0.152),top);
 glass+=smoke*vec3(0.22,0.195,0.158)*(0.21+0.79*top);
 glass+=vec3(0.07,0.085,0.092)*exp(-abs(p.x+p.y*0.28+0.59)*14.0)*top;
 glass+=vec3(0.42,0.36,0.22)*smoothstep(0.63,0.96,p.y)*fleck*fine;
 glass+=vec3(0.37,0.38,0.33)*exp(-abs(d+0.036)*118.0)*smoothstep(-0.1,0.74,p.y-p.x)*fine;
 float lip=exp(-abs(d-0.043)*42.0)*(0.48+0.92*fleck);
 float inset=opening*(0.42+0.58*seal)*(0.52+0.48*ledge);
 ALBEDO=mix(vec3(0.042,0.039,0.032)+lip*vec3(0.19,0.16,0.12),vec3(0.009,0.012,0.013),opening);
 AO=0.52+0.48*inset;
 EMISSION=glass*inset*0.61;
 ROUGHNESS=mix(0.62,0.23,opening);
 METALLIC=0.32;
 SPECULAR=0.16;
}"""
var _panes: Array[ShaderMaterial] = []
var _cover_fittings: Node3D
var _cover_aprons: Node3D
var _skirt_returns: Array[Node3D] = []
var _roof_portrait: Node3D
var _chest_guard: Node3D
var _far_portrait: Node3D
var _far_trim: Node3D

func _dress_glass(node: MeshInstance3D, sky: Texture2D) -> void:
	if node.get_parent()==turret_root:
		var data := node.mesh.surface_get_arrays(0)
		_seat_roof(data,node.material_override)
		var fitted := ArrayMesh.new()
		fitted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
		_cover_panels.append({"node":node,"original":node.mesh,"rounded":fitted})
	var pane := ShaderMaterial.new()
	if _panes.is_empty():
		pane.shader = Shader.new()
		pane.shader.code = COVER_GLASS
	else:
		pane.shader = _panes[0].shader
	pane.set_shader_parameter("sky_plate",sky)
	pane.set_shader_parameter("drift",0.0 if is_nan(_last_cover_time) else _last_cover_time)
	_panes.append(pane)
	_cover_trim.append({"node":node,"original":node.material_override,"oxide":pane})

const TUNGSTEN := """shader_type spatial;
render_mode unshaded;
varying vec2 lens;
varying float near_glass;
void vertex(){
 near_glass=step(0.0,VERTEX.x);
 float x=mix(-0.865,0.935,near_glass);
 VERTEX.xy=vec2(x,1.255)+1.133*(VERTEX.xy-vec2(x,1.255));
 lens=(VERTEX.xy-vec2(x,1.255))/0.0544;
}
void fragment(){
 // Fluted glass over a hot bowl: upright ribs, with the box's three soft gleams, two high and one low.
 float r=length(lens);
 float aa=fwidth(r);
 float beam=1.0-smoothstep(0.275,1.016,r);
 float rib=0.54+0.46*sin(lens.x*22.0+1.8*lens.y);
 vec2 high=vec2(abs(lens.x-0.02)-0.32,lens.y-0.25), low=lens-vec2(0.02,-0.36);
 vec3 glass=vec3(0.91,0.257,0.031)+vec3(0.31,0.47,0.135)*beam+vec3(0.17,0.29,0.36)*exp(-11.0*dot(high,high));
 glass+=vec3(0.16,0.30,0.42)*beam*rib+vec3(0.15,0.28,0.40)*exp(-9.0*dot(low,low));
 glass*=mix(vec3(0.995,0.921,0.646),vec3(1.0,1.079,1.096),near_glass);
 // The sphere's own outline is a coarse polygon. Cut a true circle just inside it.
 ALBEDO=mix(glass,vec3(0.016,0.011,0.008),smoothstep(0.86-aa,0.86+aa,r));
}"""

# Plain dark steel, as the box paints the roof fittings: near black, sky on what is turned up and to the left, a thin
# worn edge and a fine, even grain. COLOR.r is how much open sky a point sees and 1-COLOR.g how bare its edge is worn.
const STEEL_SHADER := """shader_type spatial;
uniform vec3 tone : source_color = vec3(0.10,0.105,0.11);
uniform float gloss = 1.0;
uniform float warmth = 0.30;
varying vec3 lp;
varying vec3 ln;
""" + GRAIN + """
void vertex(){ lp=VERTEX; ln=NORMAL; }
void fragment(){
 vec3 n=normalize(ln);
 vec3 w=abs(n);
 vec2 at=w.x>w.y && w.x>w.z ? lp.zy : (w.y>w.z ? lp.xz : lp.xy);
 float open=COLOR.r;
 float bare=1.0-COLOR.g;
 float grit=speckle(at);
 float cloud=0.6*grains(at*9.0+3.0)+0.4*grains(at*23.0);
 bare*=smoothstep(0.18,0.62,0.55*cloud+0.45*open);
 float ndotv=clamp(dot(NORMAL,VIEW),0.0,1.0);
 float fres=pow(1.0-ndotv,3.2);
 float sky=0.28+0.72*smoothstep(-0.38,0.65,n.y);
 float left=pow(max(dot(n,vec3(0.866,0.46,-0.196)),0.0),6.0);
 float shut=mix(0.22,1.0,open);
 ALBEDO=mix(tone*(0.78+0.44*cloud),vec3(0.34,0.335,0.33),0.75*bare)*(1.0+0.16*grit)*shut;
 METALLIC=0.45+0.25*bare;
 ROUGHNESS=clamp(0.56-0.14*bare+0.08*grit,0.3,0.8);
 SPECULAR=0.5;
 EMISSION=(vec3(0.0265,0.0235,0.0225)*sky+vec3(0.099,0.086,0.079)*left+vec3(0.16,0.085,0.040)*fres*smoothstep(0.1,0.7,n.x-n.z*0.38))*gloss;
 EMISSION+=vec3(0.165,0.161,0.156)*bare*(0.35+0.65*smoothstep(-0.2,0.7,n.y+0.4*n.x));
 EMISSION*=(1.0+0.30*grit)*shut*(0.80+0.36*cloud);
 RIM=0.0;
}
// Bare steel shows how strong a light is far more than its colour: under this fire it would turn to brown wood,
// and under the cool light from the sky it would look blue beside the body.
void light(){
 vec3 plain=vec3(dot(LIGHT_COLOR,vec3(0.40,0.45,0.15)));
 vec3 glow=(LIGHT_COLOR.b>LIGHT_COLOR.r ? plain*vec3(1.06,0.985,0.95) : mix(plain,LIGHT_COLOR,warmth))*ATTENUATION;
 vec3 h=normalize(LIGHT+VIEW);
 float a=ROUGHNESS*ROUGHNESS;
 float nh=max(dot(NORMAL,h),0.0);
 float d=nh*nh*(a*a-1.0)+1.0;
 float nl=clamp(dot(NORMAL,LIGHT),0.0,1.0);
 DIFFUSE_LIGHT+=glow*nl/PI*(1.0-METALLIC);
 SPECULAR_LIGHT+=glow*nl*SPECULAR_AMOUNT*0.036*gloss*a*a/(PI*d*d);
}"""
var _steel_shader: Shader

func _plain_steel(tone: Color, gloss := 1.0) -> ShaderMaterial:
	if _steel_shader == null:
		_steel_shader = Shader.new()
		_steel_shader.code = STEEL_SHADER
	var steel := ShaderMaterial.new()
	steel.shader = _steel_shader
	steel.set_shader_parameter("tone",tone)
	steel.set_shader_parameter("gloss",gloss)
	return steel

# The boxes round the commander's feet are nearly black on the box, and all of a piece.
var _roof_boxes: ShaderMaterial
func _box_steel() -> ShaderMaterial:
	if _roof_boxes == null: _roof_boxes = _plain_steel(Color("0b0b0c"),0.4)
	return _roof_boxes

# The dark painted steel the title's small fittings share.
func _trim_steel(colour: Color) -> ShaderMaterial:
	var steel := paint_material(colour,1.0,0.65,0.14)
	steel.set_shader_parameter("trim",true)
	steel.set_shader_parameter("rigid_local",true)
	_coats.append(steel)
	return steel

func _prepare_trim(node: MeshInstance3D, surface: StandardMaterial3D) -> void:
	if surface.has_meta("tungsten"):
		var lens := ShaderMaterial.new()
		lens.shader = Shader.new()
		lens.shader.code = TUNGSTEN
		_cover_trim.append({"node":node,"original":surface,"oxide":lens})
		return
	if surface.has_meta("cover_ink"):
		# Keep the box-art insignia legible without catching a white specular flash.
		var faded := material(Color("89704b"),0.97)
		faded.metallic_specular = 0.08
		_cover_trim.append({"node":node,"original":surface,"oxide":faded})
		return
	if surface.has_meta("range_only"):
		_cover_trim.append({"node":node,"original":surface,"oxide":surface})
		return
	# Preserve transparent, emissive and coloured details. Only dull, neutral
	# fittings get a dark oxide version of the same finish as the bodywork.
	if node.skin != null or surface.emission_enabled or surface.albedo_texture != null: return
	if surface.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED: return
	var crew_trim := node.get_parent()==crew or node.get_parent()==_roof_portrait
	if surface.roughness < 0.3 or surface.albedo_color.v < (0.069 if crew_trim else 0.09): return
	if surface.albedo_color.s > 0.36 or surface.albedo_color.v > 0.62: return
	if node.get_parent()==barrel:
		_cover_trim.append({"node":node,"original":surface,"oxide":_plain_steel(Color("201f20"),0.55)})
		return
	var oxide := _trim_steel(surface.albedo_color)
	var studs := surface.has_meta("side_studs")
	if (studs or surface==metal) and node.get_parent()==turret_root:
		var data := node.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		for i in vertices.size():
			if studs:
				if vertices[i].z < -1.9:
					vertices[i].z += 0.80 if vertices[i].x>0.0 else 1.55
			elif vertices[i].x < -1.7 and vertices[i].z < 0.0:
				# No loose rail end may show past the far cheek.
				vertices[i].z += 1.85
			elif absf(vertices[i].x-1.0)<0.04 and absf(vertices[i].z-1.42)<0.04 and vertices[i].y>0.76:
				# The box has one mast behind the hatch lid. Fold this second post away.
				vertices[i] = Vector3(1.0,0.6,1.42)
		data[Mesh.ARRAY_VERTEX] = vertices
		var moved := ArrayMesh.new()
		moved.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
		_cover_panels.append({"node":node,"original":node.mesh,"rounded":moved})
	oxide.set_shader_parameter("blued",surface.has_meta("blued"))
	_cover_trim.append({"node":node,"original":surface,"oxide":oxide})

# The title's headlamps have the box's own brackets. Fold the shared cage, hood and housing away behind them.
func _clear_lamps(node: MeshInstance3D) -> void:
	var at := _cover_panels.find_custom(func(panel): return panel.node==node)
	var arrays: Array = (node.mesh if at<0 else _cover_panels[at].rounded).surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var changed := false
	for i in points.size():
		var p := points[i]
		if p.y>1.12 and p.z< -3.5 and absf(p.x)>0.6 and absf(p.x)<1.2:
			points[i] = Vector3(signf(p.x)*0.9,1.24,-3.6)
			changed = true
	if not changed: return
	arrays[Mesh.ARRAY_VERTEX] = points
	var cleared := ArrayMesh.new()
	cleared.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	if at<0: _cover_panels.append({"node":node,"original":node.mesh,"rounded":cleared})
	else: _cover_panels[at].rounded = cleared

# Refit the two front volumes of the rounded cover mesh. The front ridge
# projects furthest near the centre, then sweeps back to the side rails.
# Work on the dressed arrays only, preserving the indexed bevels and AO.
func _sweep_portrait(arrays: Array) -> void:
	var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var points := source.duplicate()
	for i in source.size():
		var p := source[i]
		if p.z > -1.84: continue
		var outer := (absf(p.x)-0.55)/1.15
		var crown := (p.y-0.37)/0.38
		var bottom := clampf((p.z+2.30)/0.34,0.0,1.0)
		# The lit cheek is a *plane* right up to the corner. An independent
		# setback at each corner twisted it along the triangulation diagonal.
		# Carry the small offset of each original bevel through the same map.
		if p.x>0.0:
			var x := lerpf(0.401+0.16*crown,1.94-0.24*crown,outer)-0.43*outer*bottom
			var y := lerpf(0.124+0.588*crown,0.177+0.544*crown,outer)+0.313*bottom
			var inset := p.z+2.4-0.04*crown
			points[i] = Vector3(x,y,0.1774*x+0.2143*y-2.46+inset)
		else:
			# The far shoulder turns away quickly, leaving a narrow wedge
			# behind the brow. Keep the rolling edge tangent to that plane.
			var x := lerpf(-0.177-0.189*crown,-1.741+0.049*crown,outer)+0.39*outer*bottom
			var y := lerpf(0.125,0.095,outer)+0.565*crown+0.31*bottom
			var inset := p.z+2.4-0.04*crown
			points[i] = Vector3(x,y,-0.943*x+0.32*y-2.543+inset)
	_carry_normals(arrays,source,points)

# Transport the split normals with the new geometry. Preserve the
# sculpt's normal detail and the smooth roll across narrow bevels.
func _carry_normals(arrays: Array, source: PackedVector3Array, points: PackedVector3Array, fabric := false) -> void:
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var before := PackedVector3Array()
	before.resize(points.size())
	var after := before.duplicate()
	for i in range(0,indices.size(),3):
		var a := indices[i]
		var b := indices[i+1]
		var c := indices[i+2]
		if source[a]==points[a] and source[b]==points[b] and source[c]==points[c]: continue
		var old := (source[c]-source[a]).cross(source[b]-source[a])
		var fit := (points[c]-points[a]).cross(points[b]-points[a])
		for j in range(i,i+3):
			before[indices[j]] += old
			after[indices[j]] += fit
	for i in points.size():
		if before[i].length_squared()<1e-20 or after[i].length_squared()<1e-20: continue
		var turn := Quaternion(before[i].normalized(),after[i].normalized())
		normals[i] = (turn*normals[i]).normalized()
		# Keep the sculpt relief, but avoid flipping the highlight at
		# tightly compressed seams where the rest normal turns inwards.
		if fabric:
			var normal := after[i].normalized()
			normals[i] = normal.lerp(normals[i],smoothstep(0.24,0.87,normal.dot(normals[i]))).normalized()
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals

# Fold the inside corners back along the diagonal in the painting. Split
# triangles at the crease so the broad face stays planar and its baked
# shading reaches the cut. The two sides need independent split normals.
func _fold_portrait(arrays: Array) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces := PackedInt32Array()
	var turned := {}
	# The far crease is shorter and nearly horizontal in perspective.
	const NEAR := Vector3(1.0,2.26,0.72)
	const FAR := Vector3(-0.778,2.878,0.185)
	const CUT := 1.303
	for t in range(0,indices.size(),3):
		var triangle := indices.slice(t,t+3)
		var plane := NEAR if points[triangle[0]].x>0.0 else FAR
		var d := PackedFloat32Array()
		for j in triangle:
			d.append(plane.dot(points[j])-CUT+2.4*plane.z)
		if minf(d[0],minf(d[1],d[2])) >= 0.0:
			faces.append_array(triangle)
			continue
		for folded in [false,true]:
			var polygon := PackedInt32Array()
			for j in 3:
				var k := (j+1)%3
				var a := triangle[j]
				var b := triangle[k]
				if (d[j]<0.0)==folded:
					polygon.append(a)
				if (d[j]<0.0)!=(d[k]<0.0):
					var u := d[j]/(d[j]-d[k])
					polygon.append(points.size())
					points.append(points[a].lerp(points[b],u))
					normals.append(normals[a].lerp(normals[b],u).normalized())
					colours.append(colours[a].lerp(colours[b],u))
			for j in range(2,polygon.size()):
				faces.append_array(PackedInt32Array([polygon[0],polygon[j-1],polygon[j]]))
			if folded:
				for j in polygon: turned[j] = plane
	# Inverse transpose of z' = z - 0.83 * distance.
	for j in turned:
		var plane: Vector3 = turned[j]
		if j < arrays[Mesh.ARRAY_VERTEX].size():
			points[j].z += 0.83*(CUT-2.4*plane.z-plane.dot(points[j]))
		normals[j] = (normals[j]+plane*(0.83*normals[j].z/(1.0-0.83*plane.z))).normalized()
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = faces

# Refine the rigid roof islands after the imported normals and occlusion
# have matched. Both the small window and its surround use the same map.
func _seat_roof(arrays: Array, mat: Material) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var lid := Basis.from_euler(Vector3(-1.25,0,0.25)).transposed()
	for i in points.size():
		var p := points[i]
		var scale_by := Vector3.ONE
		var pivot := Vector3.ZERO
		var offset := Vector3.ZERO
		if mat == dark:
			var disc := lid*(p-Vector3(0.82,1.4,0.98))
			var strap := absf(absf(p.x-0.98)-0.13)<0.016 and absf(absf(p.y-1.38)-0.268)<0.006 and absf(p.z-0.62)<0.052
			if strap or (absf(disc.y)<0.033 and disc.length()<0.365):
				# The title has its own hatch lid and no pack: fold the plain disc and
				# the pack's straps away inside the ring.
				points[i] = Vector3(0.75,0.9,0.45)
				continue
			elif p.y>0.70 and p.z< -1.49 and p.z> -1.75 and absf(p.x)<0.51:
				# Keep the shield's rolled top below the roof line.
				pivot.y = 0.70
				scale_by.y = 0.3
			elif p.y>0.96 and p.z>0.04 and p.z<0.86 and p.x>0.35:
				pivot.y = 0.97
				scale_by.y = 0.51
			else: continue
		elif p.z < -0.58 and p.z > -1.32 and p.x>0.495 and p.x<1.006 and p.y>0.764:
			pivot = Vector3(0.75,0.88,-0.94)
			scale_by = Vector3(0.974,0.944,0.647)
			offset = Vector3(0.219,0.025,0.031)
		elif p.x<0.0 and p.y>0.782 and p.z>0.34 and p.z<0.685:
			pivot = Vector3(-0.70,0.796,0.364)
			scale_by = Vector3(0.693,0.578,0.608)
			offset = Vector3(-0.061,0,0.031)
		else: continue
		points[i] = pivot+offset+(p-pivot)*scale_by
		normals[i] = (normals[i]/scale_by).normalized()
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals

func set_cover_finish(art: Dictionary) -> void:
	if not cover_detail: return
	barrel.scale = Vector3.ONE if art.is_empty() else Vector3(0.934,0.955,1.0)
	if not art.is_empty() and _coats.is_empty():
		for node in find_children("*","MeshInstance3D",true,false):
			if node.skin != null and (node.material_override==dark or node.material_override==metal): _clear_lamps(node)
			if node.material_override is StandardMaterial3D:
				if node.material_override.has_meta("cover_pane"):
					_dress_glass(node,art.sky)
				else:
					_prepare_trim(node,node.material_override)
				continue
			var mat := node.material_override as ShaderMaterial
			if not mat or mat.shader not in [_shared_paint_shader,_shared_tread_shader]: continue
			if not _coats.has(mat): _coats.append(mat)
			# Each rigid group has its own short-range Blender visibility bake.
			# Never paint a static shadow on moving or mismatched geometry.
			if node.skin != null or mat.shader != _shared_paint_shader: continue
			if node.get_parent() != self and node.get_parent() != turret_root: continue
			var arrays: Array = node.mesh.surface_get_arrays(0)
			var key: String = node.get_meta("cover_key") if node.has_meta("cover_key") else _cover_batch_selector(arrays)
			if not art.visibility.has(key): continue
			if art.edges.has(key):
				var edge: Dictionary = art.edges[key]
				arrays.fill(null)
				arrays[Mesh.ARRAY_VERTEX] = _studio_vectors(edge.position)
				arrays[Mesh.ARRAY_NORMAL] = _studio_vectors(edge.normal)
				arrays[Mesh.ARRAY_INDEX] = Marshalls.base64_to_raw(edge.index).to_int32_array()
			var access := Marshalls.base64_to_raw(art.visibility[key])
			if access.size() != arrays[Mesh.ARRAY_VERTEX].size(): continue
			var colours := PackedColorArray()
			for sample in access:
				colours.append(Color(sample/255.0,1,1))
			arrays[Mesh.ARRAY_COLOR] = colours
			if mat == fender_paint and node.get_parent()==self:
				var corners: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				for j in corners.size():
					var v := corners[j]
					if absf(v.x)>1.09 and absf(v.x)<1.772 and v.z<NOSE+0.35:
						# The original crown is inside the new folded sheet.
						corners[j].y -= 0.056*smoothstep(1.19,1.35,v.y)
					if v.x< -1.773 and absf(v.z-(NOSE+1.35*cos(FLARE))) < 0.04:
						corners[j].y -= 0.246
				arrays[Mesh.ARRAY_VERTEX] = corners
			if node.get_parent()==turret_root and (mat==turret_paint or mat==dark):
				_seat_roof(arrays,mat)
			if art.edges.has(key) and mat == turret_paint and node.mesh.get_aabb().position.z < -2.3:
				_sweep_portrait(arrays)
				_fold_portrait(arrays)
			var coated := ArrayMesh.new()
			coated.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			_cover_panels.append({"node":node,"original":node.mesh,"rounded":coated})
			baked_coats += 1
			if node.get_parent()==turret_root and coated.get_aabb().end.y>0.95:
				_cover_trim.append({"node":node,"original":mat,"oxide":_box_steel()})
			if mat == bustle_paint:
				# Body paint looks navy in the cold shade behind the roof fittings.
				_cover_trim.append({"node":node,"original":mat,"oxide":_trim_steel(Color("312f2a"))})
	if not art.is_empty() and _blanket == null: _blanket = _stowed_canvas()
	if not art.is_empty() and _station.is_empty(): _weapon_station()
	for part in _station: part.visible = not art.is_empty()
	if _blanket != null: _blanket.visible = not art.is_empty()
	if _cover_fittings != null: _cover_fittings.visible = not art.is_empty()
	if _chest_guard != null:
		_chest_guard.position.y = 0.0 if art.is_empty() else -0.134
	if _cover_aprons != null: _cover_aprons.visible = not art.is_empty()
	for flap in _skirt_returns:
		var side := signf(flap.position.x)
		var pivot := Vector3(0,1.305,0)
		var slope := Basis(Vector3.UP,FLARE*side)*Basis(Vector3.RIGHT,0.185 if side<0 and not art.is_empty() else 0.0)
		if not art.is_empty():
			# The folded side stops at the skirt rather than continuing
			# down as a pale bar in front of the dark moving links.
			slope *= Basis.from_scale(Vector3(1,0.68 if side<0 else 0.91,1))
		flap.transform = Transform3D(slope,Vector3(1.83*side,0,NOSE)+pivot-slope*pivot)
		# The title's near corner has the box's own plate in its place.
		flap.visible = art.is_empty() or side<0.0
	if _roof_portrait != null:
		# The range keeps its own gun and grips. So does the title if the new ones are missing or altered.
		_roof_portrait.visible = art.is_empty() or _station.is_empty()
		# The loader's machine gun stands on its own mount, swung round the hatch ring clear of the coax.
		_far_portrait.transform = Transform3D.IDENTITY if art.is_empty() else Transform3D(Basis.IDENTITY,Vector3(-0.154,0.0,0.126))
		_far_trim.visible = not art.is_empty()
	if not art.is_empty() and _link_edges == null and not _shoe_path.is_empty():
		_link_edges = _track_edges()
	if _link_edges != null: _link_edges.visible = not art.is_empty()
	for node: MeshInstance3D in find_children("*","MeshInstance3D",true,false):
		# Everything but the men themselves is steel, and takes the title's paler firelight.
		if node.skin == null or not crew.is_ancestor_of(node):
			node.layers = 1 if art.is_empty() else STEEL_LAYER
	if _title_crew != null:
		for man in _title_crew.nodes: man.layers = 1
	for panel in _cover_panels:
		panel.node.mesh = panel.original if art.is_empty() else panel.rounded
	for item in _cover_trim:
		item.node.material_override = item.original if art.is_empty() else item.oxide
		if item.original.has_meta("range_only"):
			item.node.visible = art.is_empty()
	for mat in _coats:
		if mat.shader==_shared_paint_shader: mat.set_shader_parameter("relief_tile",art.get("detail"))
		mat.set_shader_parameter("has_finish",not art.is_empty())
		mat.set_shader_parameter("varnish",art.get("surface"))
	for cloth in _uniforms:
		cloth.set_shader_parameter("relief_tile",art.get("detail"))
	_bind_rows(not art.is_empty())

func _tread_material(is_pad: bool) -> Material:
	if not cover_detail:
		return material(Color("282824"),0.94) if is_pad else material(Color("38342a"),0.83,0.15)
	if _shared_tread_shader == null:
		_shared_tread_shader = Shader.new()
		_shared_tread_shader.code = TREAD_SHADER
	var finish := ShaderMaterial.new()
	finish.shader = _shared_tread_shader
	finish.set_shader_parameter("rubber",is_pad)
	return finish

func _running_gear(side: float, rubber: Material) -> void:
	var track := _tread_material(false)
	var pad := _tread_material(true)
	var x: float = 1.45*side
	# Seven dual road wheels, front idler, rear drive sprocket and two return rollers.
	for i in range(7):
		var z := -2.55+i*0.82
		_wheel_bone(Vector3(x,0.4,z),0.32)
		for half in [-0.15,0.15]:
			cylinder(self,0.32,0.13,Vector3(x+half,0.4,z),dark,Vector3(0,0,PI/2),18)
			cylinder(self,0.14,0.14,Vector3(x+half,0.4,z),metal,Vector3(0,0,PI/2),10)
		_running_bone = 0
		box(self,Vector3(0.34,0.12,0.55),Vector3(x,0.6,z+0.2),dark,Vector3(-0.35,0,0))
	_wheel_bone(Vector3(x,0.55,-3.3),0.31)
	for half in [-0.15,0.15]:
		cylinder(self,0.31,0.13,Vector3(x+half,0.55,-3.3),dark,Vector3(0,0,PI/2),18)
	_wheel_bone(Vector3(x,0.56,3.5),0.36)
	for half in [-0.15,0.15]:
		cylinder(self,0.36,0.11,Vector3(x+half,0.56,3.5),metal,Vector3(0,0,PI/2),18)
	for t in range(12):
		var angle := TAU*t/12.0
		box(self,Vector3(0.36,0.09,0.09),Vector3(x,0.56+sin(angle)*0.39,3.5+cos(angle)*0.39),dark,Vector3(angle,0,0))
	for z in [-1.3,1.0]:
		_wheel_bone(Vector3(x,0.8,z),0.1)
		cylinder(self,0.1,0.3,Vector3(x,0.8,z),dark,Vector3(0,0,PI/2),10)
	_running_bone = 0
	# Track: shoes along the ground run, up and over the idler and sprocket, and the top run.
	var path: Array = []
	path.append_array(_track_line(Vector2(-2.9,0.07),Vector2(2.9,0.07),15))
	path.append_array(_track_line(Vector2(2.9,0.07),Vector2(3.5469,0.1426),3))
	path.append_array(_track_arc(Vector2(3.5,0.56),0.42,-1.4590,1.75,5))
	path.append_array(_track_line(Vector2(3.3,0.96),Vector2(-3.1,0.92),16))
	path.append_array(_track_arc(Vector2(-3.3,0.55),0.39,1.75,4.5104,6))
	path.append_array(_track_line(Vector2(-3.3782,0.1679),Vector2(-2.9,0.07),3))
	if running_rig != null and _shoe_path.is_empty():
		_shoe_path = path
		for i in path.size():
			_shoe_stations.append(_shoe_length)
			_shoe_length += path[i].p.distance_to(path[(i+1)%path.size()].p)
	for index in path.size():
		var shoe: Dictionary = path[index]
		var pitch: float = shoe.pitch
		var p: Vector2 = shoe.p
		var n: Vector2 = shoe.n
		if running_rig != null:
			var station := index*_shoe_length/path.size()
			var rest := _shoe_frame(x,station)
			_running_bone = _motion_bone(running_rig,rest,"Shoe%d" % _running_parts.size())
			var original := Transform3D(Basis(Vector3.RIGHT,pitch),Vector3(x,p.y,p.x))
			_shoe_rebind[_running_bone] = rest*original.affine_inverse()
			_running_parts.append({"bone":_running_bone,"station":station,"x":x})
		box(self,Vector3(0.64,0.07,0.36),Vector3(x,p.y,p.x),track,Vector3(pitch,0,0))
		# Rubber pads, two per shoe, standing proud of the mud-caked shoe.
		for px in [-0.17,0.17]:
			box(self,Vector3(0.24,0.06,0.26),Vector3(x+px,p.y+n.y*0.055,p.x+n.x*0.055),pad,Vector3(pitch,0,0))
		# Steel grouser on the outer face of every shoe.
		box(self,Vector3(0.66,0.035,0.06),Vector3(x,p.y+n.y*0.045,p.x+n.x*0.045),metal,Vector3(pitch,0,0))
	_running_bone = 0

# Track shoes as {p: (z, y) centre, pitch: rotation about x, n: outward normal in (z, y)}.
# A box's long axis (+z) pitched by atan2(-dy, dz) follows the direction (dz, dy).
const TRACK_CENTRE := Vector2(0.0,0.55)

func _track_line(a: Vector2, b: Vector2, count: int) -> Array:
	var shoes: Array = []
	var d := (b-a).normalized()
	var n := Vector2(-d.y,d.x)
	var mid := (a+b)*0.5
	if n.dot(mid-TRACK_CENTRE) < 0.0:
		n = -n
	for i in range(count):
		shoes.append({"p":a.lerp(b,(i+0.5)/count),"pitch":atan2(-d.y,d.x),"n":n})
	return shoes

func _track_arc(centre: Vector2, radius: float, from: float, to: float, count: int) -> Array:
	var shoes: Array = []
	for i in range(count):
		var t := from+(to-from)*(i+0.5)/count
		var n := Vector2(cos(t),sin(t))
		shoes.append({"p":centre+n*radius,"pitch":atan2(-n.x,-n.y),"n":n})
	return shoes

func _skirts(side: float) -> void:
	var x: float = 1.8*side
	# Heavy front skirt plate hinged at the fender's outer edge and splayed out, as on the box
	# cover, with a rolled top lip and a raked lower edge; then ballistic panels butted with
	# dark seams and bolted along the top.
	var flare := Node3D.new()
	add_child(flare)
	if cover_detail: _skirt_returns.append(flare)
	flare.transform = Transform3D(Basis(Vector3.UP,FLARE*side),Vector3(1.83*side,0,NOSE))
	var plate := [Vector2(0,1.34),Vector2(0,1.12),Vector2(0.08,0.72),Vector2(1.35,0.5),Vector2(1.35,1.27)]
	extrude_x(flare,plate,minf(0.0,-0.06*side),maxf(0.0,-0.06*side),paint)
	cylinder(flare,0.035,1.35,Vector3(-0.02*side,1.3,0.675),fender_paint,Vector3(PI/2,0,0),8)
	var flare_end := 1.83+1.35*sin(FLARE)
	box(self,Vector3(flare_end-1.78,0.62,0.05),Vector3((flare_end+1.78)*0.5*side,0.97,NOSE+1.35*cos(FLARE)),fender_paint)
	for i in range(6):
		var z0 := -2.55+i*1.05
		box(self,Vector3(0.05,0.64,1.03),Vector3(x,0.92,z0+0.52),paint)
		box(self,Vector3(0.055,0.64,0.02),Vector3(x,0.92,z0+1.04),dark)
		for bz in [0.15,0.5,0.85]:
			cylinder(self,0.022,0.03,Vector3(x+0.03*side,1.18,z0+bz),metal,Vector3(0,0,PI/2),6)
	box(self,Vector3(0.08,0.05,6.3),Vector3(x,1.25,0.6),paint)

func _turret(rubber: Material, glass: Material) -> void:
	var t := turret_root
	bustle_paint = paint_material(Color("24231d"),RING_Y,1.2,0.15)
	# Side profile (z, y) of the M1 cheeks and slab sides: the roof edge, the armour nose
	# jutting ahead of it, the deep undercut, the flat skirt line and the raked rear edge
	# where the bustle box begins.
	var cheek := [Vector2(-2.36,0.75),Vector2(-2.4,0.37),Vector2(-1.92,0.15),Vector2(-0.3,0.13),
		Vector2(0.3,0.17),Vector2(0.3,0.3),Vector2(-0.02,0.78)]
	extrude_x(t,cheek,0.55,1.7,turret_paint)
	extrude_x(t,cheek,-1.7,-0.55,turret_paint)
	# Worn, dust-polished roof edge along each slab side, which catches the light on the cover.
	var edge_paint := material(Color("625b4a"),0.7)
	edge_paint.set_meta("range_only",true)
	for side in [-1.0,1.0]:
		box(t,Vector3(0.05,0.04,2.21),Vector3(side*1.69,0.765,-1.12),edge_paint,Vector3(0.0136,0,0))
	# Centre section, recessed behind the cheeks so the mantlet sits in a slot.
	var centre := [Vector2(-1.55,0.76),Vector2(-1.55,0.2),Vector2(-0.3,0.13),Vector2(0.3,0.17),Vector2(0.3,0.78)]
	extrude_x(t,centre,-0.55,0.55,turret_paint)
	# Gun shield across the slot.
	box(t,Vector3(1.0,0.5,0.24),Vector3(0,0.53,-1.62),dark)
	box(t,Vector3(0.6,0.36,0.08),Vector3(0,0.59,-1.76),turret_paint)
	# Turret ring skirt in the shadowed gap between the turret floor and the deck.
	cylinder(t,1.15,0.34,Vector3(0,-0.02,-0.1),dark,Vector3.ZERO,24)
	# Bustle: the stowage box behind the slab sides, its side bins flush with the armour.
	box(t,Vector3(3.24,0.66,1.62),Vector3(0,0.53,0.72),bustle_paint)
	# The deep shadowed well under the bustle overhang, which reads as one dark band below the
	# turret side on the cover rather than showing sky through to the far side.
	box(t,Vector3(3.1,0.34,1.5),Vector3(0,0.03,0.72),dark)
	# The bustle's lower skirt flares out below the rear of the side bins in a sloped,
	# dust-lit plate; ahead of it the side stays in shadow.
	for side in [-1.0,1.0]:
		var inner: float = 1.62*side
		var outer: float = 1.74*side
		loft(t,[Vector3(inner,0.2,0.7),Vector3(inner,0.2,1.53),Vector3(outer,-0.05,1.53),Vector3(outer,-0.05,0.7)],[Vector3(inner,0.22,0.7),Vector3(inner,0.22,1.53),Vector3(outer,-0.03,1.53),Vector3(outer,-0.03,0.7)],turret_paint)
	box(t,Vector3(3.26,0.02,1.5),Vector3(0,0.7,0.75),dark)
	# Tactical marking on the right bin, as on the box cover: two discs and a triangle.
	var ink := material(Color("b8934a"),0.8)
	if cover_detail: ink.set_meta("cover_ink",true)
	for i in range(2):
		cylinder(t,0.06,0.012,Vector3(1.626,0.59,1.36-i*0.135),ink,Vector3(0,0,PI/2),14)
	_flat(t,[Vector3(1.627,0.54,1.15),Vector3(1.627,0.54,1.03),Vector3(1.627,0.645,1.09)],Vector3.RIGHT,ink)
	# Bustle rack: three rails down each side, sagging slightly toward the back as on the
	# cover, across the back, with posts at the rear.
	for y in [0.23,0.48,0.765]:
		for side in [-1.0,1.0]:
			box(t,Vector3(0.035,0.035,2.36),Vector3(side*1.78,y,0.93),metal,Vector3(0.035,0,0))
		box(t,Vector3(3.56,0.035,0.035),Vector3(0,y-0.04,2.1),metal)
	for side in [-1.0,1.0]:
		for z in [1.83,2.1]:
			box(t,Vector3(0.05,0.66,0.05),Vector3(side*1.78,0.46,z),metal)
	# Kit stowed in the rack: bedrolls and boxes.
	cylinder(t,0.17,1.3,Vector3(-0.7,0.4,1.95),material(Color("4f4a36")),Vector3(0,0,PI/2),10)
	box(t,Vector3(0.9,0.36,0.4),Vector3(0.75,0.4,1.95),material(Color("2f2e25")))
	# Gunner's primary sight "doghouse" on the right front roof.
	box(t,Vector3(0.5,0.22,0.68),Vector3(0.75,0.88,-0.94),turret_paint)
	box(t,Vector3(0.38,0.14,0.03),Vector3(0.75,0.87,-1.29),glass)
	# Commander's weapon station (right) with vision blocks, loader's hatch (left).
	cylinder(t,0.44,0.2,Vector3(0.75,0.87,0.45),turret_paint,Vector3.ZERO,18)
	# Raised weapon-station ring around the commander and his open hatch lid standing behind.
	cylinder(t,0.4,0.22,Vector3(0.75,1.08,0.45),dark,Vector3.ZERO,18)
	cylinder(t,0.36,0.06,Vector3(0.82,1.4,0.98),dark,Vector3(-1.25,0,0.25),18)
	# Bedroll and pack strapped against the lid.
	var pack := material(Color("1c1d19"),0.95)
	pack.set_meta("range_only",true)
	sphere(t,0.3,Vector3(1.0,1.15,0.8),Vector3(0.98,1.38,0.86),pack)
	for i in range(6):
		var a := TAU*i/6.0+0.3
		box(t,Vector3(0.13,0.09,0.05),Vector3(0.75+cos(a)*0.43,0.91,0.45+sin(a)*0.43),glass,Vector3(0,-a+PI/2,0))
	cylinder(t,0.4,0.08,Vector3(-0.7,0.81,0.1),turret_paint,Vector3.ZERO,16)
	box(t,Vector3(0.74,0.05,0.5),Vector3(-0.7,1.02,0.52),turret_paint,Vector3(1.0,0,0))
	if cover_detail and not has_meta("cover_export_source"):
		_dress_roof()
	if _cover_fittings != null:
		_far_portrait = Node3D.new()
		t.add_child(_far_portrait)
		_far_trim = Node3D.new()
		_far_trim.visible = false
		_far_portrait.add_child(_far_trim)
	_loader_weapon(_far_portrait if _far_portrait != null else t)
	# Antenna mount and crosswind sensor mast.
	cylinder(t,0.03,0.5,Vector3(1.0,1.02,1.42),metal,Vector3.ZERO,6)
	cylinder(t,0.025,0.5,Vector3(0,1.02,1.4),metal,Vector3.ZERO,6)
	box(t,Vector3(0.06,0.06,0.26),Vector3(0,1.27,1.4),metal)

# A pressed sheet swept across the tank. Every row of the section keeps its own normal,
# so the bend rolls smoothly while folds, ends and flat faces stay crisp. With a second
# material the far end is left open, and a flat lid closes it in shade at its shortest reach.
func _pressed_sheet(sections: Array, coat: Material, shut: Material = null) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_uv(Vector2.ZERO)
	var facing := []
	for ring in sections:
		var turns := []
		for j in range(1,ring.size()):
			var run: Vector3 = ring[j]-ring[j-1]
			turns.append(Vector3(0,-run.z,run.y).normalized())
		facing.append(turns)
	# Which way round the faces go depends only on the side of the tank. Where the end rolls under, a test on each face would turn some of them away.
	var order := [0,1,2,0,2,3] if sections.back()[0].x>sections[0][0].x else [0,2,1,0,3,2]
	for i in range(1,sections.size()):
		for j in range(1,sections[i].size()):
			var corner := func(row: int, side: int) -> Array:
				var turn: Vector3 = facing[row][j-1]
				var next: int = j-1+(1 if side==1 else -1)
				if next>=0 and next<facing[row].size() and turn.dot(facing[row][next])>0.8:
					turn = (turn+facing[row][next]).normalized()
				return [sections[row][j-1+side],turn]
			var quad := [corner.call(i-1,0),corner.call(i-1,1),corner.call(i,1),corner.call(i,0)]
			for k in order:
				st.set_normal(quad[k][1])
				st.add_vertex(quad[k][0])
	for end in ([0,sections.size()-1] if shut==null else [0]):
		var ring: Array = sections[end]
		var out := Vector3.RIGHT*signf(ring[0].x-sections[sections.size()-1-end][0].x)
		var centre := Vector3.ZERO
		for p in ring: centre += p/ring.size()
		for j in ring.size():
			var a: Vector3 = ring[j]
			var b: Vector3 = ring[(j+1)%ring.size()]
			st.set_normal(out)
			for p in ([centre,a,b] if (b-centre).cross(a-centre).dot(out)>0.0 else [centre,b,a]): st.add_vertex(p)
	st.index()
	_add(_cover_aprons,st.commit(),Transform3D(),coat,"pressed")
	if shut==null: return
	var rim: Array = sections.back()
	var reach: float = rim.back().x
	var middle := Vector3.ZERO
	for p in rim: middle += Vector3(reach,p.y,p.z)/rim.size()
	var lid := SurfaceTool.new()
	lid.begin(Mesh.PRIMITIVE_TRIANGLES)
	lid.set_uv(Vector2.ZERO)
	lid.set_normal(Vector3.RIGHT*signf(reach))
	for j in rim.size():
		var a: Vector3 = rim[j]
		var b: Vector3 = rim[(j+1)%rim.size()]
		_tri(lid,middle,Vector3(reach,a.y,a.z),Vector3(reach,b.y,b.z),Vector3.RIGHT*signf(reach))
	_add(_cover_aprons,lid.commit(),Transform3D(),shut,"pressed")

# The two guards sit at slightly different heights. Each is one sheet bent over the
# track, with a flat flap hinged below it. The box shows the near one's outer end: the crest
# runs on to a sharp corner cut back on a slant, the front edge rolls under over a small
# radius, and the hinge line hooks down before it gets there.
func _rolled_guard(side: float, coat: Material, seam: Material, worn: Material, cast: Material) -> void:
	var near := side>0.0
	var upper := []
	var lower := []
	var hinge := []
	for t: float in ([0.0,0.012,0.5,0.86,0.945,0.957,0.968,0.978,0.987,0.994,1.0] if near else [0.0,0.012,0.5,0.86,0.93,0.975,1.0]):
		var x := side*lerpf(1.132 if near else 1.112,1.787,t)
		var rolled := 0.0 if near else smoothstep(0.84,1.0,t)
		var inset := 0.004*(1.0-smoothstep(0.0,0.012,t if near else minf(t,1.0-t)))
		var turned := 0.0
		var hook := 0.0
		if near:
			turned = 0.021-sqrt(maxf(0.0,0.021*0.021-pow(maxf(0.0,0.021-0.655*(1.0-t)),2.0)))
			hook = 0.033*(1.0-sqrt(maxf(0.0,1.0-pow(maxf(0.0,(t-0.957)/0.043),2.0))))
		var crest := 1.358-0.022*rolled-0.013*t-inset-0.45*turned
		var base := NOSE+0.016*rolled
		var split := 1.146-(0.037 if near else 0.015)*t-hook
		var reach := func(y: float) -> float:
			return x+(0.078*pow(t,6.0)*clampf((y-1.258)/0.0775,0.0,1.0) if near else 0.0)
		var section := [Vector3(lerpf(x,reach.call(crest),0.75),crest-0.006,base+0.287),Vector3(reach.call(crest),crest,base+0.119)]
		for j in range(1,13):
			var angle := PI*j/24.0
			var y := lerpf(split+0.06,crest,pow(cos(angle),0.78) if j<12 else 0.0)
			section.append(Vector3(reach.call(y),y,base+0.119-(0.228-inset-turned)*pow(sin(angle),0.78)))
		section.append(Vector3(x,split+0.004,base-0.109+inset+turned))
		section.append(Vector3(x,split,base-0.103+inset+turned))
		section.append(Vector3(x,split,base+0.063))
		upper.append(section)
		var bottom := 1.003-(0.032 if near else 0.013)*t+inset
		var tuck := inset+0.7*turned
		lower.append([Vector3(x,split-0.009,base+0.08),Vector3(x,split-0.009,base-0.094+tuck),
			Vector3(x,split-0.014,base-0.1+tuck),Vector3(x,bottom+0.005,base-0.074+tuck),
			Vector3(x,bottom,base-0.067+tuck),Vector3(x,bottom,base+0.061)])
		hinge.append(Vector3(x,split-0.0045,base-0.091+0.7*turned))
	_pressed_sheet(upper,coat,seam if near else null)
	_pressed_sheet(lower,coat,seam if near else null)
	for j in range(1,hinge.size()): _limb(_cover_aprons,hinge[j-1],hinge[j],0.0085,seam)
	for j in 5:
		var t := 0.115+j*0.195
		if near: sphere(_cover_aprons,0.0105,Vector3(1,1,0.55),Vector3(1.125+0.662*t,1.1705-0.037*t,NOSE-0.105),worn)
		else: cylinder(_cover_aprons,0.009,0.013,Vector3(side*(1.125+0.662*t),1.197-0.033*t,NOSE-0.108),worn,Vector3(PI/2,0,0),10)
	if near: _shoulder(upper.back(),cast,seam)

# The facet under the crest's corner, from the slanted end of the sheet back to an upright
# edge behind the splayed plate, with the short dark slot at its foot.
func _shoulder(end: Array, cast: Material, seam: Material) -> void:
	var out := Vector3(0.939,-0.195,-0.283)
	var edge := []
	for i in 9:
		var t := i/8.0
		edge.append(Vector3(1.8621,1.3342,-3.7497).lerp(Vector3(1.8795,1.2911,-3.6626),t).lerp(
			Vector3(1.8795,1.2911,-3.6626).lerp(Vector3(1.8838,1.2441,-3.6155),t),t))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_uv(Vector2.ZERO)
	st.set_normal(out)
	for i in 8: _quad(st,end[i+1],edge[i],edge[i+1],end[i+2],out)
	_add(_cover_aprons,st.commit(),Transform3D(),cast,"pressed")
	var slot := SurfaceTool.new()
	slot.begin(Mesh.PRIMITIVE_TRIANGLES)
	slot.set_uv(Vector2.ZERO)
	slot.set_normal(out)
	_quad(slot,Vector3(1.835,1.2771,-3.8478),Vector3(1.8265,1.2788,-3.8773),
		Vector3(1.8259,1.2609,-3.8669),Vector3(1.8342,1.2588,-3.8381),out)
	_add(_cover_aprons,slot.commit(),Transform3D(),seam,"pressed")

func _rolled_aprons() -> void:
	_cover_aprons = Node3D.new()
	_cover_aprons.visible = false
	add_child(_cover_aprons)
	var skin := paint_material(Color("978c7c"),0.0,1.5,0.63)
	skin.set_shader_parameter("apron",true)
	skin.set_shader_parameter("rigid_local",true)
	var seam := material(Color("100e0c"),0.95)
	seam.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var worn := material(Color("625845"),0.68,0.14)
	var cast := paint_material(Color("5c4c3f"),0.0,1.38,0.49)
	cast.set_shader_parameter("rigid_local",true)
	cast.set_shader_parameter("outer_skirt",true)
	# Lip of the deck under the overhang. Carry the dark reflection
	# across the full width, including the shallow gap on the far side.
	var shadow := paint_material(Color("292320"),0.0,1.21,0.35)
	shadow.set_shader_parameter("rigid_local",true)
	shadow.set_shader_parameter("lower_plate",true)
	_starboard_corner(cast,seam,worn,shadow)
	# Fold the top of the raised skirt into a dark triangular casting.
	loft(_cover_aprons,[Vector3(1.129,1.221,-3.71),Vector3(1.80,1.221,-3.74),
		Vector3(2.206,1.221,-2.57),Vector3(1.489,1.221,-1.894),Vector3(1.126,1.221,-1.896)],
		[Vector3(1.167,1.37,-3.639),Vector3(1.775,1.30,-3.60),
		Vector3(2.207,1.27,-2.557),Vector3(1.49,1.429,-1.952),Vector3(1.166,1.43,-1.954)],shadow)
	extrude_x(_cover_aprons,[Vector2(-3.57,1.385),Vector2(-3.322,1.433),
		Vector2(-2.722,1.393),Vector2(-2.741,1.259),Vector2(-3.56,1.274)],1.594,1.80,shadow)
	loft(_cover_aprons,[Vector3(1.755,1.283,-2.52),Vector3(1.941,1.282,-2.50),
		Vector3(2.271,1.275,-2.48),Vector3(2.269,1.249,-2.106),Vector3(1.748,1.256,-2.104)],
		[Vector3(1.749,1.415,-2.50),Vector3(1.899,1.44,-2.48),
		Vector3(2.259,1.454,-2.46),Vector3(2.258,1.469,-2.116),Vector3(1.731,1.41,-2.104)],shadow)
	extrude_x(_cover_aprons,[Vector2(-3.73,1.343),Vector2(-3.07,1.395),
		Vector2(-2.01,1.412),Vector2(-0.69,1.388),Vector2(-0.75,1.234),
		Vector2(-3.51,1.227)],-1.425,1.425,shadow)
	_add(_cover_aprons,_chamfer_box(Vector3(0.142,0.083,0.208),0.012),
		Transform3D(Basis(),Vector3(0.057,1.394,-3.042)),shadow)
	# A single broad, shallow brow. The flat catchlight between the lamps
	# replaces the thin pipe-like contour, with a folded lip in shadow.
	var brow := [Vector2(NOSE+0.58,1.352),Vector2(NOSE+0.17,1.349),
		Vector2(NOSE-0.024,1.315),Vector2(NOSE-0.084,1.221),
		Vector2(NOSE-0.085,1.19),Vector2(NOSE+0.008,1.168),
		Vector2(NOSE+0.52,1.18)]
	extrude_x(_cover_aprons,brow,-0.708,0.708,skin)
	extrude_x(_cover_aprons,[Vector2(NOSE-0.05,1.19),Vector2(NOSE-0.05,1.165),
		Vector2(NOSE+0.09,1.14),Vector2(NOSE+0.11,1.18)],-0.71,0.71,seam)
	# The broad shadow under the brow is a folded plane, with a
	# narrow rim that turns under the belly before reaching the tracks.
	var earth := paint_material(Color("35312d"),0.0,1.24,0.54)
	earth.set_shader_parameter("rigid_local",true)
	earth.set_shader_parameter("lower_plate",true)
	# The lamps' halos hang in front of them. This steel is drawn after the glow, or it would wash out.
	var cover := material(Color("0c0b0b"),0.72,0.35)
	cover.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cover.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
	cover.render_priority = 1
	extrude_x(_cover_aprons,[Vector2(NOSE+0.015,1.164),Vector2(NOSE+0.253,0.68),
		Vector2(NOSE+0.364,0.572),Vector2(NOSE+0.63,0.482),
		Vector2(NOSE+0.76,0.548),Vector2(NOSE+0.24,1.198)],-1.075,1.075,earth)
	for side in [-1.0,1.0]:
		# Tuck the bright strip behind the dark lamp recess. A thin
		# curved return keeps the amber lens clear at oblique angles.
		var eye := Vector3(0.865*side+(0.07 if side>0.0 else 0.0),1.255,NOSE-0.031)
		var well := SurfaceTool.new()
		well.begin(Mesh.PRIMITIVE_TRIANGLES)
		well.set_smooth_group(-1)
		# Beyond the near one's small lamp the bright nose shows.
		var inner := -0.10 if side>0.0 else -0.24
		var rim := [Vector2(0.185,0.075),Vector2(inner,0.075),
			Vector2(inner,-0.087),Vector2(0.185,-0.087)]
		for edge in rim.size():
			var a: Vector2 = rim[edge]
			var b: Vector2 = rim[(edge+1)%rim.size()]
			var steps := 24 if edge%2==0 else 8
			for j in steps:
				var u := a.lerp(b,float(j)/steps)
				var v := a.lerp(b,float(j+1)/steps)
				var near := Vector3(u.x,u.y,0)
				var far := Vector3(v.x,v.y,0)
				_quad(well,near,far,far.normalized()*0.055,near.normalized()*0.055,Vector3.FORWARD)
		well.generate_normals()
		_add(_cover_aprons,well.commit(),Transform3D(Basis(),eye),seam,"well")
		# The cover over each lamp is a plain dark rim with four short tabs pointing in, like a reticle.
		var lamp := Transform3D(Basis(),Vector3(eye.x,eye.y,NOSE-0.016))
		_turned(_cover_aprons,[Vector2(0.0605,0),Vector2(0.0605,0.02),Vector2(0.0575,0.0245),
			Vector2(0.0495,0.0245),Vector2(0.0475,0.021),Vector2(0.0475,0.004)],lamp,cover)
		for j in 4:
			_add(_cover_aprons,_chamfer_box(Vector3(0.0095,0.0155,0.005),0.0015),
				lamp*Transform3D(Basis(Vector3.BACK,j*PI/2),Vector3.ZERO).translated_local(Vector3(0,0.0412,-0.0215)),cover)
		_lamp_bracket(Vector3(eye.x,eye.y,0),skin,seam,cast,shadow)
		_rolled_guard(side,skin,seam,worn,cast)
		if side>0.0: continue
		# Rolled outer return down to the far skirt. The near side has the box's own corner.
		var lip := -1.796
		extrude_x(_cover_aprons,[Vector2(NOSE+0.016,1.29),Vector2(NOSE+0.015,1.02),
			Vector2(NOSE+0.15,0.86),Vector2(NOSE+0.39,0.89),
			Vector2(NOSE+0.4,1.274),Vector2(NOSE+0.19,1.299)],lip-0.031,lip+0.031,skin)
		cylinder(_cover_aprons,0.025,0.27,Vector3(lip,1.155,NOSE+0.007),seam)
		for height in [1.06,1.24]:
			cylinder(_cover_aprons,0.033,0.056,Vector3(lip,height,NOSE+0.007),worn)

# A headlamp's bracket as the box paints it: a sloping hood over a dark gap, a thin bright rail under its edge and
# a small second lamp. The near one also has a post, a round stay, and a cap and a knob that stand on the hood.
# x and y run from the lamp's centre. Its glow hangs near z -3.93, so nothing right beside it may stand in that plane.
func _lamp_bracket(lamp: Vector3, skin: Material, seam: Material, cast: Material, shadow: Material) -> void:
	var near := lamp.x>0.0
	var bent := func(points: Array, z: float, radius: float, mat: Material) -> void:
		for j in range(1,points.size()):
			_limb(_cover_aprons,lamp+Vector3(points[j-1].x,points[j-1].y,z),lamp+Vector3(points[j].x,points[j].y,z),radius,mat)
	# A sheet from its corners, the front edge first. That edge is cut back underneath.
	var sheet := func(corners: Array, thick: float, mat: Material) -> void:
		var under := corners.map(func(p): return lamp+p-Vector3(0,thick,0))
		for j in 2: under[j].z += thick*1.6
		loft(_cover_aprons,under,corners.map(func(p): return lamp+p),mat)
	# A plate that faces the camera, cut to an outline.
	var cut := func(points: Array, z: float, thick: float, mat: Material) -> void:
		var outline := PackedVector2Array(points)
		var turn := Vector3.FORWARD if Geometry2D.is_polygon_clockwise(outline) else Vector3.BACK
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(-1)
		st.set_uv(Vector2.ZERO)
		for i in outline.size():
			var a := lamp+Vector3(outline[i].x,outline[i].y,z)
			var b := lamp+Vector3(outline[(i+1)%outline.size()].x,outline[(i+1)%outline.size()].y,z)
			_quad(st,a,b,b+Vector3.BACK*thick,a+Vector3.BACK*thick,(b-a).cross(turn))
		var corners := Geometry2D.triangulate_polygon(outline)
		for i in range(0,corners.size(),3):
			var p := [0,1,2].map(func(k): return lamp+Vector3(outline[corners[i+k]].x,outline[corners[i+k]].y,z))
			_tri(st,p[0],p[1],p[2],Vector3.FORWARD)
		st.generate_normals()
		_add(_cover_aprons,st.commit(),Transform3D(),mat,"facet")
	var hood := [Vector2(0.192,0.082),Vector2(-0.242,0.082),Vector2(-0.284,0.121),Vector2(0.166,0.119)] if near else [
		Vector2(0.146,0.081),Vector2(-0.236,0.082),Vector2(-0.214,0.112),Vector2(-0.150,0.122),Vector2(0.118,0.095)]
	sheet.call(hood.map(func(p): return Vector3(p.x,p.y,-3.966+(p.y-0.082)*1.6)),0.007,cast)
	_add(_cover_aprons,_chamfer_box(Vector3(hood[0].x-hood[1].x-0.02,0.012,0.004),0.001),
		Transform3D(Basis(),lamp+Vector3((hood[0].x+hood[1].x)*0.5,0.0755,-3.905)),seam)
	# The second lamp is a dark drum with a narrow lip.
	var drum := lamp+Vector3(-0.121,-0.001,-3.88)
	cylinder(_cover_aprons,0.0365,0.044,drum,shadow,Vector3(PI/2,0,0),24)
	cylinder(_cover_aprons,0.0315,0.002,drum+Vector3.FORWARD*0.0225,cast,Vector3(PI/2,0,0),24)
	cylinder(_cover_aprons,0.0285,0.002,drum+Vector3.FORWARD*0.0235,seam,Vector3(PI/2,0,0),24)
	if not near:
		bent.call([Vector2(0.130,0.0595),Vector2(0.113,0.0665),Vector2(-0.192,0.0665),Vector2(-0.207,0.060),Vector2(-0.214,0.046)],-3.966,0.0045,skin)
		bent.call([Vector2(0.080,-0.084),Vector2(-0.228,-0.084)],-3.966,0.0034,skin)
		sphere(_cover_aprons,0.0045,Vector3.ONE,lamp+Vector3(-0.112,-0.046,-3.902),skin)
		# A waisted post on one side, a curved cheek on the other.
		cut.call([Vector2(0.148,0.054),Vector2(0.140,0.060),Vector2(0.120,0.060),Vector2(0.112,0.052),Vector2(0.109,0.0),Vector2(0.107,-0.028),
			Vector2(0.086,-0.066),Vector2(0.120,-0.058),Vector2(0.166,-0.036),Vector2(0.150,-0.026),Vector2(0.146,0.0),Vector2(0.147,0.030)],-3.984,0.018,cast)
		bent.call([Vector2(0.113,0.044),Vector2(0.1105,0.0),Vector2(0.1085,-0.026)],-3.982,0.0036,cast)
		sphere(_cover_aprons,0.0050,Vector3(1,1,0.6),lamp+Vector3(0.130,0.044,-3.985),cast)
		var curve := [Vector2(-0.186,0.046),Vector2(-0.205,0.041),Vector2(-0.217,0.018),Vector2(-0.225,-0.015),Vector2(-0.229,-0.079)]
		cut.call([Vector2(-0.160,0.034)]+curve+[Vector2(-0.158,-0.073)],-3.968,0.016,shadow)
		bent.call(curve,-3.966,0.0030,cast)
		_add(_cover_aprons,_chamfer_box(Vector3(0.030,0.011,0.012),0.003),Transform3D(Basis(Vector3.BACK,0.2),lamp+Vector3(-0.183,0.026,-3.972)),cast)
		return
	# The near rail turns down into the post.
	bent.call([Vector2(0.094,0.0675),Vector2(-0.186,0.0675),Vector2(-0.201,0.062),Vector2(-0.207,0.049)],-3.966,0.0058,skin)
	bent.call([Vector2(0.146,0.050),Vector2(0.132,0.060),Vector2(0.115,0.066),Vector2(0.094,0.0675)],-3.962,0.0046,cast)
	bent.call([Vector2(0.146,-0.0785),Vector2(-0.19,-0.069)],-3.974,0.0034,skin)
	cut.call([Vector2(-0.1905,0.046),Vector2(-0.2205,0.046),Vector2(-0.2235,-0.062),Vector2(-0.230,-0.069),Vector2(-0.184,-0.069),
		Vector2(-0.1935,-0.062)],-3.976,0.014,cast)
	sphere(_cover_aprons,0.0045,Vector3.ONE,lamp+Vector3(-0.168,0.042,-3.972),skin)
	# The nose runs on behind the small lamp, under a dark gap.
	cut.call([Vector2(-0.235,0.036),Vector2(-0.130,0.036),Vector2(-0.122,0.0),Vector2(-0.126,-0.030),Vector2(-0.092,-0.053),
		Vector2(-0.087,-0.067),Vector2(-0.235,-0.067)],-3.894,0.012,skin)
	_add(_cover_aprons,_chamfer_box(Vector3(0.105,0.044,0.004),0.001),Transform3D(Basis(),lamp+Vector3(-0.146,0.056,-3.896)),seam)
	# The outer stay is a short upright drum with a worn top.
	var stay := lamp+Vector3(0.110,0,-3.96)
	cylinder(_cover_aprons,0.034,0.088,stay+Vector3(0,-0.033,0),shadow,Vector3.ZERO,24)
	cylinder(_cover_aprons,0.034,0.014,stay+Vector3(0,0.018,0),cast,Vector3.ZERO,24,0.029)
	cylinder(_cover_aprons,0.029,0.007,stay+Vector3(0,0.0285,0),cast,Vector3.ZERO,24,0.019)
	sphere(_cover_aprons,0.0065,Vector3(1,1,0.7),lamp+Vector3(0.092,0.046,-3.966),cast)
	# On the hood: a dark block under a bent cap with its side stay, two gussets, and a round knob that catches the sky.
	var iron := material(Color("0b0a0a"),0.75,0.1)
	var glint := material(Color("dcd8d0"),0.6)
	_add(_cover_aprons,_chamfer_box(Vector3(0.193,0.095,0.16),0.008),Transform3D(Basis(),lamp+Vector3(-0.0235,0.146,-3.75)),iron)
	sheet.call([Vector3(0.078,0.2075,-3.860),Vector3(-0.063,0.181,-3.860),Vector3(-0.070,0.216,-3.810),Vector3(0.034,0.231,-3.810)],0.006,skin)
	sheet.call([Vector3(0.095,0.2105,-3.852),Vector3(0.066,0.2065,-3.861),Vector3(0.045,0.2125,-3.840),Vector3(0.090,0.2145,-3.840)],0.004,skin)
	bent.call([Vector2(0.095,0.2105),Vector2(0.072,0.2055),Vector2(-0.063,0.1795)],-3.862,0.0026,skin)
	bent.call([Vector2(-0.066,0.2135),Vector2(-0.127,0.193)],-3.80,0.0036,skin)
	bent.call([Vector2(-0.127,0.193),Vector2(-0.199,0.138)],-3.80,0.0024,skin)
	cut.call([Vector2(-0.115,0.195),Vector2(-0.199,0.134),Vector2(-0.115,0.110)],-3.79,0.09,shadow)
	bent.call([Vector2(0.077,0.141),Vector2(0.101,0.122)],-3.842,0.0020,cast)
	bent.call([Vector2(-0.082,0.130),Vector2(-0.112,0.108)],-3.842,0.0020,cast)
	bent.call([Vector2(0.158,0.1195),Vector2(0.126,0.1225)],-3.915,0.0042,skin)
	var knob := [Vector2(0.0400,0.046),Vector2(0.0405,0.096),Vector2(0.0385,0.112),Vector2(0.0335,0.125),Vector2(0.0250,0.134),Vector2(0.0120,0.139)]
	for j in range(1,knob.size()):
		cylinder(_cover_aprons,knob[j-1].x,knob[j].y-knob[j-1].y,lamp+Vector3(-0.279,(knob[j].y+knob[j-1].y)*0.5,-3.935),iron,Vector3.ZERO,24,knob[j].x)
	sphere(_cover_aprons,0.0105,Vector3(1.15,0.62,0.5),lamp+Vector3(-0.292,0.1275,-3.9615),glint)

# The front right corner as the box paints it: a broad splayed plate with a worn upper edge, a
# second plate behind it past a dark six-sided drum, and between the plate and the mudguard a
# small clevis, a block and a strip of deep shade.
func _starboard_corner(cast: Material, seam: Material, worn: Material, dark_steel: Material) -> void:
	var hull := _cover_aprons
	var plate := Node3D.new()
	plate.transform = Transform3D(Basis(Vector3.UP,FLARE+0.119),Vector3(1.823,1.308,NOSE+0.036))
	hull.add_child(plate)
	_bevel_plate(plate,[Vector2(0.148,-0.088),Vector2(0.334,-0.009),Vector2(0.517,-0.054),
		Vector2(0.722,-0.122),Vector2(1.103,-0.238),Vector2(1.32,-0.3),Vector2(1.32,-0.62),
		Vector2(0.148,-0.645)],-0.012,0.043,cast,0.01)
	# Worn angle down the inner front edge with a stud at its foot, and the latch at the peak.
	_add(plate,_chamfer_box(Vector3(0.02,0.5,0.016),0.003),Transform3D(Basis(),Vector3(-0.013,-0.362,0.14)),cast)
	sphere(plate,0.0125,Vector3(1,1,0.9),Vector3(0.004,-0.625,0.134),cast)
	_limb(hull,plate.transform*Vector3(-0.004,-0.016,0.334),plate.transform*Vector3(-0.056,0.011,0.33),0.0065,worn)
	# One bolt hole through the upper edge and one in the face.
	cylinder(plate,0.0085,0.0024,Vector3(0.0204,-0.0599,0.214),seam,Vector3(-0.402,0,0),14)
	cylinder(plate,0.0085,0.0016,Vector3(0.0428,-0.076,0.484),seam,Vector3(0,0,PI/2),14)
	# The second plate folds inboard along its top, over a dark hollow.
	_bevel_plate(plate,[Vector2(1.043,-0.002),Vector2(1.136,0.081),Vector2(1.245,0.004),
		Vector2(1.3,-0.26),Vector2(1.197,-0.241),Vector2(1.041,-0.111)],-0.022,0.0,cast,0.005)
	_bevel_plate(plate,[Vector2(1.041,-0.012),Vector2(1.041,0.0),Vector2(1.134,0.083),
		Vector2(1.15,0.07),Vector2(1.056,-0.014)],-0.245,-0.018,cast,0.004)
	_bevel_plate(plate,[Vector2(1.075,-0.27),Vector2(1.075,0.012),Vector2(1.3,0.012),
		Vector2(1.3,-0.27)],-0.36,-0.024,seam,0.004)
	# Outlines seen from the front: the drum, the sliver of plate beyond it, and the small lug beside the shoulder.
	var front := Node3D.new()
	front.transform.basis = Basis(Vector3.UP,PI/2)
	hull.add_child(front)
	_bevel_plate(front,[Vector2(2.0373,1.37),Vector2(2.0067,1.4059),Vector2(1.9334,1.3948),Vector2(1.898,1.3462),
		Vector2(1.9358,1.3041),Vector2(2.0022,1.2998)],3.17,3.31,dark_steel,0.009)
	_bevel_plate(front,[Vector2(2.054,1.387),Vector2(1.966,1.3874),Vector2(1.8608,1.376),Vector2(1.8368,1.3529),
		Vector2(1.8145,1.3212),Vector2(1.882,1.3332),Vector2(1.9297,1.3604),Vector2(2.03,1.3658)],2.55,2.72,cast,0.004)
	_bevel_plate(front,[Vector2(1.9341,1.2883),Vector2(1.9017,1.2986),Vector2(1.876,1.3011),
		Vector2(1.8759,1.2748),Vector2(1.8879,1.25),Vector2(1.8962,1.2542)],3.594,3.606,cast,0.002)
	cylinder(hull,0.008,0.003,Vector3(1.899,1.277,-3.6065),seam,Vector3(PI/2,0,0),12)
	_limb(hull,Vector3(1.8889,1.3339,-3.33),Vector3(1.8504,1.3337,-3.33),0.0045,worn)
	_limb(hull,Vector3(1.8637,1.3512,-3.33),Vector3(1.8652,1.3338,-3.33),0.0045,worn)
	_limb(hull,Vector3(1.9855,1.3858,-3.314),Vector3(1.962,1.3851,-3.314),0.003,worn)
	_limb(hull,Vector3(1.9626,1.3781,-3.314),Vector3(1.9409,1.3871,-3.314),0.003,worn)
	for at in [Vector3(2.0141,1.2909,-3.3),Vector3(1.9911,1.3026,-3.312)]: sphere(hull,0.006,Vector3.ONE,at,worn)
	# The clevis on its shelf, the block below it and the dark gap behind.
	for part in [[Vector3(0.062,0.01,0.024),Vector3(1.849,1.244,-3.8)],
		[Vector3(0.013,0.036,0.014),Vector3(1.845,1.222,-3.795)],
		[Vector3(0.076,0.008,0.06),Vector3(1.846,1.2025,-3.785)]]:
		_add(hull,_chamfer_box(part[0],0.002),Transform3D(Basis(),part[1]),worn)
	sphere(hull,0.0095,Vector3(1,1,0.8),Vector3(1.858,1.217,-3.803),worn)
	_add(hull,_chamfer_box(Vector3(0.056,0.076,0.05),0.006),Transform3D(Basis(),Vector3(1.8335,1.153,-3.785)),cast)
	_add(hull,_chamfer_box(Vector3(0.115,0.66,0.012),0.002),Transform3D(Basis(),Vector3(1.833,0.925,-3.62)),seam)

# Separate cover-only batches keep the original Blender topology and AO bindings intact.
func _canvas_stow() -> Transform3D:
	var turn := Basis(Vector3.UP,PI/2)
	return Transform3D(turn,Vector3(0.68,0.68,1.82)-turn*Vector3(1.65,0.87,0.835))

# The two circles and triangle belong on one uninterrupted dark field.
# The middle rail bends outward and then back to the sloping front stay.
func _cover_side(f: Node3D, enamel: Material, recess: Material) -> void:
	var band := paint_material(Color("14100f"),0.0,0.78,0.24)
	band.set_shader_parameter("rigid_local",true)
	band.set_shader_parameter("rail_steel",true)
	var edge := material(Color("2a2622"),0.7,0.2)
	extrude_x(f,[Vector2(-0.58,0.817),Vector2(-0.24,0.207),
		Vector2(1.724,0.189),Vector2(1.754,0.791),Vector2(0.32,0.841)],1.493,1.813,enamel)
	extrude_x(f,[Vector2(1.754,0.789),Vector2(1.724,0.191),
		Vector2(3.521,0.237),Vector2(3.522,0.68),Vector2(2.792,0.739)],1.505,1.814,enamel)
	# Two bends along the return: a shallow tip at the front and a
	# deeper belly below the marked bin. Seat each tab on its own facet.
	var rim := [Vector3(1.938,0.177,-2.062),Vector3(1.93,0.102,-1.513),
		Vector3(1.922,0.044,-0.22),Vector3(1.934,0.008,0.72),
		Vector3(1.929,0.067,1.75),Vector3(1.912,0.115,3.538)]
	var root := [Vector3(1.886,0.242,-1.979),Vector3(1.82,0.236,-1.419),
		Vector3(1.773,0.226,-0.195),Vector3(1.789,0.205,0.72),
		Vector3(1.793,0.213,1.75),Vector3(1.793,0.258,3.54)]
	for j in range(1,rim.size()):
		var a: Vector3 = rim[j-1]
		var b: Vector3 = rim[j]
		var c: Vector3 = root[j-1]
		var d: Vector3 = root[j]
		loft(f,[Vector3(1.59,a.y,a.z),a,b,Vector3(1.59,b.y,b.z)],
			[Vector3(1.59,c.y,c.z),c,d,Vector3(1.59,d.y,d.z)],enamel)
		_limb(f,a,b,0.009,recess)
		for u in [0.24,0.76]:
			if j==1 or (j==2 and u<0.5): continue
			var seat := a.lerp(b,u).lerp(c.lerp(d,u),0.16)
			var tip := seat+Vector3(0.023,-0.004,0)
			box(f,Vector3(0.048,0.024,0.057),seat,band,Vector3(0,0,-0.65))
			_limb(f,tip,seat+Vector3(-0.011,0.037,0),0.008,recess)
			cylinder(f,0.012,0.02,tip,edge,Vector3(0,0,PI/2),8)
	# A folded clasp and a second hinge catch the last reflected light
	# on the lower lip, between the swept cheek and the long bottom rail.
	_limb(f,Vector3(1.936,0.156,-1.17),Vector3(1.951,0.151,-1.407),0.014,band)
	_limb(f,Vector3(1.962,0.139,-1.161),Vector3(1.944,0.218,-1.104),0.013,band)
	_add(f,_chamfer_box(Vector3(0.049,0.048,0.092),0.008),
		Transform3D(Basis(Vector3.RIGHT,0.164),Vector3(1.963,0.15,-1.433)),recess)
	cylinder(f,0.017,0.018,Vector3(1.98,0.163,-1.349),edge,Vector3(0,0,PI/2),8)
	# The dark recessed sill ties both boxes into one silhouette.
	# Keep the sill behind the bevel along its entire length.
	extrude_x(f,[Vector2(-1.864,0.206),Vector2(-1.371,-0.018),
		Vector2(1.25,-0.015),Vector2(3.094,0.143),Vector2(3.06,0.246)],1.49,1.764,recess)
	var shoe := material(Color("110d0c"),0.99)
	shoe.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	extrude_x(f,[Vector2(-1.944,0.164),Vector2(-1.789,-0.031),
		Vector2(0.422,-0.084),Vector2(1.145,-0.016),Vector2(-0.548,0.059)],1.655,1.806,shoe)
	for z in [0.331,1.734,2.524]:
		var h:float = 0.864-0.049*z
		box(f,Vector3(0.026,h-0.16,0.045),Vector3(1.822,(h+0.16)*0.5,z),recess)
		for y in [0.205,h-0.048]:
			cylinder(f,0.011,0.008,Vector3(1.838,y,z),band,Vector3(0,0,PI/2),8)
	box(f,Vector3(0.013,0.59,0.014),Vector3(1.818,0.479,1.287),recess)
	_limb(f,Vector3(1.827,0.803,1.751),Vector3(1.827,0.847,0.31),0.016,band)
	_limb(f,Vector3(1.827,0.847,0.31),Vector3(1.827,0.824,-0.636),0.016,band)
	_limb(f,Vector3(1.836,0.174,0.032),Vector3(1.836,0.767,-0.462),0.019,recess)
	# Hinge plate and short strap beneath the upper corner.
	extrude_x(f,[Vector2(-0.437,0.815),Vector2(-0.401,0.717),
		Vector2(-0.23,0.684),Vector2(-0.154,0.788),Vector2(-0.238,0.814)],1.805,1.857,band)
	box(f,Vector3(0.043,0.083,0.068),Vector3(1.848,0.453,-0.18),band,Vector3(0.71,0,0))
	for line in [[0.238,0.232,0.279,-0.943],[0.426,0.508,0.537,-1.458],[0.661,0.814,0.793,-0.772]]:
		var a := Vector3(1.85,line[0],3.461)
		var b := Vector3(1.903,line[1],0.092)
		var c := Vector3(1.862,line[2],line[3])
		_limb(f,a,b,0.01,band)
		_limb(f,b,c,0.01,band)
		_limb(f,b,b.lerp(a,0.029),0.0115,band)
		_limb(f,c,c-Vector3.RIGHT*0.184,0.011,band)
		_limb(f,a,a-Vector3.RIGHT*0.11,0.012,band)
	# Folded catches break the straight silhouette at both corners.
	for z in [-0.405,2.568]:
		var catch_y := 0.185 if z<0.0 else 0.694
		var at := Vector3(1.815,catch_y,z)
		box(f,Vector3(0.065,0.036,0.101),at,band)
		_limb(f,at+Vector3(0.038,-0.03,0.05),at+Vector3(0.048,0.05,0.05),0.011,recess)
	_limb(f,Vector3(1.856,0.226,2.554),Vector3(1.856,0.753,2.554),0.023,recess)
	_limb(f,Vector3(1.78,0.786,2.454),Vector3(1.78,0.786,2.717),0.024,band)
	_limb(f,Vector3(1.855,0.212,2.092),Vector3(1.855,0.719,2.092),0.01,band)
	_limb(f,Vector3(1.855,0.719,2.092),Vector3(1.8,0.73,2.092),0.01,band)

func _roof_stowage(f: Node3D, recess: Material, oxide: Material) -> void:
	# Low folded plinth below the gasket, tucked against the rim.
	extrude_x(f,[Vector2(-1.102,0.836),Vector2(-1.108,0.725),
		Vector2(-0.427,0.717),Vector2(-0.447,0.848)],0.687,1.184,recess)
	# A dark rebate and folded perimeter close the front of the plinth.
	var inset := Transform3D(Basis(Vector3.UP,0.166),Vector3(0.694,0.905,-1.117))
	_add(f,_chamfer_box(Vector3(0.206,0.217,0.132),0.012),inset,recess)
	_add(f,_chamfer_box(Vector3(0.19,0.195,0.023),0.009),inset.translated_local(Vector3(0,0,-0.068)),oxide)
	_add(f,_chamfer_box(Vector3(0.173,0.169,0.022),0.007),inset.translated_local(Vector3(0,0,-0.077)),recess)

# A turned metal part along -z, from an outline of (radius, distance) pairs that runs along
# the outer wall, over the lip and back down the bore. Shallow bends shade smoothly.
func _turned(frame: Node3D, outline: Array, at: Transform3D, mat: Material, segments := 32) -> void:
	var facing := []
	for i in range(1,outline.size()):
		var run: Vector2 = outline[i]-outline[i-1]
		facing.append(Vector2(run.y,-run.x).normalized())
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_uv(Vector2.ZERO)
	for i in facing.size():
		var ends := [facing[i],facing[i]]
		if i>0 and facing[i].dot(facing[i-1])>0.8: ends[0] = (facing[i]+facing[i-1]).normalized()
		if i+1<facing.size() and facing[i].dot(facing[i+1])>0.8: ends[1] = (facing[i]+facing[i+1]).normalized()
		for j in segments:
			for corner in [[0,0],[0,1],[1,0],[0,1],[1,1],[1,0]]:
				var ring: Vector2 = outline[i+corner[0]]
				var slope: Vector2 = ends[corner[0]]
				var spoke := Vector2.from_angle(TAU*((j+corner[1])%segments)/segments)
				st.set_normal(Vector3(spoke.x*slope.x,spoke.y*slope.x,-slope.y))
				st.add_vertex(Vector3(spoke.x*ring.x,spoke.y*ring.x,-ring.y))
	st.index()
	_add(frame,st.commit(),at,mat)

func _dress_roof() -> void:
	_rolled_aprons()
	_cover_fittings = Node3D.new()
	_cover_fittings.name = "CoverFittings"
	_cover_fittings.visible = false
	turret_root.add_child(_cover_fittings)
	var f := _cover_fittings
	var band := material(Color("464945"),0.48,0.43)
	band.set_meta("blued",true)
	var recess := material(Color("131211"),0.91)
	recess.metallic_specular = 0.09
	var pewter := material(Color("5a5855"),0.5,0.4)
	var enamel := paint_material(Color("352c24"),0.0,1.0,0.12)
	enamel.set_shader_parameter("rigid_local",true)
	enamel.set_shader_parameter("trim",true)
	enamel.set_shader_parameter("smoked_enamel",true)
	# Narrow bevels under the top shelf catch the light; the longer
	# face turns down into the shadow just above the deck.
	var oxide := material(Color("302f2d"),0.792,0.16)
	# The broad return stays behind the diagonal cuts on both sides.
	# Its two tapering wings catch just the reflected light from below.
	for side in [-1.0,1.0]:
		var a: float = 0.285*side
		var b: float = 1.51 if side>0.0 else -1.242
		# The far return must sit inside the bevel all the way to the
		# outer tip, otherwise it obscures the last part of the fold.
		var inner := Vector3(a,0.41,-2.22) if side>0 else Vector3(a,0.351,-2.161)
		var outer := Vector3(b,0.145,-1.48) if side>0 else Vector3(b,0.072,-1.333)
		loft(f,[Vector3(a,0.014,inner.z+0.055),Vector3(b,0.014,outer.z+0.11),
			Vector3(b,0.014,-1.08),Vector3(a,0.014,-1.48)],
			[inner,outer,Vector3(b,outer.y,-1.07),Vector3(a,inner.y,-1.52)],enamel)
	# The sliver of deck above the long cheek catches a broken line of
	# sky. Tuck the lower corners inside the slope so the lip stays seated.
	loft(f,[Vector3(0.588,0.667,-2.161),Vector3(1.68,0.68,-1.958),
		Vector3(1.57,0.676,-1.724),Vector3(0.551,0.675,-1.785)],
		[Vector3(0.595,0.718,-2.198),Vector3(1.676,0.724,-1.996),
		Vector3(1.563,0.746,-1.709),Vector3(0.577,0.747,-1.828)],enamel)
	# Recess the broad face between two narrow returns. Keep a strip
	# of reflected light above the dark gap at the foot of the prow.
	var prow_foot := [Vector3(-0.346,0.025,-2.123),Vector3(-0.302,0.025,-2.188),
		Vector3(0.45,0.025,-2.188),Vector3(0.505,0.025,-2.125),
		Vector3(0.505,0.025,-1.57),Vector3(-0.346,0.025,-1.57)]
	var ledge := []
	var neck := []
	for v: Vector3 in prow_foot:
		ledge.append(Vector3(v.x,0.053,v.z-0.023))
		neck.append(Vector3(v.x,0.555,v.z-0.018))
	loft(f,prow_foot,ledge,enamel)
	loft(f,ledge,neck,enamel)
	# The brow turns away on both sides. Pull the near corner back
	# under the cheek, leaving a broad, sloping top plane in the light.
	var brow := [Vector3(-0.32,0.535,-2.217),Vector3(-0.27,0.535,-2.266),
		Vector3(0.39,0.535,-2.266),Vector3(0.475,0.535,-2.205),
		Vector3(0.401,0.535,-1.74),Vector3(-0.32,0.535,-1.74)]
	var crown := [Vector3(-0.302,0.671,-2.192),Vector3(-0.26,0.671,-2.244),
		Vector3(0.365,0.685,-2.244),Vector3(0.466,0.692,-2.178),
		Vector3(0.401,0.685,-1.74),Vector3(-0.302,0.671,-1.74)]
	loft(f,brow,crown,enamel)
	var cap := []
	for v: Vector3 in crown:
		cap.append(Vector3(v.x,v.y+0.006+0.334*(v.z+2.244),v.z+0.009))
	loft(f,crown,cap,enamel)
	# Two folded shoulders break the skyline of the shelf, with a dark
	# step underneath. Keep the worn upper edge thin at title scale.
	for side in [-1.0,1.0]:
		var x: float = 0.385 if side>0.0 else -0.218
		extrude_x(f,[Vector2(-1.755,0.803),Vector2(-1.86,0.877),
			Vector2(-2.04,0.842),Vector2(-2.206,0.697),Vector2(-1.76,0.749)],x-0.086,x+0.086,enamel)
	# Separate the dark undercut from the taller centre step.
	loft(f,[Vector3(-0.296,0.46,-2.22),Vector3(0.148,0.46,-2.22),
		Vector3(0.173,0.46,-2.145),Vector3(-0.296,0.46,-2.145)],
		[Vector3(-0.273,0.536,-2.265),Vector3(0.193,0.536,-2.265),
		Vector3(0.207,0.536,-2.145),Vector3(-0.273,0.536,-2.145)],enamel)
	extrude_x(f,[Vector2(-2.265,0.536),Vector2(-2.226,0.514),
		Vector2(-2.111,0.514),Vector2(-2.111,0.536)],0.192,0.39,enamel)
	for x in [-0.239,0.349]:
		for y in [0.559,0.608,0.654]:
			cylinder(f,0.007,0.007,Vector3(x,y,-2.268+0.153*(y-0.535)),oxide,Vector3(PI/2,0,0),8)
	# The coaxial machine gun, on the side the box art and the M1A1 carry it: a steel tube
	# through a welded boss, parallel to the main gun and open at the muzzle.
	var gunmetal := _plain_steel(Color("111112"),0.9)
	var soot := material(Color("040404"),0.98)
	soot.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var coax := Transform3D(Basis(Vector3.RIGHT,0.29),Vector3(0.236,0.757,-2.06))
	_turned(f,[Vector2(0.057,-0.17),Vector2(0.057,0.042),Vector2(0.052,0.049),Vector2(0.043,0.049),
		Vector2(0.043,0.076),Vector2(0.040,0.081),Vector2(0.031,0.081),Vector2(0.031,0.408),
		Vector2(0.035,0.413),Vector2(0.035,0.456),Vector2(0.032,0.461),Vector2(0.024,0.461),
		Vector2(0.0215,0.457)],coax,gunmetal,40)
	_turned(f,[Vector2(0.0215,0.457),Vector2(0.0215,0.25),Vector2(0.0,0.25)],coax,soot,40)
	# A rolled dark collar meets the prow above the shadowed step.
	var collar := material(Color("131211"),0.91,0.086)
	collar.metallic_specular = 0.13
	var angle := Vector3(PI/2+0.294,0,0)
	var collar_centre := Vector3(-0.012,0.687,-2.302)
	cylinder(f,0.163,0.124,collar_centre,collar,angle,48,0.172)
	cylinder(f,0.151,0.081,collar_centre+Vector3(0,0.027,-0.085),collar,angle,48,0.128)
	# Shadowed stepped return under the broad overhang, clear of the deck.
	loft(f,[Vector3(-0.54,-0.056,-1.768),Vector3(0.54,-0.056,-1.86),
		Vector3(1.49,-0.056,-1.24),Vector3(1.47,-0.056,0.51),
		Vector3(-1.47,-0.056,0.51),Vector3(-1.192,-0.056,-1.061)],
		[Vector3(-0.54,0.12,-1.771),Vector3(0.54,0.165,-1.94),
		Vector3(1.69,0.165,-1.40),Vector3(1.59,0.165,0.51),
		Vector3(-1.59,0.165,0.51),Vector3(-1.313,0.017,-1.076)],enamel)
	_cover_side(f,enamel,recess)
	# A folded plinth with a dark rebate bridges the gap between the two hatches at the low cover angle.
	_roof_stowage(f,recess,oxide)
	# A padded return behind the sleeve, clear of the moving elbow.
	# Carry the upholstery down to the sill so the sky cannot flash
	# through the bottom of the seat on the upstroke.
	var back := Transform3D(Basis(Vector3.RIGHT,0.101),Vector3(0.377,1.126,0.631))
	_add(f,_chamfer_box(Vector3(0.327,0.43,0.158),0.036),back,recess)
	_limb(f,back*Vector3(-0.138,0.108,-0.077),back*Vector3(0.134,0.099,-0.077),0.006,oxide)
	# The weapon station's vision blocks: dark glass set into its armoured ring.
	var pane := _glow(Color("1d1614"),0.1)
	pane.set_meta("cover_pane",false)
	for x in [0.969,1.117,1.269]:
		var block := Transform3D(Basis(Vector3.UP,-0.261),Vector3(x,0.931,-0.319+0.33*(x-1.18)))
		_add(f,_chamfer_box(Vector3(0.146,0.219,0.153),0.012),block,_box_steel())
		_add(f,_box_mesh(Vector3(0.112,0.084,0.014)),block.translated_local(Vector3(0,0.04,-0.073)),pane)
	for x in [0.68,0.893,1.154]:
		box(f,Vector3(0.027,0.216,0.047),Vector3(x,0.944,-0.151),recess,Vector3(0,0,-0.105))
	# The opposite flank keeps the original rails, cut short behind the turret.
	var far_side := -1.0
	# Fill the open rear silhouette with a chamfered dark end panel
	# behind the rack. Leave a fine line of firelight between posts.
	var bin_x: float = far_side*1.646
	extrude_x(f,[Vector2(1.47,0.74),Vector2(1.47,0.18),Vector2(1.89,0.19),
		Vector2(2.04,0.27),Vector2(2.04,0.62),Vector2(1.91,0.729)],
		bin_x-0.05,bin_x+0.05,recess)
	extrude_x(f,[Vector2(-0.42,0.21),Vector2(-0.16,0.026),
		Vector2(1.52,-0.044),Vector2(1.52,0.21)],far_side*1.64-0.058,far_side*1.64+0.058,oxide)
	var ties := Node3D.new()
	f.add_child(ties)
	ties.transform = _canvas_stow()
	# Pressed buckles follow the two cinches on the waxed roll.
	for u in [0.21,0.79]:
		var centre := Vector3(1.827,0.886-0.034*u+0.02*sin(PI*u),0.12+1.43*u)
		box(ties,Vector3(0.022,0.122,0.067),centre-Vector3(0.012,0.017,0),recess)
		for sign_at in [-1.0,1.0]:
			box(ties,Vector3(0.012,0.085,0.012),centre+Vector3(0,0,0.041*sign_at),pewter)
			box(ties,Vector3(0.012,0.012,0.087),centre+Vector3(0,0.038*sign_at,0),pewter)
		box(ties,Vector3(0.014,0.048,0.009),centre+Vector3(0.004,0.017,0),band)
	# The crosswind sensor's mast at the back of the roof, with its foot and cap.
	var mast := Transform3D(Basis(Vector3.BACK,-0.03),Vector3(1.453,1.079,0.55))
	_turned(f,[Vector2(0.0,-0.258),Vector2(0.05,-0.258),Vector2(0.05,-0.236),Vector2(0.031,-0.226),
		Vector2(0.031,0.196),Vector2(0.041,0.202),Vector2(0.041,0.252),Vector2(0.034,0.258),Vector2(0.0,0.258)],
		mast*Transform3D(Basis(Vector3.RIGHT,PI/2),Vector3.ZERO),oxide,24)

func _cover_inlay(pose: Transform3D) -> void:
	# Raised side panels, pressed ribs and rubbed fasteners. Keep the hands clear.
	var f := _far_trim
	var inset := material(Color("080909"),0.96)
	var steel := material(Color("32322e"),0.601,0.424)
	steel.set_meta("blued",true)
	var bright := material(Color("847d6d"),0.39,0.54)
	const SCALE_Y := 0.58
	# Cover illustration accents. Break the straight skyline with a folded
	# silhouette and leave a sliver of sky inside it at oblique angles.
	var crown := Vector3(0,0.075,-0.946)
	var arch := PackedVector3Array([Vector3(0,0.022,0.034),Vector3(0,0.062,0.026),
		Vector3(0,0.068,-0.019),Vector3(0,0.023,-0.031)])
	for i in range(arch.size()-1):
		_limb(f,pose*(crown+arch[i]),pose*(crown+arch[i+1]),0.006,steel)
	# Stepped dark and light contours rather than the same specular colour
	# across every face. All accents stay in the existing trim batches.
	for offset in [-0.034,0.020]:
		var hoop := TorusMesh.new()
		hoop.outer_radius = 0.038
		hoop.inner_radius = hoop.outer_radius-0.008
		hoop.rings = 24
		hoop.ring_segments = 8
		_add(f,hoop,pose*Transform3D(Basis(Vector3.RIGHT,PI/2),crown+Vector3.BACK*offset),steel)
	for side in [-1.0,1.0]:
		var panel := pose.translated_local(Vector3(side*0.048,0.068,-0.216))
		_add(f,_chamfer_box(Vector3(0.009,0.147*SCALE_Y,0.226),0.003),panel,inset)
		_add(f,_chamfer_box(Vector3(0.012,0.131*SCALE_Y,0.212),0.004),panel.translated_local(Vector3(side*0.004,0,0)),steel)
		for y in [-0.042,0.042]:
			for z in [-0.082,0.082]:
				var stud := panel.translated_local(Vector3(side*0.011,y*SCALE_Y,z))
				cylinder(f,0.010*SCALE_Y,0.006,stud.origin,bright,(stud.basis.orthonormalized()*Basis(Vector3.BACK,PI/2)).get_euler(),8)
		for y in [-0.043,0.043]:
			var bead := panel.translated_local(Vector3(side*0.011,y*SCALE_Y,0))
			_add(f,_chamfer_box(Vector3(0.008,0.012,0.125),0.003),bead,steel)
		var reveal := panel.translated_local(Vector3(side*0.011,0,-0.009))
		_add(f,_chamfer_box(Vector3(0.005,0.046*SCALE_Y,0.137),0.002),reveal,inset)
		_add(f,_chamfer_box(Vector3(0.009,0.017*SCALE_Y,0.084),0.003),reveal.translated_local(Vector3(0,0,0.019)),steel)
	# A rolled highlight around each shadow gives the painted dots some
	# relief. Use a matte centre so reflections cannot invert the values.
	inset.metallic_specular = 0.02
	const RADIUS := 0.024
	const COUNT := 6
	var stamp := CylinderMesh.new()
	stamp.top_radius = 0.006
	stamp.bottom_radius = stamp.top_radius
	stamp.height = 0.002
	stamp.radial_segments = 12
	stamp.rings = 0
	var rim := CylinderMesh.new()
	rim.top_radius = stamp.top_radius+0.001
	rim.bottom_radius = stamp.top_radius+0.003
	rim.height = 0.0025
	rim.radial_segments = 12
	rim.rings = 0
	for i in range(3):
		for j in COUNT:
			var strip := pose.translated_local(Vector3(0,0.075,-0.542-i*0.05))
			strip = strip*Transform3D(Basis(Vector3.BACK,TAU*(j+0.5*(i%2))/COUNT),Vector3.ZERO)
			_add(f,rim,strip.translated_local(Vector3(0,RADIUS,0)),steel)
			_add(f,stamp,strip.translated_local(Vector3(0,RADIUS+0.00075,0)),inset)

func _loader_weapon(t: Node3D) -> void:
	# Sculpted M240 loader's machine gun on its skate-ring pintle cradle.
	# Single material assembly, continuous axial silhouette, exact mount and open muzzle bore.
	var steel := material(Color("242620"),0.63,0.35)
	var segs := 24 if cover_detail else 12
	# Forward of the loader's braced hand, with the foot on the turret roof.
	var pivot := Vector3(-0.98,1.25,-0.40)
	cylinder(t,0.072,0.055,Vector3(pivot.x,0.858,pivot.z),steel,Vector3.ZERO,segs)
	cylinder(t,0.050,0.04,Vector3(pivot.x,0.895,pivot.z),steel,Vector3.ZERO,segs)
	cylinder(t,0.032,0.35,Vector3(pivot.x,1.07,pivot.z),steel,Vector3.ZERO,segs)
	# Forked pintle yoke and elevation trunnion.
	cylinder(t,0.048,0.16,pivot,steel,Vector3(0,0,PI/2),segs)
	for side in [-1.0,1.0]:
		_add(t,_chamfer_box(Vector3(0.020,0.135,0.095),0.005),Transform3D(Basis(),pivot+Vector3(side*0.068,0.035,0.0)),steel)
	var gun := Transform3D(Basis(Vector3.RIGHT,0.45),pivot)
	if _cover_fittings != null:
		steel.set_meta("blued",true)
		_cover_inlay(gun)
	# Chamfered M240 receiver body, hinged feed tray cover and rear sight frame.
	_add(t,_chamfer_box(Vector3(0.096,0.118,0.45),0.011),gun.translated_local(Vector3(0,0.062,-0.12)),steel)
	_add(t,_chamfer_box(Vector3(0.104,0.026,0.27),0.006),gun.translated_local(Vector3(0,0.130,-0.11)),steel)
	# Rear sight protective ears and elevation leaf on top of receiver.
	for side in [-1.0,1.0]:
		_add(t,_chamfer_box(Vector3(0.012,0.036,0.045),0.002),gun.translated_local(Vector3(side*0.036,0.152,0.045)),steel)
	# Cradle side plates and 200-round ammunition box hanging outboard with feed tray.
	for side in [-1.0,1.0]:
		_add(t,_chamfer_box(Vector3(0.024,0.11,0.15),0.005),gun.translated_local(Vector3(side*0.062,0.022,-0.01)),steel)
	_add(t,_chamfer_box(Vector3(0.088,0.135,0.165),0.008),gun.translated_local(Vector3(-0.112,0.008,-0.12)),steel)
	_add(t,_chamfer_box(Vector3(0.055,0.024,0.085),0.004),gun.translated_local(Vector3(-0.072,0.095,-0.12)),steel)
	# Rear buffer housing, angled buttstock/spade grip frame and trigger guard.
	_add(t,_chamfer_box(Vector3(0.076,0.086,0.135),0.009),gun.translated_local(Vector3(0,0.048,0.145)),steel)
	for side in [-1.0,1.0]:
		var grip := CylinderMesh.new()
		grip.top_radius = 0.012
		grip.bottom_radius = 0.012
		grip.height = 0.095
		grip.radial_segments = 10
		_add(t,grip,gun.translated_local(Vector3(side*0.038,0.055,0.215)),steel)
	# Barrel shroud collar, fluted heavy barrel, lower gas cylinder, front sight and flash hider.
	for section in [[-0.365,0.13,0.040,0.036],[-0.555,0.28,0.025,0.023],[-0.795,0.26,0.021,0.020],[-0.945,0.07,0.034,0.034]]:
		var tube := CylinderMesh.new()
		tube.top_radius = section[2]
		tube.bottom_radius = section[3]
		tube.height = section[1]
		tube.radial_segments = segs
		if section[0] == -0.945: tube.cap_bottom = false
		_add(t,tube,gun*Transform3D(Basis(Vector3.RIGHT,PI/2),Vector3(0,0.075,section[0])),steel)
	# Lower gas tube + gas regulator block + front sight post.
	var gas := CylinderMesh.new()
	gas.top_radius = 0.014
	gas.bottom_radius = 0.014
	gas.height = 0.34
	gas.radial_segments = 12
	_add(t,gas,gun*Transform3D(Basis(Vector3.RIGHT,PI/2),Vector3(0,0.036,-0.51)),steel)
	_add(t,_chamfer_box(Vector3(0.036,0.068,0.046),0.004),gun.translated_local(Vector3(0,0.056,-0.675)),steel)
	_add(t,_chamfer_box(Vector3(0.024,0.055,0.028),0.003),gun.translated_local(Vector3(0,0.105,-0.845)),steel)
	# Quick-change barrel carry handle arch.
	for z_leg in [-0.36,-0.48]:
		var leg := CylinderMesh.new()
		leg.top_radius = 0.007
		leg.bottom_radius = 0.007
		leg.height = 0.068
		leg.radial_segments = 8
		_add(t,leg,gun.translated_local(Vector3(0.018,0.125,z_leg)),steel)
	var handle := CylinderMesh.new()
	handle.top_radius = 0.011
	handle.bottom_radius = 0.011
	handle.height = 0.135
	handle.radial_segments = 10
	_add(t,handle,gun*Transform3D(Basis(Vector3.RIGHT,PI/2),Vector3(0.018,0.158,-0.42)),steel)
	# Machined muzzle lip and recessed bore replace the visible solid end cap.
	# Working if the centre is open at the lip and the original mount is exact.
	var bore := SurfaceTool.new()
	bore.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(24):
		var a := TAU*float(i)/24.0
		var b := TAU*float(i+1)/24.0
		var ra := Vector3(cos(a),sin(a),0)
		var rb := Vector3(cos(b),sin(b),0)
		var front := Vector3(0,0.075,-0.98)
		var back := Vector3(0,0.075,-0.931)
		_quad(bore,front+ra*0.034,front+rb*0.034,front+rb*0.012,front+ra*0.012,Vector3.FORWARD)
		_quad(bore,front+ra*0.012,front+rb*0.012,back+rb*0.012,back+ra*0.012,-(ra+rb))
	bore.index()
	bore.generate_normals()
	_add(t,bore.commit(),gun,steel)

func _gun(rubber: Material) -> void:
	var b := barrel
	# M256 120 mm as the box cover shows it: a heavy boot at the mantlet, a long tapering
	# thermal sleeve with one bore-evacuator bulge a third of the way out, a single sleeve
	# joint, and the muzzle reference sensor on top at the end. (Cylinder tops face the root.)
	var sleeve := paint_material(Color("333830"),RING_Y,1.2,0.12)
	sleeve.set_shader_parameter("rigid_local",true)
	sleeve.set_shader_parameter("charcoal",true)
	var along := Vector3(PI/2,0,0)
	cylinder(b,0.17,0.36,Vector3(0,0,-0.18),dark,along,48,0.19)
	cylinder(b,0.115,1.04,Vector3(0,0,-0.88),sleeve,along,48,0.125)
	cylinder(b,0.15,0.06,Vector3(0,0,-1.43),sleeve,along,48,0.115)
	cylinder(b,0.15,0.36,Vector3(0,0,-1.64),sleeve,along,48)
	cylinder(b,0.105,0.08,Vector3(0,0,-1.86),sleeve,along,48,0.15)
	cylinder(b,0.086,1.73,Vector3(0,0,-2.765),sleeve,along,48,0.105)
	cylinder(b,0.098,0.03,Vector3(0,0,-2.7),dark,along,48)
	var muzzle_shell := CylinderMesh.new()
	muzzle_shell.top_radius = 0.095
	muzzle_shell.bottom_radius = 0.095
	muzzle_shell.height = 0.1
	muzzle_shell.radial_segments = 48
	muzzle_shell.cap_top = false
	muzzle_shell.cap_bottom = false
	_add(b,muzzle_shell,Transform3D(Basis.from_euler(along),Vector3(0,0,-3.67)),sleeve)
	if cover_detail:
		var bore := CylinderMesh.new()
		bore.top_radius = 0.061
		bore.bottom_radius = 0.061
		bore.height = 0.27
		bore.radial_segments = 48
		bore.cap_top = false
		bore.cap_bottom = false
		var interior := material(Color("151512"),0.91)
		interior.cull_mode = BaseMaterial3D.CULL_DISABLED
		_add(b,bore,Transform3D(Basis.from_euler(along),Vector3(0,0,-3.595)),interior)
		cylinder(b,0.061,0.008,Vector3(0,0,-3.455),rubber,along,48)
		var lip := TorusMesh.new()
		lip.inner_radius = 0.061
		lip.outer_radius = 0.094
		lip.rings = 48
		lip.ring_segments = 8
		_add(b,lip,Transform3D(Basis.from_euler(along),Vector3(0,0,-3.72)),metal)
	else:
		cylinder(b,0.055,0.02,Vector3(0,0,-3.72),rubber,along,14)
	var sight := metal.duplicate() as StandardMaterial3D
	sight.set_meta("range_only",true)
	box(b,Vector3(0.06,0.07,0.12),Vector3(0,0.13,-3.6),sight)

# Welds, fasteners, lifting eyes and lens ribs supply scale where the cover's light rakes.
func _hero_hardware() -> void:
	var weld := material(Color("4c483b"),0.79)
	var worn := material(Color("716958"),0.68,0.25)
	worn.set_meta("side_studs",true)
	var roof_weld := weld.duplicate() as StandardMaterial3D
	roof_weld.set_meta("range_only",true)
	for side in [-1.0,1.0]:
		# Fender fasteners and rolled weld along the exposed front band.
		for i in range(6):
			var x: float = side*(1.14+float(i)*0.105)
			cylinder(self,0.014,0.012,Vector3(x,1.235,NOSE-0.012),worn,Vector3(PI/2,0,0),8)
		box(self,Vector3(0.6,0.009,0.014),Vector3(side*1.44,1.30,NOSE-0.008),weld)
		# Recessed tow points below the glacis, with open rather than solid eyes.
		var eye := TorusMesh.new()
		eye.inner_radius = 0.047
		eye.outer_radius = 0.075
		eye.rings = 20
		eye.ring_segments = 8
		_add(self,eye,Transform3D(Basis(Vector3.RIGHT,PI/2),Vector3(side*0.9,0.86,-3.56)),metal)
		box(self,Vector3(0.15,0.18,0.08),Vector3(side*0.9,0.88,-3.50),dark)
		# Turret cheek weld and bolt heads along its rear joining seam.
		box(turret_root,Vector3(0.012,0.012,2.22),Vector3(side*1.704,0.75,-1.12),roof_weld)
		for z in [-1.98,-0.14]:
			for y in [0.28,0.66]:
				cylinder(turret_root,0.022,0.013,Vector3(side*1.707,y,z),worn,Vector3(0,0,PI/2),6)
		# Bin-door seams and hinges break up the broad rear armour without invented signage.
		for z in [0.35,1.02,1.5]:
			box(turret_root,Vector3(0.009,0.49,0.009),Vector3(side*1.626,0.49,z),dark)
			cylinder(turret_root,0.022,0.1,Vector3(side*1.644,0.70,z),worn,Vector3(PI/2,0,0),8)
		# Straps around the commander's pack, following its rounded silhouette.
		box(turret_root,Vector3(0.027,0.54,0.025),Vector3(0.98+side*0.13,1.38,0.62),dark,Vector3(-0.12,0,0))
	# Mantlet coax port and bolt ring around the M256 gun boot.
	cylinder(turret_root,0.036,0.06,Vector3(-0.34,0.59,-1.79),dark,Vector3(PI/2,0,0),12)
	for i in range(8):
		var a := TAU*float(i)/8.0
		cylinder(turret_root,0.016,0.022,Vector3(cos(a)*0.24,0.59+sin(a)*0.14,-1.79),worn,Vector3(PI/2,0,0),6)

func _crew() -> void:
	var c := crew
	var shirt := cloth_material(Color("c9c9ba"))
	var vest := cloth_material(Color("1a1b18"),false,0.91)
	vest.set_meta("outer_layer",true)
	vest.set_shader_parameter("vest_panel",true)
	var khaki := cloth_material(Color("b09a76"),true)
	var helmet := cloth_material(Color("37392d"),false,0.77)
	var skin := skin_material()
	var lens := ShaderMaterial.new()
	lens.shader = Shader.new()
	lens.shader.code = LENS_SHADER
	var glove := cloth_material(Color("414034"),false,0.95)
	_gloves = glove
	glove.set_shader_parameter("leather",true)
	# The loader's dusty cloth scrim is lighter than the commander's dark cover.
	var scrim := cloth_material(Color("54534a"))
	# Commander standing in the weapon station in a white shirt under a black flak vest, left arm
	# down by his side and both gloved hands on the M2's grips, facing the camera.
	_man(c,{"hip":Vector3(0.7,0.98,0.48),"sh_l":Vector3(0.87,1.45,0.6),"sh_r":Vector3(0.58,1.4,0.26),
		"el_l":Vector3(0.96,1.17,0.58),"hand_l":Vector3(0.98,1.34,0.3),"el_r":Vector3(0.52,1.24,0.02),"hand_r":Vector3(0.74,1.36,0.02),
		"head":Vector3(0.77,1.61,0.39)},Vector3(0.72,-0.05,-0.69),shirt,vest,glove,skin,helmet,lens)
	# The title hides these grips and this gun, and shows the new ones in their place.
	if _cover_fittings != null:
		_roof_portrait = Node3D.new()
		crew.add_child(_roof_portrait)
		c = _roof_portrait
	# The M2's spade grips and back plate across his chest, between his hands.
	var grip_steel := material(Color("121311"),0.74,0.14)
	var grip_block := material(Color("121311"),0.7,0.16)
	grip_steel.set_meta("hand_contact",true)
	grip_block.set_meta("hand_contact",true)
	grip_block.set_meta("range_only",true)
	_limb(c,Vector3(0.98,1.305,0.3),Vector3(0.74,1.325,0.02),0.012,grip_steel)
	for hand in [Vector3(0.98,1.34,0.3),Vector3(0.74,1.36,0.02)]:
		_limb(c,hand-Vector3.UP*0.038,hand+Vector3.UP*0.038,0.013,grip_steel)
	box(c,Vector3(0.1,0.14,0.08),GRIP_CENTRE,grip_block,Vector3(0,GRIP_TURN,0))
	# Weapon-station housing at chest height ahead of him, under the gun.
	_add(crew,_chamfer_box(Vector3(0.62,0.29,0.42),0.018),Transform3D(Basis(Vector3.UP,-0.5),Vector3(0.82,1.06,0.0)),dark)
	# M2HB .50 cal pointed high, with sculpted receiver, perforated barrel jacket and sight hood.
	# Swung toward the camera so its receiver side shows, as on the cover.
	# The receiver is drawn in about its bore, so it stands clear of the rail beside it.
	var gun := Transform3D((Basis(Vector3.UP,-0.35)*Basis(Vector3.RIGHT,1.38)).scaled_local(Vector3(0.68,0.76,1.0)),
		Vector3(0.75,1.2,-0.33))
	var receiver := material(Color("171815"),0.48,0.42)
	var parker := material(Color("22241f"),0.56,0.36)
	if _cover_fittings != null:
		receiver.set_meta("blued",true)
		parker.set_meta("blued",true)
	# Chamfered M2 receiver with hinged top feed cover, rear sight frame, charging handle and buffer tube.
	_add(c,_chamfer_box(Vector3(0.165,0.205,0.64),0.014),gun.translated_local(Vector3(0,0,-0.12)),receiver)
	_add(c,_chamfer_box(Vector3(0.148,0.042,0.34),0.008),gun.translated_local(Vector3(0,0.118,-0.06)),parker)
	# Rear sight folding leaf and protective ears on top of receiver.
	for side in [-1.0,1.0]:
		_add(c,_chamfer_box(Vector3(0.014,0.065,0.045),0.003),gun.translated_local(Vector3(side*0.048,0.155,0.10)),parker)
	_add(c,_chamfer_box(Vector3(0.072,0.016,0.024),0.003),gun.translated_local(Vector3(0,0.178,0.10)),parker)
	# Side cocking handle and recoil buffer cylinder at receiver backplate.
	var knob := CylinderMesh.new()
	knob.top_radius = 0.016
	knob.bottom_radius = 0.016
	knob.height = 0.065
	knob.radial_segments = 12
	_add(c,knob,gun*Transform3D(Basis(Vector3.FORWARD,PI/2),Vector3(0.105,-0.01,-0.04)),parker)
	var buffer := CylinderMesh.new()
	buffer.top_radius = 0.032
	buffer.bottom_radius = 0.032
	buffer.height = 0.11
	buffer.radial_segments = 16
	_add(c,buffer,gun*Transform3D(Basis(Vector3.RIGHT,PI/2),Vector3(0,-0.03,0.23)),parker)
	# Perforated barrel support jacket with recessed cooling bands, heavy barrel and cylindrical flash hider.
	var tube := CylinderMesh.new()
	tube.top_radius = 0.046
	tube.bottom_radius = 0.046
	tube.height = 0.34
	tube.radial_segments = 24
	_add(c,tube,gun*Transform3D(Basis(Vector3.RIGHT,PI/2),Vector3(0,0.01,-0.56)),parker)
	for i in range(4):
		var ring_band := CylinderMesh.new()
		ring_band.top_radius = 0.0485
		ring_band.bottom_radius = 0.0485
		ring_band.height = 0.016
		ring_band.radial_segments = 24
		_add(c,ring_band,gun*Transform3D(Basis(Vector3.RIGHT,PI/2),Vector3(0,0.01,-0.44-float(i)*0.075)),receiver)
	var muzzle := CylinderMesh.new()
	muzzle.top_radius = 0.024
	muzzle.bottom_radius = 0.027
	muzzle.height = 0.24
	muzzle.radial_segments = 20
	_add(c,muzzle,gun*Transform3D(Basis(Vector3.RIGHT,PI/2),Vector3(0,0.01,-0.82)),receiver)
	var flash := CylinderMesh.new()
	flash.top_radius = 0.031
	flash.bottom_radius = 0.026
	flash.height = 0.085
	flash.radial_segments = 20
	_add(c,flash,gun*Transform3D(Basis(Vector3.RIGHT,PI/2),Vector3(0,0.01,-0.96)),parker)
	# Sculpted CWS sight head with chamfered housing, overhanging glare hood and recessed lit objective glass.
	var sight := Basis(Vector3.UP,0.15)
	var sight_at := WINDOW_CENTRE
	var case_finish := material(Color("2c2e2f"),0.5,0.3)
	_add(c,_chamfer_box(Vector3(0.28,0.23,0.29),0.018),Transform3D(sight,sight_at),case_finish)
	_add(c,_chamfer_box(Vector3(0.29,0.032,0.09),0.006),Transform3D(sight,sight_at+sight*Vector3(0,0.10,-0.175)),parker)
	_add(c,_chamfer_box(Vector3(0.26,0.20,0.028),0.006),Transform3D(sight,sight_at+sight*Vector3(0,0,-0.145)),receiver)
	if _roof_portrait != null:
		# A fine worn lip follows the two tilted edges of the window.
		var glint := _glow(Color("e6b079"),0.527)
		glint.set_meta("range_only",true)
		_add(c,_chamfer_box(Vector3(0.289,0.011,0.346),0.004),
			Transform3D(sight,sight_at+sight*Vector3(0,0.116,-0.046)),glint)
	var pane := _glow(Color("53675b"),0.08)
	_add(c,_box_mesh(Vector3(0.22,0.16,0.018)),Transform3D(sight,sight_at+sight*Vector3(0,0,-0.156)),pane)
	# Bracket carrying the sight box off the gun cradle. The title's gun stands on its own mount.
	if _roof_portrait == null: _limb(c,Vector3(0.747,1.302,-0.387),Vector3(0.701,1.508,-0.56),0.018,metal)
	_add(c,_chamfer_box(Vector3(0.12,0.18,0.28),0.010),Transform3D(Basis(),Vector3(0.93,1.2,-0.3)),material(Color("1d1e1a")))
	# Loader leans from the hips, with the neck extending naturally above the lowered
	# shoulder line. Bent elbows carry his weight into the existing hatch contacts.
	c = crew
	_man(c,{"hip":Vector3(-0.72,0.96,0.56),"sh_l":Vector3(-0.49,1.265,0.04),"sh_r":Vector3(-0.88,1.235,0.10),
		"el_l":Vector3(-0.36,1.04,0.15),"hand_l":Vector3(-0.58,0.858,-0.12),"el_r":Vector3(-1.02,1.035,0.19),"hand_r":Vector3(-0.96,0.858,-0.13),
		"head":Vector3(-0.68,1.36,-0.06)},Vector3(0.25,-0.45,-0.86),khaki,null,glove,skin,scrim,lens,false)

# Capsule spanning two points.
func _limb(c: Node3D, a: Vector3, b: Vector3, radius: float, mat: Material) -> void:
	var capsule := CapsuleMesh.new()
	capsule.radius = radius
	capsule.height = a.distance_to(b)+radius*2.0
	capsule.radial_segments = 8 if radius < 0.015 else 16
	capsule.rings = 2 if radius < 0.015 else 5
	var up := (b-a).normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	_add(c,capsule,Transform3D(Basis(side,up,side.cross(up)),(a+b)*0.5),mat)

# ---- Crew --------------------------------------------------------------------------------
# Joint positions (turret frame) were back-projected from the box cover's two crewmen.

# Smooth organic lofts share vertices between neighbouring rings; neck hems stay open. This is
# deliberately separate from the tank's flat-shaded armour lofts. Cubic contour
# refinement removes angular silhouettes while preserving the authored joints.
func _crew_refined_rings(rings: Array, subdivisions: int) -> Array:
	if subdivisions > 1:
		var refined: Array = []
		for row in range(rings.size()-1):
			for step in range(subdivisions):
				var t := float(step)/float(subdivisions)
				var ring: Array = []
				for i in range(rings[row].size()):
					var p: Vector3 = rings[row][i]
					ring.append(p.cubic_interpolate(rings[row+1][i],rings[maxi(row-1,0)][i],rings[mini(row+2,rings.size()-1)][i],t))
				refined.append(ring)
		refined.append(rings.back())
		return refined
	return rings

func _crew_volume(c: Node3D, rings: Array, mat: Material, xform := Transform3D(), subdivisions := 1, cap_top := true, inside := false, shared: SurfaceTool = null, cap_start := true, shared_flip := false) -> void:
	rings = _crew_refined_rings(rings,subdivisions)
	var st := SurfaceTool.new() if shared == null else shared
	if shared == null:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(0)
	var centres: Array[Vector3] = []
	for ring in rings:
		var centre := Vector3.ZERO
		for p in ring: centre += p
		centres.append(centre/float(ring.size()))
	for row in range(rings.size()-1):
		for i in range(rings[row].size()):
			var j: int = (i+1)%rings[row].size()
			var outward: Vector3 = (rings[row][i]+rings[row][j])*0.5-centres[row]
			if shared == null:
				_quad(st,rings[row][i],rings[row][j],rings[row+1][j],rings[row+1][i],-outward if inside else outward)
			else:
				var points := [rings[row][i],rings[row][j],rings[row+1][j],rings[row+1][i]]
				for index in ([0,2,1,0,3,2] if shared_flip else [0,1,2,0,2,3]): st.add_vertex(points[index])
	for end in [0,rings.size()-1]:
		if end == 0 and not cap_start: continue
		if end == rings.size()-1 and not cap_top: continue
		var normal := (centres[0]-centres[1]) if end == 0 else (centres[end]-centres[end-1])
		for i in range(rings[end].size()):
			if shared == null:
				_tri(st,centres[end],rings[end][i],rings[end][(i+1)%rings[end].size()],-normal if inside else normal)
			else:
				var points := [centres[end],rings[end][i],rings[end][(i+1)%rings[end].size()]]
				for index in ([0,2,1] if shared_flip else [0,1,2]): st.add_vertex(points[index])
	if shared == null:
		st.index()
		st.generate_normals()
		_add(c,st.commit(),xform,mat,"organic")

# A continuous sleeve follows shoulder, elbow and wrist. Uneven ring fullness makes
# compression folds on the inside of the elbow, with a distinct narrowed cuff.
func _sleeve(c: Node3D, shoulder: Vector3, elbow: Vector3, wrist: Vector3, cloth: Material, thread: Material, armhole: Array, surface: SurfaceTool, flip: bool) -> void:
	var end := wrist-(wrist-elbow).normalized()*0.035
	var root_centre := Vector3.ZERO
	for point in armhole: root_centre += point
	root_centre /= float(armhole.size())
	var upper := shoulder.lerp(elbow,0.27)
	var centres: Array[Vector3] = [root_centre.lerp(upper,0.55),upper]
	for t in [0.20,0.43,0.68,0.86]: centres.append(upper.lerp(elbow,t))
	centres.append(elbow)
	for t in [0.16,0.35,0.57,0.77,0.92,1.0]: centres.append(elbow.lerp(end,t))
	var widths := [0.067,0.069,0.069,0.067,0.063,0.059,0.057,0.059,0.054,0.050,0.046,0.042,0.041]
	var inside := ((shoulder-elbow).normalized()+(wrist-elbow).normalized()).normalized()
	var along_root := (upper-root_centre).normalized()
	var first: Vector3 = armhole[0]-root_centre
	var transported_axis := (first-along_root*first.dot(along_root)).normalized()
	var winding := signf(along_root.dot(first.cross(armhole[1]-root_centre)))
	var rings: Array = [armhole]
	for r in range(centres.size()):
		var previous: Vector3 = root_centre if r == 0 else centres[r-1]
		var along := (centres[mini(r+1,centres.size()-1)]-previous).normalized()
		transported_axis = (transported_axis-along*transported_axis.dot(along)).normalized()
		var axis := transported_axis
		var across := along.cross(axis).normalized()
		var ring: Array[Vector3] = []
		for i in range(32):
			var a := winding*TAU*float(i)/32.0
			var fold := 1.0+0.035*sin(a*3.0+float(r)*0.75)+0.020*sin(a*5.0-float(r)*0.45)
			var compression := pow(maxf(0.0,(axis*cos(a)+across*sin(a)).dot(inside)),3.0)
			fold += 0.065*sin(float(r)*2.4)*compression*exp(-pow((float(r)-6.0)/2.5,2.0))
			var point := centres[r]+(axis*cos(a)+across*sin(a)*0.91)*float(widths[r])*fold
			if r == 0: point = armhole[i].lerp(point,0.55)
			ring.append(point)
		rings.append(ring)
	# Share the exact armhole vertices with the shirt, with no buried end cap.
	# Working if both sleeves and torso form one manifold connected surface.
	rings = _crew_refined_rings(rings,3)
	if cover_detail:
		var person := 0 if wrist.x>0.0 else 1
		var side := 1.0 if wrist==CREW_HANDS[person][0] else -1.0
		_tailor_panels.append({"rows":rings,"yoke":false,"near":person==0 and side>0.0,"left":side>0.0})
		for r in range(1,rings.size()):
			for p in rings[r]: _sleeve_rows[p] = side*r/float(rings.size()-1)
	_crew_volume(c,rings,cloth,Transform3D(),1,true,false,surface,false,flip)
	# A narrow folded band replaces the capsule that ballooned over the glove.
	var along := (wrist-elbow).normalized()
	var axis := along.cross(Vector3.FORWARD if absf(along.z) < 0.9 else Vector3.RIGHT).normalized()
	var across := along.cross(axis).normalized()
	rings = []
	for q in [[-0.021,0.041],[-0.018,0.043],[0.012,0.042],[0.016,0.039]]:
		var ring: Array = []
		for i in range(32):
			var a := TAU*float(i)/32.0
			ring.append(end+along*q[0]+(axis*cos(a)+across*sin(a)*0.91)*q[1])
		rings.append(ring)
	_crew_volume(c,rings,cloth)
	var edge: Array = []
	var radii: Array = []
	for i in range(33):
		var a := TAU*float(i)/32.0
		edge.append(end+along*0.009+(axis*cos(a)+across*sin(a)*0.91)*0.0425)
		radii.append(0.00055)
	_crew_tube(c,edge,radii,thread)

# Cut the two armholes from the existing torso and sew sleeves into their exact
# boundary loops. Working if smooth shoulder normals cross a real shared edge.
func _shirt_body(c: Node3D, rings: Array, joints: Dictionary, cloth: Material, lining: Material, thread: Material) -> void:
	var refined := _crew_refined_rings(rings,4)
	if cover_detail:
		_tailor_panels.append({"rows":refined.slice(20),"yoke":true})
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var centres: Array[Vector3] = []
	for row in refined:
		var centre := Vector3.ZERO
		for point in row: centre += point
		centres.append(centre/float(row.size()))
	# The whole garment has one winding. Per-face radial guesses inverted
	# concave underarm/elbow triangles. Working if every shared edge opposes.
	var direction: Vector3 = (refined[0][1]-refined[0][0]).cross(refined[1][1]-refined[0][0])
	var flip := direction.dot(refined[0][0]-centres[0]) >= 0.0
	for row in range(refined.size()-1):
		for i in range(40):
			var hole := row >= 10 and row < 20 and (i < 3 or i >= 37 or (i >= 17 and i < 23))
			if hole: continue
			var next := (i+1)%40
			var points := [refined[row][i],refined[row][next],refined[row+1][next],refined[row+1][i]]
			for index in ([0,2,1,0,3,2] if flip else [0,1,2,0,2,3]): st.add_vertex(points[index])
	for i in range(40):
		_tri(st,centres[0],refined[0][i],refined[0][(i+1)%40],centres[0]-centres[1])
	for side_index in range(2):
		var column := side_index*20
		var boundary: Array = []
		for i in range(-3,3): boundary.append(refined[10][posmod(column+i,40)])
		for row in range(10,20): boundary.append(refined[row][posmod(column+3,40)])
		for i in range(3,-3,-1): boundary.append(refined[20][posmod(column+i,40)])
		for row in range(20,10,-1): boundary.append(refined[row][posmod(column-3,40)])
		var suffix := "l" if side_index == 0 else "r"
		_sleeve(c,joints["sh_"+suffix],joints["el_"+suffix],joints["hand_"+suffix],cloth,thread,boundary,st,flip)
	st.index()
	st.generate_normals()
	var mesh := st.commit()
	_add(c,mesh,Transform3D(),cloth,"organic")
	# The same joined geometry supplies the opaque inner collar lining.
	var arrays := mesh.surface_get_arrays(0)
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in range(normals.size()): normals[i] = -normals[i]
	arrays[Mesh.ARRAY_NORMAL] = normals
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in range(0,indices.size(),3):
		var swap := indices[i]
		indices[i] = indices[i+2]
		indices[i+2] = swap
	arrays[Mesh.ARRAY_INDEX] = indices
	var interior := ArrayMesh.new()
	interior.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	_add(c,interior,Transform3D(),lining,"organic")

# Flat woven straps follow their centreline with a transported width direction.
func _crew_webbing(c: Node3D, points: Array, width: float, thickness: float, outward: Vector3, mat: Material, subdivisions := 3) -> void:
	var rings: Array = []
	var across := Vector3.ZERO
	for r in range(points.size()):
		var tangent: Vector3 = (points[mini(r+1,points.size()-1)]-points[maxi(r-1,0)]).normalized()
		if r == 0:
			across = tangent.cross(outward).normalized()
		else:
			across = (across-tangent*across.dot(tangent)).normalized()
		var normal := across.cross(tangent).normalized()
		var ring: Array = []
		for q in [Vector2(-0.5,-0.5),Vector2(0.5,-0.5),Vector2(0.5,0.5),Vector2(-0.5,0.5)]:
			ring.append(points[r]+across*q.x*width+normal*q.y*thickness)
		rings.append(ring)
	_crew_volume(c,rings,mat,Transform3D(),subdivisions)

# A continuous folded shirt collar is rooted around the actual open neck hem.
# Its front ends taper onto the chest; there are no separate floating collar leaves.
func _shirt_collar(c: Node3D, centre: Vector3, up: Vector3, side: Vector3, forward: Vector3, cloth: Material, thread: Material) -> void:
	cloth.set_meta("folded_collar",true)
	var front: Array = [[],[],[],[]]
	var back: Array = [[],[],[],[]]
	var start := PI*0.5+0.55
	var finish := PI*2.5-0.55
	const STEPS := 56
	for i in range(STEPS+1):
		var a := lerpf(start,finish,float(i)/float(STEPS))
		var radial := (side*cos(a)+forward*sin(a)).normalized()
		var dip := 0.045*pow(maxf(0.0,sin(a)),8.0)
		var root_at := centre+up*(0.018-dip)+side*cos(a)*0.075+forward*sin(a)*0.062
		var tip := exp(-pow((a-start)/0.35,2))+exp(-pow((a-finish)/0.35,2))
		var section := [root_at,root_at+up*0.016+radial*0.001,
			root_at+up*0.014+radial*0.016,
			root_at+up*(0.004-0.028*tip)+radial*0.035+forward*0.022*tip]
		var normals := [radial,(radial+up).normalized(),up,(up*0.8+radial*0.2).normalized()]
		for row in range(4):
			front[row].append(section[row])
			back[row].append(section[row]-normals[row]*0.0012)
			if cover_detail:
				# A flat pattern has an unambiguous inside and outside
				# even where the turned-back lapel curls past vertical.
				var u := (2.0*i/STEPS-1.0)*signf(forward.dot(side.cross(up)))
				_collar_pattern[front[row][i]] = Vector3(u,2.0*row/3.0-1.0,-1)
				_collar_pattern[back[row][i]] = Vector3(u,2.0*row/3.0-1.0,1)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for row in range(3):
		for i in range(STEPS):
			var a := lerpf(start,finish,(float(i)+0.5)/float(STEPS))
			var radial := (side*cos(a)+forward*sin(a)).normalized()
			var outward: Vector3 = [radial,(radial+up).normalized(),up][row]
			_quad(st,front[row][i],front[row][i+1],front[row+1][i+1],front[row+1][i],outward)
			_quad(st,back[row][i],back[row+1][i],back[row+1][i+1],back[row][i+1],-outward)
	for i in range(STEPS):
		var a := lerpf(start,finish,(float(i)+0.5)/float(STEPS))
		var radial := (side*cos(a)+forward*sin(a)).normalized()
		_quad(st,back[0][i],back[0][i+1],front[0][i+1],front[0][i],-radial)
		_quad(st,front[3][i],front[3][i+1],back[3][i+1],back[3][i],radial)
	for end in [0,STEPS]:
		var a := start if end == 0 else finish
		var outward := (-side*sin(a)+forward*cos(a))*(-1.0 if end == 0 else 1.0)
		for row in range(3):
			_quad(st,front[row][end],front[row+1][end],back[row+1][end],back[row][end],outward)
	st.index()
	st.generate_normals()
	_add(c,st.commit(),Transform3D(),cloth,"organic")
	var seam: Array = []
	var radii: Array = []
	for point in front[3]:
		seam.append(point+up*0.0005)
		radii.append(0.0004)
	_crew_tube(c,seam,radii,thread)

# Continuous tapered finger tubes keep the knuckles smooth. Capsules at every joint
# created swollen beads and deep intersection shadows at this camera distance.
func _crew_tube(c: Node3D, points: Array, radii: Array, mat: Material, round_tip := false) -> void:
	if round_tip:
		points = points.duplicate()
		radii = radii.duplicate()
		var tip: Vector3 = points.back()
		var tangent: Vector3 = (tip-points[points.size()-2]).normalized()
		var radius: float = radii.back()
		# A hemispherical fingertip retains its width before turning smoothly inward.
		for angle in [PI/6.0,PI/3.0,PI/2.0-0.06]:
			points.append(tip+tangent*radius*sin(angle))
			radii.append(radius*cos(angle))
	var rings: Array = []
	var side := Vector3.ZERO
	for r in range(points.size()):
		var tangent: Vector3 = (points[mini(r+1,points.size()-1)]-points[maxi(0,r-1)]).normalized()
		if r == 0:
			side = tangent.cross(Vector3.UP if absf(tangent.y) < 0.9 else Vector3.RIGHT).normalized()
		else:
			side = (side-tangent*side.dot(tangent)).normalized()
		var other := tangent.cross(side).normalized()
		var ring: Array = []
		for i in range(16):
			var a := TAU*float(i)/16.0
			ring.append(points[r]+(side*cos(a)+other*sin(a))*float(radii[r]))
		rings.append(ring)
	_crew_volume(c,rings,mat,Transform3D(),2)

func _hand(c: Node3D, at: Vector3, elbow: Vector3, view: Vector3, glove: Material, handed: float, braced := false) -> void:
	var approach := (at-elbow).normalized()
	var cuff_side := approach.cross(Vector3.FORWARD if absf(approach.z) < 0.9 else Vector3.RIGHT).normalized()
	var cuff_up := approach.cross(cuff_side).normalized()
	var cuff: Array = []
	for q in [[-0.048,0.035],[-0.030,0.036],[-0.010,0.033],[0.008,0.030]]:
		var ring: Array = []
		for i in range(24):
			var a := TAU*float(i)/24.0
			ring.append(at+approach*q[0]+(cuff_side*cos(a)+cuff_up*sin(a)*0.90)*q[1])
		cuff.append(ring)
	_crew_volume(c,cuff,glove,Transform3D(),3)
	var across := Vector3.UP
	var normal := Vector3(view.x,0,view.z).normalized()
	var forward := normal.cross(across).normalized()*handed
	if braced:
		normal = Vector3.UP
		forward = Vector3(at.x-elbow.x,0,at.z-elbow.z).normalized()
		across = forward.cross(normal).normalized()
	else:
		# Let the wrist approach its handle from the elbow, with the back of the glove visible.
		if forward.dot(approach) < 0.0: forward = -forward

	var rings: Array = []
	# Wrist, palm heel, metacarpals and the knuckle line have distinct cross-sections.
	var shape := [[-0.062,0.024,0.015],[-0.044,0.032,0.020],[-0.022,0.039,0.023],
		[0.0,0.041,0.021],[0.017,0.035,0.017]]
	for r in shape:
		var ring: Array = []
		var centre: Vector3 = at+forward*r[0]+normal*(0.024 if not braced else 0.013)
		for i in range(20):
			var a := TAU*float(i)/20.0
			ring.append(centre+across*cos(a)*r[1]+normal*sin(a)*r[2])
		rings.append(ring)
	_crew_volume(c,rings,glove,Transform3D(),3)
	# The fitted knuckle ridges carry their own stitched relief and flex mask.

	for finger in range(4):
		var root_at := at+across*(float(finger)-1.5)*0.016
		if braced: root_at += forward*float([-0.001,0.005,0.002,-0.007][finger])
		var points: Array = []
		var radii: Array = []
		var length_scale: float = [0.97,1.06,1.01,0.84][finger]
		for joint in range(9):
			var t := float(joint)/8.0
			if braced:
				points.append(root_at+forward*(0.012+t*0.055*length_scale)+across*(float(finger)-1.5)*0.0015*t+normal*(0.015+0.002*sin(t*PI)-0.016*t*t))
			else:
				var a := -0.32+t*2.75
				points.append(root_at+normal*cos(a)*0.028+forward*sin(a)*0.029*length_scale)
			radii.append(lerpf(0.0105,0.0065,t)*(1.0+0.04*sin(t*PI*3.0)))
		_crew_tube(c,points,radii,glove,true)
	var thumb_root := at-across*handed*0.039-forward*0.037+normal*0.022
	var thumb_joint := at-across*handed*0.035+forward*0.009+normal*0.019
	var thumb_tip := at-across*handed*0.018+forward*0.032+normal*(0.002 if not braced else 0.012)
	_crew_tube(c,[thumb_root,thumb_root.lerp(thumb_joint,0.5),thumb_joint,thumb_joint.lerp(thumb_tip,0.6),thumb_tip],[0.014,0.014,0.012,0.010,0.0075],glove,true)

# A flared neck emerges from the shirt and narrows under the jaw. Its centreline
# follows the head, instead of leaving a vertical stalk below a forward-set face.
func _neck(c: Node3D, shoulders: Vector3, head: Vector3, body_up: Vector3, look: Vector3, skin: Material) -> void:
	var face_forward := look.normalized()
	var right := body_up.cross(face_forward).normalized()
	var head_up := face_forward.cross(right).normalized()
	var base := shoulders-body_up*0.055
	var top := head-head_up*0.086-face_forward*0.020
	var rings: Array = []
	for r in [[0.0,0.084,0.065],[0.2,0.072,0.058],[0.43,0.058,0.050],[0.68,0.056,0.049],[1.0,0.061,0.053]]:
		var centre: Vector3 = base.lerp(top,r[0])
		var ring: Array = []
		for i in range(32):
			var a := TAU*float(i)/32.0
			var front := maxf(0.0,sin(a))
			var throat: float = 0.003*sin(r[0]*PI)*pow(front,8.0)
			ring.append(centre+right*cos(a)*r[1]+face_forward*(sin(a)*r[2]+throat))
		rings.append(ring)
	_crew_volume(c,rings,skin,Transform3D(),3)

# Smooth facial proportions, in head-local coordinates. The nose, cheekbones,
# eye sockets, lips and chin are sculpted into one surface, without intersecting beads.
const FACE_PROFILE := [[-0.126,0.032,0.038,0.013],[-0.113,0.049,0.057,0.009],[-0.094,0.064,0.069,0.003],
	[-0.068,0.070,0.078,-0.002],[-0.032,0.080,0.083,-0.004],[0.006,0.083,0.089,-0.007],
	[0.042,0.081,0.085,-0.012],[0.080,0.070,0.074,-0.020],[0.108,0.044,0.050,-0.024],[0.126,0.009,0.012,-0.022]]

func _face_point(y: float, a: float) -> Vector3:
	var profile := FACE_PROFILE

	var index := 0
	while index < profile.size()-2 and y > float(profile[index+1][0]): index += 1
	var t := clampf((y-float(profile[index][0]))/float(profile[index+1][0]-profile[index][0]),0,1)
	var samples: Array[Vector3] = []
	for k in range(-1,3):
		var r: Array = profile[clampi(index+k,0,profile.size()-1)]
		samples.append(Vector3(r[1],r[2],r[3]))
	var q := 0.5*(2.0*samples[1]+(-samples[0]+samples[2])*t+(2.0*samples[0]-5.0*samples[1]+4.0*samples[2]-samples[3])*t*t+(-samples[0]+3.0*samples[1]-3.0*samples[2]+samples[3])*t*t*t)
	var x := cos(a)*q.x
	var z := sin(a)*q.y+q.z
	var front := smoothstep(0.15,0.65,sin(a))
	# Gaussians blend broad anatomical planes; high-frequency pores would alias at menu scale.
	var cheek := 0.009*exp(-pow((absf(x)-0.052)/0.025,2))*exp(-pow((y+0.024)/0.031,2))
	var socket := -0.011*exp(-pow((absf(x)-0.034)/0.019,2))*exp(-pow((y-0.004)/0.018,2))
	var bridge := 0.020*exp(-pow(x/0.012,2))*exp(-pow((y+0.011)/0.045,2))
	var nose := 0.027*exp(-pow(x/0.018,2))*exp(-pow((y+0.039)/0.016,2))
	var alae := 0.012*exp(-pow((absf(x)-0.019)/0.010,2))*exp(-pow((y+0.046)/0.012,2))
	var nostril := -0.003*exp(-pow((absf(x)-0.014)/0.006,2))*exp(-pow((y+0.052)/0.0035,2))
	var mouth := 0.006*exp(-pow(x/0.034,4))*exp(-pow((y+0.073)/0.015,2))
	var mouth_line := -0.074+0.0025*pow(minf(absf(x)/0.033,1.0),2)
	var lips := 0.0030*exp(-pow(x/0.027,4)-pow((y-mouth_line-0.004)/0.0032,2))
	lips += 0.0040*exp(-pow(x/0.029,4)-pow((y-mouth_line+0.0037)/0.004,2))
	lips -= 0.0023*exp(-pow(x/0.031,6)-pow((y-mouth_line)/0.0012,2))
	var philtrum := -0.0018*exp(-pow(x/0.004,2)-pow((y+0.060)/0.007,2))
	var fold := -0.0016*exp(-pow((absf(x)-(0.025+0.2*(-y-0.045)))/0.005,2)-pow((y+0.060)/0.020,2))
	var chin := 0.009*exp(-pow(x/0.031,2))*exp(-pow((y+0.106)/0.014,2))
	z += front*(cheek+socket+bridge+nose+alae+nostril+mouth+lips+philtrum+fold+chin)
	return Vector3(x,y,z)

func _face_mesh() -> ArrayMesh:
	if _skin_face_mesh != null:
		return _skin_face_mesh
	const SIDES := 128
	const ROWS := 129
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for r in range(ROWS):
		var y := lerpf(-0.126,0.126,float(r)/float(ROWS-1))
		for i in range(SIDES):
			var a := TAU*float(i)/float(SIDES)
			var point := _face_point(y,a)
			vertices.append(point)
			var tangent := _face_point(y,a+0.001)-_face_point(y,a-0.001)
			var vertical := _face_point(minf(y+0.001,0.126),a)-_face_point(maxf(y-0.001,-0.126),a)
			normals.append(vertical.cross(tangent).normalized())
			var front := smoothstep(0.2,0.8,sin(a))
			var blush := exp(-pow((absf(point.x)-0.05)/0.032,2)-pow((y+0.025)/0.037,2))*front
			var lip := exp(-pow(point.x/0.03,4)-pow((y+0.074)/0.008,2))*front
			var beard := (1.0-smoothstep(-0.095,-0.028,y))*front*(1.0-lip)
			var mouth_line := -0.074+0.0025*pow(minf(absf(point.x)/0.033,1.0),2)
			var seam := exp(-pow(point.x/0.031,6)-pow((y-mouth_line)/0.0016,2))*front
			var nostril := exp(-pow((absf(point.x)-0.014)/0.006,2)-pow((y+0.052)/0.0028,2))*front
			var cavity := maxf(seam*0.68,nostril*0.72)
			var furrow := exp(-pow((absf(point.x)-0.027+0.30*(y+0.056))/0.0045,2)-pow((y+0.062)/0.019,2))*front
			var under_lip := exp(-pow(point.x/0.025,4)-pow((y+0.086)/0.005,2))*front
			var flush := Color(1.0-0.07*beard-0.07*lip,1.0-0.11*blush-0.15*lip-0.08*beard,1.0-0.14*blush-0.14*lip-0.06*beard)
			colors.append(flush*(1.0-cavity)*(1.0-0.20*furrow-0.25*under_lip))
	for r in range(ROWS-1):
		for i in range(SIDES):
			var a := r*SIDES+i
			var b := r*SIDES+(i+1)%SIDES
			var c := b+SIDES
			var d := a+SIDES
			indices.append_array(PackedInt32Array([a,b,c,a,c,d]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	_skin_face_mesh = mesh
	return mesh

## Joint positions remain in the cover's turret frame. The shirt is a smooth tailored
## volume, with connected sleeves rather than overlapping shoulder and elbow capsules.
func _man(c: Node3D, j: Dictionary, look: Vector3, shirt: Material, vest: Material, glove: Material, skin: Material, helmet: Material, lens: Material, goggles := true) -> void:
	_anatomy_active = crew_rig != null
	var hip: Vector3 = j.hip
	var sh_l: Vector3 = j.sh_l
	var sh_r: Vector3 = j.sh_r
	var sh_c := (sh_l+sh_r)*0.5
	var up := (sh_c-hip).normalized()
	var side := sh_l-sh_r
	side = (side-up*side.dot(up)).normalized()
	var fwd := side.cross(up).normalized()
	if fwd.dot(look) < 0.0: fwd = -fwd
	var half := sh_l.distance_to(sh_r)*0.5
	var depth := half*0.69
	var thread := material(Color("625746") if goggles else Color("584837"),0.98)
	thread.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var ring := func(t: float, w: float, d: float, push: float) -> Array:
		var pts: Array = []
		var centre := hip.lerp(sh_c,t)+fwd*push
		for i in range(40):
			var a := TAU*float(i)/40.0
			var ease := 1.0+0.022*sin(a*5.0+t*7.0)
			pts.append(centre+side*cos(a)*w*ease+fwd*sin(a)*d*ease)
		return pts
	var shape := [[0.0,0.72,0.8,0.0],[0.22,0.80,0.88,0.01],[0.5,0.88,0.95,0.02],
		[0.74,0.96,0.94,0.02],[0.90,0.94,0.82,0.0],[1.0,0.65,0.57,-0.01]]
	var rings: Array = []
	for r in shape: rings.append(ring.call(r[0],half*r[1],depth*r[2],r[3]))
	# A shoulder yoke rolls into an open, V-dipped neck hem. No cap crosses the neck.
	for q in [[0.008,0.105,0.078],[0.018,0.075,0.062],[0.015,0.072,0.059]]:
		var rim: Array = []
		for i in range(40):
			var a := TAU*float(i)/40.0
			var dip := 0.045*pow(maxf(0.0,sin(a)),8.0)
			rim.append(sh_c+up*(q[0]-dip)+side*cos(a)*q[1]+fwd*sin(a)*q[2])
		rings.append(rim)
	# Keep the established collar opening, with a continuous sewn shoulder.
	var lining := cloth_material(Color("777b6e") if goggles else Color("71654f"),false,0.98)
	lining.set_meta("lining_for",shirt)
	for layer in [shirt,lining,thread]:
		layer.set_meta("sleeves",true)
	_shirt_body(c,rings,j,shirt,lining,thread)
	if vest != null:
		var v := [[0.04,0.78,0.86,0.0],[0.4,0.85,0.97,0.02],[0.72,0.87,1.02,0.035],[0.90,0.69,0.89,0.015]]
		rings = []
		for r in v: rings.append(ring.call(r[0],half*r[1],depth*r[2],r[3]))
		_crew_volume(c,rings,vest,Transform3D(),4)
		var strap := cloth_material(Color("24261f"),false,0.92)
		var web_thread := material(Color("3e4034"),0.98)
		strap.set_meta("outer_layer",true)
		web_thread.set_meta("outer_layer",true)
		for sign_at in [-1.0,1.0]:
			var points: Array = []
			var column := int(round(acos(sign_at*0.52)/TAU*40.0))
			for row in rings: points.append(row[column]+fwd*0.004)
			_crew_webbing(c,points,0.034,0.003,fwd,strap)
			for edge in [-1.0,1.0]:
				var seam: Array = []
				var radii: Array = []
				for point in points:
					seam.append(point+side*edge*0.013+fwd*0.002)
					radii.append(0.0006)
				_crew_tube(c,seam,radii,web_thread)
	else:
		# Sample every authored shirt subdivision, including its neighbouring rings.
		# A separately interpolated four-point path bowed away from the chest.
		var placket: Array = []
		for row in range(1,5):
			for step in range(4):
				var t := float(step)/4.0
				var point: Vector3 = rings[row][10]
				point = point.cubic_interpolate(rings[row+1][10],rings[row-1][10],rings[mini(row+2,rings.size()-1)][10],t)
				placket.append(point+fwd*0.0007)
		_crew_webbing(c,placket,0.018,0.001,fwd,shirt,1)
		for edge in [-1.0,1.0]:
			var seam: Array = []
			var radii: Array = []
			for point in placket:
				seam.append(point+side*edge*0.006+fwd*0.0008)
				radii.append(0.00035)
			_crew_tube(c,seam,radii,thread)
		var button := SphereMesh.new()
		button.radius = 0.0025
		button.height = 0.005
		button.radial_segments = 12
		button.rings = 6
		var button_material := material(Color("685e4b"),0.96)
		for index in [3,7,11]:
			_add(c,button,Transform3D(Basis(),placket[index]+fwd*0.0015),button_material)
	# The undershirt closes the view through the neckline. Roll its ribbed
	# edge down towards the opening, following the actual slant of the neck.
	var knit := cloth_material(Color("34362a") if goggles else Color("655c43"))
	var head_centre: Vector3 = j.head
	var collar: Array = []
	for row in [[-0.042,0.091],[0.007,0.076],[0.018,0.072],[0.025,0.076],[0.031,0.073],[0.038,0.065],[0.032,0.054]]:
		var loop: Array = []
		for i in 40:
			var a := TAU*float(i)/40.0
			var dip := 0.017*maxf(sin(a),0.0)
			var height: float = row[0]-dip+0.0025*sin(3.0*a)
			if goggles:
				height+=smoothstep(0.0,0.032,row[0])*(0.013+0.004*sin(a*2.0+0.4))
			var centre := sh_c+(head_centre-sh_c).normalized()*height
			loop.append(centre+(side*cos(a)+fwd*sin(a)*0.88)*row[1])
		collar.append(loop)
	_crew_volume(c,collar,knit,Transform3D(),3,false,false,null,false)
	if goggles:
		# Webbing folds over each shoulder and disappears into the vest.
		var thread_detail := material(Color("716b52"),0.94)
		var canvas := cloth_material(Color("414233"),false,0.88)
		canvas.set_shader_parameter("harness",true)
		canvas.set_meta("webbing",true)
		thread_detail.set_meta("webbing",true)
		var twill := cloth_material(Color("e5dcd1"))
		twill.set_meta("cap",true)
		twill.set_shader_parameter("sleeve_cap",true)
		for layer in [canvas,twill,thread_detail]:
			layer.set_meta("yoke",true)
		for sign_at in [-1.0,1.0]:
			var tape: Array = []
			for offset in [Vector3(0.10,-0.106,0.137),Vector3(0.108,-0.063,0.119),Vector3(0.116,-0.013,0.076),Vector3(0.120,0.006,0.020),Vector3(0.122,-0.002,-0.045),Vector3(0.114,-0.076,-0.102)]:
				tape.append(sh_c+side*offset.x*sign_at+up*offset.y+fwd*offset.z)
			_crew_webbing(c,tape,0.050,0.009,fwd,canvas,4)
			# Sewn shoulder cap, tapering into the upper sleeve.
			var sleeve_at: Vector3 = sh_l if sign_at>0.0 else sh_r
			var sleeve_end: Vector3 = j.el_l if sign_at>0.0 else j.el_r
			var pad: Array = []
			for q in [[0.0,0.045], [0.08,0.067], [0.18,0.070], [0.27,0.058], [0.39,0.032], [0.45,0.012]]:
				var edge_loop: Array = []
				var inset := 0.020*(1.0-smoothstep(0.12,0.38,q[0]))
				var centre: Vector3 = sleeve_at.lerp(sleeve_end,q[0])-side*sign_at*inset
				for k in 24:
					var a := TAU*k/24.0
					edge_loop.append(centre+(side*cos(a)+fwd*sin(a))*float(q[1]))
				pad.append(edge_loop)
			_crew_volume(c,pad,twill,Transform3D(),3)
			for edge in [-1.0,1.0]:
				var seam: Array = []
				for p in tape: seam.append(p+side*edge*0.019+(p-sh_c).normalized()*0.007)
				_crew_tube(c,seam,[0.001,0.001,0.001,0.001,0.001,0.001],thread_detail)
	_shirt_collar(c,sh_c,up,side,fwd,shirt,thread)
	for k in [["sh_l","el_l","hand_l"],["sh_r","el_r","hand_r"]]:
		_hand(c,j[k[2]],j[k[1]],look,glove,1.0 if k[0] == "sh_l" else -1.0,not goggles)
	var head_at: Vector3 = j.head
	_neck(c,sh_c,head_at,up,look,skin)
	_fitting_head = true
	_head(c,head_at,up,look,skin,helmet,lens,goggles)
	_fitting_head = false
	_anatomy_active = false

# Smoked glass with a moving amber horizon and a cooler upper reflection.
const LENS_SHADER := """shader_type spatial;""" + MENU_POSE + """
uniform bool has_plate = false;
uniform sampler2D field_plate : source_color, filter_linear_mipmap, repeat_disable;
uniform mat4 frame;
varying vec3 lens;
void vertex(){
 menu_pose(VERTEX,NORMAL,BONE_INDICES,BONE_WEIGHTS);
 lens=(frame*vec4(CUSTOM0.xyz,1.0)).xyz;
}
void fragment(){
 vec3 reflection=reflect(-VIEW,NORMAL);
 float horizon=exp(-abs(reflection.y+0.08)*11.0);
 float sky=smoothstep(-0.12,0.46,reflection.y);
 ALBEDO=vec3(0.048,0.035,0.027);
 EMISSION=vec3(0.034,0.021,0.015)+vec3(0.165,0.102,0.074)*sky+vec3(0.48,0.158,0.037)*horizon;
 if(has_plate){
  float side=sign(lens.x);
  float across=clamp(abs(lens.x)*1025.0,0.0,99.0);
  vec2 uv=vec2(441.0+side*(46.0+across),clamp(165.0-1300.0*lens.y,141.0,205.0));
  vec3 sunset=texture(field_plate,uv/vec2(1672.0,941.0)).rgb;
  // A bowed horizon moves across the smoked lenses with the head.
  vec2 glass=vec2(abs(lens.x)-0.046,lens.y+0.004);
  float band=reflection.y+6.4*glass.y+26.0*glass.x*glass.x;
  float flash=exp(-abs(band+0.035)*23.0);
  float shade=smoothstep(0.003,0.021,glass.y);
  EMISSION=(EMISSION*0.080+sunset*0.8+vec3(0.091,0.054,0.047)*flash)*(1.0-0.35*shade);
  float trim=1.0-smoothstep(0.001,0.007,abs(length(glass*vec2(0.76,1.0))-0.03));
  EMISSION+=vec3(0.022,0.022,0.029)*(0.69+0.31*sky)+vec3(0.096,0.066,0.042)*trim*sky;
  float lip=length(glass*vec2(0.70,1.03));
  float rim=smoothstep(0.021,0.025,lip)*(1.0-smoothstep(0.026,0.029,lip));
  EMISSION+=vec3(0.125,0.083,0.068)*rim*(0.67+0.33*sky);
 }
 METALLIC=0.31;
 ROUGHNESS=0.34;
 SPECULAR=0.27;
}"""

## The face is one continuous coloured surface. A fitted helmet leaves its brow,
## jaw and cheeks readable, with a head basis that follows each crewman's gaze.
func _head(c: Node3D, at: Vector3, up: Vector3, look: Vector3, skin: Material, helmet: Material, lens: Material, goggles := true) -> void:
	var fwd := look.normalized()
	var right := up.cross(fwd).normalized()
	up = fwd.cross(right).normalized()
	var basis := Basis(right,up,fwd)
	var place := func(v: Vector3) -> Vector3: return at+basis*v
	var put := func(mesh: Mesh, scale_by: Vector3, v: Vector3, mat: Material, turn := Basis()) -> void:
		_add(c,mesh,Transform3D(basis*turn*Basis().scaled(scale_by),place.call(v)),mat)
	var portrait := Transform3D(basis,at)
	if goggles:
		_commander_portrait = portrait
	else:
		_loader_portrait = portrait
	(skin as ShaderMaterial).set_shader_parameter("left_head" if goggles else "right_head",Projection(portrait.affine_inverse()))
	(helmet as ShaderMaterial).set_shader_parameter("canvas_cover",true)
	(helmet as ShaderMaterial).set_shader_parameter("cover_frame",Projection(portrait.affine_inverse()))
	_add(c,_face_mesh(),portrait,skin,"anatomy")
	var feature := SphereMesh.new()
	feature.radius = 1.0
	feature.height = 2.0
	feature.radial_segments = 20
	feature.rings = 10
	for sign_at in [-1.0,1.0]:
		put.call(feature,Vector3(0.014,0.027,0.012),Vector3(sign_at*0.083,-0.009,-0.014),skin)
	# Helmet rim, crown and back follow a single fitted shell. The rear drops over the nape.
	# A fitted shell leaves padding around the skull without ballooning over it.
	# Working if shell, rim, ear cups and straps retain their shared contact line.
	var helmet_fit := Vector3(0.91,0.97,0.94)
	var rings: Array = []
	var shell := [[0.018,0.132,0.142],[0.052,0.146,0.153],[0.092,0.139,0.146],[0.127,0.111,0.119],[0.151,0.065,0.074],[0.160,0.007,0.010]]
	for r in shell:
		var ring: Array = []
		for i in range(80):
			var a := TAU*float(i)/80.0
			var back := minf(0.0,sin(a))
			var y: float = r[0]+(0.068*back if r[0] < 0.06 else 0.0)
			var fold := 1.0+(0.028*sin(a*5.0+r[0]*45.0) if not goggles else 0.0)
			ring.append(Vector3(cos(a)*r[1]*fold,y,sin(a)*r[2]*fold-0.016)*helmet_fit)
		rings.append(ring)
	_crew_volume(c,rings,helmet,Transform3D(basis,at),4)
	# Leather bellows fill the old daylight between ears and headset. A
	# fitted woven suspension band follows the lower contour of the shell.
	var gasket := cloth_material(Color("29261f"),false,0.78)
	var band := cloth_material(Color("484636") if goggles else Color("58513e"),false,0.91)
	for binding in [band,gasket]: binding.set_shader_parameter("headset",true)
	var buckle := material(Color("332a22"),0.79,0.15)
	var panel: Array = []
	for u in [0.07,0.14,0.66,0.73]:
		var course: Array = []
		for i in 80:
			var p: Vector3 = rings[0][i].lerp(rings[1][i],u)
			var lift := 0.003 if u>0.1 and u<0.7 else 0.0005
			course.append(p+Vector3(p.x,0.0,p.z+0.015).normalized()*lift)
		panel.append(course)
	_crew_volume(c,panel,band,portrait,2,false,false,null,false)
	for s in [-1.0,1.0]:
		put.call(feature,Vector3(0.033,0.060,0.053),Vector3(s*0.10,-0.019,-0.012),gasket)
		put.call(feature,Vector3(0.012,0.034,0.027),Vector3(s*0.149,-0.020,-0.014),band)
		var anchor: Array = []
		for offset in [Vector3(0.102,0.058,0.044),Vector3(0.125,0.036,0.044),Vector3(0.132,0.012,0.026),Vector3(0.150,-0.018,0.008)]:
			anchor.append(place.call(Vector3(s*offset.x,offset.y,offset.z)))
		_crew_webbing(c,anchor,0.023,0.005,basis*Vector3(s,0.1,0.6).normalized(),gasket)
		put.call(feature,Vector3(0.005,0.006,0.006),Vector3(s*0.153,-0.016,0.009),buckle)
		put.call(feature,Vector3(0.006,0.007,0.006),Vector3(s*0.124,0.036,0.046),buckle)
	# Stitched panel seams sit on the loader's cloth helmet cover, rather than extra balls.
	if not goggles:
		var stitching := material(Color("44463b"),0.98)
		for sign_at in [-1.0,1.0]:
			var seam_points: Array = []
			var seam_radii: Array = []
			# Sample the actual shell, front to crown to nape, so stitches cannot float.
			for back in [false,true]:
				var column := int(round((PI*1.5-sign_at*0.36 if back else PI*0.5+sign_at*0.36)/TAU*80.0))
				for step in range(rings.size()):
					var row: int = rings.size()-1-step if back else step
					var point: Vector3 = rings[row][column]
					point += Vector3(point.x,0.04,point.z+0.016).normalized()*0.0018
					seam_points.append(place.call(point))
					seam_radii.append(0.0012)
			_crew_tube(c,seam_points,seam_radii,stitching)
	var padding := cloth_material(Color("20221e"),false,0.96)
	if goggles:
		lens.set_meta("eyewear",true)
		padding.set_meta("eyewear",true)
	padding.set_meta("chin_webbing",true)
	padding.set_shader_parameter("headset",true)
	var rim_points: Array = []
	var rim_radii: Array = []
	for i in range(81):
		var a := TAU*float(i)/80.0
		rim_points.append(place.call(Vector3(cos(a)*0.133,0.018+0.068*minf(0.0,sin(a)),sin(a)*0.143-0.016)*helmet_fit))
		rim_radii.append(0.006)
	_crew_tube(c,rim_points,rim_radii,padding)
	# Dished ear-cup shells, attached to the lower rim with fabric suspension straps.
	var cup := SphereMesh.new()
	cup.radius = 1.0
	cup.height = 2.0
	cup.radial_segments = 24
	cup.rings = 12
	for sign_at in [-1.0,1.0]:
		put.call(cup,Vector3(0.025,0.056,0.045),Vector3(sign_at*0.130,-0.023,-0.015)*helmet_fit,padding)
		put.call(cup,Vector3(0.025,0.047,0.038),Vector3(sign_at*0.144,-0.021,-0.017)*helmet_fit,helmet)
		_limb(c,place.call(Vector3(sign_at*0.124,0.08,-0.016)*helmet_fit),place.call(Vector3(sign_at*0.15,-0.01,-0.016)*helmet_fit),0.009,padding)
	# Contoured chin webbing hugs the jawline cleanly beneath the chin, with a soft chin-cup tab.
	for sign_at in [-1.0,1.0]:
		var points: Array = []
		for point in [Vector3(sign_at*0.118,-0.056,-0.015)*helmet_fit,Vector3(sign_at*0.082,-0.078,-0.004),Vector3(sign_at*0.062,-0.098,0.011),Vector3(sign_at*0.044,-0.114,0.024),Vector3(sign_at*0.022,-0.124,0.031),Vector3(0,-0.126,0.033)]:
			points.append(place.call(point))
		_crew_webbing(c,points,0.0075,0.002,basis*Vector3(sign_at*0.85,-0.35,0.38).normalized(),padding)
	put.call(feature,Vector3(0.017,0.006,0.011),Vector3(0,-0.126,0.034),padding)
	if cover_detail:
		var wire := material(Color("24251f"),0.64,0.2)
		_crew_tube(c,[place.call(Vector3(0.15,-0.04,0.02)*helmet_fit),place.call(Vector3(0.10,-0.065,0.10)),place.call(Vector3(0.027,-0.071,0.113))],[0.0035,0.0035,0.003],wire)
		put.call(feature,Vector3(0.011,0.007,0.008),Vector3(0.020,-0.071,0.113),padding)
	if not goggles:
		# Deep-set eyes and narrow lids remain quiet beneath the loader's helmet brow.
		# The brow is feathered directly on the skin in portrait space.
		var sclera := (skin as ShaderMaterial).duplicate() as ShaderMaterial
		sclera.set_shader_parameter("eye_surface",true)
		var iris := sclera.duplicate() as ShaderMaterial
		_eyes.assign([skin,sclera,iris])
		for sign_at in [-1.0,1.0]:
			put.call(feature,Vector3(0.012,0.005,0.005),Vector3(sign_at*0.033,0.006,0.067),sclera)
			put.call(feature,Vector3(0.0035,0.0035,0.0015),Vector3(sign_at*0.033,0.006,0.072),iris)
			# The curved lash line is part of the animated eye material.
			for lid in [-1.0,1.0]:
				var points: Array = []
				for i in range(7):
					var t := float(i)/6.0
					points.append(place.call(Vector3(sign_at*0.033+lerpf(-0.012,0.012,t),0.006+sin(t*PI)*0.004*lid,0.073)))
				_crew_tube(c,points,[0.0011,0.0014,0.0016,0.0016,0.0016,0.0014,0.0011],skin)
		return
	# Two shallow, canted lenses sit in a continuous rubber frame. No spherical eye bulges.
	var lens_profile := [Vector2(-0.05,-0.014),Vector2(-0.039,-0.026),Vector2(0.026,-0.024),
		Vector2(0.050,-0.006),Vector2(0.047,0.017),Vector2(0.030,0.024),Vector2(-0.035,0.023),Vector2(-0.052,0.011)]
	for iteration in range(2):
		var rounded: Array = []
		for i in range(lens_profile.size()):
			var a: Vector2 = lens_profile[i]
			var b: Vector2 = lens_profile[(i+1)%lens_profile.size()]
			rounded.append(a.lerp(b,0.17))
			rounded.append(a.lerp(b,0.83))
		lens_profile = rounded
	for sign_at in [-1.0,1.0]:
		var strap: Array = []
		for point in [Vector3(sign_at*0.097,-0.004,0.090),Vector3(sign_at*0.124,-0.004,0.052)*helmet_fit,Vector3(sign_at*0.139,-0.004,0.004)*helmet_fit]:
			strap.append(place.call(point))
		_crew_webbing(c,strap,0.013,0.0025,basis*Vector3(sign_at,0,0),padding)
		var lens_at := Vector3(sign_at*0.046,-0.004,0.088)
		var turn := Basis(Vector3.UP,sign_at*0.19)
		for layer in [0,1]:
			var border := 1.0 if layer == 0 else 0.85
			var front: Array = []
			var back: Array = []
			for p in lens_profile:
				front.append(lens_at+turn*Vector3(p.x*border,p.y*border,0.021+float(layer)*0.004))
				back.append(lens_at+turn*Vector3(p.x*border,p.y*border,0.008+float(layer)*0.004))
			_crew_volume(c,[front,back],padding if layer == 0 else lens,Transform3D(basis,at))
	put.call(feature,Vector3(0.016,0.009,0.014),Vector3(0,0.0,0.114),padding)

# Flat convex polygon facing the given direction (markings and small plates).
func _flat(frame: Node3D, pts: Array, outward: Vector3, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	st.set_uv(Vector2.ZERO)
	for i in range(1,pts.size()-1):
		_tri(st,pts[0],pts[i],pts[i+1],outward)
	st.generate_normals()
	_add(frame,st.commit(),Transform3D(),mat,"facet")

func _glow(color: Color, energy: float) -> StandardMaterial3D:
	var m := material(color,0.2)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m

func _box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh

func update_pose(relative_turret: float, delta: float, elevation := 0.0, gun_yaw := 0.0) -> void:
	turret_root.rotation.y = relative_turret
	recoil = move_toward(recoil, 0.0, delta*1.8)
	barrel.rotation = Vector3(elevation,gun_yaw,0)
	barrel.position = GUN_ROOT + barrel.basis.z*recoil
