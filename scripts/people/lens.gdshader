shader_type spatial;
// Thick polished glass: nearly clear in the middle, bright towards the rim.
render_mode blend_mix, cull_back, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color = vec4(.62, .86, .92, .06);

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.4);
	ALBEDO = mix(tint.rgb, vec3(1.0), rim * .4);
	ROUGHNESS = .04;
	SPECULAR = .8;
	ALPHA = clamp(tint.a + .42 * rim, 0.0, .8);
	EMISSION = tint.rgb * rim * .16;
}
