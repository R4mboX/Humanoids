shader_type spatial;
render_mode specular_disabled;
#include "res://world/mist.gdshaderinc"
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
}

void fragment() {
	vec4 haze = ground_mist(world,CAMERA_POSITION_WORLD,1.0);
	ALBEDO = COLOR.rgb*(1.0-haze.a);
	EMISSION = haze.rgb*haze.a;
	ROUGHNESS = 1.0;
}
