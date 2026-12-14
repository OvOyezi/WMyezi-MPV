from fractions import Fraction
import math
import os
import vapoursynth as vs
import vsmlrt


def _pad_to_multiple(clip, multiple):
    if multiple <= 1:
        return clip, 0, 0
    pad_w = (multiple - (clip.width % multiple)) % multiple
    pad_h = (multiple - (clip.height % multiple)) % multiple
    if pad_w == 0 and pad_h == 0:
        return clip, 0, 0
    return vs.core.std.AddBorders(clip, right=pad_w, bottom=pad_h), pad_w, pad_h


def _resolve_matrix_in(clip):
    try:
        m = clip.get_frame(0).props.get('_Matrix', 2)
    except Exception:
        m = 2
    # 2 = unspecified, 0 = RGB
    if m not in (0, 2, None):
        return None
    return '709' if (clip.width >= 1280 or clip.height >= 720) else '170m'


def run_rife(clip, container_fps, model, target_fps=None, multi=2):
    core = vs.core
    here = os.path.dirname(os.path.abspath(__file__))
    cache_dir = os.path.join(here, 'trt_cache')
    os.makedirs(cache_dir, exist_ok=True)

    try:
        if container_fps and container_fps > 1:
            clip = core.std.AssumeFPS(clip, fpsnum=int(round(container_fps * 1000)), fpsden=1000)
    except (TypeError, ValueError, vs.Error):
        pass

    src_fps = clip.fps_num / clip.fps_den if (clip.fps_num > 0 and clip.fps_den > 0) else 24.0

    if target_fps is not None:
        if src_fps >= target_fps * 0.9:
            clip.set_output()
            return
        # Limit denominator so rational ratio stays compact for video_player mode.
        ratio = Fraction(target_fps / src_fps).limit_denominator(100)
        if ratio <= 1:
            clip.set_output()
            return
        eff_multi = ratio
    else:
        # 2x mode: avoid doubling already-high-fps (>=50fps) sources.
        if src_fps >= 50.0:
            clip.set_output()
            return
        eff_multi = int(multi)

    # Scene-change detection must run on integer YUV before converting to float RGBH.
    if hasattr(core, 'misc') and hasattr(core.misc, 'SCDetect'):
        try:
            clip = core.misc.SCDetect(clip, threshold=0.15)
        except vs.Error:
            pass

    src_bits = clip.format.bits_per_sample
    src_family = clip.format.color_family
    out_fmt = vs.YUV420P10 if src_bits >= 10 else vs.YUV420P8
    matrix_in = _resolve_matrix_in(clip)
    out_matrix = matrix_in or ('709' if (clip.width >= 1280 or clip.height >= 720) else '170m')

    # For >1080p sources (e.g. 4K), use RIFE v4.6 at scale=0.5 so RTX 3060 Ti stays within VRAM & real-time budget.
    is_uhd = (clip.width * clip.height) > (1920 * 1200)
    if is_uhd:
        eff_model = vsmlrt.RIFEModel.v4_6
        eff_scale = 0.5
        eff_impl = 1
        pad_mult = 64
    else:
        eff_model = model
        eff_scale = 1.0
        eff_impl = 2
        pad_mult = 1

    if src_family != vs.RGB or clip.format.id != vs.RGBH:
        kwargs = {'format': vs.RGBH}
        if matrix_in is not None:
            kwargs['matrix_in_s'] = matrix_in
        clip = clip.resize.Bicubic(**kwargs)

    clip, pad_w, pad_h = _pad_to_multiple(clip, pad_mult)

    # Use dynamic shape profile up to 1920x1920 (covers both 16:9 1080p and 9:16 portrait videos)
    # so one cached TensorRT engine handles common resolutions without recompiling per video.
    if not is_uhd and clip.width <= 1920 and clip.height <= 1920 and clip.width >= 256 and clip.height >= 256:
        backend = vsmlrt.Backend.TRT(
            fp16=True,
            output_format=1,
            use_cuda_graph=True,
            num_streams=2,
            static_shape=False,
            min_shapes=(256, 256),
            opt_shapes=(1920, 1080),
            max_shapes=(1920, 1920),
            heuristic=True,
            builder_optimization_level=2,
            engine_folder=cache_dir,
        )
    else:
        backend = vsmlrt.Backend.TRT(
            fp16=True,
            output_format=1,
            use_cuda_graph=True,
            num_streams=2,
            static_shape=True,
            heuristic=True,
            builder_optimization_level=2,
            engine_folder=cache_dir,
        )

    out = vsmlrt.RIFE(
        clip,
        multi=eff_multi,
        scale=eff_scale,
        model=eff_model,
        backend=backend,
        ensemble=False,
        video_player=True,
        _implementation=eff_impl,
    )

    if pad_w > 0 or pad_h > 0:
        out = core.std.Crop(out, right=pad_w, bottom=pad_h)

    out = out.resize.Bicubic(format=out_fmt, matrix_s=out_matrix)
    out.set_output()
