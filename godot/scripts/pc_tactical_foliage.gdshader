shader_type spatial;
// Depth-tested plant volumes: an opaque depth prepass sorts leaves within and
// between plants; translucent contact footprints never write depth. The
// scenery ground writes no depth, so only plants and visible vehicles occlude.
render_mode unshaded, cull_disabled, depth_draw_always, fog_disabled;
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
// Authored revision-2 attributes: baked occlusion, root-to-tip position,
// flower/seed-head flag, plant-local position (source units) and the sun in
// plant-local axes for leaf-clump relief.
varying float occlusion;
varying float along;
varying float blossom;
varying vec3 local_point;
varying vec3 local_sun;
// 0..1: margin weight of a verge or bush-skirt tuft (planted on the CPU).
varying float verge;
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
// Plant-local 3D value noise: leaf clumps stay attached to the bush.
float fol_hash3(vec3 p) {
    p=fract(p*0.1031);
    p+=dot(p,p.zyx+31.32);
    return fract((p.x+p.y)*p.z);
}
float fol_noise3(vec3 p) {
    vec3 i=floor(p);vec3 f=fract(p);
    vec3 u=f*f*(3.0-2.0*f);
    float a=mix(mix(fol_hash3(i),fol_hash3(i+vec3(1,0,0)),u.x),mix(fol_hash3(i+vec3(0,1,0)),fol_hash3(i+vec3(1,1,0)),u.x),u.y);
    float b=mix(mix(fol_hash3(i+vec3(0,0,1)),fol_hash3(i+vec3(1,0,1)),u.x),mix(fol_hash3(i+vec3(0,1,1)),fol_hash3(i+vec3(1,1,1)),u.x),u.y);
    return mix(a,b,u.z);
}
// Leaf cells: x = distance to the nearest jittered leaf centre (0 at a leaf's
// heart, ~1 in the gaps), y = that leaf's own random value.
vec2 fol_cells(vec3 p) {
    vec3 i=floor(p);vec3 f=fract(p);
    float best=8.0;float id=0.0;
    for (int z=-1;z<=1;z++) for (int y=-1;y<=1;y++) for (int x=-1;x<=1;x++) {
        vec3 g=vec3(float(x),float(y),float(z));
        vec3 c=i+g;
        vec3 o=vec3(fol_hash3(c),fol_hash3(c+vec3(7.1,3.3,1.9)),fol_hash3(c+vec3(2.7,9.2,5.4)));
        vec3 r=g+o-f;
        float d=dot(r,r);
        if (d<best) {best=d;id=fol_hash3(c+vec3(4.4,6.6,8.8));}
    }
    return vec2(sqrt(best),id);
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

#include "res://scripts/field_wind.gdshaderinc"
uniform float field_clock = -1.0;
uniform vec2 field_origin;

void vertex() {
    plant=INSTANCE_CUSTOM;
    bool authored=UV.x>1.5 && UV2.x<0.75;
    float code=authored ? UV.y-2.0 : 0.0;
    float id=floor(code+0.001);
    // Bit 8: near-only parts (daughter tufts, shrub stems); bit 4: heads.
    float near_only=id>7.5 ? 1.0 : 0.0;
    id-=8.0*near_only;
    float variant=mod(id,4.0);
    // Each authored mesh carries three silhouettes; the instance keeps one,
    // and the other two collapse before any texture lookup.
    // INSTANCE_CUSTOM.w = layer + (variant + 0.9*margin)/8.
    float chosen=floor(fract(plant.w)*8.0+0.05);
    root_ok=(variant>0.5 && abs(variant-chosen)>0.5) ? 0.0 : grass_at(plant.xy) ? 1.0 : 0.0;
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
        occlusion=1.0;along=0.0;blossom=0.0;verge=0.0;
        local_point=vec3(0.0);local_sun=vec3(0.0,1.0,0.0);
    } else {
        vec3 sun=normalize(vec3(-0.58,0.34,0.74));
        mat3 to_camera=inverse(camera_to_local);
        vec3 camera_sun=to_camera*vec3(sun.x,-sun.y,sun.z);
        vec3 root=(MODEL_MATRIX*vec4(0.0,0.0,0.0,1.0)).xyz;
        float root_depth=-root.z*64.0;
        // Near-only parts shrink into the plant's root between 300 and 520
        // source units, so distant plants rasterise no sub-pixel slivers and
        // nothing pops.
        if (near_only>0.5) VERTEX*=1.0-smoothstep(300.0,520.0,root_depth);
        // Verge and bush-skirt grass (world-fixed margin weight from the CPU)
        // stands taller and spreads into a continuous ragged margin.
        verge=(plant.w>0.5 && authored) ? clamp((fract(plant.w)*8.0-chosen)/0.9,0.0,1.0) : 0.0;
        VERTEX.y*=1.0+0.85*verge;
        VERTEX.xz*=1.0+0.55*verge;
        // Contact quads and roots stay pinned. Plant coordinates are world-fixed.
        if(field_clock>=0.0 && authored && plant.w>0.5 && root_depth<850.0) {
            float tip=clamp(VERTEX.y/5.0,0.0,1.0);
            vec3 offset=camera_to_local*vec3(root.x,-root.z,root.y)*64.0;
            vec2 meadow=field_origin+vec2(offset.x,-offset.y);
            VERTEX.y*=field_standing(meadow/32.0);
            float wind=field_wind(meadow/16.0,field_clock);
            VERTEX.xz+=vec2(0.42,0.22)*wind*tip*tip*(1.0-smoothstep(350.0,850.0,root_depth));
        }
        vec3 plant_sun=inverse(mat3(MODEL_MATRIX))*vec3(camera_sun.x,camera_sun.z,-camera_sun.y);
        local_sun=normalize(plant_sun);
        local_point=VERTEX;
        if (sun_footprint && UV2.x>0.75) {
            // The contact footprint leans away from the shared Tactical sun by the
            // plant's height times the sun's cotangent, anchored at the root. The
            // footprint quad, its alpha and its verified-grass gate are unchanged.
            vec2 away=-plant_sun.xz;
            float run=length(away);
            if (run>0.0001 && plant_sun.y>0.05) {
                float radius=INSTANCE_CUSTOM.w>0.5 ? 6.5 : 16.0;
                float reach=min((INSTANCE_CUSTOM.w>0.5 ? 4.0 : 7.5)*run/plant_sun.y,radius*2.0);
                vec2 direction=away/run;
                VERTEX.xz+=direction*reach*clamp((dot(VERTEX.xz,direction)/radius+1.0)*0.5,0.0,1.0);
            }
        }
        // Footprints write depth too: a per-plant height step keeps overlapping
        // contact shadows from z-fighting (source units, under the plant).
        if (UV2.x>0.75) VERTEX.y+=0.30*plant.z;
        // Face-local dominant planes keep leaf proportions on roof and side facets.
        float axis=mod(round(UV2.x*16.0),8.0);
        material_point=axis<0.5 ? VERTEX.zy : axis<1.5 ? VERTEX.xz : VERTEX.xy;
        material_kind=UV2.x;
        material_kind=floor(material_kind*2.0)/2.0;
        tone=UV2.y;
        plant_height=clamp(VERTEX.y/(plant.w>0.5 ? 11.0 : 12.5),0.0,1.0);
        occlusion=authored ? clamp(UV.x-2.0,0.0,1.0) : mix(0.55,1.0,plant_height);
        along=authored ? clamp((code-id)/0.9,0.0,1.0) : plant_height;
        blossom=id>3.5 ? 1.0 : 0.0;
        // Undo the captured camera once so the sun does not rotate with the optic.
        // Plant proportions vary independently, so normals need inverse scale.
        vec3 view_normal=MODEL_NORMAL_MATRIX*NORMAL;
        vec3 local_normal=camera_to_local*vec3(view_normal.x,-view_normal.z,view_normal.y);
        local_normal=normalize(vec3(local_normal.x,-local_normal.y,local_normal.z));
        leaf_normal=local_normal;
        light=0.62+0.38*max(dot(local_normal,sun),0.0);
        vec3 view_position=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
        vec3 local_eye=camera_to_local*vec3(-view_position.x,view_position.z,-view_position.y);
        leaf_eye=vec3(local_eye.x,-local_eye.y,local_eye.z);
        distance_fade=smoothstep(10.0,46.0,length(view_position));
    }
}

vec3 grass_species(float s) {
    // Meadow grasses a shade deeper than the sward they grow from: perennial
    // rye, cocksfoot (blue-green), fescue (olive) and Yorkshire fog (grey-green).
    return s<0.30 ? vec3(0.28,0.355,0.185) : s<0.55 ? vec3(0.26,0.345,0.205)
        : s<0.80 ? vec3(0.31,0.365,0.185) : vec3(0.30,0.355,0.225);
}

vec3 flower_colour(float s, float centre) {
    // Ox-eye daisy, meadow buttercup, red clover, yarrow, rare poppy and cornflower.
    if (s<0.34) return mix(vec3(0.93,0.92,0.84),vec3(0.95,0.76,0.16),centre);
    if (s<0.62) return mix(vec3(0.96,0.80,0.14),vec3(0.86,0.62,0.10),centre);
    if (s<0.78) return mix(vec3(0.74,0.38,0.53),vec3(0.62,0.28,0.44),centre);
    if (s<0.90) return mix(vec3(0.90,0.88,0.80),vec3(0.80,0.78,0.66),centre);
    if (s<0.96) return mix(vec3(0.80,0.17,0.10),vec3(0.18,0.10,0.08),centre);
    return mix(vec3(0.36,0.46,0.84),vec3(0.28,0.30,0.55),centre);
}

void fragment() {
    vec2 detail_uv=material_point/(material_kind>0.25 ? 12.0 : plant.w>0.5 ? 10.0 : 14.0);
    vec2 detail_dx=dFdx(detail_uv);vec2 detail_dy=dFdy(detail_uv);
    vec3 n=normalize(leaf_normal);
    vec3 eye=normalize(leaf_eye);
    float light_pixel=max(max(length(dFdx(n)),length(dFdy(n))),max(length(dFdx(eye)),length(dFdy(eye))));
    light_pixel=max(light_pixel,max(length(detail_dx),length(detail_dy)));
    float highlight_detail=tactical_leaf_highlight(light_pixel);
    // Measure before the ownership cutout, while neighbouring lanes are
    // available even along the edges of the grass mask.
    float clump_px=max(length(dFdx(local_point)),length(dFdy(local_point)));
    // Both rooted position and covered pixel must be observed flat grass.
    // Original actors, trees, effects, roads and banks always remain on top.
    if (root_ok<0.5 || !grass_at(SCREEN_UV)) discard;
    vec3 sun=normalize(vec3(-0.58,0.34,0.74));
    float detail=1.0-distance_fade;
    // Leaf-clump footprint in source units per pixel, for Nyquist fades.
    float clump_f=1.0-smoothstep(0.35,1.4,clump_px);
    float sp=fract(plant.z*73.173+0.37);
    float sp_g=fract(plant.z*53.71+0.19);
    vec3 leaf;
    float alpha=1.0;
    if (material_kind>0.75) {
        // A soft contact shadow, never a new shadow/depth viewport. It is
        // clipped by exactly the same verified grass pixels as the plant.
        vec2 q=plant.w>0.5 ? UV/vec2(0.17,0.14) : UV/vec2(0.56,0.46);
        float foot_alpha=plant.w>0.5 ? (sun_footprint ? 0.26 : 0.20) : (sun_footprint ? 0.40 : 0.32);
        alpha=(1.0-smoothstep(0.10,1.0,length(q)))*foot_alpha;
        leaf=vec3(0.050,0.075,0.050);
    } else if (material_kind>0.25) {
        // Rooted stems: dark bark under the canopy overhang.
        float bark_g=(fol_noise(vec2(material_point.x*1.2,material_point.y*0.35)+vec2(plant.z*9.0,2.1))-0.5)*0.22*clump_f;
        leaf=mix(vec3(0.16,0.13,0.09),vec3(0.30,0.25,0.17),along)*(1.0+bark_g);
        leaf*=mix(0.55,1.0,occlusion)*light*tone;
        leaf*=tactical_environment_tint(n,0.40*detail);
    } else if (plant.w>0.5) {
        // Grass: dark, fine tufts that sit in the meadow, lit like the sward.
        vec3 base=grass_species(sp_g);
        float variant=floor(fract(plant.w)*8.0+0.05);
        vec3 tip=mix(base*vec3(1.36,1.34,1.26),vec3(0.50,0.52,0.32),0.12+0.18*sp);
        // Verge grass is taller and a little strawier toward its tips.
        tip=mix(tip,vec3(0.56,0.55,0.34),0.35*verge);
        leaf=mix(base*vec3(0.80,0.83,0.78),tip,smoothstep(0.0,1.0,along));
        if (blossom>0.5) {
            vec3 head=variant>2.5 ? flower_colour(fract(plant.z*137.41+0.11),1.0-smoothstep(0.12,0.42,along))
                : mix(vec3(0.50,0.45,0.30),vec3(0.66,0.58,0.36),sp)*mix(0.85,1.08,along);
            // Heads merge into the tuft's tip colour once a head spans fewer
            // than about six pixels: no single bright pixels at mid range.
            float head_f=1.0-smoothstep(0.08,0.25,clump_px);
            leaf=mix(tip,head,variant>2.5 ? head_f : mix(0.5,1.0,head_f));
        }
        float ndl=dot(n,sun);
        float wrap=clamp((ndl+0.45)/1.45,0.0,1.0);
        float sky=clamp(n.z*0.5+0.5,0.0,1.0);
        vec3 fill=mix(vec3(0.42,0.46,0.36),vec3(0.64,0.72,0.78),sky);
        vec3 lit=leaf*(fill*mix(0.70,1.0,occlusion)+vec3(0.52,0.48,0.34)*wrap*occlusion);
        // Thin blades glow where the sun shines through them toward the eye.
        float back=pow(max(dot(-eye,sun),0.0),3.0)*along*detail;
        lit+=leaf*vec3(0.55,0.62,0.18)*back*(blossom>0.5 ? 0.3 : 0.9);
        leaf=lit*tone*tactical_environment_tint(n,0.5*detail);
    } else {
        // Shrub: closed leaf mass. Plant-local leaf clumps with sun relief,
        // baked hemisphere occlusion, sunlit crown and shaded underside.
        vec3 dark; vec3 bright;
        // Olive meadow-bush greens: shade no darker than about a third of the
        // sward, sunlit crowns within 15 degrees of its hue.
        if (sp<0.30) { dark=vec3(0.24,0.29,0.17); bright=vec3(0.44,0.51,0.29); }      // hawthorn / blackthorn
        else if (sp<0.58) { dark=vec3(0.26,0.30,0.17); bright=vec3(0.47,0.53,0.30); }   // hazel
        else if (sp<0.80) { dark=vec3(0.24,0.29,0.18); bright=vec3(0.44,0.50,0.31); }   // dogwood / privet
        else { dark=vec3(0.27,0.31,0.17); bright=vec3(0.50,0.55,0.30); }                // broom / young growth
        vec3 p=local_point*0.42+vec3(plant.z*17.0,0.0,sp*11.0);
        // Filter each octave at its own scale. Unresolved crowns need no
        // volumetric noise, and blossom flecks fade with the fine octave.
        float c1=0.5;
        float c2=0.5;
        float relief=0.0;
        if(clump_f>0.0) {
            c1=fol_noise3(p);
            relief=(fol_noise3(p+local_sun*0.55)-c1)*2.2;
            float fine=1.0-smoothstep(0.35,1.4,clump_px*2.3);
            if(fine>0.0)c2=mix(0.5,fol_noise3(p*2.3+vec3(5.1,1.7,3.3)),fine);
        }
        float clumps=mix(0.5,c1*0.65+c2*0.35,clump_f);
        // Individual leaves (about 1.2 source units) with dark gaps between
        // them; near the silhouette the gaps open, giving a ragged leafy edge.
        float leaf_f=1.0-smoothstep(0.30,1.05,clump_px);
        // The 27-cell search runs only where single leaves can be resolved.
        vec2 cell=leaf_f>0.0 ? fol_cells(local_point*0.85+vec3(plant.z*31.0,1.3,sp*23.0)) : vec2(0.0,0.5);
        float grazing=max(1.0-abs(dot(n,eye)),0.0);
        float edge=smoothstep(0.50,0.92,grazing)*leaf_f;
        if (cell.x>mix(1.3,0.62,edge)) discard;
        float gap=smoothstep(0.58,0.98,cell.x)*leaf_f;
        float ndl=dot(n,sun);
        float wrap=clamp((ndl+0.30)/1.30,0.0,1.0);
        float lit_side=wrap*wrap*(3.0-2.0*wrap);
        float sky=clamp(n.z*0.5+0.5,0.0,1.0);
        vec3 albedo=mix(dark,bright,clamp(0.18+0.55*along+0.35*(clumps-0.5)+0.25*lit_side,0.0,1.0));
        albedo*=mix(1.0,0.86+0.28*cell.y,leaf_f)*(1.0-0.20*gap);
        float occ=occlusion*mix(0.82,1.08,clumps*clump_f+(1.0-clump_f)*0.5);
        vec3 fill=mix(vec3(0.36,0.40,0.30),vec3(0.62,0.70,0.78),sky);
        vec3 lit=albedo*(fill*mix(0.78,1.0,occ)+vec3(0.80,0.74,0.50)*lit_side*clamp(occ+0.15,0.0,1.0)*(1.0+relief*0.55*clump_f));
        // Sun through the thin outer leaves when the bush is back-lit.
        float rim=grazing*grazing;
        float back=pow(max(dot(-eye,sun),0.0),2.4);
        lit+=albedo*vec3(0.60,0.62,0.16)*back*(0.35+0.65*rim)*occ*detail;
        vec3 half_sum=sun+eye;
        vec3 half_light=half_sum/max(length(half_sum),0.001);
        float sheen=pow(max(dot(n,half_light),0.0),18.0);
        // Let backlit tips pick up yellow while the shaded interior catches
        // a cooler sky. Fade both with the existing crown detail.
        float tips=back*rim*occ*detail;
        lit+=albedo*vec3(0.22,0.13,0.015)*tips;
        lit*=mix(vec3(0.92,0.98,1.055),vec3(1.0),1.0-detail*(1.0-lit_side));
        lit+=vec3(0.07,0.08,0.045)*sheen*lit_side*highlight_detail*detail*clumps;
        // Occasional elder or dog-rose blossom on a few sunlit crowns.
        float flowering=step(0.86,fract(plant.z*29.17+0.61));
        float fleck=smoothstep(0.80,0.90,c2)*smoothstep(0.45,0.85,along)*flowering*clump_f*detail;
        lit=mix(lit,(sp<0.5 ? vec3(0.86,0.84,0.72) : vec3(0.84,0.58,0.62))*(0.55+0.5*lit_side),fleck*0.8);
        leaf=lit*tone*tactical_environment_tint(n,mix(0.45,0.72,along)*detail);
    }
    // Small, camera-stable per-plant hue difference.
    float crown_variation=(plant.z-0.5)*(1.0-distance_fade*0.50);
    leaf*=vec3(1.0+crown_variation*0.07,1.0+crown_variation*0.03,1.0-crown_variation*0.05);
    // Grass roots meet the sward without a dark collar; bushes keep a seat.
    if (material_kind<0.75) {
        float seat=(1.0-smoothstep(0.0,plant.w>0.5 ? 0.12 : 0.20,plant_height))*detail;
        leaf*=mix(vec3(1.0),plant.w>0.5 ? vec3(0.92,0.94,0.90) : vec3(0.80,0.82,0.78),seat);
    }
    // realism fades are in source units, like pc_surface; leaf_eye is MODEL units.
    if(tactical_realism_ready && material_kind<0.75)leaf*=realism_gain(detail_uv,detail_dx,detail_dy,material_kind>0.25 ? 4.0 : plant.w>0.5 ? 8.0 : 9.0,length(leaf_eye)*64.0);
    // Shade floor: no bush leaf or stem falls below about 40% of the sward's
    // luminance, however deep its occlusion, gap or seat darkening.
    if (material_kind<0.75 && plant.w<0.5) {
        float lum=dot(leaf,vec3(0.2126,0.7152,0.0722));
        leaf*=max(1.0,0.19/max(lum,0.001));
    }
    // Far plants lose contrast toward a meadow olive instead of reading as specks.
    if (material_kind<0.75) leaf=mix(leaf,vec3(0.32,0.38,0.22),distance_fade*0.30);
    // Same grade as the Tactical meadow (artifacts palette): chroma at 72%,
    // luminance unchanged, so plants sit in the sward's colour family.
    if (material_kind<0.75) leaf=mix(vec3(dot(leaf,vec3(0.2126,0.7152,0.0722))),leaf,0.72);
    leaf=OUTPUT_IS_SRGB ? leaf : pow(leaf,vec3(2.2));
    // MODEL units are source units / 64. Leaves and stems share the original
    // ground's observed eye height; contact opacity/material stays unchanged.
    if(material_kind<0.75 && source_eye_height>0.0)leaf=tactical_air_colour(leaf,-leaf_eye*64.0,source_eye_height,0.10);
    ALBEDO=leaf;
    ALPHA=alpha;
}
