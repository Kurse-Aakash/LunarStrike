// Gore overlay: draws wounds, blood, drips and bruises on top of a skinned character.
// Applied automatically by GoreComponent as the MeshInstance3D's material_overlay,
// so your existing skin/clothing materials are left untouched.
//
// Wound positions are stored in the mesh's REST pose (bind-pose) space. GoreComponent
// bakes every vertex's rest position into CUSTOM0, so wounds stick to the body no matter
// how the character animates.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://gore/gore_cavity.gdshaderinc"

const int MAX_WOUNDS = 16;

uniform int wound_count = 0;
uniform vec4 wound_pos[MAX_WOUNDS];   // xyz = rest-space centre, w = radius (metres)
uniform vec4 wound_info[MAX_WOUNDS];  // x = severity 0..1, y = type (0 bullet, 1 slash, 2 blunt), z = time of hit, w = random seed
uniform vec4 wound_drip[MAX_WOUNDS];  // xyz = "down" at the moment of the hit, in rest space
uniform vec4 wound_slash[MAX_WOUNDS]; // xyz = slash direction in rest space (slash wounds only)
uniform float time_now = 0.0;

group_uniforms look;
uniform vec3 blood_color : source_color = vec3(0.36, 0.015, 0.01);
uniform vec3 dried_color : source_color = vec3(0.10, 0.01, 0.006);
uniform vec3 wound_core_color : source_color = vec3(0.05, 0.0, 0.0);
uniform vec3 exit_tissue_color : source_color = vec3(0.27, 0.025, 0.02);   // exit wounds: filled with torn tissue
uniform vec3 bruise_color : source_color = vec3(0.25, 0.08, 0.17);
uniform float noise_scale = 45.0;
uniform float streak_density = 90.0;
uniform float overlay_opacity : hint_range(0.0, 1.0) = 1.0;

group_uniforms bleeding;
uniform float drip_speed = 0.04;        // metres per second the drips run
uniform float max_drip_length = 0.3;    // metres, at full severity
uniform float dry_time = 40.0;          // seconds until blood looks fully dried

varying vec3 rest_pos;
varying vec3 world_pos;

void vertex() {
	rest_pos = CUSTOM0.xyz;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
		mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y),
		u.z);
}

float fbm(vec3 p) {
	float s = 0.0;
	float a = 0.5;
	for (int k = 0; k < 3; k++) {
		s += a * vnoise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return s / 0.875;
}

void fragment() {
	// (the skin under it is gone where a round carved the tissue away: no blood painted in the air)
	if (cav_carved(world_pos) > 0.5) {
		discard;
	}
	float blood = 0.0;
	float core = 0.0;
	float tissue = 0.0;     // exit wounds are full of torn tissue, not a dark hole
	float tissue_n = 0.5;
	float bruise = 0.0;
	float dry_acc = 0.0;
	float dry_w = 0.0;

	for (int i = 0; i < MAX_WOUNDS; i++) {
		if (i >= wound_count) {
			break;
		}
		vec4 wp = wound_pos[i];
		vec4 wi = wound_info[i];
		vec3 d = rest_pos - wp.xyz;
		float r = max(wp.w, 0.0001);
		// Cheap reject: too far from this wound and its drips.
		if (length(d) > r * 1.8 + max_drip_length) {
			continue;
		}
		float sev = clamp(wi.x, 0.0, 1.0);
		int type = int(wi.y + 0.5);
		float age = max(time_now - wi.z, 0.0);
		float seed = wi.w;
		float n = fbm(rest_pos * noise_scale + vec3(seed));

		float b = 0.0;
		float c = 0.0;
		float br = 0.0;

		if (type == 2) {
			// Blunt: bruise that darkens over a couple of seconds, small scrape in the middle.
			float nd = length(d) / r + (n - 0.5) * 0.5;
			br = (1.0 - smoothstep(0.3, 1.0, nd)) * sev * clamp(0.35 + age * 0.4, 0.0, 1.0);
			b = (1.0 - smoothstep(0.0, 0.22, nd)) * sev * 0.55;
		} else {
			float nd;
			if (type == 1) {
				// Slash: a long thin cut tapering at both ends.
				vec3 sdir = normalize(wound_slash[i].xyz + vec3(0.0, 1e-5, 0.0));
				float along = dot(d, sdir);
				float t = clamp(along / r, -1.0, 1.0);
				vec3 perp = d - sdir * clamp(along, -r, r);
				float half_width = r * 0.22 * (0.25 + 0.75 * (1.0 - t * t));
				nd = length(perp) / max(half_width * 2.5, 0.0001) + (n - 0.5) * 0.45;
			} else {
				// Bullet: an oval along the wound's long axis (wound_slash.xyz, stretch in .w), with
				// lopsided lobes around the edge that grow with the stretch (exits are slit-like and
				// star-shaped where the round left yawing).
				float aspect = max(wound_slash[i].w, 1.0);
				vec3 ax = wound_slash[i].xyz;
				if (dot(ax, ax) > 1e-8) {
					ax = normalize(ax);
					float along = dot(d, ax);
					vec3 across = d - ax * along;
					float lobes = vnoise(normalize(d + vec3(1e-6)) * 3.5 + vec3(seed * 1.7));
					nd = length(vec2(along / aspect, length(across))) / r * (1.0 + (aspect - 1.0) * 0.9 * (lobes - 0.5));
				} else {
					nd = length(d) / r;
				}
				nd += (n - 0.5) * 0.7;
			}
			c = 1.0 - smoothstep(0.17, 0.28, nd);
			b = (1.0 - smoothstep(0.5, 1.0, nd)) * mix(0.65, 1.0, sev);

			// Drips run along whatever was "down" when the hit landed, growing over time.
			vec3 dd = normalize(wound_drip[i].xyz + vec3(0.0, -1e-5, 0.0));
			float below = dot(d, dd);
			vec3 side = d - dd * below;
			vec3 t1 = normalize(cross(dd, abs(dd.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
			vec3 t2 = cross(dd, t1);
			float streak = vnoise(vec3(dot(side, t1) * streak_density, dot(side, t2) * streak_density, seed * 3.1));
			float drip_len = min(age * drip_speed, max_drip_length) * sev * (0.4 + streak);
			float band = 1.0 - smoothstep(r * 0.45, r * 0.75, length(side));
			float lines = smoothstep(0.5, 0.62, streak);
			float run = step(0.0, below) * (1.0 - smoothstep(drip_len * 0.8, drip_len + 0.0001, below - r * 0.4));
			b = max(b, band * lines * run * mix(0.7, 1.0, sev));
		}

		blood = max(blood, b);
		if (wound_drip[i].w > 0.5) {
			if (c > tissue) {
				tissue_n = n;
			}
			tissue = max(tissue, c);
		} else {
			core = max(core, c);
		}
		bruise = max(bruise, br);
		float w = b + c;
		dry_acc += clamp(age / dry_time, 0.0, 1.0) * w;
		dry_w += w;
	}

	float dryness = dry_w > 0.0 ? dry_acc / dry_w : 0.0;
	vec3 bcol = mix(blood_color, dried_color, dryness);
	vec3 col = bruise_color;
	float a = bruise * 0.65;
	col = mix(col, bcol, blood);
	a = max(a, blood);
	col = mix(col, wound_core_color, core);
	a = max(a, core);
	col = mix(col, exit_tissue_color * (0.65 + 0.7 * tissue_n), tissue);
	a = max(a, tissue);
	a = clamp(a, 0.0, 1.0) * overlay_opacity;
	if (a < 0.003) {
		discard;
	}
	ALBEDO = col;
	ALPHA = a;
	ROUGHNESS = mix(mix(mix(0.12, 0.7, dryness), 0.85, bruise * (1.0 - blood)), 0.3, tissue);
	SPECULAR = 0.5;
}
