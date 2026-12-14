import os
import sys

_here = os.path.dirname(os.path.abspath(__file__))
if _here not in sys.path:
    sys.path.insert(0, _here)

import vsmlrt
from _rife_common import run_rife

_fps = globals().get('container_fps', 0)
run_rife(
    clip=video_in,
    container_fps=_fps,
    model=vsmlrt.RIFEModel.v4_25_lite,
    target_fps=60,
)
