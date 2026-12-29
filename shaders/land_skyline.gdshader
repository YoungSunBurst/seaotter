// Distant land on the horizon. A ring of columns surrounds the camera; for each
// column the vertex shader marches outward over the real-world elevation map
// and raises the column to the highest land visible in that direction,
// including the drop caused by the Earth's curvature.
//
// The ring is drawn once per distance band (far to near), so nearer hills
// overlap paler, more distant mountains. Keep the map constants in sync with
// tools/make_elevation.py and scripts/elevation.gd.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

const int STEPS = 56;
const float COLUMNS = 2048.0;
const float MAX_HEIGHT_KM = 6.5;
const vec2 MAP_SIZE = vec2(7200.0, 3601.0);
const float PIXELS_PER_DEGREE = 20.0;
const float KM_PER_DEGREE = 111.32;
// Earth radius enlarged by 7/6 for normal atmospheric refraction.
const float EFFECTIVE_RADIUS_KM = 7433.0;

uniform sampler2D elevation : filter_linear, repeat_enable;
uniform vec2 observer;           // latitude, longitude in degrees
uniform float band_near = 2.0;   // km
uniform float band_far = 8.0;    // km
uniform float draw_radius = 3000.0;
uniform float exaggeration = 2.5;
uniform float visibility_km = 75.0;
uniform vec3 land_color : source_color = vec3(0.20, 0.25, 0.17);
uniform vec3 rock_color : source_color = vec3(0.34, 0.30, 0.25);
uniform vec3 snow_color : source_color = vec3(0.93, 0.95, 0.98);
uniform vec3 haze_color : source_color = vec3(0.42, 0.55, 0.69);
uniform vec3 daylight : source_color = vec3(1.0);

varying float v_slope;     // tangent of this point's apparent elevation
varying float v_top;       // same, for the top of the column
varying float v_distance;  // km to the ridge
varying float v_height;    // ridge height in km

float hash(ivec2 p) {
	uvec2 q = uvec2(p) * uvec2(1597334673u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334673u;
	n ^= n >> 15u;
	n *= 2246822519u;
	n ^= n >> 13u;
	return float(n & 0xffffffu) / 16777215.0;
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	ivec2 c = ivec2(i);
	return mix(
		mix(hash(c), hash(c + ivec2(1, 0)), f.x),
		mix(hash(c + ivec2(0, 1)), hash(c + ivec2(1, 1)), f.x),
		f.y
	);
}

// Ridged detail below the map's ~5 km resolution, fixed to the Earth. Octaves
// finer than the sample spacing fade to their mean so nothing shimmers.
float ridges(vec2 geo, float spacing_km) {
	float wavelength = 9.0;
	float amplitude = 0.5;
	float sum = 0.0;
	float total = 0.0;
	for (int i = 0; i < 6; i++) {
		float n = value_noise(geo * (KM_PER_DEGREE / wavelength) + float(i) * 17.3);
		float ridge = 1.0 - abs(2.0 * n - 1.0);
		sum += amplitude * mix(0.5, ridge, smoothstep(spacing_km * 1.5, spacing_km * 4.0, wavelength));
		total += amplitude;
		amplitude *= 0.5;
		wavelength *= 0.5;
	}
	return sum / total;
}

float land_height_km(vec2 geo, float spacing_km) {
	vec2 uv = (vec2(geo.y + 180.0, 90.0 - geo.x) * PIXELS_PER_DEGREE + 0.5) / MAP_SIZE;
	float m = textureLod(elevation, uv, 0.0).r;
	if (m < 0.004) {
		return 0.0;
	}
	float r = ridges(geo, spacing_km);
	float hills = 0.05 * r * smoothstep(0.01, 0.06, m);
	return m * m * MAX_HEIGHT_KM * (0.5 + r) + hills;
}

void vertex() {
	float azimuth = UV.x * TAU;  // clockwise from north
	vec2 north_east = vec2(cos(azimuth), sin(azimuth));

	float growth = log(band_far / band_near) / float(STEPS);
	float best = -1.0;
	// Distance and height are blended over all ridges close to the top one.
	// Taking just the top one would jump between neighbouring columns and show
	// up as vertical streaks.
	float weight_sum = 1e-6;
	float distance_sum = band_far * 1e-6;
	float height_sum = 0.0;
	for (int i = 0; i < STEPS; i++) {
		float d = band_near * exp(growth * (float(i) + 0.5));
		vec2 km = north_east * d;
		float lat = observer.x + km.x / KM_PER_DEGREE;
		float cos_lat = max(cos(radians(0.5 * (lat + observer.x))), 0.02);
		float lon = observer.y + km.y / (KM_PER_DEGREE * cos_lat);
		float h = land_height_km(vec2(lat, lon), max(d * growth, d * TAU / COLUMNS));
		float slope = h / d - d / (2.0 * EFFECTIVE_RADIUS_KM);
		if (h > 0.0) {
			best = max(best, slope);
			float weight = exp(min(slope * 300.0, 60.0));
			weight_sum += weight;
			distance_sum += weight * d;
			height_sum += weight * h;
		}
	}

	// Reach slightly below the horizon so the column meets the ocean's far edge.
	float bottom = -max(0.004, CAMERA_POSITION_WORLD.y / 180.0);
	v_top = best > 0.0 ? best * exaggeration : bottom;
	v_slope = mix(bottom, v_top, UV.y);
	v_distance = distance_sum / weight_sum;
	v_height = height_sum / weight_sum;

	vec3 dir = vec3(north_east.y, v_slope, -north_east.x);  // east = +X, north = -Z
	// The node itself stays at the origin.
	VERTEX = CAMERA_POSITION_WORLD + dir * draw_radius;
}

void fragment() {
	float up = clamp(v_slope / max(v_top, 1e-4), 0.0, 1.0);
	float altitude = up * v_height;

	// Snow line: high in the tropics, down to the sea near the poles.
	float snow_line = 5.2 * (1.0 - pow(min(abs(observer.x) / 68.0, 1.0), 1.5));
	float snow = smoothstep(snow_line, snow_line + 0.5, altitude);
	vec3 col = mix(land_color, rock_color, smoothstep(0.6, 2.2, altitude));
	col = mix(col, snow_color, snow * 0.85);
	col *= daylight;
	col = mix(haze_color, col, exp(-v_distance / 28.0));

	// Haze thickens with distance and toward the waterline.
	float mist = smoothstep(-0.006, 0.6 * min(v_top, 0.05) + 0.004, v_slope);
	ALBEDO = col;
	ALPHA = 0.96 * exp(-v_distance / visibility_km) * mix(0.35, 1.0, mist) * smoothstep(-0.008, 0.0, v_slope);
}
