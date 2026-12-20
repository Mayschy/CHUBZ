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

void sky() {
	vec3 d = EYEDIR;
	vec3 up = length(observer)>.9 ? normalize(observer) : vec3(0.,1.,0.);
	float elevation = max(dot(d,up),0.);
	float mu = max(0.,dot(d,solar));
	vec3 sky_color = mix(horizon,zenith,1.-exp(-elevation*3.4));
	vec3 sunlight = mix(vec3(1.,.51,.22),vec3(1.,.94,.83),smoothstep(.04,.55,dot(solar,up)));
	sky_color += sunlight*(pow(mu,12.)*.32 + pow(mu,320.)*.65 + 6.*smoothstep(.99989,.99994,mu))*(1.-night);
	// Sample the direction on a sphere. Tangent-plane projection stretched clouds near the horizon.
	vec3 cell = fract(floor(d*970.)*vec3(.1031,.1030,.0973));
	cell += dot(cell,cell.yxz+33.33);
	float stars = fract((cell.x+cell.y)*cell.z);
	sky_color += vec3(smoothstep(.998,.99999,stars)*night*elevation);
	float n = terrain(d*.83) + .21*terrain(d*2.7) + .065*terrain(d*7.1);
	float cover = smoothstep(.58,.8,n)*smoothstep(.025,.27,elevation);
	vec3 vapor = cloud*mix(1.24,.63,smoothstep(.56,.91,n));
	vec3 result = mix(sky_color,vapor,cover*.88);
	if(length(observer)>.9){
		vec3 void_color = vec3(.0006,.001,.004)+vec3(.85,.94,1.)*smoothstep(.997,.99999,stars);
		void_color += vec3(1.,.96,.79)*(pow(mu,80.)*.26+9.*smoothstep(.99984,.99994,mu));
		result = mix(result,void_color,1.-pow(1.-space,2.7));
		float b = dot(observer,d);
		float disc = b*b-dot(observer,observer)+1.;
		if(b<0. && disc>=0.){
			vec3 n = normalize(observer-d*(b+sqrt(disc)));
			float light = max(dot(n,solar),0.);
			float rim = pow(1.-clamp(-dot(n,d),0.,1.),3.);
			vec3 surface = mix(globe(n,light),vec3(.23,.48,.78)*(.04+light),rim);
			result = mix(surface,horizon,exp(-space*15.)*rim);
		} else if (b<0.){
			float day = max(dot(normalize(observer-d*b),solar),0.);
			result += vec3(.12,.42,1.)*exp(-abs(disc)*74.)*(.06+day)*space;
		}
	}
	COLOR = result;
}
