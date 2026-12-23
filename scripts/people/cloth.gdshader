shader_type spatial;
// Clothes of tools/build_people.py. COLOR.rgb paint (square root), COLOR.a baked shade,
// UV = roughness, metal. `push`: how far the hem swings (x, z), how much of the piece
// may move, a clock. Stiff pieces leave it at zero.
render_mode diffuse_lambert_wrap, specular_schlick_ggx;
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
instance uniform vec4 push = vec4(0.0);
varying vec3 at;
varying vec3 face;

void vertex() {
	at = VERTEX;
	face = NORMAL;
	float hang = smoothstep(.95, .05, VERTEX.y);
	hang *= hang * push.z;
	float a = atan(VERTEX.x, VERTEX.z);
	float ripple = sin(push.w * 2.3 + a * 3.0 + VERTEX.y * 5.0) * .55 + sin(push.w * 3.7 - a * 5.0) * .3;
	VERTEX.xz += hang * (push.xy + normalize(VERTEX.xz + vec2(1e-4)) * ripple * .035);
}

void fragment() {
	vec3 w = pow(abs(face), vec3(4.0));
	w /= w.x + w.y + w.z;
	vec3 p = at * 3.1;
	float soft = texture(grain, p.zy).r * w.x + texture(grain, p.xz).r * w.y + texture(grain, p.xy).r * w.z;
	p *= 4.3;
	float fine = texture(grain, p.zy).r * w.x + texture(grain, p.xz).r * w.y + texture(grain, p.xy).r * w.z;
	vec3 c = COLOR.rgb * COLOR.rgb;
	c *= mix(.80, 1.10, soft) * mix(.86, 1.06, fine);
	c *= mix(.42, 1.0, COLOR.a);
	ALBEDO = c;
	ROUGHNESS = clamp(UV.x + (soft - .7) * .25, .08, 1.0);
	METALLIC = UV.y;
	SPECULAR = mix(.22, .5, smoothstep(.75, .4, UV.x));
	AO = COLOR.a;
	AO_LIGHT_AFFECT = .4;
}
