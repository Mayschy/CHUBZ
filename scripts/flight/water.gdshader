shader_type spatial;
render_mode specular_schlick_ggx;
// Cheap lake surface: two scrolling ripple fields, fresnel tint, no extra passes.
uniform vec3 deep : source_color = vec3(.05,.19,.25);
uniform vec3 shallow : source_color = vec3(.16,.40,.43);

uniform float orbit_fade = 0.;

void fragment() {
	vec2 p = UV;
	float t = TIME;
	vec2 g = vec2(cos(p.x*.31+t*1.1)+cos(p.y*.23-t*.8+p.x*.07), cos(p.y*.37+t*.9)+cos(p.x*.19+t*.7-p.y*.05));
	g += .5*vec2(cos(p.x*1.7-t*2.3+p.y*.9), cos(p.y*1.9+t*2.1-p.x*.8));
	float fade = exp(-length(VERTEX)*.0025);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX*vec4(g.x,0.,g.y,0.)).xyz*.045*fade);
	float facing = clamp(dot(NORMAL,VIEW),0.,1.);
	ALBEDO = mix(shallow,deep,facing);
	ROUGHNESS = .07;
	METALLIC = .0;
	SPECULAR = .62*(1.-smoothstep(0.,.04,orbit_fade));
}
