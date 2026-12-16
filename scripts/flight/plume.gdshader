shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_never;

uniform float power = 0.0;
varying float axial;

void vertex() {
	axial = clamp(0.5 - VERTEX.y / 3.0, 0.0, 1.0);
	float ripple = sin(axial * 37.0 - TIME * 19.0) * 0.048;
	float radius = (0.33 + 0.17 * sin(axial * 3.14) + ripple) * (1.0 - pow(axial, 3.0));
	VERTEX.xz *= radius * (0.67 + 0.33 * power);
	VERTEX.y = -axial * (0.64 + 2.45 * power) + 0.26;
}

void fragment() {
	float core = pow(abs(dot(NORMAL, VIEW)), 4.5);
	float wave = sin(32.0 * axial - 15.0 * TIME + 2.0 * sin(UV.x * 32.0));
	ALBEDO = mix(vec3(1.0,0.084,0.003), vec3(1.6,1.3,0.82), core * 1.1 + 0.03 - axial * 0.10);
	ALPHA = power * (1.0 - smoothstep(0.32,1.0,axial)) * (0.86 + wave*0.13);
}
