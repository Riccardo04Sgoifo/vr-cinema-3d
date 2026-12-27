shader_type spatial;
render_mode cull_back;

uniform vec3 base_color : source_color = vec3(0.085, 0.018, 0.024);
uniform vec3 sheen_color : source_color = vec3(0.26, 0.055, 0.072);
uniform float pleat_frequency = 26.0;
uniform float pleat_depth = 0.38;
uniform float roughness_val = 0.88;

void fragment() {
	float fold = sin(UV.x * 6.2831853 * pleat_frequency);
	float fold2 = sin(UV.x * 6.2831853 * pleat_frequency * 2.0 + 0.7) * 0.18;
	float h = (fold + fold2) * 0.5 + 0.5;

	// Velvet fresnel sheen picks up dynamic screen ambient glow beautifully
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.6);

	vec3 col = mix(base_color * (0.45 + 0.55 * h), sheen_color, fresnel * (0.35 + 0.65 * h));
	ALBEDO = col;
	ROUGHNESS = roughness_val;
	METALLIC = 0.0;
	SPECULAR = 0.18;

	// Perturb normal horizontally along curtain pleats
	float slope = cos(UV.x * 6.2831853 * pleat_frequency) * pleat_depth;
	NORMAL = normalize(NORMAL + TANGENT * slope);
}
