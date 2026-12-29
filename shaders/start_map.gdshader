// Equal Earth world map that stays sharp when enlarged: from far off it is the
// picture also used by the minimap, close up the coast is taken from the
// elevation map. The projection must match scripts/equal_earth.gd.
shader_type canvas_item;

const float A1 = 1.340264;
const float A2 = -0.081106;
const float A3 = 0.000893;
const float A4 = 0.003796;
const float M = 0.8660254;
const float MAP_SCALE = 0.98;
const float X_MAX = 2.7066300;
const float Y_MAX = 1.3173628;
const vec2 ELEVATION_SIZE = vec2(7200.0, 3601.0);

uniform sampler2D picture : source_color, filter_linear_mipmap;
uniform sampler2D elevation : filter_linear, repeat_enable;
uniform vec2 centre = vec2(0.5);
uniform float zoom = 1.0;
uniform vec4 sea_color : source_color = vec4(0.078, 0.212, 0.345, 1.0);
uniform vec4 land_color : source_color = vec4(0.784, 0.714, 0.541, 1.0);
uniform vec4 coast_color : source_color = vec4(0.45, 0.38, 0.26, 1.0);
uniform vec4 space_color : source_color = vec4(0.02, 0.05, 0.09, 1.0);

// Place on the elevation map (its UV), or x < 0 beyond the edge of the world.
vec2 to_elevation(vec2 uv) {
	float x = (uv.x - 0.5) * 2.0 / MAP_SCALE * X_MAX;
	float y = (0.5 - uv.y) * 2.0 / MAP_SCALE * Y_MAX;
	float t = y / A1;
	for (int i = 0; i < 5; i++) {
		float t2 = t * t;
		float t6 = t2 * t2 * t2;
		float f = t * (A1 + A2 * t2 + t6 * (A3 + A4 * t2)) - y;
		t -= f / (A1 + 3.0 * A2 * t2 + t6 * (7.0 * A3 + 9.0 * A4 * t2));
	}
	float t2 = t * t;
	float t6 = t2 * t2 * t2;
	float s = sin(t) / M;
	float lon = M * x * (A1 + 3.0 * A2 * t2 + t6 * (7.0 * A3 + 9.0 * A4 * t2)) / cos(t);
	if (abs(s) > 1.0 || abs(lon) > PI) {
		return vec2(-1.0);
	}
	vec2 pixel = vec2(degrees(lon) + 180.0, 90.0 - degrees(asin(s))) * 20.0;
	return (pixel + 0.5) / ELEVATION_SIZE;
}

void fragment() {
	vec2 uv = centre + (UV - 0.5) / zoom;
	vec2 step_x = dFdx(uv) * 0.25;
	vec2 step_y = dFdy(uv) * 0.25;
	vec4 far = texture(picture, uv);
	far = vec4(mix(space_color.rgb, far.rgb, far.a), 1.0);
	vec4 near = vec4(0.0);
	for (int i = 0; i < 4; i++) {
		vec2 at = to_elevation(uv + step_x * (float(i & 1) * 2.0 - 1.0) + step_y * (float(i >> 1) * 2.0 - 1.0));
		if (at.x < 0.0) {
			near += space_color;
			continue;
		}
		float land = textureLod(elevation, at, 0.0).r;
		vec4 ground = mix(coast_color, land_color, smoothstep(0.02, 0.05, land));
		ground.rgb *= 1.0 - 0.35 * smoothstep(0.2, 0.9, land);
		near += land > 0.02 ? ground : sea_color;
	}
	COLOR = mix(far, near * 0.25, smoothstep(1.8, 3.0, zoom));
}
