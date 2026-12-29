// Gerstner-wave ocean. The same wave math lives in scripts/ocean.gd so that
// floating objects can sample the exact surface height on the CPU.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

const int WAVE_COUNT = 4;
const int WAKE_POINTS = 40;

// x, y: direction  z: steepness (0..1)  w: wavelength (m)
uniform vec4 waves[WAVE_COUNT];
// How far each wave has rolled by, in radians. Worked out on the CPU, where the
// clock keeps its precision however long a shared sea has been open.
uniform vec4 wave_phases;
uniform float wave_time = 0.0;
uniform float total_amplitude = 1.0;
// Foam trail behind a swimmer. xy: world xz  z: time dropped  w: strength
uniform vec4 wake[WAKE_POINTS];

// Raindrops: how many, 0..1, and their clock, which starts over after 1024 s.
uniform float rain = 0.0;
uniform float rain_clock = 0.0;

uniform vec4 deep_color : source_color = vec4(0.015, 0.09, 0.16, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.04, 0.32, 0.40, 1.0);
uniform vec4 foam_color : source_color = vec4(0.92, 0.96, 1.0, 1.0);

uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D foam_noise : filter_linear_mipmap, repeat_enable;
uniform float detail_strength = 0.14;
uniform float foam_threshold = 0.72;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_height;

vec3 gerstner(vec4 wave, vec2 p, float phase, inout vec3 tangent, inout vec3 binormal) {
	float steepness = wave.z;
	float wavelength = wave.w;
	float k = TAU / wavelength;
	vec2 d = normalize(wave.xy);
	float f = k * dot(d, p) - phase;
	float a = steepness / k;
	float s = steepness * sin(f);
	float co = steepness * cos(f);
	tangent += vec3(-d.x * d.x * s, d.x * co, -d.x * d.y * s);
	binormal += vec3(-d.x * d.y * s, d.y * co, -d.y * d.y * s);
	return vec3(d.x * a * cos(f), a * sin(f), d.y * a * cos(f));
}

void vertex() {
	// The ocean node is only ever translated, so world = local + origin.
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 tangent = vec3(1.0, 0.0, 0.0);
	vec3 binormal = vec3(0.0, 0.0, 1.0);
	vec3 offset = vec3(0.0);
	for (int i = 0; i < WAVE_COUNT; i++) {
		offset += gerstner(waves[i], world.xz, wave_phases[i], tangent, binormal);
	}
	VERTEX += offset;
	v_height = offset.y;
	v_world_pos = world + offset;
	v_world_normal = normalize(cross(binormal, tangent));
	NORMAL = v_world_normal;
}

// Foam blobs that widen and fade after the swimmer has passed.
float wake_foam(vec2 p) {
	float sum = 0.0;
	for (int i = 0; i < WAKE_POINTS; i++) {
		if (wake[i].w <= 0.0) {
			continue;
		}
		float age = max(wave_time - wake[i].z, 0.0);
		float radius = 0.2 + 0.14 * age;
		float fade = 0.45 * exp(-age / 1.3) * wake[i].w;
		sum += fade * smoothstep(radius, 0.0, distance(p, wake[i].xy));
	}
	return min(sum, 0.8);
}

vec3 hash3(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
}

// Slope of the rings that drops make, one at a time in every cell of a grid.
// z: the splash itself.
vec3 drop_rings(vec2 p, float cell_size, float seed) {
	vec2 grid = p / cell_size;
	vec2 cell = floor(grid);
	vec3 own = hash3(cell + seed);
	float beat = rain_clock * 1.25 + own.z * 64.0;  // 1280 beats fit the clock
	float age = fract(beat);
	// Elsewhere in the cell every time, and not every time.
	vec3 now = hash3(cell + seed + mod(floor(beat), 64.0) * 7.0);
	if (now.z > rain) {
		return vec3(0.0);
	}
	vec2 off = (grid - cell - (0.3 + 0.4 * now.xy)) * cell_size;
	float away = length(off);
	float front = age * cell_size * 0.30;
	float wave = (away - front) / (cell_size * 0.05);
	float ring = sin(wave * 2.2) * exp(-wave * wave * 0.5) * (1.0 - age) * (1.0 - age);
	float splash = smoothstep(0.014, 0.004, away) * smoothstep(0.14, 0.0, age);
	return vec3(off / max(away, 1e-4) * ring, splash);
}

void fragment() {
	vec3 n = normalize(v_world_normal);

	vec2 uv1 = v_world_pos.xz * 0.07 + vec2(wave_time * 0.020, wave_time * 0.012);
	vec2 uv2 = v_world_pos.xz * 0.13 - vec2(wave_time * 0.016, -wave_time * 0.021);
	vec2 na = texture(normal_a, uv1).xy * 2.0 - 1.0;
	vec2 nb = texture(normal_b, uv2).xy * 2.0 - 1.0;
	vec2 detail = (na + nb) * detail_strength;
	float splash = 0.0;
	if (rain > 0.0) {
		// Further away the rings melt into a dull shimmer.
		float near = smoothstep(14.0, 4.0, distance(CAMERA_POSITION_WORLD, v_world_pos));
		if (near > 0.0) {
			vec3 rings = drop_rings(v_world_pos.xz, 0.26, 0.0);
			rings += drop_rings(v_world_pos.xz + 0.11, 0.19, 91.0);
			rings += drop_rings(v_world_pos.zx - 0.07, 0.34, 47.0);
			detail += rings.xy * 0.5 * near;
			splash = min(rings.z, 1.0) * near * 0.7;
		}
	}
	n = normalize(n + vec3(detail.x, 0.0, detail.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float facing = clamp(dot(n, to_cam), 0.0, 1.0);

	// Normalised crest height 0 (trough) .. 1 (crest).
	float h = clamp(v_height / max(total_amplitude, 0.001) * 0.5 + 0.5, 0.0, 1.0);
	vec3 water = mix(deep_color.rgb, shallow_color.rgb, h * 0.7 + (1.0 - facing) * 0.15);

	float foam_mask = texture(foam_noise, v_world_pos.xz * 0.18 + vec2(wave_time * 0.03)).r;
	float foam = smoothstep(foam_threshold, 1.0, h) * smoothstep(0.35, 0.75, foam_mask);
	float wake_mask = texture(foam_noise, v_world_pos.xz * 0.9).r;
	foam = max(foam, wake_foam(v_world_pos.xz) * smoothstep(0.3, 0.7, wake_mask));

	foam = max(foam, splash);

	ALBEDO = mix(water, foam_color.rgb, foam);
	ROUGHNESS = mix(0.05 + 0.17 * rain, 0.7, foam);
	SPECULAR = 0.5;
	METALLIC = 0.0;
}
