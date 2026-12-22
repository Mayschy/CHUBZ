shader_type spatial;
render_mode unshaded, shadows_disabled;
// The little window behind the crew camera: a cartoon of what is outside.
uniform float height = 0.;                 // metres above the ground
uniform float space = 0.;                  // 0 in thick air .. 1 above it
uniform float dark = 0.;
uniform float rush = 0.;                   // clouds that went by, driven by the climb
uniform float glow = 0.;                   // re-entry fire
uniform vec3 land : source_color = vec3(.33,.56,.25);
uniform vec3 air : source_color = vec3(.36,.70,.95);

float hash(vec2 p){ return fract(sin(dot(p,vec2(12.99,78.23)))*43758.5); }

float puff(vec2 p, vec2 at, float r){
	float d = length((p-at)*vec2(1.,1.7));
	d = min(d,length((p-at-vec2(r*.8,r*.15))*vec2(1.,1.6))+r*.25);
	d = min(d,length((p-at+vec2(r*.8,r*.12))*vec2(1.,1.6))+r*.32);
	return 1.-smoothstep(r*.72,r*.80,d);
}

void fragment(){
	vec2 p = vec2(UV.x-.5,.5-UV.y)*2.;
	float r = length(p);
	if(r>1.) discard;
	vec3 day = mix(mix(air,vec3(1.),.45*(1.-smoothstep(-.8,.7,p.y))),vec3(.03,.05,.13),dark*.92);
	vec3 col = mix(day,vec3(.010,.013,.040),space);
	// Stars.
	vec2 cell = p*7.;
	vec2 id = floor(cell);
	vec2 off = fract(cell)-.5-(vec2(hash(id),hash(id+7.))-.5)*.6;
	float seen = max(space,dark*.8);
	col += vec3(1.,.95,.85)*smoothstep(.10,.02,length(off))*step(.55,hash(id+3.))*seen*(.7+.3*sin(TIME*2.+hash(id)*40.));
	// Ground, bending into a globe.
	float bend = mix(.05,.62,space);
	float line = mix(-.30,-.62,smoothstep(0.,60000.,height))-p.x*p.x*bend+.05*sin(p.x*5.+1.)*(1.-smoothstep(300.,6000.,height));
	float soil = smoothstep(line+.012,line-.012,p.y);
	vec3 ground = mix(land,mix(vec3(.08,.30,.55),land,step(.45,fract(sin(floor(p.x*3.+p.y*4.))*7.3))),space*.8)*mix(1.,.16,dark);
	ground *= .82+.18*smoothstep(line-.5,line,p.y);
	col = mix(col,ground,soil);
	col += air*exp(-max(p.y-line,0.)*mix(5.,16.,space))*(1.-soil)*(.35+.5*space)*(1.-dark*.7);
	// Clouds fall past while climbing.
	float airy = (1.-space)*smoothstep(150.,900.,height);
	for(int i=0;i<3;i++){
		float t = rush+float(i)*.37;
		float lap = floor(t);
		vec2 at = vec2(hash(vec2(lap,float(i)))*1.7-.85,1.45-fract(t)*2.9);
		col = mix(col,mix(vec3(1.),vec3(.16,.19,.32),dark),puff(p,at,.30+.12*hash(vec2(lap,9.)))*airy*.92);
	}
	float fire = .5+.5*sin(p.x*9.+TIME*23.)*sin(p.y*5.-TIME*31.);
	col = mix(col,mix(vec3(1.,.32,.06),vec3(1.,.83,.35),fire),glow*(.72+.25*fire));
	// Glass: dark rim and a painted shine.
	col *= mix(1.,.42,smoothstep(.80,1.,r));
	float shine = smoothstep(.05,.0,abs(p.x+p.y*.55+.62)-.07)*smoothstep(.98,.90,r);
	ALBEDO = col+shine*.13;
}
