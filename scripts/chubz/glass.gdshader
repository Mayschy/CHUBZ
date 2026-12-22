shader_type spatial;
// Dome: clear in the middle, bright at the silhouette, two painted highlights.
render_mode blend_mix, cull_back, depth_draw_never, shadows_disabled;

varying vec3 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - facing, 3.2);
	float turn = atan(at.x, at.z);
	float w = fwidth(at.y) + 0.002;
	// Window reflections, upper left and a short one opposite.
	float a = smoothstep(0.045, 0.030, abs(turn + 0.92 - (at.y - 1.3) * 0.35)) * smoothstep(1.12 - w, 1.14, at.y) * smoothstep(1.43 + w, 1.41, at.y);
	float b = smoothstep(0.022, 0.012, abs(turn + 0.80 - (at.y - 1.3) * 0.35)) * smoothstep(1.21 - w, 1.23, at.y) * smoothstep(1.43 + w, 1.41, at.y);
	float c = smoothstep(0.05, 0.03, abs(turn - 1.02)) * smoothstep(1.05 - w, 1.07, at.y) * smoothstep(1.17 + w, 1.15, at.y);
	float shine = max(max(a, b) * 0.42, c * 0.22);
	ALBEDO = mix(vec3(0.62, 0.86, 0.92), vec3(1.0), shine);
	ROUGHNESS = 0.04;
	SPECULAR = 0.75;
	ALPHA = clamp(0.035 + 0.50 * rim + shine, 0.0, 0.85);
	EMISSION = vec3(0.35, 0.62, 0.70) * rim * 0.22 + vec3(0.5) * shine;
}
