// Organ material with bullet damage: up to 6 wound channels, each a capsule (segment + radius) in
// the mesh's own space. Inside a channel the surface is cut away, so you see into the organ; back
// faces render as dark wet tissue; a rim of blood surrounds each hole; and the tissue around the
// channel bulges out while `swell` is up (the temporary cavity a high-velocity round makes).
shader_type spatial;
render_mode cull_disabled;

uniform vec4 color : source_color = vec4(0.8, 0.4, 0.4, 1.0);
uniform float roughness = 0.35;
uniform int hole_count = 0;
uniform vec4 hole_a[6];   // xyz: channel start, w: radius (mesh units)
uniform vec4 hole_b[6];   // xyz: channel end,   w: swell 0..1
// Kill cam cutaway (world space): see gore_bone_cut.gdshader.
uniform bool cut_on = false;
uniform vec3 cut_p;
uniform vec3 cut_d = vec3(0.0, 0.0, 1.0);
uniform vec3 cut_n = vec3(1.0, 0.0, 0.0);
uniform float cut_r = 0.07;

varying vec3 lp;
varying vec3 wp;

float seg_dist(vec3 p, vec3 a, vec3 b) {
	vec3 ab = b - a;
	float t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-10), 0.0, 1.0);
	return length(p - (a + ab * t));
}

void vertex() {
	lp = VERTEX;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	for (int i = 0; i < hole_count; i++) {
		float r = hole_a[i].w;
		float d = seg_dist(VERTEX, hole_a[i].xyz, hole_b[i].xyz);
		float f = exp(-pow(d / (r * 4.0), 2.0));
		VERTEX += NORMAL * f * hole_b[i].w * r * 1.2;
	}
}

void fragment() {
	vec3 cv = wp - cut_p;
	if (cut_on && dot(cv, cut_n) > 0.0 && length(cv - cut_d * dot(cv, cut_d)) < cut_r) {
		discard;
	}
	vec3 c = color.rgb;
	float wet = 0.0;
	for (int i = 0; i < hole_count; i++) {
		float r = hole_a[i].w;
		float d = seg_dist(lp, hole_a[i].xyz, hole_b[i].xyz);
		// Ragged edge: wobble the radius with position.
		float n = sin(lp.x * 900.0) * sin(lp.y * 700.0 + 1.3) * sin(lp.z * 800.0 + 2.1);
		float rr = r * (1.0 + 0.25 * n);
		if (d < rr) {
			discard;
		}
		float rim = 1.0 - smoothstep(rr, rr * 2.4, d);
		c = mix(c, vec3(0.22, 0.008, 0.008), rim * 0.9);
		wet = max(wet, rim);
	}
	if (!FRONT_FACING) {
		c = c * 0.35 + vec3(0.16, 0.0, 0.0);
		wet = 1.0;
	}
	ALBEDO = c;
	ROUGHNESS = mix(roughness, 0.1, wet);
	SPECULAR = 0.5;
}
