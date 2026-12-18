shader_type spatial;
// v18 cargo: tractor beam of the G-01 bay. A translucent turquoise cone with
// rings running along it (toward the emitter while pulling in), a fresnel rim,
// a slow swirl and soft ends. Mesh: a cylinder from y = 0 (emitter) to y = 1.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 tint : source_color = vec4(0.26, 1.0, 0.88, 1.0);
uniform float strength = 1.0;
uniform float rings = 7.0;
uniform float flow = 1.0;      // +1 rings run toward the emitter, -1 outward
uniform float core = 0.0;      // 1 for the bright inner core

varying float along;
varying float around;

void vertex() {
	along = VERTEX.y;
	around = atan(VERTEX.x, VERTEX.z);
}

void fragment() {
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 1.7);
	float wave = fract(along * rings + TIME * 1.35 * flow);
	float ring = smoothstep(0.62, 0.92, wave) * (1.0 - smoothstep(0.92, 1.0, wave));
	float swirl = 0.5 + 0.5 * sin(around * 5.0 - TIME * 2.6 + along * 9.0);
	float ends = smoothstep(0.0, 0.09, along) * (1.0 - smoothstep(0.82, 1.0, along));
	float a = (0.07 + 0.42 * rim + 0.5 * ring + 0.1 * swirl) * (1.0 - core) + core * (0.35 + 0.25 * ring);
	ALBEDO = mix(tint.rgb, vec3(0.85, 1.0, 0.97), core * 0.6 + ring * 0.25);
	ALPHA = clamp(a * ends * strength, 0.0, 1.0);
}
