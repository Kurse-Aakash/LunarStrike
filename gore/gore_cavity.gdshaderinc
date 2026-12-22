// Voxel wound cavities, shared by the skin, the wound overlay and the cavity walls.
//
// Each cavity is a small voxel grid laid along a wound channel (GoreCavity). All of a character's
// cavities sit in one 3D texture atlas: 4 x 4 tiles of CAV_RES voxels. R = how much tissue the round
// removed there (1 = gone); G = inside the body (from the hitbox capsules, for the cavity walls).
// cav_xf[i] takes a WORLD point into cavity i's unit cube as the cavity is now: each cavity rides its
// bone (GoreCavity updates these every frame), and the walls ride the same box, so the hole in the
// skin and the walls inside it always line up, whatever the pose (a ragdoll's bent spine included).

const int MAX_CAV = 16;
const vec3 CAV_RES = vec3(16.0, 16.0, 24.0);
const vec2 CAV_TILES = vec2(4.0, 4.0);

uniform int cav_count = 0;
uniform mat4 cav_xf[MAX_CAV];
uniform vec4 cav_tile[MAX_CAV];          // xy = the cavity's tile in the atlas, z = how far it has burst open (0..1)
uniform sampler3D cav_atlas : filter_linear, repeat_disable;

vec2 cav_sample(int i, vec3 uvw) {
	vec3 lo = vec3(0.5) / CAV_RES;
	vec3 c = clamp(uvw, lo, vec3(1.0) - lo);
	vec3 a = vec3((cav_tile[i].x + c.x) / CAV_TILES.x, (cav_tile[i].y + c.y) / CAV_TILES.y, c.z);
	return texture(cav_atlas, a).rg;
}

// Tissue removed by cavity i at u: while the wound bursts open, the removed region grows out from the
// channel's axis (the voxels are read nearer the axis, scaled by how far it has opened).
float cav_removed(int i, vec3 u) {
	float g = max(cav_tile[i].z, 0.02);
	vec2 xy = vec2(0.5) + (u.xy - vec2(0.5)) / g;
	if (any(lessThan(xy, vec2(0.0))) || any(greaterThan(xy, vec2(1.0)))) {
		return 0.0;
	}
	return cav_sample(i, vec3(xy, u.z)).r;
}

bool cav_in(vec3 u, float margin) {
	return all(greaterThanEqual(u, vec3(-margin))) && all(lessThanEqual(u, vec3(1.0 + margin)));
}

// How much tissue is gone at a world point (the most of any cavity there).
float cav_carved(vec3 rp) {
	float m = 0.0;
	for (int i = 0; i < MAX_CAV; i++) {
		if (i >= cav_count) {
			break;
		}
		vec3 u = (cav_xf[i] * vec4(rp, 1.0)).xyz;
		if (cav_in(u, 0.0)) {
			m = max(m, cav_removed(i, u));
		}
	}
	return m;
}

// Whether a world point is in or next to any cavity.
bool cav_near(vec3 rp) {
	for (int i = 0; i < MAX_CAV; i++) {
		if (i >= cav_count) {
			break;
		}
		if (cav_in((cav_xf[i] * vec4(rp, 1.0)).xyz, 0.02)) {
			return true;
		}
	}
	return false;
}
