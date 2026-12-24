"""Faces of a site_kit model that lie on top of each other and would flicker.

    python3 tools/check_coplanar.py orbital [more ids]      [--gap .012] [--list 12]
Compares every pair of triangles that look the same way in planes closer than `gap`, in one node.
Prints the doubled area by node and place; exit code 1 when a model has more than .05 m2 of it.
"""
import argparse
import collections
import json
import struct
import sys
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
DT = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}


def read(path):
    raw = path.read_bytes()
    n = struct.unpack("<I", raw[12:16])[0]
    doc = json.loads(raw[20:20+n]); blob = raw[28+n:]
    def get(i, w):
        a = doc["accessors"][i]; v = doc["bufferViews"][a["bufferView"]]
        return np.frombuffer(blob, DT[a["componentType"]], a["count"]*w, v["byteOffset"]).reshape(-1, w)
    for node in doc["nodes"]:
        T, K = [], []
        for p in doc["meshes"][node["mesh"]]["primitives"]:
            V = get(p["attributes"]["POSITION"], 3).astype(float)+node["translation"]
            F = get(p["indices"], 1).reshape(-1, 3)
            C = get(p["attributes"]["COLOR_0"], 4)[:, :3].astype(int)
            T.append(V[F]); K.append(np.c_[C[F[:, 0]], np.full(len(F), p["material"])])
        yield node["name"], np.concatenate(T), np.concatenate(K)


def clip(P, Q):
    """Area of the overlap of two counter-clockwise triangles."""
    out = list(P)
    for i in range(3):
        a, b = Q[i], Q[(i+1) % 3]
        side = [(b[0]-a[0])*(p[1]-a[1])-(b[1]-a[1])*(p[0]-a[0]) for p in out]
        new = []
        for k in range(len(out)):
            p, q, s, t = out[k-1], out[k], side[k-1], side[k]
            if (s >= 0) != (t >= 0): new.append(p+(q-p)*(s/(s-t)))
            if t >= 0: new.append(q)
        out = new
        if len(out) < 3: return 0.
    o = np.array(out); x, y = o[:, 0], o[:, 1]
    return abs(np.dot(x, np.roll(y, -1))-np.dot(y, np.roll(x, -1)))/2


def check(name, gap, rows):
    total = 0
    for node, T, K in read(ROOT/"assets/models/sites"/(name+".glb")):
        N = np.cross(T[:, 1]-T[:, 0], T[:, 2]-T[:, 0]); A = np.linalg.norm(N, axis=1)/2
        ok = A > 1e-3; T, N, A, K = T[ok], N[ok], A[ok], K[ok]; N /= np.linalg.norm(N, axis=1)[:, None]
        groups = collections.defaultdict(list)
        for i, k in enumerate(map(tuple, np.round(N, 2)+0.)): groups[k].append(i)
        found = []
        for k, ix in groups.items():
            n = np.array(k); n /= np.linalg.norm(n); ix = np.array(ix)
            D = T[ix].mean(1)@n; o = np.argsort(D); ix, D = ix[o], D[o]
            u = np.cross(n, [0, 1, 0]) if abs(n[1]) < .9 else np.cross(n, [1., 0, 0])
            u /= np.linalg.norm(u); v = np.cross(n, u)
            P = np.stack([T[ix]@u, T[ix]@v], -1); lo, hi = P.min(1), P.max(1)
            for a in range(len(ix)):
                e = np.searchsorted(D, D[a]+gap)
                if e <= a+1: continue
                near = np.nonzero((lo[a+1:e] < hi[a]-.004).all(1) & (hi[a+1:e] > lo[a]+.004).all(1))[0]+a+1
                for b in near:
                    if (K[ix[a]] == K[ix[b]]).all(): continue                    # same paint: nothing to see
                    s = clip(P[a], P[b])
                    if s > 2e-3: found.append((s, T[ix[a]].mean(0).round(2), k, round(D[b]-D[a], 4)))
        area = sum(f[0] for f in found); total += area
        print("%s/%s: %.3f m2 doubled in %d pairs" % (name, node, area, len(found)))
        for f in sorted(found, key=lambda f: -f[0])[:rows]: print("   %.3f at %s facing %s, apart %.4f" % (f[0], f[1].tolist(), f[2], f[3]))
    return total


if __name__ == "__main__":
    p = argparse.ArgumentParser(); p.add_argument("ids", nargs="+"); p.add_argument("--gap", type=float, default=.012); p.add_argument("--list", type=int, default=12)
    a = p.parse_args()
    sys.exit(any([check(i, a.gap, a.list) > .05 for i in a.ids]))
