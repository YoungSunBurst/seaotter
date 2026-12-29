// Turns the (standing) river-otter mesh into a sea otter floating flat on its
// back: straightened spine, shorter tail, all-brown fur with a paler face, and
// small idle motion. All math is in glTF model space: +Y up (back), +Z = head.
shader_type spatial;
render_mode cull_back, diffuse_burley;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform float anim_time = 0.0;

// Neck bend: rotates the raised head/front legs down in line with the body.
uniform float neck_bend = 0.9;               // radians
uniform vec2 neck_pivot = vec2(1.9, 0.8);   // (y, z)
uniform vec2 bend_range = vec2(0.0, 1.8);   // z where the bend fades in

// Spine straightening: the source mesh's tail droops from a hunched hip.
// Lift the tail so its centre line continues the torso's (y = spine_height).
// Tail centre line in the source mesh ≈ 0.8 + 0.17 * (z + 2).
uniform float spine_height = 1.5;
uniform vec2 tail_lift_range = vec2(-0.6, -2.2); // z where the lift fades in

// Sea otters have short, flat tails.
uniform float tail_root_z = -2.2;
uniform float tail_length = 0.55;           // 1 = original length

// Fur colours.
uniform vec3 fur_color : source_color = vec3(0.30, 0.20, 0.13);
uniform vec3 face_color : source_color = vec3(0.62, 0.52, 0.40);
uniform float face_start = 2.0;             // z (pre-bend) where the face begins
uniform float fur_sheen = 0.7;              // fuzzy rim light

uniform float tail_sway = 0.18;
uniform float paw_wiggle = 0.12;
uniform float breathe = 0.025;

varying float v_face;

vec2 rotate_zy(vec2 zy, float a) {
	// Positive a turns +Y toward +Z.
	float c = cos(a);
	float s = sin(a);
	return vec2(zy.x * c + zy.y * s, -zy.x * s + zy.y * c);
}

void vertex() {
	vec3 o = VERTEX; // original position, used for masks
	vec3 v = o;
	vec3 n = NORMAL;
	v_face = smoothstep(face_start, face_start + 0.7, o.z) * step(0.9, o.y);
	float tail = smoothstep(-2.2, -5.8, o.z);

	// Straighten the spine: lift the drooping tail in line with the torso.
	float lift_w = smoothstep(tail_lift_range.x, tail_lift_range.y, o.z);
	float tail_mid = 0.8 + 0.17 * (o.z + 2.0);
	v.y += (spine_height - tail_mid) * lift_w;

	// Shorten the tail.
	if (o.z < tail_root_z) {
		v.z = tail_root_z + (o.z - tail_root_z) * tail_length;
	}

	// Breathing: gently swell the torso.
	float torso = smoothstep(-3.0, -1.0, o.z) * (1.0 - smoothstep(1.0, 2.5, o.z));
	float breath = 1.0 + sin(anim_time * 1.6) * breathe * torso;
	v.x *= breath;
	v.y = mix(1.9, v.y, breath);

	// Tail sways slowly side to side.
	v.x += sin(anim_time * 1.1 + o.z * 0.6) * tail_sway * tail * tail;

	// Feet paddle a little (feet are the lowest verts, excluding the tail).
	float feet = (1.0 - smoothstep(0.0, 0.7, o.y)) * (1.0 - tail);
	v.z += sin(anim_time * 2.3 + o.x * 2.0) * paw_wiggle * feet;

	// Bend the neck/front legs down in line with the body.
	float w = smoothstep(bend_range.x, bend_range.y, o.z);
	float a = neck_bend * w;
	vec2 zy = vec2(v.z - neck_pivot.y, v.y - neck_pivot.x);
	zy = rotate_zy(zy, a);
	v.z = zy.x + neck_pivot.y;
	v.y = zy.y + neck_pivot.x;
	vec2 nzy = rotate_zy(n.zy, a);
	n.z = nzy.x;
	n.y = nzy.y;

	VERTEX = v;
	NORMAL = normalize(n);
}

void fragment() {
	vec3 base = texture(albedo_tex, UV).rgb;
	float lum = dot(base, vec3(0.299, 0.587, 0.114));
	// Keep the near-black bits (eyes, nose, paws); recolour the rest of the fur.
	float fur = smoothstep(0.04, 0.12, lum);
	vec3 coat = mix(fur_color, face_color, v_face) * (0.75 + lum * 0.6);
	ALBEDO = mix(base, coat, fur);
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
	RIM = fur_sheen * fur;
	RIM_TINT = 0.6;
}
