uniform vec2 wind;
uniform bool motion = true;
uniform float time_s;
uniform float cover;
uniform float damp;

// Coherent across chunk boundaries. All displacements are in world units.
vec2 breeze(vec3 anchor, float distance_fade) {
	if (!motion || distance_fade<=0.0) {
		return vec2(0.0);
	}
	float front = dot(anchor.xz,vec2(0.27,0.19))-time_s*1.35;
	float gust = 0.76+0.38*sin(front)+0.21*sin(front*2.35+1.47);
	float flutter = sin(time_s*2.7+anchor.x+anchor.z*0.68);
	return (wind*gust+vec2(flutter,cos(front))*0.095)*distance_fade;
}
