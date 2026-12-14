shader_type spatial;
// Composite the nearest sheet directly over the opaque scene. Writing depth
// and full alpha makes the result independent of transparent chunk ordering.
render_mode depth_draw_always,blend_mix,unshaded,cull_disabled,fog_disabled;
#include "res://world/sky_color.gdshaderinc"
#include "res://world/mist.gdshaderinc"

uniform sampler2D background : hint_screen_texture,filter_linear,repeat_disable;
uniform bool isolated = false;
uniform float time_s;
uniform vec2 wind;
uniform float rainfall;
uniform float immersed;
varying vec3 world;
varying vec3 side;

void vertex() {
	world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
	side = NORMAL;
}

float ripple(vec2 p) {
	vec2 cell = floor(p);
	float seed = sky_hash(cell);
	float age = fract(time_s*1.78+seed*17.0);
	vec2 center = vec2(sky_hash(cell+5.0),sky_hash(cell-7.5))*0.58+0.21;
	float r = length(fract(p)-center);
	return step(seed,rainfall)*(1.0-age)*(1.0-smoothstep(0.01,0.058,abs(r-0.31*age)));
}

void fragment() {
	vec3 delta = CAMERA_POSITION_WORLD-world;
	vec3 eye = normalize(delta);
	float dist = length(delta);
	float daylight = 1.0-0.72*night-0.24*dusk;
	float access = COLOR.a;
	float depth = clamp(UV.x/5.5,0.0,1.0);
	vec2 stream = UV2;
	vec2 p = world.xz;
	// Bounded scrolling with two overlapping phases avoids stretching at bends.
	float flow_phase = fract(time_s*0.25);
	float front = dot(p-drift,vec2(0.27,0.19));
	float gust = 0.83+0.36*sin(front)+0.19*sin(front*2.35+1.47);
	vec2 velocity = 1.84*stream+0.56*wind*gust;
	vec2 a = p-velocity*flow_phase;
	vec2 b = p-velocity*fract(flow_phase+0.5);
	float wave = mix(puff(2.3*a),puff(2.3*b),abs(2.0*flow_phase-1.0));
	vec2 slopes = vec2(sin(2.4*p.x+1.6*p.y+time_s*1.52),cos(3.2*p.y-1.6*p.x-time_s*1.25));
	slopes *= 0.019+0.027*length(wind)*gust;
	slopes += (wave-0.5)*vec2(0.096,-0.065);
	float near_view = 1.0-smoothstep(11.0,28.0,dist);
	float foam = 0.0;
	if (abs(side.y)<0.5) {
		vec2 curtain = vec2(world.x+world.z,world.y+time_s*2.7);
		foam = 0.19+0.58*smoothstep(0.5,0.85,puff(curtain*vec2(6.7,1.4)));
	} else if (side.y>0.5) {
		foam = smoothstep(0.49,0.91,UV.y+wave*0.54)*0.77;
		if (rainfall>0.01 && near_view>0.0 && COLOR.r>0.5) {
			foam += near_view*ripple(p*2.5)*0.87;
		}
	}
	vec3 n = normalize(side+vec3(slopes.x,0.0,slopes.y));
	float fresnel = pow(1.0-clamp(abs(dot(n,eye)),0.0,1.0),3.0);
	vec3 sky_ray = reflect(-eye,n);
	sky_ray.y = abs(sky_ray.y);
	vec3 glimmer = dome(sky_ray,world);
	vec3 bed = texture(background,SCREEN_UV+slopes*0.031*near_view).rgb;
	vec3 tint = mix(vec3(0.22,0.78,0.73),vec3(0.035,0.24,0.48),depth);
	tint *= daylight*gain*(0.24+0.76*access);
	if (isolated && !FRONT_FACING) {
		discard;
	}
	vec3 water = isolated ? tint : mix(bed,tint,0.39+depth*0.45);
	if (!FRONT_FACING) {
		water = mix(bed,tint,0.15+0.57*fresnel);
	} else {
		water = mix(water,glimmer,(0.18+0.69*fresnel)*access);
	}
	vec3 white = vec3(0.89,0.99,1.0)*(0.15+0.85*access)*daylight*gain;
	water = mix(water,white,min(1.0,foam)*(0.35+0.65*near_view));
	vec4 haze = ground_mist(world,CAMERA_POSITION_WORLD,access);
	water = mix(water,haze.rgb,haze.a);
	water = mix(water,vec3(0.035,0.37,0.48)*daylight,immersed*smoothstep(0.0,12.0,dist));
	ALBEDO = water;
	ALPHA = isolated ? 0.65+0.3*foam : 1.0;
}
