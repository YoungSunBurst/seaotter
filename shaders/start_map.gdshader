// Equal Earth world map that stays sharp when enlarged: from far off it is the
// picture also used by the minimap, close up the coast is taken from the
// elevation map and the sea is shaded by depth. Sea ice of the month is laid
// over both. The projection must match scripts/equal_earth.gd; the sea maps
// are made by tools/make_sea.py.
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
const vec2 DEPTH_SIZE = vec2(1801.0, 901.0);
const float DEEPEST = 6000.0;
// Sea colour by depth (m), as SEA_SHADES in tools/make_world_map.py.
const float SEA_DEPTHS[5] = float[](20.0, 200.0, 1000.0, 3000.0, 5000.0);
const vec3 SEA_SHADES[5] = vec3[](
	vec3(0.220, 0.471, 0.549), vec3(0.157, 0.361, 0.486), vec3(0.094, 0.243, 0.376),
	vec3(0.078, 0.212, 0.345), vec3(0.055, 0.165, 0.282));

uniform sampler2D picture : source_color, filter_linear_mipmap;
uniform sampler2D elevation : filter_linear, repeat_enable;
uniform vec2 centre = vec2(0.5);
uniform float zoom = 1.0;
uniform sampler2D depth_map : filter_linear, repeat_enable;
uniform sampler2D months : filter_linear;
// 0 = mid-January .. 11 = mid-December (SeaData.month).
uniform float month = 0.0;
uniform vec4 ice_color : source_color = vec4(0.86, 0.90, 0.93, 1.0);
uniform vec4 land_color : source_color = vec4(0.784, 0.714, 0.541, 1.0);
uniform vec4 coast_color : source_color = vec4(0.45, 0.38, 0.26, 1.0);
uniform vec4 space_color : source_color = vec4(0.02, 0.05, 0.09, 1.0);
uniform vec4 snow_color : source_color = vec4(0.925, 0.925, 0.902, 1.0);

// Snow line (km) by latitude, as in tools/make_world_map.py (SNOW_LINE).
const float SNOW_LATS[8] = float[](0.0, 20.0, 35.0, 45.0, 55.0, 65.0, 72.0, 76.0);
const float SNOW_LINES[8] = float[](5.5, 5.5, 5.2, 3.0, 1.8, 0.8, 0.3, 0.0);
const float SNOW_FADE = 0.3;
const float ICE_SOUTH = -60.0;
const float MAX_HEIGHT_KM = 6.5;

float snow_cover(float lat, float height_km) {
	if (lat <= ICE_SOUTH) {
		return 1.0;
	}
	float a = abs(lat);
	float line = 0.0;
	for (int i = 0; i < 7; i++) {
		if (a >= SNOW_LATS[i] && a < SNOW_LATS[i + 1]) {
			line = mix(SNOW_LINES[i], SNOW_LINES[i + 1], (a - SNOW_LATS[i]) / (SNOW_LATS[i + 1] - SNOW_LATS[i]));
		}
	}
	return smoothstep(line, line + SNOW_FADE, height_km);
}

// (latitude, longitude) in degrees at a point of the map, and 1, or 0 beyond the
// edge of the world.
vec3 place(vec2 uv) {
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
		return vec3(0.0);
	}
	return vec3(degrees(asin(s)), degrees(lon), 1.0);
}

// Sea by depth (m), lighter over the shelves: as in tools/make_world_map.py.
vec3 sea_shade(float depth) {
	vec3 c = mix(SEA_SHADES[0], SEA_SHADES[1], smoothstep(SEA_DEPTHS[0], SEA_DEPTHS[1], depth));
	for (int i = 1; i < 4; i++) {
		c = mix(c, SEA_SHADES[i + 1], smoothstep(SEA_DEPTHS[i], SEA_DEPTHS[i + 1], depth));
	}
	return c;
}

float sea_depth(vec2 lat_lon) {
	vec2 pixel = vec2(lat_lon.y + 180.0, 90.0 - lat_lon.x) * 5.0;
	float v = textureLod(depth_map, (pixel + 0.5) / DEPTH_SIZE, 0.0).r;
	return v * v * DEEPEST;
}

// Share of the sea under ice this month, from the 4 x 3 months map.
float ice_in(int index, vec2 lat_lon) {
	vec2 cell = clamp(vec2(lat_lon.y + 180.0, 90.0 - lat_lon.x), vec2(0.5), vec2(359.5, 179.5));
	vec2 corner = vec2(float(index % 4), float(index / 4)) * vec2(360.0, 180.0);
	return textureLod(months, (corner + cell) / vec2(1440.0, 540.0), 0.0).a;
}

float ice_share(vec2 lat_lon) {
	int first = int(floor(month)) % 12;
	return mix(ice_in(first, lat_lon), ice_in((first + 1) % 12, lat_lon), fract(month));
}

void fragment() {
	vec2 uv = centre + (UV - 0.5) / zoom;
	vec2 step_x = dFdx(uv) * 0.25;
	vec2 step_y = dFdy(uv) * 0.25;
	vec4 far = texture(picture, uv);
	float far_sea = step(far.r + 0.02, far.b) * far.a;
	far = vec4(mix(space_color.rgb, far.rgb, far.a), 1.0);
	float near_amount = smoothstep(1.8, 3.0, zoom);
	vec4 near = vec4(0.0);
	float near_sea = 0.0;
	for (int i = 0; i < 4 && near_amount > 0.0; i++) {
		vec3 at = place(uv + step_x * (float(i & 1) * 2.0 - 1.0) + step_y * (float(i >> 1) * 2.0 - 1.0));
		if (at.z == 0.0) {
			near += space_color;
			continue;
		}
		vec2 pixel = vec2(at.y + 180.0, 90.0 - at.x) * 20.0;
		float land = textureLod(elevation, (pixel + 0.5) / ELEVATION_SIZE, 0.0).r;
		if (land > 0.02) {
			vec4 ground = mix(coast_color, land_color, smoothstep(0.02, 0.05, land));
			ground.rgb *= 1.0 - 0.35 * smoothstep(0.2, 0.9, land);
			vec3 snow = snow_color.rgb * (1.0 - 0.12 * smoothstep(0.2, 0.9, land));
			ground.rgb = mix(ground.rgb, snow, snow_cover(at.x, land * land * MAX_HEIGHT_KM));
			near += ground;
		} else {
			near += vec4(sea_shade(sea_depth(at.xy)), 1.0);
			near_sea += 0.25;
		}
	}
	vec4 color = mix(far, near * 0.25, near_amount);
	vec3 here = place(uv);
	if (here.z > 0.0) {
		float sea = mix(far_sea, near_sea, near_amount);
		float ice = smoothstep(0.15, 0.85, ice_share(here.xy));
		color.rgb = mix(color.rgb, ice_color.rgb, ice * sea * 0.92);
	}
	COLOR = color;
}
