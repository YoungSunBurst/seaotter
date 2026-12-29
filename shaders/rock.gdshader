// Bare volcanic rock in the sea: layered cliffs, streaks left by sea birds,
// thin grass where it is not too steep, a dark wet foot and surf around it.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 rock_light : source_color = vec3(0.47, 0.42, 0.36);
uniform vec3 rock_dark : source_color = vec3(0.20, 0.18, 0.165);
uniform vec3 grass_color : source_color = vec3(0.27, 0.33, 0.16);
uniform vec3 bird_color : source_color = vec3(0.80, 0.79, 0.74);
uniform vec3 haze_color : source_color = vec3(0.68, 0.80, 0.90);
// 1 = lost in the haze.
uniform float haze = 0.0;

varying vec3 v_at;
varying vec3 v_out;

void vertex() {
	v_at = VERTEX;
	v_out = NORMAL;
}

// The noise laid on from all three sides, so cliffs are not smeared.
float rough(vec3 p, vec3 weights) {
	return texture(grain, p.zy).r * weights.x
		+ texture(grain, p.xz).r * weights.y
		+ texture(grain, p.xy).r * weights.z;
}

void fragment() {
	vec3 n = normalize(v_out);
	vec3 weights = pow(abs(n), vec3(4.0));
	weights /= weights.x + weights.y + weights.z;
	float broad = rough(v_at * 0.045, weights);
	float fine = rough(v_at * 0.31, weights);
	float bump = broad * 2.2 + fine * 0.55;

	// Bumps from how the noise changes across the screen.
	vec3 px = dFdx(v_at);
	vec3 py = dFdy(v_at);
	vec3 rx = cross(py, n);
	vec3 ry = cross(n, px);
	float area = dot(px, rx);
	vec3 slope = sign(area) * (dFdx(bump) * rx + dFdy(bump) * ry);
	vec3 bumpy = normalize(abs(area) * n - slope * 0.45 + n * 1e-9);
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(bumpy, 0.0)).xyz);

	float layers = 0.5 + 0.5 * sin(v_at.y * 5.5 + broad * 16.0);
	float light = clamp(0.15 + 0.75 * broad + 0.35 * (fine - 0.5) + 0.22 * layers, 0.0, 1.0);
	vec3 color = mix(rock_dark, rock_light, light) * mix(0.72, 1.1, fine);

	float flatness = smoothstep(0.50, 0.78, n.y);
	float grass = flatness * smoothstep(2.6, 4.8, v_at.y + 3.0 * (broad - 0.5));
	color = mix(color, grass_color * mix(0.6, 1.25, fine), grass * 0.85);
	// Below the ledges where birds sit.
	float streaks = texture(grain, vec2((v_at.x + v_at.z) * 0.075, v_at.y * 0.03 + broad * 0.25)).r;
	float birds = smoothstep(0.56, 0.74, streaks) * smoothstep(0.42, 0.62, broad) * (1.0 - flatness) * smoothstep(1.6, 3.5, v_at.y);
	color = mix(color, bird_color, birds * 0.55);

	float wet = 1.0 - smoothstep(0.35, 1.15, v_at.y + 0.8 * (broad - 0.5));
	color *= mix(1.0, 0.42, wet);
	float surf = texture(grain, v_at.xz * 0.12 + vec2(TIME * 0.02, -TIME * 0.015)).r;
	float reach_up = 0.22 + 0.22 * sin(TIME * 1.1 + broad * 9.0) + 0.7 * (surf - 0.5);
	float foam = 1.0 - smoothstep(reach_up - 0.05, reach_up + 0.22, v_at.y);
	color = mix(color, vec3(0.90, 0.95, 0.98), foam * smoothstep(0.36, 0.56, surf) * 0.9);

	ALBEDO = color * (1.0 - haze);
	EMISSION = haze_color * haze;
	ROUGHNESS = mix(0.92, 0.35, wet);
	SPECULAR = 0.35 * (1.0 - haze);
}
