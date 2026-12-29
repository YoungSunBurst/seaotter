// A wet eye: coloured iris around a black pupil.
shader_type spatial;

uniform vec3 iris_color : source_color = vec3(0.02, 0.015, 0.01);
// Which way the pupil points, in the eye's own space.
uniform vec3 gaze = vec3(0.0, 0.334, 0.94);

varying vec3 v_out;

void vertex() {
	v_out = VERTEX;
}

void fragment() {
	float off = acos(clamp(dot(normalize(v_out), normalize(gaze)), -1.0, 1.0));
	float iris = smoothstep(0.62, 0.72, off);
	// Darker toward the rim, as if set into the fur.
	ALBEDO = mix(vec3(0.004), iris_color * (1.0 - 0.6 * smoothstep(1.0, 1.5, off)), iris);
	ROUGHNESS = 0.05;
	SPECULAR = 0.8;
}
