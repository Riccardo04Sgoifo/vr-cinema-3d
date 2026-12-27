class_name YouTubeClient
extends Node

# Async YouTube search & thumbnail fetcher powered by local yt-dlp (zero API key!).
# Plays any YouTube URL directly in libmpv (ytdl=yes).

signal search_results_ready(query: String, results: Array, error_msg: String)
signal thumbnail_ready(video_id: String, tex: ImageTexture)

const THUMB_DIR := "user://yt_thumbs"

var _thread: Thread = null
var _busy := false
var _thumb_queue: Array[Dictionary] = []  # [{ id, url }]
var _thumb_cache: Dictionary = {}  # id -> ImageTexture
var _http: HTTPRequest
var _http_busy := false
var _cur_thumb_id := ""


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(THUMB_DIR)
	_http = HTTPRequest.new()
	_http.timeout = 6.0
	_http.max_redirects = 3
	add_child(_http)
	_http.request_completed.connect(_on_thumb_completed)


func _exit_tree() -> void:
	shutdown()


func shutdown() -> void:
	if _thread and _thread.is_started():
		_thread.wait_to_finish()
		_thread = null
	_busy = false


func _process(_delta: float) -> void:
	if not _http_busy and not _thumb_queue.is_empty():
		var item: Dictionary = _thumb_queue.pop_front()
		_cur_thumb_id = String(item["id"])
		var url := String(item["url"])
		if url.is_empty():
			return
		var rc := _http.request(url, ["User-Agent: VRCinema3D/1.0"])
		if rc == OK:
			_http_busy = true


func is_available() -> bool:
	var out: Array = []
	return OS.execute("yt-dlp", ["--version"], out, false) == 0


func search(query: String, limit: int = 12) -> void:
	var q := query.strip_edges()
	if q.is_empty():
		return
	if _busy:
		return
	if _thread and _thread.is_started():
		_thread.wait_to_finish()
	_busy = true
	_thumb_queue.clear()
	_thread = Thread.new()
	_thread.start(_search_worker.bind(q, limit))


func _search_worker(query: String, limit: int) -> void:
	var out: Array = []
	var target := query
	if not (query.begins_with("http://") or query.begins_with("https://")):
		target = "ytsearch%d:%s" % [limit, query]
	var args := [
		"--flat-playlist",
		"--dump-json",
		"--no-warnings",
		"--skip-download",
		target,
	]
	var rc := OS.execute("yt-dlp", args, out, true)
	var results: Array = []
	var err_msg := ""
	if rc != 0 or out.is_empty():
		err_msg = "yt-dlp search failed (check internet or install yt-dlp)"
	else:
		var raw := String(out[0])
		for line in raw.split("\n", false):
			var trimmed := line.strip_edges()
			if not trimmed.begins_with("{"):
				continue
			var parsed = JSON.parse_string(trimmed)
			if not (parsed is Dictionary):
				continue
			var vid := str(parsed.get("id", ""))
			var title := str(parsed.get("title", ""))
			if vid.is_empty() or title.is_empty():
				continue
			var url := str(parsed.get("url", ""))
			if not url.begins_with("http"):
				url = "https://www.youtube.com/watch?v=" + vid
			var dur_f := float(parsed.get("duration", 0.0)) if parsed.get("duration") != null else 0.0
			var channel := str(parsed.get("channel", parsed.get("uploader", "")))
			var thumb := "https://i.ytimg.com/vi/%s/mqdefault.jpg" % vid
			results.append({
				"id": vid,
				"title": title,
				"url": url,
				"channel": channel,
				"duration": dur_f,
				"thumb_url": thumb,
			})
	call_deferred("_finish_search", query, results, err_msg)


func _finish_search(query: String, results: Array, err_msg: String) -> void:
	if _thread and _thread.is_started():
		_thread.wait_to_finish()
		_thread = null
	_busy = false
	for r in results:
		if r is Dictionary:
			var vid := String(r["id"])
			if not _thumb_cache.has(vid):
				var cached_file := THUMB_DIR.path_join(vid + ".jpg")
				if FileAccess.file_exists(cached_file):
					var im := Image.load_from_file(cached_file)
					if im and not im.is_empty():
						_thumb_cache[vid] = ImageTexture.create_from_image(im)
						continue
				_thumb_queue.append({ "id": vid, "url": String(r["thumb_url"]) })
	search_results_ready.emit(query, results, err_msg)


func get_cached_thumb(video_id: String) -> ImageTexture:
	return _thumb_cache.get(video_id, null)


func _on_thumb_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_http_busy = false
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300 or body.size() < 200:
		return
	var im := Image.new()
	var err := im.load_jpg_from_buffer(body)
	if err != OK:
		err = im.load_webp_from_buffer(body)
	if err != OK:
		err = im.load_png_from_buffer(body)
	if err == OK and not im.is_empty():
		var out_path := THUMB_DIR.path_join(_cur_thumb_id + ".jpg")
		im.save_jpg(out_path, 0.85)
		var tex := ImageTexture.create_from_image(im)
		_thumb_cache[_cur_thumb_id] = tex
		thumbnail_ready.emit(_cur_thumb_id, tex)
