shader_type spatial;
render_mode specular_disabled,world_vertex_coords;
#include "res://world/breeze.gdshaderinc"
#include "res://world/mist.gdshaderinc"

uniform vec3 crown_a : source_color;
uniform vec3 crown_b : source_color;
uniform float leaves = 1.0;
uniform float orchard = 1.0;
varying vec3 world;
varying float highlight;
varying float up;
varying float vegetation;

void vertex() {
	NORMAL = normalize(NORMAL);
	vec3 center = MODEL_MATRIX[3].xyz;
	float d = distance(CAMERA_POSITION_WORLD,center);
	int kind = int(INSTANCE_CUSTOM.r*10.0+0.5);
	float variation = INSTANCE_CUSTOM.g;
	float reach = INSTANCE_CUSTOM.b*100.0;
	float size = reach>0.0 ? 1.0-smoothstep(0.68*reach,reach,d) : 1.0;
	vec3 bend = vec3(0.0);
	highlight = 0.0;
	vegetation = 0.0;
	if (kind==3) {
		vegetation = 1.0;
		size *= orchard*smoothstep(0.02,0.65+variation*0.34,leaves);
		bend.xz = breeze(center,1.0-smoothstep(8.0,37.0,d))*0.114;
	} else if (kind==4) {
		highlight = 0.095;
	}
	VERTEX = center+(VERTEX-center+bend)*size;
	world = VERTEX;
	up = max(0.0,NORMAL.y);
}

void fragment() {
	vec4 haze = ground_mist(world,CAMERA_POSITION_WORLD,1.0);
	vec3 tint = COLOR.rgb*(1.0-damp*0.12*vegetation);
	tint = mix(tint,vec3(0.87,0.91,0.99),up*cover*vegetation*0.72);
	ALBEDO = tint*(1.0-haze.a);
	EMISSION = haze.rgb*haze.a+tint*highlight*(1.0-haze.a);
	ROUGHNESS = 1.0;
}
