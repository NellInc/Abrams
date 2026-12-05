"""Offline Cycles finishes for Tactical assets, with no runtime dependencies.

Generated coordinates are normalized per object. All patterns are anchored in
object space, never camera space. Materials change shading only, never meshes.
Palette values are authored sRGB bytes and converted to scene-linear colour.
"""
from __future__ import annotations


def _linear(rgb):
    def channel(v):
        v = v / 255.0
        return v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4
    return tuple(channel(v) for v in rgb) + (1.0,)


def _profile(name):
    """Return finish, nominal roughness, metallic and microrelief amplitude."""
    if name.startswith(('insignia_', 'us_flag_')) or name in ('army_flag', 'signal_red', 'red'):
        return 'signal', .65, 0., 0.
    if name in ('glass', 'cockpit', 'optic', 'lamp'):
        return 'optic', .19 if name != 'lamp' else .27, 0., 0.
    if name in ('tyre', 'vent', 'ruin_void', 'rubber'):
        return 'rubber', .89, 0., .0003
    if name in ('steel', 'exposed', 'track_edge'):
        return 'metal', .39 if name != 'track_edge' else .50, .86, .00028
    if name == 'track':
        return 'track', .76, .55, .0006
    if name.startswith(('wreck', 'ruin_char')) or name in ('burnt', 'rust', 'scorch'):
        return 'burnt', .91, .08, .0008
    if name in ('canvas', 'canvas_edge', 'cloth', 'cloth_light', 'cloth_shadow', 'webbing', 'army_cloth'):
        return 'fabric', .92, 0., .00055
    if name == 'skin':
        return 'skin', .68, 0., .00012
    if name == 'leather':
        return 'leather', .52, 0., .00032
    if name in ('timber', 'bark', 'tree_trunk', 'door'):
        return 'wood', .79, 0., .00065
    if name in ('ruin_brick', 'brick'):
        return 'brick', .88, 0., .0012
    if name in ('roof_clay', 'roof_ridge'):
        return 'clay', .83, 0., .0007
    if name in ('roof', 'roof_slate'):
        return 'slate', .75, 0., .0006
    if name in ('plaster', 'ruin_plaster'):
        return 'plaster', .91, 0., .00055
    if name in ('stone_edge', 'ruin_stone', 'ruin_mortar', 'road', 'earth'):
        return 'stone', .94, 0., .0009
    if name in ('grass', 'yard_grass', 'foliage', 'tree_crown'):
        return 'organic', .92, 0., .0005
    if name == 'water':
        return 'water', .25, 0., .00015
    return 'paint', .72, 0., .00038


CAMOUFLAGE_SHAPES = tuple(range(115, 145)) + (159, 160, 163, 164)
CAMOUFLAGE_PALETTES = {
    'nato': ((98, 116, 75), (122, 97, 69), (56, 62, 54)),
    'eastern': ((92, 110, 64), (150, 141, 98), (54, 71, 46)),
    'hind': ((72, 92, 52), (194, 190, 162), (50, 68, 42)),
}


def camouflage_role(shape, name, component=''):
    """Paint eligibility only; rubber, glazing, signals and bare metal stay intact."""
    if shape not in CAMOUFLAGE_SHAPES:
        return ''
    if shape in tuple(range(116, 145, 2)) + (160,):
        plate = any(part in component for part in
                    ('sidewall', 'deck', 'turret', 'fender', 'roof', 'hull',
                     'plate', 'canister', 'gun_barrel', 'gun_root', 'glacis', 'bustle'))
        return 'wreck' if name in ('burnt', 'rust') and plate and not component.endswith('_torn_edge') else ''
    return 'paint' if name in ('olive', 'olive_edge', 'wheel', 'hub', 'hatch',
                              'equipment', 'signal_red', 'hind_olive', 'hind_pale') else ''


def camouflage_family(shape):
    intact = shape - 1 if shape in tuple(range(116, 145, 2)) + (160,) else shape
    if intact in (125, 127, 129, 131):
        return 'nato'
    return 'hind' if shape in (163, 164) else 'eastern'


def material(bpy, name, shape, camo_role=None):
    """Create a distinct procedural material for one original material role.

    The caller may extend MATERIALS before calling. Linked Metallic is meaningful
    and should be emission-baked from its socket, rather than its default value.
    Signals intentionally bypass all weathering so source markings stay legible.
    """
    from tools.build_pc_modern_assets import MATERIALS, WALL_PAINT, ROOF_PAINT, DOOR_PAINT
    polish=shape not in (158,159)

    # These legacy source-colour roles mark vehicle weapon/rack sheets,
    # not red-painted hardware. True scene signals retain their exact colour.
    if camo_role is None:camo_role=camouflage_role(shape,name)
    if name=='signal_red' and (115<=shape<=144 or shape in (159,160)):name='equipment'
    custom=None
    if name.startswith('cabin_'):
        from tools.pc_tactical_cabin import FINISHES
        custom=FINISHES[name]
    elif name.startswith('architecture_'):
        from tools.pc_tactical_architecture import FINISHES
        custom=FINISHES[name]
    elif name.startswith('crew_head_'):
        from tools.pc_tactical_crew_heads import FINISHES
        custom=FINISHES[name]
    elif name.startswith('crew_'):
        from tools.pc_tactical_crews import FINISHES
        custom=FINISHES[name]
    elif name.startswith('bridge_'):
        from tools.pc_tactical_bridges import FINISHES
        custom=FINISHES[name]
    elif name.startswith('refinement_'):
        from tools.pc_tactical_vehicle_refinement import FINISHES
        custom=FINISHES[name]
    elif name.startswith('truck_'):
        from tools.pc_tactical_wheeled_vehicles import FINISHES
        custom=FINISHES[name]
    elif name.startswith('hind_'):
        from tools.pc_tactical_aircraft import FINISHES
        custom=FINISHES.get(name)
    rgb = custom[1] if custom else MATERIALS.get(name, MATERIALS['olive'])
    if shape==157 and name=='yard_grass':rgb=(89,109,60)
    if name == 'plaster':
        rgb = WALL_PAINT.get(shape, rgb)
    elif name in ('roof', 'roof_slate'):
        rgb = ROOF_PAINT.get(shape, rgb)
    elif name == 'door':
        rgb = DOOR_PAINT.get(shape, rgb)
    color = _linear(rgb)
    finish, roughness, metallic, relief = (custom[2] or _profile(custom[0])) if custom else _profile(name)
    mat = bpy.data.materials.new(f'Tactical_{shape}_{name}')
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes.get('Principled BSDF')
    bsdf.inputs['Base Color'].default_value = color
    bsdf.inputs['Roughness'].default_value = roughness
    bsdf.inputs['Metallic'].default_value = metallic
    mat.diffuse_color = color
    mat['tactical_finish'] = finish
    mat['source_material'] = name
    if camo_role:mat['camouflage_family']=camouflage_family(shape)

    def node(kind, label):
        n = nodes.new(kind)
        n.label = label
        return n

    def connect(source, target):
        links.new(source, target)

    def math(op, a, b=0.):
        n = node('ShaderNodeMath', op)
        n.operation = op
        for i, value in enumerate((a, b)):
            if isinstance(value, (int, float)):
                n.inputs[i].default_value = value
            else:
                connect(value, n.inputs[i])
        return n.outputs[0]

    def remap(value, low, high, outlow=0., outhigh=1.):
        n = node('ShaderNodeMapRange', 'Clamped finish mask')
        n.clamp = True
        for socket, value_ in zip(('From Min', 'From Max', 'To Min', 'To Max'),
                                  (low, high, outlow, outhigh)):
            n.inputs[socket].default_value = value_
        connect(value, n.inputs['Value'])
        return n.outputs['Result']

    def mix(factor, a, b, mode='MIX'):
        n = node('ShaderNodeMixRGB', 'Finish colour layering')
        n.blend_type = mode
        for i, value in enumerate((factor, a, b)):
            if isinstance(value, (int, float, tuple, list)):
                n.inputs[i].default_value = value
            else:
                connect(value, n.inputs[i])
        return n.outputs[0]

    def scaled(vector, scale):
        n = node('ShaderNodeVectorMath', 'Object-anchored anisotropy')
        n.operation = 'MULTIPLY'
        connect(vector, n.inputs[0])
        n.inputs[1].default_value = scale
        return n.outputs['Vector']

    def noise(vector, scale, detail=2.):
        n = node('ShaderNodeTexNoise', 'Stable pigment / surface variation')
        connect(vector, n.inputs['Vector'])
        n.inputs['Scale'].default_value = scale
        n.inputs['Detail'].default_value = detail
        n.inputs['Roughness'].default_value = .65
        return n.outputs['Fac']

    if finish == 'signal':
        return mat
    if finish == 'optic':
        # Opaque coated lenses survive diffuse baking; transmission would bake black.
        if 'Coat Weight' in bsdf.inputs:
            if shape in (163, 164) and name == 'hind_cabin_glass':
                # Soften clearcoat on flat side troop-cabin windows so they read as
                # uniform recessed smoked armored glass without blinding white glare.
                bsdf.inputs['Coat Weight'].default_value = .06
                bsdf.inputs['Coat Roughness'].default_value = .45
            else:
                bsdf.inputs['Coat Weight'].default_value = .42
                bsdf.inputs['Coat Roughness'].default_value = .12
        if shape in (115, 117, 119, 121, 123, 125, 127, 129, 131, 133, 135, 139) and name == 'optic':
            # Round 35: Live-Godot tactical_daylight calibrated multi-coated military optics
            # for intact MBTs & IFVs (periscope prisms, gunner/thermal sights & IR searchlights):
            # deep dark teal-indigo optical prism core with subtle violet-to-emerald AR coating
            # interference shift, curbed upper-hemisphere sky floor & tight jewel-like diagonal
            # glint ribbon (Roughness=0.10, Coat=0.78/0.04) that gleams cleanly under live Godot!
            if 'Coat Weight' in bsdf.inputs:
                bsdf.inputs['Coat Weight'].default_value = .78
                bsdf.inputs['Coat Roughness'].default_value = .04
            bsdf.inputs['Roughness'].default_value = .10
            bsdf.inputs['Metallic'].default_value = .08
            o_norm = node('ShaderNodeNewGeometry', 'Armored optic orientation')
            ot_norm = node('ShaderNodeVectorTransform', 'Optic normal to object')
            ot_norm.vector_type = 'NORMAL'; ot_norm.convert_from = 'WORLD'; ot_norm.convert_to = 'OBJECT'
            connect(o_norm.outputs['Normal'], ot_norm.inputs['Vector'])
            o_axes = node('ShaderNodeSeparateXYZ', 'Optic normal XYZ')
            connect(ot_norm.outputs[0], o_axes.inputs[0])
            o_coords = node('ShaderNodeTexCoord', 'Armored optic object coords')
            o_obj = node('ShaderNodeSeparateXYZ', 'Armored optic object XYZ')
            connect(o_coords.outputs['Object'], o_obj.inputs[0])
            # Deep dark teal-indigo prism core + subtle violet/emerald multi-layer AR coating tint.
            prism_t = remap(math('ADD', o_axes.outputs['Z'], math('MULTIPLY', o_axes.outputs['Y'], .35)), -.25, .92, 0., 1.)
            o_core = mix(prism_t, _linear((8, 20, 28)), _linear((18, 42, 54)))
            ar_shift = remap(math('ADD', math('MULTIPLY', o_axes.outputs['X'], .55), math('MULTIPLY', o_axes.outputs['Z'], .65)), -.55, .65, 0., 1.)
            ar_tint = mix(ar_shift, _linear((32, 22, 48)), _linear((16, 54, 52)))
            o_base = mix(.30, o_core, ar_tint)
            # Face-aligned object-space diagonal glint ribbon sized for periscopes & IR lenses.
            o_side = math('GREATER_THAN', math('ABSOLUTE', o_axes.outputs['X']), math('ABSOLUTE', o_axes.outputs['Y']))
            o_horiz = math('ADD', math('MULTIPLY', o_obj.outputs['X'], math('SUBTRACT', 1., o_side)),
                           math('MULTIPLY', o_obj.outputs['Y'], o_side))
            o_diag = math('FRACT', math('MULTIPLY', math('ADD', o_horiz, math('MULTIPLY', o_obj.outputs['Z'], .85)), 3.6))
            o_glint = remap(math('ABSOLUTE', math('SUBTRACT', o_diag, .5)), .015, .095, .36, 0.)
            o_sky_floor = remap(math('ADD', o_axes.outputs['Z'], math('MULTIPLY', o_axes.outputs['Y'], .28)), -.10, .95, .02, .15)
            o_alpha = remap(math('ADD', o_sky_floor, o_glint), 0., .58, .03, .44)
            o_glint_col = mix(o_glint, _linear((92, 138, 156)), _linear((190, 218, 228)))
            o_col = mix(o_alpha, o_base, o_glint_col)
            connect(o_col, bsdf.inputs['Base Color'])
        if shape in (137, 141, 143, 159) and name == 'optic':
            # Round 33: Live-Godot tactical_daylight calibrated translucent armored cab glass
            # for BTR-70 (137), BRDM-2/3 (141/143) & Utility Truck (159): deep smoky-charcoal
            # armored cab interior (glare-shield coaming, subtle muted slate-teal instrument
            # recess & shadowed twin crew headrest silhouettes anchored to each vehicle's real
            # window height) under a curbed upper-hemisphere sky reflection floor + crisp
            # blue-slate diagonal specular glint ribbon (roughness 0.12) that stays rich
            # dark-smoked translucent glass under Godot's live x1.18 daylight & GGX specular!
            if 'Coat Weight' in bsdf.inputs:
                bsdf.inputs['Coat Weight'].default_value = .74
                bsdf.inputs['Coat Roughness'].default_value = .04
            bsdf.inputs['Roughness'].default_value = .12
            bsdf.inputs['Metallic'].default_value = .06
            w_norm = node('ShaderNodeNewGeometry', 'Cab glass orientation')
            wt_norm = node('ShaderNodeVectorTransform', 'Cab glass normal to object')
            wt_norm.vector_type = 'NORMAL'; wt_norm.convert_from = 'WORLD'; wt_norm.convert_to = 'OBJECT'
            connect(w_norm.outputs['Normal'], wt_norm.inputs['Vector'])
            w_axes = node('ShaderNodeSeparateXYZ', 'Cab glass normal XYZ')
            connect(wt_norm.outputs[0], w_axes.inputs[0])
            w_coords = node('ShaderNodeTexCoord', 'Cab glass object coords')
            w_gen = node('ShaderNodeSeparateXYZ', 'Cab glass normalized XYZ')
            connect(w_coords.outputs['Generated'], w_gen.inputs[0])
            # Window-relative height (0=sill, 1=header) matched to real windscreen Z spans.
            gz_lo, gz_hi = (.65, .86) if shape == 159 else (.60, .72)
            z_rel = remap(w_gen.outputs['Z'], gz_lo, gz_hi, 0., 1.)
            # Deep smoky-charcoal armored cab cavity + subtle slate-teal dial recess + black glare coaming.
            cab_in = mix(z_rel, _linear((5, 8, 10)), _linear((13, 18, 20)))
            dash_m = remap(z_rel, .08, .28, .55, 0.)
            cab_in = mix(dash_m, cab_in, _linear((16, 30, 34)))
            glare_m = remap(z_rel, 0., .14, .88, 0.)
            cab_in = mix(glare_m, cab_in, _linear((8, 10, 12)))
            # Shadowed driver/commander seat backrests & subtle top headrest rim silhouettes.
            seat_cx = .21 if shape == 159 else .17
            abs_gx = math('ABSOLUTE', math('SUBTRACT', w_gen.outputs['X'], .50))
            seat_x = remap(math('ABSOLUTE', math('SUBTRACT', abs_gx, seat_cx)), .03, .10, 1., 0.)
            seat_z = remap(math('ABSOLUTE', math('SUBTRACT', z_rel, .48)), .08, .24, 1., 0.)
            cab_in = mix(math('MULTIPLY', math('MULTIPLY', seat_x, seat_z), .72), cab_in, _linear((26, 32, 29)))
            rim_z = remap(math('ABSOLUTE', math('SUBTRACT', z_rel, .66)), .03, .10, 1., 0.)
            cab_in = mix(math('MULTIPLY', math('MULTIPLY', seat_x, rim_z), .48), cab_in, _linear((54, 62, 58)))
            # Curbed upper-hemisphere sky floor + tight diagonal blue-slate reflection ribbon so
            # sloped windscreens (137/141/143) and upright cab panes (159) read as rich dark-smoked glass.
            sky_dome = remap(w_axes.outputs['Z'], .45, .98, .02, .16)
            front_sheen = remap(w_axes.outputs['Y'], .40, .99, .01, .11)
            glint_c = 1.10 if shape == 159 else 1.00
            diag_glint = remap(
                math('ABSOLUTE', math('SUBTRACT', math('ADD', w_gen.outputs['X'], math('MULTIPLY', w_gen.outputs['Z'], .75)), glint_c)),
                .010, .070, .30, 0.)
            g_alpha = remap(math('ADD', math('ADD', sky_dome, front_sheen), diag_glint), 0., .60, .03, .42)
            w_sky = mix(diag_glint, _linear((118, 138, 152)), _linear((196, 210, 222)))
            w_col = mix(g_alpha, cab_in, w_sky)
            connect(w_col, bsdf.inputs['Base Color'])
        if shape in (163, 164) and name == 'hind_canopy_glass':
            # Round 40: Authentic clear-to-lightly-tinted blown aviation Plexiglas matching
            # Nell's "07" Mi-24D/V photo (calibrated for BOTH Blender EEVEE & live Godot 4.7
            # tactical_daylight): readable mid-dark cockpit cavity, clearly visible armored
            # tandem seat backrests & pale olive-grey headrests, Soviet turquoise-slate
            # instrument bays under dark glare hoods, crisp opposite-side interior canopy
            # hoop ribs, and smooth curved sky-reflection sheen + tight specular ribbon!
            if 'Coat Weight' in bsdf.inputs:
                bsdf.inputs['Coat Weight'].default_value = .85
                bsdf.inputs['Coat Roughness'].default_value = .04
            bsdf.inputs['Roughness'].default_value = .09
            bsdf.inputs['Metallic'].default_value = .05
            g_norm = node('ShaderNodeNewGeometry', 'Canopy dome orientation')
            t_norm = node('ShaderNodeVectorTransform', 'Canopy normal to object')
            t_norm.vector_type = 'NORMAL'; t_norm.convert_from = 'WORLD'; t_norm.convert_to = 'OBJECT'
            connect(g_norm.outputs['Normal'], t_norm.inputs['Vector'])
            n_axes = node('ShaderNodeSeparateXYZ', 'Canopy normal XYZ')
            connect(t_norm.outputs[0], n_axes.inputs[0])
            c_coords = node('ShaderNodeTexCoord', 'Canopy physical coords')
            c_phys = node('ShaderNodeSeparateXYZ', 'Canopy physical XYZ')
            connect(scaled(c_coords.outputs['Object'], (64., 64., 64.)), c_phys.inputs[0])
            abs_x = math('ABSOLUTE', c_phys.outputs['X'])

            def ellip_yz(cy, cz, ry, rz):
                # Side-profile (Y, Z) projection so cockpit forms read cleanly through
                # both the plump blown side walls and stepped flat armored windscreens.
                dy = math('DIVIDE', math('SUBTRACT', c_phys.outputs['Y'], cy), ry)
                dz = math('DIVIDE', math('SUBTRACT', c_phys.outputs['Z'], cz), rz)
                d2 = math('ADD', math('MULTIPLY', dy, dy), math('MULTIPLY', dz, dz))
                return remap(d2, .55, 1.02, 1., 0.)

            def band_yz(y0, y1, z0, z1, feather=3.0):
                ym = math('MULTIPLY', remap(c_phys.outputs['Y'], y0 - feather, y0 + feather, 0., 1.),
                          remap(c_phys.outputs['Y'], y1 - feather, y1 + feather, 1., 0.))
                zm = math('MULTIPLY', remap(c_phys.outputs['Z'], z0 - feather, z0 + feather, 0., 1.),
                          remap(c_phys.outputs['Z'], z1 - feather, z1 + feather, 1., 0.))
                return math('MULTIPLY', ym, zm)

            # Readable mid-dark tandem cockpit cavity (pilot crown z~110, gunner crown z~90).
            sky_in = remap(c_phys.outputs['Z'], 48., 110., 0., 1.)
            interior = mix(sky_in, _linear((26, 34, 36)), _linear((56, 68, 72)))
            # Lower armored cockpit tub & side-console ledges tucked cleanly near the raised sills.
            sill_g = band_yz(174., 270., 45., 62., 3.5)
            sill_p = band_yz(84., 166., 62., 74., 3.5)
            interior = mix(math('MULTIPLY', math('MAXIMUM', sill_g, sill_p), .48), interior, _linear((44, 52, 48)))
            # Internal armored rear cockpit bulkheads behind gunner (y~178) & pilot (y~88).
            bulk_g = band_yz(172., 186., 58., 84., 3.0)
            bulk_p = band_yz(82., 96., 70., 102., 3.0)
            bulk_lit = mix(sky_in, _linear((42, 52, 46)), _linear((68, 78, 70)))
            interior = mix(math('MULTIPLY', math('MAXIMUM', bulk_g, bulk_p), .72), interior, bulk_lit)
            # Clearly visible armored tandem seat backrests & pale olive-grey headrests.
            seat_g = ellip_yz(194., 68.5, 10.5, 10.5)
            seat_p = ellip_yz(103., 82.0, 11.5, 12.5)
            interior = mix(math('MULTIPLY', math('MAXIMUM', seat_g, seat_p), .80), interior, _linear((54, 64, 56)))
            head_g = ellip_yz(191., 77.5, 5.6, 5.0)
            head_p = ellip_yz(100., 94.5, 6.2, 5.6)
            interior = mix(math('MULTIPLY', math('MAXIMUM', head_g, head_p), .82), interior, _linear((70, 80, 72)))
            rim_g = ellip_yz(192., 81.2, 4.8, 2.0)
            rim_p = ellip_yz(101., 98.8, 5.2, 2.2)
            interior = mix(math('MULTIPLY', math('MAXIMUM', rim_g, rim_p), .62), interior, _linear((114, 124, 116)))
            # Distinct Soviet turquoise-slate instrument bays tucked under dark glare hoods.
            dial_tex = remap(noise(scaled(c_coords.outputs['Object'], (26., 26., 26.)), 4.5, 2.), .25, .75, .78, 1.15)
            dash_col = mix(.35, _linear((44, 82, 88)), mix(dial_tex, _linear((32, 62, 68)), _linear((58, 102, 108))))
            dash_g = ellip_yz(248., 58.0, 14., 7.0)
            dash_p = ellip_yz(149., 74.5, 14., 7.5)
            interior = mix(math('MULTIPLY', math('MAXIMUM', dash_g, dash_p), .78), interior, dash_col)
            glare_g = ellip_yz(244., 65.5, 14.5, 4.2)
            glare_p = ellip_yz(145., 81.5, 15.0, 4.6)
            interior = mix(math('MULTIPLY', math('MAXIMUM', glare_g, glare_p), .92), interior, _linear((22, 26, 28)))
            # Crisp opposite-side interior canopy hoop ribs, windscreen frames & gunner sill divider.
            rib_p = math('MAXIMUM',
                         remap(math('ABSOLUTE', math('SUBTRACT', c_phys.outputs['Y'], 138.)), .7, 2.3, .48, 0.),
                         remap(math('ABSOLUTE', math('SUBTRACT', c_phys.outputs['Y'], 114.)), .6, 2.0, .34, 0.))
            rib_g = math('MAXIMUM',
                         remap(math('ABSOLUTE', math('SUBTRACT', c_phys.outputs['Y'], 226.)), .7, 2.3, .48, 0.),
                         remap(math('ABSOLUTE', math('SUBTRACT', c_phys.outputs['Y'], 248.)), .8, 2.4, .36, 0.))
            rib_sill = math('MULTIPLY', band_yz(176., 252., 61., 66., 1.8), .34)
            interior = mix(math('MAXIMUM', math('MAXIMUM', rib_p, rib_g), rib_sill), interior, _linear((96, 108, 98)))
            # Smooth photographic curved blown-Plexiglas sky-reflection sheen & tight highlight ribbon.
            sky_dome = remap(n_axes.outputs['Z'], .38, .98, .05, .24)
            cheek_sheen = math('MULTIPLY', remap(math('ABSOLUTE', n_axes.outputs['X']), .70, .98, 0., .14),
                               remap(n_axes.outputs['Z'], .05, .65, .35, 1.))
            front_sheen = math('MULTIPLY', remap(n_axes.outputs['Y'], .58, .96, 0., .14),
                               remap(abs_x, 0., 26., 1., .30))
            glint_band = remap(
                math('ABSOLUTE', math('SUBTRACT', math('ADD', n_axes.outputs['Z'], math('MULTIPLY', n_axes.outputs['Y'], .28)), .82)),
                .012, .078, .34, 0.)
            glass_alpha = remap(math('ADD', math('ADD', math('ADD', sky_dome, cheek_sheen), front_sheen), glint_band), 0., .72, .14, .52)
            sky_col = mix(glint_band, _linear((158, 176, 188)), _linear((216, 226, 234)))
            glass_col = mix(glass_alpha, interior, sky_col)
            connect(glass_col, bsdf.inputs['Base Color'])
        if shape == 159 and name == 'truck_headlamp_glass':
            # Fluted sealed-beam military headlamp glass: crisp vertical Fresnel ribs
            # with glossy optics and subtle contrast.
            coords = node('ShaderNodeTexCoord', 'Normalized object bounds')
            vector = coords.outputs['Generated']
            flute = node('ShaderNodeTexWave', 'Sealed-beam glass fluting')
            flute.wave_type = 'BANDS'
            flute.bands_direction = 'X'
            connect(vector, flute.inputs['Vector'])
            flute.inputs['Scale'].default_value = 95.
            flute.inputs['Distortion'].default_value = .04
            height = flute.outputs['Fac']
            surface = mix(.22, color, mix(height, (.64, .66, .62, 1), (1.08, 1.07, 1.02, 1)), 'MULTIPLY')
            rough = math('MULTIPLY', roughness, .64)
            connect(surface, bsdf.inputs['Base Color'])
            connect(rough, bsdf.inputs['Roughness'])
            bump = node('ShaderNodeBump', 'Material-specific microscopic relief')
            bump.inputs['Strength'].default_value = .16
            bump.inputs['Distance'].default_value = .0016
            connect(height, bump.inputs['Height'])
            connect(bump.outputs['Normal'], bsdf.inputs['Normal'])
        if shape in (47, 145, 147, 149, 151, 153, 155, 156) and name in (
                'bridge_skylight_glass', 'cabin_glass', 'cabin_glass_sky',
                'architecture_glass', 'architecture_glass_sky', 'glass'):
            # Round 34: Live-Godot tactical_daylight calibrated dielectric architectural glass
            # for Hangar 47 skylights, cottages (147/149) & Cold War structures (145/151/153/155/156),
            # explicitly excluding Farm 157: darkened interior room cavity (subtle room-to-room
            # shadow, interior sill/ceiling depth & vertical curtain/mullion rhythm) under a curbed
            # sky floor + crisp object-space diagonal blue-slate daylight reflection ribbon.
            if 'Coat Weight' in bsdf.inputs:
                bsdf.inputs['Coat Weight'].default_value = .72
                bsdf.inputs['Coat Roughness'].default_value = .04
            bsdf.inputs['Roughness'].default_value = .12
            bsdf.inputs['Metallic'].default_value = 0.
            a_norm = node('ShaderNodeNewGeometry', 'Architectural glass orientation')
            at_norm = node('ShaderNodeVectorTransform', 'Architectural glass normal to object')
            at_norm.vector_type = 'NORMAL'; at_norm.convert_from = 'WORLD'; at_norm.convert_to = 'OBJECT'
            connect(a_norm.outputs['Normal'], at_norm.inputs['Vector'])
            a_axes = node('ShaderNodeSeparateXYZ', 'Architectural glass normal XYZ')
            connect(at_norm.outputs[0], a_axes.inputs[0])
            a_coords = node('ShaderNodeTexCoord', 'Architectural glass object coords')
            a_obj = node('ShaderNodeSeparateXYZ', 'Architectural glass object XYZ')
            connect(a_coords.outputs['Object'], a_obj.inputs[0])
            # Face-aligned in-plane (horiz, vert) coordinates so N/S/E/W walls and sloped
            # Hangar roof skylights all receive true 45-degree diagonal daylight ribbons.
            is_side = math('GREATER_THAN', math('ABSOLUTE', a_axes.outputs['X']), math('ABSOLUTE', a_axes.outputs['Y']))
            is_roof = math('GREATER_THAN', math('ABSOLUTE', a_axes.outputs['Z']), .5)
            horiz_wall = math('ADD', math('MULTIPLY', a_obj.outputs['X'], math('SUBTRACT', 1., is_side)),
                              math('MULTIPLY', a_obj.outputs['Y'], is_side))
            horiz = math('ADD', math('MULTIPLY', horiz_wall, math('SUBTRACT', 1., is_roof)),
                         math('MULTIPLY', a_obj.outputs['Y'], is_roof))
            vert = math('ADD', math('MULTIPLY', a_obj.outputs['Z'], math('SUBTRACT', 1., is_roof)),
                        math('MULTIPLY', a_obj.outputs['X'], is_roof))
            # Darkened interior room cavity + muted vertical curtain/mullion & sill/ceiling depth.
            room_var = remap(noise(a_coords.outputs['Object'], .85, 2.), .25, .75, 0., 1.)
            room = mix(room_var, _linear((7, 11, 14)), _linear((18, 24, 27)))
            curt_p = math('FRACT', math('MULTIPLY', horiz, 1.15))
            curtain = remap(math('ABSOLUTE', math('SUBTRACT', curt_p, .5)), .08, .34, 0., .45)
            room = mix(curtain, room, _linear((30, 35, 33)))
            sill_p = math('FRACT', math('MULTIPLY', vert, .75))
            sill_sh = remap(math('ABSOLUTE', math('SUBTRACT', sill_p, .5)), .32, .48, 0., .32)
            room = mix(sill_sh, room, _linear((5, 8, 10)))
            is_sky = (name == 'bridge_skylight_glass')
            is_upper = name.endswith('_sky')
            if is_sky:
                room = mix(.35, room, _linear((10, 14, 17)))
                sky_floor = remap(a_axes.outputs['Z'], .45, .98, .04, .14)
            else:
                sky_floor = .15 if is_upper else .07
            diag_u = math('MULTIPLY', math('ADD', horiz, math('MULTIPLY', vert, .85)), .32 if is_sky else .45)
            diag_p = math('FRACT', diag_u)
            diag_glint = remap(math('ABSOLUTE', math('SUBTRACT', diag_p, .5)), .018, .125, .28, 0.)
            g_alpha = remap(math('ADD', sky_floor, diag_glint), 0., .58, .04, .44)
            sky_col = mix(diag_glint, _linear((108, 134, 150)), _linear((194, 210, 224)))
            glass_col = mix(g_alpha, room, sky_col)
            connect(glass_col, bsdf.inputs['Base Color'])
        return mat

    coords = node('ShaderNodeTexCoord', 'Normalized object bounds')
    vector = coords.outputs['Generated']
    separate = node('ShaderNodeSeparateXYZ', 'Normalized height')
    connect(vector, separate.inputs[0])
    physical=None;collapse=None;contact=None
    if shape in (158,159):
        # Offline positions are raw source units, shared by game and master.
        physical=node('ShaderNodeSeparateXYZ','Source-unit contact coordinates')
        connect(scaled(coords.outputs['Object'],(64.,64.,64.)),physical.inputs[0])
        if shape==158:
            from tools.pc_tactical_architecture import FARM_RUBBLE_CLUSTERS
            collapse=0.
            for x,y,size in FARM_RUBBLE_CLUSTERS:
                dx=math('DIVIDE',math('SUBTRACT',physical.outputs['X'],x),62*size)
                dy=math('DIVIDE',math('SUBTRACT',physical.outputs['Y'],y),43*size)
                d2=math('ADD',math('MULTIPLY',dx,dx),math('MULTIPLY',dy,dy))
                d2=math('MULTIPLY',d2,remap(noise(vector,37.,3.),.25,.75,.58,1.55))
                halo=remap(d2,.05,1.5,1.,0.)
                collapse=math('MAXIMUM',collapse,halo)
        else:
            arch=0.
            for y in (-59,-22,70):
                dy=math('SUBTRACT',physical.outputs['Y'],y)
                dz=math('ADD',physical.outputs['Z'],20.)
                radial=math('SQRT',math('ADD',math('MULTIPLY',dy,dy),math('MULTIPLY',dz,dz)))
                band=remap(math('ABSOLUTE',math('SUBTRACT',radial,18.)),.5,6.,1.,0.)
                arch=math('MAXIMUM',arch,band)
            lower=remap(physical.outputs['Z'],-8.,6.,1.,0.)
            contact=math('MULTIPLY',math('MAXIMUM',arch,lower),
                         remap(math('ABSOLUTE',physical.outputs['X']),18.75,27.75,0.,1.))
    broad = noise(vector, 5.5, 3.)
    fine = noise(vector, 155., 2.)
    # Pigment modulation is broad and quiet; microrelief does not glitter.
    amplitude = .024 if shape==159 and finish=='paint' else .045 if shape==158 and finish in ('plaster','stone') else .065 if finish in ('paint', 'skin', 'rubber') else .12
    if polish and finish in ('paint','plaster','stone','skin'):amplitude=.035 if finish=='paint' else .02 if finish=='skin' else .065
    pigment = remap(broad, 0., 1., 1. - amplitude, 1. + amplitude)
    if camo_role:
        # Shared physical object coordinates keep patches continuous across
        # material boundaries and identical on low/master shells. No UV changes.
        family=camouflage_family(shape)
        intact=shape-1 if shape in tuple(range(116,145,2))+(160,) else shape
        if intact in (143,164):intact-=2 if intact==143 else 1
        pattern=node('ShaderNodeTexNoise','Broad object-space woodland patches')
        pattern.noise_dimensions='4D'
        connect(scaled(coords.outputs['Object'],(1.05,.70,1.0) if family!='hind' else (.34,.26,.34)),pattern.inputs['Vector'])
        pattern.inputs['Scale'].default_value=2.2
        pattern.inputs['Detail'].default_value=1.2
        pattern.inputs['Roughness'].default_value=.56
        pattern.inputs['Distortion'].default_value=.28
        pattern.inputs['W'].default_value=intact*.731
        ramp=node('ShaderNodeValToRGB','Green brown charcoal camouflage')
        ramp.color_ramp.interpolation='EASE'
        palette=CAMOUFLAGE_PALETTES[family]
        if family=='nato':
            stops=((0.,palette[0]),(.525,palette[0]),(.545,palette[1]),(.625,palette[1]),(.645,palette[2]),(1.,palette[2]))
        else:
            stops=((0.,palette[0]),(.485,palette[0]),(.505,palette[1]),(.585,palette[1]),(.605,palette[2]),(1.,palette[2]))
        for element in list(ramp.color_ramp.elements)[1:]:ramp.color_ramp.elements.remove(element)
        for i,(position,rgb_) in enumerate(stops):
            element=ramp.color_ramp.elements[0] if i==0 else ramp.color_ramp.elements.new(position)
            element.position=position;element.color=_linear(rgb_)
        connect(pattern.outputs['Fac'],ramp.inputs[0])
        color=mix(.58,color,ramp.outputs['Color']) if camo_role=='wreck' else ramp.outputs['Color']
    surface = mix(1., color, pigment, 'MULTIPLY')
    height = fine
    rough_variation=.025 if finish=='paint' else .055
    rough = remap(fine, 0., 1., max(.05, roughness - rough_variation), min(1., roughness + rough_variation))

    if finish == 'fabric':
        # Crossing raised threads, softly irregular rather than a checker print.
        threads = []
        axes = ('X', 'Z') if name.startswith('bridge_flag_') else ('X', 'Y')
        for axis in axes:
            wave = node('ShaderNodeTexWave', 'Woven canvas threads')
            wave.wave_type = 'BANDS'
            wave.bands_direction = axis
            connect(vector, wave.inputs['Vector'])
            wave.inputs['Scale'].default_value = 115.
            wave.inputs['Distortion'].default_value = .65
            threads.append(wave.outputs['Fac'])
        height = math('MULTIPLY', threads[0], threads[1])
        surface = mix(.18 if polish else .14, surface, mix(height, (.62, .62, .62, 1), (1., 1., 1., 1)), 'MULTIPLY')
        if shape in (115, 117, 119, 121, 123, 125, 127, 129, 131, 133, 135, 137, 139, 141, 143, 159, 161, 162) and not name.startswith('bridge_flag_'):
            # Round 42: Heavy-duck military canvas hoop-rib tension folds, upper sun-bleach
            # & lower-hem road-dust darkening (truck cargo tilt, mantlet covers & crew fatigues).
            hoop = node('ShaderNodeTexWave', 'Military canvas hoop tension folds')
            hoop.wave_type = 'BANDS'
            hoop.bands_direction = 'Y'
            connect(vector, hoop.inputs['Vector'])
            hoop.inputs['Scale'].default_value = 6.5 if shape == 159 else 11.0
            hoop.inputs['Distortion'].default_value = .25
            drape = noise(vector, 16., 2.)
            fold_sh = math('ADD', math('MULTIPLY', hoop.outputs['Fac'], .60), math('MULTIPLY', drape, .40))
            surface = mix(.16, surface, mix(fold_sh, (.82, .80, .76, 1.), (1.06, 1.05, 1.02, 1.)), 'MULTIPLY')
            sun_top = remap(separate.outputs['Z'], .62, .96, 0., .16)
            surface = mix(sun_top, surface, _linear((178, 170, 142)))
            hem_dust = math('MULTIPLY', remap(separate.outputs['Z'], .02, .34, .24, 0.), remap(broad, .20, .80, .55, 1.))
            surface = mix(hem_dust, surface, _linear((112, 102, 78)))
            height = math('ADD', math('MULTIPLY', height, .65), math('MULTIPLY', fold_sh, .35))
            relief = .00075
    elif finish == 'plaster':
        # Concept-matched concrete/stucco mottling, darker weathered plinth base,
        # and subtle eaves shadow along upper wall edges (02-trees-buildings-study.png).
        mottle = noise(vector, 14., 3.)
        surface = mix(.16, surface, mix(mottle, (.84, .82, .77, 1.), (1.05, 1.04, 1.01, 1.)), 'MULTIPLY')
        if shape not in (147, 149):
            plinth = remap(separate.outputs['Z'], .0, .17, 1., 0.)
            plinth = math('MULTIPLY', plinth, remap(broad, .15, .85, .75, 1.))
            surface = mix(math('MULTIPLY', plinth, .42), surface, _linear((104, 103, 94)))
        eaves = remap(separate.outputs['Z'], .82, .99, 0., .16)
        surface = mix(eaves, surface, _linear((72, 71, 63)))
        height = math('ADD', math('MULTIPLY', mottle, .45), math('MULTIPLY', fine, .55))
    elif finish == 'wood':
        grain = noise(scaled(vector, (15., 15., .7)), 8., 3.)
        height = grain
        surface = mix(.36 if name == 'architecture_char' else .30, surface,
                      mix(grain, (.36, .31, .24, 1) if name == 'architecture_char' else (.48, .40, .30, 1),
                          (1.12, 1.05, .92, 1)), 'MULTIPLY')
    elif finish in ('brick', 'clay', 'slate'):
        # Wall courses use horizontal tangent and vertical object height.
        # Pick the horizontal projection by the object-space face normal.
        geometry = node('ShaderNodeNewGeometry', 'Face-oriented masonry')
        transform = node('ShaderNodeVectorTransform', 'World normal to object')
        transform.vector_type = 'NORMAL'
        transform.convert_from = 'WORLD'
        transform.convert_to = 'OBJECT'
        connect(geometry.outputs['Normal'], transform.inputs['Vector'])
        ns = node('ShaderNodeSeparateXYZ', 'Object normal axes')
        connect(transform.outputs['Vector'], ns.inputs[0])
        side = math('GREATER_THAN', math('ABSOLUTE', ns.outputs['X']), math('ABSOLUTE', ns.outputs['Y']))
        horizontal = math('ADD', math('MULTIPLY', separate.outputs['X'], math('SUBTRACT', 1., side)),
                          math('MULTIPLY', separate.outputs['Y'], side))
        projection = node('ShaderNodeCombineXYZ', 'Masonry courses')
        connect(horizontal, projection.inputs['X'])
        if finish == 'brick':
            connect(separate.outputs['Z'], projection.inputs['Y'])
        else:
            vertical = math('ADD', math('MULTIPLY', separate.outputs['Y'], math('SUBTRACT', 1., side)),
                            math('MULTIPLY', separate.outputs['X'], side))
            connect(vertical, projection.inputs['Y'])
        brick = node('ShaderNodeTexBrick', 'Coursed brick or individual roof tiles')
        connect(projection.outputs[0], brick.inputs['Vector'])
        brick.inputs['Color1'].default_value = tuple(c * (.90 if finish == 'clay' else .94) for c in color[:3]) + (1.,)
        brick.inputs['Color2'].default_value = tuple(c * (1.10 if finish == 'clay' else 1.06) for c in color[:3]) + (1.,)
        brick.inputs['Mortar'].default_value = _linear((112, 106, 93) if finish == 'brick' else (48, 44, 38) if finish == 'clay' else (55, 54, 49))
        brick.inputs['Scale'].default_value = 13. if finish == 'brick' else 18.
        brick.inputs['Mortar Size'].default_value = .018 if finish == 'brick' else .008
        brick.inputs['Mortar Smooth'].default_value = .006
        brick.inputs['Brick Width'].default_value = .7
        brick.inputs['Row Height'].default_value = .28 if finish == 'brick' else .5
        surface = mix(.12, brick.outputs['Color'], surface)
        height = math('ADD', math('MULTIPLY', math('SUBTRACT', 1., brick.outputs['Fac']), .8), math('MULTIPLY', fine, .2))
    elif finish == 'burnt':
        if shape in tuple(range(116, 145, 2)) + (160,):
            # Round 37: Live-Godot charred-steel thermal oxidation layering for all 15 vehicle
            # wrecks (+ alias 144): heat-affected amber/violet temper rings on convex torn edges,
            # velvety carbon-soot blowout crevices, flaky orange-ochre rust bloom on rain-catching
            # horizontal decks, and subtle chalky burnt-paint/aluminum ash streaks down vertical flanks.
            geom = node('ShaderNodeNewGeometry', 'Wreck thermal edge & orientation')
            w_tn = node('ShaderNodeVectorTransform', 'Wreck normal to object')
            w_tn.vector_type = 'NORMAL'; w_tn.convert_from = 'WORLD'; w_tn.convert_to = 'OBJECT'
            connect(geom.outputs['Normal'], w_tn.inputs['Vector'])
            w_axes = node('ShaderNodeSeparateXYZ', 'Wreck object normal XYZ')
            connect(w_tn.outputs[0], w_axes.inputs[0])
            # 1. Heat-affected amber-to-violet steel temper rings along convex torn-armor edges.
            temper_mod = remap(noise(vector, 28., 2.), .28, .76, .35, 1.0)
            amber_ring = math('MULTIPLY',
                              remap(math('ABSOLUTE', math('SUBTRACT', geom.outputs['Pointiness'], .524)),
                                    .004, .022, .36 if name != 'scorch' else .14, 0.),
                              temper_mod)
            violet_ring = math('MULTIPLY',
                               remap(geom.outputs['Pointiness'], .532, .578, 0., .48 if name != 'scorch' else .22),
                               temper_mod)
            surface = mix(amber_ring, surface, _linear((156, 102, 46)))
            surface = mix(violet_ring, surface, _linear((76, 70, 98)))
            # 2. Flaky orange-ochre iron-oxide rust bloom concentrated on horizontal upper decks.
            up_mask = remap(w_axes.outputs['Z'], .28, .85, .18, 1.0)
            flake_n = noise(vector, 34., 4.)
            oxide_base = remap(noise(vector, 19., 3.), .42, .74, 0., .26 if name != 'scorch' else .08)
            oxide = math('MULTIPLY', oxide_base, remap(geom.outputs['Pointiness'], .47, .56, .28, .98))
            rust_bloom = math('MULTIPLY',
                              remap(flake_n, .50, .78, 0., .38 if name == 'rust' else .22 if name != 'scorch' else .08),
                              up_mask)
            rust_col = mix(remap(fine, .25, .78, 0., 1.), _linear((112, 60, 34)), _linear((146, 84, 44)))
            surface = mix(oxide, surface, _linear((150, 82, 42)))
            surface = mix(rust_bloom, surface, rust_col)
            # 3. Broad fire-char variation + deep velvety carbon soot in turret rings & blowout crevices.
            # Round 43: burnt-out hulks read charcoal first, rust second.
            surface = mix(remap(broad, .30, .78, .22, .58), surface, _linear((28, 29, 28)))
            ash_deck = math('MULTIPLY', up_mask, remap(noise(vector, 9., 3.), .40, .80, 0., .30))
            surface = mix(ash_deck, surface, _linear((116, 113, 106)))
            soot_low = remap(separate.outputs['Z'], .08, .62, .18, 0.)
            surface = mix(soot_low, surface, _linear((36, 37, 34)))
            w_ao = node('ShaderNodeAmbientOcclusion', 'Wreck blowout cavity soot')
            w_ao.samples = 4
            w_ao.inputs['Distance'].default_value = .42
            cavity_soot = math('MAXIMUM',
                               remap(w_ao.outputs['AO'], .22, .74, .62 if name == 'scorch' else .46, 0.),
                               remap(geom.outputs['Pointiness'], .445, .492, .42, 0.))
            surface = mix(cavity_soot, surface, _linear((16, 17, 16)))
            # 4. Subtle chalky burnt-paint / aluminum ash streaking down vertical hull flanks.
            side_mask = math('SUBTRACT', 1., math('ABSOLUTE', w_axes.outputs['Z']))
            # Round 44: fire-blackened flanks and charred rust (sides read soot first, not brown).
            char_side = math('MULTIPLY', side_mask, remap(noise(vector, 7., 3.), .25, .80, .28, .62))
            surface = mix(char_side, surface, _linear((30, 30, 28)))
            if name == 'rust':
                surface = mix(.38, surface, _linear((54, 42, 33)))
            ash_streak = remap(noise(scaled(vector, (38., 38., 1.25)), 3.5, 2.5),
                               .62, .84, 0., .24 if name != 'scorch' else .14)
            ash_streak = math('MULTIPLY', math('MULTIPLY', ash_streak, side_mask),
                              remap(separate.outputs['Z'], .14, .88, .35, 1.0))
            surface = mix(ash_streak, surface, _linear((148, 145, 136)))
            # Keep carbon soot, rust bloom & mineral ash velvety matte; subtle metallic gleam on tempered steel edges.
            rough = math('SUBTRACT', rough, math('MULTIPLY', violet_ring, .16))
            rough = math('MAXIMUM', rough, math('MULTIPLY', cavity_soot, .97))
            rough = math('MAXIMUM', rough, math('MULTIPLY', ash_streak, .95))
            matte_cover = remap(math('ADD', math('ADD', cavity_soot, rust_bloom), ash_streak), 0., 1., 1., 0.)
            metal_w = math('MULTIPLY', math('ADD', metallic, math('MULTIPLY', violet_ring, .28)), matte_cover)
            connect(metal_w, bsdf.inputs['Metallic'])
            height = math('ADD', math('MULTIPLY', noise(vector, 90., 4.), .65), math('MULTIPLY', flake_n, .35))
        else:
            oxide = remap(noise(vector, 19., 3.), .42, .74, 0., .66 if name != 'scorch' else .14)
            if polish:
                geom=node('ShaderNodeNewGeometry','Heat-damaged edge oxidation')
                oxide=math('MULTIPLY',oxide,remap(geom.outputs['Pointiness'],.47,.56,.22,.98))
                bluing=remap(geom.outputs['Pointiness'],.520,.575,0.,.44)
                surface=mix(bluing,surface,_linear((88,94,104)))
            surface = mix(oxide, surface, _linear((150, 86, 46)))
            surface = mix(remap(broad, .54, .82, 0., .32), surface, _linear((36, 38, 36)))
            if polish:
                soot=remap(separate.outputs['Z'],.08,.62,.18,0.)
                surface=mix(soot,surface,_linear((40,41,38)))
            height = noise(vector, 90., 4.)
    elif finish == 'leather':
        height = noise(scaled(vector, (1., 1., 3.)), 92., 3.)
        if shape in (161, 162):
            # Round 42: Subtle oil-tanned edge buffing on ATGM crew boots, belts & holsters.
            l_geom = node('ShaderNodeNewGeometry', 'Crew leather edge wear')
            l_edge = remap(l_geom.outputs['Pointiness'], .512, .560, 0., .32)
            surface = mix(l_edge, surface, _linear((132, 98, 66)))
            rough = remap(math('SUBTRACT', rough, math('MULTIPLY', l_edge, .28)), .42, .58, .42, .58)

    # Pointiness is curvature-sensitive on the beveled high mesh. It cannot
    # invent random isolated metallic pixels across flat rubber or fabric.
    if finish in ('paint', 'metal', 'track'):
        geom = node('ShaderNodeNewGeometry', 'Convex mechanical contact edges')
        edge = remap(geom.outputs['Pointiness'], .512, .562)
        broken = remap(noise(vector, 39., 2.), .48, .74)
        wear = math('MULTIPLY', edge, broken)
        wear = math('MULTIPLY', wear, .46 if finish == 'paint' else .70)
        if shape==159:
            wear=math('MULTIPLY',wear,math('ADD',.14,math('MULTIPLY',contact,.38)))
        elif polish:
            wear=math('MULTIPLY',wear,.30 if finish=='paint' else .58)
        surface = mix(wear, surface, _linear((144, 148, 134)))
        rough = math('SUBTRACT', rough, math('MULTIPLY', wear, .28))
        metal = math('ADD', metallic, math('MULTIPLY', wear, .78 if finish == 'paint' else .12))
        connect(metal, bsdf.inputs['Metallic'])

    # Subtle baked Cycles cavity darkening grounds seams, bolts, reveals & folds.
    if finish in ('paint', 'metal', 'burnt', 'plaster', 'stone', 'fabric', 'wood'):
        ao_node = node('ShaderNodeAmbientOcclusion', 'Micro-crevice grounding')
        ao_node.samples = 4
        ao_node.inputs['Distance'].default_value = .18 if shape in (161, 162) else .50 if shape >= 145 and shape <= 158 else .32
        crevice = remap(ao_node.outputs['AO'], .35, .96, .76 if finish in ('paint', 'burnt', 'plaster') else .82, 1.0)
        surface = mix(1., surface, crevice, 'MULTIPLY')

    # Sparse rain streaks run vertically. Dust is limited to the lower body,
    # with a soft irregular boundary, never a blanket over flags or optics.
    if finish in ('paint', 'metal', 'track', 'rubber', 'burnt', 'plaster', 'stone', 'brick') or (polish and finish=='leather' and not name.startswith('crew_head_')):
        streak = noise(scaled(vector, (32., 32., 1.1)), 3., 2.)
        streak = remap(streak, .69, .86, 0., .055)
        normal=node('ShaderNodeNewGeometry','Side-facing rain stain mask')
        transform=node('ShaderNodeVectorTransform','World normal to object')
        transform.vector_type='NORMAL';transform.convert_from='WORLD';transform.convert_to='OBJECT'
        connect(normal.outputs['Normal'],transform.inputs['Vector'])
        axes=node('ShaderNodeSeparateXYZ','Side-facing normal')
        connect(transform.outputs[0],axes.inputs[0])
        streak=math('MULTIPLY',streak,math('SUBTRACT',1.,math('ABSOLUTE',axes.outputs['Z'])))
        surface = mix(streak, surface, _linear((61, 57, 43)))
        lower = remap(separate.outputs['Z'], .02, .39, .22, 0.)
        dust = math('MULTIPLY', lower, remap(broad, .2, .8, .35, 1.))
        if shape==159:
            dust=math('MULTIPLY',contact,.16 if finish=='rubber' else .24)
            dust=math('MULTIPLY',dust,remap(broad,.15,.85,.65,1.))
        elif shape==158:
            low=remap(physical.outputs['Z'],0.,24.,.34,0.)
            dust=0. if name=='architecture_yard_dust' else math('MULTIPLY',collapse,low)
        elif polish:
            # Upper armour remains quiet. Dust collects at the running gear,
            # masonry footing and boot soles instead of fogging the whole skin.
            dust=math('MULTIPLY',remap(separate.outputs['Z'],.03,.29,.22,0.),remap(broad,.2,.8,.5,1.))
        surface = mix(dust, surface, _linear((144, 130, 96)))
        rough = math('ADD', rough, math('MULTIPLY', dust, .12))
        if finish in ('paint', 'metal', 'track'):
            # Dust is dielectric; preserve exposed metal only where clean.
            metal = math('MULTIPLY', metal, math('SUBTRACT', 1., dust))
            connect(metal, bsdf.inputs['Metallic'])

    if shape in (115, 117, 119, 121, 123, 125, 127, 129, 131, 133, 135, 137, 139, 141, 143, 159) and finish == 'paint':
        # Round 42: Live-Godot CARC / 4BO armor paint surface layering across all 16 intact vehicles:
        # subtle upward-facing sun-baked chalking vs deeper lower-flank saturation, plus welded-plate
        # micro-pitting and engine-deck/hatch AO oil-grime pooling without washing out camo boundaries.
        up_carc = remap(axes.outputs['Z'], .55, .96, 0., .12)
        surface = mix(up_carc, surface, _linear((156, 154, 134)))
        rough = math('ADD', rough, math('MULTIPLY', up_carc, .04))
        low_carc = remap(axes.outputs['Z'], -.20, .35, .10, 0.)
        surface = mix(low_carc, surface, _linear((36, 40, 32)))
        p_ao = node('ShaderNodeAmbientOcclusion', 'Armor CARC crevice grime')
        p_ao.samples = 4
        p_ao.inputs['Distance'].default_value = .26
        grime = math('MULTIPLY', remap(p_ao.outputs['AO'], .22, .74, .44, 0.),
                     remap(noise(vector, 28., 3.), .24, .78, .55, 1.))
        surface = mix(grime, surface, _linear((26, 28, 24)))
        rough = math('MAXIMUM', rough, math('MULTIPLY', grime, .86))
        metal = math('MULTIPLY', metal, math('SUBTRACT', 1., grime))
        connect(metal, bsdf.inputs['Metallic'])
        pit_n = noise(vector, 110., 3.)
        height = math('ADD', math('MULTIPLY', height, .65), math('MULTIPLY', pit_n, .35))

    if shape in (115, 117, 119, 121, 123, 125, 127, 129, 131, 133, 135, 139) and finish in ('metal', 'track'):
        # Round 38: Live-Godot tactical_daylight calibration for intact tracked armor gun-steel
        # & weathered tracks (115..135, 139 ONLY — wrecks, wheeled 137/141/143/159, Hind & Farm 157 untouched).
        if finish == 'metal':
            # Oil-parkerized gunmetal core, longitudinal brushed-steel micro-grain, restrained bright
            # machined convex edge wear (roughness down to 0.26) & dark carbonized AO joint/muzzle crevices.
            grain_m = noise(scaled(vector, (18., 2.2, 18.)), 12., 3.)
            surface = mix(.16, surface, mix(grain_m, (.84, .85, .86, 1.), (1.06, 1.07, 1.08, 1.)), 'MULTIPLY')
            parker = remap(broad, .22, .78, .12, .34)
            surface = mix(parker, surface, _linear((52, 57, 60)))
            edge_m = math('MULTIPLY', remap(geom.outputs['Pointiness'], .515, .560, 0., 1.),
                          remap(noise(vector, 42., 2.), .32, .74, .45, 1.))
            surface = mix(math('MULTIPLY', edge_m, .42), surface, _linear((156, 162, 166)))
            rough = math('MAXIMUM', .26, math('SUBTRACT', rough, math('MULTIPLY', edge_m, .16)))
            metal = math('MINIMUM', .94, math('ADD', metal, math('MULTIPLY', edge_m, .12)))
            m_ao = node('ShaderNodeAmbientOcclusion', 'Parkerized steel joint crevices')
            m_ao.samples = 4
            m_ao.inputs['Distance'].default_value = .24
            m_crev = remap(m_ao.outputs['AO'], .25, .78, .54, 0.)
            surface = mix(m_crev, surface, _linear((20, 22, 23)))
            rough = math('MAXIMUM', rough, math('MULTIPLY', m_crev, .78))
            metal = math('MULTIPLY', metal, math('SUBTRACT', 1., math('MULTIPLY', m_crev, .55)))
            connect(metal, bsdf.inputs['Metallic'])
            height = math('ADD', math('MULTIPLY', grain_m, .62), math('MULTIPLY', fine, .38))
        else:
            # Dark manganese-steel track bodies, bright ground-polished bare-steel grouser ridges
            # (Pointiness > 0.515), subtle iron-oxide rust on vertical link walls, and matte earthy
            # mud/loam packed strictly into concave link pockets (AO + Pointiness < 0.485, rough 0.94).
            surface = mix(.28, surface, _linear((48, 49, 46)))
            grouser = math('MULTIPLY', remap(geom.outputs['Pointiness'], .515, .565, 0., 1.),
                           remap(noise(vector, 36., 2.), .28, .72, .50, 1.))
            surface = mix(math('MULTIPLY', grouser, .62), surface, _linear((164, 168, 166)))
            rough = math('MAXIMUM', .28, math('SUBTRACT', rough, math('MULTIPLY', grouser, .44)))
            metal = math('MINIMUM', .92, math('ADD', metal, math('MULTIPLY', grouser, .38)))
            t_side = math('SUBTRACT', 1., math('ABSOLUTE', axes.outputs['Z']))
            t_rust = math('MULTIPLY', math('MULTIPLY', remap(noise(vector, 26., 3.), .46, .78, 0., .38), t_side),
                          math('SUBTRACT', 1., grouser))
            surface = mix(t_rust, surface, _linear((118, 66, 38)))
            rough = math('MAXIMUM', rough, math('MULTIPLY', t_rust, .88))
            t_ao = node('ShaderNodeAmbientOcclusion', 'Track link pocket mud')
            t_ao.samples = 4
            t_ao.inputs['Distance'].default_value = .22
            mud_cav = math('MAXIMUM', remap(t_ao.outputs['AO'], .24, .76, .74, 0.),
                           remap(geom.outputs['Pointiness'], .440, .485, .64, 0.))
            mud_mask = math('MULTIPLY', mud_cav, remap(noise(vector, 22., 3.), .22, .78, .55, 1.))
            mud_col = mix(remap(broad, .25, .75, 0., 1.), _linear((68, 56, 38)), _linear((94, 78, 54)))
            surface = mix(mud_mask, surface, mud_col)
            rough = math('MAXIMUM', rough, math('MULTIPLY', mud_mask, .94))
            metal = math('MULTIPLY', metal, math('SUBTRACT', 1., math('MAXIMUM', mud_mask, math('MULTIPLY', t_rust, .65))))
            connect(metal, bsdf.inputs['Metallic'])
            height = math('ADD', math('MULTIPLY', noise(vector, 68., 3.), .55), math('MULTIPLY', fine, .45))

    if shape in (115, 117, 119, 121, 123, 125, 127, 129, 131, 133, 135, 137, 139, 141, 143, 159) and finish == 'rubber' and name in ('tyre', 'rubber'):
        # Round 39: Live-Godot tactical_daylight vulcanized military tyre & roadwheel rubber
        # (16 intact vehicles ONLY — vents, wrecks, Hind, buildings, bridges & Farm 157 untouched):
        # carbon-black core, sidewall/tread micro-relief, warm matte field-dust packed into lower
        # tread grooves (Z + AO), and dark scrubbed-rubber contact-crown sheen (Roughness 0.78..0.92, Metallic 0.0).
        bsdf.inputs['Metallic'].default_value = 0.
        r_geom = node('ShaderNodeNewGeometry', 'Tyre rubber curvature')
        surface = mix(.22, surface, _linear((32, 34, 33)))
        is_sidewall = remap(math('ABSOLUTE', axes.outputs['X']), .55, .92, 0., 1.)
        tread_wave = node('ShaderNodeTexWave', 'Vulcanized tyre tread micro-bands')
        tread_wave.wave_type = 'BANDS'
        tread_wave.bands_direction = 'DIAGONAL'
        connect(scaled(vector, (1., 2.4, 2.4)), tread_wave.inputs['Vector'])
        tread_wave.inputs['Scale'].default_value = 34.
        tread_wave.inputs['Distortion'].default_value = .14
        rubber_grain = noise(vector, 115., 3.)
        tread_relief = math('MULTIPLY', tread_wave.outputs['Fac'], math('SUBTRACT', 1., is_sidewall))
        surface = mix(.14, surface, mix(tread_relief, (.82, .83, .82, 1.), (1.04, 1.04, 1.04, 1.)), 'MULTIPLY')
        r_ao = node('ShaderNodeAmbientOcclusion', 'Tyre tread groove dust')
        r_ao.samples = 4
        r_ao.inputs['Distance'].default_value = .24
        groove_cav = math('MAXIMUM', remap(r_ao.outputs['AO'], .25, .80, .68, 0.),
                          remap(r_geom.outputs['Pointiness'], .450, .492, .52, 0.))
        z_low = remap(separate.outputs['Z'], .02, .34, 1., .28)
        groove_dust = math('MULTIPLY', math('MULTIPLY', math('MULTIPLY', groove_cav, z_low),
                                            remap(noise(vector, 24., 3.), .20, .80, .55, 1.)), .65)
        surface = mix(groove_dust, surface, _linear((118, 102, 74)))
        crown = math('MULTIPLY', remap(r_geom.outputs['Pointiness'], .506, .548, 0., 1.),
                     math('SUBTRACT', 1., is_sidewall))
        surface = mix(math('MULTIPLY', crown, .35), surface, _linear((24, 26, 26)))
        rough_scrub = math('MAXIMUM', math('SUBTRACT', rough, math('MULTIPLY', crown, .12)),
                           math('MULTIPLY', groove_dust, .92))
        rough = remap(rough_scrub, .78, .92, .78, .92)
        height = math('ADD', math('MULTIPLY', rubber_grain, .55), math('MULTIPLY', tread_relief, .45))
        relief = .00048

    if shape==158 and name=='architecture_yard_dust':
        # Pulverized render fades into the original yard. A restrained dark
        # core and roughness anchor piles without a decal, actor or new owner.
        powder=math('MULTIPLY',collapse,remap(noise(vector,29.,3.),.15,.85,.19,.42))
        surface=mix(powder,surface,_linear((158,149,128)))
        core=math('MULTIPLY',remap(collapse,.70,1.,0.,.14),remap(broad,.3,.8,.3,1.))
        surface=mix(core,surface,_linear((64,61,51)))
        rough=math('MAXIMUM',rough,.94)

    if polish and name.startswith('architecture_slate'):
        # Soft sun-weathered European slate-grey sheen (dielectric, matte) matching 02-trees-buildings-study.
        weathered=remap(broad,.22,.82,.16,.34)
        surface=mix(weathered,surface,_linear((114,122,120)))

    if polish and name.startswith('bridge_'):
        if shape==47 and not name.startswith('bridge_flag_'):
            wave=node('ShaderNodeTexWave','Shallow rolled cladding ribs')
            wave.wave_type='BANDS';wave.bands_direction='X';connect(vector,wave.inputs['Vector'])
            wave.inputs['Scale'].default_value=82.;wave.inputs['Distortion'].default_value=.08
            height=wave.outputs['Fac'];relief=.0014
            surface=mix(.20,surface,mix(height,(.66,.66,.66,1),(1.,1.,1.,1)),'MULTIPLY')
            # Round 42: Weathered galvanized zinc-oxide patina & lower-plinth rust seam staining.
            zinc=remap(noise(vector,18.,3.),.24,.78,.10,.26)
            surface=mix(zinc,surface,_linear((112,124,122)))
            plinth_rust=math('MULTIPLY',remap(separate.outputs['Z'],.02,.28,.22,0.),remap(noise(vector,24.,3.),.42,.78,0.,1.))
            surface=mix(plinth_rust,surface,_linear((114,72,46)))
        elif name.startswith('bridge_concrete_'):
            across=separate.outputs['X'] if shape in (0,46) else separate.outputs['Y']
            traffic=0.
            oil_core=0.
            for line in (.26,.74):
                band=remap(math('ABSOLUTE',math('SUBTRACT',across,line)),.025,.14,1.,0.)
                traffic=math('MAXIMUM',traffic,band)
                core_b=remap(math('ABSOLUTE',math('SUBTRACT',across,line)),.008,.055,1.,0.)
                oil_core=math('MAXIMUM',oil_core,core_b)
            traffic=math('MULTIPLY',traffic,remap(broad,.18,.82,.12,.28))
            surface=mix(traffic,surface,_linear((72,74,68)))
            oil_core=math('MULTIPLY',oil_core,remap(noise(vector,22.,3.),.30,.78,.14,.32))
            surface=mix(oil_core,surface,_linear((46,48,44)))
            # Round 42: Fine mineral aggregate speckle & damp rainwater/alkali curb staining.
            agg=noise(vector,130.,3.)
            surface=mix(.14,surface,mix(agg,(.86,.86,.84,1.),(1.06,1.06,1.04,1.)),'MULTIPLY')
            curb_stain=math('MAXIMUM',remap(across,.0,.14,.22,0.),remap(across,.86,1.,0.,.22))
            curb_stain=math('MULTIPLY',curb_stain,remap(broad,.20,.80,.45,1.))
            surface=mix(curb_stain,surface,_linear((66,68,60)))
            joints=node('ShaderNodeTexWave','Transverse deck expansion joints')
            joints.wave_type='BANDS';joints.bands_direction='Y' if shape in (0,46) else 'X'
            connect(vector,joints.inputs['Vector'])
            joints.inputs['Scale'].default_value=14.;joints.inputs['Distortion'].default_value=.04
            seam=remap(joints.outputs['Fac'],.0,.06,.14,0.)
            surface=mix(seam,surface,_linear((58,60,55)))
        elif name in ('bridge_steel', 'bridge_steel_dark'):
            # Round 42: Bridge girder galvanized patina & restrained lower-flange rust seam staining.
            zinc_b=remap(noise(vector,20.,3.),.25,.78,.10,.24)
            surface=mix(zinc_b,surface,_linear((86,94,94)))
            g_rust=math('MULTIPLY',remap(separate.outputs['Z'],.02,.32,.24,0.),remap(noise(vector,26.,3.),.44,.78,0.,1.))
            surface=mix(g_rust,surface,_linear((112,68,42)))

    if shape==157 and name=='yard_grass':
        # Source-owned trampled approach from the gate to trough and animal.
        raw=node('ShaderNodeSeparateXYZ','Farmyard source-unit paths')
        connect(scaled(coords.outputs['Object'],(64.,64.,64.)),raw.inputs[0])
        path=0.
        for x0,y0,x1,y1,width in ((-365,-320,-392,-118,17.),(-392,-118,-403,35,15.),(-392,-118,-344,-75,22.)):
            dx,dy=x1-x0,y1-y0;length=dx*dx+dy*dy
            px=math('SUBTRACT',raw.outputs['X'],x0);py=math('SUBTRACT',raw.outputs['Y'],y0)
            t=remap(math('DIVIDE',math('ADD',math('MULTIPLY',px,dx),math('MULTIPLY',py,dy)),length),0.,1.)
            ex=math('SUBTRACT',px,math('MULTIPLY',t,dx));ey=math('SUBTRACT',py,math('MULTIPLY',t,dy))
            distance=math('SQRT',math('ADD',math('MULTIPLY',ex,ex),math('MULTIPLY',ey,ey)))
            path=math('MAXIMUM',path,remap(distance,width*.3,width*1.6,1.,0.))
        path=math('MULTIPLY',path,remap(noise(vector,31.,3.),.2,.8,.24,.50))
        surface=mix(path,surface,_linear((115,99,68)))

    if polish and name=='architecture_ruin_dust':
        grit=remap(noise(vector,19.,3.),.3,.75,0.,.18)
        surface=mix(grit,surface,_linear((169,155,127)))

    if shape in (163, 164) and finish == 'paint':
        # Round 41: Subtle operational turbine exhaust soot plume trailing aft from the
        # unobstructed 23-deg side engine outlets (x=±33..40, y=+18..-52, z=91.2).
        h_phys = node('ShaderNodeSeparateXYZ', 'Hind physical exhaust coordinates')
        connect(scaled(coords.outputs['Object'], (64., 64., 64.)), h_phys.inputs[0])
        dy_ex = remap(h_phys.outputs['Y'], -52., 18., 0., 1.)
        dy_cut = remap(h_phys.outputs['Y'], 17., 23., 1., 0.)
        y_plume = math('MULTIPLY', dy_ex, dy_cut)
        z_plume = remap(math('ABSOLUTE', math('SUBTRACT', h_phys.outputs['Z'], 91.2)), 4., 18., 1., 0.)
        x_plume = remap(math('ABSOLUTE', h_phys.outputs['X']), 18., 36., 0., 1.)
        soot_n = remap(noise(vector, 26., 3.), .22, .78, .45, 1.)
        soot = math('MULTIPLY', math('MULTIPLY', math('MULTIPLY', y_plume, z_plume), x_plume), math('MULTIPLY', soot_n, .46))
        surface = mix(soot, surface, _linear((32, 33, 30)))
        rough = math('ADD', rough, math('MULTIPLY', soot, .14))
        # Round 42: Secondary starboard-only AI-9V APU exhaust soot streak trailing aft from
        # the flush starboard APU port (x > 16, y = -98..-56, z = 94.0) + dorsal engine-deck
        # hydraulic/oil grime & high-traffic cockpit sill bare-aluminum scuff patina.
        apu_side = remap(h_phys.outputs['X'], 16.0, 22.0, 0., 1.)
        apu_y = math('MULTIPLY', remap(h_phys.outputs['Y'], -98., -56., 0., 1.), remap(h_phys.outputs['Y'], -57., -52., 1., 0.))
        apu_z = remap(math('ABSOLUTE', math('SUBTRACT', h_phys.outputs['Z'], 94.0)), 2., 10., 1., 0.)
        apu_soot = math('MULTIPLY', math('MULTIPLY', math('MULTIPLY', apu_side, apu_y), apu_z), math('MULTIPLY', soot_n, .38))
        surface = mix(apu_soot, surface, _linear((30, 31, 29)))
        rough = math('ADD', rough, math('MULTIPLY', apu_soot, .12))
        deck_y = math('MULTIPLY', remap(h_phys.outputs['Y'], -44., -36., 0., 1.), remap(h_phys.outputs['Y'], 28., 38., 1., 0.))
        deck_z = remap(h_phys.outputs['Z'], 96., 104., 0., 1.)
        deck_x = remap(math('ABSOLUTE', h_phys.outputs['X']), 22., 30., 1., 0.)
        deck_oil = math('MULTIPLY', math('MULTIPLY', math('MULTIPLY', deck_y, deck_z), deck_x),
                        remap(noise(vector, 20., 3.), .36, .78, 0., .22))
        surface = mix(deck_oil, surface, _linear((34, 36, 30)))
        rough = math('SUBTRACT', rough, math('MULTIPLY', deck_oil, .08))
        sill_y = math('MULTIPLY', remap(h_phys.outputs['Y'], 16., 28., 0., 1.), remap(h_phys.outputs['Y'], 150., 168., 1., 0.))
        sill_z = math('MULTIPLY', remap(h_phys.outputs['Z'], -8., 2., 0., 1.), remap(h_phys.outputs['Z'], 66., 76., 1., 0.))
        sill_scuff = math('MULTIPLY', math('MULTIPLY', sill_y, sill_z),
                          math('MULTIPLY', remap(geom.outputs['Pointiness'], .516, .558, 0., .38),
                               remap(noise(vector, 44., 2.), .36, .76, .35, 1.)))
        surface = mix(sill_scuff, surface, _linear((164, 168, 164)))
        rough = math('SUBTRACT', rough, math('MULTIPLY', sill_scuff, .22))
        metal = math('ADD', metal, math('MULTIPLY', sill_scuff, .55))
        connect(metal, bsdf.inputs['Metallic'])
        # Crisp Soviet Air Force yellow tactical bort number "07" on both flanks of
        # the mid-tail boom right aft of the stub wing (y ~ -148, z ~ 60), matching photo!
        side_x = remap(math('ABSOLUTE', h_phys.outputs['X']), 10.0, 14.0, 0., 1.)
        sgn_x = math('SUBTRACT', math('MULTIPLY', math('GREATER_THAN', h_phys.outputs['X'], 0.), 2.), 1.)
        u_bort = math('MULTIPLY', sgn_x, math('ADD', h_phys.outputs['Y'], 148.0))
        v_bort = math('SUBTRACT', h_phys.outputs['Z'], 60.0)
        def rect_mask(u0, u1, v0, v1):
            mu = math('MULTIPLY', remap(u_bort, u0 - .5, u0 + .5, 0., 1.), remap(u_bort, u1 - .5, u1 + .5, 1., 0.))
            mv = math('MULTIPLY', remap(v_bort, v0 - .5, v0 + .5, 0., 1.), remap(v_bort, v1 - .5, v1 + .5, 1., 0.))
            return math('MULTIPLY', mu, mv)
        # Digit "0": u in [-15.5, -3.5], v in [-7.5, +7.5] with clean stencil cutout.
        d0_out = rect_mask(-15.5, -3.5, -7.5, 7.5)
        d0_in = rect_mask(-12.2, -6.8, -4.2, 4.2)
        d0 = math('MULTIPLY', d0_out, math('SUBTRACT', 1., d0_in))
        # Digit "7": top bar + crisp diagonal stem u_center(v) = 10.6 + 0.54*v.
        d7_top = rect_mask(3.5, 15.5, 4.3, 7.5)
        u_diag = math('SUBTRACT', u_bort, math('ADD', 10.6, math('MULTIPLY', v_bort, 0.54)))
        d7_stem_u = remap(math('ABSOLUTE', u_diag), 1.65, 2.45, 1., 0.)
        d7_stem_v = math('MULTIPLY', remap(v_bort, -8.0, -7.0, 0., 1.), remap(v_bort, 5.0, 6.0, 1., 0.))
        d7 = math('MAXIMUM', d7_top, math('MULTIPLY', d7_stem_u, d7_stem_v))
        bort = math('MULTIPLY', side_x, math('MAXIMUM', d0, d7))
        surface = mix(bort, surface, _linear((224, 186, 46)))
        # Broad, authentic Soviet aircraft sheet-metal access panel seams (station + stringer).
        seam_y = node('ShaderNodeTexWave', 'Aircraft station panel seams')
        seam_y.wave_type = 'BANDS'; seam_y.bands_direction = 'Y'
        connect(coords.outputs['Object'], seam_y.inputs['Vector'])
        seam_y.inputs['Scale'].default_value = 1.15
        seam_y.inputs['Distortion'].default_value = .015
        seam_z = node('ShaderNodeTexWave', 'Aircraft longitudinal stringer seams')
        seam_z.wave_type = 'BANDS'; seam_z.bands_direction = 'Z'
        connect(coords.outputs['Object'], seam_z.inputs['Vector'])
        seam_z.inputs['Scale'].default_value = 1.40
        seam_z.inputs['Distortion'].default_value = .015
        seam_line = math('MAXIMUM', remap(seam_y.outputs['Fac'], .0, .022, .11, 0.),
                         remap(seam_z.outputs['Fac'], .0, .020, .08, 0.))
        surface = mix(seam_line, surface, _linear((36, 40, 32)))

    if shape in (163, 164) and name == 'hind_aluminum':
        # Round 42: Longitudinal brushed-aluminum anisotropic sheen & crisp anodized edge
        # highlights on UB-32 rocket pods, main rotor hub, and DUAS/pitot booms.
        al_grain = noise(scaled(vector, (2.2, 22., 22.)), 14., 3.)
        surface = mix(.18, surface, mix(al_grain, (.86, .88, .90, 1.), (1.06, 1.07, 1.08, 1.)), 'MULTIPLY')
        al_edge = math('MULTIPLY', remap(geom.outputs['Pointiness'], .514, .558, 0., 1.),
                       remap(noise(vector, 38., 2.), .30, .74, .45, 1.))
        surface = mix(math('MULTIPLY', al_edge, .34), surface, _linear((216, 222, 228)))
        rough = math('MAXIMUM', .22, math('SUBTRACT', rough, math('MULTIPLY', al_edge, .14)))
        metal = math('MINIMUM', .82, math('ADD', metal, math('MULTIPLY', al_edge, .16)))
        connect(metal, bsdf.inputs['Metallic'])
        height = math('ADD', math('MULTIPLY', al_grain, .65), math('MULTIPLY', fine, .35))

    connect(surface, bsdf.inputs['Base Color'])
    connect(rough, bsdf.inputs['Roughness'])
    if relief:
        bump = node('ShaderNodeBump', 'Material-specific microscopic relief')
        bump.inputs['Strength'].default_value = .115 if finish=='paint' else .26 if finish in ('fabric', 'brick', 'wood') else .22 if finish=='burnt' else .16
        bump.inputs['Distance'].default_value = relief
        connect(height, bump.inputs['Height'])
        connect(bump.outputs['Normal'], bsdf.inputs['Normal'])
    return mat
