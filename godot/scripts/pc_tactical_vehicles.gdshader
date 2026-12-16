shader_type spatial;
render_mode unshaded,cull_disabled,depth_draw_opaque,fog_disabled;

// Bespoke UV materials. OpenGL tangent normals are baked against the exact
// flat-shaded game mesh; UV V is flipped to the PNG's top-left convention.
uniform sampler2D tactical_vehicle_albedo: source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D tactical_vehicle_normal: filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D tactical_vehicle_orm: filter_linear_mipmap_anisotropic, repeat_disable;
varying float source_owner;
varying vec3 original_view;
varying float authored_height;
varying float material_family;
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

// Exact Tactical sun direction (matches pc_tactical_light.gdshaderinc).
const vec3 TV_SUN_RAW = vec3(-0.58,0.34,0.74);
const vec3 TV_SUN_DIR = TV_SUN_RAW * 1.00020006;

// Light rig, linear and display-referred: a white upward face in full sun
// reaches about 1.0, so model exposure matches the sRGB scenery it stands in.
// Named here so the sky and terrain palettes can be harmonised in one place.
const vec3 TV_SUN_TINT = vec3(1.00,0.955,0.865);      // 48-degree summer afternoon sun
const float TV_SUN_STRENGTH = 2.0;
const vec3 TV_SKY_AMBIENT = vec3(0.29,0.34,0.43);     // open-sky irradiance on an upward face
const vec3 TV_GROUND_AMBIENT = vec3(0.10,0.11,0.07);  // warm-green meadow bounce, downward face
// Combat-range rig: once the model is a few dozen pixels across (screen
// footprint 1.5 to 4.5 game units per pixel) it is lit flatter and darker, so
// a distant actor keeps at least HEAD's contrast against the meadow
// (measured on recorded cupola packets).
const float TV_FAR_SUN_STRENGTH = 0.78;
const float TV_FAR_AMBIENT_SCALE = 0.74;
const vec3 TV_SKY_ZENITH = vec3(0.30,0.44,0.64);      // sky radiance seen in reflections
const vec3 TV_SKY_HORIZON = vec3(0.56,0.62,0.65);
const vec3 TV_MEADOW_RADIANCE = vec3(0.11,0.13,0.05);
const vec3 TV_FIELD_DUST = vec3(0.42,0.38,0.29);      // sRGB dry field earth
const vec3 TV_CAKED_EARTH = vec3(0.25,0.21,0.15);     // sRGB damp earth in running-gear recesses

// Authored material families (pc_tactical_vehicle_assets.gd material_family).
const float TV_GENERIC=0.0;
const float TV_PAINT=1.0;
const float TV_METAL=2.0;
const float TV_RUBBER=3.0;
const float TV_TRACK=4.0;
const float TV_WHEEL=5.0;
const float TV_GLASS=6.0;
const float TV_CLOTH=7.0;
const float TV_PLASTER=8.0;
const float TV_MASONRY=9.0;
const float TV_ROOF=10.0;
const float TV_SHEET=11.0;
const float TV_CONCRETE=12.0;
const float TV_TIMBER=13.0;
const float TV_WRECK=14.0;
const float TV_ROTOR=15.0;
const float TV_ORGANIC=16.0;
const float TV_GROUND=17.0;
const float TV_MARKING=18.0;

// Single sRGB-to-output helper eliminates repeated OUTPUT_IS_SRGB ternaries.
vec3 tv_out(vec3 srgb) {
    vec3 c=clamp(srgb,vec3(0.0),vec3(1.0));
    return OUTPUT_IS_SRGB ? c : pow(c,vec3(2.2));
}

bool tv_is(float family,float id) { return abs(family-id)<0.5; }

// Sin-free quintic hash/noise, only ever sampled at texel-locked periods.
float tv_hash(vec2 p) {
    vec3 p3=fract(vec3(p.xyx)*0.1031);
    p3+=dot(p3,p3.yzx+33.33);
    return fract((p3.x+p3.y)*p3.z);
}
float tv_noise(vec2 p) {
    vec2 i=floor(p);vec2 f=fract(p);
    vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);
    return mix(mix(tv_hash(i),tv_hash(i+vec2(1.0,0.0)),u.x),
               mix(tv_hash(i+vec2(0.0,1.0)),tv_hash(i+vec2(1.0,1.0)),u.x),u.y);
}

// Largest singular value of a screen gradient. Unlike the longer of the
// two partials this stays constant as a diagonal facet rotates on screen.
float tv_major_axis(vec3 dx,vec3 dy) {
    float xx=dot(dx,dx);
    float yy=dot(dy,dy);
    return sqrt(0.5*(xx+yy+length(vec2(xx-yy,2.0*dot(dx,dy)))));
}

// Hemisphere irradiance: sky from above, meadow bounce from below.
vec3 tv_ambient(vec3 normal) {
    return mix(TV_GROUND_AMBIENT,TV_SKY_AMBIENT,clamp(normal.z*0.5+0.5,0.0,1.0));
}

// Analytic sky/horizon/meadow radiance for reflections, pre-blurred toward the
// hemisphere average as roughness rises. No actor or scene content is reflected.
vec3 tv_environment(vec3 ray,float rough) {
    float h=ray.z;
    vec3 sky=mix(TV_SKY_HORIZON,TV_SKY_ZENITH,smoothstep(0.0,0.6,h));
    float sdot=max(dot(ray,TV_SUN_DIR),0.0);
    sky+=vec3(0.20,0.18,0.12)*sdot*sdot*sdot*sdot*(1.0-rough);
    vec3 env=mix(TV_MEADOW_RADIANCE,sky,smoothstep(-0.10,0.06,h));
    vec3 blurred=mix(TV_GROUND_AMBIENT,TV_SKY_AMBIENT,clamp(h*0.5+0.5,0.0,1.0))*1.25;
    return mix(env,blurred,clamp(rough*rough*1.3,0.0,1.0));
}

vec3 tactical_vehicle_response(vec2 uv,vec2 dx,vec2 dy,vec3 face,vec3 eye,vec3 px,vec3 py,float combat) {
    vec3 base=textureGrad(tactical_vehicle_albedo,uv,dx,dy).rgb;
    vec3 map=textureGrad(tactical_vehicle_normal,uv,dx,dy).rgb*2.0-1.0;
    vec3 orm=textureGrad(tactical_vehicle_orm,uv,dx,dy).rgb;
    float family=material_family;
    // Texels per screen pixel drive every band limit below, so a
    // distant model converges to its filtered albedo and never sparkles.
    vec2 texels=vec2(textureSize(tactical_vehicle_albedo,0));
    float tpp=tv_major_axis(vec3(dx*texels,0.0),vec3(dy*texels,0.0));
    float detail=1.0-smoothstep(2.0,10.0,tpp);
    float det=dx.x*dy.y-dx.y*dy.x;
    vec3 normal=face;
    float area=length(dx)*length(dy);
    float map_length=length(map);
    // A fully minified map contributes nothing (detail 0): skip the frame.
    if(detail>0.0 && area>0.000000000001 && abs(det)>area*0.0001) {
        vec3 tangent=(px*dy.y-py*dx.y)/det;
        vec3 bitangent=(py*dx.x-px*dy.x)/det;
        tangent-=face*dot(face,tangent);
        bitangent-=face*dot(face,bitangent);
        if(dot(tangent,tangent)>0.00000001 && dot(bitangent,bitangent)>0.00000001) {
            tangent=normalize(tangent);
            // Match the orthonormal tangent frame used by Blender's bake,
            // including mirrored UV islands and the explicit V convention.
            float handedness=dot(cross(face,tangent),bitangent)<0.0 ? -1.0 : 1.0;
            bitangent=normalize(cross(face,tangent))*handedness;
            vec3 mapped=normalize(tangent*map.x-bitangent*map.y+face*max(map.z,0.05));
            normal=normalize(mix(face,mapped,detail));
        }
    }
    float h=authored_height;
    float ao=clamp(orm.r,0.0,1.0);
    float baked_ao=ao;
    float rough=clamp(orm.g,0.08,1.0);
    float metal=clamp(orm.b,0.0,1.0);
    bool structure=family>TV_CLOTH+0.5 && family<TV_TIMBER+0.5;
    // Stand-ins for an AO re-bake of the scenery. (1) The bake ran on the game
    // mesh, where coplanar and embedded parts (foundation courses on wall
    // faces, frames set into walls, flashings) read as fully occluded: exterior
    // texels baked at zero AO are bake holes, filled as a shallow recess (0.6).
    // (2) Frames, sills and stone quoins carry about 0.2 on exposed faces, so
    // sunlit timber and masonry keep 35% of their bake, render and roof 85%.
    if(structure) {
        ao=mix(0.6,ao,smoothstep(0.02,0.08,ao));
        baked_ao=ao;
        ao=mix(1.0,ao,tv_is(family,TV_TIMBER) || tv_is(family,TV_MASONRY) ? 0.35 : 0.85);
    }
    vec3 srgb=OUTPUT_IS_SRGB ? base : pow(max(base,vec3(0.0)),vec3(1.0/2.2));

    // Material definition from the authored family, never from albedo colour.
    if(tv_is(family,TV_SHEET)) {
        // Galvanised corrugated sheet: a metal, not matte blue-grey paint.
        // Stand-in for an ORM re-bake (authored rough 0.72, metal 0).
        // Dark painted sheet (doors, trim) stays paint.
        float painted=1.0-smoothstep(0.16,0.24,dot(srgb,vec3(0.2126,0.7152,0.0722)));
        metal=max(metal,0.5*(1.0-painted));rough=clamp(rough,0.36,mix(0.52,0.7,painted));
    }
    if(tv_is(family,TV_GLASS))rough=min(rough,0.12);
    // Slate, tile and roofing felt are semi-gloss: they mirror the bright sky.
    if(tv_is(family,TV_ROOF))rough=min(rough,0.40);
    // Stand-in for an albedo re-bake: metallic texels were authored near black
    // (about 40 sRGB), which a metal workflow renders as a dark hole. Lift
    // their reflectance colour to bare-steel level, keeping the authored hue.
    // Only authored vehicle metal is lifted; painted building panels and
    // doors keep their dark authored colour.
    float metal_lum=dot(srgb,vec3(0.2126,0.7152,0.0722));
    srgb=mix(srgb,srgb*clamp(0.50/max(metal_lum,0.02),1.0,3.5),smoothstep(0.45,0.7,orm.b)*(structure ? 0.0 : 1.0));
    if(tv_is(family,TV_PLASTER) || tv_is(family,TV_MASONRY) || tv_is(family,TV_CONCRETE) || tv_is(family,TV_ROOF) || tv_is(family,TV_CLOTH))metal=metal<0.45 ? 0.0 : metal;
    // Dark painted building panels and doors (albedo under about 0.2) are
    // paint, not metal: a metal workflow renders them black in shade.
    if(structure)metal*=smoothstep(0.16,0.24,metal_lum);
    // Texel-locked mineral grain (3-texel period) fades before it can alias.
    float grain_fade=1.0-smoothstep(0.75,1.5,tpp);
    if(grain_fade>0.001 && (structure || tv_is(family,TV_WRECK))) {
        float grain=tv_noise(uv*texels/3.0)-0.5;
        srgb*=1.0+grain*(tv_is(family,TV_PLASTER) ? 0.05 : 0.08)*grain_fade;
    }
    // Worn paint on exposed bevels shows bright bare steel that catches the sun.
    float bevel=length(map.xy)*detail;
    float wear=tv_is(family,TV_PAINT) || tv_is(family,TV_WHEEL) ? smoothstep(0.18,0.55,bevel)*smoothstep(0.55,0.9,ao)*(1.0-smoothstep(0.4,0.9,metal))*0.55 : 0.0;
    // Break up the bevel finish in texture space. At distance converge
    // to the original mean instead of sparkling as the camera moves.
    if(wear>0.0 && grain_fade>0.0) {
        float rubbed=tv_noise(uv*texels/5.0);
        wear*=1.0+0.72*(rubbed-0.5)*grain_fade;
    }
    if(structure) {
        float recess=(1.0-ao)*detail;
        srgb*=mix(vec3(1.0),vec3(0.86,0.9,0.94),recess);
    }
    srgb=mix(srgb,vec3(0.56,0.56,0.54),wear);
    metal=mix(metal,0.9,wear);rough=mix(rough,0.34,wear);

    // Grounding (colour only): dry field dust climbs the running gear and the
    // lowest hull, with damp earth caked into low recesses; walls get a splash
    // plinth. Coverage and silhouette are untouched.
    float vehicle=tv_is(family,TV_PAINT) || tv_is(family,TV_METAL) || tv_is(family,TV_RUBBER) || tv_is(family,TV_TRACK) || tv_is(family,TV_WHEEL) || tv_is(family,TV_WRECK) || tv_is(family,TV_GENERIC) ? 1.0 : 0.0;
    float running=tv_is(family,TV_RUBBER) || tv_is(family,TV_TRACK) || tv_is(family,TV_WHEEL) ? 1.0 : 0.0;
    float wall=tv_is(family,TV_PLASTER) || tv_is(family,TV_MASONRY) || tv_is(family,TV_TIMBER) || tv_is(family,TV_SHEET) || tv_is(family,TV_CONCRETE) ? 1.0 : 0.0;
    float reach=mix(mix(0.0,0.20,vehicle),0.34,running)+wall*0.07;
    if(reach>0.0) {
        float breakup=0.5;
        if(tpp<9.0)breakup=mix(0.5,tv_noise(uv*texels/18.0+vec2(7.3,2.1)),1.0-smoothstep(4.0,9.0,tpp));
        float dust=(1.0-smoothstep(reach*0.25,reach*(0.55+0.75*breakup),h))*smoothstep(-0.6,0.3,normal.z)*(1.0-metal*0.6)*(1.0-0.5*smoothstep(3.0,12.0,tpp));
        srgb=mix(srgb,TV_FIELD_DUST*mix(0.9,1.08,breakup),dust*(0.30+0.16*running));
        float caked=(1.0-smoothstep(0.02,reach*0.6,h))*(1.0-smoothstep(0.25,0.7,ao))*max(running,vehicle*0.5);
        srgb=mix(srgb,TV_CAKED_EARTH,caked*0.55);
        rough=mix(rough,1.0,max(dust,caked)*0.8);
        metal*=1.0-max(dust,caked)*0.8;
    }

    // Close-up finish anchored to the authored atlas. Keep fine grain out of
    // insignia and glazing; fade the two scales independently before minification.
    float near_finish=detail*(1.0-combat);
    if(near_finish>0.001 && !tv_is(family,TV_MARKING) && !tv_is(family,TV_GLASS)) {
        vec2 texel=uv*texels;
        float patina=tv_noise(texel/29.0+vec2(3.7,1.5))-0.5;
        float tooth=(tv_noise(texel/4.7)-0.5)*(1.0-smoothstep(1.0,2.5,tpp));
        float porous=tv_is(family,TV_WRECK) || tv_is(family,TV_ROOF) || tv_is(family,TV_MASONRY) ? 1.0 : 0.0;
        // Sun and rain leave pale high spots, while fines lodge in the baked
        // recesses. Char and masonry break up more strongly than enamel.
        float exposed=smoothstep(0.35,0.94,baked_ao);
        float relief=patina*(0.135+0.115*porous)+tooth*(0.074+0.07*porous);
        srgb*=1.0+near_finish*(relief-0.085*(1.0-exposed));
        float powder=near_finish*exposed*smoothstep(0.08,0.47,patina+0.25*tooth);
        srgb=mix(srgb,TV_FIELD_DUST,powder*(0.065+0.055*porous)*(1.0-metal));
        rough=clamp(rough+near_finish*(0.14*patina+0.08*tooth),0.12,1.0);
    }

    // Sun-side lift near the camera (HEAD's zenithal sun-fade): upward decks,
    // turret roofs and roofs read sun-bleached; flanks keep full colour.
    float zenith=smoothstep(0.55,0.96,normal.z)*(1.0-combat)*(1.0-metal);
    srgb=mix(srgb,srgb*vec3(1.06,1.055,1.02)+vec3(0.018,0.018,0.014),zenith*0.48);
    // ---- Light transport (linear) ----
    vec3 albedo=pow(clamp(srgb,vec3(0.0),vec3(1.0)),vec3(2.2));
    // Mipmapped normals shorten where detail averages out: widen the lobe
    // (Toksvig), and keep a footprint floor so distant facets cannot glint.
    float a=rough*rough;
    float a2=clamp(a*a+2.0*max(1.0-map_length,0.0)/max(map_length,0.05),0.0,1.0);
    a2=max(a2,smoothstep(1.5,8.0,tpp)*0.45);
    float ndl_raw=dot(normal,TV_SUN_DIR);
    float ndl=max(ndl_raw,0.0);
    float ndv=max(dot(normal,eye),0.04);
    // Undercarriage: the hull and fenders hide sky and sun from the running
    // gear and the belly. Height is the whole-model fraction (0 at the tracks).
    float under=vehicle*(1.0-smoothstep(0.06,0.34,h))*(1.0-max(normal.z,0.0)*0.6);
    float belly=vehicle*smoothstep(0.2,0.8,-normal.z)*(1.0-smoothstep(0.3,0.6,h));
    float hidden=(1.0-under*0.3)*(1.0-belly*0.3);
    // Shaded faces keep their full baked occlusion (the structure softening
    // above is for sunlit walls only). Stand-in for a soot-darkened wreck bake:
    // near the camera, char absorbs part of the sky fill on its shaded side.
    float shade_side=1.0-smoothstep(0.0,0.3,ndl_raw);
    float sky_vis=mix(ao,baked_ao,shade_side)*hidden;
    float soot=(tv_is(family,TV_WRECK) ? 0.4 : 0.0)*shade_side*(1.0-combat);
    sky_vis*=1.0-soot;
    // Baked occlusion also stands in for the missing self-shadow: cavity
    // floors see no sun. Near the camera only true cavities lose the sun, so
    // sunlit decks keep full form; at combat range partly enclosed faces dim
    // too, which keeps a distant actor dark against the meadow.
    // Scenery keeps the near response at any range: only actors need the
    // combat rig (it is never a tactical target and has no readability rule).
    float far=structure ? 0.0 : combat;
    float sun_near=smoothstep(0.0,0.3,ao)*(1.0-under*(0.1+0.3*(1.0-ao)));
    float sun_far=smoothstep(0.0,0.5,ao)*mix(0.85,1.0,ao)*(1.0-under*(0.15+0.45*(1.0-ao)));
    float sun_vis=mix(sun_near,sun_far,far);
    vec3 sun=TV_SUN_TINT*mix(TV_SUN_STRENGTH,TV_FAR_SUN_STRENGTH,far);
    vec3 irradiance=sun*ndl*sun_vis+tv_ambient(normal)*mix(1.0,TV_FAR_AMBIENT_SCALE,far)*sky_vis;
    // Double glazing reflects at two or more interfaces.
    vec3 f0=mix(vec3(tv_is(family,TV_GLASS) ? 0.08 : 0.04),max(albedo,vec3(0.18)),metal);
    vec3 diffuse=albedo*(1.0-metal)*irradiance;
    // GGX sun lobe with Smith-Schlick visibility; zero on unlit faces and in
    // the combat rig, so it is evaluated only where it can contribute.
    vec3 spec=vec3(0.0);
    if(ndl>0.0 && far<1.0) {
        vec3 sum=TV_SUN_DIR+eye;
        vec3 halfway=sum/max(length(sum),0.0001);
        float ndh=max(dot(normal,halfway),0.0);
        float vdh=clamp(dot(eye,halfway),0.0,1.0);
        float denom=ndh*ndh*(a2-1.0)+1.0;
        float distribution=a2/max(3.14159265*denom*denom,0.00001);
        float k=(rough+1.0)*(rough+1.0)*0.125;
        float visibility=1.0/max((ndv*(1.0-k)+k)*(ndl*(1.0-k)+k)*4.0,0.0001);
        float omt=1.0-vdh;
        vec3 fresnel=f0+(1.0-f0)*(omt*omt*omt*omt*omt);
        spec=distribution*visibility*fresnel*sun*ndl*sun_vis;
    }
    // Sky reflection with roughness-aware Fresnel toward the sky at grazing
    // angles; reflections that dip under the face are cut (horizon occlusion).
    vec3 ray=reflect(-eye,normal);
    // Pre-integrated GGX reflectance (Karis 2014 analytic fit): rough paint
    // keeps a faint grazing sheen instead of washing toward the sky, which
    // also keeps distant vehicles, seen almost edge-on, as dark as before.
    vec4 fit=rough*vec4(-1.0,-0.0275,-0.572,0.022)+vec4(1.0,0.0425,1.04,-0.04);
    float fit_a=min(fit.x*fit.x,exp2(-9.28*ndv))*fit.x+fit.y;
    vec3 env_f=f0*(fit.z-1.04*fit_a)+(fit.w+1.04*fit_a);
    float horizon=clamp(1.0+dot(ray,face)*1.5,0.0,1.0);
    float spec_occ=clamp(pow(ndv+ao,exp2(-16.0*rough-1.0))-1.0+ao,0.0,1.0);
    vec3 env=tv_environment(ray,rough)*env_f*horizon*horizon*spec_occ*hidden;
    // Glazing reflects the bright cumulus sky drawn behind the scene, not just
    // its blue average; the interior behind stays dark.
    if(tv_is(family,TV_GLASS))env*=2.4;
    // A soft grazing nap on canvas and uniforms, matte rubber and char.
    // Modulate by the actual sky exposure so seams and cavities stay dark.
    if(tv_is(family,TV_CLOTH)) {
        float rim=1.0-ndv;
        env+=tv_ambient(normal)*sqrt(albedo)*rim*rim*sky_vis*0.18;
    }
    if(tv_is(family,TV_RUBBER) || tv_is(family,TV_WRECK)) {
        float matte=(1.0-metal)*(1.0-combat);
        env*=1.0-0.28*matte;
        diffuse+=tv_ambient(normal)*albedo*sky_vis*shade_side*matte*0.16;
    }
    env*=1.0-soot;
    // Combat range: a vehicle a few pixels across keeps its HEAD-era dark
    // silhouette. Sub-pixel sheen and glints fade out instead of lifting it
    // toward the meadow (measured on recorded packets, see docs).
    vec3 lit=diffuse+min(spec,vec3(2.5))*(1.0-far)+env*(1.0-far*0.85);
    // Keep the hue and gradients of pale paint, slate and sunlit concrete.
    // The old per-channel shoulder still exceeded white at 1.043 linear.
    // Roll off the peak with unit slope at the knee, leaving midtones alone.
    float peak=max(max(lit.r,lit.g),lit.b);
    float over=max(peak-0.68,0.0);
    if(over>0.0)lit*=(0.68+over/(1.0+over/0.32))/peak;
    vec3 shown=pow(max(lit,vec3(0.0)),vec3(1.0/2.2));
    // Linear light with a tinted sky fill pulls painted colours together; keep
    // camouflage colour separation near the camera (no effect at combat range).
    float painted_colour=(tv_is(family,TV_PAINT) || tv_is(family,TV_CLOTH) || tv_is(family,TV_ROOF) || tv_is(family,TV_MARKING) ? 1.0 : 0.0)*(1.0-combat);
    float grey=dot(shown,vec3(0.2126,0.7152,0.0722));
    // Spend only available headroom on chroma, including warm pale cloth.
    float headroom=1.0-max(max(shown.r,shown.g),shown.b);
    // Ease into the ceiling. Clamping the boost to the full budget snapped
    // the brightest channel of every saturated highlight to exactly white.
    float target=0.35*painted_colour;
    float demand=target*max(1.0-headroom-grey,0.0);
    float boost=target*headroom/max(headroom+demand,0.0001);
    shown=max(shown+(shown-vec3(grey))*boost,vec3(0.0));
    return OUTPUT_IS_SRGB ? shown : pow(shown,vec3(2.2));
}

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
    ALBEDO=camera_basis_ready ? tactical_vehicle_response(UV,dx,dy,face,eye,px,py,combat) : textureGrad(tactical_vehicle_albedo,UV,dx,dy).rgb;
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
