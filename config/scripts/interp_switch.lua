-- 统一插帧/补帧控制器（内置时间轴混合 / RIFE TensorRT / Open-SVPflow）
-- 所有模式严格互斥：任意时刻至多生效一种插帧方案，切换时自动清理旧滤镜并管理回拷硬解。

local mp = require('mp')
local msg = require('mp.msg')

local MODES = {
    close = {
        key = 'close',
        kind = 'off',
        name = '关闭',
    },
    movie = {
        key = 'movie',
        kind = 'builtin',
        name = '内置 · 电影模式',
        tscale = 'oversample',
        blur = 0.0,
    },
    anime = {
        key = 'anime',
        kind = 'builtin',
        name = '内置 · 动漫模式',
        tscale = 'sphinx',
        blur = 0.65,
    },
    resample = {
        key = 'resample',
        kind = 'builtin',
        name = '内置 · 极致丝滑',
        tscale = 'bicubic',
        blur = -0.40,
    },
    ['rife-2x'] = {
        key = 'rife-2x',
        kind = 'vs',
        name = 'RIFE Lite · 2× 补帧（推荐）',
        vpy = '~~/vs/rife-2x.vpy',
        buffered_frames = 4,
        concurrent_frames = 2,
    },
    ['rife-60'] = {
        key = 'rife-60',
        kind = 'vs',
        name = 'RIFE Lite · 60fps',
        vpy = '~~/vs/rife-60fps.vpy',
        buffered_frames = 4,
        concurrent_frames = 2,
    },
    ['rife-hq-2x'] = {
        key = 'rife-hq-2x',
        kind = 'vs',
        name = 'RIFE 高画质 · 2× 补帧',
        vpy = '~~/vs/rife-hq-2x.vpy',
        buffered_frames = 4,
        concurrent_frames = 2,
    },
    ['svp-lq'] = {
        key = 'svp-lq',
        kind = 'vs',
        name = 'Open-SVP · 60fps 轻量',
        vpy = '~~/vs/open-svpflow-lq.vpy',
        buffered_frames = 4,
        concurrent_frames = 4,
    },
    ['svp-mq'] = {
        key = 'svp-mq',
        kind = 'vs',
        name = 'Open-SVP · 60fps 均衡',
        vpy = '~~/vs/open-svpflow-mq.vpy',
        buffered_frames = 4,
        concurrent_frames = 4,
    },
    ['svp-hq'] = {
        key = 'svp-hq',
        kind = 'vs',
        name = 'Open-SVP · 60fps 高画质',
        vpy = '~~/vs/open-svpflow-hq.vpy',
        buffered_frames = 4,
        concurrent_frames = 4,
    },
    ['svp-120'] = {
        key = 'svp-120',
        kind = 'vs',
        name = 'Open-SVP · 120fps 高画质',
        vpy = '~~/vs/open-svpflow-120fps.vpy',
        buffered_frames = 4,
        concurrent_frames = 4,
    },
}

local BUILTIN_CYCLE = { 'close', 'movie', 'anime', 'resample' }
local VS_LABEL = 'vs_interp'

local current_key = 'close'
local saved_hwdec = nil
local switching_vf = false

mp.set_property_native('user-data/interp-mode', current_key)

local function current_hwdec_string()
    local val = mp.get_property_native('hwdec')
    if type(val) == 'table' then
        return val[1] or 'no'
    end
    return tostring(val or 'no')
end

local function is_copy_compatible_hwdec(hw)
    if hw == '' or hw == 'no' then return true end
    return hw:find('copy', 1, true) ~= nil
end

local function ensure_copy_hwdec()
    local hw = current_hwdec_string()
    if is_copy_compatible_hwdec(hw) then return end
    if saved_hwdec == nil then
        saved_hwdec = hw
    end
    mp.set_property('hwdec', 'auto-copy-safe')
end

local function restore_hwdec()
    if saved_hwdec ~= nil then
        mp.set_property('hwdec', saved_hwdec)
        saved_hwdec = nil
    end
end

local function has_vs_interp_filter(vf_list)
    for _, entry in ipairs(vf_list or {}) do
        if entry.label == VS_LABEL then
            return true
        end
    end
    return false
end

-- Remove @vs_interp and any stray vapoursynth filter so two VFI engines can never coexist.
local function clear_all_vs_filters()
    mp.commandv('no-osd', 'vf', 'remove', '@' .. VS_LABEL)
    local vf_list = mp.get_property_native('vf') or {}
    for _, entry in ipairs(vf_list) do
        if entry.name == 'vapoursynth' then
            if entry.label and entry.label ~= '' then
                mp.commandv('no-osd', 'vf', 'remove', '@' .. entry.label)
            else
                mp.commandv('no-osd', 'vf', 'remove', 'vapoursynth')
            end
        end
    end
end

local function set_mode_state(key)
    current_key = key
    mp.set_property_native('user-data/interp-mode', key)
end

local function apply_mode(key)
    local mode = MODES[key]
    if not mode then
        msg.warn('interp_switch: unknown mode: ' .. tostring(key))
        return
    end

    switching_vf = true
    clear_all_vs_filters()

    if mode.kind == 'off' then
        mp.set_property('interpolation', 'no')
        mp.set_property('tscale', 'oversample')
        mp.set_property('tscale-blur', 0.0)
        mp.set_property('video-sync', 'audio')
        restore_hwdec()
        set_mode_state('close')
        switching_vf = false
        mp.osd_message('插帧模式：关闭', 2)
        return
    end

    if mode.kind == 'builtin' then
        restore_hwdec()
        mp.set_property('interpolation', 'yes')
        mp.set_property('tscale', mode.tscale)
        mp.set_property('tscale-blur', mode.blur)
        mp.set_property('video-sync', 'display-resample')
        set_mode_state(mode.key)
        switching_vf = false
        mp.osd_message('插帧模式：' .. mode.name, 2)
        return
    end

    -- VapourSynth mode (RIFE / Open-SVPflow): strictly mutually exclusive with built-in & other VS engines.
    mp.set_property('interpolation', 'no')
    mp.set_property('video-sync', 'audio')
    ensure_copy_hwdec()

    local filter_spec = string.format(
        '@%s:vapoursynth=file=%q:buffered-frames=%d:concurrent-frames=%d',
        VS_LABEL,
        mode.vpy,
        mode.buffered_frames or 4,
        mode.concurrent_frames or 4
    )

    -- Show notice before potentially slow first-time TensorRT engine compilation.
    if mode.key:sub(1, 5) == 'rife-' then
        mp.osd_message('正在启动 ' .. mode.name .. '（首次该分辨率需编译 TensorRT 引擎，请稍候）...', 3)
    end

    local ok = mp.commandv('no-osd', 'vf', 'add', filter_spec)
    local vf_after = mp.get_property_native('vf') or {}
    if not ok or not has_vs_interp_filter(vf_after) then
        restore_hwdec()
        set_mode_state('close')
        switching_vf = false
        mp.osd_message('插帧启动失败：' .. mode.name .. '（请查看控制台日志）', 4)
        return
    end

    set_mode_state(mode.key)
    switching_vf = false
    mp.osd_message('插帧模式：' .. mode.name, 2.5)
end

local function cycle_builtin()
    local next_idx = 2
    for i, k in ipairs(BUILTIN_CYCLE) do
        if k == current_key then
            next_idx = (i % #BUILTIN_CYCLE) + 1
            break
        end
    end
    apply_mode(BUILTIN_CYCLE[next_idx])
end

-- Keep menu checkmark truthful if user externally runs `vf clr ""` or filter drops on error.
mp.observe_property('vf', 'native', function(_, val)
    if switching_vf then return end
    local mode = MODES[current_key]
    if mode and mode.kind == 'vs' and not has_vs_interp_filter(val) then
        restore_hwdec()
        set_mode_state('close')
    end
end)

mp.register_script_message('cycle_interp', cycle_builtin)
for key, _ in pairs(MODES) do
    mp.register_script_message('cycle_interp/' .. key, function()
        apply_mode(key)
    end)
end
