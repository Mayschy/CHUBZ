shader_type spatial;
render_mode cull_disabled;
// Crystals of Kryos: glassy without transparency. Light gathers in the edges and the tips, each
// cluster has its colour (COLOR.rgb), each crystal its own depth (COLOR.a).
varying float up;
varying vec4 tint;
varying float flank;

void vertex() {
	up = UV.y;
	flank = UV.x;
	tint = COLOR;
}

void fragment() {
	float rim = pow(1.-abs(dot(normalize(NORMAL),normalize(VIEW))),2.2);
	vec3 body = tint.rgb*tint.rgb;
	float vein = smoothstep(.35,.0,abs(fract(up*(2.+3.*tint.a)+flank*.37+tint.a*7.)-.5));
	ALBEDO = mix(body*.28,vec3(.86,.96,1.),.18+.5*rim*up);
	ROUGHNESS = .12+.2*vein;
	SPECULAR = .8;
	EMISSION = body*(.10+.55*up*up+.8*rim)*(.75+.5*flank)*(.8+.5*vein);
}
