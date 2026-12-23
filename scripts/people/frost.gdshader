shader_type spatial;
// The dome of somebody who has been outside for years: rime from the collar up and
// from the edges in, a clear patch in front of the face.
render_mode blend_mix, cull_back, depth_draw_never, shadows_disabled;
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.6);
	float turn = atan(at.x, at.z);
	vec2 p = vec2(turn * .5, at.y);
	float n = texture(grain, p * 1.3).r * .6 + texture(grain, p * 5.0).r * .4;
	// Distance from the wiped patch: wide, a little lopsided.
	float away = length(vec2(turn * .50 + .02, (at.y - 1.20) * 1.1));
	float rime = smoothstep(.26, .62, away + (n - .72) * .75);
	float needles = smoothstep(.80, .95, texture(grain, vec2(turn * 1.7 + at.y * .6, at.y * 1.1) * 2.3).r);
	rime = clamp(rime * (.62 + .5 * n) + needles * smoothstep(.12, .3, away) * .35, 0.0, 1.0);
	ALBEDO = mix(vec3(.62, .86, .92), vec3(.90, .96, 1.0), rime);
	ROUGHNESS = mix(.05, .75, rime);
	SPECULAR = .6;
	ALPHA = clamp(.035 + .45 * rim + rime * .80, 0.0, .90);
	EMISSION = vec3(.35, .55, .65) * rim * .12;
}
