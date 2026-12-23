shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
// Cold gas from a small nozzle: a white fan, dense at the mouth, gone at the end.
// UV.y runs 0 at the mouth to 1, UV.x around the cone.
instance uniform float power = 0.0;
instance uniform float seed = 0.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
varying float along;

void vertex() {
	along = UV.y;
	// The fan opens and shortens a little with every pulse of the valve.
	float beat = 0.9 + 0.1 * sin(TIME * 71.0 + seed * 13.0);
	VERTEX.xz *= 0.8 + 0.35 * along * beat;
	VERTEX.xz *= 1.0 + 0.16 * along * sin(UV.x * 25.13 + along * 9.0 - TIME * 47.0 + seed * 9.0);
	VERTEX.y *= (0.45 + 0.55 * power) * beat;
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float cloud = texture(grain, vec2(UV.x * 2.0 + seed, UV.y * 0.9 - TIME * 3.4)).r;
	cloud = smoothstep(0.28, 0.78, cloud + 0.25 - 0.35 * along);
	float core = exp(-along * 5.5);
	float haze = pow(1.0 - along, 1.7) * (0.12 + 1.15 * cloud);
	ALBEDO = tint;
	ALPHA = clamp((core * 0.9 + haze * 0.55) * smoothstep(0.02, 0.62, facing) * (0.35 + 0.65 * power), 0.0, 1.0);
	ALPHA *= smoothstep(1.0, 0.75, along);
}
