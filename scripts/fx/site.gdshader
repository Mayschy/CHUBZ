shader_type spatial;
// Buildings of tools/site_kit.py. COLOR.rgb paint (square root), COLOR.a baked occlusion,
// UV = roughness, metal. Soft grime, streaks and dust come from one tiling noise.
render_mode diffuse_lambert_wrap, specular_schlick_ggx;
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 dust : source_color = vec4(.42,.38,.30,1.);   // what settles near the ground
uniform float dust_height = 1.6;
uniform float grime = 1.0;
uniform vec4 cover : source_color = vec4(.93,.97,1.,1.);   // snow or sand lying on top
uniform float cover_amount = 0.0;
varying vec3 at;
varying vec3 face;

void vertex() {
	at = VERTEX;
	face = NORMAL;
}

vec3 tri(vec3 p, vec3 w, float k) {
	return texture(grain,p.zy*k).rgb*w.x+texture(grain,p.xz*k).rgb*w.y+texture(grain,p.xy*k).rgb*w.z;
}

void fragment() {
	vec3 n = normalize(face);
	vec3 w = pow(abs(n),vec3(4.));
	w /= w.x+w.y+w.z;
	float broad = tri(at,w,.043).r;
	float fine = tri(at,w,.31).r;
	float runs = texture(grain,vec2((abs(n.x)>abs(n.z) ? at.z : at.x)*.19,at.y*.011)).r;
	float up = smoothstep(.55,.9,n.y);
	float ao = COLOR.a;
	vec3 paint = COLOR.rgb*COLOR.rgb;
	paint *= 1.+(broad-.72)*.42*grime+(fine-.72)*.16*grime;
	// Rain streaks on walls, dirt in the corners, dust along the ground.
	paint *= 1.-smoothstep(.60,.42,runs)*.20*grime*(1.-abs(n.y));
	paint = mix(paint,paint*vec3(.52,.48,.44),smoothstep(.62,.18,ao)*.55*grime);
	float low = (1.-smoothstep(0.,dust_height,at.y+fine*.9-.5))*(1.-up);
	paint = mix(paint,dust.rgb,low*.42*grime);
	float lies = cover_amount*smoothstep(.62-.35*cover_amount,.9,n.y+(broad-.72)*1.1);
	paint = mix(paint,cover.rgb*(.9+.14*fine),lies);
	ALBEDO = paint*mix(.45,1.,ao);
	AO = mix(.25,1.,ao);
	AO_LIGHT_AFFECT = .35;
	ROUGHNESS = clamp(mix(UV.x+(fine-.72)*.35,.9,max(lies,low*.6)),.08,1.);
	METALLIC = UV.y*(1.-lies)*(1.-low*.6);
	SPECULAR = .4;
}
