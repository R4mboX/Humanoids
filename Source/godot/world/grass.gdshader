shader_type spatial;
render_mode specular_disabled;
uniform float reach = 20.0;
uniform bool motion = true;
varying float tip;

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	tip = VERTEX.y + 0.5;
	float visible = 1.0 - smoothstep(reach * 0.72, reach, distance(base, CAMERA_POSITION_WORLD));
	VERTEX.y = tip * visible - 0.5;
	VERTEX.xz *= visible * (1.0 - 0.55 * tip);
	if (motion) {
		VERTEX.x += visible * tip * 0.26 * sin(TIME * 1.8 + base.x * 0.65 + base.z * 0.31);
	}
}

void fragment() {
	ALBEDO = mix(vec3(0.09,0.22,0.043),vec3(0.4,0.65,0.11),tip);
	ROUGHNESS = 1.0;
}
