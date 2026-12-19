// Kill cam x-ray skin: a faint additive silhouette, brighter at grazing angles, so the opaque bones
// and organs inside read clearly. `flash` brightens it for the moment the view switches.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.35, 0.55, 0.85, 1.0);
uniform float base = 0.015;
uniform float edge = 0.35;
uniform float flash = 0.0;

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float d = base + edge * pow(1.0 - facing, 3.0) + flash;
	ALBEDO = tint.rgb * d;
}
