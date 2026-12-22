// The character's own skin and clothing, as their StandardMaterial3D drew them (albedo texture and
// colour, normal map, roughness, specular, both sides), with the wound cavities cut out of them: where
// a round carved the tissue away (gore_cavity.gdshaderinc) the surface is gone, so the hole is real and
// shows the cavity walls, bones and organs behind it. Round each hole the skin is torn, darkened and
// wet; the inside of the shell next to a hole is raw flesh. GoreComponent swaps this in for opaque
// materials (`cavities`).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://gore/gore_cavity.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D texture_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_normal_map = false;
uniform sampler2D texture_normal : hint_roughness_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_scale = 1.0;
uniform float roughness : hint_range(0.0, 1.0) = 0.5;
uniform float specular : hint_range(0.0, 1.0) = 0.5;
uniform vec3 uv1_scale = vec3(1.0);
uniform vec3 uv1_offset = vec3(0.0);
uniform vec3 raw_color : source_color = vec3(0.16, 0.012, 0.01);

varying vec3 world_pos;

void vertex() {
	UV = UV * uv1_scale.xy + uv1_offset.xy;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float c = cav_carved(world_pos);
	if (c > 0.5) {
		discard;
	}
	vec4 a = albedo * texture(texture_albedo, UV);
	// the torn margin: bloodied and wet a little way out from the hole
	float edge = smoothstep(0.08, 0.5, c);
	vec3 col = mix(a.rgb, raw_color, edge * 0.9);
	float rough = mix(roughness, 0.22, edge);
	if (!FRONT_FACING && cav_near(world_pos)) {
		// the inside of the skin (or the cloth's underside) next to a hole: raw
		col = raw_color * 0.8;
		rough = 0.3;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = specular;
	if (use_normal_map) {
		NORMAL_MAP = texture(texture_normal, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale * (1.0 - edge);
	}
}
