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
    dst_fps=60,
    super_opt='{"pel": 1, "gpu": 1}',
    analyse_opt='{"block": {"w": 16, "overlap": 2}, "main": {"search": {"coarse": {"distance": -1, "trymany": true, "bad": {"sad": 2000}}}}}',
    smooth_opt='{"rate": {"num": 60, "den": 1, "abs": true}, "algo": 13, "mask": {"area": 100}}',
)
