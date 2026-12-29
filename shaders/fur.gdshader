// Shell-texture fur. Each furry mesh is drawn several times ("shells"), each
// pushed a little further out along the normal; per-pixel strands are cut out
// with 3D cellular noise in object space. Strand tips are pulled together into
// clumps, which gives the spiky, wet look of sea otter fur.
//
// The layers of one part are drawn together, as a MultiMesh whose custom data
// is (toward the tail in the mesh's own space, how far out: 0 = the solid base
// surface, 1 = fur tips). The base surface itself is a plain mesh, so all zero.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;


uniform vec3 root_color : source_color = vec3(0.06, 0.04, 0.03);
uniform vec3 fur_color : source_color = vec3(0.24, 0.16, 0.11);
uniform vec3 tip_color : source_color = vec3(0.52, 0.45, 0.37);
uniform float fur_length = 0.018;      // metres
uniform float strand_density = 260.0;  // strands per metre
uniform float clump_density = 40.0;    // clumps per metre
uniform float clump_strength = 0.8;    // 0 = straight, 1 = tips meet
uniform float droop = 0.35;            // tips sag under gravity
uniform float wetness = 0.6;           // shinier tips
// How the tips lean, in fur lengths: all toward the tail, or every which way.
uniform float comb_lean = 0.0;
uniform float swirl = 0.0;
// Strands this many times as thick as usual for their spacing.
uniform float strand_width = 1.0;

varying vec3 v_obj;
varying float v_h;

vec3 hash3(vec3 p) {
	p = vec3(
		dot(p, vec3(127.1, 311.7, 74.7)),
		dot(p, vec3(269.5, 183.3, 246.1)),
		dot(p, vec3(113.5, 271.9, 124.6))
	);
	return fract(sin(p) * 43758.5453123);
}

// x: distance to nearest feature point (cell units), yzw: that point.
// Only the 8 cells around the closest corner are searched, not all 27. That
// finds every point within half a cell, which is all a strand ever needs, and
// this runs for every pixel of every fur layer.
vec4 cellular(vec3 p) {
	vec3 i = floor(p - 0.5);
	vec3 f = p - i;
	float best = 8.0;
	vec3 best_point = vec3(0.0);
	for (int z = 0; z <= 1; z++) {
		for (int y = 0; y <= 1; y++) {
			for (int x = 0; x <= 1; x++) {
				vec3 g = vec3(float(x), float(y), float(z));
				vec3 o = hash3(i + g);
				vec3 r = g + o - f;
				float d = dot(r, r);
				if (d < best) {
					best = d;
					best_point = i + g + o;
				}
			}
		}
	}
	return vec4(sqrt(best), best_point);
}

// A smooth random direction that changes over a few centimetres.
vec3 wander(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	vec3 a = mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y);
	vec3 b = mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z) * 2.0 - 1.0;
}

void vertex() {
	v_obj = VERTEX;
	float h = INSTANCE_CUSTOM.w;
	v_h = h;
	// Keep fur length in metres regardless of the mesh's scale.
	float scale_n = max(length((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz), 1e-4);
	vec3 down = (inverse(MODEL_MATRIX) * vec4(0.0, -1.0, 0.0, 0.0)).xyz;
	VERTEX += NORMAL * (fur_length * h / scale_n) + down * (fur_length * droop * h * h);
	if (h > 0.0 && (comb_lean > 0.0 || swirl > 0.0)) {
		// Lean along the skin, more the further out.
		vec3 lean = INSTANCE_CUSTOM.xyz * comb_lean + wander(v_obj * 28.0) * swirl;
		lean -= NORMAL * dot(lean, NORMAL);
		VERTEX += lean * (fur_length * h * h / scale_n);
	}
}

void fragment() {
	float h = v_h;
	vec4 clump = cellular(v_obj * clump_density);
	float clump_rand = hash3(clump.yzw).x;

	float strand_rand = 0.0;
	if (h > 0.0) {
		// Pull strands toward their clump centre as they grow -> spiky tufts.
		vec3 centre = clump.yzw / clump_density;
		vec3 p = mix(v_obj, centre, clump_strength * h);
		vec4 strand = cellular(p * strand_density);
		strand_rand = hash3(strand.yzw).x;
		float radius = mix(0.55, 0.06, h) * strand_width;
		if (strand.x > radius) {
			discard;
		}
		// Strands and whole tufts vary in length.
		float max_h = 0.45 + 0.35 * strand_rand + 0.2 * clump_rand;
		if (h > max_h) {
			discard;
		}
	}

	vec3 col = mix(root_color, fur_color, smoothstep(0.0, 0.45, h));
	col = mix(col, tip_color, smoothstep(0.5, 1.0, h));
	col *= 0.85 + 0.3 * strand_rand + 0.1 * clump_rand;
	ALBEDO = col * mix(0.5, 1.0, h);
	ROUGHNESS = mix(0.85, mix(0.75, 0.3, wetness), h);
	SPECULAR = 0.4;
	RIM = 0.25;
	RIM_TINT = 0.5;
}
