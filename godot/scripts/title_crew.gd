extends RefCounted
## The two men on the title: sculpted figures that follow the crew's existing joints and have no
## movement of their own. Two places are fitted to their new shapes: the near hand at the ear cup and
## the commander's far elbow. Each man is a head and two bodies: one sculpted with his hands down, one
## with his near hand at the headset. Halfway through that gesture the second takes over from the first.
## Every point is stored where it sits at its part's own reference moment, and each row of the joint
## texture is the turret-space move away from it.

const FILE := "res://assets/title_crew_v1.json"
const FILE_SHA := "ee0c51fc375c78a1d2e990e2d898ce105967c55fe81cf84bcf068d9e84bd673b"
# For each part: torso, three neck steps and head; then per arm a run of shoulder, elbow and forearm
# steps and the hand; then both sets of fingers and the breathing chest.
const ROWS := 38
const ARM := 14
const HEAD := 4
const NEAR := 5
const FAR := NEAR+ARM+1
const FINGERS := FAR+ARM+1
const CHEST := FINGERS+2
const NECK_STEPS := [0.25,0.5,0.75]
const SHOULDER_STEPS := [0.2,0.4,0.6,0.8]
const ELBOW_STEPS := [1.0/6.0,1.0/3.0,0.5,2.0/3.0,5.0/6.0]
const TURN_STEPS := [0.4,0.8]
# While he is turned to his left, the commander draws his far elbow in: further out, it would show
# beyond his gun's post.
const TUCK := 0.35
# The commander opens his glove on the way up, from just after it leaves the bar.
const RELEASE := 0.14
# How far the near hand is on its way to the ear while one body dissolves into the other.
const TAKE_OVER := {"chief":Vector2(0.42,0.60),"loader":Vector2(0.54,0.72)}
# The loader leans on the roof with both gloves in view: how high his collar is at most, how much of his old
# sinking is left, and for each hand where the wrist rests, how it is turned and tipped, and where its elbow leads.
const TALL := 1.16
const SINK := 0.45
const PLANTED := [{"at":Vector3(-0.555,0.960,-0.235),"turn":34.0,"tip":6.0,"lead":Vector3(1.0,-0.35,0.25)},
	{"at":Vector3(-0.80,0.940,-0.10),"turn":-22.0,"tip":6.0,"lead":Vector3(-1.0,-0.35,0.20)}]
const LISTEN := {"chief":[10.03,10.91,11.66,12.49],"loader":[2.27,3.08,4.09,4.91]}
# How the title's light sits on each man. `sky_share`: the sky's glow along the edges of cloth, headgear,
# skin and gloves. `ember`: firelight in his shadows. `screen`: between these heights the open hatch keeps
# the fire off him. `seat`: the height where he sinks into the hatch, over what distance, and how dark;
# `arm_seat`: how far that reaches along a sleeve. `worn` and `gloves`: his headgear and gloves
# against his clothes.
const LIGHT := {
	"chief":{"sky_share":Vector4(0.72,0.22,0.68,0.16),"ember":Vector3(0.03,0.012,0.0),"ember_skin":Vector3(0.18,0.056,0.0),
		"screen":Vector2(1.16,1.38),"seat":Vector3(1.07,0.15,0.30),"inside_glow":Vector3(0.15,0.145,0.15),"crispness":1.0,
		"arm_seat":0.7,"cloth":Vector3(0.96,1.01,1.05),"cloth_air":Vector3(0.100,0.096,0.098),"air_depth":0.30,"sky_air":Vector3(0.40,0.07,0.025),"cloth_tint":Vector3(0.42,0.36,0.30),
		"sky_reach":0.66,"trunk_crispness":1.0,"key_leak":0.0,"worn":Vector3(0.63,0.60,0.56),"gloves":Vector3(0.63,0.60,0.56),"complexion":Vector3(1.12,0.97,0.84),"bar_shade":0.42,"arm_shade":1.0,
		"sky_hue":Vector3(1.15,0.40,0.45),"edge_tint":Vector3(1.0,0.36,0.30),"fold_shade":0.55},
	"loader":{"sky_share":Vector4(1.0,0.22,0.75,0.16),"ember":Vector3(0.11,0.048,0.010),"ember_skin":Vector3(0.24,0.075,0.0),
		"screen":Vector2(-2.0,-1.0),"seat":Vector3(0.95,0.14,0.42),"inside_glow":Vector3(0.27,0.17,0.12),"crispness":0.80,
		"arm_seat":0.2,"cloth":Vector3(0.90,0.92,0.95),"cloth_air":Vector3(0.300,0.290,0.274),"air_depth":0.55,"sky_air":Vector3(0.14,0.045,0.012),"cloth_tint":Vector3(1.0,0.87,0.74),
		"sky_reach":0.85,"trunk_crispness":0.30,"key_leak":0.35,"worn":Vector3(0.70,0.66,0.62),"gloves":Vector3(0.95,0.89,0.84),"complexion":Vector3(1.16,0.98,0.84),"bar_shade":0.0,"arm_shade":1.0},
}

const SHADER := """shader_type spatial;
render_mode cull_disabled;
uniform highp sampler2D joint_rows : filter_nearest, repeat_disable;
uniform int first_row = 0;
uniform sampler2D colour_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_map : filter_linear_mipmap_anisotropic, repeat_disable;
// Close shade, roughness, and skin on the head or leather on the body.
uniform sampler2D surface_map : filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool head = false;
// The share of the picture's points this body draws while the two bodies change over; the other draws the rest.
uniform vec2 shown = vec2(0.0,1.0);
// From the reference pose to the face: metres, x to his left, y up, z out of the face.
uniform mat4 face_frame;
uniform bool loader = false;
uniform vec2 expression = vec2(0.0); // blink and horizontal gaze in millimetres
uniform float gaze_height = 0.0;
uniform vec2 tension = vec2(0.0);
uniform vec3 reaction = vec3(0.0); // brow lift, parted lips, pressure against the ear
uniform float chief_release = 0.0;
uniform vec4 sky_share = vec4(0.0); // cloth, headgear, skin, gloves
uniform vec3 ember = vec3(0.0);
uniform vec3 ember_skin = vec3(0.0);
uniform vec2 screen = vec2(-2.0,-1.0);
uniform vec3 seat = vec3(-2.0,1.0,1.0);
uniform vec3 inside_glow = vec3(0.0);
uniform float crispness = 1.0;
uniform float trunk_crispness = 1.0;
uniform float arm_seat = 1.0;
uniform vec3 cloth = vec3(1.0);
uniform vec3 cloth_air = vec3(0.24,0.28,0.34); // the open sky's light on his clothes
uniform vec3 cloth_tint = vec3(1.0); // what is left of the cold fill light on them
uniform float air_depth = 1.0; // light on cloth that faces the ground, against cloth that faces the sky
uniform vec3 sky_air = vec3(0.0); // the burning sky on cloth that faces aside, in shade as well
uniform float sky_reach = 1.0; // smaller: the sky's glow comes further round his clothes
uniform float key_leak = 0.0; // how much of the main light still reaches him in the tank's shadow
uniform vec3 sky_hue = vec3(1.0); // the colour of that glow on his clothes, against the one it has on the rest of him
uniform vec3 edge_tint = vec3(1.0); // what the red sky leaves of a white shirt where it turns away from the eye
uniform float fold_shade = 0.0; // how far the folds of a sleeve keep the lights out
uniform vec3 worn = vec3(1.0); // helmets are darker than the cloth, as on the box
uniform vec3 gloves = vec3(1.0);
uniform vec3 complexion = vec3(1.0);
uniform float bar_shade = 0.0;
// How much his arms keep the open sky off his chest, and where they are: shoulder, elbow and wrist of each.
uniform float arm_shade = 0.0;
uniform vec3 arms[6];
// The bar the commander holds, in the turret's space.
const vec3 BAR_A = vec3(0.9869,1.2627,0.0995);
const vec3 BAR_B = vec3(0.8020,1.3014,-0.2178);
// Where the raised elbow is in the stored pose, and the four folds over it. Each fold lies along a plane, given by its
// normal and offset, and reaches some way from its middle.
uniform vec3 bend = vec3(0.0);
const vec4 FOLD[4]={vec4(-0.0401,-0.7537,0.6559,-0.0277),vec4(0.0869,-0.5337,0.8412,0.0041),vec4(0.4386,0.8387,-0.3228,-0.0135),vec4(0.5293,0.8480,0.0273,0.0138)};
const vec4 FOLD_AT[4]={vec4(0.0224,-0.0047,-0.0463,0.0785),vec4(0.0315,-0.0490,-0.0295,0.0421),vec4(-0.0219,-0.0189,-0.0371,0.0310),vec4(-0.0200,0.0301,-0.0398,0.0474)};
varying float limb;
varying vec3 place;
varying float shade;
varying float burn;
varying mat3 rest_to_view;
varying vec3 rest_normal;
varying vec3 face; // the place on the face, or on a body the place from its raised elbow
varying vec3 bulk; // the way the limb or chest as a whole faces
varying vec3 limb_way;
varying float flesh;
varying float gear; // helmet, straps, microphone and gloves
mat4 joint(uint id){
 int i=first_row+int(id);
 return transpose(mat4(texelFetch(joint_rows,ivec2(0,i),0),texelFetch(joint_rows,ivec2(1,i),0),
  texelFetch(joint_rows,ivec2(2,i),0),vec4(0.,0.,0.,1.)));
}
// How far a joint belongs to an arm: nothing at the chest, a fifth more at each step over the shoulder.
float sleeve(uint id){
 int i=int(id);
 int step_=i<20 ? i-5 : i-20;
 return i<5 || i==37 ? 0.0 : (i<35 && step_<4 ? 0.2+0.2*float(step_) : 1.0);
}
void vertex(){
 face=head ? (face_frame*vec4(VERTEX,1.0)).xyz : VERTEX-bend;
 vec3 p=VERTEX;
 if(head){
  // Jaw release on the exhale, a quick brow pinch before refocusing, a cheek against the
  // ear cup and a breath through parted lips. All in the skull's frame.
  float front=smoothstep(0.020,0.055,face.z);
  float lower=smoothstep(0.0735,0.080,-face.y)*(1.0-smoothstep(0.108,0.14,-face.y));
  vec3 delta=lower*(loader ? tension.x*vec3(0.0,-0.0019,-0.0011) : chief_release*vec3(-0.0008,-0.0031,-0.0016));
  if(loader){
   float side=smoothstep(-0.013,0.013,face.x);
   float brow=exp(-pow(abs(face.y-0.007)*85.0,2.0))*(1.0-smoothstep(0.018,0.052,abs(face.x)));
   float cheek=exp(-pow(abs(face.y+0.026)*69.0,2.0))*smoothstep(0.015,0.044,abs(face.x));
   delta.y+=brow*(reaction.x*(0.0041-0.0013*side)-tension.y*(0.0019+0.001*side));
   delta.y+=0.0018*reaction.z*cheek*(1.0-side);
   delta.x-=face.x*0.044*brow*tension.y;
   float part=lower*reaction.y*(1.0-smoothstep(0.016,0.05,abs(face.x)));
   delta-=vec3(0.0011*lower*reaction.z,0.0034*part,0.0012*part);
  }
  p+=transpose(mat3(face_frame))*delta*front;
 }
 mat4 m=joint(BONE_INDICES.x);
 limb=dot(BONE_WEIGHTS,vec4(sleeve(BONE_INDICES.x),sleeve(BONE_INDICES.y),sleeve(BONE_INDICES.z),sleeve(BONE_INDICES.w)));
 if(BONE_WEIGHTS.x<1.0){
  m=m*BONE_WEIGHTS.x+joint(BONE_INDICES.y)*BONE_WEIGHTS.y+joint(BONE_INDICES.z)*BONE_WEIGHTS.z+joint(BONE_INDICES.w)*BONE_WEIGHTS.w;
 }
 VERTEX=(m*vec4(p,1.0)).xyz;
 rest_normal=NORMAL;
 NORMAL=normalize(mat3(m)*NORMAL);
 rest_to_view=mat3(MODELVIEW_MATRIX)*mat3(m);
 bulk=rest_to_view*CUSTOM0.xyz;
 // While one body takes over from the other, each casts its shadow from just inside itself, or they would darken
 // each other wherever one lies a little under the other.
 if(IN_SHADOW_PASS && shown!=vec2(0.0,1.0)) VERTEX-=0.014*NORMAL;
 place=VERTEX;
}
void fragment(){
 if(shown!=vec2(0.0,1.0) && !IN_SHADOW_PASS){
  float grain=fract(52.9829189*fract(dot(floor(FRAGCOORD.xy),vec2(0.06711056,0.00583715))));
  if(grain<shown.x || grain>=shown.y) discard;
 }
 // A touch sharper than the screen asks for: the title's brush leaves the men alone.
 vec3 colour=texture(colour_map,UV,-0.35).rgb;
 vec3 surface=texture(surface_map,UV).rgb;
 vec3 n=normalize(rest_to_view*(texture(normal_map,UV,-0.35).rgb*2.0-1.0));
 if(!head && dot(face,face)<0.0081){
  vec3 slope=vec3(0.0);
  float dip=0.0;
  for(int i=0;i<4;i++){
   float off=(dot(face,FOLD[i].xyz)-FOLD[i].w+0.0013*sin(dot(face,vec3(83.0,61.0,47.0))))/0.0042;
   float there=1.0-smoothstep(0.35,1.0,distance(face,FOLD_AT[i].xyz)/FOLD_AT[i].w);
   float valley=exp(-off*off);
   float ridge=exp(-(off-1.8)*(off-1.8)); // each has a rounded edge on one side
   slope+=there*(off*valley-0.6*(off-1.8)*ridge)*FOLD[i].xyz;
   dip=max(dip,there*valley);
  }
  n=normalize(n-1.9*(rest_to_view*slope));
  surface.r*=1.0-0.55*dip;
 }
 float skin=head ? surface.b : 0.0;
 float leather=head ? 0.0 : surface.b;
 colour*=head ? mix(worn,complexion,skin) : mix(cloth,gloves,leather);
 vec3 form=bulk/max(length(bulk),0.05);
 if(arm_shade>0.0 && !head){
  vec3 way=transpose(mat3(VIEW_MATRIX)*mat3(MODEL_MATRIX))*form;
  float open=1.0;
  for(int i=0;i<4;i++){
   vec3 from=arms[i+i/2];
   vec3 to=arms[i+i/2+1];
   if(i%2==0) from=mix(from,to,0.45); // the rest of the upper arm grows out of the chest
   vec3 along=to-from;
   vec3 to_arm=from+along*clamp(dot(place-from,along)/dot(along,along),0.0,1.0)-place;
   float off=max(length(to_arm),0.06);
   open*=1.0-clamp(0.15+0.85*dot(way,to_arm/off),0.0,1.0)*0.06/(off*sqrt(1.0+16.0*off*off));
  }
  surface.r*=mix(1.0,open,arm_shade*(1.0-limb)*(1.0-leather));
 }
 float rough=surface.g;
 vec3 glow=vec3(0.0);
 if(loader && head && face.z>0.0){
  vec2 mm=face.xy*1000.0;
  float side=abs(mm.x);
  // Inside of the parted lips.
  float seam=mm.y+73.4-0.0016*mm.x*mm.x;
  float gap=reaction.y*(1.0-smoothstep(7.0,22.0,side))*(1.0-smoothstep(0.15,1.4,abs(seam+0.8*reaction.y)));
  colour*=1.0-0.85*gap;
  // The sculpted lids frame the eye. The upper one sweeps down over the iris in a blink and
  // follows a downward look; the iris turns under both.
  float u=(side-27.2)/13.4;
  if(abs(u)<1.02 && abs(mm.y+6.0)<7.5){
   float w=u+0.25;
   float arch=max(0.0,1.0-pow(w/(w>0.0 ? 1.25 : 0.75),2.0));
   float base=-7.9+0.3*u;
   float low=base-2.3*max(0.0,1.0-u*u);
   float open=base+5.6*arch;
   float blink=clamp(expression.x,0.0,1.0);
   float squint=0.55+0.9*tension.y+reaction.z*(mm.x<0.0 ? 0.8 : 0.25);
   float high=mix(open+min(0.0,0.42*gaze_height)-squint*arch,low+0.35,blink);
   float aa=clamp(fwidth(mm.y)*0.6,0.15,1.3);
   float inside=smoothstep(-aa,aa,min(open-mm.y,mm.y-low));
   float seen=smoothstep(-aa,aa,min(high-mm.y,mm.y-low));
   vec2 pupil=vec2(mm.x-sign(mm.x)*28.7-expression.y,mm.y+5.5-gaze_height*0.8);
   float r=length(pupil);
   float iris=1.0-smoothstep(5.0-aa,5.0+aa,r);
   vec3 white=vec3(0.36,0.325,0.28)*(0.62+0.38*smoothstep(0.0,3.0,high-mm.y));
   vec3 ring=vec3(0.176,0.168,0.118)*(1.0-0.62*smoothstep(3.3,4.8,r))*(1.05+0.14*sin(13.0*atan(pupil.y,pupil.x+0.001)));
   vec3 eye=mix(white,ring*(1.0-0.94*(1.0-smoothstep(1.8-aa,1.8+aa,r))),iris);
   eye*=0.52+0.48*smoothstep(0.0,2.6,high-mm.y);
   // The lowered lid is warm and thin: it swells over the eyeball, folds under the brow and ends in lashes.
   float drop=clamp((open-mm.y)/max(open-high,0.6),0.0,1.0);
   vec3 lid=mix(vec3(0.345,0.238,0.182),vec3(0.475,0.338,0.272),smoothstep(0.0,0.62,drop)*(1.0-0.35*smoothstep(0.7,1.0,drop))*(1.0-0.45*u*u));
   lid*=1.0-0.74*(1.0-smoothstep(0.25,1.0+aa,abs(mm.y-high)));
   vec3 ball=normalize(vec3((side-27.2)*sign(mm.x)/15.0,(mm.y+5.0)/11.0,0.95));
   n=normalize(mix(n,normalize(rest_to_view*(transpose(mat3(face_frame))*ball)),0.75*inside*(1.0-seen)));
   colour=mix(colour,mix(lid,eye,seen),inside);
   vec2 spark=pupil-vec2(-1.5-0.4*expression.y,1.7-0.35*gaze_height);
   glow=vec3(0.54,0.50,0.42)*exp(-dot(spark,spark)/0.9)*seen*inside;
   rough=mix(rough,mix(0.62,0.22,seen),inside);
   // Both eyes sit in the same warm shade as the face, or the one turned from the fire would look blue.
   skin=mix(skin,1.0-0.25*seen,inside);
  }
 }
 // The burning sky, bent across the commander's goggles.
 if(!loader && head){
  float lens=1.0-smoothstep(0.14,0.30,rough);
  // One clear, curved picture of it: smoke above, a bright band over the horizon, dark ground below. Where he
  // looks down the lens shows the lit dust before the tank instead.
  vec3 pane=normalize(mix(form,n,0.15));
  vec3 way=reflect(-VIEW,pane);
  vec3 seen=(INV_VIEW_MATRIX*vec4(way,0.0)).xyz;
  float height=seen.y+0.35+0.06*sin(3.1*seen.x+1.7*seen.z)+0.03*sin(7.3*seen.x-2.9*seen.z+1.0);
  float band=max(0.36*smoothstep(-1.15,-0.25,height),smoothstep(-0.06,0.10,height)*(1.0-0.80*smoothstep(0.20,0.62,height)));
  glow+=lens*surface.r*(mix(vec3(0.075,0.024,0.007),vec3(0.90,0.40,0.115),band)*(0.70+0.6*pow(1.0-clamp(dot(pane,VIEW),0.0,1.0),2.0))
   +vec3(0.80,0.66,0.48)*pow(clamp(dot(way,vec3(-0.588,0.498,0.638)),0.0,1.0),70.0));
 }
 // On a head, straps and collars are single sheets whose hidden side stays in the dark. A body is closed: where
 // its cloth shows its back, a bent shoulder has pushed it through itself, and it is lit as the round of that arm.
 bool turned_over=!FRONT_FACING && min(dot(rest_to_view*rest_normal,VIEW),dot(n,VIEW))<0.0;
 bool lining=head && turned_over && dot(form,VIEW)<0.0;
 if(turned_over && !lining){
  int side=distance(place,arms[0])<distance(place,arms[3]) ? 0 : 3;
  vec3 neck=0.5*(arms[0]+arms[3]);
  vec3 over=arms[side]-neck;
  vec3 down=arms[side+1]-arms[side];
  vec3 out_over=place-neck-over*clamp(dot(place-neck,over)/dot(over,over),0.0,1.0);
  vec3 out_down=place-arms[side]-down*clamp(dot(place-arms[side],down)/dot(down,down),0.0,1.0);
  form=normalize(mat3(VIEW_MATRIX)*mat3(MODEL_MATRIX)*(dot(out_over,out_over)<dot(out_down,out_down) ? out_over : out_down));
  form=normalize(form-2.0*min(dot(form,VIEW),0.0)*VIEW);
 }
 limb_way=form;
 if(lining){ glow=colour*inside_glow*surface.r; colour*=0.32; n=-n; }
 else if(turned_over) n=form;
 NORMAL=n;
 ROUGHNESS=rough;
 flesh=skin;
 gear=head ? 1.0-skin : leather;
 // Cloth close behind the bar in his fists lies in its shade.
 if(bar_shade>0.0 && !head){
  vec3 along=BAR_B-BAR_A;
  vec3 to_bar=BAR_A+along*clamp(dot(place-BAR_A,along)/dot(along,along),0.0,1.0)-place;
  float near_bar=1.0-smoothstep(0.019,0.095,length(to_bar));
  colour*=1.0-bar_shade*near_bar*(1.0-leather)*clamp(0.35+0.65*dot(form,mat3(VIEW_MATRIX)*mat3(MODEL_MATRIX)*normalize(to_bar)),0.0,1.0);
 }
 // A face sits deep in its helmet and ear cups: less of the open sky reaches it, and what does is warm.
 // Dark gear takes the same sky without its blue, or olive and black would both look navy.
 AO=surface.r*mix(1.0,0.60,skin);
 AO_LIGHT_AFFECT=0.25;
 // The burning sky glows along the edges of a shoulder or a helmet. It follows the limb, not each crease.
 burn=smoothstep(screen.x,screen.y,place.y);
 // Nor does it reach the part of him that stands inside the hatch.
 burn*=mix(smoothstep(seat.x-0.02,seat.x+0.07,place.y),1.0,limb);
 vec3 weave=normalize(form+1.25*(n-form));
 float above=0.5+0.5*dot(weave,vec3(-0.46,0.78,0.42));
 vec3 air=cloth_air*mix(air_depth,1.0,above)+sky_air*burn*above*pow(1.0-clamp(dot(weave,VIEW),0.0,1.0),1.3);
 IRRADIANCE=vec4(mix(mix(air,vec3(0.275,0.278,0.262),gear),vec3(0.285,0.262,0.215),skin),1.0);
 if(!lining){
  vec3 edge=mix(form,n,0.30);
  edge/=max(length(edge),0.05);
  vec3 out_there=(INV_VIEW_MATRIX*vec4(edge,0.0)).xyz;
  float graze=1.0-clamp(dot(edge,VIEW),0.0,1.0);
  float side=smoothstep(-0.45,0.65,out_there.x+out_there.z*0.4);
  float round_him=head ? 1.0 : mix(sky_reach,1.0,leather);
  vec3 sky=vec3(1.04,0.386,0.106)*(0.36+0.64*side)*pow(graze,3.2*round_him)*smoothstep(-0.6,0.23,out_there.y)
   +vec3(0.69,0.33,0.095)*pow(graze,2.12*round_him)*smoothstep(-0.12,0.58,out_there.y+0.24*side);
  float share=head ? mix(sky_share.y,sky_share.z,skin) : mix(sky_share.x,sky_share.w,leather);
  if(!head){
   float cloth_only=1.0-leather;
   sky*=mix(vec3(1.0),sky_hue,cloth_only);
   colour*=mix(vec3(1.0),edge_tint,cloth_only*burn*graze*graze*smoothstep(-0.35,0.35,out_there.y));
  }
  glow+=sky*share*burn*surface.r;
 }
 glow+=colour*mix(ember,ember_skin,skin)*surface.r;
 // Where he goes down into the hatch the light goes with him.
 float sunk=mix(seat.z,1.0,smoothstep(seat.x,seat.x+seat.y,place.y));
 sunk*=mix(0.35,1.0,smoothstep(seat.x-0.03,seat.x+0.05,place.y));
 // A bowed face stays out of it.
 if(head) sunk=mix(0.6,1.0,smoothstep(seat.x-0.05,seat.x+0.05,place.y));
 sunk=mix(1.0,sunk,mix(1.0,arm_seat,limb));
 ALBEDO=colour*sunk;
 EMISSION=glow*sunk;
 shade=surface.r;
}
void light(){
 // The title's back lights cast no shadows. A fold may only catch a light that the limb under it
 // faces, or they shine through the cloth as thin orange lines.
 float broad=dot(limb_way,LIGHT);
 float open=smoothstep(-0.12,0.30,broad);
 float facing=dot(NORMAL,LIGHT);
 // Light that only skims a chest would draw every pleat as a black stripe. Woven cloth scatters
 // it, so a crease shows less the more nearly the light runs along the cloth.
 float relief=mix(0.36,1.0,smoothstep(0.04,0.62,broad));
 facing=mix(broad,facing,mix(relief*mix(trunk_crispness,crispness,limb),1.0,flesh));
 vec3 soft=flesh*vec3(0.22,0.07,0.04);
 vec3 lit=clamp((vec3(facing)+soft)/(1.0+soft),0.0,1.0)*open;
 lit*=mix(1.0,shade*shade,fold_shade*limb*(1.0-flesh)*(1.0-gear));
 // Firelight comes from the whole sky behind him, so it wraps round a sleeve instead of drawing its creases.
 float warm=1.0-smoothstep(0.45,0.75,LIGHT_COLOR.b/max(LIGHT_COLOR.r,0.0001));
 float wrap=mix(0.45,0.60,flesh);
 vec3 towards=mix(limb_way,NORMAL,mix(0.22,0.60,flesh));
 float reach=clamp((dot(towards/max(length(towards),0.05),LIGHT)+wrap)/(1.0+wrap),0.0,1.0);
 lit=mix(lit,vec3(reach*reach*shade*burn*mix(1.0,1.25,flesh)),warm);
 // Skin is lit from inside too: a cold light comes back out of it warmer than it went in.
 float cold=smoothstep(1.05,1.40,LIGHT_COLOR.b/max(LIGHT_COLOR.r,0.0001));
 vec3 tint=mix(vec3(1.0),mix(mix(cloth_tint,vec3(1.0,0.86,0.70),gear),vec3(1.0,0.76,0.55),flesh),cold);
 float reaches=mix(ATTENUATION,1.0,key_leak*(1.0-warm)*(1.0-cold)*(1.0-flesh));
 DIFFUSE_LIGHT+=lit*tint*reaches*LIGHT_COLOR/PI;
 if(facing>0.0){
  vec3 h=normalize(VIEW+LIGHT);
  float a=ROUGHNESS*ROUGHNESS;
  float nv=max(dot(NORMAL,VIEW),0.04);
  float nh=clamp(dot(NORMAL,h),0.0,1.0);
  float bell=nh*nh*(a*a-1.0)+1.0;
  float shine=a*a/(PI*bell*bell)*0.5/mix(2.0*facing*nv,facing+nv,a);
  float edge=0.022+0.978*pow(1.0-clamp(dot(LIGHT,h),0.0,1.0),5.0);
  SPECULAR_LIGHT+=shine*edge*facing*open*ATTENUATION*SPECULAR_AMOUNT*tint*LIGHT_COLOR;
 }
}"""

var materials: Array[ShaderMaterial] = []
var nodes: Array[MeshInstance3D] = []
var collars := PackedVector3Array([Vector3.ZERO,Vector3.ZERO])
var faces := PackedVector3Array([Vector3.ZERO,Vector3.ZERO])
var _men: Array[Dictionary] = []
var _parts: Array[Dictionary] = []
var _rows: Image
var _texture: ImageTexture

static func _transform(v: Array) -> Transform3D:
	return Transform3D(Vector3(v[0],v[1],v[2]),Vector3(v[3],v[4],v[5]),Vector3(v[6],v[7],v[8]),Vector3(v[9],v[10],v[11]))

static func _point(v: Array) -> Vector3:
	return Vector3(v[0],v[1],v[2])

## Reads the pinned file and builds a head and two bodies per man under `parent`. False leaves the title as it was.
func load_men(parent: Node3D) -> bool:
	if not FileAccess.file_exists(FILE): return false
	var bytes := FileAccess.get_file_as_bytes(FILE)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(bytes)
	if digest.finish().hex_encode() != FILE_SHA: return false
	# The first line holds the joints and says where each block starts and ends. Blocks are decoded
	# one at a time; the file is never expanded as a whole.
	var start := bytes.find(10)+1
	var entries: Array = JSON.parse_string(bytes.slice(0,start).get_string_from_utf8()+"]}").men
	var block := func(place: Array) -> PackedByteArray:
		var raw := Marshalls.base64_to_raw(bytes.slice(start+int(place[0]),start+int(place[1])).get_string_from_ascii())
		return raw.decompress(int(place[2]),FileAccess.COMPRESSION_DEFLATE) if place[2]>0 else raw
	var shader := Shader.new()
	shader.code = SHADER
	_rows = Image.create(3,ROWS*entries.size(),false,Image.FORMAT_RGBAF)
	_texture = ImageTexture.create_from_image(_rows)
	for info: Dictionary in entries:
		var is_head: bool = info.part=="head"
		var part := {"first":ROWS*_parts.size(),"raised":info.part=="raised","torso":_transform(info.torso)}
		if is_head:
			# The head comes first and brings what the man's movement needs.
			var man := {"name":info.name,"torso":part.torso,"head":_transform(info.head),"neck":_point(info.neck),
				"pin":_transform(info.pin),"face":_transform(info.face).affine_inverse()*Vector3(0.0,-0.035,0.05),"front":_point(info.front),"arms":[],"bodies":[],"first":part.first}
			for side in ["near","far"]: man.arms.append(_arm_constants(info.arms[side]))
			_men.append(man)
		else:
			part.arms = [_arm_constants(info.arms.near),_arm_constants(info.arms.far)]
			_men[-1].bodies.append(part)
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("joint_rows",_texture)
		mat.set_shader_parameter("first_row",part.first)
		mat.set_shader_parameter("loader",info.name=="loader")
		mat.set_shader_parameter("head",is_head)
		if is_head: mat.set_shader_parameter("face_frame",Projection(_transform(info.face)))
		elif part.raised and info.name=="chief": mat.set_shader_parameter("bend",_point(info.arms.near.elbow))
		var light: Dictionary = LIGHT[info.name]
		for setting: String in light: mat.set_shader_parameter(setting,light[setting])
		for map: String in ["colour_map","normal_map","surface_map"]:
			var picture := Image.new()
			if picture.load_jpg_from_buffer(block.call(info.blocks[map])) != OK:
				for made in nodes: made.free()
				nodes.clear()
				return false
			picture.generate_mipmaps()
			mat.set_shader_parameter(map,ImageTexture.create_from_image(picture))
		var node := MeshInstance3D.new()
		node.name = "Title%s" % (String(info.name).capitalize() if is_head else String(info.name).capitalize()+String(info.part).capitalize())
		node.mesh = _mesh(info.blocks,block)
		node.material_override = mat
		# The rows carry him well away from the stored pose.
		node.extra_cull_margin = 0.64
		part.node = node
		part.material = mat
		_parts.append(part)
		if is_head: materials.append(mat)
		nodes.append(node)
	for node in nodes: parent.add_child(node)
	return true

static func _mesh(blocks: Dictionary, block: Callable) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = block.call(blocks.points).to_vector3_array()
	arrays[Mesh.ARRAY_NORMAL] = block.call(blocks.normals).to_vector3_array()
	arrays[Mesh.ARRAY_TEX_UV] = block.call(blocks.uv).to_vector2_array()
	arrays[Mesh.ARRAY_CUSTOM0] = block.call(blocks.bulk)
	arrays[Mesh.ARRAY_BONES] = block.call(blocks.joints).to_int32_array()
	arrays[Mesh.ARRAY_WEIGHTS] = block.call(blocks.weights).to_float32_array()
	arrays[Mesh.ARRAY_INDEX] = block.call(blocks.index).to_int32_array()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},Mesh.ARRAY_CUSTOM_RGBA8_SNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh

## A body's arm has `inverse`, the way back from where its glove was sculpted. A man's own arm has the
## place its elbow leads to as well: a point of the old sleeve, or a fixed way out from his chest.
func _arm_constants(info: Dictionary) -> Dictionary:
	var shoulder := _point(info.shoulder)
	var elbow := _point(info.elbow)
	var wrist := _point(info.wrist)
	var axis := shoulder.direction_to(wrist)
	var hinge := (elbow-shoulder).slide(axis).normalized().cross(axis)
	var arm := {"shoulder":shoulder,"elbow":elbow,"wrist":wrist,"upper":shoulder.distance_to(elbow),"fore":elbow.distance_to(wrist),
		"upper_rest":_frame(elbow-shoulder,hinge).transposed(),"fore_rest":_frame(wrist-elbow,hinge).transposed(),
		"swing":float(info.get("swing",0.0)),"inverse":_transform(info.inverse)}
	if info.has("knuckles"):
		arm.knuckles = _transform(info.knuckles)
		arm.closed = float(info.closed)
	if info.has("lead"): arm.lead = _point(info.lead)
	if info.has("guide"): arm.guide = _point(info.guide)
	return arm

static func _frame(along: Vector3, across: Vector3) -> Basis:
	var x := along.normalized()
	var y := across.slide(x).normalized()
	return Basis(x,y,x.cross(y))

static func _between(a: Basis, b: Basis, k: float) -> Basis:
	return Basis(a.get_rotation_quaternion().slerp(b.get_rotation_quaternion(),k))

static func _about(turn: Basis, from: Vector3, to: Vector3) -> Transform3D:
	return Transform3D(turn,to-turn*from)

static func _gesture(t: float, g: Array) -> float:
	return smoothstep(g[0],g[1],t)-smoothstep(g[2],g[3],t)

func _set_row(y: int, t: Transform3D) -> void:
	_rows.set_pixel(0,y,Color(t.basis.x.x,t.basis.y.x,t.basis.z.x,t.origin.x))
	_rows.set_pixel(1,y,Color(t.basis.x.y,t.basis.y.y,t.basis.z.y,t.origin.y))
	_rows.set_pixel(2,y,Color(t.basis.x.z,t.basis.y.z,t.basis.z.z,t.origin.z))

## `joints`: per man the torso, head, near glove and far glove, then the old sleeves' own row half-way
## down each arm, which says where the elbow leads. All are turret-space moves of the rest pose.
func pose(time: float, joints: Array, flex: Vector2, support: Vector2, spread: Vector2, inhale: Vector2) -> void:
	for i in _men.size():
		var man := _men[i]
		var chief: bool = man.name=="chief"
		var old: Array = joints[i]
		var torso: Transform3D = old[0]*man.torso
		var head: Transform3D = old[1]*man.head
		torso.basis = torso.basis.orthonormalized()
		head.basis = head.basis.orthonormalized()
		var rise := Vector3.ZERO
		if not chief:
			rise.y = maxf(0.0,(1.0-SINK)*(TALL-(torso*man.neck).y))
			torso.origin += rise
			head.origin += rise
		_set_row(man.first,torso)
		var collar: Vector3 = torso*man.neck
		collars[i] = collar
		faces[i] = head*man.face
		for k in NECK_STEPS.size():
			_set_row(man.first+1+k,_about(_between(torso.basis,head.basis,NECK_STEPS[k]),man.neck,collar))
		_set_row(man.first+HEAD,head)
		var pair := fposmod(time,22.8)
		var listen := _gesture(pair,LISTEN[man.name])
		var hands: Array[Transform3D] = []
		var leads: Array[Vector3] = []
		for side in 2:
			var arm: Dictionary = man.arms[side]
			var hand: Transform3D = old[2+side]*arm.inverse
			hand.basis = hand.basis.orthonormalized()
			hand.origin += rise
			if side==0 and listen>0.0:
				# Meet the new ear cup: from the hand's own path to a palm carried by the head.
				var held: Transform3D = head*man.pin
				var at: Vector3 = (hand*arm.wrist).lerp(held*arm.wrist,listen)
				hand = _about(_between(hand.basis,held.basis,listen),arm.wrist,at)
			var lead: Vector3 = torso.basis*arm.lead if arm.has("lead") else old[4+side]*arm.guide-torso*arm.shoulder
			var swing: float = arm.swing
			if arm.has("lead"): swing -= TUCK*smoothstep(-0.37,-0.10,atan2(torso.basis.z.x,torso.basis.z.z))
			var shoulder: Vector3 = torso*arm.shoulder
			lead = _elbow(arm,shoulder,hand*arm.wrist,lead,swing)-shoulder
			if not chief:
				# From the glove on the roof to the glove at the ear.
				var rest: Dictionary = PLANTED[side]
				var up := listen if side==0 else 0.0
				var flat := Basis(Vector3.UP,deg_to_rad(rest.turn))*Basis(Vector3.RIGHT,deg_to_rad(rest.tip))
				var down := _elbow(arm,shoulder,rest.at,torso.basis*rest.lead,0.0)-shoulder
				lead = down.normalized().lerp(lead.normalized(),up)
				hand = _about(_between(flat,hand.basis,up),arm.wrist,(rest.at as Vector3).lerp(hand*arm.wrist,up))
			hands.append(hand)
			leads.append(lead)
		# How far each hand's fingers close, in radians. The commander's fist lets go of the bar; his open glove straightens.
		var curl := Vector2(0.10*listen-0.16*spread.x+0.10*(support.x-0.3)*(1.0-listen),0.10*(support.y-0.3))
		if chief: curl = Vector2(0.09*(flex.x-0.35)-0.42*smoothstep(0.0,RELEASE,listen),0.09*(flex.y-0.35))
		var straighten := 0.95*(1.0-smoothstep(RELEASE,0.62,listen))+0.10*smoothstep(0.6,1.0,listen)+0.10*(flex.x-0.35)
		var lift: Vector3 = (man.front*0.0034+Vector3(0.0,0.0016,0.0))*(inhale.x if chief else inhale.y)
		var change := smoothstep(TAKE_OVER[man.name].x,TAKE_OVER[man.name].y,listen)
		for body: Dictionary in man.bodies:
			body.node.visible = change>0.0 if body.raised else change<1.0
			if not body.node.visible: continue
			body.material.set_shader_parameter("shown",Vector2(0.0,change) if body.raised else Vector2(change,1.0))
			var first: int = body.first
			var trunk: Transform3D = torso*body.torso
			_set_row(first,trunk)
			var arms := PackedVector3Array()
			for side in 2:
				var hand: Transform3D = hands[side]*body.arms[side].inverse
				var elbow := _arm(first+(NEAR if side==0 else FAR),body.arms[side],trunk,hand,leads[side])
				arms.append_array([trunk*body.arms[side].shoulder,elbow,hand*body.arms[side].wrist])
				var closes: float = straighten if chief and body.raised and side==0 else curl[side]
				_set_row(first+FINGERS+side,_curl(hand,body.arms[side].knuckles,closes-body.arms[side].closed))
			body.material.set_shader_parameter("arms",arms)
			_set_row(first+CHEST,Transform3D(trunk.basis,trunk.origin+torso.basis*lift))
	_texture.update(_rows)

## Turn the fingers towards the palm about the knuckles.
static func _curl(hand: Transform3D, knuckles: Transform3D, angle: float) -> Transform3D:
	return hand*knuckles*Transform3D(Basis(Vector3.BACK,angle),Vector3.ZERO)*knuckles.affine_inverse()

## Where the elbow is between a shoulder and a wrist: out to the side it leads to, turned by `swing`.
static func _elbow(arm: Dictionary, shoulder: Vector3, wrist: Vector3, lead: Vector3, swing: float) -> Vector3:
	var upper: float = arm.upper
	var fore: float = arm.fore
	var axis := shoulder.direction_to(wrist)
	var span := minf(shoulder.distance_to(wrist),0.9995*(upper+fore))
	var along := (upper*upper-fore*fore+span*span)/(2.0*span)
	var side := lead.slide(axis).normalized()
	side = side*cos(swing)+axis.cross(side)*sin(swing)
	return shoulder+axis*along+side*sqrt(maxf(upper*upper-along*along,1e-8))

## Two bones from the shoulder on the moving torso to the wrist on the moving hand, a rounded elbow
## and a forearm that turns over with the hand. Returns the elbow.
func _arm(row: int, arm: Dictionary, torso: Transform3D, hand: Transform3D, lead: Vector3) -> Vector3:
	var shoulder: Vector3 = torso*arm.shoulder
	var wrist: Vector3 = hand*arm.wrist
	var elbow := _elbow(arm,shoulder,wrist,lead,0.0)
	var axis := shoulder.direction_to(wrist)
	var hinge := lead.slide(axis).cross(axis)
	var above: Basis = _frame(elbow-shoulder,hinge)*arm.upper_rest
	var below: Basis = _frame(wrist-elbow,hinge)*arm.fore_rest
	for k: float in SHOULDER_STEPS:
		_set_row(row,_about(_between(torso.basis,above,k),arm.shoulder,shoulder))
		row += 1
	_set_row(row,_about(above,arm.shoulder,shoulder))
	row += 1
	for k: float in ELBOW_STEPS:
		_set_row(row,_about(_between(above,below,k),arm.elbow,elbow))
		row += 1
	_set_row(row,_about(below,arm.elbow,elbow))
	row += 1
	var forearm := elbow.direction_to(wrist)
	var over := (hand.basis*below.transposed()).get_rotation_quaternion()
	if over.w<0.0: over = -over
	var turn := 0.0 if over.get_angle()<0.00001 else over.get_axis().dot(forearm)*over.get_angle()
	var last := below
	for k: float in TURN_STEPS:
		last = Basis(forearm,turn*k)*below
		_set_row(row,_about(last,arm.elbow,elbow))
		row += 1
	_set_row(row,_about(_between(last,hand.basis,0.5),arm.wrist,wrist))
	_set_row(row+1,hand)
	return elbow
