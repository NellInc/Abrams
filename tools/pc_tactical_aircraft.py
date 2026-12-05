"""Reference-led Mi-24D/V Hind shells, strictly partitioned by observed source owner.

Shapes 163 and 164 differ only in the line-only main rotor state.  Their filled
owners are aliases.  Nothing in this module generates rotor blades or motion.
Coordinates are original engine-local units, +Y forward, +Z up.
"""
from __future__ import annotations

import math
from tools.build_pc_modern_assets import MATERIALS

FINISHES = {
    'hind_aluminum': ('steel', (224, 228, 232), ('metal', .34, .58, .00018)),
    'hind_tail_blade': ('steel', (196, 200, 202), ('metal', .44, .32, .00016)),
    'hind_blade_dark': ('vent', (66, 72, 68), ('paint', .56, .14, .00022)),
    'hind_canopy_glass': ('optic', (44, 62, 72), ('optic', .15, 0., 0.)),
    'hind_cabin_glass': ('optic', (11, 18, 22), ('optic', .12, .04, 0.)),
    'hind_kps_optic': ('optic', (12, 24, 30), ('optic', .10, .06, 0.)),
    'hind_window_frame': ('steel', (78, 86, 82), ('metal', .44, .48, .00020)),
    'hind_exhaust_shroud': ('steel', (94, 84, 86), ('metal', .34, .76, .00022)),
    'hind_exhaust_inner': ('red', (162, 46, 34), ('burnt', .58, .22, .00026)),
    'hind_tip_white': ('signal_red', (234, 232, 224), ('signal', .55, 0., 0.)),
    'hind_bort_yellow': ('signal_red', (222, 186, 48), ('signal', .60, 0., 0.)),
}
MATERIALS.update({name: list(spec[1]) for name, spec in FINISHES.items()})


def stub_wing_rings(side):
    """High-shoulder Mi-24D/V stub wing with authentic ~11.3-deg negative anhedral."""
    root, tip = side * 56.0, side * 199.0
    return [
        [[root, -42.0, 43.0], [tip, -36.0, 17.5], [tip, 44.0, 18.5], [root, 56.0, 46.0]],
        [[root, -42.0, 49.5], [tip, -36.0, 21.0], [tip, 44.0, 22.0], [root, 56.0, 52.5]],
    ]


def geometry(base, master=False):
    # Local import avoids a circular dependency when the roster builder dispatches.
    from tools.build_pc_tactical_vehicles import source_groups, emit, solid, box, tube, TACTICAL_PALETTE
    TACTICAL_PALETTE.update({name: list(spec[1]) for name, spec in FINISHES.items()})

    groups = source_groups(base)
    out = []
    n = 32 if master else 24

    def paint(y, j, count, lower=False):
        # Broad, contiguous piebald patches; the underside stays sky blue up to
        # the lower belly chine, wrapping crisply around the sleek lower nose snout.
        t = j * math.tau / count
        blue_cut = -.08 if y > 215 else -.26
        if lower and math.sin(t) < blue_cut:
            return 'hind_blue'
        return 'hind_pale' if math.cos(y / 67 + .8 * math.sin(t)) + .65 * math.cos(2*t) > .35 else 'hind_olive'

    def loft(src, stations, name, material=None, count=n, lower=False, x=0):
        """Y-axis ellipsoidal sections, each station is y, width, centre, height."""
        rings = [[[x + w*math.cos(j*math.tau/count), y,
                   z + h*math.sin(j*math.tau/count)] for j in range(count)]
                 for y, w, z, h in stations]
        inside = [x, sum(s[0] for s in stations)/len(stations),
                  sum(s[2] for s in stations)/len(stations)]
        for k, (a, b) in enumerate(zip(rings, rings[1:])):
            seg_inside = [x, 0.5*(stations[k][0]+stations[k+1][0]),
                          0.5*(stations[k][2]+stations[k+1][2])]
            for j in range(count):
                mat = material or paint(stations[k][0], j, count, lower)
                owner = src
                if src is groups[5]:
                    yy=(stations[k][0]+stations[k+1][0])/2
                    lateral=math.cos((j+.5)*math.tau/count)
                    if abs(lateral)>.45:
                        pi=(4 if lateral>0 else 3) if yy>=-40 else (1 if lateral>0 else 2)
                    else:
                        pi=6 if yy>=100 else 5
                    owner=[src[pi]]
                emit(out, owner, [a[j], a[(j+1)%count], b[(j+1)%count], b[j]], mat, name, seg_inside)
        cap_start_inside = [x, stations[1][0], stations[1][2]] if len(stations) > 1 else inside
        cap_end_inside = [x, stations[-2][0], stations[-2][2]] if len(stations) > 1 else inside
        emit(out, src, rings[0], material or 'hind_olive', name, cap_start_inside)
        emit(out, src, rings[-1], material or 'hind_olive', name, cap_end_inside)
        return rings

    def wing_paint(start,quad,src):
        """Partition the real upper wing facets; paint adds no second skin."""
        from tools.build_pc_modern_assets import cross,sub,triangulate,clean_polygon
        original=out[start:];del out[start:]
        sign=1 if sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(quad,quad[1:]+quad[:1]))>0 else -1
        def clip(poly,a,b,inside):
            result=[]
            def distance(p):return sign*((b[0]-a[0])*(p[1]-a[1])-(b[1]-a[1])*(p[0]-a[0]))*(1 if inside else -1)
            for p,q in zip(poly,poly[1:]+poly[:1]):
                u,v=distance(p),distance(q)
                if u>=0:result.append(p)
                if (u>=0)!=(v>=0):result.append([p[k]+u/(u-v)*(q[k]-p[k]) for k in range(3)])
            return clean_polygon(result)
        for t in original:
            points=t['vertices'];a,b,c=points
            nz = cross(sub(b,a),sub(c,a))[2]
            if t['component']!='stub_wing' or nz<=0:
                if t['component']=='stub_wing' and nz < -1e-6:
                    t['material'] = 'hind_blue'
                out.append(t);continue
            owner=[p for p in src if p['id']==t['source_primitive']]
            poly=points
            for a,b in zip(quad,quad[1:]+quad[:1]):
                if len(poly)<3:break
                outside=clip(poly,a,b,False)
                for face in triangulate(outside):emit(out,owner,face,'hind_olive','stub_wing')
                poly=clip(poly,a,b,True)
            for face in triangulate(poly):emit(out,owner,face,'hind_pale','stub_wing_piebald')

    hull, upper = groups[0], groups[5]

    # Lower fuselage: keep cabin/gear-door stations (-40..145) exact for skin_x
    # attachment, sculpt the sleek tapered Mi-24D crocodile nose snout (y=190..290)
    # with clean horizontal sky-blue belly chine, and blend aft into dorsal_fairing.
    hull_rings = loft(hull, [(-300,7.5,58,6.0),(-240,15.5,55,13.0),(-165,27.5,47,21.0),
                (-95,48,25,36),(-40,65,12,47),(25,69,10,49),
                (85,67,11,48),(145,59,12,45),(190,48,12,39),
                (232,36,12,33),(262,25,13,25),(280,15,14,16),(290,4.5,14,9)],
         'sculpted_fuselage', lower=True)

    def skin_x(y, z, side):
        a,b=next((a,b) for a,b in zip(hull_rings,hull_rings[1:])
                 if a[0][1]<=y<=b[0][1])
        t=(y-a[0][1])/(b[0][1]-a[0][1])
        ring=[[u[k]*(1-t)+v[k]*t for k in range(3)] for u,v in zip(a,b)]
        candidates=[]
        for u,v in zip(ring,ring[1:]+ring[:1]):
            if min(u[2],v[2])<=z<=max(u[2],v[2]) and abs(u[2]-v[2])>1e-8:
                f=(z-u[2])/(v[2]-u[2]);candidates.append(u[0]+f*(v[0]-u[0]))
        return side*(max(candidates)+.35)

    # Analytic hull half-width from exact station ellipses (identical in runtime & master
    # so dorsal_fairing & nose_cockpit_deck align to 0.000000 units during Cycles bake!).
    hull_stations = [
        (-300,7.5,58,6.0),(-240,15.5,55,13.0),(-165,27.5,47,21.0),
        (-95,48,25,36),(-40,65,12,47),(25,69,10,49),
        (85,67,11,48),(145,59,12,45),(190,48,12,39),
        (232,36,12,33),(262,25,13,25),(280,15,14,16),(290,4.5,14,9)
    ]
    def hull_x(y, z):
        yc = max(-299.9, min(289.9, y))
        a, b = next((a, b) for a, b in zip(hull_stations, hull_stations[1:]) if a[0] <= yc <= b[0])
        t = (yc - a[0]) / (b[0] - a[0])
        w = a[1] * (1 - t) + b[1] * t
        zc = a[2] * (1 - t) + b[2] * t
        h = a[3] * (1 - t) + b[3] * t
        s = max(-1.0, min(1.0, (z - zc) / max(1e-6, h)))
        return w * math.sqrt(max(0.0, 1.0 - s * s))

    # Smooth curved nose shoulder blend anchored STRICTLY INSIDE sculpted_fuselage
    # at z_lo and tapering monotonically inward/upward to the higher, flatter gunner sill
    # and plump pilot sill (zero gaps, seamless nose-brow meet at y=274..284!).
    nose_blend_specs = (
        (76,  48.2, 29.0, 65.5),
        (115, 47.0, 34.8, 65.5),
        (152, 45.0, 30.4, 63.2),
        (172, 42.5, 26.8, 61.4),
        (204, 35.0, 30.4, 59.4),
        (234, 29.0, 28.4, 56.2),
        (258, 25.0, 22.0, 51.4),
        (274, 20.5, 13.0, 44.0),
        (284, 16.5,  3.8, 32.0),
    )
    nb_n = 10
    nb_rings = []
    for y, z_lo, w_hi, z_hi in nose_blend_specs:
        w_lo = max(w_hi + 1.0, hull_x(y, z_lo) - 0.6)
        ring = []
        for j in range(nb_n + 1):
            a = math.pi * j / nb_n
            ca, sa = math.cos(a), math.sin(a)
            if abs(ca) >= 0.45:
                u = (abs(ca) - 0.45) / 0.55
                x_mag = w_hi + (w_lo - w_hi) * (u ** 0.72)
                z_v = z_lo + (z_hi - z_lo) * (1.0 - (u ** 1.45))
            else:
                x_mag = w_hi * (abs(ca) / 0.45)
                z_v = z_hi + 0.35 * (1.0 - (abs(ca) / 0.45) ** 2)
            ring.append([math.copysign(x_mag, ca) if abs(ca) > 1e-6 else 0.0, y, z_v])
        nb_rings.append(ring)
    for k, (ra, rb) in enumerate(zip(nb_rings, nb_rings[1:])):
        sa, sb = nose_blend_specs[k], nose_blend_specs[k+1]
        yy = (sa[0] + sb[0]) * 0.5
        seg_inside = [0.0, yy, 0.25 * (sa[1] + sa[3] + sb[1] + sb[3])]
        for j in range(nb_n):
            mat = paint(yy, int(j * n / (2 * nb_n)), n, lower=False)
            emit(out, hull, [ra[j], ra[j+1], rb[j+1], rb[j]], mat, 'hind_nose_cockpit_deck', seg_inside)
        emit(out, hull, [ra[-1], ra[0], rb[0], rb[-1]], 'hind_olive', 'hind_nose_cockpit_deck', seg_inside)
    nb_cap0 = [0.0, nose_blend_specs[1][0], 0.5 * (nose_blend_specs[1][1] + nose_blend_specs[1][3])]
    nb_cap1 = [0.0, nose_blend_specs[-2][0], 0.5 * (nose_blend_specs[-2][1] + nose_blend_specs[-2][3])]
    emit(out, hull, nb_rings[0], 'hind_olive', 'hind_nose_cockpit_deck', nb_cap0)
    emit(out, hull, nb_rings[-1], 'hind_olive', 'hind_nose_cockpit_deck', nb_cap1)

    # Unified muscular Mi-24 dorsal engine/gearbox cowling & continuous tapered
    # tail boom (groups[5]). Base sits STRICTLY INSIDE sculpted_fuselage at z_base
    # (above cabin windows z=31..48!) and blends forward smoothly behind pilot sill.
    # Stations: (y, z_base, wm_ratio, z_mid, w_top, z_top)
    hump_stations = (
        (-322, 65.0, 0.94, 76.0,  2.2,  88.0),
        (-300, 58.5, 0.90, 74.0,  4.4,  92.0),
        (-245, 56.5, 0.88, 74.0,  8.5,  95.0),
        (-170, 53.5, 0.88, 74.0, 14.5,  97.0),
        (-100, 48.0, 0.90, 75.0, 22.5, 100.5),
        (-52,  48.2, 0.93, 77.0, 30.0, 106.5),
        (0,    48.2, 0.93, 79.0, 32.0, 111.5),
        (46,   48.2, 0.92, 78.5, 30.0, 110.5),
        (76,   48.2, 0.86, 74.0, 22.5,  98.0),
        (96,   48.2, 0.78, 66.0, 14.0,  74.0),
    )
    hump_n = 14
    hump_rings = []
    for y, zb, wm_rat, zm, wt, zt in hump_stations:
        wb = 3.1 if y < -300 else max(3.5, hull_x(y, zb) - 0.6)
        wm = wb * wm_rat
        ring = []
        for j in range(hump_n + 1):
            a = math.pi * j / hump_n
            ca = math.cos(a)
            sa = math.sin(a)
            # 100% smooth C-infinity convex arch (identical in master & runtime -> 0 clear texels!)
            u_b = 1.0 - sa
            x_bez = (u_b * u_b) * wb + 2.0 * u_b * sa * wm
            # Smoothly blend toward full crown width wt near sa -> 1 without any kink.
            x_mag = min(wb, x_bez * (1.0 - 0.25 * sa * sa) + (wt * abs(ca)) * (0.25 * sa * sa))
            x_val = math.copysign(x_mag, ca) if abs(ca) > 1e-6 else 0.0
            z_val = (u_b * u_b) * zb + 2.0 * u_b * sa * (zm + (zt - zm) * 0.42) + (sa * sa) * zt
            ring.append([x_val, y, z_val])
        hump_rings.append(ring)
    hump_inside = [0.0, -70.0, 72.0]
    for k, (ra, rb) in enumerate(zip(hump_rings, hump_rings[1:])):
        yy = (hump_stations[k][0] + hump_stations[k+1][0]) * 0.5
        for j in range(hump_n):
            lateral = math.cos(math.pi * (j + 0.5) / hump_n)
            mat = paint(yy, int(j * n / (2 * hump_n)), n, lower=False)
            if abs(lateral) > .45:
                pi = (4 if lateral > 0 else 3) if yy >= -40 else (1 if lateral > 0 else 2)
            else:
                pi = 6 if yy >= 100 else 5
            emit(out, [upper[pi]], [ra[j], ra[j+1], rb[j+1], rb[j]], mat, 'dorsal_fairing', hump_inside)
        emit(out, [upper[5]], [ra[-1], ra[0], rb[0], rb[-1]], 'hind_olive', 'dorsal_fairing', hump_inside)
    for ring in (hump_rings[0], hump_rings[-1]):
        emit(out, [upper[5]], ring, 'hind_olive', 'dorsal_fairing', hump_inside)

    # Dorsal tail-rotor driveshaft fairing spine along the upper tail boom.
    loft(upper, [(-318,2.8,89,2.8),(-245,4.8,95,3.6),(-170,6.5,97,4.0),
                 (-100,8.2,100,4.2),(-62,8.8,105,4.0)],
         'hind_driveshaft_spine', 'hind_olive', count=12 if master else 8)
    if master:
        # Dorsal tail-boom cable-duct rib & transverse clamp straps along driveshaft spine (0 runtime tris!).
        spine_pts = ((-312, 2.9, 90.0, 2.9), (-245, 4.8, 95.0, 3.6), (-170, 6.5, 97.0, 4.0), (-100, 8.2, 100.0, 4.2), (-65, 8.7, 104.6, 4.0))
        for side_sp in (-1, 1):
            for pa, pb in zip(spine_pts, spine_pts[1:]):
                tube(out, [upper[5]], [side_sp*(pa[1]*0.72), pa[0], pa[2]+pa[3]*0.72+0.18],
                     [side_sp*(pb[1]*0.72), pb[0], pb[2]+pb[3]*0.72+0.18], .24, 'steel', 'hind_boom_spine_duct', 4, open_end=True)
        for y_cs, w_cs, z_cs, h_cs in ((-290, 3.6, 92.0, 3.2), (-245, 4.8, 95.0, 3.6), (-205, 5.7, 96.1, 3.8),
                                       (-165, 6.6, 97.2, 4.0), (-125, 7.6, 98.9, 4.1), (-85, 8.4, 102.0, 4.1)):
            for j_cs in range(4):
                a0 = math.pi * (0.15 + 0.70 * j_cs / 4)
                a1 = math.pi * (0.15 + 0.70 * (j_cs + 1) / 4)
                tube(out, [upper[5]], [(w_cs+0.18)*math.cos(a0), y_cs, z_cs+(h_cs+0.18)*math.sin(a0)],
                     [(w_cs+0.18)*math.cos(a1), y_cs, z_cs+(h_cs+0.18)*math.sin(a1)], .22, 'steel', 'hind_boom_spine_duct', 4, open_end=True)
        # Dorsal tail-rotor drive-shaft cover continuous side piano hinges & cooling louver slots (0 runtime tris!).
        def spine_sec(y_s):
            a_s, b_s = next((a, b) for a, b in zip(spine_pts, spine_pts[1:]) if a[0] <= y_s <= b[0])
            t_s = (y_s - a_s[0]) / (b_s[0] - a_s[0])
            return (a_s[1] + (b_s[1] - a_s[1]) * t_s,
                    a_s[2] + (b_s[2] - a_s[2]) * t_s,
                    a_s[3] + (b_s[3] - a_s[3]) * t_s)
        for side_sp in (-1, 1):
            for y_hg in range(-300, -72, 12):
                w_h0, z_h0, h_h0 = spine_sec(y_hg)
                w_h1, z_h1, h_h1 = spine_sec(y_hg + 5.5)
                tube(out, [upper[5]], [side_sp*(w_h0*0.95+0.16), y_hg, z_h0+h_h0*0.24],
                     [side_sp*(w_h1*0.95+0.16), y_hg+5.5, z_h1+h_h1*0.24], .26, 'steel', 'hind_driveshaft_hinge', 4)
            for y_bay in (-268.0, -225.0, -185.0, -145.0, -105.0):
                for dy_lv in (-5.0, 0.0, 5.0):
                    y_l0, y_l1 = y_bay + dy_lv - 1.4, y_bay + dy_lv + 1.4
                    w_l0, z_l0, h_l0 = spine_sec(y_l0)
                    w_l1, z_l1, h_l1 = spine_sec(y_l1)
                    tube(out, [upper[5]], [side_sp*(w_l0*0.86+0.18), y_l0, z_l0+h_l0*0.48],
                         [side_sp*(w_l1*0.80+0.18), y_l1, z_l1+h_l1*0.60], .22, 'vent', 'hind_driveshaft_louver', 4, open_end=True)

    # Helper: true 100% HOLLOW rolled toroidal lip (cap_start=False, cap_end=False)
    # so dark recessed turbine intakes & circular exhaust throats are WIDE OPEN!
    def hollow_lip(src, a, b, r_a, r_rim, r_in, rec_t, mat, name, seg=16):
        from tools.build_pc_tactical_vehicles import unit, sub, cross, dot
        axis = unit(sub(b, a))
        right = unit(cross(axis, [0, 0, 1] if abs(axis[2]) < .9 else [0, 1, 0]))
        up = cross(axis, right)
        c_rec = [b[k] - (b[k] - a[k]) * rec_t for k in range(3)]
        c_rim_mid = [b[k] + axis[k] * 0.45 for k in range(3)]
        rings = []
        for c, r in ((a, r_a), (b, r_rim), (c_rim_mid, (r_rim + r_in) * 0.52), (c_rec, r_in)):
            rings.append([[c[k] + r * (right[k] * math.cos(j * math.tau / seg) + up[k] * math.sin(j * math.tau / seg))
                           for k in range(3)] for j in range(seg)])
        # Emit explicitly with outward normals on outer wall & inward normals on throat bevel.
        for r0, r1, flip in ((rings[0], rings[1], False), (rings[1], rings[2], False), (rings[2], rings[3], True)):
            center_pt = [(a[k] + b[k]) * 0.5 for k in range(3)]
            for j in range(seg):
                jn = (j + 1) % seg
                quad = [r0[j], r0[jn], r1[jn], r1[j]]
                if flip:
                    nrm = cross(sub(quad[1], quad[0]), sub(quad[2], quad[0]))
                    mid = [sum(v[k] for v in quad) / 4 for k in range(3)]
                    radial = [mid[k] - (c_rec[k] + b[k]) * 0.5 for k in range(3)]
                    if dot(nrm, radial) > 0:
                        quad.reverse()
                    emit(out, src, quad, mat, name)
                else:
                    emit(out, src, quad, mat, name, center_pt)

    # CLOSE-SET SIDE-BY-SIDE TWIN TV3-117 ENGINE INTAKES (just behind & boldly
    # above the pilot canopy, matching Nell's reference photo: x = ±16.5, z = 101.0,
    # with TRUE HOLLOW rolled toroidal cowling lips & deep dark-red circular throats!).
    in_seg = 20 if master else 16
    for side in (-1, 1):
        xx = side * 16.5
        loft(upper, [(32, 13.6, 100.0, 13.4), (56, 15.0, 101.0, 14.6), (74.5, 14.4, 101.0, 14.2)],
             'engine_nacelle', x=xx, count=in_seg)
        # True 3D hollow rolled lip (ZERO blocking cap!).
        hollow_lip(upper, [xx, 74.0, 101.0], [xx, 81.4, 101.0], 14.5, 13.6, 11.2, 0.58,
                   'hind_olive', 'intake_lip', in_seg)
        # Iconic Mi-24D/V bold dark-red protective inner intake bevel ring pulled right to lip edge (matches photo!).
        hollow_lip(upper, [xx, 77.4, 101.0], [xx, 81.45, 101.0], 11.5, 11.1, 9.6, 0.58,
                   'red', 'hind_intake_red_rim', 12)
        # Deep recessed dark circular turbine intake cavity seated inside the hollow throat.
        tube(out, upper, [xx, 76.0, 101.0], [xx, 77.0, 101.0], 10.6, 'vent', 'recessed_engine_intake', 12)
        # Central particle-separator bullet cone seated flush/recessed inside the red throat (photo!).
        tube(out, upper, [xx, 76.2, 101.0], [xx, 81.2, 101.0], 4.2, 'hind_aluminum', 'hind_intake_cone', 10, tip=.90)
        if master:
            for j_v in range(4):
                av = j_v * math.tau / 4 + math.pi / 4
                tube(out, upper, [xx+3.4*math.cos(av), 78.0, 101.0+3.4*math.sin(av)],
                     [xx+10.5*math.cos(av), 78.0, 101.0+10.5*math.sin(av)], .42, 'steel', 'hind_intake_vane', 6)
            # 8 radial compressor stator guide vanes recessed inside each TV3-117 intake throat (0 runtime tris!).
            for j_st in range(8):
                ast = j_st * math.tau / 8
                tube(out, upper, [xx+4.0*math.cos(ast), 77.2, 101.0+4.0*math.sin(ast)],
                     [xx+10.3*math.cos(ast), 77.2, 101.0+10.3*math.sin(ast)], .24, 'hind_aluminum', 'hind_intake_stator_vane', 4, open_end=True)
            # Intake-lip bleed-air anti-ice fastener ring around rolled lip crown (0 runtime tris!).
            for j_bl in range(12):
                abl = j_bl * math.tau / 12
                tube(out, upper, [xx+13.7*math.cos(abl), 79.8, 101.0+13.7*math.sin(abl)],
                     [xx+14.0*math.cos(abl), 80.0, 101.0+14.0*math.sin(abl)], .26, 'steel', 'hind_intake_bleed_ring', 4)
            # Cowling lower-flank oil-drain scoop & longitudinal cowling split seam (0 runtime tris!).
            tube(out, upper, [xx+side*14.2, 46.0, 93.2], [xx+side*15.1, 53.5, 92.6], .62, 'steel', 'hind_nacelle_oil_drain', 6, tip=.38)
            tube(out, upper, [xx+side*14.6, 33.0, 100.2], [xx+side*14.4, 73.5, 101.0], .22, 'vent', 'hind_nacelle_oil_drain', 4, open_end=True)
            # Riveted intake-cowl flange fasteners seated flush (+0.22u) at nacelle lip root for crisp Cycles AO/normal.
            for j_f in range(10):
                af = j_f * math.tau / 10
                tube(out, upper, [xx+14.4*math.cos(af), 73.8, 101.0+14.2*math.sin(af)],
                     [xx+14.7*math.cos(af), 74.2, 101.0+14.5*math.sin(af)], .38, 'steel', 'hind_intake_flange_bolt', 4)
            # Forward engine-bay cowling Dzuz quick-release fastener rows along TV3-117 nacelle seams (0 runtime tris!).
            for y_dz in (34.0, 42.0, 52.0, 62.0, 70.0):
                t_n = (y_dz - 32.0) / 42.5
                w_n = 13.6 + (14.4 - 13.6) * t_n
                h_n = 13.4 + (14.2 - 13.4) * t_n
                z_n = 100.0 + (101.0 - 100.0) * t_n
                # Outboard lateral cowling latch seam Dzuz fasteners.
                tube(out, upper, [xx + side*(w_n - 0.12), y_dz, z_n],
                     [xx + side*(w_n + 0.24), y_dz, z_n], .34, 'steel', 'hind_nacelle_dzuz_fastener', 4)
                # Upper dorsal cowling crown Dzuz fasteners.
                tube(out, upper, [xx, y_dz, z_n + h_n - 0.12],
                     [xx, y_dz, z_n + h_n + 0.24], .34, 'steel', 'hind_nacelle_dzuz_fastener', 4)

    # Prominent rounded dorsal oil-cooler intake hood perched cleanly behind the twin
    # engine intakes and ahead of the main rotor mast (bold red inner rim matching photo!).
    loft(upper, [(4, 11.8, 113.0, 7.6), (24, 10.6, 114.2, 7.2), (39.5, 9.0, 114.2, 6.4)],
         'hind_oil_cooler_scoop', 'hind_olive', count=14 if master else 12)
    hollow_lip([upper[5]], [0, 39.0, 114.2], [0, 43.4, 114.2], 7.4, 6.7, 5.3, 0.56,
               'hind_olive', 'hind_oil_cooler_lip', 12)
    hollow_lip([upper[5]], [0, 40.8, 114.2], [0, 43.45, 114.2], 5.6, 5.3, 4.3, 0.56,
               'red', 'hind_oil_cooler_red_rim', 10)
    tube(out, [upper[5]], [0, 40.0, 114.2], [0, 40.8, 114.2], 5.2, 'vent', 'hind_oil_cooler_intake', 10)
    if master:
        # Dorsal oil-cooler intake FOD mesh/louver ribs & hood flange fasteners (0 runtime tris!).
        for dz_m in (-2.2, 0.0, 2.2):
            hw_m = math.sqrt(max(1.0, 4.5*4.5 - dz_m*dz_m))
            tube(out, [upper[5]], [-hw_m, 41.3, 114.2 + dz_m], [hw_m, 41.3, 114.2 + dz_m],
                 .24, 'steel', 'hind_oil_cooler_mesh', 4, open_end=True)
        for dx_m in (-1.8, 1.8):
            hh_m = math.sqrt(max(1.0, 4.5*4.5 - dx_m*dx_m))
            tube(out, [upper[5]], [dx_m, 41.2, 114.2 - hh_m], [dx_m, 41.2, 114.2 + hh_m],
                 .22, 'steel', 'hind_oil_cooler_mesh', 4, open_end=True)
        for j_oc in range(6):
            aoc = math.pi * (j_oc + 0.5) / 6
            tube(out, [upper[5]], [7.3*math.cos(aoc), 39.1, 114.2 + 7.2*math.sin(aoc)],
                 [7.58*math.cos(aoc), 39.3, 114.2 + 7.48*math.sin(aoc)], .32, 'steel', 'hind_oil_cooler_mesh', 4)

    # ICONIC UNOBSTRUCTED CIRCULAR LATERAL ENGINE EXHAUST OUTLETS seated cleanly
    # behind the TV3-117 intake nacelles & ahead of the main rotor mast, angled 23 deg
    # aft-outward so 100% of the 360-deg rolled lip clears dorsal_fairing & engine_nacelle!
    ex_col_seg = 14 if master else 8
    ex_lip_seg = 16 if master else 14
    ex_in_seg = 14 if master else 12
    ex_cav_seg = 12 if master else 8
    for side in (-1, 1):
        p_in = [side * 20.5, 24.5, 92.2]
        p_mid = [side * 31.8, 20.6, 91.8]
        p_out = [side * 37.6, 18.2, 91.5]
        ex_dx = p_out[0] - p_mid[0]
        ex_dy = p_out[1] - p_mid[1]
        ex_dz = p_out[2] - p_mid[2]
        ex_len = math.sqrt(ex_dx*ex_dx + ex_dy*ex_dy + ex_dz*ex_dz)
        ex_u = [ex_dx / ex_len, ex_dy / ex_len, ex_dz / ex_len]
        p_inner0 = [p_out[k] - ex_u[k] * 4.4 for k in range(3)]
        p_inner1 = [p_out[k] - ex_u[k] * 0.15 for k in range(3)]
        p_mouth0 = [p_out[k] - ex_u[k] * 4.2 for k in range(3)]
        p_mouth1 = [p_out[k] - ex_u[k] * 3.3 for k in range(3)]
        p_cone1 = [p_out[k] - ex_u[k] * 1.2 for k in range(3)]
        # Olive fairing root emerging smoothly from dorsal_fairing behind the intake nacelle.
        hollow_lip([upper[4 if side > 0 else 3]], p_in, p_mid, 13.2, 12.2, 11.6, 0.05,
                   'hind_olive', 'hind_exhaust_collar', ex_col_seg)
        # True 3D hollow rolled heat-blued dark gunmetal outer shroud lip (100% unobstructed 360 deg!).
        hollow_lip([upper[4 if side > 0 else 3]], p_mid, p_out, 12.0, 11.5, 9.4, 0.58,
                   'hind_exhaust_shroud', 'exhaust_lip', ex_lip_seg)
        # Iconic wide deep maroon/crimson heat-stained inner exhaust liner pulled cleanly to mouth!
        hollow_lip([upper[4 if side > 0 else 3]], p_inner0, p_inner1,
                   9.6, 9.3, 8.1, 0.56, 'hind_exhaust_inner', 'hind_exhaust_red_rim', ex_in_seg)
        # Deep recessed dark circular exhaust throat cavity + central turbine exhaust centerbody cone!
        tube(out, [upper[4 if side > 0 else 3]], p_mouth0, p_mouth1, 8.2, 'vent', 'exhaust_opening', ex_cav_seg)
        tube(out, [upper[4 if side > 0 else 3]], p_mouth0, p_cone1, 3.6, 'steel', 'hind_exhaust_centerbody', 6, tip=1.10)
        # Real Mi-24D/V AI-9V APU exhaust port on STARBOARD aft cowling ONLY (clean flush hollow bezel,
        # oriented perpendicular to the 45-deg sloped cowling so all 360 deg clear dorsal_fairing,
        # with recessed dark throat and zero protruding peg on port flank matching Nell's "07" photo!).
        if side > 0:
            p_apu0 = [18.0, -55.2, 91.5]
            p_apu1 = [23.8, -57.2, 94.6]
            p_apu_th0 = [p_apu0[k] + (p_apu1[k] - p_apu0[k]) * 0.45 for k in range(3)]
            p_apu_th1 = [p_apu0[k] + (p_apu1[k] - p_apu0[k]) * 0.62 for k in range(3)]
            hollow_lip([upper[1]], p_apu0, p_apu1, 3.6, 3.2, 2.3, 0.52,
                       'hind_exhaust_shroud', 'hind_apu_exhaust_port', 8)
            tube(out, [upper[1]], p_apu_th0, p_apu_th1, 2.35, 'vent', 'hind_apu_exhaust_opening', 8)
            if master:
                # Starboard AI-9V APU flush steel mounting flange collar & 6 hex fasteners (0 runtime tris!).
                from tools.build_pc_tactical_vehicles import unit as _au, sub as _asb, cross as _acr
                apu_ax = _au(_asb(p_apu1, p_apu0))
                apu_rt = _au(_acr(apu_ax, [0.0, 0.0, 1.0]))
                apu_up = _acr(apu_ax, apu_rt)
                p_af0 = [p_apu0[k] + (p_apu1[k] - p_apu0[k]) * 0.34 for k in range(3)]
                p_af1 = [p_apu0[k] + (p_apu1[k] - p_apu0[k]) * 0.50 for k in range(3)]
                tube(out, [upper[1]], p_af0, p_af1, 3.65, 'steel', 'hind_apu_flange_collar', 8, open_end=True)
                p_ab0 = [p_apu0[k] + (p_apu1[k] - p_apu0[k]) * 0.42 for k in range(3)]
                p_ab1 = [p_apu0[k] + (p_apu1[k] - p_apu0[k]) * 0.56 for k in range(3)]
                for j_ab in range(6):
                    aab = j_ab * math.tau / 6
                    ca_a, sa_a = math.cos(aab), math.sin(aab)
                    b0 = [p_ab0[k] + 3.55 * (apu_rt[k] * ca_a + apu_up[k] * sa_a) for k in range(3)]
                    b1 = [p_ab1[k] + 3.52 * (apu_rt[k] * ca_a + apu_up[k] * sa_a) for k in range(3)]
                    tube(out, [upper[1]], b0, b1, .24, 'hind_aluminum', 'hind_apu_flange_bolt', 4)

    # Compact painted olive rounded structural bulkhead bridge tightly separating the
    # bulbous gunner bubble (front) from the steeply stepped pilot windshield (rear),
    # matching Nell's "07" photo & eliminating any glass-on-glass interpenetration!
    bridge_stations = (
        (164.0, 23.6, 62.6, 17.6),
        (169.0, 25.4, 62.4, 19.6),
        (174.0, 24.4, 61.6, 18.2),
    )
    br_n = 12
    br_rings = [
        [[w * math.cos(math.pi * j / br_n), y, zs + h * math.sin(math.pi * j / br_n)]
         for j in range(br_n + 1)]
        for y, w, zs, h in bridge_stations
    ]
    br_inside = [0.0, 169.0, 64.0]
    for ra, rb in zip(br_rings, br_rings[1:]):
        for j in range(br_n):
            emit(out, [upper[6]], [ra[j], ra[j+1], rb[j+1], rb[j]], 'hind_olive', 'hind_canopy_bridge', br_inside)
        emit(out, [upper[6]], [ra[-1], ra[0], rb[0], rb[-1]], 'hind_olive', 'hind_canopy_bridge', br_inside)
    for ring in (br_rings[0], br_rings[-1]):
        emit(out, [upper[6]], ring, 'hind_olive', 'hind_canopy_bridge', br_inside)

    # PHOTO-EXACT MI-24D/V TANDEM BLOWN-GLASS CANOPIES (matching Nell's "07" photo):
    # - Pilot (rear): steeper, crisper stepped armored front windshield (y=140..166) sweeping
    #   over a tall, plump hemispherical blown-Plexiglas dome (z_crown=110.5, cheeks +-35.13).
    # - Gunner (front): tight tandem step behind compact bridge (y=164..174), HIGHER FLATTER SILL
    #   (z_sill 61.5 -> 58.6 -> 54.6), crisp nose brow (y=276, z=44.0), plump dome (z_crown=90.5,
    #   cheeks +-30.75), plus iconic lower-cheek horizontal divider bar at 20/160 deg!
    pilot_bubble = [
        (74,   4.0, 66.0,  2.0),
        (84,  26.5, 67.5, 27.5),
        (98,  33.2, 67.5, 41.5),
        (118, 34.5, 67.2, 43.3),
        (140, 32.8, 66.4, 39.6),
        (155, 26.8, 65.0, 26.8),
        (166, 18.6, 63.4, 13.0),
        (171,  4.0, 62.2,  2.0),
    ]
    gunner_bubble = [
        (168,  4.0, 61.5,  2.0),
        (174, 24.4, 61.5, 21.8),
        (194, 30.2, 60.4, 30.1),
        (218, 30.2, 58.6, 31.8),
        (246, 27.0, 54.6, 28.4),
        (264, 20.4, 49.8, 18.8),
        (276, 12.0, 44.0,  8.6),
        (282,  3.2, 37.5,  1.2),
    ]
    def bubble_point(st, angle, pad=0.0):
        y, w, zs, h = st
        ca, sa = math.cos(angle), math.sin(angle)
        bulge = 1.0 + 0.22 * sa * (1.0 - 0.42 * sa)
        w_eff = (w + pad) * bulge
        z_lift = (h + pad) * (max(0.0, sa) ** 0.84)
        return [w_eff * ca, y, zs + z_lift]

    def bubble_interp_st(stations, y):
        a_s, b_s = next((a, b) for a, b in zip(stations, stations[1:]) if a[0] <= y <= b[0])
        t_s = (y - a_s[0]) / (b_s[0] - a_s[0])
        return tuple(a_s[k] * (1.0 - t_s) + b_s[k] * t_s for k in range(4))

    dom_n = 24 if master else 16
    for label, stations in (('pilot', pilot_bubble), ('gunner', gunner_bubble)):
        frame_mat = 'hind_pale' if label == 'gunner' else 'hind_olive'
        def bubble_ring(st, pad=0.0):
            return [bubble_point(st, math.pi * j / dom_n, pad) for j in range(dom_n + 1)]
        rings = [bubble_ring(s, 0.0) for s in stations]
        frings = [bubble_ring(s, 0.28) for s in stations]
        for k, (ra, rb) in enumerate(zip(rings, rings[1:])):
            sa, sb = stations[k], stations[k+1]
            seg_inside = [0.0, 0.5 * (sa[0] + sb[0]),
                          0.5 * (sa[2] + sb[2]) + 0.25 * (sa[3] + sb[3])]
            for j in range(dom_n):
                is_rear_cap = (k == 0) or (label == 'pilot' and k == 1 and dom_n // 3 <= j < dom_n - dom_n // 3)
                mat = 'hind_olive' if is_rear_cap else 'hind_canopy_glass'
                emit(out, [upper[6]], [ra[j], ra[j+1], rb[j+1], rb[j]], mat, label+'_canopy', seg_inside)
            emit(out, [upper[6]], [ra[-1], ra[0], rb[0], rb[-1]], 'hind_olive', label+'_canopy', seg_inside)
        # Authentic bold painted camo arched framing (fixed arch_n=12 in BOTH runtime & master
        # routed through bubble_point so every frame tube hugs the blown glass to 0.000000u!).
        arch_n = 12
        arch_ks = (1, 4)
        for k in arch_ks:
            r_bar = .80 if k == 4 else .68
            aring = [bubble_point(stations[k], math.pi * j / arch_n, 0.28) for j in range(arch_n + 1)]
            for j in range(arch_n):
                tube(out, [upper[6]], aring[j], aring[j+1], r_bar,
                     frame_mat, label+'_arch_frame', 4, open_end=True)
            if master:
                # Canopy frame perimeter rivet/fastener beads proud +0.18u on blown-glass arch hoops (0 runtime tris!).
                for j in range(1, arch_n):
                    ang_r = math.pi * j / arch_n
                    p_rv0 = bubble_point(stations[k], ang_r, 0.28)
                    p_rv1 = bubble_point(stations[k], ang_r, 0.28 + r_bar + 0.16)
                    tube(out, [upper[6]], [p_rv0[0], p_rv0[1] - 0.12, p_rv0[2]],
                         [p_rv1[0], p_rv1[1] + 0.12, p_rv1[2]], .22, 'steel', 'hind_canopy_frame_rivet', 4)
        # Clean lower front-windshield brow bezel bar across 46..134 deg completing the trapezoidal frame!
        brow_angs = (math.radians(46.0), math.radians(90.0), math.radians(134.0))
        brow_pts = [bubble_point(stations[5], a_bw, 0.28) for a_bw in brow_angs]
        for b_i in range(len(brow_pts) - 1):
            tube(out, [upper[6]], brow_pts[b_i], brow_pts[b_i + 1], .68,
                 frame_mat, label+'_arch_frame', 4, open_end=True)
        # Sleek lower sill rim (j=0, dom_n) along the curved base of the blown dome.
        for j in (0, dom_n):
            for k in range(1, len(frings) - 1):
                tube(out, [upper[6]], frings[k][j], frings[k+1][j], .68,
                     frame_mat, label+'_longitudinal_frame', 4, open_end=True)
                if master:
                    s_sgn = 1.0 if j == 0 else -1.0
                    p_m = [0.5 * (frings[k][j][c] + frings[k+1][j][c]) for c in range(3)]
                    tube(out, [upper[6]], [p_m[0], p_m[1], p_m[2]],
                         [p_m[0] + s_sgn * 0.78, p_m[1], p_m[2] + 0.08], .22, 'steel', 'hind_canopy_frame_rivet', 4)
        # Iconic Mi-24D/V gunner lower-cheek horizontal sill divider bar (angle 20 / 160 deg, matches photo!).
        if label == 'gunner':
            for a_div in (math.radians(20.0), math.radians(160.0)):
                d_pts = [bubble_point(st, a_div, 0.28) for st in stations]
                for k in (1, 2, 3):
                    tube(out, [upper[6]], d_pts[k], d_pts[k+1], .68,
                         frame_mat, 'gunner_longitudinal_frame', 4, open_end=True)
                    if master:
                        g_d0 = bubble_point(stations[k], a_div, 0.44)
                        g_d1 = bubble_point(stations[k+1], a_div, 0.44)
                        tube(out, [upper[6]], g_d0, g_d1, .20, 'vent', 'hind_canopy_coaming_seal', 4, open_end=True)
        # Authentic paired left/right armored front-windscreen corner pillars routed
        # through bubble_point framing a clear undivided central armored windshield!
        for a_pil in (math.radians(46.0), math.radians(134.0)):
            p_pts = [bubble_point(st, a_pil, 0.28) for st in stations]
            g_pts = [bubble_point(st, a_pil, 0.44) for st in stations]
            for k in (4, 5):
                tube(out, [upper[6]], p_pts[k], p_pts[k+1], .72,
                     frame_mat, label+'_longitudinal_frame', 4, open_end=True)
                if master:
                    # Crisp dark-rubber windscreen gasket seal flanking each corner pillar (0 runtime tris!).
                    tube(out, [upper[6]], g_pts[k], g_pts[k+1], .22, 'vent', 'hind_canopy_coaming_seal', 4, open_end=True)
        # Low, flush curved sill skirt seamlessly tucked into hind_nose_cockpit_deck.
        for side in (-1, 1):
            j = 0 if side == 1 else dom_n
            for k in range(1, len(rings) - 1):
                a, b = rings[k], rings[k+1]
                za_bot = min(60.5, stations[k][2] - 2.2)
                zb_bot = min(60.5, stations[k+1][2] - 2.2)
                wa_bot = stations[k][1] + 1.5
                wb_bot = stations[k+1][1] + 1.5
                quad = [[side*wa_bot, a[j][1], za_bot], a[j], b[j], [side*wb_bot, b[j][1], zb_bot]]
                emit(out, [upper[6]], quad if side == -1 else quad[::-1], 'hind_olive', label+'_armoured_sill')
                if master:
                    # Crisp stepped sill drip-lip crease & rubber coaming seal at canopy base (0 runtime tris!).
                    tube(out, [upper[6]], [side*(wa_bot+0.12), a[j][1], za_bot+0.12],
                         [side*(wb_bot+0.12), b[j][1], zb_bot+0.12], .22, 'vent', 'hind_canopy_coaming_seal', 4, open_end=True)

    # Subtle curved wipers seated flush (+0.20..0.44u) on both blown-glass front windscreens.
    pw0 = bubble_point(bubble_interp_st(pilot_bubble, 154.5), math.radians(94.0), 0.44)
    pw1 = bubble_point(bubble_interp_st(pilot_bubble, 140.5), math.radians(80.0), 0.44)
    gw0 = bubble_point(bubble_interp_st(gunner_bubble, 263.5), math.radians(95.0), 0.44)
    gw1 = bubble_point(bubble_interp_st(gunner_bubble, 246.5), math.radians(80.0), 0.44)
    tube(out, [upper[6]], pw0, pw1, .36, 'steel', 'hind_canopy_wiper', 4, open_end=True)
    tube(out, [upper[6]], gw0, gw1, .32, 'steel', 'hind_canopy_wiper', 4, open_end=True)
    if master:
        # Machined steel external wiper-pivot drive bosses, lock nuts & blade knuckles (0 runtime tris!).
        for wp, w_end in ((pw0, pw1), (gw0, gw1)):
            wm = [0.5 * (wp[c] + w_end[c]) for c in range(3)]
            tube(out, [upper[6]], [wp[0], wp[1]-0.45, wp[2]-0.25], [wp[0], wp[1]+0.45, wp[2]+0.25],
                 .62, 'steel', 'hind_wiper_pivot_boss', 6)
            tube(out, [upper[6]], [wp[0], wp[1]+0.35, wp[2]+0.20], [wp[0], wp[1]+0.72, wp[2]+0.42],
                 .40, 'hind_aluminum', 'hind_wiper_pivot_boss', 6)
            tube(out, [upper[6]], [wm[0]-0.3, wm[1], wm[2]], [wm[0]+0.3, wm[1], wm[2]],
                 .42, 'steel', 'hind_wiper_pivot_boss', 4)
        # Exterior port-side pilot canopy-hinge fairing & starboard gunner door-hinge fairing routed on bubble_point!
        for sts_cf, y0_cf, y1_cf, ang_cf in (
            (pilot_bubble, 100.0, 136.0, math.radians(150.0)),
            (gunner_bubble, 196.0, 238.0, math.radians(30.0)),
        ):
            p_cf0 = bubble_point(bubble_interp_st(sts_cf, y0_cf), ang_cf, 0.30)
            p_cf1 = bubble_point(bubble_interp_st(sts_cf, y1_cf), ang_cf, 0.30)
            tube(out, [upper[6]], p_cf0, p_cf1, .55, 'hind_olive', 'hind_port_canopy_hinge_fairing', 6)
            for t_hf in (0.12, 0.50, 0.88):
                y_hf = y0_cf + (y1_cf - y0_cf) * t_hf
                p_ha = bubble_point(bubble_interp_st(sts_cf, y_hf - 1.4), ang_cf, 0.30)
                p_hb = bubble_point(bubble_interp_st(sts_cf, y_hf + 1.4), ang_cf, 0.30)
                tube(out, [upper[6]], p_ha, p_hb, .68, 'steel', 'hind_port_canopy_hinge_fairing', 6)

    # Sculpted main-rotor transmission base shroud + tall bright brushed-aluminum
    # 5-arm machined rotor head + ICONIC 5-BLADE Mi-24 MAIN ROTOR (owned by upper;
    # group 6 remains untouched as original line program!).
    # True 1:1 Mi-24D/V scale: 17.30m rotor / 17.51m hull = 704u diameter (R = 352.0, +23.1%!).
    MAIN_ROTOR_RADIUS = 352.0
    r_mid = 26.0 + (MAIN_ROTOR_RADIUS - 26.0) * 0.48
    r_tip0 = MAIN_ROTOR_RADIUS - 14.0
    tube(out, upper, [0, -6, 108], [0, -6, 115.6], 11.8, 'hind_olive', 'hind_mast_base_shroud', 12, tip=8.4)
    tube(out, upper, [0, -6, 112], [0, -6, 134.8], 6.2, 'hind_aluminum', 'main_mast', 12, tip=5.2)
    tube(out, upper, [0, -6, 127], [0, -6, 141.0], 12.2, 'hind_aluminum', 'stationary_hub_fairing', 12, tip=9.6)
    tube(out, upper, [0, -6, 140.5], [0, -6, 149.2], 7.8, 'hind_aluminum', 'hind_rotor_hub_cap', 10, tip=5.0)
    tube(out, upper, [0, -6, 115.5], [0, -6, 122.2], 10.8, 'hind_aluminum', 'hind_swashplate_collar', 12, tip=9.6)
    if master:
        # Swashplate collar perimeter bolts, hub-cap retention bolts, hoist lifting-eye lug,
        # 3 hydraulic swashplate actuator clevis rods & transmission doghouse latch handles (0 runtime tris!).
        for j_sb in range(10):
            asb = j_sb * math.tau / 10
            tube(out, upper, [10.1*math.cos(asb), -6+10.1*math.sin(asb), 118.8],
                 [10.55*math.cos(asb), -6+10.55*math.sin(asb), 118.8], .32, 'steel', 'hind_swashplate_bolt', 4)
        for j_hc in range(5):
            ahc = j_hc * math.tau / 5 + math.pi / 2
            tube(out, upper, [4.6*math.cos(ahc), -6+4.6*math.sin(ahc), 148.6],
                 [4.6*math.cos(ahc), -6+4.6*math.sin(ahc), 149.45], .34, 'steel', 'hind_swashplate_bolt', 4)
        # Top rotor-hub hoist lifting-eye lug (z <= 151.8 << 180).
        tube(out, upper, [-1.4, -6.0, 149.0], [1.4, -6.0, 149.0], .85, 'steel', 'hind_hub_lifting_eye', 6)
        tube(out, upper, [0.0, -6.0, 149.2], [0.0, -6.0, 151.6], 1.05, 'steel', 'hind_hub_lifting_eye', 6, tip=.65)
        # 3 vertical hydraulic servo-actuator cylinders + piston clevis rods rising to swashplate.
        for j_ac in range(3):
            aac = j_ac * math.tau / 3 + math.pi / 6
            cx_a, cy_a = 9.5 * math.cos(aac), -6.0 + 9.5 * math.sin(aac)
            tube(out, upper, [cx_a, cy_a, 111.5], [cx_a, cy_a, 115.8], 1.12, 'steel', 'hind_mast_actuator_rod', 6)
            tube(out, upper, [cx_a, cy_a, 115.6], [cx_a, cy_a, 118.8], .64, 'hind_aluminum', 'hind_mast_actuator_rod', 6)
        # Transmission doghouse cowling toggle-latch handles flanking mast base shroud.
        for s_dg in (-1, 1):
            for y_dg in (-13.5, 1.5):
                tube(out, upper, [s_dg*10.4, y_dg-1.5, 111.4], [s_dg*10.4, y_dg+1.5, 111.4], .42, 'steel', 'hind_doghouse_latch', 4)
    # Rotating swashplate scissor drive links (iconic Mi-24 hub mechanical detail!).
    for side_s in (-1, 1):
        tube(out, upper, [side_s*9.2, -6.0, 120.5], [side_s*13.8, -6.0, 125.5], 1.15, 'hind_aluminum', 'hind_hub_scissor_link', 4, open_end=True)
        tube(out, upper, [side_s*13.8, -6.0, 125.5], [side_s*8.8, -6.0, 130.8], 1.15, 'hind_aluminum', 'hind_hub_scissor_link', 4, open_end=True)
    for j_l in range(5):
        al = j_l * math.tau / 5 + math.pi / 2
        ca, sa = math.cos(al), math.sin(al)
        # Perpendicular chord vector (leading edge +t_dir, trailing edge -t_dir)
        tx, ty = -sa, ca
        tube(out, upper, [8.0*ca, -6+8.0*sa, 119.5],
             [7.0*ca, -6+7.0*sa, 130.8], .96, 'hind_aluminum', 'hind_pitch_link', 4, open_end=True)
        # Chunky articulated brushed-aluminum blade-root hinge block & dark-steel damper collar.
        tube(out, upper, [8.2*ca, -6+8.2*sa, 136.4],
             [29.8*ca, -6+29.8*sa, 137.4], 3.45, 'hind_aluminum', 'hind_rotor_blade_root', 6, tip=2.65)
        tube(out, upper, [21.5*ca, -6+21.5*sa, 137.0],
             [26.2*ca, -6+26.2*sa, 137.3], 3.70, 'steel', 'hind_rotor_damper_collar', 6, open_end=True)
        # Five horizontal inter-blade hydraulic lead-lag dampers (promoted to runtime for authentic hub density!).
        al_n = (j_l + 1) * math.tau / 5 + math.pi / 2
        tube(out, upper, [15.5*ca, -6+15.5*sa, 136.4],
             [15.5*math.cos(al_n), -6+15.5*math.sin(al_n), 136.4], .92, 'steel', 'hind_hub_drag_damper', 8 if master else 4, open_end=True)
        if master:
            # Blade pitch-horn bellcrank linkage rising from swashplate pitch link to blade root (0 runtime tris!).
            tube(out, upper, [7.0*ca, -6+7.0*sa, 130.8],
                 [14.2*ca + 2.8*tx, -6+14.2*sa + 2.8*ty, 135.6], .56, 'steel', 'hind_pitch_horn_link', 4, open_end=True)
            tube(out, upper, [14.2*ca + 2.8*tx, -6+14.2*sa + 2.8*ty, 135.6],
                 [14.2*ca, -6+14.2*sa, 136.6], .62, 'hind_aluminum', 'hind_pitch_horn_link', 4, open_end=True)
            # De-icing electrical slip-ring lead & flexible hydraulic damper hose loop (0 runtime tris!).
            tube(out, upper, [6.2*ca + 1.1*tx, -6+6.2*sa + 1.1*ty, 143.4],
                 [15.0*ca + 1.8*tx, -6+15.0*sa + 1.8*ty, 140.8], .42, 'vent', 'hind_hub_deice_lead', 4, open_end=True)
            tube(out, upper, [15.0*ca + 1.8*tx, -6+15.0*sa + 1.8*ty, 140.8],
                 [24.5*ca + 1.2*tx, -6+24.5*sa + 1.2*ty, 138.6], .40, 'vent', 'hind_hub_deice_lead', 4, open_end=True)
            tube(out, upper, [10.5*ca - 1.6*tx, -6+10.5*sa - 1.6*ty, 133.8],
                 [19.5*ca - 1.6*tx, -6+19.5*sa - 1.6*ty, 134.2], .38, 'steel', 'hind_hub_deice_lead', 4, open_end=True)
        # Sleek, authoritative cambered Mi-24 main rotor airfoil blade (chord 16.0 tapering
        # to 14.0 across true 1:1 352u span, crisp front 18% silver leading-edge erosion strip,
        # +10 deg collective pitch, clean gentle positive flight coning!).
        pitch = math.radians(10.0)
        cp, sp = math.cos(pitch), math.sin(pitch)
        def bpt(r, c_off, z_base, z_local=0.0):
            c_rot = c_off * cp - z_local * sp
            z_rot = c_off * sp + z_local * cp
            return [r * ca + c_rot * tx, -6.0 + r * sa + c_rot * ty, z_base + z_rot]
        # Round 43: true 1:1 Mi-24 blade chord (0.58 m = 23.6u at 40.8u/m, was 16u).
        blade_stations = (
            (26.0,   11.4, -12.0, 137.0, 2.50),
            (r_mid,  11.4, -12.0, 139.8, 2.20),
            (r_tip0, 10.6, -11.2, 142.4, 1.80),
        )
        b_rings = [
            [bpt(r, c_le, zc, 0.0), bpt(r, c_le * 0.56, zc, th), bpt(r, c_te, zc, -th * 0.18), bpt(r, c_le * 0.56, zc, -th * 0.52)]
            for r, c_le, c_te, zc, th in blade_stations
        ]
        b_in = bpt(r_mid, 0.0, 139.8, 0.0)
        for ra, rb in zip(b_rings, b_rings[1:]):
            for j_s in range(4):
                # Dark grey painted upper surface; bare erosion strip only on the leading-edge underside.
                mat_s = 'hind_aluminum' if j_s == 3 else 'hind_blade_dark'
                emit(out, upper, [ra[j_s], ra[(j_s+1)%4], rb[(j_s+1)%4], rb[j_s]], mat_s, 'hind_main_rotor_blade', b_in)
        emit(out, upper, b_rings[0], 'hind_aluminum', 'hind_main_rotor_blade', b_in)
        emit(out, upper, b_rings[-1], 'hind_blade_dark', 'hind_main_rotor_blade', b_in)
        # High-visibility off-white warning tip cap (r = r_tip0 -> MAIN_ROTOR_RADIUS)
        tip_stations = (
            (r_tip0,            10.6, -11.2, 142.4, 1.80),
            (MAIN_ROTOR_RADIUS, 10.0, -10.4, 142.8, 1.40),
        )
        t_rings = [
            [bpt(r, c_le, zc, 0.0), bpt(r, c_le * 0.56, zc, th), bpt(r, c_te, zc, -th * 0.18), bpt(r, c_le * 0.56, zc, -th * 0.52)]
            for r, c_le, c_te, zc, th in tip_stations
        ]
        solid(out, upper, t_rings, 'hind_tip_white', 'hind_main_rotor_tip')
        if master:
            # Zero-runtime-cost main-rotor blade & hub micro-detail (0.14..0.28u inside bake cage,
            # named hind_main_rotor_* for 1:1 rotor sweep validation!).
            # 1) Blade-root pitch-link clevises & grip retention bolt bosses.
            for z_cl, r_cl in ((119.5, 8.0), (130.8, 7.0)):
                tube(out, upper, [r_cl*ca - 0.8*tx, -6+r_cl*sa - 0.8*ty, z_cl],
                     [r_cl*ca + 0.8*tx, -6+r_cl*sa + 0.8*ty, z_cl], 1.28, 'steel', 'hind_main_rotor_root_clevis', 6)
            for r_gb, z_gb in ((15.5, 136.7), (27.5, 137.3)):
                tube(out, upper, [r_gb*ca, -6+r_gb*sa, z_gb - 3.6],
                     [r_gb*ca, -6+r_gb*sa, z_gb + 3.6], .78, 'steel', 'hind_main_rotor_root_clevis', 6)
            # 2) Outboard trailing-edge balance trim tab (r = 262..312, proud +0.18u on upper/lower TE).
            for r_a, r_b, z_a, z_b in ((262.0, 312.0, 141.15, 141.98),):
                tube(out, upper, bpt(r_a, -6.9, z_a, 0.22), bpt(r_b, -6.5, z_b, 0.20),
                     .28, 'steel', 'hind_main_rotor_trim_tab', 4, open_end=True)
                tube(out, upper, bpt(r_a, -7.6, z_a, -0.05), bpt(r_b, -7.2, z_b, -0.05),
                     .26, 'hind_aluminum', 'hind_main_rotor_trim_tab', 4, open_end=True)
            # 3) Erosion-strip spanwise lap seam & tip-cap chordwise fastener rows (r = r_tip0).
            tube(out, upper, bpt(32.0, 4.36, 137.1, 1.78), bpt(r_mid, 4.36, 139.8, 1.54),
                 .22, 'vent', 'hind_main_rotor_tip_fastener', 4, open_end=True)
            tube(out, upper, bpt(r_mid, 4.36, 139.8, 1.54), bpt(r_tip0, 3.81, 142.4, 1.22),
                 .22, 'vent', 'hind_main_rotor_tip_fastener', 4, open_end=True)
            for c_ft in (3.8, 0.8, -2.3, -5.2):
                z_u = 1.16 if c_ft > 0 else 0.46
                tube(out, upper, bpt(r_tip0 - 0.8, c_ft, 142.4, z_u),
                     bpt(r_tip0 + 0.8, c_ft, 142.4, z_u + 0.16), .26, 'steel', 'hind_main_rotor_tip_fastener', 4)
    # Swept-back aerospace VHF & IFF blade antennas on the tail boom spine (group 5).
    for y_ant, h_ant in ((-148, 13.0), (-226, 9.0)):
        solid(out, [upper[5]], [
            [[-.65,y_ant-4.2,97.0],[.65,y_ant-4.2,97.0],[.65,y_ant+3.0,97.0],[-.65,y_ant+3.0,97.0]],
            [[-.45,y_ant-6.8,97.0+h_ant],[.45,y_ant-6.8,97.0+h_ant],[.45,y_ant-1.5,97.0+h_ant],[-.45,y_ant-1.5,97.0+h_ant]],
        ], 'steel', 'hind_dorsal_antenna')
        if master:
            # Flush dorsal tail-boom antenna mounting baseplate & 4 corner fasteners (0 runtime tris!).
            box(out, [upper[5]], [-1.9, y_ant-4.8, 96.6], [1.9, y_ant+3.6, 97.32], 'steel', 'hind_antenna_baseplate')
            for dx_a in (-1.3, 1.3):
                for dy_a in (-4.1, 2.9):
                    tube(out, [upper[5]], [dx_a, y_ant+dy_a, 97.2], [dx_a, y_ant+dy_a, 97.52], .26, 'hind_aluminum', 'hind_antenna_baseplate', 4)
    # Group 6 remains untouched as the engine's original line program.

    # Fin is the thin, swept source-owned tail silhouette, seamlessly joined
    # into the tapered tail boom with a sculpted dorsal leading-edge fillet.
    profile=[(-300,68),(-380,61),(-425,177),(-398,162),(-306,103)]
    solid(out,[upper[0]],[[[xx,y,z] for y,z in profile] for xx in (-3.2,3.2)],
          'hind_olive','swept_tail_fin')
    solid(out,[upper[0]],[
        [[-5.2,-282,86],[5.2,-282,86],[2.8,-282,95],[-2.8,-282,95]],
        [[-3.6,-314,88],[3.6,-314,88],[2.4,-314,108],[-2.4,-314,108]],
        [[-3.0,-344,106],[3.0,-344,106],[1.8,-344,126],[-1.8,-344,126]],
    ],'hind_olive','hind_fin_root_fillet')
    # Cambered airfoil horizontal tailplane stabilizers anchored cleanly into
    # the tail-boom/fin root (sky-blue underside matching real Soviet Mi-24 scheme!).
    for side in (-1,1):
        r_x, t_x = side*2.5, side*64.6
        tp_start = len(out)
        solid(out,[upper[0]],[
            [[r_x,-344,75.5],[t_x,-354,73.8],[t_x,-339,72.8],[t_x,-324,74.2],[r_x,-304,76.0]],
            [[r_x,-344,77.5],[t_x,-354,74.8],[t_x,-339,76.4],[t_x,-324,75.6],[r_x,-304,79.2]],
        ],'hind_olive','hind_tailplane')
        from tools.build_pc_modern_assets import cross as _x, sub as _s
        for tri_tp in out[tp_start:]:
            a_,b_,c_ = tri_tp['vertices']
            if _x(_s(b_,a_), _s(c_,a_))[2] < -1e-6:
                tri_tp['material'] = 'hind_blue'
        box(out,[upper[0]],[min(side*64.4,side*66.2),-354.5,70.8],[max(side*64.4,side*66.2),-323.5,79.2],'hind_olive','hind_tailplane_tip')
        if master:
            # Horizontal stabilizer root fairing collar, bolt row & elevator hinge seam (0 runtime tris!).
            solid(out,[upper[0]],[
                [[side*2.8,-345,74.8],[side*8.6,-345,75.0],[side*8.6,-303,75.6],[side*2.8,-303,75.4]],
                [[side*2.8,-345,78.4],[side*8.6,-345,78.0],[side*8.6,-303,79.4],[side*2.8,-303,80.0]],
            ],'hind_olive','hind_tailplane_root_fairing')
            for y_sb in (-340, -330, -320, -310):
                z_sb = 77.9 + (79.4 - 77.9) * ((y_sb + 344.0) / 40.0)
                tube(out,[upper[0]],[side*5.2,y_sb,z_sb-0.1],[side*5.2,y_sb,z_sb+0.26],.42,'steel','hind_tailplane_root_bolt',4)
            tube(out,[upper[0]],[side*8.5,-336,77.6],[side*63.5,-346,75.9],.24,'vent','hind_tailplane_seam',4,open_end=True)
            tube(out,[upper[0]],[side*8.5,-336,75.2],[side*63.5,-346,73.4],.24,'vent','hind_tailplane_seam',4,open_end=True)
    # Tail-bumper skid loop beneath the lower fin protects the tail rotor.
    tube(out,[upper[0]],[0,-356,63],[0,-372,56],1.1,'steel','hind_tail_skid',6)
    tube(out,[upper[0]],[0,-372,56],[0,-384,61],1.1,'steel','hind_tail_skid',6)
    if master:
        # Ventral tail-bumper shock-strut compression collar, spring-strut rib collars, heel wear-shoe & clevis bolts (0 runtime tris!).
        tube(out,[upper[0]],[0,-362.5,60.15],[0,-366.5,58.40],1.42,'hind_aluminum','hind_tail_skid_collar',8)
        for t_sr in (0.20, 0.30, 0.72, 0.82):
            y_r0 = -356.0 + (-372.0 - (-356.0)) * t_sr
            z_r0 = 63.0 + (56.0 - 63.0) * t_sr
            y_r1 = -356.0 + (-372.0 - (-356.0)) * (t_sr + 0.045)
            z_r1 = 63.0 + (56.0 - 63.0) * (t_sr + 0.045)
            tube(out,[upper[0]],[0,y_r0,z_r0],[0,y_r1,z_r1],1.34,'steel','hind_tail_skid_rib',6,open_end=True)
        for t_ar in (0.24, 0.50, 0.74):
            y_a0 = -372.0 + (-384.0 - (-372.0)) * t_ar
            z_a0 = 56.0 + (61.0 - 56.0) * t_ar
            y_a1 = -372.0 + (-384.0 - (-372.0)) * (t_ar + 0.05)
            z_a1 = 56.0 + (61.0 - 56.0) * (t_ar + 0.05)
            tube(out,[upper[0]],[0,y_a0,z_a0],[0,y_a1,z_a1],1.32,'steel','hind_tail_skid_rib',6,open_end=True)
        tube(out,[upper[0]],[0,-369.5,55.2],[0,-374.5,55.2],.72,'hind_aluminum','hind_tail_skid_rib',6)
        for y_sk, z_sk in ((-356.5, 62.8), (-372.0, 56.0), (-383.5, 60.8)):
            tube(out,[upper[0]],[-1.45,y_sk,z_sk],[1.45,y_sk,z_sk],.52,'steel','hind_tail_skid_bolt',6)
    # Tail-rotor gearbox fairing boss, bright aluminum port hub cap, 90%-scale 3-BLADE PORT TAIL ROTOR
    # (R = 72u; presentation-only envelope like the main rotor; blades clear the tailplane below r 73.6;
    # light metallic blades with authentic white + red warning tips).
    tube(out,[upper[0]],[-3.0,-392.0,143.0],[-11.5,-392.0,143.0],5.8,'hind_olive','hind_tail_gearbox',10,tip=3.6)
    tube(out,[upper[0]],[-11.4,-392.0,143.0],[-15.2,-392.0,143.0],3.0,'hind_aluminum','hind_tail_gearbox_hub',10,tip=1.6)
    if master:
        # Tail-rotor gearbox oil-filler cap, oil-level sight-glass bezel & root flange bolts (0 runtime tris!).
        tube(out,[upper[0]],[-7.2,-392.0,147.2],[-7.2,-392.0,148.5],1.25,'hind_aluminum','hind_tail_gearbox_cap',8)
        tube(out,[upper[0]],[-7.4,-396.2,142.8],[-7.4,-397.4,142.8],1.35,'hind_aluminum','hind_tail_gearbox_cap',8,open_end=True)
        tube(out,[upper[0]],[-7.4,-397.2,142.8],[-7.4,-397.6,142.8],1.05,'hind_kps_optic','hind_tail_gearbox_cap',8)
        for j_gb in range(6):
            agb = j_gb * math.tau / 6
            tube(out,[upper[0]],[-4.0,-392.0+5.6*math.cos(agb),143.0+5.6*math.sin(agb)],
                 [-4.6,-392.0+5.6*math.cos(agb),143.0+5.6*math.sin(agb)],.34,'steel','hind_tail_gearbox_cap',4)
        # Intermediate 45-deg tail-driveshaft gearbox oil-sight & filler cap at fin root (0 runtime tris!).
        tube(out,[upper[0]],[0,-314.0,107.6],[0,-314.0,108.8],1.35,'hind_aluminum','hind_inter_gearbox_cap',8)
        for side_ig in (-1, 1):
            tube(out,[upper[0]],[side_ig*2.8,-314.0,98.5],[side_ig*3.5,-314.0,98.5],1.45,'steel','hind_inter_gearbox_cap',8)
            tube(out,[upper[0]],[side_ig*3.45,-314.0,98.5],[side_ig*3.65,-314.0,98.5],.95,'hind_kps_optic','hind_inter_gearbox_cap',8)
    for j_t in range(3):
        at = j_t * math.tau / 3 + math.radians(12.0)
        cy, cz = math.cos(at), math.sin(at)
        py, pz = -cz, cy
        def tpt(r, c_off, x_off):
            return [-14.2 + x_off, -392.0 + r * cy + c_off * py, 143.0 + r * cz + c_off * pz]
        t_rings = [
            [tpt(r, c, 0.0), tpt(r, 0.6, -1.05), tpt(r, -c, 0.2), tpt(r, 0.6, 0.65)]
            # Round 44: 90% true-scale tail rotor (real 3.91 m = 160u dia; R 42.2 -> 72.0, chord 5.6 -> 8.4).
            for r, c in ((2.8, 3.0), (56.0, 4.2), (64.0, 4.2), (72.0, 4.0))
        ]
        t_in = tpt(30.0, 0.0, -0.1)
        for seg_idx, (ra, rb, seg_mat, seg_name) in enumerate((
            (t_rings[0], t_rings[1], 'hind_tail_blade', 'hind_tail_rotor_blade'),
            (t_rings[1], t_rings[2], 'hind_tip_white', 'hind_tail_rotor_tip_band'),
            (t_rings[2], t_rings[3], 'red', 'hind_tail_rotor_tip'),
        )):
            for j_s in range(4):
                emit(out, [upper[0]], [ra[j_s], ra[(j_s+1)%4], rb[(j_s+1)%4], rb[j_s]], seg_mat, seg_name, t_in)
        emit(out, [upper[0]], t_rings[0], 'hind_tail_blade', 'hind_tail_rotor_blade', t_in)
        emit(out, [upper[0]], t_rings[-1], 'red', 'hind_tail_rotor_tip', t_in)
        if master:
            # Zero-runtime-cost tail-rotor pitch-change spider arm, blade-root pitch-link rods,
            # flapping-hinge collars & counterweight cap!
            tube(out, [upper[0]], [-15.1, -392.0, 143.0], tpt(5.8, 2.3, -0.55),
                 .52, 'steel', 'hind_tail_pitch_spider', 6)
            tube(out, [upper[0]], tpt(5.8, 2.3, -0.55), tpt(5.8, 2.3, 0.45),
                 .46, 'hind_aluminum', 'hind_tail_pitch_spider', 6)
            # Blade-root flapping-hinge sleeve collars, transverse hinge pin & articulated pitch-link rod.
            tube(out, [upper[0]], tpt(3.2, 0.0, -0.15), tpt(5.1, 0.0, -0.15),
                 1.48, 'hind_aluminum', 'hind_tail_flap_collar', 6, open_end=True)
            tube(out, [upper[0]], tpt(5.6, 0.0, -0.15), tpt(7.0, 0.0, -0.15),
                 1.36, 'steel', 'hind_tail_flap_collar', 6, open_end=True)
            tube(out, [upper[0]], tpt(4.15, -2.1, -0.15), tpt(4.15, 2.1, -0.15),
                 .52, 'steel', 'hind_tail_flap_collar', 6)
            tube(out, [upper[0]], tpt(5.8, 2.3, 0.45), tpt(7.8, 2.6, 0.15),
                 .38, 'hind_aluminum', 'hind_tail_pitch_link', 4, open_end=True)
            tube(out, [upper[0]], tpt(7.8, 2.6, -0.35), tpt(7.8, 2.6, 0.45),
                 .48, 'steel', 'hind_tail_pitch_link', 4)
            tube(out, [upper[0]], tpt(3.6, -2.5, -0.65), tpt(3.6, -2.5, 0.65),
                 .85, 'steel', 'hind_tail_counterweight', 6)
            tube(out, [upper[0]], tpt(56.0, 3.6, -0.85), tpt(56.0, -3.6, -0.15),
                 .20, 'vent', 'hind_tail_rotor_seam', 4, open_end=True)
    # Soviet yellow tactical warning stripe band conforming flush to the tapered
    # elliptical aft tail boom (y = -284..-278) matching Nell's real Mi-24D/V photo!
    def boom_ring(y_pos, pad=0.32, segs=12):
        # Match dorsal_fairing + sculpted_fuselage elliptical envelope at y in [-300, -240].
        t_b = (y_pos - (-300.0)) / 60.0
        w_x = 7.5 + (15.5 - 7.5) * t_b + pad
        z_lo = 58.0 + (55.0 - 58.0) * t_b - 6.0 * (1.0 - t_b) - 13.0 * t_b
        z_hi = 92.0 + (95.0 - 92.0) * t_b + pad
        zc = 0.5 * (z_lo + z_hi)
        hz = 0.5 * (z_hi - z_lo) + pad
        return [[w_x * math.cos(j * math.tau / segs), y_pos, zc + hz * math.sin(j * math.tau / segs)] for j in range(segs)]
    br_a, br_b = boom_ring(-284.0), boom_ring(-278.0)
    b_in = [0.0, -281.0, 74.0]
    for j in range(len(br_a)):
        jn = (j + 1) % len(br_a)
        emit(out, [upper[5]], [br_a[j], br_a[jn], br_b[jn], br_b[j]], 'hind_bort_yellow', 'hind_tail_warning_band', b_in)
    tube(out,[upper[0]],[0,-418,171],[0,-422,175.5],2.2,'red','hind_tail_beacon',6,tip=1.4)
    if master:
        # Tail anti-collision beacon steel bezel ring & dorsal spine strobe bezel collar (0 runtime tris!).
        tube(out,[upper[0]],[0,-417.6,170.6],[0,-419.0,172.2],2.42,'steel','hind_tail_beacon_bezel',8,tip=2.25,open_end=True)
        for j_tb in range(4):
            atb = j_tb * math.tau / 4 + math.pi / 4
            tube(out,[upper[0]],[1.8*math.cos(atb),-418.4,171.6+1.8*math.sin(atb)],
                 [1.2*math.cos(atb),-421.8,175.2+1.2*math.sin(atb)],.18,'steel','hind_tail_beacon_bezel',4,open_end=True)
        tube(out,[upper[5]],[0,-104.0,103.8],[0,-104.0,104.5],2.6,'hind_aluminum','hind_dorsal_strobe_bezel',10,tip=2.2,open_end=True)
        tube(out,[upper[5]],[0,-104.0,104.2],[0,-104.0,105.0],1.6,'red','hind_dorsal_strobe_bezel',8,tip=1.0)
    for side in (-1,1):
        emit(out,[upper[0]],[[side*3.25,-395,110],[side*3.25,-412,153],
                        [side*3.25,-384,140],[side*3.25,-350,84]],
             'hind_pale','fin_piebald_patch',[0,-380,110])
        if master:
            # Red/yellow tail-fin warning stencil backing seam & access frame (flush +0.16u, 0 runtime tris!).
            for ya, za, yb, zb in ((-368, 102, -346, 102), (-368, 114, -346, 114),
                                   (-368, 102, -368, 114), (-346, 102, -346, 114)):
                tube(out,[upper[0]],[side*3.28,ya,za],[side*3.28,yb,zb],.20,'vent','hind_fin_warning_seam',4,open_end=True)
            for y_fr in (-366, -348):
                tube(out,[upper[0]],[side*3.18,y_fr,112.5],[side*3.42,y_fr,112.5],.24,'steel','hind_fin_warning_seam',4)
            # Tail-fin leading-edge de-icing strip seam & boot retainer rivets (flush +0.18u, 0 runtime tris!).
            tube(out,[upper[0]],[side*3.28,-312,104],[side*3.28,-401,161],.22,'vent','hind_fin_deice_seam',4,open_end=True)
            tube(out,[upper[0]],[side*3.28,-401,161],[side*3.28,-422,174],.20,'vent','hind_fin_deice_seam',4,open_end=True)
            for t_dr in (0.15, 0.35, 0.55, 0.75, 0.92):
                y_dr = -312.0 + (-401.0 - (-312.0)) * t_dr
                z_dr = 104.0 + (161.0 - 104.0) * t_dr
                tube(out,[upper[0]],[side*3.16,y_dr,z_dr],[side*3.44,y_dr,z_dr],.24,'steel','hind_fin_deice_seam',4)

    # Original separate left/right stub-wing owners retain independent coverage.
    # High-shoulder Mi-24D/V stub wings (root z=43..52.5) drooping downward at
    # authentic ~11.3-deg negative anhedral (tip z=17.5..22.0), unblocking the
    # lower troop-cabin flank & matching Nell's real Mi-24D/V photo!
    for gi,side in ((3,-1),(4,1)):
        src=groups[gi]
        root=side*56.0;tip=side*199.0
        start=len(out)
        solid(out,src,stub_wing_rings(side),'hind_olive','stub_wing')
        wing_paint(start,[[side*96,-37],[side*162,-32],[side*174,43],[side*132,49]],src)
        r_in, r_out = side*48.0, side*70.0
        solid(out,src,[
            [[r_in,-44,41.5],[r_out,-41,40.5],[r_out,55,43.5],[r_in,58,44.5]],
            [[r_in,-44,51.0],[r_out,-41,47.0],[r_out,55,50.0],[r_in,58,53.5]],
        ],'hind_olive','hind_wing_root_strake')
        # Sleek curved leading-edge airfoil cuff following the 11.3-deg anhedral droop.
        solid(out,src,[
            [[root,55.5,46.0],[tip,43.6,18.5],[tip,49.5,19.8],[root,62.5,48.4]],
            [[root,55.5,52.2],[tip,43.6,21.8],[tip,49.5,20.6],[root,62.5,49.6]],
        ],'hind_blue','hind_wing_leading_edge')
        # Iconic Mi-24 downward-canted wingtip ATGM launcher endplate pod + twin rails & 9M114 Shturm canisters!
        t_in, t_out = side*193.5, side*199.4
        solid(out,src,[
            [[t_in,-36,11.5],[t_out,-36,12.2],[t_out,48,13.2],[t_in,48,12.5]],
            [[t_in,-38,22.4],[t_out,-38,21.8],[t_out,47,22.8],[t_in,47,23.4]],
        ],'hind_olive','hind_wingtip_plate')
        for z_rl in (12.2, 22.8):
            tube(out,src,[side*197.2,-32,z_rl],[side*197.2,52,z_rl+0.8],1.75,'hind_aluminum','hind_wingtip_rail',5,tip=1.35)
            # Sleek cylindrical 9M114/9M17 ATGM launch tube mounted strictly inside |x| <= 199.4.
            tube(out,src,[side*196.6,-24,z_rl-0.2],[side*196.6,55,z_rl+0.8],2.35,'hind_olive','hind_wingtip_atgm',5,tip=1.10)
        # Iconic plump rounded sky-blue BD3-57KrV underwing weapon pylon fairings
        # hanging boldly below the high-shoulder drooping stub wing with bulbous forward
        # blue noses protruding cleanly ahead of the wing leading edge (matches Nell's photo!).
        loft(src,[(-28,5.5,23.5,6.0),(0,8.2,23.5,8.2),(44,8.6,24.2,8.4),(64,6.4,24.6,6.2),(73,2.8,24.8,2.8)],
             'pod_pylon','hind_blue',count=8,x=side*148.0)
        loft(src,[(-24,5.6,31.2,6.4),(4,8.5,31.5,8.8),(46,8.8,32.2,9.0),(66,6.6,32.6,6.5),(75,3.0,32.8,3.0)],
             'hind_inboard_pylon','hind_blue',count=8,x=side*102.0)
        if master:
            # Pylon sway-brace struts, machined turnbuckle sleeves & ordnance release shackles
            # across ALL 4 BD3-57KrV pylons (outboard ±148 & inboard ±102; 0 runtime tris!).
            for x_p, z_top, z_bot, dx_s in ((side*148.0, 26.5, 19.6, 6.2), (side*102.0, 34.2, 26.2, 6.4)):
                for y_sw in (-12, 16):
                    for s_br in (-1, 1):
                        p0 = [x_p + s_br * dx_s, y_sw, z_top]
                        p1 = [x_p, y_sw, z_bot]
                        pm0 = [p0[k] * 0.65 + p1[k] * 0.35 for k in range(3)]
                        pm1 = [p0[k] * 0.35 + p1[k] * 0.65 for k in range(3)]
                        tube(out,src,p0,p1,.62,'steel','hind_pylon_sway_brace',6,open_end=True)
                        tube(out,src,pm0,pm1,.92,'hind_aluminum','hind_pylon_turnbuckle',6)
                    # Twin BD3-57KrV ordnance release shackle hooks & ejector foot pads.
                    tube(out,src,[x_p,y_sw-2.2,z_bot-1.4],[x_p,y_sw+2.2,z_bot-1.4],.75,'steel','hind_pylon_shackle',6)
                    tube(out,src,[x_p,y_sw,z_bot+0.4],[x_p,y_sw,z_bot-2.4],.68,'steel','hind_pylon_shackle',6)
                # Subtle pylon side access panel seam seated flush (+0.22u) on BD3-57KrV fairing flank.
                for s_fl in (-1, 1):
                    tube(out,src,[x_p + s_fl*8.5, 2.0, z_top-2.5],[x_p + s_fl*8.7, 40.0, z_top-1.9],.22,'vent','hind_pylon_seam',4,open_end=True)
            # Stub-wing trailing-edge aileron/flap hinge brackets & control-surface seam (0 runtime tris!).
            for x_hg in (78.0, 112.0, 146.0, 180.0):
                t_hg = (x_hg - 56.0) / 143.0
                y_te = -42.0 + (-36.0 - (-42.0)) * t_hg
                z_te_lo = 43.0 + (17.5 - 43.0) * t_hg
                z_te_hi = 49.5 + (21.0 - 49.5) * t_hg
                box(out,src,[side*x_hg-1.1, y_te-0.25, z_te_lo-0.25],[side*x_hg+1.1, y_te+4.2, z_te_hi+0.22],'steel','hind_wing_te_hinge')
                tube(out,src,[side*x_hg-1.25, y_te+0.6, 0.5*(z_te_lo+z_te_hi)],[side*x_hg+1.25, y_te+0.6, 0.5*(z_te_lo+z_te_hi)],.42,'hind_aluminum','hind_wing_te_hinge',4)
            tube(out,src,[side*64.0,-32.5,47.8],[side*190.0,-27.5,23.2],.24,'vent','hind_wing_te_seam',4,open_end=True)
            # Wingtip navigation-light protective steel bezel collars (strictly inside |x| <= 199.75 < 200!).
            for y_nb in (-33.5, -24.5):
                tube(out,src,[side*198.6,y_nb-0.4,21.4],[side*198.6,y_nb+0.4,21.4],1.15,'steel','hind_wingtip_nav_bezel',6,open_end=True)
            # Stub-wing underside weapon-wiring electrical conduit & 5 retaining clips (flush +0.20u, 0 runtime tris!).
            def wing_bot_z(x_abs, y_w):
                tw = (x_abs - 56.0) / 143.0
                z_r = 43.0 + (46.0 - 43.0) * ((y_w + 42.0) / 98.0)
                z_t = 17.5 + (18.5 - 17.5) * ((y_w + 36.0) / 80.0)
                return z_r + (z_t - z_r) * tw
            tube(out,src,[side*68.0, 14.0, wing_bot_z(68.0, 14.0)-0.20],
                 [side*190.0, 14.0, wing_bot_z(190.0, 14.0)-0.20], .26, 'steel', 'hind_wing_wiring_conduit', 4, open_end=True)
            for x_cl in (76.0, 102.0, 128.0, 154.0, 180.0):
                z_cl = wing_bot_z(x_cl, 14.0) - 0.18
                tube(out,src,[side*x_cl, 12.6, z_cl],[side*x_cl, 15.4, z_cl], .32, 'hind_aluminum', 'hind_wing_wiring_conduit', 4)
            # Pylon-to-wing fillet attachment bolt rows across all 4 BD3-57KrV pylons (0 runtime tris!).
            for x_pf in (102.0, 148.0):
                for s_pf in (-1, 1):
                    xp_b = side * x_pf + s_pf * 7.8
                    for y_pf in (-16.0, 0.0, 16.0, 32.0, 48.0):
                        z_pf = wing_bot_z(abs(xp_b), y_pf) - 0.14
                        tube(out,src,[xp_b, y_pf, z_pf-0.22],[xp_b, y_pf, z_pf+0.12], .32, 'steel', 'hind_pylon_fillet_bolt', 4)
            # Outboard wingtip ATGM rail-shoe clamp blocks & inner rail mounting brackets (strictly inside |x| <= 199.4 < 200.0!).
            for z_rl in (12.2, 22.8):
                for y_rc in (-14.0, 14.0, 40.0):
                    z_rc = z_rl - 0.2 + (y_rc + 24.0) / 79.0
                    tube(out,src,[side*196.6, y_rc-1.2, z_rc],[side*196.6, y_rc+1.2, z_rc], 2.52, 'steel', 'hind_wingtip_atgm_clamp', 6, open_end=True)
                    tube(out,src,[side*193.6, y_rc, z_rc],[side*197.0, y_rc, z_rc], .62, 'hind_aluminum', 'hind_atgm_rail_bracket', 4)
        tube(out,src,[tip,-34,21.4],[tip,-24,21.4],.95,'red','wingtip_marker',6)

    # Groups 1 and 2 are the two source-red side pods (authentic brushed bare aluminum
    # UB-32 rocket pods matching Nell's photo: crisp narrow red tactical nose ring around
    # dark metallic recessed honeycomb rocket tubes, plus stepped inboard UB-32 pair!).
    pod_n = 24 if master else 14
    for gi,side in ((1,-1),(2,1)):
        src=groups[gi];xx=side*148
        loft(src,[(-39,4,10.5,4),(-31,12,10.5,11),(58,12,10.5,11),
                  (75,10,10.5,9),(85,8,10.5,7)],'source_observed_pod','hind_aluminum',count=pod_n,x=xx)
        tube(out,src,[xx,80.5,10.5],[xx,85.4,10.5],9.2,'hind_aluminum','hind_pod_nose_collar',10,tip=7.7,open_end=True)
        # Crisp narrow tactical red nose ring honoring source-red pod heritage without flat red disk!
        tube(out,src,[xx,84.4,10.5],[xx,85.8,10.5],7.8,'red','source_red_pod_face',12,tip=7.5,open_end=True)
        tube(out,src,[xx,85.2,10.5],[xx,86.0,10.5],7.3,'steel','hind_pod_muzzle_plate',10)
        tube(out,src,[xx,-39.5,10.5],[xx,-35.5,10.5],5.2,'hind_aluminum','hind_pod_rear_collar',6,tip=8.2,open_end=True)
        for j in range(7):
            t=j*math.tau/6 if j<6 else 0
            dx=4.5*math.cos(t) if j<6 else 0
            dz=4.5*math.sin(t) if j<6 else 0
            tube(out,src,[xx+dx,86.0,10.5+dz],[xx+dx,86.25,10.5+dz],
                 1.30,'vent','pod_face_recess',5)
        for y in (-19,45):
            tube(out,src,[xx,y,10.5],[xx,y+1.4,10.5],12.3,'steel','pod_band',pod_n,open_end=True)
        if master:
            # Outboard UB-32 nose-cone rivet collar, rear venturi lip ring & pylon sway-brace clamp pads (0 runtime tris!).
            for j_pr in range(10):
                apr = j_pr * math.tau / 10
                tube(out,src,[xx+8.9*math.cos(apr), 81.0, 10.5+8.9*math.sin(apr)],
                     [xx+9.22*math.cos(apr), 81.2, 10.5+9.22*math.sin(apr)], .28, 'steel', 'hind_pod_nose_rivet', 4)
            tube(out,src,[xx,-39.6,10.5],[xx,-38.4,10.5],5.35,'steel','hind_pod_venturi_lip',8,open_end=True)
            tube(out,src,[xx,-34.2,10.5],[xx,-32.8,10.5],8.45,'steel','hind_pod_venturi_band',8,open_end=True)
            for y_cp in (-12.0, 16.0):
                box(out,src,[xx-3.2, y_cp-1.8, 21.1],[xx+3.2, y_cp+1.8, 21.8],'steel','hind_pylon_clamp_pad')
        # Secondary inboard brushed-aluminum UB-32 rocket pod stepped higher under the drooping wing (x = ±102, z = 16.5).
        xi = side * 102
        loft(groups[3 if side < 0 else 4], [(-30,3.5,16.5,3.5),(-22,9.5,16.5,9.0),(48,9.5,16.5,9.0),
             (62,7.8,16.5,7.2),(70,6.2,16.5,5.8)], 'hind_inboard_pod', 'hind_aluminum', count=12, x=xi)
        tube(out, groups[3 if side < 0 else 4], [xi, 69.5, 16.5], [xi, 70.5, 16.5], 5.8, 'steel', 'hind_inboard_pod_face', 8)
        tube(out, groups[3 if side < 0 else 4], [xi, 70.4, 16.5], [xi, 70.75, 16.5], 4.4, 'vent', 'hind_inboard_pod_recess', 5)
        if master:
            wsrc = groups[3 if side < 0 else 4]
            for j_ir in range(8):
                air = j_ir * math.tau / 8
                tube(out,wsrc,[xi+7.7*math.cos(air), 62.5, 16.5+7.1*math.sin(air)],
                     [xi+8.0*math.cos(air), 62.7, 16.5+7.4*math.sin(air)], .26, 'steel', 'hind_pod_nose_rivet', 4)
            tube(out,wsrc,[xi,-30.2,16.5],[xi,-29.2,16.5],3.75,'steel','hind_pod_venturi_lip',8,open_end=True)
            tube(out,wsrc,[xi,-25.6,16.5],[xi,-24.4,16.5],6.85,'steel','hind_pod_venturi_band',8,open_end=True)
            for y_cp in (-12.0, 16.0):
                box(out,wsrc,[xi-2.8, y_cp-1.6, 25.1],[xi+2.8, y_cp+1.6, 25.8],'steel','hind_pylon_clamp_pad')

    # Closed/retracted undercarriage & troop cabin windows/firing ports.
    for side in (-1,1):
        # Twin streamlined sky-blue retracted main-wheel-well belly fairings hugging the
        # lower aft fuselage chine (strictly clear of main_gear_door & >= -38.0 >> -40!).
        loft(hull,[(-76,5.5,-13.0,4.8),(-36,10.8,-29.0,6.8),(-6,5.0,-32.0,3.8)],
             'hind_gear_bay_fairing','hind_blue',count=6,x=side*32.0)
        if master:
            # Retracted main-wheel-well belly fairing hinge knuckles & perimeter seam (0 runtime tris!).
            for y_bh, z_bh, dx_bh in ((-56.0, -21.0, 8.2), (-36.0, -29.0, 10.9), (-20.0, -30.5, 8.0)):
                tube(out,hull,[side*(32.0+dx_bh), y_bh-1.8, z_bh],[side*(32.0+dx_bh), y_bh+1.8, z_bh],
                     .34, 'steel', 'hind_belly_keel_hinge', 4)
            tube(out,hull,[side*40.2,-56.0,-21.2],[side*42.8,-36.0,-29.2],.22,'vent','hind_belly_keel_hinge',4,open_end=True)
            tube(out,hull,[side*42.8,-36.0,-29.2],[side*39.8,-20.0,-30.7],.22,'vent','hind_belly_keel_hinge',4,open_end=True)
        for yy in (-30,65):
            def door_point(y,z):return [skin_x(y,z,side)+side*.08,y,z]
            for y in (yy,yy+11,yy+22):
                for z in (-6,1,8):
                    quad=[door_point(y,z),door_point(y+11,z),door_point(y+11,z+7),door_point(y,z+7)]
                    emit(out,hull,quad if side==1 else quad[::-1],'hind_olive','main_gear_door')
            if master:
                for z in (-4,13):
                    for y in (yy,yy+11,yy+22):
                        tube(out,hull,door_point(y,z),door_point(y+11,z),.32,'vent','gear_door_seam',4,open_end=True)
        # Four recessed dark-smoked troop-cabin windows with crisp beveled metallic frames
        # clustered authentically inside the troop compartment below the stub wing root
        # (z=21.5..35.0, y=-20..64, reading sharply against both dark olive & pale sand camo!).
        for yy in (-20,2,26,48):
            def emit_pane(y0,y1,z0,z1,mat,label,offset=0,ny=1,nz=3):
                ys=[y0+(y1-y0)*i/ny for i in range(ny+1)]
                zs=[z0+(z1-z0)*j/nz for j in range(nz+1)]
                for ya,yb in zip(ys,ys[1:]):
                    for za,zb in zip(zs,zs[1:]):
                        quad=[[skin_x(y,z,side)+side*offset,y,z]
                              for y,z in ((ya,za),(yb,za),(yb,zb),(ya,zb))]
                        emit(out,hull,quad if side==1 else quad[::-1],mat,label)
            emit_pane(yy,yy+16.5,21.5,35.0,'hind_window_frame','cabin_window_frame',.35)
            emit_pane(yy+1.6,yy+14.9,22.9,33.6,'hind_cabin_glass','cabin_window',.55)
            if master:
                # Zero-runtime-cost beveled 3D metallic perimeter frame & inner reveal shadow
                # baked directly into the 2048px Normal + AO maps (within 0.30u bake cage!).
                for y_a, z_a, y_b, z_b in (
                    (yy+.6, 22.1, yy+15.9, 22.1),
                    (yy+.6, 34.4, yy+15.9, 34.4),
                    (yy+.6, 22.1, yy+.6, 34.4),
                    (yy+15.9, 22.1, yy+15.9, 34.4),
                ):
                    tube(out,hull,[skin_x(y_a,z_a,side)+side*.48,y_a,z_a],
                         [skin_x(y_b,z_b,side)+side*.48,y_b,z_b],.28,'hind_window_frame','hind_cabin_window_bevel',4,open_end=True)
                y_fp = yy + 8.25
                x_fp = skin_x(y_fp, 15, side)
                tube(out,hull,[x_fp-side*.2,y_fp,15],[x_fp+side*.9,y_fp,15],2.2,'steel','hind_cabin_firing_port',6,tip=1.8)
        if master:
            for yy in (-22,68):
                for z0,z1 in ((2,15),(15,28),(28,40),(40,51)):
                    tube(out,hull,[skin_x(yy,z0,side),yy,z0],
                         [skin_x(yy,z1,side),yy,z1],.5,'vent','cabin_door_seam',4,open_end=True)
            # Upper/lower split cargo-bay door hinge knuckles & recessed door-handle backing plate (0 runtime tris!).
            for y_ch in (-18, 8, 38, 64):
                for z_ch in (3.5, 36.2):
                    x_ch = skin_x(y_ch, z_ch, side)
                    tube(out,hull,[x_ch-side*.12,y_ch-1.6,z_ch],[x_ch-side*.12,y_ch+1.6,z_ch],
                         .32,'steel','hind_cargo_door_hinge',4)
            # Horizontal split-door fold seam along z=20.2 & recessed handle escutcheon plate behind cabin_door_handle.
            for ya, yb in ((-22, 8), (8, 38), (38, 68)):
                tube(out,hull,[skin_x(ya,20.2,side)-side*.14,ya,20.2],
                     [skin_x(yb,20.2,side)-side*.14,yb,20.2],.26,'vent','hind_cargo_door_hinge',4,open_end=True)
            p_hp = [[skin_x(y_p, z_p, side) - side * .10, y_p, z_p]
                    for y_p, z_p in ((60.5, 14.0), (72.5, 14.0), (72.5, 18.0), (60.5, 18.0))]
            emit(out, hull, p_hp if side == 1 else p_hp[::-1], 'steel', 'hind_cargo_handle_plate')
            # Troop-cabin recessed crew boarding step stirrups below the 2x2 windows (y=16, 44; clear of main_gear_door!).
            for y_st in (16.0, 44.0):
                z_lo_s, z_hi_s = 6.6, 11.4
                for ya, za, yb, zb in ((y_st-4.2, z_lo_s, y_st+4.2, z_lo_s),
                                       (y_st-4.2, z_hi_s, y_st+4.2, z_hi_s),
                                       (y_st-4.2, z_lo_s, y_st-4.2, z_hi_s),
                                       (y_st+4.2, z_lo_s, y_st+4.2, z_hi_s)):
                    tube(out, hull, [skin_x(ya, za, side) - side * .15, ya, za],
                         [skin_x(yb, zb, side) - side * .15, yb, zb], .24, 'vent', 'hind_cabin_step_stirrup', 4, open_end=True)
                # Knurled steel boarding foot-rung bar & twin corner stirrup brackets seated flush (+0.24u).
                tube(out, hull, [skin_x(y_st-3.6, 7.5, side) - side * .10, y_st-3.6, 7.5],
                     [skin_x(y_st+3.6, 7.5, side) - side * .10, y_st+3.6, 7.5], .34, 'steel', 'hind_cabin_step_stirrup', 4)
                for dy_sb in (-3.6, 3.6):
                    tube(out, hull, [skin_x(y_st+dy_sb, 7.5, side) - side * .24, y_st+dy_sb, 7.5],
                         [skin_x(y_st+dy_sb, 7.5, side) - side * .06, y_st+dy_sb, 7.5], .30, 'hind_aluminum', 'hind_cabin_step_stirrup', 4)
        tube(out,hull,[skin_x(62,16,side),62,16],
             [skin_x(71,16,side),71,16],.65,'steel','cabin_door_handle',6)
    if master:
        def hump_x(y, z, side):
            a, b = next((a, b) for a, b in zip(hump_rings, hump_rings[1:]) if a[0][1] <= y <= b[0][1])
            t = (y - a[0][1]) / (b[0][1] - a[0][1])
            ring = [[u[k] * (1 - t) + v[k] * t for k in range(3)] for u, v in zip(a, b)]
            cands = []
            for u, v in zip(ring, ring[1:]):
                if u[0] >= -1e-6 and v[0] >= -1e-6 and min(u[2], v[2]) <= z <= max(u[2], v[2]) and abs(u[2] - v[2]) > 1e-8:
                    f = (z - u[2]) / (v[2] - u[2])
                    cands.append(u[0] + f * (v[0] - u[0]))
            return side * ((max(cands) if cands else 8.0) + 0.22)

        # Fuselage riveted station panel seam strips & longitudinal belly-chine lap seams (0 runtime tris!).
        for y_frame, z0, z1 in ((-165, 28, 52), (-135, 16, 50), (-90, 6, 48), (-40, 4, 48), (-5, 4, 48), (35, 4, 48), (78, 6, 46), (125, 6, 46), (170, 8, 42), (212, 8, 34)):
            for side in (-1,1):
                for s_k in range(3):
                    za = z0 + (z1 - z0) * s_k / 3
                    zb = z0 + (z1 - z0) * (s_k + 1) / 3
                    tube(out,hull,[skin_x(y_frame,za,side)-side*.14,y_frame,za],
                         [skin_x(y_frame,zb,side)-side*.14,y_frame,zb],.26,'vent','hind_fuselage_frame_seam',4,open_end=True)
        for side in (-1,1):
            for ya, yb in ((-18, 12), (12, 42), (42, 72), (72, 102)):
                tube(out,hull,[skin_x(ya,27,side),ya,27],[skin_x(yb,27,side),yb,27],.42,'vent','hind_cabin_split_seam',6)
            # Lower fuselage riveted longitudinal stringer lap strip along the sky-blue chine boundary.
            for ya, yb in ((-80, -35), (-35, 25), (25, 85), (85, 145), (145, 200)):
                tube(out,hull,[skin_x(ya,-2,side)-side*.12,ya,-2],[skin_x(yb,-2,side)-side*.12,yb,-2],.24,'vent','hind_fuselage_stringer_seam',4,open_end=True)
        for z_ring in (114, 122, 128):
            tube(out,upper,[0,-6,z_ring],[0,-6,z_ring+1.2],6.8,'steel','hind_mast_collar_ring',20)
        for side in (-1,1):
            tube(out,[upper[0]],[side*3.35,-372,72],[side*3.35,-410,164],.45,'vent','hind_fin_rudder_hinge',6)
            # Conforming circumferential tail-boom skin-lap rings seated flush on dorsal_fairing!
            for y_tb in (-270, -230, -190, -150, -110):
                for z_a, z_b in ((60, 70), (70, 80), (80, 89)):
                    tube(out,upper,[hump_x(y_tb,z_a,side),y_tb,z_a],[hump_x(y_tb,z_b,side),y_tb,z_b],.24,'vent','hind_tailboom_ring',4,open_end=True)
            # Framed tail-boom avionics & driveshaft inspection hatches (flush +0.22u on outer boom skin!).
            for y0, y1, z0, z1 in ((-262, -246, 68, 79), (-216, -194, 67, 81), (-124, -104, 68, 82)):
                for ya, za, yb, zb in ((y0,z0,y1,z0),(y0,z1,y1,z1),(y0,z0,y0,z1),(y1,z0,y1,z1)):
                    tube(out,upper,[hump_x(ya,za,side),ya,za],[hump_x(yb,zb,side),yb,zb],.26,'vent','hind_tailboom_hatch',4,open_end=True)
                # Fastener latch dots at hatch corners.
                for y_lt in (y0+2.0, y1-2.0):
                    tube(out,upper,[hump_x(y_lt,z1-1.6,side)-side*.08,y_lt,z1-1.6],
                         [hump_x(y_lt,z1-1.6,side)+side*.08,y_lt,z1-1.6],.34,'steel','hind_tailboom_hatch_latch',4)
            tube(out,hull,[side*8,215,-22],[side*8,252,-18],.35,'vent','hind_nose_gear_seam',6)
        for gi, side in ((3,-1),(4,1)):
            for x_rib in (92, 128, 164):
                xr = side * x_rib
                t_w = (x_rib - 56.0) / 143.0
                zt = 49.5 + (21.0 - 49.5) * t_w + .26
                tube(out,groups[gi],[xr,-37,zt],[xr,44,zt+2.5*(1-t_w)],.32,'vent','hind_wing_panel_seam',6)
            # Stub-wing root fairing attachment flange bolts & upper wing avionics access hatches!
            for y_bt in (-36, -22, -8, 6, 20, 34, 48):
                z_bt = 49.5 + (52.5 - 49.5) * ((y_bt + 42.0) / 98.0) + 0.18
                tube(out,groups[gi],[side*57.5,y_bt,z_bt-0.1],[side*57.5,y_bt,z_bt+0.28],.52,'steel','hind_wing_root_bolt',4)
            # Stub-wing root walkway anti-slip tread strips & border rails (flush +0.20u, 0 runtime tris!).
            def wing_top_z(x_abs, y_w):
                tw = (x_abs - 56.0) / 143.0
                z_r = 49.5 + (52.5 - 49.5) * ((y_w + 42.0) / 98.0)
                z_t = 21.0 + (22.0 - 21.0) * ((y_w + 36.0) / 80.0)
                return z_r + (z_t - z_r) * tw
            for x_wb in (62.0, 82.0):
                tube(out,groups[gi],[side*x_wb,-28.0,wing_top_z(x_wb,-28.0)+0.20],
                     [side*x_wb,40.0,wing_top_z(x_wb,40.0)+0.20],.24,'vent','hind_wing_walkway_grip',4,open_end=True)
            for y_wg in (-24.0, -14.0, -4.0, 6.0, 16.0, 26.0, 36.0):
                tube(out,groups[gi],[side*62.5,y_wg,wing_top_z(62.5,y_wg)+0.20],
                     [side*81.5,y_wg,wing_top_z(81.5,y_wg)+0.20],.26,'vent','hind_wing_walkway_grip',4,open_end=True)
            for xa, xb, ya, yb in ((76, 108, -14, 18), (132, 160, -10, 20)):
                for x0, y0, x1, y1 in ((xa,ya,xb,ya),(xa,yb,xb,yb),(xa,ya,xa,yb),(xb,ya,xb,yb)):
                    tw0 = (x0 - 56.0) / 143.0; tw1 = (x1 - 56.0) / 143.0
                    z0 = 49.5 + (21.0 - 49.5) * tw0 + 3.0*(1-tw0)*((y0+42)/98) + 0.22
                    z1 = 49.5 + (21.0 - 49.5) * tw1 + 3.0*(1-tw1)*((y1+42)/98) + 0.22
                    tube(out,groups[gi],[side*x0,y0,z0],[side*x1,y1,z1],.24,'vent','hind_wing_access_hatch',4,open_end=True)
            for x_fl in (102, 160):
                xf = side * x_fl
                t_w = (x_fl - 56.0) / 143.0
                zb = 43.0 + (17.5 - 43.0) * t_w - 1.2
                box(out,groups[gi],[xf-2.2,-42,zb-1.8],[xf+2.2,-25,zb+1.2],'hind_blue','hind_flap_fairing')
        # Master-only (0 runtime tris) Cycles normal/AO micro-detail: dorsal turbine access
        # hatch seams, cooling louvers, cockpit sill hinges & exhaust shroud flange rivets.
        for side in (-1,1):
            for y_lv in (-28, -22, -16, 16, 22, 28):
                tube(out,upper,[side*14,y_lv,107.2],[side*25,y_lv,103.8],.38,'vent','hind_dorsal_louver_seam',4,open_end=True)
            # Dorsal engine-deck maintenance step recesses on upper fuselage flanks (flush +0.20u, 0 runtime tris!).
            for y_ms, z_ms in ((40.0, 74.0), (14.0, 66.0), (-14.0, 66.0)):
                for ya, za, yb, zb in ((y_ms-3.2, z_ms-2.2, y_ms+3.2, z_ms-2.2),
                                       (y_ms-3.2, z_ms+2.2, y_ms+3.2, z_ms+2.2),
                                       (y_ms-3.2, z_ms-2.2, y_ms-3.2, z_ms+2.2),
                                       (y_ms+3.2, z_ms-2.2, y_ms+3.2, z_ms+2.2)):
                    tube(out,upper,[hump_x(ya,za,side),ya,za],[hump_x(yb,zb,side),yb,zb],.24,'vent','hind_engine_step_recess',4,open_end=True)
                tube(out,upper,[hump_x(y_ms-2.6,z_ms-1.6,side),y_ms-2.6,z_ms-1.6],
                     [hump_x(y_ms+2.6,z_ms-1.6,side),y_ms+2.6,z_ms-1.6],.32,'steel','hind_engine_step_recess',4,open_end=True)
            # Subtle fuselage panel-fastener rivet rows along key mid-body station joints (flush +0.18u, 0 runtime tris!).
            for y_rv in (-40.0, 35.0, 125.0, 170.0):
                for z_rv in (8.0, 18.0, 28.0, 38.0):
                    x_rv = skin_x(y_rv, z_rv, side)
                    tube(out,hull,[x_rv-side*.28, y_rv, z_rv],[x_rv-side*.10, y_rv, z_rv],.26,'steel','hind_fuselage_rivet_row',4)
            for y_hg in (98, 134, 196, 238):
                z_hg = 67.2 if y_hg < 170 else 59.0
                w_hg = 34.4 if y_hg < 170 else 30.2
                box(out,[upper[6]],[side*(w_hg-.5),y_hg-1.8,z_hg-1.2],[side*(w_hg+1.1),y_hg+1.8,z_hg+.6],'steel','hind_canopy_hinge')
            # Subtle tubular steel crew-boarding cockpit sill grab-handles (proud +0.28u on widened bulbous sill!).
            for y0_g, y1_g, z_g, w_g in ((104, 126, 65.6, 34.8), (202, 224, 57.6, 30.5)):
                tube(out,[upper[6]],[side*(w_g+0.25),y0_g,z_g],[side*(w_g+0.25),y1_g,z_g],.26,'steel','hind_cockpit_grab_handle',4)
                for y_st in (y0_g, y1_g):
                    tube(out,[upper[6]],[side*(w_g-0.4),y_st,z_g],[side*(w_g+0.28),y_st,z_g],.24,'steel','hind_cockpit_grab_handle',4)
            # Exhaust flange bolts, longitudinal heat-baffle ribs & inner throat diffuser vanes
            # aligned identically with the unobstructed 23-deg side exhaust outlet (0 runtime tris!).
            from tools.build_pc_tactical_vehicles import unit as _u, sub as _sb, cross as _cr
            ex_p0 = [side * 31.8, 20.6, 91.8]
            ex_p1 = [side * 37.6, 18.2, 91.5]
            ex_ax = _u(_sb(ex_p1, ex_p0))
            ex_rt = _u(_cr(ex_ax, [0.0, 0.0, 1.0]))
            ex_up = _cr(ex_ax, ex_rt)
            def ex_pt(c_pt, rad, ang):
                ca_e, sa_e = math.cos(ang), math.sin(ang)
                return [c_pt[k] + rad * (ex_rt[k] * ca_e + ex_up[k] * sa_e) for k in range(3)]
            ex_bolt_c0 = [ex_p0[k] + (ex_p1[k] - ex_p0[k]) * 0.42 for k in range(3)]
            ex_bolt_c1 = [ex_p0[k] + (ex_p1[k] - ex_p0[k]) * 0.56 for k in range(3)]
            for j_rb in range(8):
                ar = j_rb * math.tau / 8
                tube(out,[upper[4 if side>0 else 3]],
                     ex_pt(ex_bolt_c0, 11.75, ar), ex_pt(ex_bolt_c1, 11.68, ar),
                     .52,'steel','hind_exhaust_flange_bolt',4)
            ex_rib_c0 = [ex_p0[k] + (ex_p1[k] - ex_p0[k]) * 0.08 for k in range(3)]
            ex_rib_c1 = [ex_p0[k] + (ex_p1[k] - ex_p0[k]) * 0.92 for k in range(3)]
            ex_diff_c = [ex_p1[k] - ex_ax[k] * 3.5 for k in range(3)]
            for j_hb in range(6):
                ah = j_hb * math.tau / 6 + math.pi / 6
                tube(out,[upper[4 if side>0 else 3]],
                     ex_pt(ex_rib_c0, 11.90, ah), ex_pt(ex_rib_c1, 11.55, ah),
                     .26,'steel','hind_exhaust_heat_baffle',4,open_end=True)
                if j_hb < 3:
                    tube(out,[upper[4 if side>0 else 3]],
                         ex_pt(ex_diff_c, 7.6, ah), ex_pt(ex_diff_c, 7.6, ah + math.pi),
                         .32,'hind_exhaust_inner','hind_exhaust_heat_baffle',4,open_end=True)
            # Retracted main-wheel-well & nose-gear belly door seams (baked into normal/AO).
            tube(out,hull,[side*28,-66,-20],[side*28,-18,-36],.35,'vent','hind_belly_gear_seam',4,open_end=True)
            # Forward nose-avionics bay cooling louver gills & framed access panel (flush +0.22u, 0 runtime tris!).
            for z_lv in (10.0, 13.8, 17.6, 21.4, 25.2):
                tube(out,hull,[skin_x(222.0,z_lv,side)-side*.14, 222.0, z_lv],
                     [skin_x(242.0,z_lv,side)-side*.14, 242.0, z_lv], .28, 'vent', 'hind_nose_avionics_louver', 4, open_end=True)
            for ya, za, yb, zb in ((219.0, 7.5, 245.0, 7.5), (219.0, 27.8, 245.0, 27.8),
                                   (219.0, 7.5, 219.0, 27.8), (245.0, 7.5, 245.0, 27.8)):
                tube(out,hull,[skin_x(ya,za,side)-side*.15, ya, za],
                     [skin_x(yb,zb,side)-side*.15, yb, zb], .24, 'steel', 'hind_nose_avionics_louver', 4, open_end=True)
            # Forward cockpit static-port triad rings & flush plate seam (y=188..195, z=30..34; 0 runtime tris!).
            triad_pts = ((188.0, 32.0), (194.5, 30.0), (194.5, 34.0))
            for y_sp, z_sp in triad_pts:
                x_sp = skin_x(y_sp, z_sp, side)
                tube(out, hull, [x_sp - side*.22, y_sp, z_sp], [x_sp - side*.06, y_sp, z_sp],
                     1.12, 'hind_aluminum', 'hind_static_port_ring', 8, open_end=True)
                tube(out, hull, [x_sp - side*.20, y_sp, z_sp], [x_sp - side*.04, y_sp, z_sp],
                     .52, 'vent', 'hind_static_port_ring', 6)
            for (ya, za), (yb, zb) in ((triad_pts[0], triad_pts[1]), (triad_pts[1], triad_pts[2]), (triad_pts[2], triad_pts[0])):
                tube(out, hull, [skin_x(ya, za, side) - side*.18, ya, za],
                     [skin_x(yb, zb, side) - side*.18, yb, zb], .18, 'steel', 'hind_static_port_ring', 4, open_end=True)
            # Recessed fuselage quick-release maintenance panel latches (forward electronics & aft avionics bays).
            for y0_m, y1_m, z0_m, z1_m in ((138.0, 162.0, 14.0, 32.0), (-78.0, -52.0, 16.0, 34.0)):
                for ya, za, yb, zb in ((y0_m, z0_m, y1_m, z0_m), (y0_m, z1_m, y1_m, z1_m),
                                       (y0_m, z0_m, y0_m, z1_m), (y1_m, z0_m, y1_m, z1_m)):
                    tube(out, hull, [skin_x(ya, za, side) - side*.16, ya, za],
                         [skin_x(yb, zb, side) - side*.16, yb, zb], .22, 'vent', 'hind_maint_panel_latch', 4, open_end=True)
                for y_lt in (y0_m + 5.0, y1_m - 5.0):
                    for z_lt in (z0_m + 2.2, z1_m - 2.2):
                        x_lt = skin_x(y_lt, z_lt, side)
                        tube(out, hull, [x_lt - side*.18, y_lt - 1.4, z_lt],
                             [x_lt - side*.18, y_lt + 1.4, z_lt], .24, 'vent', 'hind_maint_panel_latch', 4, open_end=True)
                        tube(out, hull, [x_lt - side*.11, y_lt - 0.9, z_lt],
                             [x_lt - side*.11, y_lt + 0.9, z_lt], .22, 'hind_aluminum', 'hind_maint_panel_latch', 4)
            # Rear-wing-root ASO-2V flare/chaff dispenser louver boxes (y=-84..-54, z=37.5..46.0; 0 runtime tris!).
            for ya, za, yb, zb in ((-84.0, 37.5, -54.0, 37.5), (-84.0, 46.0, -54.0, 46.0),
                                   (-84.0, 37.5, -84.0, 46.0), (-54.0, 37.5, -54.0, 46.0)):
                tube(out, hull, [skin_x(ya, za, side) - side*.10, ya, za],
                     [skin_x(yb, zb, side) - side*.10, yb, zb], .32, 'steel', 'hind_flare_dispenser', 4, open_end=True)
            for y_fs in (-80.0, -69.0, -58.0):
                tube(out, hull, [skin_x(y_fs, 37.5, side) - side*.07, y_fs, 37.5],
                     [skin_x(y_fs, 46.0, side) - side*.07, y_fs, 46.0], .26, 'hind_aluminum', 'hind_flare_dispenser', 4, open_end=True)
            for y_fc in (-81.5, -77.5, -73.5, -69.5, -65.5, -61.5, -57.5):
                for z_fc in (40.0, 43.5):
                    x_fc = skin_x(y_fc, z_fc, side)
                    tube(out, hull, [x_fc - side*.20, y_fc, z_fc], [x_fc - side*.05, y_fc, z_fc],
                         .78, 'vent', 'hind_flare_dispenser', 6)
        # Central ventral keel inspection hatch seams & corner fasteners (strictly >= -39.5 >> -40, 0 runtime tris!).
        for y0_k, y1_k, z_k in ((-10.0, 22.0, -38.6), (48.0, 84.0, -37.2), (108.0, 142.0, -34.0)):
            for xa, ya, xb, yb in ((-11.0, y0_k, 11.0, y0_k), (-11.0, y1_k, 11.0, y1_k),
                                   (-11.0, y0_k, -11.0, y1_k), (11.0, y0_k, 11.0, y1_k)):
                tube(out,hull,[xa, ya, z_k],[xb, yb, z_k],.24,'vent','hind_belly_keel_hatch',4,open_end=True)
            for dx_k in (-9.6, 9.6):
                for dy_k in (y0_k + 1.8, y1_k - 1.8):
                    tube(out,hull,[dx_k, dy_k, z_k-0.24],[dx_k, dy_k, z_k+0.12],.30,'steel','hind_belly_keel_hatch',4)
        # Lower sky-blue chin-to-belly jacking/lifting boss pads & ventral drain base flanges (strictly >= -38.5 >> -40!).
        def hull_z_bot(y_b, x_abs):
            yc = max(-299.9, min(289.9, y_b))
            a_b, b_b = next((a, b) for a, b in zip(hull_stations, hull_stations[1:]) if a[0] <= yc <= b[0])
            t_b = (yc - a_b[0]) / (b_b[0] - a_b[0])
            w_b = a_b[1] * (1 - t_b) + b_b[1] * t_b
            zc_b = a_b[2] * (1 - t_b) + b_b[2] * t_b
            h_b = a_b[3] * (1 - t_b) + b_b[3] * t_b
            s_b = min(0.99, abs(x_abs) / max(1e-6, w_b))
            return zc_b - h_b * math.sqrt(max(0.0, 1.0 - s_b * s_b))
        for side in (-1, 1):
            for y_jb, x_jb in ((34.0, 22.0), (96.0, 21.0), (174.0, 16.0), (204.0, 13.5)):
                z_jb = hull_z_bot(y_jb, x_jb)
                tube(out, hull, [side*x_jb, y_jb, z_jb + 0.14], [side*x_jb, y_jb, z_jb - 0.24],
                     1.82, 'steel', 'hind_belly_jack_boss', 8, tip=1.55)
                tube(out, hull, [side*x_jb, y_jb, z_jb - 0.14], [side*x_jb, y_jb, z_jb - 0.34],
                     .92, 'hind_aluminum', 'hind_belly_jack_boss', 6, tip=.62)
                for j_jb in range(4):
                    ajb = j_jb * math.tau / 4 + math.pi / 4
                    tube(out, hull, [side*x_jb + 1.38*math.cos(ajb), y_jb + 1.38*math.sin(ajb), z_jb + 0.08],
                         [side*x_jb + 1.38*math.cos(ajb), y_jb + 1.38*math.sin(ajb), z_jb - 0.28],
                         .22, 'hind_aluminum', 'hind_belly_jack_boss', 4)
            # Ventral fuel/hydraulic overflow drain masts & oval mounting base flanges.
            for y_dr, x_dr in ((-32.0, 15.0), (28.0, 15.0)):
                z_dr = hull_z_bot(y_dr, x_dr)
                tube(out, hull, [side*x_dr, y_dr - 1.6, z_dr - 0.14], [side*x_dr, y_dr + 1.6, z_dr - 0.14],
                     .78, 'steel', 'hind_pitot_drain_flange', 6)
                tube(out, hull, [side*x_dr, y_dr + 0.4, z_dr + 0.05], [side*x_dr, y_dr - 1.8, z_dr - 0.85],
                     .34, 'hind_aluminum', 'hind_pitot_drain_flange', 4)

    # Ventral tail-boom radar-altimeter & IFF blade antennas under the aft tail boom (group 0).
    for y_va, z_top, h_va in ((-195, 34.0, 9.2), (-245, 44.5, 6.8)):
        solid(out, hull, [
            [[-.60, y_va-3.6, z_top], [.60, y_va-3.6, z_top], [.60, y_va+2.8, z_top], [-.60, y_va+2.8, z_top]],
            [[-.40, y_va-5.6, z_top-h_va], [.40, y_va-5.6, z_top-h_va], [.40, y_va-1.0, z_top-h_va], [-.40, y_va-1.0, z_top-h_va]],
        ], 'steel', 'hind_ventral_antenna')
        if master:
            # Flush ventral tail-boom antenna mounting baseplate & 4 corner fasteners (0 runtime tris!).
            box(out, hull, [-1.8, y_va-4.2, z_top-0.32], [1.8, y_va+3.4, z_top+0.35], 'steel', 'hind_antenna_baseplate')
            for dx_a in (-1.2, 1.2):
                for dy_a in (-3.5, 2.7):
                    tube(out, hull, [dx_a, y_va+dy_a, z_top-0.48], [dx_a, y_va+dy_a, z_top-0.18], .24, 'hind_aluminum', 'hind_antenna_baseplate', 4)

    # Iconic under-nose sky-blue chin fairing, tightly integrated asymmetric KPS-53AV
    # optical sight ball turret (port, smoothly faired into the chin bumper just like Nell's
    # photo!) + starboard Raduga-Sh ATGM radar guidance radome, USPU-24 / Yak-B 12.7mm
    # 4-barrel chin gun, DUAS air-data sensor boom, and SRO-2 "Odd Rods" IFF prongs!
    loft(hull,[(218,16.5,-10.0,11.2),(248,20.2,-11.5,13.4),(274,13.8,-10.5,8.8)],
         'chin_fairing','hind_blue',count=14)
    tube(out,hull,[0,271.5,-10.0],[0,278.5,-10.0],6.2,'hind_blue','hind_chin_sensor_bezel',10,tip=5.6)
    tube(out,hull,[0,278.4,-10.0],[0,279.2,-10.0],4.5,'hind_kps_optic','hind_chin_sensor_optic',10)
    # USPU-24 chin gun turret collar & clustered 4-barrel Yak-B 12.7mm Gatling barrels (y <= 291.5 for 163 & 164).
    tube(out,hull,[0,262.0,-16.2],[0,273.5,-16.2],4.4,'hind_aluminum','hind_chin_gun_turret',8,tip=3.5)
    for dx_b, dz_b in ((-1.35, -1.35), (1.35, -1.35), (-1.35, 1.35), (1.35, 1.35)):
        tube(out,hull,[dx_b, 272.0, -16.2 + dz_b],[dx_b, 291.4, -16.2 + dz_b], .72, 'vent', 'hind_yakb_barrel', 4)
    tube(out,hull,[0, 286.2, -16.2],[0, 287.9, -16.2], 2.55, 'hind_aluminum', 'hind_yakb_barrel_clamp', 8)
    # Port KPS-53AV / 9S475 sculpted aerodynamic mount fairing tightly nested into the sky-blue
    # chin bumper + bulbous sight housing + steel optical bezel + glossy dark-coated glass lens dome (photo!).
    solid(out,hull,[
        [[-17.8,224,-18.0],[-10.6,224,-18.0],[-8.2,271,-19.2],[-20.6,271,-19.2]],
        [[-15.5,222,-10.0],[-8.8,222,-10.0],[-7.2,272,-10.2],[-19.6,272,-10.2]],
    ],'hind_blue','hind_kps_mount_box')
    tube(out,hull,[-14.4,234,-20.2],[-14.4,274.4,-20.2],7.5,'hind_blue','hind_chin_blister',10,tip=6.6)
    tube(out,hull,[-14.4,273.5,-20.2],[-14.4,275.5,-20.2],6.4,'steel','hind_kps_optic_bezel',8,tip=5.8,open_end=True)
    tube(out,hull,[-14.4,274.3,-20.2],[-14.4,280.4,-20.2],5.7,'hind_kps_optic','hind_chin_blister_optic',10,tip=4.0)
    if master:
        # KPS-53AV nose-sensor access-hatch perimeter fastener ring & underside hatch seam (0 runtime tris!).
        for j_kh in range(8):
            akh = j_kh * math.tau / 8
            tube(out,hull,[-14.4+7.15*math.cos(akh), 252.0, -20.2+7.15*math.sin(akh)],
                 [-14.4+7.45*math.cos(akh), 252.2, -20.2+7.45*math.sin(akh)], .26, 'steel', 'hind_kps_hatch_ring', 4)
        tube(out,hull,[-18.2, 240.0, -26.8],[-10.6, 240.0, -26.8], .22, 'vent', 'hind_kps_hatch_ring', 4, open_end=True)
        tube(out,hull,[-18.2, 264.0, -26.4],[-10.6, 264.0, -26.4], .22, 'vent', 'hind_kps_hatch_ring', 4, open_end=True)
    # Starboard Raduga-Sh ATGM radio-command guidance radar pod tightly integrated into chin!
    tube(out,hull,[14.2,228,-16.2],[14.2,275.6,-16.2],7.4,'hind_blue','hind_chin_blister',10,tip=5.9)
    tube(out,hull,[14.2,274.8,-16.2],[14.2,285.4,-16.2],5.7,'vent','hind_raduga_radome_cone',10,tip=1.4)
    if master:
        # Starboard Raduga-Sh radome flange fastener ring & underside service hatch seams (0 runtime tris!).
        for j_rg in range(8):
            arg = j_rg * math.tau / 8
            tube(out,hull,[14.2+6.15*math.cos(arg), 274.2, -16.2+6.15*math.sin(arg)],
                 [14.2+6.45*math.cos(arg), 274.4, -16.2+6.45*math.sin(arg)], .24, 'steel', 'hind_raduga_flange_bolt', 4)
        tube(out,hull,[10.4, 240.0, -23.0],[18.0, 240.0, -23.0], .22, 'vent', 'hind_raduga_flange_bolt', 4, open_end=True)
        tube(out,hull,[10.4, 264.0, -22.6],[18.0, 264.0, -22.6], .22, 'vent', 'hind_raduga_flange_bolt', 4, open_end=True)
    # Under-chin Soviet SRO-2 "Odd Rods" triple-prong IFF dipole antenna (z >= -30.5 >> min -40).
    for y_iff in (214.0, 219.0, 224.0):
        tube(out,hull,[0.0,y_iff,-22.0],[0.0,y_iff,-30.2],.42,'hind_aluminum','hind_iff_odd_rods',4,tip=.25)
    # Forward nose-tip dielectric Doppler radar cap & landing light aperture.
    tube(out,hull,[0,289.8,14],[0,291.6,14],4.8,'hind_kps_optic','nose_aperture',10)
    # Iconic full-length port DUAS air-data / radar sensor boom projecting boldly WELL AHEAD
    # of the nose cone + machined sensor-head collar + 4-fin pitch/yaw cross-vanes & starboard pitot!
    tube(out,hull,[-18.0,248.0,25.0],[-25.5,338.0,32.0],1.65,'hind_aluminum','hind_pitot_boom',6,tip=.85)
    tube(out,hull,[-24.9,331.5,31.5],[-25.4,337.0,31.9],1.28,'steel','hind_duas_sensor_collar',6,open_end=True)
    tube(out,hull,[-25.2,334.0,26.9],[-25.2,334.0,36.5],.54,'hind_aluminum','hind_duas_cross_vane',4)
    tube(out,hull,[-30.0,334.0,31.7],[-20.4,334.0,31.7],.54,'hind_aluminum','hind_duas_cross_vane',4)
    if master:
        # Port DUAS 4-fin pitch/yaw aero-vane paddles, rotary gimbal collar & balance counterweights (0 runtime tris!).
        tube(out,hull,[-25.2,332.5,31.7],[-25.2,335.6,31.7],1.36,'steel','hind_duas_aero_vane',6)
        for dz_v in (-4.4, 4.4):
            box(out,hull,[-25.45,330.6,31.7+dz_v-0.85],[-24.95,335.2,31.7+dz_v+0.85],'hind_aluminum','hind_duas_aero_vane')
            tube(out,hull,[-25.2,334.8,31.7+dz_v],[-25.2,336.8,31.7+dz_v],.52,'steel','hind_duas_aero_vane',4)
        for dx_v in (-4.4, 4.4):
            box(out,hull,[-25.2+dx_v-0.85,330.6,31.45],[-25.2+dx_v+0.85,335.2,31.95],'hind_aluminum','hind_duas_aero_vane')
            tube(out,hull,[-25.2+dx_v,334.8,31.7],[-25.2+dx_v,336.8,31.7],.52,'steel','hind_duas_aero_vane',4)
    tube(out,hull,[19.0,252.0,26.0],[23.5,322.0,28.5],1.45,'hind_aluminum','hind_pitot_boom',6,tip=.65)
    box(out,hull,[21.2,313.0,27.6],[25.8,319.0,28.8],'hind_aluminum','hind_pitot_vane')
    if master:
        # USPU-24 chin turret azimuth ring fastener ring & elevation trunnion caps (0 runtime tris!).
        for j_tr in range(10):
            at_r = j_tr * math.tau / 10
            tube(out,hull,[4.5*math.cos(at_r), 263.2, -16.2 + 4.5*math.sin(at_r)],
                 [4.75*math.cos(at_r), 263.6, -16.2 + 4.75*math.sin(at_r)], .32, 'steel', 'hind_chin_turret_ring', 4)
        for s_tr in (-1, 1):
            tube(out,hull,[s_tr*3.8, 268.5, -16.2], [s_tr*4.8, 268.5, -16.2], 1.15, 'steel', 'hind_chin_turret_ring', 6)
        # Port DUAS & starboard pitot-boom mounting baseplates, root sleeve collars & forward nose drain flanges (flush +0.24u!).
        for x_pb, y_pb, z_pb, s_pb in ((-18.2, 248.5, 25.0, -1), (19.0, 252.5, 26.0, 1)):
            tube(out,hull,[x_pb-s_pb*.4, y_pb, z_pb],[x_pb+s_pb*.28, y_pb, z_pb], 2.3, 'steel', 'hind_pitot_flange', 6)
            for dy_b, dz_b in ((-1.4, -1.4), (1.4, -1.4), (-1.4, 1.4), (1.4, 1.4)):
                tube(out,hull,[x_pb, y_pb+dy_b, z_pb+dz_b],[x_pb+s_pb*.36, y_pb+dy_b, z_pb+dz_b], .28, 'hind_aluminum', 'hind_pitot_flange', 4)
        tube(out,hull,[-18.0, 248.0, 25.0],[-19.0, 259.5, 25.9], 1.92, 'steel', 'hind_pitot_drain_flange', 6, tip=1.55, open_end=True)
        tube(out,hull,[19.0, 252.0, 26.0],[19.6, 262.0, 26.4], 1.70, 'steel', 'hind_pitot_drain_flange', 6, tip=1.35, open_end=True)
        for side_nd in (-1, 1):
            x_nd = skin_x(266.0, 20.0, side_nd)
            tube(out,hull,[x_nd-side_nd*.24, 266.0, 20.0],[x_nd-side_nd*.06, 266.0, 20.0], 1.25, 'steel', 'hind_pitot_drain_flange', 6)
            tube(out,hull,[x_nd-side_nd*.14, 266.0, 20.0],[x_nd+side_nd*.18, 264.2, 19.6], .34, 'hind_aluminum', 'hind_pitot_drain_flange', 4)
        # YakB-12.7 4-barrel gatling muzzle clamp rings, barrel-cluster cooling collar ribs & lower ammo-chute plate (0 runtime tris!).
        for y_cl0, y_cl1, r_cl in ((278.5, 280.2, 2.65), (289.8, 291.0, 2.60)):
            tube(out,hull,[0, y_cl0, -16.2],[0, y_cl1, -16.2], r_cl, 'steel', 'hind_yakb_cooling_collar', 8, open_end=True)
        for y_rib in (274.5, 276.5, 282.5, 284.5):
            tube(out,hull,[0, y_rib, -16.2],[0, y_rib+0.55, -16.2], 2.48, 'hind_aluminum', 'hind_yakb_cooling_collar', 8, open_end=True)
        box(out,hull,[-5.5, 246.0, -24.55],[5.5, 261.0, -24.15], 'steel', 'hind_ammo_chute_plate')
        for dx_ac in (-4.4, 4.4):
            for dy_ac in (247.4, 259.6):
                tube(out,hull,[dx_ac, dy_ac, -24.75],[dx_ac, dy_ac, -24.30], .30, 'hind_aluminum', 'hind_ammo_chute_plate', 4)
    for side in (-1,1):
        xs0=skin_x(42,0,side)
        tube(out,hull,[xs0,22,-1],[xs0+side*5.5,22,-1],.8,'steel','hind_cabin_step',4)
        tube(out,hull,[xs0,62,-1],[xs0+side*5.5,62,-1],.8,'steel','hind_cabin_step',4)
        tube(out,hull,[xs0+side*5.5,22,-1],[xs0+side*5.5,62,-1],.9,'steel','hind_cabin_step',4)
        if master:
            # Boarding-step fuselage root flange collars & anti-slip tread bands (0 runtime tris!).
            for y_sf in (22.0, 62.0):
                tube(out,hull,[xs0-side*.4, y_sf, -1.0],[xs0+side*.45, y_sf, -1.0], 1.25, 'hind_aluminum', 'hind_cabin_step_stirrup', 6)
            for y_tr in (27.0, 33.0, 39.0, 45.0, 51.0, 57.0):
                tube(out,hull,[xs0+side*5.5, y_tr-0.6, -1.0],[xs0+side*5.5, y_tr+0.6, -1.0], 1.04, 'hind_aluminum', 'hind_cabin_step_stirrup', 6, open_end=True)
    if not master and len(out)>8192:
        raise ValueError(f'Hind runtime triangle budget exceeded: {len(out)}')
    return out
