shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx, shadows_disabled;
// Waterline around a floating hull: a churning foam collar, drifting foam
// streaks and small ripples running outwards while the hull bobs.
#include "res://scripts/fx/water_noise.gdshaderinc"

uniform float hull = 1.0;       // hull radius, m
uniform float stir = .3;        // 0..1 how hard the hull is moving
uniform float presence = 1.0;   // fades the whole wake in and out
uniform float extent = 8.0;
uniform float seed = 0.0;
uniform vec2 flow = vec2(.12,.05);
uniform vec3 shallow : source_color = vec3(.16,.40,.43);
uniform vec3 deep : source_color = vec3(.05,.19,.25);
uniform vec3 foam_tint : source_color = vec3(.92,.95,.96);

varying vec2 pos;

void vertex() {
	pos = VERTEX.xz;
}

void fragment() {
	float r = length(pos);
	vec2 dir = r>0.001 ? pos/r : vec2(1,0);
	float t = TIME;
	float out_ = max(r-hull,0.0);
	float edge = 1.0-smoothstep(extent*.6,extent*.97,r);

	// Ripples leaving the hull.
	float speed = 1.1+.8*stir;
	float wave = 6.0;
	float decay = exp(-out_/(1.4+2.5*stir));
	float phase = out_*wave-t*speed*wave;
	float slope = cos(phase)*decay*(.3+.6*stir);
	float lift = abs(sin(phase))*decay*(.4+.5*stir);

	// Foam collar and streaks drifting with a light current.
	vec2 p = pos-flow*t;
	vec2 warp = vec2(wn_fbm(p*.7+seed),wn_fbm(p*.7+seed+5.2))-.5;
	p += warp*1.2+seed;
	float collar = exp(-pow(out_/(.45+.6*stir),1.4));
	float trail = wn_fbm(p*.6)*exp(-out_/(2.0+2.0*stir));
	// A foam slick drifting downstream with the current.
	vec2 fdir = normalize(flow);
	float along = dot(pos,fdir);
	float side = abs(dot(pos,vec2(-fdir.y,fdir.x)));
	float slick = smoothstep(-hull,hull*.5,along)*exp(-max(along,0.0)/7.0)*exp(-side*side/(hull*hull*1.5+max(along,0.0)*.9));
	float body = collar*(.75+.25*sin(t*1.7+atan(dir.y,dir.x)*3.0))+trail*.6+slick*(.55+.4*wn_fbm(p*.9+vec2(t*.1,0)));
	float foam = wn_lace(p+vec2(0,t*.05),body,.3,length(fwidth(p)));
	foam *= smoothstep(hull*.85,hull*1.02,r);

	vec3 n = normalize(vec3(-dir.x*slope,1.0,-dir.y*slope));
	vec3 wn = normalize((VIEW_MATRIX*MODEL_MATRIX*vec4(n,0.0)).xyz);
	vec3 flat_n = normalize((VIEW_MATRIX*MODEL_MATRIX*vec4(0,1,0,0.0)).xyz);
	float facing = clamp(dot(flat_n,VIEW),0.0,1.0);
	NORMAL = normalize(mix(wn,flat_n,foam*.7));
	ALBEDO = mix(mix(shallow,deep,facing),foam_tint,foam);
	ROUGHNESS = mix(.05,.75,foam);
	SPECULAR = mix(.7,.3,foam);
	ALPHA = clamp(max(clamp(lift*1.3,0.0,.85),foam*.92),0.0,1.0)*edge*presence*smoothstep(hull*.85,hull*.95,r);
}
