// Streaks of rain in a box around the camera; scripts/weather.gd moves them.
// A drop that leaves the box on one side comes in on the other, and stays put
// in the world while the camera turns or swims.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 box = vec3(18.0, 9.0, 18.0);
// How far all drops have come, within the box.
uniform vec3 fallen;
uniform vec3 velocity = vec3(0.0, -8.5, 0.0);
global uniform vec4 falling_light : source_color;

const float SHUTTER = 0.028;  // seconds that one streak shows
const float WIDTH = 0.0035;

varying float v_alpha;

void vertex() {
	vec3 from_camera = mod(INSTANCE_CUSTOM.xyz * box + fallen - CAMERA_POSITION_WORLD, box) - box * 0.5;
	float away = length(from_camera);
	vec3 streak = velocity * SHUTTER * mix(0.7, 1.3, INSTANCE_CUSTOM.w);
	vec3 side = normalize(cross(streak, from_camera) + vec3(1e-5));
	// Never thinner than a pixel, only fainter.
	float pixel = 2.0 * away / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float width = max(WIDTH, pixel * 1.2);
	vec3 world = CAMERA_POSITION_WORLD + from_camera + streak * VERTEX.y + side * VERTEX.x * width;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	v_alpha = 0.42 * min(WIDTH / width * 1.6, 1.0);
	v_alpha *= smoothstep(0.5, 1.4, away) * smoothstep(box.x * 0.5, box.x * 0.33, away);
}

void fragment() {
	ALBEDO = falling_light.rgb;
	// Faint ends and edges.
	float along = 1.0 - abs(UV.y * 2.0 - 1.0);
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	ALPHA = v_alpha * smoothstep(0.0, 0.6, along) * smoothstep(0.0, 0.7, across);
}
