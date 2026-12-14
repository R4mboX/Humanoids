shader_type sky;
uniform vec3 high : source_color;
uniform vec3 rim : source_color;
uniform float gain = 1.0;

void sky() {
	float t = clamp(EYEDIR.y * 1.2,0.0,1.0);
	COLOR = mix(rim,high,sqrt(t)) * gain;
}
