shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled;
// E-40 Aurora (scripts/flight/exhaust.gd). One shader for every sheet of the plume:
// 0 injector face, 1 core, 2 inner sheath, 3 outer sheath, 4 halo, 5 travelling
// shock rings, 6 ignition ring, 7 bloom. Premultiplied: `cover` hides what is behind,
// so stacked sheets settle at their own colour and never add up to white.
uniform int layer = 1;
uniform float drive = 0.0;     // throttle as drawn, 0..1
uniform float charge = 0.0;    // capacitors before the snap, 0..1
uniform float snap = 9.0;      // s since ignition
uniform float expand = 0.0;    // 0 sea level .. 1 vacuum
uniform float ground = 1000.0; // m to the ground along the plume
uniform float seed = 0.0;
varying vec3 spot;
varying float t;
varying float metres;
varying float spill;

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1137));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x * 7.13);
}

float noise(vec2 x) {
	vec2 i = floor(x);
	vec2 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float kick() { return snap < 0.0 ? 0.0 : exp(-snap * 6.0); }

float reach() {
	float air = 1.0 - expand;
	float full = layer == 1 ? 1.5 + 4.6 * drive : layer == 2 ? 1.4 + 5.4 * drive : layer == 3 ? 1.6 + 7.0 * drive : 2.0 + 9.0 * drive;
	return full * (1.0 - 0.38 * air + 0.75 * expand * expand) * (1.0 + 0.5 * kick());
}

void vertex() {
	spot = VERTEX;
	t = 0.0;
	metres = 0.0;
	spill = 0.0;
	float air = 1.0 - expand;
	if (layer >= 1 && layer <= 4) {
		t = clamp(0.5 - VERTEX.y, 0.0, 1.0);
		vec2 dir = normalize(VERTEX.xz);
		float span = reach();
		float d = t * span;
		float r;
		if (layer == 1) {
			r = 0.5 * (1.0 - 0.42 * smoothstep(0.0, 0.9, d)) * (1.0 - pow(t, 2.2)) + 0.05 * expand * d;
			r *= 1.0 + 0.13 * air * cos(d * 4.6) * (1.0 - t);
		} else if (layer == 2) {
			r = 0.86 - 0.3 * smoothstep(0.0, 1.6, d) * (1.0 - 0.75 * expand) + d * (0.02 + 0.19 * expand);
			r *= 1.0 + 0.09 * air * cos(d * 4.6 + 0.6) * (1.0 - t);
		} else if (layer == 3) {
			r = 0.98 + d * (0.045 + 0.29 * expand * (1.0 - 0.35 * t));
		} else {
			r = 1.08 + d * (0.1 + 0.42 * expand * (1.0 - 0.4 * t));
		}
		r *= 1.0 + 0.05 * t * (noise(vec2(d * 1.7 - TIME * 13.0, seed + float(layer))) - 0.5);
		float stop = max(ground - 0.05, 0.05);
		if (d > stop) {
			float over = d - stop;
			spill = clamp(over / max(span - stop, 0.2), 0.0, 1.0);
			r += over * 1.2;
			d = stop - over * 0.05 * (1.0 - spill);
		}
		metres = t * span;
		VERTEX = vec3(dir.x * r, -d, dir.y * r);
	} else if (layer == 5) {
		// UV: (across the band, ring number); NORMAL.y tells the flat strip from the upright one.
		float age = fract(TIME * (0.8 + 0.5 * drive) + UV.y);
		float d = 0.25 + age * (2.2 + 5.6 * drive) * (0.65 + 0.8 * expand);
		float r = 0.9 + d * (0.06 + 0.26 * expand);
		float wide = (UV.x - 0.5) * (0.22 + 0.5 * age);
		t = age;
		spill = step(ground, d);
		VERTEX = vec3(VERTEX.x * (r + wide * NORMAL.y), -d - wide * (1.0 - NORMAL.y), VERTEX.z * (r + wide * NORMAL.y));
	} else if (layer == 7) {
		// Pulled to the camera: a bloom has no cut line against the hull.
		vec3 eye = (MODELVIEW_MATRIX * vec4(0.0, -0.7, 0.0, 1.0)).xyz;
		eye *= max(0.2, 1.0 - 2.4 / max(length(eye), 0.1));
		eye.xy += VERTEX.xy * (1.0 + 0.8 * kick());
		VERTEX = (inverse(MODELVIEW_MATRIX) * vec4(eye, 1.0)).xyz;
	}
}

void fragment() {
	const vec3 HOT = vec3(0.84, 1.0, 1.0);
	const vec3 CYAN = vec3(0.12, 0.8, 1.0);
	const vec3 BLUE = vec3(0.07, 0.3, 1.0);
	const vec3 VIOLET = vec3(0.4, 0.2, 0.95);
	float burst = kick();
	float push = sqrt(drive);
	vec3 light = vec3(0.0);
	float cover = 0.0;
	if (layer == 0) {
		float r = length(spot.xz);
		float around = atan(spot.z, spot.x);
		float d = abs(r - 0.87);
		float lit = max(push, 0.32 * charge * charge);
		light = CYAN * exp(-d * 4.8) * (1.0 - smoothstep(1.2, 1.98, r)) * 0.75 * lit;
		light += mix(CYAN, HOT, 0.55) * (1.0 - smoothstep(0.07, 0.15, d)) * 1.25 * lit;
		light += CYAN * exp(-r * r * 9.0) * 0.8 * push;
		// Arcs: a restless filament along the ring and short strokes from the hub to it.
		float beat = floor(TIME * 17.0);
		float path = 0.87 + 0.3 * (noise(vec2(around * 7.0, beat * 3.7 + seed)) - 0.5);
		float arc = (1.0 - smoothstep(0.004, 0.03, abs(r - path))) * smoothstep(0.45, 0.8, noise(vec2(around * 1.9 + beat, seed)));
		for (int i = 0; i < 3; i++) {
			float at = hash(vec2(beat + float(i) * 17.0, seed)) * TAU;
			float off = around - at - 0.7 * (noise(vec2(r * 11.0, beat + float(i))) - 0.5);
			off = abs(mod(off + PI, TAU) - PI) * r;
			arc += (1.0 - smoothstep(0.004, 0.026, off)) * smoothstep(0.3, 0.36, r) * (1.0 - smoothstep(0.82, 0.95, r));
		}
		light += mix(CYAN, HOT, 0.7) * min(arc, 1.0) * (0.9 * charge * (1.0 - push) + 0.55 * push);
		light *= 1.0 + 0.8 * burst;
		cover = clamp(max(light.g, light.b), 0.0, 0.85);
	} else if (layer <= 4) {
		float facing = abs(dot(normalize(NORMAL), VIEW));
		vec2 dir = normalize(spot.xz);
		float side = atan(dir.y, dir.x);
		// Folded so that the pattern closes around the axis.
		vec2 q = vec2(abs(side) * 2.6 + seed, metres * 0.8 - TIME * (7.0 + 5.0 * drive));
		float streak = noise(vec2(q.x * 2.2, q.y * 0.45)) * 0.6 + noise(q * vec2(4.0, 1.0)) * 0.4;
		float wave = 0.5 + 0.5 * cos(TAU * (metres * 0.42 - TIME * (2.6 + 2.2 * drive)));
		float pulse = pow(wave, 7.0) * smoothstep(0.02, 0.12, t);
		float front = snap < 0.0 ? 0.0 : exp(-pow((metres - snap * 26.0) * 0.9, 2.0)) * exp(-snap * 2.5);
		float gone = 1.0 - smoothstep(0.55, 1.0, t);
		if (layer == 1) {
			float a = pow(facing, 2.6) * exp(-2.5 * t) * gone;
			float knot = pow(0.5 + 0.5 * cos(metres * 4.6 - 0.5), 4.0) * (1.0 - expand) * (1.0 - t);
			light = mix(CYAN, mix(HOT, CYAN, smoothstep(0.05, 0.6, t)), smoothstep(0.25, 0.95, facing)) * a * (0.95 + 0.3 * pulse + 0.35 * knot);
			cover = a * 0.72;
		} else if (layer == 2) {
			float a = pow(facing, 1.2) * exp(-2.9 * t) * gone * (0.55 + 0.6 * streak);
			light = mix(CYAN, BLUE, smoothstep(0.0, 0.6, t)) * a * (0.62 + 0.75 * pulse);
			light += HOT * a * pulse * 0.22;
			cover = a * 0.42;
		} else if (layer == 3) {
			// Brightest at its rim: a thin wall of gas seen edge-on.
			float rim = smoothstep(0.0, 0.18, facing) * (1.0 - 0.62 * facing);
			float a = rim * exp(-3.0 * t) * gone * smoothstep(0.25, 0.75, streak);
			light = mix(mix(CYAN, BLUE, 0.45), VIOLET, smoothstep(0.05, 0.6, t)) * a * (0.5 + 0.6 * pulse);
			cover = a * 0.2;
		} else {
			float a = facing * facing * exp(-3.4 * t) * gone;
			light = mix(BLUE, VIOLET, smoothstep(0.0, 0.5, t)) * a * (0.2 + 0.12 * expand);
			cover = a * 0.07;
		}
		light += mix(CYAN, HOT, 0.5) * front * facing * facing * gone * (layer == 4 ? 0.0 : layer == 1 ? 0.5 : 0.2);
		float level = push * (1.0 + 0.55 * burst) * (0.97 + 0.03 * sin(TIME * 31.0)) * (1.0 - spill) * (1.0 - spill);
		light *= level;
		cover *= level;
	} else if (layer == 5) {
		float edge = sin(PI * UV.x);
		float a = edge * edge * edge * smoothstep(0.0, 0.12, t) * pow(1.0 - t, 1.8) * push * (1.0 - spill);
		light = mix(mix(HOT, CYAN, 0.45), BLUE, smoothstep(0.0, 0.6, t)) * a * 0.5;
		cover = a * 0.3;
	} else if (layer == 6) {
		float r = length(spot.xz);
		float at = 1.0 + max(snap, 0.0) * 11.0;
		float a = exp(-pow((r - at) / (0.09 + 0.5 * max(snap, 0.0)), 2.0)) * exp(-max(snap, 0.0) * 6.5) * step(0.0, snap);
		a *= 1.0 - smoothstep(4.4, 5.0, r);
		light = mix(HOT, CYAN, smoothstep(0.0, 0.25, snap)) * a * 1.1;
		cover = a * 0.4;
	} else {
		float r = length(spot.xy);
		float a = max(0.0, 1.0 - r / 2.6);
		a *= a * a;
		light = mix(BLUE, CYAN, 0.55) * a * (0.3 * push + 0.3 * charge * charge * (1.0 - push)) + mix(HOT, CYAN, 0.35) * a * a * burst * 0.65;
		cover = a * burst * 0.35;
	}
	ALBEDO = light;
	ALPHA = clamp(cover, 0.0, 1.0);
}
