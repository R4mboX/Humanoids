shader_type spatial;
render_mode cull_disabled, specular_disabled, vertex_lighting, world_vertex_coords;
#include "res://world/breeze.gdshaderinc"
#include "res://world/mist.gdshaderinc"

uniform sampler2D fir_bark : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D needles : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D bark : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rings : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D worn : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D sprig : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D vein : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 crown_a : source_color;
uniform vec3 crown_b : source_color;
uniform float leaves = 1.0;
varying vec3 world;
varying vec4 haze;
varying float top;
varying flat int surface;
varying vec2 coord;

void vertex() {
	// See next/botany.mjs. Every triangle has a single texture index.
	surface = int(floor(UV.x*0.5+0.08));
	coord = UV-vec2(2.0*float(surface),0.0);
	COLOR.rgb *= 2.0;
	NORMAL = normalize(NORMAL);
	top = max(0.0,NORMAL.y);
	if (surface==10) {
		NORMAL = vec3(0.0,1.0,0.0);
		top = 0.8;
		vec3 anchor = MODEL_MATRIX[3].xyz;
		VERTEX.xz += breeze(VERTEX,1.0-smoothstep(8.0,37.0,distance(anchor,CAMERA_POSITION_WORLD)))*clamp((VERTEX.y-anchor.y)*0.014,0.0,0.14);
	} else if (surface==8) {
		COLOR.rgb = pow(max(COLOR.rgb,vec3(0.0)),vec3(0.48))*0.88;
	} else if (surface==6 || surface==7) {
		// The original vertex pigments are linear. The compatibility
		// renderer shades these custom colours in display space.
		COLOR.rgb = pow(max(COLOR.rgb,vec3(0.0)),vec3(0.52))*0.88;
		// Share the bending field at the attachment point of every fruit.
		vec3 anchor = MODEL_MATRIX[3].xyz;
		float h = max(0.0,VERTEX.y-anchor.y);
		VERTEX.xz += breeze(anchor,1.0-smoothstep(7.0,20.0,distance(anchor,CAMERA_POSITION_WORLD)))*h*0.065;
		if (surface==6 && COLOR.g>COLOR.r) {
			COLOR.rgb = mix(COLOR.rgb,crown_b,0.1);
		}
	} else if (surface==4 || surface==5) {
		NORMAL = vec3(0.0,1.0,0.0);
		top = 0.86;
		vec3 anchor = MODEL_MATRIX[3].xyz;
		float d = distance(anchor,CAMERA_POSITION_WORLD);
		float lightness = min(COLOR.g,1.02);
		float t = clamp(0.65*lightness+0.38*INSTANCE_CUSTOM.r-0.18,0.0,1.0);
		vec3 hue = mix(crown_a,crown_b,t);
		// Preserve the generator's blue shade and warm sunlit leaf tips.
		vec3 shade = mix(vec3(0.29,0.51,0.61),vec3(1.01,0.98,0.84),lightness);
		COLOR.rgb = hue*shade*(0.36+0.78*lightness);
		if (leaves<=fract(COLOR.a+INSTANCE_CUSTOM.r)) {
			VERTEX = anchor;
		} else {
			vec2 sway = breeze(VERTEX,1.0-smoothstep(8.0,37.0,d));
			VERTEX.xz += sway*clamp((VERTEX.y-anchor.y)*0.019,0.0,0.16);
		}
	} else if (surface==0) {
		COLOR.rgb = COLOR.rgb*0.86+vec3(0.058,0.057,0.055);
	}
	world = VERTEX;
	haze = ground_mist(world,CAMERA_POSITION_WORLD,1.0);
}

void fragment() {
	vec3 tint = COLOR.rgb;
	if (surface==10) {
		vec4 spray = texture(needles,coord);
		if (spray.a<0.39) { discard; }
		tint *= spray.rgb;
	} else if (surface==9) {
		tint *= texture(fir_bark,coord*vec2(2.0,1.0)).rgb;
	} else if (surface==4) {
		vec4 spray = texture(sprig,coord);
		if (spray.a<0.39) { discard; }
		tint *= spray.rgb;
	} else if (surface==5) {
		tint *= texture(vein,coord).rgb;
	} else if (surface==0) {
		tint *= texture(bark,coord).rgb;
	} else if (surface==1) {
		tint *= texture(rings,coord).rgb;
	} else if (surface==2) {
		tint *= texture(worn,coord).rgb;
	} else if (surface==3 && tint.g>tint.r) {
		tint *= 0.65+0.64*texture(bark,world.xz*1.6).g;
	}
	tint = mix(tint*(1.0-damp*0.13),vec3(0.87,0.91,0.99),top*cover*(surface==7 ? 0.24 : 0.74));
	ALBEDO = tint*(1.0-haze.a);
	EMISSION = haze.rgb*haze.a+tint*(surface==0 ? 0.015 : (surface==7 ? 0.22 : 0.085))*(1.0-haze.a);
	ROUGHNESS = 1.0;
}
