class_name VRRig
extends Node3D

# Hybrid OpenXR + Desktop Rig with Dual Laser Pointer SubViewport UI Interaction
# - Uses Godot 4.8 standard OpenXR action names ("godot" action set)
# - Clean rigid-body HMD auto-centering on session_begun, pose_recentered, & manual recenter
# - Gracefully falls back to smooth Desktop camera look + direct mouse interaction

signal toggle_console_requested
signal toggle_pause_requested
signal seek_relative_requested(seconds: float)
signal volume_step_requested(delta_vol: float)
signal recenter_requested
signal xr_quit_requested
signal console_scroll_requested(delta_px: float)

const CONSOLE_WIDTH_M := 1.54
const CONSOLE_HEIGHT_M := 0.94
const CONSOLE_RADIUS := 2.45
const CONSOLE_PIXELS := Vector2i(1400, 860)
const HEADER_DRAG_PX := 76.0

var xr_active := false
var xr_iface: OpenXRInterface = null
var _xr_focused := true
var force_desktop := false

var xr_origin: XROrigin3D
var xr_camera: XRCamera3D
var left_ctrl: XRController3D
var right_ctrl: XRController3D
var left_body: Node3D
var right_body: Node3D
var left_laser: MeshInstance3D
var right_laser: MeshInstance3D
var left_dot: MeshInstance3D
var right_dot: MeshInstance3D

var desktop_camera: Camera3D
var desktop_yaw := 0.0
var desktop_pitch := 0.06
var desktop_rmb_down := false
var desktop_seat_pos := Vector3(0.0, 2.22, 1.45)

# Floating 3D Console
var console_root: Node3D
var console_mesh_inst: MeshInstance3D
var console_area: Area3D
var console_viewport: SubViewport
var console_visible := true

# Floating brief HUD toast (shown when seeking/volume/pause with console hidden)
var toast_root: Node3D
var toast_label: Label3D
var toast_timer := 0.0

# Auto-centering state (waits for live tracked HMD pose after OpenXR session starts)
var _pending_auto_recenter := false
var _recenter_wait_elapsed := 0.0
var _recenter_settled_frames := 0

# Console 3D dragging state (VR grip / header trigger, Desktop MMB / header LMB)
var _dragging_console := false
var _drag_hand := -1  # -1=desktop mouse, 0=left VR, 1=right VR
var _drag_dist := 1.32
var _drag_offset := Vector3.ZERO
var _drag_target_pos := Vector3.ZERO
var _desktop_mmb_down := false
var _desktop_lmb_header := false

# Pointer & input state
var _active_hand := 1  # 0=left, 1=right
var _last_vp_pos := Vector2(-1, -1)
var _trigger_was_down := [false, false]
var _grip_was_down := [false, false]
var _primary_was_down := [false, false]
var _secondary_was_down := [false, false]
var _trackpad_was_down := [false, false]
var _console_toggle_cooldown := 0.0
var _console_redraw_dirty := false
var _console_redraw_cooldown := 0.0
var _console_disable_timer := -1.0
var _seek_cooldown := 0.0
var _vol_cooldown := 0.0
var _scroll_cooldown := 0.0
var _joy_cache := [Vector2.ZERO, Vector2.ZERO]
var _logged_stick_once := false


func _ready() -> void:
	_parse_args()
	_build_console_surface()
	_build_toast()
	_setup_xr_or_desktop()
	set_seat_position(desktop_seat_pos, true)


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--desktop" or a == "--capture-shots":
			force_desktop = true
	for a in OS.get_cmdline_args():
		if a == "--desktop":
			force_desktop = true


func _setup_xr_or_desktop() -> void:
	xr_origin = XROrigin3D.new()
	xr_origin.name = "XROrigin3D"
	add_child(xr_origin)

	xr_camera = XRCamera3D.new()
	xr_camera.name = "XRCamera3D"
	xr_camera.near = 0.05
	xr_camera.far = 120.0
	xr_origin.add_child(xr_camera)

	left_ctrl = XRController3D.new()
	left_ctrl.name = "LeftController"
	left_ctrl.tracker = &"left_hand"
	left_ctrl.pose = &"aim"
	left_ctrl.input_vector2_changed.connect(_on_ctrl_vec2.bind(0))
	xr_origin.add_child(left_ctrl)

	right_ctrl = XRController3D.new()
	right_ctrl.name = "RightController"
	right_ctrl.tracker = &"right_hand"
	right_ctrl.pose = &"aim"
	right_ctrl.input_vector2_changed.connect(_on_ctrl_vec2.bind(1))
	xr_origin.add_child(right_ctrl)

	left_body = _make_controller_mesh(Color(0.32, 0.72, 1.0))
	right_body = _make_controller_mesh(Color(0.95, 0.62, 0.22))
	left_ctrl.add_child(left_body)
	right_ctrl.add_child(right_body)

	left_laser = _make_laser_beam(Color(0.32, 0.72, 1.0))
	right_laser = _make_laser_beam(Color(0.32, 0.72, 1.0))
	left_ctrl.add_child(left_laser)
	right_ctrl.add_child(right_laser)

	left_dot = _make_laser_dot(Color(0.95, 0.98, 1.0))
	right_dot = _make_laser_dot(Color(0.95, 0.98, 1.0))
	add_child(left_dot)
	add_child(right_dot)

	desktop_camera = Camera3D.new()
	desktop_camera.name = "DesktopCamera"
	desktop_camera.fov = 68.0
	desktop_camera.near = 0.05
	desktop_camera.far = 120.0
	add_child(desktop_camera)

	if not force_desktop:
		var found := XRServer.find_interface("OpenXR")
		if found and (found.is_initialized() or found.initialize()):
			xr_active = true
			xr_iface = found as OpenXRInterface
			XRServer.clear_reference_frame()
			# On native Wayland, MAILBOX is supported natively; on X11 use VSYNC_DISABLED so the
			# desktop mirror never locks to a mismatched monitor refresh rate. We also minimize
			# the desktop mirror once OpenXR begins to eliminate KWin/XWayland swapchain stalls.
			if DisplayServer.get_name() == "Wayland":
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_MAILBOX)
			else:
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED, false)
			DisplayServer.screen_set_keep_on(true)
			get_viewport().physics_object_picking = false
			get_viewport().use_xr = true
			xr_camera.current = true
			desktop_camera.current = false
			if xr_iface:
				xr_iface.session_begun.connect(_on_xr_session_begun)
				xr_iface.pose_recentered.connect(_schedule_auto_recenter)
				if xr_iface.has_signal("instance_exiting"):
					xr_iface.instance_exiting.connect(func(): xr_quit_requested.emit())
				if xr_iface.has_signal("session_focussed"):
					xr_iface.session_focussed.connect(func(): _xr_focused = true)
				if xr_iface.has_signal("session_visible"):
					xr_iface.session_visible.connect(func(): _xr_focused = false)
				if xr_iface.is_initialized():
					xr_iface.set_action_set_active("godot", true)
			_schedule_auto_recenter()
			print("[VRRig] OpenXR active: ", found.get_name())
			return

	# Graceful desktop fallback (enable VSync on desktop only, keep window freely resizable)
	xr_active = false
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED, false)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	xr_origin.visible = false
	left_dot.visible = false
	right_dot.visible = false
	desktop_camera.current = true
	print("[VRRig] Running in Desktop preview mode (RMB drag to look, click UI directly)")


func _on_xr_session_begun() -> void:
	if xr_iface:
		xr_iface.set_action_set_active("godot", true)
	# Minimize desktop mirror window on Linux VR so KWin/XWayland desktop presentation
	# (e.g. 85 Hz monitor vs 90 Hz HMD) cannot stall OpenXR xrWaitFrame/xrEndFrame.
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)
	_schedule_auto_recenter()


func _schedule_auto_recenter() -> void:
	_pending_auto_recenter = true
	_recenter_wait_elapsed = 0.0
	_recenter_settled_frames = 0


func _make_controller_mesh(accent: Color) -> Node3D:
	var root := Node3D.new()

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.11, 0.12, 0.15)
	body_mat.roughness = 0.35
	body_mat.metallic = 0.72

	var grip := MeshInstance3D.new()
	var gcyl := CylinderMesh.new()
	gcyl.top_radius = 0.017
	gcyl.bottom_radius = 0.020
	gcyl.height = 0.125
	gcyl.radial_segments = 16
	grip.mesh = gcyl
	grip.material_override = body_mat
	grip.rotation_degrees.x = 68.0
	grip.position = Vector3(0.0, -0.028, 0.045)
	root.add_child(grip)

	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = accent
	ring_mat.emission_enabled = true
	ring_mat.emission = accent
	ring_mat.emission_energy_multiplier = 1.6

	var tip := MeshInstance3D.new()
	var ttor := TorusMesh.new()
	ttor.inner_radius = 0.011
	ttor.outer_radius = 0.016
	tip.mesh = ttor
	tip.material_override = ring_mat
	tip.rotation_degrees.x = 90.0
	tip.position = Vector3(0.0, 0.0, -0.012)
	root.add_child(tip)

	return root


func _make_laser_beam(col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.0028
	cyl.bottom_radius = 0.0028
	cyl.height = 1.0
	cyl.radial_segments = 8
	mi.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(col.r, col.g, col.b, 0.72)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.render_priority = 28
	mi.material_override = mat
	mi.rotation_degrees.x = 90.0
	mi.position = Vector3(0, 0, -0.5)
	mi.visible = false
	return mi


func _make_laser_dot(col: Color) -> MeshInstance3D:
	# Two-layer always-on-top cursor (dark contrast halo + glowing bright center) rendered ABOVE
	# the translucent curved console (priority 10) and pop-up VR keyboard!
	var mi := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.0105
	sp.height = 0.021
	mi.mesh = sp
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(col.r, col.g, col.b, 1.0)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.render_priority = 30
	mi.material_override = mat

	var halo := MeshInstance3D.new()
	var hsp := SphereMesh.new()
	hsp.radius = 0.0155
	hsp.height = 0.031
	halo.mesh = hsp
	var hmat := StandardMaterial3D.new()
	hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hmat.albedo_color = Color(0.02, 0.03, 0.05, 0.90)
	hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hmat.no_depth_test = true
	hmat.render_priority = 29
	halo.material_override = hmat
	mi.add_child(halo)

	mi.visible = false
	return mi


func _build_console_surface() -> void:
	console_viewport = SubViewport.new()
	console_viewport.name = "ConsoleSubViewport"
	console_viewport.size = CONSOLE_PIXELS
	console_viewport.transparent_bg = true
	console_viewport.disable_3d = true
	console_viewport.gui_embed_subwindows = true
	console_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(console_viewport)

	console_root = Node3D.new()
	console_root.name = "ConsoleRoot"
	add_child(console_root)

	# Curved cylindrical 3D arc mesh (concave wrap toward viewer!)
	console_mesh_inst = MeshInstance3D.new()
	var segs := 28
	var max_ang := (CONSOLE_WIDTH_M * 0.5) / CONSOLE_RADIUS
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segs):
		var u0 := float(i) / float(segs)
		var u1 := float(i + 1) / float(segs)
		var a0 := lerpf(-max_ang, max_ang, u0)
		var a1 := lerpf(-max_ang, max_ang, u1)
		var x0 := sin(a0) * CONSOLE_RADIUS
		var z0 := CONSOLE_RADIUS - cos(a0) * CONSOLE_RADIUS
		var x1 := sin(a1) * CONSOLE_RADIUS
		var z1 := CONSOLE_RADIUS - cos(a1) * CONSOLE_RADIUS
		var yt := CONSOLE_HEIGHT_M * 0.5
		var yb := -CONSOLE_HEIGHT_M * 0.5
		var n0 := Vector3(-sin(a0), 0.0, cos(a0)).normalized()
		var n1 := Vector3(-sin(a1), 0.0, cos(a1)).normalized()

		st.set_normal(n0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(Vector3(x0, yt, z0))
		st.set_normal(n1); st.set_uv(Vector2(u1, 0.0)); st.add_vertex(Vector3(x1, yt, z1))
		st.set_normal(n1); st.set_uv(Vector2(u1, 1.0)); st.add_vertex(Vector3(x1, yb, z1))
		st.set_normal(n0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(Vector3(x0, yt, z0))
		st.set_normal(n1); st.set_uv(Vector2(u1, 1.0)); st.add_vertex(Vector3(x1, yb, z1))
		st.set_normal(n0); st.set_uv(Vector2(u0, 1.0)); st.add_vertex(Vector3(x0, yb, z0))
	console_mesh_inst.mesh = st.commit()
	console_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = console_viewport.get_texture()
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mat.render_priority = 10
	console_mesh_inst.material_override = mat
	console_root.add_child(console_mesh_inst)

	# Sleek thin metallic 3D outer rim strips following the exact curve for stereo depth!
	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.28, 0.36, 0.50, 0.72)
	rim_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rim_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rim_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	rim_mat.render_priority = 9
	var rst := SurfaceTool.new()
	rst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var add_rim_seg := func(p0: Vector3, p1: Vector3, thick: float, depth: float) -> void:
		var v0 := p0 + Vector3(0, thick, 0)
		var v1 := p1 + Vector3(0, thick, 0)
		var v2 := p1 + Vector3(0, -thick, -depth)
		var v3 := p0 + Vector3(0, -thick, -depth)
		rst.add_vertex(v0); rst.add_vertex(v1); rst.add_vertex(v2)
		rst.add_vertex(v0); rst.add_vertex(v2); rst.add_vertex(v3)
	for i in range(segs):
		var a0 := lerpf(-max_ang, max_ang, float(i) / float(segs))
		var a1 := lerpf(-max_ang, max_ang, float(i + 1) / float(segs))
		var p0t := Vector3(sin(a0) * CONSOLE_RADIUS, CONSOLE_HEIGHT_M * 0.5 + 0.008, CONSOLE_RADIUS - cos(a0) * CONSOLE_RADIUS)
		var p1t := Vector3(sin(a1) * CONSOLE_RADIUS, CONSOLE_HEIGHT_M * 0.5 + 0.008, CONSOLE_RADIUS - cos(a1) * CONSOLE_RADIUS)
		var p0b := Vector3(sin(a0) * CONSOLE_RADIUS, -CONSOLE_HEIGHT_M * 0.5 - 0.008, CONSOLE_RADIUS - cos(a0) * CONSOLE_RADIUS)
		var p1b := Vector3(sin(a1) * CONSOLE_RADIUS, -CONSOLE_HEIGHT_M * 0.5 - 0.008, CONSOLE_RADIUS - cos(a1) * CONSOLE_RADIUS)
		add_rim_seg.call(p0t, p1t, 0.006, 0.016)
		add_rim_seg.call(p0b, p1b, 0.006, 0.016)
	var rim_mi := MeshInstance3D.new()
	rim_mi.mesh = rst.commit()
	rim_mi.material_override = rim_mat
	rim_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	console_root.add_child(rim_mi)

	# Keep lightweight Area3D placeholder
	console_area = Area3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(CONSOLE_WIDTH_M, CONSOLE_HEIGHT_M, 0.04)
	cs.shape = bs
	console_area.add_child(cs)
	console_root.add_child(console_area)


func _build_toast() -> void:
	toast_root = Node3D.new()
	toast_root.visible = false
	add_child(toast_root)

	toast_label = Label3D.new()
	toast_label.text = ""
	toast_label.font_size = 44
	toast_label.outline_size = 12
	toast_label.outline_modulate = Color(0, 0, 0, 0.90)
	toast_label.modulate = Color(0.96, 0.98, 1.0)
	toast_label.pixel_size = 0.0024
	toast_label.no_depth_test = true
	toast_root.add_child(toast_label)


func get_console_viewport() -> SubViewport:
	return console_viewport


func can_toggle_console() -> bool:
	return _console_toggle_cooldown <= 0.0


func shutdown_xr() -> void:
	# Do NOT flip get_viewport().use_xr = false while XRCamera3D is active —
	# Godot tears down the OpenXR swapchain cleanly on quit without 2DArray/view-count mismatch errors.
	xr_active = false


func request_console_redraw() -> void:
	if console_visible:
		_console_redraw_dirty = true


func set_console_visible(vis: bool) -> void:
	console_visible = vis
	console_root.visible = vis
	if not vis:
		_dragging_console = false
		_drag_hand = -1
		_desktop_mmb_down = false
		_desktop_lmb_header = false
		_console_redraw_dirty = false
		_console_disable_timer = 0.25
	else:
		_console_disable_timer = -1.0
		_console_redraw_dirty = true
	if left_body:
		left_body.visible = vis
	if right_body:
		right_body.visible = vis
	if not vis:
		left_laser.visible = false
		right_laser.visible = false
		left_dot.visible = false
		right_dot.visible = false


func show_toast(text: String, duration: float = 1.8) -> void:
	toast_label.text = text
	toast_timer = duration
	toast_root.visible = true
	_place_toast()


func _place_toast() -> void:
	var cam := _get_active_camera()
	if not cam:
		return
	var forward := -cam.global_transform.basis.z
	forward.y = clampf(forward.y, -0.15, 0.25)
	forward = forward.normalized()
	toast_root.global_position = cam.global_position + forward * 3.0 + Vector3(0, -0.78, 0)
	toast_root.look_at(cam.global_position, Vector3.UP)
	toast_root.rotate_object_local(Vector3.UP, PI)


func _get_active_camera() -> Camera3D:
	return xr_camera if xr_active else desktop_camera


func _align_xr_origin_to_seat(seat_pos: Vector3) -> void:
	# Exact rigid-body recenter: puts HMD eyes directly at seat_pos facing -Z toward the screen
	var head_pos := xr_camera.position
	var head_fwd := -xr_camera.transform.basis.z
	var head_yaw := atan2(-head_fwd.x, -head_fwd.z)
	xr_origin.rotation = Vector3(0.0, -head_yaw, 0.0)
	xr_origin.position = seat_pos - (xr_origin.basis * head_pos)


func set_seat_position(pos: Vector3, recenter_console: bool = true) -> void:
	desktop_seat_pos = pos
	if xr_active:
		_align_xr_origin_to_seat(pos)
		_schedule_auto_recenter()
	else:
		desktop_camera.position = pos
		desktop_yaw = 0.0
		desktop_pitch = 0.04
		desktop_camera.rotation = Vector3(desktop_pitch, desktop_yaw, 0.0)

	if recenter_console:
		place_console_in_front()


func move_seat_preserving_view(new_seat_pos: Vector3) -> void:
	# Move the user smoothly to the new auditorium seat WITHOUT resetting head yaw or recentering!
	var delta_pos := new_seat_pos - desktop_seat_pos
	desktop_seat_pos = new_seat_pos
	if xr_active:
		xr_origin.position += delta_pos
	else:
		desktop_camera.position = new_seat_pos
	if console_root:
		console_root.global_position += delta_pos
		_drag_target_pos += delta_pos


func place_console_in_front() -> void:
	# Always spawn straight ahead of the seat facing dead-center toward the viewer
	var anchor := desktop_seat_pos
	var pos := anchor + Vector3(0.0, -0.08, -1.28)
	_drag_target_pos = pos
	_dragging_console = false
	_drag_hand = -1
	console_root.global_position = pos
	console_root.look_at(anchor, Vector3.UP)
	console_root.rotate_object_local(Vector3.UP, PI)


func _set_laser_tint(laser: MeshInstance3D, grabbing: bool) -> void:
	var mat := laser.material_override as StandardMaterial3D
	if mat:
		mat.albedo_color = Color(0.95, 0.65, 0.24, 0.88) if grabbing else Color(0.32, 0.72, 1.0, 0.72)


func _update_dragged_console(delta: float, target_pos: Vector3) -> void:
	var cam := _get_active_camera()
	if not cam:
		return
	_drag_target_pos = target_pos
	var alpha := clampf(delta * 16.0, 0.0, 1.0)
	console_root.global_position = console_root.global_position.lerp(_drag_target_pos, alpha)
	# Keep console upright facing the viewer's eyes
	var look_pos := cam.global_position
	var dir_to_cam := (look_pos - console_root.global_position)
	if dir_to_cam.length_squared() > 0.01:
		console_root.look_at(look_pos, Vector3.UP)
		console_root.rotate_object_local(Vector3.UP, PI)


func _pulse_haptic(ctrl: XRController3D, intensity: float = 0.35, duration: float = 0.04) -> void:
	if ctrl and ctrl.get_has_tracking_data():
		ctrl.trigger_haptic_pulse("haptic", 120.0, intensity, duration, 0.0)


func _process(delta: float) -> void:
	_console_toggle_cooldown = maxf(0.0, _console_toggle_cooldown - delta)
	_console_redraw_cooldown = maxf(0.0, _console_redraw_cooldown - delta)
	_seek_cooldown = maxf(0.0, _seek_cooldown - delta)
	_vol_cooldown = maxf(0.0, _vol_cooldown - delta)
	_scroll_cooldown = maxf(0.0, _scroll_cooldown - delta)

	if console_viewport:
		if console_visible and _console_redraw_dirty and _console_redraw_cooldown <= 0.0:
			console_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			_console_redraw_dirty = false
			_console_redraw_cooldown = 0.033
		elif not console_visible and _console_disable_timer >= 0.0:
			_console_disable_timer -= delta
			if _console_disable_timer <= 0.0:
				console_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
				_console_disable_timer = -1.0

	if toast_timer > 0.0:
		toast_timer -= delta
		if toast_timer <= 0.0:
			toast_root.visible = false
		else:
			_place_toast()

	if xr_active:
		if _pending_auto_recenter:
			_recenter_wait_elapsed += delta
			var has_pose := (
				xr_camera.position.length_squared() > 0.0001
				or not xr_camera.transform.basis.is_equal_approx(Basis.IDENTITY)
			)
			if has_pose:
				_recenter_settled_frames += 1
			if _recenter_settled_frames >= 4 or _recenter_wait_elapsed >= 1.5:
				_align_xr_origin_to_seat(desktop_seat_pos)
				place_console_in_front()
				_pending_auto_recenter = false
		_process_vr_inputs(delta)


func _process_vr_inputs(_delta: float) -> void:
	if not _xr_focused:
		left_laser.visible = false
		right_laser.visible = false
		left_dot.visible = false
		right_dot.visible = false
		return
	var ctrls := [left_ctrl, right_ctrl]
	var lasers := [left_laser, right_laser]
	var dots := [left_dot, right_dot]

	var grip_held := (
		left_ctrl.is_button_pressed("grip_click") or left_ctrl.get_float("grip") > 0.70
		or right_ctrl.is_button_pressed("grip_click") or right_ctrl.get_float("grip") > 0.70
	)

	# Edge-triggered buttons:
	# - Trackpad click (secondary_click) or A/X button -> Play / Pause
	# - B/Y or Menu button -> Toggle Console (or Grip + B/Y/Menu -> Recenter)
	for i in range(2):
		var c: XRController3D = ctrls[i]
		var tpad_click := c.is_button_pressed("secondary_click")
		if tpad_click and not _trackpad_was_down[i]:
			_pulse_haptic(c)
			toggle_pause_requested.emit()
		_trackpad_was_down[i] = tpad_click

		var prim := c.is_button_pressed("ax_button")
		if prim and not _primary_was_down[i]:
			_pulse_haptic(c)
			toggle_pause_requested.emit()
		_primary_was_down[i] = prim

		var sec := c.is_button_pressed("by_button") or c.is_button_pressed("menu_button")
		if sec and not _secondary_was_down[i]:
			_pulse_haptic(c)
			if grip_held:
				recenter_requested.emit()
			elif can_toggle_console():
				_console_toggle_cooldown = 0.18
				toggle_console_requested.emit()
		_secondary_was_down[i] = sec

	# Joystick ONLY ("primary" Vector2 — never mixed with trackpad!)
	var r_joy := _read_joystick(right_ctrl, 1)
	var l_joy := _read_joystick(left_ctrl, 0)

	if not console_visible:
		# Use ONLY joystick Left/Right (either hand) to seek back/forward ±10s!
		var seek_x := r_joy.x if absf(r_joy.x) > 0.55 else (l_joy.x if absf(l_joy.x) > 0.55 else 0.0)
		if absf(seek_x) > 0.55 and _seek_cooldown <= 0.0:
			seek_relative_requested.emit(10.0 if seek_x > 0.0 else -10.0)
			_pulse_haptic(right_ctrl if absf(r_joy.x) > 0.55 else left_ctrl, 0.25, 0.03)
			_seek_cooldown = 0.35
		left_laser.visible = false
		right_laser.visible = false
		left_dot.visible = false
		right_dot.visible = false
		return

	# Smooth analog joystick scrolling of the active console list (Library / Audio) whenever menu is open!
	if not _dragging_console:
		var act_joy := r_joy if _active_hand == 1 else l_joy
		var oth_joy := l_joy if _active_hand == 1 else r_joy
		var joy_scroll := act_joy.y if absf(act_joy.y) > 0.18 else (oth_joy.y if absf(oth_joy.y) > 0.18 else 0.0)
		if absf(joy_scroll) > 0.18:
			console_scroll_requested.emit(-joy_scroll * _delta * 960.0)

	# Single-active-hand pointer: inactive hand's laser stays OFF until you press its trigger or grip!
	for i in range(2):
		var c: XRController3D = ctrls[i]
		var trig := (
			c.is_button_pressed("trigger_click")
			or c.is_button_pressed("select_button")
			or c.get_float("trigger") > 0.65
		)
		var grip := c.is_button_pressed("grip_click") or c.get_float("grip") > 0.65
		if i != _active_hand and not _dragging_console:
			if (trig and not _trigger_was_down[i]) or (grip and not _grip_was_down[i]):
				_active_hand = i
				_pulse_haptic(c, 0.28, 0.03)

	for i in range(2):
		var c: XRController3D = ctrls[i]
		var laser: MeshInstance3D = lasers[i]
		var dot: MeshInstance3D = dots[i]
		var trig := (
			c.is_button_pressed("trigger_click")
			or c.is_button_pressed("select_button")
			or c.get_float("trigger") > 0.65
		)
		var grip := c.is_button_pressed("grip_click") or c.get_float("grip") > 0.65

		if i != _active_hand:
			laser.visible = false
			dot.visible = false
			_trigger_was_down[i] = trig
			_grip_was_down[i] = grip
			continue

		var origin := c.global_position
		var dir := -c.global_transform.basis.z.normalized()

		# Active drag handling for the active hand
		if _dragging_console and _drag_hand == i:
			var still_held := grip or trig
			if not still_held:
				_dragging_console = false
				_drag_hand = -1
				_set_laser_tint(laser, false)
				_pulse_haptic(c, 0.20, 0.025)
			else:
				var stick_y := r_joy.y if i == 1 else l_joy.y
				if absf(stick_y) > 0.25:
					_drag_dist = clampf(_drag_dist + stick_y * _delta * 1.4, 0.85, 3.2)
				var new_pos := origin + dir * _drag_dist + _drag_offset
				_update_dragged_console(_delta, new_pos)
				laser.visible = true
				(laser.mesh as CylinderMesh).height = _drag_dist
				laser.position = Vector3(0, 0, -_drag_dist * 0.5)
				_set_laser_tint(laser, true)
				dot.visible = false
				_trigger_was_down[i] = trig
				_grip_was_down[i] = grip
				continue

		var hit_info := _intersect_console_plane(origin, dir)
		if hit_info["hit"]:
			var hp: Vector3 = hit_info["pos"]
			var vp_pos: Vector2 = hit_info["vp_pos"]
			var dist: float = origin.distance_to(hp)
			laser.visible = true
			(laser.mesh as CylinderMesh).height = dist
			laser.position = Vector3(0, 0, -dist * 0.5)
			_set_laser_tint(laser, false)
			dot.visible = true
			dot.global_position = hp - dir * 0.010

			var start_grip_drag: bool = grip and not _grip_was_down[i] and not _dragging_console
			var start_hdr_drag: bool = trig and not _trigger_was_down[i] and vp_pos.y < HEADER_DRAG_PX and vp_pos.x < 780.0 and not _dragging_console
			if start_grip_drag or start_hdr_drag:
				_dragging_console = true
				_drag_hand = i
				_drag_dist = clampf(dist, 0.85, 3.2)
				_drag_offset = console_root.global_position - hp
				_pulse_haptic(c, 0.35, 0.04)
				_set_laser_tint(laser, true)
				_trigger_was_down[i] = trig
				_grip_was_down[i] = grip
				continue

			if trig and not _trigger_was_down[i]:
				_pulse_haptic(c, 0.35, 0.04)
			_send_mouse_motion(vp_pos)
			if trig != _trigger_was_down[i]:
				_send_mouse_button(vp_pos, MOUSE_BUTTON_LEFT, trig)
		else:
			laser.visible = c.get_has_tracking_data()
			(laser.mesh as CylinderMesh).height = 2.8
			laser.position = Vector3(0, 0, -1.4)
			_set_laser_tint(laser, false)
			dot.visible = false
			if not trig and _trigger_was_down[i]:
				_send_mouse_button(_last_vp_pos, MOUSE_BUTTON_LEFT, false)

		_trigger_was_down[i] = trig
		_grip_was_down[i] = grip


func _on_ctrl_vec2(action_name: String, val: Vector2, hand_idx: int) -> void:
	if action_name == "primary" and hand_idx >= 0 and hand_idx < 2:
		_joy_cache[hand_idx] = val
		if not _logged_stick_once and val.length_squared() > 0.04:
			_logged_stick_once = true
			print("[VRRig] Live joystick vector2 received: hand=", hand_idx, " action=", action_name, " val=", val)


func _read_joystick(ctrl: XRController3D, hand_idx: int) -> Vector2:
	if not ctrl:
		return Vector2.ZERO
	var best := ctrl.get_vector2("primary")
	if hand_idx >= 0 and hand_idx < 2:
		var cached: Vector2 = _joy_cache[hand_idx]
		if cached.length_squared() > best.length_squared():
			best = cached
	return best


func _intersect_console_plane(origin: Vector3, dir: Vector3) -> Dictionary:
	# Exact ray-cylinder intersection matching the concave curved 3D console mesh!
	# Cylinder axis is vertical at local (0, y, CONSOLE_RADIUS) with radius = CONSOLE_RADIUS.
	if not console_visible or not console_root:
		return { "hit": false }
	var inv := console_root.global_transform.affine_inverse()
	var lo := inv * origin
	var ld := (inv.basis * dir).normalized()

	var ox := lo.x
	var oz := lo.z - CONSOLE_RADIUS
	var dx := ld.x
	var dz := ld.z
	var a := dx * dx + dz * dz
	if a < 0.00001:
		return { "hit": false }
	var b := 2.0 * (ox * dx + oz * dz)
	var c := ox * ox + oz * oz - CONSOLE_RADIUS * CONSOLE_RADIUS
	var disc := b * b - 4.0 * a * c
	if disc < 0.0:
		return { "hit": false }
	var sqrt_d := sqrt(disc)
	var max_ang := (CONSOLE_WIDTH_M * 0.5) / CONSOLE_RADIUS
	var hh := CONSOLE_HEIGHT_M * 0.5

	# Check both roots (viewer is on inside of cylinder, so the FAR root hits the concave front face!)
	var t_candidates: Array[float] = [(-b - sqrt_d) / (2.0 * a), (-b + sqrt_d) / (2.0 * a)]
	var best_t := 999999.0
	var best_lp := Vector3.ZERO
	var best_u := 0.0
	var best_v := 0.0
	var found := false
	for t: float in t_candidates:
		if t <= 0.05 or t > 12.0:
			continue
		var lp: Vector3 = lo + ld * t
		if absf(lp.y) > hh:
			continue
		# Surface normal faces inward toward viewer (+Z at center) -> angle measured from -Z of cylinder axis
		var ang := atan2(lp.x, CONSOLE_RADIUS - lp.z)
		if absf(ang) > max_ang:
			continue
		if t < best_t:
			best_t = t
			best_lp = lp
			best_u = (ang + max_ang) / (2.0 * max_ang)
			best_v = (hh - lp.y) / CONSOLE_HEIGHT_M
			found = true
	if not found:
		return { "hit": false }
	var vp_pos := Vector2(best_u * CONSOLE_PIXELS.x, best_v * CONSOLE_PIXELS.y)
	var world_pos := console_root.global_transform * best_lp
	return { "hit": true, "pos": world_pos, "vp_pos": vp_pos }


func _send_mouse_motion(vp_pos: Vector2) -> void:
	if not console_visible or console_viewport == null or vp_pos == _last_vp_pos:
		return
	var ev := InputEventMouseMotion.new()
	ev.position = vp_pos
	ev.global_position = vp_pos
	if _last_vp_pos.x >= 0.0:
		ev.relative = vp_pos - _last_vp_pos
	_last_vp_pos = vp_pos
	console_viewport.push_input(ev)
	if console_visible:
		request_console_redraw()


func _send_mouse_button(vp_pos: Vector2, button_index: MouseButton, pressed: bool) -> void:
	if not console_visible or console_viewport == null or vp_pos.x < 0.0:
		return
	var ev := InputEventMouseButton.new()
	ev.position = vp_pos
	ev.global_position = vp_pos
	ev.button_index = button_index
	ev.pressed = pressed
	if button_index == MOUSE_BUTTON_WHEEL_UP or button_index == MOUSE_BUTTON_WHEEL_DOWN:
		ev.factor = 1.0
	if button_index == MOUSE_BUTTON_LEFT:
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	console_viewport.push_input(ev)
	if console_visible:
		request_console_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if xr_active:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			desktop_rmb_down = mb.pressed
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_desktop_mmb_down = mb.pressed
			if mb.pressed and console_visible:
				var o := desktop_camera.project_ray_origin(mb.position)
				var d := desktop_camera.project_ray_normal(mb.position)
				var hit := _intersect_console_plane(o, d)
				if hit["hit"]:
					_dragging_console = true
					_drag_hand = -1
					_drag_dist = clampf(o.distance_to(hit["pos"]), 0.85, 3.2)
					_drag_offset = console_root.global_position - hit["pos"]
			elif not mb.pressed and _drag_hand == -1:
				_dragging_console = false
			return
		if _dragging_console and _drag_hand == -1 and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var step := 0.12 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -0.12
			_drag_dist = clampf(_drag_dist + step, 0.85, 3.2)
			var o := desktop_camera.project_ray_origin(mb.position)
			var d := desktop_camera.project_ray_normal(mb.position)
			_update_dragged_console(1.0, o + d * _drag_dist + _drag_offset)
			get_viewport().set_input_as_handled()
			return
		# Forward desktop mouse clicks/scroll directly onto the floating 3D console!
		if console_visible:
			var origin := desktop_camera.project_ray_origin(mb.position)
			var dir := desktop_camera.project_ray_normal(mb.position)
			var hit := _intersect_console_plane(origin, dir)
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and _desktop_lmb_header:
				_desktop_lmb_header = false
				_dragging_console = false
				_drag_hand = -1
				return
			if hit["hit"]:
				var vp_pos: Vector2 = hit["vp_pos"]
				# Allow dragging console from top header bar (clear of right-side tab buttons)
				if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and vp_pos.y < HEADER_DRAG_PX and vp_pos.x < 780.0:
					_desktop_lmb_header = true
					_dragging_console = true
					_drag_hand = -1
					_drag_dist = clampf(origin.distance_to(hit["pos"]), 0.85, 3.2)
					_drag_offset = console_root.global_position - hit["pos"]
					get_viewport().set_input_as_handled()
					return
				_send_mouse_motion(vp_pos)
				_send_mouse_button(vp_pos, mb.button_index, mb.pressed)
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if desktop_rmb_down:
			desktop_yaw -= mm.relative.x * 0.0032
			desktop_pitch = clampf(desktop_pitch - mm.relative.y * 0.0032, -1.0, 1.0)
			desktop_camera.rotation = Vector3(desktop_pitch, desktop_yaw, 0.0)
			return
		if _dragging_console and _drag_hand == -1 and (_desktop_mmb_down or _desktop_lmb_header):
			var origin := desktop_camera.project_ray_origin(mm.position)
			var dir := desktop_camera.project_ray_normal(mm.position)
			_update_dragged_console(1.0, origin + dir * _drag_dist + _drag_offset)
			return
		if console_visible:
			var origin := desktop_camera.project_ray_origin(mm.position)
			var dir := desktop_camera.project_ray_normal(mm.position)
			var hit := _intersect_console_plane(origin, dir)
			if hit["hit"]:
				_send_mouse_motion(hit["vp_pos"])
	elif event is InputEventKey:
		var ke := event as InputEventKey
		# If a LineEdit inside the 3D console is focused on desktop, forward physical typing directly to it!
		if console_visible and console_viewport:
			var fo := console_viewport.gui_get_focus_owner()
			if fo is LineEdit:
				if ke.pressed and ke.keycode == KEY_ESCAPE:
					fo.release_focus()
					request_console_redraw()
					get_viewport().set_input_as_handled()
					return
				console_viewport.push_input(ke)
				request_console_redraw()
				get_viewport().set_input_as_handled()
				return
		if not ke.pressed or ke.echo:
			return
		match ke.keycode:
			KEY_TAB, KEY_ESCAPE, KEY_M:
				if can_toggle_console():
					_console_toggle_cooldown = 0.18
					toggle_console_requested.emit()
			KEY_SPACE:
				toggle_pause_requested.emit()
			KEY_LEFT:
				seek_relative_requested.emit(-10.0)
			KEY_RIGHT:
				seek_relative_requested.emit(10.0)
			KEY_UP:
				volume_step_requested.emit(5.0)
			KEY_DOWN:
				volume_step_requested.emit(-5.0)
			KEY_R:
				recenter_requested.emit()
