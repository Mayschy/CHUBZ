shader_type spatial;
// The baked Chubz suit in other colours: teal paint becomes `main`, orange and amber
// become `trim`, the keel `keel`. Wear, seams and steel stay as they were painted.
uniform sampler2D color : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D orm : filter_linear_mipmap_anisotropic;
uniform sampler2D bump : hint_normal, filter_linear_mipmap_anisotropic;
uniform vec4 main : source_color = vec4(1.0);
uniform vec4 trim : source_color = vec4(1.0);
uniform vec4 keel : source_color = vec4(1.0);

void fragment() {
	vec3 c = texture(color, UV).rgb;
	vec3 o = texture(orm, UV).rgb;
	float top = max(c.r, max(c.g, c.b)) + 1e-4;
	float teal = smoothstep(.25, .55, (min(c.g, c.b) - c.r) / top);
	float warm = smoothstep(.45, .75, (c.r - c.b) / top);
	float blue = smoothstep(.12, .35, (c.b - c.r) / top) * (1.0 - teal) * (1.0 - o.b * .5);
	float light = dot(c, vec3(.25, .6, .15));
	c = mix(c, keel.rgb * light / .22, blue);
	c = mix(c, main.rgb * light / .33, teal);
	c = mix(c, trim.rgb * light / .30, warm);
	ALBEDO = c;
	AO = o.r;
	AO_LIGHT_AFFECT = .35;
	ROUGHNESS = o.g;
	METALLIC = o.b;
	NORMAL_MAP = texture(bump, UV).rgb;
}
