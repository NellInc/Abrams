"""Source-group-owned Tactical wheeled silhouettes, in raw source coordinates.

Family references and source-equipment limitations are in wheeled-notes.md.
This module supplies geometry only; it never changes game logic or source assets.
"""
import math
from tools.build_pc_modern_assets import MATERIALS

FINISHES = {
    'truck_headlamp_glass': ('lamp',(215,211,174),('optic',.22,0.,0.)),
    'truck_stop_glass': ('lamp',(150,29,19),('optic',.24,0.,0.)),
    'truck_indicator_glass': ('lamp',(207,121,25),('optic',.24,0.,0.)),
    'truck_crate_wood': ('timber',(111,91,60),None),
}
MATERIALS.update({name:list(spec[1]) for name,spec in FINISHES.items()})


def _side_skin_x(triangles,names,y,z,side):
    """Intersect the actual side skin, including its tapered triangular facets."""
    hits=[]
    for t in triangles:
        if t['component'] not in names:continue
        a,b,c=t['vertices'];den=(b[2]-c[2])*(a[1]-c[1])+(c[1]-b[1])*(a[2]-c[2])
        if abs(den)<1e-9:continue
        u=((b[2]-c[2])*(y-c[1])+(c[1]-b[1])*(z-c[2]))/den
        v=((c[2]-a[2])*(y-c[1])+(a[1]-c[1])*(z-c[2]))/den;w=1-u-v
        if min(u,v,w)>=-1e-7:hits.append(u*a[0]+v*b[0]+w*c[0])
    if not hits:raise ValueError(f'Side fitting missed skin at {y,z}')
    return max(hits) if side>0 else min(hits)


def geometry(base, master=False):
    from tools.build_pc_tactical_vehicles import source_groups, emit, solid, box, tube, hatch
    out = []
    wheel_centres = {}
    groups = source_groups(base)
    shape = base['shape_index']
    if shape==159:
        from tools.build_pc_tactical_vehicles import TACTICAL_PALETTE
        TACTICAL_PALETTE.update({name:list(spec[1]) for name,spec in FINISHES.items()})
    if shape not in (137, 141, 143, 159):
        raise ValueError(f'Unsupported wheeled Tactical shape: {shape}')

    def plate(g, points, material, name):
        emit(out, groups[g], points, material, name)

    def side_plate(g,side,yzs,skin,material,name):
        from tools.build_pc_modern_assets import cross,sub
        names={skin} if isinstance(skin,str) else skin
        points=[[_side_skin_x(out,names,y,z,side)+side*.10,y,z] for y,z in yzs]
        if cross(sub(points[1],points[0]),sub(points[2],points[0]))[0]*side<0:points.reverse()
        plate(g,points,material,name)

    def block(g, lo, hi, material, name):
        box(out, groups[g], lo, hi, material, name)

    def pipe(g, a, b, r, material, name, segments=12, tip=None, open_end=False):
        tube(out, groups[g], a, b, r, material, name, segments, tip=tip, open_end=open_end)

    def loft(g, rings, material, name,cap_end=True):
        solid(out, groups[g], rings, material, name,cap_end=cap_end)

    def wheel(g, side, y, z, radius, inner, outer, name):
        if shape == 159:
            truck_wheel(g,side,y,z,radius,outer,name)
            return
        # Rounded shoulder: five rings, so the tyre has volume and the rim is
        # visibly recessed. The tread is actual master geometry for the bake.
        wheel_centres[name]=y
        n = 64 if master else 48
        rings = []
        crown=.965 if master else 1.
        shoulder=.945 if master else .98
        for x, r in ((inner, radius*.82), (inner+1.2, radius*shoulder),
                     ((inner+outer)*.5, radius*crown), (outer-1.2, radius*shoulder),
                     (outer, radius*.82)):
            rings.append([[side*x, y+r*math.cos(j*math.tau/n), z+r*math.sin(j*math.tau/n)] for j in range(n)])
        loft(g, rings, 'tyre', name+'_tyre')
        pipe(g,[side*(outer-.4),y,z],[side*(outer+.1),y,z],radius*.57,'wheel',name+'_rim',24 if master else 16)
        pipe(g,[side*(outer+.1),y,z],[side*(outer+.65),y,z],radius*.26,'hub',name+'_hub',16 if master else 12)
        lug_count=6
        for j in range(lug_count):
            t=j*math.tau/lug_count
            yy=y+radius*.39*math.cos(t); zz=z+radius*.39*math.sin(t)
            pipe(g,[side*(outer+.12),yy,zz],[side*(outer+.31),yy,zz],radius*.045,'steel',name+'_lug',6)
        if master:
            # Broad staggered rubber lugs, with real channels between them.
            # All crowns stay within the existing tyre radius. Unlike narrow
            # metallic tubes these bake as continuous chevrons, not bright dots.
            middle=(inner+outer)*.5
            def treadpoint(x,t,r):return [side*x,y+r*math.cos(t),z+r*math.sin(t)]
            for j in range(24):
                for half in (-1,1):
                    t=(j+(0.15 if half<0 else 0))*math.tau/24
                    x0=middle+half*.3;x1=middle+half*((outer-inner)*.5-1.7)
                    path=((x0,t-.075,radius*.999),(x1,t-.14,radius*.954),
                          (x1,t+.01,radius*.954),(x0,t+.075,radius*.999))
                    loft(g,[[treadpoint(x,a,r-depth) for x,a,r in path] for depth in (.45,0)],
                         'tyre',name+'_rubber_chevron_tread')

    def truck_wheel(g,side,y,z,radius,outer,name):
        # Real annular rubber leaves the wheel dish exposed. Working if the
        # outer bead surrounds a recessed rim instead of a rubber end cap.
        front=name.endswith('_2')
        spans=[(outer-8.3,outer,name)]
        if not front:spans.append((outer-17.4,outer-9.1,name+'_inner'))
        for inner,edge,label in spans:
            n=48 if master else (12 if label.endswith('_inner') else 24)
            middle=(inner+edge)*.5
            profile=((inner,.59),(inner+.6,.93),(middle,.975 if master else 1.),
                     (edge-.6,.93),(edge,.59))
            rings=[[[side*x,y+radius*r*math.cos(j*math.tau/n),z+radius*r*math.sin(j*math.tau/n)]
                    for j in range(n)] for x,r in profile]
            for a,b in zip(rings,rings[1:]+rings[:1]):
                for j in range(n):
                    k=(j+1)%n;t=(j+.5)*math.tau/n
                    inside=[side*middle,y+radius*.80*math.cos(t),z+radius*.80*math.sin(t)]
                    emit(out,groups[g],[a[j],a[k],b[k],b[j]],'tyre',label+'_tyre',inside)
            if master:
                def treadpoint(x,t,r):return [side*x,y+r*math.cos(t),z+r*math.sin(t)]
                for j in range(24):
                    for half in (-1,1):
                        t=(j+(.15 if half<0 else 0))*math.tau/24
                        x0=middle+half*.2;x1=middle+half*((edge-inner)*.5-.7)
                        path=((x0,t-.075,radius*.999),(x1,t-.14,radius*.945),
                              (x1,t+.01,radius*.945),(x0,t+.075,radius*.999))
                        loft(g,[[treadpoint(x,a,r-d) for x,a,r in path] for d in (.38,0)],
                             'tyre',label+'_rubber_chevron_tread')
        depth=1.25 if front else 3.1
        n=32 if master else 24
        rings=[[[side*x,y+radius*r*math.cos(j*math.tau/n),z+radius*r*math.sin(j*math.tau/n)]
                for j in range(n)] for x,r in ((outer+.12,.605),(outer+.12,.54),(outer-depth,.48))]
        for ra,rb in zip(rings,rings[1:]):
            for j in range(n):
                k=(j+1)%n
                emit(out,groups[g],[ra[j],ra[k],rb[k],rb[j]],'wheel',name+'_rim',[side*(outer-depth-50),y,z])
        # Six punched ventilation openings and six nuts surround a seated hub.
        # Working if front spindle and deeper rear dish have different profiles.
        rise=.8 if front else .45
        def dishpoint(r,t,back=0):
            xx=outer-depth+rise*(.48-r)/.26-back
            return [side*xx,y+radius*r*math.cos(t),z+radius*r*math.sin(t)]
        for sector in range(6):
            angles=[(sector*60+a)*math.pi/180 for a in (-30,-12,12,30)]
            radii=(.22,.30,.43,.48)
            for row in range(3):
                for col in range(3):
                    if row==1 and col==1:continue
                    points=[dishpoint(radii[row],angles[col]),dishpoint(radii[row+1],angles[col]),
                            dishpoint(radii[row+1],angles[col+1]),dishpoint(radii[row],angles[col+1])]
                    emit(out,groups[g],points,'wheel',name+'_vented_dish',[side*(outer-depth-2),y,z])
            hole=[(.30,angles[1]),(.43,angles[1]),(.43,angles[2]),(.30,angles[2])]
            for a,b in zip(hole,hole[1:]+hole[:1]):
                quad=[dishpoint(*a),dishpoint(*b),dishpoint(*b,.5),dishpoint(*a,.5)]
                emit(out,groups[g],quad if side>0 else quad[::-1],'wheel',name+'_vent_return')
            t=sector*math.tau/6
            yy=y+radius*.265*math.cos(t);zz=z+radius*.265*math.sin(t)
            xx=outer-depth+rise*(.48-.265)/.26
            pipe(g,[side*(xx+.02),yy,zz],[side*(xx+.32),yy,zz],radius*.04,'steel',name+'_lug',6)
        root=outer-depth+rise-.12;tip=outer+.65 if front else root+.65
        pipe(g,[side*root,y,z],[side*tip,y,z],radius*.22,'hub',name+'_hub',10,tip=radius*.18)

    def lights(g, width, y, z, radius=2):
        from tools.pc_tactical_vehicle_refinement import _skin_z
        skin={'btr_compound_bow' if shape==137 else 'brdm_compound_boat_hull'}
        for side in (-1,1):
            x=side*width
            top=max(_skin_z({'triangles':out},skin,xx,yy)
                    for xx in (x-radius*1.2,x,x+radius*1.2) for yy in (y-.6,y,y+.3))
            centre=max(z,top+radius*1.2+.12)
            # The complete aperture clears the bow; a short foot contacts the
            # actual armour below the housing instead of leaving it suspended.
            block(g,[x-radius*.3,y-.5,top-.2],[x+radius*.3,y-.1,centre-radius*1.2+.15],
                  'steel','headlight_mount_foot')
            pipe(g,[x,y-.6,centre],[x,y,centre],radius*1.2,'steel','headlight_housing',16)
            pipe(g,[x,y,centre],[x,y+.3,centre],radius,'lamp','headlight_lens',16)
            for dx in (-radius*1.35,radius*1.35):
                pipe(g,[x+dx,y+.35,centre-radius],[x+dx,y+.35,centre+radius*1.3],.28,'steel','lamp_guard',6)
            pipe(g,[x-radius*1.35,y+.35,centre+radius*1.3],[x+radius*1.35,y+.35,centre+radius*1.3],.28,'steel','lamp_guard',6)

    if shape == 137:
        # Eight wheels in paired axles, with the characteristic central gap.
        # Their diameter is restricted by the source's unusually shallow bounds.
        for side in (-1,1):
            for i,y in enumerate((-61,-36,18,43)):
                wheel(0,side,y,-1,10.8,21.5,29.2,f'btr_{side}_axle_{i}')
        loft(0,[[[-18,-79,-6],[18,-79,-6],[18,57,-6],[-18,57,-6]],
                [[-25,-82,7],[25,-82,7],[26,57,7],[-26,57,7]],
                [[-23,-61,15],[23,-61,15],[24,38,15],[-24,38,15]]], 'olive','btr_boat_armour')
        # Compound truncated bow, with thickness below the forward deck.
        loft(0,[[[-23,38,-5],[23,38,-5],[24,38,12],[-24,38,12]],
                [[-21,60,-3],[21,60,-3],[22,60,9],[-22,60,9]],
                [[-18,74,0],[18,74,0],[20,74,4],[-20,74,4]]],
             'olive','btr_compound_bow')
        loft(0,[[[-24,28,10],[24,28,10],[24,61,10],[-24,61,10]],
                [[-21,30,18],[21,30,18],[21,43,18],[-21,43,18]]],
             'olive','btr_raised_crew_wedge')
        for x0,x1 in ((-18,-1.5),(1.5,18)):
            plate(0,[[x0,46.75,16.4],[x1,46.75,16.4],[x1,57.55,11.6],[x0,57.55,11.6]],
                  'optic','btr_crew_windscreen')
            plate(0,[[x0-.5,43.4,18],[x1+.5,43.4,18],[x1+.5,46.6,16.6],[x0-.5,46.6,16.6]],
                  'hatch','btr_window_shutter')
            tube(out,groups[0],[x0,57.8,11.5],[x1,57.8,11.5],.3,'olive_edge','btr_window_sill',8)
        for side in (-1,1):
            # Armored windscreen shutter prop struts and forward crew roof periscope hoods.
            pipe(0,[side*18.2,46.4,16.65],[side*18.2,50.2,14.75],.35,'steel','btr_shutter_strut',4)
            px=side*11.0
            block(0,[px-2.2,36.5,17.9],[px+2.2,41.0,19.7],'olive_edge','btr_roof_periscope_hood')
            block(0,[px-1.6,40.85,18.25],[px+1.6,41.25,19.35],'optic','btr_roof_periscope_glass')
        plate(0,[[-19,65,7.8],[19,65,7.8],[18,70,6],[-18,70,6]],'hatch','btr_folded_trim_vane')
        for x_rib in (-12,0,12):
            rib0=[[x_rib-.45,65.2,7.63],[x_rib+.45,65.2,7.63],[x_rib+.45,69.8,5.97],[x_rib-.45,69.8,5.97]]
            loft(0,[rib0,[[p[0],p[1],p[2]+.58] for p in rib0]],'olive_edge','btr_trim_vane_rib')
        for x_hinge in (-11,11):
            arm0=[[x_hinge-.65,69.2,5.7],[x_hinge+.65,69.2,5.7],[x_hinge+.65,71.2,4.7],[x_hinge-.65,71.2,4.7]]
            loft(0,[arm0,[[p[0],p[1],p[2]+.65] for p in arm0]],'steel','btr_trim_vane_hinge')
        for side in (-1,1):
            # Long fender strips and triangular central troop doors.
            lo,hi=sorted((side*22,side*29.5))
            block(0,[lo,-77,9],[hi,56,10],'olive_edge','btr_fender')
            side_plate(0,side,[(-17,7),(5,7),(1,14),(-10,14)],'btr_boat_armour','hatch','btr_triangular_door')
            for y in (-43,-25,-7):
                pipe(0,[side*24.5,y,12],[side*25,y,12],1,'steel','btr_firing_port',10)
                xb=_side_skin_x(out,{'btr_boat_armour'},y,12.8,side)
                xt=_side_skin_x(out,{'btr_boat_armour'},y,13.7,side)
                loft(0,[[[xb-side*.2,y-1.5,12.8],[xb-side*.2,y+1.5,12.8],[xt-side*.2,y+1.4,13.8],[xt-side*.2,y-1.4,13.8]],
                        [[xb+side*1.05,y-1.2,12.6],[xb+side*1.05,y+1.2,12.6],[xt+side*.85,y+1.1,13.35],[xt+side*.85,y-1.1,13.35]]],
                     'olive_edge','btr_firing_port_visor')
            for y in (-48,-29,-9):
                block(0,[min(side*23.3,side*24.1),y,14.7],[max(side*23.3,side*24.1),y+4,15.4],'optic','btr_vision_block')
            # Twin rear engine-deck exhaust mufflers, tailpipes and angled heat shields.
            pipe(0,[side*21.5,-63.0,15.1],[side*21.5,-77.0,9.75],1.35,'steel','btr_exhaust_muffler',8)
            pipe(0,[side*21.5,-77.0,9.75],[side*21.5,-80.5,8.40],.80,'vent','btr_exhaust_tailpipe',6)
            sh_top=[[side*20.1,-63.5,16.55],[side*22.9,-63.5,16.35],[side*22.9,-76.5,11.40],[side*20.1,-76.5,11.60]]
            loft(0,[sh_top,[[p[0],p[1],p[2]+.35] for p in sh_top]],'olive_edge','btr_exhaust_heat_shield')
            sh_side=[[side*22.9,-63.5,16.35],[side*23.1,-63.5,14.55],[side*23.1,-76.5,9.60],[side*22.9,-76.5,11.40]]
            loft(0,[sh_side,[[p[0]-side*.32,p[1],p[2]] for p in sh_side]],'olive_edge','btr_exhaust_heat_shield')
            # Lower rear tow shackle clevis brackets and recessed rear tail lamps.
            block(0,[side*14.6-1.2,-80.6,-3.6],[side*14.6+1.2,-78.8,-1.2],'steel','btr_rear_tow_shackle')
            block(0,[side*19.2-1.4,-82.2,4.6],[side*19.2+1.4,-80.8,6.6],'olive_edge','btr_tail_lamp_housing')
            block(0,[side*19.2-1.0,-82.35,4.95],[side*19.2+1.0,-81.9,6.25],'red','btr_tail_lamp_lens')
            if master:
                for y_rib in (-52, -32, 8, 28):
                    tube(out,groups[0],[side*24.8,y_rib,7.5],[side*23.6,y_rib,14.2],.26,'olive_edge','btr_hull_panel_seam',6)
                for y_grab in (-40, -22, 16):
                    tube(out,groups[0],[side*23.8,y_grab,13.6],[side*23.8,y_grab+5.5,13.6],.24,'steel','btr_side_grab_rail',6)
                for y_bolt in (-68, -50, -30, -10, 12, 32, 48):
                    tube(out,groups[0],[side*25.4,y_bolt,9.5],[side*26.1,y_bolt,9.5],.24,'steel','btr_fender_bolt',6)
                # Master-only chine hull weld beads and perforated heat-shield ribs.
                tube(out,groups[0],[side*25.05,-78.0,7.05],[side*25.95,52.0,7.05],.24,'olive_edge','btr_hull_weld_bead',6)
                for k_r in range(6):
                    yr=-65.0-k_r*2.0
                    zr=16.90+(yr+63.5)*(4.95/13.0)
                    tube(out,groups[0],[side*20.3,yr,zr+.04],[side*22.7,yr,zr-.16],.18,'steel','btr_exhaust_shield_rib',6)
        for x in (-11,11):
            hatch(out,groups[0],x,-20,15,5,master,'btr_roof_hatch')
        if master:
            for x_clasp in (-14, 0, 14):
                block(0,[x_clasp-1.1,-62,14.9],[x_clasp+1.1,-59,15.5],'steel','btr_engine_deck_clasp')
            for x_h in (-16,-6,6,16):
                tube(out,groups[0],[x_h-1.2,-52.5,15.15],[x_h+1.2,-52.5,15.15],.28,'steel','btr_engine_hatch_hinge',6)
                block(0,[x_h-.8,-46.5,14.95],[x_h+.8,-44.8,15.45],'steel','btr_engine_hatch_latch')
            for x_wh in (-3.8,3.8):
                tube(out,groups[0],[x_wh-1.1,-82.3,8.9],[x_wh+1.1,-82.3,8.9],.38,'steel','btr_waterjet_shutter_hinge',6)
            block(0,[-1.4,-82.7,-5.4],[1.4,-81.8,-4.4],'steel','btr_waterjet_shutter_latch')
            for j_wj in range(8):
                aw = j_wj * math.tau / 8
                tube(out,groups[0],[7.6*math.cos(aw),-82.1,2+7.6*math.sin(aw)],[7.6*math.cos(aw),-82.8,2+7.6*math.sin(aw)],.30,'steel','btr_waterjet_bolt',6)
        for i in range(12):
            block(0,[-15,-75+i*1.1,11.6],[15,-74.5+i*1.1,12.0],'vent','btr_engine_louvre')
        lights(0,20,62,8,1.2)
        pipe(0,[0,-82,2],[0,-83,2],7,'vent','btr_waterjet',20)
        # Turret alone belongs to original filled group 2. Existing line gun
        # groups remain authoritative and receive no replacement triangles.
        rings=[]
        for r,z in ((14,16),(14.5,18),(10,26.8)):
            rings.append([[r*math.cos(j*math.tau/24),18+r*.86*math.sin(j*math.tau/24),z] for j in range(24)])
        loft(2,rings,'olive','btr_conical_turret')
        pipe(2,[0,18,26.8],[0,18,27.4],5,'hatch','btr_turret_lid',20)
        block(2,[-3,24,19],[3,32,24],'equipment','btr_source_mantlet')
        # BPU-1 turret OU-3GA2M searchlight and KPVT/PKT barrel cooling shrouds.
        block(2,[7.5,23.5,21.4],[10.8,26.2,22.6],'steel','btr_turret_searchlight_mount')
        pipe(2,[10.2,24.8,23.6],[10.2,28.0,23.6],1.65,'olive_edge','btr_turret_searchlight',8)
        pipe(2,[10.2,28.0,23.6],[10.2,28.45,23.6],1.35,'optic','btr_turret_searchlight_lens',8)
        block(2,[8.5,27.6,25.0],[11.9,29.2,25.4],'olive_edge','btr_turret_searchlight_hood')
        pipe(2,[0,38.0,23.2],[0,53.5,23.2],.95,'steel','btr_kpvt_cooling_shroud',8,tip=.78)
        for y_col in (42.5,48.0):
            pipe(2,[0,y_col,23.2],[0,y_col+1.1,23.2],1.08,'olive_edge','btr_kpvt_shroud_collar',6)
        pipe(2,[2.0,38.0,21.8],[2.0,49.0,21.8],.42,'steel','btr_pkt_barrel_shroud',6)
        if master:
            for j_w in range(16):
                a0=j_w*math.tau/16; a1=(j_w+1)*math.tau/16
                tube(out,groups[2],[14.15*math.cos(a0),18+14.15*.86*math.sin(a0),16.25],
                     [14.15*math.cos(a1),18+14.15*.86*math.sin(a1),16.25],.22,'olive_edge','btr_turret_weld_bead',6)
            for y_v in (40.5,44.8,46.4,50.5,52.0):
                for side_v in (-1,1):
                    tube(out,groups[2],[side_v*.78,y_v,23.2],[side_v*1.02,y_v,23.2],.22,'vent','btr_kpvt_shroud_vent',6)

    elif shape in (141,143):
        # Both game labels retain the same three original equipment anchor sheets.
        # Deep boat lower hull: rounded rear, full shoulders, a two-slope
        # bow and a short vertical nose rather than a single knife-like facet.
        loft(0,[[[-27,-93,-12],[27,-93,-12],[33,-93,5],[-33,-93,5]],
                [[-31,-76,-19],[31,-76,-19],[42,-76,7],[-42,-76,7]],
                [[-31,56,-19],[31,56,-19],[41,56,8],[-41,56,8]],
                [[-29,88,-10],[29,88,-10],[37,88,7],[-37,88,7]],
                [[-25,105,-2],[25,105,-2],[31,105,3],[-31,105,3]]],
             'olive','brdm_compound_boat_hull')
        # Separate crew enclosure gives the windshield a real, steep face.
        loft(0,[[[-36,-77,7],[36,-77,7],[36,48,7],[-36,48,7]],
                [[-32,-66,20],[32,-66,20],[32,18,20],[-32,18,20]]],
             'olive','brdm_raised_crew_enclosure')
        for x0,x1 in ((-29,-2),(2,29)):
            plate(0,[[x0,22.85,18],[x1,22.85,18],[x1,41.3,10],[x0,41.3,10]],
                  'optic','brdm_broad_crew_windscreen')
            # Upper armoured shutters and pronounced lower window sills frame
            # the broad paired glass, without hiding it under another shell.
            plate(0,[[x0-1,18.5,20],[x1+1,18.5,20],[x1+1,22.6,18.2],[x0-1,22.6,18.2]],
                  'hatch','brdm_armoured_window_shutter')
            pipe(0,[x0-1,41.8,9.8],[x1+1,41.8,9.8],.55,'olive_edge','brdm_window_sill',8)
        # Armored windscreen shutter stay props and upper hinge knuckles.
        for x_p in (-29.4,-1.5,1.5,29.4):
            pipe(0,[x_p,22.4,18.25],[x_p,28.0,15.55],.40,'steel','brdm_shutter_prop',6)
        for x_h in (-24,-6,6,24):
            block(0,[x_h-1.2,17.8,19.8],[x_h+1.2,19.2,20.6],'steel','brdm_shutter_hinge')
        # Roof whip antenna armored pot, insulator, spring base and mast (inside source_bounds).
        pipe(0,[26.5,-28.0,19.9],[26.5,-28.0,21.4],2.1,'olive_edge','brdm_antenna_base_pot',12,tip=1.65)
        pipe(0,[26.5,-28.0,21.4],[26.5,-28.0,22.8],1.25,'tyre','brdm_antenna_insulator',10,tip=1.0)
        pipe(0,[26.5,-28.0,22.8],[26.5,-28.0,25.4],.78,'steel','brdm_antenna_spring_base',10,tip=.55)
        pipe(0,[26.5,-28.0,25.4],[26.5,-28.0,37.8],.34,'steel','brdm_antenna_whip_mast',8,tip=.18)
        for side in (-1,1):
            window=[[side*35.0,-9,10.8],[side*35.0,11,10.8],
                    [side*32.7,11,18.2],[side*32.7,-9,18.2]]
            plate(0,window if side>0 else window[::-1],'optic','brdm_crew_side_glass')
            pipe(0,[side*35.2,-10,10.5],[side*35.2,12,10.5],.45,'olive_edge','brdm_side_window_sill',8)
            # Side grab handles on the sloped crew flanks (clear of windows and periscopes).
            for y_g in (-27.5,15.0):
                xlo=_side_skin_x(out,{'brdm_raised_crew_enclosure'},y_g,10.5,side)
                xhi=_side_skin_x(out,{'brdm_raised_crew_enclosure'},y_g,16.5,side)
                pipe(0,[xlo-side*.2,y_g,10.5],[xlo+side*1.25,y_g,10.5],.36,'steel','brdm_side_grab_handle',6)
                pipe(0,[xhi-side*.2,y_g,16.5],[xhi+side*1.25,y_g,16.5],.36,'steel','brdm_side_grab_handle',6)
                pipe(0,[xlo+side*1.25,y_g,10.5],[xhi+side*1.25,y_g,16.5],.36,'steel','brdm_side_grab_handle',6)
            # Recessed lower boarding step rungs tucked inside wheel width between axles.
            for z_st in (-13.0,-7.8):
                xs=_side_skin_x(out,{'brdm_compound_boat_hull'},2.0,z_st,side)
                lo_p,hi_p=sorted((xs-side*.25,xs+side*.35))
                block(0,[lo_p,-4.5,z_st-1.1],[hi_p,8.5,z_st+1.1],'olive_edge','brdm_boarding_step_plate')
                lo_b,hi_b=sorted((xs-side*.1,xs+side*1.9))
                for y_e in (-4.0,8.0):
                    block(0,[lo_b,y_e-.45,z_st-.65],[hi_b,y_e+.45,z_st+.65],'steel','brdm_boarding_step_bracket')
                pipe(0,[xs+side*1.65,-4.0,z_st],[xs+side*1.65,8.0,z_st],.42,'steel','brdm_boarding_step_rung',6)
            # Rear twin exhaust mufflers, tailpipes, heat shields and recessed tail lamps.
            pipe(0,[side*24.5,-76.5,7.6],[side*24.5,-88.5,6.2],1.65,'steel','brdm_exhaust_muffler',10)
            pipe(0,[side*24.5,-88.0,6.2],[side*24.5,-93.0,5.2],.95,'vent','brdm_exhaust_pipe',8)
            ex0=[[side*22.6,-76.8,9.45],[side*26.4,-76.8,9.15],[side*26.4,-88.4,7.80],[side*22.6,-88.4,8.10]]
            loft(0,[ex0,[[p[0],p[1],p[2]+.42] for p in ex0]],'olive_edge','brdm_exhaust_heat_shield')
            block(0,[side*24.0-2.1,-93.5,-1.2],[side*24.0+2.1,-92.0,2.2],'olive_edge','brdm_tail_lamp_housing')
            block(0,[side*24.0-1.5,-93.65,-.6],[side*24.0+1.5,-93.1,1.6],'red','brdm_tail_lamp_lens')
            block(0,[side*24.0-2.3,-93.8,2.0],[side*24.0+2.3,-92.2,2.5],'olive_edge','brdm_tail_lamp_brow')
        plate(0,[[-31,83,8.1],[31,83,8.1],[29,92,6.3],[-29,92,6.3]],
              'hatch','brdm_folded_wave_deflector')
        for x_rib in (-24,-12,0,12,24):
            wr0=[[x_rib-.55,83.4,7.92],[x_rib+.55,83.4,7.92],[x_rib+.55,91.6,6.28],[x_rib-.55,91.6,6.28]]
            loft(0,[wr0,[[p[0],p[1],p[2]+.65] for p in wr0]],'olive_edge','brdm_wave_vane_rib')
        for x_hg in (-20,0,20):
            wh0=[[x_hg-.8,91.0,5.8],[x_hg+.8,91.0,5.8],[x_hg+.8,93.8,4.9],[x_hg-.8,93.8,4.9]]
            loft(0,[wh0,[[p[0],p[1],p[2]+.85] for p in wh0]],'steel','brdm_wave_vane_hinge')
            pipe(0,[x_hg-1.5,92.2,6.2],[x_hg+1.5,92.2,6.2],.55,'steel','brdm_wave_vane_hinge_pin',6)
        for side,g in ((1,2),(-1,3)):
            for i,y in enumerate((-40,50)):
                wheel(g,side,y,-20,14.8,31.3,44.2,f'brdm_{side}_wheel_{i}')
            # Road-going 9P148 reference: auxiliary trench wheels are stowed
            # behind the lower side panel, with no exposed mini road wheels.
            lo,hi=sorted((side*30.8,side*31.3))
            block(0,[lo,-18,-18.5],[hi,28,-11.8],'olive','brdm_stowed_auxiliary_wheel_panel')
            if master:
                for y_b in (-14, 0, 14, 24):
                    pipe(0,[side*30.9,y_b,-12.5],[side*31.45,y_b,-12.5],.32,'steel','brdm_belly_panel_latch',6)
                for y_r in (-58, -32, -8, 18, 42, 66):
                    pipe(0,[side*36.5,y_r,7.5],[side*34.2,y_r,16.5],.28,'olive_edge','brdm_side_armor_seam',6)
                for y_h in (-48, -28, 12, 34):
                    pipe(0,[side*33.6,y_h,18.2],[side*33.6,y_h+6.5,18.2],.26,'steel','brdm_side_grab_rail',6)
                for y_fb in (-58,-34,-10,14,38,62):
                    pipe(0,[side*38.5,y_fb,4.1],[side*38.5,y_fb,4.55],.30,'steel','brdm_fender_bolt',6)
                for x_sl in (side*9.0,side*23.0):
                    block(0,[x_sl-1.2,21.8,18.0],[x_sl+1.2,23.1,18.6],'steel','brdm_shutter_latch')
            # Flat narrow fenders do not fill the open wheel spaces.
            lo,hi=sorted((side*32,side*44))
            block(0,[lo,-64,3.2],[hi,73,4.2],'olive_edge','brdm_fender')
            for y in (-23,-4):
                side_plate(0,side,[(y,17.1),(y+7,17.1),(y+7,14.9),(y,14.9)],
                           'brdm_raised_crew_enclosure','optic','brdm_side_periscope')
            x=side*17
            hatch(out,groups[0],x,-6,20,6,master,'brdm_crew_hatch')
        for j in range(15):
            block(0,[-22,-62+j*1.2,20.05],[22,-61.5+j*1.2,20.5],'vent','brdm_rear_engine_louvre')
        lights(0,28,99,5,2)
        pipe(0,[0,-93,-2],[0,-94,-2],9,'vent','brdm_waterjet',24)
        if master:
            # Master-only engine deck hatch clasps, hinges and waterjet shroud bolts.
            for x_ec in (-20,0,20):
                block(0,[x_ec-1.4,-64.2,19.95],[x_ec+1.4,-62.4,20.55],'steel','brdm_engine_hatch_clasp')
                tube(out,groups[0],[x_ec-1.6,-43.4,20.25],[x_ec+1.6,-43.4,20.25],.32,'steel','brdm_engine_hatch_hinge',6)
            for j_wb in range(10):
                aw=j_wb*math.tau/10
                pipe(0,[8.4*math.cos(aw),-93.2,-2+8.4*math.sin(aw)],
                     [8.4*math.cos(aw),-93.95,-2+8.4*math.sin(aw)],.34,'steel','brdm_waterjet_shroud_bolt',6)
            for x_wh in (-4.8,4.8):
                pipe(0,[x_wh-1.3,-93.4,6.6],[x_wh+1.3,-93.4,6.6],.42,'steel','brdm_waterjet_shutter_hinge',6)
        # 9P148 Konkurs: five enclosed transport/launch canisters carried on
        # one elevating centre mount. All remain in the original equipment pose
        # group; the game's three old sheets are anchors, not a weapon count.
        block(1,[-12,-59,20.0],[12,-38,21.3],'hatch','brdm_launcher_roof_base')
        loft(1,[[[-6,-54,21.2],[6,-54,21.2],[6,-44,21.2],[-6,-44,21.2]],
                [[-5,-53,28.6],[5,-53,28.6],[5,-44,28.6],[-5,-44,28.6]]],
             'olive','brdm_launcher_central_pedestal')
        pipe(1,[-19,-49,29.2],[19,-49,29.2],1.1,'steel','brdm_launcher_trunnion',12)
        for side in (-1,1):
            pipe(1,[side*6,-49,28.0],[side*6,-49,30.4],2.0,'olive_edge','brdm_launcher_pivot_cheek',16)
        # 9Sh119M1 optical guidance sight hood, armored elevation conduit and cradle clamps.
        block(1,[7.4,-44.5,21.2],[12.0,-38.5,25.8],'olive','brdm_launcher_sight_hood')
        block(1,[7.2,-38.8,25.4],[12.2,-36.8,26.2],'olive_edge','brdm_launcher_sight_brow')
        block(1,[7.2,-38.6,22.2],[7.6,-37.2,25.6],'olive_edge','brdm_launcher_sight_cheek')
        block(1,[11.8,-38.6,22.2],[12.2,-37.2,25.6],'olive_edge','brdm_launcher_sight_cheek')
        block(1,[8.0,-38.6,22.6],[11.4,-37.9,25.0],'optic','brdm_launcher_sight_optic')
        block(1,[5.2,-45.5,21.5],[7.6,-42.5,24.8],'steel','brdm_launcher_sight_mount')
        pipe(1,[-7.5,-53.5,20.8],[-7.5,-53.5,22.2],1.1,'steel','brdm_launcher_cable_grommet',8)
        pipe(1,[-7.5,-53.5,21.8],[-7.2,-52.2,25.2],.68,'tyre','brdm_launcher_cable_conduit',8)
        pipe(1,[-7.2,-52.2,25.0],[-7.2,-49.5,28.9],.68,'tyre','brdm_launcher_cable_conduit',8)
        pipe(1,[-16.5,-50.9,28.9],[16.5,-50.9,28.9],.52,'tyre','brdm_launcher_cable_conduit',8)
        for yc,zc in ((-53.0,23.2),(-51.6,26.2),(-50.2,28.0)):
            block(1,[-8.1,yc-.6,zc-.5],[-6.2,yc+.6,zc+.5],'steel','brdm_launcher_cable_clamp')
        block(1,[-17.2,-64.7,24.8],[17.2,-63.3,26.0],'olive_edge','brdm_launcher_clamp_bar')
        block(1,[-17.2,-31.7,29.1],[17.2,-30.3,30.3],'olive_edge','brdm_launcher_clamp_bar')
        for side in (-1,1):
            pipe(1,[side*4.2,-45.5,23.8],[side*4.7,-38.0,26.8],.85,'olive_edge','brdm_launcher_elev_cylinder',8)
            pipe(1,[side*4.7,-38.0,26.8],[side*5.0,-31.2,29.6],.48,'steel','brdm_launcher_elev_piston',6)
        for x in (-16,-8,0,8,16):
            n=24 if master else 16
            def axis(y):return [x,y,26.8+(y+77)*.13]
            pipe(1,axis(-77),axis(-12),2.85,'equipment','brdm_launcher_canister',n)
            pipe(1,axis(-78.4),axis(-76.7),3.1,'olive_edge','brdm_launcher_rear_cap',n)
            pipe(1,axis(-12.4),axis(-10.7),3.18,'olive_edge','brdm_launcher_front_rim',n)
            # Shallow closed olive dust covers, not empty black missile mouths.
            pipe(1,axis(-10.65),axis(-10.45),2.72,'hatch','brdm_launcher_end_cap',n)
            for y in (-64,-31):
                pipe(1,axis(y-.65),axis(y+.65),3.04,'steel','brdm_launcher_retaining_band',n)
                zb=25.4 if y==-64 else 29.7
                block(1,[x-1.2,y-.7,zb-.4],[x+1.2,y+.7,zb+1.0],'steel','brdm_launcher_clamp_bracket')
            block(1,[x-1.8,-51,29.0],[x+1.8,-47,30.2],'steel','brdm_launcher_saddle')
            if master:
                for y_fb in (-77.5,-11.5):
                    p0=axis(y_fb)
                    for j_f in range(6):
                        af=j_f*math.tau/6
                        pipe(1,[p0[0]+2.75*math.cos(af),p0[1]-.4,p0[2]+2.75*math.sin(af)],
                             [p0[0]+2.75*math.cos(af),p0[1]+.4,p0[2]+2.75*math.sin(af)],.24,'steel','brdm_launcher_flange_bolt',6)

    else:
        # Generic bonneted 6x6 utility truck. Body, screen, bonnet, tailgate,
        # canvas and each wheel side follow seven distinct source groups.
        for side,g in ((1,5),(-1,6)):
            for i,y in enumerate((-59,-22,55)):
                wheel(g,side,y,-20,14.8,30.5,44.2,f'truck_{side}_axle_{i}')
            lo,hi=sorted((side*15,side*19))
            block(0,[lo,-76,-21],[hi,103,-15],'steel','truck_chassis_rail')
            # Rolled mudguard clears the cab firewall and door completely:
            # upper arch stays strictly ahead of y_world=63.0 until it drops
            # below the cab floor (z <= -7.2), then curves smoothly into the
            # front edge of truck_cab_step (y_world=55.0, z=-14.5..-16.3).
            profile=[(40.0,-14.5),(45.0,-11.5),(48.4,-7.2),(50.2,1.8),(65.5,1.8),(74.5,-2.0),(77.6,-9.8),
                     (75.8,-9.8),(72.8,-3.6),(64.8,0.0),(51.2,0.0),(49.6,-7.8),(46.2,-12.8),(40.0,-16.3)]
            r0=[[side*31.5,y,z] for y,z in profile]
            r1=[[side*44.5,y,z] for y,z in profile]
            from tools.build_pc_modern_assets import cross,sub
            for i in range(len(profile)):
                j=(i+1)%len(profile)
                dy=profile[j][0]-profile[i][0];dz=profile[j][1]-profile[i][1]
                quad=[r0[i],r0[j],r1[j],r1[i]]
                n=cross(sub(quad[1],quad[0]),sub(quad[2],quad[0]))
                if n[1]*(-dz)+n[2]*dy<0:quad.reverse()
                emit(out,groups[0],quad,'olive','truck_front_fender')
            for i in range(6):
                j=i+1;k=13-i;m=12-i
                for ring,outx in ((r0,-side),(r1,side)):
                    quad=[ring[i],ring[j],ring[m],ring[k]]
                    if cross(sub(quad[1],quad[0]),sub(quad[2],quad[0]))[0]*outx<0:quad.reverse()
                    emit(out,groups[0],quad,'olive','truck_front_fender')
            if master:
                # Master-only rolled outer mudguard bead & rear wheel-well splash flap.
                for a,b in zip(r1[:6],r1[1:7]):
                    pipe(0,a,b,.36,'olive_edge','truck_front_fender',6)
            for y in (-59,-22,55):
                pipe(0,[0,y,-20],[side*31,y,-20],2,'steel','truck_axle',12 if master else 6)
            lo,hi=sorted((side*33.5,side*44.7))
            block(0,[lo,46,-17],[hi,72,-14.5],'olive_edge','truck_cab_step')
            for y in (48,68):
                lo,hi=sorted((side*38,side*39.5))
                block(0,[lo,y,-16],[hi,y+1.5,-6.5],'steel','truck_cab_step_bracket')
            for y in (52,63):
                lo,hi=sorted((side*36.5,side*44.4))
                block(0,[lo,y,-14.5],[hi,y+1,-14.1],'steel','truck_cab_step_tread')
            # Front wheel-well rubber splash mudflap suspended beneath cab step front.
            lo_f,hi_f=sorted((side*31.5,side*44.2))
            block(0,[lo_f,70.5,-24.2],[hi_f,71.6,-15.5],'vent','truck_cab_front_mudflap')
        # Mid-chassis equipment fills the exposed frame between cab step and rear duals:
        # chamfered octagonal diesel fuel tank on left (-X), lidded battery/tool locker
        # & twin air-brake pressure reservoirs on right (+X).
        def tank_ring(y):
            return [[-37.5,y,-17.5],[-21.5,y,-17.5],[-19.5,y,-15.5],[-19.5,y,-6.8],
                    [-21.5,y,-4.8],[-37.5,y,-4.8],[-39.5,y,-6.8],[-39.5,y,-15.5]]
        loft(0,[tank_ring(-2.0),tank_ring(23.5)],'olive_edge','truck_chassis_fuel_tank')
        for y_st in (3.5, 18.0):
            block(0,[-40.1,y_st-.8,-17.9],[-19.2,y_st+.8,-4.4],'steel','truck_chassis_tank_strap')
        pipe(0,[-35.8,20.0,-4.8],[-35.8,20.0,-2.4],1.8,'steel','truck_chassis_fuel_cap',6)
        block(0,[19.5,2,-16.5],[38.5,22.5,-5.5],'olive_edge','truck_chassis_stowage_box')
        block(0,[19.1,1.6,-6.2],[39.1,22.9,-4.9],'olive_edge','truck_chassis_stowage_lid')
        pipe(0,[27.0,-5.5,-17.8],[27.0,1.5,-17.8],2.8,'steel','truck_chassis_air_tank',6)
        # Rear steel frame crossmember, corner bumperettes, pintle hitch, boarding stirrup & dual mudflaps.
        block(0,[-38.5,-79.1,-11.5],[38.5,-75.5,-6.2],'steel','truck_rear_crossmember')
        for side in (-1,1):
            lo,hi=sorted((side*31.5,side*42.5))
            block(0,[lo,-79.6,-14.8],[hi,-76.0,-9.8],'steel','truck_rear_bumperette')
            lo_m,hi_m=sorted((side*23.5,side*43.5))
            block(0,[lo_m,-76.4,-21.0],[hi_m,-75.4,-5.5],'vent','truck_rear_mudflap')
            if master:
                block(0,[lo_m,-76.6,-6.8],[hi_m,-75.2,-5.4],'steel','truck_rear_mudflap_bar')
        # Fold-down rear steel boarding step stirrup under starboard rear bumperette.
        block(0,[32.5,-78.8,-21.8],[41.5,-77.2,-20.6],'steel','truck_rear_step_stirrup')
        for x_sr in (32.8, 41.2):
            block(0,[x_sr-.5,-78.5,-21.0],[x_sr+.5,-77.5,-14.5],'steel','truck_rear_step_stirrup')
        block(0,[-4.0,-79.6,-11.2],[4.0,-77.5,-6.8],'steel','truck_rear_pintle')
        pipe(0,[0,-79.4,-9.0],[0,-79.9,-9.0],1.9,'steel','truck_rear_pintle',6)
        if master:
            # Master-only fuel tank ribs, stowage door frame/latches, air-tank bands & chassis cross-braces.
            for y_rb in (8.0, 13.5):
                block(0,[-39.9,y_rb-.4,-15.5],[-39.3,y_rb+.4,-6.8],'olive','truck_chassis_fuel_tank')
            for y_lb in (6.5, 18.0):
                block(0,[38.3,y_lb-.7,-12.5],[39.1,y_lb+.7,-9.5],'steel','truck_chassis_stowage_latch')
            for y_cb in (-40, -10, 20):
                block(0,[-16,y_cb-1.2,-20.2],[16,y_cb+1.2,-15.8],'steel','truck_chassis_crossmember')
            for y_cs in (-72, -48, -24, 0, 24, 38):
                block(0,[-38.5,y_cs-1.0,-3.2],[38.5,y_cs+1.0,.2],'steel','truck_bed_cross_sill')
        block(0,[-39,-78,0],[39,42,5],'olive','truck_bed_floor')
        # Visible structural bed cross-sill rails supporting the cargo flatbed above the frame.
        for y_cs in (-70, 36):
            block(0,[-38.5,y_cs-1.1,-3.0],[38.5,y_cs+1.1,.2],'steel','truck_bed_cross_sill')
        for side in (-1,1):
            x=side*42
            for z in (6,11):
                block(0,[min(x,side*43),-78,z],[max(x,side*43),42,z+3],'olive','truck_bed_sideboard')
            # Stakes start just outside the boards' inner face; a shared inner
            # plane z-fought inside the bed. Working if the board face is unbroken.
            for y in (-76,-46,-16,14,39):
                block(0,[min(side*42.15,side*43.5),y,3],[max(side*42.15,side*43.5),y+1.6,16],'steel','truck_bed_stake')
            if master:
                for y_cleat in (-68, -54, -38, -24, -8, 6, 22, 34):
                    pipe(0,[side*42.8,y_cleat,15.2],[side*43.4,y_cleat,15.2],.32,'steel','truck_tarp_rope_cleat',6)
        # Large load boxes rest on the bed, visible only through the flap gap.
        for x0,x1,y0,y1,z0,z1 in ((-31,1,-70,-31,5,29),(3,32,-68,-29,5,29),(-24,22,-24,15,5,31)):
            block(0,[x0,y0,z0],[x1,y1,z1],'truck_crate_wood','truck_bed_cargo_crate')
            if master:
                for x in (x0+2,x1-3):
                    block(0,[x,y0-.18,z0+1],[x+1,y0-.05,z1-1],'steel','truck_bed_crate_binding')
                for z in (z0+3,z1-4):
                    block(0,[x0+.5,y0-.23,z],[x1-.5,y0-.10,z+.5],'truck_crate_wood','truck_bed_crate_batten')
        # Upright split screen and rounded pressed-steel roof shoulders. The
        # original cab/bonnet break and all seven visibility groups are retained.
        def cab_ring(x,back,front,z,r):
            return [[-x+r,back,z],[x-r,back,z],[x,back+r,z],[x,front-r,z],
                    [x-r,front,z],[-x+r,front,z],[-x,front-r,z],[-x,back+r,z]]
        loft(0,[cab_ring(40,45,80,-7,1.6),cab_ring(40,45,80,17.5,1.6),
                cab_ring(38.5,46,78,36.5,1.8),cab_ring(34,49,76.8,39.5,3.)],
             'olive','truck_cab_shell')
        # Sloped pressed-steel cab brow sun visor over the split windscreen.
        loft(0,[[[-36.5,77.6,36.2],[36.5,77.6,36.2],[36.5,77.6,37.0],[-36.5,77.6,37.0]],
                [[-35.0,80.9,34.9],[35.0,80.9,34.9],[35.0,80.9,35.6],[-35.0,80.9,35.6]]],
             'olive_edge','truck_cab_sun_visor')
        # Three military convoy clearance marker lamps along the cab roof brow.
        for x_cl in (-10.5, 0.0, 10.5):
            block(0,[x_cl-1.5,75.8,38.7],[x_cl+1.5,77.9,39.8],'olive_edge','truck_cab_clearance_lamp')
            if master:
                pipe(0,[x_cl,77.8,39.25],[x_cl,78.25,39.25],.55,'truck_indicator_glass','truck_cab_clearance_lamp',8)
        # Sculpted passenger-side military cab roof observation/escape hatch (z <= 40.0).
        pipe(0,[15.5,61.5,39.0],[15.5,61.5,39.95],8.2,'olive_edge','truck_cab_roof_hatch',10,tip=7.4)
        # Vertical diesel exhaust stack & perforated heat shield tucked in the cab-to-bed gap.
        pipe(0,[34.5,43.8,-12.0],[34.5,43.8,38.5],1.25,'steel','truck_cab_exhaust_stack',6)
        pipe(0,[34.5,43.8,38.2],[36.2,43.0,39.8],1.25,'steel','truck_cab_exhaust_stack',6)
        pipe(0,[34.5,43.8,4.0],[34.5,43.8,24.0],2.25,'olive_edge','truck_cab_exhaust_muffler',6)
        # Driver-side rear-cab whip radio antenna mount & mast (z <= 40.0).
        block(0,[-40.5,45.8,24.5],[-38.5,47.8,27.5],'steel','truck_cab_antenna_base')
        pipe(0,[-39.8,46.8,27.2],[-39.8,46.8,40.0],.32,'steel','truck_cab_antenna',4)
        if master:
            # Master-only cab roof stiffening ribs (clear of passenger hatch), hatch hinge, door beltline crease & rear cab window.
            for x_rr in (-18, 0):
                block(0,[x_rr-.8,52.0,39.4],[x_rr+.8,73.5,39.9],'olive_edge','truck_cab_roof_rib')
            block(0,[13.0,69.0,39.3],[18.0,70.3,40.0],'steel','truck_cab_roof_hatch')
            block(0,[-24.0,44.6,21.0],[24.0,45.2,33.5],'olive_edge','truck_cab_rear_window_frame')
            block(0,[-22.2,44.4,22.4],[22.2,44.9,32.1],'optic','truck_cab_rear_window')
        for side in (-1,1):
            window_yz=[(49,20),(74,20),(73,35.2),(49,35.2)]
            side_plate(0,side,window_yz,'truck_cab_shell','optic','truck_cab_sideglass')
            window=[[_side_skin_x(out,{'truck_cab_shell'},y,z,side)+side*.16,y,z] for y,z in window_yz]
            for a,b in zip(window,window[1:]+window[:1]):pipe(0,a,b,.24,'vent','truck_sideglass_gasket',4,open_end=True)
            # Authentic quarter-vent window divider pillar on both cab doors.
            vp_lo=[_side_skin_x(out,{'truck_cab_shell'},66.2,20.1,side)+side*.20,66.2,20.1]
            vp_hi=[_side_skin_x(out,{'truck_cab_shell'},65.6,35.1,side)+side*.20,65.6,35.1]
            pipe(0,vp_lo,vp_hi,.28,'vent','truck_cab_vent_pillar',4,open_end=True)
            block(0,[min(side*40,side*40.7),52,14],[max(side*40,side*40.7),58,15],'steel','truck_door_handle')
            # Cab entry vertical grab handle behind the door edge above the running board.
            pipe(0,[side*40.6,46.6,9.5],[side*40.6,46.6,22.5],.42,'steel','truck_cab_grab_handle',4)
            for a,b in (([side*40.1,47,-5],[side*40.1,76,-5]),
                        ([side*40.1,76,-5],[side*40.1,76,17]),
                        ([side*40.1,47,-5],[side*40.1,47,17])):
                pipe(0,a,b,.18,'vent','truck_door_shutline',4,open_end=True)
            if master:
                # Pressed horizontal cab-door beltline character swage crease.
                pipe(0,[side*40.08,47.5,16.5],[side*40.08,75.5,16.5],.22,'olive_edge','truck_cab_beltline',6,open_end=True)
            pipe(0,[side*39.0,47.5,36.3],[side*39.0,76.5,36.3],.45,'olive_edge','truck_roof_drip_rail',6 if master else 4,open_end=True)
            # Upgraded tubular West-Coast military side mirrors with 3-point C-frame brackets.
            for a,b in (([side*39.2,74,23.5],[side*44.5,74.4,24.5]),
                        ([side*39.2,74,34.5],[side*44.5,74.4,34.0]),
                        ([side*44.5,74.4,24.5],[side*44.5,74.4,34.0])):
                pipe(0,a,b,.32,'steel','truck_cab_mirror_arm',4,open_end=True)
            block(0,[min(side*43.2,side*44.8),73.7,25.0],[max(side*43.2,side*44.8),75.3,33.6],'olive_edge','truck_cab_mirror')
            if master:
                # Reflective rear mirror pane & rubber rim gasket.
                block(0,[min(side*43.4,side*44.6),73.50,25.6],[max(side*43.4,side*44.6),73.80,33.0],'optic','truck_cab_mirror')
        # Screen g1 lies just ahead of its sloping cab surround.
        for x0,x1 in ((-35,-1.4),(1.4,35)):
            screen=[[x0,78.25,35.5],[x1,78.25,35.5],[x1,80.05,18.5],[x0,80.05,18.5]]
            plate(1,screen,'optic','truck_split_windscreen')
            for a,b in zip(screen,screen[1:]+screen[:1]):pipe(1,a,b,.24,'vent','truck_screen_gasket',4,open_end=True)
            pipe(1,[x0+3,80.07,19.8],[x1-5,79.05,29.5],.26,'steel','truck_wiper',4,open_end=True)
            if master:
                pipe(1,[x0+3,79.75,19.3],[x0+3,80.45,19.3],.62,'steel','truck_screen_wiper_boss',8)
        # Bonnet group2: 5-station sculpted alligator clamshell with subtle
        # longitudinal arch, pressed central power-dome, rolled shoulders and
        # a smooth front nose rollover meeting the radiator header cleanly.
        bonnet_stations=(
            (80,   38.6, 14.55, 15.55, 16.25, 7.5),
            (90,   38.0, 13.85, 14.85, 15.55, 6.6),
            (100,  37.3, 12.85, 13.85, 14.50, 5.7),
            (106.5,36.8, 11.75, 12.65, 13.20, 5.0),
            (108,  36.6, 11.00, 11.75, 12.20, 4.8),
        )
        bonnet=[]
        for y,half,z_sh,z_dome,z_crown,lower in bonnet_stations:
            bonnet.append([[-half,y,lower],[half,y,lower],[half,y,z_sh-1.9],
                           [half-1.3,y,z_sh-.35],[half-4.2,y,z_sh+.12],
                           [22.,y,z_dome],[0.,y,z_crown],[-22.,y,z_dome],
                           [-half+4.2,y,z_sh+.12],[-half+1.3,y,z_sh-.35],[-half,y,z_sh-1.9]])
        loft(2,bonnet,'olive','truck_sloping_bonnet')
        # Flush stamped center seam bead follows the crown arch smoothly.
        spine_pts=[[0.,80.6,16.12],[0.,90.,15.46],[0.,100.,14.41],[0.,106.5,13.10]]
        for a,b in zip(spine_pts,spine_pts[1:]):
            pipe(2,a,b,.30 if master else .24,'olive','truck_bonnet_spine',8 if master else 4)
        loft(0,[[[-38,79,-13],[38,79,-13],[38,79,14],[-38,79,14]],
                [[-36,108,-12.5],[36,108,-12.5],[36,108,11.5],[-36,108,11.5]]],
             'olive','truck_enclosed_engine_bay',cap_end=False)
        # Solid sculpted front wing / headlamp pods flow seamlessly from the
        # tapered radiator apron flush onto the mudguard shelf with zero step.
        for side in (-1,1):
            loft(0,[[[side*x,82.0,z] for x,z in ((36.9,1.5),(44.0,1.5),(44.0,1.86),(37.6,1.92),(36.9,1.92))],
                    [[side*x,96.0,z] for x,z in ((36.3,-2.4),(43.8,-2.4),(43.8,3.6),(37.2,6.4),(36.3,6.4))],
                    [[side*x,107.2,z] for x,z in ((35.6,-11.2),(43.6,-11.2),(43.6,5.4),(36.8,10.6),(35.6,10.6))]],
                 'olive','truck_front_wing')
        # Open ring construction gives the radiator genuine depth. Tapered
        # upper outer wing shoulders flow cleanly into the bonnet shoulders
        # without square sticking-out ears, while enclosing the full-width lamps.
        def rim(x0,x1,z0,z1,r,y):
            return [[x0+r,y,z0],[x1-r,y,z0],[x1,y,z0+r],[x1,y,z1-r],
                    [x1-r,y,z1],[x0+r,y,z1],[x0,y,z1-r],[x0,y,z0+r]]
        def apron_rim(x0,x1,z0,z1,r_bot,top_x,top_z,y):
            return [[x0+r_bot,y,z0],[x1-r_bot,y,z0],[x1,y,z0+r_bot],[x1,y,z1-top_z],
                    [x1-top_x,y,z1],[x0+top_x,y,z1],[x0,y,z1-top_z],[x0,y,z0+r_bot]]
        back=apron_rim(-44,44,-12.5,11.45,2.,7.4,5.6,106.5)
        shoulder=apron_rim(-44,44,-12.5,11.45,2.,7.4,5.6,108.2)
        front=apron_rim(-43.2,43.2,-11.9,10.95,1.7,7.1,5.3,109.)
        opening=rim(-23,23,-10.5,9.5,1.2,109.)
        throat=rim(-22.1,22.1,-9.6,8.6,.8,106.7)
        for a,b,part in ((back,shoulder,'truck_radiator_apron'),
                         (shoulder,front,'truck_radiator_apron'),
                         (front,opening,'truck_radiator_apron'),
                         (opening,throat,'truck_grille_return')):
            for j in range(8):
                k=(j+1)%8
                quad=[a[j],a[k],b[k],b[j]]
                plate(0,quad[::-1],
                      'olive_edge' if part=='truck_grille_return' else 'olive',part)
        plate(0,throat[::-1],'vent','truck_grille_recess')
        for x in range(-20,21,4):
            pipe(0,[x,108.25,-9.2],[x,108.25,8.1],.58,'olive_edge','truck_grille_bar',4 if not master else 8,open_end=True)
        for j in range(8):
            pipe(0,opening[j],opening[(j+1)%8],.22,'olive_edge','truck_grille_surround',4,open_end=True)
        block(0,[-44.5,107,-16.5],[44.5,109.7,-13],'steel','truck_front_bumper')
        # Central steel winch roller fairlead mouth, forged recovery lugs & lower skid guard.
        block(0,[-8.2,108.6,-16.3],[8.2,109.95,-13.1],'steel','truck_front_winch_fairlead')
        block(0,[-6.2,109.45,-15.5],[6.2,109.98,-13.9],'vent','truck_front_winch_fairlead')
        for side in (-1,1):
            block(0,[side*22.0-1.8,109.0,-16.0],[side*22.0+1.8,109.95,-13.4],'steel','truck_front_tow_lug')
        # Classic Cold War left-wing hooded military blackout driving lamp.
        pipe(0,[-39.2,107.6,6.4],[-39.2,109.6,6.4],1.85,'olive_edge','truck_front_blackout_lamp',8,tip=1.65)
        block(0,[-40.6,109.1,6.4],[-37.8,109.9,7.9],'olive_edge','truck_front_blackout_lamp')
        if master:
            # Master-only horizontal radiator core fins & forged bumper tow shackles (0 runtime tris).
            for z_fin in (-7.2,-4.4,-1.6,1.2,4.0,6.4):
                pipe(0,[-21.2,107.35,z_fin],[21.2,107.35,z_fin],.32,'vent','truck_grille_core_fin',6)
            for side in (-1,1):
                x_s=side*22.0
                block(0,[x_s-2.0,109.2,-15.8],[x_s+2.0,109.9,-13.6],'steel','truck_bumper_tow_shackle')
                for dz in (-.7,.7):
                    pipe(0,[x_s-1.2,109.65,-14.7+dz],[x_s+1.2,109.65,-14.7+dz],.28,'steel','truck_bumper_tow_shackle',6)
                # Bumper-top forged lifting shackles (stay strictly within source y <= 110).
                pipe(0,[x_s-1.1,108.4,-13.1],[x_s-1.1,108.4,-11.7],.32,'steel','truck_bumper_tow_shackle',6)
                pipe(0,[x_s+1.1,108.4,-13.1],[x_s+1.1,108.4,-11.7],.32,'steel','truck_bumper_tow_shackle',6)
                pipe(0,[x_s-1.1,108.4,-11.7],[x_s+1.1,108.4,-11.7],.34,'steel','truck_bumper_tow_shackle',6)
                for x_b in (side*14.0, side*36.5):
                    pipe(0,[x_b,109.45,-14.75],[x_b,109.9,-14.75],.45,'steel','truck_bumper_bolt',6)
        for side in (-1,1):
            # Inset lamps and a narrower radiator share the broad outer apron.
            # Working if the front face tightens without narrowing the bonnet.
            x=side*30.5
            pipe(0,[x,108.6,4],[x,109.35,4],4.8,'olive_edge','truck_seated_headlight_bezel',16)
            # Convex inset glass, seated within the metal bezel.
            lens=[]
            for y,r in ((109.36,3.35),(109.6,2.5),(109.67,.5)):
                lens.append([[x+r*math.cos(j*math.tau/12),y,4+r*math.sin(j*math.tau/12)] for j in range(12)])
            solid(out,groups[0],lens,'truck_headlamp_glass','truck_recessed_headlight_lens',cap_start=False)
            # Sculpted 3D military upper headlamp brow visor (clean real geometry,
            # unobstructed sealed-beam glass with zero projection aliasing).
            brow_n=8 if master else 5
            brow_angs=[math.radians(15.+150.*i/brow_n) for i in range(brow_n+1)]
            brow_r0,brow_r1=4.25,4.85
            brow_back=[[x+brow_r1*math.cos(a),108.95,4+brow_r1*math.sin(a)] for a in brow_angs]
            brow_front=[[x+brow_r1*math.cos(a),109.88,4+brow_r1*math.sin(a)] for a in brow_angs]
            brow_in_f=[[x+brow_r0*math.cos(a),109.88,4+brow_r0*math.sin(a)] for a in brow_angs]
            brow_in_b=[[x+brow_r0*math.cos(a),108.95,4+brow_r0*math.sin(a)] for a in brow_angs]
            for i in range(brow_n):
                plate(0,[brow_back[i],brow_front[i],brow_front[i+1],brow_back[i+1]],'olive_edge','truck_headlight_visor')
                plate(0,[brow_in_f[i],brow_in_b[i],brow_in_b[i+1],brow_in_f[i+1]],'olive_edge','truck_headlight_visor')
                plate(0,[brow_front[i],brow_in_f[i],brow_in_f[i+1],brow_front[i+1]],'olive_edge','truck_headlight_visor')
            plate(0,[brow_back[0],brow_in_b[0],brow_in_f[0],brow_front[0]],'olive_edge','truck_headlight_visor')
            plate(0,[brow_back[-1],brow_front[-1],brow_in_f[-1],brow_in_b[-1]],'olive_edge','truck_headlight_visor')
            pipe(0,[x,108.4,-7.7],[x,109.25,-7.7],1.65,'steel','truck_front_signal_housing',8)
            pipe(0,[x,109.26,-7.7],[x,109.43,-7.7],1.15,'truck_indicator_glass','truck_front_indicator',8)
            for y in (86,90,94):
                lower=lambda yy:10.4-3*(yy-80)/28
                # Seat the vent on whichever overlapping panel is outermost.
                upper=lambda yy:12.1-3*(yy-80)/28
                side_plate(2,side,[(y,lower(y)),(y+2.2,lower(y+2.2)),
                                  (y+2.2,upper(y+2.2)),(y,upper(y))],
                           {'truck_sloping_bonnet','truck_enclosed_engine_bay'},'vent','truck_bonnet_side_louvre')
            latch=[[_side_skin_x(out,{'truck_sloping_bonnet','truck_enclosed_engine_bay'},83,z,side)+side*.2,83,z] for z in (9,13)]
            pipe(2,*latch,.45,'steel','truck_bonnet_latch',8 if master else 4)
        if master:
            # Master-only sculpted hood stamping creases, cowl vent grille,
            # piano hinge shutline, 3D pressed side louver bank, front T-handle
            # hold-down clasps & flush stamped nose trim (0 runtime tris).
            def bonnet_z(yy, idx):
                for s0,s1 in zip(bonnet_stations,bonnet_stations[1:]):
                    if s0[0]<=yy<=s1[0]:
                        t=(yy-s0[0])/(s1[0]-s0[0])
                        return s0[idx]+(s1[idx]-s0[idx])*t
                return bonnet_stations[-1][idx]
            # Twin longitudinal power-dome stamping crease ribs.
            for side in (-1,1):
                dome_pts=[[side*22.0,yy,bonnet_z(yy,3)+.04] for yy in (81.4,90.,100.,106.2)]
                for a,b in zip(dome_pts,dome_pts[1:]):
                    pipe(2,a,b,.28,'olive_edge','truck_bonnet_crease_rib',6)
                # Clamshell lower lid shutline groove along both flanks.
                seam_pts=[[_side_skin_x(out,{'truck_sloping_bonnet','truck_enclosed_engine_bay'},yy,bonnet_z(yy,5)+.25,side)+side*.12,yy,bonnet_z(yy,5)+.25] for yy in (80.6,90.,100.,106.5)]
                for a,b in zip(seam_pts,seam_pts[1:]):
                    pipe(2,a,b,.20,'vent','truck_bonnet_side_seam',6)
                # 3D pressed side louver frame around the 3 runtime slots + aligned forward stamped gills.
                for yy in (85.2, 97.2):
                    z_lo=10.0-3*(yy-80)/28; z_hi=12.4-3*(yy-80)/28
                    pts=[[_side_skin_x(out,{'truck_sloping_bonnet','truck_enclosed_engine_bay'},yy,zz,side)+side*.22,yy,zz] for zz in (z_lo,z_hi)]
                    pipe(2,pts[0],pts[1],.22,'olive_edge','truck_bonnet_louver_frame',6)
                for dz_f in (-.18, 2.02):
                    p0=[_side_skin_x(out,{'truck_sloping_bonnet','truck_enclosed_engine_bay'},85.2,10.25+dz_f-3*(85.2-80)/28,side)+side*.22,85.2,10.25+dz_f-3*(85.2-80)/28]
                    p1=[_side_skin_x(out,{'truck_sloping_bonnet','truck_enclosed_engine_bay'},97.2,10.25+dz_f-3*(97.2-80)/28,side)+side*.22,97.2,10.25+dz_f-3*(97.2-80)/28]
                    pipe(2,p0,p1,.20,'olive_edge','truck_bonnet_louver_frame',6)
                for y_gill in (98.4, 99.6, 100.8, 102.0, 103.2):
                    z_lo=10.1-3*(y_gill-80)/28; z_hi=11.9-3*(y_gill-80)/28
                    p_lo=[_side_skin_x(out,{'truck_sloping_bonnet','truck_enclosed_engine_bay'},y_gill,z_lo,side)+side*.24,y_gill,z_lo]
                    p_hi=[_side_skin_x(out,{'truck_sloping_bonnet','truck_enclosed_engine_bay'},y_gill,z_hi,side)+side*.24,y_gill,z_hi]
                    pipe(2,p_lo,p_hi,.20,'olive_edge','truck_bonnet_louver_slat',6)
                    p_sh=[p_lo[0]-side*.04,y_gill+.38,z_lo]; p_sh2=[p_hi[0]-side*.04,y_gill+.38,z_hi]
                    pipe(2,p_sh,p_sh2,.15,'vent','truck_bonnet_louver_slat',4)
                # Forward spring-loaded T-handle hood hold-down clasp seated cleanly above wing pod.
                z_fl=bonnet_z(104.6,5)+2.2
                x_fl=_side_skin_x(out,{'truck_sloping_bonnet','truck_enclosed_engine_bay'},104.6,z_fl+1.1,side)+side*.28
                pipe(2,[x_fl,104.6,z_fl-.2],[x_fl,104.6,z_fl+2.1],.34,'steel','truck_bonnet_front_latch',8)
                pipe(2,[x_fl,104.0,z_fl+2.0],[x_fl,105.2,z_fl+2.0],.26,'steel','truck_bonnet_front_latch',6)
                # Cowl fresh-air intake louver vents right ahead of the split windscreen.
                for y_v in (80.85, 81.45, 82.05, 82.65):
                    z_v=bonnet_z(y_v,3)+.16
                    pipe(2,[side*4.5,y_v,z_v+.22],[side*20.5,y_v,z_v-.06],.18,'vent','truck_bonnet_cowl_vent',4)
                    pipe(2,[side*4.5,y_v+.22,z_v+.28],[side*20.5,y_v+.22,z_v],.14,'olive_edge','truck_bonnet_cowl_vent',4)
                # Twin raised cab-to-hood steel hinge knuckles along the rear cowl seam.
                pipe(2,[side*18.5,80.25,15.62],[side*23.5,80.25,15.48],.44,'steel','truck_bonnet_cowl_hinge',8)
            # Full-width recessed cowl shutline groove & flush stamped front nose trim rib.
            pipe(2,[-35.0,80.18,14.55],[0.,80.18,16.18],.22,'vent','truck_bonnet_cowl_seam',6)
            pipe(2,[0.,80.18,16.18],[35.0,80.18,14.55],.22,'vent','truck_bonnet_cowl_seam',6)
            pipe(2,[-11.0,106.85,12.70],[0.,106.85,12.98],.24,'olive_edge','truck_bonnet_nose_trim',6)
            pipe(2,[0.,106.85,12.98],[11.0,106.85,12.70],.24,'olive_edge','truck_bonnet_nose_trim',6)
        block(3,[-41,-79.1,1],[41,-78.0,15],'olive','truck_tailgate')
        # Tailgate corner retention chains & top latch pins on group 3.
        for side in (-1,1):
            pipe(3,[side*41.2,-78.4,13.6],[side*41.8,-76.4,14.6],.35,'steel','truck_tailgate_chain',4,open_end=True)
        if master:
            for z_rib in (4.5, 8.5, 12.2):
                block(3,[-38,-79.35,z_rib],[38,-79.05,z_rib+.9],'olive_edge','truck_tailgate_stiffener_rib')
            for x_hg in (-32, 0, 32):
                pipe(3,[x_hg-1.2,-79.25,1.4],[x_hg+1.2,-79.25,1.4],.45,'steel','truck_tailgate_hinge',6)
            for side in (-1,1):
                block(3,[min(side*39.5,side*41.4),-79.5,12.8],[max(side*39.5,side*41.4),-78.5,14.8],'steel','truck_tailgate_latch')
            block(3,[-9.5,-79.4,5.0],[9.5,-79.0,10.2],'olive_edge','truck_tailgate_plate')
        for x in (-29,29):
            block(3,[x-3.9,-79.95,-9],[x+3.9,-77.9,-2],'steel','truck_tail_lamp_housing')
            pipe(3,[x-1.6,-79.94,-5.6],[x-1.6,-80,-5.6],1.75,'truck_stop_glass','truck_tail_lamp',8)
            pipe(3,[x+2,-79.94,-5.6],[x+2,-80,-5.6],1.05,'truck_indicator_glass','truck_rear_indicator',8)
            if master:
                for z_g in (-8.4, -2.6):
                    pipe(3,[x-3.6,-79.75,z_g],[x+3.6,-79.75,z_g],.22,'steel','truck_tail_lamp_guard',6)
        # Cargo cover sits just above the cab, following the reference truck.
        # Working if the tarp no longer towers over cab, wheels and cargo bed.
        section=[(-43,16),(-43,36),(-39,42),(-28,45.4),(0,46.5),(28,45.4),(39,42),(43,36),(43,16)]
        # Cloth hangs between the five retained bows. Extra shoulder/side rows
        # give the skirt a shallow belly without shifting seams or tied hems.
        # Working if mid-bay cloth sags while every bow and lower tie stays put.
        fabric=[(-43,16),(-43,23),(-43,30),*section[1:-1],(43,30),(43,23),(43,16)]
        bows=(-76,-48,-20,8,39)
        stations=sorted({-78,41,*bows,*((a+b)/2 for a,b in zip(bows,bows[1:]))})
        rings=[]
        for y in stations:
            hang=max((math.sin(math.pi*(y-a)/(b-a))**2 for a,b in zip(bows,bows[1:]) if a<=y<=b),default=0.)
            ring=[]
            for x,z in fabric:
                belly=.9*hang*max(0.,1-abs(z-26)/10)
                drop=1.0*hang*max(0.,min(1.,(z-16)/20))
                ring.append([x-math.copysign(belly,x) if x else x,y,z-drop])
            rings.append(ring)
        solid(out,groups[4],rings,'canvas_edge','truck_canvas_cover',cap_start=False,cap_end=False)
        # Close the cab-facing end; rear curtains leave only a narrow ajar slit.
        # Working if cargo reads through the gap without an open-ended tent.
        for ring in (rings[-1],):
            centre=[0,ring[0][1],29]
            for a,b in zip(ring,ring[1:]+ring[:1]):
                emit(out,groups[4],[centre,a,b],'canvas_edge','truck_canvas_cover',inside=[0,-18.5,29])
        for side in (-1,1):
            points=[[side*x,-78,z] for x,z in ((43,16),(27,16),(27,39),(41,39),(43,36))]
            emit(out,groups[4],points,'canvas_edge','truck_canvas_entry_surround',inside=[0,-18.5,29])
            pipe(4,[side*27,-78.15,16],[side*27,-78.15,39],.18,'equipment','truck_canvas_entry_hem',4)
        top=[[-41,-78,39],[-39,-78,42],[-28,-78,45.4],[0,-78,46.5],
             [28,-78,45.4],[39,-78,42],[41,-78,39]]
        for a,b in zip(top,top[1:]+top[:1]):
            emit(out,groups[4],[[0,-78,42.5],a,b],'canvas_edge','truck_canvas_entry_surround',inside=[0,-18.5,29])
        for profile in ([[-27,-78.45,16],[-14,-79.0,16.3],[-2.6,-79.25,17],[-1.6,-78.65,38.8],[-14,-78.7,38.9],[-27,-78.45,39]],
                        [[2.6,-77.45,17],[14,-78.8,16.3],[27,-78.45,16],[27,-78.45,39],[14,-78.65,38.9],[1.6,-78.20,38.8]]):
            # Explicit strips keep corresponding front/back diagonals on the
            # folded cloth. A six-corner nonplanar cap crossed its thin back
            # surface in the projection bake and produced a black triangle.
            # Working if the finished rear-facing flap charts contain colour.
            # One intermediate row gives the hanging cloth a soft belly while
            # retaining its narrow entry gap and exact top/bottom attachment.
            # Working if the flap curves without a folded-cardboard silhouette
            # or the old nonplanar-cap projection hole.
            bottom=profile[:3];top=list(reversed(profile[3:]))
            middle=[[(a[k]+b[k])*.5-(.38 if j==1 else .12) if k==1 else (a[k]+b[k])*.5
                     for k in range(3)] for j,(a,b) in enumerate(zip(bottom,top))]
            grid=bottom+middle+top
            back=[[x,y+.4,z] for x,y,z in grid]
            for row in range(2):
                for col in range(2):
                    ids=(row*3+col,row*3+col+1,(row+1)*3+col+1,(row+1)*3+col)
                    emit(out,groups[4],[grid[i] for i in ids],'canvas_edge','truck_canvas_entry_ajar_flap',inside=[0,-70,27])
                    emit(out,groups[4],[back[i] for i in ids],'canvas_edge','truck_canvas_entry_ajar_flap',inside=[0,-85,27])
            outline=(0,1,2,5,8,7,6,3)
            inside=[sum(v[k] for v in grid)/len(grid)+(0.2 if k==1 else 0) for k in range(3)]
            for i,j in zip(outline,outline[1:]+outline[:1]):
                emit(out,groups[4],[grid[i],back[i],back[j],grid[j]],'canvas_edge','truck_canvas_entry_ajar_flap',inside=inside)
            pipe(4,profile[2] if profile[0][0]<0 else profile[0],profile[3] if profile[0][0]<0 else profile[5],.16,'equipment','truck_canvas_entry_fold',6 if master else 4)
        # Seams/ties remain on the canvas group, never leak into the cab mask.
        bow_arch=((-43,36),(-28,45.65),(0,46.75),(28,45.65),(43,36))
        for y in (-76,-48,-20,8,39):
            for (x,z),(xx,zz) in zip(bow_arch[:-1],bow_arch[1:]):
                pipe(4,[x,y,z],[xx,y,zz],.25 if master else .18,'equipment','truck_canvas_bow',6 if master else 4,open_end=True)
            for side in (-1,1):
                pipe(4,[side*43.3,y,17],[side*43.3,y,35],.24,'equipment','truck_canvas_tie',6 if master else 4,open_end=True)
        for side in (-1,1):
            for y in range(-73,40,21):
                pipe(4,[side*43.1,y,17],[side*43.1,y+4,21],.3,'steel','truck_canvas_lacing',4,open_end=True)
        if master:
            # Master-only truck rivets, sideboard plank ribs & cab door hinges (0 runtime tris).
            for side in (-1,1):
                for z_h in (2.0, 12.0):
                    block(0,[min(side*39.8,side*40.5),74.5,z_h],[max(side*39.8,side*40.5),76.0,z_h+1.4],'steel','truck_cab_door_hinge')
                for y_b in range(-70, 38, 12):
                    for z_b in (7.5, 12.5):
                        pipe(0,[side*42.8,y_b,z_b],[side*43.25,y_b,z_b],.26,'steel','truck_sideboard_bolt',6)
                for y_e in range(-73, 40, 21):
                    pipe(4,[side*43.0,y_e,16.8],[side*43.4,y_e,16.8],.32,'steel','truck_canvas_grommet',6)
    # These source hulls are unusually wide/flat. Inset their horizontal
    # proportions, keeping ground/roof planes and original line-only weapons.
    # Wheels and fenders scale about the ground so tyres stay circular and
    # in contact with it. A blanket XYZ stretch would ovalise every wheel.
    if shape in (137,141,143):
        scale=.82 if shape==137 else .80
        ground=-11.8 if shape==137 else -34.8
        for tri in out:
            c=tri['component']
            # Equipment retains its independent original pose, without the
            # horizontal hull narrowing applied to the running gear below.
            if c.startswith('brdm_launcher_'):continue
            running=any(c.startswith(name+'_') for name in wheel_centres)
            fender=c in ('btr_fender','brdm_fender')
            cy=next((y for name,y in wheel_centres.items() if c.startswith(name+'_')),0)
            for v in tri['vertices']:
                v[0]*=scale
                if shape in (141,143):
                    # Longer boat hull, with wheel radii independent of axle spacing.
                    v[1]=cy*.88+(v[1]-cy)*scale if running else v[1]*.88
                elif c!='btr_source_mantlet':v[1]*=scale
                if running or fender:v[2]=ground+(v[2]-ground)*scale
    return out
