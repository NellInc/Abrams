"""Collapsed family-specific wreck art with original primitive/group custody.

All positions fit the game's shared wreck envelope, not intact-vehicle dimensions.
Alias geometry is deliberately independent of shape index inside each family.
"""
import math

FAMILY_KEYS = {
    116: 't62', 118: 't64', 120: 't72', 122: 't80', 124: 'fst',
    126: 'abrams', 128: 'm60', 130: 'm113', 132: 'bradley',
    134: 'bmp1', 136: 'bmp2', 138: 'btr8', 140: 'acrv',
    142: 'brdm4', 144: 'brdm4', 160: 'truck6',
}


def geometry(base, master=False):
    from tools.build_pc_modern_assets import MATERIALS
    from tools.build_pc_tactical_vehicles import source_groups, emit, solid, box, tube
    MATERIALS.setdefault('architecture_char', [49, 47, 40])
    MATERIALS.setdefault('architecture_wood', [91, 80, 61])
    family = FAMILY_KEYS[base['shape_index']]
    sources = source_groups(base)[0]
    out = []

    def face(points, material, name):
        emit(out, sources, points, material, name)

    def block(lo, hi, material, name):
        box(out, sources, lo, hi, material, name)

    def pipe(a, b, radius, material, name, segments=12, tip=None):
        tube(out, sources, a, b, radius, material, name, segments, tip=tip)

    def shell(rings, material, name, cap_end=True):
        solid(out, sources, rings, material, name, cap_end=cap_end)

    def torn(points, name, material='burnt', thickness=.4):
        # Closed thin plates extruded along the Newell polygon normal with outward winding.
        m=len(points)
        nx=ny=nz=0.0
        for j in range(m):
            a=points[j];b=points[(j+1)%m]
            nx+=(a[1]-b[1])*(a[2]+b[2])
            ny+=(a[2]-b[2])*(a[0]+b[0])
            nz+=(a[0]-b[0])*(a[1]+b[1])
        length=math.sqrt(nx*nx+ny*ny+nz*nz)
        n=(nx/length,ny/length,nz/length) if length>1e-12 else (0.0,0.0,1.0)
        lower=[[round(p[0]-n[0]*thickness,4),round(p[1]-n[1]*thickness,4),round(p[2]-n[2]*thickness,4)] for p in points]
        face(points, material, name)
        face(lower[::-1], material, name)
        for j in range(m):
            k=(j+1)%m
            face([lower[j],lower[k],points[k],points[j]], material, name)
        for j in range(0,len(points)-1,2) if master or 'track' not in name else ():
            pipe(points[j],points[j+1],.17,'exposed',name+'_torn_edge',6)

    def roadwheel(side, y, i, wheeled=False):
        r = 10 if wheeled else {'t64':4.9,'t72':6.8,'m113':6.8,'m60':6.6}.get(family,6.3)
        z = -19 if wheeled else -22
        x = 37 if wheeled else 36
        # A collapsed tyre at one station, deformed roadwheel rims elsewhere.
        squash = .43 if i == 1 else (.75 if i == 3 else 1)
        n = 32 if master else 20
        rings=[]
        for xx,rr in ((x-5,r*.77),(x-3.8,r),(x+3,r*.94),(x+4,r*.73)):
            rings.append([[side*(xx+.6*math.sin(j*math.tau/n)),y+rr*math.cos(j*math.tau/n),
                           z+rr*squash*math.sin(j*math.tau/n)] for j in range(n)])
        shell(rings,'scorch' if wheeled else 'burnt','collapsed_tyre' if wheeled else 'damaged_roadwheel')
        # A seated rear rim, raised lip and recessed well share the wheel's
        # existing crushed profile. Round cylinders protruded through the
        # flattened tyres and left their hubs/bolt circle visually disconnected.
        dish_segments=16 if master else 12
        shell([[[side*xx,y+rr*math.cos(j*math.tau/dish_segments),
                  z+rr*squash*math.sin(j*math.tau/dish_segments)] for j in range(dish_segments)]
               for xx,rr in ((x+3.9,r*.54),(x+4.8,r*.54),(x+4.65,r*.28))],
              'rust','exposed_wheel_dish')
        hub_start=len(out)
        pipe([side*(x+4.5),y,z],[side*(x+5),y,z],r*.22,'exposed','axle_hub',12 if master else 8)
        for triangle in out[hub_start:]:
            triangle['vertices']=[[v[0],v[1],round(z+(v[2]-z)*squash,6)] for v in triangle['vertices']]
        if master:
            for j in range(8):
                t=j*math.tau/8
                a=[side*(x+4.6),y+r*.37*math.cos(t),z+r*.37*squash*math.sin(t)]
                pipe(a,[a[0]+side*.25,a[1],a[2]],.27,'exposed','wheel_bolt',6)
            # Shredded rubber tyre-bead strips & frayed steel bead cords on surviving wheels.
            for s in range(3):
                a0=.35+i*1.1+s*2.05;a1=a0+.48
                r_in=r*.72;r_out=r*.95
                p0=[side*(x+3.2),y+r_in*math.cos(a0),max(-29.2,z+r_in*squash*math.sin(a0))]
                p1=[side*(x+3.3),y+r_in*math.cos(a1),max(-29.2,z+r_in*squash*math.sin(a1))]
                p2=[side*(x+4.2),y+r_out*math.cos(a1+.06),max(-29.2,z+r_out*squash*math.sin(a1+.06))]
                p3=[side*(x+3.9),y+r_out*math.cos(a0-.05),max(-29.2,z+r_out*squash*math.sin(a0-.05))]
                torn([p0,p1,p2,p3],'shredded_tyre_bead','scorch',thickness=.22)
                pipe(p1,[side*(x+4.45),y+r*.98*math.cos(a1+.14),max(-29.2,z+r*.98*squash*math.sin(a1+.14))],.14,'exposed','shredded_tyre_wire',6)
        pipe([side*25,y,-21],[side*(x-4),y,z],1.2,'exposed','broken_suspension_arm',10 if master else 8)

    def engine(y=-43, length=21, width=23):
        block([-width/2,y-length/2,-25],[width/2,y+length/2,-19],'scorch','open_engine_sump')
        for side in (-1,1):
            block([side*7-3,y-length*.39,-19],[side*7+3,y+length*.39,-15.6],'rust','exposed_engine_bank')
            for j in range(5):
                yy=y-length*.3+j*length*.15
                pipe([side*7,yy,-15.5],[side*7,yy,-14.8],1.5,'rust','engine_cylinder_cap',10 if master else 6)
        pipe([-12,y+3,-17],[11,y+3,-17],1.3,'rust','engine_manifold',12)
        for j in range(3):
            pipe([-9+j*8,y+length*.5,-18],[-8+j*8,y+length*.8,-15-j],.7,'exposed','severed_engine_pipe',8)
        if master:
            # Master-only exposed engine detail: ribbed valve covers, header pipes,
            # radiator cooling fins, charred coolant hoses, shattered air-cleaner drum & cross-frame (0 runtime tris).
            for side in (-1,1):
                for j in range(6):
                    yy = y - length*.34 + j*length*.136
                    block([side*7-2.6,yy-.35,-15.65],[side*7+2.6,yy+.35,-15.15],'scorch','engine_valve_rib')
                pipe([side*10.4,y-length*.35,-16.8],[side*10.4,y+length*.38,-16.8],.55,'exposed','engine_exhaust_header',8)
                pipe([side*4.0,y-length*.18,-15.2],[side*9.5,y-length*.04,-16.4],.45,'scorch','engine_charred_coolant_hose',6)
            pipe([-8.5,y-length*.28,-16.2],[-3.5,y-length*.28,-16.2],2.4,'scorch','engine_shattered_air_cleaner',10)
            for j in range(7):
                xx = -width*.42 + j*width*.14
                block([xx-.22,y-length*.48,-20.5],[xx+.22,y-length*.36,-16.0],'exposed','engine_radiator_fin')
            block([-width*.46,y-length*.25,-19.2],[width*.46,y-length*.18,-18.6],'steel','engine_bay_crossbrace')

    def hull(width=30, rear=-58, front=54, roof=-11, carrier=False):
        lower=[[-width+5,rear+5,-27],[width-5,rear+5,-27],[width-4,front-7,-27],[-width+4,front-7,-27]]
        upper=[[-width,rear,roof-2],[width,rear+2,roof-1],[width,front,roof-3],[-width,front-2,roof]]
        shell([lower,upper],'burnt','crushed_open_chassis',False)
        # Substantial surviving front armour, with a buckled deck edge.
        torn([[-width+1,front-2,roof+.2],[width-1,front,roof-2.8],
              [width-4,14,roof-1],[12,9,roof+1],[2,16,roof-1],[-width+3,11,roof+1.4]],'buckled_front_deck')
        block([-width+5,rear+6,-26],[width-5,8,-24.5],'scorch','open_bay_floor')
        for side in (-1,1):
            torn([[side*(width-.3),rear+2,roof-1],[side*(width+3),rear+18,roof+5],
                  [side*(width-1),rear+27,roof+2],[side*(width+2),rear+34,roof+6],
                  [side*(width-1),4,roof]],'torn_sidewall','rust')
        if carrier:
            # Crushed troop compartment sides stand above the low floor.
            for side in (-1,1):
                torn([[side*(width-2),-26,roof],[side*(width-5),-24,-4],
                      [side*(width-4),-2,-6],[side*(width-1),5,roof]],'carrier_ripped_roof_side')
            for y in (-18,-5):
                block([-18,y,-24],[18,y+2,-19],'rust','interior_bulkhead_stump')
        if master:
            # Master-only blown-open hull hatch hinges (front deck + rear engine fold).
            for x in (-16.0,-7.5,7.5,16.0):
                block([x-1.3,9.6,roof-.9],[x+1.3,12.6,roof-.2],'rust','blown_hatch_hinge_leaf')
                pipe([x-1.6,12.5,roof-.1],[x+1.6,12.5,roof+.3],.55,'exposed','blown_hatch_hinge_pin',8)
                pipe([x,9.9,roof-.1],[x+(1.8 if x>0 else -1.8),14.4,roof+1.5],.32,'exposed','blown_hatch_hinge_leaf',6)
            for x in (-15.0,0.0,14.0):
                block([x-1.4,-55.8,-14.2],[x+1.4,-52.8,-13.2],'rust','blown_hatch_hinge_leaf')
                pipe([x-1.8,-54.3,-13.1],[x+1.8,-54.3,-12.8],.5,'exposed','blown_hatch_hinge_pin',8)
            # Master-only APFSDS/HEAT penetration crater & spall petals on buckled front glacis deck (0 runtime tris).
            # Seated within 0.30u of front deck surface so Blender's 0.384u bake cage captures albedo/normal cleanly.
            pipe([-11.5,31.0,roof-.12],[-11.5,31.0,roof+.18],2.6,'scorch','glacis_penetration_crater',12)
            for kp in range(8):
                ap=kp*math.tau/8
                pipe([-11.5+2.3*math.cos(ap),31.0+2.3*math.sin(ap),roof-.02],
                     [-11.5+3.6*math.cos(ap),31.0+3.6*math.sin(ap),roof+.26],.34,'exposed','glacis_spall_petal',6)
            # Master-only fractured torsion-bar ribs & wall anchor housings across exposed belly floor.
            span_x=width-5.5
            for idx,y_bar in enumerate((-44.0,-34.0,-24.0,-14.0,-4.0,4.0)):
                block([-span_x,y_bar-1.1,-24.5],[-span_x+3.0,y_bar+1.1,-23.3],'rust','torsion_bar_anchor_housing')
                block([span_x-3.0,y_bar-1.1,-24.5],[span_x,y_bar+1.1,-23.3],'rust','torsion_bar_anchor_housing')
                x_gap=-3.0+((idx*5)%9-4)*1.4
                pipe([-span_x+2.4,y_bar,-23.9],[x_gap-1.6,y_bar+.6,-23.4],.58,'exposed','fractured_torsion_bar',8)
                pipe([x_gap+1.8,y_bar-.8,-22.9],[span_x-2.4,y_bar,-23.9],.58,'exposed','fractured_torsion_bar',8)

    def sheared_ring(cx, cy, z_base, radius, teeth=20):
        # Jagged sheared turret-ring tooth notches with missing blast-gap teeth & broken race flange.
        for j in range(teeth):
            if j%7==2 or j in (4,5):
                continue
            a=j*math.tau/teeth
            ca,sa=math.cos(a),math.sin(a)
            px,py=cx+radius*ca,cy+radius*sa
            h=.75+.55*((j*5)%3)
            cant=.55 if j%2==0 else -.35
            pipe([px,py,z_base],[px+cant*ca,py+cant*sa,z_base+h],.46,'exposed','sheared_turret_ring_notch',6,tip=.20)
            a_mid=a+math.tau/(teeth*2)
            rx,ry=cx+(radius+.75)*math.cos(a_mid),cy+(radius+.75)*math.sin(a_mid)
            block([rx-.55,ry-.55,z_base-.35],[rx+.55,ry+.55,z_base+.35],'rust','sheared_turret_ring_race')

    wheel_counts={'t62':5,'t64':6,'t72':6,'t80':6,'fst':7,'abrams':7,
                  'm60':6,'m113':5,'bradley':6,'bmp1':6,'bmp2':6,'acrv':7}
    tracked=family in wheel_counts
    if tracked:
        count=wheel_counts[family]
        for side in (-1,1):
            for i in range(count):
                y=-47+i*91/(count-1)
                roadwheel(side,y,i)
            # Track shoes are individually closed, interrupted by a blast gap.
            # One upper run is folded inward rather than a pristine belt.
            for i in range(24):
                y=-57+i*4.7
                if side==1 and 10<=i<=14:
                    continue
                z=-28.5
                skew=1.3*math.sin(i*.8)
                block([side*36-4,y,z],[side*36+4,y+3.4,z+1.2],'scorch','broken_lower_track_shoe')
                if i%2==0 and not (side==-1 and 9<=i<=17):
                    x=side*(35-(5 if side==-1 and i>17 else 0))
                    zz=-13.5+1.3*math.sin(i*.8)
                    torn([[x-4,y,zz],[x+4,y+.3,zz-.4],[x+3.6,y+3.2,zz+.4],[x-4,y+3.2,zz+skew*.25]],'buckled_upper_track_shoe','rust',.7)
            for j in range(6):
                y=-17+j*3.8
                torn([[side*35-3,y,-28],[side*35+4,y,-28],[side*35+5,y+3,-27],[side*35-2,y+3,-26]],'shed_track_link','rust',.5)
        carrier=family in ('m113','bradley','bmp1','bmp2','acrv')
        hull(29 if carrier else 31,roof=-12,carrier=carrier)
        engine()
        # Torn engine cover folded off the open rear bay.
        torn([[-25,-61,-14],[-18,-66,-6],[-1,-56,-8],[8,-62,-12],[19,-50,-13],[4,-46,-16]],'peeled_engine_cover')
        for i in range(8):
            pipe([-17+i*3,-61,-9],[-12+i*3,-53,-10],.32,'exposed','engine_grille_remnant',6)
        if not carrier and family!='fst':
            # Low displaced turret is hollow through a ragged roof opening.
            # An asymmetric outline distinguishes it from a scaled intact cone.
            n=24 if master else 20
            rings=[]
            if family=='abrams':
                # The intact model's angular cheeks and rear bustle remain
                # recognizable after crushing; never substitute a cast dome.
                outline=[[-21,-20],[17,-20],[29,-8],[26,13],[16,29],[-8,31],[-23,17],[-26,-5]]
                for scale,z in ((1.,-14),(.96,-9),(.69,-3.2)):
                    rings.append([[x*scale+4,y*scale+6,z+.7*math.sin(j*1.9)] for j,(x,y) in enumerate(outline)])
                shell(rings,'burnt','abrams_collapsed_angular_turret',False)
            else:
                rx,ry,top={'t62':(22,19,-3.5),'t64':(19,17,-4.5),
                           't72':(23,18,-3.2),'t80':(21,19,-4.),'m60':(23,24,-2.8)}[family]
                for scale,z in ((1.,-13),(1.045,-9),(.70,top)):
                    rings.append([[8+rx*scale*math.cos(j*math.tau/n),8+ry*scale*math.sin(j*math.tau/n),
                                   z+(1.1*math.sin(j*math.tau/n*4) if z==top else .5*math.sin(j*math.tau/n*3))] for j in range(n)])
                shell(rings,'burnt',family+'_displaced_cast_turret',False)
            block([-3,-2,-14],[16,17,-12],'scorch','turret_open_interior')
            if master:
                # Exposed turret ring race, scorched turret-basket ammo rack ribs & shattered interior framing in master bake.
                for j in range(16):
                    a = j * math.tau / 16
                    pipe([6.5+10.5*math.cos(a), 7.5+10.5*math.sin(a), -12.2],
                         [6.5+10.5*math.cos(a), 7.5+10.5*math.sin(a), -11.4], .48, 'exposed', 'turret_ring_gear_tooth', 6)
                for y_rib in (-20, -10, 0):
                    block([-18, y_rib-.4, -24.5], [18, y_rib+.4, -23.6], 'rust', 'wreck_floor_frame_rib')
                # Scorched turret-well floor rack & fractured optical/breech debris breaking up the dark interior pit.
                for j_a in range(3):
                    block([-2.0+j_a*5.2, -1.2, -12.1], [1.4+j_a*5.2, 6.4, -11.2], 'rust', 'turret_well_ammo_rack')
                pipe([-1.5, 9.0, -11.6], [14.5, 9.0, -11.6], .42, 'exposed', 'turret_well_cross_brace', 6)
                sheared_ring(6.5, 7.5, -12.3, 10.6, 20)
            # Bent gun lies close to the wreck floor, not raised in fighting pose.
            pipe([8,24,-8],[12,49,-13],2.4,'burnt','bent_gun_root',16,tip=1.5)
            pipe([12,49,-13],[25,74,-19],1.5,'rust','bent_gun_barrel',16,tip=1.2)
            pipe([25,73,-19],[25.5,75,-19.4],1.3,'scorch','broken_muzzle',12)
            torn([[-8,0,-3],[-1,-8,-1],[11,-5,-2],[4,4,-6]],'turret_roof_flap','rust')
            if family=='abrams':
                torn([[-15,-18,-9],[24,-18,-8],[25,-6,-4],[-12,-7,-5]],'collapsed_bustle')
                for x in (-12,0,12,24):
                    pipe([x,-19,-13],[x,-19,-7],.55,'exposed','bustle_rack_stump',8)
                # Scorched 120mm gun breech block, recoil cylinders, turret basket collar & spent stub bases inside open turret.
                block([1.0,6.5,-11.8],[11.5,21.0,-7.4],'rust','abrams_charred_breech')
                for dx_r in (-3.2, 3.2):
                    pipe([6.2+dx_r,9.0,-7.6],[6.2+dx_r,21.5,-7.6],.95,'exposed','abrams_recoil_cylinder',8)
                for j_s in range(4):
                    sx = -1.0 + j_s * 3.4; sy = 0.5 + (j_s % 2) * 2.6
                    pipe([sx,sy,-12.0],[sx+1.8,sy+1.4,-11.2],.75,'exposed','abrams_spent_stub_casing',6)
                for side_s in (-1,1):
                    block([6.5+side_s*8.5-2.0,1.0,-12.0],[6.5+side_s*8.5+2.0,6.0,-9.2],'scorch','abrams_charred_seat')
                # Shattered bustle blow-off framing ribs & crumpled turbine exhaust slats.
                for x_b in (-6.0, 6.0, 16.0):
                    pipe([x_b,-18.0,-8.2],[x_b,-7.0,-4.8],.48,'exposed','abrams_blowoff_rib',6)
                for x_ex in (-18,-10,-2,6,14):
                    block([x_ex,-59.5,-19.0],[x_ex+3.5,-57.2,-13.0],'rust','abrams_exhaust_slat')
            elif family=='m60':
                pipe([-5,-3,-6],[-5,-3,-2.4],6.5,'burnt','m60_crushed_cupola',20,tip=5)
                for x in (-15,-5,5,15):
                    pipe([x,-17,-11],[x,-20,-6],.45,'rust','m60_broken_basket_stay',8)
                # Scorched 105mm M68 breech, rangefinder ear remnant, shattered Xenon searchlight box & rear louver slats!
                block([3.0,7.5,-11.8],[12.5,21.5,-7.2],'rust','m60_charred_breech')
                pipe([7.8,10.0,-7.0],[7.8,22.0,-7.4],1.05,'exposed','m60_recoil_cylinder',8)
                block([23.0,9.5,-8.8],[28.2,17.0,-5.0],'burnt','m60_torn_rangefinder_ear')
                block([3.5,20.5,-6.2],[12.5,25.5,-3.2],'scorch','m60_shattered_xenon_box')
                torn([[-11,-6,-2.4],[-2,-7,-1.2],[0,1,-2.2],[-9,2,-3.4]],'m60_blown_cupola_lid','burnt',.55)
            else:
                # Family-specific roof remnants follow the existing intact
                # layouts without introducing any new observed weapon state.
                xx={'t62':-5,'t64':-3,'t72':-7,'t80':-2}[family]
                pipe([xx,8,-6],[xx,8,-2.5],5,'burnt',family+'_crushed_hatch_coaming',16,tip=4.2)
                if family=='t62':
                    # Scorched 115mm gun breech, recoil guard, blown-open hatch lid, twisted turret grab rail & ruptured rear fuel drum + unditching log!
                    block([3.5,8.0,-11.8],[12.5,21.5,-7.2],'rust','t62_charred_breech')
                    pipe([8.0,11.0,-7.0],[8.0,22.5,-7.4],1.15,'exposed','t62_recoil_recuperator',8)
                    torn([[-11,4,-2.5],[-3,2,-1.2],[-1,10,-2.0],[-9,12,-3.8]],'t62_blown_hatch_lid','burnt',.55)
                    pipe([26,0,-9.0],[30,11,-7.2],.50,'exposed','t62_twisted_grab_rail',6)
                    pipe([26,0,-9.0],[23,1,-9.5],.46,'exposed','t62_twisted_grab_rail',6)
                    # Dented rear external 200L fuel drum & charred timber unditching log across rear hull.
                    pipe([-22,-61.5,-17.5],[-4,-61.0,-16.8],4.6,'rust','t62_crushed_fuel_drum',12,tip=3.4)
                    pipe([-22,-62.5,-24.2],[20,-62.0,-23.5],2.2,'architecture_char','t62_charred_unditching_log',10)
                    if master:
                        for xl in (-12.0, 10.0):
                            pipe([xl-.5,-62.3,-23.9],[xl+.5,-62.3,-23.9],2.42,'rust','t62_log_retaining_strap',8)
                else:
                    # T-64 / T-72 / T-80: scorched 125mm breech, exposed circular carousel autoloader ribs,
                    # blown hatch lid, twisted rear snorkel remnant & crushed rear drum/bin!
                    block([3.5,8.0,-11.8],[12.5,21.0,-7.4],'rust',family+'_charred_breech')
                    for j_c in range(4):
                        ac = j_c * math.pi / 2 + 0.35
                        pipe([6.5+3.0*math.cos(ac),7.5+3.0*math.sin(ac),-11.8],
                             [6.5+9.0*math.cos(ac),7.5+9.0*math.sin(ac),-11.0],.65,'exposed',family+'_carousel_cassette',6)
                    torn([[xx-5,4,-2.6],[xx+3,2,-1.4],[xx+5,10,-2.2],[xx-3,12,-3.6]],family+'_blown_hatch_lid','burnt',.55)
                    pipe([-8,-11,-8.5],[14,-13,-7.8],1.35,'rust',family+'_bent_snorkel_tube',8)
                    if family=='t64':
                        block([-14,-16,-11.0],[12,-10,-7.5],'rust','t64_crushed_rear_bin')
                    else:
                        pipe([-20,-61.5,-17.5],[-2,-61.0,-16.6],4.4,'rust',family+'_crushed_fuel_drum',10,tip=3.2)
                        pipe([-20,-62.5,-24.2],[18,-62.0,-23.6],2.1,'architecture_char',family+'_charred_unditching_log',8)
                        if master:
                            for xl in (-11.0, 9.0):
                                pipe([xl-.5,-62.3,-23.9],[xl+.5,-62.3,-23.9],2.32,'rust',family+'_log_retaining_strap',8)
                if family=='t80':
                    for x in (-18,-11,-4,3,10,17):
                        torn([[x,-61,-13],[x+4,-60,-13],[x+4,-53,-10],[x,-54,-11]],'t80_turbine_exhaust_remnant')
        elif family=='fst':
            # Molot's broad low turret and protected central gun shroud retain
            # their identity after collapse, without the former upright pods.
            for side in (-1,1):
                x=side*15
                torn([[x-11,-25,-13],[x+9,-20,-11],[x+8,17,-5.5],[x-10,23,-8]],'molot_collapsed_turret_cheek')
                for j in range(4):
                    y=-43+j*22
                    torn([[side*36,y,-12],[side*37,y+18,-13],[side*38,y+17,-20],[side*35,y,-22]],'molot_buckled_side_skirt')
            block([-7,-21,-10],[6,17,-5],'burnt','molot_split_gun_shroud')
            # Exposed autoloader breech cradle, shattered rear bustle cassette, broken periscope stump & recoil rails!
            block([-5.0,-16.0,-5.4],[4.5,6.0,-2.4],'rust','molot_exposed_autoloader_breech')
            for dx_r in (-3.2, 2.8):
                pipe([dx_r,-14.0,-2.6],[dx_r,12.0,-3.2],.72,'exposed','molot_recoil_rail',6)
            block([-10.5,-30.5,-11.8],[9.5,-21.5,-7.2],'scorch','molot_shattered_bustle_cassette')
            pipe([-11.5,8.0,-8.5],[-11.5,9.5,-3.6],1.8,'rust','molot_broken_periscope_stump',8)
            pipe([1,13,-7],[2.4,21,-8.6],3.0,'burnt','molot_collapsed_armoured_gun_root',16,tip=2.3)
            pipe([1,12,-7],[8,51,-15],2.3,'burnt','fst_bent_weapon_remnant',16,tip=1.8)
            pipe([8,51,-15],[12,69,-20],1.8,'rust','molot_broken_muzzle',12,tip=1.5)
            if master:
                sheared_ring(0.0,-2.0,-12.4,9.8,18)
        else:
            torn([[-24,14,-12],[-23,25,-5],[-7,24,-7],[1,18,-11],[-10,11,-13]],'carrier_crushed_cab_roof')
            torn([[-24,-28,-13],[-11,-22,-4],[4,-28,-10],[16,-21,-14]],'carrier_torn_rear_roof')
            if family=='m113':
                torn([[-23,-24,-12],[-20,-21,-4],[-19,8,-6],[-24,11,-12]],'m113_torn_high_side_return')
                torn([[-16,-40,-13],[14,-38,-12],[12,-15,-6],[-17,-18,-8]],'m113_folded_cargo_hatch')
                for x in (-14,10):
                    pipe([x,-55,-23],[x,-55,-9],.65,'exposed','m113_ramp_hinge_remnant',8)
                # Dropped rear troop ramp, charred troop benches, driver levers & ruptured rear sponson fuel cells!
                torn([[-19,-58,-25],[19,-58,-25],[17,-66,-27.4],[-18,-65,-27.1]],'m113_dropped_rear_ramp','burnt',.65)
                for side_b in (-1,1):
                    block([side_b*18-2.4,-24.0,-23.2],[side_b*18+2.4,0.0,-19.4],'rust','m113_charred_troop_bench')
                    block([side_b*19-4.5,-60.5,-22.0],[side_b*19+4.5,-55.0,-13.8],'rust','m113_ruptured_fuel_cell')
                for dx_l in (-13.5,-10.5):
                    pipe([dx_l,22,-23.5],[dx_l,26,-16.5],.55,'exposed','m113_steering_lever',6)
                if master:
                    sheared_ring(0.0,12.0,-12.5,5.4,14)
            elif family=='bradley':
                rings=[[[x,y,z] for x,y in ((-9,3),(10,2),(20,13),(15,27),(-5,28),(-13,16))] for z in (-13,-6)]
                rings[1]=[[x*.80,y*.86+2,z] for x,y,z in rings[1]]
                shell(rings,'burnt','bradley_crushed_angular_turret',False)
                pipe([8,27,-8],[13,54,-18],1.05,'rust','bradley_bent_autocannon',12)
                for z in (-10,-6.8):
                    pipe([-11,7,z],[-11,24,z-1.6],1.5,'scorch','bradley_split_launcher_case',12)
                # Charred 25mm Bushmaster breech, broken cupola coaming, scorched troop benches & torn rear ramp!
                block([-1.5,11.0,-12.5],[9.5,24.5,-8.5],'rust','bradley_charred_breech')
                pipe([2.0,9.5,-8.0],[2.0,9.5,-5.2],4.4,'burnt','bradley_crushed_cupola',12,tip=3.6)
                for side_b in (-1,1):
                    block([side_b*18-2.5,-24.0,-23.0],[side_b*18+2.5,-4.0,-19.2],'rust','bradley_charred_bench')
                torn([[-20,-58,-25],[20,-58,-25],[18,-66,-27.5],[-19,-65,-27.2]],'bradley_dropped_rear_ramp','burnt',.65)
                if master:
                    sheared_ring(3.0,15.0,-13.0,8.2,16)
            elif family in ('bmp1','bmp2'):
                radius=11 if family=='bmp1' else 13
                pipe([6,14,-13],[6,14,-5.8],radius,'burnt',family+'_collapsed_low_turret',24,tip=radius*.62)
                pipe([7,24,-8],[13,45 if family=='bmp1' else 58,-18],1.7 if family=='bmp1' else .85,'rust',family+'_bent_gun',12)
                if family=='bmp1':pipe([2,6,-4.5],[6,26,-6],.65,'exposed','bmp1_broken_launch_rail',8)
                else:
                    pipe([1,12,-4.8],[2,24,-6.4],1.2,'burnt','bmp2_torn_launcher_mount',12)
                    for side_sm in (-1,1):
                        pipe([6+side_sm*10.5,14,-8.8],[6+side_sm*13.8,17,-7.0],.75,'exposed','bmp2_broken_smoke_tube',6)
                # Charred central troop spine bench, blown-open twin rear fuel-tank troop doors & turret hatch lid!
                block([-4.5,-24.0,-23.5],[4.5,-2.0,-18.8],'rust',family+'_charred_spine_bench')
                torn([[-18,-58,-24.5],[-2,-58,-24.5],[-4,-65,-25.0],[-22,-63,-24.8]],family+'_blown_left_door','burnt',.65)
                torn([[2,-58,-24.5],[18,-58,-24.5],[22,-64,-25.2],[6,-66,-25.0]],family+'_blown_right_door','rust',.65)
                torn([[1,9,-5.6],[9,8,-4.2],[10,16,-5.8],[2,17,-6.6]],family+'_blown_turret_hatch','rust',.55)
                if master:
                    sheared_ring(6.0,14.0,-13.0,8.8,16)
            if family=='acrv':
                torn([[15,-19,-11],[27,-14,-3],[23,2,-6],[15,-1,-13]],'command_compartment_fold')
                # Scorched artillery command table, operator benches, crushed roof generator pack, mast tube & rear door!
                block([-9.0,-16.0,-23.5],[9.0,-4.0,-18.2],'rust','acrv_charred_map_table')
                for side_b in (-1,1):
                    block([side_b*18-2.4,-22.0,-23.2],[side_b*18+2.4,-2.0,-19.4],'scorch','acrv_charred_operator_bench')
                block([10.0,-32.0,-13.0],[22.0,-18.0,-7.8],'rust','acrv_crushed_generator_pack')
                pipe([-24,-34,-13.5],[-22,6,-11.8],1.35,'exposed','acrv_bent_mast_tube',8)
                torn([[-14,-58,-24.5],[12,-58,-24.5],[14,-65,-26.5],[-12,-65,-26.2]],'acrv_blown_rear_door','burnt',.65)
                if master:
                    sheared_ring(0.0,12.0,-12.5,5.4,14)
    elif family in ('btr8','brdm4'):
        ys=(-49,-27,22,46) if family=='btr8' else (-41,43)
        for side in (-1,1):
            for i,y in enumerate(ys):roadwheel(side,y,i,True)
        hull(29,rear=-60,front=60,roof=-13)
        engine(-43,20,22)
        torn([[-25,7,-12],[-22,25,-5],[-4,22,-8],[2,13,-10],[19,17,-14]],'scout_crushed_crew_roof')
        for side in (-1,1):
            torn([[side*29,-50,-11],[side*36,-40,-6],[side*34,-19,-12],[side*29,-16,-15]],'bent_wheel_fender','rust')
            torn([[side*28,18,-12],[side*36,26,-10],[side*31,53,-15],[side*27,48,-17]],'ripped_front_fender')
        if family=='btr8':
            pipe([4,17,-13],[7,20,-6],10,'burnt','btr_caved_turret',20,tip=7)
            pipe([6,27,-7],[12,48,-12],.9,'rust','btr_bent_gun_remnant',10)
            # Bent coaxial PKT barrel, blown-open turret hatch lid, troop bench frames, steering column,
            # folded trim vane & rear twin burnt exhaust mufflers + waterjet shroud!
            pipe([9.0,26.0,-7.8],[14.0,42.0,-11.5],.52,'exposed','btr_bent_coax_barrel',8)
            torn([[0,11,-5.5],[9,12,-4.2],[10,20,-6.5],[1,19,-7.2]],'btr_blown_turret_lid','rust',.55)
            for side_b in (-1,1):
                block([side_b*18-2.2,-22.0,-23.8],[side_b*18+2.2,2.0,-19.8],'rust','btr_charred_troop_bench')
                pipe([side_b*22,-48,-13.5],[side_b*22,-59,-16.5],1.4,'rust','btr_burnt_exhaust_muffler',8)
            pipe([-12,26,-23.5],[-12,35,-16.5],.75,'exposed','btr_steering_column',8)
            pipe([-12,25,-16.2],[-12,27,-16.2],3.2,'rust','btr_steering_wheel',10)
            torn([[-19,52,-14.0],[19,52,-14.8],[17,59,-16.5],[-18,59,-15.8]],'btr_bent_trim_vane','rust',.55)
            pipe([0,-59.5,-19.5],[0,-62.0,-19.5],6.2,'scorch','btr_crushed_waterjet',12)
            if master:
                sheared_ring(5.0,18.0,-13.0,7.8,16)
        else:
            # Crushed 5-tube 9P148 launcher pedestal, splayed launch canisters, optical sight remnant,
            # open crew fighting compartment (steering column, seat frames, buckled shutter) & rear waterjet!
            block([-7,-29,-14],[7,-17,-8.8],'burnt','brdm_crushed_launcher_pedestal')
            for idx_c, (x, tilt_x, z_tip) in enumerate(((-15,-2,-8.2),(-7.5,2,-6.8),(0,4,-6.2),(7.5,6,-7.4),(15,3,-9.0))):
                pipe([x,-44,-13.0],[x+tilt_x,-6,z_tip],2.15,'burnt','brdm_crushed_launch_canister',10,tip=1.85)
                pipe([x+tilt_x,-6,z_tip],[x+tilt_x+.3,-4.5,z_tip+.25],2.10,'rust','brdm_split_canister_lip',10)
            block([-16,-32,-12.5],[16,-30,-10.8],'exposed','brdm_launcher_clamp_bar')
            block([6,-22,-11.5],[12,-15,-7.5],'rust','brdm_shattered_sight_housing')
            # Open crew bay: charred driver steering column/wheel, twin seat frames & blown windscreen shutter.
            pipe([-11,16,-23.8],[-11,26,-16.2],.78,'exposed','brdm_steering_column',8)
            pipe([-11,15,-16.0],[-11,17,-16.0],3.4,'rust','brdm_steering_wheel',10)
            for side_s in (-1,1):
                block([side_s*12-3.2,-6.0,-24.0],[side_s*12+3.2,2.0,-19.8],'scorch','brdm_charred_seat')
                pipe([side_s*21,-47,-14.0],[side_s*21,-59,-16.2],1.4,'rust','brdm_burnt_muffler',8)
            torn([[-22,22,-11.5],[-2,22,-11.8],[-3,32,-8.5],[-21,31,-8.0]],'brdm_blown_shutter_flap','rust',.55)
            pipe([0,-59.5,-19.5],[0,-62.2,-19.5],6.5,'scorch','brdm_crushed_waterjet',12)
            if master:
                sheared_ring(0.0,-23.0,-13.8,5.2,14)
    else:
        for side in (-1,1):
            for i,y in enumerate((-47,-20,46)):roadwheel(side,y,i,True)
            block([side*15-2,-61,-26],[side*15+2,62,-22],'burnt','truck_twisted_chassis_rail')
        block([-28,-59,-24],[28,18,-20],'scorch','truck_cargo_floor')
        # Charred flatbed cross-bearers, broken charred-timber plank slats & hanging twisted rear tailgate!
        for idx_p, y_pl in enumerate((-54,-42,-30,-18,-6,6)):
            block([-26.5,y_pl-1.2,-20.2],[26.5,y_pl+1.2,-19.1],'architecture_char' if idx_p%2==0 else 'architecture_wood','truck_charred_bed_plank')
        torn([[-25,-59,-21.5],[25,-59,-21.5],[24,-66,-26.5],[-26,-65,-26.2]],'truck_fallen_tailgate','burnt',.65)
        # Ruptured cylindrical diesel fuel tank on port flank & rear axle differential + driveshaft!
        pipe([-24,-14,-21.5],[-24,6,-22.2],3.8,'rust','truck_ruptured_fuel_tank',10,tip=3.1)
        pipe([0,-36,-25.5],[0,26,-23.2],1.25,'exposed','truck_twisted_driveshaft',8)
        pipe([-26,-36,-25.2],[26,-36,-25.2],1.85,'exposed','truck_rear_axle_tube',8)
        block([-5.5,-40.0,-27.2],[5.5,-32.0,-22.2],'rust','truck_rear_differential')
        pipe([21,-18,-22.8],[21,16,-22.5],1.55,'rust','truck_burnt_muffler',8)
        for side in (-1,1):
            torn([[side*27,-58,-20],[side*32,-48,-13],[side*29,-32,-16],[side*34,-19,-12],[side*27,16,-20]],'truck_split_bed_side')
        engine(47,19,22)
        # Burnt-out cab interior: vertical firewall, dashboard, steering column/wheel & twin seat frames!
        block([-24,38.0,-22.0],[24,40.2,-11.5],'burnt','truck_cab_firewall')
        block([-22,34.5,-15.5],[22,38.2,-12.5],'rust','truck_charred_dashboard')
        pipe([-12,26.5,-21.0],[-12,37.0,-13.5],.82,'exposed','truck_steering_column',8)
        pipe([-12,25.5,-13.2],[-12,27.5,-13.2],3.8,'rust','truck_bent_steering_wheel',10)
        for side_s in (-1,1):
            block([side_s*12-4.5,21.0,-21.5],[side_s*12+4.5,28.5,-17.8],'scorch','truck_charred_seat_frame')
            block([side_s*12-4.5,20.5,-18.0],[side_s*12+4.5,22.2,-11.5],'rust','truck_charred_seat_back')
        # Open crushed cab, broken window pillars and one roof fold.
        for side in (-1,1):
            torn([[side*26,20,-22],[side*29,27,-9],[side*23,38,-6],[side*26,43,-20]],'truck_crushed_cab_side')
            pipe([side*24,40,-18],[side*21,34,-5],.8,'exposed','truck_broken_screen_pillar',8)
        torn([[-21,23,-6],[1,20,-2],[19,26,-4],[20,35,-7],[2,32,-6]],'truck_folded_roof')
        torn([[-26,42,-16],[-29,56,-12],[-5,51,-9],[0,60,-15],[19,54,-20]],'truck_peeled_bonnet','rust')
        block([-24,65,-25],[24,67,-21],'exposed','truck_bent_front_bumper')
        for y in (-53,-25,3):
            pipe([-27,y,-19],[-18,y+4,-9],.65,'rust','truck_collapsed_canvas_bow',8)
            pipe([-18,y+4,-9],[11,y+7,-13],.65,'rust','truck_collapsed_canvas_bow',8)
            pipe([11,y+7,-13],[26,y,-21],.65,'rust','truck_collapsed_canvas_bow',8)
        torn([[-27,-54,-17],[-21,-44,-10],[-7,-39,-16],[0,-27,-19],[-11,-23,-18],[-24,-29,-19]],'truck_burned_canvas_shred','scorch')
        if master:
            # Master-only blown-open bonnet/cab hinges, fractured floor torsion ribs & cab ring notches.
            for x in (-16.0,0.0,16.0):
                block([x-1.3,41.2,-16.2],[x+1.3,44.0,-15.3],'rust','blown_hatch_hinge_leaf')
                pipe([x-1.6,42.6,-15.2],[x+1.6,42.6,-14.9],.48,'exposed','blown_hatch_hinge_pin',8)
            for side in (-1,1):
                for z_h in (-16.5,-11.5):
                    block([side*24.5-.8,38.4,z_h-.7],[side*24.5+.8,40.8,z_h+.7],'rust','blown_hatch_hinge_leaf')
                    pipe([side*24.8,39.6,z_h-1.2],[side*24.8,39.6,z_h+1.2],.42,'exposed','blown_hatch_hinge_pin',8)
            for idx,y_bar in enumerate((-48.0,-32.0,-16.0,0.0,12.0)):
                block([-25.0,y_bar-1.1,-20.0],[-22.0,y_bar+1.1,-18.9],'rust','torsion_bar_anchor_housing')
                block([22.0,y_bar-1.1,-20.0],[25.0,y_bar+1.1,-18.9],'rust','torsion_bar_anchor_housing')
                x_gap=-2.5+((idx*5)%7-3)*1.5
                pipe([-22.5,y_bar,-19.4],[x_gap-1.5,y_bar+.6,-18.9],.55,'exposed','fractured_torsion_bar',8)
                pipe([x_gap+1.7,y_bar-.7,-18.4],[22.5,y_bar,-19.4],.55,'exposed','fractured_torsion_bar',8)
            sheared_ring(0.0,29.0,-19.8,5.6,14)
    # Shared bounded loose fragments are deliberately different from a debris
    # box: narrow torn sheet, a fallen wheel/rim and exposed severed pipe.
    # Ground the torn plate flat with subtle family-keyed variation inside the
    # existing bounds (alias shapes share a family key and remain identical).
    plate_seed = sum((idx + 1) * ord(ch) for idx, ch in enumerate(family)) % 7
    px = (plate_seed - 3) * 0.55
    py = ((plate_seed * 3) % 7 - 3) * 0.85
    torn([[43.5 + px, 16.0 + py, -28.4], [58.0 + px, 11.5 + py, -28.6],
          [55.5 + px, 25.0 + py, -27.7], [48.5 + px, 22.5 + py, -27.2]],
         'detached_torn_side_plate', 'rust')
    pipe([46,42,-24],[49,44,-20],5,'burnt','detached_roadwheel',20,tip=4)
    # Both caps clear the tilted wheel faces instead of competing coplanarly
    # for the same baked/rendered pixels. The shaft remains seated inside it.
    axis=[v/math.sqrt(29) for v in (3,2,4)]
    pipe([a-.15*u for a,u in zip((46,42,-24),axis)],
         [b+.15*u for b,u in zip((49,44,-20),axis)],2,'exposed','detached_hub',12)
    pipe([-36,59,-28],[-21,65,-24],.8,'rust','severed_pipe',10)
    return out
