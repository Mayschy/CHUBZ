shader_type spatial;
// Suit oscilloscope: bars jump with the wearer's excitement (0..1).
instance uniform vec4 pulse = vec4(0.25, 0.0, 0.0, 0.0);   // level, clock, alarm

varying vec3 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	vec2 p = vec2((atan(at.x, at.z) - 0.70) * 0.54 / 0.052, (at.y - 0.625) / 0.108);
	vec2 cell = vec2(floor((p.x * 0.5 + 0.5) * 7.0), floor((p.y * 0.5 + 0.5) * 15.0));
	vec2 f = fract((p * 0.5 + 0.5) * vec2(7.0, 15.0));
	float beat = 0.5 + 0.5 * sin(pulse.y * (3.0 + cell.x * 1.7) + cell.x * 2.4);
	float tall = 1.5 + (3.0 + 11.0 * pulse.x) * beat;
	float lit = step(abs(cell.y - 7.0), tall * 0.5);
	float box = smoothstep(0.08, 0.2, f.x) * smoothstep(0.92, 0.8, f.x) * smoothstep(0.1, 0.25, f.y) * smoothstep(0.9, 0.75, f.y);
	vec3 calm = mix(vec3(0.10, 0.95, 0.62), vec3(1.0, 0.16, 0.50), smoothstep(2.0, 6.0, abs(cell.y - 7.0)));
	vec3 tone = mix(calm, vec3(1.0, 0.12, 0.05), pulse.z);
	ALBEDO = vec3(0.006, 0.022, 0.028);
	ROUGHNESS = 0.08;
	EMISSION = tone * box * (0.06 + lit * 1.5);
}
