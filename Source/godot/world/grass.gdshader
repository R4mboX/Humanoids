shader_type spatial;
render_mode cull_disabled,specular_disabled,world_vertex_coords;
#include "res://world/breeze.gdshaderinc"
#include "res://world/mist.gdshaderinc"
uniform float reach = 20.0;
uniform vec3 meadow : source_color;
varying float tip;
varying float tint;
varying float blossom;
varying vec3 world;

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	float d = distance(base,CAMERA_POSITION_WORLD);
	float lod = 1.0-smoothstep(reach*0.69,reach,d);
	tip = UV.y;
	tint = INSTANCE_CUSTOM.r;
	blossom = UV.x*INSTANCE_CUSTOM.g;
	float distant = 1.0-smoothstep(0.34*reach,0.79*reach,d);
	// The two secondary blades recede before the central silhouette.
	float blade = UV.x>0.5 ? distant : 1.0;
	VERTEX = base+(VERTEX-base)*blade*lod;
	VERTEX.y = base.y+(VERTEX.y-base.y)*(1.0-cover*0.63);
	VERTEX.xz += breeze(base,distant)*tip*tip*0.106*blade*lod;
	NORMAL = vec3(0.0,1.0,0.0);
	world = VERTEX;
}

void fragment() {
	NORMAL = normalize((VIEW_MATRIX*vec4(0.0,1.0,0.0,0.0)).xyz);
	vec3 herb = meadow*mix(0.55,1.19,tip)*(0.81+0.31*tint);
	herb = mix(herb,vec3(1.0,0.82,0.38),blossom*smoothstep(0.67,0.78,tip));
	herb = mix(herb,vec3(0.89,0.93,0.96),cover*tip);
	vec4 haze = ground_mist(world,CAMERA_POSITION_WORLD,1.0);
	ALBEDO = herb*(1.0-damp*0.19)*(1.0-haze.a);
	EMISSION = haze.rgb*haze.a+herb*0.043;
	ROUGHNESS = 1.0;
}
