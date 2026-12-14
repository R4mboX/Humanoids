shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float leaves = 1.0;

void vertex() {
	// Shed each tree's small shadow sprays at its own point in autumn.
	if (UV.x>7.9 && UV.x<12.0 && leaves<=fract(COLOR.a+INSTANCE_CUSTOM.r)) {
		VERTEX = vec3(0.0);
	}
}
