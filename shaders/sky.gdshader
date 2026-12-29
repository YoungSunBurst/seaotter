// The sky at any hour: a gradient, the glow of a low sun, a moon and stars.
// All colours and directions come from scripts/day_sky.gd. Nothing in here may
// use TIME: then the reflections would be worked out again in every frame.
shader_type sky;

uniform vec3 top_color : source_color = vec3(0.22, 0.45, 0.78);
uniform vec3 horizon_color : source_color = vec3(0.68, 0.80, 0.90);
uniform vec3 ground_color : source_color = vec3(0.03, 0.10, 0.18);
// Light of the sun on the sky, its strength included.
uniform vec3 sun_color = vec3(1.2, 1.1, 0.9);
uniform vec3 sun_direction = vec3(0.0, 0.5, 0.8);
uniform float sun_disc = 1.0;
uniform vec3 dusk_color : source_color = vec3(1.0, 0.5, 0.22);
uniform float dusk = 0.0;
uniform vec3 moon_direction = vec3(0.0, -1.0, 0.0);
uniform float moon = 0.0;
uniform float stars = 0.0;
// How much of the sky is under cloud, and the colours of that cloud.
uniform float overcast = 0.0;
uniform vec3 cloud_color : source_color = vec3(0.5, 0.53, 0.56);
uniform vec3 cloud_dark : source_color = vec3(0.36, 0.39, 0.43);
// From the world to the stars.
uniform mat3 to_stars;

const float SUN_GLOW = 0.93969;    // cosine of how far it reaches
const float MOON_RADIUS = 0.024;   // radians; several times the real size
const float SUN_RADIUS = 0.020;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

// One star in some of the cells of a grid laid over the six sides of a cube.
vec3 star_layer(vec3 d, float cells, float share, float size) {
	vec3 a = abs(d);
	float side;
	vec2 uv;
	if (a.x >= a.y && a.x >= a.z) {
		side = d.x > 0.0 ? 1.0 : 2.0;
		uv = d.yz / a.x;
	} else if (a.y >= a.z) {
		side = d.y > 0.0 ? 3.0 : 4.0;
		uv = d.xz / a.y;
	} else {
		side = d.z > 0.0 ? 5.0 : 6.0;
		uv = d.xy / a.z;
	}
	vec2 grid = uv * cells;
	vec2 cell = floor(grid);
	vec2 seed = cell + side * vec2(71.0, 113.0);
	float lot = hash(seed);
	if (lot > share) {
		return vec3(0.0);
	}
	vec2 at = 0.15 + 0.7 * vec2(hash(seed + 17.3), hash(seed + 41.9));
	float off = length(grid - cell - at) / cells;
	// Never smaller than a pixel, or it would flicker as the camera turns.
	float brightness = pow(hash(seed + 5.7), 4.0) * 0.9 + 0.1;
	float glow = smoothstep(size, 0.0, off);
	float warmth = hash(seed + 29.1);
	vec3 color = mix(vec3(0.70, 0.82, 1.0), vec3(1.0, 0.86, 0.70), warmth * warmth);
	return color * brightness * glow;
}

// The pale band of our own galaxy.
float milky_way(vec3 d) {
	const vec3 POLE = vec3(-0.8677, -0.1981, 0.4560);
	const vec3 CENTRE = vec3(-0.0548, -0.8734, -0.4838);
	float off = dot(d, POLE);
	vec2 at = vec2(atan(dot(d, cross(POLE, CENTRE)), dot(d, CENTRE)), off);
	float clouds = noise(at * 7.0 + 40.0) * 0.6 + noise(at * 19.0 + 80.0) * 0.4;
	float lane = smoothstep(0.02, 0.10, abs(off + 0.10 * (noise(at * 4.0 + 9.0) - 0.5)));
	return exp(-off * off * 28.0) * mix(0.35, 1.0, clouds) * mix(0.55, 1.0, lane);
}

// Where d lies on a disc around `centre`, 1 being its rim. Discs away from the
// middle of the screen would come out as ovals, so it is measured in pixels.
// z: the width of a pixel.
vec3 on_disc(vec3 d, vec3 centre, float radius) {
	vec3 right = normalize(cross(vec3(0.0, 1.0, 1e-4), centre));
	vec2 at = vec2(dot(d, right), dot(d, cross(centre, right))) / radius;
	mat2 per_pixel = mat2(dFdx(at), dFdy(at));
	float area = abs(determinant(per_pixel));
	if (area < 1e-12) {
		return vec3(at, 0.1);
	}
	float pixel = sqrt(area);
	return vec3(inverse(per_pixel) * at * pixel, pixel);
}

void sky() {
	vec3 d = EYEDIR;
	// Out here: differences between pixels go wrong at the edge of a branch.
	float pixel = length(fwidth(d));
	vec3 on_sun = on_disc(d, sun_direction, SUN_RADIUS);
	vec3 on_moon = on_disc(d, moon_direction, MOON_RADIUS);
	float angle = acos(clamp(d.y, -1.0, 1.0));
	if (d.y < 0.0) {
		float below = angle / (PI * 0.5) - 1.0;
		COLOR = mix(horizon_color, ground_color, clamp(1.0 - pow(1.0 - below, 30.0), 0.0, 1.0));
	} else {
		float above = 1.0 - angle / (PI * 0.5);
		vec3 sky = mix(horizon_color, top_color, clamp(1.0 - pow(1.0 - above, 4.0), 0.0, 1.0));

		if (stars > 0.0 && !AT_CUBEMAP_PASS) {
			vec3 s = to_stars * d;
			vec3 light = star_layer(s, 34.0, 0.42, max(0.0022, pixel * 1.1));
			light += star_layer(s, 9.0, 0.5, max(0.0034, pixel * 1.5)) * 1.7;
			light += vec3(0.055, 0.065, 0.095) * milky_way(s);
			// Lost in the haze near the horizon, and beside the moon.
			float clear = smoothstep(0.0, 0.16, d.y);
			clear *= 1.0 - moon * 0.8 * smoothstep(0.97, 1.0, dot(d, moon_direction));
			sky += light * stars * clear;
		}

		if (dusk > 0.0) {
			vec2 flat_sun = normalize(sun_direction.xz + vec2(1e-5, 0.0));
			float toward = dot(normalize(d.xz + vec2(1e-5, 0.0)), flat_sun) * 0.5 + 0.5;
			sky = mix(sky, dusk_color, dusk * pow(toward, 3.0) * exp(-d.y * 4.5));
		}

		float to_sun = dot(d, sun_direction);
		if (to_sun > SUN_GLOW) {
			float near = (to_sun - SUN_GLOW) / (1.0 - SUN_GLOW);
			sky = mix(sky, max(sky, sun_color), pow(near, 22.8));
			if (!AT_CUBEMAP_PASS) {
				float disc = smoothstep(1.0 + on_sun.z, 1.0 - on_sun.z, length(on_sun.xy));
				sky = mix(sky, sun_color * 2.2, disc * sun_disc);
			}
		}

		if (moon > 0.0 && !AT_CUBEMAP_PASS) {
			float to_moon = dot(d, moon_direction);
			float off = acos(clamp(to_moon, -1.0, 1.0));
			vec3 halo = vec3(0.30, 0.38, 0.55) * (0.55 * exp(-off * 26.0) + 0.22 * exp(-off * 7.0));
			sky += halo * moon;
			if (to_moon > 0.99) {
				vec2 at = on_moon.xy;
				// Dark plains, and a little less light toward the rim.
				float plains = noise(at * 1.5 + 7.0) * 0.65 + noise(at * 3.7 + 3.0) * 0.35;
				float face = mix(1.0, 0.60, smoothstep(0.42, 0.68, plains));
				face *= 1.0 - 0.22 * min(dot(at, at), 1.0);
				float disc = smoothstep(1.0 + on_moon.z, 1.0 - on_moon.z, length(at));
				sky = mix(sky, vec3(1.35, 1.30, 1.18) * face, disc * moon);
			}
		}
		if (overcast > 0.0) {
			// A low, flat ceiling: patches get smaller toward the horizon.
			vec2 at = d.xz / (d.y + 0.16);
			float patches = noise(at * 0.9 + 5.0) * 0.55 + noise(at * 2.1 + 31.0) * 0.3;
			patches += noise(at * 4.7 + 77.0) * 0.15;
			patches = mix(0.35, patches, smoothstep(0.0, 0.2, d.y));
			vec3 cloud = mix(cloud_color, cloud_dark, smoothstep(0.25, 0.75, patches));
			cloud = mix(horizon_color, cloud, smoothstep(0.0, 0.22, d.y));
			// The moon shines through a little.
			float off = acos(clamp(dot(d, moon_direction), -1.0, 1.0));
			cloud += vec3(0.24, 0.29, 0.40) * moon * exp(-off * 7.0) * (1.0 - 0.5 * patches);
			sky = mix(sky, cloud, overcast);
		}
		COLOR = sky;
	}
}
