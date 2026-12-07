"""Original vehicle drawing arithmetic, isolated from gameplay.

These helpers reproduce SIM's integer operations, including its register-
dependent fast matrix multiplication. The live trace path uses them
(pc_render_trace.Collector event 2, through pc_session/pc_bridge_host), with CX
observed at the SIM 0b4d:2979 hook (event 5). A mismatch with the observed
matrix marks that draw pass unsupported so the viewer falls back to original
pixels, so changes here gate live SIM draw passes.
"""
from __future__ import annotations
try:
    from tools.pc_render_state import signed16, transform
    from tools.inspect_shapes import primitive_vertices
except ModuleNotFoundError as error:
    if error.name != 'tools': raise
    from pc_render_state import signed16, transform
    from inspect_shapes import primitive_vertices

IDENTITY = [16384, 0, 0, 0, 16384, 0, 0, 0, 16384]


def orientation_mode(angles):
    return 3 if angles[0] else 2 if angles[1] else 1 if angles[2] else 0


def object_matrix(angles, sine, cosine):
    """SIM 0b4d:0aa2, with the original tables supplied by the caller."""
    mode = orientation_mode(angles)
    if not mode:
        return IDENTITY.copy()
    sx, sy, sz = [sine[a] for a in angles]
    cx, cy, cz = [cosine[a] for a in angles]
    if mode == 1:
        return [cz, sz, 0, signed16(-sz), cz, 0, 0, 0, 16384]
    mul = lambda a, b: signed16(a * b >> 14)
    cc, cs, sc, ss = mul(cy, cz), mul(cy, sz), mul(sy, cz), mul(sy, sz)
    return list(map(signed16, [cc - mul(sx, ss), cs + mul(sx, sc), mul(-cx, sy),
                              mul(-cx, sz), mul(cx, cz), sx,
                              sc + mul(sx, cs), ss - mul(sx, cc), mul(cx, cy)]))


def compose(object_basis, object_mode, camera_basis, camera_mode, incoming_cx):
    """SIM 0b4d:0c6e. CX is required evidence, never silently assumed zero.

The yaw-specialized branches contain MOV AX,CX where the general branch stores
MOV CX,AX. Therefore they replace the first product's low word with incoming CX.
This is an observed original arithmetic quirk, not a corrected matrix product.
"""
    if object_mode == 0:
        return camera_basis.copy(), camera_mode
    if camera_mode == 0:
        return object_basis.copy(), object_mode
    if (object_mode == 1 or camera_mode == 1) and type(incoming_cx) is not int:
        raise ValueError("incoming CX is required for yaw-specialized composition")
    result = []
    for col in range(3):
        for row in range(3):
            if object_mode == 1 and col == 2:
                result.append(camera_basis[6 + row])
            elif camera_mode == 1 and row == 2:
                result.append(object_basis[col * 3 + 2])
            else:
                products = [object_basis[col * 3 + k] * camera_basis[k * 3 + row] for k in range(3)]
                if object_mode == 1 or camera_mode == 1:
                    value = ((products[0] >> 16) << 16) + (incoming_cx & 65535) + products[1]
                else:
                    value = sum(products)
                result.append(signed16(value >> 14))
    return result, 1 if object_mode == camera_mode == 1 else 3


def packed_axis_table(coefficient):
    """SIM 0b4d:1e49's 17 entries, preserving staged arithmetic shifts."""
    eighth = coefficient >> 3
    sixteenth, thirty_second, sixty_fourth = eighth >> 1, eighth >> 2, eighth >> 3
    positive = [0, sixty_fourth, thirty_second, thirty_second + sixty_fourth,
                sixteenth, sixteenth + sixty_fourth, sixteenth + thirty_second,
                eighth - sixty_fourth, eighth]
    return [signed16(-v) for v in reversed(positive[1:])] + positive


from functools import lru_cache


@lru_cache(maxsize=64)
def _packed_tables(matrix_tuple):
    return tuple(tuple(packed_axis_table(c)) for c in matrix_tuple)


def rotated_vector(raw_vector, packed, shift, matrix, mode):
    """Dynamic packed lookup path differs from an ordinary float rotation."""
    if not packed:
        return transform(raw_vector, matrix, mode)
    r0, r1, r2 = raw_vector[0], raw_vector[1], raw_vector[2]
    if not (0 <= r0 <= 16 and 0 <= r1 <= 16 and 0 <= r2 <= 16):
        raise ValueError("packed dynamic coordinate exceeds verified lookup table")
    t0, t1, t2, t3, t4, t5, t6, t7, t8 = _packed_tables(tuple(matrix))
    return [
        signed16(t0[r0] + t3[r1] + t6[r2]) >> shift,
        signed16(t1[r0] + t4[r1] + t7[r2]) >> shift,
        signed16(t2[r0] + t5[r1] + t8[r2]) >> shift,
    ]


def primitive_camera_vertices(shape, primitive, context):
    """Use an observed original drawing context, including the actual matrix."""
    matrix = context['matrix']
    mode = context['matrix_mode']
    if context['static_path']:
        dx, dy, dz = context['world_delta']
        if mode == 0:
            return [[(((v[0] + dx + 32768) & 65535) - 32768),
                     (((v[1] + dy + 32768) & 65535) - 32768),
                     (((v[2] + dz + 32768) & 65535) - 32768)]
                    for v in primitive_vertices(shape, primitive)]
        m0, m1, m2, m3, m4, m5, m6, m7, m8 = matrix
        result = []
        for v in primitive_vertices(shape, primitive):
            x = ((v[0] + dx + 32768) & 65535) - 32768
            y = ((v[1] + dy + 32768) & 65535) - 32768
            z = ((v[2] + dz + 32768) & 65535) - 32768
            result.append([
                ((((x * m0 + y * m3 + z * m6) >> 14) + 32768) & 65535) - 32768,
                ((((x * m1 + y * m4 + z * m7) >> 14) + 32768) & 65535) - 32768,
                ((((x * m2 + y * m5 + z * m8) >> 14) + 32768) & 65535) - 32768,
            ])
        return result
    ox, oy, oz = context['view_origin']
    shift = context['packed_shift']
    vectors = shape['vectors_i16le']
    m0, m1, m2, m3, m4, m5, m6, m7, m8 = matrix
    tables = None
    result = []
    for encoded in primitive['encoded_indices']:
        raw_v = vectors[encoded & 127]
        if encoded & 128:
            r0, r1, r2 = raw_v[0], raw_v[1], raw_v[2]
            if not (0 <= r0 <= 16 and 0 <= r1 <= 16 and 0 <= r2 <= 16):
                raise ValueError("packed dynamic coordinate exceeds verified lookup table")
            if tables is None:
                tables = _packed_tables(tuple(matrix))
            t0, t1, t2, t3, t4, t5, t6, t7, t8 = tables
            rx = ((((t0[r0] + t3[r1] + t6[r2] + 32768) & 65535) - 32768) >> shift)
            ry = ((((t1[r0] + t4[r1] + t7[r2] + 32768) & 65535) - 32768) >> shift)
            rz = ((((t2[r0] + t5[r1] + t8[r2] + 32768) & 65535) - 32768) >> shift)
        elif mode == 0:
            rx, ry, rz = raw_v[0], raw_v[1], raw_v[2]
        else:
            x, y, z = raw_v[0], raw_v[1], raw_v[2]
            rx = ((((x * m0 + y * m3 + z * m6) >> 14) + 32768) & 65535) - 32768
            ry = ((((x * m1 + y * m4 + z * m7) >> 14) + 32768) & 65535) - 32768
            rz = ((((x * m2 + y * m5 + z * m8) >> 14) + 32768) & 65535) - 32768
        result.append([
            ((rx + ox + 32768) & 65535) - 32768,
            ((ry + oy + 32768) & 65535) - 32768,
            ((rz + oz + 32768) & 65535) - 32768,
        ])
    return result
