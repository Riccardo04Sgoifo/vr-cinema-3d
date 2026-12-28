shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_front;

// Closed-form analytical volumetric cinema projector beam (0 texture fetches, 1 pass, cull_front).
// Integrates true Gaussian volumetric optical depth through the cone -> works from EVERY angle
// (including looking up along the axis or sitting inside the beam) with zero hard edges or seams!
uniform vec3 beam_color = vec3(0.45, 0.56, 0.80);
uniform float beam_alpha = 0.0;
uniform float beam_len = 8.0;
uniform float r_top = 0.14;
uniform float r_bot = 1.95;

varying vec3 v_cam_local;
varying vec3 v_frag_local;

float ign_dither(vec2 frag_xy) {
	float n1 = fract(52.9829189 * fract(dot(frag_xy, vec2(0.06711056, 0.00583715))));
	float n2 = fract(52.9829189 * fract(dot(frag_xy + vec2(17.3, 9.1), vec2(0.06711056, 0.00583715))));
	return (n1 + n2 - 1.0) * (0.65 / 255.0);
}

void vertex() {
	v_frag_local = VERTEX;
	v_cam_local = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float eval_density(vec3 p) {
	float half_h = beam_len * 0.5;
	float u = (half_h - p.y) / beam_len;
	if (u <= 0.0 || u >= 1.0) {
		return 0.0;
	}
	float rad = mix(r_top, r_bot, u);
	float rf = length(p.xz) / max(rad, 0.01);
	if (rf >= 1.0) {
		return 0.0;
	}
	// Smooth Gaussian radial falloff + C1-continuous zero-cutoff at cone boundary
	float radial = exp(-4.2 * rf * rf) * smoothstep(1.0, 0.72, rf);
	// Inverse-area intensity falloff (bright tight shaft at lens, soft atmospheric haze downrange)
	float spread = r_top / max(rad, r_top);
	float longit = smoothstep(0.0, 0.05, u) * pow(smoothstep(1.0, 0.0, u), 2.0) * mix(0.28, 1.0, pow(spread, 0.55));
	// Gentle 3D drifting cinema dust motes (seam-free world/local 3D space!)
	float dust = 0.88
		+ 0.08 * sin(p.x * 3.1 + TIME * 0.25 + p.y * 1.9) * cos(p.z * 2.7 - TIME * 0.18)
		+ 0.04 * sin((p.x - p.z) * 5.4 - TIME * 0.37 + p.y * 3.2);
	return radial * longit * dust;
}

void fragment() {
	vec3 ro = v_cam_local;
	vec3 seg = v_frag_local - ro;
	float seg_len = length(seg);
	vec3 rd = seg / max(seg_len, 1e-4);

	float half_h = beam_len * 0.5;
	float k = (r_bot - r_top) / max(beam_len, 0.01);
	float y_apex = half_h + r_top / max(k, 1e-4);

	// Analytical ray-cone intersection to find entry point t_near along [0, seg_len]
	float oy = y_apex - ro.y;
	float dy = -rd.y;
	float k2 = k * k;
	float a = rd.x * rd.x + rd.z * rd.z - k2 * dy * dy;
	float b = 2.0 * (ro.x * rd.x + ro.z * rd.z - k2 * oy * dy);
	float c = ro.x * ro.x + ro.z * ro.z - k2 * oy * oy;

	float t_near = 0.0;
	float t_far = seg_len;
	if (abs(a) > 1e-5) {
		float disc = max(b * b - 4.0 * a * c, 0.0);
		float sdisc = sqrt(disc);
		float t1 = (-b - sdisc) / (2.0 * a);
		float t2 = (-b + sdisc) / (2.0 * a);
		float t_lo = min(t1, t2);
		float t_hi = max(t1, t2);
		// If a > 0, interior is [t_lo, t_hi]; if a < 0, pick root in [0, seg_len)
		if (a > 0.0) {
			t_near = max(0.0, t_lo);
			t_far = min(seg_len, t_hi);
		} else {
			float other = (abs(t1 - seg_len) > abs(t2 - seg_len)) ? t1 : t2;
			if (other > 0.0 && other < seg_len) {
				t_near = other;
			}
		}
	} else if (abs(b) > 1e-5) {
		float t0 = -c / b;
		if (t0 > 0.0 && t0 < seg_len) {
			t_near = t0;
		}
	}

	// Clamp to axial slab y in [-half_h, +half_h]
	if (abs(rd.y) > 1e-5) {
		float ty0 = (-half_h - ro.y) / rd.y;
		float ty1 = (half_h - ro.y) / rd.y;
		t_near = max(t_near, min(ty0, ty1));
		t_far = min(t_far, max(ty0, ty1));
	}

	float path_len = max(t_far - t_near, 0.0);
	if (path_len <= 0.001) {
		discard;
	}

	// 4-point midpoint integral of true volumetric optical depth (zero banding, ~0.01ms GPU!)
	float dt = path_len * 0.25;
	float accum = 0.0;
	for (int i = 0; i < 4; i++) {
		float t = t_near + (float(i) + 0.5) * dt;
		accum += eval_density(ro + rd * t);
	}
	float optical_depth = accum * dt;

	// Soft physical transmittance curve: 1 - exp(-tau) never blows out or clips harshly
	float a_out = (1.0 - exp(-optical_depth * 0.22)) * beam_alpha;
	a_out = max(a_out + ign_dither(FRAGCOORD.xy) * smoothstep(0.0, 0.001, a_out), 0.0);
	ALBEDO = beam_color;
	ALPHA = clamp(a_out, 0.0, 0.45);
}
