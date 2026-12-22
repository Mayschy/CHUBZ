shader_type spatial;
render_mode cull_disabled, shadows_disabled;
// EVA tether (scripts/flight/eva_rope.gd): a curve through `knots`, drawn as the
// half of a round cable that faces the viewer. UV.x runs around, UV.y along.
const int COUNT = 71;
uniform vec3 knots[COUNT];
uniform float metres = 1.0;
uniform float width = 0.02;
varying float along;

void vertex() {
	float s = UV.y * float(COUNT - 1);
	int i = min(int(s), COUNT - 2);
	float t = s - float(i);
	vec3 a = knots[max(i - 1, 0)];
	vec3 b = knots[i];
	vec3 c = knots[i + 1];
	vec3 d = knots[min(i + 2, COUNT - 1)];
	vec3 p = b + 0.5 * t * (c - a + t * (2.0 * a - 5.0 * b + 4.0 * c - d + t * (3.0 * (b - c) + d - a)));
	vec3 run = c - a + t * (2.0 * (2.0 * a - 5.0 * b + 4.0 * c - d) + 3.0 * t * (3.0 * (b - c) + d - a));
	run = length(run) > 1e-5 ? normalize(run) : vec3(0.0, 0.0, 1.0);
	vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz - p;
	float away = length(eye);
	vec3 side = cross(run, eye / max(away, 1e-4));
	side = length(side) > 1e-3 ? normalize(side) : normalize(cross(run, vec3(0.31, 0.9, 0.3)));
	vec3 face = cross(side, run);
	// Never thinner than about a pixel and a half: a distant line must not flicker.
	float r = max(width, 1.6 * away / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y));
	float turn = UV.x * PI;
	NORMAL = side * cos(turn) + face * sin(turn);
	VERTEX = p + NORMAL * r;
	along = (1.0 - UV.y) * metres;     // from the belt: the pattern leaves the drum with the cable
}

void fragment() {
	float grain = fwidth(along);
	float cell = abs(fract(along * 1.6) - 0.5) / 1.6;
	float dark = 1.0 - smoothstep(-grain, grain, cell - 0.075);
	dark = mix(dark, 0.24, smoothstep(0.12, 0.35, grain));
	float braid = sin(along * 190.0 + UV.x * 9.0) * (1.0 - smoothstep(0.004, 0.015, grain));
	vec3 tint = mix(vec3(1.0, 0.36, 0.055), vec3(0.028, 0.05, 0.075), dark);
	ALBEDO = tint * (1.0 + 0.16 * braid);
	ROUGHNESS = 0.62;
	SPECULAR = 0.3;
	EMISSION = tint * 0.2;
}
