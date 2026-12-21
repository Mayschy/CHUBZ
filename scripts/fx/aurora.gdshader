shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform float drive;
uniform bool face;
varying vec3 local_point;

void vertex() {
	local_point = VERTEX;
	if (!face) {
		float t = clamp(.5-VERTEX.y,0.,1.);
		VERTEX.y = .5-t*(1.8+6.6*drive);
		VERTEX.xz *= 1.+.45*t+.16*t*t;
	}
}

void fragment() {
	float pulse = .985+.015*sin(TIME*9.);
	float intensity = sqrt(drive)*pulse;
	vec3 light;
	if(face){
		float d = abs(length(local_point.xz)-.87);
		float halo = exp(-d*4.8)*(1.-smoothstep(1.2,1.98,length(local_point.xz)));
		float channel = 1.-smoothstep(.078,.158,d);
		light = vec3(.005,.46,1.)*halo*2.7 + vec3(.05,2.4,4.)*channel;
		light += vec3(3.2,4.7,5.)*exp(-d*d*295.);
	} else {
		float t = clamp(.5-local_point.y,0.,1.);
		float falloff = exp(-6.8*t)*(1.-smoothstep(.48,1.,t));
		float facing = abs(dot(NORMAL,VIEW));
		light = mix(vec3(.015,.66,1.),vec3(.13,.14,.67),smoothstep(.04,.77,t));
		light *= falloff*.21*facing*facing;
	}
	ALBEDO = light*intensity;
	ALPHA = 1.;
}
