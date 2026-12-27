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
uniform sampler2D polar_map : source_color, repeat_disable, filter_linear_mipmap;
// Slopes and heights (globe_bake.gd, _relief_row) and cloud thickness (bake_globe.gd).
uniform sampler2D relief_map : repeat_enable, filter_linear_mipmap;
uniform sampler2D polar_relief : repeat_disable, filter_linear_mipmap;
uniform sampler2D cloud_map : repeat_enable, filter_linear_mipmap;
// Milky Way and nebulae around the galactic plane, five times too bright (bake_globe.gd).
uniform sampler2D deep_map : source_color, repeat_enable, filter_linear_mipmap;
// Kryos: slopes, dark rock .. snow, blue cracks (from .25 up).
uniform sampler2D kryos_map : repeat_enable, filter_linear_mipmap;
uniform bool deep_ready = false;
uniform bool icy = false;
uniform bool map_ready = false;
uniform bool relief_ready = false;
// Light on the terrain mesh below the camera, for a seamless hand-over during ascent.
uniform vec3 beam = vec3(1.2,1.15,1.05);
uniform vec3 fill = vec3(.3,.37,.45);
uniform vec3 vents[4];

uniform float space = 0.;
uniform vec3 observer = vec3(0.);
const float RADIUS_M = 300000.;
const float CAP = .56;
const float DECK = .021;       // cloud height in planet radii, exaggerated

float terrain(vec3 p){
	vec3 w = pow(abs(p),vec3(4.));
	w /= max(dot(w,vec3(1.)),.001);
	vec3 uv = p*.72;
	return dot(w,vec3(texture(weather,uv.yz).r,texture(weather,uv.zx).r,texture(weather,uv.xy).r));
}

float field(vec3 n, float scale, float lod){
	vec3 w = pow(abs(n),vec3(4.));
	w /= max(dot(w,vec3(1.)),.001);
	vec3 p = n*scale;
	return dot(w,vec3(textureLod(weather,p.yz,lod).r,textureLod(weather,p.zx,lod).r,textureLod(weather,p.xy,lod).r));
}

float dust_cover(vec3 n, vec4 front) {
	if (front.w <= 0.) return 0.;
	float radius = length(n-front.xyz)*300000./front.w;
	if (radius >= 1.) return 0.;
	float grit = textureLod(weather,n.yz*24.+vec2(TIME*.003,0.),0.).r;
	return (1.-smoothstep(.48,1.,radius))*(.63+.37*grit)*smoothstep(0.,3000.,front.w);
}

vec2 chart(vec3 n){
	// Keep atan() defined on the axis.
	return vec2(atan(n.x,abs(n.y)<1e-6 ? 1e-6 : n.y)/TAU+.5,clamp(.5-asin(clamp(n.z,-1.,1.))/PI,.001,.999));
}

vec3 sun_tint(float height){
	return mix(vec3(.98,.70,.55),vec3(1.,.95,.88),smoothstep(-.02,.20,height));
}

// Air seen edge-on over a point whose sun stands at sine `height`.
vec3 air_color(float height){
	float day = smoothstep(-.16,.32,height);
	return mix(vec3(.004,.012,.035),vec3(.19,.50,1.),day);
}

// Sunset light: only the lowest air right over the terminator, fading out both ways.
vec3 dusk_color(float height){
	float x = (height+.012)/.050;
	return vec3(.62,.30,.17)*exp(-x*x);
}

// Cubic B-spline in four taps: a magnified sheet stays round instead of showing its texels.
vec3 rounded(sampler2D sheet, vec2 uv, float lod){
	vec2 size = vec2(textureSize(sheet,0));
	vec2 p = uv*size-.5;
	vec2 f = fract(p);
	p -= f;
	vec2 f2 = f*f;
	vec2 f3 = f2*f;
	vec2 w0 = (1.-f)*(1.-f)*(1.-f)/6.;
	vec2 w1 = (4.-6.*f2+3.*f3)/6.;
	vec2 w3 = f3/6.;
	vec2 w2 = 1.-w0-w1-w3;
	vec2 g0 = w0+w1;
	vec2 g1 = w2+w3;
	vec2 a = (p-.5+w1/g0)/size;
	vec2 b = (p+1.5+w3/g1)/size;
	return (textureLod(sheet,a,lod).rgb*g0.x+textureLod(sheet,vec2(b.x,a.y),lod).rgb*g1.x)*g0.y
		+(textureLod(sheet,vec2(a.x,b.y),lod).rgb*g0.x+textureLod(sheet,b,lod).rgb*g1.x)*g1.y;
}

// Chubterra from outside: point n on the sphere along d, `foot` metres per pixel there.
vec3 globe(vec3 n, vec3 d, float foot){
	float sun = dot(n,solar);
	float facing = max(-dot(n,d),.02);
	float lod = log2(max(foot/460.,.001))-.5*log2(facing);
	float base_lod = max(lod,0.);
	// From the edge of the air one map texel covers several pixels.
	float soft = (1.-smoothstep(130.,560.,foot))*(1.-smoothstep(1.28,1.38,length(observer)));
	vec3 east = normalize(vec3(n.y+(abs(n.y)<1e-5 ? 1e-5 : 0.),-n.x,0.));
	vec3 north = cross(n,east);
	vec2 uv = chart(n);
	float round_off = soft*(1.-smoothstep(.4,1.,lod));
	vec2 wander = vec2(0.);
	if(soft>0.){
		// Whole repeats around the globe, or the date line shows. The mip keeps coasts from fraying.
		float calm = max(2.6,log2(max(foot,1.)/12.));
		wander = vec2(textureLod(weather,uv*vec2(290.,145.),calm).r,textureLod(weather,uv.yx*vec2(145.,290.)+.37,calm).r)-.5;
		wander *= soft;
		uv += wander*vec2(.00055,.0011);
	}
	float polar = smoothstep(.885,.915,abs(n.z));
	vec3 toward = solar-n*sun;
	// Chart steps for one radian towards the sun.
	vec2 step_uv = vec2(dot(toward,east)/(TAU*max(sqrt(1.-n.z*n.z),.2)),-dot(toward,north)/PI);
	float high = smoothstep(.05,.8,space);
	vec3 ground;
	vec3 slope = vec3(0.);
	float level = .3;
	vec2 cap_uv = vec2(0.);
	if(map_ready){
		if(polar>0.){
			vec2 flat_dir = n.xy/max(length(n.xy),1e-5)*acos(min(abs(n.z),1.))/CAP;
			cap_uv = vec2(clamp(flat_dir.x*.25+.25,.002,.498)+(n.z<0. ? .5 : 0.),flat_dir.y*.5+.5);
		}
		vec3 relief = vec3(.5,.5,.3);
		if(polar<1.){
			if(round_off<1.){
				ground = textureLod(planet_map,uv,base_lod).rgb;
				if(relief_ready) relief = textureLod(relief_map,uv,base_lod).rgb;
			}
			if(round_off>0.){
				ground = mix(ground,rounded(planet_map,uv,base_lod),round_off);
				if(relief_ready) relief = mix(relief,rounded(relief_map,uv,base_lod),round_off);
			}
			if(soft*high>0.) ground = mix(ground,textureLod(planet_map,uv,max(base_lod,3.)).rgb,.28*soft*high);
			slope = (east*(relief.r-.5)+north*(relief.g-.5))/.8;
		}
		if(polar>0.){
			vec3 cap = textureLod(polar_map,cap_uv,base_lod).rgb;
			vec3 cap_relief = relief_ready ? textureLod(polar_relief,cap_uv,base_lod).rgb : vec3(.5,.5,.3);
			vec3 tilt = vec3(cap_relief.rg-.5,0.)/.8;
			tilt -= n*dot(n,tilt);
			ground = polar<1. ? mix(ground,cap,polar) : cap;
			slope = mix(slope,tilt,polar);
			relief.b = mix(relief.b,cap_relief.b,polar);
		}
		level = relief.b;
		if(relief_ready){
			// The sheets carry the map's north-west hill shading. Take it out, the sun does it here.
			vec2 g = vec2(dot(slope,east),dot(slope,north))*14.;
			float baked = clamp(.78+.5*(dot(normalize(vec3(-g,1.)),vec3(-.6,.6,.53)/1.0015)-.53/1.0015),.5,1.3);
			// Taken out in full, creases one texel wide turn into bright scratches when magnified.
			ground = min(ground/pow(mix(baked,.8,max(smoothstep(.5,2.5,lod)*.6,.62*soft*high)),2.2)*.66,vec3(.92));
		}
	} else {
		float v = terrain(n);
		ground = mix(vec3(.02,.12,.26),mix(vec3(.12,.24,.08),vec3(.45,.37,.25),smoothstep(.6,.73,v)),smoothstep(.494,.5,v));
		level = mix(.1,.3,smoothstep(.49,.51,v));
	}
	// Texture below the resolution of the sheets, from 4 km features down.
	float near = 1.-smoothstep(500.,1900.,foot);
	float grit = near>0. ? (field(n,15.8,max(log2(max(foot,1.)/37.),0.))-.5)*near : 0.;
	float gray = dot(ground,vec3(.2126,.7152,.0722));
	float bright = smoothstep(.34,.62,ground.g);
	float width = .012+.014*base_lod+.006*soft*high;
	float water = (1.-smoothstep(.25-width,.25+width,level+grit*.05))*(1.-bright);
	if(!relief_ready) water = smoothstep(.02,.12,ground.b-max(ground.r,ground.g*.8));
	// Low down the sheet follows the duller soil colours, from space the biomes stand out.
	ground = max(mix(vec3(gray),ground,mix(.74,.95,high)),vec3(0.));
	ground *= 1.+grit*mix(1.1,.35,bright)*(1.-.45*soft*high);
	// Meadows drift between warm and cool instead of repeating the sheet's flat colours.
	if(soft>0.) ground *= 1.+(vec3(.55,.12,-.35)*grit+vec3(.20,.26,.16)*wander.x)*soft*high*(1.-.8*bright);
	ground = mix(ground,ground*vec3(.86,.95,1.08),bright*.6);
	if(water>0.){
		float shelf = relief_ready ? smoothstep(.0,.21,textureLod(relief_map,uv,4.6).b+grit*.12) : .3;
		vec3 sea = mix(vec3(.006,.040,.135),vec3(.010,.115,.235),smoothstep(0.,.55,shelf));
		sea = mix(sea,vec3(.035,.34,.38),smoothstep(.45,1.,shelf)*(.75+grit));
		ground = mix(ground,sea,water);
	}
	// Lee sides and valleys darken with exaggerated slopes, more so from far away.
	vec3 bumped = normalize(n-slope*(1.-water)*mix(2.2,3.1,high)*(1.-.35*bright)*(1.-.42*soft*high));
	float lit = max(dot(bumped,solar)+.05,0.)/1.05*smoothstep(-.10,.15,sun);
	if(relief_ready && polar<.5 && sun>.0 && sun<.42 && base_lod<2.5){
		// Long shadows of the ranges near the terminator.
		float own = max(level-.25,0.);
		own *= own*7120.;
		float shade = 0.;
		float reach = .008;
		for(int i=0;i<3;i++){
			float h = max(textureLod(relief_map,uv+step_uv*reach,base_lod+.7).b-.25,0.);
			shade = max(shade,smoothstep(0.,500.,h*h*7120.*2.4-own*2.4-reach*RADIUS_M*sun));
			reach *= 2.2;
		}
		lit *= 1.-.72*shade*(1.-smoothstep(.3,.42,sun))*(1.-water);
	}
	vec3 tint = sun_tint(sun);
	// Clouds: the sheet drifts east on its own shell, so it slides against the ground.
	float cover = smoothstep(.04,.40,space);
	float mass = 0.;
	vec3 cloud_light = vec3(0.);
	vec3 deck = normalize(n-d*min(DECK/facing,.13));
	vec2 drift = vec2(TIME*.00012,0.);
	float deck_sun = dot(deck,solar)+.03;
	if(cover>0. && relief_ready){
		vec2 above = chart(deck)-drift;
		float cloud_lod = max(lod-1.,0.);
		float raw = textureLod(cloud_map,above,cloud_lod).r;
		float ahead = textureLod(cloud_map,above+step_uv*.0085,cloud_lod+.6).r;
		float under = textureLod(cloud_map,uv-drift+step_uv*min(DECK*.8/max(sun,.12),.09),cloud_lod+1.2).r;
		float fade = 1.-smoothstep(.90,.95,n.z);
		mass = smoothstep(.03,.58,raw+grit*.34*smoothstep(0.,.2,raw))*fade;
		lit *= 1.-.62*smoothstep(.08,.6,under)*fade*cover*(1.-smoothstep(-.02,-.1,sun));
		float side = clamp(.66+(raw-ahead)*1.9-.22*raw+grit*.3,.16,1.12);
		cloud_light = mix(vec3(.30,.39,.56),vec3(1.,.985,.96),side);
	}
	// North is +Z. Wind the weather texture around a clear eye over the ice.
	if(deck.z>.91 && cover>0.){
		vec2 p = deck.xy/.39;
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
		ground *= 1.-cover*storm*(.52-.26*wall);
		mass = mix(mass,wall,storm);
		cloud_light = mix(cloud_light,mix(vec3(.30,.40,.57),vec3(1.),clamp(.49*wall+.80*fine,0.,1.)),storm);
	}
	vec3 day_light = mix(beam,tint*1.42,high);
	vec3 surface = ground*(day_light*lit+mix(fill,mix(vec3(.018,.026,.046),vec3(.10,.135,.20),smoothstep(-.1,.5,sun)),high));
	if(water>0. && sun>-.1){
		vec3 wave = normalize(n+(east*grit+north*(grit*grit-.03))*.12);
		float spec = max(dot(wave,normalize(solar-d)),0.);
		surface += tint*water*(1.-mass*cover)*smoothstep(-.08,.1,sun)*(1.1*pow(spec,300.)+.20*pow(spec,40.))*(1.-.6*bright);
	}
	for(int i=0;i<4;i++){
		// Lava lakes show on the night side, spread over at least a pixel.
		vec3 off = n-vents[i];
		float r2 = dot(off,off)*RADIUS_M*RADIUS_M;
		if(r2<9e8){
			float size = 1300.+foot*.8;
			surface += (vec3(2.6,.50,.05)*exp(-r2/(size*size))+vec3(.32,.05,.006)*exp(-r2/7e7))*(1.-.93*smoothstep(-.12,.2,sun))*(1.-.6*mass*cover);
		}
	}
	vec3 vapor = cloud_light*(mix(beam,sun_tint(deck_sun)*1.22,high)*smoothstep(-.09,.42,deck_sun)+mix(fill*.8,vec3(.022,.03,.05),high));
	surface = mix(surface,vapor,mass*cover*.94);
	float dust = max(dust_cover(n,dust0),dust_cover(n,dust1));
	surface = mix(surface,vec3(.51,.164,.042)*(.02+1.2*max(sun,0.)),dust*smoothstep(.04,.48,space));
	// Air between: thin blue looking down, the full glow at the limb.
	float limb = 1.-facing;
	surface *= 1.-.30*limb*limb*high;
	float veil = mix(.055+.07*soft*high*smoothstep(-.05,.35,sun),.93,pow(limb,mix(3.,4.6,high)));
	return mix(surface,air_color(sun)*mix(.55,1.,limb)+dusk_color(sun)*limb*limb*limb*.55,veil*mix(.8,1.,high));
}

#include "res://scripts/flight/kryos_regions.gdshaderinc"
uniform vec4 kryos = vec4(0.);

// One star per cell of a grid on the cube around the eye. A star narrower than a pixel is
// drawn one pixel wide and dimmer, so nothing flickers when the camera turns.
// Cells keep a margin, so a star never reaches its neighbours.
vec3 star_layer(vec3 q, float face, float cells, float chance, float size, float pixel, bool bright) {
	vec2 cell = (q.xy*.5+.5)*cells;
	vec2 id = floor(cell);
	vec3 h = fract(vec3(id,face+cells)*vec3(.1031,.1030,.0973));
	h += dot(h,h.yxz+33.33);
	h = fract((h.xxy+h.yxx)*h.zyx);
	if(h.z>=chance) return vec3(0.);
	vec3 star = normalize(vec3((id+.25+.5*h.xy)/cells*2.-1.,1.));
	vec3 off = normalize(q)-star;
	float rank = 1.-h.z/chance;
	float mass = rank*rank*rank;
	float body = size*(.75+.75*mass);
	float wide = max(body,pixel*.72);
	float r2 = dot(off,off);
	float light = (.10+1.9*mass)*(body/wide)*exp(-r2/(wide*wide));
	if(bright){
		float r = sqrt(r2);
		light += .055*mass*exp(-r/.0048)*smoothstep(.030,.010,r);
		// A small cross on the brightest few.
		vec2 arm = abs(vec2(off.x+off.y,off.x-off.y))*.7071;
		float thin = max(.00045,pixel*.6);
		light += .34*smoothstep(.35,.8,rank)*(exp(-arm.x/thin-arm.y/.0042)+exp(-arm.y/thin-arm.x/.0042))*(.00045/thin);
	}
	float heat = fract(h.x*61.7+h.y*13.1);
	vec3 tint = heat<.5 ? mix(vec3(1.,.60,.34),vec3(1.,.93,.84),heat*2.) : mix(vec3(1.,.96,.93),vec3(.52,.70,1.),heat*2.-1.);
	// Only air makes them twinkle.
	float shake = (1.-space)*.38*sin(TIME*(3.+5.*heat)+heat*90.+h.x*40.);
	return tint*light*(1.+shake);
}

// One meteor in every 26 s, somewhere in the upper half of the sky.
vec3 meteor(vec3 d, vec3 up, float pixel) {
	float beat = floor(TIME/26.);
	float age = (TIME-beat*26.-2.-20.*fract(sin(beat*7.13)*913.7))/.95;
	if(age<=0. || age>=1.) return vec3(0.);
	vec3 h = fract(sin(vec3(beat,beat+17.,beat+43.)*vec3(12.99,78.23,37.72))*437.58)*2.-1.;
	vec3 from = normalize(h+up*1.15+vec3(.001,0.,0.));
	vec3 side = cross(from,h.zxy+vec3(.01,.37,.02));
	side /= max(length(side),.05);
	vec3 along = cross(side,from);
	float x = dot(d,along);
	float z = dot(d,from);
	if(z<.3) return vec3(0.);
	float back = age*.42-x/z;
	float wide = max(.0007,pixel*.8);
	float y = dot(d,side)/wide;
	float trail = smoothstep(-.004,.001,back)*exp(-max(back,0.)*13.);
	return vec3(.72,.88,1.)*trail*exp(-y*y)*sin(age*PI)*1.3;
}

vec3 galaxy(vec3 d, vec3 centre, float angle, float scale) {
	vec3 v = (d-normalize(centre))*scale;
	if(dot(v,v)>1.4) return vec3(0.);
	vec3 east = normalize(cross(centre,vec3(0.,1.,0.)));
	vec2 q = vec2(dot(v,east),dot(v,cross(normalize(centre),east)));
	q = mat2(vec2(cos(angle),sin(angle)),vec2(-sin(angle),cos(angle)))*q;
	q.y *= 2.45;
	float r = length(q);
	float arms = .62+.38*cos(2.*atan(q.y,q.x)-10.*sqrt(r));
	float edge = smoothstep(1.4,.6,dot(v,v));
	return (vec3(.24,.19,.14)*exp(-15.*r)+vec3(.052,.066,.098)*exp(-4.2*r)*arms)*edge;
}

const vec3 GALACTIC = vec3(.38961,-.54945,.73926);
const vec3 CORE = vec3(.80977,.58665,.00926);     // CORE of bake_globe.gd, on the plane

vec3 deep_space(vec3 d, float mu, float pixel, bool coarse) {
	float lat = dot(d,GALACTIC);
	vec3 field = vec3(.0012,.0018,.0040);
	if(deep_ready){
		vec2 plane = vec2(dot(d,CORE),dot(d,cross(GALACTIC,CORE)));
		vec2 at = vec2(atan(plane.y,abs(plane.x)<1e-6 ? 1e-6 : plane.x)/TAU+.5,.5-asin(clamp(lat,-1.,1.))/PI);
		field = textureLod(deep_map,at,coarse ? 2. : 0.).rgb*.2;
	}
	float r = sqrt(max(0.,2.-2.*mu));
	vec3 corona = vec3(1.,.83,.57)*(.045*exp(-r*8.)+.54*exp(-r*42.)+1.6*exp(-r*136.));
	if(coarse) return field*(1.-.86*pow(mu,9.))+corona;
	// Cube face: the largest component becomes 1.
	vec3 a = abs(d);
	vec3 q = a.x>a.y && a.x>a.z ? vec3(d.yz,a.x) : (a.y>a.z ? vec3(d.zx,a.y) : vec3(d.xy,a.z));
	float face = a.x>a.y && a.x>a.z ? (d.x>0. ? 3. : 11.) : (a.y>a.z ? (d.y>0. ? 23. : 31.) : (d.z>0. ? 41. : 53.));
	q = vec3(q.xy/max(q.z,.001),1.);
	float band = exp(-lat*lat*15.);
	field += star_layer(q,face,104.,.07+.34*band,.00042,pixel,false)*.62;
	field += star_layer(q,face+60.,47.,.15+.20*band,.00066,pixel,false);
	field += star_layer(q,face+120.,10.,.24,.00105,pixel,true)*1.5;
	field += galaxy(d,vec3(.6,.65,-.46),-.4,12.);
	field += galaxy(d,vec3(-.72,.3,.62),.65,19.);
	field += galaxy(d,vec3(.15,-.52,-.84),1.1,24.);
	return field*(1.-.86*pow(mu,9.))+corona+vec3(8.,7.6,6.6)*(1.-smoothstep(.013,.0145,r));
}

// Kryos at n, lit from `sun`, both in its own frame. `foot`: metres per pixel there.
// From afar it is a pale ball with blurred dark stains under drifting frost
// haze. The mapped craters and cracks only surface through it close up.
vec3 kryos_face(vec3 n, vec3 sun, float facing, float foot) {
	float height = dot(n,sun);
	float peaks = terrain(n*.42)+.38*terrain(n*1.6)+.10*terrain(n*4.);
	float snow = smoothstep(.60,.86,peaks+.16*abs(n.z));
	vec3 rock = mix(vec3(.060,.085,.120),vec3(.24,.33,.42),smoothstep(.40,.70,peaks));
	vec3 albedo = mix(rock,vec3(.78,.87,.94),snow);
	float veil = smoothstep(.40,.82,terrain(n*vec3(.30,.30,1.7)+peaks*.21));
	albedo = mix(albedo,vec3(.66,.78,.89),.16+.50*veil);
	vec3 bumped = n;
	float near = deep_ready ? 1.-smoothstep(3.,14.,foot) : 0.;
	if(near>0.){
		float lod = max(log2(max(foot/230.,.001))-.5*log2(facing),0.);
		vec4 s = textureLod(kryos_map,chart(n),lod);
		vec3 east = normalize(vec3(n.y+(abs(n.y)<1e-5 ? 1e-5 : 0.),-n.x,0.));
		vec3 slope = (east*(s.r-.5)+cross(n,east)*(s.g-.5))/.8;
		bumped = normalize(n-slope*1.7*near);
		vec3 ground = mix(vec3(.050,.068,.100),vec3(.27,.38,.50),smoothstep(.05,.5,s.b));
		ground = mix(ground,vec3(.80,.88,.94),smoothstep(.45,.92,s.b));
		ground = mix(ground,vec3(.025,.20,.36),clamp((s.a-.25)/.75,0.,1.)*.88);
		albedo = mix(albedo,ground,near);
	}
	albedo = kryos_tint(n,albedo,.8);
	// The haze carries light a little past the terminator.
	float raw = max(dot(bumped,sun)+.05,0.);
	float lit = raw*raw/(raw+.14);
	float wrap = smoothstep(-.22,.45,height);
	vec3 face = albedo*(vec3(1.02,1.05,1.09)*lit+vec3(.014,.026,.050)+vec3(.04,.085,.15)*wrap*(1.-lit));
	float rim = pow(1.-facing,2.6);
	return mix(face,vec3(.22,.46,.76)*(.05+.95*wrap),rim*.72);
}

vec3 frozen_world(vec3 d, vec3 sky_rgb, float visibility, float pixel) {
	if(kryos.w<=0.) return sky_rgb;
	vec3 centre = kryos.xyz-observer;
	float along = dot(centre,d);
	vec3 offset = (along*d-centre)/kryos.w;
	float r2 = dot(offset,offset);
	if(along<=0. || r2>1.16 || length(centre)<kryos.w) return sky_rgb;
	float facing = sqrt(max(0.,1.-r2));
	vec3 n = normalize(offset-d*facing);
	float light = dot(n,solar);
	vec3 face;
	float edge;
	if(icy){
		face = globe(n,d,pixel*length(centre)*75000.);
		edge = exp(-abs(1.-r2)*13.)*smoothstep(-.24,.5,light);
	} else {
		// Kryos keeps one face towards Chubterra.
		vec3 near_side = -normalize(kryos.xyz);
		vec3 east = normalize(cross(near_side,vec3(0.,0.,1.)));
		vec3 top = cross(east,near_side);
		face = kryos_face(vec3(dot(east,n),dot(near_side,n),dot(top,n)),vec3(dot(east,solar),dot(near_side,solar),dot(top,solar)),max(facing,.02),pixel*length(centre)*RADIUS_M);
		edge = exp(-abs(1.-r2)*13.)*smoothstep(-.24,.5,light)*.85*(1.-smoothstep(1.,1.15,r2));
	}
	return mix(sky_rgb,face,visibility*(1.-smoothstep(.976,1.014,r2)))+vec3(.12,.34,.57)*edge*visibility;
}

// Curtains over both magnetic ovals: three thin shells of one drifting noise.
vec3 aurora(vec3 o, vec3 d, float limit){
	vec3 sum = vec3(0.);
	float b = dot(o,d);
	float oo = dot(o,o);
	for(int i=0;i<4;i++){
		float shell = 1.022+.0050*float(i);
		float disc = b*b-oo+shell*shell;
		if(disc<=0.) continue;
		float root = sqrt(disc);
		float t = -b-root;
		if(t<=0.) t = -b+root;
		if(t<=0. || t>limit) continue;
		vec3 p = (o+d*t)/shell;
		float dark = 1.-smoothstep(-.22,-.02,dot(p,solar));
		if(dark<=0. || abs(p.z)<.80) continue;
		float wave = textureLod(weather,p.xy*1.15+TIME*.0011,0.).r-.5;
		// By bearing from the pole only, so the rays line up through the shells.
		float rays = textureLod(weather,normalize(p.xy)*2.3+wave*.10-TIME*.0021,1.).r;
		float ring = (abs(p.z)-.905+wave*.085)/.0125;
		float fold = (abs(p.z)-.925-wave*.10)/.009;
		float band = (exp(-ring*ring)+.55*exp(-fold*fold))*(.18+.82*smoothstep(.34,.66,rays));
		sum += mix(vec3(.05,1.,.42),vec3(.52,.13,.85),float(i)/3.)*band*dark*(1.-.17*float(i))*smoothstep(.02,.30,abs(dot(p,d)));
	}
	return sum;
}

void sky() {
	vec3 d = EYEDIR;
	float pixel = max(length(fwidth(d))*.6,.00002);
	bool afloat = length(observer)>.9;
	vec3 up = afloat ? normalize(observer) : vec3(0.,1.,0.);
	float mu = clamp(dot(d,solar),0.,1.);
	float b = dot(observer,d);
	float oo = dot(observer,observer);
	float disc = b*b-oo+1.;
	bool hit = afloat && b<0. && disc>=0.;
	// Kryos has too little air for a blue sky: only the haze along its horizon.
	float outside = icy ? 1. : 1.-pow(1.-clamp(space,0.,1.),2.7);
	vec3 result = vec3(0.);
	// The planet covers the sky completely, so skip what it hides.
	if(!hit){
		float dip = afloat ? sqrt(max(0.,1.-1./max(oo,1.))) : 0.;
		float elevation = max(dot(d,up),0.);
		float rise = max(dot(d,up)+dip,0.);
		vec3 beyond = night>.001 || space>.001 ? deep_space(d,mu,pixel,AT_CUBEMAP_PASS) : vec3(0.);
		if(!AT_CUBEMAP_PASS && (night>.3 || outside>.5)) beyond += meteor(d,up,pixel);
		if(outside<.999){
			vec3 sky_color = mix(horizon,zenith*(1.-.75*space),1.-exp(-rise*(3.4+26.*space)));
			vec3 sunlight = mix(vec3(1.,.51,.22),vec3(1.,.94,.83),smoothstep(.04,.55,dot(solar,up)));
			sky_color += sunlight*(pow(mu,12.)*.32 + pow(mu,320.)*.65 + 6.*smoothstep(.99989,.99994,mu))*(1.-night);
			float sky_view = smoothstep(.015,.23,elevation);
			sky_color += beyond*night*sky_view;
			sky_color = frozen_world(d,sky_color,sky_view*mix(.34,.95,night),pixel);
			result = sky_color;
			// Sample the direction on a sphere. Tangent-plane projection stretched clouds near the horizon.
			float shown = smoothstep(.025,.27,elevation)*(1.-smoothstep(.12,.32,space));
			if(shown>0.){
				float n = terrain(d*.83) + .21*terrain(d*2.7) + .065*terrain(d*7.1);
				vec3 vapor = cloud*mix(1.24,.63,smoothstep(.56,.91,n));
				result = mix(sky_color,vapor,smoothstep(.58,.8,n)*shown*.88);
			}
		}
		if(outside>0.) result = mix(result,frozen_world(d,beyond,1.,pixel),outside);
		if(afloat && space>0.){
			// Two layers of air above the limb, thicker under the sun and thin at night.
			float side = min(b,0.);
			float height = sqrt(max(oo-side*side,1.))-1.;
			float sun = dot(normalize(observer-d*side),solar);
			float day = smoothstep(-.2,.32,sun);
			// Above the local horizontal the path through the air only gets shorter.
			float lift = max(b,0.);
			float low = exp(-height/(.0062+.0075*day)-lift*9.);
			float tall = exp(-height/(.016+.022*day)-lift*3.);
			vec3 air = air_color(sun);
			vec3 halo = (air+dusk_color(sun)*(icy ? .3 : 1.))*low+mix(air,vec3(.03,.16,.75)*day,.65)*tall*.42;
			// Forward scattering: a hot arc where the sun hides behind the limb.
			halo += vec3(.95,.66,.42)*pow(mu,40.)*low*smoothstep(-.35,.05,sun)*.7;
			float line = (height-.017)/.0065;
			halo += vec3(.006,.030,.024)*exp(-line*line)*(1.-day);
			if(icy){
				// A thin line on the ground; from high up a wide blue glow.
				vec3 ground = vec3(.30,.62,.74)*(low*.34*smoothstep(-.12,.30,sun)+tall*.05*day)+halo*.10;
				halo = mix(ground,vec3(.12,.40,.92)*(exp(-height*46.-lift*4.)*.62+exp(-height*150.-lift*9.)*.45)*(.05+smoothstep(-.18,.5,sun)),smoothstep(.015,.12,sqrt(oo)-1.));
			}
			result = result*(1.-.9*low*day*space)+halo*space;
		}
	} else {
		float reach = -b-sqrt(disc);
		vec3 n = normalize(observer+d*reach);
		vec3 surface;
		float rim = pow(1.-clamp(-dot(n,d),0.,1.),3.);
		if(icy) surface = kryos_face(n,solar,max(-dot(n,d),.02),pixel*reach*75000.);
		else surface = globe(n,d,pixel*reach*RADIUS_M);
		result = mix(surface,horizon,exp(-space*15.)*rim);
	}
	if(afloat && !icy && !AT_CUBEMAP_PASS && abs(up.z)>.5){
		float strength = mix(night*.42,1.,outside);
		if(strength>.01) result += aurora(observer,d,hit ? -b-sqrt(disc) : 9.)*strength*.36;
	}
	COLOR = result;
}
