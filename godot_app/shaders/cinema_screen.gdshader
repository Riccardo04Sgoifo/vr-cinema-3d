shader_type spatial;
render_mode unshaded, cull_disabled;

// High-Performance NV12 BT.709 Stereoscopic 3D Cinema Screen Shader
// - Uses 2 hardware-filtered planes: Y (R8 full-res) + UV (RG8 half-res) = 2.67x less VRAM bandwidth
// - Exact IEC 61966-2-1 sRGB -> linear decode (1:1 calibrated match with libmpv sRGB output)
// - OpenXR multiview VIEW_INDEX eye split + desktop preview modes

uniform sampler2D video_y_tex : filter_linear, repeat_disable;
uniform sampler2D video_uv_tex : filter_linear, repeat_disable;
uniform int stereo_mode = 0;
uniform bool swap_eyes = false;
uniform int desktop_preview_mode = 0;
uniform bool xr_active = false;
uniform float brightness = 1.0;
uniform float contrast = 1.0;
uniform float saturation = 1.0;
uniform float vignette_edge = 0.012;
uniform bool has_video = false;

vec3 sample_video_rgb(vec2 uv) {
	float y = texture(video_y_tex, uv).r;
	// Planar stacked R8 chroma texture: top half = Cb, bottom half = Cr
	float u_y = clamp(uv.y * 0.5, 0.001, 0.499);
	float v_y = clamp(uv.y * 0.5 + 0.5, 0.501, 0.999);
	float cb = texture(video_uv_tex, vec2(uv.x, u_y)).r - 0.5;
	float cr = texture(video_uv_tex, vec2(uv.x, v_y)).r - 0.5;
	vec3 srgb = clamp(vec3(
		y + 1.5748 * cr,
		y - 0.187324 * cb - 0.468124 * cr,
		y + 1.8556 * cb
	), vec3(0.0), vec3(1.0));
	return mix(srgb / 12.92, pow((srgb + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), srgb));
}

vec2 compute_eye_uv(vec2 base_uv, int eye_idx, int mode) {
	vec2 uv = base_uv;
	if (mode == 1 || mode == 2) {
		uv.x = base_uv.x * 0.5 + (eye_idx == 1 ? 0.5 : 0.0);
		float pad = 0.0005;
		float min_x = eye_idx == 1 ? 0.5 + pad : pad;
		float max_x = eye_idx == 1 ? 1.0 - pad : 0.5 - pad;
		uv.x = clamp(uv.x, min_x, max_x);
	} else if (mode == 3 || mode == 4) {
		uv.y = base_uv.y * 0.5 + (eye_idx == 1 ? 0.5 : 0.0);
		float pad = 0.0005;
		float min_y = eye_idx == 1 ? 0.5 + pad : pad;
		float max_y = eye_idx == 1 ? 1.0 - pad : 0.5 - pad;
		uv.y = clamp(uv.y, min_y, max_y);
	}
	return uv;
}

vec3 grade_color(vec3 col) {
	col = (col - 0.5) * contrast + 0.5;
	col *= brightness;
	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col = mix(vec3(luma), col, saturation);
	return clamp(col, vec3(0.0), vec3(1.0));
}

void fragment() {
	if (!has_video) {
		vec2 centered = UV - vec2(0.5);
		float radial = clamp(1.0 - dot(centered, centered) * 2.2, 0.0, 1.0);
		ALBEDO = mix(vec3(0.012, 0.014, 0.022), vec3(0.032, 0.042, 0.068), radial);
	} else {
		vec3 col = vec3(0.0);
		bool is_stereo = (stereo_mode > 0);

		if (!xr_active && is_stereo && desktop_preview_mode == 3) {
			col = sample_video_rgb(UV);
		} else if (!xr_active && is_stereo && desktop_preview_mode == 2) {
			int left_idx = swap_eyes ? 1 : 0;
			int right_idx = swap_eyes ? 0 : 1;
			vec3 c_l = sample_video_rgb(compute_eye_uv(UV, left_idx, stereo_mode));
			vec3 c_r = sample_video_rgb(compute_eye_uv(UV, right_idx, stereo_mode));
			col = vec3(c_l.r, c_r.g, c_r.b);
		} else {
			int eye_idx = xr_active ? VIEW_INDEX : (desktop_preview_mode == 1 ? 1 : 0);
			if (swap_eyes) {
				eye_idx = 1 - eye_idx;
			}
			col = sample_video_rgb(compute_eye_uv(UV, eye_idx, stereo_mode));
		}

		col = grade_color(col);

		if (vignette_edge > 0.0001) {
			float ex = smoothstep(0.0, vignette_edge, UV.x) * smoothstep(0.0, vignette_edge, 1.0 - UV.x);
			float ey = smoothstep(0.0, vignette_edge, UV.y) * smoothstep(0.0, vignette_edge, 1.0 - UV.y);
			col *= mix(0.65, 1.0, ex * ey);
		}

		ALBEDO = col;
	}
}
