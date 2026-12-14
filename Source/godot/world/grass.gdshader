shader_type spatial;
render_mode cull_disabled, specular_disabled, world_vertex_coords;
#include "res://world/breeze.gdshaderinc"
#include "res://world/mist.gdshaderinc"
uniform float reach = 20.0;
uniform vec3 meadow : source_color;
varying vec3 herb;
varying vec3 world;

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	vec2 root = VERTEX.xz;
	float tip = step(0.5,VERTEX.y-base.y);
	vec3 eye = CAMERA_POSITION_WORLD;
	float d = distance(base,eye);
	// The same roots survive every distance transition. Broaden the last
	// silhouettes to blend into the ground without a ring of bare soil.
	float count = 5.0-2.0*smoothstep(3.0,6.0,d)-2.0*smoothstep(7.0,13.0,d);
	float fade = (1.0-smoothstep(0.65*reach,reach,d))*clamp(count-floor(UV.y),0.0,1.0);
	VERTEX = base;
	herb = meadow;
	if (fade>0.0) {
		float offset = INSTANCE_CUSTOM.r;
		float seed = fract(fract(UV.y)+offset);
		vec2 lean = NORMAL.xz;
		// Irregular spacing inside the cell keeps the roots off cliff edges.
		root += (INSTANCE_CUSTOM.rg-0.5)*0.092;
		root = clamp(root,base.xz-0.48,base.xz+0.48);
		vec2 look = normalize(eye.xz-root+vec2(0.0001));
		vec2 side = vec2(look.y,-look.x)+vec2(-lean.y,lean.x)*0.34;
		float wave = sin(dot(root,vec2(0.82,0.46)))+sin(dot(root,vec2(-0.57,1.35)));
		float field = 1.0+0.12*wave+0.16*sin(dot(root,vec2(0.87,-1.14)));
		float height = (0.40+0.43*seed+0.08*offset)*field*(1.0-0.8*cover)*(1.0-INSTANCE_CUSTOM.b);
		float width = (0.022+0.016*offset)*(1.0+1.4*smoothstep(3.0,15.0,d));
		vec2 gust = breeze(vec3(root.x,base.y,root.y),1.0-smoothstep(6.0,21.0,d));
		vec2 bend = lean*(0.16+0.50*seed)+gust*0.59;
		VERTEX.xz = root + (side*width*UV.x+tip*height*bend)*fade;
		VERTEX.y += height*tip*fade;
		float lightness = clamp(0.40+0.14*wave+0.23*seed,0.0,1.0);
		vec3 hue = meadow*mix(vec3(0.48,0.68,0.50),vec3(1.19,1.08,0.66),lightness);
		herb = hue*mix(0.59,1.08,tip)+vec3(0.105,0.057,0.016)*tip*seed;
		herb = mix(herb,vec3(0.89,0.93,0.96),cover*tip);
	}
	NORMAL = vec3(0.0,1.0,0.0);
	world = VERTEX;
}

void fragment() {
	NORMAL = normalize((VIEW_MATRIX*vec4(0.0,1.0,0.0,0.0)).xyz);
	vec4 haze = ground_mist(world,CAMERA_POSITION_WORLD,1.0);
	ALBEDO = herb*(1.0-damp*0.19)*(1.0-haze.a);
	EMISSION = haze.rgb*haze.a+herb*0.038;
	ROUGHNESS = 1.0;
}
