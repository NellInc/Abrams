#!/usr/bin/env python3
"""Author the bounded Tactical foliage meshes in Blender, then export via Godot.

Blender --background --factory-startup --python tools/build_tactical_world_blender.py
The generated export_meshes.gd is run by the project's Godot binary afterwards:
godot --headless --path <repo>/godot --script <output>/export_meshes.gd -- <output> <destination>
No original game inputs, placement, ownership logic or materials change here.

Revision 2 (2026-12-08). Each mesh holds three silhouette variants; the shader
keeps the one an instance selects and collapses the others to a point, so the
two instanced batches stay two batches.
  shrub: three rounded, closed leaf-mass bushes (metaball union, leaf-clump
         displacement, decimated) with baked hemisphere occlusion, plus a few
         short rooted stems under the overhang.
  grass: a fine 20-blade tuft, a tuft with seed-headed culms, and a tuft with
         small wildflower heads (colour chosen per instance by the shader).
Vertex stream contract (Godot Y up, raw source units):
  UV2 = (kind + axis/16, tone): kind 0 leaf, 0.5 stem, 1 contact footprint.
  UV  = footprint: (x, z)/25 as before.
        others:    (2 + occlusion, 2 + id + 0.9*t), id = variant(1..3, 0 shared)
                   + 4 for flower/seed heads + 8 for near-only parts (daughter
                   tufts, stems) that the shader flattens away with distance;
                   t = 0 root .. 1 tip.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import math
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools.source_guard import guard_output_files, inside_source
REVISION = 2
LIMITS = {'shrub': (16.0, 12.5), 'grass': (6.5, 11.0)}  # footprint half-size, height


def lcg(seed):
    state = [seed * 2654435761 % 4294967296 or 1]

    def rnd(lo=0.0, hi=1.0):
        state[0] = (1664525 * state[0] + 1013904223) % 4294967296
        return lo + (hi - lo) * state[0] / 4294967296
    return rnd


def _guard_world(output):
    if inside_source(output, ROOT):
        raise ValueError('Cannot write original game inputs')
    names = ('shrub.json', 'grass.json', 'manifest.json', 'export_meshes.gd', 'tactical-world.blend')
    guard_output_files((output / name for name in names), ROOT)
    # Blender can rotate numbered backups and use a temporary .blend@ sibling.
    guard_output_files(output.glob('tactical-world.blend*'), ROOT)


def build(output):
    output = Path(output).resolve()
    _guard_world(output)
    import bpy
    import bmesh
    from mathutils import Vector
    from mathutils.bvhtree import BVHTree
    output.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    author_sha = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
    up = Vector((0, 0, 1))

    def hull(lobes, width, height, seed):
        """Closed rounded leaf mass: metaball union, displaced, decimated."""
        meta = bpy.data.metaballs.new('Bush %d' % seed)
        meta.resolution = 0.32
        meta.threshold = 0.6
        for x, y, z, r in lobes:
            element = meta.elements.new()
            element.co = (x, y, z)
            element.radius = r
        obj = bpy.data.objects.new('Bush %d' % seed, meta)
        bpy.context.collection.objects.link(obj)
        bpy.ops.object.select_all(action='DESELECT')
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.convert(target='MESH')
        obj = bpy.context.view_layer.objects.active
        texture = bpy.data.textures.new('Leaf clumps %d' % seed, 'CLOUDS')
        texture.noise_scale = 2.0
        texture.noise_depth = 1
        displace = obj.modifiers.new('Leaf clumps', 'DISPLACE')
        displace.texture = texture
        displace.texture_coords = 'LOCAL'
        displace.strength = 1.7
        displace.mid_level = 0.5
        bpy.ops.object.modifier_apply(modifier=displace.name)
        mesh = obj.data
        mesh.calc_loop_triangles()
        decimate = obj.modifiers.new('Budget', 'DECIMATE')
        decimate.ratio = min(1.0, 330.0 / max(1, len(mesh.loop_triangles)))
        bpy.ops.object.modifier_apply(modifier=decimate.name)
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
        lo = Vector((min(v.co[k] for v in bm.verts) for k in range(3)))
        hi = Vector((max(v.co[k] for v in bm.verts) for k in range(3)))
        # Sink the base so the mass sits on the ground, then fit the box.
        sink = .16 * (hi.z - lo.z)
        span = max(hi.x - lo.x, hi.y - lo.y)
        centre = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z + sink))
        for v in bm.verts:
            p = v.co - centre
            v.co = Vector((p.x * width / span, p.y * width / span, max(0., p.z) * height / (hi.z - lo.z - sink)))
        bottom = [f for f in bm.faces if all(v.co.z < .05 for v in f.verts)]
        bmesh.ops.delete(bm, geom=bottom, context='FACES')
        bm.normal_update()
        tris = [[v.co.copy() for v in f.verts] for f in bm.faces]
        normals = {}
        for f in bm.faces:
            for v in f.verts:
                normals[v.co.to_tuple(5)] = v.normal.copy()
        bm.free()
        bpy.data.objects.remove(obj)
        return tris, normals

    def occlusion(tris, normals):
        points = []
        index = {}
        polys = []
        for tri in tris:
            poly = []
            for p in tri:
                key = p.to_tuple(5)
                if key not in index:
                    index[key] = len(points)
                    points.append(p)
                poly.append(index[key])
            polys.append(poly)
        tree = BVHTree.FromPolygons(points, polys)
        directions = []
        for i in range(40):
            z = 1 - (i + .5) / 40 * 2
            r = math.sqrt(1 - z * z)
            a = i * 2.39996
            directions.append(Vector((math.cos(a) * r, math.sin(a) * r, z)))
        ao = {}
        for key, n in normals.items():
            p = Vector(key)
            blocked = 0.
            count = 0
            for d in directions:
                if d.dot(n) <= .05:
                    continue
                count += 1
                if tree.ray_cast(p + n * .12, d, 14.)[0] is not None:
                    blocked += 1
                elif d.z < 0 and p.z / -d.z < 14.:
                    blocked += .55  # the ground under the overhang
            ao[key] = 1 - blocked / max(1, count)
        return ao

    def author(name):
        stream = []
        radius, height = LIMITS[name]

        def emit(tri, kind, tone, uv, normal_of, face_normal=None):
            n0 = face_normal or (tri[1] - tri[0]).cross(tri[2] - tri[0]).normalized()
            g = Vector((n0.x, n0.z, n0.y))
            axis = max(range(3), key=lambda k: abs(g[k]))
            # Blender Z-up converts to Godot Y-up; Godot front winding is clockwise.
            for k, p in enumerate(tri):
                n = normal_of(k, p)
                u, v = uv(k, p)
                stream.append([*[round(c, 6) for c in (p.x, p.z, p.y, n.x, n.z, n.y)],
                               round(u, 6), round(v, 6), round(kind + axis / 16, 6), round(tone, 6)])

        def footprint():
            r = radius
            for tri in (((-r, -r), (r, -r), (r, r)), ((-r, -r), (r, r), (-r, r))):
                pts = [Vector((x, y, .08)) for x, y in tri]
                emit(pts, 1., 1., lambda k, p: (p.x / 25, p.y / 25), lambda k, p: Vector((0, 0, 1)), Vector((0, 0, 1)))

        def code(ident, t):
            return 2 + ident + .9 * max(0., min(1., t))

        def strip(rows, ident, tone, occ_of, normal_of, kind=0.):
            """rows: [(left, right, t)], last row may be a single tip point."""
            for a, b in zip(rows, rows[1:]):
                quads = [(a[0], a[1], b[1], b[0])] if len(b) == 3 else [(a[0], a[1], b[0])]
                ta, tb = a[-1], b[-1]
                for q in quads:
                    pts = list(q)
                    ts = [ta, ta, tb, tb] if len(pts) == 4 else [ta, ta, tb]
                    tris = [(0, 1, 2), (0, 2, 3)] if len(pts) == 4 else [(0, 1, 2)]
                    for i, j, k in tris:
                        tri = [pts[i], pts[j], pts[k]]
                        tt = [ts[i], ts[j], ts[k]]
                        emit(tri, kind, tone, lambda m, p, tt=tt: (2 + occ_of(tt[m]), code(ident, tt[m])),
                             lambda m, p, tt=tt: normal_of(tt[m]))

        def blade(rnd, base, angle, h, lean, width, ident, tone):
            out = Vector((math.cos(angle), math.sin(angle), 0))
            twist = angle + rnd(-.5, .5)
            side = Vector((-math.sin(twist), math.cos(twist), 0))
            rows = []
            for t in (0., .5):
                c = base + out * (lean * h * t * t) + up * (h * t * (1 - .18 * lean * t))
                w = width * (1 - .55 * t)
                rows.append((c - side * w, c + side * w, t))
            tip = base + out * (lean * h) + up * (h * (1 - .18 * lean))
            rows.append((tip, 1.))
            fit(rows)
            # Up-biased normals light a tuft like the meadow it grows from.
            n = (out * .55 + up).normalized()
            strip(rows, ident, tone, lambda t: .38 + .62 * t ** .8, lambda t: n)

        def fit(rows):
            for row in rows:
                for p in row[:-1]:
                    p.x = max(-radius + .01, min(radius - .01, p.x))
                    p.y = max(-radius + .01, min(radius - .01, p.y))
                    p.z = max(0., min(height - .01, p.z))

        def stalk(rnd, base, top, ident, width=.09):
            # Two crossed planes so a stalk never vanishes edge-on.
            for a in (0., math.pi / 2):
                side = Vector((math.cos(a), math.sin(a), 0)) * width
                rows = [(base - side, base + side, 0.), (top - side * .6, top + side * .6, .86)]
                fit(rows)
                strip(rows, ident, .9, lambda t: .45 + .5 * t, lambda t: (up * .8 + side.normalized() * .2).normalized())

        def tuft(rnd, count, hmin, hmax, ident, spread=1.5, at=(0., 0.)):
            if at != (0., 0.):
                ident += 8  # daughter tufts only resolve near the eye
            for i in range(count):
                a = i * 2.39996 + rnd(-.3, .3)
                r = spread * math.sqrt((i + .5) / count)
                base = Vector((at[0] + math.cos(a) * r, at[1] + math.sin(a) * r, 0))
                inner = 1 - r / spread
                h = rnd(hmin, hmax) * (.78 + .32 * inner)
                blade(rnd, base, a + rnd(-.35, .35), h, rnd(.18, .55) + .25 * (1 - inner),
                      rnd(.34, .48), ident, rnd(.84, 1.02))

        if name == 'grass':
            footprint()
            rnd = lcg(11)
            # A main tuft with two low daughter tufts: a clump, not a houseplant.
            tuft(rnd, 20, 4.2, 8.4, 1, 1.6)
            tuft(rnd, 9, 2.8, 5.2, 1, 1.0, (2.9, 1.2))
            tuft(rnd, 7, 2.4, 4.6, 1, .9, (-1.6, -2.7))
            rnd = lcg(23)
            tuft(rnd, 14, 3.6, 7.0, 2, 1.5)
            tuft(rnd, 7, 2.6, 4.8, 2, .9, (-2.6, 1.6))
            for i in range(4):
                a = i * 1.7 + .4
                base = Vector((math.cos(a) * .7, math.sin(a) * .7, 0))
                top = base + Vector((math.cos(a) * 1.6, math.sin(a) * 1.6, rnd(8.2, 10.0)))
                stalk(rnd, base, top, 2)
                # Spindle panicle: two crossed diamonds around the culm tip.
                axis = (top - base).normalized()
                for b in (0., math.pi / 2):
                    side = Vector((math.cos(a + b), math.sin(a + b), 0)) * .42
                    rows = [(top - axis * .2, top - axis * .2, 0.), (top + axis * .9 - side, top + axis * .9 + side, .5),
                            (top + axis * 2.1, 1.)]
                    rows[0] = (rows[0][0] - side * .05, rows[0][1] + side * .05, 0.)
                    fit(rows)
                    strip(rows, 6, .95, lambda t: .85 + .15 * t, lambda t: (up * .6 + side.normalized() * .4).normalized())
            rnd = lcg(37)
            tuft(rnd, 14, 3.4, 6.4, 3, 1.5)
            tuft(rnd, 6, 2.4, 4.4, 3, .9, (2.4, -2.0))
            for i in range(3):
                a = i * 2.1 + .9
                base = Vector((math.cos(a) * .6, math.sin(a) * .6, 0))
                top = base + Vector((math.cos(a) * 1.9, math.sin(a) * 1.9, rnd(6.2, 8.6)))
                stalk(rnd, base, top, 3)
                # Flower head: a six-petal fan tilted outward so a low eye sees it.
                face = (Vector((math.cos(a), math.sin(a), 0)) * .75 + up).normalized()
                u = face.cross(up).normalized()
                v = face.cross(u)
                r = rnd(.85, 1.05)
                ring = [top + (u * math.cos(k * math.tau / 6) + v * math.sin(k * math.tau / 6)) * r for k in range(6)]
                for k in range(6):
                    tri = [top + face * .06, ring[k], ring[(k + 1) % 6]]
                    for p in tri:
                        p.z = min(p.z, height - .01)
                    emit(tri, 0., 1.0, lambda m, p: (2.95, code(7, 0. if m == 0 else 1.)), lambda m, p: face)
        else:
            footprint()
            def cluster(seed, ring, elongate, crown):
                # A cauliflower of leaf clumps: a core, a ring of outer clumps
                # leaning outward and a few crown clumps, so the silhouette is a
                # run of rounded bumps rather than one smooth blob.
                r = lcg(seed)
                lobes = [(0, 0, 4.0, 6.2)]
                for k in range(ring):
                    a = k * math.tau / ring + r(-.25, .25)
                    d = r(3.8, 5.4)
                    lobes.append((math.cos(a) * d * elongate, math.sin(a) * d, r(2.6, 4.0), r(3.7, 4.7)))
                for k in range(crown):
                    a = k * math.tau / crown + r(0, 1)
                    d = r(1.2, 3.0)
                    lobes.append((math.cos(a) * d * elongate, math.sin(a) * d, r(6.0, 7.6), r(3.4, 4.2)))
                return lobes
            variants = [(cluster(41, 7, 1.0, 3), 27., 11.6), (cluster(43, 8, 1.35, 4), 29., 10.4),
                        (cluster(47, 6, .9, 3), 22., 12.2)]
            rnd = lcg(5)
            for ident, (lobes, width, top) in enumerate(variants, start=1):
                tris, normals = hull(lobes, width, top, ident)
                ao = occlusion(tris, normals)
                # Rooted stems first: depth-tested, but they read under the overhang.
                for k in range(4):
                    a = k * 1.57 + ident * .6
                    base = Vector((math.cos(a) * 1.2, math.sin(a) * 1.2, 0))
                    tip = base + Vector((math.cos(a) * 4.5, math.sin(a) * 4.5, 4.6))
                    w = .55
                    ring0 = [base + Vector((math.cos(j * math.tau / 5), math.sin(j * math.tau / 5), 0)) * w for j in range(5)]
                    ring1 = [tip + Vector((math.cos(j * math.tau / 5), math.sin(j * math.tau / 5), 0)) * w * .4 for j in range(5)]
                    for j in range(5):
                        jj = (j + 1) % 5
                        for tri in ((ring0[j], ring0[jj], ring1[jj]), (ring0[j], ring1[jj], ring1[j])):
                            out = ((tri[0] + tri[1] + tri[2]) / 3 - (base + tip) / 2)
                            out.z = 0
                            n = out.normalized() if out.length > 1e-6 else up
                            emit(list(tri), .5, .95, lambda m, p: (2.3, code(ident + 8, p.z / 4.6)), lambda m, p, n=n: n)
                pivot = Vector((0, 0, top * .3))
                for tri in tris:
                    def normal_of(m, p):
                        n = normals[p.to_tuple(5)]
                        radial = (p - pivot).normalized()
                        return (n * .76 + radial * .24).normalized()
                    tone = .9 + .12 * rnd()
                    emit(tri, 0., tone, lambda m, p: (2 + ao[p.to_tuple(5)], code(ident, p.z / top)), normal_of)
        vertices = len(stream)
        assert vertices % 3 == 0
        for v in stream:
            assert abs(v[0]) <= radius + 1e-4 and abs(v[2]) <= radius + 1e-4 and -1e-4 <= v[1] <= height, (name, v[:3])
        data = {'revision': REVISION, 'author_sha256': author_sha, 'vertices': stream}
        _guard_world(output)
        (output / (name + '.json')).write_text(json.dumps(data, separators=(',', ':')) + '\n')
        mesh = bpy.data.meshes.new('Tactical ' + name + ' authored mesh')
        mesh.from_pydata([Vector((v[0], v[2], v[1])) for v in stream], [], [tuple(range(i, i + 3)) for i in range(0, vertices, 3)])
        obj = bpy.data.objects.new('Tactical ' + name, mesh)
        bpy.context.collection.objects.link(obj)
        obj['runtime_contract'] = 'Source-unit geometry only; original planting and ownership gates unchanged'
        obj['author_sha256'] = author_sha
        return obj, data
    meshes = {}
    shrub, meshes['shrub'] = author('shrub')
    grass, meshes['grass'] = author('grass')
    grass.location.x = 36
    bpy.context.scene.world.color = (.19, .19, .19)
    _guard_world(output)
    bpy.ops.wm.save_as_mainfile(filepath=str(output / 'tactical-world.blend'))
    manifest = {'schema': 2, 'author_sha256': author_sha, 'blender_version': bpy.app.version_string,
                'coordinate_system': 'raw source units, Blender Z up to Godot Y up',
                'runtime': ['godot/assets/tactical_world_v1/shrub.tres', 'godot/assets/tactical_world_v1/grass.tres'],
                'meshes': {name: {'triangles': len(data['vertices']) // 3,
                                  'bounds_min': [min(v[k] for v in data['vertices']) for k in range(3)],
                                  'bounds_max': [max(v[k] for v in data['vertices']) for k in range(3)]}
                           for name, data in meshes.items()}}
    (output / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    (output / 'export_meshes.gd').write_text(EXPORT_GD)
    print('TACTICAL_WORLD_AUTHORED ' + json.dumps(manifest))


EXPORT_GD = '''extends SceneTree
func _initialize() -> void:
    var args:=OS.get_cmdline_user_args()
    if args.size()!=2 or args[1].strip_edges().is_empty():
        printerr("Expected a mesh source and destination")
        quit(2);return
    var source:String=args[0]
    var destination:=ProjectSettings.globalize_path(args[1]).simplify_path()
    var repo:=ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
    if destination.is_relative_path():destination=repo.path_join(destination).simplify_path()
    var guard:=repo.path_join("tools/source_guard.py")
    var python:=OS.get_environment("ABRAMS_PYTHON")
    if python.is_empty():python="python3"
    var names:=["shrub","grass"]
    var command:=PackedStringArray([guard,"--output-files"])
    for name:String in names:command.append(destination.path_join(name+".tres"))
    var diagnostics:=[]
    if not FileAccess.file_exists(guard) or OS.execute(python,command,diagnostics,true)!=0:
        printerr("Tactical export output check failed: ",diagnostics)
        quit(2);return
    if DirAccess.make_dir_recursive_absolute(destination)!=OK:
        printerr("Cannot create Tactical export destination")
        quit(1);return
    for name:String in names:
        var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(source.path_join(name+".json")))
        var st:=SurfaceTool.new()
        st.begin(Mesh.PRIMITIVE_TRIANGLES)
        for v:Array in data.vertices:
            st.set_normal(Vector3(v[3],v[4],v[5]))
            st.set_uv(Vector2(v[6],v[7]))
            st.set_uv2(Vector2(v[8],v[9]))
            st.add_vertex(Vector3(v[0],v[1],v[2]))
        var mesh:=st.commit()
        mesh.set_meta("tactical_world_revision",int(data.revision))
        mesh.set_meta("author_sha256",data.author_sha256)
        var result:=ResourceSaver.save(mesh,destination.path_join(name+".tres"))
        if result!=OK:quit(1);return
        print("TACTICAL_WORLD_EXPORTED "+name+" "+str(data.vertices.size())+" vertices")
    quit(0)
'''

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', default=str(ROOT / 'local-art/pc-tactical-world-v1'))
    args = parser.parse_args(sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else [])
    build(args.output)
