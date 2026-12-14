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
var running_rig: Skeleton3D
var crew_rig: Skeleton3D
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
var _running_parts: Array[Dictionary] = []
var _shoe_path: Array = []
var _shoe_stations: Array[float] = []
var _shoe_length := 0.0
var _shoe_rebind: Dictionary = {}
static var _shared_paint_shader: Shader
static var _shared_cloth_shader: Shader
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

# Box-cover finish: a single coat of worn olive drab under heavy field dust, grime and
# rain streaks. Weathering lives in the hull (or turret) frame through to_local, so it rides
# with the vehicle instead of swimming across it as the tank moves.
const PAINT_SHADER := """shader_type spatial;
uniform mat4 to_local;
// Dedicated batches already carry rigid, frame-local vertices.
uniform bool rigid_local = false;
uniform bool trim = false;
uniform bool blued = false;
uniform bool casing = false;
uniform bool smoked_enamel = false;
uniform mat4 casing_space;
uniform bool lower_plate = false;
uniform bool has_finish = false;
uniform sampler2D varnish : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
vec3 finish_sample(vec2 uv,float band){
 vec2 tile=1.0-abs(2.0*fract(uv*0.5)-1.0);
 return texture(varnish,vec2(0.015,0.015+band)+tile*vec2(0.97,0.47)).rgb;
}
uniform bool side_plate = false;
uniform float height_offset = 0.0;
uniform vec3 base_color : source_color = vec3(0.30,0.29,0.21);
uniform vec3 grime : source_color = vec3(0.10,0.09,0.07);
uniform vec3 dust : source_color = vec3(0.41,0.37,0.30);
uniform vec3 mud : source_color = vec3(0.17,0.13,0.1);
uniform float dust_reach = 1.4;
uniform float dust_amount = 1.0;
varying vec3 lp;
varying vec3 ln;
varying mat3 local_view;
float hash(vec2 p){vec3 p3=fract(vec3(p.xyx)*0.1031);p3+=dot(p3,p3.yzx+33.33);return fract((p3.x+p3.y)*p3.z);}
float noise(vec2 p){vec2 i=floor(p);vec2 f=fract(p);vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);return mix(mix(hash(i),hash(i+vec2(1,0)),u.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),u.x),u.y);}
float fbm(vec2 p){mat2 r=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));return noise(p)*0.56+noise(r*p*2.05+7.3)*0.29+noise(r*p*4.25-3.1)*0.15;}
void vertex(){
 local_view=rigid_local ? mat3(MODELVIEW_MATRIX) : mat3(VIEW_MATRIX)*transpose(mat3(to_local));
 lp=rigid_local ? VERTEX : (to_local*(MODEL_MATRIX*vec4(VERTEX,1.0))).xyz;
 ln=rigid_local ? NORMAL : normalize((to_local*(MODEL_MATRIX*vec4(NORMAL,0.0))).xyz);
}
void fragment(){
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
 float pixel=length(fwidth(lp));
 float resolve=1.0-smoothstep(0.004,0.018,pixel);
 float wet_splat=smoothstep(0.85,0.98,fleck)*resolve;
 colour=mix(colour,mud*0.58,wet_splat*0.52);
 colour=mix(colour,dust*1.28,smoothstep(0.89,0.99,speck)*0.30*resolve);
 colour*=0.95+0.05*noise(lp.xy*26.0)+0.05*noise(lp.zy*26.0+5.0)-0.05*noise(lp.xz*26.0);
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
 vec2 panel=vec2(along,lp.y);
 float runs=noise(panel*vec2(58.0,5.8)+mott*0.7);
 float wash=fbm(panel*vec2(16.0,6.5)+grit*0.25);
 float stain=smoothstep(0.51,0.82,wash*0.65+runs*0.35)*(1.0-w.y);
 colour*=1.015-0.155*stain;
 // A soft roll of light along the long curved surfaces, rather than bands
 // across their circumference.
 if(rigid_local && !lower_plate) {
  colour=mix(colour,base_color,0.46);
  colour*=0.84+0.34*noise(vec2(lp.z*2.6,lp.y*21.0+lp.x*8.0));
 }
 float edge=0.0;
 float occlusion=0.0;
 if(side_plate && w.x>0.94 && abs(lp.x)>1.67) {
  // Follow the outline of the original casting, including the diagonal return.
  float top=0.75+0.013*(lp.z+2.36)-lp.y;
  float foot=lp.y-max(0.15-0.012*(lp.z+1.92),0.15-0.458*(lp.z+1.92));
  float end=lp.z+1.43-0.30*(lp.y-0.11);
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
 bool swept=side_plate && lp.z < -1.206 && w.z>0.42 && ln.y>0.075 && abs(lp.x)>0.32;
 if(swept) {
  float throat=lp.x>0.0 ? 0.483+0.206*(lp.y-0.096) : 0.32;
  float width=min(1.70+0.4125*(0.75-lp.y)-abs(lp.x),abs(lp.x)-throat);
  float depth=min(0.75-lp.y,lp.y-0.096);
  float bevel=1.0-smoothstep(0.0,0.018,width);
  float roll=1.0-smoothstep(0.0,0.019,depth);
  NORMAL=normalize(NORMAL+local_view[0]*(sign(lp.x)*sign(abs(lp.x)-1.125)*bevel*0.83)
                         +local_view[1]*(sign(lp.y-0.56)*roll*0.74));
  edge=0.7*max(roll,bevel);
  occlusion=0.34*(1.0-smoothstep(0.0,0.24,abs(lp.x)-throat));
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
 float exposure=1.0;
 float chip=0.0; // worn through to metal
 if(has_finish){
  vec3 axis=w*w*w*w;
  axis/=max(dot(axis,vec3(1.0)),0.001);
  vec3 q=lp*vec3(0.31,-0.62,0.31)+vec3(0.41,0.94,0.67);
  vec3 coat=finish_sample(q.zy,0.0)*axis.x+finish_sample(q.xy,0.0)*axis.z+
            finish_sample(q.xz*vec2(1.0,2.0),0.0)*axis.y;
  float crust=1.0-smoothstep(0.36,0.99,height+0.57*(mott-0.5)+0.18*(speck-0.5)*resolve);
  vec3 clay=finish_sample(panel*vec2(0.5,-1.0)+vec2(0.42,0.27),0.5);
  vec3 patina=mix(coat*vec3(0.88,0.865,0.87),clay*0.80,crust*0.88);
  float pigment=smoothstep(0.035,0.26,base_color.g);
  // Softer colour breaks beneath the rain streaks on the long panels.
  float faded=smoothstep(0.34,0.64,mott*0.49+wash*0.22+noise(lp.xz*1.84+lp.y*0.84)*0.29);
  patina*=mix(vec3(0.72,0.70,0.76),vec3(1.14,1.08,1.0),faded);
  float value=trim ? (0.11+0.39*pigment) : (0.33+0.66*pigment);
  colour=mix(colour,patina*value,0.79);
  colour*=0.88+0.24*mott-0.29*stain;
  if(swept){
   // A broken bead under the rolled edge, with runoff collecting below it.
   float x=abs(lp.x);
   float d=lp.y-0.712+0.003*(grit-0.5);
   float fade=smoothstep(0.32,0.38,x)*(1.0-smoothstep(1.65,1.71,x));
   float bead=(1.0-smoothstep(0.003,0.008+pixel*0.36,abs(d)))*fade*resolve;
   float scallop=0.5+0.5*sin(342.0*x+3.0*mott);
   NORMAL=normalize(NORMAL+local_view[1]*bead*clamp(122.0*d,-0.65,0.65));
   colour*=1.0-0.36*bead+0.22*bead*scallop;
   colour*=1.0-fade*stain*0.29*smoothstep(0.13,0.35,0.35-abs(d));
   colour+=vec3(0.15,0.124,0.085)*bead*scallop*grit;
  }
  // Darken sheltered seams while keeping worn ridges warm.
  float shelter=1.0-COLOR.r;
  exposure=1.0-0.64*shelter;
  colour*=mix(vec3(1.0),vec3(0.64,0.72,0.77),shelter*stain);
  if(casing){
   // Fine oxide around the side panel and recessed, slotted rivet heads.
   vec3 local=(casing_space*vec4(lp,1.0)).xyz;
   vec2 plate=local.zy;
   vec2 corners=abs(plate)-vec2(0.093,0.065);
   float joint=length(max(corners,vec2(0.0)))+min(max(corners.x,corners.y),0.0)-0.018;
   float aa=max(pixel*0.34,0.00035);
   float border=1.0-smoothstep(0.0008,0.0014+aa,abs(joint));
   float screw=length(corners);
   float cap=1.0-smoothstep(0.006,0.007+aa,screw);
   vec2 radial=corners/max(screw,0.0001)*sign(plate);
   float gleam=clamp(0.48+dot(radial,vec2(-0.35,0.44)),0.0,1.0);
   float slot=1.0-smoothstep(0.0004,0.0008+aa,abs(corners.x+0.48*corners.y));
   vec3 alloy=vec3(0.25,0.23,0.19)*(0.36+gleam)*(1.0-0.86*slot);
   vec3 enamel=colour*(1.0-0.72*border-0.12*step(joint,0.0));
   enamel+=vec3(0.16,0.12,0.07)*exp(-abs(joint-0.0028)*550.0)*grit;
   enamel*=1.0-0.68*exp(-abs(screw-0.0075)*480.0);
   colour=mix(colour,mix(enamel,alloy,cap),resolve*smoothstep(0.125,0.139,abs(local.x)));
  }
  colour+=vec3(0.063,0.047,0.026)*max(ln.y,0.0)*smoothstep(0.42,0.8,wash)*grit;
  chip=max(scuff,smoothstep(0.49,0.69,coat.r)*(1.0-crust));
  colour=mix(colour,vec3(0.55,0.47,0.37),chip*(trim ? 0.3 : 0.61));
  wet_splat=max(wet_splat,crust*smoothstep(0.22,0.50,clay.r));
 }
 AO=clamp(exposure*(1.0-occlusion),0.24,1.0);
 AO_LIGHT_AFFECT=0.12;
 ALBEDO=colour*(1.0-occlusion)*mix(1.0,exposure,0.79);
 if(has_finish){
  float score=dot(colour,vec3(0.45,0.45,0.1));
  vec2 ridge=vec2(dFdx(score),dFdy(score));
  vec3 dx=dFdx(VERTEX), dy=dFdy(VERTEX);
  vec3 tx=cross(dy,NORMAL), ty=cross(NORMAL,dx);
  float area=dot(dx,tx);
  vec3 slope=sign(area)*(ridge.x*tx+ridge.y*ty)/max(abs(area),0.000001);
  NORMAL=normalize(NORMAL-clamp(slope*0.006,vec3(-0.23),vec3(0.23))*resolve);
 }
 // Fine sand-cast steel and rolled armour, with broad satin reflections across the plates.
 vec3 bump=vec3(noise(lp.zy*125.0)-0.5,noise(lp.xz*125.0+2.0)-0.5,noise(lp.xy*125.0+4.0)-0.5);
 NORMAL=normalize(NORMAL+local_view*bump*(0.067*resolve));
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
  float burnish=resolve*chip*smoothstep(0.26,0.78,speck);
  ROUGHNESS=mix(ROUGHNESS,0.29,burnish);
  EMISSION+=vec3(0.105,0.092,0.078)*burnish;
  EMISSION=EMISSION*exposure+vec3(0.72,0.29,0.07)*(0.25+0.75*mott)*fres*exposure;
  if(blued){
   // The cover paints the roof hardware as ink shapes with a fine silver
   // edge. A broad reflected sky band survives reduction to menu scale.
   float rub=clamp(chip+0.34*fres*grit,0.0,1.0);
   float band=pow(max(dot(ln,vec3(0.866,0.46,-0.196)),0.0),12.0);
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
    EMISSION*=0.38;
    ROUGHNESS=max(ROUGHNESS,0.78);
   }
   if(swept){
    // A dark lower return, a dusty upper edge and the warm reflected
    // earth on the side facing the viewer, as in the painted cover.
    float crown=smoothstep(0.20,0.74,lp.y);
    ALBEDO*=mix(vec3(0.62,0.45,0.39),vec3(0.89,0.63,0.54),crown);
    if(lp.x<0.0){
     float falloff=smoothstep(0.38,1.64,-lp.x);
     ALBEDO*=mix(vec3(0.52,0.40,0.36),vec3(0.15,0.14,0.14),falloff);
     EMISSION*=0.47;
    }
    ALBEDO+=vec3(0.068,0.055,0.045)*smoothstep(0.72,0.75,lp.y)*grit;
   }
  }
 }
 SPECULAR=0.46;
 if(smoked_enamel && has_finish){
  // Keep the recesses matte even when the backlight grazes the panel.
  float patina=0.51+0.56*mott+0.32*wash+0.10*grit;
  float front=1.0-smoothstep(0.57,0.92,abs(lp.x));
  float shelf=smoothstep(0.49,0.54,lp.y);
  float bounce=front*(0.225+0.26*shelf);
  float bevel_light=smoothstep(0.18,0.42,ln.y);
  float recess=front*(1.0-smoothstep(0.0,0.095,abs(lp.y-0.514)));
  float lip=(1.0-smoothstep(0.12,0.22,lp.y))*smoothstep(1.75,1.88,lp.x)
            *smoothstep(0.012,0.062,lp.y);
  float edge_dust=lip*(0.35+0.65*bevel_light)*(0.64+0.36*runs);
  ALBEDO=((0.32+0.46*bounce)*ALBEDO+vec3(0.033,0.024,0.019))*patina;
  EMISSION=(0.12+0.28*bounce)*EMISSION+vec3(0.052,0.037,0.027)*patina;
  EMISSION+=vec3(0.072,0.071,0.079)*bounce*patina;
  ALBEDO+=vec3(0.087,0.065,0.047)*edge_dust;
  // Grime accumulates in the return under the lid and behind the rails.
  float shadow=1.0-0.38*smoothstep(0.63,0.83,lp.y)*(1.0-front);
  // Water streaks under the three stays, warm dust along the folded rim.
  float rack=smoothstep(1.73,1.80,lp.x);
  // The rear panel catches the sky beyond the second stay.
  float skylight=rack*smoothstep(1.35,1.41,lp.z)*smoothstep(0.12,0.19,lp.y);
  ALBEDO+=vec3(0.18,0.14,0.105)*skylight*patina*(0.70+0.45*wash);
  EMISSION+=vec3(0.11,0.083,0.057)*skylight*patina;
  float rib=min(abs(lp.z-0.365),min(abs(lp.z-1.377),abs(lp.z-1.94)));
  shadow*=1.0-rack*0.38*(1.0-smoothstep(0.02,0.09,rib))*wash;
  float return_light=rack*(1.0-smoothstep(0.11,0.20,lp.y))*smoothstep(-0.04,0.03,lp.y);
  EMISSION+=vec3(0.084,0.052,0.026)*return_light*(0.35+wash);
  EMISSION+=vec3(0.025,0.024,0.021)*rack*(0.65+0.35*grit);
  // Amber bounce tapers away from the dusty rear corner. Leave the
  // forward stay silhouetted against the dark centre of the bin.
  float amber=smoothstep(0.43,1.93,lp.z+0.15*(wash-0.5))*rack;
  float skirt=1.0-smoothstep(0.10,0.20,lp.y);
  // Broken highlights along the exposed fold, screened by the stays.
  float rub_line=1.0-smoothstep(0.0,0.018,abs(lp.y-0.15+0.009*(lp.z-0.39)));
  EMISSION+=vec3(0.105,0.063,0.032)*rack*rub_line*grit;
  EMISSION+=vec3(0.255,0.148,0.085)*amber*(0.19+skirt)*patina;
  ALBEDO+=vec3(0.16,0.087,0.043)*amber*skirt*(0.5+runs);
  shadow*=1.0-0.24*rack*(1.0-smoothstep(0.08,0.77,lp.z));
  // The exposed top catches firelight. Carry only a broken sliver
  // around the rim, with a cool reflected half-tone under the step.
  if(lp.z < -1.70 && abs(lp.x)<0.56){
   float top_light=smoothstep(0.71,0.749,lp.y)*smoothstep(0.12,0.85,ln.y);
   float ridge=1.0-smoothstep(0.001,0.012,abs(lp.y-0.73));
   EMISSION+=vec3(0.147,0.091,0.052)*(top_light+ridge*0.38)*patina*(0.42+grit);
   float step_light=smoothstep(0.451,0.485,lp.y)*(1.0-smoothstep(0.53,0.56,lp.y));
   EMISSION+=vec3(0.071,0.057,0.061)*step_light*patina;
   float plane=smoothstep(0.12,0.35,lp.x);
   float cheek=smoothstep(0.55,0.59,lp.y)*(1.0-smoothstep(0.69,0.74,lp.y));
   shadow*=0.89+0.11*plane-0.19*cheek*plane;
   // Keep the broad lower face quiet against the chipped cheeks.
   float low=1.0-smoothstep(0.39,0.47,lp.y);
   ALBEDO=mix(ALBEDO,vec3(0.034,0.028,0.027),low*0.43);
   EMISSION=mix(EMISSION,vec3(0.051,0.042,0.043),low*0.46);
   float reflected=(1.0-smoothstep(0.053,0.145,lp.y))*smoothstep(0.022,0.048,lp.y);
   EMISSION+=vec3(0.029,0.021,0.019)*reflected*(0.31+wash);
   // Soft contact along the lower edge, following the offset of the step.
   float sill=0.46+0.054*smoothstep(0.147,0.194,lp.x);
   shadow*=1.0-0.33*(1.0-smoothstep(0.0,0.051,abs(lp.y-sill+0.016)));
  }
  shadow*=1.0-0.31*recess;
  shadow*=1.0-0.115*front*(1.0-shelf);
  ALBEDO*=shadow;
  EMISSION*=shadow;
  METALLIC=0.07;
  ROUGHNESS=0.85;
  SPECULAR=0.12;
 }
 // Paint directly on the bin. Let the chipped silhouette soften as the
 // marks recede, with the same runs and shadows as the surrounding enamel.
 if(smoked_enamel && lp.x>1.80 && ln.x>0.97){
  vec2 uv=vec2((lp.z-1.039)*0.56,lp.y-0.559+0.086*(lp.z-1.039));
  float disks=length(vec2(abs(uv.x)-0.048,uv.y))-0.036;
  float tri=max(0.533-lp.y,lp.y-0.599+0.87*abs(lp.z-0.792));
  float ink=min(disks,tri)+0.005*(grit-0.5);
  float aa=clamp(pixel*0.55,0.002,0.014);
  float stamp=(1.0-smoothstep(-aa,aa,ink))*(1.0-0.22*smoothstep(0.81,0.96,fleck)*resolve);
  ALBEDO=mix(ALBEDO,vec3(0.355,0.176,0.061)*(0.78+0.32*grit),stamp);
  EMISSION+=vec3(0.08,0.037,0.009)*stamp;
 }
 RIM=0.055;
 RIM_TINT=0.78;
}"""

# Crew cloth: creased fabric with soft fold shadows, and an optional three-colour desert
# camouflage. Bind-space coordinates keep the weave attached while the crew move.
const CLOTH_SHADER := """shader_type spatial;
uniform vec3 base_color : source_color = vec3(0.9);
uniform vec3 camo_a : source_color = vec3(0.6,0.5,0.36);
uniform vec3 camo_b : source_color = vec3(0.46,0.36,0.25);
uniform float camo = 0.0;
uniform float surface_roughness = 0.94;
uniform bool canvas_cover = false;
uniform bool leather = false;
uniform bool bedroll = false;
uniform bool has_plate = false;
uniform sampler2D field_plate : source_color, filter_linear_mipmap, repeat_disable;
uniform mat4 cover_frame;
uniform vec2 flex = vec2(0.0);
uniform vec2 support = vec2(0.0);
uniform vec2 inhale = vec2(0.0);
varying float access_light;
uniform float use_bind_pos = 0.0;
varying vec3 wp;
varying vec3 wn;
varying mat3 obj_to_view;
float hash(vec3 p){p=fract(p*0.1031);p+=dot(p,p.yzx+33.33);return fract((p.x+p.y)*p.z);}
float noise(vec3 p){vec3 i=floor(p);vec3 f=fract(p);f=f*f*f*(f*(f*6.0-15.0)+10.0);
 return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x),mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x),f.y),
  mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x),mix(hash(i+vec3(0,1,1)),hash(i+vec3(1,1,1)),f.x),f.y),f.z);}
void vertex(){
 wp=mix(VERTEX,CUSTOM0.xyz,use_bind_pos);
 wn=normalize(NORMAL);
 obj_to_view=mat3(MODELVIEW_MATRIX);
 access_light=mix(1.0,CUSTOM0.w,use_bind_pos);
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
  float lag=0.22*(1.0-COLOR.a);
  float grip=smoothstep(lag,0.76+lag,effort);
  VERTEX+=CUSTOM1.xyz*(1.15*grip);
  // Leather bunches behind the knuckles as the fingers close.
  float joint=1.0-abs(2.0*COLOR.g-1.0);
  VERTEX+=NORMAL*0.0017*grip*joint*joint;
  NORMAL=normalize(NORMAL+CUSTOM2.xyz*grip);
  wn=NORMAL;
 }
}
void fragment(){
 vec3 colour=base_color*COLOR.r;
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
 colour*=mix(0.81,0.60,light_shirt)+mix(0.26,0.36,light_shirt)*fold+0.055*weave;
 // Broken, compressed folds in the drill fabric, with dusty high points.
 float fabric=max(camo,light_shirt);
 // At each bent elbow the fabric gathers diagonally on the upper arm.
 // A broad falloff keeps the torso clear of the folded sleeve pattern.
 bool left=wp.x>(wp.x>0.0 ? 0.705 : -0.7);
 vec3 elbow=wp.x>0.0 ? (left ? vec3(0.96,1.17,0.58) : vec3(0.52,1.24,0.02))
                    : (left ? vec3(-0.36,1.04,0.15) : vec3(-1.02,1.035,0.19));
 vec3 local=wp-elbow;
 float gather=(1.0-smoothstep(0.12,0.26,length(local)))*fabric;
 float pleat=local.y+0.28*local.z+0.19*local.x+0.051*fold;
 float roll=sin(148.0*pleat+sin(63.0*local.x)+0.65*sin(79.0*pleat));
 float valley=smoothstep(0.22,0.94,-roll);
 colour*=1.0+gather*(0.095*roll-0.17*valley);
 float crimp=noise(wp*vec3(38.0,108.0,51.0)+2.8*fold+0.48*ridge);
 float welt=smoothstep(0.27,0.74,crimp);
 colour*=1.0-0.15*crease+fabric*(0.092*welt+0.18*ridge-0.17);
 colour*=0.935+0.13*weave;
 if(bedroll){
  float strap=abs(abs(wp.z-0.835)-0.415);
  float band=1.0-smoothstep(0.029,0.038,strap);
  float stitch=1.0-smoothstep(0.002,0.006,abs(0.023-strap));
  float pleats=sin(52.0*wp.z+5.0*fold+3.0*wp.y);
  colour*=0.88+0.19*pleats+0.27*weave-0.23*valley;
  colour+=vec3(0.14,0.106,0.065)*stitch*(0.61+0.39*sin(480.0*wp.y));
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
   colour*=wp.x>0.0 ? vec3(0.24,0.27,0.33) : vec3(0.68,0.75,0.74);
  }
 }else if(has_plate){
  // Wrap small areas of the original drill and vest along the rest
  // coordinates. Mirrored repeats keep seams out of the tiling.
  vec2 st=vec2(wp.x*0.72+wp.z*0.69,-wp.y+wp.z*0.20);
  vec2 uv=1.0-abs(2.0*fract(st*vec2(5.6,3.5))-1.0);
  vec2 cloth=vec2(970.0,510.0)+uv*vec2(116.0,211.0);
  float vest=1.0-smoothstep(0.102,0.15,base_color.r);
  cloth=mix(cloth,vec2(203.0,594.0)+uv*vec2(132.0,153.0),vest);
  vec3 drill=texture(field_plate,cloth/vec2(1672.0,941.0)).rgb;
  vec2 bias=vec2(0.36*st.y+st.x,st.y-0.21*st.x);
  vec2 dart=1.0-abs(2.0*fract(bias*vec2(4.4,3.6)+0.42)-1.0);
  vec2 flap=vec2(762.0,611.0)+dart*vec2(94.0,179.0);
  drill=mix(drill,texture(field_plate,flap/vec2(1672.0,941.0)).rgb,0.38*fabric);
  colour=mix(colour,drill*(0.85+0.21*roll*gather),0.79*fabric+0.56*vest);
  // Preserve the light shirt against the commander's dark vest. Keep the
  // scanned folds, but pull the orange cast out of the sunlit cotton.
  if(light_shirt>0.0 && !leather && wp.x>0.0){
   float value=dot(colour,vec3(0.30,0.59,0.11));
   vec3 cotton=vec3(1.0,0.947,0.86)*(1.84*value+0.066*fold);
   colour=mix(colour,cotton,light_shirt*0.87);
  }
  colour*=1.0-0.19*gather*valley-0.12*crease;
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
   NORMAL=normalize(NORMAL-obj_to_view*grain*(0.31*resolved));
  }
 }
 NORMAL=normalize(NORMAL-obj_to_view*grain*(0.11*resolved));
 colour+=vec3(0.025,0.022,0.014)*smoothstep(0.52,0.85,blot)*max(0.0,wn.y);
 ALBEDO=colour;
 float fres=pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),2.8);
 float fire_side=smoothstep(-0.45,0.65,wn.x+wn.z*0.4);
 EMISSION=vec3(1.04,0.386,0.106)*(0.36+0.64*fire_side)*fres*smoothstep(-0.6,0.23,wn.y);
 if(has_plate){
  float fuzz=pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),1.8);
  EMISSION+=vec3(0.69,0.33,0.095)*fuzz*smoothstep(-0.12,0.58,wn.y+0.24*fire_side);
  // Warm bounce on the port jacket, keeping seams and elbow folds dark.
  if(camo>0.5 && wp.x<0.0 && !canvas_cover && !leather){
   float shoulder_light=smoothstep(-0.52,0.75,wn.y-0.46*wn.z+0.19*wn.x);
   ALBEDO*=1.11+0.24*shoulder_light;
   EMISSION+=colour*vec3(0.27,0.21,0.16)*shoulder_light*access_light;
  }
  if(leather){
   ALBEDO*=0.81+0.32*COLOR.r;
   EMISSION*=0.48+0.32*COLOR.r;
   EMISSION+=vec3(0.09,0.038,0.012)*COLOR.r*smoothstep(0.12,0.9,wn.y);
  }
 }
 ROUGHNESS=clamp(surface_roughness+0.045*(weave-0.5),0.0,1.0);
 if(leather && has_plate){ROUGHNESS-=0.21*smoothstep(0.47,0.9,COLOR.r)*weave;}
 SPECULAR=mix(0.24,0.14,light_shirt);
 RIM=mix(0.035,0.022,light_shirt);
 RIM_TINT=0.82;
 AO=mix(0.28,1.0,access_light);
 AO_LIGHT_AFFECT=0.36;
 ALBEDO*=0.72+0.28*access_light;
 EMISSION*=mix(0.25,1.0,access_light);
}"""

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
const SKIN_SHADER := """shader_type spatial;
uniform vec3 base_color : source_color = vec3(0.64,0.49,0.39);
uniform mat4 left_head;
uniform mat4 right_head;
uniform bool eye_surface = false;
uniform bool studio_face = false;
varying float skin_light;
uniform bool has_plate = false;
uniform sampler2D field_plate : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 tension = vec2(0.0);
uniform vec2 expression = vec2(0.0); // blink and horizontal gaze in millimetres
uniform float use_bind_pos = 0.0;
varying vec3 wp;
varying vec3 wn;
varying mat3 obj_to_view;
float hash(vec3 p){p=fract(p*0.1031);p+=dot(p,p.yzx+33.33);return fract((p.x+p.y)*p.z);}
float noise(vec3 p){vec3 i=floor(p);vec3 f=fract(p);f=f*f*f*(f*(f*6.0-15.0)+10.0);
 return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x),mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x),f.y),
  mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x),mix(hash(i+vec3(0,1,1)),hash(i+vec3(1,1,1)),f.x),f.y),f.z);}
void vertex(){
 wp=mix(VERTEX,CUSTOM0.xyz,use_bind_pos);
 wn=normalize(NORMAL);
 obj_to_view=mat3(MODELVIEW_MATRIX);
 skin_light=mix(1.0,CUSTOM0.w,use_bind_pos);
 if(studio_face){
  bool chief=wp.x>0.0;
  if(!chief && !eye_surface){
   VERTEX+=CUSTOM1.xyz*expression.x;
   NORMAL=normalize(NORMAL+CUSTOM2.xyz*expression.x);
   wn=NORMAL;
  }
  // Jaw release on exhale and a quick brow pinch before refocusing.
  // The motion is in the skull's frame, never in camera coordinates.
  mat4 frame=chief ? left_head : right_head;
  vec3 face=(frame*vec4(wp,1.0)).xyz;
  float front=smoothstep(0.042,0.069,face.z);
  float lower=smoothstep(0.071,0.082,-face.y)*(1.0-smoothstep(0.105,0.14,-face.y));
  float brow=exp(-pow(abs(face.y-0.006)*85.0,2.0))*(1.0-smoothstep(0.018,0.052,abs(face.x)));
  vec3 delta=vec3(0.0,-0.0019*lower*tension.x,-0.0011*lower*tension.x);
  if(!chief && !eye_surface){
   delta.y-=0.0024*brow*tension.y*(1.0+0.21*sign(face.x));
   delta.x-=face.x*0.044*brow*tension.y;
   delta.y+=0.0012*lower*tension.y*smoothstep(0.006,0.025,face.x);
  }
  VERTEX+=transpose(mat3(frame))*delta*front;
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
  ALBEDO*=1.0+0.045*(variation-0.5)*tissue;
  EMISSION+=vec3(0.46,0.147,0.046)*fres*(0.31+0.69*fire_side)*tissue;
 }
 AO=mix(0.43,1.0,skin_light);
 AO_LIGHT_AFFECT=0.24;
 ALBEDO*=mix(vec3(0.85,0.75,0.69),vec3(1.0),skin_light);
 EMISSION*=0.55+0.45*skin_light;
 float eye_filter=clamp(fwidth(mm.y)*0.52,0.35,1.45);
 if(eye_surface || (!commander && front>0.5 && abs(mm.y-eye_y*1000.0)<10.0 && abs(mm.x-32.0)<16.0)){
  // Both curved eye surfaces use one portrait-space aperture. The upper
  // lid sweeps over the iris, leaving a curved lash line at full closure.
  vec2 uv=mm-vec2(32.0,eye_y*1000.0);
  float arch=max(0.0,1.0-uv.x*uv.x/196.0);
  float low=-3.55*arch+0.11*uv.x;
  float high=low+(8.05-1.46*tension.y-0.34*abs(expression.y))*arch*(1.0-expression.x);
  float aa=eye_filter;
  float opening=smoothstep(-aa,aa,min(high-uv.y,uv.y-low))*(1.0-expression.x)*smoothstep(0.0,0.2,arch);
  if(eye_surface && opening<0.45){discard;}
  vec2 pupil=uv-vec2(sign(p.x)*expression.y,0.95+0.42*tension.y);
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
  ALBEDO=mix(skin,eye,opening)*(1.0-lash*0.52);
  vec2 sparkle=pupil-vec2(-1.3*sign(p.x),1.2);
  EMISSION=(vec3(0.59,0.52,0.39)*exp(-dot(sparkle,sparkle)/0.85)+eye*0.13)*opening;
  float meniscus=opening*(1.0-smoothstep(0.12,0.75+aa,abs(uv.y-low-0.52)));
  EMISSION+=vec3(0.16,0.105,0.064)*meniscus*arch;
  SPECULAR=0.08+0.16*opening;
  ROUGHNESS=0.74-0.38*opening-0.10*meniscus;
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

func _batch(frame: Node3D, mat: Material, tag := "") -> SurfaceTool:
	# Faceted custom geometry carries no UVs, so it batches apart from primitive meshes.
	var key := "%d:%d:%s" % [frame.get_instance_id(), mat.get_instance_id(), tag]
	if not _batches.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_batches[key] = {"st":st,"frame":frame,"mat":mat,"moving":{},"anatomy":false,"head":_fitting_head,"portrait":tag=="anatomy"}
	if _anatomy_active: _batches[key].anatomy = true
	return _batches[key].st

func _add(frame: Node3D, mesh: Mesh, xform: Transform3D, mat: Material, tag := "") -> void:
	_batch(frame,mat,tag).append_from(mesh,0,xform)

	if _running_bone > 0:
		var key := "%d:%d:%s" % [frame.get_instance_id(),mat.get_instance_id(),tag]
		for vertex in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			_batches[key].moving[(xform*vertex).snapped(Vector3.ONE*0.00001)] = _running_bone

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
	for component in positions+normals:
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

func _commit() -> void:
	var authored := _cover_authored_batches()
	var studio := {}
	var plate: ImageTexture
	if crew_rig != null and FileAccess.file_exists(PORTRAITS):
		var bytes := FileAccess.get_file_as_bytes(PORTRAITS)
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		digest.update(bytes)
		if digest.finish().hex_encode() == PORTRAIT_SHA:
			studio = JSON.parse_string(bytes.get_string_from_utf8())
			# One mip chain shared by both portraits and every garment. The
			# digest covers the packed plate, UVs and sculpt data as a unit.
			var image := Image.new()
			if image.load_png_from_buffer(Marshalls.base64_to_raw(studio.reference)) == OK:
				image.generate_mipmaps()
				plate = ImageTexture.create_from_image(image)
	for entry in _batches.values():
		var node := MeshInstance3D.new()
		var original: Mesh = entry.st.commit()
		node.mesh = original
		if not authored.is_empty():
			var role := "hull" if entry.frame == self else ("turret" if entry.frame == turret_root else ("barrel" if entry.frame == barrel else "crew"))
			node.mesh = _authored_cover_mesh(original,role,authored)
			if node.mesh != original:
				node.set_meta("blender_source_batch",_cover_batch_selector(original.surface_get_arrays(0)))
				authored_cover_batches += 1
		node.material_override = entry.mat
		entry.frame.add_child(node)
		# Add runtime skin weights after matching the unchanged Blender buffers.
		# Working if all authored batches still match and the rest pose is exact.
		var rig: Skeleton3D = crew_rig if entry.anatomy else running_rig
		if rig != null and (entry.anatomy or not entry.moving.is_empty()):
			var arrays: Array = node.mesh.surface_get_arrays(0)
			var source: PackedVector3Array = original.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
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
			var pose_delta := PackedFloat32Array()
			if entry.mat == _gloves or entry.portrait:
				var key := "face" if entry.portrait else "glove"
				var sculpt: Dictionary = studio.get(key,{})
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
				# Seat the lid folds in the face, rather than outlining a blink.
				var lids: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				for i in lids.size():
					if lids[i].x < 0.0 and lids[i].distance_to(_loader_portrait.origin) < 0.10:
						lids[i] -= _loader_portrait.basis.z*0.019
				arrays[Mesh.ARRAY_VERTEX] = lids
			if entry.anatomy and plate != null:
				_fit_cast(arrays,source,entry.head,entry.mat==_gloves)
			var bones := PackedInt32Array()
			var weights := PackedFloat32Array()
			var bind_pos := PackedFloat32Array()
			var access := PackedByteArray()
			if entry.anatomy:
				bind_pos.resize(source.size()*4)
				if studio.has("relief"): access = _crew_relief(arrays,studio.relief)
			var idx := 0
			for point in source:
				if entry.anatomy:
					var person := 0 if point.x > 0.0 else 1
					# Faces, goggles and headsets turn as one rigid piece. Only the
					# soft neck and shoulders blend between the two poses.
					var blend := Vector2.ONE if entry.head else crew_weights(point,person)
					bones.append_array(PackedInt32Array([0,1+person*2,2+person*2,0]))
					weights.append_array(PackedFloat32Array([1.0-blend.x,blend.x*(1.0-blend.y),blend.x*blend.y,0.0]))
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
			var skinned := ArrayMesh.new()
			skinned.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},surface_flags)
			node.mesh = skinned
			if not entry.anatomy and _space_shoes(arrays,bones):
				# Keep the original stationary mesh when leaving the cover.
				var moving := ArrayMesh.new()
				moving.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},surface_flags)
				_cover_panels.append({"node":node,"original":skinned,"rounded":moving})
				node.mesh = moving
			node.skin = rig.create_skin_from_rest_transforms()
			node.skeleton = node.get_path_to(rig)
			node.extra_cull_margin = 0.08 if entry.anatomy else 8.0
	_batches.clear()
	_shoe_rebind.clear()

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
func _fit_cast(arrays: Array, bind: PackedVector3Array, rigid_head: bool, glove: bool) -> void:
	# Packed arrays alias the bind stream on the Blender batches.
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var turns := [Basis.from_euler(Vector3(0.105,0.15,-0.035)), Basis.from_euler(Vector3(0.15,-0.048,-0.09))]
	for i in vertices.size():
		var p := bind[i]
		var person := 0 if p.x>0.0 else 1
		var neck: Vector3 = CREW_NECKS[person]
		var head := 1.0 if rigid_head else crew_weights(p,person).y
		var tilt: Basis = turns[person]
		var reach := vertices[i]-neck
		var high := Vector3(0.01,0.026,-0.006) if person==0 else Vector3(-0.025,0.059,-0.034)
		var crown: Vector3 = neck+high+tilt*reach*1.085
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
	return _gesture(t,1.34,1.63,1.68,2.05)-0.43*_gesture(t,1.86,2.12,2.18,2.59) \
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
	# Offset intentions, with a short eye lead and slower transfer of weight.
	# Every channel derives from the cover clock, including blink and recovery.
	var watch := fposmod(time,13.7)
	var look := fposmod(time,11.4)
	# Catch the rise in the leading hand, transfer the weight across the
	# shoulders, then ease off. Each man changes his grip on his own clock.
	var catch := absf(road_impulse(time+0.08))
	var brace := absf(road_impulse(time-0.11))
	var first := _gesture(watch,3.57,3.88,4.02,4.49)+0.58*_gesture(watch,10.44,10.82,10.95,11.52)+0.16*_gesture(watch,4.47,4.64,4.67,4.96)
	var second := _gesture(watch,7.49,7.91,8.13,8.56)+0.63*_gesture(watch,3.71,4.06,4.27,4.80)
	_gloves.set_shader_parameter("flex",Vector2(first,second) + Vector2((1.0-first)*0.82*catch,(1.0-second)*0.64*brace))
	var push := _gesture(look,2.19,2.69,3.18,4.26)+0.61*_gesture(look,8.02,8.47,8.91,9.58)
	var rest := _gesture(look,5.48,5.94,6.22,7.17)+0.44*_gesture(look,2.67,3.19,3.62,4.63)
	_gloves.set_shader_parameter("support",Vector2(push,rest) + Vector2((1.0-push)*0.67*brace,(1.0-rest)*0.72*catch))
	var scan := _gesture(watch,0.69,1.29,3.19,4.17)
	var across := _gesture(watch,6.31,6.98,8.31,9.49)
	var return_look := _gesture(look,8.16,8.52,9.18,9.97)
	var lift := _gesture(look,2.31,3.23,5.76,6.79)+0.37*return_look
	var turn := _gesture(look,2.22,2.91,5.61,6.32)-0.36*return_look
	var settle := _gesture(look,3.08,3.27,3.30,3.71)
	var blink := _gesture(look,2.16,2.23,2.26,2.38)+_gesture(look,4.52,4.58,4.61,4.75)+_gesture(look,9.65,9.73,9.75,9.88)
	# Eyes acquire the new point first. The brow tightens only after the
	# head arrives, then releases as he shifts his weight back.
	var focus := _gesture(look,2.86,3.39,4.09,4.57)+0.61*_gesture(look,4.76,4.98,5.35,6.08)
	# Counter-rotate as the neck takes over, with a shorter lead on the
	# smaller return. The fixation remains steady through the weight shift.
	var gaze := -2.55*(_gesture(look,2.02,2.14,5.48,5.58)-turn)
	gaze += 1.34*_gesture(look,4.04,4.12,5.42,5.56)+1.48*_gesture(look,8.03,8.11,9.08,9.21)
	gaze += 0.62*_gesture(look,3.28,3.34,3.53,3.72)-0.46*_gesture(look,6.22,6.31,6.39,6.72)
	# A brief check down and back breaks the regular scan without moving
	# the hands off their contacts. The eyes lead, then hold through the nod.
	var check_time := fposmod(time,23.6)
	var down := _gesture(check_time,10.79,11.32,11.93,12.74)
	var glance_back := _gesture(check_time,14.53,14.97,15.66,16.39)
	gaze += 0.86*_gesture(check_time,10.65,10.76,11.78,11.92)-0.52*down
	blink = maxf(blink,_gesture(check_time,11.81,11.87,11.90,12.03))
	var release := _gesture(look,3.28,3.93,4.12,4.66)+0.56*_gesture(watch,7.96,8.41,8.62,9.53)
	for eye in _eyes:
		eye.set_shader_parameter("expression",Vector2(blink,gaze))
		eye.set_shader_parameter("tension",Vector2(release,focus))
	var breathing := Vector2.ZERO
	for person in 2:
		var commander := person == 0
		var phase := 0.0 if commander else 1.7
		var settle_lag := road_impulse(time-(0.14 if commander else 0.09))
		var shoulder := settle_lag-road_impulse(time)
		var bank := road_bank(time)
		var weight := road_bank(time-(0.19 if commander else 0.11))
		var sway := weight-bank
		# An elbow yields on the loaded side, followed by a smaller counter-lean.
		var lean := first-second if commander else rest-push
		# The commander dips his chin, then the other man acknowledges him.
		# A separate clock lets this exchange move through the longer holds.
		var beat := fposmod(time,17.8)
		var nod_at := beat if commander else beat-0.79
		var answer := _gesture(nod_at,6.82,7.07,7.10,7.47)-0.21*_gesture(nod_at,7.32,7.52,7.55,7.88)
		var ease_back := _gesture(nod_at,6.93,7.34,7.48,8.25)
		var cycle := time*(1.42 if commander else 1.76)+phase
		cycle += 0.18*sin(time*0.84)-0.41*(scan if commander else lift)
		var breath := sin(cycle)-sin(phase)+0.17*(sin(2.0*cycle)-sin(2.0*phase))
		breathing[person] = breath
		var follow := _gesture(watch,1.12,1.46,1.58,2.18) if commander else _gesture(look,2.78,3.15,3.28,3.85)
		var shift := _gesture(watch,0.89,1.87,3.50,4.64)-0.65*_gesture(watch,6.60,7.53,8.52,10.02) if commander else -_gesture(look,2.58,3.62,5.98,7.04)
		var glance := 0.30*scan-0.19*across+0.033*follow-0.027*shift if commander else -0.37*turn-0.025*follow+0.04*focus
		var pitch := -0.078*scan+0.055*across+0.036*release if commander else 0.232*lift+0.026*settle-0.034*focus
		pitch += 0.032*(road_impulse(time-0.24)-settle_lag)
		var nod := 0.012*(sin(time*1.09+phase)-sin(phase))-0.012*breath
		nod -= answer*(0.088 if commander else 0.064)
		nod -= 0.034*glance_back if commander else 0.093*down
		glance += -0.14*glance_back if commander else 0.084*down
		glance += (0.076 if commander else -0.095)*_gesture(beat,6.42,6.76,7.95,8.56)
		# A short, delayed recovery lets the chin settle independently of the chest.
		nod += 0.019*(road_impulse(time-0.33)-road_impulse(time-0.22))
		var body := 1+person*2
		var offset := Vector3(0.017*shift+0.004*shoulder,breath*0.006-0.007*shift-0.009*follow+0.016*shoulder,0.014*shift+0.004*breath)
		offset += Vector3(0.007*lean,-0.006*lean*lean,-0.004*lean)
		offset += Vector3(0.0,-0.008,0.011)*ease_back
		offset += Vector3(-0.009,0.004,0.006)*glance_back if commander else Vector3(0.006,-0.014,-0.009)*down
		if not commander:
			# Settle over planted wrists between glances, easing from rest.
			var tuck := smoothstep(0.12,1.19,time)*(1.0-0.79*lift)
			offset += Vector3(-0.008,0.024,-0.012)*lift
			offset += Vector3(0.082,-0.103,-0.055)*tuck
			pitch -= 0.31*tuck
			glance -= 0.29*tuck
		else:
			var brace_in := smoothstep(0.0,1.02,time)*(1.0-0.58*scan)
			offset += Vector3(0.014,0.024,-0.026)*brace_in
			pitch -= 0.20*brace_in
		# The chest yields into the roll, the neck steadies the gaze.
		# Leave hands at their weighted anchors throughout the transfer.
		offset.x -= (0.021 if commander else 0.014)*sway
		offset.y -= (0.009 if commander else -0.009)*bank
		var counter := 0.046*sway-0.016*weight
		nod += 0.027*(road_impulse(time-0.29)-road_impulse(time-0.12))
		crew_rig.set_bone_pose_position(body,CREW_HIPS[person]+offset)
		# Lead with the shoulders and let the eyes come up first.
		var bow := -0.115*smoothstep(0.0,1.22,time)*(1.0-0.85*lift)*float(person)
		crew_rig.set_bone_pose_rotation(body,Quaternion.from_euler(Vector3(bow+0.014*breath-0.022*shift+0.018*shoulder,0.078*shift,counter+0.031*shift-0.014*settle_lag+0.024*lean)))
		crew_rig.set_bone_pose_rotation(body+1,Quaternion.from_euler(Vector3(pitch+nod,glance,-0.16*glance-0.024*shift-0.116*lift*float(person)+0.015*follow-0.61*counter-0.015*bank)))

	for cloth in _uniforms:
		cloth.set_shader_parameter("inhale",breathing)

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
func _bevel_plate(frame: Node3D, profile: Array, x0: float, x1: float, mat: Material) -> void:
	var outline := PackedVector2Array(profile)
	var centre := Vector2.ZERO
	for p in outline:
		centre += p
	centre /= outline.size()
	var inset := PackedVector2Array()
	for p in outline:
		inset.append(p.move_toward(centre,0.014))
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
		_quad(st,a+Vector3(x0+0.014,0,0),b+Vector3(x0+0.014,0,0),b+Vector3(x1-0.014,0,0),a+Vector3(x1-0.014,0,0),outward)
		for side in [x0,x1]:
			var sign_at := -1.0 if side == x0 else 1.0
			var edge := Vector3(side-sign_at*0.014,0,0)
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
const TREAD_SHADER := """shader_type spatial;
uniform bool rubber = false;
uniform bool has_finish = false;
uniform sampler2D varnish : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
varying float across;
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
void vertex(){across=VERTEX.x+CUSTOM0.r;}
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
  vec2 tile=1.0-abs(2.0*fract(p*vec2(0.081,0.092))-1.0);
  vec3 clay=texture(varnish,vec2(0.015,0.515)+tile*vec2(0.97,0.47)).rgb;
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
  EMISSION=vec3(0.093,0.042,0.023)*gloss*(1.0-lip)*(1.0-occlusion);
 }
}"""
static var _shared_tread_shader: Shader
var _coats: Array[ShaderMaterial] = []
var baked_coats := 0
var _cover_trim: Array[Dictionary] = []
var _cover_panels: Array[Dictionary] = []

var _blanket: MeshInstance3D
var _link_edges: MeshInstance3D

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
	edges.mesh = st.commit()
	var steel := material(Color.WHITE,0.8,0.46)
	steel.vertex_color_use_as_albedo = true
	edges.material_override = steel
	add_child(edges)
	edges.skin = running_rig.create_skin_from_rest_transforms()
	edges.skeleton = edges.get_path_to(running_rig)
	return edges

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

# The cover's panes reflect the same painted sky as the backdrop. Two
# reflections at different depths slide past one another as the body rocks.
const COVER_GLASS := """shader_type spatial;
uniform sampler2D sky_plate : source_color, filter_linear_mipmap, repeat_disable;
uniform float drift = 0.0;
uniform bool hero = false;
uniform vec3 pane_normal;
void fragment(){
 // Each BoxMesh face occupies one tile of Godot's 3 by 2 atlas.
 vec2 p=fract(UV*vec2(3.0,2.0))*2.0-1.0;
 vec2 edge=abs(p)-vec2(0.88,0.84);
 float d=length(max(edge,vec2(0.0)))+min(max(edge.x,edge.y),0.0)-0.085;
 float aa=clamp(fwidth(d),0.006,0.12);
 float opening=1.0-smoothstep(-aa,aa,d);
 if(hero){
  // The narrow sides of the pane are black enamel, never another reflection.
  opening*=smoothstep(0.06,0.28,abs(dot(NORMAL,mat3(VIEW_MATRIX)*mat3(MODEL_MATRIX)*pane_normal)));
 }
 vec3 ray=reflect(-VIEW,NORMAL);
 vec2 view=ray.xy*vec2(0.29,-0.55);
 // Late-eighties cover art: smoked, almost opaque glass behind a
 // blackened metal lip. The sky is reflected, never a luminous overlay.
 vec2 q=p;
 vec2 disc=q*vec2(1.375,1.0);
 float r=length(disc);
 float f=clamp(fwidth(r),0.004,0.15);
 float lens=hero ? 1.0-smoothstep(0.665-f,0.665+f,r) : 0.0;
 float surround=hero ? 1.0-smoothstep(0.838-f,0.838+f,r) : 0.0;
 float fine=1.0-smoothstep(0.025,0.105,length(fwidth(p)));
 vec2 sky=vec2(0.68,0.44)+p*vec2(0.17,0.22)+view*0.53;
 sky+=vec2(0.035*sin(0.39*drift),0.047*sin(0.31*drift+0.7*p.x));
 vec3 smoke=texture(sky_plate,sky).rgb;
 vec3 curved=texture(sky_plate,sky+disc*(0.22-0.105*r*r)-view*0.29).rgb;
 float fleck=texture(sky_plate,vec2(0.52,0.43)+p*vec2(0.31,0.24)).g;
 float top=1.0-smoothstep(-0.45,0.19,q.y+0.18*q.x);
 float ledge=1.0-smoothstep(0.53,0.98,-p.y);
 float seal=smoothstep(0.0,0.25,-d);
 float rim=exp(-abs(r-0.806)*68.0)+0.57*exp(-abs(r-0.696)*94.0);
 float sweep=clamp(0.49+dot(disc/max(r,0.001),vec2(0.54,-0.69)),0.0,1.0);
 vec3 frame=vec3(0.079,0.073,0.061)*(0.8+0.58*fleck);
 frame+=vec3(0.31,0.272,0.214)*rim*(0.28+0.72*sweep);
 frame*=1.0-0.69*exp(-abs(r-0.746)*112.0)*fine;
 float slot=min(abs(disc.x),abs(disc.y));
 frame*=1.0-0.83*(1.0-smoothstep(0.017,0.026,slot))*smoothstep(0.72,0.75,r)*fine;
 float band=disc.y+0.14*disc.x-0.24*r*r+view.y*1.1;
 vec3 glass=mix(vec3(0.039,0.043,0.044),vec3(0.116,0.151,0.152),top);
 glass+=smoke*vec3(0.22,0.195,0.158)*(0.21+0.79*top);
 vec3 mineral=mix(vec3(0.032,0.029,0.028),vec3(0.144,0.109,0.071),smoothstep(0.03,0.56,band));
 mineral+=curved*vec3(0.50,0.54,0.48)*(1.0-smoothstep(-0.38,0.01,band));
 mineral+=vec3(0.156,0.184,0.21)*smoothstep(0.125,0.62,-band);
 mineral+=vec3(0.43,0.253,0.10)*exp(-abs(band+0.16+curved.g*0.13)*22.0);
 mineral*=1.0-0.72*smoothstep(0.47,0.69,r);
 vec2 glint=(disc-vec2(-0.145,-0.33)+view*0.42);
 glint.x+=0.54*glint.y;
 mineral+=vec3(0.99,0.84,0.60)*exp(-dot(glint,glint*vec2(96.0,580.0)));
 mineral+=vec3(0.31,0.185,0.068)*exp(-abs(r-0.623)*66.0)*(1.0-sweep);
 vec3 coat=mix(glass,frame,surround);
 coat=mix(coat,mineral,lens);
 coat+=vec3(0.07,0.085,0.092)*exp(-abs(q.x+q.y*0.28+0.59)*14.0)*top;
 coat+=vec3(0.42,0.36,0.22)*smoothstep(0.63,0.96,p.y)*fleck*fine;
 coat+=vec3(0.37,0.38,0.33)*exp(-abs(d+0.036)*118.0)*smoothstep(-0.1,0.74,p.y-p.x)*fine;
 float lip=exp(-abs(d-0.043)*42.0)*(0.48+0.92*fleck);
 float inset=opening*(0.42+0.58*seal)*(0.52+0.48*ledge);
 // Perturb the highlight around the glass dome and the stepped rim.
 vec3 dx=dFdx(VERTEX),dy=dFdy(VERTEX);
 vec3 tx=cross(dy,NORMAL),ty=cross(NORMAL,dx);
 float area=dot(dx,tx);
 float h=0.00085*rim*fine;
 vec3 slope=(tx*dFdx(h)+ty*dFdy(h))*sign(area)/max(abs(area),0.000001);
 NORMAL=normalize(NORMAL-clamp(slope,vec3(-0.36),vec3(0.36))*inset);
 ALBEDO=mix(vec3(0.042,0.039,0.032)+lip*vec3(0.19,0.16,0.12),vec3(0.009,0.012,0.013),opening);
 ALBEDO+=vec3(0.085,0.077,0.062)*(surround-lens)*inset;
 AO=0.52+0.48*inset;
 EMISSION=coat*inset*(hero ? 1.0 : 0.61);
 ROUGHNESS=mix(0.62,0.23,opening)+0.29*(surround-lens);
 METALLIC=0.32+0.29*(surround-lens);
 SPECULAR=0.16;
}"""
var _panes: Array[ShaderMaterial] = []
var _cover_lens: MeshInstance3D
var _cover_fittings: Node3D
var _cover_aprons: Node3D
var _roof_portrait: Node3D
var _portrait_trim: Node3D

# Menu-only glass insert. Smooth normals across the curved face, separate
# rings for the lip and bevel. Share the parent pane's reflection space.
func _lens_insert(parent: MeshInstance3D, pane: ShaderMaterial, frame: Transform3D) -> MeshInstance3D:
	const STEPS := 64
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := [Vector2(0,0.005)]
	for i in range(1,11):
		var t := i/10.0
		rings.append(Vector2(0.665*t,0.005-0.003*t*t))
	rings.append_array([Vector2(0.681,0.006),Vector2(0.704,0.0075),
		Vector2(0.796,0.0075),Vector2(0.828,0.005),Vector2(0.838,-0.001)])
	for i in range(1,rings.size()):
		var step: Vector2 = rings[i]-rings[i-1]
		var slope := -step.y/(0.08*step.x)
		for j in STEPS:
			for k in ([0,1,2] if i==1 else [0,1,2,0,2,3]):
				var angle := TAU*(j+int(k>=2))/STEPS
				var dir := Vector2.from_angle(angle)
				var ring: Vector2 = rings[i if k==1 or k==2 else i-1]
				var p := dir*ring.x
				var n := 0.006*ring.x/(0.08*0.665*0.665) if i<=10 else slope
				st.set_normal(frame.basis*Vector3(-dir.x*n,-dir.y*n,-1).normalized())
				st.set_uv((Vector2(p.x/1.375,p.y)*0.5+Vector2.ONE*0.5)/Vector2(3,2))
				st.add_vertex(frame*Vector3(-p.x*0.08,-p.y*0.08,-ring.y))
	st.index()
	var insert := MeshInstance3D.new()
	insert.name = "SmokedGlass"
	insert.mesh = st.commit()
	insert.material_override = pane
	parent.add_child(insert)
	return insert

func _dress_glass(node: MeshInstance3D, sky: Texture2D) -> void:
	var pane := ShaderMaterial.new()
	if _panes.is_empty():
		pane.shader = Shader.new()
		pane.shader.code = COVER_GLASS
	else:
		pane.shader = _panes[0].shader
	pane.set_shader_parameter("hero",node.material_override.get_meta("cover_pane"))
	pane.set_shader_parameter("sky_plate",sky)
	pane.set_shader_parameter("pane_normal",node.material_override.get_meta("pane_normal",Vector3.FORWARD))
	pane.set_shader_parameter("drift",0.0 if is_nan(_last_cover_time) else _last_cover_time)
	if node.material_override.has_meta("glass_frame"):
		_cover_lens = _lens_insert(node,pane,node.material_override.get_meta("glass_frame"))
	_panes.append(pane)
	_cover_trim.append({"node":node,"original":node.material_override,"oxide":pane})

func _prepare_trim(node: MeshInstance3D, surface: StandardMaterial3D) -> void:
	if surface.has_meta("cover_ink"):
		# Keep the box-art insignia legible without catching a white specular flash.
		var faded := material(Color("89704b"),0.97)
		faded.metallic_specular = 0.08
		_cover_trim.append({"node":node,"original":surface,"oxide":faded})
		return
	# Preserve transparent, emissive and coloured details. Only dull, neutral
	# fittings get a dark oxide version of the same finish as the bodywork.
	if node.skin != null or surface.emission_enabled or surface.albedo_texture != null: return
	if surface.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED: return
	var crew_trim := node.get_parent()==crew or node.get_parent()==_roof_portrait
	if surface.roughness < 0.3 or surface.albedo_color.v < (0.069 if crew_trim else 0.09): return
	if surface.albedo_color.s > 0.36 or surface.albedo_color.v > 0.62: return
	var oxide := paint_material(surface.albedo_color,1.0,0.65,0.14)
	if surface.has_meta("side_studs") and node.get_parent()==turret_root:
		var data := node.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		for i in vertices.size():
			if vertices[i].z < -1.9: vertices[i].z += 0.80
		data[Mesh.ARRAY_VERTEX] = vertices
		var moved := ArrayMesh.new()
		moved.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
		_cover_panels.append({"node":node,"original":node.mesh,"rounded":moved})
	oxide.set_shader_parameter("trim",true)
	oxide.set_shader_parameter("blued",surface.has_meta("blued"))
	if surface.has_meta("casing_space"):
		oxide.set_shader_parameter("casing",true)
		oxide.set_shader_parameter("casing_space",surface.get_meta("casing_space"))
	oxide.set_shader_parameter("rigid_local",true)
	_coats.append(oxide)
	_cover_trim.append({"node":node,"original":surface,"oxide":oxide})

# Refit the two front volumes of the rounded cover mesh. The front ridge
# projects furthest near the centre, then sweeps back to the side rails.
# Work on the dressed arrays only, preserving the indexed bevels and AO.
func _sweep_portrait(arrays: Array) -> void:
	var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var points := source.duplicate()
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in source.size():
		var p := source[i]
		if p.z > -1.84: continue
		var outer := (absf(p.x)-0.55)/1.15
		var crown := (p.y-0.37)/0.38
		var bottom := clampf((p.z+2.30)/0.34,0.0,1.0)
		# Flare out at the leading crease, then turn back under the roof.
		# Keep the top width fixed so the return meets the long side rail.
		var flare := 0.264*(1.0-crown)-0.43*bottom
		# The illuminated face ends in a diagonal against the dark prow.
		var throat := 0.067-0.135*crown if p.x>0.0 else 0.23
		points[i].x += signf(p.x)*(outer*flare-throat*(1.0-outer))
		points[i].y -= 0.274*(1.0-crown)-0.322*bottom
		points[i].z += 0.97*outer+0.152*crown-0.062*bottom
	# Transport each split normal by the change in its incident faces.
	# Area weighting keeps the broad planes flat at narrow rolled edges.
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
	var slope := Vector3(1.0,2.23,0.72)
	const CUT := 1.389
	for t in range(0,indices.size(),3):
		var triangle := indices.slice(t,t+3)
		var plane := Vector3(signf(points[triangle[0]].x)*slope.x,slope.y,slope.z)
		var d := PackedFloat32Array()
		for j in triangle:
			d.append(plane.dot(points[j])-CUT+2.4*slope.z)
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
			points[j].z += 0.83*(CUT-2.4*slope.z-plane.dot(points[j]))
		normals[j] = (normals[j]+plane*(0.83*normals[j].z/(1.0-0.83*plane.z))).normalized()
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = faces

func set_cover_finish(art: Dictionary) -> void:
	if not cover_detail: return
	if not art.is_empty() and _coats.is_empty():
		for node in find_children("*","MeshInstance3D",true,false):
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
			var key := _cover_batch_selector(arrays)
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
			if art.edges.has(key) and mat == turret_paint and node.mesh.get_aabb().position.z < -2.3:
				_sweep_portrait(arrays)
				_fold_portrait(arrays)
			var coated := ArrayMesh.new()
			coated.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			_cover_panels.append({"node":node,"original":node.mesh,"rounded":coated})
			baked_coats += 1
	if not art.is_empty() and _blanket == null: _blanket = _stowed_canvas()
	if _blanket != null: _blanket.visible = not art.is_empty()
	if _cover_lens != null: _cover_lens.visible = not art.is_empty()
	if _cover_fittings != null: _cover_fittings.visible = not art.is_empty()
	if _cover_aprons != null: _cover_aprons.visible = not art.is_empty()
	if _roof_portrait != null:
		# Match the painted diagonal as one rigid graphic, preserving the
		# Blender batches, optical inset and original hand contacts.
		var pivot := Vector3(0.75,1.24,-0.33)
		var lean := Basis(Vector3.BACK,0.204 if not art.is_empty() else 0.0)
		_roof_portrait.transform = Transform3D(lean,pivot-lean*pivot)
		_portrait_trim.visible = not art.is_empty()
	if not art.is_empty() and _link_edges == null and not _shoe_path.is_empty():
		_link_edges = _track_edges()
	if _link_edges != null: _link_edges.visible = not art.is_empty()
	for panel in _cover_panels:
		panel.node.mesh = panel.original if art.is_empty() else panel.rounded
	for item in _cover_trim:
		item.node.material_override = item.original if art.is_empty() else item.oxide
		if item.original.has_meta("roof_return"):
			item.node.scale.z = 1.0 if art.is_empty() else 0.56
	for mat in _coats:
		mat.set_shader_parameter("has_finish",not art.is_empty())
		mat.set_shader_parameter("varnish",art.get("surface"))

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
	edge_paint.set_meta("roof_return",true)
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
	sphere(t,0.3,Vector3(1.0,1.15,0.8),Vector3(0.98,1.38,0.86),material(Color("1c1d19"),0.95))
	for i in range(6):
		var a := TAU*i/6.0+0.3
		box(t,Vector3(0.13,0.09,0.05),Vector3(0.75+cos(a)*0.43,0.91,0.45+sin(a)*0.43),glass,Vector3(0,-a+PI/2,0))
	cylinder(t,0.4,0.08,Vector3(-0.7,0.81,0.1),turret_paint,Vector3.ZERO,16)
	box(t,Vector3(0.74,0.05,0.5),Vector3(-0.7,1.02,0.52),turret_paint,Vector3(1.0,0,0))
	if cover_detail and not has_meta("cover_export_source"):
		_dress_roof()
	_loader_weapon(t)
	# Antenna mount and crosswind sensor mast.
	cylinder(t,0.03,0.5,Vector3(1.0,1.02,1.42),metal,Vector3.ZERO,6)
	cylinder(t,0.025,0.5,Vector3(0,1.02,1.4),metal,Vector3.ZERO,6)
	box(t,Vector3(0.06,0.06,0.26),Vector3(0,1.27,1.4),metal)

func _rolled_aprons() -> void:
	_cover_aprons = Node3D.new()
	_cover_aprons.visible = false
	add_child(_cover_aprons)
	var skin := paint_material(Color("a09584"),0.0,1.5,0.63)
	skin.set_shader_parameter("rigid_local",true)
	var seam := material(Color("181610"),0.9)
	var worn := material(Color("625845"),0.68,0.14)
	# A single broad, shallow brow. The flat catchlight between the lamps
	# replaces the thin pipe-like contour, with a folded lip in shadow.
	var brow := [Vector2(NOSE+0.58,1.367),Vector2(NOSE+0.17,1.36),
		Vector2(NOSE-0.037,1.325),Vector2(NOSE-0.082,1.229),
		Vector2(NOSE-0.084,1.173),Vector2(NOSE+0.008,1.154),
		Vector2(NOSE+0.52,1.18)]
	extrude_x(_cover_aprons,brow,-0.708,0.708,skin)
	extrude_x(_cover_aprons,[Vector2(NOSE-0.05,1.19),Vector2(NOSE-0.05,1.165),
		Vector2(NOSE+0.09,1.14),Vector2(NOSE+0.11,1.18)],-0.71,0.71,seam)
	# A quarter-round crown, folded lower return and a dark break in between.
	# The broad shadow under the brow is a folded plane, with a
	# narrow rim that turns under the belly before reaching the tracks.
	var earth := paint_material(Color("35312d"),0.0,1.24,0.54)
	earth.set_shader_parameter("rigid_local",true)
	earth.set_shader_parameter("lower_plate",true)
	extrude_x(_cover_aprons,[Vector2(NOSE+0.015,1.164),Vector2(NOSE+0.253,0.68),
		Vector2(NOSE+0.364,0.572),Vector2(NOSE+0.63,0.482),
		Vector2(NOSE+0.76,0.548),Vector2(NOSE+0.24,1.198)],-1.075,1.075,earth)
	var profile := [Vector2(NOSE+0.42,1.35)]
	for step in 9:
		var a := step*PI/16.0
		profile.append(Vector2(NOSE+0.193-0.251*sin(a),1.202+0.195*cos(a)))
	profile.append_array([Vector2(NOSE-0.045,1.14),Vector2(NOSE+0.12,1.14)])
	for side in [-1.0,1.0]:
		var x: float = 1.439*side
		# Rolled outer return down to the angled skirt.
		var lip: float = side*1.798
		extrude_x(_cover_aprons,[Vector2(NOSE+0.016,1.29),Vector2(NOSE+0.015,1.02),
			Vector2(NOSE+0.15,0.86),Vector2(NOSE+0.39,0.89),
			Vector2(NOSE+0.4,1.35),Vector2(NOSE+0.19,1.39)],lip-0.031,lip+0.031,skin)
		cylinder(_cover_aprons,0.025,0.27,Vector3(lip,1.155,NOSE+0.007),seam)
		for height in [1.06,1.24]:
			cylinder(_cover_aprons,0.033,0.056,Vector3(lip,height,NOSE+0.007),worn)
		extrude_x(_cover_aprons,profile,x-0.355,x+0.355,skin)
		extrude_x(_cover_aprons,[Vector2(NOSE-0.042,1.126),Vector2(NOSE+0.011,0.934),
			Vector2(NOSE+0.095,0.946),Vector2(NOSE+0.095,1.126)],x-0.346,x+0.346,skin)
		box(_cover_aprons,Vector3(0.693,0.017,0.032),Vector3(x,1.133,NOSE-0.021),seam)
		for j in 6:
			cylinder(_cover_aprons,0.012,0.014,Vector3(x-0.26+0.104*j,1.206,NOSE-0.058),worn,Vector3(PI/2,0,0),8)

# Separate cover-only batches keep the original Blender topology and AO bindings intact.
func _canvas_stow() -> Transform3D:
	var turn := Basis(Vector3.UP,PI/2)
	return Transform3D(turn,Vector3(0.68,0.68,1.82)-turn*Vector3(1.65,0.87,0.835))

# The two circles and triangle belong on one uninterrupted dark field.
# The middle rail bends outward and then back to the sloping front stay.
func _cover_side(f: Node3D, enamel: Material, recess: Material) -> void:
	var band := material(Color("302315"),0.60,0.22)
	band.metallic_specular = 0.33
	var edge := material(Color("362819"),0.61,0.27)
	extrude_x(f,[Vector2(-0.58,0.817),Vector2(-0.24,0.207),
		Vector2(1.366,0.135),Vector2(1.385,0.735),Vector2(0.32,0.821)],1.493,1.813,enamel)
	extrude_x(f,[Vector2(1.385,0.733),Vector2(1.366,0.137),
		Vector2(2.13,0.146),Vector2(2.15,0.716),Vector2(2.04,0.738)],1.505,1.814,enamel)
	# Two bends along the return: a shallow tip at the front and a
	# deeper belly below the marked bin. Seat each tab on its own facet.
	var rim := [Vector3(1.83,0.072,-0.6),Vector3(1.883,0.018,-0.15),
		Vector3(1.928,-0.024,0.39),Vector3(1.941,-0.017,1.38),Vector3(1.94,0.012,2.10)]
	var root := [Vector3(1.75,0.24,-0.60),Vector3(1.778,0.21,-0.15),
		Vector3(1.786,0.194,0.39),Vector3(1.79,0.182,1.38),Vector3(1.79,0.198,2.10)]
	for j in range(1,rim.size()):
		var a: Vector3 = rim[j-1]
		var b: Vector3 = rim[j]
		var c: Vector3 = root[j-1]
		var d: Vector3 = root[j]
		loft(f,[Vector3(1.59,a.y,a.z),a,b,Vector3(1.59,b.y,b.z)],
			[Vector3(1.59,c.y,c.z),c,d,Vector3(1.59,d.y,d.z)],enamel)
		_limb(f,a,b,0.009,recess)
		for u in [0.24,0.76]:
			if j==1 and u<0.5: continue
			var seat := a.lerp(b,u).lerp(c.lerp(d,u),0.16)
			var tip := seat+Vector3(0.023,-0.004,0)
			box(f,Vector3(0.048,0.024,0.057),seat,band,Vector3(0,0,-0.65))
			_limb(f,tip,seat+Vector3(-0.011,0.037,0),0.008,recess)
			cylinder(f,0.012,0.02,tip,edge,Vector3(0,0,PI/2),8)
	# The dark recessed sill ties both boxes into one silhouette.
	# Keep the sill behind the bevel along its entire length.
	extrude_x(f,[Vector2(-0.65,0.135),Vector2(-0.36,-0.054),
		Vector2(1.95,-0.063),Vector2(2.11,0.116)],1.49,1.765,enamel)
	for z in [0.365,1.377,1.94]:
		var h:float = 0.82-0.06*z
		box(f,Vector3(0.026,h-0.16,0.045),Vector3(1.822,(h+0.16)*0.5,z),recess)
		for y in [0.205,h-0.048]:
			cylinder(f,0.011,0.008,Vector3(1.838,y,z),band,Vector3(0,0,PI/2),8)
	box(f,Vector3(0.013,0.59,0.014),Vector3(1.818,0.471,1.03),recess)
	_limb(f,Vector3(1.827,0.744,1.382),Vector3(1.827,0.824,0.31),0.016,edge)
	_limb(f,Vector3(1.827,0.824,0.31),Vector3(1.827,0.824,-0.575),0.016,edge)
	_limb(f,Vector3(1.836,0.174,0.032),Vector3(1.836,0.767,-0.462),0.019,recess)
	# Hinge plate, raised boss and short strap beneath the upper corner.
	extrude_x(f,[Vector2(-0.437,0.815),Vector2(-0.401,0.717),
		Vector2(-0.23,0.684),Vector2(-0.154,0.788),Vector2(-0.238,0.814)],1.805,1.857,band)
	cylinder(f,0.052,0.047,Vector3(1.864,0.732,-0.258),recess,Vector3(0,0,PI/2),20)
	cylinder(f,0.031,0.018,Vector3(1.889,0.732,-0.258),edge,Vector3(0,0,PI/2),16)
	box(f,Vector3(0.043,0.083,0.068),Vector3(1.848,0.453,-0.18),band,Vector3(0.71,0,0))
	for line in [[0.16,0.204,0.289,-0.268],[0.35,0.475,0.55,-0.62],[0.58,0.727,0.785,-0.46]]:
		var a := Vector3(1.85,line[0],2.092)
		var b := Vector3(1.899,line[1],0.324)
		var c := Vector3(1.857,line[2],line[3])
		_limb(f,a,b,0.0073,band)
		_limb(f,b,c,0.0073,band)
		_limb(f,c,c-Vector3.RIGHT*0.184,0.011,band)
		_limb(f,a,a-Vector3.RIGHT*0.11,0.012,band)
	# Folded catches break the straight silhouette at both corners.
	for z in [-0.405,1.961]:
		var catch_y := 0.185 if z<0.0 else 0.694
		var at := Vector3(1.815,catch_y,z)
		box(f,Vector3(0.065,0.036,0.101),at,band)
		_limb(f,at+Vector3(0.038,-0.03,0.05),at+Vector3(0.048,0.05,0.05),0.011,recess)
	_limb(f,Vector3(1.856,0.154,1.938),Vector3(1.856,0.71,1.938),0.023,recess)
	_limb(f,Vector3(1.78,0.786,1.83),Vector3(1.78,0.786,2.10),0.024,band)
	_limb(f,Vector3(1.855,0.166,2.092),Vector3(1.855,0.622,2.092),0.011,band)

func _dress_roof() -> void:
	_rolled_aprons()
	_cover_fittings = Node3D.new()
	_cover_fittings.name = "CoverFittings"
	_cover_fittings.visible = false
	turret_root.add_child(_cover_fittings)
	var f := _cover_fittings
	var fan_paint := material(Color("68644a"),0.68)
	var band := material(Color("464945"),0.48,0.43)
	band.set_meta("blued",true)
	var recess := material(Color("131412"),0.84)
	var pewter := material(Color("938975"),0.43,0.55)
	var enamel := paint_material(Color("352c24"),0.0,1.0,0.12)
	enamel.set_shader_parameter("rigid_local",true)
	enamel.set_shader_parameter("trim",true)
	enamel.set_shader_parameter("smoked_enamel",true)
	# Narrow bevels under the top shelf catch the light; the longer
	# face turns down into the shadow just above the deck.
	var oxide := material(Color("383630"),0.72,0.16)
	# The broad return stays behind the diagonal cuts on both sides.
	# Its two tapering wings catch just the reflected light from below.
	for side in [-1.0,1.0]:
		var a: float = 0.285*side
		var b: float = 1.51*side
		loft(f,[Vector3(a,0.014,-2.165),Vector3(b,0.014,-1.37),
			Vector3(b,0.014,-1.08),Vector3(a,0.014,-1.48)],
			[Vector3(a,0.41,-2.22),Vector3(b,0.145,-1.48),
			Vector3(b,0.145,-1.07),Vector3(a,0.41,-1.52)],enamel)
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
	var crown := [Vector3(-0.317,0.726,-2.192),Vector3(-0.26,0.726,-2.244),
		Vector3(0.365,0.726,-2.244),Vector3(0.503,0.726,-2.167),
		Vector3(0.401,0.726,-1.74),Vector3(-0.317,0.726,-1.74)]
	loft(f,brow,crown,enamel)
	var cap := []
	for v: Vector3 in crown:
		cap.append(Vector3(v.x,0.727+0.286*(v.z+2.244),v.z+0.009))
	loft(f,crown,cap,enamel)
	# Two folded shoulders break the skyline of the shelf, with a dark
	# step underneath. Keep the worn upper edge thin at title scale.
	for side in [-1.0,1.0]:
		var x: float = 0.415 if side>0.0 else -0.228
		extrude_x(f,[Vector2(-1.755,0.803),Vector2(-1.86,0.929),
			Vector2(-2.04,0.885),Vector2(-2.206,0.732),Vector2(-1.76,0.749)],x-0.086,x+0.086,enamel)
		_limb(f,Vector3(x,0.925,-1.86),Vector3(x,0.881,-2.04),0.009,oxide)
	# Separate the dark undercut from the taller centre step.
	loft(f,[Vector3(-0.296,0.46,-2.22),Vector3(0.148,0.46,-2.22),
		Vector3(0.173,0.46,-2.145),Vector3(-0.296,0.46,-2.145)],
		[Vector3(-0.273,0.536,-2.265),Vector3(0.193,0.536,-2.265),
		Vector3(0.207,0.536,-2.145),Vector3(-0.273,0.536,-2.145)],enamel)
	extrude_x(f,[Vector2(-2.265,0.536),Vector2(-2.226,0.514),
		Vector2(-2.111,0.514),Vector2(-2.111,0.536)],0.192,0.39,enamel)
	for x in [-0.239,0.349]:
		for y in [0.569,0.639,0.693]:
			cylinder(f,0.007,0.007,Vector3(x,y,-2.268+0.115*(y-0.535)),oxide,Vector3(PI/2,0,0),8)
	var motif := Vector3(0.296,0.799,-2.119)
	cylinder(f,0.068,0.16,motif,oxide,Vector3(PI/2,0,0),32)
	cylinder(f,0.052,0.058,motif+Vector3.FORWARD*0.10,band,Vector3(PI/2,0,0),32)
	var black := material(Color("080707"),1.0)
	black.metallic_specular = 0.0
	cylinder(f,0.037,0.006,motif+Vector3.FORWARD*0.13,black,Vector3(PI/2,0,0),32)
	# Shadowed stepped return under the broad overhang, clear of the deck.
	loft(f,[Vector3(-0.54,-0.056,-1.86),Vector3(0.54,-0.056,-1.86),
		Vector3(1.49,-0.056,-1.24),Vector3(1.47,-0.056,0.51),
		Vector3(-1.47,-0.056,0.51),Vector3(-1.49,-0.056,-1.24)],
		[Vector3(-0.54,0.165,-1.94),Vector3(0.54,0.165,-1.94),
		Vector3(1.69,0.165,-1.40),Vector3(1.59,0.165,0.51),
		Vector3(-1.59,0.165,0.51),Vector3(-1.69,0.165,-1.40)],oxide)
	_cover_side(f,enamel,recess)
	# The opposite flank retains the original rails.
	var far_side := -1.0
	# Fill the open rear silhouette with a chamfered dark end panel
	# behind the rack. Leave a fine line of firelight between posts.
	var bin_x: float = far_side*1.646
	extrude_x(f,[Vector2(1.47,0.74),Vector2(1.47,0.18),Vector2(1.89,0.19),
		Vector2(2.04,0.27),Vector2(2.04,0.62),Vector2(1.91,0.729)],
		bin_x-0.05,bin_x+0.05,recess)
	var rail: float = 1.78*far_side
	for y in [0.23,0.48,0.765]:
		var end: float = -0.42-0.48*y
		_limb(f,Vector3(rail,y+0.041,-0.25),Vector3(rail,y+0.05,end),0.017,band)
	_limb(f,Vector3(rail,0.28,-0.53),Vector3(rail,0.815,-0.79),0.022,band)
	_limb(f,Vector3(rail,0.28,-0.53),Vector3(far_side*1.68,0.28,-0.53),0.023,oxide)
	_limb(f,Vector3(rail,0.815,-0.79),Vector3(far_side*1.68,0.745,-0.79),0.023,oxide)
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
	# A fine, swept whip breaks up the flat skyline behind the stowage.
	var start := Vector3(1.0,1.26,1.42)
	var bend := start+Vector3(0.022,0.54,0.079)
	_limb(f,start,bend,0.010,recess)
	_limb(f,bend,bend+Vector3(0.028,0.59,0.132),0.008,recess)
	cylinder(f,0.039,0.095,start,band)
	for side in [-1.0,1.0]:
		# A staggered fan of capped smoke props, with a dark gasket under each rim.
		var foot := Vector3(side*1.745,0.60,-1.04)
		box(f,Vector3(0.17,0.36,0.61),foot,fan_paint)
		box(f,Vector3(0.09,0.29,0.51),foot+Vector3(side*0.10,0,0),band)
		for row in 2:
			for col in 3:
				var base := foot+Vector3(side*(0.075+0.127*row),0.096-0.091*row,(col-1)*0.158+row*0.043)
				var up := Vector3(side*(0.31+row*0.29),0.86,-0.76+0.19*col).normalized()
				var axis := Basis(Quaternion(Vector3.UP,up))
				for layer in [[0.076,0.104,0.015,band],[0.066,0.29,0.147,fan_paint],
						[0.069,0.029,0.258,band],[0.072,0.018,0.292,fan_paint],
						[0.060,0.009,0.304,recess],[0.049,0.008,0.309,band]]:
					cylinder(f,layer[0],layer[1],base+up*float(layer[2]),layer[3],axis.get_euler(),20)
		for z in [-0.255,0.255]:
			cylinder(f,0.022,0.018,foot+Vector3(side*0.086,-0.123,z),pewter,Vector3(0,0,PI/2),6)

func _cover_inlay(pose: Transform3D, large: bool) -> void:
	# Raised side panels, pressed ribs and rubbed fasteners. Keep the hands clear.
	var f := _portrait_trim if large else _cover_fittings
	var inset := material(Color("080909"),0.96)
	var steel := material(Color("3b403e"),0.52,0.48)
	steel.set_meta("blued",true)
	var bright := material(Color("847d6d"),0.39,0.54)
	var width := 0.0825 if large else 0.048
	var height := 0.0 if large else 0.068
	var scale_y := 1.0 if large else 0.58
	# Cover illustration accents. Break the straight skyline with a folded
	# silhouette and leave a sliver of sky inside it at oblique angles.
	var crown := Vector3(0,0.01 if large else 0.075,-0.946)
	var arch := PackedVector3Array([Vector3(0,0.022,0.034),Vector3(0,0.062,0.026),
		Vector3(0,0.068,-0.019),Vector3(0,0.023,-0.031)])
	if large:
		for i in arch.size():
			arch[i] = Basis(Vector3.BACK,-1.05)*arch[i]
	for i in range(arch.size()-1):
		_limb(f,pose*(crown+arch[i]),pose*(crown+arch[i+1]),0.008 if large else 0.006,steel)
	# Stepped dark and light contours rather than the same specular colour
	# across every face. All accents stay in the existing trim batches.
	for offset in [-0.034,0.020]:
		var hoop := TorusMesh.new()
		hoop.outer_radius = 0.035 if large else 0.038
		hoop.inner_radius = hoop.outer_radius-0.008
		hoop.rings = 24
		hoop.ring_segments = 8
		_add(f,hoop,pose*Transform3D(Basis(Vector3.RIGHT,PI/2),crown+Vector3.BACK*offset),steel)
	for side in [-1.0,1.0]:
		var panel := pose.translated_local(Vector3(side*width,height,-0.216))
		_add(f,_chamfer_box(Vector3(0.009,0.147*scale_y,0.226),0.003),panel,inset)
		_add(f,_chamfer_box(Vector3(0.012,0.131*scale_y,0.212),0.004),panel.translated_local(Vector3(side*0.004,0,0)),steel)
		for y in [-0.042,0.042]:
			for z in [-0.082,0.082]:
				var stud := panel.translated_local(Vector3(side*0.011,y*scale_y,z))
				cylinder(f,0.010*scale_y,0.006,stud.origin,bright,(stud.basis*Basis(Vector3.BACK,PI/2)).get_euler(),8)
		for y in [-0.043,0.043]:
			var bead := panel.translated_local(Vector3(side*0.011,y*scale_y,0))
			_add(f,_chamfer_box(Vector3(0.008,0.012,0.125),0.003),bead,steel)
		var reveal := panel.translated_local(Vector3(side*0.011,0,-0.009))
		_add(f,_chamfer_box(Vector3(0.005,0.046*scale_y,0.137),0.002),reveal,inset)
		_add(f,_chamfer_box(Vector3(0.009,0.017*scale_y,0.084),0.003),reveal.translated_local(Vector3(0,0,0.019)),steel)
	# A rolled highlight around each shadow gives the painted dots some
	# relief. Use a matte centre so reflections cannot invert the values.
	inset.metallic_specular = 0.02
	var radius := 0.046 if large else 0.024
	var count := 10 if large else 6
	var stamp := CylinderMesh.new()
	stamp.top_radius = 0.008 if large else 0.006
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
	for i in range(4 if large else 3):
		var z := -0.478-i*0.075 if large else -0.542-i*0.05
		for j in count:
			var angle := TAU*(j+0.5*(i%2))/count
			var strip := pose.translated_local(Vector3(0,0.01 if large else 0.075,z))
			strip = strip*Transform3D(Basis(Vector3.BACK,angle),Vector3.ZERO)
			_add(f,rim,strip.translated_local(Vector3(0,radius,0)),steel)
			_add(f,stamp,strip.translated_local(Vector3(0,radius+0.00075,0)),inset)
	# Rolled edge and dark centre avoid a flat, bright disc in the high angle portrait.
	if large:
		var lip := TorusMesh.new()
		lip.inner_radius = 0.017
		lip.outer_radius = 0.026
		lip.rings = 24
		lip.ring_segments = 8
		var end := pose*Transform3D(Basis(Vector3.RIGHT,PI/2),Vector3(0,0.01,-1.0025))
		_add(f,lip,end,steel)
		cylinder(f,0.019,0.002,end.origin,inset,end.basis.get_euler(),24)
		var tin := Vector3(0.93,1.2,-0.3)
		box(f,Vector3(0.132,0.028,0.292),tin+Vector3(0,0.082,0),steel)
		for offset in [-0.092,0.092]:
			box(f,Vector3(0.011,0.147,0.017),tin+Vector3(0.06,-0.006,offset),steel)
		box(f,Vector3(0.036,0.065,0.012),tin+Vector3(0,0.046,-0.145),steel)
		box(f,Vector3(0.021,0.017,0.008),tin+Vector3(0,0.03,-0.154),bright)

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
		_cover_inlay(gun,false)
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
	box(b,Vector3(0.06,0.07,0.12),Vector3(0,0.13,-3.6),metal)

# Welds, fasteners, lifting eyes and lens ribs supply scale where the cover's light rakes.
func _hero_hardware() -> void:
	var weld := material(Color("4c483b"),0.79)
	var worn := material(Color("716958"),0.68,0.25)
	worn.set_meta("side_studs",true)
	var roof_weld := weld.duplicate() as StandardMaterial3D
	roof_weld.set_meta("roof_return",true)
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
	# The M2's spade grips and back plate across his chest, between his hands.
	var grip_steel := material(Color("121311"),0.54,0.35)
	_limb(c,Vector3(0.98,1.305,0.3),Vector3(0.74,1.325,0.02),0.012,grip_steel)
	for hand in [Vector3(0.98,1.34,0.3),Vector3(0.74,1.36,0.02)]:
		_limb(c,hand-Vector3.UP*0.038,hand+Vector3.UP*0.038,0.013,grip_steel)
	box(c,Vector3(0.1,0.14,0.08),Vector3(0.86,1.35,0.16),material(Color("121311"),0.5,0.4),Vector3(0,0.85,0))
	# Weapon-station housing at chest height ahead of him, under the gun.
	_add(c,_chamfer_box(Vector3(0.62,0.29,0.42),0.018),Transform3D(Basis(Vector3.UP,-0.5),Vector3(0.82,1.06,0.0)),dark)
	# M2HB .50 cal pointed high, with sculpted receiver, perforated barrel jacket, sight hood and ammunition belt.
	# Swung toward the camera so its receiver side and ammunition belt show, as on the cover.
	var gun := Transform3D(Basis(Vector3.UP,-0.35)*Basis(Vector3.RIGHT,1.38),Vector3(0.75,1.2,-0.33))
	var receiver := material(Color("171815"),0.48,0.42)
	var parker := material(Color("22241f"),0.56,0.36)
	if _cover_fittings != null:
		_roof_portrait = Node3D.new()
		crew.add_child(_roof_portrait)
		_portrait_trim = Node3D.new()
		_portrait_trim.visible = false
		_roof_portrait.add_child(_portrait_trim)
		c = _roof_portrait
		receiver.set_meta("blued",true)
		parker.set_meta("blued",true)
		_cover_inlay(gun,true)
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
	# Feed belt guide and brass .50 cal cartridge belt.
	_add(c,_chamfer_box(Vector3(0.024,0.036,0.40),0.004),gun.translated_local(Vector3(-0.092,0.02,-0.19)),material(Color("b08a3a"),0.4,0.6))
	if cover_detail:
		# Individual cartridges follow the feed belt, with tips at the receiver.
		var brass := material(Color("86704b"),0.48,0.55)
		for i in range(9):
			var round_mesh := CylinderMesh.new()
			round_mesh.top_radius = 0.006
			round_mesh.bottom_radius = 0.011
			round_mesh.height = 0.075
			round_mesh.radial_segments = 10
			_add(c,round_mesh,gun*Transform3D(Basis(Vector3.FORWARD,PI/2),Vector3(-0.125,0.025,-0.37+float(i)*0.039)),brass)
	# Sculpted CWS sight head with chamfered housing, overhanging glare hood and recessed lit objective glass.
	var sight := Basis(Vector3.UP,0.15)
	var sight_at := Vector3(0.64,1.62,-0.66)
	var case_finish := material(Color("2c2e2f"),0.5,0.3)
	case_finish.set_meta("casing_space",Projection(Transform3D(sight,sight_at).affine_inverse()))
	_add(c,_chamfer_box(Vector3(0.28,0.23,0.29),0.018),Transform3D(sight,sight_at),case_finish)
	_add(c,_chamfer_box(Vector3(0.29,0.032,0.09),0.006),Transform3D(sight,sight_at+sight*Vector3(0,0.10,-0.175)),parker)
	_add(c,_chamfer_box(Vector3(0.26,0.20,0.028),0.006),Transform3D(sight,sight_at+sight*Vector3(0,0,-0.145)),receiver)
	var pane := _glow(Color("53675b"),0.08)
	pane.set_meta("cover_pane",true)
	pane.set_meta("pane_normal",sight*Vector3.FORWARD)
	pane.set_meta("glass_frame",Transform3D(sight,sight_at+sight*Vector3(0,0,-0.165)))
	_add(c,_box_mesh(Vector3(0.22,0.16,0.018)),Transform3D(sight,sight_at+sight*Vector3(0,0,-0.156)),pane)
	# Bracket carrying the sight box off the gun cradle.
	_limb(c,Vector3(0.74,1.3,-0.4),Vector3(0.66,1.5,-0.62),0.024,metal)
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
	_crew_volume(c,rings,cloth,Transform3D(),3,true,false,surface,false,flip)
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
	_shirt_body(c,rings,j,shirt,lining,thread)
	if vest != null:
		var v := [[0.04,0.78,0.86,0.0],[0.4,0.85,0.97,0.02],[0.72,0.87,1.02,0.035],[0.90,0.69,0.89,0.015]]
		rings = []
		for r in v: rings.append(ring.call(r[0],half*r[1],depth*r[2],r[3]))
		_crew_volume(c,rings,vest,Transform3D(),4)
		var strap := cloth_material(Color("24261f"),false,0.92)
		var web_thread := material(Color("3e4034"),0.98)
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
		var twill := cloth_material(Color("b9b9a8"))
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
const LENS_SHADER := """shader_type spatial;
uniform bool has_plate = false;
uniform sampler2D field_plate : source_color, filter_linear_mipmap, repeat_disable;
uniform mat4 frame;
varying vec3 lens;
void vertex(){lens=(frame*vec4(CUSTOM0.xyz,1.0)).xyz;}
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
  EMISSION=(EMISSION*0.33+sunset*0.61+vec3(0.42,0.16,0.054)*flash)*(1.0-0.60*shade);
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
	var buckle := material(Color("615b46"),0.62,0.21)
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
