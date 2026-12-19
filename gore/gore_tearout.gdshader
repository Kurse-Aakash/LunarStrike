// Torn tissue at a wound (see gore_tearout.gd). Vertex COLOR.r: tissue (0 skin flap, 0.5 fat,
// 1 muscle); COLOR.g: depth (1 = deep in the wound channel). UV2: where the vertex sat before the
// tear (flat, inside the hole); `open` blends from there to the torn shape, so the wound bursts open.
shader_type spatial;
render_mode cull_disabled;

uniform vec4 skin_color : source_color = vec4(0.75, 0.55, 0.45, 1.0);
uniform float open = 1.0;
uniform float wet = 1.0;
uniform bool cloth = false;
uniform float channel_dark = 1.0;   // how dark the wound channel is: a puncture (entry) vs filled with tissue (exit)   // torn clothing: flaps are fabric on both sides

varying float kind;
varying float depth;
varying vec3 lp;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash(i), n100 = hash(i + vec3(1, 0, 0)), n010 = hash(i + vec3(0, 1, 0)), n110 = hash(i + vec3(1, 1, 0));
	float n001 = hash(i + vec3(0, 0, 1)), n101 = hash(i + vec3(1, 0, 1)), n011 = hash(i + vec3(0, 1, 1)), n111 = hash(i + vec3(1, 1, 1));
	return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y), mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

void vertex() {
	kind = COLOR.r;
	depth = COLOR.g;
	lp = VERTEX;
	VERTEX = mix(vec3(UV2, 0.0), VERTEX, open);
}

void fragment() {
	float n = noise(lp * 9.0) * 0.6 + noise(lp * 23.0) * 0.4;
	vec3 muscle = mix(vec3(0.075, 0.004, 0.004), vec3(0.16, 0.012, 0.010), n);   // linear: dark, wet muscle
	vec3 fat = mix(vec3(0.42, 0.24, 0.09), vec3(0.58, 0.38, 0.15), n);   // yellow fat, blood-stained
	vec3 blood = vec3(0.045, 0.001, 0.001);
	vec3 c;
	float rough = 0.18;
	if (kind < 0.25 && cloth) {
		// Torn fabric: the cloth's colour, darker and soaked on the inside and near the wound.
		c = FRONT_FACING ? skin_color.rgb : skin_color.rgb * 0.55;
		c = mix(c, blood, smoothstep(0.25, 0.85, depth) * 0.9);
		rough = mix(0.85, 0.35, depth);
	} else if (kind < 0.25) {
		if (FRONT_FACING) {
			// The flap's outer side: skin or cloth, smeared with blood towards the wound.
			c = mix(skin_color.rgb, blood, smoothstep(0.35, 0.9, depth) * 0.85);
			rough = mix(0.7, 0.2, depth);
		} else {
			// Its underside: raw subcutaneous fat over a bloody base.
			c = mix(fat, muscle, smoothstep(0.3, 0.8, depth) + 0.25 * n);
		}
	} else if (kind < 0.75) {
		c = fat;
	} else {
		c = mix(muscle, fat, step(0.86, noise(lp * 26.0 + 3.0)) * 0.7);
		rough = 0.4;   // torn muscle: wet but not glassy
	}
	// The wound channel: a dark puncture at an entry; at an exit, filled with bloody torn tissue.
	float ch = smoothstep(0.7, 1.0, depth) * step(0.25, kind);
	c = mix(c, mix(muscle * 0.75 + blood * 0.25, vec3(0.02, 0.0, 0.0), channel_dark), ch);
	ALBEDO = c;
	ROUGHNESS = mix(0.6, rough, wet);
	SPECULAR = 0.6;
}
