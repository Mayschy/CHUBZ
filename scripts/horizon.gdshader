shader_type sky;
uniform vec3 zenith : source_color;
uniform vec3 horizon : source_color;
uniform vec3 cloud : source_color;
uniform vec3 solar;
uniform float night;
uniform vec4 dust0;
uniform vec4 dust1;
uniform sampler2D weather : repeat_enable, filter_linear_mipmap;
uniform sampler2D planet_map : source_color, repeat_enable, filter_linear_mipmap;
uniform bool icy = false;
uniform bool map_ready = false;

uniform float space = 0.;
uniform vec3 observer = vec3(0.);
float terrain(vec3 p){
	vec3 w = pow(abs(p),vec3(4.));
	w /= max(dot(w,vec3(1.)),.001);
	vec3 uv = p*.72;
	return dot(w,vec3(texture(weather,uv.yz).r,texture(weather,uv.zx).r,texture(weather,uv.xy).r));
}

float dust_cover(vec3 n, vec4 front) {
	if (front.w <= 0.) return 0.;
	float radius = length(n-front.xyz)*300000./front.w;
	if (radius >= 1.) return 0.;
	float grit = textureLod(weather,n.yz*24.+vec2(TIME*.003,0.),0.).r;
	return (1.-smoothstep(.48,1.,radius))*(.63+.37*grit)*smoothstep(0.,3000.,front.w);
}

vec3 globe(vec3 n, float light){
	float field = terrain(n)+.12*(terrain(n*5.)-.5);
	field += .18*(1.-smoothstep(.0,.052,length(n-vec3(0.,1.,0.))));
	vec3 sea = mix(vec3(.012,.065,.185),vec3(.035,.36,.44),smoothstep(.38,.495,field));
	vec3 land = mix(vec3(.18,.32,.11),vec3(.055,.185,.085),smoothstep(.5,.63,field));
	land = mix(land,vec3(.45,.37,.25),smoothstep(.62,.73,field));
	float cap = smoothstep(.73,.82,field+.1*abs(n.z));
	vec3 ground = mix(mix(sea,land,smoothstep(.494,.5,field)),vec3(.93),cap);
	if(map_ready){
		vec2 chart = vec2(atan(n.x,n.y)/TAU+.5,.5-asin(clamp(n.z,-1.,1.))/PI);
		chart.y = clamp(chart.y,.001,.999);
		ground = textureLod(planet_map,chart,0.).rgb;
		// Restore local shoreline contrast lost to bilinear filtering.
		vec3 broad = textureLod(planet_map,chart,1.5).rgb;
		ground = clamp(ground+.38*(ground-broad),vec3(.0),vec3(1.));
		float gray = dot(ground,vec3(.2126,.7152,.0722));
		ground = mix(ground,vec3(gray),.29);
		ground = ground*vec3(.83,.88,.92)+vec3(.018,.035,.055);
	}
	float vapor = terrain(n*2.7+vec3(.1,0.,0.))+.23*terrain(n*12.);
	float density = .78*smoothstep(.64,.93,vapor);
	float altitude = smoothstep(.04,.48,space);
	vec3 mist = mix(vec3(.48,.56,.67),vec3(.96,.97,1.),smoothstep(.61,.9,vapor));
	// North is +Z. Wind the weather texture around a clear eye over the ice.
	if(n.z>.91 && altitude>0.){
		vec2 p = n.xy/.39;
		float r = length(p);
		float gust = textureLod(weather,p*.6+.3,0.).r-.5;
		float twist = 5.45*log(1.+3.*r)+.18*gust-TIME*TAU/180.;
		vec2 q = mat2(vec2(cos(twist),sin(twist)),vec2(-sin(twist),cos(twist)))*p;
		float streak = textureLod(weather,q*.32+.5,0.).r;
		float fine = textureLod(weather,q*.85+p*.85+.3,0.).r;
		float eye = smoothstep(.052,.098,r+.025*(fine-.5));
		float bands = smoothstep(.34,.72,streak+.49*(fine-.5)+.18*(1.-r));
		float core = 1.-smoothstep(.12,.32,r);
		float storm = 1.-smoothstep(.55,1.,r);
		float wall = max(core,bands)*eye;
		ground *= 1.-altitude*storm*(.52-.26*wall);
		density = mix(density,wall,storm);
		mist = mix(mist,mix(vec3(.36,.44,.55),vec3(1.),clamp(.49*wall+.80*fine,0.,1.)),storm);
	}
	ground = mix(ground,mist,density*altitude);
	float dust = max(dust_cover(n,dust0),dust_cover(n,dust1));
	ground = mix(ground,vec3(.51,.164,.042),dust*altitude);
	return ground*(.019+1.18*light);
}

uniform vec4 kryos = vec4(0.);

// Sub-pixel stars with a soft footprint, fixed in direction rather than screen space.
vec3 stars_at(vec3 p, float density, float size) {
	vec3 h = fract(floor(p)*vec3(.1031,.1030,.0973));
	h += dot(h,h.yxz+33.33);
	h = fract((h.xxy+h.yxx)*h.zyx);
	vec3 q = fract(p)-.5;
	float r2 = dot(q,q);
	float intensity = smoothstep(1.-density,1.,h.x);
	vec3 tint = mix(vec3(1.,.73,.51),vec3(.53,.73,1.),h.y);
	return tint*intensity*(.23+2.3*pow(h.z,5.))*exp(-r2/size);
}

vec3 galaxy(vec3 d, vec3 centre, float angle, float scale) {
	vec3 v = (d-normalize(centre))*scale;
	if(dot(v,v)>1.) return vec3(0.);
	vec3 east = normalize(cross(centre,vec3(0.,1.,0.)));
	vec2 q = vec2(dot(v,east),dot(v,cross(normalize(centre),east)));
	q = mat2(vec2(cos(angle),sin(angle)),vec2(-sin(angle),cos(angle)))*q;
	q.y *= 2.45;
	float r = length(q);
	float arms = .62+.38*cos(2.*atan(q.y,q.x)-10.*sqrt(r));
	return vec3(.12,.105,.087)*exp(-17.*r)+vec3(.032,.039,.056)*exp(-4.6*r)*arms;
}

vec3 deep_space(vec3 d, float mu) {
	float lat = abs(dot(d,normalize(vec3(.39,-.55,.74))));
	float band = exp(-lat*lat*29.);
	float mist = terrain(d*.54)+.33*terrain(d*2.7);
	float dust = smoothstep(.5,.91,mist);
	float lane = smoothstep(.006,.069,abs(lat-.042*dust));
	vec3 veil = mix(vec3(.011,.014,.025),vec3(.028,.021,.022),dust);
	vec3 field = vec3(.0006,.001,.0025)+veil*band*dust*(.24+.76*lane);
	field += stars_at(d*235.,.009,.032)+.37*stars_at(d*465.,.009+.021*band*dust,.047);
	field += galaxy(d,vec3(.6,.65,-.46),-.4,12.);
	field += galaxy(d,vec3(-.72,.3,.62),.65,19.);
	field += galaxy(d,vec3(.15,-.52,-.84),1.1,24.);
	float r = sqrt(max(0.,2.-2.*mu));
	vec3 corona = vec3(1.,.83,.57)*(.045*exp(-r*8.)+.54*exp(-r*42.)+1.6*exp(-r*136.));
	return field*(1.-.86*pow(mu,9.))+corona+vec3(8.,7.6,6.6)*(1.-smoothstep(.013,.0145,r));
}

vec3 frozen_world(vec3 d, vec3 sky_rgb, float visibility) {
	if(kryos.w<=0.) return sky_rgb;
	vec3 centre = kryos.xyz-observer;
	float along = dot(centre,d);
	vec3 offset = (along*d-centre)/kryos.w;
	float r2 = dot(offset,offset);
	if(along<=0. || r2>1.16 || length(centre)<kryos.w) return sky_rgb;
	vec3 n = normalize(offset-d*sqrt(max(0.,1.-r2)));
	float light = dot(n,solar);
	vec3 near_side = -normalize(kryos.xyz);
	vec3 east = normalize(cross(near_side,vec3(0.,0.,1.)));
	vec3 p = vec3(dot(east,n),dot(near_side,n),dot(cross(east,near_side),n));
	float peaks = terrain(p*.42)+.38*terrain(p*1.6)+.19*terrain(p*5.);
	float snow = smoothstep(.67,.84,peaks+.16*abs(p.z));
	vec3 rock = mix(vec3(.043,.061,.084),vec3(.22,.31,.38),smoothstep(.44,.69,peaks));
	vec3 ice = mix(rock,vec3(.79,.88,.94),snow);
	float wind = terrain(p*vec3(.28,.28,1.8)+peaks*.23);
	ice = mix(ice,vec3(.73,.82,.9),.48*smoothstep(.53,.75,wind));
	vec3 face = ice*(.024+1.18*max(light,0.));
	if(icy) face = globe(n,max(light,0.));
	float edge = exp(-abs(1.-r2)*13.)*smoothstep(-.24,.5,light);
	return mix(sky_rgb,face,visibility*(1.-smoothstep(.976,1.014,r2)))+vec3(.12,.34,.57)*edge*visibility;
}


void sky() {
	vec3 d = EYEDIR;
	vec3 up = length(observer)>.9 ? normalize(observer) : vec3(0.,1.,0.);
	float elevation = max(dot(d,up),0.);
	float mu = max(0.,dot(d,solar));
	vec3 sky_color = mix(horizon,zenith,1.-exp(-elevation*3.4));
	vec3 sunlight = mix(vec3(1.,.51,.22),vec3(1.,.94,.83),smoothstep(.04,.55,dot(solar,up)));
	sky_color += sunlight*(pow(mu,12.)*.32 + pow(mu,320.)*.65 + 6.*smoothstep(.99989,.99994,mu))*(1.-night);
	// Sample the direction on a sphere. Tangent-plane projection stretched clouds near the horizon.
	vec3 beyond = deep_space(d,mu);
	float sky_view = smoothstep(.015,.23,elevation);
	sky_color += beyond*night*sky_view;
	sky_color = frozen_world(d,sky_color,sky_view*mix(.34,.95,night));
	float n = terrain(d*.83) + .21*terrain(d*2.7) + .065*terrain(d*7.1);
	float cover = smoothstep(.58,.8,n)*smoothstep(.025,.27,elevation);
	vec3 vapor = cloud*mix(1.24,.63,smoothstep(.56,.91,n));
	vec3 result = mix(sky_color,vapor,cover*.88);
	if(length(observer)>.9){
		vec3 void_color = frozen_world(d,beyond,1.);
		result = mix(result,void_color,1.-pow(1.-space,2.7));
		float b = dot(observer,d);
		float disc = b*b-dot(observer,observer)+1.;
		if(b<0. && disc>=0.){
			vec3 n = normalize(observer-d*(b+sqrt(disc)));
			float light = max(dot(n,solar),0.);
			float rim = pow(1.-clamp(-dot(n,d),0.,1.),3.);
			vec3 surface = mix(globe(n,light),vec3(.23,.48,.78)*(.04+light),rim);
			if(icy){
				float ridges = terrain(n*.42)+.38*terrain(n*1.6)+.19*terrain(n*5.);
				surface = mix(vec3(.085,.12,.17),vec3(.76,.87,.96),smoothstep(.66,.84,ridges+.16*abs(n.z)))*(.06+light);
				surface += vec3(.12,.22,.35)*rim;
			}
			result = mix(surface,horizon,exp(-space*15.)*rim);
		} else if (b<0.){
			float day = max(dot(normalize(observer-d*b),solar),0.);
			result += vec3(.12,.42,1.)*exp(-abs(disc)*74.)*(.06+day)*space;
		}
	}
	COLOR = result;
}
