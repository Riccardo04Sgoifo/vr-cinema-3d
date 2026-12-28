class_name CinemaHall
extends Node3D

# Procedural Multi-Auditorium Real-World Cinema Hall (Ring-Free Analytic Radiosity)
# - ZERO OmniLight3Ds: all walls, drapes, ceiling, carpet, walnut & tailored fabric chairs
#   use cinema_surface.gdshader with live 16x9 screen bounce projection + IGN dithering
# - 4 selectable real-world-inspired auditorium presets:
#     0: Grand Cinema      (24m wide, 23° stadium rake, 153 seats)
#     1: Giant Screen      (23.2m wide, steep 28° rake, towering curved screen, 150 seats)
#     2: Classic Multiplex (20.4m wide, 19° rake, rear balcony, 147 seats)
#     3: Private VIP       (14.8m wide, 13° gentle rake, wide recliners, 35 seats)
# - Tailored beveled rough-fabric cinema armchairs with baked crease AO (1 MultiMesh draw call)
# - Floating 3D stereoscopic subtitle layers (text Label3D + curved Blu-ray PGS bitmap)

const AMB_W := 16
const AMB_H := 9

const THEATER_PRESETS := [
	{
		"name": "Grand Cinema",
		"short": "Grand",
		"half_w": 12.0,
		"front_z": -11.6,
		"back_z": 13.0,
		"height": 11.4,
		"screen_z": -10.4,
		"screen_y": 4.8,
		"default_screen_w": 16.5,
		"max_screen_h": 7.6,
		"default_curve": 0.18,
		"rake_deg": 23.0,
		"rows": 9,
		"first_row_z": -4.6,
		"row_tread": 1.44,
		"row_riser": 0.61,
		"center_seats": 11,
		"wing_seats": 3,
		"seat_pitch": 0.90,
		"aisle_gap": 1.15,
		"has_balcony": false,
		"seat_col": Color(0.22, 0.032, 0.044),
		"wall_col": Color(0.072, 0.078, 0.094),
		"drape_col": Color(0.15, 0.022, 0.032),
	},
	{
		"name": "Giant Screen",
		"short": "Giant",
		"half_w": 11.6,
		"front_z": -10.8,
		"back_z": 11.8,
		"height": 14.4,
		"screen_z": -9.8,
		"screen_y": 6.2,
		"default_screen_w": 19.0,
		"max_screen_h": 10.4,
		"default_curve": 0.30,
		"rake_deg": 28.0,
		"rows": 10,
		"first_row_z": -4.4,
		"row_tread": 1.24,
		"row_riser": 0.66,
		"center_seats": 15,
		"wing_seats": 0,
		"seat_pitch": 0.92,
		"aisle_gap": 0.0,
		"has_balcony": false,
		"seat_col": Color(0.055, 0.072, 0.112),
		"wall_col": Color(0.062, 0.068, 0.082),
		"drape_col": Color(0.05, 0.055, 0.072),
	},
	{
		"name": "Classic Multiplex",
		"short": "Multiplex",
		"half_w": 10.2,
		"front_z": -11.0,
		"back_z": 12.4,
		"height": 10.2,
		"screen_z": -9.8,
		"screen_y": 4.45,
		"default_screen_w": 14.5,
		"max_screen_h": 6.8,
		"default_curve": 0.14,
		"rake_deg": 19.0,
		"rows": 8,
		"first_row_z": -4.6,
		"row_tread": 1.36,
		"row_riser": 0.47,
		"center_seats": 11,
		"wing_seats": 3,
		"seat_pitch": 0.86,
		"aisle_gap": 1.05,
		"has_balcony": true,
		"seat_col": Color(0.25, 0.036, 0.048),
		"wall_col": Color(0.086, 0.092, 0.110),
		"drape_col": Color(0.18, 0.026, 0.038),
	},
	{
		"name": "Private VIP",
		"short": "VIP",
		"half_w": 7.4,
		"front_z": -8.8,
		"back_z": 8.6,
		"height": 7.6,
		"screen_z": -7.8,
		"screen_y": 3.55,
		"default_screen_w": 9.5,
		"max_screen_h": 5.8,
		"default_curve": 0.12,
		"rake_deg": 13.0,
		"rows": 5,
		"first_row_z": -3.0,
		"row_tread": 1.65,
		"row_riser": 0.38,
		"center_seats": 7,
		"wing_seats": 0,
		"seat_pitch": 1.04,
		"aisle_gap": 0.0,
		"has_balcony": false,
		"seat_col": Color(0.20, 0.038, 0.042),
		"wall_col": Color(0.092, 0.088, 0.096),
		"drape_col": Color(0.17, 0.024, 0.036),
	},
]

# Active auditorium dimensions (updated by set_theater_preset)
var active_preset_idx := 0
var active_seat_count := 0
var room_half_w := 12.0
var room_front_z := -11.6
var room_back_z := 13.0
var room_height := 11.4
var screen_center_z := -10.4
var screen_center_y := 4.8
var max_screen_h := 7.6
var stage_apron_top := 0.65
var seat_presets: Array[Dictionary] = [
	{ "name": "Front Row", "pos": Vector3(0.0, 1.80, -3.48) },
	{ "name": "Sweet Spot", "pos": Vector3(0.0, 4.04, 1.80) },
	{ "name": "Rear Row", "pos": Vector3(0.0, 5.72, 5.76) },
	{ "name": "Top Row", "pos": Vector3(0.0, 6.84, 8.40) },
]

var auditorium_root: Node3D = null

var screen_mesh_inst: MeshInstance3D
var screen_mat: ShaderMaterial
var curtain_left: MeshInstance3D
var curtain_right: MeshInstance3D
var curtain_top: MeshInstance3D
var curtain_bottom: MeshInstance3D
var bezel_top: MeshInstance3D
var bezel_bottom: MeshInstance3D
var bezel_left: MeshInstance3D
var bezel_right: MeshInstance3D

# 3D Stereoscopic Subtitle layers (placed at screen Z + sub_depth_m)
var sub_bitmap_mesh: MeshInstance3D
var sub_bitmap_mat: StandardMaterial3D
var sub_text_label: Label3D
var sub_depth_m := 0.75
var sub_scale_mult := 1.0
var sub_y_offset_m := 0.0
var _sub_bitmap_visible := false

# Live 16x9 screen bounce lightmap shared across ALL cinema_surface ShaderMaterials
var bounce_img: Image
var bounce_tex: ImageTexture
var fabric_tex: ImageTexture
var carpet_tex: ImageTexture
var acoustic_tex: ImageTexture
var _bounce_smooth: PackedFloat32Array = PackedFloat32Array()
var _bounce_tmp: PackedFloat32Array = PackedFloat32Array()
var _bounce_accum := 0.0
var _screen_avg_col := Color(0.006, 0.008, 0.014)
var _surface_mats: Array[ShaderMaterial] = []

var sconce_mat: StandardMaterial3D
var downlight_mat: StandardMaterial3D
var aisle_mat: StandardMaterial3D
var projector_lens_mat: StandardMaterial3D
var projector_beam_mesh: MeshInstance3D = null
var projector_beam_mat: ShaderMaterial = null
var _beam_alpha_smooth := 0.0
var exit_sign_nodes: Array[Node3D] = []
var world_env: WorldEnvironment

# Dynamic state
var target_screen_width := 16.5
var target_screen_aspect := 16.0 / 9.0
var target_curve := 0.18
var current_screen_width := 16.5
var current_screen_aspect := 16.0 / 9.0
var current_curve := 0.18
var screen_dirty := true

var current_house_level := 0.72
var target_house_level := 0.72
var current_ambient_intensity := 0.85

var velvet_mat: ShaderMaterial
var dark_velvet_mat: ShaderMaterial
var carpet_mat: ShaderMaterial
var runner_mat: ShaderMaterial
var walnut_mat: ShaderMaterial
var acoustic_mat: ShaderMaterial
var ceiling_mat: ShaderMaterial
var brass_mat: ShaderMaterial
var seat_mat: ShaderMaterial

var _batches: Dictionary = {}
var _batch_mats: Dictionary = {}


func _ready() -> void:
	_init_bounce_texture()
	_init_fabric_texture()
	_init_carpet_and_acoustic_textures()
	_setup_materials()
	_setup_environment()
	_build_screen_and_curtains()
	_build_3d_subtitles()
	set_theater_preset(0)
	_apply_house_lights(current_house_level)


func _init_bounce_texture() -> void:
	_bounce_smooth.resize(AMB_W * AMB_H * 3)
	_bounce_tmp.resize(AMB_W * AMB_H * 3)
	# 16-bit half-float (RGBAH) eliminates 8-bit shadow stepping on dark fades (only 1.1 KB!)
	bounce_img = Image.create(AMB_W, AMB_H, false, Image.FORMAT_RGBAH)
	for y in range(AMB_H):
		for x in range(AMB_W):
			var i := y * AMB_W + x
			_bounce_smooth[i * 3 + 0] = 0.006
			_bounce_smooth[i * 3 + 1] = 0.008
			_bounce_smooth[i * 3 + 2] = 0.014
			bounce_img.set_pixel(x, y, Color(0.006, 0.008, 0.014, 1.0))
	bounce_tex = ImageTexture.create_from_image(bounce_img)


func _init_fabric_texture() -> void:
	# Bake a seamless tileable 128x128 rough wool/velour normal + albedo micro-grain texture ONCE at startup!
	# Replaces 96 3D hash ops/pixel with 1 mipmapped 2D texture fetch -> ~50x faster in stereo VR & zero shimmer.
	const SZ := 128
	var hmap := PackedFloat32Array()
	hmap.resize(SZ * SZ)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42071

	# Base fine wool pile + soft multi-octave seamless tileable noise
	var coarse := PackedFloat32Array()
	coarse.resize(32 * 32)
	for i in range(32 * 32):
		coarse[i] = rng.randf()

	var med := PackedFloat32Array()
	med.resize(64 * 64)
	for i in range(64 * 64):
		med[i] = rng.randf()

	var bilerp := func(arr: PackedFloat32Array, dim: int, fx: float, fy: float) -> float:
		var ix := int(floorf(fx)) % dim
		var iy := int(floorf(fy)) % dim
		var ix1 := (ix + 1) % dim
		var iy1 := (iy + 1) % dim
		var tx: float = fx - floorf(fx)
		var ty: float = fy - floorf(fy)
		var v00 := arr[iy * dim + ix]
		var v10 := arr[iy * dim + ix1]
		var v01 := arr[iy1 * dim + ix]
		var v11 := arr[iy1 * dim + ix1]
		return lerpf(lerpf(v00, v10, tx), lerpf(v01, v11, tx), ty)

	for y in range(SZ):
		for x in range(SZ):
			var c_val: float = bilerp.call(coarse, 32, float(x) * 0.25, float(y) * 0.25)
			var m_val: float = bilerp.call(med, 64, float(x) * 0.5, float(y) * 0.5)
			var fine: float = rng.randf()
			# Subtle orthogonal woven cloth thread crossing
			var warp := sin(float(x) * TAU * 32.0 / float(SZ)) * 0.5 + 0.5
			var weft := sin(float(y) * TAU * 32.0 / float(SZ)) * 0.5 + 0.5
			var weave := (warp * weft) * 0.16
			hmap[y * SZ + x] = clampf(c_val * 0.30 + m_val * 0.34 + fine * 0.28 + weave, 0.0, 1.0)

	var rgba := PackedByteArray()
	rgba.resize(SZ * SZ * 4)
	for y in range(SZ):
		var ym := (y + SZ - 1) % SZ
		var yp := (y + 1) % SZ
		for x in range(SZ):
			var xm := (x + SZ - 1) % SZ
			var xp := (x + 1) % SZ
			var dx := (hmap[y * SZ + xp] - hmap[y * SZ + xm]) * 2.2
			var dy := (hmap[yp * SZ + x] - hmap[ym * SZ + x]) * 2.2
			var idx := (y * SZ + x) * 4
			rgba[idx + 0] = int(clampf((dx * 0.5 + 0.5) * 255.0, 0.0, 255.0))
			rgba[idx + 1] = int(clampf((dy * 0.5 + 0.5) * 255.0, 0.0, 255.0))
			rgba[idx + 2] = int(clampf(hmap[y * SZ + x] * 255.0, 0.0, 255.0))
			rgba[idx + 3] = 255

	var img := Image.create_from_data(SZ, SZ, false, Image.FORMAT_RGBA8, rgba)
	img.generate_mipmaps()
	fabric_tex = ImageTexture.create_from_image(img)


func _init_carpet_and_acoustic_textures() -> void:
	# Bake 2 tiny seamless mipmapped 128x128 textures ONCE at startup:
	#   1) carpet_tex: rich woven theater carpet with subtle art-deco diamond pattern & plush pile bump
	#   2) acoustic_tex: tactile rough acoustic wall/ceiling texture (matte fabric/plaster grain + ribs)
	const SZ := 128
	var rng := RandomNumberGenerator.new()
	rng.seed = 91823

	var make_tex := func(hmap: PackedFloat32Array, bump_scale: float) -> ImageTexture:
		var rgba := PackedByteArray()
		rgba.resize(SZ * SZ * 4)
		for y in range(SZ):
			var ym := (y + SZ - 1) % SZ
			var yp := (y + 1) % SZ
			for x in range(SZ):
				var xm := (x + SZ - 1) % SZ
				var xp := (x + 1) % SZ
				var dx := (hmap[y * SZ + xp] - hmap[y * SZ + xm]) * bump_scale
				var dy := (hmap[yp * SZ + x] - hmap[ym * SZ + x]) * bump_scale
				var idx := (y * SZ + x) * 4
				rgba[idx + 0] = int(clampf((dx * 0.5 + 0.5) * 255.0, 0.0, 255.0))
				rgba[idx + 1] = int(clampf((dy * 0.5 + 0.5) * 255.0, 0.0, 255.0))
				rgba[idx + 2] = int(clampf(hmap[y * SZ + x] * 255.0, 0.0, 255.0))
				rgba[idx + 3] = 255
		var im := Image.create_from_data(SZ, SZ, false, Image.FORMAT_RGBA8, rgba)
		im.generate_mipmaps()
		return ImageTexture.create_from_image(im)

	# 1. Cinema carpet heightmap (diamond geometric motif + dense plush tuft noise)
	var c_hmap := PackedFloat32Array()
	c_hmap.resize(SZ * SZ)
	for y in range(SZ):
		var fy := float(y) / float(SZ)
		for x in range(SZ):
			var fx := float(x) / float(SZ)
			# Subtle repeating cinema carpet diamond / chevron motif (2x2 tiles per texture)
			var u := fmod(fx * 2.0, 1.0) - 0.5
			var v := fmod(fy * 2.0, 1.0) - 0.5
			var d := absf(u) + absf(v)
			var motif := 0.18 if (absf(d - 0.36) < 0.045 or absf(d - 0.16) < 0.032) else 0.0
			var tuft := rng.randf() * 0.36
			var weave := (sin(fx * TAU * 32.0) * sin(fy * TAU * 32.0)) * 0.08
			c_hmap[y * SZ + x] = clampf(0.32 + motif + tuft + weave, 0.0, 1.0)
	carpet_tex = make_tex.call(c_hmap, 2.4)

	# 2. Rough acoustic wall & ceiling panel heightmap (fine mineral/fabric roughness + subtle acoustic ribs)
	var a_hmap := PackedFloat32Array()
	a_hmap.resize(SZ * SZ)
	var coarse := PackedFloat32Array()
	coarse.resize(32 * 32)
	for i in range(32 * 32):
		coarse[i] = rng.randf()
	for y in range(SZ):
		var fy := float(y) / float(SZ)
		var cy := (y / 4) % 32
		for x in range(SZ):
			var fx := float(x) / float(SZ)
			var cx := (x / 4) % 32
			var cval := coarse[cy * 32 + cx]
			var rib := (sin(fx * TAU * 16.0) * 0.5 + 0.5) * 0.16
			var grain := rng.randf() * 0.32
			a_hmap[y * SZ + x] = clampf(0.28 + cval * 0.24 + rib + grain, 0.0, 1.0)
	acoustic_tex = make_tex.call(a_hmap, 2.0)


func _make_surface_mat(albedo: Color, rough: float, rim: float, grain: int) -> ShaderMaterial:
	var sh: Shader = load("res://shaders/cinema_surface.gdshader")
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter("screen_bounce_tex", bounce_tex)
	sm.set_shader_parameter("fabric_tex", fabric_tex)
	sm.set_shader_parameter("carpet_tex", carpet_tex)
	sm.set_shader_parameter("acoustic_tex", acoustic_tex)
	sm.set_shader_parameter("screen_center", Vector3(0.0, screen_center_y, screen_center_z))
	sm.set_shader_parameter("screen_half_size", Vector2(8.25, 3.6))
	sm.set_shader_parameter("screen_curve_sag", 0.28)
	sm.set_shader_parameter("ambient_intensity", current_ambient_intensity)
	sm.set_shader_parameter("screen_avg_color", _screen_avg_col)
	sm.set_shader_parameter("house_level", current_house_level)
	sm.set_shader_parameter("room_half_w", room_half_w)
	sm.set_shader_parameter("room_height", room_height)
	sm.set_shader_parameter("overhead_light_pos", Vector3(0.0, room_height - 1.8, 2.5))
	sm.set_shader_parameter("sconce_z_pair", Vector2(2.0, 8.2))
	sm.set_shader_parameter("base_albedo", albedo)
	sm.set_shader_parameter("roughness_val", rough)
	sm.set_shader_parameter("rim_strength", rim)
	sm.set_shader_parameter("grain_mode", grain)
	_surface_mats.append(sm)
	return sm


func _setup_materials() -> void:
	var screen_shader: Shader = load("res://shaders/cinema_screen.gdshader")
	screen_mat = ShaderMaterial.new()
	screen_mat.shader = screen_shader

	velvet_mat = _make_surface_mat(Color(0.15, 0.022, 0.032), 0.92, 0.22, 5)
	dark_velvet_mat = _make_surface_mat(Color(0.022, 0.022, 0.028), 0.97, 0.04, 0)
	carpet_mat = _make_surface_mat(Color(0.072, 0.046, 0.058), 0.97, 0.03, 3)
	runner_mat = _make_surface_mat(Color(0.16, 0.028, 0.040), 0.96, 0.04, 3)
	walnut_mat = _make_surface_mat(Color(0.18, 0.105, 0.062), 0.58, 0.14, 1)
	acoustic_mat = _make_surface_mat(Color(0.072, 0.078, 0.094), 0.94, 0.08, 0)
	ceiling_mat = _make_surface_mat(Color(0.056, 0.060, 0.074), 0.96, 0.05, 0)
	brass_mat = _make_surface_mat(Color(0.76, 0.58, 0.32), 0.28, 0.55, 4)
	# Rough woven upholstery fabric: matte roughness=0.96, minimal Fresnel rim, grain_mode=2
	seat_mat = _make_surface_mat(Color(0.22, 0.032, 0.044), 0.96, 0.06, 2)

	# Shared emissive fixture materials
	sconce_mat = StandardMaterial3D.new()
	sconce_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sconce_mat.albedo_color = Color(1.0, 0.80, 0.50)

	downlight_mat = StandardMaterial3D.new()
	downlight_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	downlight_mat.albedo_color = Color(1.0, 0.86, 0.64)

	aisle_mat = StandardMaterial3D.new()
	aisle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	aisle_mat.albedo_color = Color(0.88, 0.56, 0.24)


func _setup_environment() -> void:
	world_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.0)
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	env.glow_enabled = false
	world_env.environment = env
	add_child(world_env)


func set_theater_preset(preset_idx: int) -> Dictionary:
	var idx := clampi(preset_idx, 0, THEATER_PRESETS.size() - 1)
	active_preset_idx = idx
	var p: Dictionary = THEATER_PRESETS[idx]

	room_half_w = float(p["half_w"])
	room_front_z = float(p["front_z"])
	room_back_z = float(p["back_z"])
	room_height = float(p["height"])
	screen_center_z = float(p["screen_z"])
	screen_center_y = float(p["screen_y"])
	max_screen_h = float(p["max_screen_h"])
	stage_apron_top = 0.55 if room_height < 8.5 else 0.65

	# Clear old auditorium geometry
	if auditorium_root != null:
		remove_child(auditorium_root)
		auditorium_root.queue_free()
		auditorium_root = null
	exit_sign_nodes.clear()
	projector_lens_mat = null
	projector_beam_mesh = null
	projector_beam_mat = null

	auditorium_root = Node3D.new()
	auditorium_root.name = "AuditoriumRoot"
	add_child(auditorium_root)

	# Compute bay positions for mid & rear sconces (zero front side lights!)
	var bay_count := 7
	var z_mid0 := lerpf(room_front_z + 1.0, room_back_z - 1.0, 3.0 / float(bay_count))
	var z_mid1 := lerpf(room_front_z + 1.0, room_back_z - 1.0, 4.0 / float(bay_count))
	var z_rear0 := lerpf(room_front_z + 1.0, room_back_z - 1.0, 5.0 / float(bay_count))
	var z_rear1 := lerpf(room_front_z + 1.0, room_back_z - 1.0, 6.0 / float(bay_count))
	var sconce_z1 := (z_mid0 + z_mid1) * 0.5
	var sconce_z2 := (z_rear0 + z_rear1) * 0.5
	var ov_z := lerpf(room_front_z, room_back_z, 0.58)
	var ov_y := room_height - 1.8

	# Update material palettes & shader geometry uniforms
	seat_mat.set_shader_parameter("base_albedo", p["seat_col"])
	acoustic_mat.set_shader_parameter("base_albedo", p["wall_col"])
	velvet_mat.set_shader_parameter("base_albedo", p["drape_col"])
	for sm in _surface_mats:
		sm.set_shader_parameter("room_half_w", room_half_w)
		sm.set_shader_parameter("room_height", room_height)
		sm.set_shader_parameter("screen_center", Vector3(0.0, screen_center_y, screen_center_z))
		sm.set_shader_parameter("overhead_light_pos", Vector3(0.0, ov_y, ov_z))
		sm.set_shader_parameter("sconce_z_pair", Vector2(sconce_z1, sconce_z2))

	_init_batches()
	_build_shell_and_walls(bay_count)
	_build_stage_and_tiers(p)
	_build_ceiling_and_booth()
	_build_sconces_geometry(bay_count)
	_build_exit_signs()
	_commit_batches()
	_build_seats_multimesh(p)
	_compute_seat_presets(p)

	if screen_mesh_inst:
		screen_mesh_inst.position = Vector3(0, screen_center_y, screen_center_z)
	target_screen_width = float(p["default_screen_w"])
	target_curve = float(p["default_curve"])
	_rebuild_screen_geometry(true)
	_apply_house_lights(current_house_level)

	return get_theater_preset_info(idx)


func get_theater_preset_info(idx: int) -> Dictionary:
	var p: Dictionary = THEATER_PRESETS[clampi(idx, 0, THEATER_PRESETS.size() - 1)]
	var w_m := float(p["half_w"]) * 2.0
	var d_m := float(p["back_z"]) - float(p["front_z"])
	var sc := active_seat_count if idx == active_preset_idx else _estimate_seat_count(p)
	return {
		"name": String(p["name"]),
		"short": String(p["short"]),
		"width": w_m,
		"depth": d_m,
		"rake_deg": float(p["rake_deg"]),
		"seat_count": sc,
		"default_screen_w": float(p["default_screen_w"]),
		"default_curve": float(p["default_curve"]),
	}


func get_active_seat_count() -> int:
	return active_seat_count


func _estimate_seat_count(p: Dictionary) -> int:
	var rows: int = int(p["rows"])
	var per_row: int = int(p["center_seats"]) + int(p["wing_seats"]) * 2
	var total: int = rows * per_row
	if bool(p["has_balcony"]):
		total += int(p["center_seats"])
	return total


func _init_batches() -> void:
	_batch_mats = {
		"carpet": carpet_mat,
		"runner": runner_mat,
		"walnut": walnut_mat,
		"acoustic": acoustic_mat,
		"dark_velvet": dark_velvet_mat,
		"ceiling": ceiling_mat,
		"brass": brass_mat,
		"sconce": sconce_mat,
		"downlight": downlight_mat,
		"aisle": aisle_mat,
	}
	_batches.clear()
	for k in _batch_mats.keys():
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_batches[k] = st


func _batch_box(key: String, pos: Vector3, size: Vector3) -> void:
	var st: SurfaceTool = _batches[key]
	var bm := BoxMesh.new()
	bm.size = size
	var arrays := bm.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var idxs: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for k in range(idxs.size()):
		var vi := idxs[k]
		var wp := verts[vi] + pos
		st.set_color(Color.WHITE)
		st.set_uv(_proj_uv(wp, norms[vi]))
		st.set_normal(norms[vi])
		st.add_vertex(wp)


func _batch_cyl(key: String, pos: Vector3, radius: float, height: float, segs: int = 12) -> void:
	var st: SurfaceTool = _batches[key]
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = segs
	var arrays := cm.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var idxs: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for k in range(idxs.size()):
		var vi := idxs[k]
		var wp := verts[vi] + pos
		st.set_color(Color.WHITE)
		st.set_uv(_proj_uv(wp, norms[vi]))
		st.set_normal(norms[vi])
		st.add_vertex(wp)


func _commit_batches() -> void:
	for k in _batches.keys():
		var st: SurfaceTool = _batches[k]
		var mesh := st.commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Batch_" + String(k)
		mi.mesh = mesh
		mi.material_override = _batch_mats[k]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		auditorium_root.add_child(mi)
	_batches.clear()


func _make_box(pos: Vector3, size: Vector3, mat: Material, parent: Node = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _build_shell_and_walls(bay_count: int) -> void:
	var room_w := room_half_w * 2.0
	var room_d := room_back_z - room_front_z
	var mid_z := (room_front_z + room_back_z) * 0.5

	_batch_box("carpet", Vector3(0, -0.1, mid_z), Vector3(room_w + 0.6, 0.2, room_d + 0.6))
	_batch_box("dark_velvet", Vector3(0, room_height * 0.5, room_front_z), Vector3(room_w + 0.4, room_height + 0.4, 0.35))
	_batch_box("acoustic", Vector3(0, room_height * 0.5, room_back_z), Vector3(room_w + 0.4, room_height + 0.4, 0.35))

	for side in [-1.0, 1.0]:
		var wx: float = side * room_half_w
		_batch_box("acoustic", Vector3(wx, room_height * 0.5, mid_z), Vector3(0.35, room_height + 0.4, room_d + 0.4))
		_batch_box("walnut", Vector3(side * (room_half_w - 0.24), 0.65, mid_z), Vector3(0.12, 1.3, room_d))

		for i in range(bay_count + 1):
			var z := lerpf(room_front_z + 1.0, room_back_z - 1.0, float(i) / float(bay_count))
			_batch_box("walnut", Vector3(side * (room_half_w - 0.32), room_height * 0.5, z), Vector3(0.26, room_height, 0.36))
			if i >= 3:
				_batch_box("brass", Vector3(side * (room_half_w - 0.48), minf(room_height * 0.36, 4.0), z), Vector3(0.04, 1.9, 0.12))

		for i in range(bay_count):
			var z0 := lerpf(room_front_z + 1.0, room_back_z - 1.0, float(i) / float(bay_count))
			var z1 := lerpf(room_front_z + 1.0, room_back_z - 1.0, float(i + 1) / float(bay_count))
			var zc := (z0 + z1) * 0.5
			var bay_len := (z1 - z0) - 0.42
			for row_frac in [0.23, 0.50, 0.72]:
				_batch_box("walnut", Vector3(side * (room_half_w - 0.22), room_height * row_frac, zc), Vector3(0.06, 0.08, bay_len))

	# Sleek pleated velvet proscenium drapes framing the auditorium edges (kept tucked near side walls
	# so the screen can expand nearly wall-to-wall while always staying 100% visible)
	for side in [-1.0, 1.0]:
		var drape := _make_box(
			Vector3(side * (room_half_w - 0.46), room_height * 0.48, screen_center_z + 0.45),
			Vector3(0.68, room_height - 0.6, 0.40),
			velvet_mat,
			auditorium_root
		)
		drape.rotation_degrees.y = side * 8.0


func _build_sconces_geometry(bay_count: int) -> void:
	# NO front-bay side sconces! Placed ONLY in mid & rear bays (3 & 5), outside movie FOV.
	var sy := minf(room_height * 0.42, 4.2)
	for side in [-1.0, 1.0]:
		for bay_idx in [3, 5]:
			var z0 := lerpf(room_front_z + 1.0, room_back_z - 1.0, float(bay_idx) / float(bay_count))
			var z1 := lerpf(room_front_z + 1.0, room_back_z - 1.0, float(bay_idx + 1) / float(bay_count))
			var sz := (z0 + z1) * 0.5
			_batch_box("walnut", Vector3(side * (room_half_w - 0.24), sy, sz), Vector3(0.08, 0.72, 0.34))
			_batch_box("brass", Vector3(side * (room_half_w - 0.38), sy + 0.28, sz), Vector3(0.14, 0.04, 0.28))
			_batch_box("brass", Vector3(side * (room_half_w - 0.38), sy - 0.28, sz), Vector3(0.14, 0.04, 0.28))
			_batch_box("sconce", Vector3(side * (room_half_w - 0.40), sy, sz), Vector3(0.08, 0.50, 0.24))


func _build_stage_and_tiers(p: Dictionary) -> void:
	# Clean stage apron beneath screen (no yellow LED stripe)
	var apron_depth := 3.0
	var apron_z := screen_center_z + 0.45
	var apron_top := stage_apron_top
	_batch_box("carpet", Vector3(0, apron_top * 0.5, apron_z), Vector3(room_half_w * 2.0, apron_top, apron_depth))
	_batch_box("walnut", Vector3(0, apron_top + 0.02, apron_z + apron_depth * 0.5 - 0.04), Vector3(room_half_w * 2.0, 0.06, 0.14))

	var rows: int = int(p["rows"])
	var first_z: float = float(p["first_row_z"])
	var tread: float = float(p["row_tread"])
	var riser: float = float(p["row_riser"])
	var center_seats: int = int(p["center_seats"])
	var seat_pitch: float = float(p["seat_pitch"])
	var aisle_gap: float = float(p["aisle_gap"])
	var aisle_x: float = (float(center_seats) * seat_pitch * 0.5) + (aisle_gap * 0.5)
	var has_aisles: bool = int(p["wing_seats"]) > 0 and aisle_gap > 0.2

	for r in range(rows):
		var zf := first_z + float(r) * tread - tread * 0.5
		var zb := room_back_z - 0.15 if r == rows - 1 else (zf + tread)
		var yt := 0.02 + float(r) * riser
		var depth := maxf(0.4, zb - zf)
		var zc := (zf + zb) * 0.5
		_batch_box("carpet", Vector3(0, yt * 0.5, zc), Vector3(room_half_w * 2.0 - 0.3, maxf(0.05, yt), depth))
		if yt > 0.1:
			_batch_box("walnut", Vector3(0, yt + 0.01, zf + 0.05), Vector3(room_half_w * 2.0 - 0.5, 0.04, 0.10))
			if has_aisles:
				for side in [-1.0, 1.0]:
					_batch_box("runner", Vector3(side * aisle_x, yt + 0.008, zc), Vector3(0.96, 0.014, depth - 0.06))
					_batch_box("aisle", Vector3(side * aisle_x, yt - 0.03, zf - 0.012), Vector3(0.92, 0.024, 0.022))
			else:
				for side in [-1.0, 1.0]:
					_batch_box("runner", Vector3(side * (room_half_w - 0.72), yt + 0.008, zc), Vector3(0.62, 0.014, depth - 0.06))
					_batch_box("aisle", Vector3(side * (room_half_w - 0.72), yt - 0.03, zf - 0.012), Vector3(0.55, 0.024, 0.022))

	if bool(p["has_balcony"]):
		var last_top := 0.02 + float(rows - 1) * riser
		var balc_y := last_top + 1.85
		var balc_front := first_z + float(rows - 1) * tread + 0.45
		var balc_depth := maxf(2.0, (room_back_z - 0.2) - balc_front)
		var balc_zc := balc_front + balc_depth * 0.5
		_batch_box("carpet", Vector3(0, balc_y - 0.22, balc_zc), Vector3(room_half_w * 2.0 - 0.3, 0.44, balc_depth))
		_batch_box("acoustic", Vector3(0, balc_y + 0.34, balc_front + 0.11), Vector3(room_half_w * 2.0 - 0.4, 0.68, 0.22))
		_batch_box("walnut", Vector3(0, balc_y + 0.71, balc_front + 0.11), Vector3(room_half_w * 2.0 - 0.4, 0.08, 0.30))
		_batch_box("brass", Vector3(0, balc_y + 0.76, balc_front + 0.11), Vector3(room_half_w * 2.0 - 0.4, 0.03, 0.09))


# ============================================================================
# Tailored Beveled Rough-Fabric Cinema Armchair (baked crease AO in COLOR)
# ============================================================================

func _proj_uv(p: Vector3, n_out: Vector3) -> Vector2:
	var an := Vector3(absf(n_out.x), absf(n_out.y), absf(n_out.z))
	if an.y >= an.x and an.y >= an.z:
		return Vector2(p.x, p.z)
	if an.x >= an.z:
		return Vector2(p.z, p.y)
	return Vector2(p.x, p.y)


func _add_quad_outward(
	st: SurfaceTool,
	p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
	n_out: Vector3,
	c0: Color, c1: Color, c2: Color, c3: Color
) -> void:
	var u0 := _proj_uv(p0, n_out)
	var u1 := _proj_uv(p1, n_out)
	var u2 := _proj_uv(p2, n_out)
	var u3 := _proj_uv(p3, n_out)
	# Godot front-face winding is clockwise when viewed from outside: (p1-p0)x(p2-p0) points opposite n_out
	var tri_n := (p1 - p0).cross(p2 - p0)
	if tri_n.dot(n_out) <= 0.0:
		st.set_color(c0); st.set_uv(u0); st.set_normal(n_out); st.add_vertex(p0)
		st.set_color(c1); st.set_uv(u1); st.set_normal(n_out); st.add_vertex(p1)
		st.set_color(c2); st.set_uv(u2); st.set_normal(n_out); st.add_vertex(p2)
		st.set_color(c0); st.set_uv(u0); st.set_normal(n_out); st.add_vertex(p0)
		st.set_color(c2); st.set_uv(u2); st.set_normal(n_out); st.add_vertex(p2)
		st.set_color(c3); st.set_uv(u3); st.set_normal(n_out); st.add_vertex(p3)
	else:
		st.set_color(c0); st.set_uv(u0); st.set_normal(n_out); st.add_vertex(p0)
		st.set_color(c2); st.set_uv(u2); st.set_normal(n_out); st.add_vertex(p2)
		st.set_color(c1); st.set_uv(u1); st.set_normal(n_out); st.add_vertex(p1)
		st.set_color(c0); st.set_uv(u0); st.set_normal(n_out); st.add_vertex(p0)
		st.set_color(c3); st.set_uv(u3); st.set_normal(n_out); st.add_vertex(p3)
		st.set_color(c2); st.set_uv(u2); st.set_normal(n_out); st.add_vertex(p2)


func _add_simple_box(st: SurfaceTool, xform: Transform3D, size: Vector3, col: Color) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var nb := xform.basis.orthonormalized()
	var tp := func(v: Vector3) -> Vector3: return xform * v
	var tn := func(v: Vector3) -> Vector3: return (nb * v).normalized()
	var faces := [
		{ "n": Vector3(1, 0, 0),  "pts": [Vector3(hx, -hy, -hz), Vector3(hx,  hy, -hz), Vector3(hx,  hy,  hz), Vector3(hx, -hy,  hz)] },
		{ "n": Vector3(-1, 0, 0), "pts": [Vector3(-hx, -hy,  hz), Vector3(-hx,  hy,  hz), Vector3(-hx,  hy, -hz), Vector3(-hx, -hy, -hz)] },
		{ "n": Vector3(0, 1, 0),  "pts": [Vector3(-hx,  hy, -hz), Vector3(-hx,  hy,  hz), Vector3( hx,  hy,  hz), Vector3( hx,  hy, -hz)] },
		{ "n": Vector3(0, -1, 0), "pts": [Vector3(-hx, -hy,  hz), Vector3(-hx, -hy, -hz), Vector3( hx, -hy, -hz), Vector3( hx, -hy,  hz)] },
		{ "n": Vector3(0, 0, 1),  "pts": [Vector3(-hx, -hy,  hz), Vector3( hx, -hy,  hz), Vector3( hx,  hy,  hz), Vector3(-hx,  hy,  hz)] },
		{ "n": Vector3(0, 0, -1), "pts": [Vector3( hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx,  hy, -hz), Vector3( hx,  hy, -hz)] },
	]
	for f in faces:
		var pts: Array = f["pts"]
		var n_out: Vector3 = tn.call(f["n"])
		_add_quad_outward(st, tp.call(pts[0]), tp.call(pts[1]), tp.call(pts[2]), tp.call(pts[3]), n_out, col, col, col, col)


func _add_beveled_box(
	st: SurfaceTool,
	xform: Transform3D,
	size: Vector3,
	bevel: float,
	col_main: Color,
	col_seam: Color
) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var bx := minf(bevel, hx * 0.42)
	var by := minf(bevel, hy * 0.42)
	var bz := minf(bevel, hz * 0.42)
	var ix := hx - bx
	var iy := hy - by
	var iz := hz - bz
	var nb := xform.basis.orthonormalized()

	# Helper to transform point + normal
	var tp := func(v: Vector3) -> Vector3: return xform * v
	var tn := func(v: Vector3) -> Vector3: return (nb * v).normalized()

	# 6 main flat-ish inset faces (brighter col_main)
	var faces := [
		# +X, -X, +Y, -Y, +Z, -Z
		{ "n": Vector3(1, 0, 0),  "pts": [Vector3(hx, -iy, -iz), Vector3(hx,  iy, -iz), Vector3(hx,  iy,  iz), Vector3(hx, -iy,  iz)] },
		{ "n": Vector3(-1, 0, 0), "pts": [Vector3(-hx, -iy,  iz), Vector3(-hx,  iy,  iz), Vector3(-hx,  iy, -iz), Vector3(-hx, -iy, -iz)] },
		{ "n": Vector3(0, 1, 0),  "pts": [Vector3(-ix,  hy, -iz), Vector3(-ix,  hy,  iz), Vector3( ix,  hy,  iz), Vector3( ix,  hy, -iz)] },
		{ "n": Vector3(0, -1, 0), "pts": [Vector3(-ix, -hy,  iz), Vector3(-ix, -hy, -iz), Vector3( ix, -hy, -iz), Vector3( ix, -hy,  iz)] },
		{ "n": Vector3(0, 0, 1),  "pts": [Vector3(-ix, -iy,  hz), Vector3( ix, -iy,  hz), Vector3( ix,  iy,  hz), Vector3(-ix,  iy,  hz)] },
		{ "n": Vector3(0, 0, -1), "pts": [Vector3( ix, -iy, -hz), Vector3(-ix, -iy, -hz), Vector3(-ix,  iy, -hz), Vector3( ix,  iy, -hz)] },
	]
	for f in faces:
		var pts: Array = f["pts"]
		var n_out: Vector3 = tn.call(f["n"])
		var c: Color = col_main.darkened(0.08) if (f["n"] as Vector3).y < -0.5 else col_main
		_add_quad_outward(st, tp.call(pts[0]), tp.call(pts[1]), tp.call(pts[2]), tp.call(pts[3]), n_out, c, c, c, c)

	# 12 chamfered edge strips (subtle darker stitched seam shading for tailored look!)
	var edges := [
		# 4 horizontal edges along X (top/bottom x front/back)
		[Vector3(-ix,  hy,  iz), Vector3( ix,  hy,  iz), Vector3( ix,  iy,  hz), Vector3(-ix,  iy,  hz), Vector3(0, 1, 1)],
		[Vector3(-ix,  hy, -iz), Vector3( ix,  hy, -iz), Vector3( ix,  iy, -hz), Vector3(-ix,  iy, -hz), Vector3(0, 1, -1)],
		[Vector3(-ix, -hy,  iz), Vector3( ix, -hy,  iz), Vector3( ix, -iy,  hz), Vector3(-ix, -iy,  hz), Vector3(0, -1, 1)],
		[Vector3(-ix, -hy, -iz), Vector3( ix, -hy, -iz), Vector3( ix, -iy, -hz), Vector3(-ix, -iy, -hz), Vector3(0, -1, -1)],
		# 4 edges along Z (top/bottom x left/right)
		[Vector3( ix,  hy, -iz), Vector3( ix,  hy,  iz), Vector3( hx,  iy,  iz), Vector3( hx,  iy, -iz), Vector3(1, 1, 0)],
		[Vector3(-ix,  hy, -iz), Vector3(-ix,  hy,  iz), Vector3(-hx,  iy,  iz), Vector3(-hx,  iy, -iz), Vector3(-1, 1, 0)],
		[Vector3( ix, -hy, -iz), Vector3( ix, -hy,  iz), Vector3( hx, -iy,  iz), Vector3( hx, -iy, -iz), Vector3(1, -1, 0)],
		[Vector3(-ix, -hy, -iz), Vector3(-ix, -hy,  iz), Vector3(-hx, -iy,  iz), Vector3(-hx, -iy, -iz), Vector3(-1, -1, 0)],
		# 4 vertical edges along Y (front/back x left/right)
		[Vector3( hx, -iy,  iz), Vector3( hx,  iy,  iz), Vector3( ix,  iy,  hz), Vector3( ix, -iy,  hz), Vector3(1, 0, 1)],
		[Vector3(-hx, -iy,  iz), Vector3(-hx,  iy,  iz), Vector3(-ix,  iy,  hz), Vector3(-ix, -iy,  hz), Vector3(-1, 0, 1)],
		[Vector3( hx, -iy, -iz), Vector3( hx,  iy, -iz), Vector3( ix,  iy, -hz), Vector3( ix, -iy, -hz), Vector3(1, 0, -1)],
		[Vector3(-hx, -iy, -iz), Vector3(-hx,  iy, -iz), Vector3(-ix,  iy, -hz), Vector3(-ix, -iy, -hz), Vector3(-1, 0, -1)],
	]
	for e in edges:
		var n_out: Vector3 = tn.call((e[4] as Vector3).normalized())
		_add_quad_outward(st, tp.call(e[0]), tp.call(e[1]), tp.call(e[2]), tp.call(e[3]), n_out, col_seam, col_seam, col_seam, col_seam)

	# 8 corner triangles to seal the beveled box completely watertight
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var px: Vector3 = tp.call(Vector3(sx * hx, sy * iy, sz * iz))
				var py: Vector3 = tp.call(Vector3(sx * ix, sy * hy, sz * iz))
				var pz: Vector3 = tp.call(Vector3(sx * ix, sy * iy, sz * hz))
				var n_out: Vector3 = tn.call(Vector3(sx, sy, sz).normalized())
				var tri_n: Vector3 = (py - px).cross(pz - px)
				if tri_n.dot(n_out) <= 0.0:
					st.set_color(col_seam); st.set_uv(_proj_uv(px, n_out)); st.set_normal(n_out); st.add_vertex(px)
					st.set_color(col_seam); st.set_uv(_proj_uv(py, n_out)); st.set_normal(n_out); st.add_vertex(py)
					st.set_color(col_seam); st.set_uv(_proj_uv(pz, n_out)); st.set_normal(n_out); st.add_vertex(pz)
				else:
					st.set_color(col_seam); st.set_uv(_proj_uv(px, n_out)); st.set_normal(n_out); st.add_vertex(px)
					st.set_color(col_seam); st.set_uv(_proj_uv(pz, n_out)); st.set_normal(n_out); st.add_vertex(pz)
					st.set_color(col_seam); st.set_uv(_proj_uv(py, n_out)); st.set_normal(n_out); st.add_vertex(py)


func _build_seat_mesh() -> ArrayMesh:
	# Lean VR-optimized tailored cinema armchair (~260 tris/seat -> 1 MultiMesh draw call!)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var c_fabric := Color(1.0, 1.0, 1.0)
	var c_seam := Color(0.86, 0.85, 0.87)
	var c_head := Color(0.96, 0.95, 0.97)
	var c_back_shell := Color(0.42, 0.42, 0.46)
	var c_metal := Color(0.20, 0.20, 0.24)
	var c_arm_cap := Color(0.26, 0.25, 0.28)

	# 1. Lean dark steel pedestal base (simple boxes — 24 tris total)
	_add_simple_box(st, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.17, 0.03)), Vector3(0.42, 0.30, 0.28), c_metal)
	_add_simple_box(st, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.02, 0.02)), Vector3(0.50, 0.04, 0.40), c_metal)

	# 2. Deep contoured seat cushion (beveled)
	var seat_b := Basis(Vector3.RIGHT, deg_to_rad(3.5))
	_add_beveled_box(st, Transform3D(seat_b, Vector3(0.0, 0.41, -0.05)), Vector3(0.55, 0.14, 0.54), 0.036, c_fabric, c_seam)

	# 3. Reclined tailored backrest (11° recline) + clean dark rear shell
	var back_b := Basis(Vector3.RIGHT, deg_to_rad(11.0))
	_add_simple_box(st, Transform3D(back_b, Vector3(0.0, 0.77, 0.275)), Vector3(0.57, 0.62, 0.05), c_back_shell)
	_add_beveled_box(st, Transform3D(back_b, Vector3(0.0, 0.77, 0.215)), Vector3(0.58, 0.62, 0.13), 0.036, c_fabric, c_seam)

	# 4. Tailored beveled headrest bolster
	var head_b := Basis(Vector3.RIGHT, deg_to_rad(16.0))
	_add_beveled_box(st, Transform3D(head_b, Vector3(0.0, 1.13, 0.235)), Vector3(0.52, 0.20, 0.15), 0.038, c_head, c_seam)

	# 5. Squared upholstered armrest side panels + dark matte top armrest caps
	for side in [-1.0, 1.0]:
		_add_simple_box(st, Transform3D(Basis.IDENTITY, Vector3(side * 0.34, 0.38, -0.02)), Vector3(0.095, 0.48, 0.50), c_fabric.darkened(0.08))
		_add_beveled_box(st, Transform3D(Basis.IDENTITY, Vector3(side * 0.34, 0.635, -0.04)), Vector3(0.115, 0.055, 0.54), 0.016, c_arm_cap, c_arm_cap.darkened(0.22))

	return st.commit()


func _build_seats_multimesh(p: Dictionary) -> void:
	var seat_positions: Array[Vector3] = []
	var seat_yaws: Array[float] = []
	var cup_positions: Array[Vector3] = []

	var rows: int = int(p["rows"])
	var first_z: float = float(p["first_row_z"])
	var tread: float = float(p["row_tread"])
	var riser: float = float(p["row_riser"])
	var center_seats: int = int(p["center_seats"])
	var wing_seats: int = int(p["wing_seats"])
	var pitch: float = float(p["seat_pitch"])
	var aisle_gap: float = float(p["aisle_gap"])
	var max_seat_x := room_half_w - 0.95

	var add_row := func(rz: float, ry: float, c_count: int, w_count: int) -> void:
		var xs: Array[float] = []
		for i in range(c_count):
			var x := (float(i) - float(c_count - 1) * 0.5) * pitch
			if absf(x) <= max_seat_x:
				xs.append(x)
		if w_count > 0:
			var edge_x := (float(c_count - 1) * 0.5) * pitch + aisle_gap + pitch
			for side in [-1.0, 1.0]:
				for j in range(w_count):
					var wx: float = side * (edge_x + float(j) * pitch)
					if absf(wx) <= max_seat_x:
						xs.append(wx)
		for x in xs:
			# Subtle gentle stadium arc curving outer seats slightly toward the screen
			const ARC_K := 0.0065
			var arc_dz := -(x * x) * ARC_K
			var pos := Vector3(x, ry, rz + arc_dz)
			# Face exact inward normal to row curve z(x) = rz - ARC_K * x^2:
			# tangent = (1, 0, -2*ARC_K*x), inward normal = (-2*ARC_K*x, 0, -1).
			# Basis(UP, yaw) * (0, 0, -1) = (-sin(yaw), 0, -cos(yaw)) => yaw = +atan2(2*ARC_K*x, 1)
			var yaw := atan2(2.0 * ARC_K * x, 1.0)
			seat_positions.append(pos)
			seat_yaws.append(yaw)
			var xf := Transform3D(Basis(Vector3.UP, yaw), pos)
			cup_positions.append(xf * Vector3(0.34, 0.668, -0.245))

	for r in range(rows):
		add_row.call(first_z + float(r) * tread, 0.02 + float(r) * riser, center_seats, wing_seats)

	if bool(p["has_balcony"]):
		var last_top := 0.02 + float(rows - 1) * riser
		var balc_y := last_top + 1.85
		var balc_z := first_z + float(rows - 1) * tread + 1.55
		add_row.call(balc_z, balc_y, center_seats, 0)

	active_seat_count = seat_positions.size()

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _build_seat_mesh()
	mm.instance_count = seat_positions.size()
	for i in range(seat_positions.size()):
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, seat_yaws[i]), seat_positions[i]))

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "SeatsMultiMesh"
	mmi.multimesh = mm
	mmi.material_override = seat_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	auditorium_root.add_child(mmi)

	# Brushed brass cupholder rings (lean low-poly MultiMesh — 80 tris/ring!)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.036
	ring.outer_radius = 0.048
	ring.rings = 8
	ring.ring_segments = 5
	var cm := MultiMesh.new()
	cm.transform_format = MultiMesh.TRANSFORM_3D
	cm.mesh = ring
	cm.instance_count = cup_positions.size()
	for i in range(cup_positions.size()):
		cm.set_instance_transform(i, Transform3D(Basis.IDENTITY, cup_positions[i]))
	var cmi := MultiMeshInstance3D.new()
	cmi.name = "CupholdersMultiMesh"
	cmi.multimesh = cm
	cmi.material_override = brass_mat
	cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	auditorium_root.add_child(cmi)


func _compute_seat_presets(p: Dictionary) -> void:
	var rows: int = int(p["rows"])
	var first_z: float = float(p["first_row_z"])
	var tread: float = float(p["row_tread"])
	var riser: float = float(p["row_riser"])
	var r_front := mini(1, rows - 1)
	var r_sweet := clampi(int(roundf(float(rows) * 0.45)), 0, rows - 1)
	var r_rear := clampi(int(roundf(float(rows) * 0.78)), 0, rows - 1)
	var r_top := rows - 1
	var top_pos := Vector3(0.0, 0.02 + float(r_top) * riser + 1.24, first_z + float(r_top) * tread - 0.08)
	if bool(p["has_balcony"]):
		var balc_y := 0.02 + float(rows - 1) * riser + 1.85
		var balc_z := first_z + float(rows - 1) * tread + 1.55
		top_pos = Vector3(0.0, balc_y + 1.24, balc_z - 0.08)

	seat_presets = [
		{ "name": "Front Row", "pos": Vector3(0.0, 0.02 + float(r_front) * riser + 1.24, first_z + float(r_front) * tread - 0.08) },
		{ "name": "Sweet Spot", "pos": Vector3(0.0, 0.02 + float(r_sweet) * riser + 1.24, first_z + float(r_sweet) * tread - 0.08) },
		{ "name": "Rear Row", "pos": Vector3(0.0, 0.02 + float(r_rear) * riser + 1.24, first_z + float(r_rear) * tread - 0.08) },
		{ "name": "Top Row", "pos": top_pos },
	]


func _build_ceiling_and_booth() -> void:
	var room_w := room_half_w * 2.0
	var room_d := room_back_z - room_front_z
	var mid_z := (room_front_z + room_back_z) * 0.5

	_batch_box("ceiling", Vector3(0, room_height, mid_z), Vector3(room_w + 0.6, 0.35, room_d + 0.6))

	var beam_count := 6
	var lx_spread := minf(6.2, room_half_w * 0.52)
	for i in range(beam_count):
		var z := lerpf(room_front_z + 1.8, room_back_z - 2.0, float(i) / float(beam_count - 1))
		_batch_box("walnut", Vector3(0, room_height - 0.38, z), Vector3(room_w, 0.52, 0.42))
		# Omit front-row downlights (i == 0) so no bright dots distract above the screen
		if i >= 1:
			for lx in [-lx_spread, 0.0, lx_spread]:
				_batch_cyl("downlight", Vector3(lx, room_height - 0.66, z), 0.14, 0.04, 12)

	# Rear Projection Booth Window + Lens
	var booth_y := room_height - 2.2
	_batch_box("walnut", Vector3(0, booth_y, room_back_z - 0.18), Vector3(3.6, 1.35, 0.16))
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.05, 0.07, 0.11, 0.55)
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.roughness = 0.08
	glass_mat.metallic = 0.4
	_make_box(Vector3(0, booth_y, room_back_z - 0.28), Vector3(3.2, 1.0, 0.04), glass_mat, auditorium_root)

	projector_lens_mat = StandardMaterial3D.new()
	projector_lens_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	projector_lens_mat.albedo_color = Color(0.0, 0.0, 0.0)
	var lens_mesh := SphereMesh.new()
	lens_mesh.radius = 0.16
	lens_mesh.height = 0.32
	var lens := MeshInstance3D.new()
	lens.mesh = lens_mesh
	lens.material_override = projector_lens_mat
	lens.position = Vector3(0, booth_y, room_back_z - 0.34)
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	auditorium_root.add_child(lens)

	# Smooth volumetric projector light beam extending ~8.0m out of the booth lens toward screen center!
	# Automatically hidden (visible = false, 0 GPU cost!) whenever viewer is facing the screen.
	var beam_len := 8.0
	var lens_pos := Vector3(0.0, booth_y, room_back_z - 0.36)
	var target_pt := Vector3(0.0, screen_center_y, screen_center_z)
	var beam_dir := (target_pt - lens_pos).normalized()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.14
	cone.bottom_radius = 1.95
	cone.height = beam_len
	cone.radial_segments = 32
	cone.rings = 1
	cone.cap_top = true
	cone.cap_bottom = true
	projector_beam_mat = ShaderMaterial.new()
	projector_beam_mat.shader = load("res://shaders/projector_beam.gdshader")
	projector_beam_mat.set_shader_parameter("beam_color", Vector3(0.45, 0.56, 0.80))
	projector_beam_mat.set_shader_parameter("beam_alpha", 0.0)
	projector_beam_mat.set_shader_parameter("beam_len", beam_len)
	projector_beam_mat.set_shader_parameter("r_top", cone.top_radius)
	projector_beam_mat.set_shader_parameter("r_bot", cone.bottom_radius)
	projector_beam_mesh = MeshInstance3D.new()
	projector_beam_mesh.name = "ProjectorBeam"
	projector_beam_mesh.mesh = cone
	projector_beam_mesh.material_override = projector_beam_mat
	projector_beam_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Orient cylinder so +Y (top_radius=0.15, UV.y=0) sits at lens_pos and -Y (bottom_radius=1.48, UV.y=1) extends along beam_dir
	var y_axis := -beam_dir
	var x_axis := Vector3.RIGHT
	var z_axis := x_axis.cross(y_axis).normalized()
	x_axis = y_axis.cross(z_axis).normalized()
	projector_beam_mesh.transform = Transform3D(Basis(x_axis, y_axis, z_axis), lens_pos + beam_dir * (beam_len * 0.5))
	projector_beam_mesh.visible = false
	auditorium_root.add_child(projector_beam_mesh)


func _build_screen_and_curtains() -> void:
	screen_mesh_inst = MeshInstance3D.new()
	screen_mesh_inst.name = "CinemaScreen"
	screen_mesh_inst.material_override = screen_mat
	screen_mesh_inst.position = Vector3(0, screen_center_y, screen_center_z)
	screen_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(screen_mesh_inst)

	bezel_top = _make_box(Vector3.ZERO, Vector3(1, 0.24, 0.18), dark_velvet_mat)
	bezel_bottom = _make_box(Vector3.ZERO, Vector3(1, 0.24, 0.18), dark_velvet_mat)
	bezel_left = _make_box(Vector3.ZERO, Vector3(0.24, 1, 0.18), dark_velvet_mat)
	bezel_right = _make_box(Vector3.ZERO, Vector3(0.24, 1, 0.18), dark_velvet_mat)

	curtain_left = _make_box(Vector3.ZERO, Vector3(4.0, 9.4, 0.24), velvet_mat)
	curtain_right = _make_box(Vector3.ZERO, Vector3(4.0, 9.4, 0.24), velvet_mat)
	curtain_top = _make_box(Vector3.ZERO, Vector3(24.0, 2.6, 0.22), dark_velvet_mat)
	curtain_bottom = _make_box(Vector3.ZERO, Vector3(24.0, 2.2, 0.22), dark_velvet_mat)


func _build_3d_subtitles() -> void:
	# Floating curved bitmap plane (Blu-ray PGS / DVD subtitles)
	sub_bitmap_mat = StandardMaterial3D.new()
	sub_bitmap_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sub_bitmap_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sub_bitmap_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	sub_bitmap_mat.render_priority = 2
	sub_bitmap_mesh = MeshInstance3D.new()
	sub_bitmap_mesh.name = "Sub3DBitmap"
	sub_bitmap_mesh.material_override = sub_bitmap_mat
	sub_bitmap_mesh.visible = false
	sub_bitmap_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sub_bitmap_mesh)

	# Floating crisp 3D text subtitle (SRT / ASS / VTT)
	sub_text_label = Label3D.new()
	sub_text_label.name = "Sub3DText"
	sub_text_label.text = ""
	sub_text_label.font_size = 78
	sub_text_label.outline_size = 16
	sub_text_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.94)
	sub_text_label.modulate = Color(0.98, 0.98, 0.98, 1.0)
	sub_text_label.pixel_size = 0.0048
	sub_text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_text_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	sub_text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_text_label.width = 2200.0
	sub_text_label.no_depth_test = false
	sub_text_label.render_priority = 2
	sub_text_label.visible = false
	add_child(sub_text_label)


func _build_exit_signs() -> void:
	var exit_mat := StandardMaterial3D.new()
	exit_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	exit_mat.albedo_color = Color(0.12, 0.85, 0.36)

	var ez := room_back_z - 2.6
	var ey := minf(room_height * 0.62, 6.2)
	for side in [-1.0, 1.0]:
		var holder := Node3D.new()
		holder.position = Vector3(side * (room_half_w - 0.30), ey, ez)
		_make_box(Vector3.ZERO, Vector3(0.06, 0.32, 0.72), dark_velvet_mat, holder)
		_make_box(Vector3(-side * 0.05, 0.0, 0.0), Vector3(0.02, 0.24, 0.62), exit_mat, holder)
		auditorium_root.add_child(holder)
		exit_sign_nodes.append(holder)


func _process(delta: float) -> void:
	var changed := false
	var lerp_rate := clampf(delta * 6.0, 0.0, 1.0)
	if absf(current_screen_width - target_screen_width) > 0.01:
		current_screen_width = lerpf(current_screen_width, target_screen_width, lerp_rate)
		changed = true
	if absf(current_screen_aspect - target_screen_aspect) > 0.005:
		current_screen_aspect = lerpf(current_screen_aspect, target_screen_aspect, lerp_rate)
		changed = true
	if absf(current_curve - target_curve) > 0.002:
		current_curve = lerpf(current_curve, target_curve, lerp_rate)
		changed = true

	if changed or screen_dirty:
		_rebuild_screen_geometry(false)
		screen_dirty = false

	if absf(current_house_level - target_house_level) > 0.002:
		current_house_level = lerpf(current_house_level, target_house_level, clampf(delta * 2.5, 0.0, 1.0))
		_apply_house_lights(current_house_level)


func _build_curved_plane_mesh(w: float, h: float, max_sag: float, segs: int = 32) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segs):
		var u0 := float(i) / float(segs)
		var u1 := float(i + 1) / float(segs)
		var nx0 := u0 * 2.0 - 1.0
		var nx1 := u1 * 2.0 - 1.0
		var x0 := nx0 * w * 0.5
		var x1 := nx1 * w * 0.5
		var z0 := nx0 * nx0 * max_sag
		var z1 := nx1 * nx1 * max_sag
		var y_bot := -h * 0.5
		var y_top := h * 0.5

		st.set_normal(Vector3(-nx0 * 0.25, 0, 1).normalized())
		st.set_uv(Vector2(u0, 0.0))
		st.add_vertex(Vector3(x0, y_top, z0))

		st.set_normal(Vector3(-nx1 * 0.25, 0, 1).normalized())
		st.set_uv(Vector2(u1, 0.0))
		st.add_vertex(Vector3(x1, y_top, z1))

		st.set_normal(Vector3(-nx1 * 0.25, 0, 1).normalized())
		st.set_uv(Vector2(u1, 1.0))
		st.add_vertex(Vector3(x1, y_bot, z1))

		st.set_normal(Vector3(-nx0 * 0.25, 0, 1).normalized())
		st.set_uv(Vector2(u0, 0.0))
		st.add_vertex(Vector3(x0, y_top, z0))

		st.set_normal(Vector3(-nx1 * 0.25, 0, 1).normalized())
		st.set_uv(Vector2(u1, 1.0))
		st.add_vertex(Vector3(x1, y_bot, z1))

		st.set_normal(Vector3(-nx0 * 0.25, 0, 1).normalized())
		st.set_uv(Vector2(u0, 1.0))
		st.add_vertex(Vector3(x0, y_bot, z0))
	return st.commit()


func get_screen_width_bounds(aspect: float) -> Vector2:
	# Exact unobstructed opening of the active room (leaving a small velvet curtain frame on each side,
	# staying strictly above the stage apron and strictly below the ceiling beams).
	var asp := clampf(aspect, 1.0, 3.2)
	var max_w_room := room_half_w * 2.0 - 2.20
	var y_min := stage_apron_top + 0.32
	var y_max := room_height - 0.92
	var max_h_room := maxf(2.0, y_max - y_min)
	var raw_max_w := minf(max_w_room, max_h_room * asp)
	# Floor to 0.25m slider steps so the slider maximum matches the exact physical maximum width
	var max_w := maxf(6.0, floorf(raw_max_w * 4.0) * 0.25)
	var min_w := minf(6.0, max_w * 0.5)
	return Vector2(min_w, max_w)


func _rebuild_screen_geometry(immediate: bool) -> void:
	if immediate:
		current_screen_width = target_screen_width
		current_screen_aspect = target_screen_aspect
		current_curve = target_curve

	var max_w_room := room_half_w * 2.0 - 2.20
	var y_min := stage_apron_top + 0.32
	var y_max := room_height - 0.92
	var max_h_room := maxf(2.0, y_max - y_min)

	var w := minf(current_screen_width, max_w_room)
	var h := w / maxf(current_screen_aspect, 0.5)
	if h > max_h_room:
		h = max_h_room
		w = h * current_screen_aspect

	# Automatically keep the full screen height strictly inside [y_min, y_max] (never clipped by stage or ceiling!)
	var eff_y := clampf(screen_center_y, y_min + h * 0.5, y_max - h * 0.5)

	var max_sag := current_curve * 1.55
	screen_mesh_inst.mesh = _build_curved_plane_mesh(w, h, max_sag, 32)
	screen_mesh_inst.position = Vector3(0, eff_y, screen_center_z)

	# Sync analytic shader uniforms so screen radiosity matches exact live screen size & curve!
	for sm in _surface_mats:
		sm.set_shader_parameter("screen_center", Vector3(0.0, eff_y, screen_center_z))
		sm.set_shader_parameter("screen_half_size", Vector2(w * 0.5, h * 0.5))
		sm.set_shader_parameter("screen_curve_sag", max_sag)

	# Position velvet bezels & masking curtains snugly around the screen
	var edge_z := screen_center_z + max_sag + 0.02
	var half_w := w * 0.5
	var half_h := h * 0.5

	(bezel_top.mesh as BoxMesh).size = Vector3(w + 0.48, 0.24, 0.20)
	bezel_top.position = Vector3(0, eff_y + half_h + 0.12, screen_center_z - 0.12)

	(bezel_bottom.mesh as BoxMesh).size = Vector3(w + 0.48, 0.24, 0.20)
	bezel_bottom.position = Vector3(0, eff_y - half_h - 0.12, screen_center_z - 0.12)

	(bezel_left.mesh as BoxMesh).size = Vector3(0.24, h + 0.48, 0.24)
	bezel_left.position = Vector3(-half_w - 0.12, eff_y, edge_z)

	(bezel_right.mesh as BoxMesh).size = Vector3(0.24, h + 0.48, 0.24)
	bezel_right.position = Vector3(half_w + 0.12, eff_y, edge_z)

	var left_span := maxf(0.18, (room_half_w - 0.18) - (half_w + 0.22))
	(curtain_left.mesh as BoxMesh).size = Vector3(left_span, room_height, 0.28)
	curtain_left.position = Vector3(-half_w - 0.22 - left_span * 0.5, room_height * 0.5, edge_z + 0.10)

	(curtain_right.mesh as BoxMesh).size = Vector3(left_span, room_height, 0.28)
	curtain_right.position = Vector3(half_w + 0.22 + left_span * 0.5, room_height * 0.5, edge_z + 0.10)

	var top_span := maxf(0.12, room_height - (eff_y + half_h + 0.20))
	(curtain_top.mesh as BoxMesh).size = Vector3(room_half_w * 2.0, top_span, 0.24)
	curtain_top.position = Vector3(0, eff_y + half_h + 0.20 + top_span * 0.5, screen_center_z - 0.18)

	var bot_span := maxf(0.04, (eff_y - half_h - 0.20) - stage_apron_top)
	(curtain_bottom.mesh as BoxMesh).size = Vector3(room_half_w * 2.0, bot_span, 0.24)
	curtain_bottom.position = Vector3(0, stage_apron_top + bot_span * 0.5, screen_center_z - 0.18)

	_update_3d_sub_transform(w, h, max_sag, eff_y)


func _update_3d_sub_transform(w: float, h: float, max_sag: float, eff_y: float = -999.0) -> void:
	if not sub_bitmap_mesh or not sub_text_label:
		return
	var cy := screen_center_y if eff_y < -100.0 else eff_y
	var z_sub := screen_center_z + sub_depth_m
	var sw := w * clampf(sub_scale_mult, 0.6, 1.6)
	var sh := h * clampf(sub_scale_mult, 0.6, 1.6)
	sub_bitmap_mesh.mesh = _build_curved_plane_mesh(sw, sh, max_sag * 0.65, 20)
	sub_bitmap_mesh.position = Vector3(0, cy - h * 0.04 + sub_y_offset_m, z_sub)

	sub_text_label.position = Vector3(0, cy - h * 0.41 + sub_y_offset_m, z_sub)
	sub_text_label.pixel_size = 0.0046 * clampf(sub_scale_mult, 0.6, 1.6)


func _apply_house_lights(level: float) -> void:
	level = clampf(level, 0.0, 1.0)
	for sm in _surface_mats:
		sm.set_shader_parameter("house_level", level)
	# Keep small mid/rear side sconces & aisle step LEDs as subtle warm embers during playback;
	# ceiling downlights go completely dark.
	sconce_mat.albedo_color = Color(0.22, 0.13, 0.055).lerp(Color(1.0, 0.80, 0.50), level)
	downlight_mat.albedo_color = Color(0.0, 0.0, 0.0).lerp(Color(1.0, 0.86, 0.64), level)
	aisle_mat.albedo_color = Color(0.11, 0.055, 0.02).lerp(Color(0.96, 0.64, 0.28), level)


func set_video_textures(tex_y: Texture2D, tex_uv: Texture2D, has_vid: bool) -> void:
	screen_mat.set_shader_parameter("video_y_tex", tex_y)
	screen_mat.set_shader_parameter("video_uv_tex", tex_uv)
	screen_mat.set_shader_parameter("has_video", has_vid)


func set_screen_shader_params(
	stereo_mode: int,
	swap_eyes: bool,
	desktop_preview_mode: int,
	xr_active: bool,
	brightness: float,
	contrast: float,
	saturation: float
) -> void:
	screen_mat.set_shader_parameter("stereo_mode", stereo_mode)
	screen_mat.set_shader_parameter("swap_eyes", swap_eyes)
	screen_mat.set_shader_parameter("desktop_preview_mode", desktop_preview_mode)
	screen_mat.set_shader_parameter("xr_active", xr_active)
	screen_mat.set_shader_parameter("brightness", brightness)
	screen_mat.set_shader_parameter("contrast", contrast)
	screen_mat.set_shader_parameter("saturation", saturation)


func set_screen_geometry(width_m: float, aspect: float, curve_01: float) -> void:
	target_screen_aspect = clampf(aspect, 1.0, 3.2)
	var bounds := get_screen_width_bounds(target_screen_aspect)
	target_screen_width = clampf(width_m, bounds.x, bounds.y)
	target_curve = clampf(curve_01, 0.0, 1.0)


func snap_screen_geometry() -> void:
	_rebuild_screen_geometry(true)


func set_house_lights(level: float, immediate: bool = false) -> void:
	target_house_level = clampf(level, 0.0, 1.0)
	if immediate:
		current_house_level = target_house_level
		_apply_house_lights(current_house_level)


func set_exit_signs_visible(vis: bool) -> void:
	for n in exit_sign_nodes:
		n.visible = vis


func set_3d_sub_params(depth_m: float, scale_mult: float, y_offset_m: float = 0.0) -> void:
	sub_depth_m = clampf(depth_m, 0.0, 2.2)
	sub_scale_mult = clampf(scale_mult, 0.6, 1.6)
	sub_y_offset_m = clampf(y_offset_m, -1.5, 1.5)
	screen_dirty = true


func _dedup_3d_sub_text(txt: String) -> String:
	var trimmed := txt.strip_edges()
	if trimmed.is_empty():
		return ""
	# 3D Half-SBS / OU ASS subtitles (e.g. BD3D2MK3D) emit two simultaneous Dialogue events
	# (one left eye, one right eye) which libmpv's sub-text concatenates with a newline.
	# Collapse exact repeated half-blocks (1-line or multi-line) into a single clean block.
	var raw_lines := trimmed.split("\n")
	var clean_lines: PackedStringArray = []
	for l in raw_lines:
		var s := l.strip_edges()
		if not s.is_empty():
			clean_lines.append(s)
	var n := clean_lines.size()
	if n >= 2 and (n % 2) == 0:
		var half := n / 2
		var is_dup := true
		for i in range(half):
			if clean_lines[i] != clean_lines[half + i]:
				is_dup = false
				break
		if is_dup:
			var out: PackedStringArray = []
			for i in range(half):
				out.append(clean_lines[i])
			return "\n".join(out)
	return trimmed


func set_3d_sub_text(txt: String) -> void:
	if not sub_text_label:
		return
	var trimmed := _dedup_3d_sub_text(txt)
	sub_text_label.text = trimmed
	sub_text_label.visible = not trimmed.is_empty()
	if not trimmed.is_empty() and sub_bitmap_mesh:
		sub_bitmap_mesh.visible = false


func set_3d_sub_bitmap(tex: Texture2D, vis: bool) -> void:
	if not sub_bitmap_mesh or not sub_bitmap_mat:
		return
	_sub_bitmap_visible = vis and (tex != null)
	if tex != null:
		sub_bitmap_mat.albedo_texture = tex
	sub_bitmap_mesh.visible = _sub_bitmap_visible
	if _sub_bitmap_visible and sub_text_label:
		sub_text_label.visible = false


func update_screen_bounce(grid_rgba: PackedByteArray, intensity: float, delta: float, smoothing: float) -> void:
	current_ambient_intensity = maxf(intensity, 0.0)
	_bounce_accum += delta
	# Throttle 16x9 bounce texture math + upload to 30 Hz (saves ~66% CPU per frame in 90 Hz VR!)
	if _bounce_accum < 0.033:
		return
	var step_dt := _bounce_accum
	_bounce_accum = 0.0

	var expected := AMB_W * AMB_H * 4
	# Natural organic cinema response (no twitchy strobing on fast motion; cuts to black still fade briskly)
	var alpha_up := clampf(step_dt * lerpf(8.5, 1.2, clampf(smoothing, 0.0, 1.0)), 0.0, 1.0)
	var alpha_down := clampf(alpha_up * 1.35, 0.0, 1.0)
	var px_count := AMB_W * AMB_H
	var rs := 0.0
	var gs := 0.0
	var bs := 0.0

	if grid_rgba.size() == expected:
		const BLACK_TOE := 0.045
		const INV_TOE := 1.0 / (1.0 - BLACK_TOE)
		for i in range(px_count):
			var r := grid_rgba[i * 4 + 0] * (1.0 / 255.0)
			var g := grid_rgba[i * 4 + 1] * (1.0 / 255.0)
			var b := grid_rgba[i * 4 + 2] * (1.0 / 255.0)
			# Subtle saturation lift before contrast shaping
			var luma := 0.2126 * r + 0.7152 * g + 0.0722 * b
			r = clampf(luma + (r - luma) * 1.22, 0.0, 1.0)
			g = clampf(luma + (g - luma) * 1.22, 0.0, 1.0)
			b = clampf(luma + (b - luma) * 1.22, 0.0, 1.0)
			# Black-level noise gate + cinema contrast curve (~2.5):
			# dark scenes vanish to near-zero while bright scenes illuminate the hall smoothly
			r = maxf(0.0, (r - BLACK_TOE) * INV_TOE)
			g = maxf(0.0, (g - BLACK_TOE) * INV_TOE)
			b = maxf(0.0, (b - BLACK_TOE) * INV_TOE)
			r = pow(r, 2.5) if r > 0.0001 else 0.0
			g = pow(g, 2.5) if g > 0.0001 else 0.0
			b = pow(b, 2.5) if b > 0.0001 else 0.0

			var i3 := i * 3
			var pr := _bounce_smooth[i3 + 0]
			var pg := _bounce_smooth[i3 + 1]
			var pb := _bounce_smooth[i3 + 2]
			var nr := lerpf(pr, r, alpha_down if r < pr else alpha_up)
			var ng := lerpf(pg, g, alpha_down if g < pg else alpha_up)
			var nb := lerpf(pb, b, alpha_down if b < pb else alpha_up)
			if nr < 0.00005: nr = 0.0
			if ng < 0.00005: ng = 0.0
			if nb < 0.00005: nb = 0.0
			_bounce_smooth[i3 + 0] = nr
			_bounce_smooth[i3 + 1] = ng
			_bounce_smooth[i3 + 2] = nb
			rs += nr
			gs += ng
			bs += nb
	else:
		# No video loaded: gently decay to subtle idle screen glow
		for i in range(px_count):
			var i3 := i * 3
			var nr := lerpf(_bounce_smooth[i3 + 0], 0.006, alpha_up)
			var ng := lerpf(_bounce_smooth[i3 + 1], 0.008, alpha_up)
			var nb := lerpf(_bounce_smooth[i3 + 2], 0.014, alpha_up)
			_bounce_smooth[i3 + 0] = nr
			_bounce_smooth[i3 + 1] = ng
			_bounce_smooth[i3 + 2] = nb
			rs += nr
			gs += ng
			bs += nb

	# 2-pass spatial diffusion blur on 16x9 lightmap ONCE on CPU (144 px @ 30 Hz = ~0.03ms)
	# -> smooth, wide cinema wall bounce with 1 GPU texture fetch per pixel!
	for y in range(AMB_H):
		var ym := maxi(y - 1, 0)
		var yp := mini(y + 1, AMB_H - 1)
		for x in range(AMB_W):
			var xm := maxi(x - 1, 0)
			var xp := mini(x + 1, AMB_W - 1)
			var c0 := (y * AMB_W + x) * 3
			var cl := (y * AMB_W + xm) * 3
			var cr := (y * AMB_W + xp) * 3
			var cu := (ym * AMB_W + x) * 3
			var cd := (yp * AMB_W + x) * 3
			for ch in range(3):
				_bounce_tmp[c0 + ch] = (_bounce_smooth[c0 + ch] * 0.32
					+ (_bounce_smooth[cl + ch] + _bounce_smooth[cr + ch]
					+ _bounce_smooth[cu + ch] + _bounce_smooth[cd + ch]) * 0.17)

	for y in range(AMB_H):
		var ym := maxi(y - 1, 0)
		var yp := mini(y + 1, AMB_H - 1)
		for x in range(AMB_W):
			var xm := maxi(x - 1, 0)
			var xp := mini(x + 1, AMB_W - 1)
			var c0 := (y * AMB_W + x) * 3
			var cl := (y * AMB_W + xm) * 3
			var cr := (y * AMB_W + xp) * 3
			var cu := (ym * AMB_W + x) * 3
			var cd := (yp * AMB_W + x) * 3
			var vr := (_bounce_tmp[c0 + 0] * 0.32
				+ (_bounce_tmp[cl + 0] + _bounce_tmp[cr + 0]
				+ _bounce_tmp[cu + 0] + _bounce_tmp[cd + 0]) * 0.17)
			var vg := (_bounce_tmp[c0 + 1] * 0.32
				+ (_bounce_tmp[cl + 1] + _bounce_tmp[cr + 1]
				+ _bounce_tmp[cu + 1] + _bounce_tmp[cd + 1]) * 0.17)
			var vb := (_bounce_tmp[c0 + 2] * 0.32
				+ (_bounce_tmp[cl + 2] + _bounce_tmp[cr + 2]
				+ _bounce_tmp[cu + 2] + _bounce_tmp[cd + 2]) * 0.17)
			bounce_img.set_pixel(x, y, Color(vr, vg, vb, 1.0))

	bounce_tex.update(bounce_img)
	_screen_avg_col = Color(rs / px_count, gs / px_count, bs / px_count)

	for sm in _surface_mats:
		sm.set_shader_parameter("ambient_intensity", current_ambient_intensity)
		sm.set_shader_parameter("screen_avg_color", _screen_avg_col)

	if projector_lens_mat:
		# Strictly screen-driven (drops cleanly to 0 on black frames!)
		var scr_luma := 0.2126 * _screen_avg_col.r + 0.7152 * _screen_avg_col.g + 0.0722 * _screen_avg_col.b
		var beam_vis := clampf(pow(scr_luma * 4.5, 0.45), 0.0, 1.0)
		var norm_col := (_screen_avg_col / maxf(scr_luma, 0.001)).clamp(Color(0, 0, 0), Color(1.4, 1.4, 1.4)) if scr_luma > 0.0005 else Color(0, 0, 0)
		var base_c := norm_col.lerp(Color(0.75, 0.84, 1.0), 0.25) * beam_vis
		projector_lens_mat.albedo_color = base_c * clampf(0.55 + current_ambient_intensity * 0.55, 0.3, 1.35)
		if projector_beam_mat:
			var bc := base_c * clampf(0.85 + current_ambient_intensity * 0.65, 0.4, 1.8)
			projector_beam_mat.set_shader_parameter("beam_color", Vector3(bc.r, bc.g, bc.b))


func update_projector_beam_visibility(cam_fwd: Vector3, is_playing: bool, delta: float) -> void:
	if not projector_beam_mesh or not projector_beam_mat:
		return
	var scr_luma := 0.2126 * _screen_avg_col.r + 0.7152 * _screen_avg_col.g + 0.0722 * _screen_avg_col.b
	var look_back := smoothstep(-0.15, 0.45, cam_fwd.z)
	var play_mult := (1.0 if is_playing else 0.25) * smoothstep(0.0003, 0.012, scr_luma)
	var target_a := look_back * play_mult
	# Smooth fade in AND out (no abrupt pop when turning head!), while still culling to 0 GPU cost when facing screen
	_beam_alpha_smooth = lerpf(_beam_alpha_smooth, target_a, clampf(delta * 7.5, 0.0, 1.0))
	if _beam_alpha_smooth <= 0.002 and target_a <= 0.002:
		_beam_alpha_smooth = 0.0
		if projector_beam_mesh.visible:
			projector_beam_mesh.visible = false
		return
	if not projector_beam_mesh.visible:
		projector_beam_mesh.visible = true
	projector_beam_mat.set_shader_parameter("beam_alpha", _beam_alpha_smooth)


func get_seat_position(seat_idx: int) -> Vector3:
	var idx := clampi(seat_idx, 0, seat_presets.size() - 1)
	return seat_presets[idx]["pos"]
