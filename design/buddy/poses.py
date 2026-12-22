"""Hera's nine states. Only arms, eyes, mouth and a small lean change; body, band, heart and light stay the same.
left and right are the sides of the picture. Points: x away from the middle, y to the camera when negative, z up.
The left arm starts on the belly, the right one at the edge, and she leans a little to the left when nothing is going on, as in the app icon."""

def arm(shoulder, elbow, wrist, point, thumb):
    return dict(shoulder=shoulder, elbow=elbow, wrist=wrist, point=point, thumb=thumb)

OPEN_L = arm((0.415, None, -0.150), (0.505, -0.150, -0.140), (0.565, -0.160, -0.095), (0.80, -0.05, 0.42), (-0.12, -0.10, 1.0))
OPEN_R = arm((0.450, 0.075, -0.100), (0.535, 0.070, -0.080), (0.600, 0.060, -0.025), (0.76, -0.05, 0.52), (-0.25, -0.10, 1.0))
LOW_L = arm((0.405, None, -0.150), (0.485, -0.170, -0.215), (0.530, -0.180, -0.275), (0.52, -0.10, -0.80), (0.55, -0.45, 0.45))
LOW_R = arm((0.450, 0.010, -0.110), (0.515, -0.005, -0.190), (0.545, -0.015, -0.260), (0.42, -0.10, -0.85), (0.55, -0.45, 0.45))
REST_L = arm((0.405, None, -0.160), (0.430, -0.245, -0.235), (0.345, -0.300, -0.265), (-0.95, -0.10, 0.02), (-0.20, -0.30, 0.9))
REST_R = arm((0.405, None, -0.160), (0.430, -0.245, -0.235), (0.345, -0.300, -0.265), (-0.95, -0.10, 0.02), (-0.20, -0.30, 0.9))
SHOW_R = arm((0.450, 0.055, -0.080), (0.542, 0.045, -0.035), (0.602, 0.035, 0.035), (0.60, -0.10, 0.76), (-0.40, -0.10, 0.95))
HIGH_L = arm((0.450, None, -0.040), (0.540, -0.110, 0.040), (0.585, -0.110, 0.125), (0.42, -0.05, 0.88), (-0.90, -0.10, 0.42))
HIGH_R = arm((0.460, 0.055, -0.030), (0.550, 0.050, 0.045), (0.600, 0.040, 0.125), (0.42, -0.05, 0.88), (-0.90, -0.10, 0.42))
CHIN_R = arm((0.430, None, -0.140), (0.430, -0.300, -0.200), (0.300, -0.400, -0.055), (-0.70, 0.05, 0.70), (0.30, -0.20, 0.95))

POSES = {
    "idle": dict(left=OPEN_L, right=OPEN_R, tilt=-3.5),
    "listening": dict(left=LOW_L, right=LOW_R, tilt=4, look=(0.010, -0.004), mouth=(0.105, 0.024, 0)),
    "thinking": dict(left=LOW_L, right=CHIN_R, look=(0.020, 0.016), mouth=(0.078, 0.010, 0.006), tilt=-2),
    "explaining": dict(left=LOW_L, right=SHOW_R, look=(0.008, 0), tilt=1.5),
    "encouraging": dict(left=OPEN_L, right=SHOW_R, lean=4, tilt=-3.5, mouth=(0.130, 0.036, 0)),
    "celebrating": dict(tilt=-2, left=HIGH_L, right=HIGH_R, eyes="smile", mouth=(0.145, 0.046, 0)),
    "resting": dict(left=REST_L, right=REST_R, eyes="closed", mouth=(0.090, 0.018, 0), glow=0.55),
    "uncertain": dict(left=LOW_L, right=OPEN_R, tilt=-4, look=(-0.006, 0.006), mouth=(0.078, 0.004, 0.003)),
    "supportive": dict(left=LOW_L, right=LOW_R, mouth=(0.100, 0.013, 0), lean=1.5),
}
