shader_type canvas_item;
uniform mat3 frame;
void fragment(){
	vec2 p = (UV-.5)*vec2(2.,-2.);
	float r = dot(p,p);
	vec3 n = vec3(p,sqrt(max(0.,1.-r)));
	vec3 d = frame*n;
	float lat = degrees(asin(clamp(d.y,-1.,1.)));
	float lon = degrees(atan(d.x,-d.z));
	vec3 base = mix(vec3(.64,.33,.15),vec3(.09,.44,.74),step(0.,lat));
	float parallels = abs(mod(lat+7.5,15.)-7.5);
	float meridians = abs(mod(lon+15.,30.)-15.);
	float grid = min(parallels,meridians*max(.35,length(d.xz)));
	base = mix(base,vec3(.84,.97,1.),.56*(1.-smoothstep(.15,.85,grid)));
	base = mix(base,vec3(1.),1.-smoothstep(.4,1.3,abs(lat)));
	base *= .54+.58*max(0.,dot(n,normalize(vec3(-.25,.4,1.))));
	COLOR = vec4(base,1.-smoothstep(.98,1.,r));
}
