shader_type spatial;
render_mode specular_disabled;
#include "res://world/mist.gdshaderinc"
uniform vec3 meadow : source_color = vec3(0.44,0.655,0.286);
uniform sampler2D ore_faces : source_color, filter_nearest, repeat_disable;
uniform float wetness = 0.0;
uniform float snow = 0.0;
varying vec3 world;
varying vec3 surface;
varying vec3 side;
varying float sky;

float speckle(vec3 cell) {
	vec3 v = fract(cell * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yxz + 33.33);
	return fract((v.x + v.y) * v.z);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	surface = UV.y > 1.5 ? VERTEX + vec3(0.5) : world;
	side = NORMAL;
	sky = COLOR.a;
}

void fragment() {
	vec3 inner = surface - side * 0.002;
	vec3 cell = floor(inner);
	float top = max(side.y, 0.0);
	float flank = 1.0 - abs(side.y);
	vec2 plane = abs(side.y) > 0.5 ? surface.xz : (abs(side.x) > 0.5 ? surface.zy : surface.xy);
	vec2 fw = max(fwidth(plane),vec2(0.0001));
	float span = max(fw.x,fw.y);
	float close_up = 1.0 - smoothstep(0.035,0.17,span);
	// Vary the pigment continuously across adjacent faces and chunk borders.
	float scatter = 0.5 + 0.5 * sin(dot(surface,vec3(0.83,0.55,0.31)))
		* cos(dot(surface,vec3(-0.41,0.76,0.94)));
	float grain = speckle(floor(inner * 8.0));
	float broad = sin(surface.x * 0.29 + surface.z * 0.23) * cos(surface.z * 0.34 - surface.x * 0.04);
	vec3 tint = COLOR.rgb;
	if (abs(UV.x-8.0)<0.2 || UV.x>18.5) {
		float face = side.y>0.5 ? 0.0 : side.y< -0.5 ? 1.0 : side.z>0.5 ? 2.0 : side.z< -0.5 ? 3.0 : side.x>0.5 ? 4.0 : 5.0;
		vec2 local = fract(plane*vec2(side.x>0.5 || side.z< -0.5 ? -1.0 : 1.0,side.y>0.5 ? 1.0 : -1.0));
		float row = max(0.0,round(UV.x)-18.0);
		float rows = float(textureSize(ore_faces,0).y)/32.0;
		tint = texture(ore_faces,vec2((face+local.x)/6.0,(row+local.y)/rows)).rgb;
	} else if (abs(UV.x-3.0)<0.2) {
		float roots = speckle(floor(vec3(inner.x*8.0,cell.y,inner.z*8.0)));
		float rim = step(0.72+0.08*scatter+(roots-0.5)*0.13*close_up,fract(inner.y));
		tint = mix(vec3(0.535,0.32,0.209),meadow,max(top,flank*rim));
		tint += vec3(0.038,0.028,-0.01)*broad;
	} else if (abs(UV.x-1.0)<0.2) {
		tint = vec3(0.51,0.49,0.53) + vec3(0.03,0.029,0.018)*broad;
		tint += vec3(0.07,0.068,0.055)*(speckle(floor(inner*4.0))-0.46)*close_up;
	} else if (abs(UV.x-2.0)<0.2) {
		tint = vec3(0.56,0.35,0.23)+vec3(0.063,0.04,0.028)*(grain-0.5);
	} else if (abs(UV.x-4.0)<0.2) {
		tint = vec3(0.845,0.718,0.482)+vec3(0.045,0.049,0.045)*broad;
	} else if (abs(UV.x-17.0)<0.2) {
		tint = mix(vec3(0.66,0.77,0.89),vec3(0.865,0.91,0.99),top);
		tint += 0.035*grain;
	}
	tint *= 0.95+0.1*scatter + (grain-0.5)*0.13*close_up;
	if (UV.y<0.0) {
		float submerged = min(1.0,0.28-UV.y*0.105);
		tint = mix(tint,vec3(0.06,0.42,0.52),submerged);
	}
	float exposure = clamp(UV.y,0.0,1.0) * smoothstep(0.16,0.79,sky);
	tint = mix(tint,vec3(0.89,0.93,0.99),top*exposure*min(1.0,snow*(0.78+0.38*scatter+0.26*grain)));
	float wet = wetness*exposure*(1.0-snow);
	tint *= 1.0-wet*(0.19+top*0.12);
	tint *= 1.0-0.08*flank;
	ALBEDO = tint*(0.20+0.80*sky);
	EMISSION = tint*vec3(0.05,0.065,0.11)*(1.0-sky);
	vec4 haze = ground_mist(world,CAMERA_POSITION_WORLD,sky);
	ALBEDO *= 1.0-haze.a;
	// Broad grazing glints survive overcast skies, with no shine indoors.
	float glint = pow(1.0-abs(dot(NORMAL,VIEW)),3.0);
	EMISSION += wet*top*vec3(0.11,0.14,0.19)*glint*(0.8+0.2*grain);
	EMISSION = mix(EMISSION,haze.rgb,haze.a);
	ROUGHNESS = 1.0;
}

void light() {
	float lit = LIGHT_IS_DIRECTIONAL ? smoothstep(0.15,0.85,sky) : 1.0;
	DIFFUSE_LIGHT += mix(ALBEDO,vec3(1.0),0.38) * LIGHT_COLOR * ATTENUATION * max(dot(NORMAL,LIGHT),0.0) * lit / PI;
}
