#!/usr/bin/env python3
"""Author the Tactical conifer atlas for source shape 103's crossed planes.

python3 tools/build_tactical_trees.py [--output DIR] [--preview DIR]

Four Central European conifers (two Norway spruce habits, a silver fir and a
younger open spruce) are grown procedurally in source units, then rendered
orthographically from 0 and 90 degrees by a deterministic 4x-supersampled
z-buffer point rasteriser. Each view is drawn straight into the pinned
illustration's legacy UV layout, so crown and trunk stay inside the original
triangle/stem silhouette. Light belongs to the shader: the atlas stores
albedo + coverage and a companion of view-space normal, volumetric ambient
occlusion and needle translucency. Every cell carries its own coverage-
preserving mip chain, so far trees keep the near opaque fraction and cells
never bleed into each other. No original game input is read or written.
"""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path
import sys

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools.source_guard import guard_output_files, inside_source  # noqa: E402

REVISION = 3
CELL = (512, 768)          # one view, legacy UV [0,1]^2 inside an 8 px gutter
GUTTER = 8
SS = 4                     # supersampling per axis
NEEDLE_SPLAT = True
TREES = 4
VIEWS = 2
ATLAS = (CELL[0] * TREES * VIEWS, CELL[1] * 2)
CUTOFF = 0.5               # shader alpha test for every level
APEX, CROWN_BASE, CROWN_HALF, STEM_HALF = 480.0, 128.0, 160.0, 32.0
SUN = np.array([-0.58, 0.34, 0.74]) / np.linalg.norm([-0.58, 0.34, 0.74])

SPECIES = [
    # name, seed, habit, colours (old needle, young needle, wood, bark)
    dict(name='norway-spruce-comb', seed=1031, whorl=13.5, per_whorl=(6, 8), reach=(0.92, 1.02),
         droop=0.42, hang=1.0, spray=0.50, asym=0.12, lean=2.2, needle=(0.80, 1.05), shoot=3.2, density=1.3, gaps=0.04,
         old=(50, 68, 46), young=(92, 116, 62), wood=(72, 64, 56), bark=(88, 76, 66)),
    dict(name='norway-spruce-brush', seed=2063, whorl=12.0, per_whorl=(6, 9), reach=(0.92, 1.02),
         droop=0.16, hang=0.40, spray=0.85, asym=0.0, lean=0.0, needle=(0.75, 1.0), shoot=2.9, density=1.2, gaps=0.03,
         old=(46, 66, 45), young=(86, 110, 58), wood=(70, 62, 54), bark=(84, 74, 66)),
    dict(name='silver-fir', seed=3089, whorl=15.0, per_whorl=(5, 7), reach=(0.92, 1.02),
         droop=0.02, hang=0.08, spray=1.0, asym=0.08, lean=4.0, needle=(0.95, 1.25), shoot=3.6, density=1.65, gaps=0.02,
         old=(40, 58, 48), young=(70, 96, 62), wood=(80, 78, 72), bark=(100, 98, 92)),
    dict(name='open-spruce', seed=4111, whorl=14.5, per_whorl=(5, 7), reach=(0.90, 1.02),
         droop=0.26, hang=0.70, spray=0.65, asym=0.15, lean=5.5, needle=(0.75, 1.0), shoot=3.0, density=1.65, gaps=0.04,
         old=(54, 72, 47), young=(96, 120, 62), wood=(74, 66, 56), bark=(92, 78, 66)),
]


def crown_half(z):
    return CROWN_HALF * np.clip((APEX - z) / (APEX - CROWN_BASE), 0.0, None)


def legacy_v(z):
    z = np.asarray(z, dtype=np.float64)
    return np.where(z >= CROWN_BASE, 0.805 - (z - CROWN_BASE) * 0.8 / (APEX - CROWN_BASE), 0.995 - z * 0.19 / CROWN_BASE)


def inside_silhouette(p, margin=1.5):
    """Both crossed views keep every point inside the source crown triangle or stem."""
    z = p[:, 2]
    w = crown_half(z) - margin
    crown = (z >= CROWN_BASE + 1.0) & (np.abs(p[:, 0]) <= w) & (np.abs(p[:, 1]) <= w)
    stem = (z >= 0.0) & (np.abs(p[:, 0]) <= STEM_HALF - margin) & (np.abs(p[:, 1]) <= STEM_HALF - margin)
    return crown | stem


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


class Cloud:
    """Point samples with albedo, world normal, translucency and needle flag."""
    def __init__(self):
        self.p, self.c, self.n, self.t = [], [], [], []

    def add(self, p, c, n, t):
        keep = inside_silhouette(p)
        self.p.append(p[keep]); self.c.append(np.broadcast_to(c, p.shape)[keep])
        self.n.append(unit(np.broadcast_to(n, p.shape)[keep])); self.t.append(np.broadcast_to(t, p.shape[:1])[keep])

    def arrays(self):
        return (np.concatenate(self.p).astype(np.float32), np.concatenate(self.c).astype(np.float32),
                np.concatenate(self.n).astype(np.float32), np.concatenate(self.t).astype(np.float32))


def grow(sp):
    """Procedural conifer as dense needle/wood point samples (source units, z up)."""
    rng = np.random.default_rng(sp['seed'])
    cloud = Cloud()
    old, young = np.array(sp['old']) / 255.0, np.array(sp['young']) / 255.0
    wood = np.array(sp['wood']) / 255.0
    up = np.array([0.0, 0.0, 1.0])
    apex = APEX - rng.uniform(5.0, 9.0)
    lowest = CROWN_BASE + rng.uniform(5.0, 11.0)
    # Whorls with irregular annual spacing; inter-whorl twigs fill the gaps.
    heights = []
    z = lowest
    while z < apex - 6.0:
        heights.append(z)
        z += 0.9 * sp['whorl'] * rng.uniform(0.75, 1.25) * (0.75 + 0.25 * (apex - z) / (apex - lowest))
    branches = []
    for zw in heights:
        n = int(rng.integers(sp['per_whorl'][0], sp['per_whorl'][1] + 1))
        base = rng.uniform(0, 2 * np.pi)
        for k in range(n):
            branches.append((zw + rng.normal(0, 0.8), base + 2 * np.pi * k / n + rng.normal(0, 0.25), 1.0))
        for _ in range(int(rng.integers(2, 6))):  # smaller inter-whorl branches
            branches.append((zw + rng.uniform(2, sp['whorl'] * 0.8), rng.uniform(0, 2 * np.pi), rng.uniform(0.35, 0.65)))
    for z0, theta, vigour in branches:
        if rng.random() < sp['gaps'] * (1.3 if vigour < 1 else 1.0):
            continue  # broken / shaded-out branch leaves a natural window
        h = (z0 - lowest) / max(apex - lowest, 1.0)
        dirh = np.array([np.cos(theta), np.sin(theta), 0.0])
        side = np.array([-np.sin(theta), np.cos(theta), 0.0])
        s0 = np.interp(h, [0, 0.55, 1], [-0.30 * sp['droop'] / 0.3, 0.05, 0.55]) + rng.normal(0, 0.05)
        sag = np.interp(h, [0, 1], [0.32, 0.06]) * (sp['droop'] / 0.3) ** 0.5
        upturn = np.interp(h, [0, 1], [0.30, 0.10])
        # Longest reach whose tips just meet the source triangle (the plane clips any overrun).
        def curve(t, L):
            return np.stack([t * L * dirh[0], t * L * dirh[1], z0 + L * (s0 * t - sag * t * t + upturn * t ** 4)], -1)
        lo, hi = 4.0, 200.0
        floor_z = CROWN_BASE + 1.5 + rng.uniform(0.0, 10.0)  # ragged, not ruled, crown base
        for _ in range(24):
            mid = (lo + hi) / 2
            tt = np.linspace(0, 1, 24)
            pts = curve(tt, mid)
            r = np.hypot(pts[:, 0], pts[:, 1])
            ok = np.all(r <= np.maximum(crown_half(pts[:, 2]) + 1.5, 0)) and np.all(pts[:, 2] >= floor_z)
            lo, hi = (mid, hi) if ok else (lo, mid)
        # One-sided crowns (neighbour shading / prevailing wind) per species.
        side_cut = 1.0 - sp['asym'] * max(np.cos(theta - sp['lean']), 0.0)
        L = lo * rng.uniform(*sp['reach']) * (0.70 + 0.30 * vigour) * side_cut
        if L < 4.0:
            continue
        # Primary axis samples; wood near the trunk, foliage on the outer part.
        tt = np.linspace(0.0, 1.0, max(int(L / 0.25), 8))
        axis = curve(tt, L)
        tang = unit(np.gradient(axis, axis=0))
        radius = np.interp(tt, [0, 1], [1.6 + 1.6 * vigour * (1 - h), 0.35])
        bare = np.interp(h, [0, 1], [0.26, 0.06])  # inner bare fraction (shaded-out needles)
        # Branch wood as small cylinders (6 points around each axis sample).
        ang = np.linspace(0, 2 * np.pi, 6, endpoint=False)
        nrm_a = unit(np.cross(tang, up[None, :]) + 1e-6)
        nrm_b = unit(np.cross(nrm_a, tang))
        ring = (np.cos(ang)[None, :, None] * nrm_a[:, None, :] + np.sin(ang)[None, :, None] * nrm_b[:, None, :])
        wp = axis[:, None, :] + ring * radius[:, None, None]
        cloud.add(wp.reshape(-1, 3), wood * rng.uniform(0.85, 1.1), ring.reshape(-1, 3), 0.0)
        # Secondary shoots: alternate sides, flattened sprays or hanging combs.
        step = sp['shoot'] * 0.8 * rng.uniform(0.85, 1.15)
        ts = np.arange(bare * 0.6, 1.0, step / L)
        if ts.size == 0:
            continue
        sgn = np.where(np.arange(ts.size) % 2 == 0, 1.0, -1.0)
        base_pts = curve(ts, L)
        btang = unit(np.interp(ts, tt, tang[:, 0])[:, None] * np.array([1, 0, 0]) + np.interp(ts, tt, tang[:, 1])[:, None] * np.array([0, 1, 0]) + np.interp(ts, tt, tang[:, 2])[:, None] * up)
        remain = (1.0 - ts) * L
        hang = sp['hang'] * np.clip((ts - 0.25) / 0.75, 0, 1) * (1.0 - 0.6 * h)
        sdir = unit(btang * 0.55 + side[None, :] * sgn[:, None] * (0.75 * sp['spray'] + 0.2) - up * hang[:, None] * 1.1 + up * 0.10 + rng.normal(0, 0.10, (ts.size, 3)))
        slen = np.clip(np.minimum(remain * 0.85 + 4.0, 10.0 + 16.0 * (1 - h)) * rng.uniform(0.65, 1.1, ts.size), 3.0, 26.0)
        for i in range(ts.size):
            n_s = max(int(slen[i] / 0.28), 4)
            st = np.linspace(0, 1, n_s)[:, None]
            bend = (up * (0.18 - 0.30 * hang[i]))[None, :] * (st ** 2) * slen[i]
            shoot = base_pts[i][None, :] + sdir[i][None, :] * st * slen[i] + bend
            # Tertiary twigs off the shoot carry most of the foliage mass.
            twig_ts = np.arange(0.12, 0.95, 1.15 / slen[i])
            axes = [(shoot, st[:, 0], sdir[i])]
            for k, tw in enumerate(twig_ts):
                o = base_pts[i] + sdir[i] * tw * slen[i] + (up * (0.18 - 0.30 * hang[i])) * tw * tw * slen[i]
                sd2 = unit(np.cross(sdir[i], up) * (1 if k % 2 else -1))
                d2 = unit(sdir[i] * 0.6 + sd2 * 0.8 * sp['spray'] - up * 0.35 * hang[i] + rng.normal(0, 0.12, 3))
                l2 = slen[i] * rng.uniform(0.18, 0.34) * (1.1 - tw)
                n2 = max(int(l2 / 0.28), 3)
                s2 = np.linspace(0, 1, n2)[:, None]
                axes.append((o[None, :] + d2[None, :] * s2 * l2, s2[:, 0], d2))
            for pts, tparam, d in axes:
                keep_pts = pts
                m = int(round(4 * sp['density']))
                cnt = keep_pts.shape[0] * m
                if cnt == 0:
                    continue
                idx = np.repeat(np.arange(keep_pts.shape[0]), m)
                phi = rng.uniform(0, 2 * np.pi, cnt)
                a = unit(np.cross(d, up) + 1e-6)
                b = unit(np.cross(a, d))
                # Spruce needles stand forward and up off the twig; fir needles flatten into ranks.
                flat = 0.45 if sp['name'] == 'silver-fir' else 0.0
                radial = np.cos(phi)[:, None] * a + np.sin(phi)[:, None] * b * (1 - flat)
                ndir = unit(radial + d * 0.55 + up * 0.20 + rng.normal(0, 0.12, (cnt, 3)))
                length = rng.uniform(*sp['needle'], cnt)
                k = 5
                sk = (np.arange(k) / (k - 1))[None, :, None]
                npts = keep_pts[idx][:, None, :] + ndir[:, None, :] * length[:, None, None] * sk
                # Age: fresh growth at the outer tips is lighter and yellower.
                age = np.clip(1.0 - (ts[i] * 0.55 + tparam[idx] * 0.45), 0, 1) ** 1.5
                tip = (1.0 - age)
                col = old[None, :] * (1 - tip[:, None] ** 3) + young[None, :] * tip[:, None] ** 3
                col = col * rng.uniform(0.86, 1.12, (cnt, 1)) * np.array([1.0, 1.0, 1.0])
                # Bough normal: radial crown out-vector bent up on top of the spray, down beneath it.
                p_mid = npts[:, k // 2, :]
                rad = unit(np.stack([p_mid[:, 0], p_mid[:, 1], np.zeros(cnt)], -1))
                above = np.clip((p_mid[:, 2] - base_pts[i][2]) / 3.0 + 0.35 - hang[i] * 0.4, -1, 1)
                bn = unit(rad * 0.62 + up[None, :] * (0.30 + 0.70 * above[:, None]) + ndir * 0.38)
                trans = 0.35 + 0.65 * tip
                cloud.add(npts.reshape(-1, 3), np.repeat(col, k, 0), np.repeat(bn, k, 0), np.repeat(trans, k))
    # Leader: the terminal shoot to the apex, with a little whorl of fresh buds.
    tt = np.linspace(lowest - 6, apex, 400)
    lead = np.stack([np.zeros_like(tt), np.zeros_like(tt), tt], -1)
    for phi in np.linspace(0, 2 * np.pi, 10, endpoint=False):
        d = np.array([np.cos(phi), np.sin(phi), 1.4]) / np.linalg.norm([np.cos(phi), np.sin(phi), 1.4])
        L = np.linspace(0, 1.1, 5)[:, None, None]
        pts = (lead[-120:][None] + d[None, None, :] * L).reshape(-1, 3)
        cloud.add(pts, young * 0.95, unit(np.array([np.cos(phi), np.sin(phi), 0.8])), 0.8)
    # Dead lower twigs on the clear stem (inside the stem silhouette only).
    for _ in range(int(rng.integers(5, 9))):
        z0 = rng.uniform(55, CROWN_BASE + 6)
        th = rng.uniform(0, 2 * np.pi)
        L = rng.uniform(8, 20)
        t = np.linspace(0, 1, int(L / 0.2))[:, None]
        d = np.array([np.cos(th), np.sin(th), rng.uniform(-0.5, 0.1)])
        pts = np.array([0, 0, z0]) + d * t * L + np.array([0, 0, -2.0]) * t ** 2
        cloud.add(pts, wood * 0.75, unit(np.array([np.cos(th), np.sin(th), 0.3])), 0.0)
    return cloud.arrays()


def ambient_occlusion(points, weights, rng):
    """Volumetric sky occlusion through the tree's own needle density."""
    cell = 6.0
    lo = np.array([-170.0, -170.0, -10.0])
    shape = (58, 58, 86)
    grid = np.zeros(shape, np.float32)
    ijk = np.clip(((points - lo) / cell).astype(int), 0, np.array(shape) - 1)
    np.add.at(grid, (ijk[:, 0], ijk[:, 1], ijk[:, 2]), weights)
    # Optical depth per cell scales with sample density, not with how finely
    # the needles were sampled: 52,000 / N keeps AO independent of point count.
    grid *= 52000.0 / max(points.shape[0], 1)
    # 26 directions over the sky dome and horizon (ground occludes below).
    dirs = []
    for el in (-0.2, 0.15, 0.5, 0.85):
        count = {-0.2: 8, 0.15: 8, 0.5: 6, 0.85: 4}[el]
        for k in range(count):
            a = 2 * np.pi * (k + 0.5 * (el > 0.3)) / count
            dirs.append([np.cos(a) * np.sqrt(1 - el * el), np.sin(a) * np.sqrt(1 - el * el), el])
    dirs = np.array(dirs)
    wts = np.clip(dirs[:, 2] + 0.45, 0.1, None)
    wts /= wts.sum()
    gi, gj, gk = np.meshgrid(np.arange(shape[0]), np.arange(shape[1]), np.arange(shape[2]), indexing='ij')
    centres = np.stack([gi, gj, gk], -1).reshape(-1, 3) + 0.5
    ao = np.zeros(centres.shape[0], np.float32)
    for d, w in zip(dirs, wts):
        tau = np.zeros(centres.shape[0], np.float32)
        for s in range(1, 34):
            q = centres + d * s * 0.85
            inside = np.all((q >= 0) & (q < np.array(shape)), axis=1)
            qi = np.clip(q.astype(int), 0, np.array(shape) - 1)
            tau += np.where(inside, grid[qi[:, 0], qi[:, 1], qi[:, 2]], 0.0) * 0.85
        ao += w * np.exp(-tau)
    ao = ao.reshape(shape)
    # Trilinear-ish (nearest of a smoothed field) lookup at the samples.
    from scipy.ndimage import gaussian_filter, map_coordinates
    ao = gaussian_filter(ao, 0.8)
    coords = ((points - lo) / cell - 0.5).T
    return map_coordinates(ao, coords, order=1, mode='nearest').astype(np.float32)


def render_view(points, colour, normal, trans, ao, view, sp, rng):
    """Orthographic 4x-supersampled z-buffer of one crossed plane, in legacy UV."""
    W, H = CELL[0] * SS, CELL[1] * SS
    su, sv = (CELL[0] - 2 * GUTTER) * SS, (CELL[1] - 2 * GUTTER) * SS
    # View 0: u along +x, camera at -y. View 1: u along +y, camera at +x.
    if view == 0:
        s, depth = points[:, 0], points[:, 1]
        right, toward = np.array([1.0, 0, 0]), np.array([0, -1.0, 0])
    else:
        s, depth = points[:, 1], -points[:, 0]
        right, toward = np.array([0, 1.0, 0]), np.array([1.0, 0, 0])
    u = 0.5 + s / (2 * CROWN_HALF)
    v = legacy_v(points[:, 2])
    x = (GUTTER * SS + u * su).astype(np.int64)
    y = (GUTTER * SS + v * sv).astype(np.int64)
    # Needles are splatted 2x2 supersamples (about 0.3 source units wide);
    # wood is sampled densely enough already. Duplicates keep their attributes.
    if NEEDLE_SPLAT:
        nd = np.nonzero(trans > 0)[0]
        extra = [(1, 0), (0, 1), (1, 1)]
        idx = np.concatenate([np.arange(points.shape[0])] + [nd] * len(extra))
        x = np.concatenate([x] + [x[nd] + dx for dx, _ in extra])
        y = np.concatenate([y] + [y[nd] + dy for _, dy in extra])
        depth = depth[idx]
    else:
        idx = np.arange(points.shape[0])
    ok = (x >= 0) & (x < W) & (y >= 0) & (y < H)
    pix = (y * W + x)[ok]
    dep = depth[ok]
    order = np.lexsort((dep, pix))
    first = np.ones(order.size, bool)
    first[1:] = pix[order][1:] != pix[order][:-1]
    sel = idx[np.nonzero(ok)[0][order[first]]]
    zbuf = np.full(W * H, np.inf, np.float32)
    zbuf[pix[order[first]]] = depth[np.nonzero(ok)[0][order[first]]]
    albedo = np.zeros((W * H, 3), np.float32)
    nview = np.zeros((W * H, 3), np.float32)
    aobuf = np.zeros(W * H, np.float32)
    tbuf = np.zeros(W * H, np.float32)
    albedo[pix[order[first]]] = colour[sel]
    n = normal[sel]
    nview[pix[order[first]]] = np.stack([n @ right, n[:, 2], n @ toward], -1)
    aobuf[pix[order[first]]] = ao[sel]
    tbuf[pix[order[first]]] = trans[sel]
    # Analytic trunk: tapered cylinder with root flare, scaly plates and furrows.
    yy = np.arange(H)
    vv = (yy / SS - GUTTER + 0.5 / SS) / (CELL[1] - 2 * GUTTER)
    zz = np.where(vv >= 0.805, (0.995 - vv) * CROWN_BASE / 0.19, CROWN_BASE + (0.805 - vv) * (APEX - CROWN_BASE) / 0.8)
    radius = np.where(zz < APEX - 8, 20.0 - zz * 0.026 + 11.0 * np.exp(-np.maximum(zz, 0) / 9.0), 0.0)
    radius = np.where(zz >= 0, np.minimum(radius, STEM_HALF - 1.5), 0.0)
    r_base = 20.0 - CROWN_BASE * 0.026
    # Inside the crown the stem keeps a believable width up to the leader (no hairline).
    radius = np.where(zz > CROWN_BASE, np.maximum(r_base * np.clip((APEX - 6 - zz) / (APEX - 6 - CROWN_BASE), 0, 1) ** 0.8, 3.0 * (zz < APEX - 14)), radius)
    xx = np.arange(W)
    uu = ((xx / SS - GUTTER + 0.5 / SS) / (CELL[0] - 2 * GUTTER))
    ss = (uu - 0.5) * 2 * CROWN_HALF
    S, Z = np.meshgrid(ss, zz)
    R = np.broadcast_to(radius[:, None], S.shape)
    hit = np.abs(S) < R
    nx = np.where(hit, S / np.maximum(R, 1e-3), 0)
    nz = np.sqrt(np.clip(1 - nx * nx, 0, 1))
    tdepth = -nz * R  # nearest surface toward the camera
    ang = np.arcsin(np.clip(nx, -1, 1)) + (0.0 if view == 0 else 1.7)
    # Bark: vertical plates broken by horizontal cracks, warmer on fresh plates.
    g1 = np.sin(ang * 9.0 + np.sin(Z * 0.21 + view) * 1.3) * 0.5 + 0.5
    g2 = np.sin(Z * 0.9 + np.floor(ang * 9.0 / np.pi) * 2.1) * 0.5 + 0.5
    noise = rng.random(S.shape).astype(np.float32)
    plate = np.clip(g1 * 0.7 + g2 * 0.3 + (noise - 0.5) * 0.25, 0, 1)
    bark = np.array(sp['bark']) / 255.0
    bcol = bark[None, None, :] * (0.62 + 0.55 * plate[..., None])
    lichen = (np.clip((noise - 0.86) * 6.0, 0, 1) * (Z < 160))[..., None]
    bcol = bcol * (1 - lichen * 0.45) + np.array([0.52, 0.55, 0.47]) * lichen * 0.45
    base_dark = np.clip(1 - Z / 22.0, 0, 1)[..., None]  # soil splash and moss at the root
    bcol = bcol * (1 - base_dark * 0.35) + np.array([0.20, 0.22, 0.12]) * base_dark * 0.25
    # Within the crown the stem is a shaded, darker core seen through needle gaps.
    bcol = bcol * np.where(Z > CROWN_BASE + 8, 0.58, 1.0)[..., None]
    bump = (plate - 0.5) * 0.45
    tnorm = np.stack([nx + bump * nz * 0.6, np.full_like(nx, 0.0) + (g2 - 0.5) * 0.15, nz], -1)
    tnorm = unit(tnorm)
    tz = tdepth.reshape(-1)
    hitf = hit.reshape(-1) & (tz < zbuf)
    zbuf[hitf] = tz[hitf]
    albedo[hitf] = bcol.reshape(-1, 3)[hitf]
    nview[hitf] = tnorm.reshape(-1, 3)[hitf]
    # Trunk occlusion: inside the crown the stem is deeply shadowed; ground contact darkens.
    crown_ao = np.interp(Z, [0, 12, 60, CROWN_BASE, CROWN_BASE + 30, APEX - 60, APEX], [0.42, 0.62, 0.82, 0.74, 0.10, 0.12, 0.34])
    aobuf[hitf] = crown_ao.reshape(-1)[hitf]
    tbuf[hitf] = 0.0
    # Needle strokes grow one supersample right and down (3x3 effective
    # footprint): fills sub-texel pinholes without moving the crown outline.
    for dx, dy in ((1, 0), (0, 1)):
        src = (tbuf > 0).reshape(H, W) & np.isfinite(zbuf).reshape(H, W)
        dst = np.zeros((H, W), bool)
        dst[dy:, dx:] = src[:H - dy, :W - dx]
        dst &= ~np.isfinite(zbuf).reshape(H, W)
        take = np.nonzero(dst.reshape(-1))[0]
        from_ = take - dx - dy * W
        for buf in (zbuf, albedo, nview, aobuf, tbuf):
            buf[take] = buf[from_]
    cover = np.isfinite(zbuf).astype(np.float32)
    def down(a):
        a = a.reshape(CELL[1], SS, CELL[0], SS, *a.shape[2:])
        return a.mean(axis=(1, 3))
    cov = down(cover.reshape(H, W))
    w = cover.reshape(H, W)[..., None]
    alb = down(albedo.reshape(H, W, 3) * w) / np.maximum(cov[..., None], 1e-6)
    nv = down(nview.reshape(H, W, 3) * w)
    nv = unit(nv) * np.minimum(np.linalg.norm(nv, axis=-1, keepdims=True) / np.maximum(cov[..., None], 1e-6), 1.0)
    aov = down(aobuf.reshape(H, W) * w[..., 0]) / np.maximum(cov, 1e-6)
    trv = down(tbuf.reshape(H, W) * w[..., 0]) / np.maximum(cov, 1e-6)
    return cov, alb, nv, aov, trv


def triangle_mask(w, h):
    """Crown triangle of the legacy UV inside one cell (gutter-aware), at level size w x h."""
    ys, xs = np.mgrid[0:h, 0:w]
    u = ((xs + 0.5) / w * CELL[0] - GUTTER) / (CELL[0] - 2 * GUTTER)
    v = ((ys + 0.5) / h * CELL[1] - GUTTER) / (CELL[1] - 2 * GUTTER)
    crown = (v >= 0.005) & (v <= 0.805) & (np.abs(u - 0.5) <= 0.5 * (v - 0.005) / 0.8)
    stem = (v > 0.805) & (v <= 0.995) & (np.abs(u - 0.5) <= 0.1)
    return crown, stem


def dilate(rgb, cov, iterations=24):
    """Push colour into empty texels so filtering never pulls in background."""
    filled = cov > 1e-4
    out = rgb.copy()
    from scipy.ndimage import uniform_filter
    for _ in range(iterations):
        if filled.all():
            break
        wsum = uniform_filter(filled.astype(np.float32), 3, mode='nearest')
        csum = np.stack([uniform_filter(out[..., c] * filled, 3, mode='nearest') for c in range(out.shape[-1])], -1)
        grow_mask = (~filled) & (wsum > 0)
        out[grow_mask] = csum[grow_mask] / wsum[grow_mask][:, None]
        filled = filled | grow_mask
    if not filled.all():
        mean = out[filled].mean(axis=0) if filled.any() else np.zeros(out.shape[-1])
        out[~filled] = mean
    return out


def cell_chain(cov, layers):
    """Coverage-preserving, premultiplied per-cell mips down to 2x3 texels."""
    crown0, _ = triangle_mask(*cov.shape[::-1])
    target = float((cov[crown0] >= CUTOFF).mean())
    levels = []
    a, ls = cov, layers
    while True:
        h, w = a.shape
        crown, _ = triangle_mask(w, h)
        if levels:
            lo_s, hi_s = 0.2, 8.0
            for _ in range(40):
                mid = (lo_s + hi_s) / 2
                frac = float((np.clip(a * mid, 0, 1)[crown] >= CUTOFF).mean()) if crown.any() else target
                lo_s, hi_s = (lo_s, mid) if frac > target else (mid, hi_s)
            scaled = np.clip(a * (lo_s + hi_s) / 2, 0, 1)
        else:
            scaled = a
        levels.append((scaled, [dilate(l, a) for l in ls]))
        if h <= 3:
            break
        # 2x2 coverage-weighted reduction.
        def red(x):
            return x.reshape(h // 2, 2, w // 2, 2, *x.shape[2:]).mean(axis=(1, 3))
        wa = a[..., None]
        na = red(a)
        ls = [red(l * wa) / np.maximum(na[..., None], 1e-6) for l in ls]
        a = na
    return levels, target


def bake_species(ti):
    sp = SPECIES[ti]
    rng = np.random.default_rng(sp['seed'] + 7)
    p, c, n, t = grow(sp)
    ao = ambient_occlusion(p, (t > 0).astype(np.float32) * 1.0 + (t == 0) * 0.6, rng)
    chains, stats = {}, {}
    for view in range(VIEWS):
        cov, alb, nv, aov, trv = render_view(p, c, n, t, ao, view, sp, rng)
        data = np.concatenate([nv[..., :2] * 0.5 + 0.5, aov[..., None], trv[..., None]], -1)
        levels, target = cell_chain(cov, [alb, data])
        chains[(ti, view)] = levels
        crown, stem = triangle_mask(CELL[0], CELL[1])
        key = f'{sp["name"]}/{view*90}'
        stats[key] = {'points': int(p.shape[0]), 'crown_opaque': round(target, 4),
                      'stem_opaque': round(float((cov[stem] >= CUTOFF).mean()), 4)}
        print('TACTICAL_TREE', key, stats[key], flush=True)
    return chains, stats


PREVIEW_FILES = ('albedo.png', 'companion.png', 'shaded.png')


def _guard_atlas(output, preview):
    guard_output_files((output / name for name in ('atlas.png', 'atlas.rgba.zst', 'manifest.json')), ROOT)
    if preview is not None:
        guard_output_files((preview / name for name in PREVIEW_FILES), ROOT)


def build(output, preview=None, jobs=1):
    output = Path(output).resolve()
    if inside_source(output, ROOT):
        raise ValueError('Cannot write inside original game inputs')
    if preview is not None:
        preview = Path(preview).resolve()
        if inside_source(preview, ROOT):
            raise ValueError('Cannot write inside original game inputs')
    _guard_atlas(output, preview)
    output.mkdir(parents=True, exist_ok=True)
    chains = {}
    stats = {}
    # Species are independent and individually seeded: parallel jobs give the same bytes.
    if jobs > 1:
        from concurrent.futures import ProcessPoolExecutor
        with ProcessPoolExecutor(max_workers=jobs) as pool:
            results = list(pool.map(bake_species, range(len(SPECIES))))
    else:
        results = [bake_species(ti) for ti in range(len(SPECIES))]
    for part_chains, part_stats in results:
        chains.update(part_chains)
        stats.update(part_stats)
    # Assemble each atlas level: row 0 albedo+coverage, row 1 companion data.
    level_images = []
    k = 0
    while True:
        cw, ch = CELL[0] >> k, CELL[1] >> k
        if ch < 3:
            break
        img = np.zeros((ch * 2, cw * TREES * VIEWS, 4), np.float32)
        for (ti, view), levels in chains.items():
            col = ti * VIEWS + view
            a, (alb, data) = levels[k]
            img[0:ch, col * cw:(col + 1) * cw, :3] = alb
            img[0:ch, col * cw:(col + 1) * cw, 3] = a
            img[ch:2 * ch, col * cw:(col + 1) * cw] = data
            img[ch:2 * ch, col * cw:(col + 1) * cw, 3] = data[..., 3] * (a > 0.02)
        level_images.append(img)
        k += 1
    # Tail levels below a 2x3 cell: plain box reduction of the whole atlas.
    while level_images[-1].shape[0] > 1 or level_images[-1].shape[1] > 1:
        last = level_images[-1]
        h2, w2 = max(last.shape[0] // 2, 1), max(last.shape[1] // 2, 1)
        im = Image.fromarray(np.clip(last * 255 + 0.5, 0, 255).astype(np.uint8))
        level_images.append(np.asarray(im.resize((w2, h2), Image.BOX)).astype(np.float32) / 255.0)
    # Mip strip: level 0 on the left, every further level stacked in a right column.
    W0, H0 = ATLAS
    strip = np.zeros((H0, W0 + W0 // 2, 4), np.uint8)
    rects = []
    y = 0
    for i, img in enumerate(level_images):
        q = np.clip(img * 255.0 + 0.5, 0, 255).astype(np.uint8)
        if i == 0:
            strip[0:H0, 0:W0] = q
            rects.append([0, 0, W0, H0])
        else:
            h, w = q.shape[:2]
            strip[y:y + h, W0:W0 + w] = q
            rects.append([W0, y, w, h])
            y += h
    _guard_atlas(output, preview)  # The bake can take minutes; check again before writing.
    atlas_path = output / 'atlas.png'
    Image.fromarray(strip, 'RGBA').save(atlas_path, optimize=False, compress_level=9)
    import zstandard
    chain = b''.join(np.clip(img * 255.0 + 0.5, 0, 255).astype(np.uint8).tobytes() for img in level_images)
    runtime_path = output / 'atlas.rgba.zst'
    runtime_path.write_bytes(zstandard.ZstdCompressor(level=19, write_content_size=True).compress(chain))
    sha = hashlib.sha256(runtime_path.read_bytes()).hexdigest()
    manifest = {'schema': 2, 'revision': REVISION, 'file': 'atlas.rgba.zst', 'sha256': sha,
                'format': 'rgba8 mip chain, level 0 first, one zstd frame', 'bytes': len(chain),
                'review_strip': {'file': 'atlas.png', 'sha256': hashlib.sha256(atlas_path.read_bytes()).hexdigest()},
                'author_sha256': hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
                'shape_index': 103, 'atlas_size': list(ATLAS), 'cell_size': list(CELL), 'gutter': GUTTER,
                'trees': [s['name'] for s in SPECIES], 'views': [0, 90], 'alpha_cutoff': CUTOFF,
                'layout': 'row 0: albedo rgb + coverage a; row 1: view normal xy, sky occlusion, needle translucency; cell = tree*2+view',
                'levels': rects, 'coverage': stats,
                'scope': 'Authored Tactical conifers on source shape 103 crossed planes, clipped by source ownership.'}
    (output / 'manifest.json').write_text(json.dumps(manifest, indent=1) + '\n')
    print('TACTICAL_TREES_BUILT', sha, flush=True)
    if preview is not None:
        write_preview(level_images[0], preview)
    return manifest


def write_preview(atlas, directory):
    """Albedo over grey, companion channels and a fixed-sun shaded proof sheet."""
    guard_output_files((directory / name for name in PREVIEW_FILES), ROOT)
    directory.mkdir(parents=True, exist_ok=True)
    H0 = CELL[1]
    alb, cov = atlas[:H0, :, :3], atlas[:H0, :, 3:4]
    data = atlas[H0:]
    grey = np.array([0.62, 0.68, 0.72])
    Image.fromarray((np.clip(alb * cov + grey * (1 - cov), 0, 1) * 255).astype(np.uint8)).save(directory / 'albedo.png')
    Image.fromarray((np.clip(data[..., :3], 0, 1) * 255).astype(np.uint8)).save(directory / 'companion.png')
    nx, ny = data[..., 0] * 2 - 1, data[..., 1] * 2 - 1
    nz = np.sqrt(np.clip(1 - nx * nx - ny * ny, 0, 1))
    ao, tr = data[..., 2], data[..., 3]
    lit = np.zeros_like(alb)
    for col in range(TREES * VIEWS):
        sl = slice(col * CELL[0], (col + 1) * CELL[0])
        # View basis in world: views look from -y and +x; sun from the upper left.
        right = np.array([1, 0, 0]) if col % 2 == 0 else np.array([0, 1, 0])
        toward = np.array([0, -1, 0]) if col % 2 == 0 else np.array([1, 0, 0])
        n = nx[:, sl, None] * right + ny[:, sl, None] * np.array([0, 0, 1]) + nz[:, sl, None] * toward
        lin = alb[:, sl] ** 2.2
        direct = np.clip((n @ SUN + 0.25) / 1.25, 0, 1) * np.clip(ao[:, sl] * 1.6 - 0.25, 0, 1)
        sky = (0.55 + 0.45 * n[..., 2]) * ao[:, sl]
        c = lin * (direct[..., None] * np.array([1.05, 0.98, 0.86]) * 2.4 + sky[..., None] * np.array([0.42, 0.50, 0.62]) * 1.3)
        lit[:, sl] = c ** (1 / 2.2)
    Image.fromarray((np.clip(lit * cov + grey * (1 - cov), 0, 1) * 255).astype(np.uint8)).save(directory / 'shaded.png')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--output', default=str(ROOT / 'local-art/pc-tactical-trees-v1'))
    parser.add_argument('--preview', default=None)
    parser.add_argument('--jobs', type=int, default=1)
    args = parser.parse_args()
    build(args.output, Path(args.preview) if args.preview else None, args.jobs)
