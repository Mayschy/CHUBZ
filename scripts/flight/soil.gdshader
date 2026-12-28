shader_type spatial;
// Depth is written while the rings fade out too, or far slopes show through near ones.
render_mode specular_disabled, depth_draw_always;
// COLOR: ground colour. UV: metres above the datum, Terrain.feature.
// CUSTOM0: snow, sand and basalt cover, hollow (0) to crest (1).
// Every pattern repeats within 8192 m, the period of tile_offset.

uniform sampler2D grit : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D kryos_map : repeat_enable, filter_linear_mipmap;
uniform vec3 tile_offset;
uniform vec3 up = vec3(0.,1.,0.);
uniform float radius = 300000.;
uniform vec3 solar = vec3(0.,1.,0.);
uniform vec3 vent = vec3(0.,-1000000.,0.);
uniform float vent_reach = 1000.;     // radius of the cone
uniform float vent_level = 0.;        // surface of the lava lake above the datum
uniform vec3 east;
uniform vec3 north;
uniform float pulse;
uniform vec3 biome;
uniform vec4 air = vec4(0.);          // haze seen from high up: colour, strength
uniform float murk = .05;             // share of it straight below; Kryos hides in frost haze
#include "res://scripts/flight/snow_press.gdshaderinc"
#include "res://scripts/flight/kryos_regions.gdshaderinc"
// Kryos, east of the flag (kryos_lands.gd): the frame there, the vents, the lake, the crystals.
uniform vec3 land_up = vec3(0.);
uniform vec3 land_x;
uniform vec3 land_y;
uniform vec2 vents[12];
uniform vec2 lake_at;
uniform float lake_r = 460.;
uniform vec4 valley;                  // middle, axis
uniform vec2 valley_size = vec2(1.);
uniform vec3 crystals;                // middle, radius
uniform vec3 basin_up = vec3(0.);     // Steam Basin (kryos_field.gd): its frame and vents
uniform vec3 basin_x;
uniform vec3 basin_y;
uniform vec2 basin_vents[12];
uniform vec3 hollow_up = vec3(0.);    // Hollow Ice: the bowl round the cave is bare rock (v0.0.44.6)
uniform sampler2D rock_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
#define SIDES(t,s) (textureGrad(t,p.zy/s,dx.zy/s,dy.zy/s).rgb*weights.x+textureGrad(t,p.xz/s,dx.xz/s,dy.xz/s).rgb*weights.y+textureGrad(t,p.xy/s,dx.xy/s,dy.xy/s).rgb*weights.z)
varying vec3 local;
varying vec3 weights;
varying vec4 cover;
varying vec3 facing;
varying vec3 zenith;

void vertex() {
	local = VERTEX;
	facing = NORMAL;
	zenith = normalize(up+VERTEX/radius);
	cover = CUSTOM0;
	vec3 w = pow(abs(NORMAL),vec3(6.));
	weights = w / max(dot(w,vec3(1.)),.001);
}

// Triplanar noise about 0. Explicit gradients keep it valid inside branches.
float grain(vec3 p, vec3 dx, vec3 dy) {
	return dot(weights,vec3(textureGrad(grit,p.yz,dx.yz,dy.yz).r,textureGrad(grit,p.zx,dx.zx,dy.zx).r,textureGrad(grit,p.xy,dx.xy,dy.xy).r))-.5;
}

// Distance to the nearest plate border and an id per plate, on a wrapping plane.
vec2 plates(vec2 p, float wrap) {
	vec2 cell = floor(p);
	vec2 f = p-cell;
	float first = 9.;
	float second = 9.;
	float id = 0.;
	for (int j=-1;j<=1;j++) for (int i=-1;i<=1;i++) {
		vec2 g = vec2(float(i),float(j));
		vec2 h = mod(cell+g,wrap);
		vec3 q = fract(vec3(h.xyx)*vec3(.1031,.1030,.0973));
		q += dot(q,q.yzx+33.33);
		vec3 r = fract((q.xxy+q.yzz)*q.zyx);
		vec2 d = g+.12+.76*r.xy-f;
		float l = dot(d,d);
		if (l<first) { second = first; first = l; id = r.z; }
		else if (l<second) second = l;
	}
	return vec2(sqrt(second)-sqrt(first),id);
}

// Sinter round a vent: warm outside, blue-green where it stays wet. `r`: metres.
vec4 sinter(float r) {
	vec3 ring = vec3(.52,.36,.20);
	ring = mix(ring,vec3(.66,.25,.06),smoothstep(24.,17.,r));
	ring = mix(ring,vec3(.74,.55,.12),smoothstep(15.,11.5,r));
	ring = mix(ring,vec3(.12,.44,.40),smoothstep(9.5,7.,r));
	ring = mix(ring,vec3(.03,.22,.34),smoothstep(5.5,2.5,r));
	return vec4(ring,smoothstep(29.,21.,r)*.92);
}

void fragment() {
	float dist = length(VERTEX);
	float near_ground = 1.-smoothstep(25.,155.,dist);
	float snow = cover.x;
	float sand = cover.y;
	float rock = cover.z;
	float height_m = UV.x;
	vec3 p = local+tile_offset;
	vec3 dx = dFdx(local);
	vec3 dy = dFdy(local);
	vec3 n = normalize(facing);
	float steep = 1.-dot(n,zenith);
	float macro = grain(p/1024.,dx/1024.,dy/1024.);
	float patch = dist<2500. ? grain(p/64.,dx/64.,dy/64.) : 0.;
	vec3 albedo = pow(max(COLOR.rgb,vec3(.001)),vec3(2.2));
	vec3 glow = vec3(0.);
	float height = 0.;
	vec3 tilt = vec3(0.);         // analytic slopes of ripples and drifts, local space
	float clods = 0.;
	float stones = 0.;
	if (near_ground>0.) {
		clods = grain(p/4.+patch*.13,dx/4.,dy/4.);
		float fine = grain(p*.5+clods*.07,dx*.5,dy*.5);
		stones = smoothstep(.095,.21,clods+.32*patch)*(1.-.8*sand)*(1.-snow);
		float detail = clods*mix(.5,.22,sand)+fine*mix(.46,.25,sand)+stones*(.11+.17*rock);
		albedo *= max(.35,1.+detail*near_ground*(1.-.6*snow));
		albedo += vec3(.034,.024,.016)*stones*near_ground;
		height = (clods*mix(.008,.003,sand)+fine*.0015+stones*.003)*near_ground;
	}
	float turf = (1.-smoothstep(0.,.3,sand))*(1.-rock)*(1.-snow)*smoothstep(.04,.19,patch+clods*.25);
	albedo *= .94+(patch*.40+macro*.55)*(1.-.55*snow);
	albedo *= mix(vec3(1.),vec3(.59,.83,.44),turf);
	// Hollows sink, crests catch the light.
	float relief = (cover.w-.5)*2.;
	albedo *= 1.+clamp(relief,-1.,1.)*(.24+.10*sand+.16*rock);
	float sun = dot(n,solar);
	float noon = dot(zenith,solar);
	float dark = 1.-smoothstep(-.12,.22,noon);
	// Faces turned away from the sun, compared with level ground at this hour.
	float shade = (1.-smoothstep(.25,.95,sun/max(noon,.12)))*(1.-dark);

	float broad = snow+rock>.01 ? grain(p/8192.,dx/8192.,dy/8192.) : 0.;
	// From high up its patches would be a rash of dots.
	broad *= 1.-.8*smoothstep(3500.,12000.,dist);
	bool moon = radius<100000.;
	float fault = 0.;
	vec3 lands = vec3(0.);        // Crown, Glass, Quiet
	vec3 wilds = vec3(0.);        // Hollow, Boiling, Violet
	float glassy = 0.;
	if (moon) {
		kryos_regions(zenith,lands,wilds);
		// The level of the Glass Sea; what stands higher is an island or a pressed seam.
		glassy = smoothstep(.5,.8,lands.y+macro*.2)*(1.-smoothstep(28.6,30.2,height_m+patch*1.2));
	}
	if (moon) {
		// Kryos wears the sheet seen from space. Noise sharpens its 230 m texels.
		vec2 at = vec2(atan(zenith.x,abs(zenith.y)<1e-6 ? 1e-6 : zenith.y)/TAU+.5,clamp(.5-asin(clamp(zenith.z,-1.,1.))/PI,.001,.999));
		vec4 s = textureLod(kryos_map,at,log2(max(max(length(dx),length(dy))/230.,1.)));
		float tone = s.b+(broad*.55+macro*.30*(1.-smoothstep(1500.,6000.,dist)))*(1.-smoothstep(4000.,14000.,dist));
		fault = smoothstep(.30,.42,(s.a-.25)/.75+(broad*.5+macro*.35)*step(.27,s.a));
		vec3 ground = mix(vec3(.085,.115,.165),vec3(.30,.41,.53),smoothstep(.05,.42,tone));
		ground = mix(ground,vec3(.76,.85,.92),smoothstep(.45,.80,tone));
		// Cliffs: old ice in beds, pale, blue and dusty, over dark rock.
		float cliff = smoothstep(.022,.085,steep+macro*.05);
		if (cliff>.01) {
			float level = height_m+macro*9.+patch*1.4;
			vec2 gx = vec2(dFdx(height_m)/190.,0.);
			vec2 gy = vec2(dFdy(height_m)/190.,0.);
			float bed = textureGrad(grit,vec2(level/190.,.53),gx,gy).r;
			float thin = textureGrad(grit,vec2(level/47.,.19),gx*4.,gy*4.).r;
			vec3 beds = mix(vec3(.16,.33,.47),vec3(.50,.70,.82),smoothstep(.40,.54,bed));
			beds = mix(beds,vec3(.11,.13,.17),smoothstep(.55,.62,bed));
			beds *= .80+.75*(thin-.28);
			// Beds only on the plain by the flag: the countries have broken rock and old ice instead.
			float plain_ = 1.-min(1.,dot(lands+wilds,vec3(1.)));
			float broken = grain(p/16.+patch*.2,dx/16.,dy/16.)*(1.-smoothstep(300.,1600.,dist));
			vec3 face_ = mix(vec3(.075,.085,.105),vec3(.21,.24,.28),smoothstep(-.16,.18,macro+patch*.9+broken*.9));
			beds = mix(face_,beds,plain_);
			ground = mix(ground,beds,cliff*.92);
			ground = mix(ground,vec3(.060,.074,.100)*(1.+1.4*patch+macro),smoothstep(.10,.20,steep+macro*.10));
		}
		albedo = ground*(.96+(patch*.35+macro*.35));
		// What each country is made of.
		float level = 1.-smoothstep(.02,.07,steep);
		if (lands.x>.01) {
			vec3 stone = mix(vec3(.050,.056,.070),vec3(.17,.18,.20),smoothstep(-.2,.2,patch+macro*.6+clods*.4));
			albedo = mix(albedo,mix(stone,vec3(.80,.88,.94),smoothstep(.17,.05,steep+macro*.10+patch*.08)),lands.x*.85);
		}
		if (lands.y>.01) albedo = mix(albedo,mix(vec3(.50,.68,.78),vec3(.80,.89,.95),smoothstep(-.1,.12,macro+patch*.5)),lands.y*level*.7);
		if (lands.z>.01) albedo = mix(albedo,vec3(.86,.88,.88)*(1.+macro*.25+patch*.2),lands.z*.75*level);
		if (wilds.x>.01) {
			vec3 blue = mix(vec3(.10,.25,.35),vec3(.42,.63,.73),smoothstep(-.18,.20,macro*.8+patch*1.1+clods*.35));
			blue = mix(blue,vec3(.15,.17,.20)*(1.+patch*2.),smoothstep(.02,.14,broad+macro*.5+patch*.3)*.85);
			albedo = mix(albedo,mix(blue,mix(vec3(.30,.52,.64),vec3(.72,.84,.91),smoothstep(-.12,.10,macro+patch*.6)),level),wilds.x*.8);
		}
		if (wilds.y>.01) {
			// Crusts of sulphur and rust between the snow, damp dark lines on the steps.
			float crust = smoothstep(-.10,.07,macro+patch*.55);
			vec3 warm = mix(vec3(.50,.29,.13),vec3(.66,.56,.34),smoothstep(-.08,.12,patch+clods*.4));
			warm = mix(warm,vec3(.62,.24,.07),smoothstep(.10,.22,macro*.6+patch*.8)*.7);
			albedo = mix(albedo,mix(albedo*vec3(1.02,.95,.84),warm,crust*.85),wilds.y);
			albedo = mix(albedo,vec3(.09,.17,.17),wilds.y*(1.-level)*.6);
		}
		if (wilds.z>.01) albedo = mix(albedo,mix(vec3(.22,.13,.36),vec3(.70,.62,.86),smoothstep(-.14,.10,macro+patch*.5))*(.9+clods*.5),wilds.z*.72);
		albedo = mix(albedo,vec3(.030,.21,.37)*(1.+patch*1.6),fault*.85);
	}
	if (sand>.01) {
		// Cream crests, rose hollows, violet shadows.
		vec3 tone = mix(vec3(1.04,1.,.86),vec3(1.06,.82,.70),smoothstep(-.24,.28,macro-relief*.16));
		tone = mix(tone,vec3(.80,.64,.70),shade*.85);
		albedo *= mix(vec3(1.),tone,sand);
		// Wind ripples in two sizes. Each fades before its wave nears a pixel.
		float loose = sand*(1.-smoothstep(.10,.34,steep))*(1.-UV.y*.7);
		const vec3 K1 = vec3(19.,218.,-96.)/256.;     // 1.07 m
		const vec3 K2 = vec3(26.,212.,-111.)/2048.;   // 8.5 m
		float bend = patch*5.+macro*9.;
		float a1 = dot(p,K1)*TAU+bend;
		float a2 = dot(p,K2)*TAU+macro*11.+patch*.5;
		float r1 = loose*(1.-smoothstep(.5,1.9,length(vec2(dot(dx,K1),dot(dy,K1)))*TAU+dist*.012));
		float r2 = loose*(1.-smoothstep(.5,1.9,length(vec2(dot(dx,K2),dot(dy,K2)))*TAU+dist*.0012))*smoothstep(-.16,.05,macro);
		float w1 = a1+.55*sin(a1);
		float w2 = a2+.55*sin(a2);
		tilt += K1*cos(w1)*.30*r1+K2*cos(w2)*1.25*r2;
		albedo *= 1.+.11*sin(w1)*r1+.055*sin(w2)*r2;
		// Sandstone: beds follow the height, a noise row gives each its own colour.
		float wall = sand*UV.y*smoothstep(.035,.12,steep);
		if (wall>.01) {
			float level = height_m+macro*7.+patch*1.2;
			vec2 gx = vec2(dFdx(height_m)/240.,0.);
			vec2 gy = vec2(dFdy(height_m)/240.,0.);
			float bed = textureGrad(grit,vec2(level/240.,.37),gx,gy).r;
			float thin = textureGrad(grit,vec2(level/61.,.71),gx*3.9,gy*3.9).r;
			vec3 strata = mix(vec3(.38,.105,.045),vec3(.60,.31,.145),smoothstep(.38,.58,bed));
			strata = mix(strata,vec3(.66,.45,.27),smoothstep(.58,.70,bed));
			strata = mix(strata,vec3(.27,.07,.05),(1.-smoothstep(.30,.38,thin))*.6);
			strata *= .86+.5*(thin-.5)+.5*patch;
			albedo = mix(albedo,strata*mix(vec3(1.),vec3(.78,.68,.80),shade*.6),wall*.9);
		}
	}

	if (moon && dot(zenith,hollow_up)>.99995) {
		// The same broken stone as the cave, in two sizes; a little blown snow in the hollows.
		float far = length(zenith-hollow_up)*radius+macro*120.+patch*50.;
		float stony = 1.-smoothstep(430.,540.,far);
		if (stony>.0) {
			float stone_far;
			float away = smoothstep(25.,160.,dist);
			vec3 close = SIDES(rock_color,4.);
			// Three sizes that never meet at the same place, faded by the noise of the ground: no tiles far off.
			vec3 wide = SIDES(rock_color,16.);
			vec3 huge = SIDES(rock_color,64.);
			vec3 broad = mix(wide,huge,clamp(.5+macro*2.6+patch*1.2,.12,.88));
			vec3 even = vec3(.36,.365,.38);
			stone_far = smoothstep(120.,420.,dist);
			broad = mix(broad,even*(.55+1.1*huge.g),stone_far*.72);
			vec3 stone = mix(close,broad,.35+.6*away)*mix(1.,.62+1.5*broad.g,.6*(1.-stone_far*.6))*(.92+patch*1.6+macro*1.3);
			float lies = smoothstep(.10,.20,patch*.75+macro*.45+clods*.12-steep*.5)*.75;
			stone = mix(stone,vec3(.68,.75,.83)*(1.+clods*.3),lies);
			albedo = mix(albedo,stone,stony);
			vec3 nx = textureGrad(rock_normal,p.zy/4.,dx.zy/4.,dy.zy/4.).xyz*2.-1.;
			vec3 ny = textureGrad(rock_normal,p.xz/4.,dx.xz/4.,dy.xz/4.).xyz*2.-1.;
			vec3 nz = textureGrad(rock_normal,p.xy/4.,dx.xy/4.,dy.xy/4.).xyz*2.-1.;
			tilt -= (vec3(0.,-nx.y,nx.x)*weights.x*sign(n.x)+vec3(ny.x,0.,-ny.y)*weights.y+vec3(nz.x,-nz.y,0.)*weights.z)*stony*(1.-lies)*(1.-away*.7);
			snow *= 1.-stony;
		}
	}

	if (snow>.01) {
		// Light scatters inside snow, so its shade is blue and not black.
		float lee = (1.-smoothstep(.45,1.12,sun/max(noon,.12)))*(1.-dark);
		vec3 tone = mix(vec3(.93,.90,.86),vec3(.62,.76,.93),smoothstep(-.10,.14,broad+macro*.2));
		tone = mix(tone,vec3(.20,.40,.80),lee*.85);
		tone = mix(tone,vec3(.88),dark*.5);
		if (moon) tone *= vec3(.86,.97,1.07);
		tone = mix(tone,vec3(.48,.68,.94),clamp(-relief*2.,0.,1.)*.6);
		albedo *= mix(vec3(1.),tone,snow);
		// Sastrugi: long low drifts, cut by the wind.
		vec2 q = vec2(dot(p,vec3(40.,22.,9.)),dot(p,vec3(-38.,92.,57.)))/8192.;
		vec2 qx = vec2(dot(dx,vec3(40.,22.,9.)),dot(dx,vec3(-38.,92.,57.)))/8192.;
		vec2 qy = vec2(dot(dy,vec3(40.,22.,9.)),dot(dy,vec3(-38.,92.,57.)))/8192.;
		float drift = textureGrad(grit,q+vec2(macro,patch*.3)*.10,qx,qy).r-.5;
		// Low swells with a sharp lee edge, in fields between smooth snow.
		drift = (smoothstep(-.16,.05,drift)-smoothstep(.05,.21,drift)-.45)*.26*smoothstep(-.10,.06,macro+broad*.6);
		float crust = 1.-smoothstep(180.,900.,dist);
		float land = snow*smoothstep(4.,16.,height_m)*(1.-smoothstep(.2,.45,steep));
		albedo *= 1.+drift*.62*land*(.35+.65*crust)*vec3(1.15,1.,.8);
		height += drift*.075*land*crust;
		// Blue ice where the wind keeps the glacier bare, cracked across.
		float bare = snow*smoothstep(.015,.075,broad+macro*.22*(1.-smoothstep(1500.,6000.,dist))+.2*steep)*(moon ? .9*(1.-smoothstep(.03,.09,steep)) : smoothstep(40.,260.,height_m));
		if (moon) bare *= 1.-min(1.,lands.x*.8+lands.z*.95+wilds.y*.85+wilds.z*.9+wilds.x*.35);
		float wall = snow*smoothstep(.05,.18,steep)*smoothstep(12.,40.,height_m)*(1.-UV.y)*(moon ? 0. : 1.);
		float ice = max(bare,wall*.8);
		if (ice>.01) {
			// The noise texture has 8 bits, far too few for a line a metre wide: smooth waves
			// draw the cracks, they close over 8192 m like the tiles.
			vec2 w = (abs(up.z)>.6 ? p.xy : (abs(up.y)>.6 ? p.xz : p.yz))*TAU/8192.;
			float wave = sin(w.x*19.+w.y*7.+2.1*sin(w.y*23.+1.3*sin(w.x*11.))+.7*sin(w.y*71.-w.x*37.));
			float weave = sin(w.y*17.-w.x*5.+1.8*sin(w.x*29.+sin(w.y*13.))+.6*sin(w.x*67.+w.y*43.));
			float seam = min(abs(wave),abs(weave)+.12*(.5+.5*wave))*.2+patch*.03*(.5+.5*weave);
			seam = abs(seam);
			float width = .004+fwidth(seam);
			float crack = (1.-smoothstep(width*.5,width*1.6,seam))*min(1.,.016/width);
			vec3 blue = mix(vec3(.20,.50,.68),vec3(.46,.74,.86),clamp(.5+patch*2.+macro,0.,1.));
			// Annual layers on the cliffs.
			blue *= 1.-.22*wall*smoothstep(.1,.9,.5+.5*sin(height_m*.42+macro*20.))*(1.-smoothstep(.5,2.,fwidth(height_m)*.42));
			albedo = mix(albedo,blue,max(bare*.55,wall*.8));
			albedo = mix(albedo,vec3(.012,.10,.21),crack*ice*.9);
			float clear = max(bare,fault)*(1.-smoothstep(60.,170.,dist));
			if (clear>.01) {
				// White fractures below the surface slide with the eye: the ice looks deep.
				vec2 lay = abs(up.z)>.6 ? vec2(0.,1.) : (abs(up.y)>.6 ? vec2(1.,0.) : vec2(0.));
				vec3 eye = (INV_VIEW_MATRIX*vec4(VIEW,0.)).xyz;
				vec3 deep = p-eye/max(dot(eye,n),.22)*1.1;
				vec2 at = lay.y>.5 ? deep.xy : (lay.x>.5 ? deep.xz : deep.yz);
				vec2 shard = plates(at/8.+vec2(patch,-patch)*.6,1024.);
				float line = 1.-smoothstep(.015,.05+dist*.0012,shard.x);
				albedo = mix(albedo,vec3(.60,.82,.92),clear*(line*.55+.16*shard.y));
			}
		}
		// Pack ice: chunky floes, dark leads, bright broken rims.
		float pack = snow*smoothstep(-6.6,-5.6,height_m)*(1.-smoothstep(1.,5.,height_m))*(1.-smoothstep(3500.,9000.,dist));
		if (pack>.01 && !moon && biome.y+biome.z<.9 && dot(biome,vec3(1.))>.0) {
			vec2 plane = abs(up.z)>.6 ? p.xy : (abs(up.y)>.6 ? p.xz : p.yz);
			vec2 floe = plates(plane/256.+vec2(macro,-macro)*.55+patch*.05,32.);
			float px = max(length(dx),length(dy))/256.;
			// Some plates have drifted apart, others are only cracked.
			float gap = .012+.085*smoothstep(-.05,.22,macro+.22*(floe.y-.4));
			float lead = 1.-smoothstep(gap,gap+.012+px*1.6,floe.x);
			float rim = (1.-smoothstep(gap+.01,gap+.09+px,floe.x))*(1.-lead);
			// Hairlines inside the plates.
			float seam = abs(patch+macro*.5);
			float hair = (1.-smoothstep(.004,.010+fwidth(seam)*1.5,seam))*(1.-smoothstep(400.,1500.,dist));
			vec3 tint = mix(vec3(.46,.68,.82),vec3(.86,.93,.96),floe.y);
			tint = mix(tint,vec3(.40,.66,.80),hair*.6);
			albedo = mix(albedo,albedo*mix(vec3(1.),tint*1.12,.75),pack);
			albedo = mix(albedo,vec3(.90,.96,1.),rim*pack*.55);
			albedo = mix(albedo,vec3(.02,.16,.25),lead*pack*.9*(1.-smoothstep(.25,.6,px)));
		}
	}

	// Footprints and trails (snow_tracks.gd).
	if (snow>.05 && press_levels>0 && dist<700.) {
		vec3 from = local-press_at;
		vec3 eye = (INV_VIEW_MATRIX*vec4(VIEW,0.)).xyz;
		Press mark = press_sample(vec2(dot(from,press_east),dot(from,press_south)),
			vec2(dot(dx,press_east),dot(dx,press_south)),vec2(dot(dy,press_east),dot(dy,press_south)),
			vec3(dot(eye,press_east),dot(eye,press_south),dot(eye,n)),
			vec3(dot(solar,press_east),dot(solar,press_south),dot(solar,n)),dist);
		float day = 1.-dark;
		float firm = smoothstep(.05,.6,snow);
		albedo *= mix(vec3(1.),vec3(.60,.76,.93),clamp(mark.bed,0.,1.)*firm*.85);
		albedo = mix(albedo,min(albedo*1.45+.012,vec3(.86,.90,.94)),clamp(mark.rim*2.6,0.,.7)*firm);
		albedo *= mix(vec3(1.),vec3(.34,.50,.78),mark.shadow*firm*day*.8);
		tilt += (press_east*mark.slope.x+press_south*mark.slope.y)*firm;
	}

	if (rock>.01) {
		// Lava on lava: rust, ash and near-black beds down the steep faces.
		float level = height_m+macro*24.;
		vec2 gx = vec2(dFdx(height_m)/310.,0.);
		vec2 gy = vec2(dFdy(height_m)/310.,0.);
		float bed = textureGrad(grit,vec2(level/310.,.13),gx,gy).r;
		vec3 lava = mix(vec3(.034,.030,.036),vec3(.095,.054,.043),smoothstep(.40,.60,bed));
		lava = mix(lava,vec3(.135,.113,.104),smoothstep(.56,.72,bed));
		float white = smoothstep(.22,.42,albedo.b);
		float wall = rock*(1.-white)*smoothstep(.055,.20,steep);
		// Level ground: ash fields between tongues of old black lava.
		float tongue = smoothstep(-.07,.13,broad+macro*.35)*UV.y*rock*(1.-white)*(1.-smoothstep(3000.,11000.,dist));
		// Beds ring the crater's inside whatever its slope.
		float basin = (1.-smoothstep(.066,.080,length(local-vent)/vent_reach))*rock;
		wall = max(wall,basin*.75);
		albedo = mix(albedo,vec3(.040,.034,.038)*(1.+1.5*patch+macro),tongue*.6);
		albedo = mix(albedo,lava*(1.+1.2*patch),max(wall*(.30+.20*UV.y),basin*(.45+.35*UV.y)*.75));
		albedo *= mix(vec3(1.),mix(vec3(1.04,1.,.97),vec3(.52,.70,1.),shade*.7),white*rock);
	}

	float lake = 0.;
	if (moon && dot(zenith,land_up)>.9982) {
		vec2 q = vec2(dot(zenith,land_x),dot(zenith,land_y))*radius/dot(zenith,land_up);
		float day = 1.-dark;
		vec3 eye = (INV_VIEW_MATRIX*vec4(VIEW,0.)).xyz;
		// The crack: dark towards the floor, with old light in its seams.
		float deep = smoothstep(36.,-110.,height_m)*step(2800.,q.x);
		if (deep>0.) {
			// A few long seams from smooth waves, not the net of a noise.
			vec2 w = vec2(q.y+q.x*.35,height_m*1.6+q.x*.5);
			float seam = abs(sin(w.x*.021+1.7*sin(w.y*.017+.8*sin(w.x*.009)))+.55*sin(w.y*.043+2.*sin(w.x*.013)))+abs(patch)*.25;
			float line = 1.-smoothstep(.015,.10+dist*.00008,seam);
			line = max(line,.35*(1.-smoothstep(.0,.55,seam)));
			albedo *= mix(vec3(1.),vec3(.16,.24,.36),deep);
			glow += vec3(.010,.17,.29)*(line*1.2+.07)*deep*deep*(1.-.6*smoothstep(400.,1800.,dist));
		}
		// Sinter: every vent has its rings, warm outside, blue-green where it stays wet.
		vec2 v = q-valley.xy;
		float bowl = length(vec2(dot(v,valley.zw)/valley_size.x,dot(v,vec2(-valley.w,valley.z))/valley_size.y));
		if (bowl<1.3) {
			float crusty = (1.-smoothstep(.55,1.05,bowl+macro*.35))*.75;
			albedo = mix(albedo,mix(vec3(.62,.56,.46),vec3(.40,.35,.31),smoothstep(-.1,.12,patch))*(.85+clods),crusty);
			for (int i=0;i<12;i++) {
				float r = length(q-vents[i])+patch*7.+macro*4.;
				if (r>30.) continue;
				vec4 ring = sinter(r);
				albedo = mix(albedo,ring.rgb*(.8+clods*.8),ring.a);
			}
		}
		// A breath of violet over the crystal fields.
		float field = 1.-smoothstep(crystals.z*.55,crystals.z*1.1,length(q-crystals.xy)+macro*160.);
		albedo = mix(albedo,albedo*vec3(.86,.74,1.12)+vec3(.02,.008,.035),field*.8);
		// The lake: black ice, swept by the wind.
		vec2 l = q-lake_at;
		float turn = atan(l.y,l.x);
		float shore = lake_r*(1.+.09*sin(3.*turn+1.)+.05*sin(7.*turn)+.02*sin(17.*turn));
		lake = 1.-smoothstep(shore-5.,shore+3.,length(l)+patch*8.);
	}
	if (moon && dot(zenith,basin_up)>.9998) {
		vec2 q = vec2(dot(zenith,basin_x),dot(zenith,basin_y))*radius/dot(zenith,basin_up);
		for (int i=0;i<12;i++) {
			float r = length(q-basin_vents[i])+patch*7.+macro*4.;
			if (r>30.) continue;
			vec4 ring = sinter(r);
			albedo = mix(albedo,ring.rgb*(.8+clods*.8),ring.a);
		}
	}
	if (moon) {
		lake = max(lake,glassy);
		float day = 1.-dark;
		vec3 eye = (INV_VIEW_MATRIX*vec4(VIEW,0.)).xyz;
		if (lake>0.) {
			vec3 below = p-eye/max(dot(eye,n),.2)*2.2;
			vec2 at = abs(up.z)>.6 ? below.xy : (abs(up.y)>.6 ? below.xz : below.yz);
			vec2 slab = plates((abs(up.z)>.6 ? p.xy : (abs(up.y)>.6 ? p.xz : p.yz))/64.+vec2(macro,-macro)*.5,128.);
			vec2 shard = plates(at/16.+vec2(patch,-patch)*.7,512.);
			float px = max(length(dx),length(dy));
			float crack = (1.-smoothstep(.003+px*.003,.012+px*.014,slab.x))*min(1.,.035/(.012+px*.014));
			float hair = (1.-smoothstep(.01,.035+dist*.0012,shard.x))*(1.-smoothstep(60.,260.,dist));
			vec3 ice = mix(vec3(.006,.035,.070),vec3(.018,.105,.165),clamp(slab.y*.7+patch*1.5+.2,0.,1.));
			ice = mix(ice,vec3(.42,.66,.78),hair*.45);
			ice = mix(ice,vec3(.42,.64,.76),crack*.75);
			// Snow blown into long tongues.
			float blown = smoothstep(.11,.21,macro+broad*.5+patch*.25)*.7;
			blown *= 1.-.55*glassy*smoothstep(-.12,.10,macro*.7+patch*.5);
			ice = mix(ice,albedo*1.05,blown);
			float mirror = pow(1.-clamp(dot(eye,n),0.,1.),4.)*(1.-blown);
			glow += lake*mirror*mix(vec3(.025,.05,.075),vec3(.06,.115,.15),day);
			glow += lake*(1.-blown)*vec3(1.,.93,.8)*pow(clamp(dot(reflect(-eye,n),solar),0.,1.),420.)*4.*day;
			albedo = mix(albedo,ice,lake);
		}
	}

	// Sun glints on snow and quartz: one tiny mirror per cell, near the camera only.
	float spark = max(snow*.9,sand*.42)*(1.-lake)*(1.-smoothstep(9.,38.,dist));
	if (spark>.01 && sun>0.) {
		vec3 cell = floor(p*13.);
		vec3 q = fract(cell*vec3(.1031,.1030,.0973));
		q += dot(q,q.yxz+33.33);
		q = fract((q.xxy+q.yxx)*q.zyx)*2.-1.;
		vec3 middle = fract(p*13.)-.5;
		vec3 eye = (INV_VIEW_MATRIX*vec4(VIEW,0.)).xyz;
		float mirror = dot(normalize(q+n*1.1+vec3(.001)),normalize(eye+solar+vec3(.0001)));
		glow += vec3(1.,.96,.88)*smoothstep(.984,.997,mirror)*smoothstep(.42,.12,length(middle))*spark*sun*2.6;
	}

	vec3 off = local-vent;
	float away = length(off);
	if (away<vent_reach) {
		vec2 q = vec2(dot(off,east),dot(off,north));
		float r = max(length(q),1.);
		float angle = atan(q.y,abs(q.x)<.001 ? .001 : q.x);
		float turn = angle/TAU+.5;
		float px = max(length(dx),length(dy));
		// Pin the fault lines to the three steam outlets at 230 m.
		float distortion = smoothstep(0.,36.,abs(r-230.));
		float bend = macro*.44+patch*.026;
		float seam = abs(sin(1.5*angle+bend*distortion))*r;
		float crack = (1.-smoothstep(1.3+px*.5,5.5+px,seam))*(1.-smoothstep(310.,425.,r));
		// Lava streams: one per sector, winding down from the rim to its own length.
		float along = log2(r);
		float rim = vent_reach*.082;
		float stream = 0.;
		float bank = 0.;
		if (r>rim*.8 && r<vent_reach*.8) {
			for (int i=0;i<2;i++) {
				float count = i==0 ? 9. : 16.;
				float sector = turn*count;
				float id = floor(sector);
				float dice = fract(sin(id*12.9898+float(i)*4.1)*43758.5453);
				float phase = dice*40.;
				float wander = .15*sin(along*4.1+phase)+.055*sin(along*11.3+phase*2.3)+.016*sin(along*33.+phase*3.7);
				float jitter = .16*sin(along*23.+phase);
				float d = abs(sector-id-.5-wander)*TAU*r/count;
				float reach = r/vent_reach/(.16+.55*dice);
				float wide = mix(15.,4.,min(reach,1.))*(i==0 ? 1. : .6)*(1.+jitter*3.);
				float begin = smoothstep(rim*(i==0 ? .97 : 1.4),rim*(i==0 ? 1.12 : 1.7),r)*(1.-smoothstep(.75,1.,reach))*step(.22,dice);
				stream = max(stream,(1.-smoothstep(wide*.3,wide+px,d))*wide/(wide+px*.5)*begin);
				bank = max(bank,(1.-smoothstep(wide,wide*3.5+20.+px,d))*begin);
			}
		}
		// Hot pulses travel downhill.
		float beat = .5+.5*sin(along*34.-TIME*.55+patch*4.);
		// The lake fills the crater up to its level. Dark crust plates drift over it.
		float pool = (1.-smoothstep(vent_level-2.,vent_level+2.+px*.2,height_m+patch*5.))*(1.-smoothstep(400.,470.,r));
		float shore = (1.-smoothstep(vent_level,vent_level+34.,height_m+patch*18.))*(1.-smoothstep(430.,620.,r));
		float molten = 0.;
		if (pool>0.) {
			vec2 flow = q/54.+vec2(sin(TIME*.05+q.y*.011),cos(TIME*.043+q.x*.013))*.55+vec2(patch,macro)*.9;
			vec2 crust = plates(flow+200.,400.);
			// Fresh lava wells up in the middle, older crust gathers towards the shore.
			float fresh = clamp(1.-r/190.+macro*2.2+.15*sin(TIME*.21+q.x*.02),0.,1.);
			float open = 1.-smoothstep(.02,.05+.16*fresh+.08*pulse+px*.02,crust.x);
			float hot = smoothstep(.88-.45*fresh-.2*pulse,1.,crust.y);
			molten = max(open*(.55+.6*fresh),hot*.8)+.05+.10*fresh;
			molten = max(molten,(1.-smoothstep(0.,9.,abs(height_m+patch*5.-vent_level)*2.))*.7);
		}
		albedo *= 1.-.80*max(shore,.8*(1.-smoothstep(135.,430.,r)))*(1.-pool);
		albedo *= 1.-.72*bank*(1.-pool);
		// Pale ash on the rim, soot below it.
		float lip = r/vent_reach+macro*.02;
		albedo = mix(albedo,vec3(.36,.29,.25),.55*smoothstep(.070,.079,lip)*(1.-smoothstep(.083,.112,lip)));
		albedo *= 1.-.42*(1.-smoothstep(.060,.076,lip))*(1.-pool);
		albedo = mix(albedo,vec3(.012,.008,.008),pool);
		float ember = clamp(.7+patch*2.+clods,.15,1.3);
		float heat = pool*molten*1.25+max(crack*.8,stream*(.62+.75*beat*beat))*(1.-pool)*ember;
		// Deep red cools to it, orange, then yellow where it is thickest.
		vec3 fire = mix(vec3(1.,.055,.004),vec3(1.,.30,.025),smoothstep(.25,.95,heat));
		fire = mix(fire,vec3(1.,.66,.17),smoothstep(.95,1.5,heat+.25*pulse));
		glow += fire*heat*(1.5+2.6*pulse);
		// Rock around the lake is lit from below.
		glow += albedo*vec3(1.,.16,.02)*(1.-pool)*(1.-smoothstep(120.,1250.,r))*(1.2+2.4*pulse)*(.12+.88*dark);
	}

	ROUGHNESS = .98;
	// Perturb the actual slope using screen-space derivatives of the soil height.
	vec3 vx = dFdx(VERTEX);
	vec3 vy = dFdy(VERTEX);
	vec3 a = cross(vy,NORMAL);
	vec3 b = cross(NORMAL,vx);
	float det = dot(vx,a);
	vec3 slope = (dFdx(height)*a+dFdy(height)*b)*sign(det)/max(abs(det),.0000001);
	tilt -= n*dot(tilt,n);
	slope *= 1.-lake*.9;
	tilt *= 1.-lake;
	NORMAL = normalize(NORMAL-slope-(VIEW_MATRIX*vec4(tilt,0.)).xyz);
	if (air.a>0.) {
		// The same veil as horizon.gdshader draws over the globe.
		float veil = air.a*(murk+(.93-murk)*pow(1.-clamp(dot((VIEW_MATRIX*vec4(zenith,0.)).xyz,VIEW),0.,1.),3.));
		albedo *= 1.-veil;
		glow = glow*(1.-veil)+air.rgb*veil;
	}
	ALBEDO = albedo;
	EMISSION = glow;
}
