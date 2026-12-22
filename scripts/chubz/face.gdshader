shader_type spatial;
// The Chubz face: every feature is a distance field on the front of the dome,
// so moods blend smoothly and stay sharp in the 512 px portraits.
// Units are metres on the head: x along the arc, y above the neck.
render_mode cull_back;

instance uniform vec4 eye = vec4(1.0, 1.0, 0.0, 1.0);   // open, size, happy arc, lid cut
instance uniform vec4 look = vec4(0.0);                 // gaze x, gaze y, squint, white of the eye
instance uniform vec4 brow = vec4(0.0);                 // height, tilt, weight, wink
instance uniform vec4 lips = vec4(0.036, 0.0, 0.0, 0.0); // half width, open, curve, wobble
instance uniform vec4 extra = vec4(0.8, 0.0, 0.0, 0.0); // blush, teeth, tears, heat (-1 queasy .. 1 red)
instance uniform vec4 more = vec4(0.0);                 // star, dizzy, sweat, clock

const vec3 INK = vec3(0.006, 0.007, 0.012);
varying vec3 at;
varying vec3 dir;

void vertex() {
	at = VERTEX;
	dir = NORMAL;
}

float segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
}

float ellipse(vec2 p, vec2 r) {
	float k = length(p / r);
	float g = length(p / (r * r));
	return k * (k - 1.0) / max(g, 1e-3);
}

float drop(vec2 p, float r) {
	// Round below, pointed above.
	float w = r * clamp(1.0 - p.y / (r * 2.4), 0.0, 1.0);
	return p.y > 0.0 ? abs(p.x) - w * step(p.y, r * 2.4) + max(0.0, p.y - r * 2.4) : length(p) - r;
}

float star(vec2 p, float r) {
	// Five straight-sided points.
	const vec2 k1 = vec2(0.809017, -0.587785);
	const vec2 k2 = vec2(-0.809017, -0.587785);
	p.x = abs(p.x);
	p -= 2.0 * max(dot(k1, p), 0.0) * k1;
	p -= 2.0 * max(dot(k2, p), 0.0) * k2;
	p.x = abs(p.x);
	p.y -= r;
	vec2 ba = 0.45 * vec2(0.587785, 0.809017) - vec2(0.0, 1.0);
	float h = clamp(dot(p, ba) / dot(ba, ba), 0.0, r);
	return length(p - ba * h) * sign(p.y * ba.x - p.x * ba.y);
}

float cover(float d, float w) {
	return 1.0 - smoothstep(-w, w, d);
}

void fragment() {
	vec3 low = vec3(0.93, 0.235, 0.004);
	vec3 high = vec3(1.0, 0.475, 0.018);
	vec3 skin = mix(low, high, smoothstep(-0.06, 0.30, at.y));
	skin = mix(skin, vec3(0.86, 0.045, 0.012), max(0.0, extra.w) * (0.35 + 0.5 * smoothstep(0.1, 0.46, at.y)));
	skin = mix(skin, vec3(0.44, 0.55, 0.10), max(0.0, -extra.w) * 0.62);
	vec3 n = normalize(dir);
	float rough = 0.36;
	float gloss = 0.5;
	vec3 glow = vec3(0.0);
	if (at.z > 0.02) {
		vec2 p = vec2(atan(at.x, at.z) * 0.415, at.y);
		float w = max(length(vec2(dFdx(p.x), dFdy(p.x))), length(vec2(dFdx(p.y), dFdy(p.y)))) * 0.9 + 1e-5;
		float side = p.x < 0.0 ? -1.0 : 1.0;
		// Cheeks: soft airbrush with a firm core.
		vec2 c = p - vec2(side * 0.262, 0.158 + 0.012 * eye.z);
		float cheek = length(c * vec2(1.0, 1.08));
		float puff = 0.040 + 0.010 * clamp(extra.x - 0.8, -0.5, 1.0);
		skin = mix(skin, vec3(1.0, 0.055, 0.36), clamp(extra.x, 0.0, 1.0) * (0.88 * cover(cheek - puff, max(w, 0.004)) + 0.25 * (1.0 - smoothstep(puff, puff * 1.9, cheek))));
		// Eyes.
		float wink = side > 0.0 ? brow.w : 0.0;
		float arc = clamp(eye.z + wink, 0.0, 1.0);
		vec2 q = p - vec2(side * 0.200, 0.232) - look.xy * vec2(0.030, 0.026);
		vec2 still = p - vec2(side * 0.200, 0.232);
		float open = max(eye.x, 0.07);
		float white = clamp(look.w, 0.0, 1.0);
		vec2 ball = vec2(0.043, 0.050) * eye.y;
		vec2 iris = ball * mix(1.0, 0.52, white);
		vec2 shut = vec2(1.0 + 0.18 * (1.0 - open), open);
		float d = ellipse(q, iris * mix(shut, vec2(1.0), white));
		// ^ ^ and > < are strokes; blending the fields morphs one into the other.
		vec2 h = still + vec2(0.0, 0.020);
		float bend = abs(length(h) - 0.047) - 0.0125;
		float ends = length(vec2(abs(h.x) - 0.047, h.y)) - 0.0125;
		d = mix(d, h.y > 0.0 ? bend : ends, arc);
		vec2 g = vec2(still.x * side, still.y);
		float pinch = min(segment(g, vec2(0.046, 0.034), vec2(-0.032, 0.0)), segment(g, vec2(0.046, -0.034), vec2(-0.032, 0.0))) - 0.0125;
		d = mix(d, pinch, clamp(look.z, 0.0, 1.0));
		float plain = (1.0 - arc) * (1.0 - clamp(look.z, 0.0, 1.0)) * (1.0 - more.y);
		// Lid: a slanted cut that follows the brow.
		float lid = still.y - (0.056 * eye.y * eye.w * 1.2 - 0.004) - still.x * side * brow.y * 0.75;
		if (white > 0.01) {
			float sclera = ellipse(still, (vec2(0.062, 0.070) * eye.y) * vec2(1.0, open) * mix(0.75, 1.0, white));
			sclera = max(sclera, lid);
			skin = mix(skin, INK, cover(sclera - 0.0075, w) * plain * step(0.05, white));
			float in_white = cover(sclera, w) * plain * smoothstep(0.0, 0.25, white);
			skin = mix(skin, vec3(0.93, 0.95, 0.96), in_white);
			rough = mix(rough, 0.12, in_white);
			d = max(d, sclera);
		}
		d = mix(d, max(d, lid), plain);
		if (more.y > 0.01) {
			// Knocked out: two turning spirals.
			float r = length(still);
			float turn = fract(r / 0.021 - side * atan(still.y, still.x) / 6.28319 + more.w * 1.3);
			float spiral = max((abs(turn - 0.5) - 0.24) * 0.021, r - 0.062);
			d = mix(d, spiral, more.y);
		}
		float ink = cover(d, w);
		skin = mix(skin, INK, ink);
		rough = mix(rough, 0.07, ink);
		gloss = mix(gloss, 0.8, ink);
		// Beads: round the normal and add two painted lights.
		float bead = ink * plain * smoothstep(0.25, 0.7, open);
		n = normalize(n + bead * vec3(q.x / iris.x, q.y / iris.y, 0.0) * 0.55);
		float spark = cover(length(q - vec2(-0.014, 0.019) * eye.y) - 0.0125 * eye.y * mix(1.0, 0.7, white), w);
		spark = max(spark, cover(length(q - vec2(0.015, -0.017) * eye.y) - 0.0058 * eye.y, w));
		if (more.x > 0.01) {
			float twinkle = star(q, 0.034 * eye.y * more.x * (1.0 + 0.12 * sin(more.w * 9.0 + side)));
			spark = max(spark * (1.0 - more.x), cover(twinkle, w));
		}
		glow += vec3(0.95, 0.98, 1.0) * spark * bead * 0.85;
		skin = mix(skin, vec3(0.95), spark * bead);
		// Brows only appear with a feeling behind them.
		if (brow.z > 0.02) {
			vec2 b = still - vec2(0.0, 0.090 + brow.x * 0.03);
			float tilt = brow.y * side * 0.030;
			float bd = segment(b, vec2(-0.040, -tilt), vec2(0.040, tilt)) - 0.0125 * brow.z;
			skin = mix(skin, vec3(0.16, 0.028, 0.004), cover(bd, w));
		}
		// Mouth: a stroke that opens into a cavity.
		vec2 m = p - vec2(0.0, 0.186 - lips.y * 0.35);
		float half_w = max(lips.x, 0.004);
		float cx = clamp(m.x, -half_w, half_w);
		float k = cx / half_w;
		float line_y = lips.z * 0.030 * (k * k - 0.35) + lips.w * 0.008 * sin(cx * 95.0 + more.w * 11.0);
		float stroke = length(vec2(m.x - cx, m.y - line_y)) - 0.0088;
		float md = stroke;
		if (lips.y > 0.003) {
			float cut = clamp(lips.z, -1.0, 1.0);
			vec2 o = vec2(m.x, m.y - line_y * 0.4 + cut * lips.y * 0.45);
			float cavity = ellipse(vec2(o.x, o.y - cut * lips.y * 0.55), vec2(half_w, lips.y * (1.0 + 0.55 * abs(cut))));
			cavity = max(cavity, (o.y - lips.y * (1.35 - 0.85 * max(0.0, cut))));
			cavity = max(cavity, (-o.y - lips.y * (1.6 - 1.1 * max(0.0, -cut))));
			cavity -= 0.007;
			md = mix(stroke, cavity, smoothstep(0.003, 0.018, lips.y));
			float hole = cover(md, w);
			skin = mix(skin, vec3(0.115, 0.004, 0.012), hole);
			float gum = cover(md + 0.007, w) * smoothstep(0.008, 0.02, lips.y);
			float tongue = cover(ellipse(o - vec2(0.0, -lips.y * (0.95 + 0.4 * max(0.0, cut)) + 0.004 * sin(more.w * 14.0) * step(0.5, eye.z)), vec2(half_w * 0.66, lips.y * 0.72)), w);
			skin = mix(skin, vec3(0.92, 0.10, 0.13), gum * tongue * (1.0 - step(0.75, extra.y)));
			if (extra.y > 0.01) {
				float grit = step(0.75, extra.y);
				float row = mix(cover(o.y * -1.0 + lips.y * 0.18, w), 1.0, grit);
				float gap = smoothstep(0.0012, 0.0012 + w, abs(fract(m.x / 0.021 + 0.5) - 0.5) * 0.021);
				float bite = mix(1.0, smoothstep(0.0012, 0.0012 + w, abs(o.y)), grit);
				skin = mix(skin, vec3(0.93, 0.92, 0.86) * mix(0.35, 1.0, gap * bite), gum * row * min(1.0, extra.y * 2.0));
			}
			rough = mix(rough, 0.2, hole);
		} else {
			skin = mix(skin, INK, cover(md, w));
		}
		// Tears run over the cheeks; sweat slides down the temple.
		if (extra.z > 0.01) {
			float wet = 0.0;
			for (int i = 0; i < 2; i++) {
				float t = fract(more.w * 0.62 + float(i) * 0.5 + (side > 0.0 ? 0.23 : 0.0));
				vec2 e = still - vec2(side * (0.012 + 0.030 * t), -0.045 - 0.19 * t * t);
				wet = max(wet, cover(drop(e, 0.0165 * extra.z * smoothstep(0.0, 0.18, t) * (1.0 - smoothstep(0.9, 1.0, t)) + 1e-4), w));
			}
			float pool = cover(ellipse(still + vec2(0.0, 0.047 * eye.y * open), vec2(0.036, 0.011) * extra.z), w);
			wet = max(wet, pool);
			skin = mix(skin, vec3(0.12, 0.62, 1.0), wet * 0.9);
			glow += vec3(0.05, 0.20, 0.32) * wet;
			rough = mix(rough, 0.05, wet);
		}
		if (more.z > 0.01) {
			float t = fract(more.w * 0.42);
			vec2 e = p - vec2(0.335, 0.36 - 0.17 * t);
			float s = cover(drop(e, 0.021 * more.z * smoothstep(0.0, 0.15, t) * (1.0 - smoothstep(0.85, 1.0, t)) + 1e-4), w);
			skin = mix(skin, vec3(0.35, 0.80, 1.0), s * 0.92);
			glow += vec3(0.06, 0.18, 0.24) * s;
			rough = mix(rough, 0.05, s);
		}
	}
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n, 0.0)).xyz);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	ALBEDO = skin;
	ROUGHNESS = rough;
	SPECULAR = gloss;
	// Cheap translucency: the silhouette of the jelly keeps a warm light.
	EMISSION = glow + skin * (0.05 + 0.32 * rim);
}
