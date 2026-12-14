import os
import sys
import vapoursynth as vs


def run_open_svpflow(clip, container_fps, dst_fps, super_opt, analyse_opt, smooth_opt):
    core = vs.core
    here = os.path.dirname(os.path.abspath(__file__))

    if not hasattr(core, 'svp1') or not hasattr(core, 'svp2'):
        ext = '.dll' if sys.platform == 'win32' else '.so'
        for name in ('svpflow1_vs', 'svpflow2_vs'):
            dll_path = os.path.join(here, name + ext)
            if os.path.isfile(dll_path):
                try:
                    core.std.LoadPlugin(dll_path, altsearchpath=True)
                except vs.Error:
                    pass

    try:
        if container_fps and container_fps > 1:
            clip = core.std.AssumeFPS(clip, fpsnum=int(round(container_fps * 1000)), fpsden=1000)
    except (TypeError, ValueError, vs.Error):
        pass

    if clip.fps_num >= dst_fps * clip.fps_den * 0.9:
        clip.set_output()
        return

    if clip.format.id != vs.YUV420P8:
        clip = clip.resize.Point(format=vs.YUV420P8, dither_type='ordered')

    super_res = core.svp1.Super(clip, super_opt)
    analyse_res = core.svp1.Analyse(super_res['clip'], super_res['data'], clip, analyse_opt)
    out = core.svp2.SmoothFps(
        clip,
        super_res['clip'],
        super_res['data'],
        analyse_res['clip'],
        analyse_res['data'],
        smooth_opt,
    )
    out.set_output()
