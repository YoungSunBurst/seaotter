// Snowflakes drifting through a box around the camera; see scripts/weather.gd.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 box = vec3(14.0, 8.0, 14.0);
// Seconds, starting over at CLOCK. Every movement below fits into that a whole
// number of times, so nothing jumps then.
uniform float clock;
uniform vec2 wind;
global uniform vec4 falling_light : source_color;

const float CLOCK = 1024.0;

varying float v_alpha;

float whole(float per_second, float size) {
	return round(per_second * CLOCK / size) * size / CLOCK;
}

void vertex() {
	float own = INSTANCE_CUSTOM.w;
	float other = fract(own * 37.0);
	vec3 drift = vec3(
		whole(wind.x * mix(0.7, 1.2, other), box.x),
		-whole(mix(0.7, 1.3, own), box.y),
		whole(wind.y * mix(0.7, 1.2, other), box.z)
	);
	float turn = TAU * (whole(mix(0.15, 0.4, other), 1.0) * clock + own * 10.0);
	vec3 sway = vec3(sin(turn), 0.25 * sin(turn * 2.0), cos(turn)) * mix(0.05, 0.16, own);
	vec3 at = INSTANCE_CUSTOM.xyz * box + fract(drift / box * clock) * box + sway;
	vec3 from_camera = mod(at - CAMERA_POSITION_WORLD, box) - box * 0.5;
	float away = length(from_camera);
	float size = mix(0.016, 0.034, other * other);
	float pixel = 2.0 * away / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float drawn = max(size, pixel * 2.2);
	vec3 right = vec3(VIEW_MATRIX[0][0], VIEW_MATRIX[1][0], VIEW_MATRIX[2][0]);
	vec3 up = vec3(VIEW_MATRIX[0][1], VIEW_MATRIX[1][1], VIEW_MATRIX[2][1]);
	vec3 world = CAMERA_POSITION_WORLD + from_camera + (right * VERTEX.x + up * VERTEX.y) * drawn;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	v_alpha = 0.95 * size * size / (drawn * drawn);
	v_alpha = sqrt(v_alpha) * smoothstep(0.4, 1.1, away) * smoothstep(box.x * 0.5, box.x * 0.35, away);
}

void fragment() {
	ALBEDO = falling_light.rgb;
	ALPHA = v_alpha * smoothstep(1.0, 0.35, length(UV * 2.0 - 1.0));
}
