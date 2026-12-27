shader_type spatial;
render_mode diffuse_lambert_wrap, specular_schlick_ggx;
// Broken rock of Kryos (tools/build_kryos45.py, kryos_rocks.gd): tiles from three sides in two sizes,
// matt snow on every ledge. COLOR: occlusion, inside of a cave, damp dark rock. No beds, nothing that repeats.
uniform sampler2D rock_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_orm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.);
uniform vec3 snow : source_color = vec3(.92,.95,.98);
uniform float cover = 1.;             // how much of what looks up is white
uniform float ice = 0.;               // 1: old blue ice instead of rock
uniform float white = 0.;             // 1: a drift, snow all over
varying vec3 at;
varying vec3 face;

void vertex() {
	at = VERTEX;
	face = NORMAL;
}

#define SIDE(t,p,w) (texture(t,(p).zy).rgb*(w).x+texture(t,(p).xz).rgb*(w).y+texture(t,(p).xy).rgb*(w).z)

void fragment() {
	vec3 n = normalize(face);
	vec3 w = pow(abs(n),vec3(5.));
	w /= w.x+w.y+w.z;
	vec3 near_at = at/3.2;
	vec3 far_at = at/11.+.37;
	float far = smoothstep(18.,70.,length(VERTEX));
	vec3 col = SIDE(rock_color,near_at,w);
	vec3 wide = SIDE(rock_color,far_at,w);
	col = mix(col,wide,.35+.45*far)*mix(1.,.62+1.5*wide.g,.6);
	vec3 orm = SIDE(rock_orm,near_at,w);
	float broad = SIDE(grain,at*.045,w).r-.5;
	float mid = SIDE(grain,at*.21,w).r-.5;
	float fine = SIDE(grain,at*1.7,w).r-.5;
	col *= tint;
	col *= mix(vec3(1.),vec3(.66,.70,.78),COLOR.b);
	vec3 blue = mix(vec3(.10,.29,.42),vec3(.50,.71,.82),clamp(.5+broad*1.6+mid*1.1+orm.b*.35-.15,0.,1.));
	col = mix(col,blue*(.72+.55*col.g),ice);
	// Snow stays where it is level enough; its edge follows the breaks of the rock.
	float lies = smoothstep(.60,.74,n.y+(mid*.8+broad*.5)+(orm.b-.5)*.22)*cover;
	lies = max(lies,white);
	vec3 fresh = snow*(.90+.16*fine+.14*mid);
	fresh = mix(fresh,fresh*vec3(.74,.86,1.),clamp(.35-mid*1.6,0.,1.)*.5);
	col = mix(col,fresh*fresh,lies);
	// Normals of the tiles, laid onto the face they came from.
	vec3 nx = texture(rock_normal,near_at.zy).xyz*2.-1.;
	vec3 ny = texture(rock_normal,near_at.xz).xyz*2.-1.;
	vec3 nz = texture(rock_normal,near_at.xy).xyz*2.-1.;
	vec3 bent = vec3(0.,-nx.y,nx.x)*w.x*sign(n.x)+vec3(ny.x,0.,-ny.y)*w.y+vec3(nz.x,-nz.y,0.)*w.z;
	n = normalize(n+bent*(1.-lies)*(1.-far*.7)*mix(1.,.5,ice)+vec3(mid,0.,broad)*lies*.25);
	NORMAL = normalize((VIEW_MATRIX*MODEL_MATRIX*vec4(n,0.)).xyz);
	float ao = COLOR.r;
	ALBEDO = col*mix(.40,1.,ao);
	AO = mix(orm.r,1.,lies)*mix(.18,1.,ao);
	AO_LIGHT_AFFECT = .45;
	ROUGHNESS = mix(mix(.94,.42,ice),.92,lies);
	SPECULAR = mix(.22,.5,ice*(1.-lies));
	// Light that wanders through old ice.
	EMISSION = blue*ice*(1.-lies)*.035;
}
