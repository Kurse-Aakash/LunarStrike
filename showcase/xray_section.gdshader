// X-ray look: additive glow, brighter where a surface is seen edge-on (like film density),
// with an optional cut: a half-space (cutaway) or a thin slab (CT-style slice).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled;

uniform vec4 tint : source_color = vec4(1.0);
uniform float base = 0.05;        // density facing the viewer
uniform float edge = 1.0;         // extra density at grazing angles
uniform float edge_power = 2.5;
uniform int cut_mode = 0;         // 0 none, 1 keep where dot(p, n) < d, 2 keep |dot(p, n) - d| < half_thickness
uniform vec3 cut_normal = vec3(1.0, 0.0, 0.0);
uniform float cut_d = 0.0;
uniform float half_thickness = 0.012;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float h = dot(world_pos, cut_normal) - cut_d;
	if (cut_mode == 1 && h > 0.0) { discard; }
	if (cut_mode == 2 && abs(h) > half_thickness) { discard; }
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float d = base + edge * pow(1.0 - facing, edge_power);
	ALBEDO = tint.rgb * d * tint.a;
}
