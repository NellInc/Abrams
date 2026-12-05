"""Source-owned, independently proportioned Tactical personnel carriers.

Raw y is forward. Each articulated assembly draws only from its own original
filled group. In particular BMP line-only groups and ACRV antenna lines stay
untouched; the engine remains authoritative for visibility and collision.
"""
import math
from tools.build_pc_modern_assets import MATERIALS
from tools.build_pc_tactical_vehicles import source_groups, emit, solid, box, tube, hatch, end_wheel, end_wheel_height, roadwheel_shell
MATERIALS.setdefault('truck_crate_wood', [111, 91, 60])


def running_gear(out, src, width, rear, front, ground, top, count, master, wheel_radius=None):
    """Closed individual shoes, recessed hull, paired dished road wheels."""
    radius=wheel_radius or min((top-ground)*.45,(front-rear)*.70/(count-1)*.47)
    z=ground+radius+1
    wheel_y=[rear+(front-rear)*(.15+.70*i/(count-1)) for i in range(count)]
    loop=[(rear+radius,ground),(front-radius,ground),(front,ground+radius),
          (front,top-radius*.35),(front-radius*.7,top),
          (rear+radius*.7,top),(rear,top-radius*.35),(rear,ground+radius)]
    lengths=[math.dist(loop[i],loop[(i+1)%8]) for i in range(8)]
    total=sum(lengths); shoes=46
    path=[]
    for j in range(shoes):
        d=total*j/shoes
        for i,length in enumerate(lengths):
            if d<=length:
                a,b=loop[i],loop[(i+1)%8];t=d/length
                path.append([a[k]+(b[k]-a[k])*t for k in range(2)]);break
            d-=length
    for side in (-1,1):
        inner=side*(width*.70);outer=side*(width-.35)
        for j,p in enumerate(path):
            q=path[(j+1)%shoes];mid=[(p[k]+q[k])/2 for k in range(2)]
            a=[mid[k]+(p[k]-mid[k])*.93 for k in range(2)]
            b=[mid[k]+(q[k]-mid[k])*.93 for k in range(2)]
            # Thin closed shoe has radial inward depth, preserving source bounds.
            cy=(rear+front)/2;cz=(ground+top)/2
            dy,dz=mid[0]-cy,(mid[1]-cz)*6;n=math.hypot(dy,dz)
            dy,dz=dy/n*.65,dz/n*.65
            solid(out,src,[[[xx,a[0],a[1]],[xx,b[0],b[1]],
                           [xx,b[0]-dy,b[1]-dz],[xx,a[0]-dy,a[1]-dz]]
                          for xx in (inner,outer)],'track_edge' if j%4==0 else 'track','track_shoe')
        for i,y in enumerate(wheel_y):
            xx=side*(width-1.1)
            roadwheel_shell(out,src,side,side*(width*.76),xx,y,z,radius,'tyre',f'roadwheel_{i}',master,.83,.73)
            tube(out,src,[xx+side*.26,y,z],[xx+side*.52,y,z],radius*.26,'hub',f'roadwheel_{i}_hub',12 if master else 11)
            if master:
                for j in range(6):
                    t=j*math.tau/6
                    yy,zz=y+radius*.52*math.cos(t),z+radius*.52*math.sin(t)
                    tube(out,src,[xx+side*.3,yy,zz],[xx+side*.44,yy,zz],radius*.055,'steel',f'roadwheel_{i}_bolt',6)
        for y,name in ((front-radius*.80,'drive_sprocket'),(rear+radius*.80,'track_idler')):
            rr=radius*.72
            end_wheel(out,src,side,inner,side*(width-.9),y,end_wheel_height(loop,y,rr),rr,name,master)
        xx0,xx1=sorted((side*(width*.73),side*(width-.1)))
        box(out,src,[xx0,rear,top+.1],[xx1,front,top+.9],'olive','track_fender')


def hull(out,src,width,rear,front,ground,roof,nose,kind,master,gear_fraction=.66,wheel_radius=None):
    """Distinct APC profile, with thin fenders surrounding a narrow boat hull."""
    lower=ground+2;tracktop=ground+(roof-ground)*gear_fraction
    half=width*.76 if kind!='m113' else width*.79
    solid(out,src,[[[-half,rear+5,lower],[half,rear+5,lower],
                     [half,front-15,lower],[-half,front-15,lower]],
                    [[-half,rear,tracktop],[half,rear,tracktop],
                     [half,front,nose],[-half,front,nose]]],'olive_edge','lower_hull_boat')
    # Bow rake and rear roof edge are independent for each vehicle family.
    shoulder=width*.84
    solid(out,src,[[[-shoulder,rear,tracktop],[shoulder,rear,tracktop],
                     [shoulder,front,nose],[-shoulder,front,nose]],
                    [[-shoulder,rear,roof],[shoulder,rear,roof],
                     [shoulder,front-(front-rear)*(.19 if kind=='m113' else .25),roof],
                     [-shoulder,front-(front-rear)*(.19 if kind=='m113' else .25),roof]]],
          'olive','armoured_upper_hull_sloped_glacis')
    # Rear access: M113/Bradley large ramp; Soviet families have twin doors.
    doors=2 if kind.startswith('bmp') else 1
    for i in range(doors):
        x0=-half*.83+i*(half*1.66/doors);x1=x0+half*1.66/doors-.5
        box(out,src,[x0,rear-.2,ground+4 if kind in ('m113','bradley') else tracktop+.8],[x1,rear+.5,roof-1],
            'hatch','rear_door' if doors==2 else 'rear_ramp')
        box(out,src,[x1-1.2,rear-.45,roof*.5-1],[x1-.7,rear-.22,roof*.5+2],'steel','rear_access_handle')
        for zz in (tracktop+2,roof-3):
            tube(out,src,[x0,rear-.5,zz],[x0+2,rear-.5,zz],.4,'steel','rear_access_hinge',8)
    # Separate engine louvres occupy the front-right deck, away from roof hatches.
    fy=front-(front-rear)*.36
    for i in range(9):
        yy=fy-i*(front-rear)*.011
        box(out,src,[width*.08,yy,roof+.05],[width*.63,yy+.65,roof+.35],'vent','engine_deck_grille')
    hatch(out,src,-width*.40,fy-4,roof+.15,width*.13,master,'driver_hatch')
    for side in (-1,1):
        xx=side*width*.70
        tube(out,src,[xx,front-6,nose+1],[xx,front-4,nose+1],width*.035,'lamp','headlight',12)
        for dx in (-width*.045,width*.045):
            tube(out,src,[xx+dx,front-5,nose],[xx+dx,front-5,nose+3],.25,'steel','headlight_guard',6)
        if kind.startswith('bmp'):
            for i in range(4):
                yy=rear+14+i*(front-rear)*.12
                tube(out,src,[side*(shoulder-.15),yy,roof-5],[side*(shoulder+.35),yy,roof-5],1.2,'vent','infantry_firing_port',10)
                x0,x1=sorted((side*(shoulder-.2),side*(shoulder+.4)))
                box(out,src,[x0,yy-1.8,roof-2],[x1,yy+1.8,roof-.7],'optic','infantry_vision_block')
    if kind=='m113':
        box(out,src,[-width*.54,rear+12,roof+.12],[width*.54,rear+43,roof+.7],'hatch','rectangular_cargo_hatch')
        for x in (-width*.45,width*.45):
            box(out,src,[x-1,rear+21,roof+.75],[x+1,rear+26,roof+1.25],'steel','cargo_hatch_handle')
        # Iconic M113A2 3D folded front swim trim vane with vertical stiffening ribs & hinges.
        slope_start=front-(front-rear)*.19
        def glacis_z(yy):return roof+(nose-roof)*(yy-slope_start)/(front-slope_start)
        y0,y1=slope_start+2.6,slope_start+12.2
        z0,z1=glacis_z(y0),glacis_z(y1)
        nx,ny,nz=0.,.79,.61 # outward normal of M113 bow glacis
        thick_v=1.15
        v_back=[[-width*.72,y0,z0+.15],[width*.72,y0,z0+.15],[width*.72,y1,z1+.15],[-width*.72,y1,z1+.15]]
        v_front=[[p[0],p[1]+ny*thick_v,p[2]+nz*thick_v] for p in v_back]
        solid(out,src,[v_back,v_front],'olive_edge','m113_folded_trim_vane')
        for x_rib in (-width*.52, 0., width*.52):
            tube(out,src,[x_rib,y0+ny*thick_v,z0+nz*thick_v],[x_rib,y1+ny*thick_v,z1+nz*thick_v],.42,'olive_edge','m113_trim_vane_rib',6)
            box(out,src,[x_rib-1.1,y0-1.0,z0-.4],[x_rib+1.1,y0+1.4,z0+1.5],'steel','m113_trim_vane_hinge')
        # Armored commander's cupola ring & 5 vision periscopes seated aft of the .50-cal pedestal.
        cx,cy= -8.5, 1.2
        tube(out,src,[cx,cy,roof-.05],[cx,cy,roof+2.1],4.8,'olive_edge','m113_commander_cupola',18 if master else 14)
        hatch(out,src,cx,cy,roof+2.1,4.2,master,'m113_commander_hatch')
        for j_p in range(5):
            ap = math.radians(-110 + j_p * 55)
            px,py = cx + 4.9*math.sin(ap), cy + 4.9*math.cos(ap)
            box(out,src,[px-.95,py-.75,roof+1.1],[px+.95,py+.75,roof+2.45],'olive_edge','m113_cupola_periscope_hood')
            box(out,src,[px-.68,py+.68,roof+1.45],[px+.68,py+.86,roof+2.15],'optic','m113_cupola_periscope_glass')
        # Driver's three armored forward periscope hoods ahead of driver_hatch.
        for dx_d in (-2.6, 0., 2.6):
            px_d = -width*.40 + dx_d; py_d = fy + 1.4
            box(out,src,[px_d-.9,py_d-.8,roof+.05],[px_d+.9,py_d+.8,roof+1.35],'olive_edge','m113_driver_periscope_hood')
            box(out,src,[px_d-.65,py_d+.72,roof+.35],[px_d+.65,py_d+.92,roof+1.05],'optic','m113_driver_periscope_glass')
        # Right-front armored exhaust muffler & perforated heat-shield stack.
        box(out,src,[width*.65,rear+45,roof+.05],[width*.81,rear+68,roof+2.15],'equipment','m113_exhaust_muffler')
        tube(out,src,[width*.73,rear+45,roof+1.1],[width*.73,rear+41,roof+1.4],.72,'steel','m113_exhaust_tailpipe',8)
        # Real 3D side stowage rails with standoff brackets (replaces aliased baked rod).
        for side in (-1,1):
            xr = side*(shoulder + .95)
            tube(out,src,[xr,rear+12,roof-3.6],[xr,rear+78,roof-3.6],.34,'steel','m113_side_stowage_rail',6)
            for y_st in (rear+13, rear+35, rear+56, rear+77):
                tube(out,src,[side*(shoulder-.1),y_st,roof-3.6],[xr,y_st,roof-3.6],.28,'steel','m113_rail_standoff',6)
            # Armored front headlight brush-guard top bar & rear recessed tail-lamp clusters.
            xx_h = side*width*.70
            tube(out,src,[xx_h-width*.048,front-5,nose+3.0],[xx_h+width*.048,front-5,nose+3.0],.26,'steel','m113_headlight_cage',6)
            box(out,src,[min(side*(shoulder-.5),side*(shoulder-3.8)),rear-.42,roof-3.8],[max(side*(shoulder-.5),side*(shoulder-3.8)),rear+.1,roof-1.6],'steel','m113_rear_lamp_housing')
            box(out,src,[min(side*(shoulder-1.0),side*(shoulder-3.3)),rear-.50,roof-3.4],[max(side*(shoulder-1.0),side*(shoulder-3.3)),rear-.38,roof-2.1],'lamp','m113_rear_tail_lamp')
        # Real 3D rear ramp tread ribs & iconic M113A2 inset personnel door + twin external rear fuel tanks.
        for z_tread in (ground+9, ground+17, ground+25):
            box(out,src,[-half*.68,rear-.40,z_tread],[half*.68,rear-.18,z_tread+.85],'olive_edge','m113_ramp_tread_rib')
        # Inset personnel access door framed on the left half of rear_ramp.
        box(out,src,[-half*.70,rear-.52,ground+7.5],[-half*.08,rear-.18,roof-3.5],'olive_edge','m113_ramp_personnel_door')
        box(out,src,[-half*.20,rear-.64,ground+16.5],[-half*.12,rear-.48,ground+21.5],'steel','m113_ramp_door_handle')
        box(out,src,[-half*.52,rear-.58,roof-7.5],[-half*.26,rear-.46,roof-5.2],'optic','m113_ramp_door_vision')
        # Iconic M113A2 twin armored rear external sponson fuel cells flanking the ramp (rear=-48 >= min -64).
        for side in (-1,1):
            x_ft0, x_ft1 = sorted((side*(half*.84), side*(shoulder-.3)))
            box(out,src,[x_ft0,rear-4.2,tracktop+1.0],[x_ft1,rear+.2,roof-4.5],'olive_edge','m113_external_fuel_tank')
            tube(out,src,[(x_ft0+x_ft1)*.5,rear-2.2,roof-4.5],[(x_ft0+x_ft1)*.5,rear-2.2,roof-3.3],.95,'steel','m113_fuel_cap',8)
        # Rear-left whip radio antenna base & mast (strictly inside z <= 31.5).
        tube(out,src,[-shoulder*.78,rear+6,roof-.05],[-shoulder*.78,rear+6,roof+2.2],1.15,'olive_edge','m113_antenna_base',8,tip=.85)
        tube(out,src,[-shoulder*.78,rear+6,roof+2.2],[-shoulder*.78,rear+6,31.2],.26,'steel','m113_antenna_mast',6,tip=.14)
        # Central rear forged pintle tow hitch below the ramp.
        box(out,src,[-2.2,rear-1.6,ground+1.5],[2.2,rear+.2,ground+4.5],'steel','m113_rear_pintle')
        # Round 23: Iconic M113A2 overhanging side rubber track-shroud curtains,
        # bolted front bow engine access hatch, twin 4-tube M226 bow smoke launchers,
        # and rear-left flank Jerry cans + strapped canvas bedroll.
        for side in (-1,1):
            xs0, xs1 = sorted((side*(width-.95), side*(width-.08)))
            box(out,src,[xs0,rear+2.0,tracktop-2.4],[xs1,front-2.0,tracktop+.45],'tyre','m113_side_track_curtain')
            box(out,src,[xs0,rear+1.5,tracktop+.15],[xs1,front-1.5,tracktop+.95],'olive_edge','m113_curtain_retainer')
            # Angled front & rear rubber mudguard flaps at track ends.
            box(out,src,[xs0,front-1.8,tracktop-3.6],[xs1,front-.2,tracktop+.5],'tyre','m113_front_mudflap')
            box(out,src,[xs0,rear+.2,tracktop-3.4],[xs1,rear+1.8,tracktop+.5],'tyre','m113_rear_mudflap')
            # Twin 4-tube M226 forward smoke-grenade dischargers on upper bow corners.
            xb = side * width * .66
            box(out,src,[xb-2.6,slope_start+1.0,roof-2.2],[xb+2.6,slope_start+4.0,roof-.3],'olive_edge','m113_smoke_bracket')
            for i_sm in range(4):
                dx_sm = (i_sm - 1.5) * 1.15
                tube(out,src,[xb+dx_sm,slope_start+2.2,roof-1.2],[xb+dx_sm+side*.4,slope_start+5.8,roof+1.2],.42,'steel','m113_smoke_discharger',6)
        # Bolted front-right glacis engine access hatch plate + twin lift handles.
        eh_y0, eh_y1 = slope_start + 1.5, slope_start + 13.5
        eh_z0, eh_z1 = glacis_z(eh_y0), glacis_z(eh_y1)
        eh_back = [[width*.12,eh_y0,eh_z0+.08],[width*.68,eh_y0,eh_z0+.08],
                   [width*.68,eh_y1,eh_z1+.08],[width*.12,eh_y1,eh_z1+.08]]
        eh_front = [[p[0],p[1]+ny*.55,p[2]+nz*.55] for p in eh_back]
        solid(out,src,[eh_back,eh_front],'hatch','m113_glacis_engine_hatch')
        # Strapped Jerry cans & canvas bedroll tucked along left side stowage rail.
        for y_jc in (rear+18.0, rear+28.0):
            box(out,src,[-(shoulder+2.6),y_jc-3.2,roof-11.2],[-(shoulder+.15),y_jc+3.2,roof-4.2],'equipment','m113_side_jerrycan')
            tube(out,src,[-(shoulder+1.4),y_jc+1.6,roof-4.2],[-(shoulder+1.4),y_jc+1.6,roof-3.1],.65,'steel','m113_jerrycan_cap',6)
        tube(out,src,[-(shoulder+1.5),rear+40.0,roof-6.4],[-(shoulder+1.5),rear+60.0,roof-6.4],1.85,'canvas','m113_side_bedroll',8)
        for y_st in (rear+44.0, rear+56.0):
            tube(out,src,[-(shoulder+1.5),y_st-.35,roof-6.4],[-(shoulder+1.5),y_st+.35,roof-6.4],1.98,'steel','m113_bedroll_strap',8)
        if master:
            # Master-only M113 hull weld seams, tie-down lugs, ramp lift eyes & muffler vent slots (0 runtime tris).
            for side in (-1,1):
                for y_rib in (rear+24, rear+52, rear+80):
                    tube(out,src,[side*(shoulder+.02),y_rib,tracktop+1.2],[side*(shoulder+.02),y_rib,roof-1.0],.26,'olive_edge','m113_side_seam_rib',6)
                for y_lug in (rear+14, rear+38, rear+64, rear+90):
                    tube(out,src,[side*(shoulder-.05),y_lug,roof-1.8],[side*(shoulder+.24),y_lug,roof-1.8],.28,'steel','m113_side_tiedown',6)
                    tube(out,src,[side*(shoulder-.05),y_lug,tracktop+1.8],[side*(shoulder+.24),y_lug,tracktop+1.8],.25,'steel','m113_lower_bolt',6)
                tube(out,src,[side*half*.55,rear-.35,roof-1.8],[side*half*.55,rear-1.15,roof-1.8],.42,'steel','m113_ramp_cable_eye',6)
            for y_mv in range(rear+47, rear+67, 3):
                box(out,src,[width*.67,y_mv,roof+2.15],[width*.79,y_mv+1.2,roof+2.35],'vent','m113_muffler_louvre')
    elif kind.startswith('bmp'):
        for side in (-1,1):
            for i in range(2):
                x=side*width*.43;y=rear+15+i*(front-rear)*.13
                box(out,src,[x-width*.22,y,roof+.12],[x+width*.22,y+(front-rear)*.10,roof+.65],'hatch','troop_roof_hatch')
            xx_h=side*width*.70
            tube(out,src,[xx_h-width*.048,front-5,nose+3.0],[xx_h+width*.048,front-5,nose+3.0],.26,'steel','bmp_headlight_cage',6)
            box(out,src,[min(side*(shoulder-.6),side*(shoulder-3.4)),rear-.42,roof-3.0],[max(side*(shoulder-.6),side*(shoulder-3.4)),rear+.1,roof-1.2],'steel','bmp_rear_lamp_housing')
            box(out,src,[min(side*(shoulder-1.0),side*(shoulder-3.0)),rear-.50,roof-2.6],[max(side*(shoulder-1.0),side*(shoulder-3.0)),rear-.38,roof-1.6],'lamp','bmp_rear_tail_lamp')
            # Iconic BMP twin rear fuel-tank troop doors: top fuel filler caps, vision blocks, firing ports & stamped ribs.
            x_dc = side * half * .42
            tube(out,src,[x_dc,rear-.6,roof-1.4],[x_dc,rear-.6,roof-.1],1.05,'steel','bmp_rear_door_fuel_cap',8)
            box(out,src,[x_dc-2.2,rear-.62,roof-4.5],[x_dc+2.2,rear-.18,roof-2.8],'olive_edge','bmp_rear_door_visor')
            box(out,src,[x_dc-1.6,rear-.68,roof-4.1],[x_dc+1.6,rear-.55,roof-3.1],'optic','bmp_rear_door_vision')
            tube(out,src,[x_dc,rear-.2,roof-6.8],[x_dc,rear-.75,roof-6.8],.95,'steel','bmp_rear_door_port',6)
            for z_dr in (tracktop+3.2, tracktop+6.4):
                x_d0, x_d1 = sorted((side*half*.10, side*half*.74))
                box(out,src,[x_d0,rear-.48,z_dr],[x_d1,rear-.18,z_dr+.65],'olive_edge','bmp_rear_door_rib')
            # Round 23: Amphibious overhanging BMP side track-guard water-jet skirts & rear hydrojet shutter hoods.
            xs0, xs1 = sorted((side*(width-.85), side*(width-.05)))
            sk_drop = 3.0 if kind=='bmp1' else 2.1
            box(out,src,[xs0,rear+3.5,tracktop-sk_drop],[xs1,front-3.5,tracktop+.45],'olive_edge','bmp_side_track_skirt')
            box(out,src,[xs0,front-3.5,tracktop-sk_drop*1.35],[xs1,front-.6,tracktop+.55],'tyre','bmp_front_mudguard')
            # Recessed amphibious hydrojet water-propulsion nozzles flanking the lower rear transom.
            xhj = side * half * .82
            tube(out,src,[xhj,rear+.4,tracktop-1.2],[xhj,rear-1.2,tracktop-1.2],1.8 if kind=='bmp1' else 1.25,'vent','bmp_hydrojet_nozzle',8 if (master or kind=='bmp1') else 6)
            if master:
                for y_rib in (rear+22, rear+50, rear+78):
                    tube(out,src,[side*(shoulder+.02),y_rib,tracktop+1.0],[side*(shoulder+.02),y_rib,roof-.8],.24,'olive_edge','bmp_side_armor_rib',6)
        # Iconic Soviet timber unditching log strapped across the lower rear transom (strictly inside source_bounds).
        log_r = 2.5 if kind=='bmp1' else 1.75
        log_x = half * .86
        log_y = rear - (log_r + .6)
        log_z = tracktop + (2.4 if kind=='bmp1' else 1.8)
        tube(out,src,[-log_x,log_y,log_z],[log_x,log_y,log_z],log_r,'truck_crate_wood','bmp_unditching_log',10 if master else (8 if kind=='bmp1' else 6))
        for side in (-1,1):
            tube(out,src,[side*log_x*.58-.45,log_y,log_z],[side*log_x*.58+.45,log_y,log_z],log_r+.20,'steel','bmp_log_strap',8 if (master or kind=='bmp1') else 6)
        # Tandem hull-commander cupola directly behind driver_hatch + forward driver periscopes.
        hatch(out,src,-width*.40,fy-17 if kind=='bmp1' else fy-11,roof+.22,width*.11,master,'bmp_hull_cmdr_hatch')
        for dx_p in (-width*.09, 0., width*.09):
            px_p = -width*.40 + dx_p; py_p = fy + 1.5
            box(out,src,[px_p-1.0,py_p-.8,roof+.05],[px_p+1.0,py_p+.8,roof+1.45],'olive_edge','bmp_driver_periscope_hood')
            box(out,src,[px_p-.7,py_p+.72,roof+.35],[px_p+.7,py_p+.92,roof+1.15],'optic','bmp_driver_periscope_glass')
        # Iconic Soviet BMP ribbed front-right glacis engine cooling louvers.
        slope_start=front-(front-rear)*.25
        for i_gl in range(5):
            yg = slope_start + 3.0 + i_gl * (front - slope_start - 17.0) / 4.5
            zg = roof + (nose - roof) * (yg - slope_start) / (front - slope_start) + .22
            box(out,src,[width*.08,yg,zg],[width*.58,yg+1.4,zg+.55],'vent','bmp_glacis_louver')
        # Iconic Soviet BMP folded front splash trim vane across the nose glacis.
        y0_b,y1_b=front-14,front-6
        z0_b=roof+(nose-roof)*(y0_b-slope_start)/(front-slope_start)+.35
        z1_b=roof+(nose-roof)*(y1_b-slope_start)/(front-slope_start)+.35
        solid(out,src,[[[-width*.66,y0_b,z0_b],[width*.66,y0_b,z0_b],[width*.66,y1_b,z1_b],[-width*.66,y1_b,z1_b]],
                       [[-width*.66,y0_b,z0_b+.7],[width*.66,y0_b,z0_b+.7],[width*.66,y1_b,z1_b+.7],[-width*.66,y1_b,z1_b+.7]]],
              'olive_edge','bmp_folded_trim_vane')
        for x_br in (-width*.44, 0., width*.44):
            tube(out,src,[x_br,y0_b,z0_b+.72],[x_br,y1_b,z1_b+.72],.32,'steel','bmp_trim_vane_rib',6)
        # Rear-right whip radio antenna base & slender mast inside source & test height cap.
        ant_top = 48.0 if kind=='bmp1' else 32.2
        tube(out,src,[shoulder*.78,rear+6,roof-.05],[shoulder*.78,rear+6,roof+2.2],1.15,'olive_edge','bmp_antenna_base',8,tip=.85)
        tube(out,src,[shoulder*.78,rear+6,roof+2.2],[shoulder*.78,rear+6,ant_top],.26,'steel','bmp_antenna_mast',6,tip=.14)
    elif kind=='acrv':
        for side in (-1,1):
            x=side*width*.37
            box(out,src,[x-5,front-34,roof-2.1],[x+5,front-28,roof+.8],'hatch','front_vision_armour')
            box(out,src,[x-3.5,front-28.2,roof-.8],[x+3.5,front-27.8,roof+.4],'optic','front_vision_block')
            # Round 23: Hinged overhead MT-LBu armored windshield visor shutters pitched above front glass.
            solid(out,src,[[[x-4.2,front-28.5,roof+.65],[x+4.2,front-28.5,roof+.65],
                            [x+4.2,front-25.2,roof+1.55],[x-4.2,front-25.2,roof+1.55]],
                           [[x-4.2,front-28.5,roof+1.05],[x+4.2,front-28.5,roof+1.05],
                            [x+4.2,front-25.2,roof+1.95],[x-4.2,front-25.2,roof+1.95]]],
                  'olive_edge','acrv_windshield_visor')
            # Overhanging MT-LBu side track-guard skirt strip & front mudguard flap.
            xs0, xs1 = sorted((side*(width-.85), side*(width-.08)))
            box(out,src,[xs0,rear+3.0,tracktop-2.1],[xs1,front-3.0,tracktop+.45],'olive_edge','acrv_side_track_skirt')
            box(out,src,[xs0,front-3.0,tracktop-3.0],[xs1,front-.5,tracktop+.55],'tyre','acrv_front_mudguard')
            # Armored front headlight brush-guard bars (top bar + forward wrap hoop).
            xx_h=side*width*.70
            tube(out,src,[xx_h-width*.048,front-5,nose+3.0],[xx_h+width*.048,front-5,nose+3.0],.26,'steel','acrv_headlight_cage',6)
            tube(out,src,[xx_h-width*.048,front-3.7,nose+1.4],[xx_h+width*.048,front-3.7,nose+1.4],.24,'steel','acrv_headlight_cage',6)
            for dx_h in (-width*.048,width*.048):
                tube(out,src,[xx_h+dx_h,front-5,nose+1.4],[xx_h+dx_h,front-3.7,nose+1.4],.22,'steel','acrv_headlight_cage',6)
            # Real 3D standoff side stowage rails & mounting brackets.
            xr=side*(shoulder+1.05)
            tube(out,src,[xr,rear+10,roof-3.2],[xr,34.0,roof-3.2],.34,'steel','acrv_side_stowage_rail',6)
            for y_st in (rear+11,-24.0,6.0,33.0):
                tube(out,src,[side*(shoulder-.15),y_st,roof-3.2],[xr,y_st,roof-3.2],.28,'steel','acrv_rail_standoff',6)
            # Recessed rear tail-lamp clusters on the outer rear hull corners.
            box(out,src,[min(side*(shoulder-4.4),side*(shoulder-.8)),rear-.48,roof-3.8],
                [max(side*(shoulder-4.4),side*(shoulder-.8)),rear+.1,roof-1.2],'steel','acrv_rear_lamp_housing')
            box(out,src,[min(side*(shoulder-3.9),side*(shoulder-1.3)),rear-.56,roof-3.4],
                [max(side*(shoulder-3.9),side*(shoulder-1.3)),rear-.42,roof-1.6],'lamp','acrv_rear_tail_lamp')
            if master:
                for y_rib in (rear+20, rear+50, rear+80):
                    tube(out,src,[side*(shoulder+.02),y_rib,tracktop+1.0],[side*(shoulder+.02),y_rib,roof-.8],.24,'olive_edge','acrv_side_seam_rib',6)
                # Master-only hull panel clasps along upper/lower side seams.
                for y_cl in (rear+20,rear+47,rear+74,rear+97):
                    box(out,src,[min(side*(shoulder-.08),side*(shoulder+.36)),y_cl-.9,roof-1.9],
                        [max(side*(shoulder-.08),side*(shoulder+.36)),y_cl+.9,roof-.9],'steel','acrv_hull_panel_clasp')
                    box(out,src,[min(side*(shoulder-.08),side*(shoulder+.32)),y_cl-.8,tracktop+1.6],
                        [max(side*(shoulder-.08),side*(shoulder+.32)),y_cl+.8,tracktop+2.5],'steel','acrv_hull_panel_clasp')
        # Real 3D folded Soviet front swim trim vane with stiffening ribs & forged hinges across the bow glacis.
        slope_start=front-(front-rear)*.25
        def acrv_glacis_z(yy):return roof+(nose-roof)*(yy-slope_start)/(front-slope_start)
        y0_v,y1_v=51.0,66.5
        z0_v,z1_v=acrv_glacis_z(y0_v),acrv_glacis_z(y1_v)
        ny_v,nz_v=.30,.954 # outward normal of ACRV bow glacis
        v_back=[[-19.5,y0_v+ny_v*.18,z0_v+nz_v*.18],[19.5,y0_v+ny_v*.18,z0_v+nz_v*.18],
                [19.5,y1_v+ny_v*.18,z1_v+nz_v*.18],[-19.5,y1_v+ny_v*.18,z1_v+nz_v*.18]]
        v_front=[[p[0],p[1]+ny_v*1.05,p[2]+nz_v*1.05] for p in v_back]
        solid(out,src,[v_back,v_front],'olive_edge','acrv_folded_trim_vane')
        for x_rb in (-13.5,0.,13.5):
            tube(out,src,[x_rb,y0_v+ny_v*1.25,z0_v+nz_v*1.25],[x_rb,y1_v+ny_v*1.25,z1_v+nz_v*1.25],
                 .38,'olive_edge','acrv_trim_vane_rib',6)
            box(out,src,[x_rb-1.15,y0_v-1.2,z0_v-.2],[x_rb+1.15,y0_v+1.1,z0_v+1.55],'steel','acrv_trim_vane_hinge')
            tube(out,src,[x_rb-1.45,y0_v-.2,z0_v+1.15],[x_rb+1.45,y0_v-.2,z0_v+1.15],.32,'steel','acrv_trim_vane_hinge_pin',6)
        # Right-side armored exhaust muffler, perforated heat shield & aft tailpipe.
        tube(out,src,[22.2,6.5,roof+1.3],[22.2,29.5,roof+1.3],1.15,'equipment','acrv_exhaust_muffler',10)
        box(out,src,[20.2,5.5,roof+2.35],[24.6,30.5,roof+2.85],'olive_edge','acrv_exhaust_shield')
        box(out,src,[24.05,5.5,roof+.05],[24.6,30.5,roof+2.85],'olive_edge','acrv_exhaust_shield')
        for i_ex in range(5):
            y_ex=7.5+i_ex*4.6
            box(out,src,[20.8,y_ex,roof+2.82],[23.8,y_ex+2.4,roof+3.02],'vent','acrv_exhaust_slot')
        tube(out,src,[22.2,6.5,roof+1.3],[23.4,2.5,roof+1.6],.68,'steel','acrv_exhaust_tailpipe',8)
        # Rear whip antenna mast & armored spring base (strictly inside source z<=46).
        tube(out,src,[-19.5,-58.5,roof-.05],[-19.5,-58.5,roof+2.6],1.35,'olive_edge','acrv_antenna_pot',10,tip=1.05)
        tube(out,src,[-19.5,-58.5,roof+2.6],[-19.5,-58.5,roof+4.6],.62,'steel','acrv_antenna_spring',8,tip=.48)
        tube(out,src,[-19.5,-58.5,roof+4.6],[-19.5,-58.5,44.5],.30,'steel','acrv_whip_antenna_mast',6,tip=.14)
        # Real 3D rear access door tread ribs, iconic 1V12 roof generator pack & flank mast tube.
        for z_tr in (5.4,9.1,12.3):
            box(out,src,[-14.5,rear-.45,z_tr],[14.5,rear-.18,z_tr+.72],'olive_edge','acrv_rear_door_tread_rib')
        # Iconic 1V12/ACRV-2 rear-right roof generator / AC power-pack enclosure with louver grille.
        box(out,src,[6.0,rear+8.5,roof+.05],[21.5,rear+25.5,roof+4.2],'olive_edge','acrv_roof_generator_box')
        for y_gl in (rear+10.5, rear+14.0, rear+17.5, rear+21.0):
            box(out,src,[8.0,y_gl,roof+4.18],[19.5,y_gl+1.8,roof+4.45],'vent','acrv_generator_louver')
        # Left-flank strapped telescoping radio mast stowage tube & rear tow pintle (y >= -65.9).
        tube(out,src,[-(shoulder+1.2),rear+12,roof-5.8],[-(shoulder+1.2),30.0,roof-5.8],1.05,'equipment','acrv_mast_stowage_tube',8)
        # Round 23: Iconic 1V13/1V14 right-flank artillery coaxial cable reel drum, bolted side pannier & rear roof timber beam.
        tube(out,src,[shoulder+.4,rear+22.0,roof-5.8],[shoulder+2.6,rear+22.0,roof-5.8],3.0,'equipment','acrv_cable_reel_flange',10)
        tube(out,src,[shoulder+.9,rear+22.0,roof-5.8],[shoulder+2.1,rear+22.0,roof-5.8],2.1,'tyre','acrv_cable_reel_drum',10)
        box(out,src,[shoulder+.05,rear+32.0,roof-8.8],[shoulder+2.4,rear+56.0,roof-3.6],'olive_edge','acrv_side_stowage_pannier')
        tube(out,src,[-18.0,rear+3.2,roof+1.6],[18.0,rear+3.2,roof+1.6],1.55,'truck_crate_wood','acrv_unditching_log',8)
        for side in (-1,1):
            tube(out,src,[side*11.0-.4,rear+3.2,roof+1.6],[side*11.0+.4,rear+3.2,roof+1.6],1.72,'steel','acrv_log_strap',8)
        box(out,src,[-2.2,rear-.9,ground+2.0],[2.2,rear+.2,ground+5.0],'steel','acrv_rear_pintle')
        if master:
            # Master-only rear roof inspection deck clasps & muffler flange bolts.
            for x_rc in (-14.0,0.,14.0):
                box(out,src,[x_rc-1.2,rear+12.0,roof+.02],[x_rc+1.2,rear+13.8,roof+.48],'steel','acrv_hull_panel_clasp')
            for y_mb in (7.0,18.0,29.0):
                tube(out,src,[24.55,y_mb,roof+1.4],[24.9,y_mb,roof+1.4],.26,'steel','acrv_muffler_bolt',6)
    if kind=='bradley':
        # Early Bradley: tall slab-sided troop compartment, shallow running
        # gear, two ports per side and two on the rear ramp, without later ERA.
        # Working if the early M2's six ports remain on the original hull owner.
        for side in (-1,1):
            for i in range(2):
                y=rear+19+i*(front-rear)*.19
                tube(out,src,[side*(shoulder-.1),y,roof-7],
                     [side*(shoulder+.35),y,roof-7],.8,'steel','bradley_firing_port',10)
                x0,x1=sorted((side*(shoulder-.1),side*(shoulder+.3)))
                box(out,src,[x0,y-1.5,roof-3.8],[x1,y+1.5,roof-2.5],
                    'optic','bradley_troop_periscope')
            if master:
                # Iconic Bradley spaced-laminate side armor panel seams & bolt arrays.
                for y_rib in (rear+10, rear+32, rear+54, rear+76):
                    tube(out,src,[side*(shoulder+.02),y_rib,tracktop+.8],[side*(shoulder+.02),y_rib,roof-1.0],.28,'olive_edge','bradley_side_armor_seam',6)
                for j_b in range(8):
                    yb = rear + 12 + j_b * (front - rear - 34) / 7
                    for zb in (tracktop+2.2, roof-2.0):
                        tube(out,src,[side*(shoulder-.05),yb,zb],[side*(shoulder+.26),yb,zb],.26,'steel','bradley_side_armor_bolt',6)
            x=side*half*.46
            tube(out,src,[x,rear-.25,roof-7],[x,rear-.65,roof-7],
                 .8,'steel','bradley_rear_firing_port',10)
            box(out,src,[x-1.5,rear-.45,roof-3.8],[x+1.5,rear-.21,roof-2.5],
                'optic','bradley_rear_periscope')
        box(out,src,[-width*.48,rear+9,roof+.08],[width*.48,rear+30,roof+.55],
            'hatch','bradley_troop_roof_hatch')
        # Front-right engine intake, opposite the driver's hatch; the folded
        # swim trim vane follows the two-slope bow rather than a tank glacis.
        box(out,src,[width*.27,fy-4,roof+.4],[width*.65,fy+9,roof+3.2],
            'olive_edge','bradley_raised_engine_intake')
        for j in range(5):
            y=fy-2+j*2
            box(out,src,[width*.30,y,roof+3.21],[width*.62,y+1.1,roof+3.45],
                'vent','bradley_intake_louvre')
        slope_start=front-(front-rear)*.25
        for y0,y1 in ((front-21,front-12),(front-11.6,front-7)):
            z0=roof+(nose-roof)*(y0-slope_start)/(front-slope_start)+.22
            z1=roof+(nose-roof)*(y1-slope_start)/(front-slope_start)+.22
            emit(out,src,[[-width*.67,y0,z0],[width*.67,y0,z0],
                          [width*.67,y1,z1],[-width*.67,y1,z1]],
                 'olive_edge','bradley_folded_trim_vane')
        # Real 3D trim-vane stiffener ribs, fold actuators, headlight cages & rear ramp lamps.
        for x_tr in (-width*.48, 0., width*.48):
            za=roof+(nose-roof)*(front-21-slope_start)/(front-slope_start)+.55
            zb=roof+(nose-roof)*(front-7-slope_start)/(front-slope_start)+.55
            tube(out,src,[x_tr,front-21,za],[x_tr,front-7,zb],.34,'olive_edge','bradley_trim_vane_rib',6)
        for side in (-1,1):
            xx_h=side*width*.70
            tube(out,src,[xx_h-width*.048,front-5,nose+3.0],[xx_h+width*.048,front-5,nose+3.0],.26,'steel','bradley_headlight_cage',6)
            tube(out,src,[xx_h-width*.048,front-5,nose+1.5],[xx_h+width*.048,front-5,nose+1.5],.22,'steel','bradley_headlight_cage',6)
            box(out,src,[min(side*(shoulder-.6),side*(shoulder-3.6)),rear-.42,roof-3.2],[max(side*(shoulder-.6),side*(shoulder-3.6)),rear+.1,roof-1.2],'steel','bradley_rear_lamp_housing')
            box(out,src,[min(side*(shoulder-1.0),side*(shoulder-3.2)),rear-.50,roof-2.8],[max(side*(shoulder-1.0),side*(shoulder-3.2)),rear-.38,roof-1.6],'lamp','bradley_rear_tail_lamp')
            # Round 23: Bradley lower rubber track-skirt edge strip below the spaced side hull.
            xs0, xs1 = sorted((side*(width-.90), side*(width-.08)))
            box(out,src,[xs0,rear+2.0,tracktop-2.1],[xs1,front-2.0,tracktop+.35],'tyre','bradley_lower_track_skirt')
        # Spare track links bolted across the lower front glacis.
        for x_sp in (-9.5, 9.5):
            z_sp = roof + (nose - roof) * (front - 5.2 - slope_start) / (front - slope_start) + .25
            box(out,src,[x_sp-2.8,front-6.5,z_sp],[x_sp+2.8,front-3.6,z_sp+1.05],'track','bradley_spare_track_link')
        for z_br in (ground+9, ground+16):
            box(out,src,[-half*.66,rear-.38,z_br],[half*.66,rear-.18,z_br+.75],'olive_edge','bradley_ramp_rib')
        # Iconic M2 Bradley inset personnel door on left half of rear ramp + driver's 3 periscope hoods.
        box(out,src,[-half*.70,rear-.52,ground+6.5],[-half*.08,rear-.18,roof-5.5],'olive_edge','bradley_ramp_personnel_door')
        box(out,src,[-half*.20,rear-.64,ground+12.0],[-half*.12,rear-.48,ground+16.0],'steel','bradley_ramp_door_handle')
        for dx_bd in (-2.5, 0., 2.5):
            px_bd = -width*.40 + dx_bd; py_bd = fy + 1.2
            box(out,src,[px_bd-.85,py_bd-.75,roof+.05],[px_bd+.85,py_bd+.75,roof+1.25],'olive_edge','bradley_driver_periscope_hood')
            box(out,src,[px_bd-.60,py_bd+.68,roof+.32],[px_bd+.60,py_bd+.86,roof+.98],'optic','bradley_driver_periscope_glass')
    running_gear(out,src,width,rear+1,front-1,ground,tracktop-.9,
                 5 if kind=='m113' else 7 if kind=='acrv' else 6,master,wheel_radius)


def cupola_gun(out,src,x,y,z,end,master):
    tube(out,src,[x,y,z],[x,y,z+4],.65,'steel','machinegun_pedestal',12)
    box(out,src,[x-1.1,y-2,z+3],[x+1.1,y+4,z+5],'equipment','machinegun_receiver')
    tube(out,src,[x,y+4,z+4.2],[x,end,z+4.2],.40,'steel','machinegun_barrel',12)
    # Round 23: Perforated cooling sleeve, conical flash hider & twin rear spade grips.
    tube(out,src,[x,y+4.0,z+4.2],[x,min(end-1.5,y+8.5),z+4.2],.68,'equipment','machinegun_barrel_jacket',8)
    tube(out,src,[x,end-1.4,z+4.2],[x,end+.6,z+4.2],.42,'steel','machinegun_flash_hider',8,tip=.64)
    for dx_g in (-.72, .72):
        tube(out,src,[x+dx_g,y-2.9,z+3.1],[x+dx_g,y-2.9,z+4.8],.22,'steel','machinegun_spade_grip',6)
    box(out,src,[x-3,y,z+3],[x-1.2,y+3,z+5],'equipment','machinegun_ammunition_box')


def turret(out,src,kind,master):
    # All dimensions come from the intact turret group, never hull scaling.
    if kind=='bradley':
        # Compact two-man turret with a narrowed gun face and rear bustle.
        # The old near-hull-width cuboid obscured the Bradley's IFV identity.
        tube(out,src,[0,-4,9.55],[0,-4,11.1],17,'steel','bradley_turret_race',32)
        lower=[[-20,-31,10],[18,-31,10],[21,-15,10],[18,13,10],[9,25,10],[-12,25,10],[-22,8,10],[-23,-15,10]]
        upper=[[-17,-27,22],[15,-27,22],[18,-13,23],[15,8,22],[8,19,18.5],[-10,19,18.5],[-18,6,22],[-19,-13,23]]
        solid(out,src,[lower,upper],'olive','bradley_angular_turret')
        solid(out,src,[[[-6.2,14,16.2],[6.2,14,16.2],[6.2,14,23.2],[-6.2,14,23.2]],
                       [[-4.6,27,17.2],[4.6,27,17.2],[4.6,27,22.4],[-4.6,27,22.4]]],
              'olive_edge','bradley_gun_mantlet')
        for x,y,r in ((-9,-13,4.7),(9,-15,4.2)):
            tube(out,src,[x,y,22.0],[x,y,23.6],r+.45,'olive_edge','bradley_seated_hatch_collar',24)
            hatch(out,src,x,y,23.6,r,master,'commander_hatch' if x<0 else 'gunner_hatch')
        # TM 9-2350-252-10-2: eight commander vision blocks and two gunner
        # blocks. Raised coamings and outward-facing glass replace a bare roof.
        # Working if all ten housings seat into the turret without hiding hatches.
        for cx,cy,radius,angles,role in ((-9,-13,6.5,range(8),'commander'),
                                        (9,-15,5.9,(1,3),'gunner')):
            for step in angles:
                a=step*math.tau/8;dx,dy=math.cos(a),math.sin(a)
                def point(u,v,z):return [cx+dx*(radius+v)-dy*u,cy+dy*(radius+v)+dx*u,z]
                solid(out,src,[[point(u,v,z) for u,v in ((-1.35,-.65),(1.35,-.65),(1.35,.65),(-1.35,.65))]
                               for z in (22.1,24.4)],'olive_edge','bradley_'+role+'_vision_coaming')
                # Glass stands .04 off the coaming face, like building glazing;
                # .015 was too close to separate in depth at range.
                emit(out,src,[point(-1.03,.69,23.15),point(1.03,.69,23.15),
                              point(1.03,.69,24.03),point(-1.03,.69,24.03)],
                     'optic','bradley_'+role+'_vision_glass')
        # Large raised twin TOW box on the left cheek, with recessed mouths,
        # hinge brackets and a folded lid, rather than two dots in a slab.
        # Chamfered enclosure and projecting face plate protect the two bores.
        section=[(-34,16),(-25,16),(-24,17),(-24,26.5),(-25,27.5),(-34,27.5),(-35,26.5),(-35,17)]
        solid(out,src,[[[x,y,z] for x,z in section] for y in (-20,17)],'equipment','tow_launcher_housing')
        for z in (18.8,24.2):
            tube(out,src,[-29.5,17,z],[-29.5,18,z],2.2,'steel','tow_launcher_rim',12)
            tube(out,src,[-29.5,17.98,z],[-29.5,18.01,z],1.7,'vent','tow_launcher_tube',12)
        box(out,src,[-35.3,-18,27.5],[-23.7,17,28.2],'olive_edge','bradley_tow_lid')
        for y in (-16,11):
            box(out,src,[-35.4,y,18.0],[-34.8,y+1.2,25.8],'olive_edge','bradley_tow_case_rib')
        for y in (-13,8):
            tube(out,src,[-24,y,19.5],[-19,y,19.5],1.7,'steel','bradley_tow_pivot',12)
        tube(out,src,[-22.5,2,13.5],[-25.5,2,18.2],.75,'steel','bradley_tow_actuator',8)
        tube(out,src,[3.4,24.5,19.6],[3.4,28.5,19.6],.48,'steel','bradley_coax_port',8)
        box(out,src,[7,1,21.6],[15,11,25.7],'equipment','bradley_sight_housing')
        box(out,src,[8,10.95,22.7],[14,11.2,24.9],'optic','turret_sight')
        box(out,src,[6.6,.8,25.7],[15.4,12,26.2],'olive_edge','bradley_sight_armoured_brow')
        for side in (-1,1):
            for y in (-26,-12):
                x=side*18
                tube(out,src,[x,y,18],[x,y,24],.35,'steel','bradley_bustle_stay',6)
            tube(out,src,[side*18,-26,24],[side*18,-12,24],.35,'steel','bradley_bustle_rail',6)
        # Complete 3-sided Bradley rear turret bustle basket rear rail + twin whip antennas (z <= 31.6).
        tube(out,src,[-18,-26,24],[18,-26,24],.35,'steel','bradley_bustle_rail',6)
        # Round 23: Bradley rear bustle roof stowage pack, rolled canvas tarp (seated cleanly
        # ON TOP of the rear turret roof z=22.0 inside the bustle rails) + external rear bustle bin!
        box(out,src,[-14.5,-25.6,21.9],[-1.5,-21.4,25.2],'equipment','bradley_bustle_pack')
        tube(out,src,[1.0,-23.5,23.6],[14.8,-23.5,23.6],1.68,'canvas','bradley_bustle_tarp',8 if master else 6)
        for xs_t in (4.4, 11.4):
            box(out,src,[xs_t-.38,-25.3,22.0],[xs_t+.38,-21.7,25.4],'steel','bradley_bustle_strap')
        box(out,src,[-13.5,-30.8,14.2],[12.5,-28.2,18.8],'equipment','bradley_rear_bustle_bin')
        for side in (-1,1):
            tube(out,src,[side*14.5,-24.5,22.0],[side*14.5,-24.5,31.5],.28,'steel','bradley_turret_antenna',6,tip=.14)
        for side in (-1,1):
            # 4-tube M257 forward smoke grenade launcher banks on armored cheek brackets.
            x_b0, x_b1 = sorted((side*15.2, side*20.4))
            box(out,src,[x_b0,10.2,13.6],[x_b1,12.2,15.6],'olive_edge','bradley_smoke_bracket')
            for i in range(4):
                x=side*(15.8+i*1.25)
                tube(out,src,[x,11.0,14.5],[x,14.6,18.4],.58,'steel','smoke_launcher',6)
        if master:
            # Master-only Bradley bustle struts, TOW latch clasps & sight brow fasteners.
            for x_b in (-12, 0, 12):
                tube(out,src,[x_b,-26,18.0],[x_b,-26,24.0],.30,'steel','bradley_bustle_rear_strut',6)
            for y_c in (-12, 6):
                box(out,src,[-35.6,y_c,26.8],[-34.8,y_c+2.2,28.1],'steel','bradley_tow_lid_clasp')
            for x_s in (7.8, 11.0, 14.2):
                tube(out,src,[x_s,11.4,26.2],[x_s,11.4,26.65],.24,'steel','bradley_sight_brow_bolt',6)
    elif kind.startswith('bmp'):
        bmp1=kind=='bmp1';w=36 if bmp1 else 23;cy=-39 if bmp1 else -26
        z0,z1=(19,36) if bmp1 else (12,23)
        rings=[]
        for z,scale in ((z0,1),(z1,.68)):
            rings.append([[w*scale*math.cos(j*math.tau/20),cy+w*.80*scale*math.sin(j*math.tau/20),z] for j in range(20)])
        solid(out,src,rings,'olive','bmp1_low_conical_turret' if bmp1 else 'bmp2_two_man_turret')
        hatch(out,src,-w*.28,cy-3,z1,w*.22,master,'commander_hatch')
        # Round 23: Sculpted cast gun mantlet shield, iconic Soviet OU-3GA2 IR searchlight,
        # turret cheek grab rails, and coaxial PKT barrel stub!
        if bmp1:
            box(out,src,[-7.5,cy+w*.64,z0+7.5],[7.5,cy+w*.86,z0+15.0],'olive_edge','bmp1_cast_mantlet')
            tube(out,src,[4.2,cy+w*.82,z0+11.5],[4.2,cy+w*.82+8.0,z0+11.5],.58,'steel','bmp1_coax_pkt',6)
            # OU-3GA2 IR searchlight drum & yoke arm on front-left commander cupola.
            tube(out,src,[-12.0,cy+6.5,z1-.1],[-12.0,cy+6.5,z1+2.8],.85,'steel','bmp_ir_yoke',6)
            tube(out,src,[-12.0,cy+5.2,z1+4.0],[-12.0,cy+9.8,z1+4.0],2.45,'olive_edge','bmp_ir_searchlight',10)
            tube(out,src,[-12.0,cy+9.75,z1+4.0],[-12.0,cy+10.1,z1+4.0],2.05,'optic','bmp_ir_lens',10)
            # Promote 4 TNPO-170 roof periscope hoods to runtime on BMP-1 (massive headroom).
            for a_deg in (-65, -25, 25, 65):
                ar = math.radians(a_deg)
                px = w * .50 * math.sin(ar)
                py = cy + w * .40 * math.cos(ar)
                box(out,src,[px-1.6,py-1.1,z1-.1],[px+1.6,py+1.1,z1+1.6],'olive_edge','bmp_turret_periscope_hood')
                box(out,src,[px-1.1,py+.98,z1+.32],[px+1.1,py+1.25,z1+1.22],'optic','bmp_turret_periscope_glass')
        else:
            hatch(out,src,w*.30,cy-2,z1,w*.21,master,'gunner_hatch')
            box(out,src,[-5.2,cy+w*.62,z0+4.8],[5.2,cy+w*.86,z0+10.2],'olive_edge','bmp2_gun_mantlet')
            tube(out,src,[2.9,cy+w*.82,z0+7.8],[2.9,cy+w*.82+5.5,z0+7.8],.40,'steel','bmp2_coax_pkt',6)
            # Iconic Soviet OU-3GA2 IR searchlight drum beside BMP-2 commander hatch (strictly z <= 27.6 <= 33).
            tube(out,src,[-8.2,cy+4.5,z1-.1],[-8.2,cy+4.5,z1+2.0],.62,'steel','bmp_ir_yoke',6)
            tube(out,src,[-8.2,cy+3.5,z1+3.1],[-8.2,cy+7.0,z1+3.1],1.75,'olive_edge','bmp_ir_searchlight',10 if master else 8)
            tube(out,src,[-8.2,cy+6.95,z1+3.1],[-8.2,cy+7.25,z1+3.1],1.42,'optic','bmp_ir_lens',10 if master else 8)
            # Iconic BMP-2 twin 3-tube 902V "Tucha" 81mm smoke-grenade banks seated on armored cheek plates!
            for side in (-1,1):
                x_p0, x_p1 = sorted((side*(w*.68), side*(w*.88)))
                box(out,src,[x_p0,cy+1.0,z0+4.2],[x_p1,cy+6.8,z0+6.6],'olive_edge','bmp2_smoke_cheek_plate')
                for i_sm in range(3):
                    x_sm = side * (w * .74 + i_sm * .9)
                    y_sm = cy + 6.0 - i_sm * 2.2
                    tube(out,src,[x_sm,y_sm,z0+5.0],[x_sm+side*2.6,y_sm+3.2,z0+8.2],.65,'steel','bmp2_smoke_launcher',6)
        # Turret side infantry grab handrails on both BMP-1 & BMP-2!
        for side in (-1,1):
            r_hr = w * .92
            p0 = [side*r_hr*.72, cy-w*.55, z0+5.5 if bmp1 else z0+4.0]
            p1 = [side*r_hr*.92, cy-w*.12, z0+5.5 if bmp1 else z0+4.0]
            tube(out,src,p0,p1,.36 if bmp1 else .26,'steel','bmp_turret_grab_rail',6)
            for p_end in (p0, p1):
                tube(out,src,[p_end[0]*.84,p_end[1],p_end[2]],p_end,.28 if bmp1 else .22,'steel','bmp_turret_rail_lug',6)
        if master:
            # Master-only BMP turret periscope hoods (BMP-2), hatch hinge lugs & lifting eyes.
            if not bmp1:
                for a_deg in (-65, -25, 25, 65):
                    ar = math.radians(a_deg)
                    px = w * .52 * math.sin(ar)
                    py = cy + w * .42 * math.cos(ar)
                    box(out,src,[px-1.6,py-1.1,z1-.1],[px+1.6,py+1.1,z1+1.5],'olive_edge','bmp_turret_periscope_hood')
                    box(out,src,[px-1.1,py+.95,z1+.3],[px+1.1,py+1.22,z1+1.15],'optic','bmp_turret_periscope_glass')
            for side in (-1,1):
                tube(out,src,[side*w*.74,cy-4,z0+5.5],[side*w*.80,cy-4,z0+7.2],.55,'steel','bmp_turret_lift_lug',6)
        box(out,src,[w*.35,cy+7,z1-2],[w*.61,cy+12,z1+.7],'optic','turret_sight')
    else:
        tube(out,src,[0,-15,14.95],[0,-15,16.15],15.8,'steel','acrv_cupola_race',20 if master else 14)
        solid(out,src,[[[-21,-31,16],[21,-31,16],[21,1,16],[-21,1,16]],
                       [[-15,-27,25],[15,-27,25],[15,-5,25],[-15,-5,25]]],'olive','acrv_observation_cupola')
        hatch(out,src,0,-17,25,6,False,'observation_hatch')
        for x in (-9,0,9):box(out,src,[x-2,-6,24],[x+2,-4,26],'optic','observation_periscope')
        # 3D raised optical rangefinder pod, glare brow & armored periscope hoods around the cupola
        # (kept well forward/clear of observation_hatch and machinegun_pedestal at (0,-12)).
        box(out,src,[-4.4,-8.4,24.8],[4.4,-3.8,27.2],'olive_edge','acrv_rangefinder_housing')
        for x_rf in (-2.2,2.2):
            box(out,src,[x_rf-1.35,-3.95,25.4],[x_rf+1.35,-3.45,26.5],'optic','acrv_rangefinder_optic')
        box(out,src,[-5.0,-8.6,27.15],[5.0,-2.9,27.75],'olive_edge','acrv_rangefinder_brow')
        for x_fp in (-9,9):
            box(out,src,[x_fp-2.5,-6.6,26.0],[x_fp+2.5,-3.2,26.65],'olive_edge','acrv_periscope_brow')
            for dx_c in (-2.5,2.05):
                box(out,src,[x_fp+dx_c,-6.5,24.4],[x_fp+dx_c+.45,-3.5,26.05],'olive_edge','acrv_periscope_cheek')
        for side in (-1,1):
            for y_sp in (-13.0,-21.0):
                box(out,src,[min(side*11.3,side*14.3),y_sp-1.8,24.8],
                    [max(side*11.3,side*14.3),y_sp+1.8,26.6],'olive_edge','acrv_cupola_periscope_hood')
                box(out,src,[min(side*14.25,side*14.52),y_sp-1.25,25.25],
                    [max(side*14.25,side*14.52),y_sp+1.25,26.15],'optic','acrv_cupola_periscope_glass')
            x_rp=side*7.5
            box(out,src,[x_rp-1.8,-26.5,24.8],[x_rp+1.8,-24.0,26.5],'olive_edge','acrv_cupola_periscope_hood')
            box(out,src,[x_rp-1.25,-26.72,25.25],[x_rp+1.25,-26.42,26.1],'optic','acrv_cupola_periscope_glass')
            # Round 23: Cupola flank tool/equipment boxes & rear turret bustle grab handrail.
            box(out,src,[min(side*16.2,side*19.4),-24.5,16.8],[max(side*16.2,side*19.4),-9.5,20.8],'equipment','acrv_cupola_side_box')
            tube(out,src,[side*13.0,-29.2,21.0],[side*13.0,-26.8,24.8],.34,'steel','acrv_cupola_rail_post',6)
        tube(out,src,[-13.0,-29.2,21.0],[13.0,-29.2,21.0],.36,'steel','acrv_cupola_rear_rail',6)
        if master:
            box(out,src,[-2.2,-23.4,25.0],[2.2,-22.2,25.9],'steel','acrv_hatch_hinge')
            # Master-only cupola bolt ring around the upper armored rim & rangefinder fasteners.
            for j_cb in range(12):
                ac=j_cb*math.tau/12
                bx,by=10.8*math.cos(ac),-16.0+8.8*math.sin(ac)
                tube(out,src,[bx,by,24.95],[bx,by,25.32],.32,'steel','acrv_cupola_ring_bolt',6)
            for x_rb in (-4.2,0.,4.2):
                tube(out,src,[x_rb,-3.5,27.72],[x_rb,-3.5,28.08],.26,'steel','acrv_rangefinder_bolt',6)


def bmp_launcher(out,src,bmp1,master):
    """Distinct rail/round and canister assemblies on the original ATGM owner.

    These are visual approximations inside the incumbent pose envelope, not
    physical dimensions or a change to missile type, aim or launch behaviour.
    Build after the turret's plan-view correction to keep round sections round.
    """
    a,b=([.7,-60,40],[3.8,-18.8,44.4]) if bmp1 else ([.6,-33.5,27.4],[1.4,-10.8,29.8])
    direction=[b[k]-a[k] for k in range(3)];length=math.sqrt(sum(v*v for v in direction))
    forward=[v/length for v in direction]
    across=[forward[1],-forward[0],0];n=math.hypot(*across[:2]);across=[v/n for v in across]
    up=[across[1]*forward[2],-across[0]*forward[2],across[0]*forward[1]-across[1]*forward[0]]
    def point(t,x=0,z=0):return [a[k]+t*direction[k]+x*across[k]+z*up[k] for k in range(3)]
    def prism(t0,t1,x0,x1,z0,z1,material,name):
        solid(out,src,[[point(t,x,z) for x,z in ((x0,z0),(x1,z0),(x1,z1),(x0,z1))]
                       for t in (t0,t1)],material,name)
    def round_part(stations,material,name):
        count=24 if master else 16
        solid(out,src,[[point(t,r*math.cos(j*math.tau/count),z+r*math.sin(j*math.tau/count))
                       for j in range(count)] for t,r,z in stations],material,name)
    if bmp1:
        # Open channel section, two supporting shoes and a cross-axis pivot.
        # A round rod cannot read as a launch rail, even with a baked highlight.
        prism(0,1,-1.25,1.25,-.65,-.10,'steel','sagger_launch_rail_web')
        for x0,x1 in ((-1.25,-.78),(.78,1.25)):
            prism(0,1,x0,x1,-.10,.62,'olive_edge','sagger_launch_rail_flange')
        for t in (.34,.66):
            q=point(t);box(out,src,[q[0]-1.4,q[1]-1.6,35.85],
                           [q[0]+1.4,q[1]+1.6,q[2]-.55],'equipment','sagger_rail_mount')
        tube(out,src,point(.48,-2,-.7),point(.48,2,-.7),1.05,'steel','sagger_rail_pivot',12)
        # Recognisable stepped warhead, narrow nose and four swept tail fins.
        round_part([(.18,.65,2.35),(.21,1.50,2.35),(.60,1.50,2.35),
                    (.70,1.72,2.35),(.81,1.90,2.35),(.90,1.35,2.35),
                    (.985,.24,2.35)],'equipment','sagger_missile_body')
        tube(out,src,point(.985,0,2.35),point(1.015,0,2.35),.18,'steel','sagger_nose_probe',8,tip=.08)
        round_part([(.19,.68,2.35),(.195,.68,2.35)],'vent','sagger_tail_aperture')
        for j in range(4):
            angle=math.pi*.25+j*math.pi*.5
            # Thin closed swept plates give real silhouettes from both sides.
            rings=[]
            for thickness in (-.16,.16):
                rings.append([point(t,r*math.cos(angle)+thickness*math.sin(angle),
                                    2.35+r*math.sin(angle)-thickness*math.cos(angle))
                              for t,r in ((.22,1.35),(.30,5.5),(.49,5.5),(.56,1.35))])
            solid(out,src,rings,'olive_edge','sagger_swept_fin')
        for t in (.23,.58):prism(t-.025,t+.025,-.65,.65,.4,1.2,'steel','sagger_rail_shoe')
    else:
        # Roof pedestal, trunnion and saddle are separate load-bearing forms.
        box(out,src,[-1.3,-25.6,22.85],[3.0,-21.4,23.6],'olive_edge','atgm_pedestal_foot')
        tube(out,src,[.85,-23.5,23.4],[.85,-23.5,26.4],1.0,'steel','atgm_launcher_support',16)
        tube(out,src,[-1.6,-23.5,26.3],[3.3,-23.5,26.3],.85,'steel','atgm_cradle_pivot',12)
        prism(.32,.57,-1.3,1.3,-2.1,-1.4,'equipment','atgm_launch_cradle')
        # Round 23: Iconic 9P135M Konkurs flared trumpet exhaust bell & side 9Sh119 optical guidance box!
        round_part([(0,2.28,0),(.13,1.70,0),(.96,1.70,0),(1,1.82,0)],'equipment','atgm_launch_canister')
        prism(.34,.66,-3.55,-1.85,-1.45,.85,'olive_edge','atgm_optical_guidance_box')
        prism(.655,.68,-3.20,-2.15,-1.05,.55,'optic','atgm_optical_guidance_lens')
        for t in (.20,.76):
            round_part([(t-.018,1.87,0),(t+.018,1.87,0)],'olive_edge','atgm_canister_clamp')
            prism(t-.025,t+.025,-.6,.6,-2.25,-1.45,'steel','atgm_clamp_foot')
        for t in (0,1):
            r_end = 2.38 if t == 0 else 1.94
            round_part([(t-.015,r_end,0),(t+.015,r_end,0)],'steel','atgm_canister_end_collar')
        # Recessed, closed protective end faces, not a second exposed rocket.
        round_part([(1.016,1.42,0),(1.018,1.42,0)],'vent','atgm_canister_end_seal')
        round_part([(-.018,1.88,0),(-.016,1.88,0)],'vent','atgm_canister_rear_seal')
        prism(.27,.43,1.7,2.15,-.5,.35,'olive_edge','atgm_canister_carry_handle')


def geometry(base,master=False):
    shape=base['shape_index'];groups=source_groups(base);out=[]
    profiles={129:(27.6,-48,51,-20,19,-6,'m113'),
              131:(27.6,-49,59,-20,9.7,-2,'bradley'),
              133:(45,-107.16,97.76,-27,19.6,12,'bmp1'),
              135:(27.2,-60.75,55.89,-18,11,8,'bmp2'),
              139:(30,-65,75,-20,15,4,'acrv')}
    if shape not in profiles:raise ValueError(f'Unsupported tracked carrier {shape}')
    # Keep source ceiling/ground planes. Correct width and length rather than
    # stretching wheels or expanding the original visibility/hit envelope.
    gear={129:(.48,6.15),131:(.48,5.65),133:(.66,9.8),135:(.56,5.8),139:(.66,None)}
    hull(out,groups[0],*profiles[shape],master,*gear[shape])
    hull_end=len(out)
    if shape==129:
        # Filled group is the elevated .50-calibre pose, no invented turret.
        tube(out,groups[1],[-12,9,20],[-12,9,26],1.2,'steel','commander_gun_mount',12)
        cupola_gun(out,groups[1],-12,9,26,29,master)
        # Round 23: Iconic M113A2 3-panel angled ACAV armored gun shield flanking the M2HB!
        for side in (-1,1):
            x_in = -12 + side * 1.45
            x_out = -12 + side * 6.8
            box(out,groups[1],[min(x_in,x_out),12.5,24.5],[max(x_in,x_out),13.3,31.6],'olive_edge','m113_acav_front_shield')
            # Angled side cheek wings sweeping back to protect the commander's shoulders.
            solid(out,groups[1],[
                [[x_out,12.5,24.5],[x_out+side*2.2,6.2,24.5],[x_out+side*2.2,6.2,31.2],[x_out,12.5,31.6]],
                [[x_out-side*.7,12.8,24.5],[x_out+side*1.5,6.4,24.5],[x_out+side*1.5,6.4,31.2],[x_out-side*.7,12.8,31.6]]
            ],'olive_edge','m113_acav_cheek_shield')
        box(out,groups[1],[-13.5,12.5,24.5],[-10.5,13.3,29.0],'olive_edge','m113_acav_lower_shield')
    elif shape==131:
        turret(out,groups[1],'bradley',master)
        cupola_gun(out,groups[2],-12,-3,26,19,master)
        tube(out,groups[3],[0,24,20],[0,62,20],1.1,'steel','25mm_autocannon',20)
        tube(out,groups[3],[0,62,20],[0,66,20],1.45,'vent','25mm_muzzle',16)
        # Round 23: M242 Bushmaster stepped barrel collar & tapered multi-baffle flash suppressor bands.
        tube(out,groups[3],[0,42,20],[0,46.5,20],1.34,'steel','bradley_barrel_mid_collar',10)
        tube(out,groups[3],[0,60.2,20],[0,62.4,20],1.58,'steel','bradley_muzzle_baffle_ring',10)
        tube(out,groups[3],[0,25,20],[0,33,20],1.8,'olive_edge','gun_mantlet_sleeve',16)
        tube(out,groups[3],[0,32,20],[0,36,20],1.38,'steel','bradley_gun_recoil_collar',16)
    elif shape in (133,135):
        kind='bmp1' if shape==133 else 'bmp2';turret(out,groups[2],kind,master)
        if shape==133:
            tube(out,groups[4],[0,-9,31],[0,72,31],2.1,'steel','73mm_low_pressure_gun',20)
            tube(out,groups[4],[0,72,31],[0,75,31],2.6,'vent','73mm_muzzle',16)
            # Round 23: Iconic chunky 73mm 2A28 Grom stepped breech shroud & concentric recoil sleeve.
            tube(out,groups[4],[0,-4,31],[0,18,31],3.45,'olive_edge','bmp1_grom_breech_shroud',14,tip=2.95)
            tube(out,groups[4],[0,18,31],[0,32,31],2.75,'steel','bmp1_grom_thermal_sleeve',14,tip=2.45)
            tube(out,groups[4],[0,56,31],[0,60,31],2.48,'steel','bmp1_grom_muzzle_collar',12)
        else:
            tube(out,groups[4],[0,-5,20],[0,47,20],.72,'steel','30mm_autocannon',20)
            tube(out,groups[4],[0,47,20],[0,50,20],1.05,'vent','30mm_muzzle_brake',16)
            # Round 23: Iconic 30mm 2A42 stepped barrel cradle, cooling rings & wide dual-baffle muzzle brake!
            tube(out,groups[4],[0,-2,20],[0,12,20],1.48,'olive_edge','bmp2_2a42_barrel_cradle',12 if master else 8,tip=1.18)
            tube(out,groups[4],[0,24,20],[0,27.5,20],1.05,'steel','bmp2_2a42_guide_collar',10 if master else 8)
            box(out,groups[4],[-1.55,46.0,18.8],[1.55,49.8,21.2],'steel','bmp2_2a42_baffle_brake')
            box(out,groups[4],[-1.65,47.3,19.2],[1.65,48.5,20.8],'vent','bmp2_2a42_baffle_slot')
    else:
        turret(out,groups[1],'acrv',master)
        cupola_gun(out,groups[2],0,-12,27,12,master)
    sx,sy={129:(.726,.773),131:(.726,.730),133:(.90,.94),135:(.85,.81),139:(1,1)}[shape]
    for tri in out[hull_end:]:
        for v in tri['vertices']:
            v[0]*=sx;v[1]*=sy
            if shape==131 and tri['component'] in ('tow_launcher_rim','tow_launcher_tube'):
                bore=18.8 if v[2]<21.5 else 24.2
                v[2]=bore+(v[2]-bore)*sx
            # Radial section of the main gun stays circular after narrowing.
            if shape in (131,133,135) and base['groups'][3 if shape==131 else 4]['offset'] in tri['source_groups']:
                bore={131:20,133:31,135:20}[shape]
                v[2]=bore+(v[2]-bore)*sx
    if shape in (133,135):bmp_launcher(out,groups[3],shape==133,master)
    return out
