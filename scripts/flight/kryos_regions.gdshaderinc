// The six countries of Kryos, the same borders as in kryos_regions.gd.
const vec3 KR_A = vec3(0.4114887,-0.0618883,0.9093112);
const vec3 KR_B = vec3(-0.5306622,0.7948717,0.2942389);
const vec3 KR_C = vec3(-0.7409957,-0.6036131,0.2942389);
const vec3 KR_FLAG = vec3(-0.4966190,0.0746920,0.8647489);

// near: Crown Mountains, Glass Sea, Quiet Plain. far: Hollow Land, Boiling Flats, Violet Reach.
void kryos_regions(vec3 n, out vec3 near_side, out vec3 far_side) {
	float most = 1.-smoothstep(.98262,.99731,dot(n,KR_FLAG));
	vec3 m = n+vec3(sin(n.y*7.+2.*sin(n.z*5.)),sin(n.z*8.+2.*sin(n.x*6.)),sin(n.x*7.5+2.*sin(n.y*5.5)))*.085;
	m += vec3(sin(n.z*31.+n.y*17.),sin(n.x*29.-n.z*19.),sin(n.y*33.+n.x*13.))*.018;
	vec3 q = vec3(dot(m,KR_A),dot(m,KR_B),dot(m,KR_C));
	vec3 p = pow(abs(q),vec3(14.));
	p *= most/(p.x+p.y+p.z);
	vec3 side = step(vec3(0.),q);
	near_side = p*side;
	far_side = p*(1.-side);
}

// Seen from the sky: a tint over the pale sheet. `tone`: 0 dark rock .. 1 snow.
vec3 kryos_tint(vec3 n, vec3 c, float tone) {
	vec3 a;
	vec3 b;
	kryos_regions(n,a,b);
	c = mix(c,c*vec3(1.08,1.06,1.02)+vec3(.02),a.x*.6);
	c = mix(c,vec3(.030,.135,.225)+c*.24,a.y*.80);
	c = mix(c,c*vec3(1.05,1.02,.97)+vec3(.03),a.z*.7);
	c = mix(c,c*vec3(.60,.93,1.06),b.x*.75);
	c = mix(c,c*vec3(1.05,.80,.56)+vec3(.03,.012,0.),b.y*.85);
	c = mix(c,c*vec3(.84,.66,1.10)+vec3(.02,.0,.04),b.z*.85);
	return c;
}
