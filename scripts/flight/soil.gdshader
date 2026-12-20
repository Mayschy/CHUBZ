shader_type spatial;
render_mode specular_disabled;

uniform sampler2D grit : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 tile_offset;
uniform vec3 vent = vec3(0.,-1000000.,0.);
uniform vec3 east;
uniform vec3 north;
uniform float pulse;
uniform vec3 biome;
varying vec3 local;
varying vec3 weights;

void vertex() {
	local = VERTEX;
	vec3 w = pow(abs(NORMAL),vec3(6.));
	weights = w / max(dot(w,vec3(1.)),.001);
}

float grain(vec3 p) {
	return dot(weights,vec3(texture(grit,p.yz).r,texture(grit,p.zx).r,texture(grit,p.xy).r))-.5;
}

void fragment() {
	vec3 base = COLOR.rgb;
	float near_ground = 1.-smoothstep(25.,155.,length(VERTEX));
	float sand = biome.y;
	float ice = max(biome.x,smoothstep(.72,.93,min(base.r,base.b)));
	vec3 p = local+tile_offset;
	float patch = grain(p/64.);
	float clods = grain(p/4.+patch*.13);
	float fine = grain(p*.5+clods*.07);
	float stones = smoothstep(.095,.21,clods+.32*patch);
	float ripple = sin(dot(p,vec3(7.,23.,-9.))*6.2831853/4.+patch*8.+clods*.65);
	float detail = clods*.5+fine*.46+stones*(.11+.17*biome.z)+sand*ripple*.09;
	float turf = (1.-sand)*(1.-biome.z)*(1.-ice)*smoothstep(.04,.19,patch+clods*.25);
	vec3 albedo = pow(max(base,vec3(.001)),vec3(2.2));
	ALBEDO = albedo*max(.35,.91+patch*.47+detail*near_ground*(1.-.44*ice));
	ALBEDO += vec3(.034,.024,.016)*stones*near_ground*(1.-ice);
	ALBEDO *= mix(vec3(1.),vec3(.59,.83,.44),turf);
	ALBEDO *= mix(vec3(1.),vec3(.98,.89,.76),sand);
	ROUGHNESS = .98;
	// Perturb the actual slope using screen-space derivatives of the soil height.
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 a = cross(dy,NORMAL);
	vec3 b = cross(NORMAL,dx);
	float det = dot(dx,a);
	float height = (clods*.008+fine*.0015+stones*.003+sand*ripple*.0014)*near_ground;
	vec3 slope = (dFdx(height)*a+dFdy(height)*b)*sign(det)/max(abs(det),.0000001);
	NORMAL = normalize(NORMAL-slope);
	vec3 off = local-vent;
	if (length(off)<800.) {
		vec2 q = vec2(dot(off,east),dot(off,north));
		float r = length(q);
		float angle = atan(q.y,q.x+.0001);
		// Pin the fault lines to the three steam outlets at 230 m.
		float distortion = smoothstep(0.,36.,abs(r-230.));
		float bend = grain(p/256.)*.44+patch*.026;
		float seam = abs(sin(1.5*angle+bend*distortion))*r;
		float crack = (1.-smoothstep(1.3,5.5,seam))*(1.-smoothstep(310.,425.,r));
		float pool = 1.-smoothstep(83.,105.,r+grain(p/256.)*98.+patch*24.);
		float crust = smoothstep(.015,.09,abs(grain(p/128.)+.34*patch));
		float hot = max(pool*(1.-crust*(.95-.4*pulse)),crack);
		ALBEDO *= 1.-.79*(1.-smoothstep(135.,430.,r));
		EMISSION = vec3(1.,.083,.005)*hot*(.29+3.2*pulse)*clamp(.65+patch*2.+clods,.08,1.2);
	}
}
