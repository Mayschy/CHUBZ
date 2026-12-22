shader_type spatial;
instance uniform vec4 pulse = vec4(0.25, 0.0, 0.0, 0.0);
instance uniform vec4 accent : source_color = vec4(0.72, 1.0, 0.35, 1.0);
uniform vec3 tint : source_color = vec3(1.0, 0.7, 0.2);
uniform float own = 1.0;   // 0: glows in the player's accent colour

void fragment() {
	vec3 c = mix(accent.rgb, tint, own);
	c = mix(c, vec3(1.0, 0.09, 0.03), pulse.z);
	ALBEDO = c * 0.5;
	ROUGHNESS = 0.3;
	EMISSION = c * (1.15 + 0.5 * sin(pulse.y * mix(2.2, 12.0, pulse.z)));
}
