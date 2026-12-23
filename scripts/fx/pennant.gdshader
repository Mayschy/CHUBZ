shader_type spatial;
// A small flag in the wind: teal, one orange stripe, cut to a point.
render_mode cull_disabled, diffuse_lambert_wrap;

void vertex() {
	float away = VERTEX.x/.86;
	VERTEX.z += away*(.07*sin(away*7.-TIME*5.2)+.03*sin(away*13.-TIME*8.1));
	VERTEX.y -= .05*away*away;
	UV.x = away;
}

void fragment() {
	float edge = abs(UV.y-.5)*2.;
	if (edge>1.02-UV.x*.98) discard;
	ALBEDO = mix(vec3(.022,.34,.31),vec3(.87,.16,.03),step(abs(UV.x-.3),.07));
	ROUGHNESS = .9;
	BACKLIGHT = ALBEDO*.35;
}
