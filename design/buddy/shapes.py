"""The shapes of Hera's figure as plain numbers: a heart body, mitten arms, feet, a warm band and a small heart.
x to the right of the picture, z up, y away from the camera. The body is 1.0 high; its centre is (0, 0, 0)."""
import numpy as np
from scipy import ndimage, sparse
from scipy.sparse.linalg import spsolve
from skimage import measure

WIDTH_TO_HEIGHT = 1.12
DEPTH = 0.335         # how far the belly comes towards the camera
N = 260               # samples along the height of the heart


def bezier(p0, p1, p2, p3, n=120):
    t = np.linspace(0, 1, n, endpoint=False)[:, None]
    return (1 - t) ** 3 * p0 + 3 * (1 - t) ** 2 * t * p1 + 3 * (1 - t) * t ** 2 * p2 + t ** 3 * p3


def heart_outline():
    """Right half from the notch to the lower point, then mirrored: both lobes are equal."""
    P = [np.array(p, float) for p in [
        (0.0, 0.318), (0.065, 0.440), (0.150, 0.50), (0.255, 0.50),
        (0.42, 0.50), (0.525, 0.375), (0.525, 0.195),
        (0.525, -0.10), (0.315, -0.345), (0.115, -0.462),
        (0.050, -0.50), (0.0, -0.50), (0.0, -0.50)]]
    half = np.vstack([bezier(*P[i:i + 4]) for i in (0, 3, 6, 9)])
    left = half[::-1] * [-1, 1]
    line = np.vstack([half, left])
    line[:, 0] *= WIDTH_TO_HEIGHT / 1.03
    return line


class Heart:
    """The body: the outline blown up like a cushion (Poisson equation), so it has no ridge and round edges."""

    def __init__(self):
        self.h = 1.0 / N
        half_w, half_h = 0.64, 0.58
        self.xs = np.arange(-half_w, half_w + self.h / 2, self.h)
        self.zs = np.arange(-half_h, half_h + self.h / 2, self.h)
        X, Z = np.meshgrid(self.xs, self.zs, indexing="ij")
        inside = measure.points_in_poly(np.c_[X.ravel(), Z.ravel()], heart_outline()).reshape(X.shape)
        # A soft notch: close it a little, then open for the lower point.
        d = ndimage.distance_transform_edt(~inside) - ndimage.distance_transform_edt(inside)
        d = ndimage.gaussian_filter(d, 0.013 * N) * self.h
        inside = d < 0
        self.sdf = d
        index = -np.ones(inside.shape, int)
        index[inside] = np.arange(inside.sum())
        n = inside.sum()
        rows, cols, vals = [np.arange(n)], [np.arange(n)], [np.full(n, 4.0)]
        ii, jj = np.nonzero(inside)
        for di, dj in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            k = index[ii + di, jj + dj]
            ok = k >= 0
            rows.append(np.arange(n)[ok]); cols.append(k[ok]); vals.append(np.full(ok.sum(), -1.0))
        A = sparse.csr_matrix((np.concatenate(vals), (np.concatenate(rows), np.concatenate(cols))), (n, n))
        u = np.zeros(inside.shape)
        u[inside] = spsolve(A.tocsc(), np.full(n, self.h ** 2))
        # Fuller towards the edge than the plain solution, like a cushion.
        u = u / u.max()
        u[inside] = u[inside] ** 0.92
        slope = np.median(np.hypot(*np.gradient(u, self.h))[(d < -1.5 * self.h) & (d > -4 * self.h)])
        self.u = np.where(inside, u, -np.maximum(d, 0) * slope)
        self.u = ndimage.gaussian_filter(self.u, 1.2)

    def level(self, x, z):
        i = (np.asarray(x) - self.xs[0]) / self.h
        j = (np.asarray(z) - self.zs[0]) / self.h
        return ndimage.map_coordinates(self.u, [np.atleast_1d(i), np.atleast_1d(j)], order=1, mode="nearest")

    def front(self, x, z):
        """The y of the front surface at (x, z). Negative: towards the camera."""
        return -DEPTH * np.sqrt(np.maximum(self.level(x, z), 0))

    def mesh(self):
        ys = np.arange(-DEPTH * 1.15, DEPTH * 1.15, 1 / 170)
        xi, zi = self.xs[::2], self.zs[::2]
        F = self.u[::2, ::2][:, None, :] - (ys[None, :, None] / DEPTH) ** 2
        return to_mesh(F, (xi, ys, zi))


def to_mesh(field, axes):
    """Marching cubes at 0; the field is positive inside."""
    v, f, _, _ = measure.marching_cubes(np.asarray(field, np.float32), 0.0)
    out = np.column_stack([a[0] + v[:, k] * (a[1] - a[0]) for k, a in enumerate(axes)])
    return out, f[:, ::-1]


def soft_union(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b * (1 - h) + a * h - k * h * (1 - h)


def round_cone(P, a, b, ra, rb):
    a, b = np.asarray(a, float), np.asarray(b, float)
    ab = b - a
    t = np.clip(((P - a) @ ab) / (ab @ ab), 0, 1)
    return np.linalg.norm(P - (a + t[..., None] * ab), axis=-1) - (ra + (rb - ra) * t)


def from_cones(cones, k=0.03, step=0.0065, pad=0.05):
    """A body part of round cones that flow into each other. cones: (a, b, ra, rb[, k])."""
    pts = np.array([c[i] for c in cones for i in (0, 1)], float)
    r = max(max(c[2], c[3]) for c in cones) + pad
    axes = [np.arange(lo - r, hi + r, step) for lo, hi in zip(pts.min(0), pts.max(0))]
    P = np.stack(np.meshgrid(*axes, indexing="ij"), -1)
    d = None
    for c in cones:
        e = round_cone(P, *c[:4])
        d = e if d is None else soft_union(d, e, c[4] if len(c) > 4 else k)
    return to_mesh(-d, axes)


def arm(body, side, shoulder, elbow, wrist, point, thumb, size=1.0):
    """A soft arm with a mitten. `point`: where the hand points; `thumb`: where the thumb points.
    A shoulder with y = None sits on the front of the belly."""
    if shoulder[1] is None:
        shoulder = (shoulder[0], float(body.front(shoulder[0], shoulder[2])[0]) + 0.018, shoulder[2])
    s, e, w = (np.array(p, float) * [side, 1, 1] for p in (shoulder, elbow, wrist))
    p = np.array(point, float) * [side, 1, 1]; p /= np.linalg.norm(p)
    t = np.array(thumb, float) * [side, 1, 1]; t /= np.linalg.norm(t)
    r = 0.066 * size
    palm = w + p * 0.050 * size
    tip = palm + p * 0.060 * size
    root = palm - p * 0.014 * size + t * 0.030 * size
    return from_cones([
        (s, e, r * 1.18, r * 1.06, 0.05),
        (e, w, r * 1.06, r * 0.94, 0.05),
        (palm, tip, r * 1.14, r * 1.12, 0.045),
        (root, root + t * 0.066 * size + p * 0.004 * size, r * 0.66, r * 0.60, 0.020),
    ])


def foot(side):
    """A short soft oval with a stub of a leg that disappears in the body."""
    x = 0.215 * side
    return from_cones([
        ((x * 0.88, 0.03, -0.34), (x * 0.95, 0.00, -0.490), 0.068, 0.072, 0.05),
        ((x * 0.80, -0.03, -0.522), (x * 1.27, -0.03, -0.522), 0.078, 0.074, 0.05),
        ((x * 1.02, -0.09, -0.524), (x * 1.04, 0.03, -0.522), 0.074, 0.072, 0.05),
    ], pad=0.06)


def band_line(x):
    """The height of the band's middle: low at the left of the picture, rising to the right."""
    x = np.asarray(x, float)
    x = x / 1.087
    return -0.302 + 0.20 * x + 0.60 * x ** 2 + 0.45 * x ** 3


def band(body, lift=0.0105, step=0.0042):
    """A thin raised ribbon that runs right around the body and becomes narrower to the right."""
    axes = [np.arange(-0.60, 0.60, step), np.arange(-0.40, 0.12, step), np.arange(-0.44, 0.12, step)]
    X, Y, Z = np.meshgrid(*axes, indexing="ij")
    level = body.level(X[:, 0, :].ravel(), Z[:, 0, :].ravel()).reshape(X.shape[0], X.shape[2])
    g = level[:, None, :] - (Y / DEPTH) ** 2
    slope = np.sqrt(sum(d ** 2 for d in np.gradient(g, step)))
    end = np.clip((0.545 - X) / 0.22, 0, 1); end = np.sin(end * np.pi / 2)   # runs out before the right edge
    away = np.clip(-g / np.maximum(slope, 0.6), -0.2, 0.2) - lift * end + 0.004 * (1 - end)
    lean = np.sqrt(1 + (0.20 + 1.2 * X + 1.35 * X ** 2) ** 2)
    half = 0.0375 * (1 - 0.36 * np.clip((X + 0.05) / 0.55, 0, 1) ** 1.5) * end - 0.004 * (1 - end)
    across = np.abs(Z - band_line(X)) / lean - half
    k = 0.011
    h = np.clip(0.5 + 0.5 * (away - across) / k, 0, 1)
    d = across * (1 - h) + away * h + k * h * (1 - h)
    return to_mesh(-ndimage.gaussian_filter(d, 0.8), axes)


def small_heart(body, centre=(0.0, -0.115), size=0.205, lift=0.002, thick=0.024, wide=1.13):
    """The warm heart below the face: a little cushion that follows the belly."""
    xs = np.arange(-0.62, 0.62, 1 / 110); zs = xs
    X, Z = np.meshgrid(xs, zs, indexing="ij")
    level = body.level(X.ravel(), Z.ravel()).reshape(X.shape)
    ys = np.arange(-1.4, 1.4, 1 / 24)
    F = level[:, None, :] - (ys[None, :, None]) ** 2
    v, f = to_mesh(F, (xs, ys, zs))
    x = centre[0] + v[:, 0] * size * wide
    z = centre[1] + v[:, 2] * size
    y = body.front(x, z) - lift - v[:, 1] * -1 * thick
    return np.c_[x, y, z], f


def on_face(body, x, z, lift):
    return np.array([x, float(body.front(x, z)[0]) - lift, z])


def tube(points, radius, n=16):
    """A line with round ends: eyelids and the mouth."""
    return from_cones([(points[i], points[i + 1], radius, radius, 0.0005) for i in range(len(points) - 1)],
                      step=radius / 4.5, pad=radius)


def eye_open(body, x, z, w, h, look=(0, 0), n=40):
    """A dark upright oval, slightly curved outwards, lying on the face."""
    x, z = x + look[0], z + look[1]
    u, a = np.meshgrid(np.linspace(0, np.pi, n), np.linspace(0, 2 * np.pi, n, endpoint=False), indexing="ij")
    px, pz = x + np.sin(u) * np.cos(a) * w / 2, z + np.cos(u) * h / 2
    py = body.front(px.ravel(), pz.ravel()).reshape(px.shape) - np.sin(u) * np.sin(a) * w * 0.26
    v = np.c_[px.ravel(), py.ravel(), pz.ravel()]
    i, j = np.meshgrid(np.arange(n - 1), np.arange(n), indexing="ij"); k = (j + 1) % n
    q = np.stack([i * n + j, i * n + k, (i + 1) * n + k, (i + 1) * n + j], -1).reshape(-1, 4)
    return v, np.vstack([q[:, [0, 1, 2]], q[:, [0, 2, 3]]])


def curve_on_face(body, x, z, width, bend, radius, skew=0.0, n=15):
    """An arc: bend > 0 sags like a smile, bend < 0 rises like a smiling eye."""
    t = np.linspace(-1, 1, n)
    xs = x + t * width / 2
    zs = z - bend * (1 - t ** 2) + skew * t
    pts = np.c_[xs, body.front(xs, zs) - radius * 0.15, zs]
    return tube(pts, radius)
