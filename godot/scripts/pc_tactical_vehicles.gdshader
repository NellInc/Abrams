shader_type spatial;
render_mode unshaded,cull_disabled,depth_draw_opaque,fog_disabled;

// Exact Tactical sun direction (matches pc_tactical_light.gdshaderinc).
const vec3 TV_SUN_RAW = vec3(-0.58,0.34,0.74);
#include "res://scripts/tactical_surface.gdshaderinc"
varying float source_owner;
varying vec3 original_view;
uniform sampler2D source_ownership: filter_nearest, repeat_disable;
uniform mat3 camera_to_local;
uniform vec3 world_origin;
uniform bool camera_basis_ready=false;
uniform float instance_owner=0.0;
uniform bool strict_source_coverage=false;
uniform bool source_piecewise=false;
uniform bool source_group=false;
uniform bool source_round=false;
uniform vec2 source_round_center;
uniform vec2 source_round_radii;
uniform vec3 source_projection;
uniform mat3 source_group_basis;
uniform vec3 source_group_origin;
uniform vec3 source_camera;
uniform vec3 source_cu;
uniform vec3 source_cv;
uniform vec3 source_cn;
uniform vec3 source_anchors[16];

#ifdef TACTICAL_DECK
// One painter-ordered deck at a time. The only casters are that deck's own
// verified original spans. No shadow meshes, sampling another actor or scene.
varying vec2 deck_point;
uniform int bridge_count=0;
uniform int bridge_feet=0;
uniform vec4 bridge_members[25];

vec3 deck_shadow(vec3 p,vec3 dx,vec3 dy) {
    vec2 slope=TV_SUN_RAW.xy/TV_SUN_RAW.z;
    vec2 plane=p.xy-p.z*slope;
    vec2 px=dx.xy-dx.z*slope;
    vec2 py=dy.xy-dy.z*slope;
    float shadow=0.0;
    float foot=10000.0;
    float bolt=10000.0;
    for(int i=0;i<25;i++) {
        if(i>=bridge_count)break;
        vec4 segment=bridge_members[i];
        if(i<bridge_feet) {
            // Chamfered bearing plate. The source bridges have their long
            // axis along world X or Y; the same plate fits either direction.
            vec2 offset=abs(plane-segment.xy);
            foot=min(foot,max(max(offset.x,offset.y),0.565*(offset.x+offset.y)));
            bolt=min(bolt,length(offset-vec2(22.0)));
        }
        vec2 d=segment.zw-segment.xy;
        float dd=dot(d,d);
        if(dd<0.01)continue;
        vec2 r=plane-segment.xy;
        float dist=length(r-d*clamp(dot(r,d)/dd,0.0,1.0));
        vec2 normal=vec2(d.y,-d.x)*inversesqrt(dd);
        float blur=3.0+0.5*(abs(dot(px,normal))+abs(dot(py,normal)));
        float cover=(1.0-smoothstep(9.0-blur,9.0+blur,dist))*min(1.0,13.0/blur);
        shadow=max(shadow,cover);
    }
    return vec3(shadow,foot,bolt);
}

vec3 deck_finish(vec3 base,vec2 p,vec2 pixel,vec3 contact) {
    // Preserve the baked panel seams and original damage cutouts. Wheel
    // polish, fine aggregate and dust run continuously across atlas islands.
    vec3 deck=OUTPUT_IS_SRGB ? base : pow(max(base,vec3(0.0)),vec3(1.0/2.2));
    float x=abs(p.x);
    float across=max(0.004,pixel.x);
    float detail=1.0-smoothstep(0.13,0.65,across);
    float mottling=(tv_noise(p*vec2(4.0,0.008))-0.5)*(1.0-smoothstep(34.0,145.0,pixel.y))*detail;
    float aggregate=(tv_noise(p*vec2(53.0,0.16))-0.5)*(1.0-smoothstep(0.008,0.035,across))*(1.0-smoothstep(2.5,7.5,pixel.y));
    float tracks=(1.0-smoothstep(0.045,0.23+across,abs(x-0.46+0.028*mottling)))*detail;
    deck*=vec3(0.97,0.96,0.94)*(1.0+0.22*mottling+0.16*aggregate-0.17*tracks);
    deck*=1.0-0.10*smoothstep(0.64,0.99,x);
    // A recessed rain channel, bright bevel and painted end cap. Filter
    // across the kerb separately from the long grazing footprint along it.
    float blur=clamp(0.52*across,0.006,0.25);
    float outer=max(0.06,blur);
    float inset=max(0.105,1.8*blur);
    float edge=1.0-x;
    float trim=1.0-smoothstep(inset-blur,inset+blur,edge);
    float rim=1.0-smoothstep(outer-blur,outer+blur,edge);
    float channel=1.0-smoothstep(inset+0.038-blur,inset+0.038+blur,edge);
    float fade=1.0-smoothstep(0.38,1.3,across);
    vec3 cap=vec3(0.225,0.261,0.25)*(0.94+0.52*mottling+0.29*aggregate);
    vec3 bevel=vec3(0.704,0.667,0.566)*(0.96+0.31*mottling+0.18*aggregate);
    vec3 trim_colour=deck*(1.0-channel)+vec3(0.15,0.175,0.165)*(channel-trim)+bevel*(trim-rim)+cap*rim;
    deck=mix(deck,trim_colour,fade);
    // Dark bearing pads and a sun-catching edge at actual truss contacts.
    // Unlike an added plinth, this cannot close a gap in a broken bridge.
    float feather=clamp(0.36*max(pixel.y,240.0*across),1.4,19.0);
    float pad=1.0-smoothstep(40.0-feather,40.0+feather,contact.y);
    float shoe=1.0-smoothstep(34.0-feather,34.0+feather,contact.y);
    vec3 socket=mix(vec3(0.16,0.165,0.155),vec3(0.32,0.39,0.39),smoothstep(7.0,23.0,contact.y));
    float nut=(1.0-smoothstep(1.5,5.0,contact.z))*(1.0-smoothstep(2.0,6.0,feather));
    socket+=vec3(0.50,0.44,0.32)*nut;
    deck=mix(deck,deck*(1.0-pad)+vec3(0.21,0.19,0.155)*(pad-shoe)+socket*shoe,fade);
    deck*=vec3(1.0)-vec3(0.37,0.32,0.245)*contact.x;
    return tv_out(deck);
}
#endif

void vertex() {
#ifdef TACTICAL_DECK
    deck_point=CUSTOM0.xy;
#endif
    // Rigid groups carry actual model coordinates. Affine fallback faces
    // carry anchor coefficients, which must never be used as paint space.
    skin_point=source_group ? VERTEX : vec3(0.0);
    body_fit=(farm_skin || !source_group) ? vec4(0.0) : CUSTOM1;
    VERTEX=field_roll(VERTEX,body_fit);
    cow_normal=vec3(0.0);
    if(farm_skin && source_group && CUSTOM1.x>0.5) {
        vec3 n=CUSTOM1.yzw;
        VERTEX=tv_pasture(VERTEX,CUSTOM1.x,pasture_seconds,n);
        vec3 local_n=camera_to_local*(source_group_basis*n);
        cow_normal=normalize(vec3(local_n.x,-local_n.y,local_n.z));
    }
    canopy_normal=vec3(0.0);
    cabin_ray=vec3(0.0);
    if((hind_skin || road_seat.w>0.0) && source_group) {
        cabin_ray=VERTEX+inverse(source_group_basis)*source_group_origin;
    }
    if(hind_skin && source_group) {
        vec3 crown=camera_to_local*(source_group_basis*tv_crown_gradient(VERTEX));
        canopy_normal=vec3(crown.x,-crown.y,crown.z);
    }
    source_owner=instance_owner;
    authored_height=source_round ? 1.0 : UV2.y;
    // UV2.x carries the authored material family above 4096; the low part is
    // the piecewise anchor triple for face meshes.
    material_family=source_round ? 0.0 : floor((UV2.x+0.5)/4096.0);
    vec3 raw;
    if(source_round) {
        // Observed spans own complete pixel cells, including the final row.
        // Centre the volume on those cells and reach their outer half-pixels;
        // fragment ownership still clips to the exact original round writes.
        vec2 pixel=source_round_center+vec2(0.5)
            +vec2(VERTEX.x,-VERTEX.z)*(source_round_radii+vec2(0.5));
        float depth=1024.0+VERTEX.y*source_round_radii.y*1024.0/source_projection.x;
        raw=vec3((pixel.x-source_projection.y)*depth/source_projection.x,depth,
                 (source_projection.z-pixel.y)*depth/source_projection.x);
    }
    else if(source_group) raw=source_group_origin+source_group_basis*VERTEX;
    else if(source_piecewise) {
        int packed=int(round(UV2.x))%4096;
        int ia=packed%16;int ib=(packed/16)%16;int ic=packed/256;
        raw=source_anchors[ia]*VERTEX.x+source_anchors[ib]*VERTEX.y+source_anchors[ic]*(1.0-VERTEX.x-VERTEX.y)+source_cn*VERTEX.z;
    } else raw=source_camera+source_cu*VERTEX.x+source_cv*VERTEX.y+source_cn*VERTEX.z;
    original_view=raw;
    VERTEX=vec3(raw.x,raw.z,-raw.y)/64.0;
}

void fragment() {
    // Evaluate all derivatives before the authoritative visibility discard.
    vec2 dx=dFdx(UV);vec2 dy=dFdy(UV);
    vec3 sx=dFdx(skin_point), sy=dFdy(skin_point);
    vec3 local=camera_to_local*original_view;
    vec3 relative=vec3(local.x,-local.y,local.z);
    vec3 px=dFdx(relative);vec3 py=dFdy(relative);
#ifdef TACTICAL_DECK
    vec2 deck_pixel=fwidth(deck_point);
#endif
    vec3 face=cross(px,py);
    // Combat range from the unforeshortened screen footprint in game units:
    // about 0.1-0.5 per pixel for a model filling the view, 5-40 for an actor a
    // few dozen pixels across. Texel footprint cannot decide this, because a
    // grazing deck or a dense atlas island minifies its texture up close.
    // The shorter screen-axis derivative still includes foreshortening on
    // diagonal facets. Use the minor singular value of the position gradient:
    // area / major axis. Rotating a facet on screen now keeps its light rig.
    float magnitude=length(face);
    float major=tv_major_axis(px,py);
    float combat=smoothstep(1.5,4.5,magnitude/max(major,0.000001));
    if(magnitude>0.000001) {
        face=face/magnitude;
        if(dot(face,relative)>0.0)face=-face;
    } else {
        face=vec3(0.0,0.0,1.0);
    }
    vec3 eye=-relative/max(length(relative),0.0001);
    // Original painter ownership protects every other nonterrain source pixel
    // (byte 8), observed line (64), round write (255), and later terrain owner.
    // Release the old self silhouette only over empty/earlier terrain coverage.
    vec3 owner=texture(source_ownership,SCREEN_UV).rgb;
    vec2 packed=round(owner.rg*255.0);
    float source_id=packed.x+packed.y*256.0;
    float coverage=round(owner.b*255.0);
    bool own_surface=abs(source_id-source_owner)<0.25 && coverage==(source_round ? 255.0 : 8.0);
    bool earlier_background=!strict_source_coverage && source_id<source_owner-0.25 && coverage==0.0;
    if(!own_surface && !earlier_background)discard;
    ALBEDO=camera_basis_ready ? tactical_vehicle_response(UV,dx,dy,face,eye,px,py,combat,sx,sy) : textureGrad(tactical_vehicle_albedo,UV,dx,dy).rgb;
#ifdef TACTICAL_DECK
    if(camera_basis_ready && tv_is(material_family,TV_CONCRETE)) {
        ALBEDO=deck_finish(ALBEDO,deck_point,deck_pixel,deck_shadow(relative,px,py));
    }
#endif
    // Lower-body/footing shade: the meadow hides the lower sky. It also keeps
    // a distant vehicle's mean luminance at the accepted HEAD level. Heights
    // come from whole admitted model bounds, never per-group camera fits.
    // This affects only pixels admitted above, with no projected terrain shadow.
    if(camera_basis_ready) {
        float footing=(1.0-smoothstep(0.0,0.30,authored_height))*0.52+(1.0-smoothstep(0.0,0.10,authored_height))*0.48;
        float grounding=1.0-footing*mix(0.14,0.38,1.0-clamp(face.z*0.5+0.5,0.0,1.0));
        vec3 ungrounded=ALBEDO;
        ALBEDO*=OUTPUT_IS_SRGB ? grounding : pow(grounding,2.2);
        // Shade never pushes a pixel below the first linear 8-bit step, where it
        // would read as uncovered; pixels already that dark stay as they are.
        ALBEDO=max(ALBEDO,min(ungrounded,vec3(OUTPUT_IS_SRGB ? 16.0/255.0 : 0.0025)));
    }
    ALBEDO+=field_spill(relative,576.);
    float dist=length(relative);
    // Haze starts 600 units out; nearer pixels skip the air-light evaluation.
    if(camera_basis_ready && world_origin.z>0.0 && dist>600.0) {
        float start_z=max(world_origin.z,0.0);
        float end_z=max(world_origin.z+relative.z,0.0);
        float ea=exp2(-start_z/512.0);
        float eb=exp2(-end_z/512.0);
        float dz=(end_z-start_z)/512.0;
        float dens=0.35+0.65*clamp(abs(dz)<0.002 ? (ea+eb)*0.5 : (ea-eb)/(dz*0.69314718),0.0,1.0);
        float haze=clamp((1.0-exp2(-max(dist-600.0,0.0)/9000.0))*dens*0.14,0.0,0.14);
        vec3 dir=relative/max(dist,0.0001);
        float hd=dot(dir,TV_SUN_DIR);
        float warm=max(hd,0.0); warm*=warm;
        float cool=max(-hd,0.0); cool*=cool;
        vec3 air=mix(vec3(0.71,0.77,0.825),vec3(0.825,0.81,0.745),warm)*mix(vec3(1.0),vec3(0.985,1.0,1.012),cool);
        ALBEDO=mix(ALBEDO,tv_out(air),haze);
    }
}
