class_name PlaybackKeepAwake
extends RefCounted

# Cross-runtime Linux VR & desktop playback-only keep-awake manager.
# Prevents OS display sleep, desktop idle suspend, and SteamVR HMD standby ONLY
# while media is actively playing, and restores normal sleep immediately on
# pause, stop, clean exit, or unexpected crash (via pipe-EOF watchdog cleanup).

var _active := false
var _xr_active := false

# Layer 2: pipe-bound systemd-inhibit lock (automatically releases on EOF/crash)
var _inhibit_pid: int = -1
var _inhibit_stdio: FileAccess = null

# Layer 3 + 4: single crash-safe persistent watchdog holding:
#   - DBus org.freedesktop.ScreenSaver.Inhibit (KDE PowerDevil / GNOME / XFCE, even when minimized)
#   - SteamVR IVRSettings_003 (power.turnOffScreensTimeout & pauseCompositorOnStandby when in VR)
var _wd_pid: int = -1
var _wd_stdio: FileAccess = null
var _wd_tried_start := false

const _KEEP_AWAKE_WATCHDOG_PY := """
import ctypes, json, os, sys

# --- Optional DBus org.freedesktop.ScreenSaver inhibitor (zero external Python deps) ---
class DBusScreenSaver:
    def __init__(self):
        self.lib = None
        self.conn = None
        self.cookie = 0
        try:
            lib = ctypes.CDLL("libdbus-1.so.3")
            lib.dbus_bus_get.argtypes = [ctypes.c_int, ctypes.c_void_p]
            lib.dbus_bus_get.restype = ctypes.c_void_p
            lib.dbus_message_new_method_call.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_char_p]
            lib.dbus_message_new_method_call.restype = ctypes.c_void_p
            lib.dbus_message_unref.argtypes = [ctypes.c_void_p]
            lib.dbus_message_unref.restype = None
            lib.dbus_connection_send_with_reply_and_block.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
            lib.dbus_connection_send_with_reply_and_block.restype = ctypes.c_void_p
            lib.dbus_message_iter_init_append.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
            lib.dbus_message_iter_append_basic.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
            lib.dbus_message_iter_init.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
            lib.dbus_message_iter_init.restype = ctypes.c_int
            lib.dbus_message_iter_get_arg_type.argtypes = [ctypes.c_void_p]
            lib.dbus_message_iter_get_arg_type.restype = ctypes.c_int
            lib.dbus_message_iter_get_basic.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
            conn = lib.dbus_bus_get(0, None) # DBUS_BUS_SESSION = 0
            if conn:
                self.lib = lib
                self.conn = conn
        except Exception:
            pass

    def inhibit(self):
        if not self.conn or self.cookie:
            return
        try:
            msg = self.lib.dbus_message_new_method_call(
                b"org.freedesktop.ScreenSaver",
                b"/org/freedesktop/ScreenSaver",
                b"org.freedesktop.ScreenSaver",
                b"Inhibit",
            )
            if not msg:
                return
            it = ctypes.create_string_buffer(128)
            self.lib.dbus_message_iter_init_append(msg, it)
            app = ctypes.c_char_p(b"VR Cinema 3D")
            reason = ctypes.c_char_p(b"Playing video")
            self.lib.dbus_message_iter_append_basic(it, ord("s"), ctypes.byref(app))
            self.lib.dbus_message_iter_append_basic(it, ord("s"), ctypes.byref(reason))
            reply = self.lib.dbus_connection_send_with_reply_and_block(self.conn, msg, 1500, None)
            self.lib.dbus_message_unref(msg)
            if reply:
                rit = ctypes.create_string_buffer(128)
                if self.lib.dbus_message_iter_init(reply, rit):
                    if self.lib.dbus_message_iter_get_arg_type(rit) == ord("u"):
                        c = ctypes.c_uint32(0)
                        self.lib.dbus_message_iter_get_basic(rit, ctypes.byref(c))
                        self.cookie = int(c.value)
                self.lib.dbus_message_unref(reply)
        except Exception:
            pass

    def uninhibit(self):
        if not self.conn or not self.cookie:
            return
        try:
            msg = self.lib.dbus_message_new_method_call(
                b"org.freedesktop.ScreenSaver",
                b"/org/freedesktop/ScreenSaver",
                b"org.freedesktop.ScreenSaver",
                b"UnInhibit",
            )
            if msg:
                it = ctypes.create_string_buffer(128)
                self.lib.dbus_message_iter_init_append(msg, it)
                c = ctypes.c_uint32(self.cookie)
                self.lib.dbus_message_iter_append_basic(it, ord("u"), ctypes.byref(c))
                reply = self.lib.dbus_connection_send_with_reply_and_block(self.conn, msg, 1500, None)
                self.lib.dbus_message_unref(msg)
                if reply:
                    self.lib.dbus_message_unref(reply)
        except Exception:
            pass
        self.cookie = 0


# --- Optional SteamVR IVRSettings_003 standby inhibitor (only when xr_mode=1) ---
class VR_IVRSettings_FnTable(ctypes.Structure):
    _fields_ = [
        ("GetSettingsErrorNameFromEnum", ctypes.CFUNCTYPE(ctypes.c_char_p, ctypes.c_int32)),
        ("SetBool", ctypes.CFUNCTYPE(None, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_bool, ctypes.POINTER(ctypes.c_int32))),
        ("SetInt32", ctypes.CFUNCTYPE(None, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int32, ctypes.POINTER(ctypes.c_int32))),
        ("SetFloat", ctypes.CFUNCTYPE(None, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_float, ctypes.POINTER(ctypes.c_int32))),
        ("SetString", ctypes.CFUNCTYPE(None, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_char_p, ctypes.POINTER(ctypes.c_int32))),
        ("GetBool", ctypes.CFUNCTYPE(ctypes.c_bool, ctypes.c_char_p, ctypes.c_char_p, ctypes.POINTER(ctypes.c_int32))),
        ("GetInt32", ctypes.CFUNCTYPE(ctypes.c_int32, ctypes.c_char_p, ctypes.c_char_p, ctypes.POINTER(ctypes.c_int32))),
        ("GetFloat", ctypes.CFUNCTYPE(ctypes.c_float, ctypes.c_char_p, ctypes.c_char_p, ctypes.POINTER(ctypes.c_int32))),
        ("GetString", ctypes.CFUNCTYPE(None, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint32, ctypes.POINTER(ctypes.c_int32))),
        ("RemoveSection", ctypes.CFUNCTYPE(None, ctypes.c_char_p, ctypes.POINTER(ctypes.c_int32))),
        ("RemoveKeyInSection", ctypes.CFUNCTYPE(None, ctypes.c_char_p, ctypes.c_char_p, ctypes.POINTER(ctypes.c_int32))),
    ]

def find_openvr():
    cands = []
    for env_p in [
        os.environ.get("XR_RUNTIME_JSON", ""),
        os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "openxr/1/active_runtime.json"),
        "/etc/xdg/openxr/1/active_runtime.json",
    ]:
        if env_p and os.path.isfile(env_p):
            try:
                with open(env_p, "r", encoding="utf-8") as f:
                    data = json.load(f)
                lp = data.get("runtime", {}).get("library_path", "")
                if lp:
                    cands.append(os.path.join(os.path.dirname(lp), "libopenvr_api.so"))
            except Exception:
                pass
    cands.extend([
        os.path.expanduser("~/.local/share/Steam/steamapps/common/SteamVR/bin/linux64/libopenvr_api.so"),
        os.path.expanduser("~/.steam/steam/steamapps/common/SteamVR/bin/linux64/libopenvr_api.so"),
        os.path.expanduser("~/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/SteamVR/bin/linux64/libopenvr_api.so"),
    ])
    for p in cands:
        if p and os.path.isfile(p):
            return p
    return ""

class SteamVRStandbyGuard:
    def __init__(self, enabled):
        self.lib = None
        self.inhibited = False
        self.saved_timeout = None
        self.saved_pause_standby = None
        if not enabled:
            return
        lp = find_openvr()
        if not lp:
            return
        try:
            lib = ctypes.CDLL(lp)
            lib.VR_InitInternal.argtypes = [ctypes.POINTER(ctypes.c_int32), ctypes.c_int32]
            lib.VR_InitInternal.restype = ctypes.c_void_p
            lib.VR_ShutdownInternal.argtypes = []
            lib.VR_ShutdownInternal.restype = None
            lib.VR_GetGenericInterface.argtypes = [ctypes.c_char_p, ctypes.POINTER(ctypes.c_int32)]
            lib.VR_GetGenericInterface.restype = ctypes.c_void_p
            self.lib = lib
        except Exception:
            self.lib = None

    def _with_settings(self, fn):
        if not self.lib:
            return False
        err = ctypes.c_int32(0)
        self.lib.VR_InitInternal(ctypes.byref(err), 3) # VRApplication_Background
        if err.value != 0:
            return False
        try:
            ptr = self.lib.VR_GetGenericInterface(b"FnTable:IVRSettings_003", ctypes.byref(err))
            if not ptr or err.value != 0:
                return False
            tbl = ctypes.cast(ptr, ctypes.POINTER(VR_IVRSettings_FnTable)).contents
            fn(tbl)
            return True
        finally:
            self.lib.VR_ShutdownInternal()

    def inhibit(self):
        if not self.lib or self.inhibited:
            return
        def _do(tbl):
            se = ctypes.c_int32(0)
            cur_t = tbl.GetFloat(b"power", b"turnOffScreensTimeout", ctypes.byref(se))
            se2 = ctypes.c_int32(0)
            cur_p = tbl.GetBool(b"power", b"pauseCompositorOnStandby", ctypes.byref(se2))
            if self.saved_timeout is None:
                self.saved_timeout = cur_t if (se.value == 0 and cur_t < 80000.0) else 5.0
            if self.saved_pause_standby is None:
                self.saved_pause_standby = cur_p if se2.value == 0 else True
            se.value = 0
            tbl.SetFloat(b"power", b"turnOffScreensTimeout", 86400.0, ctypes.byref(se))
            se2.value = 0
            tbl.SetBool(b"power", b"pauseCompositorOnStandby", False, ctypes.byref(se2))
            self.inhibited = True
        try:
            self._with_settings(_do)
        except Exception:
            pass

    def restore(self):
        if not self.lib or not self.inhibited:
            return
        t_val = 5.0 if self.saved_timeout is None else float(self.saved_timeout)
        p_val = True if self.saved_pause_standby is None else bool(self.saved_pause_standby)
        def _do(tbl):
            se = ctypes.c_int32(0)
            tbl.SetFloat(b"power", b"turnOffScreensTimeout", t_val, ctypes.byref(se))
            se2 = ctypes.c_int32(0)
            tbl.SetBool(b"power", b"pauseCompositorOnStandby", p_val, ctypes.byref(se2))
        try:
            self._with_settings(_do)
        except Exception:
            pass
        self.inhibited = False
        self.saved_timeout = None
        self.saved_pause_standby = None


xr_enabled = (len(sys.argv) > 1 and sys.argv[1] == "1")
dbus_ss = DBusScreenSaver()
svr = SteamVRStandbyGuard(xr_enabled)

try:
    for line in sys.stdin:
        cmd = line.strip()
        if cmd == "1":
            dbus_ss.inhibit()
            svr.inhibit()
        elif cmd == "0":
            dbus_ss.uninhibit()
            svr.restore()
        elif cmd == "q":
            break
finally:
    dbus_ss.uninhibit()
    svr.restore()
"""


func set_xr_active(xr: bool) -> void:
	_xr_active = xr


func set_active(playing: bool) -> void:
	if playing == _active:
		return
	_active = playing

	# Layer 1: Native Godot Wayland (zwp_idle_inhibit_v1) / X11 screensaver & DPMS
	DisplayServer.screen_set_keep_on(_active)

	# Layer 2: Pipe-bound systemd-inhibit idle/sleep lock (Arch/Ubuntu/Fedora/SteamOS)
	if _active:
		_start_systemd_inhibit()
	else:
		_stop_systemd_inhibit()

	# Layer 3 + 4: Out-of-process DBus ScreenSaver + SteamVR IVRSettings_003 watchdog
	if _active:
		_ensure_watchdog()
		_send_watchdog_cmd("1")
	else:
		_send_watchdog_cmd("0")


func shutdown() -> void:
	if _active:
		set_active(false)
	DisplayServer.screen_set_keep_on(false)
	_stop_systemd_inhibit()
	if _wd_stdio != null:
		_wd_stdio.store_string("q\n")
		_wd_stdio.flush()
		_wd_stdio.close()
		_wd_stdio = null
	_wd_pid = -1


func _start_systemd_inhibit() -> void:
	if _inhibit_pid > 0:
		return
	var info := OS.execute_with_pipe(
		"systemd-inhibit",
		PackedStringArray([
			"--what=idle:sleep",
			"--who=VR Cinema 3D",
			"--why=Playing video",
			"--mode=block",
			"cat",
		]),
		false
	)
	if info.has("pid") and int(info["pid"]) > 0:
		_inhibit_pid = int(info["pid"])
		_inhibit_stdio = info.get("stdio", null)


func _stop_systemd_inhibit() -> void:
	if _inhibit_stdio != null:
		_inhibit_stdio.close()
		_inhibit_stdio = null
	if _inhibit_pid > 0:
		if OS.is_process_running(_inhibit_pid):
			OS.kill(_inhibit_pid)
		_inhibit_pid = -1


func _ensure_watchdog() -> void:
	if _wd_pid > 0 and OS.is_process_running(_wd_pid):
		return
	if _wd_tried_start and _wd_pid <= 0:
		return
	_wd_tried_start = true
	var use_steamvr := _xr_active and _is_steamvr_running()
	var info := OS.execute_with_pipe(
		"python3",
		PackedStringArray(["-u", "-c", _KEEP_AWAKE_WATCHDOG_PY, "1" if use_steamvr else "0"]),
		false
	)
	if info.has("pid") and int(info["pid"]) > 0:
		_wd_pid = int(info["pid"])
		_wd_stdio = info.get("stdio", null)


func _send_watchdog_cmd(cmd: String) -> void:
	if _wd_stdio == null or _wd_pid <= 0:
		return
	if not OS.is_process_running(_wd_pid):
		_wd_stdio = null
		_wd_pid = -1
		return
	_wd_stdio.store_string(cmd + "\n")
	_wd_stdio.flush()


func _is_steamvr_running() -> bool:
	var out := []
	var rc := OS.execute("pgrep", PackedStringArray(["-x", "vrserver"]), out)
	return rc == 0
