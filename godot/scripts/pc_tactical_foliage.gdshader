shader_type spatial;
render_mode unshaded, cull_back, depth_test_disabled, depth_draw_never, fog_disabled;
uniform sampler2D source_ownership : filter_nearest, repeat_disable;
uniform sampler2D allowed_ground : filter_nearest, repeat_disable;
uniform float owner_count;
uniform vec2 source_origin;
uniform vec2 source_dimensions;
uniform vec2 source_center;
uniform float source_focal;
uniform mat3 camera_to_local;
uniform vec3 horizon;
uniform float source_eye_height = 0.0;
// Tactical light: footprints lean away from the sun and darken slightly.
uniform bool sun_footprint = false;
varying vec4 plant;
varying float light;
varying float material_kind;
varying float tone;
varying float distance_fade;
varying float plant_height;
varying vec3 leaf_normal;
varying vec3 leaf_eye;
varying vec2 material_point;
varying float root_ok;
#include "res://scripts/pc_tactical_materials.gdshaderinc"

// Sin-free quintic noise for Nyquist-filtered organic leaf clusters, blossom flecks & stem bark.
float fol_hash(vec2 p) {
    vec3 p3=fract(vec3(p.xyx)*0.1031);
    p3+=dot(p3,p3.yzx+33.33);
    return fract((p3.x+p3.y)*p3.z);
}
float fol_noise(vec2 p) {
    vec2 i=floor(p);vec2 f=fract(p);
    vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);
    return mix(mix(fol_hash(i),fol_hash(i+vec2(1.0,0.0)),u.x),
               mix(fol_hash(i+vec2(0.0,1.0)),fol_hash(i+vec2(1.0,1.0)),u.x),u.y);
}

// Resolution-aware sheen only. Leaf colour, broad transmission, stems and
// contact opacity remain independent of this bounded pixel footprint.
float tactical_leaf_highlight(float pixel) {
    return 1.0-smoothstep(0.02,0.09,pixel);
}

bool grass_at(vec2 uv) {
    if (any(lessThan(uv,vec2(0.0))) || any(greaterThanEqual(uv,vec2(1.0)))) return false;
    vec3 owner=textureLod(source_ownership,uv,0.0).rgb;
    float id=floor(owner.r*255.0+0.5)+256.0*floor(owner.g*255.0+0.5);
    if (id>=owner_count || textureLod(allowed_ground,vec2((id+0.5)/owner_count,0.5),0.0).r<0.5) return false;
    vec2 pixel=source_origin+uv*source_dimensions;
    vec3 ray=camera_to_local*vec3(pixel.x-source_center.x,source_focal,source_center.y-pixel.y);
    return ray.z < -0.001 && dot(horizon,vec3(pixel,1.0))>0.5;
}

void vertex() {
    plant=INSTANCE_CUSTOM;
    root_ok=grass_at(plant.xy) ? 1.0 : 0.0;
    if (root_ok<0.5) {
        VERTEX=vec3(0.0);
        material_point=vec2(0.0);
        material_kind=0.0;
        tone=0.0;
        plant_height=0.0;
        leaf_normal=vec3(0.0,0.0,1.0);
        leaf_eye=vec3(0.0,0.0,1.0);
        light=1.0;
        distance_fade=1.0;
    } else {
        if (sun_footprint && UV2.x>0.75) {
            // The contact footprint leans away from the shared Tactical sun by the
            // plant's height times the sun's cotangent, anchored at the root. The
            // footprint quad, its alpha and its verified-grass gate are unchanged.
            vec3 sun=normalize(vec3(-0.58,0.34,0.74));
            vec3 camera_sun=inverse(camera_to_local)*vec3(sun.x,-sun.y,sun.z);
            vec3 plant_sun=inverse(mat3(MODEL_MATRIX))*vec3(camera_sun.x,camera_sun.z,-camera_sun.y);
            vec2 away=-plant_sun.xz;
            float run=length(away);
            if (run>0.0001 && plant_sun.y>0.05) {
                float radius=INSTANCE_CUSTOM.w>0.5 ? 5.0 : 25.0;
                float reach=min((INSTANCE_CUSTOM.w>0.5 ? 9.0 : 7.0)*run/plant_sun.y,radius*3.0);
                vec2 direction=away/run;
                VERTEX.xz+=direction*reach*clamp((dot(VERTEX.xz,direction)/radius+1.0)*0.5,0.0,1.0);
            }
        }
        // Face-local dominant planes keep leaf proportions on roof and side facets.
        float axis=mod(round(UV2.x*16.0),8.0);
        material_point=axis<0.5 ? VERTEX.zy : axis<1.5 ? VERTEX.xz : VERTEX.xy;
        material_kind=UV2.x;
        material_kind=floor(material_kind*2.0)/2.0;
        tone=UV2.y;
        plant_height=clamp(VERTEX.y/(plant.w>0.5 ? 11.0 : 12.5),0.0,1.0);
        // Undo the captured camera once so the sun does not rotate with the optic.
        // Plant proportions vary independently, so normals need inverse scale.
        vec3 view_normal=MODEL_NORMAL_MATRIX*NORMAL;
        vec3 local_normal=camera_to_local*vec3(view_normal.x,-view_normal.z,view_normal.y);
        local_normal=normalize(vec3(local_normal.x,-local_normal.y,local_normal.z));
        leaf_normal=local_normal;
        light=0.62+0.38*max(dot(local_normal,normalize(vec3(-0.58,0.34,0.74))),0.0);
        vec3 view_position=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
        vec3 local_eye=camera_to_local*vec3(-view_position.x,view_position.z,-view_position.y);
        leaf_eye=vec3(local_eye.x,-local_eye.y,local_eye.z);
        distance_fade=smoothstep(10.0,46.0,length(view_position));
    }
}

void fragment() {
    vec2 detail_uv=material_point/(material_kind>0.25 ? 12.0 : plant.w>0.5 ? 10.0 : 14.0);
    vec2 detail_dx=dFdx(detail_uv);vec2 detail_dy=dFdy(detail_uv);
    vec3 n=normalize(leaf_normal);
    vec3 eye=normalize(leaf_eye);
    float light_pixel=max(max(length(dFdx(n)),length(dFdy(n))),max(length(dFdx(eye)),length(dFdy(eye))));
    light_pixel=max(light_pixel,max(length(detail_dx),length(detail_dy)));
    float highlight_detail=tactical_leaf_highlight(light_pixel);
    // Both rooted position and covered pixel must be observed flat grass.
    // Original actors, trees, effects, roads and banks always remain on top.
    if (root_ok<0.5 || !grass_at(SCREEN_UV)) discard;
    vec3 leaf=mix(vec3(0.24,0.34,0.13),vec3(0.45,0.52,0.23),plant.z);
    // Root-to-tip variation follows the mesh, not the screen or a noise clock.
    // Broad gradients survive distance filtering without stippled leaf shimmer.
    leaf*=mix(vec3(0.74,0.83,0.72),vec3(1.14,1.11,0.92),plant_height);
    float detail_px=max(length(detail_dx),length(detail_dy));
    float leaf_f1=1.0-smoothstep(0.12,0.52,detail_px*4.5);
    float leaf_f2=1.0-smoothstep(0.12,0.52,detail_px*11.0);
    // Uncorrelated uniform species hash decoupled from planting density threshold
    // (plant.z is biased >0.55 by cell density filtering; fract(plant.z * prime)
    // distributes every Central European shrub and grass species evenly at all sizes).
    float sp_g=fract(plant.z*53.71+0.19);
    float sp=fract(plant.z*73.173+0.37);
    if (plant.w>0.5) {
        // Sunlit Fulda meadow grasses harmonized with the pasture beneath them:
        // emerald ryegrass, golden meadow fescue, silvery-sage sedge, and sunlit oat-grass.
        vec3 grass_a=vec3(0.32,0.44,0.15);
        vec3 grass_b=vec3(0.50,0.53,0.20);
        vec3 grass_c=vec3(0.36,0.46,0.24);
        vec3 grass_d=vec3(0.59,0.54,0.23);
        vec3 species_g=sp_g<0.34 ? mix(grass_a,grass_b,sp_g/0.34)
            : sp_g<0.68 ? mix(grass_b,grass_c,(sp_g-0.34)/0.34)
            : mix(grass_c,grass_d,(sp_g-0.68)/0.32);
        // Single natural root-to-tip warmth gradient (no stacked base crush).
        leaf=species_g*mix(vec3(0.86,0.90,0.79),vec3(1.16,1.13,0.90),plant_height);
        leaf=mix(leaf,vec3(0.68,0.63,0.27),smoothstep(0.34,0.95,plant_height)*(0.24+0.34*sp_g));
        // Feathery sunlit golden-straw fescue & wild-oat seed-plume tips + dainty
        // buttercup-gold and chamomile-ivory wildflower tips on taller drift clumps.
        float plume=smoothstep(0.68,0.98,plant_height)*smoothstep(0.35,0.85,sp_g)*(1.0-distance_fade*0.60);
        leaf=mix(leaf,vec3(0.82,0.75,0.38),plume*0.52);
        float wf_pick=fract(plant.z*137.41+0.11);
        float wf_tip=smoothstep(0.74,0.97,plant_height)*smoothstep(0.76,0.96,wf_pick)*(1.0-distance_fade*0.65);
        vec3 wf_col=wf_pick>0.88 ? vec3(0.92,0.89,0.72) : vec3(0.92,0.79,0.18);
        leaf=mix(leaf,wf_col,wf_tip*0.72);
        // Subtle longitudinal blade-rib & fibrous striation on close grass blades.
        float rib=(fol_noise(vec2(material_point.x*1.8+sp_g*13.0,material_point.y*0.42))-0.5)*0.16*leaf_f1;
        leaf*=1.0+rib;
    } else if (material_kind<0.25) {
        // Six authentic Central European / Fulda countryside shrub species distributed
        // uniformly across all sizes: hawthorn/bramble, golden gorse/broom, dusty-lilac
        // heather, sun-burnished russet bracken, cream meadowsweet, and wild pink dog-rose!
        vec2 fp=material_point*0.36+vec2(sp*19.3,plant.z*11.7);
        float c1=fol_noise(fp);
        float c2=fol_noise(fp*2.45+vec2(7.4,3.1));
        float crown_bud=smoothstep(0.40,0.86,plant_height)*smoothstep(0.86,1.02,tone)*(1.0-distance_fade*0.55);
        // Natural organic 3D flower-cluster distribution with sunlit upper-petal highlights.
        float blossom=crown_bud*smoothstep(0.46,0.80,c1*0.55+c2*0.45)*max(leaf_f1,0.38);
        float petal_lit=mix(0.84,1.18,smoothstep(0.28,0.84,c2))*mix(0.90,1.08,plant_height);
        float dapple=(c1-0.5)*0.25*leaf_f1+(c2-0.5)*0.22*leaf_f2;
        float cavity=smoothstep(0.44,0.14,c1*0.62+c2*0.38)*(1.0-plant_height*0.45)*leaf_f1;
        if (sp<0.22) {
            // Deep woodland hawthorn & bramble cushion with fresh olive crown shoots.
            leaf=mix(vec3(0.11,0.23,0.10),vec3(0.29,0.43,0.15),plant_height);
            leaf=mix(leaf,vec3(0.42,0.52,0.19)*petal_lit,blossom*0.48);
        } else if (sp<0.40) {
            // German broom / golden gorse scrub dusted with sunlit yellow blossoms.
            leaf=mix(vec3(0.17,0.30,0.13),vec3(0.36,0.44,0.18),plant_height);
            leaf=mix(leaf,vec3(0.90,0.76,0.14)*petal_lit,blossom*0.92);
        } else if (sp<0.56) {
            // Silvery-sage Fulda heath & wild heather accented with dusty-lilac flowers.
            leaf=mix(vec3(0.19,0.28,0.21),vec3(0.35,0.42,0.32),plant_height);
            leaf=mix(leaf,vec3(0.66,0.43,0.62)*petal_lit,blossom*0.88);
        } else if (sp<0.72) {
            // Sun-burnished autumn-tinged bracken & warm russet fern fronds.
            leaf=mix(vec3(0.27,0.24,0.12),vec3(0.55,0.38,0.16),plant_height);
            leaf=mix(leaf,vec3(0.68,0.43,0.17)*petal_lit,crown_bud*(0.36+0.44*c2));
        } else if (sp<0.87) {
            // Bright sunlit wild elderflower / meadowsweet with pale cream flower clusters.
            leaf=mix(vec3(0.21,0.36,0.14),vec3(0.42,0.52,0.21),plant_height);
            leaf=mix(leaf,vec3(0.91,0.89,0.75)*petal_lit,blossom*0.88);
        } else {
            // Wild European dog-rose / briar bush with soft blush-pink wildflower blossoms.
            leaf=mix(vec3(0.16,0.29,0.13),vec3(0.34,0.45,0.19),plant_height);
            leaf=mix(leaf,vec3(0.86,0.57,0.63)*petal_lit,blossom*0.86);
        }
        leaf*=1.0+dapple-cavity*0.34;
    }
    // Existing instance seed supplies a small, camera-stable hue difference.
    // Broad colour only: crown silhouette and source-admitted coverage stay.
    float crown_variation=(plant.z-0.5)*(1.0-distance_fade*0.50);
    leaf*=vec3(1.0+crown_variation*0.09,1.0+crown_variation*0.030,1.0-crown_variation*0.055);
    if (material_kind>0.25 && material_kind<0.75) {
        float bark_g=(fol_noise(vec2(material_point.x*1.2,material_point.y*0.35)+vec2(plant.z*9.0,2.1))-0.5)*0.22*leaf_f1;
        leaf=mix(vec3(0.22,0.18,0.12),vec3(0.42,0.34,0.21),plant_height)*(1.0+bark_g);
    }
    if (material_kind<0.75) {
        if (plant.w>0.5 && material_kind<0.25) {
            // Grass roots keep a gentle warm-meadow seat instead of a dark collar.
            float g_seat=(1.0-smoothstep(0.0,0.24,plant_height))*(1.0-distance_fade*0.50);
            leaf*=mix(vec3(1.0),vec3(0.92,0.93,0.86),g_seat);
        } else {
            // Shrub crowns and stems keep deep woody root-collar soil occlusion.
            float basal=(1.0-smoothstep(0.02,0.42,plant_height))*(1.0-distance_fade*0.42);
            float root_ao=(1.0-smoothstep(0.0,0.24,plant_height))*(1.0-distance_fade*0.50);
            leaf*=mix(vec3(1.0),vec3(0.84,0.82,0.76),basal);
            leaf*=mix(vec3(1.0),vec3(0.66,0.70,0.64),root_ao);
            leaf=mix(leaf,leaf*vec3(1.06,0.99,0.88),basal*0.42);
        }
    }
    if (material_kind<0.25) {
        // Interpolate the rounded normals, then relight per fragment. No new
        // geometry or texture is needed to soften the existing canopy facets.
        vec3 sun=normalize(vec3(-0.58,0.34,0.74));
        float sky=clamp(n.z*0.5+0.5,0.0,1.0);
        vec3 fill=mix(vec3(0.45,0.51,0.42),vec3(0.71,0.81,0.87),sky);
        float direct=max(dot(n,sun),0.0);
        // Wrapped diffuse mimics thin translucent foliage catching grazing sun.
        float wrap=clamp((dot(n,sun)+0.35)/1.35,0.0,1.0);
        vec3 lit=leaf*(fill+vec3(0.43,0.40,0.28)*(direct*0.72+wrap*0.28));
        // Broad highlights and luminous golden-chartreuse chlorophyll backlighting
        // disappear gradually at range (no noise, clock, or alpha change).
        float detail=1.0-distance_fade;
        float crown=smoothstep(0.12,0.78,plant_height);
        float back=pow(max(dot(-eye,sun),0.0),2.2);
        float side_trans=pow(1.0-abs(dot(n,eye)),2.1)*(0.38+0.62*wrap);
        lit+=leaf*vec3(0.54,0.48,0.14)*(back*0.92+side_trans*0.34)*crown*detail;
        // sun+eye is zero when exactly backlit: a bounded denominator keeps
        // the half vector finite even there.
        vec3 half_sum=sun+eye;
        vec3 half_light=half_sum/max(length(half_sum),0.001);
        float sheen=pow(max(dot(n,half_light),0.0),15.0);
        lit+=vec3(0.095,0.102,0.060)*sheen*direct*crown*detail*highlight_detail;
        // Broad, bounded fill uses existing normals and distance filtering.
        // Root colour stays subdued; plant height, placement and alpha stay.
        float fill_strength=mix(0.45,0.72,plant_height)*(1.0-distance_fade);
        leaf=lit*tone*tactical_environment_tint(n,fill_strength);
    } else {
        // Stems and contact footprints retain their established materials.
        leaf*=light*tone;
        if(material_kind<0.75)leaf*=tactical_environment_tint(n,0.40*(1.0-distance_fade));
    }
    // realism fades are in source units, like pc_surface; leaf_eye is MODEL units.
    if(tactical_realism_ready && material_kind<0.75)leaf*=realism_gain(detail_uv,detail_dx,detail_dy,material_kind>0.25 ? 4.0 : plant.w>0.5 ? 8.0 : 9.0,length(leaf_eye)*64.0);
    // One restrained woodland-green transition for crowns and stems. Existing
    // aerial colour below remains the sole directional atmospheric response.
    leaf=mix(leaf,vec3(0.39,0.435,0.315),distance_fade*0.28);
    float alpha=1.0;
    if (material_kind>0.75) {
        // A soft material footprint, never a new shadow/depth viewport. It is
        // clipped by exactly the same verified grass pixels as the plant.
        float radius=plant.w>0.5 ? 0.20 : 1.0;
        vec2 q=UV/vec2(radius,radius*0.72);
        float foot_alpha=plant.w>0.5 ? (sun_footprint ? 0.25 : 0.19) : (sun_footprint ? 0.34 : 0.26);
        alpha=(1.0-smoothstep(0.25,1.0,length(q)))*foot_alpha;
        leaf=vec3(0.055,0.088,0.072);
    }
    leaf=OUTPUT_IS_SRGB ? leaf : pow(leaf,vec3(2.2));
    // MODEL units are source units / 64. Leaves and stems share the original
    // ground's observed eye height; contact opacity/material stays unchanged.
    if(material_kind<0.75 && source_eye_height>0.0)leaf=tactical_air_colour(leaf,-leaf_eye*64.0,source_eye_height,0.10);
    ALBEDO=leaf;
    ALPHA=alpha;
}
