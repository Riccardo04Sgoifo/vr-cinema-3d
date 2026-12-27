class_name MediaMetadata
extends Node

# Async cached ffprobe metadata prober for VR Cinema 3D.
# - Persistent cache at user://media_metadata_cache.json (keyed by path|mtime|size)
# - Single background Thread queue so browsing folders never stalls VR frames
# - Extracts codec, resolution, duration, and stereoscopic format hints (stereo_mode tags,
#   stereo3d side_data, and pixel aspect heuristic)

signal metadata_ready(path: String, info: Dictionary)

const CACHE_PATH := "user://media_metadata_cache.json"

var _cache: Dictionary = {}
var _queue: Array[String] = []
var _queued_set: Dictionary = {}
var _mutex := Mutex.new()
var _sem := Semaphore.new()
var _thread: Thread = null
var _stopping := false
var _dirty := false
var _save_timer := 0.0
var _ffprobe_ok := false


func _ready() -> void:
	_load_cache()
	_ffprobe_ok = _check_ffprobe()
	if _ffprobe_ok:
		_thread = Thread.new()
		_thread.start(_worker_loop)


func _exit_tree() -> void:
	shutdown()


func shutdown() -> void:
	if _thread and _thread.is_started():
		_mutex.lock()
		_stopping = true
		_mutex.unlock()
		_sem.post()
		_thread.wait_to_finish()
		_thread = null
	if _dirty:
		_save_cache()


func _process(delta: float) -> void:
	if _dirty:
		_save_timer += delta
		if _save_timer >= 2.0:
			_save_timer = 0.0
			_save_cache()


func _check_ffprobe() -> bool:
	var out: Array = []
	var rc := OS.execute("ffprobe", ["-version"], out, false)
	return rc == 0


func _make_key(path: String) -> String:
	var fa := FileAccess.open(path, FileAccess.READ)
	var sz := fa.get_length() if fa else 0
	var mt := FileAccess.get_modified_time(path)
	return "%s|%d|%d" % [path, mt, sz]


func get_cached(path: String) -> Dictionary:
	var key := _make_key(path)
	_mutex.lock()
	var hit: Variant = _cache.get(key, null)
	_mutex.unlock()
	if hit is Dictionary:
		return hit
	return {}


func request_probe(path: String) -> Dictionary:
	var cached := get_cached(path)
	if not cached.is_empty():
		return cached
	if not _ffprobe_ok:
		return {}
	_mutex.lock()
	if not _queued_set.has(path):
		_queued_set[path] = true
		_queue.append(path)
		_sem.post()
	_mutex.unlock()
	return {}


func clear_queue() -> void:
	_mutex.lock()
	_queue.clear()
	_queued_set.clear()
	_mutex.unlock()


func invalidate_paths(paths: Array) -> void:
	_mutex.lock()
	for p in paths:
		var ps := String(p)
		var key := _make_key(ps)
		_cache.erase(key)
		_queued_set.erase(ps)
	_dirty = true
	_mutex.unlock()


func _worker_loop() -> void:
	while true:
		_sem.wait()
		_mutex.lock()
		if _stopping:
			_mutex.unlock()
			break
		if _queue.is_empty():
			_mutex.unlock()
			continue
		var path: String = _queue.pop_front()
		_mutex.unlock()

		var info := _probe_file(path)
		if not info.is_empty():
			var key := _make_key(path)
			_mutex.lock()
			_cache[key] = info
			_queued_set.erase(path)
			_dirty = true
			_mutex.unlock()
			call_deferred("_emit_ready", path, info)
		else:
			_mutex.lock()
			_queued_set.erase(path)
			_mutex.unlock()


func _emit_ready(path: String, info: Dictionary) -> void:
	metadata_ready.emit(path, info)


func _probe_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var out: Array = []
	var args := [
		"-v", "error",
		"-select_streams", "v:0",
		"-show_entries", "format=duration:format_tags=stereo_mode:stream=codec_name,width,height,side_data_list:stream_tags=stereo_mode",
		"-of", "json",
		path,
	]
	var rc := OS.execute("ffprobe", args, out, false)
	if rc != 0 or out.is_empty():
		return {}
	var parsed = JSON.parse_string(String(out[0]))
	if not (parsed is Dictionary):
		return {}

	var codec := ""
	var w := 0
	var h := 0
	var dur := 0.0
	var stereo_tag := ""

	var fmt: Variant = parsed.get("format", {})
	if fmt is Dictionary:
		dur = float(fmt.get("duration", 0.0))
		var ftags: Variant = fmt.get("tags", {})
		if ftags is Dictionary:
			stereo_tag = String(ftags.get("stereo_mode", "")).to_lower()

	var streams: Variant = parsed.get("streams", [])
	if streams is Array and not streams.is_empty() and streams[0] is Dictionary:
		var s: Dictionary = streams[0]
		codec = _pretty_codec(String(s.get("codec_name", "")))
		w = int(s.get("width", 0))
		h = int(s.get("height", 0))
		var stags: Variant = s.get("tags", {})
		if stags is Dictionary and stereo_tag.is_empty():
			stereo_tag = String(stags.get("stereo_mode", "")).to_lower()
		var sdl: Variant = s.get("side_data_list", [])
		if sdl is Array and stereo_tag.is_empty():
			for sd in sdl:
				if sd is Dictionary and String(sd.get("side_data_type", "")).to_lower().contains("stereo"):
					var tp := String(sd.get("type", "")).to_lower()
					if not tp.is_empty():
						stereo_tag = tp
						break

	var res_tag := ""
	if w >= 3600 or h >= 2000:
		res_tag = "4K"
	elif h >= 1000:
		res_tag = "1080p"
	elif h >= 700:
		res_tag = "720p"

	var stereo_info := _interpret_stereo_tag(stereo_tag, w, h, path)
	return {
		"codec": codec,
		"width": w,
		"height": h,
		"duration": dur,
		"res_tag": res_tag,
		"stereo_tag": stereo_tag,
		"stereo_mode": int(stereo_info["mode"]),  # 0=2D, 1=HSBS, 2=FSBS, 3=HOU, 4=FOU, -1=unknown
		"swap_eyes": bool(stereo_info["swap"]),
	}


static func _pretty_codec(c: String) -> String:
	var low := c.to_lower()
	if low == "hevc" or low == "h265":
		return "HEVC"
	if low == "h264" or low == "avc":
		return "H.264"
	if low == "av1":
		return "AV1"
	if low == "vp9":
		return "VP9"
	return c.to_upper()


static func _interpret_stereo_tag(tag: String, w: int, h: int, path: String) -> Dictionary:
	var low := tag.to_lower()
	var fname := path.get_file().to_lower()
	var ratio := (float(w) / float(h)) if h > 0 else 0.0
	var swap := low.contains("right_left") or low.contains("right-left") or low.contains("rl") or low.contains("bottom_top")

	if low.contains("side by side") or low.contains("left_right") or low.contains("right_left") or low.contains("sbs"):
		var is_full := (ratio >= 3.0) or fname.contains("full-sbs") or fname.contains("full_sbs") or fname.contains("fsbs")
		return { "mode": 2 if is_full else 1, "swap": swap }
	if low.contains("top and bottom") or low.contains("top_bottom") or low.contains("bottom_top"):
		var is_full := (h >= 1440 and ratio <= 1.05) or fname.contains("full-ou") or fname.contains("full_ou") or fname.contains("fou")
		return { "mode": 4 if is_full else 3, "swap": swap }

	# Aspect heuristic if no stereo_mode tag exists
	if h > 0:
		if ratio >= 3.0:
			return { "mode": 2, "swap": false }
		if h >= 1440 and ratio <= 1.05:
			return { "mode": 4, "swap": false }

	return { "mode": -1, "swap": false }


func _load_cache() -> void:
	if not FileAccess.file_exists(CACHE_PATH):
		return
	var fa := FileAccess.open(CACHE_PATH, FileAccess.READ)
	if not fa:
		return
	var parsed = JSON.parse_string(fa.get_as_text())
	if parsed is Dictionary:
		_cache = parsed


func _save_cache() -> void:
	_dirty = false
	_mutex.lock()
	var snap := JSON.stringify(_cache)
	_mutex.unlock()
	var fa := FileAccess.open(CACHE_PATH, FileAccess.WRITE)
	if fa:
		fa.store_string(snap)
