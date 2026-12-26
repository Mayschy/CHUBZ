shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;
// Draws one mark into the press maps of snow_tracks.gd, in metres on the tangent plane.
// R: depth, G: rim above the snow (both .1 m units), B: how firmly pressed.
// INSTANCE_CUSTOM: half of the way from start to end, then two packed numbers, each an
// angle plus 8 * integer: (start angle, code) and (end angle, start width + 64 * end width).
// COLOR.a: birth on the snow clock.

uniform float now;
uniform float life = 360.;
varying vec4 spot;        // across and along in metres, half width, length
varying vec2 place;
varying flat vec4 kind;    // is a foot, start cap, end cap, strength
varying flat float fresh;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx)*.1031);
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);
}

void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	float code = floor(c.z/8.);
	float wide = floor(c.w/8.);
	float a0 = c.z-code*8.;
	float a1 = c.w-wide*8.;
	kind = vec4(mod(code,2.),mod(floor(code/2.),2.),mod(floor(code/4.),2.),floor(code/16.)/8.);
	float w0 = mod(wide,64.)/64.;
	float w1 = floor(wide/64.)/64.;
	float far_end = step(0.,VERTEX.y);
	float side = sign(VERTEX.x);
	float len = length(c.xy)*2.;
	vec2 ahead = c.xy/max(len*.5,.0001);
	float angle = mix(a0,a1,far_end);
	float hw = mix(w0,w1,far_end);
	float along = mix(0.,len,far_end);
	float grow = kind.x>.5 ? .10 : .24;
	grow += 1./max(length(CANVAS_MATRIX[0].xy),.001)*.9;
	float cap = far_end>.5 ? kind.z*(hw+grow) : -kind.y*(hw+grow);
	if (kind.x>.5) cap = far_end>.5 ? grow : -grow;
	vec2 across = vec2(cos(angle),sin(angle));
	place = ahead*(along-len*.5+cap)+across*side*(hw+grow);
	spot = vec4(side*(hw+grow),along+cap,hw,len);
	fresh = clamp((now-COLOR.a)/life,0.,1.);
	VERTEX = place;
	COLOR = vec4(1.);
}

void fragment() {
	float texel = max(length(dFdx(place)),length(dFdy(place)));
	// Wind fills a mark from the edges: it gets shallow first and then goes.
	float keep = 1.-smoothstep(.35,1.,fresh);
	float worn = smoothstep(.05,.8,fresh);
	float power = kind.w*keep;
	if (kind.x>.5) {
		float aa = .010+texel*.75+.02*worn;
		vec2 p = vec2(spot.x,spot.y-spot.w*.5);
		float r = spot.z;
		// The sole: a drum with a longer toe.
		float reach = p.y>0. ? 1.10 : 1.;
		float d = length(vec2(p.x,p.y/reach))-r;
		d += (noise(place*38.)-.5)*.010;
		float bed = 1.-smoothstep(-aa,aa,d);
		float tread = smoothstep(-.25,.35,cos(p.y/r*7.4))*(1.-smoothstep(r*.62,r*.78,abs(p.x)))*smoothstep(.0,-.02,d+.012);
		tread *= 1.-smoothstep(.012,.03,texel);
		float soft = .022+texel*.8;
		float rim = exp(-pow((d-.024)/soft,2.))*(.022/soft);
		rim *= (.45+.9*noise(place*21.+7.))*(1.-.45*clamp(p.y/r,-1.,1.));
		float amount = min(1.,r*2./max(texel,.001)*.7);
		float cover = bed*.6*amount*keep;
		COLOR = vec4((.42-.18*tread)*bed*power*amount,.15*rim*power*(1.-.6*worn),bed*(1.-.25*tread)*keep*min(1.,kind.w)*amount*.9,cover);
	} else {
		float over = max(kind.y*max(0.,-spot.y),kind.z*max(0.,spot.y-spot.w));
		float d = length(vec2(spot.x,over))-spot.z;
		float ragged = noise(place*5.5)*.6+noise(place*17.)*.4;
		d += (ragged-.5)*.07;
		float aa = .030+texel*.6+.03*worn;
		float bed = 1.-smoothstep(-.05-aa,-.01+aa*.6,d);
		// The skirt's hem drags fine lines along the way.
		float sway = noise(place*.7)*2.4;
		float line = noise(vec2(spot.x*24.+sway,noise(place*1.3)*.8))*.65+noise(vec2(spot.x*61.+sway,4.))*.35;
		line = (line-.5)*(1.-smoothstep(.02,.10,texel));
		float edge = smoothstep(.22,.03,-d);
		float depth = (.50+.10*edge+.26*line)*bed;
		float soft = .055+texel*.8;
		float rim = exp(-pow((d-.055)/soft,2.))*(.055/soft)*(.30+1.05*ragged);
		float cover = (1.-smoothstep(.02+aa,.12+aa,d))*keep*min(1.,.5+kind.w*.5);
		COLOR = vec4(depth*power,.34*rim*power*(1.-.55*worn),bed*(.82+.5*line)*keep*min(1.,kind.w),cover);
	}
}
