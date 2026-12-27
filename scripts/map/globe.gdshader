shader_type canvas_item;
// Orthographic globe of Chubterra drawn on a square ColorRect.
// The rect spans [-extent, extent] planet radii around the planet centre.

uniform sampler2D albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D poles : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D cloud_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_albedo = false;
uniform bool has_clouds = false;
uniform sampler2D kryos_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_kryos = false;
uniform vec3 looks[40];             // directions the scan probes looked in (contracts.gd)
uniform int look_count = 0;
uniform bool mapped = false;
#include "res://scripts/flight/kryos_regions.gdshaderinc"
uniform float cap = 0.56;             // colatitude radius of each polar cap sheet
uniform mat3 inv_view = mat3(1.0);   // view space -> planet frame
uniform vec3 sun = vec3(0.0, 0.8, 0.6);
uniform float extent = 1.22;
uniform float air_top = 0.2;          // atmosphere top in planet radii
uniform float cloud_amount = 0.5;
uniform float grid = 1.0;


float hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.11, 0.17, 0.13));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x),
	               mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
	           mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x),
	               mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}

float fbm(vec3 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		s += a * noise(p);
		p = p * 2.03 + vec3(1.7, 9.2, 3.1);
		a *= 0.5;
	}
	return s;
}

float gridline(float value, float width) {
	float d = abs(fract(value + 0.5) - 0.5);
	return 1.0 - smoothstep(0.0, width, d);
}

uniform bool icy = false;
void fragment() {
	vec2 q = (UV * 2.0 - 1.0) * extent;
	q.y = -q.y;
	float r = length(q);
	float aa = max(fwidth(r), 1e-4);

	// Atmosphere behind/around the limb.
	vec3 limb = normalize(inv_view * vec3(q / max(r, 1e-4), 0.0));
	float lit_limb = smoothstep(-0.35, 0.45, dot(limb, sun));
	float h = max(r - 1.0, 0.0);
	float glow = 0.95 * exp(-h / 0.028) + 0.22 * exp(-h / 0.10);
	glow *= 1.0 - smoothstep(air_top * 0.85, air_top, h);
	vec3 air = mix(vec3(0.16, 0.42, 0.75), vec3(0.45, 0.86, 1.0), lit_limb);
	vec4 back = vec4(air, glow * (0.22 + 0.78 * lit_limb));

	// The planet itself, computed for every texel so derivatives stay valid at the rim.
	float z = sqrt(max(1.0 - r * r, 0.0));
	vec3 d = normalize(inv_view * vec3(q, z));
	float lon = atan(d.x, d.y);
	float lat = asin(clamp(d.z, -1.0, 1.0));
	vec2 uv = vec2(lon / TAU + 0.5, 0.5 - lat / PI);
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	dx.x -= round(dx.x);
	dy.x -= round(dy.x);
	// Polar caps come from their own azimuthal sheet.
	float south = step(d.z, 0.0);
	float theta = acos(clamp(abs(d.z), 0.0, 1.0));
	vec2 l = d.xy / max(length(d.xy), 1e-6) * theta / cap;
	vec2 puv = vec2((l.x * 0.5 + 0.5) * 0.5 + south * 0.5, l.y * 0.5 + 0.5);
	vec2 pdx = dFdx(puv);
	vec2 pdy = dFdy(puv);
	vec3 base = mix(vec3(0.33, 0.52, 0.29), vec3(0.40, 0.58, 0.32), noise(d * 40.0));
	if (has_albedo) {
		base = textureGrad(albedo, uv, dx, dy).rgb;
		vec3 polar = textureGrad(poles, puv, pdx, pdy).rgb;
		base = mix(base, polar, smoothstep(radians(60.0), radians(66.0), abs(lat)));
	}
	if (icy && has_kryos) {
		vec4 s = textureGrad(kryos_map, uv, dx, dy);
		base = mix(mix(vec3(.07, .10, .15), vec3(.36, .48, .60), smoothstep(.05, .5, s.b)), vec3(.80, .89, .96), smoothstep(.45, .92, s.b));
		base = kryos_tint(d, base, s.b);
		base = mix(base, vec3(.05, .28, .45), clamp((s.a - .25) / .75, 0.0, 1.0) * .8);
		vec3 e = normalize(vec3(d.y + 1e-5, -d.x, 0.0));
		base *= clamp(1.0 + dot(e * (s.r - .5) + cross(d, e) * (s.g - .5), sun) * -2.2, .45, 1.35);
		if (!mapped) {
			// What no probe has seen is only a pale guess under a grid of dots.
			float seen = 0.;
			float edge_ = 0.;
			for (int i = 0; i < look_count; i++) {
				float k = dot(d, looks[i]);
				seen = max(seen, smoothstep(.300, .318, k));
				edge_ = max(edge_, 1.0 - smoothstep(.004, .016, abs(k - .309)));
			}
			float grey = dot(base, vec3(.33));
			vec3 fog = vec3(.055, .095, .14) + vec3(.10, .13, .16) * smoothstep(.35, .8, grey) * .5;
			vec2 cell = fract(vec2(lon * cos(lat), lat) * 22.0) - .5;
			fog += vec3(.05, .09, .11) * (1.0 - smoothstep(.05, .11, length(cell)));
			base = mix(fog, base, seen);
			base += vec3(.10, .55, .50) * edge_ * (1.0 - seen * .6) * .6;
		}
	} else if(icy) base=mix(vec3(.07,.105,.15),vec3(.76,.86,.97),smoothstep(.37,.56,fbm(d*7.)+.12*abs(d.z)));
	float ndl = dot(d, sun);
	float day = smoothstep(-0.10, 0.28, ndl);
	vec3 surface = base * (0.86 + 0.22 * max(ndl, 0.0));
	// Clouds: the sheet of the flight view, drifting slowly eastward, over their own shadow.
	float cloud = 0.0;
	if (has_clouds && !icy && cloud_amount > 0.0) {
		vec2 drift = vec2(TIME * 0.00064, 0.0);
		vec2 toward = vec2(-0.006, -0.008);
		float raw = textureGrad(cloud_map, uv - drift, dx, dy).r;
		float under = textureGrad(cloud_map, uv - drift + toward, dx, dy).r;
		cloud = smoothstep(0.05, 0.60, raw) * cloud_amount;
		surface *= 1.0 - 0.42 * smoothstep(0.08, 0.6, under) * cloud_amount;
		surface = mix(surface, mix(vec3(0.78, 0.84, 0.93), vec3(0.99), clamp(0.6 + (raw - under) * 1.5, 0.0, 1.0)), cloud);
	}
	// Night side stays readable: dim and cool, never black.
	vec3 night = surface * vec3(0.26, 0.31, 0.45);
	vec3 shade = mix(night, surface, day);
	// Warm band along the terminator.
	shade += vec3(0.55, 0.26, 0.08) * 0.22 * (1.0 - smoothstep(0.0, 0.22, abs(ndl - 0.04))) * (1.0 - cloud * 0.5);
	// Latitude / longitude grid every 30 degrees.
	float lat_deg = degrees(lat) / 30.0;
	float lon_deg = degrees(lon) / 30.0;
	float wlat = max(length(vec2(dx.y, dy.y)) * 180.0 / 30.0 * 1.2, 1e-4);
	float wlon = max(length(vec2(dx.x, dy.x)) * 360.0 / 30.0 * 1.2, 1e-4);
	float g = gridline(lat_deg, wlat) * 0.6;
	g = max(g, gridline(lon_deg, wlon) * 0.6 * (1.0 - smoothstep(1.2, 1.45, abs(lat))));
	float equator = 1.0 - smoothstep(0.0, wlat * 1.6, abs(lat_deg));
	shade = mix(shade, vec3(0.55, 0.95, 0.92), max(g * 0.22, equator * 0.45) * grid);
	// Limb haze.
	float rim = pow(1.0 - z, 3.0);
	shade = mix(shade, air * (0.35 + 0.75 * day), rim * 0.75);
	float edge = 1.0 - smoothstep(1.0 - aa, 1.0 + aa, r);
	vec4 col = mix(back, vec4(shade, 1.0), edge);
	COLOR = col;
}
