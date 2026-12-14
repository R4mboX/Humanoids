uniform vec3 mist_color : source_color;
uniform float mist_amount = 0.0;
uniform float shore = 29.0;

vec4 ground_mist(vec3 world_pos, vec3 eye, float open_sky) {
	vec3 delta = world_pos-eye;
	float reach = length(delta);
	float structure = 1.1*sin(world_pos.x*0.25+world_pos.z*0.16)+0.82*cos(world_pos.z*0.36);
	float valley = 1.0-smoothstep(shore+0.8,shore+10.0,world_pos.y+structure);
	float layer = max(0.0,1.0-abs(delta.y)*0.22);
	float falloff = smoothstep(3.0,30.0,reach)*(0.09+0.91*valley);
	float veil = (falloff+0.11*layer*smoothstep(0.0,12.0,reach))*mist_amount;
	return vec4(mist_color,clamp(veil*smoothstep(0.24,0.84,open_sky),0.0,0.65));
}
