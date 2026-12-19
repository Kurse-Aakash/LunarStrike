// Bone material used while the kill cam's cutaway is on: plain bone (or spongy cancellous bone for
// fracture surfaces), with tissue on the camera's side of the bullet path cut away inside a
// cylinder around the path, so the damage behind it can be seen. Inner faces show as marrow.
shader_type spatial;
render_mode cull_disabled;

uniform vec4 color : source_color = vec4(0.89, 0.85, 0.75, 1.0);
uniform float roughness = 0.75;
uniform bool spongy = false;
uniform bool cut_on = false;
uniform vec3 cut_p;            // a point on the bullet path (world)
uniform vec3 cut_d = vec3(0.0, 0.0, 1.0);   // path direction
uniform vec3 cut_n = vec3(1.0, 0.0, 0.0);   // towards the camera, perpendicular to the path
uniform float cut_r = 0.07;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 v = wp - cut_p;
	if (cut_on && dot(v, cut_n) > 0.0 && length(v - cut_d * dot(v, cut_d)) < cut_r) {
		discard;
	}
	vec3 c = color.rgb;
	if (spongy) {
		float n = fract(sin(dot(floor(wp * 900.0), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		c *= 0.72 + 0.38 * n;
	}
	if (!FRONT_FACING) {
		c = vec3(0.55, 0.22, 0.17);
	}
	ALBEDO = c;
	ROUGHNESS = roughness;
}
