"""Construction-scale second-pass details for the complete Tactical vehicle set.

This pass changes rendered triangles only. Original groups, poses, primitives,
lines, source bounds and gameplay metadata are immutable. Geometry is deliberately
alias-neutral for each source-equivalent wreck family and the two Hind states.
"""
from __future__ import annotations

import copy
import math


# Direct palette roles reuse the established bake shaders, with no new finishes.
FINISHES = {}


def _eye(out, src, centre, radius, material, name, axis='x'):
    """Forged closed towing/lifting eye with a genuine open centre."""
    from tools.build_pc_tactical_vehicles import emit
    x,y,z=centre;minor=radius*.22;rings=[]
    for i in range(9):
        t=i*math.tau/8;ring=[]
        for j in range(4):
            a=j*math.tau/4;radial=radius+minor*math.cos(a);axial=minor*math.sin(a)
            if axis=='x':ring.append([x+axial,y+radial*math.cos(t),z+radial*math.sin(t)])
            else:ring.append([x+radial*math.cos(t),y+axial,z+radial*math.sin(t)])
        rings.append(ring)
    for i,(a,b) in enumerate(zip(rings,rings[1:])):
        tm=(i+.5)*math.tau/8
        if axis=='x':local=[x,y+radius*math.cos(tm),z+radius*math.sin(tm)]
        else:local=[x+radius*math.cos(tm),y,z+radius*math.sin(tm)]
        for j in range(4):
            k=(j+1)%4
            emit(out,src,[a[j],a[k],b[k],b[j]],material,name,local)


def _tow_pair(out, src, halfwidth, y, z, radius=1.8, rear=False):
    from tools.build_pc_tactical_vehicles import box
    direction=-1 if rear else 1
    for side in (-1,1):
        x=side*halfwidth
        a,b=sorted((y-direction*radius*.65,y+direction*.45))
        box(out,src,[x-radius*.42,a,z-radius*.65],
            [x+radius*.42,b,z+radius*.65],'olive_edge','refine_tow_mount')
        _eye(out,src,[x,y+direction*radius*.8,z],radius,'steel','refine_forged_tow_eye')


def _component_bounds(model,names):
    from tools.build_pc_tactical_vehicles import bounds
    points=[v for t in model['triangles'] if t['component'] in names for v in t['vertices']]
    if not points:raise ValueError(f'Missing authored refinement anchor {names}')
    return bounds(points)


def _skin_z(model,names,x,y):
    """Top intersection with the actual finished triangle skin, not old scales."""
    hits=[]
    for tri in model['triangles']:
        if tri['component'] not in names:continue
        a,b,c=tri['vertices'];den=(b[1]-c[1])*(a[0]-c[0])+(c[0]-b[0])*(a[1]-c[1])
        if abs(den)<1e-9:continue
        u=((b[1]-c[1])*(x-c[0])+(c[0]-b[0])*(y-c[1]))/den
        v=((c[1]-a[1])*(x-c[0])+(a[0]-c[0])*(y-c[1]))/den;w=1-u-v
        if min(u,v,w)>=-1e-7:hits.append(u*a[2]+v*b[2]+w*c[2])
    if not hits:raise ValueError(f'Refinement anchor missed authored skin {names} at {x,y}')
    return max(hits)


def _skin_y(model,names,x,z,front=True):
    """Fore/aft intersection with the casting; None outside its silhouette."""
    hits=[]
    for tri in model['triangles']:
        if tri['component'] not in names:continue
        a,b,c=tri['vertices'];den=(b[2]-c[2])*(a[0]-c[0])+(c[0]-b[0])*(a[2]-c[2])
        if abs(den)<1e-9:continue
        u=((b[2]-c[2])*(x-c[0])+(c[0]-b[0])*(z-c[2]))/den
        v=((c[2]-a[2])*(x-c[0])+(a[0]-c[0])*(z-c[2]))/den;w=1-u-v
        if min(u,v,w)>=-1e-7:hits.append(u*a[1]+v*b[1]+w*c[1])
    return (max(hits) if front else min(hits)) if hits else None


def _seat_fittings(out,groups,model,anchor):
    """Seat existing assemblies on game skin, identically in baking masters.

    Move housings and apertures together, before fitting their guards. Supports
    retain each assembly's original owner; weapons and their aim stay fixed.
    """
    from tools.build_pc_tactical_vehicles import box,tube
    shape=model['shape_index'];s=.65 if shape==121 else 1
    def shift(names,axis,amount):
        for t in model['triangles']:
            if t['component'] in names:
                t['vertices']=[[v[k]+(amount if k==axis else 0) for k in range(3)] for v in t['vertices']]
    def stations(lo,hi):return (lo,(lo+hi)/2,hi)
    cast={115:'cast_turret_dome',117:'t64_compound_cast_turret',
          119:'t72_compound_cast_turret',121:'t80_compound_cast_turret',127:'m60_long_nose_cast_turret'}
    if shape in cast:
        skin={cast[shape]}
        if shape!=127:
            housing,lens=('infrared_searchlight_housing','infrared_searchlight_glass') if shape==115 else ('infrared_searchlight','infrared_lens')
            lo,hi=_component_bounds(anchor,{lens}).values()
            # Clear the complete aperture footprint, not only its centre ray.
            hits=[_skin_y(anchor,skin,x,z) for x in stations(lo[0],hi[0]) for z in stations(lo[2],hi[2])]
            delta=max(0,max(y for y in hits if y is not None)+.15*s-lo[1])
            shift({housing,lens},1,delta)
            a,b=_component_bounds(anchor,{housing}).values();x,z=(a[0]+b[0])/2,(a[2]+b[2])/2
            surface=_skin_y(anchor,skin,x,z);back=a[1]+delta
            if back>surface+.25*s:
                tube(out,groups[1],[x,surface-.2*s,z],[x,back+.2*s,z],.85*s,
                     'steel','refine_searchlight_mount_stem',6)
        optics=() if shape==115 else (('thermal_sight_housing','thermal_sight_aperture'),
              ('laser_rangefinder_housing','laser_rangefinder_aperture')) if shape==127 else (('gunner_day_sight','gunner_sight_aperture'),)
        for housing,lens in optics:
            lo,hi=_component_bounds(anchor,{lens}).values()
            top=max(_skin_z(anchor,skin,x,y) for x in stations(lo[0],hi[0]) for y in stations(lo[1],hi[1]))
            shift({housing,lens},2,max(0,top+.15*s-lo[2]))
        if shape in (117,119,121):
            lo,hi=_component_bounds(anchor,{'snorkel_stowage_tube'}).values()
            y,z=(lo[1]+hi[1])/2,(lo[2]+hi[2])/2;r=(hi[2]-lo[2])/2
            for x in (lo[0]*.52,hi[0]*.52):
                surface=_skin_y(anchor,skin,x,z,False)
                box(out,groups[1],[x-.55*s,min(y+r*.4,surface)-.2*s,z-.45*s],
                    [x+.55*s,max(y+r*.4,surface)+.2*s,z+.45*s],
                    'steel','refine_snorkel_stowage_stay')
                tube(out,groups[1],[x-.55*s,y,z],[x+.55*s,y,z],r+.18*s,
                     'olive_edge','refine_snorkel_retaining_band',8)
        if shape==127:
            # Lower end of the incumbent sloping M85 support, in its existing
            # narrowed turret coordinates. The gun itself is never translated.
            x,y=10*.72,12*.74;z=_skin_z(anchor,skin,x,y)
            tube(out,groups[3],[x,y,z-.2],[x,y,29.2],.8,'steel','refine_cupola_mount_foot',8)
    if shape in (129,131,139):
        part,skin={129:('commander_gun_mount',{'armoured_upper_hull_sloped_glacis'}),
                   131:('machinegun_pedestal',{'bradley_angular_turret'}),
                   139:('machinegun_pedestal',{'acrv_observation_cupola','observation_hatch'})}[shape]
        lo,hi=_component_bounds(anchor,{part}).values();x,y=(lo[0]+hi[0])/2,(lo[1]+hi[1])/2
        seat=_skin_z(anchor,skin,x,y)-.2
        for t in model['triangles']:
            if t['component']==part:
                t['vertices']=[[v[0],v[1],seat if abs(v[2]-lo[2])<1e-7 else v[2]] for v in t['vertices']]


def _guard_component(out,src,model,names,scale=1):
    from tools.build_pc_tactical_vehicles import tube
    b=_component_bounds(model,names);lo,hi=b['min'],b['max'];r=.3*scale
    x0,x1=lo[0]-r*1.8,hi[0]+r*1.8;y=hi[1]+r*1.4
    z0,z1=lo[2]+r,hi[2]+r*1.8
    for a,c in (([x0,y,z0],[x0,y,z1]),([x0,y,z1],[x1,y,z1]),([x1,y,z1],[x1,y,z0])):
        tube(out,src,a,c,r,'steel','refine_optical_housing_guard',6)


def _service_hardware(out,src,model,casework=False,frame=True):
    """Fit service hardware to existing solids, without new vehicle systems."""
    from tools.build_pc_tactical_vehicles import tube,box,bounds
    from tools.build_pc_modern_assets import MATERIALS
    if casework:
        # Each authored box is a closed twelve-triangle solid. Keep individual
        # lids separate: an aggregate bound would bridge unrelated side bins.
        for name in ('fender_stowage','long_fender_toolbox'):
            triangles=[t for t in model['triangles'] if t['component']==name]
            if len(triangles)%12:raise ValueError('Service case is not a closed box: '+name)
            for start in range(0,len(triangles),12):
                points=[v for t in triangles[start:start+12] for v in t['vertices']]
                lo,hi=bounds(points).values()
                if any(not all(abs(v[k]-lo[k])<1e-6 or abs(v[k]-hi[k])<1e-6 for k in range(3)) for v in points):
                    raise ValueError('Service case lost its rectangular anchor')
                box(out,src,[lo[0]+.12,lo[1]+.2,hi[2]+.04],
                    [hi[0]-.12,hi[1]-.2,hi[2]+.40],'olive_edge','refine_service_case_lid')
                width=hi[0]-lo[0];middle=(hi[0]+lo[0])/2
                for x in (lo[0]+width*.25,lo[0]+width*.75):
                    tube(out,src,[x-width*.08,lo[1]+.08,hi[2]+.03],
                         [x+width*.08,lo[1]+.08,hi[2]+.03],.22,'steel','refine_service_case_hinge',6)
                box(out,src,[middle-width*.07,hi[1]-.12,hi[2]-.85],
                    [middle+width*.07,hi[1]+.08,hi[2]+.25],'steel','refine_service_case_latch')
    grilles=[t for t in model['triangles'] if t['component']=='engine_deck_grille' or t['component'].startswith('engine_grille_')]
    if not grilles:raise ValueError('Missing authored engine grille anchor')
    lo,hi=bounds([v for t in grilles for v in t['vertices']]).values()
    # Painted raised slats over an actual dark bed read as open slots, rather
    # than dark bars lying on an uninterrupted green deck. Existing deck metal
    # supplies the M1 surround, keeping its complete model below the 8192 cap.
    for t in grilles:t['material']='olive_edge';t['color']=MATERIALS['olive_edge'][:]
    box(out,src,[lo[0],lo[1],lo[2]-.08],[hi[0],hi[1],lo[2]-.01],
        'vent','refine_recessed_engine_grille_bed')
    if frame:
        r=min(.45,(hi[2]-lo[2])*2)
        for a,b in (([lo[0]-r,lo[1]-r],[lo[0],hi[1]+r]),
                    ([hi[0],lo[1]-r],[hi[0]+r,hi[1]+r]),
                    ([lo[0],lo[1]-r],[hi[0],lo[1]]),
                    ([lo[0],hi[1]],[hi[0],hi[1]+r])):
            box(out,src,[*a,lo[2]-.02],[*b,hi[2]+.06],
                'olive_edge','refine_engine_grille_surround')


def _tank(out,groups,shape,model,master=False):
    from tools.build_pc_tactical_vehicles import box,tube
    hull_names={'lower_hull_boat','upper_hull_sloped_glacis','sloped_glacis'}
    hb=_component_bounds(model,hull_names);w=hb['max'][0];y=hb['max'][1]-.8
    z=_skin_z(model,hull_names,w*.57,y)
    r=1.3 if shape in (121,125) else 1.8
    _tow_pair(out,groups[0],w*.57,y,z,r)
    turret_names={115:'cast_turret_dome',117:'t64_compound_cast_turret',
                  119:'t72_compound_cast_turret',121:'t80_compound_cast_turret',
                  125:'angular_turret_cheeks',127:'m60_long_nose_cast_turret'}
    names={turret_names[shape]};tb=_component_bounds(model,names)
    x=tb['max'][0]*.50;y=tb['min'][1]+(tb['max'][1]-tb['min'][1])*.30
    r=1 if shape in (121,125) else 1.4
    for side in (-1,1):
        z=_skin_z(model,names,side*x,y)
        box(out,groups[1],[side*x-r*.65,y-r*.38,z-.3],
            [side*x+r*.65,y+r*.38,z+.4],'olive_edge','refine_turret_lifting_foot')
        _eye(out,groups[1],[side*x,y,z+r*.7],r,'olive_edge','refine_turret_lifting_eye','y')
    # Guard each model's existing sight or searchlight, rather than inventing
    # a different optical system or borrowing coordinates from another tank.
    optic={115:{'infrared_searchlight_housing'},125:{'gunner_sight_housing'},
           127:{'thermal_sight_housing'}}.get(shape,{'gunner_day_sight'})
    _guard_component(out,groups[1],model,optic,.7 if shape==121 else 1)
    if master and shape==125:
        # Round 28: Zero-runtime-cost master-only hero detail for 125 M1A1 Abrams
        # (all seated within 0.06..0.34u of armor surfaces for 100% 0.384u bake-cage capture).
        hull_g,tur_g=groups[0],groups[1]
        # 1. Turret bustle blow-off panel seam dividers, perimeter retaining bolts & rear hinge knuckles.
        for xb in (-11.0,0.0,11.0):
            for bx in (xb-4.2,xb+4.2):
                for by in (-35.0,-28.0,-21.0):
                    tube(out,tur_g,[bx,by,14.84],[bx,by,15.16],.24,'steel','refine_m1_blowoff_bolt',6)
            box(out,tur_g,[xb-1.8,-36.2,14.82],[xb+1.8,-35.4,15.16],'steel','refine_m1_blowoff_hinge')
        for x_seam in (-5.6,5.6):
            box(out,tur_g,[x_seam-.22,-36.0,14.84],[x_seam+.22,-20.0,15.10],'olive_edge','refine_m1_blowoff_seam')
        # 2. Twin turret flank louvered Combat Identification Panels (CIPs), fasteners & spare T156 track links.
        for side in (-1,1):
            x_in,x_out=sorted((side*25.28,side*25.58))
            # CIP frame & 4 horizontal thermal contrast louvers on rear turret side bin.
            box(out,tur_g,[x_in,-32.5,4.5],[x_out,-19.5,9.5],'olive_edge','refine_m1_cip_frame')
            for zl in (5.2,6.25,7.3,8.35):
                box(out,tur_g,[x_in,-31.5,zl],[x_out,-20.5,zl+.55],'equipment','refine_m1_cip_louver')
            for cy_b in (-32.1,-19.9):
                for cz_b in (4.85,9.15):
                    tube(out,tur_g,[side*25.28,cy_b,cz_b],[side*25.60,cy_b,cz_b],.22,'steel','refine_m1_cip_bolt',6)
            # Twin bolted spare T156 chevron track-pad links ahead of the CIP panel.
            for ys in (-17.2,-13.0):
                box(out,tur_g,[x_in,ys-1.6,4.8],[x_out,ys+1.6,9.2],'track','refine_m1_spare_track_link')
                box(out,tur_g,[x_in,ys-1.8,6.7],[x_out,ys+1.8,7.3],'steel','refine_m1_spare_track_pin')
            # Ballistic side-skirt hinge knuckles & lock bolts along upper skirt seams.
            for yk in (-54.0,-38.0,-22.0,-6.0,10.0,26.0,42.0,56.0):
                xk0,xk1=sorted((side*30.98,side*31.30))
                box(out,hull_g,[xk0,yk-1.1,-2.7],[xk1,yk+1.1,-1.85],'steel','refine_m1_skirt_hinge')
            # Front tow-shackle forged retaining cross-pins.
            tube(out,hull_g,[side*13.6,69.6,-10.2],[side*17.2,69.6,-10.2],.32,'steel','refine_m1_tow_shackle_pin',6)
        # 3. Bustle rack cross-laced cargo straps & ammo-can clasps/handles.
        for x_can in (5.0,13.5):
            box(out,tur_g,[x_can-2.8,-43.38,6.9],[x_can+2.8,-43.06,7.45],'steel','refine_m1_ammo_can_lid')
            box(out,tur_g,[x_can-.65,-43.42,5.6],[x_can+.65,-43.06,6.8],'steel','refine_m1_ammo_can_clasp')
            box(out,tur_g,[x_can-1.4,-41.4,7.38],[x_can+1.4,-40.6,7.70],'steel','refine_m1_ammo_can_handle')
        for xs in (-11.5,-8.5):
            tube(out,tur_g,[xs-.22,-41.4,6.4],[xs+.22,-41.4,6.4],2.46,'olive_edge','refine_m1_bustle_webbing',8)
        # 4. Rear turbine engine-deck armored access hatch handles & corner fasteners.
        for xh in (-16.0,0.0,16.0):
            box(out,hull_g,[xh-2.2,-37.4,-2.62],[xh+2.2,-36.5,-2.30],'steel','refine_m1_deck_handle')
        for xf in (-24.0,-12.0,12.0,24.0):
            for yf in (-61.5,-36.5):
                tube(out,hull_g,[xf,yf,-2.62],[xf,yf,-2.32],.24,'steel','refine_m1_deck_bolt',6)
    elif master and shape in (115,117,119,121):
        # Round 29: Zero-runtime-cost master-only hero detail for Soviet MBTs (115/117/119/121),
        # seated strictly 0.06..0.34u proud of runtime skin surfaces for 100% 0.384u bake-cage capture.
        hull_g,tur_g=groups[0],groups[1]
        s=.65 if shape==121 else 1.0
        # 1. Cast-turret rear lifting lugs, casting weld collar beads & cupola periscope guard ribs.
        t_rx=(tb['max'][0]-tb['min'][0])*.5;t_y0,t_y1=tb['min'][1],tb['max'][1];t_z1=tb['max'][2]
        for side in (-1,1):
            lx=side*t_rx*.60;ly=t_y0+(t_y1-t_y0)*.18
            lz=_skin_z(model,names,lx,ly)
            box(out,tur_g,[lx-.85*s,ly-.55*s,lz-.05],[lx+.85*s,ly+.55*s,lz+.30],'olive_edge','refine_mbt_turret_rear_lug')
            tube(out,tur_g,[lx-.65*s,ly,lz+.16],[lx+.65*s,ly,lz+.16],.16,'steel','refine_mbt_turret_rear_lug_pin',6)
        # Turret crown casting/weld collar bead around perimeter of cast roof.
        for j_w in range(10):
            a0=j_w*math.tau/10;a1=(j_w+1)*math.tau/10
            cx0=t_rx*.68*math.cos(a0);cy0=(t_y0+t_y1)*.5+(t_y1-t_y0)*.34*math.sin(a0)
            cx1=t_rx*.68*math.cos(a1);cy1=(t_y0+t_y1)*.5+(t_y1-t_y0)*.34*math.sin(a1)
            cz0=_skin_z(model,names,cx0,cy0);cz1=_skin_z(model,names,cx1,cy1)
            tube(out,tur_g,[cx0,cy0,cz0+.16],[cx1,cy1,cz1+.16],.16,'olive_edge','refine_mbt_turret_weld_bead',6)
        cb=_component_bounds(model,{'commander_cupola'})
        ccx=(cb['min'][0]+cb['max'][0])*.5;ccy=(cb['min'][1]+cb['max'][1])*.5
        ccr=(cb['max'][0]-cb['min'][0])*.5;ccz0,ccz1=cb['min'][2],cb['max'][2]
        for j_c in range(8):
            ac=j_c*math.tau/8
            rx=ccx+(ccr+.12)*math.cos(ac);ry=ccy+(ccr+.12)*math.sin(ac)
            tube(out,tur_g,[rx,ry,ccz0+.4*s],[rx,ry,ccz1-.3*s],.18,'olive_edge','refine_mbt_cupola_rib',6)
            tube(out,tur_g,[ccx+(ccr+.16)*math.cos(ac+.39),ccy+(ccr+.16)*math.sin(ac+.39),ccz0+.22],
                 [ccx+(ccr+.16)*math.cos(ac+.39),ccy+(ccr+.16)*math.sin(ac+.39),ccz0+.52],.18,'steel','refine_mbt_cupola_bolt',6)
        # 2. Glacis splash-board bolt rows, front tow-hook cross-pins & driver periscope brow guards.
        splash_name='t62_glacis_splash_guard' if shape==115 else 'glacis_v_splash_guard'
        spb=_component_bounds(model,{splash_name})
        spx=spb['max'][0];spy_rear,spy_front=spb['min'][1],spb['max'][1]
        for side in (-1,1):
            for frac in (.14,.36,.58,.80,.95):
                bx=side*spx*frac;by=spy_front-(spy_front-spy_rear)*frac
                bz=_skin_z(model,hull_names,bx,by)
                tube(out,hull_g,[bx,by,bz+.08],[bx,by,bz+.32],.22,'steel','refine_mbt_splash_bolt',6)
            # Front tow-hook retaining cross-pin seated on forged tow mount.
            tx=w*.57*side;ty=hb['max'][1]-.35;tz=_skin_z(model,hull_names,tx,hb['max'][1]-.8)
            tube(out,hull_g,[tx-1.6*s,ty,tz+.12],[tx+1.6*s,ty,tz+.12],.26,'steel','refine_mbt_tow_pin',6)
        dph_name='t62_driver_periscope_hood' if shape==115 else 'driver_periscope_hood'
        dpb=_component_bounds(model,{dph_name})
        box(out,hull_g,[dpb['min'][0]-.15,dpb['min'][1]-.1,dpb['max'][2]-.04],
            [dpb['max'][0]+.15,dpb['max'][1]+.24,dpb['max'][2]+.28],'olive_edge','refine_mbt_driver_brow')
        for dx_r in (dpb['min'][0]+.6*s,dpb['max'][0]-.6*s):
            tube(out,hull_g,[dx_r,dpb['min'][1]+.5*s,dpb['max'][2]+.02],
                 [dx_r,dpb['min'][1]+.5*s,dpb['max'][2]+.30],.18,'steel','refine_mbt_driver_brow_bolt',6)
        # 3. Engine-deck radiator grille hinge latches, fuel-drum straps / braided fuel-line conduits
        #    and glacis/skirt armor mounting brackets (Kontakt-1 style brackets on T-64/T-72/T-80).
        gb=_component_bounds(model,{'engine_grille_0','engine_grille_13'} if shape==115 else {'engine_deck_grille'})
        gx0,gx1,gy0,gy1,gz=gb['min'][0],gb['max'][0],gb['min'][1],gb['max'][1],gb['max'][2]
        for side in (-1,1):
            for fy in (gy0+(gy1-gy0)*.20,gy0+(gy1-gy0)*.50,gy0+(gy1-gy0)*.80):
                xh=side*(gx1+.22)
                box(out,hull_g,[xh-.75*s,fy-.85*s,gz-.12],[xh+.75*s,fy+.85*s,gz+.24],'steel','refine_mbt_grille_hinge')
            # Braided external fuel-line conduit running along engine-deck outer rail.
            cx=side*(gx1+2.1*s)
            tube(out,hull_g,[cx,gy0+.5*s,gz-.04],[cx,gy1-.5*s,gz-.04],.24,'steel','refine_mbt_fuel_conduit',6)
            for clamp_y in (gy0+5*s,(gy0+gy1)*.5,gy1-5*s):
                box(out,hull_g,[cx-.55*s,clamp_y-.45*s,gz-.14],[cx+.55*s,clamp_y+.45*s,gz+.22],'olive_edge','refine_mbt_conduit_clamp')
        for xl in (-gx1*.55,0.0,gx1*.55):
            box(out,hull_g,[xl-1.1*s,gy0-.45*s,gz-.10],[xl+1.1*s,gy0+.35*s,gz+.24],'steel','refine_mbt_grille_latch')
        if shape==115:
            # T-62 external rear 200L fuel drum filler caps & strap turnbuckle bosses.
            for x_d in (-23.0,23.0):
                tube(out,hull_g,[x_d,-91.0,12.15],[x_d,-91.0,12.48],1.35,'steel','refine_mbt_drum_cap',10)
                for dx_s in (-8.0,8.0):
                    box(out,hull_g,[x_d+dx_s-.75,-98.52,4.4],[x_d+dx_s+.75,-98.18,5.8],'steel','refine_mbt_drum_buckle')
        else:
            # T-64 / T-72 / T-80 glacis Kontakt-1 ERA mounting stud rows & fender/skirt fastener bolts.
            fb=_component_bounds(model,{'track_fender'})
            fx=fb['max'][0];fz_top=fb['max'][2]
            for side in (-1,1):
                for yf in range(int(fb['min'][1]+10*s),int(fb['max'][1]-10*s),max(10,int(18*s))):
                    xf0,xf1=sorted((side*(fx-.35*s),side*(fx+.26)))
                    box(out,hull_g,[xf0,yf-.85*s,fz_top-.35],[xf1,yf+.85*s,fz_top+.22],'steel','refine_mbt_fender_bolt')
                # Glacis ERA corner bracket studs seated cleanly inside glacis bounds.
                for j_e in range(3):
                    ey=spy_front+(hb['max'][1]-spy_front)*(.22+j_e*.26)
                    for ex_f in (.25,.60):
                        ex=side*w*ex_f
                        ez=_skin_z(model,hull_names,ex,ey)
                        box(out,hull_g,[ex-.95*s,ey-.75*s,ez+.04],[ex+.95*s,ey+.75*s,ez+.30],'olive_edge','refine_mbt_era_bracket')
                        tube(out,hull_g,[ex,ey,ez+.10],[ex,ey,ez+.34],.20,'steel','refine_mbt_era_bolt',6)
    elif master and shape==127:
        # Round 31: Zero-runtime-cost master-only hero relief for 127 M60A3 (<=0.34u proud for 0.384u bake cage).
        hull_g,tur_g=groups[0],groups[1]
        # 1. Rear cast-turret lifting lugs & cross-pins seated on m60_long_nose_cast_turret.
        for side in (-1,1):
            lx=side*22.0;ly=-22.0
            lz=_skin_z(model,names,lx,ly)
            box(out,tur_g,[lx-.95,ly-.65,lz-.04],[lx+.95,ly+.65,lz+.30],'olive_edge','refine_m60_turret_rear_lug')
            tube(out,tur_g,[lx-.75,ly,lz+.16],[lx+.75,ly,lz+.16],.18,'steel','refine_m60_turret_rear_lug_pin',6)
        # 2. Mantlet canvas-cover steel fastener strips & perimeter bolts around mantlet_canvas_collar.
        mcb=_component_bounds(model,{'mantlet_canvas_collar'})
        for z_strip in (mcb['min'][2]+.35,mcb['max'][2]-.35):
            box(out,tur_g,[mcb['min'][0]-.12,mcb['min'][1]+.4,z_strip-.28],
                [mcb['max'][0]+.12,mcb['min'][1]+1.25,z_strip+.28],'steel','refine_m60_mantlet_fastener_strip')
            for xb in (-3.2,0.0,3.2):
                tube(out,tur_g,[xb,mcb['min'][1]+.82,z_strip],[xb,mcb['min'][1]+.82,z_strip+(.30 if z_strip>16 else -.30)],.20,'steel','refine_m60_mantlet_bolt',6)
        for side in (-1,1):
            x_s=mcb['max'][0] if side>0 else mcb['min'][0]
            box(out,tur_g,[x_s-side*.04,mcb['min'][1]+.4,mcb['min'][2]+.6],
                [x_s+side*.26,mcb['min'][1]+1.25,mcb['max'][2]-.6],'steel','refine_m60_mantlet_fastener_strip')
        # 3. M19 commander cupola periscope brow ribs & base flange bolts.
        cb=_component_bounds(model,{'m19_commander_cupola'})
        ccx=(cb['min'][0]+cb['max'][0])*.5;ccy=(cb['min'][1]+cb['max'][1])*.5
        ccr=(cb['max'][0]-cb['min'][0])*.5
        for j_c in range(6):
            ac=j_c*math.tau/6
            rx=ccx+(ccr+.12)*math.cos(ac);ry=ccy+(ccr+.12)*math.sin(ac)
            tube(out,tur_g,[rx,ry,30.6],[rx,ry,32.5],.18,'olive_edge','refine_m60_cupola_brow_rib',6)
            bx=ccx+(ccr+.18)*math.cos(ac+.52);by=ccy+(ccr+.18)*math.sin(ac+.52)
            tube(out,tur_g,[bx,by,24.1],[bx,by,24.55],.20,'steel','refine_m60_cupola_bolt',6)
        # 4. Engine-deck louver hinge latches, glacis splash bolts & front forged tow-shackle cross-pins.
        gb=_component_bounds(model,{'engine_deck_grille'})
        for side in (-1,1):
            for fy in (gb['min'][1]+5.0,(gb['min'][1]+gb['max'][1])*.5,gb['max'][1]-5.0):
                xh=side*(gb['max'][0]+.24)
                box(out,hull_g,[xh-.80,fy-.85,gb['max'][2]-.12],[xh+.80,fy+.85,gb['max'][2]+.24],'steel','refine_m60_grille_hinge')
            tx=w*.57*side;ty=hb['max'][1]-.35;tz=_skin_z(model,hull_names,tx,hb['max'][1]-.8)
            tube(out,hull_g,[tx-1.8,ty,tz+.12],[tx+1.8,ty,tz+.12],.26,'steel','refine_m60_tow_pin',6)
        for xl in (-14.0,0.0,14.0):
            box(out,hull_g,[xl-1.1,gb['min'][1]-.45,gb['max'][2]-.10],[xl+1.1,gb['min'][1]+.35,gb['max'][2]+.24],'steel','refine_m60_grille_latch')
        gsb=_component_bounds(model,{'glacis_splash_strip'})
        for xs in (-20.0,-10.0,0.0,10.0,20.0):
            tube(out,hull_g,[xs,(gsb['min'][1]+gsb['max'][1])*.5,gsb['max'][2]-.04],
                 [xs,(gsb['min'][1]+gsb['max'][1])*.5,gsb['max'][2]+.28],.22,'steel','refine_m60_splash_bolt',6)
        # 5. Bustle rack tarp strap buckles & wooden stowage-crate clasp latches.
        tsb=_component_bounds(model,{'m60_bustle_tarp_strap'})
        box(out,tur_g,[tsb['min'][0]-.18,tsb['min'][1]-.28,13.2],[tsb['max'][0]+.18,tsb['min'][1]+.06,14.6],'steel','refine_m60_bustle_strap_buckle')
        crb=_component_bounds(model,{'m60_bustle_stowage_crate'})
        for xc in (crb['min'][0]+3.2,crb['max'][0]-3.2):
            box(out,tur_g,[xc-.55,crb['min'][1]-.28,14.6],[xc+.55,crb['min'][1]+.04,16.4],'steel','refine_m60_crate_clasp')

def _carrier(out,groups,shape,model,master=False):
    from tools.build_pc_tactical_vehicles import tube,box
    names={'armoured_upper_hull_sloped_glacis'};hb=_component_bounds(model,names)
    width=hb['max'][0]/.84;front=hb['max'][1]-(2 if shape==139 else .8);rear=hb['min'][1]+.5
    roof=hb['max'][2];x=hb['max'][0]*.52;z=_skin_z(model,names,x,front)
    r=1.2 if width<35 else 1.6
    _tow_pair(out,groups[0],x,front,z,r)
    # Vision blocks sit on the actual driver-hatch coaming. Shallow housings
    # and glass apertures survive tactical scale without widening the hull.
    hatch=_component_bounds(model,{'driver_hatch'})
    hx=(hatch['min'][0]+hatch['max'][0])*.5
    hy=(hatch['min'][1]+hatch['max'][1])*.5
    radius=(hatch['max'][0]-hatch['min'][0])*.62
    for angle in (.35,1.05,1.75):
        xx=hx+radius*math.cos(angle);yy=hy+radius*math.sin(angle)
        box(out,groups[0],[xx-.95,yy-.7,roof+.05],[xx+.95,yy+.7,roof+1.15],
            'olive_edge','refine_driver_vision_coaming')
        box(out,groups[0],[xx-.65,yy+.705,roof+.42],[xx+.65,yy+.78,roof+.93],
            'optic','refine_driver_vision_glass')
    # Embarkation steps sit at the actual rear access threshold.
    door=_component_bounds(model,{'rear_ramp','rear_door'})
    # Hinge knuckles and a service latch attach to the existing rear panel,
    # rather than floating in a generic hull-relative position.
    for side in (-1,1):
        xx=side*(door['max'][0]-door['min'][0])*.35
        yy=door['min'][1]-.12
        for zz in (door['min'][2]+4,door['max'][2]-3):
            tube(out,groups[0],[xx-1.4,yy,zz],[xx+1.4,yy,zz],.40,
                 'olive_edge','refine_rear_hinge_knuckle',8)
    xx=door['max'][0]-2.1;yy=door['min'][1]-.18;zz=(door['min'][2]+door['max'][2])*.5
    box(out,groups[0],[xx-.45,yy-.2,zz-1.3],[xx+.45,yy+.2,zz+1.3],
        'equipment','refine_rear_service_latch')
    z=door['min'][2]+2
    # A rear embarkation step is functional structure on the ramp/door hull
    # owner. Its open U shape keeps access panels readable instead of obscured.
    for side in (-1,1):
        xx=side*width*.46
        a=[xx,rear+.5,z];b=[xx,rear-1.0,z-3]
        c=[xx-side*width*.16,rear-1.0,z-3];d=[xx-side*width*.16,rear+.5,z]
        for u,v in ((a,b),(b,c),(c,d)):
            tube(out,groups[0],u,v,.35,'steel','refine_rear_embarkation_step',6)
    if shape in (129,139):
        # Raised hatch/coaming rails are broad enough to survive gameplay views.
        for side in (-1,1):
            xx=side*width*.61;y=rear+24
            for a,b in (([xx,y,roof+.1],[xx,y,roof+2.3]),
                        ([xx,y,roof+2.3],[xx,y+16,roof+2.3]),
                        ([xx,y+16,roof+2.3],[xx,y+16,roof+.1])):
                tube(out,groups[0],a,b,.42,'steel','refine_roof_handhold',6)
    else:
        # The original small weapon turret owns its existing sight guard.
        gi=1 if shape==131 else 2
        _guard_component(out,groups[gi],model,{'turret_sight'},.7 if shape==135 else 1)
    if master and shape==131:
        # Round 29: Zero-runtime-cost master-only hero detail for 131 M2 Bradley
        # (seated 0.06..0.34u proud of runtime skin surfaces for 100% 0.384u bake-cage capture).
        hull_g,tur_g=groups[0],groups[1]
        hx_wall=hb['max'][0]
        # 1. Hull side-plate spaced-armor bolt rows, side firing-port bezels & lower track-skirt hinges.
        for side in (-1,1):
            x_in,x_out=sorted((side*(hx_wall-.02),side*(hx_wall+.28)))
            for zb in (-1.2,7.8):
                for yb in (-44.0,-34.0,-24.0,-14.0,-4.0,6.0,16.0):
                    tube(out,hull_g,[side*(hx_wall-.02),yb,zb],[side*(hx_wall+.30),yb,zb],.22,'steel','refine_m2_hull_armor_bolt',6)
            # Side firing-port machined swivel bezels & armor collar bolts.
            for yp in (-27.0,-12.4):
                box(out,hull_g,[x_in,yp-2.2,1.5],[x_out,yp+2.2,3.9],'steel','refine_m2_firing_port_bezel')
            # Lower track-skirt spaced-armor hinge knuckles along both flanks.
            skb=_component_bounds(model,{'bradley_lower_track_skirt'})
            sx_in,sx_out=sorted((side*(skb['max'][0]-.02),side*(skb['max'][0]+.26)))
            for ys in (-40.0,-24.0,-8.0,8.0,24.0,40.0):
                box(out,hull_g,[sx_in,ys-.95,skb['max'][2]-.75],[sx_out,ys+.95,skb['max'][2]+.05],'steel','refine_m2_skirt_hinge')
        # 2. Rear troop-ramp hinge knuckles, twin hydraulic actuator rods & rear firing-port bezels.
        ry=door['min'][1]
        for side in (-1,1):
            # Lower heavy ramp-pivot hinge barrels along bottom sill.
            tube(out,hull_g,[side*12.5-1.8,ry-.22,door['min'][2]+.85],[side*12.5+1.8,ry-.22,door['min'][2]+.85],.32,'steel','refine_m2_ramp_hinge',8)
            # Recessed hydraulic troop-ramp actuator rods & clevis mounts flanking the ramp.
            tube(out,hull_g,[side*15.2,ry-.18,door['min'][2]+2.5],[side*15.2,ry-.18,door['max'][2]-1.2],.26,'steel','refine_m2_ramp_actuator',6)
            box(out,hull_g,[side*15.2-.65,ry-.32,door['max'][2]-1.8],[side*15.2+.65,ry+.02,door['max'][2]-.4],'olive_edge','refine_m2_ramp_actuator_clevis')
            # Rear firing-port machined bezels.
            box(out,hull_g,[side*8.6-2.1,ry-.32,1.5],[side*8.6+2.1,ry+.02,3.9],'steel','refine_m2_rear_firing_port_bezel')
        # Personnel-door perimeter hinge pins & latch guard plate on left rear ramp door.
        for zd in (-11.5,-4.5,2.2):
            box(out,hull_g,[-14.9,ry-.32,zd-.55],[-14.0,ry+.02,zd+.55],'steel','refine_m2_ramp_door_hinge')
        # 3. Turret bustle tarp tie-down straps, pack buckles, TOW box ribs & sight shutter hood seams.
        tb_tarp=_component_bounds(model,{'bradley_bustle_tarp'})
        for xt in (tb_tarp['min'][0]+2.2,tb_tarp['max'][0]-2.2):
            box(out,tur_g,[xt-.26,tb_tarp['min'][1]-.24,tb_tarp['min'][2]-.05],
                [xt+.26,tb_tarp['max'][1]+.24,tb_tarp['max'][2]+.28],'olive_edge','refine_m2_bustle_tie_strap')
        tb_pack=_component_bounds(model,{'bradley_bustle_pack'})
        for xp in (tb_pack['min'][0]+2.2,tb_pack['max'][0]-2.2):
            box(out,tur_g,[xp-.38,tb_pack['min'][1]-.26,tb_pack['min'][2]+.8],
                [xp+.38,tb_pack['min'][1]+.04,tb_pack['max'][2]-.5],'steel','refine_m2_bustle_pack_buckle')
        # Twin TOW armored launcher box stiffener ribs, lid latch clasps & trunnion fasteners.
        towb=_component_bounds(model,{'tow_launcher_housing'})
        for yt in (-9.5,-2.5,4.5,10.0):
            box(out,tur_g,[towb['min'][0]-.30,yt-.45,towb['min'][2]+.6],
                [towb['min'][0]+.02,yt+.45,towb['max'][2]-.4],'olive_edge','refine_m2_tow_box_rib')
        for yl in (-8.0,6.5):
            box(out,tur_g,[towb['min'][0]-.32,yl-.75,towb['max'][2]-.4],
                [towb['min'][0]+.04,yl+.75,towb['max'][2]+.65],'steel','refine_m2_tow_lid_clasp')
        # ISU sight-head armored shutter hood seams & roof hinge pins.
        sb_s=_component_bounds(model,{'bradley_sight_housing'})
        box(out,tur_g,[sb_s['min'][0]+.4,sb_s['max'][1]-.04,sb_s['max'][2]-.30],
            [sb_s['max'][0]-.4,sb_s['max'][1]+.28,sb_s['max'][2]+.06],'steel','refine_m2_sight_shutter_seam')
        for xs_p in (sb_s['min'][0]+.6,sb_s['max'][0]-.6):
            tube(out,tur_g,[xs_p,sb_s['max'][1]+.10,sb_s['min'][2]+.6],
                 [xs_p,sb_s['max'][1]+.10,sb_s['max'][2]-.4],.18,'steel','refine_m2_sight_hinge_pin',6)
    elif master and shape==129:
        # Round 30: Zero-runtime-cost master-only hero relief for 129 M113A2 ACAV (<=0.34u proud).
        hull_g,acav_g=groups[0],groups[1]
        # 1. Roof cargo hatch hinge knuckles, tie-down latches & engine-deck grille hinges.
        chb=_component_bounds(model,{'rectangular_cargo_hatch'})
        for xh in (-11.0,0.0,11.0):
            box(out,hull_g,[xh-1.2,chb['max'][1]-.35,chb['max'][2]-.15],
                [xh+1.2,chb['max'][1]+.45,chb['max'][2]+.28],'steel','refine_m113_cargo_hatch_hinge')
            box(out,hull_g,[xh-.85,chb['min'][1]-.35,chb['max'][2]-.15],
                [xh+.85,chb['min'][1]+.35,chb['max'][2]+.26],'steel','refine_m113_cargo_hatch_latch')
        gb=_component_bounds(model,{'engine_deck_grille'})
        for yg in (gb['min'][1]+1.5,gb['max'][1]-1.5):
            box(out,hull_g,[gb['min'][0]-.45,yg-.75,gb['max'][2]-.10],
                [gb['min'][0]+.35,yg+.75,gb['max'][2]+.24],'steel','refine_m113_grille_hinge')
        # 2. Folded trim-vane turnbuckle struts & clamp brackets on upper glacis.
        tvb=_component_bounds(model,{'m113_folded_trim_vane'})
        for side in (-1,1):
            tx=side*14.5
            tube(out,hull_g,[tx,tvb['min'][1]+.6,tvb['max'][2]+.18],[tx,tvb['max'][1]-1.2,tvb['min'][2]+1.4],.24,'steel','refine_m113_trim_turnbuckle',6)
            box(out,hull_g,[tx-.85,tvb['min'][1]+.1,tvb['max'][2]-.15],[tx+.85,tvb['min'][1]+1.3,tvb['max'][2]+.30],'olive_edge','refine_m113_trim_clamp')
        # 3. Rear ramp lower pivot hinge pins & personnel-door perimeter latch rivets.
        ry=door['min'][1]
        for side in (-1,1):
            tube(out,hull_g,[side*13.0-1.8,ry-.22,door['min'][2]+.85],[side*13.0+1.8,ry-.22,door['min'][2]+.85],.30,'steel','refine_m113_ramp_hinge_pin',8)
        for zd in (-10.5,-3.0,4.5,12.0):
            box(out,hull_g,[-15.45,ry-.32,zd-.45],[-14.65,ry+.02,zd+.45],'steel','refine_m113_door_hinge_pin')
        # 4. ACAV armored gun-shield bolt rows along front & cheek plates (group 1).
        fsb=_component_bounds(model,{'m113_acav_front_shield'})
        for zb in (fsb['min'][2]+.9,fsb['max'][2]-.9):
            for xb in (fsb['min'][0]+1.1,(fsb['min'][0]+fsb['max'][0])*.5,fsb['max'][0]-1.1):
                tube(out,acav_g,[xb,fsb['max'][1]-.02,zb],[xb,fsb['max'][1]+.28,zb],.20,'steel','refine_m113_acav_bolt',6)
        csb=_component_bounds(model,{'m113_acav_cheek_shield'})
        for x_side,sgn in ((csb['min'][0],-1),(csb['max'][0],1)):
            for zb in (csb['min'][2]+1.2,csb['max'][2]-1.2):
                for yb in (csb['min'][1]+1.2,csb['max'][1]-1.2):
                    tube(out,acav_g,[x_side-sgn*.02,yb,zb],[x_side+sgn*.26,yb,zb],.18,'steel','refine_m113_acav_cheek_bolt',6)
    elif master and shape in (133,135):
        # Round 30: Zero-runtime-cost master-only hero relief for 133 BMP-1 & 135 BMP-2 (<=0.34u proud).
        hull_g,tur_g=groups[0],groups[2]
        s=.62 if shape==135 else 1.0
        # 1. Ribbed engine-deck louver hinges, glacis louver fasteners & troop roof hatch latches.
        gb=_component_bounds(model,{'engine_deck_grille'})
        for yg in (gb['min'][1]+2.5*s,gb['max'][1]-2.5*s):
            box(out,hull_g,[gb['min'][0]-.45*s,yg-.75*s,gb['max'][2]-.10],
                [gb['min'][0]+.35*s,yg+.75*s,gb['max'][2]+.24],'steel','refine_bmp_grille_hinge')
        glb=_component_bounds(model,{'bmp_glacis_louver'})
        for xg in (glb['min'][0]+2.0*s,glb['max'][0]-2.0*s):
            tube(out,hull_g,[xg,glb['min'][1]+1.5*s,glb['max'][2]-.04],
                 [xg,glb['min'][1]+1.5*s,glb['max'][2]+.26],.20,'steel','refine_bmp_glacis_louver_bolt',6)
        thb=_component_bounds(model,{'troop_roof_hatch'})
        for side in (-1,1):
            for yh in (thb['min'][1]+4*s,thb['max'][1]-4*s):
                box(out,hull_g,[side*thb['max'][0]*.55-.85*s,yh-.55*s,thb['max'][2]-.08],
                    [side*thb['max'][0]*.55+.85*s,yh+.55*s,thb['max'][2]+.26],'steel','refine_bmp_roof_hatch_hinge')
        # 2. Infantry firing-port armored cover clasps along both hull flanks.
        fpb=_component_bounds(model,{'infantry_firing_port'})
        hx_wall=hb['max'][0]
        for side in (-1,1):
            x_in,x_out=sorted((side*(hx_wall-.02),side*(hx_wall+.28)))
            for j_fp in range(4):
                y_fp=fpb['min'][1]+(fpb['max'][1]-fpb['min'][1])*(j_fp+.5)/4.0
                box(out,hull_g,[x_in,y_fp-1.2*s,fpb['min'][2]-.3*s],[x_out,y_fp+1.2*s,fpb['max'][2]+.3*s],'steel','refine_bmp_firing_port_clasp')
        # 3. Rear fuel-door hinges/handles & hydrojet shutter louver ribs.
        ry=door['min'][1]
        for side in (-1,1):
            for zd in (door['min'][2]+2.5*s,door['max'][2]-2.5*s):
                box(out,hull_g,[side*(door['max'][0]-.4)-.65*s,ry-.32,zd-.55*s],
                    [side*(door['max'][0]-.4)+.65*s,ry+.02,zd+.55*s],'steel','refine_bmp_rear_door_hinge')
            box(out,hull_g,[side*3.2*s-.45*s,ry-.32,(door['min'][2]+door['max'][2])*.5-1.2*s],
                [side*3.2*s+.45*s,ry+.02,(door['min'][2]+door['max'][2])*.5+1.2*s],'steel','refine_bmp_rear_door_handle')
        hjb=_component_bounds(model,{'bmp_hydrojet_nozzle'})
        for side in (-1,1):
            jx=side*(hjb['max'][0]-2.5*s)
            for zj in (hjb['min'][2]+.7*s,(hjb['min'][2]+hjb['max'][2])*.5,hjb['max'][2]-.7*s):
                box(out,hull_g,[jx-1.8*s,hjb['min'][1]-.24,zj-.22*s],[jx+1.8*s,hjb['min'][1]+.08,zj+.22*s],'steel','refine_bmp_hydrojet_louver')
        # 4. Turret lifting lugs & smoke-launcher wire conduits (group 2).
        t_name='bmp1_low_conical_turret' if shape==133 else 'bmp2_two_man_turret'
        tb=_component_bounds(model,{t_name})
        for side in (-1,1):
            tx=side*tb['max'][0]*.48;ty=tb['min'][1]+(tb['max'][1]-tb['min'][1])*.24
            tz=_skin_z(model,{t_name},tx,ty)
            box(out,tur_g,[tx-.75*s,ty-.55*s,tz-.04],[tx+.75*s,ty+.55*s,tz+.28],'olive_edge','refine_bmp_turret_lug')
            tube(out,tur_g,[tx-.55*s,ty,tz+.14],[tx+.55*s,ty,tz+.14],.16,'steel','refine_bmp_turret_lug_pin',6)
        if shape==135:
            smb=_component_bounds(model,{'bmp2_smoke_cheek_plate'})
            for side in (-1,1):
                sx=side*(smb['max'][0]-.4)
                tube(out,tur_g,[sx,smb['min'][1]+.4,smb['max'][2]+.10],[sx*.92,smb['max'][1]-.3,smb['max'][2]+.16],.18,'steel','refine_bmp2_smoke_conduit',6)
    elif master and shape==139:
        # Round 30: Zero-runtime-cost master-only hero relief for 139 ACRV-2 (<=0.34u proud).
        hull_g,cup_g=groups[0],groups[1]
        # 1. Command-deck observation hatch latches, cupola base bolts & generator louver latches.
        ohb=_component_bounds(model,{'observation_hatch'})
        for xh in (ohb['min'][0]+1.8,ohb['max'][0]-1.8):
            box(out,cup_g,[xh-.65,ohb['min'][1]-.32,ohb['max'][2]-.15],
                [xh+.65,ohb['min'][1]+.32,ohb['max'][2]+.24],'steel','refine_acrv_obs_hatch_latch')
        glb=_component_bounds(model,{'acrv_generator_louver'})
        for yg in (glb['min'][1]+1.5,glb['max'][1]-1.5):
            box(out,hull_g,[glb['min'][0]-.45,yg-.75,glb['max'][2]-.08],
                [glb['min'][0]+.35,yg+.75,glb['max'][2]+.24],'steel','refine_acrv_gen_louver_latch')
        # 2. Rear comms-bay door hinge knuckles & lower ramp pivot pins.
        ry=door['min'][1]
        for side in (-1,1):
            for zd in (door['min'][2]+2.0,door['max'][2]-2.0):
                box(out,hull_g,[side*(door['max'][0]-.4)-.65,ry-.32,zd-.55],
                    [side*(door['max'][0]-.4)+.65,ry+.02,zd+.55],'steel','refine_acrv_rear_hinge_knuckle')
        # 3. Armored windshield visor clamp bolts & front forged tow-shackle pins.
        wvb=_component_bounds(model,{'acrv_windshield_visor'})
        for xw in (-12.0,-4.0,4.0,12.0):
            tube(out,hull_g,[xw,wvb['max'][1]-.35,wvb['max'][2]-.04],
                 [xw,wvb['max'][1]-.35,wvb['max'][2]+.28],.20,'steel','refine_acrv_visor_clamp_bolt',6)
        for side in (-1,1):
            tx=side*hb['max'][0]*.52;tz=_skin_z(model,names,tx,front)
            tube(out,hull_g,[tx-1.4,front+.35,tz+.12],[tx+1.4,front+.35,tz+.12],.24,'steel','refine_acrv_tow_shackle_pin',6)


def _molot(out,groups,model=None,master=False):
    from tools.build_pc_tactical_vehicles import box,tube
    _tow_pair(out,groups[0],12,55,-8,1.0)
    box(out,groups[4],[-3.8,-15.5,8.85],[3.8,-13.5,9.2],
        'equipment','refine_fst_weapon_service_hinge')
    if master and model is not None:
        # Round 31: Zero-runtime-cost master-only hero relief for 123 F-ST Molot (<=0.34u proud for 0.384u bake cage).
        hull_g,sight_g,tur_g=groups[0],groups[1],groups[4]
        # 1. Turret forged lifting lugs & rear bustle strap buckles (group 4).
        for side in (-1,1):
            for ly in (-19.5,4.5):
                lx=side*14.0;lz=_skin_z(model,{'molot_low_armoured_turret'},lx,ly)
                box(out,tur_g,[lx-.75,ly-.55,lz-.04],[lx+.75,ly+.55,lz+.28],'olive_edge','refine_molot_turret_lug')
                tube(out,tur_g,[lx-.55,ly,lz+.14],[lx+.55,ly,lz+.14],.16,'steel','refine_molot_turret_lug_pin',6)
            # Bustle tie-down strap buckles flanking reload hatch.
            box(out,tur_g,[side*9.2-.65,-31.48,1.0],[side*9.2+.65,-31.16,2.8],'steel','refine_molot_bustle_buckle')
            # Cheek stowage rail end tie-down clamps.
            for yc in (-16.2,1.2):
                cx0,cx1=sorted((side*18.6,side*19.22))
                box(out,tur_g,[cx0,yc-.45,.82],[cx1,yc+.45,1.48],'steel','refine_molot_rail_clamp')
        # 2. Panoramic periscope sight-head brow ribs & pedestal collar bolts (group 1).
        shb=_component_bounds(model,{'molot_sight_head'})
        for xs in (shb['min'][0]+.8,shb['max'][0]-.8):
            box(out,sight_g,[xs-.28,shb['max'][1]-.4,shb['max'][2]-.18],
                [xs+.28,shb['max'][1]+.24,shb['max'][2]+.24],'olive_edge','refine_molot_sight_brow_rib')
        for j_p in range(6):
            ap=j_p*math.tau/6
            px=-10.5+2.58*math.cos(ap);py=9.8+2.58*math.sin(ap)
            tube(out,sight_g,[px,py,4.85],[px,py,5.25],.18,'steel','refine_molot_sight_bolt',6)
        # 3. Engine-deck louver hinge latches & front forged tow-shackle cross-pins (group 0).
        elb=_component_bounds(model,{'fst_engine_louvre'})
        for side in (-1,1):
            for fy in (-40.5,-33.0,-25.5):
                xh=side*(elb['max'][0]+.24)
                box(out,hull_g,[xh-.65,fy-.75,elb['max'][2]-.10],[xh+.65,fy+.75,elb['max'][2]+.24],'steel','refine_molot_grille_hinge')
            tube(out,hull_g,[side*12.0-1.4,55.8,-8.0],[side*12.0+1.4,55.8,-8.0],.24,'steel','refine_molot_tow_pin',6)
        for xl in (-8.5,0.0,8.5):
            box(out,hull_g,[xl-.95,elb['min'][1]-.38,elb['max'][2]-.10],[xl+.95,elb['min'][1]+.30,elb['max'][2]+.24],'steel','refine_molot_grille_latch')


def _wheeled(out,groups,shape,model,master=False):
    from tools.build_pc_tactical_vehicles import tube,box
    def wipers(screen,name):
        glass=_component_bounds(model,{screen});lo,hi=glass['min'],glass['max']
        y,z=lo[1],hi[2];dy,dz=hi[1]-lo[1],lo[2]-hi[2];width=hi[0]
        n=math.hypot(dy,dz);normal=[0,-dz/n,dy/n]
        def p(x,t,offset=.26):return [x,y+dy*t+normal[1]*offset,z+dz*t+normal[2]*offset]
        for side in (-1,1):
            tube(out,groups[0],p(side*3,.88),p(side*width*.67,.40),.20,'steel',name,6)
            tube(out,groups[0],p(side*width*.48,.20,.30),p(side*width*.85,.57,.30),.22,'tyre',name+'_blade',6)
    def wheel_lug_ring(src,hub_name,side,count,name,protrude=.26):
        hb_w=_component_bounds(model,{hub_name})
        x_face=hb_w['max'][0] if side>0 else hb_w['min'][0]
        cy=(hb_w['min'][1]+hb_w['max'][1])*.5;cz=(hb_w['min'][2]+hb_w['max'][2])*.5
        r_lug=(hb_w['max'][1]-hb_w['min'][1])*.36
        for k in range(count):
            ang=k*math.tau/count
            ly=cy+r_lug*math.cos(ang);lz=cz+r_lug*math.sin(ang)
            tube(out,src,[x_face-side*.02,ly,lz],[x_face+side*protrude,ly,lz],.18,'steel',name,6)
    if shape==137:
        _tow_pair(out,groups[0],12,59.7,1,1.2)
        _tow_pair(out,groups[0],12,-66.5,5,1.2,True)
        # Broad crew screens get actual wiper linkages on their sloping plane.
        wipers('btr_crew_windscreen','refine_btr_windscreen_wiper')
        # Rear amphibious-hull boarding grips, well clear of turret owners.
        for side in (-1,1):
            x=side*16
            for a,b in (([x,-61,12],[x,-61,15]),([x,-61,15],[x,-48,15]),([x,-48,15],[x,-48,12])):
                tube(out,groups[0],a,b,.35,'steel','refine_btr_rear_grip',6)
        if master:
            # Round 30: Zero-runtime-cost master-only hero relief for 137 BTR-70 (<=0.34u proud).
            for side in (-1,1):
                for ax in range(4):
                    wheel_lug_ring(groups[0],f'btr_{side}_axle_{ax}_hub',side,6,'refine_btr_wheel_lug')
            # Vision-shutter hinge pins along top brow of crew windscreen.
            wsb=_component_bounds(model,{'btr_crew_windscreen'})
            for xh in (-12.5,-4.5,4.5,12.5):
                box(out,groups[0],[xh-.8,wsb['min'][1]-.2,wsb['max'][2]-.15],
                    [xh+.8,wsb['min'][1]+.45,wsb['max'][2]+.28],'steel','refine_btr_shutter_hinge')
            # Engine-deck louver latches, roof hatch latches & waterjet cover rivets.
            elb=_component_bounds(model,{'btr_engine_louvre'})
            for xl in (-9.0,0.0,9.0):
                box(out,groups[0],[xl-.85,elb['min'][1]-.35,elb['max'][2]-.10],
                    [xl+.85,elb['min'][1]+.35,elb['max'][2]+.26],'steel','refine_btr_louver_latch')
            rhb=_component_bounds(model,{'btr_roof_hatch'})
            for side in (-1,1):
                box(out,groups[0],[side*8.0-.75,rhb['min'][1]-.30,rhb['max'][2]-.12],
                    [side*8.0+.75,rhb['min'][1]+.35,rhb['max'][2]+.26],'steel','refine_btr_roof_latch')
            wjb=_component_bounds(model,{'btr_waterjet'})
            for xr in (-4.2,0.0,4.2):
                for zr in (wjb['min'][2]+1.5,wjb['max'][2]-1.5):
                    tube(out,groups[0],[xr,wjb['min'][1]+.02,zr],[xr,wjb['min'][1]-.26,zr],.22,'steel','refine_btr_waterjet_rivet',6)
    elif shape in (141,143):
        _tow_pair(out,groups[0],13,91.4,-4,1.5)
        _tow_pair(out,groups[0],13,-81.4,-5,1.5,True)
        wipers('brdm_broad_crew_windscreen','refine_brdm_windscreen_wiper')
        for side in (-1,1):
            # Side access handhold follows the raised shoulder, rather than
            # moving with independently observed wheels or source roof rails.
            x=side*26.2
            for a,b in (([x,-10,18],[x,-10,22]),([x,-10,22],[x,6,22]),([x,6,22],[x,6,18])):
                tube(out,groups[0],a,b,.4,'steel','refine_brdm_access_grip',6)
        if master:
            # Round 30: Zero-runtime-cost master-only hero relief for 141 BRDM-2 & 143 BRDM-3 (<=0.34u proud).
            for side,wg in ((-1,groups[3]),(1,groups[2])):
                for wi in (0,1):
                    wheel_lug_ring(wg,f'brdm_{side}_wheel_{wi}_hub',side,6,'refine_brdm_wheel_lug')
            # Armored windscreen shutter hinge pins, rear engine louver latches & crew roof hatch latches.
            wsb=_component_bounds(model,{'brdm_broad_crew_windscreen'})
            for xh in (-18.0,-6.0,6.0,18.0):
                box(out,groups[0],[xh-1.0,wsb['min'][1]-.25,wsb['max'][2]-.15],
                    [xh+1.0,wsb['min'][1]+.50,wsb['max'][2]+.28],'steel','refine_brdm_shutter_hinge')
            elb=_component_bounds(model,{'brdm_rear_engine_louvre'})
            for xl in (-12.0,0.0,12.0):
                box(out,groups[0],[xl-1.0,elb['min'][1]-.40,elb['max'][2]-.10],
                    [xl+1.0,elb['min'][1]+.40,elb['max'][2]+.26],'steel','refine_brdm_louver_latch')
            chb=_component_bounds(model,{'brdm_crew_hatch'})
            for side in (-1,1):
                box(out,groups[0],[side*12.0-.85,chb['min'][1]-.35,chb['max'][2]-.12],
                    [side*12.0+.85,chb['min'][1]+.35,chb['max'][2]+.26],'steel','refine_brdm_hatch_latch')
            # Iconic BRDM belly-wheel bay hinged cover seams & bolt rows along mid-hull lower flanks.
            bhb=_component_bounds(model,{'brdm_compound_boat_hull'})
            for side in (-1,1):
                bx0,bx1=sorted((side*(bhb['max'][0]-.02),side*(bhb['max'][0]+.28)))
                box(out,groups[0],[bx0,-18.0,-14.0],[bx1,22.0,-13.1],'olive_edge','refine_brdm_belly_bay_seam')
                for yb in (-15.0,-4.0,7.0,19.0):
                    tube(out,groups[0],[side*(bhb['max'][0]-.02),yb,-12.2],[side*(bhb['max'][0]+.28),yb,-12.2],.24,'steel','refine_brdm_belly_bay_bolt',6)
            # Rear waterjet cover perimeter rivets.
            wjb=_component_bounds(model,{'brdm_waterjet'})
            for xr in (-5.2,0.0,5.2):
                for zr in (wjb['min'][2]+2.0,wjb['max'][2]-2.0):
                    tube(out,groups[0],[xr,wjb['min'][1]+.02,zr],[xr,wjb['min'][1]-.26,zr],.26,'steel','refine_brdm_waterjet_rivet',6)
    else:
        _tow_pair(out,groups[0],24,107.5,-14,1.05)
        # Tailgate hinges belong to the tailgate's independent original group3.
        for x in (-25,25):
            tube(out,groups[3],[x-3,-79.45,1.4],[x+3,-79.45,1.4],.50,'steel','refine_truck_tailgate_hinge',10)
            box(out,groups[3],[x-2,-79.65,1.4],[x+2,-79.05,5],
                'olive_edge','refine_truck_tailgate_hinge_leaf')
        # Short bent underbody diesel exhaust, with an open dark outlet.
        tube(out,groups[0],[25,40,-12],[25,14,-12],1.0,'steel','refine_truck_exhaust_pipe',10)
        tube(out,groups[0],[25,14,-12],[34,9,-12],1.0,'steel','refine_truck_exhaust_tailpipe',10,open_end=True)
        tube(out,groups[0],[33.1,9.5,-12],[33.4,9.3,-12],.65,'vent','refine_truck_exhaust_bore',10)
        if master:
            # Round 30: Zero-runtime-cost master-only hero relief for 159 Utility Truck (<=0.34u proud).
            # Component prefixes strictly match build_pc_tactical_roster.py:54-62 post-shift rules!
            # 1. Wheel-hub 6-bolt lug-nut rings on all 6 wheels (groups[6] port, groups[5] starboard).
            for side,wg in ((-1,groups[6]),(1,groups[5])):
                for ax in (0,1,2):
                    wheel_lug_ring(wg,f'truck_{side}_axle_{ax}_hub',side,6,f'truck_refine_axle_{ax}_lug',.13 if ax==2 else .26)
            # 2. Cab door hinge knuckles, lock cylinder bosses & roof hatch latches (prefix truck_cab_).
            for side in (-1,1):
                cx0,cx1=sorted((side*39.98,side*40.30))
                for zh in (3.0,15.5):
                    box(out,groups[0],[cx0,73.5,zh-.85],[cx1,75.8,zh+.85],'steel','truck_cab_refine_door_hinge')
                box(out,groups[0],[cx0,50.0,12.2],[cx1,51.6,13.6],'steel','truck_cab_refine_door_lock')
            rhb=_component_bounds(model,{'truck_cab_roof_hatch'})
            for xh in (rhb['min'][0]+2.2,rhb['max'][0]-2.2):
                box(out,groups[0],[xh-.85,rhb['min'][1]-.35,rhb['max'][2]-.15],
                    [xh+.85,rhb['min'][1]+.35,rhb['max'][2]+.26],'steel','truck_cab_refine_hatch_latch')
            # 3. Bonnet hood clasps, spine rivets & horizontal radiator grille slat cross-ribs (group 2 / prefix truck_bonnet_).
            for side in (-1,1):
                bx0,bx1=sorted((side*38.58,side*38.90))
                for yb in (84.0,98.0):
                    box(out,groups[2],[bx0,yb-1.0,7.2],[bx1,yb+1.0,10.2],'steel','truck_bonnet_refine_clasp')
            for yr in (85.0,93.0,101.0):
                tube(out,groups[2],[0.0,yr,14.8],[0.0,yr,16.55],.24,'steel','truck_bonnet_refine_spine_rivet',6)
            for zg in (-4.5,0.0,4.5):
                box(out,groups[0],[-20.6,108.55,zg-.35],[20.6,108.95,zg+.35],'steel','truck_bonnet_refine_grille_rib')
            # 4. Cargo bed wooden stake-pocket brackets & tarp tie-down rope cleats (prefix truck_bed_).
            for side in (-1,1):
                sx0,sx1=sorted((side*42.98,side*43.32))
                for yp in (-72.0,-52.0,-32.0,-12.0,8.0,28.0):
                    box(out,groups[0],[sx0,yp-1.4,3.2],[sx1,yp+1.4,6.4],'steel','truck_bed_refine_stake_pocket')
                    box(out,groups[0],[sx0,yp+6.0-.9,11.0],[sx1,yp+6.0+.9,12.4],'steel','truck_bed_refine_tarp_cleat')


def _hind(out,groups):
    from tools.build_pc_tactical_vehicles import tube,box
    # Intake collars wrap the close-set twin TV3-117 intakes; the hollow rolled
    # side exhaust shroud is authored directly in pc_tactical_aircraft.py.
    for side in (-1,1):
        x=side*16.5
        tube(out,groups[5],[x,73.0,101.0],[x,75.5,101.0],14.9,'hind_olive','refine_hind_intake_collar',16,tip=14.6,open_end=True)
        # Raised service latch on each upper turbine cowling flank.
        box(out,groups[5],[side*22-2,-24,107],[side*22+2,-20,108.2],
            'steel','refine_hind_nacelle_service_latch')
    # Sleek flush nose-cap bezel collar (no bulky protruding square frame on smooth snout).
    tube(out,groups[0],[0,289.2,14.0],[0,291.2,14.0],5.4,'hind_olive','refine_hind_nose_aperture_guard',10,tip=5.1,open_end=True)


def _wreck(out,groups,shape):
    from tools.pc_tactical_wrecks import FAMILY_KEYS
    from tools.build_pc_tactical_vehicles import solid,tube,box
    family=FAMILY_KEYS[shape];src=groups[0]
    truck=family=='truck6';y=48 if truck else -43
    # Exposed gearbox, output shaft and broken crossmember are a connected
    # drivetrain remnant visible through the existing open engine/crew bays.
    box(out,src,[-7,y-4,-22],[7,y+5,-17.8],'burnt','refine_wreck_transmission_case')
    end=y-23 if truck else y+24
    tube(out,src,[0,y,-21],[0,end,-23],1.5,'rust','refine_wreck_output_shaft',10)
    tube(out,src,[-23,end,-23],[22,end+2,-22],1.0,'exposed','refine_wreck_crossmember',10)
    # Torn radiator has a coherent buckled surround and surviving tilted fins.
    # Different family construction keeps the same source-alias equivalence.
    width=12 if family in ('brdm4','truck6') else 15
    ry=y+(8 if truck else -10)
    lower=[[-width,ry,-23],[width,ry,-23],[width-2,ry+1,-15],[-width+3,ry-1,-13]]
    upper=[[x,yy+.7,z] for x,yy,z in lower]
    solid(out,src,[lower,upper],'rust','refine_wreck_buckled_radiator_frame')
    for i in range(5):
        x=-width+4+i*(width*2-8)/4
        tube(out,src,[x,ry+1,-22],[x+.8,ry+.8,-14.5],.38,'exposed','refine_wreck_radiator_fin',6)
    # One torn structural flange exposes its folded, irregular edge. It is a
    # connected part of the chassis, not a scatter of unrelated debris cubes.
    xx=-24 if not truck else 20
    points=[[xx,end-8,-24],[xx+4,end-6,-16],[xx+2,end+1,-18],
            [xx+5,end+8,-15],[xx+1,end+10,-24]]
    solid(out,src,[points,[[x+.7,yy,z] for x,yy,z in points]],
          'exposed','refine_wreck_torn_chassis_flange')


def refine(model,master=False):
    """Return a refined copy; colour new authored materials, then validate.

    Calling once per fresh build is intentional. This is an authoring stage,
    never a runtime mutation, and does not change any original source metadata.
    """
    from tools.build_pc_tactical_vehicles import source_groups,bounds,validate_model,build_geometry
    from tools.build_pc_modern_assets import MATERIALS
    shape=model['shape_index'];groups=source_groups(model);out=[]
    if shape in (115,117,119,121,127,129,131,139):
        anchor=build_geometry(model,False) if master else model
        model=copy.deepcopy(model)
        _seat_fittings(out,groups,model,anchor)
    if shape in (115,117,119,121,125,127):_tank(out,groups,shape,model,master)
    elif shape in (129,131,133,135,139):_carrier(out,groups,shape,model,master)
    elif shape==123:_molot(out,groups,model,master)
    elif shape in (137,141,143,159):_wheeled(out,groups,shape,model,master)
    elif shape in (163,164):_hind(out,groups)
    else:
        from tools.pc_tactical_wrecks import FAMILY_KEYS
        if shape not in FAMILY_KEYS:raise ValueError(f'Unsupported Tactical refinement shape {shape}')
        _wreck(out,groups,shape)
    result=copy.deepcopy(model)
    if shape in (115,117,119,121,125,127,129,131,139):
        _service_hardware(out,groups[0],result,shape in (115,117,119,121,127),shape!=125)
    for tri in out:tri['color']=MATERIALS[tri['material']][:]
    result['triangles'].extend(out)
    result['bounds']=bounds([v for t in result['triangles'] for v in t['vertices']])
    validate_model(result)
    if not master and len(result['triangles'])>8192:
        raise ValueError(f'Tactical refinement runtime triangle cap: {shape} has {len(result["triangles"])}')
    return result
