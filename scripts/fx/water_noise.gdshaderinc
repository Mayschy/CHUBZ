// Small value-noise helpers shared by the water and debris shaders.
float wn_hash(vec2 p) {
	p = fract(p*vec2(123.34,456.21));
	p += dot(p,p+45.32);
	return fract(p.x*p.y);
}

float wn_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f*f*(3.0-2.0*f);
	return mix(mix(wn_hash(i),wn_hash(i+vec2(1,0)),u.x),mix(wn_hash(i+vec2(0,1)),wn_hash(i+vec2(1,1)),u.x),u.y);
}

float wn_fbm(vec2 p) {
	float s = 0.0;
	float a = .5;
	for (int i=0;i<4;i++) {
		s += a*wn_noise(p);
		p = p*2.03+vec2(17.1,9.7);
		a *= .5;
	}
	return s;
}

// Bubbly foam cells: bright rims around darker centres, 0..1.
float wn_foam(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y=-1;y<=1;y++) {
		for (int x=-1;x<=1;x++) {
			vec2 g = vec2(float(x),float(y));
			vec2 o = vec2(wn_hash(i+g),wn_hash(i+g+vec2(7.3,1.9)));
			float d = length(g+o-f);
			if (d<d1) { d2 = d1; d1 = d; } else if (d<d2) { d2 = d; }
		}
	}
	return clamp(1.0-(d2-d1)*1.9,0.0,1.0);
}

// Sea foam from a 0..1 `body` field (how much foam belongs here): soft patches
// at metre scale, lacy veins around bubble holes at decimetre scale. `px` is
// the size of a pixel in metres (length(fwidth(q))): fine detail fades to its
// average where it would only shimmer.
float wn_lace(vec2 q, float body, float thresh, float px) {
	float patches = wn_fbm(q*.8);
	float coarse = wn_foam(q*2.6);
	float fine = max(wn_foam(q*5.5+3.0),wn_foam(q*11.0+7.0)*.8);
	fine = mix(fine,.6,clamp(px*11.0-.4,0.0,1.0));
	coarse = mix(coarse,.55,clamp(px*5.0-.5,0.0,1.0));
	float veins = coarse*.45+fine*.55;
	float stuff = body*(.3+.8*patches)*(.35+.75*veins);
	float f = smoothstep(thresh,thresh+.14,stuff);
	return clamp(f*(.75+.25*fine),0.0,1.0);
}
