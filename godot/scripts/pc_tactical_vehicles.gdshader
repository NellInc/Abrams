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

// Single sRGB-to-output helper eliminates repeated OUTPUT_IS_SRGB ternaries.
vec3 tv_out(vec3 srgb) {
    vec3 c=clamp(srgb,vec3(0.0),vec3(1.0));
    return OUTPUT_IS_SRGB ? c : pow(c,vec3(2.2));
}

// Exact Tactical sun direction (matches pc_tactical_light.gdshaderinc).
const vec3 TV_SUN_RAW = vec3(-0.58,0.34,0.74);
const vec3 TV_SUN_DIR = TV_SUN_RAW * 1.00020006;

vec3 tactical_daylight(vec3 base,vec3 normal,vec3 eye,float sheen) {
    float sun=max(dot(normal,TV_SUN_DIR),0.0);
    float sky=clamp(normal.z*0.5+0.5,0.0,1.0);
    float ground_bounce=clamp(-normal.z,0.0,1.0);
    // Crisp sculptural European afternoon sunlight vs cool cerulean open-sky shadow fill
    // and warm sunlit Fulda meadow ground-bounce under sponsons, bellies, and eaves.
    vec3 sky_fill=mix(vec3(0.84,0.945,1.095),vec3(0.96,1.02,1.08),sky);
    vec3 tint=mix(sky_fill,vec3(1.08,1.042,0.925),sun);
    tint*=0.56+sky*0.19+sun*0.43;
    vec3 bounce=vec3(0.175,0.190,0.095)*ground_bounce*(0.60+0.40*(1.0-sun));
    vec3 total_light=tint+bounce;
    return base*(OUTPUT_IS_SRGB ? total_light : pow(max(total_light,vec3(0.0)),vec3(2.2)));
}

// Sin-free quintic hash/noise for Nyquist-filtered micro-weathering & sky cloud reflections.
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

// Analytic European daylight sky/horizon/meadow reflection hemisphere (zero
// extra textures or actor reflections) for Fresnel IBL on armour, metal, and glass.
vec3 tactical_vehicle_env(vec3 ray,float rough) {
    vec3 d=ray/max(length(ray),0.0001);
    float sdot=max(dot(d,TV_SUN_DIR),0.0);
    float warm=sdot*sdot;
    vec3 horizon=mix(vec3(0.74,0.80,0.855),vec3(0.86,0.83,0.755),warm);
    vec3 zenith=vec3(0.32,0.58,0.86);
    float h=clamp(d.z,0.0,1.0);
    vec3 sky=mix(horizon,zenith,smoothstep(0.0,0.52,h));
    // Crisp backlit cumulus cloud bands + luminous pale horizon-reflection streak in the
    // reflection hemisphere bring angled truck windshields, vision blocks & windows to life.
    vec2 cp=d.xy/(h+0.32)*vec2(1.8,3.6);
    float cl=smoothstep(0.40,0.72,tv_noise(cp+vec2(4.7,9.2))*0.64+tv_noise(cp*2.4+vec2(11.3,5.1))*0.36)*smoothstep(0.0,0.12,h)*(1.0-rough*0.85);
    sky=mix(sky,vec3(0.98,0.985,0.95),cl*0.60);
    // Soft sunlit aureole + pale horizon sky-band sheen for crisp windshield reflections.
    float hb=(d.z-0.05)/0.14;
    float h_band=exp(-(hb*hb))*(1.0-rough*0.75);
    sky+=vec3(0.24,0.215,0.15)*pow(sdot,5.5)*(1.0-rough*0.65)+vec3(0.14,0.165,0.18)*h_band;
    vec3 meadow=mix(vec3(0.27,0.31,0.18),vec3(0.16,0.20,0.12),clamp(-d.z,0.0,1.0));
    vec3 env=mix(meadow,sky,smoothstep(-0.12,0.12,d.z));
    // Rough satin surfaces sample a wider blurred lobe toward neutral sky/meadow.
    vec3 diffuse_env=mix(vec3(0.24,0.27,0.18),vec3(0.62,0.72,0.80),clamp(d.z*0.5+0.5,0.0,1.0));
    env=mix(env,diffuse_env,clamp(rough*rough,0.0,0.85));
    return tv_out(env);
}

vec3 tactical_vehicle_response(vec2 uv,vec2 dx,vec2 dy,vec3 face,vec3 eye,vec3 px,vec3 py) {
    vec3 base=textureGrad(tactical_vehicle_albedo,uv,dx,dy).rgb;
    vec3 map=textureGrad(tactical_vehicle_normal,uv,dx,dy).rgb*2.0-1.0;
    vec3 orm=textureGrad(tactical_vehicle_orm,uv,dx,dy).rgb;
    float det=dx.x*dy.y-dx.y*dy.x;
    vec3 normal=face;
    float area=length(dx)*length(dy);
    vec3 m_tangent=vec3(0.0);vec3 m_bitangent=vec3(0.0);bool has_tb=false;
    if(area>0.000000000001 && abs(det)>area*0.0001) {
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
            m_tangent=tangent;m_bitangent=bitangent;has_tb=true;
            normal=normalize(tangent*map.x-bitangent*map.y+face*max(map.z,0.05));
        }
    }
    float occlusion=clamp(orm.r,0.0,1.0);
    float rough=clamp(orm.g,0.20,1.0);
    float metallic=clamp(orm.b,0.0,1.0);
    // Nyquist-filtered world-space surface tactility & weathering for architectural
    // roofs, stucco walls, farm paddocks, and matte hulls (protects flags/insignia).
    vec3 base_srgb=OUTPUT_IS_SRGB ? base : pow(max(base,vec3(0.0)),vec3(1.0/2.2));
    float max_c=max(base_srgb.r,max(base_srgb.g,base_srgb.b));
    float min_c=min(base_srgb.r,min(base_srgb.g,base_srgb.b));
    float chroma=max_c-min_c;
    // Keep vivid pure-red/blue flags & crisp white markings untouched.
    float flag_guard=1.0-smoothstep(0.32,0.52,chroma)*step(0.18,abs(base_srgb.r-base_srgb.g));
    float uv_px=max(length(dx),length(dy));
    float f_broad=1.0-smoothstep(0.18,0.62,uv_px*36.0);
    float f_mid=1.0-smoothstep(0.18,0.62,uv_px*110.0);
    float f_fine=1.0-smoothstep(0.18,0.62,uv_px*280.0);
    const mat2 rot1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
    float n0=f_broad>0.001 ? tv_noise(uv*36.0+vec2(3.1,7.4)) : 0.5;
    float n1=f_mid>0.001 ? tv_noise((rot1*uv)*110.0+vec2(14.6,5.8)) : 0.5;
    float n2=f_fine>0.001 ? tv_noise(uv*280.0+vec2(29.3,18.2)) : 0.5;
    float matte_w=smoothstep(0.46,0.78,rough)*(1.0-metallic*0.85)*flag_guard;
    // Ultra-subtle UV-locked rolled-armour / hand-troweled stucco micro-normal relief
    // (strictly Nyquist-filtered, never touches glass or flags) so grazing sunlight
    // rakes organically across large flat tank plates and farmhouse plaster walls.
    if(has_tb && matte_w>0.01 && f_fine>0.001) {
        float nx=tv_noise(uv*280.0+vec2(29.8,18.2))-n2;
        float ny=tv_noise(uv*280.0+vec2(29.3,18.7))-n2;
        normal=normalize(normal+(m_tangent*nx+m_bitangent*ny)*(0.14*matte_w*f_fine));
    }
    vec3 micro_srgb=base_srgb;
    float wall_streak_gloss=0.0;
    if(matte_w>0.01 && (f_broad+f_mid+f_fine)>0.001) {
        // Lush farm courtyard paddock turf (green upward-facing matte surfaces).
        float is_turf=smoothstep(0.03,0.11,base_srgb.g-max(base_srgb.r,base_srgb.b)*0.94)*smoothstep(0.75,0.95,face.z);
        // Warm terracotta / pitched roof tiles (warm orange/ochre sloped surfaces).
        float is_tile=smoothstep(0.08,0.22,base_srgb.r-base_srgb.b)*smoothstep(0.28,0.75,face.z)*smoothstep(0.95,0.78,face.z);
        // General weathered plaster/galvanized roof/armour micro-grain.
        float grain=(n0-0.5)*0.11*f_broad+(n1-0.5)*0.12*f_mid+(n2-0.5)*0.10*f_fine;
        micro_srgb*=1.0+grain*matte_w;
        if(is_turf>0.01) {
            // Harmonize German farmhouse cow-paddock turf with surrounding Fulda olive
            // pasture: trampled grazing earth, lush clover hollows & dainty daisy flecks.
            float worn=smoothstep(0.48,0.82,n0*0.58+n1*0.42)*max(f_broad,f_mid);
            float lush=smoothstep(0.44,0.14,n0*0.55+n1*0.45)*max(f_broad,f_mid);
            vec3 turf=micro_srgb*vec3(1.06,1.01,0.78);
            turf=mix(turf,turf*vec3(1.18,1.03,0.74),worn*0.66);
            turf=mix(turf,turf*vec3(0.84,0.98,0.76),lush*0.54);
            turf*=1.0+(n2-0.5)*0.24*f_fine;
            float daisy=smoothstep(0.88,0.97,n2)*smoothstep(0.35,0.75,n1)*f_fine;
            turf=mix(turf,mix(vec3(0.86,0.84,0.72),vec3(0.84,0.74,0.20),step(0.55,n0)),daisy*0.48);
            micro_srgb=mix(micro_srgb,turf,is_turf);
        }
        if(is_tile>0.01) {
            // Aged Hessian kiln-fired terracotta roof patina: burnt-sienna & warm clay-ochre
            // individual tile shifts, subtle mossy roof-slope patina & aged eave darkening.
            float moss=smoothstep(0.54,0.86,n0*0.52+n1*0.48)*max(f_broad,f_mid);
            float kiln=smoothstep(0.32,0.84,n1*0.60+n2*0.40)*max(f_mid,f_fine);
            float dark_tile=smoothstep(0.68,0.92,tv_noise(uv*82.0+vec2(17.2,8.4)))*f_mid;
            vec3 tile_c=micro_srgb*vec3(0.92,0.84,0.78);
            tile_c=mix(tile_c*vec3(0.84,0.76,0.72),tile_c*vec3(1.14,0.99,0.84),kiln);
            tile_c*=1.0-dark_tile*0.18;
            tile_c=mix(tile_c,tile_c*vec3(0.76,0.96,0.72),moss*0.44);
            micro_srgb=mix(micro_srgb,tile_c,is_tile);
        }
        // Subtle vertical rain-runoff & roof-drip grime streaks on matte walls,
        // ruined masonry, and vertical armour flanks (UV-locked & Nyquist-filtered),
        // plus architectural roof-eave overhang shadow & Fulda earth plinth splash.
        float is_wall=smoothstep(0.48,0.10,abs(face.z))*matte_w;
        if(is_wall>0.01) {
            float streak_a=f_mid>0.001 ? smoothstep(0.52,0.88,tv_noise(vec2(uv.x*140.0,uv.y*26.0)+vec2(6.2,3.7)))*0.14*f_mid : 0.0;
            float streak_b=f_fine>0.001 ? smoothstep(0.58,0.92,tv_noise(vec2(uv.x*260.0,uv.y*52.0)+vec2(19.4,11.8)))*0.10*f_fine : 0.0;
            float drip_w=0.65+0.35*(1.0-smoothstep(0.25,0.92,authored_height));
            wall_streak_gloss=(streak_a+streak_b)*drip_w*is_wall;
            micro_srgb*=1.0-wall_streak_gloss;
            // Pale stucco/masonry walls and industrial metal hangars gain a grounded damp
            // earth plinth at the base and crisp roof-eave overhang shading near the top.
            float wall_body=smoothstep(0.22,0.52,min_c)*is_wall;
            float plinth=smoothstep(0.20,0.01,authored_height)*wall_body;
            float eave_ao=smoothstep(0.42,0.78,authored_height)*smoothstep(0.86,0.44,occlusion)*wall_body;
            micro_srgb=mix(micro_srgb,micro_srgb*vec3(0.80,0.79,0.66),plinth*0.68);
            micro_srgb*=1.0-eave_ao*0.26;
        }
        // Weathered moss, cool blue-slate tile shifts & warm zinc-oxidation flecks
        // on grey German slate roofs and galvanized hangars.
        float is_slate=smoothstep(0.10,0.03,chroma)*smoothstep(0.16,0.58,base_srgb.b)*smoothstep(0.26,0.88,face.z)*matte_w;
        if(is_slate>0.01) {
            float slate_moss=smoothstep(0.62,0.88,n0*0.50+n1*0.50)*max(f_broad,f_mid);
            float zinc_oxid=smoothstep(0.60,0.90,n1*0.55+n2*0.45)*f_mid;
            float slate_var=tv_noise(uv*96.0+vec2(11.3,19.7));
            vec3 roof_c=micro_srgb*mix(vec3(0.91,0.95,1.03),vec3(1.05,1.02,0.96),slate_var*max(f_mid,f_fine));
            roof_c=mix(roof_c,roof_c*vec3(0.82,0.97,0.76),slate_moss*0.40);
            roof_c=mix(roof_c,roof_c*vec3(1.06,1.02,0.94),zinc_oxid*0.34);
            micro_srgb=mix(micro_srgb,roof_c,is_slate);
        }
        // Weathered bridge concrete & stone roadway wear (upward pale neutral decks,
        // keeping vivid painted markings untouched).
        float is_concrete=smoothstep(0.09,0.02,chroma)*smoothstep(0.42,0.68,min_c)*smoothstep(0.86,0.68,max_c)*smoothstep(0.72,0.96,face.z)*matte_w;
        if(is_concrete>0.01) {
            float deck_wear=smoothstep(0.45,0.84,n0*0.55+n1*0.45)*max(f_broad,f_mid);
            float deck_grit=(n2-0.5)*0.18*f_fine;
            vec3 conc_c=mix(micro_srgb*vec3(0.95,0.95,0.92),micro_srgb*vec3(0.84,0.82,0.76),deck_wear*0.55)*(1.0+deck_grit);
            micro_srgb=mix(micro_srgb,conc_c,is_concrete);
        }
        // Charred destroyed tank wrecks (dark matte scorched armour): blistered soot grain,
        // warm iron-oxide rust blooming inside blast crevices & pale ash dust on upper plates.
        float is_char=smoothstep(0.32,0.16,max_c)*smoothstep(0.18,0.05,chroma)*matte_w;
        if(is_char>0.01) {
            float rust_n=smoothstep(0.50,0.84,n0*0.45+n1*0.55)*smoothstep(0.76,0.34,occlusion)*max(f_broad,f_mid);
            float ash_n=smoothstep(0.56,0.88,n1*0.50+n2*0.50)*smoothstep(0.45,0.90,face.z)*max(f_mid,f_fine);
            vec3 char_c=mix(micro_srgb,vec3(0.32,0.165,0.085),rust_n*0.58);
            char_c=mix(char_c,vec3(0.38,0.37,0.34),ash_n*0.28);
            micro_srgb=mix(micro_srgb,char_c,is_char);
        }
    }
    vec3 micro_base=tv_out(micro_srgb);
    // Scale-model zenithal sun-fade modulation: upward-facing turret roofs and hull decks
    // gain subtle sun-baked chalky lift while lower vertical flanks stay deeply saturated.
    float zenithal=smoothstep(0.55,0.96,normal.z)*matte_w;
    vec3 sun_fade=tv_out(micro_srgb*vec3(1.06,1.055,1.02)+vec3(0.018,0.018,0.014));
    micro_base=mix(micro_base,sun_fade,zenithal*0.48);
    // Subtle carbonized engine-deck & turbine exhaust soot settling into recessed top grilles.
    float soot=smoothstep(0.56,0.22,occlusion)*smoothstep(0.42,0.85,normal.z)*smoothstep(0.52,0.82,rough)*(1.0-metallic)*flag_guard;
    micro_base*=1.0-soot*(OUTPUT_IS_SRGB ? 0.34 : 0.52);
    // Exposed convex bevel edge-wear from baked normal-map slope (no post-discard dFdx):
    // subtly burnishes hatch rims, turret welds, ERA edges, and Hind rivets in sunlight.
    float bevel_slope=length(map.xy);
    float bevel_wear=smoothstep(0.14,0.48,bevel_slope)*smoothstep(0.64,0.94,occlusion)*flag_guard*(1.0-smoothstep(0.42,0.22,rough)*(1.0-metallic));
    vec3 burnish=tv_out(mix(micro_srgb*1.16+vec3(0.038,0.036,0.028),vec3(0.62,0.63,0.58),0.22));
    micro_base=mix(micro_base,burnish,bevel_wear*0.48);
    // Burnished steel track-pad center-guide & sprocket edge gleam on low running gear,
    // plus uneven satin-paint micro-scuff & rain-washed vertical sheen breakup.
    float track_steel=smoothstep(0.26,0.04,authored_height)*bevel_wear*smoothstep(0.42,0.16,max_c);
    micro_base=mix(micro_base,tv_out(vec3(0.60,0.61,0.58)),track_steel*0.40);
    float scuff=(n1-0.5)*0.07*f_mid+(n2-0.5)*0.05*f_fine;
    rough=clamp(rough-bevel_wear*0.10-track_steel*0.14-wall_streak_gloss*0.32+scuff*matte_w,0.18,1.0);
    // Uneven Fulda field-dust & dry-earth splatter on grounded skirts, tracks, and wheels,
    // plus darker caked soil settling inside lower track grousers & bogie wheel recesses.
    float splatter=0.62+0.76*clamp(n1*0.58+n2*0.42,0.0,1.0);
    float dust_band=(1.0-smoothstep(0.02,0.26*splatter,authored_height))*smoothstep(-0.35,0.45,normal.z)*(1.0-metallic*0.75)*smoothstep(0.32,0.68,rough);
    vec3 dust_col=tv_out(vec3(0.42,0.385,0.29));
    vec3 weathered=mix(micro_base,mix(micro_base,dust_col,0.38),clamp(dust_band*0.42,0.0,0.65));
    float mud_recess=smoothstep(0.18,0.02,authored_height)*smoothstep(0.76,0.34,occlusion)*smoothstep(0.35,0.72,rough)*(1.0-metallic*0.7);
    weathered=mix(weathered,tv_out(vec3(0.22,0.190,0.135)),mud_recess*0.52);
    // Scale-model dry Fulda dust pin-wash settling into horizontal turret-roof,
    // hatch-ring, and stowage-rack crevices on upper decks.
    float deck_dust=smoothstep(0.68,0.36,occlusion)*smoothstep(0.62,0.96,normal.z)*smoothstep(0.32,0.78,authored_height)*matte_w;
    weathered=mix(weathered,dust_col,deck_dust*0.26);
    // Deepen cool optical glass interior on truck windshields, vision blocks & canopies
    // before Fresnel sky/cloud reflection so glass reads with crisp reflective clarity.
    float glass_mask=smoothstep(0.48,0.20,rough)*(1.0-metallic);
    weathered*=mix(1.0,0.48,glass_mask*0.90);
    // Deep cool European open-sky cavity AO inside recessed panel seams, louvres & wheel wells.
    vec3 occ_tint=mix(vec3(0.26,0.32,0.43),vec3(1.0),occlusion);
    vec3 lit=tactical_daylight(weathered,normal,eye,0.0)*tv_out(occ_tint);
    vec3 sum=TV_SUN_DIR+eye;
    vec3 halfway=sum/max(length(sum),0.0001);
    float ndl=max(dot(normal,TV_SUN_DIR),0.0);
    float ndv=max(dot(normal,eye),0.05);
    float ndh=max(dot(normal,halfway),0.0);
    float vdh=clamp(dot(eye,halfway),0.0,1.0);
    float r2=rough*rough;
    float a2=r2*r2;
    float denom=ndh*ndh*(a2-1.0)+1.0;
    float distribution=a2/max(3.14159265*denom*denom,0.00001);
    float r1=rough+1.0;
    float k=(r1*r1)*0.125;
    float geometry=(ndv/(ndv*(1.0-k)+k))*(ndl/(ndl*(1.0-k)+k));
    vec3 f0=mix(vec3(0.04),weathered,metallic);
    float omt=1.0-vdh;
    float omt2=omt*omt;
    vec3 fresnel=f0+(1.0-f0)*(omt2*omt2*omt);
    vec3 spec=distribution*geometry*fresnel*ndl/max(4.0*ndv*ndl,0.0001);
    // Analytic sky/horizon Fresnel IBL brings Hind canopies, building windows,
    // turret bevels, gun barrels, and CARC satin paint to life without cavity glitter.
    vec3 refl_ray=reflect(-eye,normal);
    float nv_omt=1.0-ndv;
    float nv_fres=nv_omt*nv_omt*nv_omt*nv_omt*nv_omt;
    vec3 env_fresnel=f0+(max(vec3(1.0-rough),f0)-f0)*nv_fres;
    float smooth_gain=pow(1.0-rough,1.45);
    float glass_boost=glass_mask*0.84;
    float steel_boost=smoothstep(0.32,0.78,metallic)*0.38;
    vec3 ibl_col=tactical_vehicle_env(refl_ray,rough);
    // Subtle heat-tempered gunmetal bronze-blue specular tint on exposed military steel
    // (Hind turbine exhausts, rotor hubs, cannons, and tank tow shackles).
    vec3 steel_tint=mix(vec3(1.0),vec3(0.95,0.97,1.06),smoothstep(0.45,0.85,metallic)*0.45);
    vec3 ibl=ibl_col*steel_tint*(env_fresnel*(0.28+1.02*smooth_gain+steel_boost)+vec3(glass_boost*(0.52+0.48*nv_omt)))*mix(0.28,1.0,occlusion);
    // Subtle sunward grazing rim on curved cast turrets + chalky CARC velvet sky sheen.
    float velvet=pow(nv_omt,3.1)*smoothstep(0.45,0.85,rough)*(1.0-metallic)*occlusion*0.16;
    float rim=(pow(nv_omt,2.5)*(0.24+0.76*ndl)*(1.0-rough*0.48)+bevel_wear*0.30*(0.35+0.65*ndl))*occlusion;
    vec3 rim_col=tv_out(vec3(0.98,0.95,0.84))*rim*0.17+tv_out(vec3(0.74,0.83,0.90))*velvet;
    // Existing baked cavities also soften reflected sun. Open paint/metal
    // keeps its authored roughness and highlight; recesses cannot glitter.
    spec*=mix(1.0,occlusion,0.45+0.35*rough);
    return lit+min(spec,vec3(0.44))*vec3(1.0,0.97,0.90)+min(ibl,vec3(0.64))+rim_col;
}

void vertex() {
    source_owner=instance_owner;
    authored_height=source_round ? 1.0 : UV2.y;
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
        int packed=int(round(UV2.x));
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
    vec3 face=cross(px,py);
    float magnitude=length(face);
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
    ALBEDO=camera_basis_ready ? tactical_vehicle_response(UV,dx,dy,face,eye,px,py) : textureGrad(tactical_vehicle_albedo,UV,dx,dy).rgb;
    // Subtle lower-body/footing shade supplements baked local AO. Heights
    // come from whole admitted model bounds, never per-group camera fits.
    // This affects only pixels admitted above, with no projected terrain shadow.
    if(camera_basis_ready) {
        float footing=(1.0-smoothstep(0.0,0.30,authored_height))*0.52+(1.0-smoothstep(0.0,0.10,authored_height))*0.48;
        float grounding=1.0-footing*mix(0.14,0.38,1.0-clamp(face.z*0.5+0.5,0.0,1.0));
        ALBEDO*=OUTPUT_IS_SRGB ? grounding : pow(grounding,2.2);
    }
    if(camera_basis_ready && world_origin.z>0.0) {
        float dist=length(relative);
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
