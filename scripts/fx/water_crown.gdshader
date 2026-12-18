shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx, shadows_disabled;
// Splash crown: a thin translucent water sheet thrown up around the entry,
// flaring outwards, tearing into fingers at the rim and falling back.
// Mesh: open unit cylinder (radius 1, height 1, centred on the origin).
#include "res://scripts/fx/water_noise.gdshaderinc"

uniform float age = 0.0;
uniform float life = 1.4;
uniform float r0 = 1.0;
uniform float height = 2.0;
uniform float flare = 1.0;
uniform float spread = .4;      // how far the cavity rim runs out (x r0 over the life)
uniform float seed = 0.0;
uniform vec3 sheet : source_color = vec3(.80,.90,.93);
uniform vec3 white : source_color = vec3(.97,.99,1.0);
uniform vec3 glow : source_color = vec3(1.0);   // daylight tint for the light scattered in the sheet

varying float v;
varying vec2 ring;

void vertex() {
	v = clamp(VERTEX.y+.5,0.0,1.0);
	vec2 d = normalize(VERTEX.xz);
	ring = d;
	float k = clamp(age/life,0.0,1.0);
	float rise = sin(min(k*2.2,1.0)*1.5708);
	float fall = smoothstep(.45,1.0,k);
	float jag = .55+.9*wn_noise(d*2.6+seed);
	float h = height*rise*(1.0-.8*fall*fall)*jag;
	float rad = r0*(1.0+spread*sqrt(k))+flare*pow(v,1.6)*(.55+1.1*k)+flare*.35*fall*v;
	VERTEX = vec3(d.x*rad,v*h-.08,d.y*rad);
}

void fragment() {
	float k = clamp(age/life,0.0,1.0);
	// Fingers along the rim: only the top of the sheet is torn up.
	float fingers = wn_noise(ring*9.0+seed)*.6+wn_noise(ring*23.0+seed*2.0)*.4;
	float tear = smoothstep(0.0,.1,(1.0-v)-fingers*(.18+.4*k));
	// Gentle bands of thicker and thinner water; stronger towards the rim.
	float streaks = mix(1.0,.5+.5*wn_noise(vec2(atan(ring.y,ring.x)*14.0,v*2.0-age*2.5)+seed),.35+.5*v);
	float base = smoothstep(0.0,.08,v);
	// The sheet tatters as it thins: holes open from the rim downwards.
	float holes = wn_fbm(vec2(atan(ring.y,ring.x)*3.0+seed,v*2.2-age*1.5));
	tear *= smoothstep(.15,.35,holes+(1.0-v)*.55-k*.2);
	float rim = pow(1.0-clamp(abs(dot(NORMAL,VIEW)),0.0,1.0),1.4);
	float fade = 1.0-smoothstep(.55,1.0,k);
	float white_share = clamp(v*1.1+streaks*.25+(1.0-tear)*.5,0.0,1.0);
	ALBEDO = mix(sheet,white,white_share);
	EMISSION = glow*mix(sheet,white,white_share)*.22;
	ROUGHNESS = .2;
	SPECULAR = .65;
	// Thin sheet: clear low down, white and torn up at the rim.
	float body = mix(.62,.97,smoothstep(.1,.8,v))*mix(.85,1.0,rim);
	ALPHA = clamp(body*streaks*1.3*tear*base*fade,0.0,.96);
}
