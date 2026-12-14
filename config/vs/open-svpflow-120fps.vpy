import os
import sys

_here = os.path.dirname(os.path.abspath(__file__))
if _here not in sys.path:
    sys.path.insert(0, _here)

from _svp_common import run_open_svpflow

_fps = globals().get('container_fps', 0)
run_open_svpflow(
    clip=video_in,
    container_fps=_fps,
    dst_fps=120,
    super_opt='{"gpu": 1}',
    analyse_opt='{"block": {"w": 8, "overlap": 2}, "main": {"search": {"distance": 0, "coarse": {"distance": -1, "trymany": true, "bad": {"sad": 2000}}}}, "refine": [{"thsad": 250, "search": {"distance": -1, "satd": true}}]}',
    smooth_opt='{"rate": {"num": 120, "den": 1, "abs": true}, "algo": 23, "mask": {"cover": 80, "area": 0, "area_sharp": 1.2}, "scene": {"blend": true, "mode": 0, "limits": {"blocks": 50}}}',
)
