shader_type spatial;
render_mode unshaded, cull_back;

// Ring-free analytic rectangular screen area-light projection + multi-bounce radiosity shader.
// Replaces ALL OmniLight3Ds for:
//   - Zero concentric quantization rings (triangular IGN dithering + continuous analytic falloff)
//   - Automatic adaptation to any screen width (8–20.5m) & aspect ratio (16:9 / 2.39:1 / etc.)
//   - Smooth warm intermission lighting (zero front side lights!)
//   - Ultra-fast single-pass VR fragment shading

uniform sampler2D screen_bounce_tex : filter_linear, repeat_disable;
uniform sampler2D fabric_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D carpet_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D acoustic_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 screen_center = vec3(0.0, 4.55, -9.6);
uniform vec2 screen_half_size = vec2(7.5, 3.55);
uniform float screen_curve_sag = 0.35;
uniform float ambient_intensity = 1.15;
uniform vec3 screen_avg_color = vec3(0.14, 0.17, 0.24);
uniform float house_level = 0.72;
uniform float room_half_w = 12.0;
uniform float room_height = 11.4;
uniform vec3 overhead_light_pos = vec3(0.0, 9.6, 2.5);
uniform vec2 sconce_z_pair = vec2(2.0, 8.2);

// Per-material parameters
uniform vec3 base_albedo : source_color = vec3(0.09, 0.095, 0.115);
uniform float roughness_val = 0.85;
uniform float rim_strength = 0.18;
uniform int grain_mode = 0; // 0=acoustic, 1=walnut, 2=rough fabric chair, 3=carpet, 4=brass, 5=pleated curtain

varying vec3 v_world_pos;
varying vec3 v_world_norm;
varying vec2 v_uv;
varying vec3 v_vert_color;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_uv = UV;
	v_vert_color = COLOR.rgb;
}

// Fast interleaved gradient noise for 100% ring-free dark gradients
float ign_dither(vec2 frag_xy) {
	float n1 = fract(52.9829189 * fract(dot(frag_xy, vec2(0.06711056, 0.00583715))));
	float n2 = fract(52.9829189 * fract(dot(frag_xy + vec2(17.3, 9.1), vec2(0.06711056, 0.00583715))));
	return (n1 + n2 - 1.0) * (1.15 / 255.0);
}

vec3 sample_bounce_smooth(vec2 uv) {
	// Pre-blurred 16x9 bounce lightmap (CPU-blurred at 24 Hz) -> 1 GPU tap instead of 5 per pixel!
	return texture(screen_bounce_tex, clamp(uv, vec2(0.03), vec2(0.97))).rgb;
}

void fragment() {
	vec3 wp = v_world_pos;
	vec3 n = normalize(v_world_norm);
	vec3 v = normalize(CAMERA_POSITION_WORLD - wp);

	// 1. Subtle procedural + single-tap mipmapped textures for realistic roughness!
	vec3 alb = base_albedo;
	float cloth_h = 0.5;
	if (grain_mode == 0) {
		// Rough acoustic fabric wall & matte textured ceiling (single mipmapped tap!)
		vec3 ac = texture(acoustic_tex, v_uv * 0.85).rgb;
		vec2 bump = (ac.rg * 2.0 - 1.0) * 0.30;
		vec3 up_ref = abs(n.y) < 0.92 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
		vec3 t_vec = normalize(cross(up_ref, n));
		vec3 b_vec = cross(n, t_vec);
		n = normalize(n + t_vec * bump.x + b_vec * bump.y);
		alb *= mix(0.84, 1.16, ac.b);
	} else if (grain_mode == 1) {
		// Walnut timber grain
		float g = sin(wp.y * 16.0 + sin(wp.z * 3.5 + wp.x * 2.2) * 1.4) * 0.08;
		alb *= (0.96 + g);
	} else if (grain_mode == 2) {
		// Ultra-fast single-tap mipmapped rough wool/velour upholstery texture + tangent bump
		vec3 fab = texture(fabric_tex, v_uv * 5.2).rgb;
		cloth_h = fab.b;
		float cloth_mask = smoothstep(0.32, 0.55, v_vert_color.r);
		vec2 bump = (fab.rg * 2.0 - 1.0) * (0.42 * cloth_mask);
		vec3 up_ref = abs(n.y) < 0.92 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
		vec3 t_vec = normalize(cross(up_ref, n));
		vec3 b_vec = cross(n, t_vec);
		n = normalize(n + t_vec * bump.x + b_vec * bump.y);
		alb *= mix(1.0, mix(0.80, 1.16, cloth_h), cloth_mask);
		alb *= v_vert_color;
	} else if (grain_mode == 3) {
		// Woven plush cinema carpet with subtle geometric pattern & pile bump
		vec3 cp = texture(carpet_tex, v_uv * 0.95).rgb;
		vec2 bump = (cp.rg * 2.0 - 1.0) * 0.34;
		vec3 up_ref = abs(n.y) < 0.92 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
		vec3 t_vec = normalize(cross(up_ref, n));
		vec3 b_vec = cross(n, t_vec);
		n = normalize(n + t_vec * bump.x + b_vec * bump.y);
		alb *= mix(0.76, 1.24, cp.b);
	} else if (grain_mode == 5) {
		// Vertical pleated velvet proscenium curtain
		float fold = sin(UV.x * 6.2831853 * 13.0) * 0.5 + 0.5;
		float fold2 = sin(UV.x * 6.2831853 * 26.0 + 0.7) * 0.12;
		float h = clamp(fold + fold2, 0.0, 1.0);
		alb *= mix(0.42, 1.38, h);
		float slope = cos(UV.x * 6.2831853 * 13.0) * 0.32;
		n = normalize(n + normalize((MODEL_MATRIX * vec4(TANGENT, 0.0)).xyz) * slope);
	}

	// 2. Analytic rectangular screen area-light projection
	vec2 rel_xy = wp.xy - screen_center.xy;
	vec2 clamped_xy = clamp(rel_xy, -screen_half_size, screen_half_size);
	float nx = clamp(clamped_xy.x / max(screen_half_size.x, 0.1), -1.0, 1.0);
	vec3 screen_pt = vec3(
		screen_center.x + clamped_xy.x,
		screen_center.y + clamped_xy.y,
		screen_center.z + nx * nx * screen_curve_sag
	);

	vec3 to_scr = screen_pt - wp;
	float dist2 = dot(to_scr, to_scr);
	float dist = sqrt(max(dist2, 0.001));
	vec3 l_scr = to_scr / dist;

	// UV mapped to the closest spot on the active screen rectangle (Y=0 top, Y=1 bottom)
	vec2 s_uv = vec2(
		(clamped_xy.x / max(screen_half_size.x, 0.1)) * 0.5 + 0.5,
		0.5 - (clamped_xy.y / max(screen_half_size.y, 0.1)) * 0.5
	);
	vec3 local_col = sample_bounce_smooth(s_uv);
	// Blend toward global screen average with distance (exact physical area-light blur!)
	float blur_mix = clamp((dist - 1.5) / 14.0, 0.0, 0.68);
	vec3 scr_col = mix(local_col, screen_avg_color, blur_mix);

	// Smooth rectangular emitter falloff scaled by active screen area
	float area_factor = clamp((screen_half_size.x * screen_half_size.y) / 22.0, 0.55, 1.85);
	float atten = area_factor / (1.0 + dist2 * 0.026);

	// Only emit forward from the screen face (+Z)
	float forward_lobe = smoothstep(-0.35, 0.65, (wp.z - screen_pt.z) / max(dist, 0.5));
	float ndl = max(dot(n, l_scr), 0.0);
	// Tight wrapped diffuse so dark scenes stay authentically dark
	float wrapped_diff = ndl * 0.94 + 0.06;

	// High-contrast indirect room bounce: gated off on dark scenes, opens up on bright scenes
	float avg_luma = dot(screen_avg_color, vec3(0.2126, 0.7152, 0.0722));
	float indirect_gate = smoothstep(0.008, 0.22, avg_luma);
	float room_depth_fade = clamp(1.0 - max(wp.z - screen_center.z, 0.0) / 28.0, 0.25, 1.0);
	vec3 screen_radiosity =
		scr_col * atten * wrapped_diff * (0.36 + 0.64 * forward_lobe) * 0.95 +
		screen_avg_color * (0.14 * indirect_gate) * area_factor * room_depth_fade * (0.40 + 0.60 * clamp(n.y * 0.5 + 0.5, 0.0, 1.0));

	// Soft Fresnel velvet/wood rim sheen from screen light (zero glossy plastic spec on rough cloth!)
	float ndotv = clamp(dot(n, v), 0.0, 1.0);
	float fresnel = (grain_mode == 2)
		? pow(1.0 - ndotv, 3.6) * mix(0.35, 1.0, cloth_h)
		: pow(1.0 - ndotv, 2.8);
	vec3 h_vec = normalize(l_scr + v);
	float spec_pow = mix(38.0, 6.0, clamp(roughness_val, 0.0, 1.0));
	float spec = (grain_mode == 2) ? 0.0 : pow(max(dot(n, h_vec), 0.0), spec_pow) * (1.0 - roughness_val) * 0.45;
	float scr_luma = dot(scr_col, vec3(0.2126, 0.7152, 0.0722));
	vec3 total_light = screen_radiosity * ambient_intensity;
	vec3 spec_tint = mix(scr_col, vec3(scr_luma), 0.15) * spec * atten * ambient_intensity;

	// 3. Ring-free warm intermission house lighting (zero front side lights!)
	if (house_level > 0.005) {
		vec3 warm_main = vec3(1.0, 0.80, 0.52);
		vec3 warm_cove = vec3(1.0, 0.86, 0.66);

		// Overhead soft auditorium wash centered over the seating bowl
		vec3 ov_pos = overhead_light_pos;
		vec3 ov_v = ov_pos - wp;
		float ov_d2 = dot(ov_v, ov_v);
		vec3 ov_l = ov_v * inversesqrt(max(ov_d2, 0.01));
		float ov_nd = max(dot(n, ov_l), 0.0) * 0.68 + 0.32;
		float ov_att = 1.0 / (1.0 + ov_d2 * 0.010);
		total_light += warm_cove * ov_att * ov_nd * 0.95 * house_level;

		// Soft curtain grazing wash from mid-front (keeps proscenium drapes rich on pause)
		vec3 cg_pos = vec3(0.0, min(room_height - 2.0, screen_center.y + 2.4), screen_center.z + 3.8);
		vec3 cg_v = cg_pos - wp;
		float cg_d2 = dot(cg_v, cg_v);
		vec3 cg_l = cg_v * inversesqrt(max(cg_d2, 0.01));
		float cg_nd = max(dot(n, cg_l), 0.0) * 0.72 + 0.28;
		float cg_att = 1.0 / (1.0 + cg_d2 * 0.020);
		total_light += warm_main * cg_att * cg_nd * 0.58 * house_level;

		// Mid & Rear side sconce glow ONLY (zero front side lights!)
		for (int s = 0; s < 2; s++) {
			float sx = (s == 0 ? -1.0 : 1.0) * (room_half_w - 0.85);
			for (int k = 0; k < 2; k++) {
				float sz = (k == 0) ? sconce_z_pair.x : sconce_z_pair.y;
				vec3 sp = vec3(sx, min(room_height * 0.42, 4.2), sz);
				vec3 sv = sp - wp;
				float sd2 = dot(sv, sv);
				vec3 sl = sv * inversesqrt(max(sd2, 0.01));
				float snd = max(dot(n, sl), 0.0) * 0.75 + 0.25;
				float satt = 1.0 / (1.0 + sd2 * 0.026);
				total_light += warm_main * satt * snd * 0.52 * house_level;
			}
		}

		// Warm intermission indirect fill + subtle intermission floor (drops to 0 during playback)
		total_light += vec3(0.294, 0.235, 0.180) * house_level;
		spec_tint += warm_main * spec * 0.35 * house_level;
	}

	// Minimum localized glow from the small mid/rear side sconces during playback ONLY.
	// Front of auditorium stays pitch black (front_mask == 0 near screen/curtains/front rows).
	// Single nearest-sconce evaluation (~6 ALU ops, smoothly hands off as house_level fades to 0).
	float side_min_w = (1.0 - smoothstep(0.0, 0.20, house_level))
		* smoothstep(screen_center.z + 4.5, screen_center.z + 9.0, wp.z);
	if (side_min_w > 0.001) {
		float sx = (wp.x < 0.0 ? -1.0 : 1.0) * (room_half_w - 0.85);
		float sz = abs(wp.z - sconce_z_pair.x) < abs(wp.z - sconce_z_pair.y) ? sconce_z_pair.x : sconce_z_pair.y;
		vec3 sp = vec3(sx, min(room_height * 0.42, 4.2), sz);
		vec3 sv = sp - wp;
		float sd2 = dot(sv, sv);
		vec3 sl = sv * inversesqrt(max(sd2, 0.01));
		float snd = max(dot(n, sl), 0.0) * 0.78 + 0.22;
		float satt = 1.0 / (1.0 + sd2 * 0.14);
		total_light += vec3(1.0, 0.72, 0.38) * satt * snd * (0.14 * side_min_w);
	}

	// Soft velvet/brass fresnel rim
	vec3 rim = total_light * fresnel * rim_strength * (grain_mode == 4 ? 1.6 : 1.0);
	vec3 col = alb * total_light + spec_tint + rim;

	// Triangular IGN dithering removes 8-bit contour rings; gated off on pure black (#000000)
	float col_lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col += vec3(ign_dither(FRAGCOORD.xy)) * smoothstep(0.0, 0.0004, col_lum);

	ALBEDO = clamp(col, vec3(0.0), vec3(1.0));
}
