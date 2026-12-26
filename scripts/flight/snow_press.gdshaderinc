// Footprints and trails in the snow, read from the press maps that snow_tracks.gd paints
// around the camera. Four maps, each four times as wide as the one before.
// The marks are part of the ground's own shading: nothing lies on it, floats or flickers.

uniform sampler2D press_0 : repeat_disable, filter_linear, hint_default_transparent;
uniform sampler2D press_1 : repeat_disable, filter_linear, hint_default_transparent;
uniform sampler2D press_2 : repeat_disable, filter_linear, hint_default_transparent;
uniform sampler2D press_3 : repeat_disable, filter_linear, hint_default_transparent;
uniform vec3 press_at;                // origin of the plane, relative to the relief's anchor
uniform vec3 press_east = vec3(1.,0.,0.);
uniform vec3 press_south = vec3(0.,0.,1.);
uniform vec4 press_view[4];           // centre of each map on the plane, width, 1 when painted
uniform int press_levels = 0;

vec3 press_read(int level, vec2 q) {
	vec2 uv = (q-press_view[level].xy)/press_view[level].z+.5;
	if (level==0) return textureLod(press_0,uv,0.).rgb;
	if (level==1) return textureLod(press_1,uv,0.).rgb;
	if (level==2) return textureLod(press_2,uv,0.).rgb;
	return textureLod(press_3,uv,0.).rgb;
}

// Height against the untouched snow, metres.
float press_height(int level, vec2 q) {
	vec3 s = press_read(level,q);
	return (s.g-s.r)*.1;
}

// Share of map `level` at a point: inside its border, and not finer than the pixel.
float press_share(int level, vec2 q, float pixel) {
	vec2 off = abs(q-press_view[level].xy)/press_view[level].z;
	float inside = 1.-smoothstep(.40,.48,max(off.x,off.y));
	float texel = press_view[level].z/1024.;
	return inside*(level<3 ? 1.-smoothstep(1.6,3.6,pixel/texel) : 1.)*press_view[level].w;
}

struct Press {
	vec2 slope;       // of the marks along east and south
	float bed;        // firmly pressed snow
	float rim;        // loose snow thrown up beside it
	float depth;      // metres below the snow
	float shadow;     // cast by the rims and walls
};

// `eye` points to the camera and `sun` to the sun, both as (east, south, up).
Press press_sample(vec2 q, vec2 qx, vec2 qy, vec3 eye, vec3 sun, float dist) {
	Press o = Press(vec2(0.),0.,0.,0.,0.);
	float pixel = sqrt(length(qx)*length(qy));
	int level = 0;
	float share = 0.;
	for (; level<4; level++) {
		share = press_share(level,q,pixel);
		if (share>.004) break;
	}
	if (level>3) return o;
	// The next map is wider and coarser. Without a mark near here in it there is none at all.
	int next = min(level+1,3);
	vec3 rough = press_read(next,q);
	float grain_1 = press_view[next].z/1024.*1.5;
	float any = rough.r+rough.g;
	if (level<2) any += dot(press_read(next,q+vec2(grain_1,0.)).rg+press_read(next,q-vec2(grain_1,0.)).rg
		+press_read(next,q+vec2(0.,grain_1)).rg+press_read(next,q-vec2(0.,grain_1)).rg,vec2(1.));
	if (any<.002 && share>.99) return o;
	for (int k=0;k<2;k++) {
		int m = k==0 ? level : next;
		float w = k==0 ? share : (level==3 ? 0. : (1.-share)*press_share(next,q,0.));
		if (w<.01) continue;
		float texel = press_view[m].z/1024.;
		vec2 at = q;
		if (m==0 && dist<12.) {
			// Look down into the print: march along the ray from the top of the rims.
			vec2 run = eye.xy/max(eye.z,.16);
			float near = 1.-smoothstep(7.,12.,dist);
			float before = .02-press_height(0,q+run*.02*near);
			for (int i=1;i<11;i++) {
				float ray = .02-.008*float(i);
				float gap = ray-press_height(0,q+run*ray*near);
				if (gap<=0.) { at = q+run*(ray+.008*gap/min(gap-before,-.0001))*near; break; }
				before = gap;
			}
		}
		vec3 s = press_read(m,at);
		float h = (s.g-s.r)*.1;
		vec2 slope = vec2(press_height(m,at+vec2(texel,0.))-press_height(m,at-vec2(texel,0.)),
			press_height(m,at+vec2(0.,texel))-press_height(m,at-vec2(0.,texel)))/(2.*texel);
		o.slope += slope*w;
		o.bed += s.b*w;
		o.rim += s.g*w;
		o.depth += s.r*.1*w;
		if (m<3 && sun.z>.01) {
			// Walls and rims throw a shadow into the mark when the sun is low.
			vec2 way = sun.xy/max(length(sun.xy),.001);
			float climb = sun.z/max(length(sun.xy),.001);
			float hide = 0.;
			float t = texel*1.2;
			for (int i=0;i<6;i++) {
				hide = max(hide,(press_height(m,at+way*t)-h-t*climb)/(.004+t*.10));
				t *= 1.55;
			}
			o.shadow += clamp(hide,0.,1.)*w;
		}
	}
	return o;
}
