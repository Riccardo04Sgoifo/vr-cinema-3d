extends Node

# VR Cinema 3D — Main Orchestrator
# Connects native libmpv GDExtension (MpvCinemaPlayer), procedural CinemaHall,
# hybrid OpenXR/Desktop VRRig, ConsoleUI, settings persistence, and CLI screenshot mode.

const SETTINGS_PATH := "user://cinema_settings.json"
const DEFAULT_SETTINGS := {
	"last_folder": "",
	"recursive_library": false,
	"library_grid_view": false,
	"online_metadata": true,
	"pinned_folders": [],
	"volume": 85.0,
	"audio_device": "auto",
	"audio_channels": "auto-safe",
	"audio_night_mode": false,
	"audio_delay": 0.0,
	"jf_url": "",
	"jf_user_id": "",
	"jf_username": "",
	"stereo_mode": -1,
	"swap_eyes": false,
	"desktop_preview_mode": 0,
	"aspect_override": 0,
	"theater_preset": 0,
	"seat_idx": 1,
	"screen_size": 16.5,
	"screen_curve": 0.18,
	"ambient_intensity": 0.85,
	"ambient_smoothing": 0.55,
	"house_lights": 0.72,
	"auto_dim": true,
	"exit_signs": true,
	"sub_3d": true,
	"sub_depth": 0.75,
	"sub_scale": 1.0,
	"sub_y_offset": 0.0,
	"brightness": 1.0,
	"contrast": 1.0,
	"saturation": 1.0,
	"recent": [],
}

var hall: CinemaHall
var rig: VRRig
var ui: ConsoleUI
var meta_prober: MediaMetadata
var online_meta: OnlineMetadata
var yt_client: YouTubeClient
var jf_client: JellyfinClient

var player = null  # MpvCinemaPlayer instance
var rd: RenderingDevice = null
var rd_tex_y: Array[RID] = [RID(), RID(), RID()]
var rd_tex_uv: Array[RID] = [RID(), RID(), RID()]
var video_tex_y: Array[Texture2DRD] = [null, null, null]
var video_tex_uv: Array[Texture2DRD] = [null, null, null]
var video_rd_slot := 0
var video_w := 0
var video_h := 0
var video_uv_w := 0
var video_uv_h := 0
var video_aspect := 16.0 / 9.0

var cfg: Dictionary = {}
var current_file := ""
var current_stereo_resolved := 0  # 0=2D, 1=Half-SBS, 2=Full-SBS, 3=Half-OU, 4=Full-OU
var audio_tracks: Array[Dictionary] = []
var sub_tracks: Array[Dictionary] = []
var last_tracks_json := ""
var cur_audio_label := "--"
var cur_sub_label := "None"
var has_active_sub := false
var active_sub_id := 0
var active_sub_is_bitmap := false
var sub_bitmap_img: Image = null
var sub_bitmap_tex: ImageTexture = null
var sub_bitmap_w := 0
var sub_bitmap_h := 0
var last_sub_text := ""
var is_muted := false
var sub_visible := true
var _last_paused_state := false
var _last_playing_state := false
var keep_awake: PlaybackKeepAwake = null
var pending_resume_pos := -1.0
var _ui_sync_timer := 0.0
var _tracks_poll_timer := 0.0
var _ambient_poll_timer := 0.0
var _sub_poll_timer := 0.0
var _save_timer := 0.0
var _is_quitting := false
var _cleaned_up := false

# Automated screenshot verification flags (--capture-shots <dir>)
var capture_dir := ""
var capture_phase := 0
var capture_timer := 0.0


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	_load_settings()
	rd = RenderingServer.get_rendering_device()

	hall = CinemaHall.new()
	hall.name = "CinemaHall"
	add_child(hall)

	rig = VRRig.new()
	rig.name = "VRRig"
	add_child(rig)

	meta_prober = MediaMetadata.new()
	meta_prober.name = "MediaMetadata"
	add_child(meta_prober)

	online_meta = OnlineMetadata.new()
	online_meta.name = "OnlineMetadata"
	add_child(online_meta)
	online_meta.set_enabled(bool(cfg.get("online_metadata", true)))

	yt_client = YouTubeClient.new()
	yt_client.name = "YouTubeClient"
	add_child(yt_client)

	jf_client = JellyfinClient.new()
	jf_client.name = "JellyfinClient"
	add_child(jf_client)
	jf_client.configure_saved_secure(
		String(cfg.get("jf_url", "")),
		String(cfg.get("jf_user_id", "")),
		String(cfg.get("jf_username", ""))
	)

	ui = ConsoleUI.new()
	ui.name = "ConsoleUI"
	rig.get_console_viewport().add_child(ui)
	ui.set_metadata_prober(meta_prober)
	ui.set_online_metadata(online_meta)
	ui.set_streaming_clients(yt_client, jf_client)
	yt_client.search_results_ready.connect(func(q: String, res: Array, err: String):
		ui.show_youtube_results(q, res, err)
	)
	yt_client.thumbnail_ready.connect(func(vid: String, tex: ImageTexture):
		ui.update_youtube_thumb(vid, tex)
	)
	jf_client.auth_completed.connect(func(ok: bool, msg: String):
		ui.set_jellyfin_auth_status(ok, msg)
		if ok:
			cfg["jf_url"] = jf_client.server_url
			cfg["jf_user_id"] = jf_client.user_id
			cfg["jf_username"] = jf_client.username
			cfg.erase("jf_token")  # NEVER persist session token in plaintext settings JSON!
			_save_settings()
		else:
			cfg.erase("jf_token")
			_save_settings()
		rig.show_toast(msg, 2.2)
	)
	jf_client.quick_connect_updated.connect(func(active: bool, code: String, msg: String):
		ui.set_jellyfin_quick_connect_state(active, code, msg)
	)
	jf_client.libraries_ready.connect(func(libs: Array):
		ui.set_jellyfin_libraries(libs)
	)
	jf_client.items_ready.connect(func(pid: String, items: Array, err: String):
		ui.show_jellyfin_items(pid, items, err)
	)
	jf_client.poster_ready.connect(func(iid: String, tex: ImageTexture):
		ui.update_jellyfin_poster(iid, tex)
	)
	jf_client.servers_discovered.connect(func(servers: Array):
		ui.set_jellyfin_discovered_servers(servers)
	)
	meta_prober.metadata_ready.connect(func(p: String, info: Dictionary):
		ui.update_file_metadata(p, info)
	)
	online_meta.online_metadata_ready.connect(func(p: String, info: Dictionary):
		ui.update_online_metadata_row(p, info)
		if p == current_file:
			_sync_player_ui()
			rig.request_console_redraw()
	)

	_connect_signals()
	_apply_all_settings()

	if ClassDB.class_exists("MpvCinemaPlayer"):
		player = ClassDB.instantiate("MpvCinemaPlayer")
		if player and player.initialize():
			_apply_audio_settings_to_player()
			_refresh_audio_devices()
			print("[Main] MpvCinemaPlayer initialized successfully.")
		else:
			var err: String = player.get_last_error() if player else "instantiate failed"
			printerr("[Main] Failed to initialize MpvCinemaPlayer: ", err)
			ui.set_media_info("Video engine failed to initialize", err)
			player = null
	else:
		printerr("[Main] MpvCinemaPlayer GDExtension not found!")
		ui.set_media_info("libmpv extension missing", "Run native/build.sh to compile libmpv_cinema.linux.x86_64.so")

	get_viewport().files_dropped.connect(_on_files_dropped)
	ui.set_runtime_badge("OPENXR VR" if rig.xr_active else "DESKTOP")
	keep_awake = PlaybackKeepAwake.new()
	keep_awake.set_xr_active(rig.xr_active)
	ui.set_recent_movies(cfg.get("recent", []))

	var last_folder: String = String(cfg.get("last_folder", ""))
	if not last_folder.is_empty() and DirAccess.dir_exists_absolute(last_folder):
		ui.browse_directory(last_folder)

	_handle_cli_args()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_clean_quit()


func _cleanup_resources() -> void:
	if _cleaned_up:
		return
	_cleaned_up = true
	if keep_awake:
		keep_awake.shutdown()
		keep_awake = null
	_update_recent_position()
	_save_settings()
	if meta_prober and meta_prober.has_method("shutdown"):
		meta_prober.shutdown()
	if yt_client and yt_client.has_method("shutdown"):
		yt_client.shutdown()
	if jf_client and jf_client.has_method("shutdown"):
		jf_client.shutdown()
	if player:
		player.shutdown()
		player = null
	_free_video_rd_textures()
	if rig:
		rig.shutdown_xr()


func _clean_quit() -> void:
	if _is_quitting:
		return
	_is_quitting = true
	_cleanup_resources()
	get_tree().quit(0)


func _exit_tree() -> void:
	_cleanup_resources()


func _free_video_rd_textures() -> void:
	for i in range(3):
		if video_tex_y[i]:
			video_tex_y[i].texture_rd_rid = RID()
			video_tex_y[i] = null
		if video_tex_uv[i]:
			video_tex_uv[i].texture_rd_rid = RID()
			video_tex_uv[i] = null
		if rd:
			if rd_tex_y[i].is_valid():
				rd.free_rid(rd_tex_y[i])
			if rd_tex_uv[i].is_valid():
				rd.free_rid(rd_tex_uv[i])
		rd_tex_y[i] = RID()
		rd_tex_uv[i] = RID()


func _handle_cli_args() -> void:
	var args := OS.get_cmdline_user_args()
	var file_to_open := ""
	var i := 0
	while i < args.size():
		if args[i] == "--file" and i + 1 < args.size():
			file_to_open = args[i + 1]
			i += 2
			continue
		if args[i] == "--capture-shots" and i + 1 < args.size():
			capture_dir = args[i + 1]
			DirAccess.make_dir_recursive_absolute(capture_dir)
			i += 2
			continue
		if not args[i].begins_with("-") and FileAccess.file_exists(args[i]):
			file_to_open = args[i]
		i += 1

	if not capture_dir.is_empty():
		var exe_sample := OS.get_executable_path().get_base_dir().path_join("samples/test_h265_full_sbs.mkv")
		var src_sample := ProjectSettings.globalize_path("res://").simplify_path().get_base_dir().path_join("samples/test_h265_full_sbs.mkv")
		var sample := exe_sample if FileAccess.file_exists(exe_sample) else src_sample
		if file_to_open.is_empty() and FileAccess.file_exists(sample):
			file_to_open = sample
		if player:
			player.set_mute(true)
		capture_phase = 1
		capture_timer = 0.0

	if not file_to_open.is_empty():
		play_file(file_to_open, 0.0)


func _connect_signals() -> void:
	# Rig shortcuts
	rig.toggle_console_requested.connect(_toggle_console)
	rig.toggle_pause_requested.connect(_on_toggle_pause)
	rig.seek_relative_requested.connect(_on_seek_relative)
	rig.volume_step_requested.connect(_on_volume_step)
	rig.recenter_requested.connect(_on_recenter)
	rig.xr_quit_requested.connect(_clean_quit)
	rig.console_scroll_requested.connect(func(delta_px: float):
		ui.scroll_active_list(delta_px)
		rig.request_console_redraw()
	)

	# UI events
	ui.file_selected.connect(func(p: String, resume_pos: float): play_file(p, resume_pos))
	ui.stream_selected.connect(func(url: String, title: String): play_stream(url, title))
	ui.open_os_picker_requested.connect(_open_os_file_picker)
	ui.hide_ui_requested.connect(func(): call_deferred("_set_console_visible", false))
	ui.play_pause_requested.connect(_on_toggle_pause)
	ui.seek_relative_requested.connect(_on_seek_relative)
	ui.seek_absolute_requested.connect(func(s: float):
		if player:
			player.seek_absolute(s)
	)
	ui.volume_changed.connect(func(v: float):
		cfg["volume"] = v
		if player:
			player.set_volume(v)
	)
	ui.mute_toggled.connect(func():
		is_muted = not is_muted
		if player:
			player.set_mute(is_muted)
		rig.show_toast("Muted" if is_muted else "Unmuted")
	)
	ui.stereo_mode_changed.connect(func(m: int):
		cfg["stereo_mode"] = m
		_resolve_stereo_and_aspect()
		_remember_file_stereo_mode(current_file, m)
		rig.show_toast("3D Mode: " + ConsoleUI.STEREO_LABELS.get(m, "Auto"))
	)
	ui.swap_eyes_changed.connect(func(sw: bool):
		cfg["swap_eyes"] = sw
		_push_shader_params()
	)
	ui.desktop_preview_changed.connect(func(pm: int):
		cfg["desktop_preview_mode"] = pm
		_push_shader_params()
	)
	ui.aspect_override_changed.connect(func(am: int):
		cfg["aspect_override"] = am
		_resolve_stereo_and_aspect()
	)
	ui.theater_preset_changed.connect(_on_theater_preset_changed)
	ui.seat_selected.connect(func(idx: int):
		cfg["seat_idx"] = idx
		rig.move_seat_preserving_view(hall.get_seat_position(idx))
	)
	ui.recenter_requested.connect(_on_recenter)
	ui.screen_size_changed.connect(func(w: float):
		cfg["screen_size"] = w
		_resolve_stereo_and_aspect()
	)
	ui.screen_curve_changed.connect(func(c: float):
		cfg["screen_curve"] = c
		_resolve_stereo_and_aspect()
	)
	ui.ambient_intensity_changed.connect(func(v: float): cfg["ambient_intensity"] = v)
	ui.ambient_smoothing_changed.connect(func(v: float): cfg["ambient_smoothing"] = v)
	ui.house_lights_changed.connect(func(v: float):
		cfg["house_lights"] = v
		hall.set_house_lights(v)
	)
	ui.auto_dim_changed.connect(func(on: bool):
		cfg["auto_dim"] = on
		_update_house_lights_auto()
	)
	ui.exit_signs_changed.connect(func(vis: bool):
		cfg["exit_signs"] = vis
		hall.set_exit_signs_visible(vis)
	)
	ui.picture_changed.connect(func(b: float, c: float, s: float):
		cfg["brightness"] = b
		cfg["contrast"] = c
		cfg["saturation"] = s
		_push_shader_params()
	)
	ui.reset_defaults_requested.connect(_reset_defaults)
	ui.audio_track_cycle_requested.connect(_cycle_audio_track)
	ui.audio_track_selected.connect(_select_audio_track)
	ui.audio_device_selected.connect(_on_audio_device_selected)
	ui.audio_devices_refresh_requested.connect(_refresh_audio_devices)
	ui.audio_channels_changed.connect(func(ch: String):
		cfg["audio_channels"] = ch
		if player:
			player.set_audio_channels(ch)
		_save_settings()
		rig.show_toast("Audio Channels: " + ch, 1.3)
	)
	ui.audio_night_mode_changed.connect(func(on: bool):
		cfg["audio_night_mode"] = on
		if player:
			player.set_audio_night_mode(on)
		_save_settings()
		rig.show_toast("Dialogue Boost: " + ("ON" if on else "OFF"), 1.3)
	)
	ui.audio_delay_changed.connect(func(secs: float):
		cfg["audio_delay"] = secs
		if player:
			player.set_audio_delay(secs)
		_save_settings()
	)
	ui.sub_track_cycle_requested.connect(_cycle_sub_track)
	ui.sub_visibility_toggled.connect(_toggle_sub_visibility)
	ui.folder_changed.connect(func(p: String): cfg["last_folder"] = p)
	ui.recursive_toggled.connect(func(on: bool): cfg["recursive_library"] = on)
	ui.library_view_mode_changed.connect(func(grid_on: bool):
		cfg["library_grid_view"] = grid_on
		_save_settings()
	)
	ui.refresh_metadata_requested.connect(func(paths: Array):
		if meta_prober:
			meta_prober.invalidate_paths(paths)
		if online_meta:
			online_meta.invalidate_paths(paths)
		ui.force_reload_current_folder()
		rig.show_toast("Refreshing metadata for %d items..." % paths.size(), 1.8)
	)
	ui.youtube_search_requested.connect(func(q: String):
		if yt_client:
			yt_client.search(q, 12)
	)
	ui.jellyfin_connect_requested.connect(func(u: String, usr: String, pw: String):
		if jf_client:
			jf_client.authenticate(u, usr, pw)
	)
	ui.jellyfin_quick_connect_requested.connect(func(u: String):
		if jf_client:
			jf_client.start_quick_connect(u)
	)
	ui.jellyfin_logout_requested.connect(func():
		if jf_client:
			jf_client.logout()
		cfg["jf_user_id"] = ""
		cfg.erase("jf_token")
		_save_settings()
	)
	ui.jellyfin_library_selected.connect(func(lid: String, _lname: String):
		if jf_client:
			jf_client.fetch_items(lid)
	)
	ui.jellyfin_item_opened.connect(func(item: Dictionary):
		if jf_client:
			jf_client.fetch_items(String(item.get("id", "")))
	)
	ui.jellyfin_search_requested.connect(func(q: String):
		if jf_client:
			jf_client.fetch_items("", q)
	)
	ui.jellyfin_lan_scan_requested.connect(func():
		if jf_client:
			jf_client.scan_lan_servers()
	)
	ui.online_metadata_toggled.connect(func(on: bool):
		cfg["online_metadata"] = on
		if online_meta:
			online_meta.set_enabled(on)
	)
	ui.sub_3d_changed.connect(func(on: bool):
		cfg["sub_3d"] = on
		_apply_3d_sub_routing()
	)
	ui.sub_depth_changed.connect(func(d: float):
		cfg["sub_depth"] = d
		hall.set_3d_sub_params(d, float(cfg.get("sub_scale", 1.0)), float(cfg.get("sub_y_offset", 0.0)))
	)
	ui.sub_scale_changed.connect(func(sc: float):
		cfg["sub_scale"] = sc
		hall.set_3d_sub_params(float(cfg.get("sub_depth", 0.75)), sc, float(cfg.get("sub_y_offset", 0.0)))
	)
	ui.sub_y_offset_changed.connect(func(yo: float):
		cfg["sub_y_offset"] = yo
		hall.set_3d_sub_params(float(cfg.get("sub_depth", 0.75)), float(cfg.get("sub_scale", 1.0)), yo)
	)
	ui.pin_folder_toggled.connect(_toggle_pin_folder)
	ui.ui_changed.connect(func(): rig.request_console_redraw())


func _format_theater_spec(info: Dictionary) -> String:
	return "%.0fm × %.1fm  •  %d° rake  •  %d seats" % [
		float(info.get("width", 24.0)),
		float(info.get("depth", 24.6)),
		int(roundf(float(info.get("rake_deg", 23.0)))),
		int(info.get("seat_count", 0)),
	]


func _on_theater_preset_changed(idx: int) -> void:
	var safe_idx := clampi(idx, 0, CinemaHall.THEATER_PRESETS.size() - 1)
	cfg["theater_preset"] = safe_idx
	var info := hall.set_theater_preset(safe_idx)
	cfg["screen_size"] = float(info["default_screen_w"])
	cfg["screen_curve"] = float(info["default_curve"])
	ui.set_theater_active(safe_idx)
	ui.set_screen_sliders_display(float(cfg["screen_size"]), float(cfg["screen_curve"]))
	ui.set_theater_spec(_format_theater_spec(info))
	_resolve_stereo_and_aspect()
	hall.snap_screen_geometry()
	# Preserve the user's exact head orientation & console placement (no recentering!)
	rig.move_seat_preserving_view(hall.get_seat_position(int(cfg.get("seat_idx", 1))))
	rig.show_toast("%s (%d° rake, %d seats)" % [String(info["name"]), int(roundf(float(info["rake_deg"]))), int(info["seat_count"])], 2.0)
	_save_settings()
	rig.request_console_redraw()


func _apply_all_settings() -> void:
	var safe_preset := clampi(int(cfg.get("theater_preset", 0)), 0, CinemaHall.THEATER_PRESETS.size() - 1)
	cfg["theater_preset"] = safe_preset
	var th_info := hall.set_theater_preset(safe_preset)
	ui.apply_settings_to_controls(cfg)
	ui.set_theater_spec(_format_theater_spec(th_info))
	rig.set_seat_position(hall.get_seat_position(int(cfg.get("seat_idx", 1))), true)
	hall.set_exit_signs_visible(bool(cfg.get("exit_signs", true)))
	hall.set_house_lights(float(cfg.get("house_lights", 0.72)), true)
	hall.set_3d_sub_params(float(cfg.get("sub_depth", 0.75)), float(cfg.get("sub_scale", 1.0)), float(cfg.get("sub_y_offset", 0.0)))
	_resolve_stereo_and_aspect()
	hall.snap_screen_geometry()
	_push_shader_params()


func _reset_defaults() -> void:
	var keep_recent: Array = cfg.get("recent", [])
	var keep_folder: String = String(cfg.get("last_folder", ""))
	cfg = DEFAULT_SETTINGS.duplicate(true)
	cfg["recent"] = keep_recent
	cfg["last_folder"] = keep_folder
	_apply_all_settings()
	_apply_audio_settings_to_player()
	rig.show_toast("Cinema defaults restored")


func play_stream(url: String, title: String = "") -> void:
	if not player or url.strip_edges().is_empty():
		return
	_update_recent_position()
	current_file = url
	pending_resume_pos = 0.0
	cfg["stereo_mode"] = -1
	ui.set_stereo_selection(-1)
	if jf_client and jf_client.is_connected_ok() and url.begins_with(jf_client.server_url):
		player.set_http_headers(jf_client.get_mpv_auth_headers())
	else:
		player.set_http_headers("")
	if not player.load_file(url):
		rig.show_toast("Stream error: " + player.get_last_error(), 3.0)
		return
	last_tracks_json = ""
	last_sub_text = ""
	hall.set_3d_sub_text("")
	hall.set_3d_sub_bitmap(null, false)
	player.configure_bitmap_sub("", 0, false)
	var disp := title if not title.is_empty() else url
	ui.set_media_info(disp, "Streaming...")
	_update_house_lights_auto()
	if capture_dir.is_empty():
		_set_console_visible(false)
	rig.show_toast("Streaming: " + disp.substr(0, 40), 2.2)


func play_file(path: String, resume_pos: float = 0.0) -> void:
	if not player:
		return
	if path.begins_with("http://") or path.begins_with("https://"):
		play_stream(path, path)
		return
	if not FileAccess.file_exists(path):
		rig.show_toast("File not found")
		return

	_update_recent_position()
	current_file = path
	pending_resume_pos = resume_pos

	# Restore per-file saved stereo mode if any, else Auto (-1)
	var saved_stereo := _get_file_stereo_mode(path)
	cfg["stereo_mode"] = saved_stereo
	ui.set_stereo_selection(saved_stereo)

	# Consult cached ffprobe metadata for eye-swap tag if available
	if meta_prober:
		var probed: Dictionary = meta_prober.request_probe(path)
		if not probed.is_empty() and bool(probed.get("swap_eyes", false)):
			cfg["swap_eyes"] = true
			ui.swap_check.set_pressed_no_signal(true)

	player.set_http_headers("")
	if not player.load_file(path):
		rig.show_toast("Load error: " + player.get_last_error(), 3.0)
		return

	last_tracks_json = ""
	last_sub_text = ""
	hall.set_3d_sub_text("")
	hall.set_3d_sub_bitmap(null, false)
	player.configure_bitmap_sub("", 0, false)
	_add_to_recent(path)
	ui.set_media_info(path.get_file(), "Loading...")
	_update_house_lights_auto()
	if capture_dir.is_empty():
		_set_console_visible(false)
	rig.show_toast("Playing: " + path.get_file(), 2.2)


func _on_files_dropped(files: PackedStringArray) -> void:
	if files.is_empty():
		return
	var p := files[0]
	var ext := p.get_extension().to_lower()
	if ext in ["srt", "ass", "ssa", "vtt", "sub"] and player:
		player.add_external_sub(p)
		rig.show_toast("Added subtitle: " + p.get_file())
	else:
		play_file(p, 0.0)


func _open_os_file_picker() -> void:
	var filters := PackedStringArray(["*.mkv,*.mp4,*.mov,*.webm,*.avi,*.m4v,*.ts,*.m2ts ; Video Files", "*.srt,*.ass,*.vtt ; Subtitles"])
	DisplayServer.file_dialog_show(
		"Select Movie",
		String(cfg.get("last_folder", OS.get_environment("HOME") + "/Videos")),
		"",
		false,
		DisplayServer.FILE_DIALOG_MODE_OPEN_FILE,
		filters,
		func(status: bool, selected_paths: PackedStringArray, _filter_idx: int):
			if status and not selected_paths.is_empty():
				var p := selected_paths[0]
				if p.get_extension().to_lower() in ["srt", "ass", "vtt"]:
					if player:
						player.add_external_sub(p)
						rig.show_toast("Loaded subtitle: " + p.get_file())
				else:
					play_file(p, 0.0)
	)


func _process(delta: float) -> void:
	if player and player.is_loaded():
		if player.poll_frame():
			_upload_video_frame()

		# Smooth live 16x9 screen bounce lightmap -> ring-free analytic radiosity shader!
		_ambient_poll_timer += delta
		if _ambient_poll_timer >= 0.033:
			var amb_dt := _ambient_poll_timer
			_ambient_poll_timer = 0.0
			var crop_mode := 0
			if current_stereo_resolved == 1 or current_stereo_resolved == 2:
				crop_mode = 1
			elif current_stereo_resolved == 3 or current_stereo_resolved == 4:
				crop_mode = 2
			var grid: PackedByteArray = player.get_ambient_grid(crop_mode)
			hall.update_screen_bounce(
				grid,
				float(cfg.get("ambient_intensity", 0.85)),
				amb_dt,
				float(cfg.get("ambient_smoothing", 0.55))
			)

		# Always keep house lights strictly synced to real mpv pause state (even with console hidden!)
		var now_paused: bool = player.is_paused()
		if now_paused != _last_paused_state:
			_last_paused_state = now_paused
			_update_house_lights_auto()

		# Poll track-list changes at 4 Hz (instead of 90 Hz) to avoid per-frame JSON copies in VR
		_tracks_poll_timer += delta
		if _tracks_poll_timer >= 0.25 or last_tracks_json.is_empty():
			_tracks_poll_timer = 0.0
			var tjson_live: String = player.get_tracks_json()
			if tjson_live != last_tracks_json:
				last_tracks_json = tjson_live
				_parse_tracks(tjson_live)

		# Update floating 3D stereoscopic subtitles at 30 Hz (zero visible latency, 3x less mutex traffic)
		_sub_poll_timer += delta
		if _sub_poll_timer >= 0.033:
			_sub_poll_timer = 0.0
			_update_3d_subtitles()

		_ui_sync_timer += delta
		if _ui_sync_timer >= 0.12 and rig.console_visible:
			_ui_sync_timer = 0.0
			_sync_player_ui()
			rig.request_console_redraw()

		_save_timer += delta
		if _save_timer >= 10.0:
			_save_timer = 0.0
			_update_recent_position()
			_save_settings()
	else:
		hall.update_screen_bounce(PackedByteArray(), 0.45, delta, 0.8)

	# View-culled volumetric projector light beam (0 GPU cost when facing the screen!)
	var playing_now: bool = (player != null and player.is_loaded() and not player.is_paused())
	if playing_now != _last_playing_state:
		_last_playing_state = playing_now
		if keep_awake:
			keep_awake.set_active(playing_now)

	var active_cam := rig.xr_camera if rig.xr_active else rig.desktop_camera
	if active_cam:
		var cam_fwd := -active_cam.global_transform.basis.z
		hall.update_projector_beam_visibility(cam_fwd, playing_now, delta)

	if capture_phase > 0:
		_process_capture_shots(delta)


func _upload_video_frame() -> void:
	if rd == null:
		return
	var w: int = player.get_video_width()
	var h: int = player.get_video_height()
	var uvw: int = player.get_uv_width()
	var uvh: int = player.get_uv_height()
	if w < 16 or h < 16 or uvw < 8 or uvh < 8:
		return
	var y_data: PackedByteArray = player.get_frame_y_data()
	var uv_data: PackedByteArray = player.get_frame_uv_data()
	if y_data.size() != w * h or uv_data.size() != uvw * uvh * 2:
		return

	var res_changed := (w != video_w or h != video_h or uvw != video_uv_w or uvh != video_uv_h or not rd_tex_y[0].is_valid())
	if res_changed:
		_free_video_rd_textures()
		video_w = w
		video_h = h
		video_uv_w = uvw
		video_uv_h = uvh
		video_rd_slot = 0
		var asp: float = player.get_video_aspect()
		video_aspect = asp if asp > 0.2 else (float(w) / float(h))

		# Triple-buffer Vulkan textures so updates never stall on an in-flight VR frame!
		var tf_y := RDTextureFormat.new()
		tf_y.width = w
		tf_y.height = h
		tf_y.format = RenderingDevice.DATA_FORMAT_R8_UNORM
		tf_y.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT

		var tf_uv := RDTextureFormat.new()
		tf_uv.width = uvw
		tf_uv.height = uvh * 2
		tf_uv.format = RenderingDevice.DATA_FORMAT_R8_UNORM
		tf_uv.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT

		for i in range(3):
			rd_tex_y[i] = rd.texture_create(tf_y, RDTextureView.new(), [y_data])
			rd_tex_uv[i] = rd.texture_create(tf_uv, RDTextureView.new(), [uv_data])
			var ty := Texture2DRD.new()
			ty.texture_rd_rid = rd_tex_y[i]
			var tuv := Texture2DRD.new()
			tuv.texture_rd_rid = rd_tex_uv[i]
			video_tex_y[i] = ty
			video_tex_uv[i] = tuv

		hall.set_video_textures(video_tex_y[0], video_tex_uv[0], true)
		_resolve_stereo_and_aspect()
		_push_shader_params()
	else:
		var slot := (video_rd_slot + 1) % 3
		rd.texture_update(rd_tex_y[slot], 0, y_data)
		rd.texture_update(rd_tex_uv[slot], 0, uv_data)
		video_rd_slot = slot
		hall.set_video_textures(video_tex_y[slot], video_tex_uv[slot], true)

	if pending_resume_pos > 1.0 and player.get_duration() > pending_resume_pos + 2.0:
		player.seek_absolute(pending_resume_pos)
		pending_resume_pos = -1.0


func _sync_player_ui() -> void:
	var t: float = player.get_time_pos()
	var d: float = player.get_duration()
	var paused: bool = player.is_paused()
	ui.set_playback_state(t, d, paused, is_muted)

	var codec: String = player.get_video_codec()
	var short_codec := codec.split(" ")[0] if not codec.is_empty() else ""
	if codec.to_lower().contains("hevc") or codec.contains("265"):
		short_codec = "HEVC"
	elif codec.to_lower().contains("av1"):
		short_codec = "AV1"
	elif codec.contains("264"):
		short_codec = "H.264"

	var parts: Array[String] = []
	if not short_codec.is_empty():
		parts.append(short_codec)
	if video_w > 0 and video_h > 0:
		parts.append("%dx%d" % [video_w, video_h])
	parts.append(ConsoleUI.STEREO_LABELS.get(current_stereo_resolved, "2D"))
	if d > 0.1:
		parts.append(ConsoleUI.format_time(d))
	var display_title := current_file.get_file()
	if online_meta and not current_file.is_empty():
		var oi := online_meta.get_cached_for_file(current_file)
		if not oi.is_empty() and not String(oi.get("title", "")).is_empty():
			var oy := String(oi.get("year", ""))
			display_title = String(oi["title"]) + (" (%s)" % oy if not oy.is_empty() else "")
	ui.set_media_info(display_title, "  •  ".join(parts))

	var tjson: String = player.get_tracks_json()
	if tjson != last_tracks_json:
		last_tracks_json = tjson
		_parse_tracks(tjson)

	ui.set_track_labels(cur_audio_label, cur_sub_label, sub_visible and has_active_sub)

	_update_house_lights_auto()


func _is_bitmap_sub_codec(codec_name: String) -> bool:
	var c := codec_name.to_lower()
	return c.contains("pgs") or c.contains("dvd_subtitle") or c.contains("vobsub") or c.contains("dvb_subtitle") or c.contains("xsub")


func _apply_3d_sub_routing() -> void:
	if not player:
		return
	var use_3d := bool(cfg.get("sub_3d", true))
	if not sub_visible or not has_active_sub:
		player.set_mpv_sub_burnin(false)
		player.configure_bitmap_sub("", 0, false)
		hall.set_3d_sub_text("")
		hall.set_3d_sub_bitmap(null, false)
		last_sub_text = ""
		return

	if use_3d:
		# Turn OFF mpv's flat burned-in sub so it never splits/smears across SBS/OU seams!
		player.set_mpv_sub_burnin(false)
		if active_sub_is_bitmap:
			hall.set_3d_sub_text("")
			last_sub_text = ""
			player.configure_bitmap_sub(current_file, active_sub_id, true)
		else:
			player.configure_bitmap_sub("", 0, false)
			hall.set_3d_sub_bitmap(null, false)
	else:
		player.configure_bitmap_sub("", 0, false)
		hall.set_3d_sub_text("")
		hall.set_3d_sub_bitmap(null, false)
		last_sub_text = ""
		player.set_mpv_sub_burnin(true)


func _update_3d_subtitles() -> void:
	if not player or not sub_visible or not has_active_sub or not bool(cfg.get("sub_3d", true)):
		return
	if active_sub_is_bitmap:
		if player.poll_sub_bitmap():
			if player.has_sub_bitmap():
				var sw: int = player.get_sub_bitmap_width()
				var sh: int = player.get_sub_bitmap_height()
				var sdata: PackedByteArray = player.get_sub_bitmap_data()
				if sw > 0 and sh > 0 and sdata.size() == sw * sh * 4:
					if sub_bitmap_img == null or sw != sub_bitmap_w or sh != sub_bitmap_h:
						sub_bitmap_w = sw
						sub_bitmap_h = sh
						sub_bitmap_img = Image.create_from_data(sw, sh, false, Image.FORMAT_RGBA8, sdata)
						sub_bitmap_tex = ImageTexture.create_from_image(sub_bitmap_img)
					else:
						sub_bitmap_img.set_data(sw, sh, false, Image.FORMAT_RGBA8, sdata)
						sub_bitmap_tex.update(sub_bitmap_img)
					hall.set_3d_sub_bitmap(sub_bitmap_tex, true)
			else:
				hall.set_3d_sub_bitmap(null, false)
	else:
		var txt: String = player.get_sub_text()
		if txt != last_sub_text:
			last_sub_text = txt
			hall.set_3d_sub_text(txt)


func _parse_tracks(json_str: String) -> void:
	audio_tracks.clear()
	sub_tracks.clear()
	var parsed = JSON.parse_string(json_str)
	cur_audio_label = "--"
	cur_sub_label = "None"
	has_active_sub = false
	active_sub_id = 0
	active_sub_is_bitmap = false
	var audio_lang_counts: Dictionary = {}
	var sub_lang_counts: Dictionary = {}
	if parsed is Array:
		for item in parsed:
			if not (item is Dictionary):
				continue
			var tp: String = String(item.get("type", ""))
			var lg: String = String(item.get("lang", "")).to_upper()
			if tp == "audio":
				audio_tracks.append(item)
				audio_lang_counts[lg] = int(audio_lang_counts.get(lg, 0)) + 1
			elif tp == "sub":
				sub_tracks.append(item)
				sub_lang_counts[lg] = int(sub_lang_counts.get(lg, 0)) + 1

	for item in audio_tracks:
		if bool(item.get("selected", false)):
			var lg := String(item.get("lang", "")).to_upper()
			cur_audio_label = _short_track_name(item, int(audio_lang_counts.get(lg, 0)) > 1)
			break
	for item in sub_tracks:
		if bool(item.get("selected", false)):
			var lg := String(item.get("lang", "")).to_upper()
			cur_sub_label = _short_track_name(item, int(sub_lang_counts.get(lg, 0)) > 1)
			active_sub_id = int(item.get("id", 0))
			active_sub_is_bitmap = _is_bitmap_sub_codec(String(item.get("codec", "")))
			has_active_sub = true
			break
	ui.set_track_labels(cur_audio_label, cur_sub_label, sub_visible and has_active_sub)
	ui.set_audio_tracks_list(audio_tracks)
	_apply_3d_sub_routing()


func _short_track_name(t: Dictionary, disambiguate: bool = false) -> String:
	var lang: String = String(t.get("lang", "")).to_upper()
	var tid := str(t.get("id", 1))
	var title: String = String(t.get("title", ""))
	if not lang.is_empty():
		return (lang + " #" + tid) if disambiguate else lang
	if not title.is_empty():
		return title.substr(0, 8)
	return "T#" + tid


func _apply_audio_settings_to_player() -> void:
	if not player:
		return
	player.set_volume(float(cfg.get("volume", 85.0)))
	player.set_audio_device(String(cfg.get("audio_device", "auto")))
	player.set_audio_channels(String(cfg.get("audio_channels", "auto-safe")))
	player.set_audio_night_mode(bool(cfg.get("audio_night_mode", false)))
	player.set_audio_delay(float(cfg.get("audio_delay", 0.0)))


func _refresh_audio_devices() -> void:
	if not player or not ui:
		return
	var raw: String = player.get_audio_devices_json()
	var parsed = JSON.parse_string(raw)
	var devs: Array = parsed if parsed is Array else []
	var active_dev: String = String(cfg.get("audio_device", "auto"))
	if active_dev.is_empty():
		active_dev = player.get_audio_device()
	ui.set_audio_devices(devs, active_dev)


func _on_audio_device_selected(dev_name: String) -> void:
	cfg["audio_device"] = dev_name
	if player:
		player.set_audio_device(dev_name)
	_refresh_audio_devices()
	_save_settings()
	var friendly := "System Default" if dev_name == "auto" else dev_name.get_file()
	rig.show_toast("Audio Output: " + friendly, 1.8)


func _select_audio_track(track_id: int) -> void:
	if not player or audio_tracks.is_empty():
		return
	player.set_audio_track(track_id)
	for item in audio_tracks:
		var sel := (int(item.get("id", 0)) == track_id)
		item["selected"] = sel
		if sel:
			cur_audio_label = _short_track_name(item, audio_tracks.size() > 1)
	ui.set_track_labels(cur_audio_label, cur_sub_label, sub_visible and has_active_sub)
	ui.set_audio_tracks_list(audio_tracks)
	rig.show_toast("Audio: " + cur_audio_label)
	rig.request_console_redraw()


func _cycle_audio_track() -> void:
	if not player or audio_tracks.is_empty():
		return
	var cur_idx := -1
	for i in range(audio_tracks.size()):
		if bool(audio_tracks[i].get("selected", false)):
			cur_idx = i
			break
	var nxt := (cur_idx + 1) % audio_tracks.size()
	var id := int(audio_tracks[nxt].get("id", 1))
	_select_audio_track(id)


func _toggle_sub_visibility() -> void:
	if not player:
		return
	if sub_tracks.is_empty():
		rig.show_toast("No subtitle tracks")
		return
	if sub_visible and has_active_sub:
		sub_visible = false
	else:
		if not has_active_sub:
			var first_sub: Dictionary = sub_tracks[0]
			active_sub_id = int(first_sub.get("id", 1))
			active_sub_is_bitmap = _is_bitmap_sub_codec(String(first_sub.get("codec", "")))
			player.set_sub_track(active_sub_id)
			has_active_sub = true
			cur_sub_label = _short_track_name(first_sub, sub_tracks.size() > 1)
		sub_visible = true
	_apply_3d_sub_routing()
	ui.set_track_labels(cur_audio_label, cur_sub_label, sub_visible and has_active_sub)
	rig.show_toast("Subtitles: " + ("ON" if sub_visible else "OFF"), 1.1)
	rig.request_console_redraw()


func _cycle_sub_track() -> void:
	if not player:
		return
	if sub_tracks.is_empty():
		rig.show_toast("No subtitle tracks")
		return
	var cur_idx := -1
	for i in range(sub_tracks.size()):
		if bool(sub_tracks[i].get("selected", false)):
			cur_idx = i
			break
	var nxt := (cur_idx + 1) % sub_tracks.size()
	var sub_item: Dictionary = sub_tracks[nxt]
	active_sub_id = int(sub_item.get("id", 1))
	active_sub_is_bitmap = _is_bitmap_sub_codec(String(sub_item.get("codec", "")))
	player.set_sub_track(active_sub_id)
	has_active_sub = true
	sub_visible = true
	cur_sub_label = _short_track_name(sub_item, sub_tracks.size() > 1)
	_apply_3d_sub_routing()
	ui.set_track_labels(cur_audio_label, cur_sub_label, true)
	rig.show_toast("Sub: " + cur_sub_label, 1.2)
	rig.request_console_redraw()


func _toggle_pin_folder(folder_path: String) -> void:
	var pins: Array = cfg.get("pinned_folders", [])
	if folder_path in pins:
		pins.erase(folder_path)
		rig.show_toast("Unpinned: " + folder_path.get_file(), 1.2)
	else:
		pins.append(folder_path)
		rig.show_toast("Pinned: " + folder_path.get_file(), 1.2)
	cfg["pinned_folders"] = pins
	ui.set_pinned_folders(pins)
	_save_settings()


func _detect_stereo_mode(path: String, w: int, h: int) -> int:
	# 1. Consult ffprobe container/stream stereo_mode metadata first
	if meta_prober and not path.is_empty():
		var probed: Dictionary = meta_prober.get_cached(path)
		if not probed.is_empty():
			var pm := int(probed.get("stereo_mode", -1))
			if pm > 0:
				return pm
	# 2. Filename tokens
	var low := path.get_file().to_lower()
	if low.contains("full-sbs") or low.contains("full_sbs") or low.contains("full.sbs") or low.contains("fsbs") or low.contains("f-sbs"):
		return 2
	if low.contains("half-sbs") or low.contains("half_sbs") or low.contains("half.sbs") or low.contains("hsbs") or low.contains("h-sbs"):
		return 1
	if low.contains("full-ou") or low.contains("full_ou") or low.contains("full.ou") or low.contains("fou") or low.contains("f-ou"):
		return 4
	if low.contains("half-ou") or low.contains("half_ou") or low.contains("half.ou") or low.contains("hou") or low.contains("h-ou"):
		return 3
	if low.contains("sbs"):
		return 2 if (h > 0 and float(w) / float(h) >= 3.0) else 1
	if low.contains("tab") or low.contains("over-under") or low.contains("over_under"):
		return 4 if (h >= 1440 and float(w) / float(h) <= 1.05) else 3
	# 3. Geometry heuristic for unlabeled Full-SBS / Full-OU files
	if h > 0:
		var r := float(w) / float(h)
		if r >= 3.0:
			return 2
		if h >= 1440 and r <= 1.05:
			return 4
	return 0


func _resolve_stereo_and_aspect() -> void:
	var sel := int(cfg.get("stereo_mode", -1))
	if sel == -1:
		current_stereo_resolved = _detect_stereo_mode(current_file, video_w, video_h)
	else:
		current_stereo_resolved = sel

	ui.set_active_stereo_resolved(current_stereo_resolved)

	var aspect_mode := int(cfg.get("aspect_override", 0))
	var eff_aspect := video_aspect
	if aspect_mode == 1:
		eff_aspect = 16.0 / 9.0
	elif aspect_mode == 2:
		eff_aspect = 2.39
	elif aspect_mode == 3:
		eff_aspect = 1.85
	elif aspect_mode == 4:
		eff_aspect = 4.0 / 3.0
	else:
		# Auto aspect: Full-SBS is double-width (divide by 2), Full-OU is double-height (multiply by 2)
		if current_stereo_resolved == 2:
			eff_aspect = video_aspect * 0.5
		elif current_stereo_resolved == 4:
			eff_aspect = video_aspect * 2.0

	var bounds := hall.get_screen_width_bounds(eff_aspect)
	var eff_w := clampf(float(cfg.get("screen_size", 16.5)), bounds.x, bounds.y)
	cfg["screen_size"] = eff_w
	ui.set_screen_size_range(bounds.x, bounds.y, eff_w)
	hall.set_screen_geometry(eff_w, eff_aspect, float(cfg.get("screen_curve", 0.18)))
	_push_shader_params()


func _push_shader_params() -> void:
	hall.set_screen_shader_params(
		current_stereo_resolved,
		bool(cfg.get("swap_eyes", false)),
		int(cfg.get("desktop_preview_mode", 0)),
		rig.xr_active,
		float(cfg.get("brightness", 1.0)),
		float(cfg.get("contrast", 1.0)),
		float(cfg.get("saturation", 1.0))
	)


func _update_house_lights_auto() -> void:
	if not bool(cfg.get("auto_dim", true)):
		hall.set_house_lights(float(cfg.get("house_lights", 0.72)))
		return
	var playing: bool = (player != null and player.is_loaded() and not player.is_paused())
	if playing and not rig.console_visible:
		# Turn ALL house lights completely OFF during playback (0 ms GPU cost!)
		hall.set_house_lights(0.0)
	elif playing and rig.console_visible:
		hall.set_house_lights(0.16)
	else:
		# Rich warm intermission lighting when paused or browsing
		hall.set_house_lights(maxf(float(cfg.get("house_lights", 0.72)), 0.75))


func _toggle_console() -> void:
	_set_console_visible(not rig.console_visible)


func _set_console_visible(vis: bool) -> void:
	if not vis and ui:
		ui.close_vr_keyboard()
	if vis:
		rig.place_console_in_front()
	rig.set_console_visible(vis)
	_update_house_lights_auto()


func _on_toggle_pause() -> void:
	if not player or not player.is_loaded():
		return
	player.toggle_pause()
	var paused_now: bool = player.is_paused()
	_last_paused_state = paused_now
	rig.show_toast("Paused" if paused_now else "Playing", 1.2)
	_update_house_lights_auto()


func _on_seek_relative(secs: float) -> void:
	if not player or not player.is_loaded():
		return
	player.seek_relative(secs)
	var sign_str := "+" if secs > 0 else ""
	rig.show_toast("Seek %s%ds  (%s)" % [sign_str, int(secs), ConsoleUI.format_time(maxf(0.0, player.get_time_pos() + secs))], 1.4)


func _on_volume_step(dv: float) -> void:
	var v := clampf(float(cfg.get("volume", 85.0)) + dv, 0.0, 150.0)
	cfg["volume"] = v
	ui.set_volume_display(v)
	if player:
		player.set_volume(v)
	rig.show_toast("Volume %d%%" % int(roundf(v)), 1.0)


func _on_recenter() -> void:
	rig.set_seat_position(hall.get_seat_position(int(cfg.get("seat_idx", 1))), true)
	rig.show_toast("View recentered", 1.2)


# ============================================================================
# Settings & Recent History Persistence
# ============================================================================

func _load_settings() -> void:
	cfg = DEFAULT_SETTINGS.duplicate(true)
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var fa := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if not fa:
		return
	var parsed = JSON.parse_string(fa.get_as_text())
	if parsed is Dictionary:
		for k in parsed.keys():
			if k != "jf_token":
				cfg[k] = parsed[k]
		if parsed.has("jf_token"):
			# Scrub any legacy plaintext jf_token immediately on startup!
			cfg.erase("jf_token")
			_save_settings()


func _save_settings() -> void:
	cfg.erase("jf_token")
	var fa := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if fa:
		fa.store_string(JSON.stringify(cfg, "\t"))


func _add_to_recent(path: String) -> void:
	var rec: Array = cfg.get("recent", [])
	var existing_stereo := _get_file_stereo_mode(path)
	var filtered: Array = []
	for item in rec:
		if item is Dictionary and String(item.get("path", "")) != path:
			filtered.append(item)
	filtered.insert(0, { "path": path, "pos": 0.0, "dur": 0.0, "stereo": existing_stereo })
	if filtered.size() > 20:
		filtered.resize(20)
	cfg["recent"] = filtered
	ui.set_recent_movies(filtered)


func _update_recent_position() -> void:
	if current_file.is_empty() or not player:
		return
	var rec: Array = cfg.get("recent", [])
	for item in rec:
		if item is Dictionary and String(item.get("path", "")) == current_file:
			item["pos"] = player.get_time_pos()
			item["dur"] = player.get_duration()
			break


func _get_file_stereo_mode(path: String) -> int:
	var rec: Array = cfg.get("recent", [])
	for item in rec:
		if item is Dictionary and String(item.get("path", "")) == path:
			return int(item.get("stereo", -1))
	return -1


func _remember_file_stereo_mode(path: String, mode: int) -> void:
	if path.is_empty():
		return
	var rec: Array = cfg.get("recent", [])
	for item in rec:
		if item is Dictionary and String(item.get("path", "")) == path:
			item["stereo"] = mode
			break


# ============================================================================
# Automated Visual Render Verification (--capture-shots <dir>)
# ============================================================================

func _process_capture_shots(delta: float) -> void:
	capture_timer += delta
	match capture_phase:
		1:
			if capture_timer >= 0.1 and rig.console_visible:
				_on_theater_preset_changed(0)
				_set_console_visible(false)
				hall.set_house_lights(0.0, true)
				if player and not sub_tracks.is_empty():
					_toggle_sub_visibility()
			if capture_timer >= 1.8 and rd_tex_y[0].is_valid():
				_save_shot("shot_cinema_playing.png")
				if player:
					player.set_paused(true)
				hall.set_house_lights(0.88, true)
				capture_phase = 2
				capture_timer = 0.0
		2:
			if capture_timer >= 0.55:
				_save_shot("shot_cinema_paused.png")
				# Turn camera around toward rear projection booth to verify volumetric projector beam + carpet + rough walls!
				if player:
					player.set_paused(false)
				hall.set_house_lights(0.0, true)
				rig.desktop_camera.position = hall.get_seat_position(1)
				rig.desktop_camera.look_at(Vector3(0.0, hall.room_height - 2.2, hall.room_back_z), Vector3.UP)
				capture_phase = 3
				capture_timer = 0.0
		3:
			if capture_timer >= 0.65:
				_save_shot("shot_projector_beam.png")
				if player:
					player.set_paused(true)
				hall.set_house_lights(0.88, true)
				rig.set_seat_position(hall.get_seat_position(1), true)
				_set_console_visible(true)
				ui.set_tab(1)
				rig.request_console_redraw()
				capture_phase = 4
				capture_timer = 0.0
		4:
			if capture_timer >= 0.55:
				_save_shot("shot_cinema_settings.png")
				ui.set_tab(0)
				ui.show_jellyfin()
				ui._jf_url_edit.text = ""
				ui.set_jellyfin_discovered_servers([
					{ "name": "HomeJellyfin", "url": "http://192.168.1.42:8096", "version": "10.10.3" },
					{ "name": "NAS-Media", "url": "http://192.168.1.90:8096", "version": "10.10.3" },
				])
				ui.vr_keyboard.open_for(ui._jf_url_edit, "JELLYFIN SERVER URL")
				rig.request_console_redraw()
				capture_phase = 5
				capture_timer = 0.0
		5:
			if capture_timer >= 0.55:
				_save_shot("shot_jellyfin_keyboard.png")
				ui.close_vr_keyboard()
				print("[Capture] Saved verification screenshots to ", capture_dir)
				_clean_quit()
				capture_phase = 0
				_clean_quit()


func _save_shot(filename: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var out_path := capture_dir.path_join(filename)
	img.save_png(out_path)
	print("[Capture] Saved ", out_path, " (", img.get_width(), "x", img.get_height(), ")")
