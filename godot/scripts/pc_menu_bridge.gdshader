shader_type spatial;
#ifdef MENU_RECEIVER
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
#else
render_mode unshaded, cull_disabled, depth_draw_opaque, fog_disabled;
#endif

// Only used by the START preview. Each side has four deck nodes and two
// upper corners. Interpolation honours the PC's rounded positions exactly.
uniform vec3 anchors[12];
uniform vec4 section;
uniform float roof;
uniform float owner_id;
uniform sampler2D ownership : filter_nearest, repeat_disable;
uniform vec4 casts[12];
uniform float widths[12];
#ifndef MENU_RECEIVER
uniform bool paved;
uniform vec2 site;
uniform sampler2D road_detail : filter_linear_mipmap_anisotropic, repeat_enable;
#endif
varying vec3 local_point;
varying vec3 local_face;
varying vec3 to_eye;

vec3 side_at(int i,vec2 yz) {
    float y=yz.x;
    float inner=section.z;
    float t=section.y-inner;
    vec3 low=mix(anchors[i+1],anchors[i+2],0.5+0.5*y/inner);
    if(y< -inner)low=mix(anchors[i],anchors[i+1],(y+section.y)/t);
    if(y>inner)low=mix(anchors[i+2],anchors[i+3],(y-inner)/t);
    vec3 high=mix(anchors[i+4],anchors[i+5],0.5+0.5*y/roof);
    return mix(low,high,yz.y/section.w);
}

void vertex() {
    local_point=VERTEX;
    local_face=NORMAL;
    vec3 camera=mix(side_at(0,VERTEX.yz),side_at(6,VERTEX.yz),0.5+0.5*VERTEX.x/section.x);
    to_eye=-camera;
    VERTEX=vec3(camera.x,camera.z,-camera.y)/64.0;
}

float hash_site(vec2 p) {
    vec3 q=fract(p.xyx*vec3(0.1031,0.11369,0.13787));
    q+=dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float grain(vec2 p) {
    vec2 cell=floor(p);
    vec2 q=fract(p);
    q=q*q*(3.0-2.0*q);
    return mix(mix(hash_site(cell),hash_site(cell+vec2(1,0)),q.x),
               mix(hash_site(cell+vec2(0,1)),hash_site(cell+vec2(1,1)),q.x),q.y);
}
float cast_shade(vec2 p,float pixel) {
    float shade=0.0;
    for(int i=0;i<12;i++){
        vec2 a=casts[i].xy;
        vec2 d=casts[i].zw-a;
        vec2 v=p-a;
        float r=length(v-d*clamp(dot(v,d)/max(dot(d,d),0.01),0.0,1.0));
        float w=widths[i];
        float feather=3.5+min(pixel*0.38,28.0);
        shade=max(shade,1.0-smoothstep(w-feather,w+feather,r));
    }
    return shade;
}

void fragment() {
    vec3 p=local_point;
    vec3 n=normalize(local_face);
    vec3 footprint=fwidth(p);
    vec3 dx=dFdx(p),dy=dFdy(p);
    float pixel=max(length(dx),length(dy));
    vec3 id=round(texture(ownership,SCREEN_UV).rgb*255.0);
    float owner=id.r+256.0*id.g;
    // Never cover a later painter, an observed round or another source actor.
    if(owner>owner_id+0.25 || (abs(owner-owner_id)>0.25 && id.b>0.5) || id.b>254.5)discard;
#ifdef MENU_RECEIVER
    // The same sun vector continues across the water and approach verges.
    // A narrow diffuse contact under the stone returns falls off separately.
    vec2 bank=abs(p.xy)-section.xy;
    if(max(bank.x,bank.y)<0.0)discard;
    vec2 q=vec2(bank.x,bank.y-17.0);
    float d=length(max(abs(q)-vec2(37.0,85.0),vec2(0.0)));
    float contact=1.0-smoothstep(2.0,47.0,d);
    float apron=length(max(abs(q-vec2(15.0,6.0)*sign(p.xy))-vec2(38.0,89.0),vec2(0.0)));
    float shade=max(0.38*contact,0.56*(1.0-smoothstep(0.0,11.0,apron)));
    shade=max(shade,cast_shade(p.xy,pixel)*0.48);
    shade=max(shade,0.42*(1.0-smoothstep(0.0,60.0,bank.x))*(1.0-smoothstep(-90.0,0.0,bank.y)));
    ALBEDO=vec3(0.045,0.052,0.07);
    ALPHA=shade;
#else
    float kind=round(UV.x);
    vec2 plane=abs(n.z)>0.7 ? p.xy : vec2(p.x+p.y,p.z);
    float broad=grain(plane/62.0);
    float chips=grain(plane/8.0)-0.5;
    float pores=(grain(plane/2.0)-0.5)*(1.0-smoothstep(1.1,4.5,pixel));
    float drip=grain(plane*vec2(0.24,0.024));
    float pigment=0.89+0.22*broad+chips*0.115+pores*0.21;
    float sun=max(0.0,dot(n,vec3(-0.58,-0.34,0.74)));
    float under=1.0-smoothstep(0.0,65.0,p.z);
    vec3 colour;
    float gloss=0.0;
    if(kind<4.5 || kind>7.5) {
        // Faded grey-green enamel with a chalky upper face. Rust collects at
        // the sockets, and fine rain tracks follow gravity down the plate.
        vec3 steel=mix(vec3(0.254,0.292,0.288),vec3(0.45,0.472,0.410),broad);
        float lip=smoothstep(0.55,1.0,abs(UV2.x));
        if(kind==0.0)steel*=0.94-0.32*lip;
        if(kind==1.0)steel*=1.01+0.13*lip;
        if(kind==2.0)steel*=vec3(0.84,0.869,0.87);
        if(kind==3.0)steel*=1.06+0.22*lip;
        if(kind==4.0)steel=mix(steel,vec3(0.56,0.57,0.53),0.66);
        if(kind==8.0)steel*=0.54;
        if(kind==9.0)steel=vec3(0.48,0.485,0.434);
        float oxide=smoothstep(0.57,0.95,drip*0.46+broad*0.29+chips*0.47+under*0.20+lip*0.16);
        steel=mix(steel,vec3(0.42,0.245,0.135),oxide*0.81);
        // Cold reflected sky on the lacquer, warm runoff beneath the joints.
        float edge_light=lip*(1.0-oxide)*smoothstep(0.23,0.8,broad+chips*0.42);
        steel+=vec3(0.052,0.065,0.081)*edge_light;
        steel*=1.0-0.14*under*(1.0-drip);
        colour=steel*(0.97+0.08*drip);
        gloss=(0.025+0.044*max(n.z,0.0)+lip*0.038)*(1.0-oxide);
    } else if(kind==5.0) {
        float lane=abs(p.x)/section.x;
        float landing=section.y-abs(p.y);
        float wear=1.0-smoothstep(0.04,0.21,abs(abs(lane-0.39)-0.16));
        float grit=(grain(p.xy/vec2(6.0,16.0))-0.5)*(1.0-smoothstep(4.0,14.0,pixel));
        float strip=smoothstep(0.0,95.0,landing+grit*26.0);
        colour=mix(vec3(0.286,0.278,0.264),vec3(0.337,0.326,0.309),strip);
        // Same filtered asphalt as the approaches. Finer stone stays visible
        // at wheel height, with pale dust only along the sheltered edges.
        if(paved) {
            vec2 flip=vec2(1.0,-1.0);
            vec2 at=site+p.xy*flip;
            float stone=textureGrad(road_detail,at/96.0,dx.xy*flip/96.0,dy.xy*flip/96.0).r;
            float fines=textureGrad(road_detail,at/32.0,dx.xy*flip/32.0,dy.xy*flip/32.0).r;
            pigment=0.926+0.148*broad+0.11*pores+0.92*(stone-0.45463)+0.59*(fines-0.45463);
        }
        colour*=1.0-0.094*wear+chips*0.102+grit*0.118;
        float silt=smoothstep(0.63,0.86,lane+grit*0.106+chips*0.073);
        colour=mix(colour,vec3(0.46,0.409,0.324),silt*0.65);
        // Flush, sealed approach joints. Fade to their mean down the span.
        float joint=abs(landing-27.0);
        float f=max(footprint.y,0.2);
        colour*=1.0-0.48*clamp((1.6-joint)/f+0.5,0.0,1.0)*min(3.2/f,1.0);
        float kerb=smoothstep(0.76,0.89,lane);
        float shade=max(kerb*0.84,cast_shade(p.xy,pixel)*0.78);
        colour+=vec3(0.014,0.020,0.027)*wear*smoothstep(0.48,0.81,broad+grit*0.27);
        colour*=1.0-vec3(0.49,0.44,0.37)*shade;
    } else {
        colour=kind==6.0 ? vec3(0.494,0.451,0.38) : vec3(0.672,0.637,0.542);
        colour*=0.91+0.16*drip+0.13*chips+0.10*pores;
        if(kind==6.0)colour*=0.91+0.09*smoothstep(0.0,1.2,abs(mod(p.z,8.0)-4.0));
        colour*=mix(vec3(0.55,0.57,0.42),vec3(1.0),smoothstep(-16.0,21.0,p.z+chips*15.0));
    }
    float sky=clamp(0.5+0.5*n.z,0.0,1.0);
    vec3 fill=mix(vec3(0.39,0.35,0.275),vec3(0.77,0.825,0.92),sky);
    colour*=UV.y*pigment*(fill+vec3(0.67,0.62,0.53)*sun);
    colour+=vec3(0.92,0.965,1.0)*gloss*(sky*sky+0.38*sun);
    float haze=smoothstep(500.0,6000.0,length(to_eye));
    colour=mix(colour,vec3(0.62,0.705,0.76),haze*0.23);
    ALBEDO=OUTPUT_IS_SRGB ? colour : pow(max(colour,vec3(0.0)),vec3(2.2));
#endif
}
