class_name ConsoleUI
extends Control

# Polished VR-friendly Dark-Glass Cinema Console UI (1400 x 860)
# Renders inside the floating 3D SubViewport for effortless laser or desktop clicking.

signal file_selected(path: String, resume_pos: float)
signal stream_selected(url: String, title: String)
signal open_os_picker_requested
signal hide_ui_requested
signal play_pause_requested
signal seek_relative_requested(seconds: float)
signal seek_absolute_requested(seconds: float)
signal volume_changed(vol: float)
signal mute_toggled
signal stereo_mode_changed(mode: int)  # -1=Auto, 0=2D, 1=Half-SBS, 2=Full-SBS, 3=Half-OU, 4=Full-OU
signal swap_eyes_changed(swap: bool)
signal desktop_preview_changed(mode: int)
signal aspect_override_changed(aspect_mode: int)  # 0=Auto, 1=16:9, 2=2.39:1, 3=1.85:1, 4=4:3
signal theater_preset_changed(preset_idx: int)
signal seat_selected(seat_idx: int)
signal recenter_requested
signal screen_size_changed(width_m: float)
signal screen_curve_changed(curve_01: float)
signal ambient_intensity_changed(intensity: float)
signal ambient_smoothing_changed(smoothing: float)
signal house_lights_changed(level: float)
signal auto_dim_changed(enabled: bool)
signal exit_signs_changed(visible: bool)
signal picture_changed(brightness: float, contrast: float, saturation: float)
signal reset_defaults_requested
signal audio_track_cycle_requested
signal audio_track_selected(track_id: int)
signal audio_device_selected(dev_name: String)
signal audio_devices_refresh_requested
signal audio_channels_changed(channels_mode: String)
signal audio_night_mode_changed(enabled: bool)
signal audio_delay_changed(seconds: float)
signal sub_track_cycle_requested
signal sub_visibility_toggled
signal folder_changed(path: String)
signal recursive_toggled(enabled: bool)
signal library_view_mode_changed(grid_mode: bool)
signal refresh_metadata_requested(paths: Array)
signal youtube_search_requested(query: String)
signal jellyfin_connect_requested(url: String, user: String, password: String)
signal jellyfin_quick_connect_requested(url: String)
signal jellyfin_logout_requested
signal jellyfin_library_selected(lib_id: String, lib_name: String)
signal jellyfin_item_opened(item: Dictionary)
signal jellyfin_search_requested(query: String)
signal jellyfin_lan_scan_requested
signal online_metadata_toggled(enabled: bool)
signal sub_3d_changed(enabled: bool)
signal sub_depth_changed(depth_m: float)
signal sub_scale_changed(scale_mult: float)
signal sub_y_offset_changed(offset_m: float)
signal pin_folder_toggled(path: String)
signal ui_changed

const VIDEO_EXTS := ["mkv", "mp4", "mov", "webm", "avi", "m4v", "ts", "m2ts", "mpg", "mpeg", "flv", "wmv", "ogv"]
const STEREO_LABELS := { -1: "Auto", 0: "2D", 1: "Half-SBS", 2: "Full-SBS", 3: "Half-OU", 4: "Full-OU" }
const ASPECT_LABELS := ["Auto", "16:9", "2.39:1", "1.85:1", "4:3"]
const PREVIEW_LABELS := ["Left Eye", "Right Eye", "Anaglyph", "Raw Split"]
const THEATER_NAMES := ["Grand", "Giant", "Multiplex", "VIP"]
const SEAT_NAMES := ["Front", "Sweet Spot", "Rear", "Top Row"]
const AUDIO_CHANNEL_OPTIONS := [
	{ "label": "Auto", "value": "auto-safe" },
	{ "label": "Stereo (VR)", "value": "stereo" },
	{ "label": "5.1", "value": "5.1" },
	{ "label": "7.1", "value": "7.1" },
]

# Palette (sleek translucent smoked-glass with subtle 3D elevation shadows)
const COL_BG := Color(0.042, 0.052, 0.075, 0.78)
const COL_SURFACE := Color(0.075, 0.090, 0.128, 0.72)
const COL_SURFACE_ALT := Color(0.115, 0.138, 0.192, 0.78)
const COL_BORDER := Color(0.38, 0.46, 0.62, 0.86)
const COL_ACCENT := Color(0.95, 0.62, 0.22)
const COL_ACCENT_DIM := Color(0.38, 0.26, 0.10, 0.95)
const COL_BLUE := Color(0.30, 0.68, 0.98)
const COL_TEXT := Color(0.94, 0.95, 0.98)
const COL_MUTED := Color(0.62, 0.66, 0.76)

# Header refs
var title_label: Label
var badge_label: Label
var status_label: Label
var tab_lib_btn: Button
var tab_cinema_btn: Button
var tab_audio_btn: Button
var tab_library: Control
var tab_cinema: Control
var tab_audio: Control

# Bottom bar refs
var play_btn: Button
var seek_slider: HSlider
var time_label: Label
var dur_label: Label
var vol_slider: HSlider
var mute_btn: Button
var quick_stereo_btn: Button
var quick_audio_btn: Button
var quick_cc_btn: Button
var quick_sub_btn: Button
var _dragging_seek := false

# Library refs
var path_label: Label
var filter_edit: LineEdit
var recursive_btn: Button
var view_mode_btn: Button
var pin_btn: Button
var refresh_meta_btn: Button
var meta_info_btn: Button
var _meta_info_banner: PanelContainer
var _local_tool_row: HBoxContainer
var _yt_panel: VBoxContainer
var _yt_search_edit: LineEdit
var _yt_status_label: Label
var _jf_panel: VBoxContainer
var _jf_login_box: HBoxContainer
var _jf_url_edit: LineEdit
var _jf_user_edit: LineEdit
var _jf_pass_edit: LineEdit
var _jf_scan_btn: Button
var _jf_qc_btn: Button
var _jf_logout_btn: Button
var _jf_qc_banner: PanelContainer
var _jf_qc_label: Label
var _jf_discovered_row: HBoxContainer
var _jf_status_label: Label
var _jf_libs_row: HBoxContainer
var _jf_search_edit: LineEdit
var _jf_nav_stack: Array[Dictionary] = []  # [{ id, name }]
var _jf_current_libs: Array = []
var _jf_cards: Dictionary = {}  # item_id -> { poster_rect, poster_ph }
var _yt_cards: Dictionary = {}  # video_id -> { poster_rect, poster_ph }
var vr_keyboard: VRKeyboard = null
var recursive_mode := false
var grid_view_mode := false
var meta_first_sort := true
var pinned_folders: Array = []
var places_vbox: VBoxContainer
var sort_mode := 0  # 0=Name, 1=Size, 2=Date
var sort_btns: Array[Button] = []
var place_btns: Dictionary = {}
var library_scroll: ScrollContainer
var file_list_vbox: VBoxContainer
var _file_row_meta: Dictionary = {}  # path -> { badge_box, meta_lb, name_lb, sub_lb, poster_rect, poster_placeholder, size_str, subfolder }
var _meta_prober: MediaMetadata = null
var _online_meta: OnlineMetadata = null
var _yt_client: YouTubeClient = null
var _jf_client: JellyfinClient = null
var _info_card: PanelContainer
var _info_poster: TextureRect
var _info_title: Label
var _info_sub: Label
var _info_plot: Label
var current_dir := ""
var library_mode := "local"  # "local", "recent", "youtube", "jellyfin"
var showing_recent := false
var recent_movies: Array = []

# Incremental non-freezing directory scan & batch UI loader
var _scan_thread: Thread = null
var _scan_serial := 0
var _pending_dirs: Array = []
var _pending_files: Array = []
var _pending_dgrid: GridContainer = null
var _pending_mgrid: GridContainer = null
var _pending_total := 0
var _pending_built := 0
var _pending_paths_all: Array[String] = []
var _scroll_accum := 0.0

# Cinema settings refs
var theater_btns: Array[Button] = []
var theater_spec_label: Label
var stereo_btns: Dictionary = {}
var swap_check: CheckButton
var preview_btns: Array[Button] = []
var aspect_btns: Array[Button] = []
var seat_btns: Array[Button] = []
var screen_size_slider: HSlider
var screen_curve_slider: HSlider
var ambient_slider: HSlider
var ambient_smooth_slider: HSlider
var house_lights_slider: HSlider
var auto_dim_check: CheckButton
var exit_signs_check: CheckButton
var online_meta_check: CheckButton
var sub_3d_check: CheckButton
var sub_depth_slider: HSlider
var sub_scale_slider: HSlider
var sub_y_slider: HSlider
var bright_slider: HSlider
var contrast_slider: HSlider
var sat_slider: HSlider
var _val_labels: Dictionary = {}

# Audio tab refs
var audio_dev_scroll: ScrollContainer
var audio_dev_vbox: VBoxContainer
var audio_dev_active_label: Label
var audio_track_vbox: VBoxContainer
var audio_vol_slider: HSlider
var audio_mute_check: CheckButton
var audio_channel_btns: Dictionary = {}
var audio_night_check: CheckButton
var audio_delay_slider: HSlider
var _audio_devices: Array = []
var _active_audio_device := "auto"
var _active_audio_channels := "auto-safe"

# Current state cache
var _is_playing := false
var _is_muted := false
var _duration := 0.0
var _stereo_selection := -1
var _active_stereo_resolved := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	custom_minimum_size = Vector2(1400, 860)
	clip_contents = true
	_build_ui()
	set_tab(0)
	var default_dir := _default_videos_dir()
	browse_directory(default_dir)


func _exit_tree() -> void:
	if _scan_thread and _scan_thread.is_started():
		_scan_thread.wait_to_finish()
		_scan_thread = null


func _process(_delta: float) -> void:
	# Gradually build up to 16 library items per frame so large folders (100-500+ videos) never freeze VR!
	if _pending_dirs.is_empty() and _pending_files.is_empty():
		return
	var budget := 16
	while budget > 0 and not _pending_dirs.is_empty():
		var d: Dictionary = _pending_dirs.pop_front()
		_emit_dir_item(d)
		_pending_built += 1
		budget -= 1
	while budget > 0 and not _pending_files.is_empty():
		var f: Dictionary = _pending_files.pop_front()
		_emit_file_item(f)
		_pending_built += 1
		budget -= 1
	if _pending_dirs.is_empty() and _pending_files.is_empty():
		if library_mode == "local":
			path_label.text = current_dir
	else:
		if library_mode == "local":
			path_label.text = "%s  (Loading %d / %d...)" % [current_dir, _pending_built, _pending_total]
	ui_changed.emit()


func _style_box(bg: Color, border: Color = Color.TRANSPARENT, radius: int = 10, border_w: int = 1, pad: int = 10, shadow: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w if border.a > 0.01 else 0)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(pad)
	if shadow > 0:
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.34)
		sb.shadow_size = shadow
		sb.shadow_offset = Vector2(0, 3)
	return sb


func _style_button(btn: Button, active: bool = false, font_size: int = 18, pad: int = 10) -> void:
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", COL_TEXT if not active else Color(0.06, 0.05, 0.04))
	btn.add_theme_color_override("font_hover_color", Color.WHITE if not active else Color(0.04, 0.04, 0.04))
	btn.add_theme_color_override("font_pressed_color", Color.WHITE if not active else Color(0.04, 0.04, 0.04))
	btn.focus_mode = Control.FOCUS_NONE
	if active:
		btn.add_theme_stylebox_override("normal", _style_box(COL_ACCENT, COL_ACCENT, 8, 1, pad))
		btn.add_theme_stylebox_override("hover", _style_box(COL_ACCENT.lightened(0.12), COL_ACCENT, 8, 1, pad))
		btn.add_theme_stylebox_override("pressed", _style_box(COL_ACCENT.darkened(0.10), COL_ACCENT, 8, 1, pad))
	else:
		btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE_ALT, COL_BORDER, 8, 1, pad))
		btn.add_theme_stylebox_override("hover", _style_box(COL_SURFACE_ALT.lightened(0.16), COL_ACCENT.lerp(COL_BORDER, 0.45), 8, 1, pad))
		btn.add_theme_stylebox_override("pressed", _style_box(COL_ACCENT_DIM, COL_ACCENT, 8, 1, pad))


func _style_slider(sl: HSlider) -> void:
	sl.focus_mode = Control.FOCUS_NONE
	sl.custom_minimum_size.y = 26
	sl.add_theme_stylebox_override("slider", _style_box(Color(0.16, 0.19, 0.25), Color.TRANSPARENT, 6, 0, 5))
	sl.add_theme_stylebox_override("grabber_area", _style_box(COL_ACCENT, Color.TRANSPARENT, 6, 0, 5))
	sl.add_theme_stylebox_override("grabber_area_highlight", _style_box(COL_ACCENT.lightened(0.15), Color.TRANSPARENT, 6, 0, 5))


func _make_label(txt: String, font_size: int = 18, col: Color = COL_TEXT) -> Label:
	var lb := Label.new()
	lb.text = txt
	lb.add_theme_font_size_override("font_size", font_size)
	lb.add_theme_color_override("font_color", col)
	return lb


func _build_ui() -> void:
	var root_panel := PanelContainer.new()
	root_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_panel.clip_contents = true
	root_panel.add_theme_stylebox_override("panel", _style_box(COL_BG, COL_BORDER, 18, 2, 18))
	add_child(root_panel)

	var main_vbox := VBoxContainer.new()
	main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.clip_contents = true
	main_vbox.add_theme_constant_override("separation", 14)
	root_panel.add_child(main_vbox)

	# ── Header Strip ─────────────────────────────────────────
	var header := PanelContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.clip_contents = true
	header.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 12, 1, 12))
	main_vbox.add_child(header)

	var hbox := HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 12)
	header.add_child(hbox)

	var brand := _make_label("VR CINEMA 3D", 22, COL_ACCENT)
	hbox.add_child(brand)

	var sep := VSeparator.new()
	hbox.add_child(sep)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.custom_minimum_size.x = 0
	title_box.clip_contents = true
	title_box.add_theme_constant_override("separation", 2)
	title_label = _make_label("Select a movie to start", 18, COL_TEXT)
	title_label.custom_minimum_size.x = 0
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	badge_label = _make_label("No media loaded  •  H.265 / HEVC 10-bit, AV1, H.264, SBS & OU 3D", 13, COL_BLUE)
	badge_label.custom_minimum_size.x = 0
	badge_label.clip_text = true
	badge_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_box.add_child(title_label)
	title_box.add_child(badge_label)
	hbox.add_child(title_box)

	var status_col := VBoxContainer.new()
	status_col.custom_minimum_size.x = 104
	status_col.alignment = BoxContainer.ALIGNMENT_CENTER
	status_col.add_theme_constant_override("separation", 1)
	status_label = _make_label("DESKTOP", 14, COL_MUTED)
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var drag_hint := _make_label("✥ Drag / Grip", 11, COL_MUTED.darkened(0.08))
	drag_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_col.add_child(status_label)
	status_col.add_child(drag_hint)
	hbox.add_child(status_col)

	tab_lib_btn = Button.new()
	tab_lib_btn.text = "Library"
	tab_lib_btn.custom_minimum_size = Vector2(96, 46)
	tab_lib_btn.pressed.connect(func(): set_tab(0))
	hbox.add_child(tab_lib_btn)

	tab_cinema_btn = Button.new()
	tab_cinema_btn.text = "Cinema & 3D"
	tab_cinema_btn.custom_minimum_size = Vector2(132, 46)
	tab_cinema_btn.pressed.connect(func(): set_tab(1))
	hbox.add_child(tab_cinema_btn)

	tab_audio_btn = Button.new()
	tab_audio_btn.text = "Audio"
	tab_audio_btn.custom_minimum_size = Vector2(84, 46)
	tab_audio_btn.pressed.connect(func(): set_tab(2))
	hbox.add_child(tab_audio_btn)

	var hdr_recenter_btn := Button.new()
	hdr_recenter_btn.text = "⌖ Recenter"
	hdr_recenter_btn.custom_minimum_size = Vector2(118, 46)
	_style_button(hdr_recenter_btn, false, 16, 7)
	hdr_recenter_btn.pressed.connect(func(): recenter_requested.emit())
	hbox.add_child(hdr_recenter_btn)

	var hide_btn := Button.new()
	hide_btn.text = "Hide UI"
	hide_btn.custom_minimum_size = Vector2(92, 46)
	_style_button(hide_btn, false, 16, 7)
	hide_btn.pressed.connect(func(): hide_ui_requested.emit())
	hbox.add_child(hide_btn)

	# ── Center Content Stack ─────────────────────────────────
	var content_holder := Control.new()
	content_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.add_child(content_holder)

	tab_library = _build_library_tab()
	tab_library.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content_holder.add_child(tab_library)

	tab_cinema = _build_cinema_tab()
	tab_cinema.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content_holder.add_child(tab_cinema)

	tab_audio = _build_audio_tab()
	tab_audio.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content_holder.add_child(tab_audio)

	# ── Always-Visible Bottom Playback Bar ───────────────────
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 12, 1, 14))
	main_vbox.add_child(bar)

	var bar_vbox := VBoxContainer.new()
	bar_vbox.add_theme_constant_override("separation", 10)
	bar.add_child(bar_vbox)

	# Seek row
	var seek_row := HBoxContainer.new()
	seek_row.add_theme_constant_override("separation", 12)
	bar_vbox.add_child(seek_row)

	time_label = _make_label("00:00:00", 17, COL_TEXT)
	time_label.custom_minimum_size.x = 88
	seek_row.add_child(time_label)

	seek_slider = HSlider.new()
	seek_slider.min_value = 0.0
	seek_slider.max_value = 100.0
	seek_slider.step = 0.1
	seek_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_slider(seek_slider)
	seek_slider.drag_started.connect(func(): _dragging_seek = true)
	seek_slider.drag_ended.connect(func(_changed: bool):
		_dragging_seek = false
		seek_absolute_requested.emit(seek_slider.value)
	)
	seek_row.add_child(seek_slider)

	dur_label = _make_label("00:00:00", 17, COL_MUTED)
	dur_label.custom_minimum_size.x = 88
	dur_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	seek_row.add_child(dur_label)

	# Transport & quick-cycles row
	var ctrl_row := HBoxContainer.new()
	ctrl_row.add_theme_constant_override("separation", 10)
	bar_vbox.add_child(ctrl_row)

	var make_seek_btn := func(txt: String, secs: float) -> Button:
		var b := Button.new()
		b.text = txt
		b.custom_minimum_size = Vector2(72, 46)
		_style_button(b, false, 16, 6)
		b.pressed.connect(func(): seek_relative_requested.emit(secs))
		return b

	ctrl_row.add_child(make_seek_btn.call("-60s", -60.0))
	ctrl_row.add_child(make_seek_btn.call("-10s", -10.0))

	play_btn = Button.new()
	play_btn.text = "PLAY"
	play_btn.custom_minimum_size = Vector2(118, 46)
	_style_button(play_btn, true, 18, 8)
	play_btn.pressed.connect(func(): play_pause_requested.emit())
	ctrl_row.add_child(play_btn)

	ctrl_row.add_child(make_seek_btn.call("+10s", 10.0))
	ctrl_row.add_child(make_seek_btn.call("+60s", 60.0))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl_row.add_child(spacer)

	quick_stereo_btn = Button.new()
	quick_stereo_btn.text = "3D: Auto"
	quick_stereo_btn.custom_minimum_size = Vector2(150, 46)
	_style_button(quick_stereo_btn, false, 16, 8)
	quick_stereo_btn.pressed.connect(_cycle_stereo_mode)
	ctrl_row.add_child(quick_stereo_btn)

	quick_audio_btn = Button.new()
	quick_audio_btn.text = "Audio: --"
	quick_audio_btn.custom_minimum_size = Vector2(128, 46)
	_style_button(quick_audio_btn, false, 15, 6)
	quick_audio_btn.pressed.connect(func(): audio_track_cycle_requested.emit())
	ctrl_row.add_child(quick_audio_btn)

	quick_cc_btn = Button.new()
	quick_cc_btn.text = "CC: ON"
	quick_cc_btn.custom_minimum_size = Vector2(92, 46)
	_style_button(quick_cc_btn, true, 15, 6)
	quick_cc_btn.pressed.connect(func(): sub_visibility_toggled.emit())
	ctrl_row.add_child(quick_cc_btn)

	quick_sub_btn = Button.new()
	quick_sub_btn.text = "Sub: --"
	quick_sub_btn.custom_minimum_size = Vector2(114, 46)
	_style_button(quick_sub_btn, false, 15, 6)
	quick_sub_btn.pressed.connect(func(): sub_track_cycle_requested.emit())
	ctrl_row.add_child(quick_sub_btn)

	mute_btn = Button.new()
	mute_btn.text = "VOL"
	mute_btn.custom_minimum_size = Vector2(72, 46)
	_style_button(mute_btn, false, 16, 6)
	mute_btn.pressed.connect(func(): mute_toggled.emit())
	ctrl_row.add_child(mute_btn)

	vol_slider = HSlider.new()
	vol_slider.min_value = 0.0
	vol_slider.max_value = 150.0
	vol_slider.step = 1.0
	vol_slider.value = 85.0
	vol_slider.custom_minimum_size = Vector2(140, 34)
	vol_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_style_slider(vol_slider)
	vol_slider.value_changed.connect(func(v: float):
		set_volume_display(v)
		volume_changed.emit(v)
	)
	ctrl_row.add_child(vol_slider)

	# ── Floating Pop-Up VR On-Screen Keyboard Overlay ────────
	vr_keyboard = VRKeyboard.new()
	vr_keyboard.name = "VRKeyboard"
	vr_keyboard.anchor_left = 0.03
	vr_keyboard.anchor_right = 0.97
	vr_keyboard.anchor_top = 0.44
	vr_keyboard.anchor_bottom = 0.985
	vr_keyboard.offset_left = 0.0
	vr_keyboard.offset_right = 0.0
	vr_keyboard.offset_top = 0.0
	vr_keyboard.offset_bottom = 0.0
	vr_keyboard.keyboard_changed.connect(func(): ui_changed.emit())
	add_child(vr_keyboard)


func _attach_vr_keyboard(le: LineEdit, label_hint: String) -> void:
	if not le:
		return
	le.focus_entered.connect(func():
		if vr_keyboard:
			vr_keyboard.open_for(le, label_hint)
	)
	le.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and vr_keyboard:
				if vr_keyboard.is_open_for(le):
					vr_keyboard.call_deferred("sync_caret_preview")
				else:
					le.grab_focus()
					vr_keyboard.open_for(le, label_hint)
					vr_keyboard.call_deferred("sync_caret_preview")
	)


func close_vr_keyboard() -> void:
	if vr_keyboard and vr_keyboard.visible:
		vr_keyboard.close_keyboard()


func _build_library_tab() -> Control:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)

	# Left sidebar: Quick Places
	var sidebar := PanelContainer.new()
	sidebar.custom_minimum_size.x = 250
	sidebar.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 12, 1, 14))
	hbox.add_child(sidebar)

	var sb_vbox := VBoxContainer.new()
	sb_vbox.add_theme_constant_override("separation", 8)
	sidebar.add_child(sb_vbox)

	sb_vbox.add_child(_make_label("QUICK PLACES", 15, COL_MUTED))

	var places_scroll := ScrollContainer.new()
	places_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	places_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sb_vbox.add_child(places_scroll)

	places_vbox = VBoxContainer.new()
	places_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	places_vbox.add_theme_constant_override("separation", 7)
	places_scroll.add_child(places_vbox)

	_rebuild_places_sidebar()

	var picker_btn := Button.new()
	picker_btn.text = "Open OS File Picker"
	picker_btn.custom_minimum_size.y = 46
	_style_button(picker_btn, false, 16, 8)
	picker_btn.pressed.connect(func(): open_os_picker_requested.emit())
	sb_vbox.add_child(picker_btn)

	# Right file browser panel
	var browser := PanelContainer.new()
	browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	browser.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 12, 1, 14))
	hbox.add_child(browser)

	var br_vbox := VBoxContainer.new()
	br_vbox.add_theme_constant_override("separation", 10)
	browser.add_child(br_vbox)

	# Top path / filter / sort toolbar (Local & Recent modes)
	_local_tool_row = HBoxContainer.new()
	_local_tool_row.add_theme_constant_override("separation", 5)
	br_vbox.add_child(_local_tool_row)

	var up_btn := Button.new()
	up_btn.text = "↑ Up"
	up_btn.custom_minimum_size = Vector2(64, 42)
	_style_button(up_btn, false, 14, 5)
	up_btn.pressed.connect(_go_up_directory)
	_local_tool_row.add_child(up_btn)

	var path_panel := PanelContainer.new()
	path_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_panel.custom_minimum_size.x = 0
	path_panel.clip_contents = true
	path_panel.add_theme_stylebox_override("panel", _style_box(COL_BG, COL_BORDER, 8, 1, 7))
	_local_tool_row.add_child(path_panel)
	path_label = _make_label("", 14, COL_MUTED)
	path_label.custom_minimum_size.x = 0
	path_label.clip_text = true
	path_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	path_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	path_panel.add_child(path_label)

	filter_edit = LineEdit.new()
	filter_edit.placeholder_text = "Filter..."
	filter_edit.custom_minimum_size = Vector2(96, 42)
	filter_edit.add_theme_font_size_override("font_size", 14)
	filter_edit.add_theme_stylebox_override("normal", _style_box(COL_BG, COL_BORDER, 8, 1, 7))
	filter_edit.add_theme_stylebox_override("focus", _style_box(COL_BG, COL_ACCENT, 8, 1, 7))
	filter_edit.text_changed.connect(func(_t: String): _refresh_listing())
	_attach_vr_keyboard(filter_edit, "FILTER LIBRARY")
	_local_tool_row.add_child(filter_edit)

	view_mode_btn = Button.new()
	view_mode_btn.text = "⊞ Grid"
	view_mode_btn.custom_minimum_size = Vector2(74, 42)
	_style_button(view_mode_btn, false, 13, 5)
	view_mode_btn.pressed.connect(func():
		grid_view_mode = not grid_view_mode
		_update_view_mode_button()
		library_view_mode_changed.emit(grid_view_mode)
		_refresh_listing()
	)
	_local_tool_row.add_child(view_mode_btn)

	recursive_btn = Button.new()
	recursive_btn.text = "Subfolders"
	recursive_btn.custom_minimum_size = Vector2(92, 42)
	_style_button(recursive_btn, false, 13, 5)
	recursive_btn.pressed.connect(func():
		recursive_mode = not recursive_mode
		_style_button(recursive_btn, recursive_mode, 13, 5)
		recursive_toggled.emit(recursive_mode)
		_refresh_listing()
	)
	_local_tool_row.add_child(recursive_btn)

	pin_btn = Button.new()
	pin_btn.text = "📌 Pin"
	pin_btn.tooltip_text = "Save this folder to Quick Places on the left for 1-click access"
	pin_btn.custom_minimum_size = Vector2(74, 42)
	_style_button(pin_btn, false, 13, 5)
	pin_btn.pressed.connect(func():
		if library_mode == "local" and not current_dir.is_empty():
			pin_folder_toggled.emit(current_dir)
	)
	_local_tool_row.add_child(pin_btn)

	refresh_meta_btn = Button.new()
	refresh_meta_btn.text = "↻ Meta"
	refresh_meta_btn.tooltip_text = "Re-probe ffprobe & re-fetch IMDb/Wikipedia metadata for this folder"
	refresh_meta_btn.custom_minimum_size = Vector2(74, 42)
	_style_button(refresh_meta_btn, false, 13, 5)
	refresh_meta_btn.pressed.connect(func():
		if library_mode == "local":
			refresh_metadata_requested.emit(_pending_paths_all.duplicate())
	)
	_local_tool_row.add_child(refresh_meta_btn)

	meta_info_btn = Button.new()
	meta_info_btn.text = "?"
	meta_info_btn.tooltip_text = "How metadata & Pin work"
	meta_info_btn.custom_minimum_size = Vector2(34, 42)
	_style_button(meta_info_btn, false, 14, 4)
	meta_info_btn.pressed.connect(func():
		_meta_info_banner.visible = not _meta_info_banner.visible
		_style_button(meta_info_btn, _meta_info_banner.visible, 14, 4)
		ui_changed.emit()
	)
	_local_tool_row.add_child(meta_info_btn)

	var sort_names := ["Name", "Size", "Date"]
	for i in range(3):
		var sb := Button.new()
		sb.text = sort_names[i]
		sb.custom_minimum_size = Vector2(52, 42)
		var idx := i
		sb.pressed.connect(func():
			sort_mode = idx
			_update_sort_buttons()
			_refresh_listing()
		)
		_local_tool_row.add_child(sb)
		sort_btns.append(sb)
	_update_sort_buttons()

	# Dismissible Metadata & Pin Info Banner
	_meta_info_banner = PanelContainer.new()
	_meta_info_banner.visible = false
	_meta_info_banner.add_theme_stylebox_override("panel", _style_box(Color(0.06, 0.09, 0.14, 0.92), COL_BLUE, 8, 1, 10))
	br_vbox.add_child(_meta_info_banner)
	var mi_lb := _make_label(
		"Metadata: Local files are probed with ffprobe (resolution, codec, duration, 3D SBS/OU). Movie & TV series info/posters are fetched from IMDb + Wikipedia with strict title/year verification — unmatched items stay clean with no bogus match. Items with verified metadata appear at the top by default. Click '↻ Meta' to refresh.\n📌 Pin: Saves the current folder into Quick Places on the left sidebar for 1-click access. Subfolders hoists single-movie folders and keeps multi-episode TV folders grouped.",
		13, COL_TEXT
	)
	mi_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_meta_info_banner.add_child(mi_lb)

	# ── YouTube Top Controls (visible only in library_mode == "youtube") ──
	_yt_panel = VBoxContainer.new()
	_yt_panel.visible = false
	_yt_panel.add_theme_constant_override("separation", 6)
	br_vbox.add_child(_yt_panel)

	var yt_row := HBoxContainer.new()
	yt_row.add_theme_constant_override("separation", 6)
	_yt_panel.add_child(yt_row)

	_yt_search_edit = LineEdit.new()
	_yt_search_edit.placeholder_text = "Search YouTube or paste a YouTube video URL..."
	_yt_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_yt_search_edit.custom_minimum_size.y = 42
	_yt_search_edit.add_theme_font_size_override("font_size", 15)
	_yt_search_edit.add_theme_stylebox_override("normal", _style_box(COL_BG, COL_BORDER, 8, 1, 8))
	_yt_search_edit.add_theme_stylebox_override("focus", _style_box(COL_BG, COL_ACCENT, 8, 1, 8))
	_yt_search_edit.text_submitted.connect(func(q: String): _trigger_youtube_search(q))
	_attach_vr_keyboard(_yt_search_edit, "YOUTUBE SEARCH / URL")
	yt_row.add_child(_yt_search_edit)

	var yt_paste := Button.new()
	yt_paste.text = "📋 Paste"
	yt_paste.custom_minimum_size = Vector2(92, 42)
	_style_button(yt_paste, false, 14, 6)
	yt_paste.pressed.connect(func():
		var clip := DisplayServer.clipboard_get().strip_edges()
		if not clip.is_empty():
			_yt_search_edit.text = clip
			_trigger_youtube_search(clip)
	)
	yt_row.add_child(yt_paste)

	var yt_go := Button.new()
	yt_go.text = "Search / Play"
	yt_go.custom_minimum_size = Vector2(128, 42)
	_style_button(yt_go, true, 14, 6)
	yt_go.pressed.connect(func(): _trigger_youtube_search(_yt_search_edit.text))
	yt_row.add_child(yt_go)

	var yt_chips := HBoxContainer.new()
	yt_chips.add_theme_constant_override("separation", 6)
	_yt_panel.add_child(yt_chips)
	for preset_q in ["4K HDR Demo", "3D SBS VR Demo", "4K Movie Trailers", "4K Nature Documentary"]:
		var cb := Button.new()
		cb.text = preset_q
		cb.custom_minimum_size.y = 32
		_style_button(cb, false, 13, 5)
		var q_str: String = preset_q
		cb.pressed.connect(func():
			_yt_search_edit.text = q_str
			_trigger_youtube_search(q_str)
		)
		yt_chips.add_child(cb)
	_yt_status_label = _make_label("Enter a query or paste any YouTube URL (streams via yt-dlp into libmpv)", 13, COL_BLUE)
	_yt_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_yt_status_label.custom_minimum_size.x = 0
	_yt_status_label.clip_text = true
	_yt_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	yt_chips.add_child(_yt_status_label)

	# ── Jellyfin Top Controls (visible only in library_mode == "jellyfin") ──
	_jf_panel = VBoxContainer.new()
	_jf_panel.visible = false
	_jf_panel.add_theme_constant_override("separation", 6)
	br_vbox.add_child(_jf_panel)

	_jf_login_box = HBoxContainer.new()
	_jf_login_box.add_theme_constant_override("separation", 6)
	_jf_panel.add_child(_jf_login_box)

	_jf_url_edit = LineEdit.new()
	_jf_url_edit.placeholder_text = "http://192.168.1.x:8096"
	_jf_url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_jf_url_edit.custom_minimum_size.y = 40
	_jf_url_edit.add_theme_font_size_override("font_size", 14)
	_jf_url_edit.add_theme_stylebox_override("normal", _style_box(COL_BG, COL_BORDER, 8, 1, 7))
	_attach_vr_keyboard(_jf_url_edit, "JELLYFIN SERVER URL")
	_jf_login_box.add_child(_jf_url_edit)

	_jf_user_edit = LineEdit.new()
	_jf_user_edit.placeholder_text = "Username"
	_jf_user_edit.custom_minimum_size = Vector2(130, 40)
	_jf_user_edit.add_theme_font_size_override("font_size", 14)
	_jf_user_edit.add_theme_stylebox_override("normal", _style_box(COL_BG, COL_BORDER, 8, 1, 7))
	_attach_vr_keyboard(_jf_user_edit, "JELLYFIN USERNAME")
	_jf_login_box.add_child(_jf_user_edit)

	_jf_pass_edit = LineEdit.new()
	_jf_pass_edit.placeholder_text = "Password"
	_jf_pass_edit.secret = true
	_jf_pass_edit.custom_minimum_size = Vector2(130, 40)
	_jf_pass_edit.add_theme_font_size_override("font_size", 14)
	_jf_pass_edit.add_theme_stylebox_override("normal", _style_box(COL_BG, COL_BORDER, 8, 1, 7))
	_attach_vr_keyboard(_jf_pass_edit, "JELLYFIN PASSWORD")
	_jf_login_box.add_child(_jf_pass_edit)

	_jf_scan_btn = Button.new()
	_jf_scan_btn.text = "🔍 Scan"
	_jf_scan_btn.custom_minimum_size = Vector2(78, 40)
	_style_button(_jf_scan_btn, false, 13, 5)
	_jf_scan_btn.pressed.connect(func():
		start_jellyfin_lan_scan()
	)
	_jf_login_box.add_child(_jf_scan_btn)

	_jf_qc_btn = Button.new()
	_jf_qc_btn.text = "⚡ Quick"
	_jf_qc_btn.tooltip_text = "Sign in without typing your password using Jellyfin Quick Connect"
	_jf_qc_btn.custom_minimum_size = Vector2(82, 40)
	_style_button(_jf_qc_btn, false, 13, 5)
	_jf_qc_btn.pressed.connect(func():
		close_vr_keyboard()
		jellyfin_quick_connect_requested.emit(_jf_url_edit.text)
		ui_changed.emit()
	)
	_jf_login_box.add_child(_jf_qc_btn)

	var jf_conn := Button.new()
	jf_conn.text = "Connect"
	jf_conn.custom_minimum_size = Vector2(86, 40)
	_style_button(jf_conn, true, 14, 5)
	jf_conn.pressed.connect(func():
		close_vr_keyboard()
		var pw := _jf_pass_edit.text
		_jf_pass_edit.text = ""  # Immediately wipe password from UI memory!
		_jf_status_label.text = "Connecting to Jellyfin..."
		jellyfin_connect_requested.emit(_jf_url_edit.text, _jf_user_edit.text, pw)
		ui_changed.emit()
	)
	_jf_login_box.add_child(jf_conn)

	_jf_logout_btn = Button.new()
	_jf_logout_btn.text = "Logout"
	_jf_logout_btn.visible = false
	_jf_logout_btn.custom_minimum_size = Vector2(76, 40)
	_style_button(_jf_logout_btn, false, 13, 5)
	_jf_logout_btn.pressed.connect(func():
		_jf_pass_edit.text = ""
		_jf_current_libs.clear()
		_jf_nav_stack.clear()
		for c in _jf_libs_row.get_children():
			c.queue_free()
		_clear_list_container()
		jellyfin_logout_requested.emit()
		ui_changed.emit()
	)
	_jf_login_box.add_child(_jf_logout_btn)

	_jf_qc_banner = PanelContainer.new()
	_jf_qc_banner.visible = false
	_jf_qc_banner.add_theme_stylebox_override("panel", _style_box(Color(0.14, 0.10, 0.04, 0.94), COL_ACCENT, 8, 2, 10))
	_jf_panel.add_child(_jf_qc_banner)
	_jf_qc_label = _make_label("", 17, COL_ACCENT)
	_jf_qc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_jf_qc_banner.add_child(_jf_qc_label)

	_jf_discovered_row = HBoxContainer.new()
	_jf_discovered_row.visible = false
	_jf_discovered_row.add_theme_constant_override("separation", 6)
	_jf_panel.add_child(_jf_discovered_row)

	var jf_bar := HBoxContainer.new()
	jf_bar.add_theme_constant_override("separation", 6)
	_jf_panel.add_child(jf_bar)

	var jf_back := Button.new()
	jf_back.text = "↑ Back"
	jf_back.custom_minimum_size = Vector2(76, 36)
	_style_button(jf_back, false, 13, 5)
	jf_back.pressed.connect(_jf_go_back)
	jf_bar.add_child(jf_back)

	_jf_libs_row = HBoxContainer.new()
	_jf_libs_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_jf_libs_row.add_theme_constant_override("separation", 6)
	jf_bar.add_child(_jf_libs_row)

	_jf_search_edit = LineEdit.new()
	_jf_search_edit.placeholder_text = "Search Jellyfin..."
	_jf_search_edit.custom_minimum_size = Vector2(160, 36)
	_jf_search_edit.add_theme_font_size_override("font_size", 13)
	_jf_search_edit.add_theme_stylebox_override("normal", _style_box(COL_BG, COL_BORDER, 8, 1, 6))
	_jf_search_edit.text_submitted.connect(func(q: String):
		if not q.strip_edges().is_empty():
			jellyfin_search_requested.emit(q)
	)
	_attach_vr_keyboard(_jf_search_edit, "SEARCH JELLYFIN")
	jf_bar.add_child(_jf_search_edit)

	var jf_grid_btn := Button.new()
	jf_grid_btn.text = "⊞/☰"
	jf_grid_btn.custom_minimum_size = Vector2(56, 36)
	_style_button(jf_grid_btn, false, 13, 5)
	jf_grid_btn.pressed.connect(func():
		grid_view_mode = not grid_view_mode
		_update_view_mode_button()
		library_view_mode_changed.emit(grid_view_mode)
		if not _jf_nav_stack.is_empty():
			var top: Dictionary = _jf_nav_stack.back()
			jellyfin_library_selected.emit(String(top["id"]), String(top["name"]))
	)
	jf_bar.add_child(jf_grid_btn)

	_jf_status_label = _make_label("Enter your Jellyfin server URL & credentials to browse and stream directly", 13, COL_BLUE)
	_jf_status_label.custom_minimum_size.x = 0
	_jf_status_label.clip_text = true
	_jf_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_jf_panel.add_child(_jf_status_label)

	# Scrollable file list / grid
	library_scroll = ScrollContainer.new()
	library_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	library_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	br_vbox.add_child(library_scroll)

	file_list_vbox = VBoxContainer.new()
	file_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	file_list_vbox.add_theme_constant_override("separation", 8)
	library_scroll.add_child(file_list_vbox)

	# Compact Online Movie Info Card (poster + official title/year + cast/director + plot)
	_info_card = PanelContainer.new()
	_info_card.visible = false
	_info_card.add_theme_stylebox_override("panel", _style_box(Color(0.06, 0.072, 0.105, 0.88), COL_ACCENT.lerp(COL_BORDER, 0.55), 10, 1, 10))
	br_vbox.add_child(_info_card)

	var ic_row := HBoxContainer.new()
	ic_row.add_theme_constant_override("separation", 12)
	_info_card.add_child(ic_row)

	_info_poster = TextureRect.new()
	_info_poster.custom_minimum_size = Vector2(68, 100)
	_info_poster.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_info_poster.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic_row.add_child(_info_poster)

	var ic_text := VBoxContainer.new()
	ic_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ic_text.alignment = BoxContainer.ALIGNMENT_CENTER
	ic_text.add_theme_constant_override("separation", 3)
	ic_row.add_child(ic_text)

	_info_title = _make_label("", 17, COL_ACCENT)
	_info_title.custom_minimum_size.x = 0
	_info_title.clip_text = true
	_info_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_info_sub = _make_label("", 13, COL_BLUE)
	_info_sub.custom_minimum_size.x = 0
	_info_sub.clip_text = true
	_info_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_info_plot = _make_label("", 13, COL_TEXT.darkened(0.1))
	_info_plot.custom_minimum_size.x = 0
	_info_plot.clip_text = true
	_info_plot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_plot.max_lines_visible = 2
	_info_plot.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ic_text.add_child(_info_title)
	ic_text.add_child(_info_sub)
	ic_text.add_child(_info_plot)

	return hbox


func _build_cinema_tab() -> Control:
	var grid := HBoxContainer.new()
	grid.add_theme_constant_override("separation", 14)

	# Column 1: 3D Stereo & Screen Geometry
	var col1 := PanelContainer.new()
	col1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col1.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 12, 1, 14))
	grid.add_child(col1)

	var c1 := VBoxContainer.new()
	c1.add_theme_constant_override("separation", 4)
	col1.add_child(c1)

	var th_hdr := HBoxContainer.new()
	c1.add_child(th_hdr)
	var th_title := _make_label("THEATER AUDITORIUM", 13, COL_ACCENT)
	th_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	th_hdr.add_child(th_title)
	theater_spec_label = _make_label("24m × 24.6m  •  23° rake  •  242 seats", 12, COL_BLUE)
	th_hdr.add_child(theater_spec_label)

	var th_row := HBoxContainer.new()
	th_row.add_theme_constant_override("separation", 6)
	c1.add_child(th_row)
	for i in range(THEATER_NAMES.size()):
		var b := Button.new()
		b.text = THEATER_NAMES[i]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 33
		var idx := i
		b.pressed.connect(func():
			set_theater_active(idx)
			theater_preset_changed.emit(idx)
		)
		th_row.add_child(b)
		theater_btns.append(b)
	set_theater_active(0)

	c1.add_child(HSeparator.new())
	c1.add_child(_make_label("3D STEREOSCOPIC MODE", 13, COL_ACCENT))
	var stereo_grid := GridContainer.new()
	stereo_grid.columns = 3
	stereo_grid.add_theme_constant_override("h_separation", 6)
	stereo_grid.add_theme_constant_override("v_separation", 4)
	c1.add_child(stereo_grid)
	for mode_id in [-1, 0, 2, 1, 4, 3]:
		var b := Button.new()
		b.text = STEREO_LABELS[mode_id]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 32
		var mid: int = mode_id
		b.pressed.connect(func():
			set_stereo_selection(mid)
			stereo_mode_changed.emit(mid)
		)
		stereo_grid.add_child(b)
		stereo_btns[mode_id] = b

	swap_check = CheckButton.new()
	swap_check.text = "Swap Left / Right Eyes"
	swap_check.add_theme_font_size_override("font_size", 15)
	swap_check.focus_mode = Control.FOCUS_NONE
	swap_check.toggled.connect(func(on: bool): swap_eyes_changed.emit(on))
	c1.add_child(swap_check)

	c1.add_child(_make_label("DESKTOP 3D PREVIEW (NON-VR)", 12, COL_MUTED))
	var prev_row := HBoxContainer.new()
	prev_row.add_theme_constant_override("separation", 6)
	c1.add_child(prev_row)
	for i in range(PREVIEW_LABELS.size()):
		var b := Button.new()
		b.text = PREVIEW_LABELS[i]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 31
		var idx := i
		b.pressed.connect(func():
			_set_preview_active(idx)
			desktop_preview_changed.emit(idx)
		)
		prev_row.add_child(b)
		preview_btns.append(b)
	_set_preview_active(0)

	c1.add_child(HSeparator.new())
	c1.add_child(_make_label("ASPECT RATIO & MASKING CURTAINS", 13, COL_ACCENT))
	var asp_row := HBoxContainer.new()
	asp_row.add_theme_constant_override("separation", 6)
	c1.add_child(asp_row)
	for i in range(ASPECT_LABELS.size()):
		var b := Button.new()
		b.text = ASPECT_LABELS[i]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 31
		var idx := i
		b.pressed.connect(func():
			_set_aspect_active(idx)
			aspect_override_changed.emit(idx)
		)
		asp_row.add_child(b)
		aspect_btns.append(b)
	_set_aspect_active(0)

	screen_size_slider = _add_labeled_slider(c1, "screen_size", "Screen Size", 6.0, 22.0, 0.25, 16.5, "%.1f m", func(v): screen_size_changed.emit(v))
	screen_curve_slider = _add_labeled_slider(c1, "screen_curve", "Screen Curve", 0.0, 1.0, 0.02, 0.18, "%d%%", func(v): screen_curve_changed.emit(v), 100.0)

	c1.add_child(HSeparator.new())
	c1.add_child(_make_label("SEATING POSITION", 13, COL_ACCENT))
	var seat_row := HBoxContainer.new()
	seat_row.add_theme_constant_override("separation", 6)
	c1.add_child(seat_row)
	for i in range(SEAT_NAMES.size()):
		var b := Button.new()
		b.text = SEAT_NAMES[i]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 31
		var idx := i
		b.pressed.connect(func():
			_set_seat_active(idx)
			seat_selected.emit(idx)
		)
		seat_row.add_child(b)
		seat_btns.append(b)
	_set_seat_active(1)

	var recenter_btn := Button.new()
	recenter_btn.text = "Recenter View & Console"
	recenter_btn.custom_minimum_size.y = 32
	_style_button(recenter_btn, false, 14, 5)
	recenter_btn.pressed.connect(func(): recenter_requested.emit())
	c1.add_child(recenter_btn)

	# Column 2: Dynamic Ambient Lighting & Picture Grading
	var col2 := PanelContainer.new()
	col2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col2.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 12, 1, 14))
	grid.add_child(col2)

	var c2 := VBoxContainer.new()
	c2.add_theme_constant_override("separation", 3)
	col2.add_child(c2)

	c2.add_child(_make_label("AMBIENT SCREEN LIGHTING", 13, COL_ACCENT))
	ambient_slider = _add_labeled_slider(c2, "ambient", "Screen Glow Intensity", 0.0, 2.2, 0.05, 0.85, "%d%%", func(v): ambient_intensity_changed.emit(v), 100.0)
	ambient_smooth_slider = _add_labeled_slider(c2, "amb_smooth", "Glow Smoothness", 0.0, 1.0, 0.02, 0.55, "%d%%", func(v): ambient_smoothing_changed.emit(v), 100.0)
	house_lights_slider = _add_labeled_slider(c2, "house", "Theater House Lights", 0.0, 1.0, 0.02, 0.72, "%d%%", func(v): house_lights_changed.emit(v), 100.0)

	var toggles_row := HBoxContainer.new()
	toggles_row.add_theme_constant_override("separation", 14)
	c2.add_child(toggles_row)

	auto_dim_check = CheckButton.new()
	auto_dim_check.text = "Auto-Dim on Play"
	auto_dim_check.button_pressed = true
	auto_dim_check.add_theme_font_size_override("font_size", 14)
	auto_dim_check.focus_mode = Control.FOCUS_NONE
	auto_dim_check.toggled.connect(func(on: bool): auto_dim_changed.emit(on))
	toggles_row.add_child(auto_dim_check)

	exit_signs_check = CheckButton.new()
	exit_signs_check.text = "Exit Signs"
	exit_signs_check.button_pressed = true
	exit_signs_check.add_theme_font_size_override("font_size", 14)
	exit_signs_check.focus_mode = Control.FOCUS_NONE
	exit_signs_check.toggled.connect(func(on: bool): exit_signs_changed.emit(on))
	toggles_row.add_child(exit_signs_check)

	online_meta_check = CheckButton.new()
	online_meta_check.text = "Auto Online Posters"
	online_meta_check.button_pressed = true
	online_meta_check.add_theme_font_size_override("font_size", 14)
	online_meta_check.focus_mode = Control.FOCUS_NONE
	online_meta_check.toggled.connect(func(on: bool): online_metadata_toggled.emit(on))

	sub_3d_check = CheckButton.new()
	sub_3d_check.text = "3D Subtitles"
	sub_3d_check.button_pressed = true
	sub_3d_check.add_theme_font_size_override("font_size", 14)
	sub_3d_check.focus_mode = Control.FOCUS_NONE
	sub_3d_check.toggled.connect(func(on: bool): sub_3d_changed.emit(on))

	var opt_row2 := HBoxContainer.new()
	opt_row2.add_theme_constant_override("separation", 14)
	opt_row2.add_child(sub_3d_check)
	opt_row2.add_child(online_meta_check)
	c2.add_child(opt_row2)

	sub_depth_slider = _add_labeled_slider(c2, "sub_depth", "3D Sub Depth", 0.0, 2.2, 0.05, 0.75, "%.2f m", func(v): sub_depth_changed.emit(v))
	sub_y_slider = _add_labeled_slider(c2, "sub_y", "3D Sub Height (Up / Down)", -1.5, 1.5, 0.05, 0.0, "%+.2f m", func(v): sub_y_offset_changed.emit(v))
	sub_scale_slider = _add_labeled_slider(c2, "sub_scale", "3D Sub Scale", 0.6, 1.6, 0.05, 1.0, "%d%%", func(v): sub_scale_changed.emit(v), 100.0)

	c2.add_child(HSeparator.new())
	c2.add_child(_make_label("PICTURE CALIBRATION", 12, COL_ACCENT))
	var emit_pic := func(_v: float):
		picture_changed.emit(bright_slider.value, contrast_slider.value, sat_slider.value)
	bright_slider = _add_labeled_slider(c2, "bright", "Brightness", 0.5, 1.5, 0.02, 1.0, "%d%%", emit_pic, 100.0)
	contrast_slider = _add_labeled_slider(c2, "contrast", "Contrast", 0.5, 1.5, 0.02, 1.0, "%d%%", emit_pic, 100.0)
	sat_slider = _add_labeled_slider(c2, "sat", "Saturation", 0.0, 1.8, 0.02, 1.0, "%d%%", emit_pic, 100.0)

	var reset_btn := Button.new()
	reset_btn.text = "Reset Cinema & Picture Defaults"
	reset_btn.custom_minimum_size.y = 34
	_style_button(reset_btn, false, 14, 5)
	reset_btn.pressed.connect(func(): reset_defaults_requested.emit())
	c2.add_child(reset_btn)

	return grid


func _add_labeled_slider(
	parent: VBoxContainer,
	key: String,
	label_text: String,
	min_v: float,
	max_v: float,
	step_v: float,
	init_v: float,
	fmt: String,
	cb: Callable,
	display_scale: float = 1.0
) -> HSlider:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lb := _make_label(label_text, 13, COL_TEXT)
	lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lb)
	var vl := _make_label(fmt % (init_v * display_scale), 13, COL_BLUE)
	row.add_child(vl)
	_val_labels[key] = { "label": vl, "fmt": fmt, "scale": display_scale }

	var sl := HSlider.new()
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = step_v
	sl.value = init_v
	_style_slider(sl)
	sl.custom_minimum_size.y = 20
	sl.value_changed.connect(func(v: float):
		vl.text = fmt % (v * display_scale)
		cb.call(v)
	)
	parent.add_child(sl)
	return sl


func _build_audio_tab() -> Control:
	var grid := HBoxContainer.new()
	grid.add_theme_constant_override("separation", 14)

	# Column 1: Output Sound Devices (PipeWire / PulseAudio / ALSA via libmpv)
	var col1 := PanelContainer.new()
	col1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col1.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 12, 1, 14))
	grid.add_child(col1)

	var c1 := VBoxContainer.new()
	c1.add_theme_constant_override("separation", 10)
	col1.add_child(c1)

	var dev_hdr := HBoxContainer.new()
	c1.add_child(dev_hdr)
	var dev_title := _make_label("OUTPUT SOUND DEVICE", 15, COL_ACCENT)
	dev_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dev_hdr.add_child(dev_title)
	var ref_btn := Button.new()
	ref_btn.text = "Refresh Devices"
	ref_btn.custom_minimum_size = Vector2(148, 36)
	_style_button(ref_btn, false, 14, 6)
	ref_btn.pressed.connect(func(): audio_devices_refresh_requested.emit())
	dev_hdr.add_child(ref_btn)

	audio_dev_active_label = _make_label("Active: Auto (System Default)", 14, COL_BLUE)
	audio_dev_active_label.custom_minimum_size.x = 0
	audio_dev_active_label.clip_text = true
	audio_dev_active_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	c1.add_child(audio_dev_active_label)

	audio_dev_scroll = ScrollContainer.new()
	audio_dev_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	audio_dev_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	c1.add_child(audio_dev_scroll)

	audio_dev_vbox = VBoxContainer.new()
	audio_dev_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audio_dev_vbox.add_theme_constant_override("separation", 8)
	audio_dev_scroll.add_child(audio_dev_vbox)

	# Column 2: Sound Settings & Movie Audio Tracks
	var col2 := PanelContainer.new()
	col2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col2.add_theme_stylebox_override("panel", _style_box(COL_SURFACE, COL_BORDER, 12, 1, 14))
	grid.add_child(col2)

	var c2 := VBoxContainer.new()
	c2.add_theme_constant_override("separation", 8)
	col2.add_child(c2)

	c2.add_child(_make_label("SOUND SETTINGS", 15, COL_ACCENT))
	audio_vol_slider = _add_labeled_slider(c2, "audio_vol", "Master Volume", 0.0, 150.0, 1.0, 85.0, "%d%%", func(v: float):
		vol_slider.set_value_no_signal(v)
		volume_changed.emit(v)
	)

	var toggle_row := HBoxContainer.new()
	toggle_row.add_theme_constant_override("separation", 18)
	c2.add_child(toggle_row)

	audio_mute_check = CheckButton.new()
	audio_mute_check.text = "Mute Audio"
	audio_mute_check.add_theme_font_size_override("font_size", 16)
	audio_mute_check.focus_mode = Control.FOCUS_NONE
	audio_mute_check.toggled.connect(func(_on: bool): mute_toggled.emit())
	toggle_row.add_child(audio_mute_check)

	audio_night_check = CheckButton.new()
	audio_night_check.text = "Dialogue Boost (Night Mode)"
	audio_night_check.add_theme_font_size_override("font_size", 16)
	audio_night_check.focus_mode = Control.FOCUS_NONE
	audio_night_check.toggled.connect(func(on: bool): audio_night_mode_changed.emit(on))
	toggle_row.add_child(audio_night_check)

	c2.add_child(_make_label("CHANNEL OUTPUT / DOWNMIX", 13, COL_MUTED))
	var ch_row := HBoxContainer.new()
	ch_row.add_theme_constant_override("separation", 8)
	c2.add_child(ch_row)
	for opt in AUDIO_CHANNEL_OPTIONS:
		var b := Button.new()
		b.text = String(opt["label"])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 38
		var val := String(opt["value"])
		b.pressed.connect(func():
			set_audio_channels_active(val)
			audio_channels_changed.emit(val)
		)
		ch_row.add_child(b)
		audio_channel_btns[val] = b
	set_audio_channels_active("auto-safe")

	var delay_row := HBoxContainer.new()
	delay_row.add_theme_constant_override("separation", 10)
	c2.add_child(delay_row)
	var delay_col := VBoxContainer.new()
	delay_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	delay_col.add_theme_constant_override("separation", 2)
	delay_row.add_child(delay_col)
	audio_delay_slider = _add_labeled_slider(delay_col, "audio_delay", "Audio Sync Delay (Bluetooth / VR)", -0.50, 0.50, 0.01, 0.0, "%+d ms", func(v: float):
		audio_delay_changed.emit(v)
	, 1000.0)
	var delay_reset := Button.new()
	delay_reset.text = "0 ms"
	delay_reset.custom_minimum_size = Vector2(74, 42)
	delay_reset.size_flags_vertical = Control.SIZE_SHRINK_END
	_style_button(delay_reset, false, 14, 6)
	delay_reset.pressed.connect(func():
		audio_delay_slider.value = 0.0
	)
	delay_row.add_child(delay_reset)

	c2.add_child(HSeparator.new())
	c2.add_child(_make_label("MOVIE AUDIO TRACKS", 14, COL_ACCENT))

	var tr_scroll := ScrollContainer.new()
	tr_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tr_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	c2.add_child(tr_scroll)

	audio_track_vbox = VBoxContainer.new()
	audio_track_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audio_track_vbox.add_theme_constant_override("separation", 6)
	tr_scroll.add_child(audio_track_vbox)

	return grid


func scroll_active_list(delta_px: float) -> void:
	var sc: ScrollContainer = null
	if tab_library and tab_library.visible and library_scroll:
		sc = library_scroll
	elif tab_audio and tab_audio.visible and audio_dev_scroll:
		sc = audio_dev_scroll
	if sc == null:
		return
	_scroll_accum += delta_px
	var step := int(_scroll_accum)
	if step == 0:
		return
	_scroll_accum -= float(step)
	var vbar := sc.get_v_scroll_bar()
	var max_v := int(maxf(0.0, vbar.max_value - vbar.page)) if vbar else 100000
	var next_v := clampi(sc.scroll_vertical + step, 0, max_v)
	if next_v != sc.scroll_vertical:
		sc.scroll_vertical = next_v
		ui_changed.emit()


func _update_view_mode_button() -> void:
	if not view_mode_btn:
		return
	view_mode_btn.text = "☰ List" if grid_view_mode else "⊞ Grid"
	_style_button(view_mode_btn, grid_view_mode, 14, 6)


func set_tab(idx: int) -> void:
	close_vr_keyboard()
	tab_library.visible = (idx == 0)
	tab_cinema.visible = (idx == 1)
	if tab_audio:
		tab_audio.visible = (idx == 2)
	_style_button(tab_lib_btn, idx == 0, 17, 8)
	_style_button(tab_cinema_btn, idx == 1, 17, 8)
	if tab_audio_btn:
		_style_button(tab_audio_btn, idx == 2, 17, 8)
	if idx == 2:
		audio_devices_refresh_requested.emit()
	ui_changed.emit()


func _update_sort_buttons() -> void:
	for i in range(sort_btns.size()):
		_style_button(sort_btns[i], i == sort_mode, 15, 6)


func set_stereo_selection(mode_id: int) -> void:
	_stereo_selection = mode_id
	for k in stereo_btns.keys():
		_style_button(stereo_btns[k], int(k) == mode_id, 17, 6)
	_update_quick_stereo_label()


func set_active_stereo_resolved(resolved: int) -> void:
	_active_stereo_resolved = resolved
	_update_quick_stereo_label()


func _update_quick_stereo_label() -> void:
	if _stereo_selection == -1:
		quick_stereo_btn.text = "3D: Auto (" + STEREO_LABELS.get(_active_stereo_resolved, "2D") + ")"
	else:
		quick_stereo_btn.text = "3D: " + STEREO_LABELS.get(_stereo_selection, "2D")


func _cycle_stereo_mode() -> void:
	var order := [-1, 0, 2, 1, 4, 3]
	var cur := order.find(_stereo_selection)
	var nxt: int = order[(cur + 1) % order.size()]
	set_stereo_selection(nxt)
	stereo_mode_changed.emit(nxt)


func set_theater_active(idx: int) -> void:
	var clamped := clampi(idx, 0, maxi(theater_btns.size() - 1, 0))
	for i in range(theater_btns.size()):
		_style_button(theater_btns[i], i == clamped, 14, 5)


func set_theater_spec(text: String) -> void:
	if theater_spec_label:
		theater_spec_label.text = text


func set_screen_size_range(min_w: float, max_w: float, current_w: float) -> void:
	if screen_size_slider:
		screen_size_slider.min_value = min_w
		screen_size_slider.max_value = max_w
		var cw := clampf(current_w, min_w, max_w)
		screen_size_slider.set_value_no_signal(cw)
		var info: Dictionary = _val_labels["screen_size"]
		(info["label"] as Label).text = String(info["fmt"]) % (cw * float(info["scale"]))


func set_screen_sliders_display(w: float, curve: float) -> void:
	if screen_size_slider:
		var cw := clampf(w, screen_size_slider.min_value, screen_size_slider.max_value)
		screen_size_slider.set_value_no_signal(cw)
		var info: Dictionary = _val_labels["screen_size"]
		(info["label"] as Label).text = String(info["fmt"]) % (cw * float(info["scale"]))
	if screen_curve_slider:
		screen_curve_slider.set_value_no_signal(curve)
		var info2: Dictionary = _val_labels["screen_curve"]
		(info2["label"] as Label).text = String(info2["fmt"]) % (curve * float(info2["scale"]))


func _set_preview_active(idx: int) -> void:
	for i in range(preview_btns.size()):
		_style_button(preview_btns[i], i == idx, 14, 5)


func _set_aspect_active(idx: int) -> void:
	for i in range(aspect_btns.size()):
		_style_button(aspect_btns[i], i == idx, 14, 5)


func _set_seat_active(idx: int) -> void:
	for i in range(seat_btns.size()):
		_style_button(seat_btns[i], i == idx, 14, 5)


func set_runtime_badge(text: String) -> void:
	status_label.text = text


func set_media_info(title: String, badge: String) -> void:
	title_label.text = title
	badge_label.text = badge


func set_playback_state(time_pos: float, duration: float, paused: bool, muted: bool) -> void:
	_duration = maxf(0.0, duration)
	_is_playing = not paused
	_is_muted = muted
	play_btn.text = "PLAY" if paused else "PAUSE"
	mute_btn.text = "MUTE" if muted else "VOL"
	if audio_mute_check:
		audio_mute_check.set_pressed_no_signal(muted)
	time_label.text = format_time(time_pos)
	dur_label.text = format_time(_duration)
	if not _dragging_seek:
		seek_slider.max_value = maxf(_duration, 1.0)
		seek_slider.set_value_no_signal(clampf(time_pos, 0.0, seek_slider.max_value))


func set_track_labels(audio_label: String, sub_label: String, sub_visible: bool = true) -> void:
	quick_audio_btn.text = "Audio: " + audio_label
	quick_sub_btn.text = "Sub: " + sub_label
	quick_cc_btn.text = "CC: ON" if sub_visible else "CC: OFF"
	_style_button(quick_cc_btn, sub_visible, 15, 6)


func set_volume_display(vol: float) -> void:
	var c := clampf(vol, 0.0, 150.0)
	vol_slider.set_value_no_signal(c)
	if audio_vol_slider:
		audio_vol_slider.set_value_no_signal(c)
		if _val_labels.has("audio_vol"):
			var info: Dictionary = _val_labels["audio_vol"]
			(info["label"] as Label).text = String(info["fmt"]) % (c * float(info["scale"]))


func set_audio_channels_active(val: String) -> void:
	_active_audio_channels = val
	for k in audio_channel_btns.keys():
		_style_button(audio_channel_btns[k], String(k) == val, 14, 6)


func set_audio_devices(devices: Array, active_dev: String) -> void:
	_audio_devices = devices
	_active_audio_device = active_dev if not active_dev.is_empty() else "auto"
	if not audio_dev_vbox:
		return
	for c in audio_dev_vbox.get_children():
		c.queue_free()

	var filtered: Array = []
	var has_pipewire := false
	for item in devices:
		if item is Dictionary and String(item.get("name", "")).begins_with("pipewire/"):
			has_pipewire = true
			break
	for item in devices:
		if not (item is Dictionary):
			continue
		var dname := String(item.get("name", ""))
		if dname.is_empty():
			continue
		# When PipeWire is active, keep Auto + PipeWire sinks (avoid duplicate PulseAudio mirrors & virtual ALSA plugins)
		if has_pipewire and dname != _active_audio_device:
			if dname != "auto" and not dname.begins_with("pipewire/"):
				continue
		filtered.append(item)

	var active_desc := "Auto (System Default)"
	if filtered.is_empty():
		audio_dev_vbox.add_child(_make_label("No audio devices reported by libmpv.", 15, COL_MUTED))
	else:
		for item in filtered:
			if not (item is Dictionary):
				continue
			var dname := String(item.get("name", ""))
			var ddesc := String(item.get("description", ""))
			var is_act := (dname == _active_audio_device)
			var friendly := ddesc if not ddesc.is_empty() else dname
			if dname == "auto":
				friendly = "Auto (System Default)"
			if is_act:
				active_desc = friendly
			var b := Button.new()
			b.text = ("✓  " if is_act else "     ") + friendly
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.clip_text = true
			b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			b.custom_minimum_size = Vector2(0, 46)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_style_button(b, is_act, 15, 8)
			var chosen_name := dname
			b.pressed.connect(func():
				audio_device_selected.emit(chosen_name)
			)
			audio_dev_vbox.add_child(b)

	if audio_dev_active_label:
		audio_dev_active_label.text = "Active: " + active_desc
	ui_changed.emit()


func set_audio_tracks_list(tracks: Array[Dictionary]) -> void:
	if not audio_track_vbox:
		return
	for c in audio_track_vbox.get_children():
		c.queue_free()
	if tracks.is_empty():
		audio_track_vbox.add_child(_make_label("Load a movie to view available audio tracks.", 14, COL_MUTED))
		ui_changed.emit()
		return
	for item in tracks:
		var tid := int(item.get("id", 0))
		var lang := String(item.get("lang", "")).to_upper()
		var codec := String(item.get("codec", "")).to_upper()
		var ch := int(item.get("channels", 0))
		var title := String(item.get("title", ""))
		var sel := bool(item.get("selected", false))
		var bits: Array[String] = []
		bits.append(lang if not lang.is_empty() else ("Track #" + str(tid)))
		if not codec.is_empty():
			bits.append(codec)
		if ch > 0:
			bits.append("%dch" % ch)
		if not title.is_empty():
			bits.append(title)
		var b := Button.new()
		b.text = ("✓  " if sel else "     ") + "  •  ".join(bits)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.custom_minimum_size = Vector2(0, 42)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_button(b, sel, 14, 7)
		b.pressed.connect(func(): audio_track_selected.emit(tid))
		audio_track_vbox.add_child(b)
	ui_changed.emit()


func apply_settings_to_controls(cfg: Dictionary) -> void:
	set_theater_active(int(cfg.get("theater_preset", 0)))
	set_stereo_selection(int(cfg.get("stereo_mode", -1)))
	swap_check.set_pressed_no_signal(bool(cfg.get("swap_eyes", false)))
	_set_preview_active(int(cfg.get("desktop_preview_mode", 0)))
	_set_aspect_active(int(cfg.get("aspect_override", 0)))
	_set_seat_active(int(cfg.get("seat_idx", 1)))
	recursive_mode = bool(cfg.get("recursive_library", false))
	_style_button(recursive_btn, recursive_mode, 14, 6)
	grid_view_mode = bool(cfg.get("library_grid_view", false))
	_update_view_mode_button()
	pinned_folders = cfg.get("pinned_folders", [])
	_rebuild_places_sidebar()
	_update_pin_button()
	screen_size_slider.set_value_no_signal(float(cfg.get("screen_size", 16.5)))
	screen_curve_slider.set_value_no_signal(float(cfg.get("screen_curve", 0.18)))
	ambient_slider.set_value_no_signal(float(cfg.get("ambient_intensity", 0.85)))
	ambient_smooth_slider.set_value_no_signal(float(cfg.get("ambient_smoothing", 0.55)))
	house_lights_slider.set_value_no_signal(float(cfg.get("house_lights", 0.72)))
	auto_dim_check.set_pressed_no_signal(bool(cfg.get("auto_dim", true)))
	exit_signs_check.set_pressed_no_signal(bool(cfg.get("exit_signs", true)))
	if online_meta_check:
		online_meta_check.set_pressed_no_signal(bool(cfg.get("online_metadata", true)))
	if sub_3d_check:
		sub_3d_check.set_pressed_no_signal(bool(cfg.get("sub_3d", true)))
	if sub_depth_slider:
		sub_depth_slider.set_value_no_signal(float(cfg.get("sub_depth", 0.75)))
	if sub_y_slider:
		sub_y_slider.set_value_no_signal(float(cfg.get("sub_y_offset", 0.0)))
	if sub_scale_slider:
		sub_scale_slider.set_value_no_signal(float(cfg.get("sub_scale", 1.0)))
	bright_slider.set_value_no_signal(float(cfg.get("brightness", 1.0)))
	contrast_slider.set_value_no_signal(float(cfg.get("contrast", 1.0)))
	sat_slider.set_value_no_signal(float(cfg.get("saturation", 1.0)))
	set_audio_channels_active(String(cfg.get("audio_channels", "auto-safe")))
	if audio_night_check:
		audio_night_check.set_pressed_no_signal(bool(cfg.get("audio_night_mode", false)))
	if audio_delay_slider:
		audio_delay_slider.set_value_no_signal(float(cfg.get("audio_delay", 0.0)))
	set_volume_display(float(cfg.get("volume", 85.0)))
	# Refresh readout labels
	for pair in [
		["screen_size", screen_size_slider.value],
		["screen_curve", screen_curve_slider.value],
		["ambient", ambient_slider.value],
		["amb_smooth", ambient_smooth_slider.value],
		["house", house_lights_slider.value],
		["bright", bright_slider.value],
		["contrast", contrast_slider.value],
		["sat", sat_slider.value],
		["sub_depth", sub_depth_slider.value],
		["sub_y", sub_y_slider.value],
		["sub_scale", sub_scale_slider.value],
		["audio_delay", audio_delay_slider.value],
	]:
		var info: Dictionary = _val_labels[pair[0]]
		(info["label"] as Label).text = String(info["fmt"]) % (float(pair[1]) * float(info["scale"]))


func set_metadata_prober(prober: MediaMetadata) -> void:
	_meta_prober = prober


func set_online_metadata(om: OnlineMetadata) -> void:
	_online_meta = om


func set_streaming_clients(yt: YouTubeClient, jf: JellyfinClient) -> void:
	_yt_client = yt
	_jf_client = jf
	if _jf_client and _jf_url_edit:
		_jf_url_edit.text = _jf_client.server_url
		_jf_user_edit.text = _jf_client.username


func _trigger_youtube_search(raw_q: String) -> void:
	var q := raw_q.strip_edges()
	if q.is_empty():
		return
	if q.begins_with("http://") or q.begins_with("https://"):
		_yt_status_label.text = "Streaming URL..."
		stream_selected.emit(q, q)
		return
	_yt_status_label.text = "Searching YouTube for \"" + q + "\"..."
	youtube_search_requested.emit(q)
	ui_changed.emit()


func _jf_go_back() -> void:
	if _jf_nav_stack.size() <= 1:
		return
	_jf_nav_stack.pop_back()
	var top: Dictionary = _jf_nav_stack.back()
	jellyfin_library_selected.emit(String(top["id"]), String(top["name"]))


func set_jellyfin_auth_status(ok: bool, msg: String) -> void:
	if _jf_status_label:
		_jf_status_label.text = msg
	if _jf_logout_btn:
		_jf_logout_btn.visible = ok
	if _jf_pass_edit:
		_jf_pass_edit.text = ""
	if ok and _jf_qc_banner:
		_jf_qc_banner.visible = false
	ui_changed.emit()


func set_jellyfin_quick_connect_state(active: bool, code: String, msg: String) -> void:
	if _jf_qc_banner and _jf_qc_label:
		_jf_qc_banner.visible = active and not code.is_empty()
		if not code.is_empty():
			_jf_qc_label.text = "⚡ Quick Connect Code:   %s   —   Approve in Jellyfin Dashboard -> Quick Connect" % code
	if _jf_status_label and not msg.is_empty():
		_jf_status_label.text = msg
	ui_changed.emit()


func start_jellyfin_lan_scan() -> void:
	if _jf_discovered_row:
		for c in _jf_discovered_row.get_children():
			c.queue_free()
		_jf_discovered_row.visible = true
		_jf_discovered_row.add_child(_make_label("Scanning local network for Jellyfin (UDP 7359 + ports 8096/8920)...", 13, COL_BLUE))
	if _jf_scan_btn:
		_jf_scan_btn.text = "Scanning..."
	jellyfin_lan_scan_requested.emit()
	ui_changed.emit()


func set_jellyfin_discovered_servers(servers: Array) -> void:
	if _jf_scan_btn:
		_jf_scan_btn.text = "🔍 Scan"
	if not _jf_discovered_row:
		return
	for c in _jf_discovered_row.get_children():
		c.queue_free()
	_jf_discovered_row.visible = true
	if servers.is_empty():
		_jf_discovered_row.add_child(_make_label("No Jellyfin server found on LAN (enter URL manually or click Scan LAN).", 13, COL_MUTED))
	else:
		_jf_discovered_row.add_child(_make_label("Found on LAN:", 13, COL_ACCENT))
		for s in servers:
			if not (s is Dictionary):
				continue
			var sname := String(s.get("name", "Jellyfin"))
			var surl := String(s.get("url", ""))
			var b := Button.new()
			b.text = "◈ %s (%s)" % [sname, surl.replace("http://", "").replace("https://", "")]
			b.custom_minimum_size.y = 32
			_style_button(b, _jf_url_edit != null and _jf_url_edit.text.strip_edges() == surl, 13, 5)
			var pick_url := surl
			b.pressed.connect(func():
				if _jf_url_edit:
					_jf_url_edit.text = pick_url
				if _jf_status_label:
					_jf_status_label.text = "Selected " + pick_url + " — enter Username & Password and click Connect"
				ui_changed.emit()
			)
			_jf_discovered_row.add_child(b)
		if _jf_url_edit and _jf_url_edit.text.strip_edges().is_empty() and servers[0] is Dictionary:
			_jf_url_edit.text = String(servers[0].get("url", ""))
	ui_changed.emit()


func set_jellyfin_libraries(libs: Array) -> void:
	_jf_current_libs = libs
	if not _jf_libs_row:
		return
	for c in _jf_libs_row.get_children():
		c.queue_free()
	for lib in libs:
		if not (lib is Dictionary):
			continue
		var lid := String(lib.get("id", ""))
		var lname := String(lib.get("name", "Library"))
		var b := Button.new()
		b.text = lname
		b.custom_minimum_size.y = 36
		_style_button(b, false, 13, 6)
		b.pressed.connect(func():
			_jf_nav_stack = [{ "id": lid, "name": lname }]
			_jf_status_label.text = "Loading " + lname + "..."
			jellyfin_library_selected.emit(lid, lname)
			ui_changed.emit()
		)
		_jf_libs_row.add_child(b)
	if not libs.is_empty() and library_mode == "jellyfin" and _jf_nav_stack.is_empty():
		var first: Dictionary = libs[0]
		var fid := String(first.get("id", ""))
		var fname := String(first.get("name", "Library"))
		_jf_nav_stack = [{ "id": fid, "name": fname }]
		jellyfin_library_selected.emit(fid, fname)
	ui_changed.emit()


func show_youtube_results(query: String, results: Array, error_msg: String) -> void:
	if library_mode != "youtube":
		return
	_clear_list_container()
	_yt_cards.clear()
	if not error_msg.is_empty():
		_yt_status_label.text = error_msg
		file_list_vbox.add_child(_make_label(error_msg, 16, Color(0.95, 0.45, 0.42)))
		ui_changed.emit()
		return
	_yt_status_label.text = "%d results for \"%s\"" % [results.size(), query]
	if results.is_empty():
		file_list_vbox.add_child(_make_label("No YouTube results found.", 16, COL_MUTED))
		ui_changed.emit()
		return
	var grid_parent: GridContainer = null
	if grid_view_mode:
		grid_parent = GridContainer.new()
		grid_parent.columns = 4
		grid_parent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid_parent.add_theme_constant_override("h_separation", 10)
		grid_parent.add_theme_constant_override("v_separation", 10)
		file_list_vbox.add_child(grid_parent)
	for item in results:
		if not (item is Dictionary):
			continue
		var vid := String(item.get("id", ""))
		var title := String(item.get("title", ""))
		var url := String(item.get("url", ""))
		var ch := String(item.get("channel", ""))
		var dur := float(item.get("duration", 0.0))
		var meta := ch + (("  •  " + format_time(dur)) if dur > 0.5 else "")
		var ptex := _yt_client.get_cached_thumb(vid) if _yt_client else null
		if grid_view_mode and grid_parent:
			var refs := _add_remote_grid_card(grid_parent, title, meta, "YouTube", ptex, func(): stream_selected.emit(url, title))
			_yt_cards[vid] = refs
		else:
			_add_remote_list_row(title, meta, "YT", func(): stream_selected.emit(url, title))
	ui_changed.emit()


func update_youtube_thumb(video_id: String, tex: ImageTexture) -> void:
	if not _yt_cards.has(video_id):
		return
	var refs: Dictionary = _yt_cards[video_id]
	var pr: TextureRect = refs.get("poster_rect")
	var ph: Control = refs.get("poster_ph")
	if is_instance_valid(pr):
		pr.texture = tex
		pr.visible = true
	if is_instance_valid(ph):
		ph.visible = false
	ui_changed.emit()


func show_jellyfin_items(parent_id: String, items: Array, error_msg: String) -> void:
	if library_mode != "jellyfin":
		return
	_clear_list_container()
	_jf_cards.clear()
	if not error_msg.is_empty():
		_jf_status_label.text = error_msg
		file_list_vbox.add_child(_make_label(error_msg, 16, Color(0.95, 0.45, 0.42)))
		ui_changed.emit()
		return
	_jf_status_label.text = "%d items" % items.size()
	if items.is_empty():
		file_list_vbox.add_child(_make_label("No items in this Jellyfin library.", 16, COL_MUTED))
		ui_changed.emit()
		return
	var grid_parent: GridContainer = null
	if grid_view_mode:
		grid_parent = GridContainer.new()
		grid_parent.columns = 4
		grid_parent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid_parent.add_theme_constant_override("h_separation", 10)
		grid_parent.add_theme_constant_override("v_separation", 10)
		file_list_vbox.add_child(grid_parent)
	for item in items:
		if not (item is Dictionary):
			continue
		var iid := String(item.get("id", ""))
		var nm := String(item.get("name", ""))
		var yr := String(item.get("year", ""))
		var title := nm + (" (%s)" % yr if not yr.is_empty() else "")
		var is_f := bool(item.get("is_folder", false))
		var dur := float(item.get("duration", 0.0))
		var v3d := String(item.get("video_3d", ""))
		var badge := "FOLDER" if is_f else (v3d if not v3d.is_empty() else String(item.get("type", "JF")))
		var meta := ("Folder / Series" if is_f else (format_time(dur) if dur > 1.0 else "Stream"))
		var ptex := _jf_client.request_poster(iid) if _jf_client else null
		var item_copy: Dictionary = item.duplicate(true)
		var on_click := func():
			if is_f:
				_jf_nav_stack.append({ "id": iid, "name": nm })
				jellyfin_item_opened.emit(item_copy)
			else:
				stream_selected.emit(String(item_copy["stream_url"]), title)
		if grid_view_mode and grid_parent:
			var refs := _add_remote_grid_card(grid_parent, ("📁 " + title) if is_f else title, meta, badge, ptex, on_click)
			_jf_cards[iid] = refs
		else:
			_add_remote_list_row(("📁  " + title) if is_f else title, meta, badge, on_click)
	ui_changed.emit()


func update_jellyfin_poster(item_id: String, tex: ImageTexture) -> void:
	if not _jf_cards.has(item_id):
		return
	var refs: Dictionary = _jf_cards[item_id]
	var pr: TextureRect = refs.get("poster_rect")
	var ph: Control = refs.get("poster_ph")
	if is_instance_valid(pr):
		pr.texture = tex
		pr.visible = true
	if is_instance_valid(ph):
		ph.visible = false
	ui_changed.emit()


func _add_remote_list_row(title: String, meta: String, badge: String, cb: Callable) -> void:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 52)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE_ALT, COL_BORDER, 8, 1, 10))
	btn.add_theme_stylebox_override("hover", _style_box(COL_SURFACE_ALT.lightened(0.18), COL_ACCENT, 8, 1, 10))
	btn.add_theme_stylebox_override("pressed", _style_box(COL_ACCENT_DIM, COL_ACCENT, 8, 1, 10))

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 14)
	pad.add_theme_constant_override("margin_right", 14)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(row)

	var tlb := _make_label(title, 16, COL_TEXT)
	tlb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tlb.custom_minimum_size.x = 0
	tlb.clip_text = true
	tlb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tlb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tlb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(tlb)

	if not badge.is_empty():
		var pill := PanelContainer.new()
		pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pill.add_theme_stylebox_override("panel", _style_box(Color(0.12, 0.22, 0.34, 0.95), COL_BLUE, 6, 1, 5))
		var pl := _make_label(badge, 12, COL_BLUE.lightened(0.25))
		pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pill.add_child(pl)
		row.add_child(pill)

	var mlb := _make_label(meta, 13, COL_MUTED)
	mlb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mlb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mlb.custom_minimum_size.x = 180
	mlb.clip_text = true
	mlb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	mlb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(mlb)

	btn.pressed.connect(cb)
	file_list_vbox.add_child(btn)


func _add_remote_grid_card(parent: Control, title: String, meta: String, badge: String, ptex: Texture2D, cb: Callable) -> Dictionary:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 260)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.clip_contents = true
	btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE_ALT, COL_BORDER, 10, 1, 8))
	btn.add_theme_stylebox_override("hover", _style_box(COL_SURFACE_ALT.lightened(0.18), COL_ACCENT, 10, 2, 8))
	btn.add_theme_stylebox_override("pressed", _style_box(COL_ACCENT_DIM, COL_ACCENT, 10, 2, 8))

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 8)
	pad.add_theme_constant_override("margin_right", 8)
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 8)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(vbox)

	var pbox := PanelContainer.new()
	pbox.custom_minimum_size = Vector2(0, 142)
	pbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pbox.clip_contents = true
	pbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pbox.add_theme_stylebox_override("panel", _style_box(Color(0.05, 0.06, 0.09, 0.92), COL_BORDER.darkened(0.35), 8, 1, 0))
	vbox.add_child(pbox)

	var pr := TextureRect.new()
	pr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pr.texture = ptex
	pr.visible = (ptex != null)
	pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pbox.add_child(pr)

	var ph := CenterContainer.new()
	ph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ph.visible = (ptex == null)
	ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var phl := _make_label(badge, 18, COL_ACCENT)
	phl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ph.add_child(phl)
	pbox.add_child(ph)

	var nlb := _make_label(title, 14, COL_TEXT)
	nlb.custom_minimum_size = Vector2(0, 38)
	nlb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nlb.max_lines_visible = 2
	nlb.clip_text = true
	nlb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nlb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(nlb)

	var mlb := _make_label(meta, 12, COL_MUTED)
	mlb.custom_minimum_size.x = 0
	mlb.clip_text = true
	mlb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	mlb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(mlb)

	btn.pressed.connect(cb)
	parent.add_child(btn)
	return { "poster_rect": pr, "poster_ph": ph }


func show_online_info_card(info: Dictionary) -> void:
	if not _info_card or info.is_empty():
		if _info_card:
			_info_card.visible = false
		return
	var title := String(info.get("title", ""))
	var year := String(info.get("year", ""))
	_info_title.text = title + ("  (" + year + ")" if not year.is_empty() else "")
	var parts: Array[String] = []
	var tagline := String(info.get("tagline", ""))
	var cast_str := String(info.get("cast", ""))
	if not tagline.is_empty():
		parts.append(tagline)
	if not cast_str.is_empty():
		parts.append("Cast: " + cast_str)
	_info_sub.text = "  •  ".join(parts)
	_info_plot.text = String(info.get("plot", ""))
	var ptex := _online_meta.get_poster_texture(info) if _online_meta else null
	_info_poster.texture = ptex
	_info_poster.visible = (ptex != null)
	_info_card.visible = true
	ui_changed.emit()


static func _format_online_display_title(raw_label: String, full_path: String, oinfo: Dictionary, is_folder: bool) -> String:
	if oinfo.is_empty() or String(oinfo.get("title", "")).is_empty():
		return raw_label
	var t := String(oinfo["title"])
	var y := String(oinfo.get("year", ""))
	var is_tv := (String(oinfo.get("media_type", "")) == "tv")
	var stag := OnlineMetadata.extract_season_tag(full_path)
	var prefix := "📁 " if is_folder else ""
	var out := prefix + t
	if not stag.is_empty():
		out += "  •  " + stag
	if not y.is_empty():
		out += " (%s)" % y
	if is_tv:
		out += " [TV]"
	return out


func update_online_metadata_row(path: String, info: Dictionary) -> void:
	if not _file_row_meta.has(path):
		return
	show_online_info_card(info)
	var entry: Dictionary = _file_row_meta[path]
	var name_lb: Label = entry.get("name_lb")
	var sub_lb: Label = entry.get("sub_lb")
	var is_folder_card := bool(entry.get("is_folder", false))
	if is_instance_valid(name_lb) and not String(info.get("title", "")).is_empty():
		name_lb.text = _format_online_display_title(name_lb.text, path, info, is_folder_card)
	if is_instance_valid(sub_lb):
		var raw_bits: Array[String] = []
		var sf := String(entry.get("subfolder", ""))
		if not sf.is_empty():
			raw_bits.append("↳ " + sf)
		# Always show original filename/folder name underneath so season/episode/release info is never hidden!
		var orig := path.get_file()
		if not orig.is_empty():
			raw_bits.append(orig)
		var tg := String(info.get("tagline", ""))
		if not tg.is_empty() and not is_folder_card:
			raw_bits.append(tg)
		sub_lb.text = "  •  ".join(raw_bits)
		sub_lb.visible = not raw_bits.is_empty()
	var poster_rect: TextureRect = entry.get("poster_rect")
	var poster_ph: Control = entry.get("poster_placeholder")
	if is_instance_valid(poster_rect) and _online_meta:
		var ptex := _online_meta.get_poster_texture(info)
		if ptex != null:
			poster_rect.texture = ptex
			poster_rect.visible = true
			if is_instance_valid(poster_ph):
				poster_ph.visible = false
	# Promote newly verified metadata items to the top of their container (preserving matched group at top!)
	if meta_first_sort and not bool(entry.get("has_meta", false)):
		entry["has_meta"] = true
		var item_btn: Control = entry.get("btn")
		if is_instance_valid(item_btn) and item_btn.get_parent() != null:
			var parent := item_btn.get_parent()
			var insert_idx := 0
			for ch in parent.get_children():
				if ch == item_btn:
					break
				if ch.has_meta("has_verified_meta") and bool(ch.get_meta("has_verified_meta")):
					insert_idx += 1
				elif not is_folder_card and ch.has_meta("is_dir_row") and bool(ch.get_meta("is_dir_row")):
					insert_idx += 1
			item_btn.set_meta("has_verified_meta", true)
			if insert_idx < item_btn.get_index():
				parent.move_child(item_btn, insert_idx)
	ui_changed.emit()


func set_pinned_folders(pins: Array) -> void:
	pinned_folders = pins
	_rebuild_places_sidebar()
	_update_pin_button()
	ui_changed.emit()


func _update_pin_button() -> void:
	if not pin_btn:
		return
	var is_pinned := (library_mode == "local" and current_dir in pinned_folders)
	pin_btn.text = "📌 Pinned" if is_pinned else "📌 Pin"
	_style_button(pin_btn, is_pinned, 13, 5)


func _rebuild_places_sidebar() -> void:
	if not places_vbox:
		return
	for c in places_vbox.get_children():
		c.queue_free()
	place_btns.clear()

	var add_place := func(key: String, label: String, path: String) -> void:
		var b := Button.new()
		b.text = label
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.custom_minimum_size = Vector2(0, 42)
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_style_button(b, false, 15, 8)
		b.pressed.connect(func():
			if key == "recent":
				show_recent()
			elif key == "youtube":
				show_youtube()
			elif key == "jellyfin":
				show_jellyfin()
			else:
				browse_directory(path)
		)
		places_vbox.add_child(b)
		place_btns[key] = b

	var home := OS.get_environment("HOME")
	add_place.call("recent", "★  Recent & Resume", "")
	add_place.call("youtube", "▶  YouTube", "")
	add_place.call("jellyfin", "◈  Jellyfin Server", "")
	add_place.call("videos", "🎬  Videos", home + "/Videos")
	add_place.call("downloads", "↓  Downloads", home + "/Downloads")
	add_place.call("home", "⌂  Home", home)

	for p in pinned_folders:
		var ps := String(p)
		if not ps.is_empty():
			add_place.call("pin_" + ps, "📌  " + ps.get_file(), ps)

	var mount_roots: Array[String] = ["/mnt", "/media", "/run/media/" + OS.get_environment("USER")]
	var found_mounts := 0
	for mr: String in mount_roots:
		var d := DirAccess.open(mr)
		if d:
			d.list_dir_begin()
			var entry := d.get_next()
			while entry != "" and found_mounts < 4:
				if not entry.begins_with(".") and d.current_is_dir():
					var full: String = mr.path_join(entry)
					add_place.call("mnt_" + entry, "⛁  " + entry, full)
					found_mounts += 1
				entry = d.get_next()
			d.list_dir_end()

	var exe_samples := OS.get_executable_path().get_base_dir().path_join("samples")
	var src_samples := ProjectSettings.globalize_path("res://").simplify_path().get_base_dir().path_join("samples")
	var samples_dir := exe_samples if DirAccess.dir_exists_absolute(exe_samples) else src_samples
	if DirAccess.dir_exists_absolute(samples_dir):
		add_place.call("samples", "◆  Samples", samples_dir)


func update_file_metadata(path: String, info: Dictionary) -> void:
	if not _file_row_meta.has(path):
		return
	var entry: Dictionary = _file_row_meta[path]
	var badge_box: HBoxContainer = entry["badge_box"]
	var meta_lb: Label = entry["meta_lb"]
	if not is_instance_valid(badge_box) or not is_instance_valid(meta_lb):
		return
	_populate_badges(badge_box, path.get_file(), info)
	var dur: float = float(info.get("duration", 0.0))
	var base_sz: String = String(entry.get("size_str", ""))
	if dur > 1.0:
		meta_lb.text = base_sz + "  •  " + format_time(dur)
	ui_changed.emit()


func set_recent_movies(recents: Array) -> void:
	recent_movies = recents
	if showing_recent:
		_refresh_listing()


# ============================================================================
# File Browser Logic
# ============================================================================

func _default_videos_dir() -> String:
	var home := OS.get_environment("HOME")
	if DirAccess.dir_exists_absolute(home + "/Videos"):
		return home + "/Videos"
	return home


func _set_library_mode(mode: String) -> void:
	close_vr_keyboard()
	library_mode = mode
	showing_recent = (mode == "recent")
	if _local_tool_row:
		_local_tool_row.visible = (mode == "local" or mode == "recent")
	if _yt_panel:
		_yt_panel.visible = (mode == "youtube")
	if _jf_panel:
		_jf_panel.visible = (mode == "jellyfin")
	if _info_card and (mode == "youtube" or mode == "jellyfin"):
		_info_card.visible = false
	_update_pin_button()


func show_recent() -> void:
	_set_library_mode("recent")
	path_label.text = "Recent & Resume"
	_refresh_listing()


func show_youtube() -> void:
	_set_library_mode("youtube")
	_clear_list_container()
	if _yt_cards.is_empty():
		file_list_vbox.add_child(_make_label("Search YouTube above, click a quick chip, or paste a YouTube URL to stream on the big screen.", 16, COL_MUTED))
	ui_changed.emit()


func show_jellyfin() -> void:
	_set_library_mode("jellyfin")
	_clear_list_container()
	if _jf_client and _jf_client.is_connected_ok():
		if _jf_logout_btn:
			_jf_logout_btn.visible = true
		_jf_status_label.text = "Connected to " + _jf_client.server_url + " as " + _jf_client.username
		if _jf_current_libs.is_empty():
			_jf_client.fetch_libraries()
		elif not _jf_nav_stack.is_empty():
			var top: Dictionary = _jf_nav_stack.back()
			jellyfin_library_selected.emit(String(top["id"]), String(top["name"]))
	else:
		file_list_vbox.add_child(_make_label("Scanning local network for Jellyfin servers... Click any discovered server above, or click a field to open the VR keyboard.", 16, COL_MUTED))
		start_jellyfin_lan_scan()
	ui_changed.emit()


func force_reload_current_folder() -> void:
	if library_mode == "local" and not current_dir.is_empty():
		_refresh_listing()


func browse_directory(dir_path: String) -> void:
	if dir_path.is_empty() or not DirAccess.dir_exists_absolute(dir_path):
		return
	_set_library_mode("local")
	current_dir = dir_path.simplify_path()
	path_label.text = current_dir
	folder_changed.emit(current_dir)
	_refresh_listing()


func _go_up_directory() -> void:
	if library_mode != "local":
		browse_directory(current_dir if not current_dir.is_empty() else _default_videos_dir())
		return
	var parent := current_dir.get_base_dir()
	if not parent.is_empty() and parent != current_dir:
		browse_directory(parent)


static func _gather_videos_under(dir_path: String, out: Array[Dictionary], depth: int, max_cap: int) -> void:
	if depth > 4 or out.size() >= max_cap:
		return
	var da := DirAccess.open(dir_path)
	if not da:
		return
	da.list_dir_begin()
	var nm := da.get_next()
	while nm != "" and out.size() < max_cap:
		if not nm.begins_with("."):
			var full := dir_path.path_join(nm)
			if da.current_is_dir():
				_gather_videos_under(full, out, depth + 1, max_cap)
			elif nm.get_extension().to_lower() in VIDEO_EXTS:
				var fa := FileAccess.open(full, FileAccess.READ)
				var sz := fa.get_length() if fa else 0
				out.append({
					"name": nm,
					"path": full,
					"size": sz,
					"mtime": FileAccess.get_modified_time(full),
				})
		nm = da.get_next()
	da.list_dir_end()


func _clear_list_container() -> void:
	_pending_dirs.clear()
	_pending_files.clear()
	_pending_dgrid = null
	_pending_mgrid = null
	_pending_total = 0
	_pending_built = 0
	_pending_paths_all.clear()
	for c in file_list_vbox.get_children():
		c.queue_free()
	_file_row_meta.clear()
	if library_scroll:
		library_scroll.scroll_vertical = 0


func _refresh_listing() -> void:
	if library_mode == "youtube" or library_mode == "jellyfin":
		return
	_clear_list_container()
	if _meta_prober:
		_meta_prober.clear_queue()
	if _online_meta:
		_online_meta.clear_queue()

	var q := filter_edit.text.strip_edges().to_lower()

	if showing_recent:
		if recent_movies.is_empty():
			file_list_vbox.add_child(_make_label("No recently played movies yet. Pick a folder on the left or drag a file onto the window.", 17, COL_MUTED))
			ui_changed.emit()
			return
		var target_parent: Control = file_list_vbox
		if grid_view_mode:
			var gg := GridContainer.new()
			gg.columns = 4
			gg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			gg.add_theme_constant_override("h_separation", 10)
			gg.add_theme_constant_override("v_separation", 10)
			file_list_vbox.add_child(gg)
			target_parent = gg
		for item in recent_movies:
			var p: String = item.get("path", "")
			var fname := p.get_file()
			if not q.is_empty() and fname.to_lower().find(q) == -1:
				continue
			var pos: float = float(item.get("pos", 0.0))
			var dur: float = float(item.get("dur", 0.0))
			var meta := "Resume " + format_time(pos) if pos > 5.0 and pos < dur - 10.0 else "Played recently"
			if dur > 1.0:
				meta += "  (%d%%)" % int(clampf(pos / dur * 100.0, 0.0, 100.0))
			var info: Dictionary = _meta_prober.request_probe(p) if _meta_prober else {}
			var rpos := pos if pos > 5.0 and pos < dur - 10.0 else 0.0
			if grid_view_mode:
				_add_grid_movie_card(target_parent, fname, p, meta, info, rpos, "", meta)
			else:
				_add_file_row(fname, p, false, meta, info, rpos, "")
		ui_changed.emit()
		return

	# Scan directory in a background Thread so folders with hundreds of files never freeze VR!
	_scan_serial += 1
	var serial := _scan_serial
	if _scan_thread and _scan_thread.is_started():
		_scan_thread.wait_to_finish()
	path_label.text = current_dir + "  (Scanning...)"
	_scan_thread = Thread.new()
	_scan_thread.start(_scan_dir_worker.bind(current_dir, recursive_mode, q, sort_mode, serial))
	ui_changed.emit()


func _scan_dir_worker(dir_path: String, is_recursive: bool, q: String, smode: int, serial: int) -> void:
	var dirs: Array = []
	var files: Array = []
	var da := DirAccess.open(dir_path)
	if not da:
		call_deferred("_on_scan_finished", serial, dirs, files, "Unable to open folder: " + dir_path)
		return

	da.list_dir_begin()
	var nm := da.get_next()
	while nm != "":
		if not nm.begins_with("."):
			var full := dir_path.path_join(nm)
			if da.current_is_dir():
				if is_recursive:
					# Smart Subfolders: hoist single-movie folders directly, keep multi-video folders (TV shows/collections) grouped!
					var sub_vids: Array[Dictionary] = []
					_gather_videos_under(full, sub_vids, 0, 200)
					if sub_vids.size() == 1:
						var sv: Dictionary = sub_vids[0]
						var sname := String(sv["name"])
						if q.is_empty() or sname.to_lower().find(q) != -1 or nm.to_lower().find(q) != -1:
							files.append({
								"name": sname,
								"rel": nm,
								"path": String(sv["path"]),
								"size": int(sv["size"]),
								"mtime": int(sv["mtime"]),
							})
					elif sub_vids.size() > 1:
						if q.is_empty() or nm.to_lower().find(q) != -1:
							dirs.append({
								"name": nm,
								"path": full,
								"size": 0,
								"mtime": FileAccess.get_modified_time(full),
								"video_count": sub_vids.size(),
							})
				else:
					if q.is_empty() or nm.to_lower().find(q) != -1:
						dirs.append({
							"name": nm,
							"path": full,
							"size": 0,
							"mtime": FileAccess.get_modified_time(full),
							"video_count": 0,
						})
			else:
				if nm.get_extension().to_lower() in VIDEO_EXTS:
					if q.is_empty() or nm.to_lower().find(q) != -1:
						var fa := FileAccess.open(full, FileAccess.READ)
						var sz := fa.get_length() if fa else 0
						files.append({
							"name": nm,
							"rel": "",
							"path": full,
							"size": sz,
							"mtime": FileAccess.get_modified_time(full),
						})
		nm = da.get_next()
	da.list_dir_end()

	dirs.sort_custom(func(a, b): return String(a["name"]).to_lower() < String(b["name"]).to_lower())
	if smode == 0:
		files.sort_custom(func(a, b): return String(a["name"]).to_lower() < String(b["name"]).to_lower())
	elif smode == 1:
		files.sort_custom(func(a, b): return int(a["size"]) > int(b["size"]))
	else:
		files.sort_custom(func(a, b): return int(a["mtime"]) > int(b["mtime"]))

	call_deferred("_on_scan_finished", serial, dirs, files, "")


func _on_scan_finished(serial: int, dirs: Array, files: Array, err_msg: String) -> void:
	if _scan_thread and _scan_thread.is_started():
		_scan_thread.wait_to_finish()
		_scan_thread = null
	if serial != _scan_serial or library_mode != "local":
		return
	_clear_list_container()
	path_label.text = current_dir
	if not err_msg.is_empty():
		file_list_vbox.add_child(_make_label(err_msg, 17, Color(0.95, 0.45, 0.42)))
		ui_changed.emit()
		return
	if dirs.is_empty() and files.is_empty():
		var q := filter_edit.text.strip_edges()
		var msg := "No video files found in this folder."
		if recursive_mode:
			msg = "No video files found in this folder or its subfolders."
		if not q.is_empty():
			msg = "No matches for \"" + q + "\""
		file_list_vbox.add_child(_make_label(msg, 17, COL_MUTED))
		ui_changed.emit()
		return

	for d in dirs:
		_pending_paths_all.append(String(d["path"]))
	for f in files:
		_pending_paths_all.append(String(f["path"]))

	# Default sort: place items with verified online metadata at the top (preserving chosen sort within groups!)
	if meta_first_sort and _online_meta:
		var dirs_matched: Array = []
		var dirs_unmatched: Array = []
		for d in dirs:
			var vcnt := int(d.get("video_count", 0))
			if vcnt > 1 and _online_meta.has_verified_cache_for_file(String(d["path"]), true):
				dirs_matched.append(d)
			else:
				dirs_unmatched.append(d)
		dirs = dirs_matched + dirs_unmatched

		var files_matched: Array = []
		var files_unmatched: Array = []
		for f in files:
			if _online_meta.has_verified_cache_for_file(String(f["path"]), false):
				files_matched.append(f)
			else:
				files_unmatched.append(f)
		files = files_matched + files_unmatched

	if grid_view_mode:
		if not dirs.is_empty():
			_pending_dgrid = GridContainer.new()
			_pending_dgrid.columns = 4
			_pending_dgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_pending_dgrid.add_theme_constant_override("h_separation", 10)
			_pending_dgrid.add_theme_constant_override("v_separation", 10)
			file_list_vbox.add_child(_pending_dgrid)
		if not files.is_empty():
			_pending_mgrid = GridContainer.new()
			_pending_mgrid.columns = 4
			_pending_mgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_pending_mgrid.add_theme_constant_override("h_separation", 10)
			_pending_mgrid.add_theme_constant_override("v_separation", 10)
			file_list_vbox.add_child(_pending_mgrid)

	_pending_dirs = dirs
	_pending_files = files
	_pending_total = dirs.size() + files.size()
	_pending_built = 0
	# Immediately emit first batch so small folders render instantaneously on the same frame!
	_process(0.0)


func _emit_dir_item(d: Dictionary) -> void:
	var dp := String(d["path"])
	var dname := String(d["name"])
	var vcnt := int(d.get("video_count", 0))
	var meta_lbl := ("%d videos" % vcnt) if vcnt > 0 else "Folder"
	if grid_view_mode and _pending_dgrid:
		if vcnt > 1:
			# Multi-video folder (TV show / collection): show full card with online poster/title if found!
			_add_grid_folder_card(_pending_dgrid, dname, dp, meta_lbl)
		else:
			var fb := Button.new()
			fb.text = "📁  " + dname
			fb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			fb.clip_text = true
			fb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			fb.custom_minimum_size = Vector2(0, 44)
			fb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_style_button(fb, false, 14, 8)
			fb.pressed.connect(func(): browse_directory(dp))
			_pending_dgrid.add_child(fb)
	else:
		_add_file_row("📁  " + dname, dp, true, meta_lbl, {}, 0.0, "")


func _emit_file_item(f: Dictionary) -> void:
	var fp := String(f["path"])
	var sz_str := _format_bytes(int(f["size"]))
	var info: Dictionary = _meta_prober.request_probe(fp) if _meta_prober else {}
	var meta_txt := sz_str
	if info.has("duration") and float(info["duration"]) > 1.0:
		meta_txt += "  •  " + format_time(float(info["duration"]))
	if grid_view_mode and _pending_mgrid:
		_add_grid_movie_card(_pending_mgrid, String(f["name"]), fp, meta_txt, info, 0.0, String(f.get("rel", "")), sz_str)
	else:
		_add_file_row(String(f["name"]), fp, false, meta_txt, info, 0.0, String(f.get("rel", "")), sz_str)


func _add_grid_folder_card(parent: Control, folder_name: String, full_path: String, meta_text: String) -> void:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 260)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.clip_contents = true
	btn.add_theme_stylebox_override("normal", _style_box(Color(0.10, 0.115, 0.16, 0.90), COL_BORDER, 10, 1, 8))
	btn.add_theme_stylebox_override("hover", _style_box(Color(0.14, 0.16, 0.22, 0.95), COL_ACCENT, 10, 2, 8))
	btn.add_theme_stylebox_override("pressed", _style_box(COL_ACCENT_DIM, COL_ACCENT, 10, 2, 8))

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 8)
	pad.add_theme_constant_override("margin_right", 8)
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 8)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(vbox)

	var pbox := PanelContainer.new()
	pbox.custom_minimum_size = Vector2(0, 142)
	pbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pbox.clip_contents = true
	pbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pbox.add_theme_stylebox_override("panel", _style_box(Color(0.05, 0.06, 0.09, 0.92), COL_BORDER.darkened(0.35), 8, 1, 0))
	vbox.add_child(pbox)

	var oinfo: Dictionary = (_online_meta.request_lookup(full_path, true) if _online_meta else {})
	var ptex := _online_meta.get_poster_texture(oinfo) if (_online_meta and not oinfo.is_empty()) else null

	var pr := TextureRect.new()
	pr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pr.texture = ptex
	pr.visible = (ptex != null)
	pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pbox.add_child(pr)

	var ph := CenterContainer.new()
	ph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ph.visible = (ptex == null)
	ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var phl := _make_label("📁", 40, COL_ACCENT)
	phl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ph.add_child(phl)
	pbox.add_child(ph)

	var display_title := _format_online_display_title("📁 " + folder_name, full_path, oinfo, true)

	var nlb := _make_label(display_title, 14, COL_ACCENT)
	nlb.custom_minimum_size = Vector2(0, 38)
	nlb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nlb.max_lines_visible = 2
	nlb.clip_text = true
	nlb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nlb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(nlb)

	var mlb := _make_label(meta_text + "  •  Open Folder", 12, COL_BLUE)
	mlb.custom_minimum_size.x = 0
	mlb.clip_text = true
	mlb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	mlb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(mlb)

	var sub_lb := _make_label(folder_name, 11, COL_MUTED)
	sub_lb.visible = not oinfo.is_empty()
	sub_lb.custom_minimum_size.x = 0
	sub_lb.clip_text = true
	sub_lb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sub_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(sub_lb)

	btn.set_meta("has_verified_meta", not oinfo.is_empty())
	btn.set_meta("is_dir_row", true)
	_file_row_meta[full_path] = {
		"btn": btn,
		"is_folder": true,
		"has_meta": not oinfo.is_empty(),
		"badge_box": null,
		"meta_lb": mlb,
		"name_lb": nlb,
		"sub_lb": sub_lb,
		"poster_rect": pr,
		"poster_placeholder": ph,
		"size_str": meta_text,
		"subfolder": "",
	}
	btn.pressed.connect(func(): browse_directory(full_path))
	parent.add_child(btn)


func _add_file_row(label_text: String, full_path: String, is_dir: bool, meta_text: String, info: Dictionary, resume_pos: float, subfolder: String = "", size_str: String = "") -> void:
	var btn := Button.new()
	btn.custom_minimum_size.y = 58 if not subfolder.is_empty() else 52
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE_ALT if not is_dir else Color(0.10, 0.115, 0.155, 0.96), COL_BORDER, 8, 1, 10))
	btn.add_theme_stylebox_override("hover", _style_box(COL_SURFACE_ALT.lightened(0.18), COL_ACCENT, 8, 1, 10))
	btn.add_theme_stylebox_override("pressed", _style_box(COL_ACCENT_DIM, COL_ACCENT, 8, 1, 10))

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 14)
	pad.add_theme_constant_override("margin_right", 14)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(row)

	var name_col := VBoxContainer.new()
	name_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_col.alignment = BoxContainer.ALIGNMENT_CENTER
	name_col.add_theme_constant_override("separation", 0)
	name_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_col)

	var is_video_folder := is_dir and meta_text.contains("videos")
	var oinfo: Dictionary = (_online_meta.request_lookup(full_path, is_video_folder) if (_online_meta and (not is_dir or is_video_folder)) else {})
	var display_title := _format_online_display_title(label_text, full_path, oinfo, is_dir)

	var name_lb := _make_label(display_title, 16, COL_ACCENT if is_dir else COL_TEXT)
	name_lb.custom_minimum_size.x = 0
	name_lb.clip_text = true
	name_lb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_col.add_child(name_lb)

	var sub_bits: Array[String] = []
	if not subfolder.is_empty():
		sub_bits.append("↳ " + subfolder)
	if not oinfo.is_empty():
		sub_bits.append(full_path.get_file())
		if not String(oinfo.get("tagline", "")).is_empty() and not is_dir:
			sub_bits.append(String(oinfo["tagline"]))
	var sub_lb := _make_label("  •  ".join(sub_bits), 12, COL_MUTED)
	sub_lb.custom_minimum_size.x = 0
	sub_lb.clip_text = true
	sub_lb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sub_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_lb.visible = not sub_bits.is_empty()
	name_col.add_child(sub_lb)

	var badge_box := HBoxContainer.new()
	badge_box.add_theme_constant_override("separation", 5)
	badge_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(badge_box)
	if not is_dir:
		_populate_badges(badge_box, label_text, info)

	var meta_lb := _make_label(meta_text, 14, COL_MUTED)
	meta_lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	meta_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	meta_lb.custom_minimum_size.x = 155 if not is_dir else 80
	meta_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(meta_lb)

	btn.set_meta("has_verified_meta", not oinfo.is_empty())
	btn.set_meta("is_dir_row", is_dir)
	if not is_dir or is_video_folder:
		_file_row_meta[full_path] = { "btn": btn, "is_folder": is_dir, "has_meta": not oinfo.is_empty(), "badge_box": badge_box, "meta_lb": meta_lb, "name_lb": name_lb, "sub_lb": sub_lb, "size_str": size_str, "subfolder": subfolder }
		if not oinfo.is_empty() and not is_dir:
			show_online_info_card(oinfo)
	if not is_dir:
		btn.pressed.connect(func(): file_selected.emit(full_path, resume_pos))
	else:
		btn.pressed.connect(func(): browse_directory(full_path))

	file_list_vbox.add_child(btn)


func _add_grid_movie_card(parent: Control, label_text: String, full_path: String, meta_text: String, info: Dictionary, resume_pos: float, subfolder: String = "", size_str: String = "") -> void:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 272)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.clip_contents = true
	btn.add_theme_stylebox_override("normal", _style_box(COL_SURFACE_ALT, COL_BORDER, 10, 1, 8))
	btn.add_theme_stylebox_override("hover", _style_box(COL_SURFACE_ALT.lightened(0.18), COL_ACCENT, 10, 2, 8))
	btn.add_theme_stylebox_override("pressed", _style_box(COL_ACCENT_DIM, COL_ACCENT, 10, 2, 8))

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 8)
	pad.add_theme_constant_override("margin_right", 8)
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 8)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(vbox)

	# Poster frame (live online poster or clean dark cinema film banner)
	var poster_box := PanelContainer.new()
	poster_box.custom_minimum_size = Vector2(0, 152)
	poster_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	poster_box.clip_contents = true
	poster_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	poster_box.add_theme_stylebox_override("panel", _style_box(Color(0.05, 0.06, 0.09, 0.92), COL_BORDER.darkened(0.35), 8, 1, 0))
	vbox.add_child(poster_box)

	var oinfo: Dictionary = (_online_meta.request_lookup(full_path, true) if _online_meta else {})
	var ptex := _online_meta.get_poster_texture(oinfo) if (_online_meta and not oinfo.is_empty()) else null

	var poster_rect := TextureRect.new()
	poster_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	poster_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	poster_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	poster_rect.texture = ptex
	poster_rect.visible = (ptex != null)
	poster_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	poster_box.add_child(poster_rect)

	var poster_ph := CenterContainer.new()
	poster_ph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	poster_ph.visible = (ptex == null)
	poster_ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ph_lbl := _make_label("🎬", 40, COL_ACCENT.darkened(0.15))
	ph_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	poster_ph.add_child(ph_lbl)
	poster_box.add_child(poster_ph)

	var display_title := _format_online_display_title(label_text, full_path, oinfo, false)

	var name_lb := _make_label(display_title, 14, COL_TEXT)
	name_lb.custom_minimum_size = Vector2(0, 36)
	name_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lb.max_lines_visible = 2
	name_lb.clip_text = true
	name_lb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(name_lb)

	var badge_box := HBoxContainer.new()
	badge_box.add_theme_constant_override("separation", 4)
	badge_box.clip_contents = true
	badge_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(badge_box)
	_populate_badges(badge_box, label_text, info)

	var meta_lb := _make_label(meta_text, 12, COL_MUTED)
	meta_lb.custom_minimum_size.x = 0
	meta_lb.clip_text = true
	meta_lb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(meta_lb)

	var grid_sub_bits: Array[String] = []
	if not subfolder.is_empty():
		grid_sub_bits.append("↳ " + subfolder)
	if not oinfo.is_empty():
		grid_sub_bits.append(full_path.get_file())
	var sub_lb := _make_label("  •  ".join(grid_sub_bits), 11, COL_BLUE if not subfolder.is_empty() else COL_MUTED)
	sub_lb.visible = not grid_sub_bits.is_empty()
	sub_lb.custom_minimum_size.x = 0
	sub_lb.clip_text = true
	sub_lb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sub_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(sub_lb)

	btn.set_meta("has_verified_meta", not oinfo.is_empty())
	btn.set_meta("is_dir_row", false)
	_file_row_meta[full_path] = {
		"btn": btn,
		"is_folder": false,
		"has_meta": not oinfo.is_empty(),
		"badge_box": badge_box,
		"meta_lb": meta_lb,
		"name_lb": name_lb,
		"sub_lb": sub_lb,
		"poster_rect": poster_rect,
		"poster_placeholder": poster_ph,
		"size_str": size_str,
		"subfolder": subfolder,
	}
	if not oinfo.is_empty():
		show_online_info_card(oinfo)
	btn.pressed.connect(func(): file_selected.emit(full_path, resume_pos))
	parent.add_child(btn)


func _populate_badges(badge_box: HBoxContainer, fname: String, info: Dictionary) -> void:
	for c in badge_box.get_children():
		c.queue_free()

	var badges: Array[String] = []
	var smode := int(info.get("stereo_mode", -1)) if not info.is_empty() else -1
	if smode > 0:
		badges.append("3D " + String(STEREO_LABELS.get(smode, "")))
	else:
		for bg in _detect_badges(fname):
			if bg.begins_with("3D"):
				badges.append(bg)

	if not info.is_empty():
		var w := int(info.get("width", 0))
		var h := int(info.get("height", 0))
		if w > 0 and h > 0:
			badges.append("%dx%d" % [w, h])
		var codec := String(info.get("codec", ""))
		if not codec.is_empty():
			badges.append(codec)
	else:
		for bg in _detect_badges(fname):
			if not bg.begins_with("3D"):
				badges.append(bg)

	for bg in badges:
		var pill := PanelContainer.new()
		pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pc := COL_BLUE if bg.begins_with("3D") else (COL_ACCENT if bg in ["HEVC", "AV1", "4K"] else COL_MUTED)
		pill.add_theme_stylebox_override("panel", _style_box(Color(pc.r * 0.22, pc.g * 0.22, pc.b * 0.22, 0.95), pc, 6, 1, 5))
		var pl := _make_label(bg, 12, pc.lightened(0.25))
		pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pill.add_child(pl)
		badge_box.add_child(pill)


static func _detect_badges(fname: String) -> Array[String]:
	var out: Array[String] = []
	var low := fname.to_lower()
	if low.contains("full-sbs") or low.contains("full_sbs") or low.contains("full.sbs") or low.contains("fsbs") or low.contains("f-sbs"):
		out.append("3D Full-SBS")
	elif low.contains("half-sbs") or low.contains("hsbs") or low.contains("h-sbs") or low.contains("sbs"):
		out.append("3D SBS")
	elif low.contains("full-ou") or low.contains("fou") or low.contains("f-ou"):
		out.append("3D Full-OU")
	elif low.contains("half-ou") or low.contains("hou") or low.contains("h-ou") or low.contains("tab") or low.contains("over-under"):
		out.append("3D OU")
	if low.contains("2160p") or low.contains("4k") or low.contains("uhd"):
		out.append("4K")
	if low.contains("hevc") or low.contains("h265") or low.contains("h.265") or low.contains("x265"):
		out.append("HEVC")
	return out


static func _format_bytes(sz: int) -> String:
	if sz >= 1073741824:
		return "%.1f GB" % (float(sz) / 1073741824.0)
	if sz >= 1048576:
		return "%.0f MB" % (float(sz) / 1048576.0)
	if sz >= 1024:
		return "%.0f KB" % (float(sz) / 1024.0)
	return "%d B" % sz


static func format_time(secs: float) -> String:
	var s := maxi(0, int(roundf(secs)))
	var h := s / 3600
	var m := (s % 3600) / 60
	var r := s % 60
	return "%02d:%02d:%02d" % [h, m, r]
