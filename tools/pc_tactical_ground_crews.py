"""Photo-led ground ATGM presentation, retaining immutable source provenance."""
import copy,math
from tools.build_pc_modern_assets import add_face,bounds,validate_model,clip_plane

POSE={'schema':1,'kind':'ground-atgm-v1',
      'head_basis':[[0,.6,0],[-.579555496,0,.155291427],[.155291427,0,.579555496]],
      'head_origin':[-3.427887,6,-48.042329]}

# Natural bent-elbow kneeling arm poses & forearm-aligned wrist anchors.
# Arm 0 = near side (y~2..5, anatomical right arm); Arm 1 = far side (y~15..18, anatomical left arm).
# Both Sagger (161) forearms clear the vertical 9Sh16 periscope mast at (5.0, 6.0, r=1.0).
ELBOWS={161:((-8.0,1.9,-67.6),(-7.8,15.6,-67.4)),
        162:((-9.6,2.3,-66.4),(-9.6,15.8,-66.2))}
WRISTS={161:((7.80,2.75,-73.0),(4.4,9.45,-74.0)),
        162:((1.15,3.95,-58.65),(1.15,17.75,-58.65))}
HAND_CENTRES={161:((8.45,3.35,-73.15),(4.95,9.05,-74.15)),
              162:((1.35,4.10,-58.25),(1.35,17.65,-58.25))}
# (E_dist, E_med, flip_back_cross) -> orthonormal anatomical hand frame rooted at wrist.
# Slight negative E_med[2] preserves the natural index-to-little cascade cleanly.
HAND_FRAMES={
    161:(((0.46,0.52,-0.72),(-0.74,0.58,0.02),True),
         ((0.50,-0.32,-0.80),(-0.62,-0.76,-0.16),False)),
    162:(((-0.14,0.12,-0.98),(0.96,-0.16,-0.14),True),
         ((-0.14,-0.12,-0.98),(0.96,0.16,-0.14),False)),
}

def material_sections(vertices):
    """Cut real material boundaries, avoiding centroid-painted sawtooth rims."""
    pieces=[vertices]
    for level in (-88.7,-83.0,-73.0,-71.0):
        divided=[]
        for poly in pieces:
            # Belt cuts have no material purpose on either forearm.
            if level in (-73.0,-71.0) and min(v[0] for v in poly)>=-16.0:
                divided.append(poly);continue
            if min(v[2] for v in poly)<level-1e-7 and max(v[2] for v in poly)>level+1e-7:
                divided.extend(clip_plane(poly,2,level,side) for side in (False,True))
            else:divided.append(poly)
        pieces=divided
    # The folded rear calf meets its boot along X, not the standing shin's Z.
    # Partition the shaft and heel limits too, so their colour cannot sawtooth.
    for axis,level in ((0,-19.0),):
        divided=[]
        for poly in pieces:
            rear=(max(v[2] for v in poly)<=-83.0+1e-7 and min(v[1] for v in poly)>9.0
                  and min(v[0] for v in poly)<-16.0)
            if rear and min(v[axis] for v in poly)<level-1e-7 and max(v[axis] for v in poly)>level+1e-7:
                divided.extend(clip_plane(poly,axis,level,side) for side in (False,True))
            else:divided.append(poly)
        pieces=divided
    return [[[round(c,6) for c in v] for v in poly] for poly in pieces if len(poly)>=3]

def cuffs(base,master=False):
    """Tailored M69 sleeve cuffs tapering snugly over the actual forearm-to-wrist join."""
    from tools.build_pc_tactical_vehicles import solid,unit,cross
    source=base['source_primitives'][0]
    src=dict(source,groups=[g['offset'] for g in base['groups'] if source['id'] in g['primitive_pointers']])
    out=[];shape=base['shape_index'];n=20 if master else 10
    for elbow,wrist in zip(ELBOWS[shape],WRISTS[shape]):
        axis=unit([wrist[k]-elbow[k] for k in range(3)])
        right=unit(cross(axis,[0,0,1]));up=cross(axis,right);rings=[]
        for along,r in ((-1.15,1.92),(-.85,2.05),(-.15,1.90),(.15,1.62)):
            rings.append([[wrist[k]+axis[k]*along+r*(right[k]*math.cos(j*math.tau/n)+up[k]*math.sin(j*math.tau/n)) for k in range(3)] for j in range(n)])
        solid(out,[src],rings,'crew_cloth_light','crew_cuff')
    return out

def head_point(v):
    return [round(POSE['head_origin'][k]+sum(POSE['head_basis'][j][k]*v[j] for j in range(3)),6) for k in range(3)]

def grips(base,master=False):
    from tools.pc_tactical_crews import formed_hands
    from collections import Counter
    ts=formed_hands(base,master)
    # Rounded finger and thumb pads retain each exact terminal boundary.
    def rounded_pad(label,end,prev,side,amount):
        nonlocal ts
        axis=[end[k]-prev[k] for k in range(3)];length=math.sqrt(sum(c*c for c in axis));axis=[c/length for c in axis]
        caps=[t for t in ts if t['component']==label
              and (sum(v[0] for v in t['vertices'])/3<6)==(side=='left')
              and all(abs(sum((v[k]-end[k])*axis[k] for k in range(3)))<2e-6 for v in t['vertices'])]
        assert len(caps)==(10 if master else 6),(label,len(caps))
        edges=Counter((tuple(a),tuple(b)) for t in caps for a,b in zip(t['vertices'],t['vertices'][1:]+t['vertices'][:1]))
        tip=[round(end[k]+axis[k]*amount,6) for k in range(3)]
        ts=[t for t in ts if t not in caps]
        for (a,b),count in edges.items():
            if edges[(b,a)]:continue
            q=copy.deepcopy(caps[0]);q['vertices']=[list(a),list(b),tip];ts.append(q)
    for side,x,inner in (('left',2.0,1),('right',9.8,-1)):
        for name,offset,extra in (('index',1.30,.10),('middle',.43,.42),('ring',-.44,.25),('little',-1.27,-.32)):
            end=[x+inner*(offset-.14),1.13 if name=='little' else 1.02,-36.65-extra]
            prev=[x+inner*(offset-.08),.28,-36.05-extra*.75]
            rounded_pad('crew_hand_'+side+'_'+name,end,prev,side,.16)
        rounded_pad('crew_hand_thumb',[x+inner*.55,.55,-33.95],
                    [x+inner*1.20,.25,-33.35],side,.16)
    from tools.build_pc_tactical_vehicles import unit, cross as vcross, dot as vdot
    shape=base['shape_index']
    out=[]
    for t in ts:
        # Keep the twelve closed, independently projected grip parts intact,
        # mapped into an orthonormal forearm-aligned wrist frame with verified outward winding.
        left=sum(v[0] for v in t['vertices'])/3<6
        arm_idx=0 if left else 1
        oldx=2.0 if left else 9.8
        inner=1.0 if left else -1.0
        anchor=HAND_CENTRES[shape][arm_idx]
        ed_raw, em_raw, flip_back = HAND_FRAMES[shape][arm_idx]
        e_dist=unit(list(ed_raw))
        # Orthogonalize e_med against e_dist so the frame is strictly orthonormal.
        md=vdot(em_raw,e_dist)
        e_med=unit([em_raw[k]-md*e_dist[k] for k in range(3)])
        e_back=unit(vcross(e_dist,e_med) if flip_back else vcross(e_med,e_dist))
        # Linear map columns for (dx, dy, dz): C0=inner*e_med, C1=e_back, C2=-e_dist
        c0=[inner*e_med[k] for k in range(3)]
        c2=[-e_dist[k] for k in range(3)]
        flip_winding = vdot(vcross(c0, e_back), c2) < 0
        q=copy.deepcopy(t)
        palm=t['component']=='crew_hand_palm';thumb=t['component']=='crew_hand_thumb'
        verts=[]
        for v in t['vertices']:
            dx=v[0]-oldx; dy=v[1]-1.55; dz=v[2]+33.15
            # Seat proximal wrist ring cleanly inside the fitted M69 sleeve cuff.
            if palm and v[2]>=-33.20:
                dz+=0.75
            # Gentle progressive curl across the four digits keeping edges closed.
            local_m=inner*dx
            curl=max(0.0,min(1.0,(-34.3-v[2])/2.6))
            dy_adj=dy*(1.08 if palm else 1.02) - (0.0 if thumb else 0.18*curl*curl)
            lm_adj=local_m*(0.96 if palm else 0.92 if thumb else 0.96)
            dz_adj=dz*(0.92 if thumb else 1.02)
            verts.append([
                round(anchor[k] + lm_adj*e_med[k] + dy_adj*e_back[k] + (-dz_adj)*e_dist[k], 6)
                for k in range(3)
            ])
        if flip_winding:
            verts=[verts[0],verts[2],verts[1]]
        q['vertices']=verts
        out.append(q)
    return out

def equipment(base,master=False):
    from tools.build_pc_tactical_vehicles import box,emit,tube,solid
    source=base['source_primitives'][0];src=dict(source,groups=[g['offset'] for g in base['groups'] if source['id'] in g['primitive_pointers']]);out=[]
    n=24 if master else 12
    def block(a,b,mat,label):
        if label not in {'launcher_case','launcher_control_lid','launcher_sagger_case_base','launcher_sagger_case_lid','launcher_spigot_guidance_housing','launcher_canister_cradle','launcher_periscope_hood'}:
            box(out,[src],a,b,mat,label);return
        bevel=min(.35,min(b[k]-a[k] for k in range(3))*.16)
        def outline(inset,z):
            x,y=a[0]+inset,a[1]+inset;X,Y=b[0]-inset,b[1]-inset;c=bevel*.6
            return [[x+c,y,z],[X-c,y,z],[X,y+c,z],[X,Y-c,z],[X-c,Y,z],[x+c,Y,z],[x,Y-c,z],[x,y+c,z]]
        solid(out,[src],[outline(bevel,a[2]),outline(0,a[2]+bevel),outline(0,b[2]-bevel),outline(bevel,b[2])],mat,label)
    def rod(a,b,r,mat,label,count=None):tube(out,[src],a,b,r,mat,label,count or n)
    def turned(stations,cy,cz,mat,label,count=None):
        count=count or n
        rings=[[[x,cy+r*math.cos(j*math.tau/count),cz+r*math.sin(j*math.tau/count)] for j in range(count)] for x,r in stations]
        direction=1.0 if stations[-1][0]>=stations[0][0] else -1.0
        emit(out,[src],rings[0],mat,label,inside=[stations[0][0]+direction,cy,cz])
        emit(out,[src],rings[-1],mat,label,inside=[stations[-1][0]-direction,cy,cz])
        for (x0,_),(x1,_),a,b in zip(stations,stations[1:],rings,rings[1:]):
            mid=[0.5*(x0+x1),cy,cz]
            for j in range(count):
                k=(j+1)%count
                emit(out,[src],[a[j],a[k],b[k],b[j]],mat,label,inside=mid)
    if base['shape_index']==161:
        # US DoD DD-ST-85-01240/01242: controller, tall periscope,
        # separate finned missile and case lid with its launch support.
        block([-7,1,-90.0],[7,14.5,-80.0],'crew_equipment_edge','launcher_case')
        block([-7.2,1,-80.0],[7.2,14.5,-78.0],'crew_equipment','launcher_control_lid')
        block([-6.8,.8,-80.1],[6.8,1.2,-79.5],'crew_equipment_light','launcher_case_seam')
        for x in(-5.5,4.8):block([x,.6,-84.0],[x+.7,1,-82.5],'crew_metal','launcher_case_catch')
        rod([-5.2,.7,-86.0],[4.8,.7,-86.0],.35,'crew_boot','launcher_carry_handle',8)
        rod([3,8,-78],[3,8,-47],1.0,'crew_equipment','launcher_sagger_periscope_mast',32 if master else 10)
        rod([3,8,-50],[3,8,-47],1.35,'crew_equipment_light','launcher_periscope_collar',24 if master else 8)
        block([1.3,6.6,-47.2],[5,9.4,-42.5],'crew_equipment','launcher_periscope_hood')
        block([4.8,6.9,-46],[5.1,9.1,-43],'crew_optic','launcher_periscope_window')
        # 9Sh16 periscope upper objective glare visor framing the window.
        block([4.9,6.75,-43.15],[5.75,9.25,-42.65],'crew_equipment_edge','launcher_periscope_visor')
        rod([5,6,-48],[-3.5,4.1,-48.4],.95,'crew_equipment_light','launcher_ocular_rim',24 if master else 8)
        turned([(-4.8,1.05),(-4.0,1.15),(-3.1,.85)],4.1,-48.4,'crew_boot','launcher_ocular_eyecup',24 if master else 8)
        turned([(-4.9,.65),(-4.8,.65)],4.1,-48.4,'crew_optic','launcher_ocular_glass',24 if master else 8)
        # Rubber bellows, short joystick and discrete control knobs.
        for z,r in((-78.1,1.5),(-77.7,1.3),(-77.3,1.05),(-76.9,.8)):
            rod([-1,8,z-.18],[-1,8,z+.18],r,'crew_boot','launcher_manual_control',24 if master else 6)
        rod([-1,8,-77.0],[-1,8,-74.6],.23,'crew_metal','launcher_manual_stick',6)
        rod([-1,8,-75.0],[-1,8,-74.1],.55,'crew_boot','launcher_manual_knob',24 if master else 6)
        for x,y in((-4.5,4),(3.7,12),(-4,12)):
            rod([x,y,-78.3],[x,y,-77.7],.7,'crew_boot','launcher_control_knob',24 if master else 6)
        for x in(-4,0,4):rod([x,.5,-88.0],[x,.2,-88.0],.65,'crew_equipment_edge','launcher_cable_socket',24 if master else 6)
        if master:
            for x in (-4,2):
                rod([x,14.5,-79.6],[x+2,14.5,-79.6],.22,'crew_metal','launcher_lid_hinge',n)
            # Master-only mechanical relief: top bezel, switches, mast clamps, bumper ribs,
            # periscope objective bezel/rivets, dial bezel & joystick boot collar (0 runtime tris).
            block([-6.1,2.2,-78.02],[6.1,13.3,-77.78],'crew_equipment_edge','launcher_control_bezel')
            for x in (-4.8,-2.8,2.2,4.4):
                rod([x,2.8,-78.0],[x,2.8,-77.15],.20,'crew_metal','launcher_toggle_switch',10)
            rod([-3.6,8.0,-78.02],[-3.6,8.0,-77.62],1.35,'crew_metal','launcher_dial_bezel',16)
            rod([-1.0,8.0,-78.04],[-1.0,8.0,-77.74],1.66,'crew_metal','launcher_boot_collar',16)
            for zc in (-68.5,-58.5):
                rod([3,8,zc-.75],[3,8,zc+.75],1.24,'crew_equipment_edge','launcher_periscope_mast_clamp',24)
                rod([3,9.2,zc],[3,10.1,zc],.34,'crew_metal','launcher_periscope_clamp_knob',12)
            # 9Sh16 periscope objective lens framing collar & corner rivets.
            for zb in (-46.15,-42.95):
                block([4.85,6.75,zb],[5.35,9.25,zb+.24],'crew_metal','launcher_periscope_bezel')
            for yb in (6.75,9.02):
                block([4.85,yb,-46.15],[5.35,yb+.23,-42.75],'crew_metal','launcher_periscope_bezel')
            for x in (-6.8,6.2):
                block([x,1.0,-89.6],[x+.7,14.5,-80.2],'crew_equipment_edge','launcher_case_rib')
        # The compact controller sits ahead of the forward boot and beside
        # the separate missile case. Keep the eye cup fixed at the real eye.
        for t in out:
            c=t['component']
            if 'ocular' in c:continue
            if 'periscope' in c:
                t['vertices']=[[round(x+2,6),round(y-2,6),z] for x,y,z in t['vertices']]
            else:
                t['vertices']=[[round(x+10.3,6),round((y-1)*2/3,6),z] for x,y,z in t['vertices']]
        # Case halves are low supports, not a fabricated shoulder launcher.
        block([3,10,-89.7],[43.5,19.7,-85.6],'crew_equipment_edge','launcher_sagger_case_base')
        block([3.3,10.2,-85.7],[43.2,19.5,-84.9],'crew_equipment','launcher_sagger_case_lid')
        for x in(10,28):block([x,12,-85],[x+1.2,17,-80],'crew_equipment_light','launcher_sagger_launch_support')
        # 9P111 launch guide rail beam & rear elevation quadrant arc.
        block([8.8,14.15,-80.55],[31.8,15.45,-79.65],'crew_metal','launcher_sagger_launch_rail')
        block([9.2,13.6,-83.8],[11.8,14.2,-80.2],'crew_equipment_edge','launcher_sagger_elevation_arc')
        # Wire-guidance control cable draped cleanly from 9S415 box to 9M14 launch base.
        rod([14.2,8.4,-88.2],[15.2,9.6,-89.2],.28,'crew_boot','launcher_guidance_cable',4)
        rod([15.2,9.6,-89.2],[16.2,10.6,-88.4],.28,'crew_boot','launcher_guidance_cable',4)
        turned([(6,1.6),(10,2.2),(29,2.4),(35,2.15),(40,1.3),(43,.12)],14.8,-77.7,'crew_equipment','launcher_sagger_missile',32 if master else 10)
        # Warhead piezo-fuze nose probe, metallic warhead ring & hollow rear rocket nozzle.
        rod([42.6,14.8,-77.7],[44.3,14.8,-77.7],.28,'crew_metal','launcher_sagger_fuze_probe',6)
        rod([34.5,14.8,-77.7],[35.6,14.8,-77.7],2.34,'crew_metal','launcher_missile_collar',8)
        rod([5.0,14.8,-77.7],[6.1,14.8,-77.7],1.66,'crew_metal','launcher_missile_nozzle',8)
        rod([4.90,14.8,-77.7],[5.22,14.8,-77.7],1.02,'crew_boot','launcher_missile_bore',6)
        if master:
            for xm in (10.2,29.0):
                turned([(xm-.25,2.38),(xm,2.52),(xm+.25,2.38)],14.8,-77.7,'crew_equipment_edge','launcher_missile_ring',24)
            # Master-only 9M14 missile booster nozzle ribs, fin-root brackets & launch rail latch pin.
            for j in range(4):
                ang=j*math.pi/2
                rod([10.5,14.8+2.35*math.cos(ang),-77.7+2.35*math.sin(ang)],
                    [18.5,14.8+2.35*math.cos(ang),-77.7+2.35*math.sin(ang)],.26,'crew_metal','launcher_fin_root_bracket',8)
                rod([5.1,14.8+1.52*math.cos(ang),-77.7+1.52*math.sin(ang)],
                    [6.6,14.8+1.72*math.cos(ang),-77.7+1.72*math.sin(ang)],.20,'crew_equipment_edge','launcher_booster_rib',6)
            rod([20.2,14.8,-80.75],[20.2,15.95,-80.75],.32,'crew_metal','launcher_rail_latch',8)
            for xl in (12.0,26.0,38.0):
                block([xl,9.8,-87.6],[xl+1.1,10.3,-84.8],'crew_metal','launcher_sagger_case_clasp')
            rod([10.5,12.2,-82.2],[10.5,13.9,-82.2],.75,'crew_boot','launcher_sagger_elev_knob',10)
        for x0,x1,r in((10,19,5.0),(26,31,3.3)):
            for j in range(4):
                angle=j*math.pi/2;radial=(math.cos(angle),math.sin(angle));normal=(-radial[1],radial[0])
                profile=((x0,2.25),(x0+(x1-x0)*.2,r),(x1-(x1-x0)*.1,r),(x1,2.25))
                rings=[[[x,14.8+radial[0]*radius+normal[0]*width,-77.7+radial[1]*radius+normal[1]*width] for x,radius in profile] for width in(-.16,.16)]
                solid(out,[src],rings,'crew_equipment','launcher_sagger_cruciform_fin')

    else:
        # Mil.ru field photograph: long horizontal container, guidance housing,
        # offset optical sight, cradle and three spreading legs with ground feet.
        turned([(-7,2.4),(-6.5,2.7),(40.8,2.7),(42,2.9),(43,2.9)],17,-49,'crew_equipment','launcher_spigot_canister',32 if master else 10)
        # Flared fiberglass rear venturi blast cone + dark recessed throat + cradle clamps!
        rod([-9.4,17,-49],[-6.8,17,-49],2.82,'crew_equipment_edge','launcher_rear_venturi_cone',8)
        rod([-9.46,17,-49],[-8.90,17,-49],2.15,'crew_boot','launcher_rear_venturi_bore',8)
        for xm in (6.5,13.5):
            rod([xm-.32,17,-49],[xm+.32,17,-49],2.96,'crew_metal','launcher_cradle_clamp',8)
        for x in(-5,29):turned([(x-.6,2.7),(x-.43,2.85),(x+.43,2.85),(x+.6,2.7)],17,-49,'crew_equipment_light','launcher_canister_band',32 if master else 12)
        turned([(43.05,2.5),(43.2,2.5)],17,-49,'crew_equipment_edge','launcher_canister_endcap',24 if master else 8)
        block([0,6,-65],[14,17,-55],'crew_equipment','launcher_spigot_guidance_housing')
        # Iconic 9Sh119 forward optical tracker telescope hood & recessed blue-tinted objective lens.
        rod([13.2,9.2,-57.5],[17.8,9.2,-57.5],1.55,'crew_equipment_edge','launcher_spigot_sight_hood',8)
        rod([17.5,9.2,-57.5],[18.1,9.2,-57.5],1.18,'crew_optic','launcher_spigot_sight_lens',8)
        block([-.2,5.7,-64],[13.8,6,-63.4],'crew_equipment_light','launcher_case_seam')
        block([0,6,-65.2],[14,17,-64.4],'crew_equipment_edge','launcher_case')
        for x in(1,11):block([x,5.4,-58],[x+.7,6,-56.7],'crew_metal','launcher_case_catch')
        rod([2,5.4,-62],[10,5.4,-62],.3,'crew_boot','launcher_carry_handle',6)
        block([5,12,-55],[15,18,-52],'crew_equipment_edge','launcher_canister_cradle')
        rod([3,8,-56],[-3.5,4.1,-48.4],1.15,'crew_equipment_light','launcher_ocular_rim',24 if master else 8)
        turned([(-4.8,1.2),(-4.0,1.3),(-3.1,.9)],4.1,-48.4,'crew_boot','launcher_ocular_eyecup',24 if master else 8)
        turned([(-4.9,.75),(-4.8,.75)],4.1,-48.4,'crew_optic','launcher_ocular_glass',24 if master else 8)
        for y,dy_pin in((5.3,-0.65),(17.5,0.65)):
            rod([3,y,-60],[3,y+.25,-60],1.15,'crew_equipment_edge','launcher_aiming_handwheel',24 if master else 8)
            rod([3.4,y+0.12,-60.4],[3.4,y+0.12+dy_pin,-60.4],.34,'crew_boot','launcher_handwheel_grip',6)
        rod([11,12,-71],[11,12,-65],1.15,'crew_equipment_edge','launcher_tripod_pivot',24 if master else 8)
        rod([11,12,-69.0],[11,12,-67.0],1.55,'crew_metal','launcher_traverse_drum',8)
        for x,y in((2,10),(25,3),(21,18.5)):
            rod([11,12,-70],[x,y,-88.7],.65,'crew_equipment','launcher_tripod_leg',24 if master else 8)
            mx,my,mz = (11+x)*.5, (12+y)*.5, (-70-88.7)*.5
            rod([mx-(x-11)*.04,my-(y-12)*.04,mz+.85],[mx+(x-11)*.04,my+(y-12)*.04,mz-.85],.94,'crew_equipment_edge','launcher_tripod_collar',6)
            rod([11,12,-77.5],[mx,my,mz],.34,'crew_metal','launcher_tripod_brace',4)
            block([x-1.5,y-.7,-90],[x+1.5,y+.7,-89],'crew_equipment_edge','launcher_tripod_foot')
        rod([11,12,-78.4],[11,12,-76.6],1.05,'crew_equipment_edge','launcher_tripod_spreader_hub',6)
        if master:
            # Master-only mechanical relief: muzzle collar, fiberglass tube ribs, venturi lock bolts,
            # 9Sh119 sight bezel/drum, tripod traverse lock lever, leg wingnuts & spade cleats (0 runtime tris).
            turned([(41.4,2.85),(42.1,2.98),(42.8,2.92)],17,-49,'crew_equipment_edge','launcher_muzzle_collar',24)
            for xr in (1.5,19.5,35.5):
                turned([(xr-.28,2.72),(xr,2.92),(xr+.28,2.72)],17,-49,'crew_equipment_edge','launcher_tube_rib',24)
            for j in range(4):
                ang=j*math.pi/2+math.pi/4
                rod([-7.2,17+2.68*math.cos(ang),-49+2.68*math.sin(ang)],
                    [-6.4,17+2.68*math.cos(ang),-49+2.68*math.sin(ang)],.22,'crew_metal','launcher_venturi_bolt',8)
            rod([17.35,9.2,-57.5],[17.95,9.2,-57.5],1.66,'crew_metal','launcher_sight_bezel',16)
            rod([14.2,10.6,-56.4],[14.2,11.6,-56.4],.62,'crew_boot','launcher_sight_drum',10)
            rod([11.0,10.4,-68.0],[11.0,9.1,-68.0],.34,'crew_metal','launcher_traverse_lock',8)
            for lx,ly in ((2,10),(25,3),(21,18.5)):
                mx,my,mz=(11+lx)*.5,(12+ly)*.5,(-70-88.7)*.5
                rod([mx,my,mz],[mx+(lx-11)*.08,my+(ly-12)*.08,mz+.45],.28,'crew_metal','launcher_leg_wingnut',8)
                block([lx-1.35,ly-.82,-90.0],[lx+1.35,ly-.45,-89.15],'crew_metal','launcher_foot_cleat')
            block([1.2,5.68,-63.2],[12.8,6.0,-55.8],'crew_equipment_edge','launcher_housing_faceplate')
            for bx in (1.9,12.1):
                for bz in (-62.5,-56.5):
                    rod([bx,5.45,bz],[bx,5.75,bz],.22,'crew_metal','launcher_housing_bolt',10)
    return out
