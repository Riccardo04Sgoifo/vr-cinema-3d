extends SceneTree

func _nv12_to_rgb(y_data: PackedByteArray, uv_data: PackedByteArray, w: int, uvw: int, uvh: int, x: int, y: int) -> Vector3:
	var yv := y_data[y * w + x] / 255.0
	var cx := x / 2
	var cy := y / 2
	var cb := (uv_data[cy * uvw + cx] / 255.0) - 0.5
	var cr := (uv_data[(uvh + cy) * uvw + cx] / 255.0) - 0.5
	return Vector3(
		clampf(yv + 1.5748 * cr, 0.0, 1.0),
		clampf(yv - 0.187324 * cb - 0.468124 * cr, 0.0, 1.0),
		clampf(yv + 1.8556 * cb, 0.0, 1.0)
	)

func _init() -> void:
	print("=== MpvCinemaPlayer Headless NV12 Verification ===")
	var sample := ProjectSettings.globalize_path("res://").simplify_path().get_base_dir().path_join("samples/test_h265_full_sbs.mkv")
	if not ClassDB.class_exists("MpvCinemaPlayer"):
		printerr("FAIL: MpvCinemaPlayer class not registered")
		quit(2)
		return

	var player = ClassDB.instantiate("MpvCinemaPlayer")
	if player == null or not player.initialize():
		printerr("FAIL: initialize()")
		quit(3)
		return
	print("OK: initialized libmpv + headless EGL + NV12 shaders")

	player.set_mute(true)
	if not player.load_file(sample):
		printerr("FAIL: load_file(): ", player.get_last_error())
		player.shutdown()
		quit(5)
		return

	var got_frame := false
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline:
		if player.poll_frame():
			if player.get_video_width() >= 3840 and player.get_video_height() >= 1080:
				got_frame = true
				break
		OS.delay_msec(25)

	if not got_frame:
		printerr("FAIL: Timed out waiting for frame. err=", player.get_last_error())
		player.shutdown()
		quit(6)
		return

	var w: int = player.get_video_width()
	var h: int = player.get_video_height()
	var uvw: int = player.get_uv_width()
	var uvh: int = player.get_uv_height()
	var y_data: PackedByteArray = player.get_frame_y_data()
	var uv_data: PackedByteArray = player.get_frame_uv_data()
	var codec: String = player.get_video_codec()
	var tracks_json: String = player.get_tracks_json()

	var expected_y := w * h
	var expected_uv := uvw * uvh * 2
	var rgb_top := _nv12_to_rgb(y_data, uv_data, w, uvw, uvh, 10, 40)
	var rgb_bot := _nv12_to_rgb(y_data, uv_data, w, uvw, uvh, 10, h - 40)
	var amb_full: PackedColorArray = player.get_ambient_zones(0)
	var amb_sbs: PackedColorArray = player.get_ambient_zones(1)

	print("RES: ", w, "x", h, " UV: ", uvw, "x", uvh, " codec=", codec)
	print("BYTES: Y=", y_data.size(), " (expect ", expected_y, ")  UV=", uv_data.size(), " (expect ", expected_uv, ")")
	print("NV12 TOP-LEFT=", rgb_top, " (expect blue)  BOT-LEFT=", rgb_bot, " (expect orange)")
	print("AMB FULL R=", amb_full[1], "  AMB SBS R=", amb_sbs[1])

	var ok := true
	if w != 3840 or h != 1080 or uvw != 1920 or uvh != 540:
		printerr("FAIL: Unexpected resolution/UV dimensions")
		ok = false
	if y_data.size() != expected_y or uv_data.size() != expected_uv:
		printerr("FAIL: Plane byte size mismatch")
		ok = false
	if codec.to_lower().find("hevc") == -1:
		printerr("FAIL: Expected hevc codec, got: ", codec)
		ok = false
	if rgb_top.z <= rgb_top.x or rgb_bot.x <= rgb_bot.z:
		printerr("FAIL: NV12 orientation or chroma conversion wrong!")
		ok = false
	if amb_full[1].is_equal_approx(amb_sbs[1]):
		printerr("FAIL: Expected distinct Full vs SBS ambient colors")
		ok = false

	player.set_paused(true)
	player.seek_absolute(2.0)
	OS.delay_msec(300)
	print("SEEK t_after=", player.get_time_pos(), " paused=", player.is_paused())
	if not player.is_paused():
		printerr("FAIL: Expected paused=true")
		ok = false

	player.set_sub_visibility(false)
	OS.delay_msec(100)
	if player.is_sub_visible():
		printerr("FAIL: Expected is_sub_visible() == false")
		ok = false
	player.set_sub_visibility(true)
	OS.delay_msec(100)
	if not player.is_sub_visible():
		printerr("FAIL: Expected is_sub_visible() == true")
		ok = false
	print("SUB_VIS_TOGGLE=OK")

	var tracks_parsed = JSON.parse_string(tracks_json)
	var has_audio := false
	var has_sub := false
	if tracks_parsed is Array:
		for t in tracks_parsed:
			if t.get("type", "") == "audio": has_audio = true
			if t.get("type", "") == "sub": has_sub = true
	if not has_audio or not has_sub:
		printerr("FAIL: Missing audio/sub track")
		ok = false

	# Test 16x9 ambient lightmap grid
	var g_full: PackedByteArray = player.get_ambient_grid(0)
	var g_sbs: PackedByteArray = player.get_ambient_grid(1)
	if g_full.size() != 16 * 9 * 4 or g_sbs.size() != 16 * 9 * 4:
		printerr("FAIL: Ambient grid size mismatch: ", g_full.size(), " / ", g_sbs.size())
		ok = false
	else:
		print("AMBIENT_GRID=OK (", g_full.size(), " bytes)")

	# Test SRT text subtitle reading for 3D Label3D
	player.set_sub_track(1)
	player.set_mpv_sub_burnin(false)
	player.seek_absolute(1.0)
	OS.delay_msec(350)
	var sub_txt: String = player.get_sub_text()
	print("SUB_TEXT='", sub_txt, "'")
	if sub_txt.is_empty():
		printerr("FAIL: Expected non-empty SRT sub-text at t=1.0s")
		ok = false

	# Optional Blu-ray PGS bitmap subtitle check (set TEST_PGS_MKV=/path/to/bluray.mkv to run)
	var rpo := OS.get_environment("TEST_PGS_MKV")
	if not rpo.is_empty() and FileAccess.file_exists(rpo):
		player.load_file(rpo)
		player.set_mute(true)
		OS.delay_msec(400)
		player.seek_absolute(122.0)
		player.set_paused(false)
		player.configure_bitmap_sub(rpo, 1, true)
		var got_pgs := false
		var pgs_deadline := Time.get_ticks_msec() + 6000
		while Time.get_ticks_msec() < pgs_deadline:
			if player.poll_sub_bitmap() and player.has_sub_bitmap():
				var sw: int = player.get_sub_bitmap_width()
				var sh: int = player.get_sub_bitmap_height()
				var sd: PackedByteArray = player.get_sub_bitmap_data()
				var alpha_px := 0
				for i in range(3, sd.size(), 4):
					if sd[i] > 20:
						alpha_px += 1
				print("PGS_BITMAP: ", sw, "x", sh, " alpha_pixels=", alpha_px)
				if alpha_px > 500:
					got_pgs = true
					break
			OS.delay_msec(40)
		player.configure_bitmap_sub("", 0, false)
		if not got_pgs:
			printerr("FAIL: Did not decode visible PGS subtitle bitmap from RPO at t=122s")
			ok = false
		else:
			print("PGS_3D_SUB=OK")

	player.shutdown()
	if ok:
		print("=== ALL HEADLESS NV12 CHECKS PASSED ===")
		quit(0)
	else:
		quit(7)
