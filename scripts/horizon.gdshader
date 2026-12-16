shader_type sky;
uniform vec3 zenith : source_color;
uniform vec3 horizon : source_color;
uniform vec3 cloud : source_color;
uniform vec3 solar;
uniform float night;
uniform sampler2D weather : repeat_enable, filter_linear_mipmap;

void sky() {
	vec3 d = EYEDIR;
	float elevation = max(d.y,0.);
	float mu = max(0.,dot(d,solar));
	vec3 sky_color = mix(horizon,zenith,1.-exp(-elevation*3.4));
	vec3 sunlight = mix(vec3(1.,.51,.22),vec3(1.,.94,.83),smoothstep(.04,.55,solar.y));
	sky_color += sunlight*(pow(mu,12.)*.32 + pow(mu,320.)*.65 + 6.*smoothstep(.99989,.99994,mu))*(1.-night);
	vec2 uv = d.xz/(elevation+.065)*.23;
	float stars = fract(sin(dot(floor(SKY_COORDS*vec2(2600.,1300.)),vec2(31.7,99.1)))*19827.);
	sky_color += vec3(smoothstep(.998,.99999,stars)*night*elevation);
	float n = texture(weather,uv).r + .19*texture(weather,uv*3.1).r;
	float cover = smoothstep(.54,.77,n)*smoothstep(.015,.19,elevation);
	vec3 vapor = cloud*mix(1.24,.63,smoothstep(.56,.91,n));
	COLOR = mix(sky_color,vapor,cover*.88);
}
