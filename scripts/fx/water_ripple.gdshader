shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx, shadows_disabled;
// Splash footprint on a lake: expanding ripple trains that catch the sky,
// a churned foam patch and a foam ring that spreads, breaks up and fades.
// Drawn on a flat quad a few cm above the opaque lake surface (water.gdshader).
#include "res://scripts/fx/water_noise.gdshaderinc"

uniform float age = 0.0;        // seconds since impact
uniform float life = 6.0;       // seconds until fully gone
uniform float power = 1.0;      // 0.25..1.6 splash strength
uniform float r0 = 1.0;         // radius of the cavity / hull footprint, m
uniform float extent = 12.0;    // half size of the quad, m
uniform float seed = 0.0;
uniform vec3 shallow : source_color = vec3(.16,.40,.43);
uniform vec3 deep : source_color = vec3(.05,.19,.25);
uniform vec3 foam_tint : source_color = vec3(.93,.96,.97);
uniform vec3 milk_tint : source_color = vec3(.45,.68,.68);

varying vec2 pos;

void vertex() {
	pos = VERTEX.xz;
}

void fragment() {
	float r = length(pos);
	vec2 dir = r>0.001 ? pos/r : vec2(1,0);
	float t = age;
	float k = clamp(t/life,0.0,1.0);
	float edge = 1.0-smoothstep(extent*.72,extent*.98,r);

	// Ripple trains: three packets launched a little apart, front speed ~1.8-3 m/s.
	float slope = 0.0;
	float lift = 0.0;
	for (int i=0;i<3;i++) {
		float ti = t-float(i)*.32;
		if (ti<=0.0) continue;
		float front = r0+(1.5+1.1*power)*ti*(1.0-.04*ti);
		float width = .5+.55*ti;
		float d = r-front;
		float env = exp(-d*d/(width*width))*step(-width*2.4,d);
		float wave = 7.5/(1.0+.18*ti*(1.0+float(i)));
		float amp = (.55+.45*power)/(1.0+.55*ti)/(1.0+.5*float(i));
		slope += env*amp*cos(d*wave);
		lift += env*amp*abs(sin(d*wave));
	}
	slope *= 1.0-smoothstep(.55,1.0,k);
	lift *= 1.0-smoothstep(.55,1.0,k);

	// Foam: churned patch over the cavity plus a ring that runs out and breaks up.
	float fr = (r0*(1.15+.5*power)+(.8+1.6*power)*sqrt(t))*(1.0+.16*(wn_noise(dir*2.2+seed)-.5));
	float fw = .25+.22*power+.16*t;
	float ring = exp(-pow((r-fr)/fw,2.0));
	float patch_ = (1.0-smoothstep(fr*.45,fr*.9,r))*(1.0-smoothstep(.0,.45,k))*.85;
	vec2 drift = dir*t*.35;
	vec2 warp = vec2(wn_fbm(pos*.7+seed),wn_fbm(pos*.7+seed+5.2))-.5;
	vec2 q = pos+warp*1.2-drift+seed;
	float broad = wn_fbm(pos*.45+seed);
	float body = max(ring,patch_)*(.55+.75*broad);
	float thresh = mix(.24,.72,pow(k,1.3));
	float foam = wn_lace(q,body,thresh,length(fwidth(q)));
	foam *= 1.0-smoothstep(.7,1.0,k);
	foam *= smoothstep(r0*.55,r0*.9,r);
	// Aerated, milky water under and around the foam.
	float milk = clamp(body*1.1,0.0,1.0)*(1.0-smoothstep(.35,1.0,k))*smoothstep(r0*.4,r0*.8,r);

	// Lit ripple normal (model space, plane normal is +Y).
	vec3 n = normalize(vec3(-dir.x*slope*.55,1.0,-dir.y*slope*.55));
	vec3 wn = normalize((VIEW_MATRIX*MODEL_MATRIX*vec4(n,0.0)).xyz);
	vec3 flat_n = normalize((VIEW_MATRIX*MODEL_MATRIX*vec4(0,1,0,0.0)).xyz);
	float facing = clamp(dot(flat_n,VIEW),0.0,1.0);
	vec3 water = mix(shallow,deep,facing);

	NORMAL = normalize(mix(wn,flat_n,foam*.7));
	ALBEDO = mix(mix(water,milk_tint,milk*.8),foam_tint,foam);
	ROUGHNESS = mix(.05,.75,foam);
	SPECULAR = mix(.7,.3,foam);
	float ripple_alpha = clamp(lift*1.4,0.0,.92);
	ALPHA = clamp(max(max(ripple_alpha,milk*.75),foam*.95),0.0,1.0)*edge;
}
