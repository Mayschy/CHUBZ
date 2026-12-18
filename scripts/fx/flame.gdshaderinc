// One layer of a rocket flame drawn on an open unit cylinder (y -0.5..0.5,
// nozzle at the top). Included by flame.gdshader (additive glow) and
// flame_body.gdshader (BODY: alpha-blended, keeps its colour against a
// bright sky). All lengths are in the exhaust node's local metres.
// layer 0: white-hot core with shock diamonds
// layer 1: turbulent flame (body + glow)
// layer 2: translucent outer plume that balloons out in thin air

uniform float layer = 1.0;
uniform float power = 0.0;      // smoothed throttle 0..1
uniform float expand = 0.0;     // 0 sea level .. 1 vacuum
uniform float flicker = 0.5;    // smoothed random jitter 0..1
uniform float seed = 0.0;
uniform float ground = 1000.0;  // distance from the nozzle to the ground along the flame
uniform float fade = 1.0;       // overall opacity (distance and quality fade)

varying float axial;    // 0 at the nozzle .. 1 at the tail (before the ground clamp)
varying float depth_m;  // metres from the nozzle along the flame
varying float length_m;
varying float spill;    // 0 free flame .. 1 spread out over the ground
varying vec3 ring;      // unit direction around the axis (seamless noise input)

float hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x),
				   mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
			   mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x),
				   mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}

float fbm(vec3 p) {
	return 0.55 * noise(p) + 0.3 * noise(p * 2.03 + 7.1) + 0.15 * noise(p * 4.1 + 3.3);
}

// Layer length in metres for throttle p and expansion e.
float layer_length(float l, float p, float e) {
	if (l < 0.5) return (0.45 + 1.25 * p) * (1.0 - 0.35 * e);
	if (l < 1.5) return (0.9 + 3.9 * p) * (1.0 + 0.25 * e);
	return (1.8 + 5.2 * p) * (1.0 + 1.1 * e);
}

void vertex() {
	axial = clamp(0.5 - VERTEX.y, 0.0, 1.0);
	vec2 rd = normalize(VERTEX.xz + vec2(1e-5));
	ring = vec3(rd.x, 0.0, rd.y);
	float p = power;
	float e = expand;
	length_m = layer_length(layer, p, e);
	float d = axial * length_m;
	float r;
	if (layer < 0.5) {
		r = 0.24 * (1.0 - pow(axial, 1.6)) * (0.75 + 0.25 * p) * (1.0 + 1.2 * e * axial);
	} else if (layer < 1.5) {
		float bulge = 0.22 * sin(min(axial * 2.4, 3.14159)) * (1.0 - e);
		r = 0.33 * (1.0 + bulge) * (0.8 + 0.2 * p);
		r *= 1.0 - pow(axial, 2.2) * 0.8 * (1.0 - e);
		r += e * 0.38 * d * (1.0 - 0.4 * axial);
		// Pinch where the shock diamonds sit (dense air only).
		r *= 1.0 - 0.07 * (1.0 - e) * p * (0.5 + 0.5 * cos(d * 6.5));
	} else {
		r = 0.36 * (1.0 + axial * 0.8) + d * (0.08 + 0.85 * e * (1.0 - 0.45 * axial));
		r *= 1.0 - pow(axial, 3.0) * 0.55 * (1.0 - e);
	}
	// Turbulent wobble grows towards the tail.
	vec3 nq = vec3(ring.x * 1.3 + seed, d * 1.6 - TIME * 8.0, ring.z * 1.3);
	float w = noise(nq) - 0.5;
	r *= 1.0 + w * 0.32 * axial * (layer > 0.5 ? 1.0 : 0.25);
	// The flame hits the ground: everything past it fans out over the pad.
	spill = 0.0;
	float floor_at = max(ground - 0.06, 0.05);
	if (d > floor_at) {
		float over = d - floor_at;
		spill = clamp(over / max(length_m - floor_at, 0.2), 0.0, 1.0);
		r += over * (layer < 0.5 ? 0.6 : 1.5);
		d = floor_at - over * 0.06 * (1.0 - spill);
	}
	depth_m = d;
	VERTEX.xz = ring.xz * r;
	VERTEX.y = -d;
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), VIEW));
	float p = power;
	float e = expand;
	float air = 1.0 - e;
	vec3 hot = vec3(1.0, 0.96, 0.86);
	vec3 yellow = vec3(1.0, 0.76, 0.3);
	vec3 orange = vec3(1.0, 0.43, 0.09);
	vec3 red = vec3(0.75, 0.15, 0.04);
	float t = TIME;
	float along = axial * length_m;
	vec3 q = vec3(ring.x * 1.6 + seed, along * 2.4 - t * 12.0, ring.z * 1.6 + t * 1.3);
	float turb = fbm(q);
	float tint = smoothstep(0.1, 1.0, p);   // throttle: red-orange .. yellow-white
	vec3 col;
	float a;
	if (layer < 0.5) {
		float body = pow(facing, 1.3);
		float diamonds = 0.5 + 0.5 * cos(along * 9.0 - 0.6);
		diamonds = pow(diamonds, 6.0) * air * tint * smoothstep(0.08, 0.2, axial) * (1.0 - smoothstep(0.5, 0.8, axial));
		col = mix(mix(yellow, hot, tint) * 1.4, vec3(0.55, 0.6, 1.0), smoothstep(0.55, 1.0, axial) * 0.45);
		col += hot * diamonds * 1.6;
		a = body * (1.0 - smoothstep(0.45, 1.0, axial)) * (0.82 + 0.18 * flicker) * (0.75 + 0.25 * diamonds + 0.25 * (1.0 - axial));
		a *= (1.0 - spill) * (1.0 - spill);
	} else if (layer < 1.5) {
		vec3 warm = mix(red, orange, tint);
		float licks = smoothstep(0.2, 0.68, turb + 0.5 * (1.0 - axial) - 0.12);
		float tail = 1.0 - smoothstep(0.35, 1.0, axial);
#ifdef BODY
		float body = smoothstep(0.0, 0.65, facing);
		vec3 centre = mix(mix(orange, yellow, tint), warm, smoothstep(0.05, 0.65, axial));
		// Edges of the flame run redder than its middle.
		col = mix(warm * 0.85, centre, smoothstep(0.2, 0.8, facing));
		col *= 0.88 + 0.22 * tint;
		a = body * tail * licks * mix(0.85, 0.16, e);
		col = mix(col, vec3(1.0, 0.7, 0.55), e * 0.6);
		a *= mix(1.0, (1.0 - spill) * (1.0 - spill), 0.85);
#else
		float body = pow(facing, 1.8);
		col = mix(mix(yellow, hot, tint), orange, smoothstep(0.1, 0.75, axial));
		float diamonds = 0.5 + 0.5 * cos(along * 6.5);
		diamonds = pow(diamonds, 5.0) * air * smoothstep(0.06, 0.18, axial) * (1.0 - smoothstep(0.4, 0.7, axial));
		col += hot * diamonds * 1.8 * tint;
		a = body * tail * licks * (0.45 + 0.25 * flicker) * (1.0 - 0.72 * e);
		a *= (1.0 - spill) * (1.0 - spill);
#endif
	} else {
		float body = pow(facing, 1.2);
		float wisps = smoothstep(0.15, 0.85, turb);
		float start = smoothstep(0.0, 0.1, axial);
#ifdef BODY
		col = mix(vec3(1.0, 0.6, 0.26), vec3(0.78, 0.68, 0.62), smoothstep(0.1, 0.6, axial));
		col = mix(col, vec3(0.82, 0.78, 1.0), e * 0.8);
		a = body * (1.0 - smoothstep(0.12, 1.0, axial)) * (0.4 + 0.6 * wisps) * (0.3 + 0.2 * p);
		a *= start * (1.0 - 0.75 * e * smoothstep(0.0, 0.5, axial)) * (1.0 - 0.45 * e);
		a *= 1.0 - spill;
#else
		col = mix(orange * 0.9, vec3(0.55, 0.5, 1.0), e);
		a = body * (1.0 - smoothstep(0.08, 0.7, axial)) * wisps * (0.2 + 0.15 * e) * start * (1.0 - spill);
#endif
	}
	// Break the flame fanning out over the ground into ragged tongues.
	a *= mix(1.0, 0.35 + 1.1 * turb, smoothstep(0.0, 0.15, spill));
	ALBEDO = col;
	ALPHA = clamp(a * smoothstep(0.0, 0.12, p) * fade, 0.0, 1.0);
}
