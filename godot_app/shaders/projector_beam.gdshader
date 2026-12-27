shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

// Ultra-lightweight volumetric cinema projector beam (only visible when turning back toward booth!)
uniform vec3 beam_color = vec3(0.45, 0.56, 0.80);
uniform float beam_alpha = 0.0;

void fragment() {
	// UV.y = 0 at projector lens, 1 at far end (~5.6m into auditorium)
	float dist_fade = smoothstep(0.0, 0.05, UV.y) * pow(clamp(1.0 - UV.y, 0.0, 1.0), 1.85);
	// Soft volumetric edge falloff so cone silhouette is completely smooth
	float edge = pow(clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 1.65);
	// Subtle floating cinema dust motes in the beam
	float dust = 0.86
		+ 0.09 * sin(UV.x * 44.0 + TIME * 0.35 + UV.y * 12.0) * sin(UV.y * 28.0 - TIME * 0.22)
		+ 0.05 * sin(UV.x * 91.0 - TIME * 0.50);
	float a = dist_fade * edge * dust * beam_alpha * 0.30;
	ALBEDO = beam_color * a;
	ALPHA = clamp(a, 0.0, 0.55);
}
