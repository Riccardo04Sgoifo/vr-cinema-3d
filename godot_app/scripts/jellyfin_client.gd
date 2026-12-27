class_name JellyfinClient
extends Node

# Async Jellyfin REST API Client + Local Network Auto-Discovery for VR Cinema 3D
# - Auto-discovers LAN Jellyfin servers via UDP port 7359 broadcast + fast local /24 probe on ports 8096/8920
# - Connects to any local/LAN/remote Jellyfin server (URL + Username/Password)
# - Lists user Views (Movies, TV Shows, 3D Libraries) and browses items/seasons/episodes
# - Fetches primary poster images asynchronously
# - Builds full-resolution direct stream URLs for libmpv (zero transcoding loss!)

signal servers_discovered(servers: Array)
signal auth_completed(ok: bool, message: String)
signal libraries_ready(libs: Array)
signal items_ready(parent_id: String, items: Array, error_msg: String)
signal poster_ready(item_id: String, tex: ImageTexture)

const POSTER_DIR := "user://jf_posters"
const CLIENT_HEADER := "MediaBrowser Client=\"VRCinema3D\", Device=\"LinuxVR\", DeviceId=\"vrcinema3d-linux\", Version=\"1.0.0\""

var server_url := ""
var access_token := ""
var user_id := ""
var username := ""

var _http: HTTPRequest
var _poster_http: HTTPRequest
var _req_mode := ""
var _req_parent := ""
var _poster_busy := false
var _cur_poster_id := ""
var _poster_queue: Array[String] = []
var _poster_cache: Dictionary = {}

# Background LAN auto-discovery thread
var _scan_thread: Thread = null
var _scan_running := false
var _scan_stop := false


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(POSTER_DIR)
	_http = HTTPRequest.new()
	_http.timeout = 8.0
	_http.max_redirects = 3
	add_child(_http)
	_http.request_completed.connect(_on_api_completed)

	_poster_http = HTTPRequest.new()
	_poster_http.timeout = 6.0
	_poster_http.max_redirects = 3
	add_child(_poster_http)
	_poster_http.request_completed.connect(_on_poster_completed)


func _exit_tree() -> void:
	shutdown()


func shutdown() -> void:
	_scan_stop = true
	if _scan_thread and _scan_thread.is_started():
		_scan_thread.wait_to_finish()
		_scan_thread = null
	_scan_running = false


func _process(_delta: float) -> void:
	if not _poster_busy and not _poster_queue.is_empty() and is_connected_ok():
		var item_id: String = _poster_queue.pop_front()
		_cur_poster_id = item_id
		var url := "%s/Items/%s/Images/Primary?maxWidth=300&quality=85&api_key=%s" % [server_url, item_id, access_token]
		var rc := _poster_http.request(url, _auth_headers())
		if rc == OK:
			_poster_busy = true


func is_connected_ok() -> bool:
	return not server_url.is_empty() and not access_token.is_empty() and not user_id.is_empty()


func configure_saved(url: String, token: String, uid: String, uname: String) -> void:
	server_url = url.strip_edges().trim_suffix("/")
	access_token = token.strip_edges()
	user_id = uid.strip_edges()
	username = uname.strip_edges()


# ============================================================================
# Local Network Auto-Discovery (UDP 7359 Broadcast + Fast LAN Port 8096/8920 Scan)
# ============================================================================

func scan_lan_servers() -> void:
	if _scan_running:
		return
	if _scan_thread and _scan_thread.is_started():
		_scan_thread.wait_to_finish()
	_scan_stop = false
	_scan_running = true
	_scan_thread = Thread.new()
	_scan_thread.start(_lan_scan_worker)


func _lan_scan_worker() -> void:
	var found_by_url: Dictionary = {}  # url -> { name, url, version }

	# 1. Official Jellyfin UDP auto-discovery broadcast ("who is JellyfinServer?" on port 7359)
	var udp := PacketPeerUDP.new()
	if udp.bind(0) == OK:
		udp.set_broadcast_enabled(true)
		var payload := "who is JellyfinServer?".to_utf8_buffer()
		var bcast_targets: Array[String] = ["255.255.255.255"]
		for prefix in _get_local_ipv4_prefixes():
			bcast_targets.append(prefix + ".255")
		for tgt in bcast_targets:
			udp.set_dest_address(tgt, 7359)
			udp.put_packet(payload)
		var t0 := Time.get_ticks_msec()
		while not _scan_stop and Time.get_ticks_msec() - t0 < 380:
			while udp.get_available_packet_count() > 0:
				var pkt := udp.get_packet().get_string_from_utf8()
				var parsed = JSON.parse_string(pkt)
				if parsed is Dictionary:
					var addr := String(parsed.get("Address", "")).strip_edges().trim_suffix("/")
					var sname := String(parsed.get("Name", "Jellyfin Server"))
					if not addr.is_empty():
						found_by_url[addr] = { "name": sname, "url": addr, "version": "" }
			OS.delay_msec(20)
		udp.close()

	# 2. Fast parallel non-blocking TCP probe on localhost + local /24 subnets (ports 8096 & 8920)
	var candidates: Array[Dictionary] = []  # [{ ip, port }]
	candidates.append({ "ip": "127.0.0.1", "port": 8096 })
	candidates.append({ "ip": "127.0.0.1", "port": 8920 })

	var prefixes := _get_local_ipv4_prefixes()
	for prefix in prefixes:
		for host in range(1, 255):
			var ip := "%s.%d" % [prefix, host]
			candidates.append({ "ip": ip, "port": 8096 })
			candidates.append({ "ip": ip, "port": 8920 })

	var batch_size := 64
	var idx := 0
	while not _scan_stop and idx < candidates.size():
		var batch: Array[Dictionary] = []
		var end_idx := mini(idx + batch_size, candidates.size())
		for i in range(idx, end_idx):
			var c: Dictionary = candidates[i]
			var ip: String = String(c["ip"])
			var port: int = int(c["port"])
			var peer := StreamPeerTCP.new()
			if peer.connect_to_host(ip, port) == OK:
				batch.append({ "ip": ip, "port": port, "peer": peer, "done": false })
		idx = end_idx

		var bt0 := Time.get_ticks_msec()
		while not _scan_stop and Time.get_ticks_msec() - bt0 < 130:
			var any_pending := false
			for item in batch:
				if bool(item["done"]):
					continue
				var peer: StreamPeerTCP = item["peer"]
				peer.poll()
				var st := peer.get_status()
				if st == StreamPeerTCP.STATUS_CONNECTED:
					item["done"] = true
					var info := _probe_jellyfin_public_info(peer, String(item["ip"]), int(item["port"]))
					peer.disconnect_from_host()
					if not info.is_empty():
						var u := String(info["url"])
						if not found_by_url.has(u):
							found_by_url[u] = info
				elif st == StreamPeerTCP.STATUS_ERROR or st == StreamPeerTCP.STATUS_NONE:
					item["done"] = true
					peer.disconnect_from_host()
				else:
					any_pending = true
			if not any_pending:
				break
			OS.delay_msec(10)

		for item in batch:
			if not bool(item["done"]):
				(item["peer"] as StreamPeerTCP).disconnect_from_host()

	var out: Array = []
	for u in found_by_url.keys():
		out.append(found_by_url[u])
	out.sort_custom(func(a, b): return String(a["url"]) < String(b["url"]))
	call_deferred("_on_lan_scan_finished", out)


func _on_lan_scan_finished(servers: Array) -> void:
	if _scan_thread and _scan_thread.is_started():
		_scan_thread.wait_to_finish()
		_scan_thread = null
	_scan_running = false
	servers_discovered.emit(servers)


static func _get_local_ipv4_prefixes() -> Array[String]:
	var prefixes: Array[String] = []
	var seen: Dictionary = {}
	for addr in IP.get_local_addresses():
		if addr.contains(":") or addr.begins_with("127.") or addr.begins_with("169.254."):
			continue
		var parts := addr.split(".")
		if parts.size() != 4:
			continue
		var o1 := int(parts[0])
		var o2 := int(parts[1])
		# Only scan private RFC1918 LAN subnets (skip docker/tailscale/public WAN if huge, cap to 2 LAN subnets)
		var is_priv := (o1 == 192 and o2 == 168) or (o1 == 10) or (o1 == 172 and o2 >= 16 and o2 <= 31)
		if not is_priv:
			continue
		var pref := "%s.%s.%s" % [parts[0], parts[1], parts[2]]
		if not seen.has(pref):
			seen[pref] = true
			prefixes.append(pref)
			if prefixes.size() >= 3:
				break
	return prefixes


static func _probe_jellyfin_public_info(peer: StreamPeerTCP, ip: String, port: int) -> Dictionary:
	# Port 8920 is HTTPS Jellyfin — confirm port open & surface https:// URL directly
	if port == 8920:
		return {
			"name": "Jellyfin HTTPS (%s)" % ip,
			"url": "https://%s:8920" % ip,
			"version": "",
		}
	var req := "GET /System/Info/Public HTTP/1.1\r\nHost: %s:%d\r\nAccept: application/json\r\nConnection: close\r\n\r\n" % [ip, port]
	if peer.put_data(req.to_utf8_buffer()) != OK:
		return {}
	var raw := PackedByteArray()
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 280:
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			break
		var avail := peer.get_available_bytes()
		if avail > 0:
			var res := peer.get_partial_data(avail)
			if res.size() >= 2 and res[0] == OK:
				raw.append_array(res[1])
				if raw.size() > 8192:
					break
		OS.delay_msec(10)
	if raw.is_empty():
		return {}
	var txt := raw.get_string_from_utf8()
	var body_idx := txt.find("\r\n\r\n")
	if body_idx < 0:
		return {}
	var body := txt.substr(body_idx + 4).strip_edges()
	if not body.begins_with("{"):
		return {}
	var parsed = JSON.parse_string(body)
	if parsed is Dictionary and (parsed.has("ServerName") or parsed.has("ProductName") or parsed.has("Id")):
		return {
			"name": String(parsed.get("ServerName", "Jellyfin (%s)" % ip)),
			"url": "http://%s:%d" % [ip, port],
			"version": String(parsed.get("Version", "")),
		}
	return {}


# ============================================================================
# Jellyfin REST API
# ============================================================================

func _auth_headers() -> PackedStringArray:
	var h := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	if access_token.is_empty():
		h.append("X-Emby-Authorization: " + CLIENT_HEADER)
	else:
		h.append("X-Emby-Authorization: %s, Token=\"%s\"" % [CLIENT_HEADER, access_token])
		h.append("X-MediaBrowser-Token: " + access_token)
	return h


func authenticate(url: String, user: String, password: String) -> void:
	var clean_url := url.strip_edges().trim_suffix("/")
	if clean_url.is_empty():
		auth_completed.emit(false, "Enter a Jellyfin server URL (e.g. http://192.168.1.10:8096)")
		return
	if not (clean_url.begins_with("http://") or clean_url.begins_with("https://")):
		clean_url = "http://" + clean_url
	server_url = clean_url
	username = user.strip_edges()
	access_token = ""
	user_id = ""

	_http.cancel_request()
	_req_mode = "auth"
	var body := JSON.stringify({ "Username": username, "Pw": password })
	var rc := _http.request(server_url + "/Users/AuthenticateByName", _auth_headers(), HTTPClient.METHOD_POST, body)
	if rc != OK:
		auth_completed.emit(false, "Failed to start connection to " + server_url)


func fetch_libraries() -> void:
	if not is_connected_ok():
		return
	_http.cancel_request()
	_req_mode = "libraries"
	var url := "%s/Users/%s/Views" % [server_url, user_id]
	_http.request(url, _auth_headers())


func fetch_items(parent_id: String, search_term: String = "") -> void:
	if not is_connected_ok():
		items_ready.emit(parent_id, [], "Not connected to Jellyfin")
		return
	_http.cancel_request()
	_req_mode = "items"
	_req_parent = parent_id
	var q := "ParentId=%s&SortBy=SortName&SortOrder=Ascending&Fields=Overview,ProductionYear,RunTimeTicks,MediaSources,Video3DFormat&Limit=200" % parent_id
	if not search_term.strip_edges().is_empty():
		q = "Recursive=true&IncludeItemTypes=Movie,Episode,Video&SearchTerm=%s&Fields=Overview,ProductionYear,RunTimeTicks,MediaSources,Video3DFormat&Limit=80" % search_term.strip_edges().uri_encode()
	var url := "%s/Users/%s/Items?%s" % [server_url, user_id, q]
	_http.request(url, _auth_headers())


func get_stream_url(item_id: String) -> String:
	return "%s/Videos/%s/stream?static=true&api_key=%s" % [server_url, item_id, access_token]


func get_cached_poster(item_id: String) -> ImageTexture:
	return _poster_cache.get(item_id, null)


func request_poster(item_id: String) -> ImageTexture:
	if _poster_cache.has(item_id):
		return _poster_cache[item_id]
	var fpath := POSTER_DIR.path_join(item_id + ".jpg")
	if FileAccess.file_exists(fpath):
		var im := Image.load_from_file(fpath)
		if im and not im.is_empty():
			var tx := ImageTexture.create_from_image(im)
			_poster_cache[item_id] = tx
			return tx
	if not (item_id in _poster_queue):
		_poster_queue.append(item_id)
	return null


func _on_api_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var mode := _req_mode
	_req_mode = ""
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		var msg := "HTTP %d (result %d)" % [code, result]
		if mode == "auth":
			auth_completed.emit(false, "Login failed: " + msg)
		elif mode == "items":
			items_ready.emit(_req_parent, [], "Request failed: " + msg)
		return

	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		if mode == "auth":
			auth_completed.emit(false, "Invalid JSON from Jellyfin server")
		return

	if mode == "auth":
		access_token = str(parsed.get("AccessToken", ""))
		var uobj: Variant = parsed.get("User", {})
		if uobj is Dictionary:
			user_id = str(uobj.get("Id", ""))
			username = str(uobj.get("Name", username))
		if is_connected_ok():
			auth_completed.emit(true, "Connected as " + username)
			fetch_libraries()
		else:
			auth_completed.emit(false, "Authentication returned no token")
	elif mode == "libraries":
		var out_libs: Array = []
		var arr: Variant = parsed.get("Items", [])
		if arr is Array:
			for it in arr:
				if it is Dictionary:
					out_libs.append({
						"id": str(it.get("Id", "")),
						"name": str(it.get("Name", "Library")),
						"type": str(it.get("CollectionType", "")),
					})
		libraries_ready.emit(out_libs)
	elif mode == "items":
		var out_items: Array = []
		var arr: Variant = parsed.get("Items", [])
		if arr is Array:
			for it in arr:
				if not (it is Dictionary):
					continue
				var item_id := str(it.get("Id", ""))
				var itype := str(it.get("Type", ""))
				var is_folder := bool(it.get("IsFolder", false)) or itype in ["Folder", "Series", "Season", "BoxSet", "CollectionFolder"]
				var ticks := int(it.get("RunTimeTicks", 0))
				var dur_s := float(ticks) / 10000000.0 if ticks > 0 else 0.0
				var year_str := str(int(it["ProductionYear"])) if it.has("ProductionYear") and it["ProductionYear"] != null else ""
				var v3d := str(it.get("Video3DFormat", ""))
				out_items.append({
					"id": item_id,
					"name": str(it.get("Name", "")),
					"type": itype,
					"is_folder": is_folder,
					"year": year_str,
					"duration": dur_s,
					"overview": str(it.get("Overview", "")),
					"video_3d": v3d,
					"stream_url": "" if is_folder else get_stream_url(item_id),
				})
		items_ready.emit(_req_parent, out_items, "")


func _on_poster_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_poster_busy = false
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300 or body.size() < 200:
		return
	var im := Image.new()
	var err := im.load_jpg_from_buffer(body)
	if err != OK:
		err = im.load_png_from_buffer(body)
	if err != OK:
		err = im.load_webp_from_buffer(body)
	if err == OK and not im.is_empty():
		im.save_jpg(POSTER_DIR.path_join(_cur_poster_id + ".jpg"), 0.85)
		var tx := ImageTexture.create_from_image(im)
		_poster_cache[_cur_poster_id] = tx
		poster_ready.emit(_cur_poster_id, tx)
