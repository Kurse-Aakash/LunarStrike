// The walls of a wound cavity: torn, wet muscle and a fat layer under the skin, drawn by marching each
// view ray through the cavity's voxels (gore_cavity.gdshaderinc). Drawn on a unit box (BoxMesh 1 x 1 x
// 1) that rides the struck bone and covers the cavity; the box's local space maps to its voxels
// (local + 0.5). A ray draws tissue only once it has passed through tissue the round removed (a ray
// meeting intact tissue first is behind unbroken skin, which the skin itself draws), and it writes
// the depth of what it hit, so the bones and organs inside sort against the walls correctly.
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://gore/gore_cavity.gdshaderinc"

uniform int own = 0;                    // this cavity's index (its tile)
uniform vec3 muscle : source_color = vec3(0.3, 0.03, 0.022);
uniform vec3 muscle_dark : source_color = vec3(0.1, 0.006, 0.005);
uniform vec3 fat : source_color = vec3(0.5, 0.33, 0.13);
uniform float seed = 0.0;
uniform int debug = 0;     // 1: the box; 2: most removed tissue along the ray (red) and body (green)

const int STEPS = 72;

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), u.x), mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), u.x), u.y),
			mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), u.x), mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), u.x), u.y), u.z);
}

uniform mat4 box_world;                 // this box's local -> world, this frame (for the overlapping cavities)
uniform int overlap_n = 0;               // the other cavities that overlap this one
uniform int overlap[8];

// x = removed tissue (own cavity or any overlapping one), y = inside the body
vec2 field(vec3 p) {
	vec2 s = cav_sample(own, p + 0.5);
	float c = cav_removed(own, p + 0.5);
	if (overlap_n > 0) {
		vec3 rp = (box_world * vec4(p, 1.0)).xyz;
		for (int k = 0; k < 8; k++) {
			if (k >= overlap_n) {
				break;
			}
			int j = overlap[k];
			vec3 u = (cav_xf[j] * vec4(rp, 1.0)).xyz;
			if (cav_in(u, 0.0)) {
				c = max(c, cav_removed(j, u));
			}
		}
	}
	return vec2(c, s.g);
}

// > 0 in tissue: inside the body and not removed
float tissue(vec3 p) {
	vec2 f = field(p);
	return min(f.y - 0.5, 0.5 - f.x);
}

void fragment() {
	mat4 inv_model = inverse(MODEL_MATRIX);
	vec3 cam = (inv_model * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	vec3 frag = (inv_model * (INV_VIEW_MATRIX * vec4(VERTEX, 1.0))).xyz;
	bool cam_inside = all(lessThan(abs(cam), vec3(0.5)));
	if (!FRONT_FACING && !cam_inside) {
		discard;     // (the far side: the near side marches the ray)
	}
	vec3 rd = normalize(frag - cam);
	// the ray's span through the box
	vec3 inv_rd = 1.0 / rd;
	vec3 ta = (-0.5 - cam) * inv_rd;
	vec3 tb = (0.5 - cam) * inv_rd;
	vec3 tmin = min(ta, tb);
	vec3 tmax = max(ta, tb);
	float t0 = max(max(max(tmin.x, tmin.y), tmin.z), 0.0);
	float t1 = min(min(tmax.x, tmax.y), tmax.z);
	if (t1 <= t0) {
		discard;
	}
	float dt = (t1 - t0) / float(STEPS);
	if (debug > 0) {
		vec2 mx = vec2(0.0);
		for (int i = 0; i < STEPS; i++) {
			mx = max(mx, field(cam + rd * (t0 + dt * (float(i) + 0.5))));
		}
		ALBEDO = debug == 1 ? vec3(0.0, 0.3, 1.0) : vec3(mx, 0.0);
		DEPTH = FRAGCOORD.z;
		if (debug == 4) {
			vec4 cf = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
			float nf = cf.z / cf.w;
			ALBEDO = vec3(0.0);
			EMISSION = vec3(abs(FRAGCOORD.z - (nf * 0.5 + 0.5)) * 200.0, abs(FRAGCOORD.z - nf) * 200.0, abs(FRAGCOORD.z - (0.5 - nf * 0.5)) * 200.0);
		}
	} else {
	float t = t0 + dt * 0.5;
	bool passed = false;
	float hit = -1.0;
	float prev_t = t0;
	for (int i = 0; i < STEPS; i++) {
		vec3 p = cam + rd * t;
		vec2 f = field(p);
		if (f.y > 0.5 && f.x <= 0.5) {
			if (!passed) {
				discard;      // intact tissue first: behind unbroken skin
			}
			hit = t;
			break;
		}
		if (f.y > 0.5 && f.x > 0.5) {
			passed = true;    // in the hole the round tore through the body (the gap under loose clothes counts)
		}
		prev_t = t;
		t += dt;
	}
	if (hit < 0.0) {
		discard;
	}
	// refine the surface between the last step in the hole and the first in tissue
	float lo = prev_t;
	float hi = hit;
	for (int k = 0; k < 5; k++) {
		float m = 0.5 * (lo + hi);
		if (tissue(cam + rd * m) > 0.0) {
			hi = m;
		} else {
			lo = m;
		}
	}
	vec3 p = cam + rd * hi;
	// the wall's normal: out of the tissue, into the hole
	vec3 h = vec3(1.0) / CAV_RES;
	vec3 g = vec3(tissue(p + vec3(h.x, 0, 0)) - tissue(p - vec3(h.x, 0, 0)),
			tissue(p + vec3(0, h.y, 0)) - tissue(p - vec3(0, h.y, 0)),
			tissue(p + vec3(0, 0, h.z)) - tissue(p - vec3(0, 0, h.z)));
	vec3 n_local = -g / h;
	vec3 n_world = normalize(transpose(inverse(mat3(MODEL_MATRIX))) * n_local);
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	vec4 world = MODEL_MATRIX * vec4(p, 1.0);
	vec4 view = VIEW_MATRIX * world;
	LIGHT_VERTEX = view.xyz;
	// the depth of the hit: the box face's own depth moved by the difference (computed outright, the
	// depth came out a little off the renderer's own and the walls sank behind what they cover)
	vec4 clip = PROJECTION_MATRIX * view;
	vec4 clip_face = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	DEPTH = FRAGCOORD.z + (clip.z / clip.w - clip_face.z / clip_face.w) * 0.5;
#else
	DEPTH = FRAGCOORD.z + (clip.z / clip.w - clip_face.z / clip_face.w);
#endif
	if (cam_inside) {
		DEPTH = clamp(DEPTH, 0.0, 1.0);
	}
	// torn muscle: fibres, darker in the folds, clotted in patches; fat just under the skin
	vec3 rp = p * vec3(14.0, 14.0, 40.0) + seed;
	float fib = vnoise(rp * vec3(1.0, 4.0, 1.0));
	float blot = vnoise(rp * 0.35 + 7.0);
	vec3 col = mix(muscle_dark, muscle, 0.35 + 0.65 * fib);
	col = mix(col, muscle_dark * 0.6, smoothstep(0.55, 0.8, blot));
	float under_skin = 1.0 - smoothstep(0.5, 0.64, field(p).y);
	col = mix(col, fat * mix(0.55, 1.0, fib), under_skin * 0.85);
	ALBEDO = col;
	ROUGHNESS = mix(0.38, 0.62, blot);
	SPECULAR = 0.45;
	}
}
