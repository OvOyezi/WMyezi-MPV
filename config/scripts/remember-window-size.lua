local mp = require('mp')
local msg = require('mp.msg')
local utils = require('mp.utils')

local is_windows = package.config:sub(1, 1) == '\\'
local ffi_ok, ffi = pcall(require, 'ffi')
if not is_windows or not ffi_ok then
    msg.warn('remember-window-size: requires Windows with LuaJIT FFI')
    return
end

ffi.cdef[[
typedef struct { long left; long top; long right; long bottom; } RWS_RECT;
typedef struct { long x; long y; } RWS_POINT;
int IsWindow(void* hWnd);
int IsIconic(void* hWnd);
int IsZoomed(void* hWnd);
int GetWindowRect(void* hWnd, RWS_RECT* lpRect);
int GetClientRect(void* hWnd, RWS_RECT* lpRect);
int ClientToScreen(void* hWnd, RWS_POINT* lpPoint);
int GetSystemMetrics(int nIndex);
]]

local dwmapi_ok, dwmapi = pcall(ffi.load, 'dwmapi')
if dwmapi_ok then
    pcall(ffi.cdef, [[
    long DwmGetWindowAttribute(void* hwnd, unsigned long dwAttribute, void* pvAttribute, unsigned long cbAttribute);
    ]])
end

local DWMWA_EXTENDED_FRAME_BOUNDS = 9
local SM_XVIRTUALSCREEN = 76
local SM_YVIRTUALSCREEN = 77
local SM_CXVIRTUALSCREEN = 78
local SM_CYVIRTUALSCREEN = 79
local MIN_WIDTH = 200
local MIN_HEIGHT = 120
local POLL_INTERVAL_SEC = 0.5

local state_file = mp.command_native({ 'expand-path', '~~/window-state.conf' })
local last_saved = nil
local last_rect = nil
local cached_hwnd = nil

local function get_hwnd()
    local wid = mp.get_property_number('window-id')
    if wid and wid ~= 0 then
        cached_hwnd = ffi.cast('void*', ffi.cast('uintptr_t', wid))
    end
    if cached_hwnd and ffi.C.IsWindow(cached_hwnd) ~= 0 then
        return cached_hwnd
    end
    return nil
end

local function is_valid_rect(x, y, w, h)
    if w < MIN_WIDTH or h < MIN_HEIGHT then return false end
    local vx = ffi.C.GetSystemMetrics(SM_XVIRTUALSCREEN)
    local vy = ffi.C.GetSystemMetrics(SM_YVIRTUALSCREEN)
    local vw = ffi.C.GetSystemMetrics(SM_CXVIRTUALSCREEN)
    local vh = ffi.C.GetSystemMetrics(SM_CYVIRTUALSCREEN)
    if vw <= 0 or vh <= 0 then return true end
    -- Reject off-screen minimized coordinates (e.g. -32000) while allowing partial screen overhang.
    if x + w <= vx + 32 or x >= vx + vw - 32 then return false end
    if y + h <= vy + 32 or y >= vy + vh - 32 then return false end
    return true
end

local function read_normal_window_rect()
    if mp.get_property_bool('fullscreen', false) then return nil end
    if mp.get_property_bool('window-maximized', false) then return nil end
    if mp.get_property_bool('window-minimized', false) then return nil end

    local hwnd = get_hwnd()
    if not hwnd then return nil end
    if ffi.C.IsIconic(hwnd) ~= 0 or ffi.C.IsZoomed(hwnd) ~= 0 then return nil end

    local cr = ffi.new('RWS_RECT')
    if ffi.C.GetClientRect(hwnd, cr) == 0 then return nil end
    local w = tonumber(cr.right - cr.left)
    local h = tonumber(cr.bottom - cr.top)

    -- mpv --geometry=WxH+X+Y uses client WxH and visible window frame top-left (X, Y).
    local x, y
    if dwmapi_ok then
        local frame = ffi.new('RWS_RECT')
        if dwmapi.DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, frame, ffi.sizeof(frame)) == 0 then
            x, y = tonumber(frame.left), tonumber(frame.top)
        end
    end
    if x == nil then
        local pt = ffi.new('RWS_POINT', 0, 0)
        if ffi.C.ClientToScreen(hwnd, pt) == 0 then return nil end
        x, y = tonumber(pt.x), tonumber(pt.y)
    end

    if not is_valid_rect(x, y, w, h) then return nil end
    return { x = x, y = y, w = w, h = h }
end

local function format_geometry(r)
    -- Always prefix X/Y with '+' so negative multi-monitor coordinates format as '+-X', not right-edge '-X'.
    return string.format('%dx%d+%d+%d', r.w, r.h, r.x, r.y)
end

local function write_state(r)
    if not r then return end
    local geom = format_geometry(r)
    if geom == last_saved then return end

    local content = table.concat({
        '# Auto-saved by remember-window-size.lua',
        'autofit=',
        'geometry=' .. geom,
        '',
    }, '\n')

    local tmp = state_file .. '.tmp'
    local f, err = io.open(tmp, 'wb')
    if not f then
        msg.error('remember-window-size: failed to open temp file: ' .. tostring(err))
        return
    end
    f:write(content)
    f:close()

    os.remove(state_file)
    local ok, rerr = os.rename(tmp, state_file)
    if not ok then
        os.remove(tmp)
        msg.error('remember-window-size: failed to save state: ' .. tostring(rerr))
        return
    end
    last_saved = geom
end

local function capture_and_save()
    local r = read_normal_window_rect()
    if r then
        last_rect = r
        write_state(r)
    end
end

-- Seed last_saved from existing file so we avoid redundant disk writes when unchanged.
local existing = io.open(state_file, 'rb')
if existing then
    local text = existing:read('*a') or ''
    existing:close()
    last_saved = text:match('geometry=([^\r\n]+)')
end

mp.observe_property('osd-width', 'number', capture_and_save)
mp.observe_property('osd-height', 'number', capture_and_save)
mp.add_periodic_timer(POLL_INTERVAL_SEC, capture_and_save)

mp.register_event('shutdown', function()
    local r = read_normal_window_rect() or last_rect
    write_state(r)
end)
