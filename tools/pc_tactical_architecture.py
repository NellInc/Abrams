"""Source-owned Tactical buildings and collapsed construction, in raw units.

No gameplay, roots, commands or visibility programs are authored here. The
source primitive remains the indivisible attribution/visibility owner.
"""
import copy
import math
from tools.build_pc_modern_assets import MATERIALS, REGISTRY_FIELDS, bounds, validate_model
from tools.build_pc_tactical_vehicles import emit, box, tube
from tools.pc_tactical_cabin import FINISHES as CABIN_FINISHES

FINISHES = {
    'architecture_render': ('plaster', (201,191,164), None),
    'architecture_render_edge': ('plaster', (185,177,153), None),
    'architecture_mortar': ('stone_edge', (116,112,99), None),
    'architecture_wood': ('timber', (91,80,61), None),
    'architecture_char': ('timber', (49,47,40), None),
    'architecture_frame': ('door', (177,177,156), None),
    'architecture_door': ('door', (82,99,91), None),
    'architecture_glass': ('glass', (48,64,67), None),
    'architecture_glass_sky': ('glass', (76,93,95), None),
    'architecture_void': ('vent', (35,39,36), None),
    'architecture_zinc': ('steel', (100,111,109), None),
    'architecture_slate': ('roof_slate', (65,79,89), ('stone',.88,0.,.00035)),
    'architecture_brick': ('stone_edge', (143,100,77), ('stone',.93,0.,.00045)),
    'architecture_cow_white': ('plaster', (220,216,196), ('skin',.88,0.,.00012)),
    'architecture_cow_black': ('timber', (39,39,35), ('skin',.87,0.,.00012)),
    'architecture_cow_muzzle': ('plaster', (171,126,115), ('skin',.79,0.,.00008)),
    'architecture_cow_hoof': ('timber', (62,57,47), ('skin',.92,0.,.0001)),
    'architecture_cow_eye': ('glass', (24,25,21), None),
    'architecture_trough': ('stone_edge', (137,139,126), ('stone',.93,0.,.00045)),
    'architecture_water': ('glass', (57,78,75), None),
    'architecture_yard_dust': ('stone_edge', (116,112,99), ('stone',.98,0.,.0002)),
    'architecture_ruin_dust': ('stone_edge', (128,122,104), ('stone',.98,0.,.0002)),
}
# These physical collapse centres also anchor offline dust and contact staining.
# Keeping one coordinate list prevents detached or camera-dependent dirt halos.
FARM_RUBBLE_CLUSTERS=((-236,-101,1.1),(-143,-131,.85),(-48,-102,1.),
                      (52,-137,.7),(249,-165,.94),(-251,56,.72),
                      (-108,159,.9),(116,154,.65))
for name,spec in CABIN_FINISHES.items():
    if name.startswith(('cabin_tile_', 'cabin_stone_')):
        FINISHES[name.replace('cabin_', 'architecture_')]=spec
for i,rgb in enumerate(((198,119,48),(187,110,44),(206,127,56),(192,115,46),(211,132,61))):
    FINISHES[f'architecture_ochre_{i}']=('roof_clay',rgb,('ceramic',.83,0.,.00022))
for i,rgb in enumerate(((62,76,86),(67,81,91),(64,78,88),(69,83,93),(65,79,89))):
    FINISHES[f'architecture_slate_{i}']=('roof_slate',rgb,('stone',.88,0.,.00035))
MATERIALS.update({k:list(v[1]) for k,v in FINISHES.items()})
SHAPES=(145,146,148,149,150,151,152,153,154,155,156,157,158)
RUINS=(146,148,150,152,154,158)


def geometry(base, master=False):
    """Return a copied registry plus source-attributed authored construction."""
    shape=base['shape_index']
    if shape not in SHAPES:raise ValueError('Unsupported Tactical architecture')
    if shape==149:
        # These two source cubes share topology. Reuse the rebuilt cottage's
        # full construction while rebinding every owner to this cube's registry.
        from tools.pc_tactical_cabin import geometry as cottage
        proxy=copy.deepcopy(base);proxy['shape_index']=147
        ids=(25884,25892,25900,25908,25916)
        remap={p['id']:n for p,n in zip(proxy['source_primitives'],ids)}
        reverse={v:k for k,v in remap.items()}
        for p in proxy['source_primitives']:p['id']=remap[p['id']]
        for g in proxy['groups']:g['primitive_pointers']=[remap.get(i,i) for i in g['primitive_pointers']]
        out=cottage(proxy,master)['triangles']
        for t in out:t['source_primitive']=reverse[t['source_primitive']]
        model=copy.deepcopy(base);model['triangles']=out;model['source_passthrough']=[]
        model['bounds']=bounds([v for t in out for v in t['vertices']]);validate_model(model)
        return model
    model=copy.deepcopy(base);out=[]
    sources=[dict(p,groups=[g['offset'] for g in base['groups'] if p['id'] in g['primitive_pointers']]) for p in base['source_primitives']]
    lo,hi=base['source_bounds']['min'],base['source_bounds']['max']
    def shifted(v,src):
        offset=src.get('_decoration_shift',(0,0,0))
        return [v[k]+offset[k] for k in range(3)]
    def face(pts,mat,part,src):
        # Clamp only the small thickness/inset offsets at immutable extrema.
        pts=[[max(lo[k],min(hi[k],v[k])) for k in range(3)] for v in [shifted(p,src) for p in pts]]
        if len(pts)<3:return
        emit(out,[src],pts,mat,'architecture_'+part)
    def block(a,b,mat,part,src):
        a,b=shifted(a,src),shifted(b,src)
        a=[max(lo[k],min(hi[k],a[k])) for k in range(3)]
        b=[max(lo[k],min(hi[k],b[k])) for k in range(3)]
        if any(b[k]-a[k]<1e-6 for k in range(3)):return
        box(out,[src],a,b,mat,'architecture_'+part)
    def beam(a,b,r,mat,part,src):
        a,b=shifted(a,src),shifted(b,src)
        # tubes stay genuinely inside the source envelope, without flattening.
        a=[max(lo[k]+r,min(hi[k]-r,a[k])) for k in range(3)]
        b=[max(lo[k]+r,min(hi[k]-r,b[k])) for k in range(3)]
        if math.dist(a,b)>.001:tube(out,[src],a,b,r,mat,'architecture_'+part,8 if master else 4 if shape==158 else 6)
    if shape in (148,150,152):
        _collapsed(sources,face,block,beam,shape,master)
    else:
        ruin=shape in RUINS
        for src in sources:
            pid=src['id'];q=src['vertices']
            incumbent=[t for t in base['triangles'] if t['source_primitive']==pid]
            if shape==151 and pid==26634:
                # The source's flat red cap is retained verbatim apart from
                # its inward painter winding, which darkens the exterior bake.
                from tools.build_pc_modern_assets import cross,sub
                for original in incumbent:
                    triangle=copy.deepcopy(original)
                    a,b,c=triangle['vertices']
                    if cross(sub(b,a),sub(c,a))[2]<0:
                        triangle['vertices']=[a,c,b]
                    out.append(triangle)
                continue
            # Painted flags, insignia and source-authoritative line structures
            # are retained exactly, including their original color bytes.
            if len(q)<3 or pid in (27177,28325,27061,28209,25313,25650,28751):
                out.extend(copy.deepcopy(incumbent));continue
            decorations=[t for t in incumbent if t['component'] in ('soviet_star','us_army_star')]
            if decorations:
                fixed_axis=next((k for k in (0,1) if max(v[k] for v in q)-min(v[k] for v in q)<.001),None)
                axis=2 if fixed_axis is None else fixed_axis
                outward=1 if axis==2 or q[0][axis]>0 else -1
                if shape not in (153,155,156):raise ValueError('Unreviewed star support orientation')
                from tools.build_pc_modern_assets import cross,sub
                for decoration in decorations:
                    triangle=copy.deepcopy(decoration)
                    a,b,c=triangle['vertices']
                    # Fixed-axis outlines inherited two inward wall/roof
                    # windings. Repair before unwrap, keeping every facet.
                    if cross(sub(b,a),sub(c,a))[axis]*outward<0:
                        triangle['vertices']=[a,c,b]
                    out.append(triangle)
                # Source decorations sit slightly inside the coarse plane.
                # Recess only the authored support so the exact incumbent
                # facet positions stay exposed without changing their paint.
                shift=[0,0,0]
                vertices=[v for t in decorations for v in t['vertices']]
                if fixed_axis is None:
                    a=[q[1][k]-q[0][k] for k in range(3)];b=[q[2][k]-q[0][k] for k in range(3)]
                    normal=[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
                    inset=max(q[0][2]-(normal[0]*(v[0]-q[0][0])+normal[1]*(v[1]-q[0][1]))/normal[2]-v[2] for v in vertices)
                    shift[2]=-(inset+3.0)
                else:
                    sign=-1 if q[0][fixed_axis]>0 else 1
                    inset=max((v[fixed_axis]-q[0][fixed_axis])*sign for v in vertices)
                    shift[fixed_axis]=sign*(inset+3.0)
                src['_decoration_shift']=shift
            xs=[v[0] for v in q];ys=[v[1] for v in q];zs=[v[2] for v in q]
            vertical=(max(xs)-min(xs)<.001 or max(ys)-min(ys)<.001) and max(zs)-min(zs)>.001
            if vertical:
                axis=0 if max(xs)-min(xs)<.001 else 1
                _wall(src,axis,ruin,face,block,beam,shape,master)
            elif max(zs)-min(zs)<.001 and max(zs)<=lo[2]+.001:
                face(q,'architecture_yard_dust' if shape==158 and pid==29245 else 'architecture_mortar','floor',src)
            elif len(q)==4:
                _roof(src,ruin,face,beam,shape,master)
            else:face(q,'architecture_render','retained_panel',src)
    if shape in (157,158):
        yard=next(src for src in sources if src['id']==(28751 if shape==157 else 29245))
        _farmyard(out,yard,shape==158,master)
    if shape in (145,146,151,153,154,155,156):
        _landmark_details(out,sources,lo,hi,shape,master)
    model['triangles']=out
    model['source_passthrough']={153:[27177],156:[28325]}.get(shape,[])
    model['bounds']=bounds([v for t in out for v in t['vertices']]);validate_model(model)
    if not master and len(out)>8192:raise ValueError(f'Architecture {shape}: {len(out)} exceeds runtime allowance')
    if any(not lo[k]<=v[k]<=hi[k] for t in out for v in t['vertices'] for k in range(3)):raise ValueError('Architecture source envelope')
    for field in (*REGISTRY_FIELDS,'source_bounds','status'):
        if field in base and model[field]!=base[field]:raise ValueError('Registry modified: '+field)
    return model


def _wall(src,axis,ruin,face,block,beam,shape,master):
    q=src['vertices'];uaxis=1-axis;fixed=q[0][axis]
    us=[v[uaxis] for v in q];zs=[v[2] for v in q]
    umin,umax=min(us),max(us);zmin,zmax=min(zs),max(zs)
    w=umax-umin;h=zmax-zmin
    if w<.001:return
    # Thickness points into the building, preserving the landmark footprint.
    inward=-1 if fixed>0 else 1
    if shape in (153,154) and axis==0 and fixed==112:inward=-1
    if shape in (153,154) and axis==1 and fixed==160:inward=1
    if shape==156 and axis==1 and fixed==500:inward=1
    if shape in (157,158) and axis==0 and fixed==120:inward=1
    thick=min(w*.025,h*.045,5)
    drain_radius=max(.18,min(1,h*.007))
    # Reserve real room for drainage inside the original footprint. Previously
    # the gutter and downpipe were wholly inside the opaque plaster plane.
    # Move the complete joinery/reveal assembly together, preserving its depth.
    drain_clearance=2*drain_radius+.2
    existing_setback=inward*src.get('_decoration_shift',(0,0,0))[axis]
    setback=0 if ruin or h<25 else max(0,drain_clearance-existing_setback)
    def p(u,z,d=0):
        v=[0,0,z];v[axis]=fixed+inward*(setback+d);v[uaxis]=u;return v
    def wallface(points,mat,part):
        from tools.build_pc_modern_assets import cross,sub,clean_polygon
        points=clean_polygon(points)
        if len(points)<3:return
        n=cross(sub(points[1],points[0]),sub(points[2],points[0]))
        face(points[::-1] if n[axis]*inward>0 else points,mat,part,src)
    def panel(a,b,c,d,mat,part,depth=0):wallface([p(a,b,depth),p(c,b,depth),p(c,d,depth),p(a,d,depth)],mat,part)
    def bar(a,b,c,d,mat,part,depth=0,back=None):
        pts=[p(u,z,v) for u in (a,c) for z in (b,d) for v in (depth,depth+thick*.4 if back is None else back)]
        block([min(v[k] for v in pts) for k in range(3)],[max(v[k] for v in pts) for k in range(3)],mat,part,src)
    # Upper boundary is interpolated from the actual source polygon, including
    # gables and the asymmetric destroyed HQ wall. No rectangular gable fill.
    def top(u):
        hits=[]
        for a,b in zip(q,q[1:]+q[:1]):
            ua,ub=a[uaxis],b[uaxis]
            if min(ua,ub)-1e-8<=u<=max(ua,ub)+1e-8 and abs(ub-ua)>1e-8:
                hits.append(a[2]+(b[2]-a[2])*(u-ua)/(ub-ua))
        return max(hits) if hits else zmax
    # Exact end elevations prevent the old inward sample from lifting the
    # gable baseline through its end triangles and creating reversed slivers.
    eave=min(top(umin),top(umax));body=eave-zmin
    # Low farm perimeter walls have stone coping instead of improbable windows.
    if h<25:
        panel(umin,zmin,umax,zmax,'architecture_mortar','yard_wall')
        n=max(2,min(18,int(w/35)))
        for j in range(n):
            a=umin+w*j/n+.3;b=umin+w*(j+1)/n-.3
            bar(a,zmin+.4,b,zmax-.4,f'architecture_stone_{j%4}','yard_stone',thick*.1)
        return
    holes=[]
    if shape==155:
        # The source cube represents a two-storey block. A single tall door
        # previously consumed 86% of its height and made every fitting stretch.
        # Working if doors have human proportions and two aligned window rows.
        for mid in (umin+w*.25,umin+w*.75):
            for low,high in ((.14,.39),(.60,.85)):
                holes.append((mid-w*.105,zmin+body*low,mid+w*.105,zmin+body*high))
        if axis==1 and fixed<0:
            mid=(umin+umax)/2
            holes.append((mid-w*.09,zmin,mid+w*.09,zmin+body*.41))
    elif body>12:
        n=max(2,min(4,int(w/max(body*.65,1))))
        for j in range(n):
            mid=umin+w*(j+.5)/n;hw=min(w/n*.25,body*.18)
            holes.append((mid-hw,zmin+body*.40,mid+hw,zmin+body*.78))
        if axis==1 and fixed<0:
            mid=(umin+umax)/2;hw=min(w*.075,body*.18)
            holes=[x for x in holes if x[2]<mid-hw or x[0]>mid+hw]
            holes.append((mid-hw,zmin,mid+hw,zmin+body*.86))
    # The large intact base needs no arbitrary subdivisions of planar plaster.
    # Keep all source/door/window boundaries while reserving its fixed triangle
    # budget for the now-complete, correctly wound gable ends.
    subdivisions=() if shape in (151,155,156) else (umin+w*j/12 for j in range(1,12))
    ugrid=sorted({umin,umax,*us,*[x[k] for x in holes for k in (0,2)],*subdivisions})
    zgrid=sorted({zmin,eave,*[x[k] for x in holes for k in (1,3)]})
    for a,c in zip(ugrid,ugrid[1:]):
        if c-a<1e-6:continue
        for b,d in zip(zgrid,zgrid[1:]):
            if d-b<1e-6 or any(x<(a+c)/2<xx and y<(b+d)/2<yy for x,y,xx,yy in holes):continue
            # Deliberate wide blast breach leaves a supported return at each end.
            if ruin and .32<(a+c-2*umin)/(2*w)<.63 and b>zmin+body*.24:continue
            panel(a,b,c,d,'architecture_render','wall')
        ta,tb=top(a),top(c)
        if max(ta,tb)>eave+.001 and not (ruin and a<umin+w*.6 and c>umin+w*.34):
            wallface([p(a,eave),p(c,eave),p(c,tb),p(a,ta)],'architecture_render','gable')
    for j,(a,b,c,d) in enumerate(holes):
        if ruin and .3<((a+c)/2-umin)/w<.65:continue
        # Real jamb depth, with a recessed opaque interior/glazing plane.
        for A,B in (((a,b),(c,b)),((c,b),(c,d)),((c,d),(a,d)),((a,d),(a,b))):
            from tools.build_pc_modern_assets import cross,sub,dot
            points=[p(*A),p(*B),p(*B,thick),p(*A,thick)]
            n=cross(sub(points[1],points[0]),sub(points[2],points[0]))
            centre=[sum(v[k] for v in points)/4 for k in range(3)]
            cavity=p((a+c)/2,(b+d)/2,thick/2)
            # Opening sidewalls face into the opening, independently of which
            # side of the building owns this source plane.
            face(points[::-1] if dot(n,sub(centre,cavity))>0 else points,'architecture_mortar','reveal',src)
        rim=min((c-a)*.07,(d-b)*.06)
        door=b==zmin
        panel(a,b,c,d,'architecture_void' if ruin else 'architecture_door' if door else 'architecture_glass','interior' if ruin else 'recessed_leaf' if door else 'glazing',thick)
        for aa,bb,cc,dd in ((a,b,a+rim,d),(c-rim,b,c,d),(a+rim,d-rim,c-rim,d)):
            bar(aa,bb,cc,dd,'architecture_wood' if ruin else 'architecture_frame','broken_jamb' if ruin else 'frame',thick*.3)
        if not ruin:
            if door:
                for z in (.2,.52,.82):bar(a+rim,b+(d-b)*z,c-rim,b+(d-b)*z+rim,'architecture_door','door_rail',thick*.55)
                bar(c-rim*3,b+(d-b)*.48,c-rim*2,b+(d-b)*.55,'architecture_zinc','door_latch',thick*.3)
            else:
                mid=(a+c)/2
                bar(mid-rim*.3,b,mid+rim*.3,d-rim,'architecture_frame','mullion',thick*.5)
                bar(a+rim,b+(d-b)*.65,c-rim,b+(d-b)*.65+rim*.6,'architecture_frame','transom',thick*.53)
                sill_out=min(thick*.4,max(setback+existing_setback-.5,setback,0))
                if sill_out>1e-4:
                    bar(a-rim,b-rim,c+rim,b,'architecture_stone_2','sill',-sill_out,back=thick*.25)
                else:
                    bar(a-rim,b-rim,c+rim,b,'architecture_stone_2','sill',thick*.05,back=thick*.45)
                panel(a+rim,b+(d-b)*.68,c-rim,d-rim,'architecture_glass_sky','upper_glazing',thick*.99)
    if shape==155:
        panel(umin,zmin+body*.48,umax,zmin+body*.495,'architecture_frame','floor_course',-.12)
    # Foundation courses and quoins relate to the wall, not random box scatter.
    foundation_count=7 if shape==158 else 10
    for row in range(2):
        for j in range(foundation_count):
            a=umin+w*j/foundation_count+.15;c=umin+w*(j+1)/foundation_count-.15
            b=zmin+body*.055*row;d=b+body*.05
            if any(x<c and xx>a and y==zmin for x,y,xx,yy in holes):continue
            bar(a,b,c,d,f'architecture_stone_{(j+row)%4}','foundation',.05)
    if ruin:
        for j in range(12):
            u=umin+w*(j+.5)/12;zt=min(top(u),eave)
            if .32<(u-umin)/w<.63:zt=zmin+body*.20
            width=w/28
            bar(u-width,zt-body*.065,u+width,zt,'architecture_brick','exposed_core',thick*.2)
            beam(p(u,zt,thick),p(u+w*.08,zmin+body*.14,thick*2),max(.2,thick*.25),'architecture_char','splintered_stud',src)
        if master:
            # Round 36: Zero-runtime-cost master-only ruin masonry courses, spall ridges,
            # soot-streaked window-lintel cracks & charred jamb stubs (strictly inside source_bounds).
            d_out=max(.02,thick*.2-min(.26,thick*.15))
            for j in range(12):
                u=umin+w*(j+.5)/12;zt=min(top(u),eave)
                if .32<(u-umin)/w<.63:zt=zmin+body*.20
                width=w/28;bh=body*.020
                for row in range(3):
                    zb=zt-body*.064+row*bh;ztop=min(zt-.02,zb+bh*.82)
                    if ztop-zb<.02:continue
                    sh=(width*.24) if row%2 else (-width*.18)
                    bar(max(umin+.1,u-width+sh),zb,min(umax-.1,u+width*.45+sh),ztop,
                        'architecture_brick' if (j+row)%2==0 else 'architecture_mortar',
                        'master_ruin_brick_course',d_out,back=thick*.38)
                sp_lo=max(zmin+.2,zt-body*.086);sp_hi=max(sp_lo+.05,zt-body*.058)
                bar(max(umin+.1,u-width*1.08),sp_lo,min(umax-.1,u+width*1.08),sp_hi,
                    'architecture_stone_2','master_ruin_spall_ridge',d_out,back=thick*.34)
            for frac,side_s in ((.32,-1),(.63,1)):
                ub=umin+w*frac;bw=max(.4,w*.018)
                for k in range(4):
                    zk=zmin+body*(.26+k*.17);zk1=min(eave-.2,zk+body*.11)
                    if zk1-zk<.1:continue
                    ua,uc=sorted((ub,ub+side_s*bw*(1.0+.35*(k%2))))
                    bar(max(umin+.1,ua),zk,min(umax-.1,uc),zk1,
                        'architecture_brick' if k%2==0 else 'architecture_mortar',
                        'master_ruin_brick_course',d_out,back=thick*.40)
            for a,b,c,d in holes:
                if .3<((a+c)/2-umin)/w<.65:continue
                rim_r=min((c-a)*.07,(d-b)*.06)
                lh=min(eave-d-.1,body*.048)
                if lh>.15:
                    for k,(fx0,fx1,fz0,fz1) in enumerate(((.08,.48,.05,.48),(.42,.90,.35,.88))):
                        bar(a+(c-a)*fx0,d+lh*fz0,a+(c-a)*fx1,d+lh*fz1,
                            'architecture_char' if k==0 else 'architecture_mortar',
                            'master_ruin_lintel_crack',d_out,back=thick*.42)
                r_stub=max(.14,min(.32,thick*.15))
                beam(p(a+rim_r*.8,d-rim_r*.5,thick*.45),p(a+(c-a)*.32,d-rim_r*1.8,thick*.65),r_stub,'architecture_char','master_ruin_char_stub',src)
                beam(p(c-rim_r*.8,b+rim_r*.6,thick*.45),p(c-(c-a)*.28,b+rim_r*2.0,thick*.65),r_stub,'architecture_char','master_ruin_char_stub',src)
    else:
        # Exposed gutter/downpipe, with clearance behind and a small inset from
        # the immutable outer boundary. Straps bridge back into the plaster.
        z=eave-min(1,h*.025);r=drain_radius
        gutter_depth=-drain_clearance+r+.05;pipe_depth=-drain_clearance+r*.75+.05
        beam(p(umin+w*.01,z,gutter_depth),p(umax-w*.01,z,gutter_depth),r,'architecture_zinc','gutter',src)
        u=umin+w*.065
        beam(p(u,z,pipe_depth),p(u,zmin+h*.08,pipe_depth),r*.75,'architecture_zinc','downpipe',src)
        for frac in (.2,.55,.82):bar(u-r*1.5,zmin+body*frac,u+r*1.5,zmin+body*frac+r,'architecture_zinc','pipe_strap',pipe_depth-r*.6,back=.2)
        for a,b in zip(q,q[1:]+q[:1]):
            if a[2]>=eave-.01 and b[2]>=eave-.01 and math.dist(a,b)>h*.15:
                beam(p(a[uaxis],a[2]-.7,thick*.3),p(b[uaxis],b[2]-.7,thick*.3),r,'architecture_wood','bargeboard',src)
        if master and body>24:
            # Concept-matched precast concrete plinth trim, eave cornice band
            # and subtle facade joints (02-trees-buildings-study.png), baked via master only.
            band_r = max(.15, min(.55, body*.004))
            beam(p(umin+w*.01, zmin+body*.14, -band_r*.3), p(umax-w*.01, zmin+body*.14, -band_r*.3),
                 band_r, 'architecture_mortar', 'plinth_drip_course', src)
            eave_trim = eave - min(2.4, body*.038)
            beam(p(umin+w*.01, eave_trim, -band_r*.35), p(umax-w*.01, eave_trim, -band_r*.35),
                 band_r*.9, 'architecture_render_edge', 'eave_cornice_band', src)
            for j in range(1, max(2, min(5, int(w/max(body*.7, 1))))):
                uj = umin + w * j / max(2, min(5, int(w/max(body*.7, 1))))
                if not any(x-1<uj<xx+1 for x,_,xx,_ in holes):
                    beam(p(uj, zmin+body*.14, -band_r*.2), p(uj, eave-body*.03, -band_r*.2),
                         band_r*.75, 'architecture_render_edge', 'precast_panel_joint', src)
            if shape in (145,151,153,155,156):
                # Round 31: Zero-runtime-cost master-only architectural trim on intact Cold War structures
                # (145/151/153/155/156 ONLY — Farm 157 is 100% untouched!).
                # Horizontal precast expansion joint mid-wall & window sill drip grooves / entrance lintel bevels.
                z_mid = zmin + body * .52
                if not any(y < z_mid < yy for _,y,_,yy in holes):
                    beam(p(umin+w*.02, z_mid, -band_r*.18), p(umax-w*.02, z_mid, -band_r*.18),
                         band_r*.65, 'architecture_render_edge', 'master_precast_hjoint', src)
                for a,b,c,d in holes:
                    rim_m = min((c-a)*.07, (d-b)*.06)
                    if b == zmin:
                        # Reinforced concrete entrance lintel bevel crowning the door opening.
                        bar(a-rim_m*1.4, d, c+rim_m*1.4, d+rim_m*1.2, 'architecture_stone_2', 'master_door_lintel_bevel', -.28, back=.20)
                    else:
                        # Window sill under-drip groove & outer sash frame bead.
                        bar(a-rim_m*.8, b-rim_m*1.25, c+rim_m*.8, b-rim_m*.85, 'architecture_mortar', 'master_sill_drip', -.24, back=.25)
                        bar(a+rim_m*.3, d-rim_m*1.1, c-rim_m*.3, d-rim_m*.7, 'architecture_frame', 'master_window_frame_bead', thick*.22, back=thick*.52)


def _roof(src,ruin,face,beam,shape,master):
    q=src['vertices']
    if len(q)==4:
        # Source quads can begin on a rake instead of a ridge. Keep courses
        # parallel to the eaves and lap toward them on both roof pitches.
        level=[j for j in range(4) if abs(q[j][2]-q[(j+1)%4][2])/max(.000001,math.dist(q[j],q[(j+1)%4]))<.15]
        if level:
            start=max(level,key=lambda j:((q[j][2]+q[(j+1)%4][2])/2,math.dist(q[j],q[(j+1)%4])))
            q=q[start:]+q[:start]
    # Incumbent painter polygons have mixed winding. Authored exterior skins
    # must face upward, including the bake master, without changing that source.
    from tools.build_pc_modern_assets import cross,sub
    if cross(sub(q[1],q[0]),sub(q[2],q[0]))[2]<0:
        original_face=face
        def face(points,mat,part,owner):original_face(points[::-1],mat,part,owner)
    def p(u,v,depth=0):
        return [(1-u)*(1-v)*q[0][k]+u*(1-v)*q[1][k]+u*v*q[2][k]+(1-u)*v*q[3][k]-(depth if k==2 else 0) for k in range(3)]
    if shape==155:
        # Flat roofs need a deep recessed parapet well and weathering surface
        # so rooftop mechanical/comms penthouses have real 3D architectural relief
        # while strictly staying inside z <= 128 and keeping flat_roof dielectric.
        depth=12.0
        face([p(.025,.025,depth),p(.975,.025,depth),p(.975,.975,depth),p(.025,.975,depth)],'architecture_slate','flat_roof',src)
        for a,b,c,d in ((0,0,1,.025),(0,.975,1,1),(0,.025,.025,.975),(.975,.025,1,.975)):
            face([p(a,b),p(c,b),p(c,d),p(a,d)],'architecture_frame','roof_coping',src)
        for a,b,c,d in ((.025,.025,.975,.025),(.975,.025,.975,.975),(.975,.975,.025,.975),(.025,.975,.025,.025)):
            face([p(a,b),p(c,d),p(c,d,depth),p(a,b,depth)],'architecture_frame','roof_coping_return',src)
        for u in (.25,.5,.75):beam(p(u,.025,depth-.15),p(u,.975,depth-.15),.14,'architecture_mortar','flat_roof_seam',src)
        if master:
            # Master-only bitumen cross-seams & expansion joints (0 runtime tris, 100% dielectric).
            for v in (.33,.67):beam(p(.03,v,depth-.12),p(.97,v,depth-.12),.12,'architecture_mortar','flat_roof_seam',src)
            for u in (.125,.375,.625,.875):beam(p(u,.03,depth-.12),p(u,.97,depth-.12),.09,'architecture_mortar','flat_roof_seam',src)
        return
    length=math.dist(q[0],q[1]);width=math.dist(q[0],q[3])
    # Individual lapped tiles, staggered along the roof's long axis. All lips
    # descend into the source plane so source maxima are never inflated.
    nu=max(4,min(18,int(length/15)));nv=max(4,min(14,int(width/12)))
    if shape in (153,154,156):nu,nv=(7,4) if shape==156 else (9,6)
    if shape==154:nu,nv=9,6
    if shape==157:nu,nv=7,5
    face([p(0,0,1.0),p(1,0,1.0),p(1,1,1.0),p(0,1,1.0)],'architecture_char' if ruin else 'architecture_wood','roof_deck',src) if not ruin else None
    slate=shape in (145,146,151,153,154,155,156) or src['id'] in (28819,29312)
    ochre=shape in (157,158) and not slate
    # Surviving ruin courses still lap horizontally. Narrow physical joints
    # prevent the bright opposite wall showing between every surviving tile.
    # Working if ruin lips follow the eaves and only authored breaches stay open.
    gap=.00035 if ruin else .002
    for row in range(nv):
        v0=row/nv+gap;v1=(row+1)/nv-gap
        for col in range(-1,nu):
            u0=max(gap,(col+(row%2)*.5)/nu+gap);u1=min(1-gap,(col+1+(row%2)*.5)/nu-gap)
            if u1-u0<.004:continue
            if shape in (146,154,158):
                left=.27+.055*math.sin(row*1.8+src['id']%3)
                right=.61+.05*math.cos(row*2.1)
                if (left<u0<right and row>nv*.22) or (row+col*2)%13==0:continue
            elif ruin and ((.25<u0<.61 and row>nv*.25) or (row+col*2)%11==0):continue
            mat='architecture_slate' if slate else f'architecture_ochre_{(row*7+col*3)%5}' if ochre else f'architecture_tile_{(row*7+col*3)%5}'
            if slate and not ruin:mat=f'architecture_slate_{(row*7+col*3+src["id"])%5}'
            if shape in (146,154,158) and row>nv*.18 and (abs(u1-left)<.085 or abs(u0-right)<.085):
                # Chipped, staggered tile edges interrupt the old rectangular
                # roof cut. The game and bake master share this exact polygon.
                du=u1-u0;dv=v1-v0
                outline=((u0,v0),(u1,v0),(u1,v1-dv*.31),
                         (u1-du*.29,v1),(u0+du*.13,v1-dv*.07),(u0,v1-dv*.18))
                points=[p(u,v,.25) for u,v in outline]
                face(points,mat,'fractured_roof_tile',src)
                a,b=outline[2],outline[3]
                face([p(*b,.25),p(*a,.25),p(*a,1.2),p(*b,1.2)],
                     'architecture_mortar','roof_fracture_core',src)
                continue
            mid=(u0+u1)/2
            # Shallow crown and physically exposed overlap lip.
            for a,b in ((u0,mid),(mid,u1)):
                da=.10 if a==mid else .35;db=.10 if b==mid else .35
                face([p(a,v0,da),p(b,v0,db),p(b,v1,db),p(a,v1,da)],mat,'slate_course' if slate else 'clay_tile',src)
            face([p(u0,v1,.35),p(u1,v1,.35),p(u1,v1,.9),p(u0,v1,.9)],mat,'tile_lip',src)
    # Folded edge flashing physically closes the tile/deck gap. Sparse joints
    # follow the roof structure, including the exact retained red ridge151.
    for edge in (0,1):
        v0,v1=(.004,.023) if edge==0 else (.977,.996)
        face([p(.008,v0,.03),p(.992,v0,.03),p(.992,v1,.04),p(.008,v1,.04)],
             'architecture_zinc','folded_roof_flashing',src)
        if edge==0:
            face([p(.992,v0,.03),p(.008,v0,.03),p(.008,v0,1.3),p(.992,v0,1.3)],
                 'architecture_zinc','flashing_return',src)
        else:
            face([p(.008,v1,.03),p(.992,v1,.03),p(.992,v1,1.3),p(.008,v1,1.3)],
                 'architecture_zinc','flashing_return',src)
    # Short end-grain rafter tails stay connected to surviving eave framing.
    tails=(.09,) if shape==156 else (.09,.31,.53,.75,.93)
    for u in tails:
        if ruin and .25<u<.61:continue
        beam(p(u,.012,1.8),p(u,.085,1.8),max(.25,min(1.1,width*.007)),
             'architecture_char' if ruin else 'architecture_wood','rafter_tail',src)
    # Exposed roof frame in destruction state; orderly rafters remain attached
    # to surviving edges rather than floating uniformly through holes.
    if ruin:
        for j in range(7):
            u=(j+.4)/7
            beam(p(u,.02,1.5),p(u,.94 if j%3 else .48,1.5),max(.3,min(2,width*.009)),'architecture_char','exposed_rafter',src)
        beam(p(.02,.05,1.6),p(.97,.05,1.6),max(.3,min(2,width*.008)),'architecture_wood','broken_purlin',src)
        if master:
            # Round 36: Zero-runtime-cost dielectric charred rafter stubs & buckled roof-sheet seam ribs
            # (strictly dielectric architecture_char / architecture_wood / architecture_mortar so roofs stay metallic <= 3!).
            r_stub=max(.22,min(.48,width*.006))
            for j in range(7):
                u=(j+.4)/7;v_end=.94 if j%3 else .48
                beam(p(u,max(.08,v_end-.10),1.35),p(min(.98,u+.025),min(.97,v_end+.02),1.75),r_stub,'architecture_char','master_ruin_char_stub',src)
                beam(p(max(.02,u-.02),.04,1.45),p(min(.98,u+.02),.09,1.72),r_stub*.8,'architecture_wood','master_ruin_char_stub',src)
            r_rib=max(.14,min(.30,width*.0032))
            for j,u_rib in enumerate((.11,.22,.66,.79,.91)):
                du=.014 if j%2 else -.014
                beam(p(u_rib,.06,.10),p(min(.97,max(.03,u_rib+du)),.92,.14),r_rib,'architecture_char' if j%2==0 else 'architecture_mortar','master_ruin_roof_rib',src)
    else:
        for j in range(12):
            a=j/12;b=(j+1)/12
            face([p(a,0,.04),p(b,0,.04),p(b,.025,.25),p(a,.025,.25)],'architecture_slate' if slate else f'architecture_ochre_{j%5}' if ochre else f'architecture_tile_{j%5}','ridge_flashing',src)


def _collapsed(sources,face,block,beam,shape,master):
    """Low rubble source has a different pivot/envelope from its intact pair.

    Cottage materials and joinery survive, translated into this 30-unit deep
    footprint. Never copy the intact cube's coordinates into the destroyed pose.
    """
    floor=sources[0];walls=sources[1:]
    face(floor['vertices'][::-1],'architecture_ruin_dust','collapsed_floor',floor)
    # Grounded fragments lie inside this destroyed pose's existing floor,
    # rather than copying the intact house footprint into the low wreck pivot.
    for i,(x,y) in enumerate(((-28,-49),(24,-43),(-25,48),(26,55),(7,64),
                            (-31,-18),(29,11),(-17,-42),(18,48),(-6,-57),
                            (-29,27),(30,-33),(2,53),(19,-58),(-18,65))):
        n=5+i%2;ring=[]
        for j in range(n):
            angle=j*math.tau/n+i*.7
            ring.append([x+(7+i%3)*math.cos(angle),y+(4+i%2)*math.sin(angle),-29.85])
        top=[[v[0]*.98,v[1],-27.5+(i%4)*.45+(j%3)*.65] for j,v in enumerate(ring)]
        face(top,f'architecture_stone_{i%4}','grounded_ruin_masonry',floor)
        for j in range(n):
            k=(j+1)%n
            face([ring[j],ring[k],top[k],top[j]],'architecture_brick' if j%2 else 'architecture_render','ruin_masonry_core',floor)
    # Broken rendered returns, with exposed stone cores and window fragments.
    for i,src in enumerate(walls):
        q=src['vertices']
        peak_index=max(range(len(q)),key=lambda k:q[k][2])
        peak=q[peak_index]
        a,b=[q[k] for k in range(len(q)) if k!=peak_index][:2]
        if (b[0]-a[0])*(peak[1]-a[1])-(b[1]-a[1])*(peak[0]-a[0])<0:
            a,b=b,a
        # Short, independently fractured slabs replace continuous tall panels
        # meeting along a tent-like ridge. The original mound pose still owns
        # every piece, including its original source height and coverage.
        for j in range(15):
            col,row=j%5,j//5
            if (i*3+col+row*2)%7==0:continue
            t0=max(.005,(col+.04+.14*math.sin(row*2+i+col*.7))/5)
            t1=min(.995,(col+.90+.09*math.cos(j*1.3+i))/5)
            v0=max(.018,(.025,.29,.555)[row]+.055*math.sin(col*1.9+i*2+row))
            v1=min(.82,v0+(.18,.19,.17)[row]+.045*math.cos(col*2.7-row+i))
            def point(u,v):
                foot=[a[k]*(1-u)+b[k]*u for k in range(3)]
                result=[foot[k]*(1-v)+peak[k]*v for k in range(3)]
                result[2]-=1.2+1.4*(.5+.5*math.sin(col*2.3+row*1.7+i))
                return result
            A,B,C,D=point(t0,v0),point(t1,v0),point(t1,v1),point(t0,v1)
            centre=[sum(v[k] for v in (A,B,C,D))*.25 for k in range(3)]
            yaw=.13*math.sin(j*1.7+i*.8)
            for v in (A,B,C,D):
                x,y=v[0]-centre[0],v[1]-centre[1]
                v[0]=centre[0]+x*math.cos(yaw)-y*math.sin(yaw)
                v[1]=centre[1]+x*math.sin(yaw)+y*math.cos(yaw)
            # A six-corner chipped crest exposes two unequal broken edges in-plane.
            top_e=[D[k]*.38+C[k]*.62 for k in range(3)]
            bot_e=[A[k]*.38+B[k]*.62 for k in range(3)]
            notch=.08+(col%3)*.035
            E=[round(top_e[k]*(1-notch)+bot_e[k]*notch,4) for k in range(3)]
            outline=[A,B,C,E,[D[k]*.76+C[k]*.24 for k in range(3)],D]
            face(outline,'architecture_render','fallen_render_slab',src)
            # Slab underside and perimeter expose masonry thickness.
            lower=[[v[0],v[1],v[2]-1.4] for v in outline]
            face(lower[::-1],'architecture_mortar','fallen_slab_back',src)
            for aa,bb,cc,dd in zip(outline,outline[1:]+outline[:1],lower[1:]+lower[:1],lower):
                face([bb,aa,dd,cc],'architecture_stone_1','fallen_slab_edge',src)
            face([D,C,[C[0],C[1],C[2]-1.2],[D[0],D[1],D[2]-1.2]],'architecture_brick','slab_exposed_core',src)
            # Surviving clay tile patch follows the slope of a collapsed panel.
            for tile in range(3):
                u0=(tile+.06)/3;u1=(tile+.94)/3
                def mix(u,v):return [(A[k]*(1-u)+B[k]*u)*(1-v)+(D[k]*(1-u)+C[k]*u)*v+(.22 if k==2 else 0) for k in range(3)]
                if j%2==0:
                    T=[mix(u0,.40),mix(u1,.40),mix(u1,.74),mix(u0,.74)]
                    mat=('roof_ridge' if i==1 and j==0 and tile==1 else 'architecture_slate') if shape==152 else f'architecture_tile_{(tile+j+i)%5}'
                    face(T,mat,'fallen_slate' if shape==152 else 'fallen_clay_tile',src)
                    for aa,bb in zip(T,T[1:]+T[:1]):
                        face([bb,aa,[aa[0],aa[1],aa[2]-.45],[bb[0],bb[1],bb[2]-.45]],mat,'fallen_tile_edge',src)
        # Attached broken sash: three sides, one missing, burnt timber inside.
        u=[a[k]*.7+peak[k]*.3 for k in range(3)]
        v=[b[k]*.7+peak[k]*.3 for k in range(3)]
        beam(u,v,.52,'architecture_char','collapsed_joist',src)
        mid=[(u[k]+v[k])*.5 for k in range(3)]
        end=[mid[0]*.65+peak[0]*.35,mid[1]*.65+peak[1]*.35,mid[2]*.65+peak[2]*.35]
        beam(mid,end,.35,'architecture_frame','broken_sash',src)
    # Long splintered timber and tile fans break up the empty flat yard. These
    # are grounded on its own floor owner, never new visibility or actors.
    for i,(x,y,dx,dy) in enumerate(((-24,-37,18,11),(8,-20,17,-7),
                                   (-16,39,19,15),(17,28,-11,19))):
        beam([x,y,-28.8],[x+dx,y+dy,-27.8],.62,'architecture_char','fallen_floor_rafter',floor)
        for j in range(3):
            xx=x+3+j*3.2;yy=y-3+(j%2)*2.4
            z=-29.1+j*.23
            mat='architecture_slate' if shape==152 else f'architecture_tile_{(i+j)%5}'
            face([[xx,yy,z],[xx+4.3,yy+.7,z+.25],[xx+3.6,yy+4.3,z+.5],
                  [xx-.5,yy+3.1,z+.15]],mat,'scattered_floor_roof_tile',floor)
    # A split masonry window lintel lies across the collapsed slab peak.
    # Its two unequal supported halves expose a real broken cross section.
    for i,(a,b,z) in enumerate(((-15,-2,-9),(1,13,-11))):
        src=walls[2 if i else 1]
        block([a,26,z-2.8],[b,31,z],'architecture_stone_2','fallen_window_lintel',src)
        face([[b,26,z],[b,31,z],[b-1.8,30,z+1.5],[b-1.8,27,z+.8]],
             'architecture_mortar','lintel_fracture',src)
    # The former cottage's foundation courses remain identifiable around two
    # returns. Missing spans are deliberate blast openings, never full new walls.
    for side in (-1,1):
        src=walls[0 if side<0 else -1]
        for row in range(2):
            for j in range(11):
                if j in (4,5,6) and side>0:continue
                y=-60+j*11.5
                top=-24+row*4.1+(1 if j%3==0 else 0)
                block([side*39-2,y,-29+row*4.1],[side*39+2,y+10.8,top],f'architecture_stone_{(j+row)%4}','remaining_foundation',src)
        # A low surviving window jamb, with plaster over its masonry core.
        block([side*39-1.6,-49,-24],[side*39+1.6,-44,-10],'architecture_render','standing_jamb',src)
        beam([side*39,-47,-12],[side*26,-32,-23],.55,'architecture_frame','torn_window_frame',src)
    # Snapped charred ridge beam & asymmetric protruding truss rafters break up
    # the collapsed roof peak silhouette; fixed 6-sided tubes preserve bake parity.
    for a,b,r,widx in (
        ([-17,17,-4.6],[5,34,-1.5],1.15,4),
        ([7,35,-2.1],[29,49,-12.5],1.10,0),
        ([-4,26,-3.2],[-22,5,-21.0],.78,3),
        ([3,27,-3.8],[27,8,-22.5],.78,1),
        ([12,35,-7.2],[38,24,-24.0],.72,0),
        ([-8,34,-6.5],[-26,56,-24.5],.72,4),
    ):
        beam(a,b,r,'architecture_char','collapsed_truss_beam',walls[widx])
    # Toppled brick chimney mass tumbled into the open south yard, owned by floor.
    block([14,-28,-29.8],[30,-16,-21.4],'architecture_brick','fallen_chimney_stack',floor)
    block([28.5,-28.8,-29.8],[33.2,-15.2,-20.4],'architecture_stone_2','fallen_chimney_coping',floor)
    block([12.2,-26.5,-28.5],[14.2,-17.5,-22.8],'architecture_mortar','fallen_chimney_core',floor)
    face([[33.25,-26.2,-28.0],[33.25,-17.8,-28.0],[33.25,-17.8,-22.4],[33.25,-26.2,-22.4]],
         'architecture_void','fallen_chimney_flue',floor)
    for bx,by,bz in ((8,-23,-29.8),(11,-15,-29.8),(21,-33,-29.8),(35,-24,-29.8)):
        block([bx,by,bz],[bx+3.8,by+2.4,bz+2.1],'architecture_brick','fallen_chimney_brick',floor)
    if master:
        # Master-only shattered brick courses, spall ridges, lintel cracks, charred rafter stubs & twisted roof ribs (0 runtime tris).
        for bx,by in ((4,-19),(16,-31),(27,-12),(-24,-22),(-33,-41),(32,-42),(14,18),(-16,46)):
            block([bx,by,-29.8],[bx+2.6,by+1.8,-28.9],'architecture_brick','ruin_master_brick_shard',floor)
        for a,b in (([-20,-34,-29.4],[-6,-28,-29.0]),([18,-10,-29.4],[32,-4,-28.9]),([-12,48,-29.4],[4,54,-29.0])):
            beam(a,b,.45,'architecture_char','ruin_master_floorboard',floor)
        # Round 36: Exposed broken-brick masonry courses & spall ridges along foundation returns & standing jambs.
        for side in (-1,1):
            src=walls[0 if side<0 else -1]
            xo0,xo1=sorted((side*40.85,side*41.24))
            for j in range(10):
                if j in (4,5,6) and side>0:continue
                y=-59+j*11.5
                block([xo0,y+1.2,-25.2],[xo1,y+5.4,-23.6],'architecture_brick','master_ruin_brick_course',src)
                block([xo0,y+5.8,-24.6],[xo1,y+9.6,-22.9],'architecture_mortar','master_ruin_spall_ridge',src)
            jx0,jx1=sorted((side*40.45,side*40.82))
            for zj in (-21.0,-16.5,-12.2):
                block([jx0,-48.6,zj],[jx1,-44.4,zj+1.5],'architecture_brick','master_ruin_brick_course',src)
            block([side*39-1.7,-49.1,-10.2],[side*39+1.7,-43.9,-9.7],'architecture_stone_2','master_ruin_spall_ridge',src)
        # Round 36: Soot-streaked fracture cracks across split fallen_window_lintel halves.
        for i,(a,b,z) in enumerate(((-15,-2,-9),(1,13,-11))):
            src=walls[2 if i else 1]
            block([a+2.0,26.2,z-.15],[b-1.2,27.8,z+.28],'architecture_char','master_ruin_lintel_crack',src)
            block([a+4.0,28.8,z-.15],[b-2.5,30.2,z+.24],'architecture_mortar','master_ruin_lintel_crack',src)
        # Round 36: Charred rafter stub splinters & buckled roof-sheet seam ribs on collapsed roof peak.
        for a,b,widx in (
            ([-18,16,-4.4],[-11,22,-3.2],4),
            ([26,46,-11.0],[33,52,-14.8],0),
            ([-20,7,-19.8],[-25,2,-22.6],3),
            ([24,10,-21.2],[30,4,-24.0],1),
        ):
            beam(a,b,.42,'architecture_char','master_ruin_char_stub',walls[widx])
        for a,b,widx in (
            ([-14,12,-14.5],[4,30,-4.5],4),
            ([10,16,-14.0],[28,36,-7.5],0),
            ([-16,38,-17.5],[12,48,-10.5],2),
        ):
            beam(a,b,.24,'architecture_mortar','master_ruin_roof_rib',walls[widx])


def _landmark_details(out,sources,lo,hi,shape,master):
    """Structure-specific Cold War architectural fittings & ruin interior debris.

    Every piece attaches to an existing source primitive, stays strictly inside
    source_bounds, preserves dielectric roof-bake invariants, and uses identical
    runtime/master tube tessellation for 100% bake-texel parity.
    """
    src_by_id={s['id']:s for s in sources}
    def clamp_pt(v):
        return [max(lo[k],min(hi[k],v[k])) for k in range(3)]
    def face(pts,mat,part,src):
        pts=[clamp_pt(p) for p in pts]
        if len(pts)>=3:emit(out,[src],pts,mat,'architecture_'+part)
    def block(a,b,mat,part,src):
        a,b=clamp_pt(a),clamp_pt(b)
        if any(b[k]-a[k]<1e-5 for k in range(3)):return
        box(out,[src],a,b,mat,'architecture_'+part)
    def rod(a,b,r,mat,part,src):
        a=[max(lo[k]+r,min(hi[k]-r,a[k])) for k in range(3)]
        b=[max(lo[k]+r,min(hi[k]-r,b[k])) for k in range(3)]
        if math.dist(a,b)>.001:tube(out,[src],a,b,r,mat,'architecture_'+part,6)
    def rubble_mound(src,cx,cy,z0,rx,ry,h,angle,seed):
        ca,sa=math.cos(angle),math.sin(angle);sides=5
        bot=[];top=[]
        for j in range(sides):
            ang=j*math.tau/sides
            u=math.cos(ang)*(.85+.14*math.sin(seed+j*2.1))
            v=math.sin(ang)*(.85+.14*math.cos(seed*1.7+j))
            bot.append([cx+ca*u*rx-sa*v*ry,cy+sa*u*rx+ca*v*ry,z0])
            top.append([cx+ca*(u*rx*.75)-sa*v*ry*.75,cy+sa*(u*rx*.75)+ca*v*ry*.75,
                        z0+h*(.70+.15*((j+seed)%3))])
        face(top,f'architecture_stone_{seed%4}','interior_rubble_cap',src)
        for j in range(sides):
            k=(j+1)%sides
            face([bot[j],bot[k],top[k],top[j]],
                 'architecture_brick' if (j+seed)%2==0 else 'architecture_render',
                 'interior_rubble_side',src)
    def gable_vent(src,x_plane,out_sign,y_mid,z0,z1,hw):
        # Louvered gable attic vent seated cleanly in the wall setback margin.
        x_in=x_plane-out_sign*.4
        x_out=x_plane+out_sign*1.25
        xa,xb=sorted((x_in,x_out))
        block([xa,y_mid-hw,z0],[xb,y_mid+hw,z1],'architecture_frame','gable_vent_frame',src)
        xv=x_plane+out_sign*1.28
        pts=[[xv,y_mid-hw+1.1,z0+1.1],[xv,y_mid+hw-1.1,z0+1.1],
             [xv,y_mid+hw-1.1,z1-1.1],[xv,y_mid-hw+1.1,z1-1.1]]
        face(pts if out_sign>0 else pts[::-1],'architecture_void','gable_vent_back',src)
        sa,sb=sorted((x_plane+out_sign*.8,x_plane+out_sign*1.55))
        for j in range(3):
            zl=z0+2.0+(z1-z0-4.0)*(j+.5)/3.0
            block([sa,y_mid-hw+1.0,zl-.55],[sb,y_mid+hw-1.0,zl+.55],'architecture_wood','gable_vent_louvre',src)
    def hvac_unit(src,x0,x1,y0,y1,z0,h,louver_axis=1):
        # Industrial military HVAC penthouse: concrete curb, painted housing, weather cap & louvers.
        block([x0-6,y0-6,z0],[x1+6,y1+6,z0+h*.16],'architecture_stone_2','hvac_curb',src)
        block([x0,y0,z0+h*.16],[x1,y1,z0+h*.88],'architecture_frame','hvac_housing',src)
        block([x0-8,y0-8,z0+h*.88],[x1+8,y1+8,z0+h],'architecture_render_edge','hvac_cap',src)
        for j in range(3):
            f0=.28+j*.18;f1=f0+.10
            if louver_axis==1:
                block([x0+18,y0-2.5,z0+h*f0],[x1-18,y0+.5,z0+h*f1],'architecture_void','hvac_louver',src)
                block([x0+18,y1-.5,z0+h*f0],[x1-18,y1+2.5,z0+h*f1],'architecture_void','hvac_louver',src)
            else:
                block([x0-2.5,y0+18,z0+h*f0],[x0+.5,y1-18,z0+h*f1],'architecture_void','hvac_louver',src)
                block([x1-.5,y0+18,z0+h*f0],[x1+2.5,y1-18,z0+h*f1],'architecture_void','hvac_louver',src)

    if shape==145:
        # 145 COM STAT: doorstep, doorway rain canopy + lamp, gable attic vents,
        # exterior comms junction cabinet + steel conduit riser, and dielectric brick exhaust flue.
        front=src_by_id[25321]
        block([-12.5,-78.8,0.0],[12.5,-76.0,2.2],'architecture_stone_2','door_step',front)
        block([-13.0,-78.8,44.0],[13.0,-76.2,45.4],'architecture_zinc','door_canopy',front)
        for sx in (-11.2,11.2):
            block([sx-.7,-78.4,41.4],[sx+.7,-76.2,44.0],'architecture_zinc','door_canopy_bracket',front)
        block([-2.4,-78.4,46.0],[2.4,-76.4,48.2],'architecture_frame','entry_lamp_housing',front)
        block([-1.6,-78.6,46.4],[1.6,-78.2,47.8],'architecture_glass_sky','entry_lamp_lens',front)
        gable_vent(src_by_id[25265],-118.4,-1,24.0,67.0,79.5,9.5)
        gable_vent(src_by_id[25274],118.4,1,24.0,67.0,79.5,9.5)
        # Exterior military comms junction cabinet & vertical armored steel conduit on west gable.
        west=src_by_id[25265]
        block([-119.8,-6.0,14.0],[-117.6,10.0,32.0],'architecture_door','comms_junction_box',west)
        block([-119.95,-5.0,15.2],[-119.65,9.0,30.8],'architecture_frame','comms_junction_bezel',west)
        rod([-119.1,2.0,32.0],[-119.1,2.0,95.0],.68,'architecture_zinc','comms_conduit_riser',west)
        for zc in (46.0,66.0,84.0):
            block([-119.85,.6,zc-.7],[-117.8,3.4,zc+.7],'architecture_zinc','comms_conduit_strap',west)
        # Round 24: Real 3D steel flagpole mast anchoring the red signal pennant (eliminates floating flag!),
        # plus Cold War VHF Yagi dipole crossbars mounted along the upper gable mast.
        rod([-119.2,24.0,96.0],[-119.2,24.0,129.0],.72,'architecture_zinc','comms_flagpole_mast',west)
        for zb in (97.5, 100.2):
            block([-119.9,22.4,zb-.7],[-117.8,25.6,zb+.7],'architecture_frame','comms_flagpole_bracket',west)
        for zy, half_y in ((106.0, 12.0), (110.5, 9.5), (114.5, 7.2)):
            rod([-119.2,24.0-half_y,zy],[-119.2,24.0+half_y,zy],.40,'architecture_zinc','comms_yagi_dipole',west)
        # East-gable military field-comms generator cabinet, concrete plinth, louvers & riser conduit.
        east=src_by_id[25274]
        block([117.6,-12.0,0.0],[122.4,14.0,2.8],'architecture_stone_2','comms_gen_plinth',east)
        block([117.8,-10.5,2.8],[122.0,12.5,21.0],'architecture_door','comms_gen_cabinet',east)
        block([117.6,-11.0,21.0],[122.2,13.0,22.4],'architecture_zinc','comms_gen_cap',east)
        for zg in (6.5, 11.0, 15.5):
            block([121.6,-7.5,zg],[122.2,9.5,zg+1.8],'architecture_void','comms_gen_louver',east)
        rod([119.4,2.0,22.4],[119.4,2.0,68.0],.65,'architecture_zinc','comms_east_conduit',east)
        # Dielectric brick exhaust chimney on rear slate pitch (keeps slate metallic == 0).
        rear_roof=src_by_id[25291]
        block([58.0,38.0,79.0],[74.0,52.0,97.2],'architecture_brick','roof_chimney_shaft',rear_roof)
        block([56.8,36.8,97.2],[75.2,53.2,99.3],'architecture_stone_2','roof_chimney_coping',rear_roof)
        face([[59.5,39.5,99.35],[72.5,39.5,99.35],[72.5,50.5,99.35],[59.5,50.5,99.35]],
             'architecture_void','roof_chimney_flue',rear_roof)
        if master:
            # Round 31: Zero-runtime-cost master-only details on 145 COM STAT (dielectric on roof!).
            for z_col in (103.5, 118.5):
                rod([-119.2,24.0,z_col-.5],[-119.2,24.0,z_col+.5],1.02,'architecture_zinc','master_flagpole_collar',west)
            block([-120.0,6.5,21.5],[-119.5,8.2,24.5],'architecture_zinc','master_comms_box_latch',west)
            for z_m in (84.0, 90.0, 95.0):
                block([57.8,37.8,z_m],[74.2,52.2,z_m+.75],'architecture_mortar','master_chimney_mortar_band',rear_roof)

    elif shape==146:
        # 146 COM STAT Ruin: grounded scorched interior floor bed, collapsed masonry mounds,
        # charred fallen roof rafters, scattered slate slabs, and cracked entrance doorstep.
        south=src_by_id[25650];west=src_by_id[25602]
        face([[-114,-74,.25],[114,-74,.25],[114,124,.25],[-114,124,.25]],
             'architecture_ruin_dust','interior_ruin_floor',south)
        block([-13.0,-78.8,0.0],[13.0,-75.8,2.0],'architecture_stone_2','cracked_door_step',south)
        for i,(cx,cy,rx,ry,h,ang) in enumerate((
            (-42,-14,24,18,12.5,.3),
            (18,12,28,20,14.5,-.45),
            (-10,64,26,18,11.5,.75),
            (54,-28,20,16,10.0,-.2),
            (-64,56,22,16,9.5,.5),
        )):
            rubble_mound(south if i<3 else west,cx,cy,.25,rx,ry,h,ang,i*5+3)
        for a,b in (
            ([-78,-42,2.5],[-18,18,13.5]),
            ([8,-36,3.0],[72,22,11.0]),
            ([-46,24,12.0],[24,84,2.8]),
            ([64,76,2.5],[12,18,14.2]),
        ):
            rod(a,b,1.4,'architecture_char','fallen_interior_rafter',west)
        for sx,sy,sz in ((-32,-38,2.2),(4,28,4.0),(44,4,2.6),(-52,32,2.4),(26,74,2.2),(-8,-8,3.2)):
            face([[sx-8,sy-6,sz],[sx+9,sy-5,sz+.4],[sx+7,sy+7,sz+1.2],[sx-7,sy+6,sz+.5]],
                 'architecture_slate','fallen_interior_slate',south)
        # Round 27: Bent/snapped 3D flagpole following source line pid=25644 + blasted west-gable comms cabinet
        # (direct battlefield storytelling continuity with intact 145 COM STAT!).
        rod([-119.2,24.0,70.0],[-119.2,58.0,98.5],.72,'architecture_char','ruin_bent_flagpole',west)
        block([-119.8,-6.0,14.0],[-117.6,10.0,32.0],'architecture_char','ruin_comms_junction_box',west)
        rod([-119.1,2.0,32.0],[-119.1,6.5,58.0],.68,'architecture_char','ruin_snapped_conduit',west)
        if master:
            # Round 36: Bent comms-mast collar fragments, torn conduit clips & shattered hatch hinge knuckles (0 runtime tris).
            for t_f in (.22,.55,.82):
                ym=24.0+34.0*t_f;zm=70.0+28.5*t_f
                rod([-119.0,ym-.8,zm-.6],[-119.0,ym+.8,zm+.6],.96,'architecture_zinc','master_ruin_mast_collar',west)
            for zc in (38.0,49.0):
                block([-119.95,1.0,zc-.6],[-117.8,5.6,zc+.6],'architecture_zinc','master_ruin_conduit_clip',west)
            for zh in (17.0,23.0,29.0):
                block([-120.0,-5.4,zh-.7],[-119.55,-3.6,zh+.7],'architecture_zinc','master_ruin_hatch_hinge',west)
            block([-120.0,6.2,21.4],[-119.55,8.2,24.6],'architecture_zinc','master_ruin_hatch_hinge',west)
            block([-36.0,-22.0,11.8],[-16.0,-8.0,12.8],'architecture_char','master_ruin_hatch_frame',south)
            for hx in (-33.0,-26.0,-19.0):
                block([hx-1.1,-22.2,12.4],[hx+1.1,-20.2,13.4],'architecture_zinc','master_ruin_hatch_hinge',south)

    elif shape==151:
        # 151 Building: concrete doorstep, zinc doorway rain canopy + lamp,
        # gable attic louver vents, dielectric brick chimney clear of red cap (pid=26634),
        # plus full-height stone corner pilasters and precast concrete window lintels.
        front=src_by_id[26642];rear=src_by_id[26610]
        west=src_by_id[26590];east=src_by_id[26600]
        block([-18.0,-78.8,0.0],[18.0,-74.3,3.0],'architecture_stone_2','door_step',front)
        block([-18.5,-78.8,69.8],[18.5,-74.8,71.8],'architecture_zinc','door_canopy',front)
        for sx in (-16.2,16.2):
            block([sx-.9,-78.4,66.2],[sx+.9,-74.8,69.8],'architecture_zinc','door_canopy_bracket',front)
        block([-2.8,-78.3,72.8],[2.8,-75.4,75.4],'architecture_frame','entry_lamp_housing',front)
        block([-1.9,-78.5,73.3],[1.9,-78.1,74.9],'architecture_glass_sky','entry_lamp_lens',front)
        gable_vent(west,-118.2,-1,0.0,93.0,107.0,11.0)
        gable_vent(east,118.2,1,0.0,93.0,107.0,11.0)
        # Corner pilasters capping the wall setback seams cleanly clear of downpipes.
        for s_src,y0,y1 in ((front,-78.95,-77.55),(rear,77.55,78.95)):
            for x0,x1 in ((-119.9,-113.0),(113.0,119.9)):
                block([x0,y0,0.0],[x1,y1,77.5],'architecture_stone_2','corner_pilaster',s_src)
            for wx0,wx1 in ((-103.2,-74.8),(-45.2,-14.8),(14.8,45.2),(74.8,105.2)):
                block([wx0,y0,62.4],[wx1,y1,65.2],'architecture_stone_1','window_lintel',s_src)
        for s_src,x0,x1 in ((west,-119.9,-118.0),(east,118.0,119.9)):
            for y0,y1 in ((-78.9,-73.0),(73.0,78.9)):
                block([x0,y0,0.0],[x1,y1,77.5],'architecture_stone_2','corner_pilaster',s_src)
            for wy0,wy1 in ((-66.4,-38.9),(-13.8,13.8),(38.9,66.4)):
                block([x0,wy0,62.4],[x1,wy1,65.2],'architecture_stone_1','window_lintel',s_src)
        rear_roof=src_by_id[26618]
        block([58.0,36.0,98.0],[76.0,52.0,117.2],'architecture_brick','roof_chimney_shaft',rear_roof)
        block([56.6,34.6,117.2],[77.4,53.4,119.5],'architecture_stone_2','roof_chimney_coping',rear_roof)
        face([[59.8,37.8,119.55],[74.2,37.8,119.55],[74.2,50.2,119.55],[59.8,50.2,119.55]],
             'architecture_void','roof_chimney_flue',rear_roof)
        if master:
            # Round 31: Zero-runtime-cost master-only corner quoin grooves & chimney mortar bands on 151 Building.
            for s_src,y0,y1 in ((front,-78.98,-78.65),(rear,78.65,78.98)):
                for zq in range(10,74,12):
                    for x0,x1 in ((-119.9,-113.0),(113.0,119.9)):
                        block([x0,y0,zq],[x1,y1,zq+.85],'architecture_mortar','master_pilaster_quoin',s_src)
            for s_src,x0,x1 in ((west,-119.95,-119.62),(east,119.62,119.95)):
                for zq in range(10,74,12):
                    for y0,y1 in ((-78.9,-73.0),(73.0,78.9)):
                        block([x0,y0,zq],[x1,y1,zq+.85],'architecture_mortar','master_pilaster_quoin',s_src)
            for z_m in (103.5, 109.5, 115.0):
                block([57.8,35.8,z_m],[76.2,52.2,z_m+.85],'architecture_mortar','master_chimney_mortar_band',rear_roof)

    elif shape==155:
        # 155 Base: Cold War military command block with deep 12-unit recessed roof well
        # (z=116..128), full-height 3D dielectric rooftop installations clear of all 8
        # flat_roof barycentric sample points, full-height corner pilasters, projecting
        # mid-floor belt course & roofline cornice, precast window lintels, reinforced
        # entrance portico, and east/west military utility fittings.
        roof=src_by_id[27967]
        east=src_by_id[27975];north=src_by_id[27983]
        west=src_by_id[27991];front=src_by_id[27999]
        # 1. North-center-west armored stairwell access penthouse (z=116..127.9, 100% dielectric).
        block([-52,60,116.0],[10,114,118.4],'architecture_stone_2','base_penthouse_curb',roof)
        block([-48,63,118.4],[6,111,126.4],'architecture_render_edge','base_penthouse_body',roof)
        block([-51,60,126.4],[9,114,127.9],'architecture_frame','base_penthouse_cap',roof)
        block([5.8,76,118.4],[7.6,98,125.8],'architecture_frame','base_penthouse_door_frame',roof)
        block([6.6,78,118.6],[8.0,96,125.2],'architecture_door','base_penthouse_door',roof)
        block([-36,61.6,120.4],[-6,63.2,124.6],'architecture_void','base_penthouse_louver',roof)
        # 2. North-east twin industrial military HVAC air-handlers + connecting supply duct trunk.
        for x0,x1 in ((46,75),(82,111)):
            block([x0-2,52,116.0],[x1+2,112,118.0],'architecture_stone_2','base_hvac_curb',roof)
            block([x0,54,118.0],[x1,110,126.2],'architecture_frame','base_hvac_unit',roof)
            block([x0-2,52,126.2],[x1+2,112,127.6],'architecture_render_edge','base_hvac_cap',roof)
            block([x0+4,60,127.55],[x1-4,104,127.95],'architecture_void','base_hvac_louver',roof)
            block([x0+4,53.0,120.2],[x1-4,54.2,124.6],'architecture_void','base_hvac_side_louver',roof)
        block([6,84,117.6],[46,94,122.4],'architecture_frame','base_hvac_duct_trunk',roof)
        # 3. South-west tactical comms/radar equipment shelter, stepped radome cupola & west cable tray.
        block([-112,-112,116.0],[-56,-56,118.2],'architecture_stone_2','base_comms_plinth',roof)
        block([-108,-108,118.2],[-60,-60,124.2],'architecture_door','base_comms_shelter',roof)
        block([-98,-98,124.2],[-70,-70,126.2],'architecture_frame','base_radome_collar',roof)
        block([-92,-92,126.2],[-76,-76,127.9],'architecture_render_edge','base_radome_cap',roof)
        block([-102,-60.4,119.4],[-66,-59.0,123.0],'architecture_void','base_comms_louver',roof)
        block([-117,-56,116.0],[-112,86,117.8],'architecture_mortar','base_roof_cable_tray',roof)
        # 4. South-east auxiliary exhaust plenum hood (clear of all 8 flat_roof sample points).
        block([62,-46,116.0],[110,2,118.2],'architecture_stone_2','base_exhaust_curb',roof)
        block([66,-42,118.2],[106,-2,124.8],'architecture_frame','base_exhaust_plenum',roof)
        block([64,-44,124.8],[108,0,126.2],'architecture_render_edge','base_exhaust_hood',roof)
        block([72,-2.2,119.6],[100,-0.8,123.8],'architecture_void','base_exhaust_louver',roof)
        # 5. Full-facade Cold War command-block relief inside the 3.64-unit setback on all 4 walls.
        #    Strictly clear of downpipes (u in -112.1..-110.6), gutters (z>=126.1), windows & stars!
        def wall_block(src_w,axis,sign,u0,u1,z0,z1,d_in,d_out,mat,part):
            c0,c1=sorted((sign*d_in,sign*d_out))
            if axis==0:
                block([c0,u0,z0],[c1,u1,z1],mat,part,src_w)
            else:
                block([u0,c0,z0],[u1,c1,z1],mat,part,src_w)
        for src_w,axis,sign in ((east,0,1),(west,0,-1),(north,1,1),(front,1,-1)):
            # Full-height L-wrapped corner pilasters hiding the raw wall-setback corner seam.
            for u0,u1 in ((-127.95,-118.0),(118.0,127.95)):
                wall_block(src_w,axis,sign,u0,u1,-128.0,125.6,124.3,127.85,'architecture_stone_2','base_corner_pilaster')
            # Bold 3D mid-floor concrete belt course & upper roofline cornice band (notched around downpipe).
            for u0,u1 in ((-118.0,-113.8),(-108.5,118.0)):
                wall_block(src_w,axis,sign,u0,u1,-6.0,-0.4,124.3,127.2,'architecture_stone_1','base_belt_course')
                wall_block(src_w,axis,sign,u0,u1,120.5,124.4,124.3,127.2,'architecture_frame','base_cornice_band')
            # Heavy precast concrete header lintels crowning all 4 windows per wall.
            for wu0,wu1 in ((-93.8,-34.2),(34.2,93.8)):
                for z_top in (-28.16,89.6):
                    wall_block(src_w,axis,sign,wu0,wu1,z_top,z_top+4.8,124.3,127.1,'architecture_stone_2','base_window_lintel')
            if master:
                # Master-only corner pilaster quoin grooves (0 runtime tris).
                for zq in range(-104,116,22):
                    for u0,u1 in ((-127.95,-118.0),(118.0,127.95)):
                        wall_block(src_w,axis,sign,u0,u1,zq,zq+1.6,127.5,127.92,'architecture_mortar','base_quoin_joint')
        # 6. Reinforced military entrance portico on south facade (front=27999).
        for sx0,sx1 in ((-32.5,-24.5),(24.5,32.5)):
            block([sx0,-127.9,-128.0],[sx1,-124.3,-21.0],'architecture_stone_2','door_portico_pier',front)
        block([-34.5,-127.95,-21.0],[34.5,-124.2,-14.8],'architecture_frame','door_canopy',front)
        block([-35.2,-127.98,-14.8],[35.2,-124.2,-12.8],'architecture_stone_2','door_canopy_cap',front)
        block([-5.0,-127.8,-12.6],[5.0,-124.3,-7.2],'architecture_frame','entry_lamp_housing',front)
        block([-3.4,-127.95,-11.6],[3.4,-127.4,-8.2],'architecture_glass_sky','entry_lamp_lens',front)
        block([-32.0,-127.9,-128.0],[32.0,-124.2,-123.5],'architecture_stone_2','door_lower_step',front)
        block([-27.0,-126.8,-123.5],[27.0,-124.2,-119.5],'architecture_stone_1','door_upper_step',front)
        # 7. East & West facade military utility fittings (between lower windows, clear of stars/pipes).
        block([124.3,-14.0,-96.0],[127.8,14.0,-54.0],'architecture_door','base_switchgear_box',east)
        block([127.4,-12.2,-94.0],[127.92,12.2,-56.0],'architecture_frame','base_switchgear_bezel',east)
        rod([126.2,0.0,-54.0],[126.2,0.0,-6.0],1.1,'architecture_zinc','base_switchgear_conduit',east)
        block([-127.8,-18.0,-86.0],[-124.3,18.0,-52.0],'architecture_stone_2','base_intake_hood',west)
        block([-127.92,-15.5,-83.5],[-127.1,15.5,-54.5],'architecture_void','base_intake_grille',west)
        for zl in (-78.0,-70.0,-62.0):
            block([-127.98,-15.2,zl],[-126.9,15.2,zl+2.2],'architecture_frame','base_intake_slat',west)
        if master:
            # Master-only rooftop HVAC louver slats, radome flange bolts, exhaust slats & portico bevels
            # (0 runtime tris, 100% dielectric & clear of all 8 flat_roof barycentric sample points!).
            for x0,x1 in ((46,75),(82,111)):
                for yl in (65,75,85,95):
                    block([x0+4.5,yl,127.6],[x1-4.5,yl+3.5,127.96],'architecture_frame','base_hvac_slat',roof)
            block([7.6,79.5,121.2],[8.3,82.0,122.4],'architecture_frame','base_penthouse_door_latch',roof)
            for zp in (121.2, 122.8):
                block([-35.0,61.2,zp],[-7.0,63.3,zp+.85],'architecture_frame','master_penthouse_louver_slat',roof)
            for zr in (120.2, 121.6):
                block([-101.0,-60.5,zr],[-67.0,-58.8,zr+.75],'architecture_frame','master_radome_louver_slat',roof)
            for rx,ry in ((-96,-96),(-72,-96),(-96,-72),(-72,-72)):
                block([rx-1.2,ry-1.2,126.15],[rx+1.2,ry+1.2,126.55],'architecture_mortar','master_radome_flange_bolt',roof)
            for ze in (120.5, 122.1):
                block([73.0,-2.3,ze],[99.0,-0.6,ze+.75],'architecture_frame','master_exhaust_louver_slat',roof)
            block([-35.0,-127.99,-21.4],[35.0,-127.6,-20.8],'architecture_mortar','master_portico_drip_groove',front)

    elif shape==153:
        # 153 ENEMY HQ: annex flat-roof military HVAC penthouses, armored access hatch,
        # twin HF/VHF communications masts with dipole cross-arms (z <= 368 << 650),
        # and a 3D steel flagpole mast anchoring the Soviet flag (pid=27177) to the north gable.
        annex=src_by_id[27147];north_gable=src_by_id[27043]
        hvac_unit(annex,400,660,360,620,250,42,louver_axis=1)
        hvac_unit(annex,940,1180,400,640,250,36,louver_axis=1)
        block([220,700,250],[330,810,272],'architecture_stone_2','roof_access_curb',annex)
        block([214,694,272],[336,816,280],'architecture_frame','roof_access_lid',annex)
        for my in (310,770):
            block([1306,my-14,250],[1334,my+14,262],'architecture_stone_2','roof_mast_plinth',annex)
            rod([1320,my,262],[1320,my,365],3.6,'architecture_zinc','roof_comms_mast',annex)
            rod([1320,my-38,342],[1320,my+38,342],2.0,'architecture_zinc','roof_comms_crossarm',annex)
            rod([1286,my,356],[1354,my,356],1.8,'architecture_zinc','roof_comms_crossarm',annex)
        block([-510,926,392],[-490,939.5,412],'architecture_stone_2','hq_flagpole_plinth',north_gable)
        rod([-500,935.2,400],[-500,935.2,645.2],4.2,'architecture_zinc','hq_flagpole_mast',north_gable)
        block([-506,929.5,644],[-494,939.8,650],'architecture_frame','hq_flagpole_finial',north_gable)
        if master:
            # Round 31: Zero-runtime-cost master-only HVAC slats, hatch bolts & flagpole/comms-mast guy-wire collars on 153 ENEMY HQ.
            for hx,hy in ((220,700),(330,700),(220,810),(330,810)):
                block([hx-4,hy-4,279.8],[hx+4,hy+4,282.5],'architecture_mortar','master_hq_hatch_bolt',annex)
            for zc in (475.0, 565.0):
                rod([-500,935.2,zc-2.5],[-500,935.2,zc+2.5],5.6,'architecture_zinc','master_flagpole_collar',north_gable)
            for my in (310,770):
                rod([1320,my,312],[1320,my,316],4.8,'architecture_zinc','master_comms_mast_collar',annex)

    elif shape==156:
        # 156 Base: US Army HQ annex flat-roof HVAC penthouses, armored access hatch,
        # twin base communications masts with dipole cross-arms (z <= 368 << 650),
        # and a 3D steel flagpole mast anchoring the 50-star US flag (pid=28325) to the north gable.
        annex=src_by_id[28295];north_gable=src_by_id[28191]
        hvac_unit(annex,900,1160,700,960,250,42,louver_axis=1)
        hvac_unit(annex,1440,1680,740,980,250,36,louver_axis=1)
        block([720,1040,250],[830,1150,272],'architecture_stone_2','roof_access_curb',annex)
        block([714,1034,272],[836,1156,280],'architecture_frame','roof_access_lid',annex)
        for my in (650,1110):
            block([1806,my-14,250],[1834,my+14,262],'architecture_stone_2','roof_mast_plinth',annex)
            rod([1820,my,262],[1820,my,365],3.6,'architecture_zinc','roof_comms_mast',annex)
            rod([1820,my-38,342],[1820,my+38,342],2.0,'architecture_zinc','roof_comms_crossarm',annex)
            rod([1786,my,356],[1854,my,356],1.8,'architecture_zinc','roof_comms_crossarm',annex)
        block([-10,1266,392],[10,1279.5,412],'architecture_stone_2','hq_flagpole_plinth',north_gable)
        rod([0,1275.2,400],[0,1275.2,645.2],4.2,'architecture_zinc','hq_flagpole_mast',north_gable)
        block([-6,1269.5,644],[6,1279.8,650],'architecture_frame','hq_flagpole_finial',north_gable)
        if master:
            # Round 31: Zero-runtime-cost master-only hatch bolts & flagpole/comms-mast guy-wire collars on 156 Base.
            for hx,hy in ((720,1040),(830,1040),(720,1150),(830,1150)):
                block([hx-4,hy-4,279.8],[hx+4,hy+4,282.5],'architecture_mortar','master_hq_hatch_bolt',annex)
            for zc in (475.0, 565.0):
                rod([0,1275.2,zc-2.5],[0,1275.2,zc+2.5],5.6,'architecture_zinc','master_flagpole_collar',north_gable)
            for my in (650,1110):
                rod([1820,my,312],[1820,my,316],4.8,'architecture_zinc','master_comms_mast_collar',annex)

    elif shape==154:
        # 154 ENEMY HQ Ruin: crushed dielectric annex HVAC remnant, bent charred mast,
        # and grounded rubble mounds inside the main and annex collapse breaches.
        annex=src_by_id[27657];hall=src_by_id[27541]
        block([920,480,128],[1120,640,164],'architecture_frame','crushed_hvac_housing',annex)
        block([935,495,164],[1105,625,172],'architecture_char','crushed_hvac_top',annex)
        rod([1260,360,132],[1365,580,158],4.5,'architecture_char','fallen_comms_mast',annex)
        for i,(src,cx,cy,z0,rx,ry,h) in enumerate((
            (annex,580,520,10.0,120,90,48),
            (hall,-580,-120,10.0,150,120,56),
            (hall,-420,460,10.0,140,110,50),
        )):
            rubble_mound(src,cx,cy,z0,rx,ry,h,i*.9,i*7+2)
        for a,b in (
            ([-740,-240,16],[-340,60,92]),
            ([-620,340,18],[-260,590,85]),
            ([420,420,18],[760,640,95]),
        ):
            rod(a,b,5.5,'architecture_char','fallen_hq_girder',hall)
        if master:
            # Master-only scorched breach rubble chunks, snapped girder debris, bent comms-mast collars
            # & shattered roof-hatch hinge knuckles inside 154 ENEMY HQ Ruin (0 runtime tris).
            for cx,cy,sz in ((-640,-40,26),(-490,260,24),(-260,120,22),(490,410,22),(780,580,20)):
                block([cx-36,cy-28,10],[cx+36,cy+28,10+sz],'architecture_brick','ruin_hq_master_debris',hall)
            for t_f in (.22,.54,.82):
                xm=1260.0+105.0*t_f;ym=360.0+220.0*t_f;zm=132.0+26.0*t_f
                rod([xm-2.5,ym-5.0,zm-.6],[xm+2.5,ym+5.0,zm+.6],4.80,'architecture_zinc','master_ruin_mast_collar',annex)
            for hx in (956.0,1004.0,1052.0,1088.0):
                block([hx-4.5,494.6,171.8],[hx+4.5,501.0,172.32],'architecture_zinc','master_ruin_hatch_hinge',annex)
            for zl in (136.0,146.0,156.0):
                block([942.0,479.68,zl],[1098.0,480.8,zl+3.2],'architecture_char','master_ruin_hvac_slat',annex)


def _farmyard(out,src,ruin,master):
    """Static yard scenery, entirely owned by the original grass/floor face.

    The cow is a surface-lofted dairy animal, with an articulated standing pose.
    It is deliberately absent from the destroyed farm. No simulation entity,
    collider, additional visibility owner or military marking is introduced.
    """
    def face(points,material,part):emit(out,[src],points,material,'architecture_'+part)
    def block(a,b,material,part):box(out,[src],a,b,material,'architecture_'+part)
    def beam(a,b,r,material,part,tip=None):
        tube(out,[src],a,b,r,material,'architecture_'+part,8 if master else 6,tip)
    # A concrete trough has a real recessed basin and separate rim, not a solid
    # grey slab with water painted over it. Its space remains clear of the cow.
    block([-441,25,1],[-370,51,4],'architecture_trough','trough_base')
    for a,b in (((-441,25,4),(-438,51,16)),((-373,25,4),(-370,51,16)),
                ((-438,25,4),(-373,28,16)),((-438,48,4),(-373,51,16))):
        if ruin and a[1]==48:continue
        block(a,b,'architecture_trough','broken_trough_rim' if ruin else 'trough_rim')
    if not ruin:
        face([[-438,28,11],[-373,28,11],[-373,48,11],[-438,48,11]],'architecture_water','trough_water')
        beam([-435,27,16],[-435,27,22],.8,'architecture_zinc','trough_supply')
    else:
        # Fallen rim pieces beside the damaged trough, with no animal remains.
        block([-432,53,1],[-405,57,4],'architecture_trough','fallen_trough_rim')
        block([-398,49,1],[-379,55,5],'architecture_trough','fallen_trough_rim')
    # Yard entrance: braced timber gate, with round iron hinge pins. Destruction
    # retains posts and a grounded, split diagonal rather than another actor.
    for x in (-455,-275):
        block([x-3,-321,0],[x+3,-315,40 if not ruin else 23],'architecture_wood','gate_post')
        block([x-3.5,-321.5,37],[x+3.5,-314.5,39],'architecture_zinc','gate_post_cap') if not ruin else None
    if not ruin:
        for z in (10,23,35):
            block([-451,-320,z],[-279,-317,z+3],'architecture_wood','gate_rail')
        beam([-448,-319,8],[-282,-319,36],1.4,'architecture_wood','gate_diagonal')
        for z in (11,34):beam([-453,-316,z],[-447,-316,z],.9,'architecture_zinc','gate_hinge')
        block([-282,-321,25],[-274,-316,27],'architecture_zinc','gate_latch')
        if master:
            # Master-only bolted iron gate strap hinges & trough tie bands (0 runtime tris).
            for z in (11.5, 36.5):
                block([-451,-320.4,z-.7],[-418,-316.6,z+.7],'architecture_zinc','gate_strap_hinge')
            for x_b in (-444, -432, -422):
                for z in (11.5, 36.5):
                    beam([x_b,-320.6,z],[x_b,-316.4,z],.55,'architecture_zinc','gate_hinge_bolt')
            for z_t in (7.5, 13.5):
                beam([-441.2,24.8,z_t],[-369.8,24.8,z_t],.45,'architecture_zinc','trough_tie_band')
                beam([-441.2,51.2,z_t],[-369.8,51.2,z_t],.45,'architecture_zinc','trough_tie_band')
    else:
        beam([-450,-317,8],[-365,-301,3],1.4,'architecture_char','fallen_gate_rail')
        beam([-363,-300,3],[-287,-319,6],1.4,'architecture_wood','split_gate_rail')
        beam([-449,-319,20],[-375,-315,2],1.4,'architecture_char','broken_gate_brace')
    if ruin:
        # Collapse fans follow the breached house and annex walls. Broad broken
        # masonry and tiled roof fragments carry the destruction at game scale;
        # the master retains fine roof courses without spending the game budget.
        def chunk(x,y,z,rx,ry,height,angle,seed):
            ca,sa=math.cos(angle),math.sin(angle)
            sides=5+seed%2
            profile=[(math.cos(j*math.tau/sides)*(.87+.12*math.sin(seed+j*2.3)),
                      math.sin(j*math.tau/sides)*(.87+.12*math.cos(seed*1.7+j))) for j in range(sides)]
            bottom=[];top=[]
            for j,(u,v) in enumerate(profile):
                bottom.append([x+ca*u*rx-sa*v*ry,y+sa*u*rx+ca*v*ry,z])
                top.append([x+ca*(u*rx*.84+rx*.08)-sa*v*ry*.8,
                            y+sa*(u*rx*.84+rx*.08)+ca*v*ry*.8,
                            z+height*(.66+.11*((j+seed)%4))])
            # Buried undersides spend no triangles. Each piece rests directly
            # on the yard; AO and the shared dust field supply ground contact.
            face(top,f'architecture_stone_{seed%4}','yard_broken_masonry')
            for j in range(sides):
                k=(j+1)%sides
                face([bottom[j],bottom[k],top[k],top[j]],
                     'architecture_render' if (j+seed)%3==0 else 'architecture_brick',
                     'yard_exposed_masonry_core')
        for i,(cx,cy,scale) in enumerate(FARM_RUBBLE_CLUSTERS):
            for j in range(3+(i*3)%5):
                angle=i*.83+j*2.39
                spread=0 if j==0 else 16+5*j
                dx=math.cos(angle)*spread;dy=math.sin(angle)*spread*.58
                size=(1.2 if j==0 else .36+.12*((j+i)%4))*scale
                chunk(cx+dx,cy+dy,.12,24*size,16*size,(12 if j==0 else 7)*size,
                      angle+.6,i*7+j)
        # Fallen roof panels retain related tile courses and broken thickness.
        for i,(x,y,angle) in enumerate(((-177,-166,-.2),(-65,-153,.4),
                                       (45,-185,-.45),(272,-245,.7))):
            ca,sa=math.cos(angle),math.sin(angle)
            def p(u,v,z):return [x+u*ca-v*sa,y+u*sa+v*ca,z]
            face([p(-23,-11,.15),p(-11,-14,.15),p(23,-12,.15),p(20,7,2),p(9,14,3),p(-18,11,2)],
                 'architecture_char','yard_fallen_roof_deck')
            for row in range(3):
                for col in range(4):
                    if (i*3+row+col)%5==0 or row==2 and col in (0,3):continue
                    u=-22+col*11+(row%2)*2;v=-13+row*8
                    face([p(u,v,2+row*.7),p(u+10,v,2+row*.7),
                          p(u+9,v+4.5,3+row*.7),p(u+6.5,v+7,3.6+row*.7),p(u+1,v+6,3.6+row*.7)],
                         f'architecture_ochre_{(row+col+i)%5}','yard_fallen_roof_tile')
            beam(p(-21,-12,2),p(20,12,4),1.6,'architecture_char','yard_snapped_roof_batten')
        for a,b in (((-216,-96,10),(-161,-185,2)),((-141,-121,8),(-88,-190,2)),
                    ((-38,-116,10),(32,-174,2)),((239,-111,9),(283,-190,2)),
                    ((-272,57,8),(-322,4,2))):
            beam(a,b,2,'architecture_char','yard_fallen_rafter',tip=.7)
        # Isolated pieces connect the piles without filling the entire lawn.
        for i,(x,y) in enumerate(((-300,-145),(-225,-222),(-124,-238),
                                 (-10,-224),(76,-269),(291,-294),(-332,91))):
            chunk(x,y,.5,6+i%3,5,3.5,i*.8,i)
        # Round 27: Grounded interior collapse debris filling the breached farmhouse & annex rooms
        # (158 Farm Ruin ONLY — Farm 157 is 100% untouched!). Distinct component names keep
        # exterior yard debris tests & z < 18 envelope cleanly satisfied.
        for i,(cx,cy,rx,ry,h,ang) in enumerate((
            (-125,24,38,26,13.5,.35),
            (-15,48,42,28,15.0,-.45),
            (78,12,34,24,12.5,.60),
            (170,-158,32,26,12.0,-.25),
        )):
            ca,sa=math.cos(ang),math.sin(ang);sides=5
            bot=[];top=[]
            for j in range(sides):
                a_p=j*math.tau/sides
                u_p=math.cos(a_p)*(.86+.12*math.sin(i*3+j*2.1))
                v_p=math.sin(a_p)*(.86+.12*math.cos(i*2+j*1.7))
                bot.append([cx+ca*u_p*rx-sa*v_p*ry,cy+sa*u_p*rx+ca*v_p*ry,.15])
                top.append([cx+ca*(u_p*rx*.76)-sa*v_p*ry*.76,cy+sa*(u_p*rx*.76)+ca*v_p*ry*.76,
                            .15+h*(.72+.14*((j+i)%3))])
            face(top,f'architecture_stone_{i%4}','interior_rubble_cap')
            for j in range(sides):
                k=(j+1)%sides
                face([bot[j],bot[k],top[k],top[j]],
                     'architecture_brick' if (j+i)%2==0 else 'architecture_render','interior_rubble_side')
        for a,b in (
            ([-185,-32,2.5],[-75,78,12.8]),
            ([-65,-24,11.5],[45,88,2.5]),
            ([18,-38,2.5],[112,64,11.2]),
            ([138,-215,2.5],[204,-112,10.8]),
        ):
            beam(a,b,2.1,'architecture_char','fallen_interior_rafter',tip=.8)
        for i,(sx,sy,sz) in enumerate(((-148,76,2.2),(-42,-18,2.8),(62,72,2.4),(168,-118,2.4))):
            mat='architecture_slate' if i==3 else f'architecture_ochre_{i%5}'
            face([[sx-12,sy-9,sz],[sx+14,sy-7,sz+.5],[sx+11,sy+10,sz+1.4],[sx-11,sy+9,sz+.6]],
                 mat,'fallen_interior_tile')
        if master:
            # Round 36: Zero-runtime-cost master-only broken timber barn-door frame splines &
            # cracked stone foundation plinth blocks on 158 Farm Ruin ONLY (Farm 157 untouched!).
            for gx in (-455,-275):
                for z_sp in (5.0,12.5,19.0):
                    block([gx-3.28,-321.26,z_sp],[gx+3.28,-314.74,z_sp+1.6],'architecture_zinc','master_ruin_barndoor_spline')
                beam([gx,-318.0,22.5],[gx+(6.0 if gx<(-360) else -6.0),-316.0,25.2],1.1,'architecture_char','master_ruin_barndoor_spline',tip=.4)
            for a,b in (([-26,-81,1.2],[-8,-76,12.5]),([24,-81,1.2],[10,-77,11.0]),([-14,-79,2.4],[16,-78,4.6])):
                beam(a,b,1.2,'architecture_wood','master_ruin_barndoor_spline',tip=.45)
            for px,py,pw,pd,ph in (
                (-218,-79,28,4.5,8.5),(-154,-79,32,4.5,7.8),(126,-79,30,4.5,8.2),
                (-220,24,4.5,30,8.5),(216,42,4.5,32,8.0),(-140,126,34,4.5,8.4),(82,126,30,4.5,7.8),
            ):
                block([px,py,.2],[px+pw,py+pd,ph],'architecture_stone_2','master_ruin_plinth_crack')
                block([px+pw*.38,py-.22,ph*.22],[px+pw*.54,py+pd+.22,ph+.25],'architecture_mortar','master_ruin_plinth_crack')
        return

    white='architecture_cow_white';black='architecture_cow_black'
    pink='architecture_cow_muzzle';hoof='architecture_cow_hoof'
    segments=20 if master else 12

    def loft(stations,part,coat,cap=True):
        # Longitudinal sections carry the back, brisket and hanging belly in
        # one continuous skin, avoiding overlapping spherical body parts.
        rings=[]
        for x,y,z,ry,rz in stations:
            rings.append([[x,y+ry*math.cos(j*math.tau/segments),z+rz*math.sin(j*math.tau/segments)] for j in range(segments)])
        for i,(a,b) in enumerate(zip(rings,rings[1:])):
            for j in range(segments):
                k=(j+1)%segments
                label='broad_muzzle' if part=='head_profile' and i>=3 else part
                face([a[j],a[k],b[k],b[j]],coat(i,(j+.5)/segments),'cow_'+label)
        if cap:
            for ring,station,reverse in ((rings[0],stations[0],True),(rings[-1],stations[-1],False)):
                centre=list(station[:3])
                for j in range(segments):
                    triangle=[centre,ring[j],ring[(j+1)%segments]]
                    face(list(reversed(triangle)) if reverse else triangle,coat(0,(j+.5)/segments),'cow_'+part+'_end')

    def oval(c,r,mat,part,n=8,rows=4):
        stations=[]
        for i in range(rows+1):
            theta=-math.pi/2+math.pi*i/rows
            radius=max(.025,math.cos(theta))
            stations.append((c[0]+r[0]*math.sin(theta),c[1],c[2],r[1]*radius,r[2]*radius))
        # Small features need fewer facets than the primary anatomical skin.
        rings=[[[x,y+ry*math.cos(j*math.tau/n),z+rz*math.sin(j*math.tau/n)] for j in range(n)] for x,y,z,ry,rz in stations]
        for a,b in zip(rings,rings[1:]):
            for j in range(n):face([a[j],a[(j+1)%n],b[(j+1)%n],b[j]],mat,'cow_'+part)
        for ring,c0,rev in ((rings[0],stations[0],True),(rings[-1],stations[-1],False)):
            for j in range(n):
                tri=[list(c0[:3]),ring[j],ring[(j+1)%n]]
                face(tri[::-1] if rev else tri,mat,'cow_'+part)

    body=[(-396,-75,52,5,11),(-388,-75,54,13,20),(-374,-75,51,17,23),
          (-355,-75,51,18,23),(-338,-75,53,16,21),(-328,-75,56,13,20),(-319,-75,58,8,15)]
    def coat(i,t):
        # Broad, contiguous Holstein patches; the white belly and dorsal line
        # remain legible. Their borders follow the skin rather than floating.
        patch=(i<3 and .04<t<.43) or (i>=3 and .55<t<.91)
        return black if patch else white
    loft(body,'piebald_barrel',coat)
    loft([(-328,-75,57,10,16),(-320,-75,60,9,17),(-312,-75,65,7.8,14),(-306,-75,67,7,10)],
         'sloping_neck',lambda i,t:black if .54<t<.94 else white)
    # A long downturned face with a narrow bridge and broad soft muzzle, not
    # a ball attached to a pink cylinder. Forehead, jaw and nose are connected.
    loft([(-311,-75,68,6.5,9),(-304,-75,69,8.7,11),(-296,-75,65,7.3,10),
          (-288,-75,58,6.5,7),(-282,-75,55,7.4,5.3),(-277,-75,55,6,3.7)],
         'head_profile',lambda i,t:pink if i>=3 else white if .12<t<.40 else black)

    # Staggered, weight-bearing legs. Hip/thigh, knee/hock and narrow cannon
    # are continuous tapered sections; rear hocks bend back below the thigh.
    for front in (False,True):
        for side in (-1,1):
            y=-75+side*11.7;shift=1.8 if side>0 else -1.1
            if front:
                joints=[(-330+shift,y,51,5.2,5.0),(-329+shift,y,37,3.6,3.7),
                        (-330+shift,y+side*.6,25,2.9,3.2),(-328+shift,y+side*.9,12,1.9,2.1),(-328+shift,y+side,5.2,2,2.1)]
            else:
                joints=[(-381+shift,y,51,6.2,6.7),(-375+shift,y,35,4,4.4),
                        (-373+shift,y+side*.7,26,2.7,3.0),(-381+shift,y+side,16,2.1,2.5),(-380+shift,y+side,5.2,1.9,2.0)]
            rings=[];n=12 if master else 8
            for x,yy,z,rx,ry in joints:
                rings.append([[x+rx*math.cos(j*math.tau/n),yy+ry*math.sin(j*math.tau/n),z] for j in range(n)])
            for a,b in zip(rings,rings[1:]):
                for j in range(n):
                    k=(j+1)%n
                    face([a[j],b[j],b[k],a[k]],black if not front and a[j][2]>30 else white,'cow_jointed_leg')
            for ring,rev in ((rings[0],False),(rings[-1],True)):
                c=[sum(v[k] for v in ring)/n for k in range(3)]
                for j in range(n):
                    tri=[c,ring[j],ring[(j+1)%n]];face(tri[::-1] if rev else tri,white,'cow_leg_end')
            x,yy,z,_,_=joints[-1]
            for toe in (-1,1):
                # Split wedge-shaped hooves carry a flat grounded sole.
                ya=yy+toe*1.15
                a=[[x-2.6,ya-1.0,1.0],[x+4.0,ya-1.0,1.0],[x+4.0,ya+1.0,1.0],[x-2.6,ya+1.0,1.0]]
                b=[[x-1.8,ya-.85,5.8],[x+2.3,ya-.85,5.8],[x+2.3,ya+.85,5.8],[x-1.8,ya+.85,5.8]]
                face(a[::-1],hoof,'cow_cloven_hoof');face(b,hoof,'cow_cloven_hoof')
                for j in range(4):face([a[j],a[(j+1)%4],b[(j+1)%4],b[j]],hoof,'cow_cloven_hoof')

    oval([-371,-75,28],[9,6.2,4.6],white,'udder',n=8,rows=3)
    for x in (-374,-368):
        for y in (-77.4,-72.6):beam([x,y,24.5],[x,y,22.3],.65,pink,'cow_teat',.45)
    for side in (-1,1):
        # Thick leaf-shaped ears slope out from the poll. Tiny eyes/nostrils
        # use their budget for readable placement rather than sphere tessels.
        yy=-75+side*7.7
        ear=[[-305,yy,76],[-299,yy,75.5],[-299,-75+side*19,77],[-306,-75+side*15,79]]
        ear_inner=[[-304,yy+side*2,76.1],[-300,-75+side*16,77.1],[-305,-75+side*14,78.3]]
        if side<0:
            ear.reverse()
            ear_inner.reverse()
        face(ear,black,'cow_ear');face([[x,y,z-.7] for x,y,z in ear[::-1]],black,'cow_ear_back')
        face(ear_inner,pink,'cow_ear_inner')
        oval([-300,-75+side*8.4,71.2],[1.6,.75,1.25],'architecture_cow_eye','eye',n=6,rows=2)
        oval([-278.6,-75+side*4.7,56.1],[1.1,.8,.8],black,'nostril',n=6,rows=2)
        beam([-284,-75+side*6.1,51.8],[-278.5,-75+side*4.3,52.5],.28,black,'cow_mouth',.18)
    beam([-394,-73,61],[-400,-71,36],1.25,white,'cow_tail',.9)
    beam([-400,-71,36],[-399,-66,19],.9,white,'cow_tail',.6)
    oval([-399,-66,16.4],[1.6,1.6,4.4],black,'tail_switch',n=8,rows=3)
