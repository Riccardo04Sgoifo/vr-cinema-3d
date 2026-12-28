class_name JellyfinClient
extends Node

# Async Jellyfin REST API Client (Jellyfin 10.9 - 12.x+) + Local/Tailscale Auto-Discovery + OS Keyring
# Security guarantees:
# - Passwords are NEVER stored anywhere (sent once to /Users/AuthenticateByName and discarded immediately).
# - Session AccessTokens are stored ONLY in the encrypted OS keyring (secret-tool via stdin pipe,
#   never in argv or plaintext JSON). If no keyring daemon is available, tokens remain in RAM for the session only.
# - Stream URLs and poster requests authenticate via HTTP Authorization headers (never ?api_key= in URLs/logs).
# - Supports password-free VR login via Jellyfin Quick Connect!

signal servers_discovered(servers: Array)
signal auth_completed(ok: bool, message: String)
signal quick_connect_updated(active: bool, code: String, message: String)
signal libraries_ready(libs: Array)
signal items_ready(parent_id: String, items: Array, error_msg: String)
signal poster_ready(item_id: String, tex: ImageTexture)

const POSTER_DIR := "user://jf_posters"
const CLIENT_HEADER := "MediaBrowser Client=\"VRCinema3D\", Device=\"LinuxVR\", DeviceId=\"vrcinema3d-linux\", Version=\"1.0.0\""

static func _find_executable(bin_name: String) -> String:
	for dir_p in OS.get_environment("PATH").split(":", false):
		var cand := dir_p.path_join(bin_name)
		if FileAccess.file_exists(cand):
			return cand
	for fallback in ["/usr/bin/" + bin_name, "/usr/local/bin/" + bin_name]:
		if FileAccess.file_exists(fallback):
			return fallback
	return ""

var server_url := ""
var access_token := ""
var user_id := ""
var username := ""

var _http: HTTPRequest
var _poster_http: HTTPRequest
var _qc_http: HTTPRequest
var _req_mode := ""
var _req_parent := ""
var _poster_busy := false
var _cur_poster_id := ""
var _poster_queue: Array[String] = []
var _poster_cache: Dictionary = {}

# Quick Connect state
var _qc_active := false
var _qc_secret := ""
var _qc_code := ""
var _qc_poll_timer := 0.0
var _qc_busy := false
var _qc_mode := ""

# Background LAN/Tailscale auto-discovery thread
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

	_qc_http = HTTPRequest.new()
	_qc_http.timeout = 6.0
	_qc_http.max_redirects = 3
	add_child(_qc_http)
	_qc_http.request_completed.connect(_on_qc_completed)


func _exit_tree() -> void:
	shutdown()


func shutdown() -> void:
	cancel_quick_connect()
	_scan_stop = true
	if _scan_thread and _scan_thread.is_started():
		_scan_thread.wait_to_finish()
		_scan_thread = null
	_scan_running = false


func _process(delta: float) -> void:
	if not _poster_busy and not _poster_queue.is_empty() and is_connected_ok():
		var item_id: String = _poster_queue.pop_front()
		_cur_poster_id = item_id
		var url := "%s/Items/%s/Images/Primary?maxWidth=300&quality=85" % [server_url, item_id]
		_apply_tls_for_url(_poster_http, server_url)
		var rc := _poster_http.request(url, _auth_headers())
		if rc == OK:
			_poster_busy = true

	if _qc_active and not _qc_busy and not _qc_secret.is_empty():
		_qc_poll_timer += delta
		if _qc_poll_timer >= 2.0:
			_qc_poll_timer = 0.0
			_poll_quick_connect()


func is_connected_ok() -> bool:
	return not server_url.is_empty() and not access_token.is_empty() and not user_id.is_empty()


func configure_saved_secure(url: String, uid: String, uname: String) -> void:
	server_url = normalize_server_url(url)
	user_id = uid.strip_edges()
	username = uname.strip_edges()
	access_token = ""
	if not server_url.is_empty() and not username.is_empty():
		access_token = _keyring_lookup(server_url, username)


static func normalize_server_url(raw: String) -> String:
	var s := raw.strip_edges().trim_suffix("/")
	if s.is_empty():
		return ""
	var has_scheme := s.begins_with("http://") or s.begins_with("https://")
	if not has_scheme:
		s = "http://" + s
	# If user typed a bare IP/host with no port (e.g. 192.168.1.10), default to Jellyfin's 8096
	var after_scheme := s.substr(s.find("://") + 3)
	var host_part := after_scheme.split("/")[0]
	if not host_part.contains(":") and not host_part.is_empty():
		var is_ip := host_part.split(".").size() == 4
		if is_ip or host_part == "localhost":
			var rest := after_scheme.substr(host_part.length())
			s = s.substr(0, s.find("://") + 3) + host_part + ":8096" + rest
	return s


static func _is_private_host_url(url: String) -> bool:
	var idx := url.find("://")
	var rest := url.substr(idx + 3) if idx >= 0 else url
	var host := rest.split("/")[0].split(":")[0]
	return (
		host == "localhost"
		or host.begins_with("127.")
		or host.begins_with("192.168.")
		or host.begins_with("10.")
		or host.begins_with("100.")
		or host.begins_with("172.")
		or host.ends_with(".local")
	)


static func _apply_tls_for_url(req: HTTPRequest, url: String) -> void:
	if url.begins_with("https://") and _is_private_host_url(url):
		req.set_tls_options(TLSOptions.client_unsafe())
	else:
		req.set_tls_options(TLSOptions.client())


# ============================================================================
# Encrypted OS Keyring Storage (freedesktop Secret Service via secret-tool)
# Token is ONLY piped via stdin — NEVER passed in CLI arguments or written to JSON!
# ============================================================================

func save_session_to_keyring() -> bool:
	if server_url.is_empty() or username.is_empty() or access_token.is_empty():
		return false
	var st_bin := _find_executable("secret-tool")
	if st_bin.is_empty():
		return false
	var pipe := OS.execute_with_pipe(st_bin, [
		"store",
		"--label=VR Cinema 3D Jellyfin Session",
		"application", "vr-cinema-3d",
		"service", "jellyfin-token",
		"server", server_url,
		"user", username,
	])
	if pipe.has("stdio"):
		var f: FileAccess = pipe["stdio"]
		f.store_string(access_token)
		f.flush()
		f.close()
		return true
	return false


func _keyring_lookup(url: String, uname: String) -> String:
	var st_bin := _find_executable("secret-tool")
	if url.is_empty() or uname.is_empty() or st_bin.is_empty():
		return ""
	var out: Array = []
	var rc := OS.execute(st_bin, [
		"lookup",
		"application", "vr-cinema-3d",
		"service", "jellyfin-token",
		"server", url,
		"user", uname,
	], out)
	if rc == 0 and not out.is_empty():
		return String(out[0]).strip_edges()
	return ""


func clear_keyring_session() -> void:
	var st_bin := _find_executable("secret-tool")
	if server_url.is_empty() or username.is_empty() or st_bin.is_empty():
		return
	OS.execute(st_bin, [
		"clear",
		"application", "vr-cinema-3d",
		"service", "jellyfin-token",
		"server", server_url,
		"user", username,
	])


func logout() -> void:
	cancel_quick_connect()
	if is_connected_ok():
		_apply_tls_for_url(_http, server_url)
		_http.request(server_url + "/Sessions/Logout", _auth_headers(), HTTPClient.METHOD_POST, "")
	clear_keyring_session()
	access_token = ""
	user_id = ""
	_poster_queue.clear()
	auth_completed.emit(false, "Signed out (session token cleared from OS keyring)")


# ============================================================================
# Local Network + Tailscale Auto-Discovery (UDP 7359 + Fast TCP 8096/8920)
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
	var found_by_id: Dictionary = {}  # server_id_or_url -> { name, url, version, is_lan }

	var record_server := func(sid: String, info: Dictionary, is_lan: bool) -> void:
		var key := sid if not sid.is_empty() else String(info["url"])
		if not found_by_id.has(key):
			info["is_lan"] = is_lan
			found_by_id[key] = info
		elif is_lan and not bool(found_by_id[key].get("is_lan", false)):
			# Prefer direct LAN address over Tailscale address for the exact same Jellyfin server!
			info["is_lan"] = true
			found_by_id[key] = info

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
		while not _scan_stop and Time.get_ticks_msec() - t0 < 350:
			while udp.get_available_packet_count() > 0:
				var pkt := udp.get_packet().get_string_from_utf8()
				var parsed = JSON.parse_string(pkt)
				if parsed is Dictionary:
					var addr := String(parsed.get("Address", "")).strip_edges().trim_suffix("/")
					var sname := String(parsed.get("Name", "Jellyfin Server"))
					var sid := String(parsed.get("Id", ""))
					if not addr.is_empty():
						record_server.call(sid, { "name": sname, "url": addr, "version": "" }, true)
			OS.delay_msec(20)
		udp.close()

	# 2. Fast parallel non-blocking TCP probe on localhost, LAN /24 subnets, and online Tailscale peers
	var candidates: Array[Dictionary] = []  # [{ ip, port, is_lan }]
	candidates.append({ "ip": "127.0.0.1", "port": 8096, "is_lan": true })
	candidates.append({ "ip": "127.0.0.1", "port": 8920, "is_lan": true })

	for prefix in _get_local_ipv4_prefixes():
		for host in range(1, 255):
			var ip := "%s.%d" % [prefix, host]
			candidates.append({ "ip": ip, "port": 8096, "is_lan": true })
			candidates.append({ "ip": ip, "port": 8920, "is_lan": true })

	for ts_ip in _get_tailscale_peer_ips():
		candidates.append({ "ip": ts_ip, "port": 8096, "is_lan": false })
		candidates.append({ "ip": ts_ip, "port": 8920, "is_lan": false })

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
				batch.append({ "ip": ip, "port": port, "is_lan": bool(c["is_lan"]), "peer": peer, "done": false })
		idx = end_idx

		var bt0 := Time.get_ticks_msec()
		while not _scan_stop and Time.get_ticks_msec() - bt0 < 140:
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
						record_server.call(String(info.get("id", "")), info, bool(item["is_lan"]))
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
	for k in found_by_id.keys():
		out.append(found_by_id[k])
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


static func _get_tailscale_peer_ips() -> Array[String]:
	var ips: Array[String] = []
	var ts_bin := _find_executable("tailscale")
	if ts_bin.is_empty():
		return ips
	var out: Array = []
	if OS.execute(ts_bin, ["status", "--json"], out) != 0 or out.is_empty():
		return ips
	var parsed = JSON.parse_string(String(out[0]))
	if not (parsed is Dictionary):
		return ips
	var peers: Variant = parsed.get("Peer", {})
	if peers is Dictionary:
		for pk in peers.keys():
			var p: Variant = peers[pk]
			if p is Dictionary and bool(p.get("Online", false)):
				var tip_arr: Variant = p.get("TailscaleIPs", [])
				if tip_arr is Array:
					for ip in tip_arr:
						var s := String(ip)
						if not s.contains(":") and not s.is_empty():
							ips.append(s)
	return ips


static func _probe_jellyfin_public_info(peer: StreamPeerTCP, ip: String, port: int) -> Dictionary:
	if port == 8920:
		return {
			"id": "",
			"name": "Jellyfin HTTPS (%s)" % ip,
			"url": "https://%s:8920" % ip,
			"version": "",
		}
	# Use HTTP/1.0 so Jellyfin Kestrel never sends chunked Transfer-Encoding (e.g. "d2\r\n{...}")!
	var req := "GET /System/Info/Public HTTP/1.0\r\nHost: %s:%d\r\nAccept: application/json\r\nConnection: close\r\n\r\n" % [ip, port]
	if peer.put_data(req.to_utf8_buffer()) != OK:
		return {}
	var raw := PackedByteArray()
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 350:
		peer.poll()
		var st := peer.get_status()
		var avail := peer.get_available_bytes() if (st == StreamPeerTCP.STATUS_CONNECTED or st == StreamPeerTCP.STATUS_CONNECTING) else 0
		if avail > 0:
			var res := peer.get_partial_data(avail)
			if res.size() >= 2 and res[0] == OK:
				raw.append_array(res[1])
				if raw.size() > 8192:
					break
		elif st != StreamPeerTCP.STATUS_CONNECTED:
			break
		else:
			OS.delay_msec(10)
	if raw.is_empty():
		return {}
	var txt := raw.get_string_from_utf8()
	var body_idx := txt.find("\r\n\r\n")
	if body_idx < 0:
		return {}
	var body := txt.substr(body_idx + 4).strip_edges()
	# Also tolerate chunked encoding if a reverse proxy ignores HTTP/1.0
	var j0 := body.find("{")
	var j1 := body.rfind("}")
	if j0 < 0 or j1 <= j0:
		return {}
	var parsed = JSON.parse_string(body.substr(j0, j1 - j0 + 1))
	if parsed is Dictionary and (parsed.has("ServerName") or parsed.has("ProductName") or parsed.has("Id")):
		return {
			"id": String(parsed.get("Id", "")),
			"name": String(parsed.get("ServerName", "Jellyfin (%s)" % ip)),
			"url": "http://%s:%d" % [ip, port],
			"version": String(parsed.get("Version", "")),
		}
	return {}


# ============================================================================
# Jellyfin REST API (Jellyfin 10.9 - 12.x standard Authorization header)
# ============================================================================

func _auth_headers() -> PackedStringArray:
	var h := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	if access_token.is_empty():
		h.append("Authorization: " + CLIENT_HEADER)
	else:
		h.append("Authorization: %s, Token=\"%s\"" % [CLIENT_HEADER, access_token])
		h.append("X-Emby-Token: " + access_token)
	return h


func get_mpv_auth_headers() -> String:
	if access_token.is_empty():
		return ""
	return "Authorization: %s, Token=\"%s\"\nX-Emby-Token: %s" % [CLIENT_HEADER, access_token, access_token]


func authenticate(url: String, user: String, password: String) -> void:
	cancel_quick_connect()
	var clean_url := normalize_server_url(url)
	if clean_url.is_empty():
		auth_completed.emit(false, "Enter a Jellyfin server URL or click Scan LAN")
		return
	if user.strip_edges().is_empty():
		auth_completed.emit(false, "Enter your Jellyfin username (or use Quick Connect)")
		return
	server_url = clean_url
	username = user.strip_edges()
	access_token = ""
	user_id = ""

	_http.cancel_request()
	_req_mode = "auth"
	_apply_tls_for_url(_http, server_url)
	var body := JSON.stringify({ "Username": username, "Pw": password })
	var rc := _http.request(server_url + "/Users/AuthenticateByName", _auth_headers(), HTTPClient.METHOD_POST, body)
	if rc != OK:
		auth_completed.emit(false, "Failed to start connection to " + server_url)


# ============================================================================
# Jellyfin Quick Connect (Password-Free VR Login!)
# ============================================================================

func start_quick_connect(url: String) -> void:
	var clean_url := normalize_server_url(url)
	if clean_url.is_empty():
		quick_connect_updated.emit(false, "", "Select or enter a Jellyfin server URL first")
		return
	server_url = clean_url
	cancel_quick_connect()
	_qc_active = true
	_qc_busy = true
	_qc_mode = "initiate"
	_apply_tls_for_url(_qc_http, server_url)
	var rc := _qc_http.request(server_url + "/QuickConnect/Initiate", _auth_headers(), HTTPClient.METHOD_POST, "")
	if rc != OK:
		_qc_active = false
		_qc_busy = false
		quick_connect_updated.emit(false, "", "Could not start Quick Connect on " + server_url)
	else:
		quick_connect_updated.emit(true, "", "Requesting Quick Connect code...")


func cancel_quick_connect() -> void:
	_qc_active = false
	_qc_busy = false
	_qc_secret = ""
	_qc_code = ""
	_qc_mode = ""
	_qc_poll_timer = 0.0
	if _qc_http:
		_qc_http.cancel_request()


func _poll_quick_connect() -> void:
	if not _qc_active or _qc_secret.is_empty():
		return
	_qc_busy = true
	_qc_mode = "poll"
	_apply_tls_for_url(_qc_http, server_url)
	var rc := _qc_http.request("%s/QuickConnect/Connect?secret=%s" % [server_url, _qc_secret.uri_encode()], _auth_headers())
	if rc != OK:
		_qc_busy = false


func _on_qc_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var mode := _qc_mode
	_qc_mode = ""
	_qc_busy = false
	if not _qc_active:
		return
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		if mode == "initiate":
			cancel_quick_connect()
			var err := "Quick Connect unavailable (HTTP %d)" % code if code > 0 else "Could not reach " + server_url
			quick_connect_updated.emit(false, "", err)
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		return
	if mode == "initiate":
		_qc_secret = String(parsed.get("Secret", ""))
		_qc_code = String(parsed.get("Code", ""))
		if _qc_secret.is_empty() or _qc_code.is_empty():
			cancel_quick_connect()
			quick_connect_updated.emit(false, "", "Quick Connect disabled on server")
			return
		_qc_poll_timer = 0.0
		quick_connect_updated.emit(true, _qc_code, "Approve code %s in Jellyfin (Quick Connect) on your phone/PC..." % _qc_code)
	elif mode == "poll":
		if bool(parsed.get("Authenticated", false)):
			_qc_busy = true
			_qc_mode = "exchange"
			_apply_tls_for_url(_qc_http, server_url)
			var payload := JSON.stringify({ "Secret": _qc_secret })
			_qc_http.request(server_url + "/Users/AuthenticateWithQuickConnect", _auth_headers(), HTTPClient.METHOD_POST, payload)
	elif mode == "exchange":
		var tok := str(parsed.get("AccessToken", ""))
		var uobj: Variant = parsed.get("User", {})
		var uid := ""
		var uname := ""
		if uobj is Dictionary:
			uid = str(uobj.get("Id", ""))
			uname = str(uobj.get("Name", ""))
		cancel_quick_connect()
		if not tok.is_empty() and not uid.is_empty():
			access_token = tok
			user_id = uid
			username = uname
			var saved_kr := save_session_to_keyring()
			quick_connect_updated.emit(false, "", "")
			auth_completed.emit(true, "Connected as %s%s" % [username, " (saved in OS keyring)" if saved_kr else " (session only)"])
			fetch_libraries()
		else:
			quick_connect_updated.emit(false, "", "Quick Connect exchange returned no token")


func fetch_libraries() -> void:
	if not is_connected_ok():
		return
	_http.cancel_request()
	_req_mode = "libraries"
	_apply_tls_for_url(_http, server_url)
	var url := "%s/UserViews?userId=%s" % [server_url, user_id]
	_http.request(url, _auth_headers())


func fetch_items(parent_id: String, search_term: String = "") -> void:
	if not is_connected_ok():
		items_ready.emit(parent_id, [], "Not connected to Jellyfin")
		return
	_http.cancel_request()
	_req_mode = "items"
	_req_parent = parent_id
	_apply_tls_for_url(_http, server_url)
	var q := "userId=%s&ParentId=%s&SortBy=SortName&SortOrder=Ascending&Fields=Overview,ProductionYear,RunTimeTicks,MediaSources,Video3DFormat&Limit=200" % [user_id, parent_id]
	if not search_term.strip_edges().is_empty():
		q = "userId=%s&Recursive=true&IncludeItemTypes=Movie,Episode,Video&SearchTerm=%s&Fields=Overview,ProductionYear,RunTimeTicks,MediaSources,Video3DFormat&Limit=80" % [user_id, search_term.strip_edges().uri_encode()]
	var url := "%s/Items?%s" % [server_url, q]
	_http.request(url, _auth_headers())


func get_stream_url(item_id: String) -> String:
	# ZERO token/api_key in the URL — libmpv receives the token via Authorization HTTP header!
	return "%s/Videos/%s/stream?static=true" % [server_url, item_id]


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
		var msg := ""
		if code == 401:
			msg = "Wrong username or password (HTTP 401)"
		elif code == 400:
			msg = "Server rejected request (HTTP 400)"
		elif code > 0:
			msg = "HTTP %d" % code
		elif result == HTTPRequest.RESULT_CANT_CONNECT or result == HTTPRequest.RESULT_CANT_RESOLVE:
			msg = "Cannot reach " + server_url
		elif result == HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			msg = "TLS/SSL handshake failed for " + server_url
		else:
			msg = "Network error (%d)" % result
		if mode == "auth":
			auth_completed.emit(false, "Login failed: " + msg)
		elif mode == "libraries":
			if code == 401:
				access_token = ""
				auth_completed.emit(false, "Session expired — please sign in again")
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
			var saved_kr := save_session_to_keyring()
			auth_completed.emit(true, "Connected as %s%s" % [username, " (saved in OS keyring)" if saved_kr else " (session only)"])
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
				var ep_prefix := ""
				if itype == "Episode":
					var sn := int(it.get("ParentIndexNumber", 0))
					var en := int(it.get("IndexNumber", 0))
					if sn > 0 and en > 0:
						ep_prefix = "S%02dE%02d  •  " % [sn, en]
				out_items.append({
					"id": item_id,
					"name": ep_prefix + str(it.get("Name", "")),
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
