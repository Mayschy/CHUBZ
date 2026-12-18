shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_never, shadows_disabled, fog_disabled;
// Heat shimmer around and behind the flame: refracts what is behind it.

uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float power = 0.0;
uniform float expand = 0.0;
uniform float ground = 1000.0;
uniform float fade = 1.0;
varying float axial;
varying float spill;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x),
				   mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
			   mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x),
				   mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}

void vertex() {
	axial = clamp(0.5 - VERTEX.y, 0.0, 1.0);
	float len = 2.2 + 6.0 * power;
	float d = axial * len;
	float r = 0.5 * (1.0 + axial * 1.8);
	spill = 0.0;
	float floor_at = max(ground - 0.1, 0.05);
	if (d > floor_at) {
		spill = clamp((d - floor_at) / max(len - floor_at, 0.2), 0.0, 1.0);
		r += (d - floor_at) * 1.4;
		d = floor_at;
	}
	VERTEX.xz *= r * 2.0;
	VERTEX.y = -d;
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), VIEW));
	vec2 s = SCREEN_UV * vec2(42.0, 24.0);
	float t = TIME;
	vec2 offset = vec2(noise(vec3(s, t * 7.0)) - 0.5, noise(vec3(s + 9.0, t * 7.0 + 4.0)) - 0.5);
	float strength = power * (1.0 - expand) * facing * facing * smoothstep(0.0, 0.12, axial) * (1.0 - smoothstep(0.45, 1.0, axial));
	strength *= fade * (1.0 - 0.5 * spill);
	ALBEDO = textureLod(screen, SCREEN_UV + offset * 0.02 * strength, 0.0).rgb;
	ALPHA = smoothstep(0.0, 0.25, strength);
}
