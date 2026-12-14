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
	float clock = time_s*(1.29+seed*0.81)+seed*17.0;
	float age = fract(clock);
	cell += floor(clock)*vec2(4.31,7.53);
	vec2 center = vec2(sky_hash(cell+5.0),sky_hash(cell-7.5))*0.43+0.285;
	float r = length(fract(p)-center);
	float ring = abs(r-0.27*age);
	return step(sky_hash(cell),rainfall)*smoothstep(0.0,0.12,age)*(1.0-age)
		*(1.0-smoothstep(0.004,0.032,ring));
}

void fragment() {
	vec3 delta = CAMERA_POSITION_WORLD-world;
	vec3 eye = normalize(delta);
	float dist = length(delta);
	float daylight = 1.0-0.72*night-0.24*dusk;
	float access = COLOR.a;
	float depth = smoothstep(0.0,7.0,UV.x);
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
	slopes *= 0.22+0.78*near_view;
	float foam = 0.0;
	if (abs(side.y)<0.5) {
		float across = world.x+world.z;
		float along = world.y+time_s*2.7;
		float stripe = puff(vec2(across*6.7,along*1.45));
		float spray = sin(across*17.0+along*1.6)+0.52*sin(across*37.0-along*2.7);
		foam = 0.08+0.41*smoothstep(0.47,0.8,stripe+0.084*spray);
		foam += 0.33*smoothstep(0.46,0.93,COLOR.g)*stripe;
	} else if (side.y>0.5) {
		// Only a higher neighbouring sheet marks the foot of a fall.
		float spray = smoothstep(0.39,0.82,COLOR.g+wave*0.5);
		foam = spray*(0.62+0.33*puff(p*9.1-time_s*1.7));
		foam += smoothstep(0.7,1.12,UV.y+wave*0.38)*0.24;
		if (rainfall>0.01 && near_view>0.0 && COLOR.r>0.5) {
			vec2 pool = mat2(vec2(0.93,0.38),vec2(-0.38,0.93))*p;
			float rings = ripple(pool*1.54);
			if (fine_clouds && dist<12.0) {
				rings += ripple(pool.yx*2.13+2.7)*(1.0-smoothstep(7.0,12.0,dist))*0.58;
			}
			foam += near_view*rings*0.74;
		}
	}
	vec3 n = normalize(side+vec3(slopes.x,0.0,slopes.y));
	float fresnel = pow(1.0-clamp(abs(dot(n,eye)),0.0,1.0),3.0);
	vec3 sky_ray = reflect(-eye,n);
	sky_ray.y = abs(sky_ray.y);
	vec3 glimmer = dome(sky_ray,world);
	float sun_path = pow(max(dot(sky_ray,to_sun),0.0),54.0);
	float moon_path = pow(max(dot(normalize(sky_ray.xz+vec2(0.0001)),normalize(to_moon.xz+vec2(0.0001))),0.0),112.0);
	float sparkle = (0.25+0.75*wave)*(1.0-0.88*cloud_cover);
	glimmer += sparkle*mix(vec3(0.71,0.65,0.52)*sun_path,vec3(0.43,0.48,0.69)*moon_path,night);
	vec3 bed = texture(background,SCREEN_UV+slopes*0.031*near_view).rgb;
	// Water has one base pigment. Depth attenuates the riverbed instead
	// of changing hue at the steps between columns.
	vec3 tint = vec3(0.096,0.625,0.727)*(0.94+0.085*wave);
	tint *= daylight*gain*(0.24+0.76*access);
	if (isolated && !FRONT_FACING) {
		discard;
	}
	vec3 water = isolated ? tint : mix(bed,tint,0.49+depth*0.39);
	if (!FRONT_FACING) {
		water = mix(bed,tint,0.15+0.57*fresnel);
	} else {
		water = mix(water,glimmer,(0.15+0.71*fresnel)*access);
	}
	vec3 white = vec3(0.89,0.99,1.0)*(0.15+0.85*access)*daylight*gain;
	water = mix(water,white,min(1.0,foam)*(0.35+0.65*near_view));
	vec4 haze = ground_mist(world,CAMERA_POSITION_WORLD,access);
	water = mix(water,haze.rgb,haze.a);
	water = mix(water,vec3(0.035,0.37,0.48)*daylight,immersed*smoothstep(0.0,12.0,dist));
	ALBEDO = water;
	ALPHA = isolated ? 0.65+0.3*foam : 1.0;
}
