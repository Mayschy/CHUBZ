// v0.0.22 flora: vertex-coloured vegetation with a cheap wind sway.
// UV.x = sway weight (0 at the root, 1 at the tips). COLOR = sRGB vertex colour
// times the MultiMesh instance tint. Positions are worked in world space.
uniform float sway = 0.12;          // metres at a tip of weight 1
uniform float gust = 1.0;           // wind speed factor
uniform float fade_near = 0.0;      // 0: no distance fade
uniform float fade_far = 0.0;
uniform float roughness_value = 0.86;

void vertex() {
	vec3 c = COLOR.rgb;
	COLOR.rgb = mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), lessThan(c, vec3(0.04045)));
	if (UV.y > 0.5 && INSTANCE_CUSTOM.a > 0.0) {
		// Petals: the spot's colour (MultiMesh custom data, sRGB).
		vec3 t = INSTANCE_CUSTOM.rgb;
		COLOR.rgb *= mix(pow((t + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), t * (1.0 / 12.92), lessThan(t, vec3(0.04045)));
	}
	vec3 root = MODEL_MATRIX[3].xyz;
	float w = UV.x;
	if (w > 0.0) {
		float phase = dot(root, vec3(0.071, 0.037, 0.053));
		float t = TIME * gust;
		float s = sin(t * 1.7 + phase) * 0.65 + sin(t * 3.1 + phase * 2.3) * 0.35;
		VERTEX += vec3(s, 0.0, cos(t * 1.3 + phase) * 0.45) * (sway * w * w);
	}
	if (fade_far > 0.0) {
		// Along the ground; from above things stay in sight about twice as long.
		vec3 way = root - CAMERA_POSITION_WORLD;
		vec3 up = normalize(MODEL_MATRIX[1].xyz);
		float h = dot(way, up);
		float k = 1.0 - smoothstep(fade_near, fade_far, max(length(way - up * h), abs(h) * 0.55));
		VERTEX = root + (VERTEX - root) * k;
	}
}

void fragment() {
#ifdef TWO_SIDED
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
#endif
	ALBEDO = COLOR.rgb;
	ROUGHNESS = roughness_value;
	SPECULAR = 0.22;
}
