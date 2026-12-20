// The sky and its reflection share one dome. Clouds sit on a horizontal
// plane in world space. A moving eye sees parallax without dragging the sky.
uniform sampler2D noise_grid : repeat_enable,filter_linear;
uniform sampler2D cloud_map : repeat_enable,filter_linear_mipmap;
uniform bool fine_clouds;
uniform float cloud_time;
uniform vec3 high : source_color;
uniform vec3 rim : source_color;
uniform float gain = 1.0;
uniform float night = 0.0;
uniform float dusk = 0.0;
uniform float cloud_cover = 0.25;
uniform vec3 to_sun;
uniform vec3 to_moon;
uniform sampler2D moon_face : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 drift;
uniform vec4 horizon_a;
uniform vec4 horizon_b;
uniform float shower;
uniform float after_rain;
uniform float lightning;
uniform sampler2D lightning_map : filter_linear_mipmap,repeat_disable;
uniform int bolt;
uniform float phase;
uniform vec2 pulses;
uniform vec2 strike_dir;

float sky_hash(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031,0.1030,0.0973));
	v += dot(v,v.yzx+33.33);
	return fract((v.x+v.y)*v.z);
}

float puff(vec2 p) {
	vec2 i=floor(p);
	vec2 u=fract(p);
	u=u*u*(3.0-2.0*u);
	// One bilinear read replaces four hashes per cloud octave.
	return texture(noise_grid,(i+u+vec2(0.5))/128.0).r;
}

float diffusion(vec2 p, vec2 area) {
	vec2 q = p/area;
	return exp(-dot(q,q));
}

vec3 discharge(vec3 ray) {
	float face = dot(ray.xz,strike_dir);
	if (face<0.04) { return vec3(0.0); }
	vec2 q = vec2(dot(ray.xz,vec2(-strike_dir.y,strike_dir.x)),ray.y)/face;
	if (bolt==3) {
		return vec3(0.19,0.20,0.36)*pulses.x*diffusion(q-vec2(0.0,0.22),vec2(0.59,0.19));
	}
	vec2 uv = vec2(0.50+q.x*0.4,0.8-q.y*0.8);
	if (min(uv.x,uv.y)<0.0 || max(uv.x,uv.y)>1.0) { return vec3(0.0); }
	vec3 ch = texture(lightning_map,vec2(uv.x,(uv.y+float(bolt))/3.0)).rgb;
	float side = step(0.0,q.x);
	float power = bolt==2 ? mix(pulses.x,pulses.y,side) : pulses.x;
	float travel = phase*9.2-(0.77-q.y);
	vec3 ion = vec3(0.425,0.675,1.0);
	float aura;
	if (bolt==1) {
		travel = phase*4.8-length((q-vec2(-0.04,0.59))*vec2(0.94,1.21));
		ion = vec3(0.695,0.488,1.0);
		aura = pulses.x*diffusion(q-vec2(0.0,0.49),vec2(0.84,0.22));
	} else if (bolt==2) {
		travel = (phase-0.116*side)*9.3-(0.8-q.y);
		aura = pulses.x*diffusion(q-vec2(-0.37,0.68),vec2(0.24,0.25))
			+pulses.y*diffusion(q-vec2(0.36,0.60),vec2(0.21,0.2));
	} else {
		aura = pulses.x*diffusion(q-vec2(-0.11,0.65),vec2(0.29,0.21));
	}
	float spark = power*smoothstep(-0.07,0.01,travel)*(1.0-smoothstep(0.59,0.79,q.y));
	float fade = smoothstep(-0.08,0.01,q.y)*(1.0-smoothstep(0.8,1.0,q.y));
	return fade*(1.0-smoothstep(0.87,1.24,abs(q.x)))*(ion*(aura*0.68+spark*(ch.b*0.34+ch.g*0.81))+vec3(1.0,0.992,1.0)*spark*ch.r*1.72);
}

// Distance between unit directions keeps the disc and its haze circular
// at every elevation, including in the reflected sky.
vec3 sun_glow(vec3 sky_color, float radius) {
	float limb = max(radius-0.076,0.0);
	float warmth = (radius-0.182)/0.061;
	vec3 haze = vec3(1.0,0.79,0.44)*(0.182*exp(-6.2*radius*radius)+0.254*exp(-59.0*radius*radius));
	haze += vec3(1.0,0.73,0.35)*(0.25*exp(-11.0*limb)+0.233*exp(-39.0*limb));
	haze += vec3(1.0,0.61,0.12)*0.042*exp(-warmth*warmth);
	vec3 disc = mix(vec3(1.0,1.0,0.969),vec3(1.0,0.973,0.821),smoothstep(0.028,0.081,radius));
	float coverage = 1.0-smoothstep(0.072,0.086,radius);
	return mix(sky_color+haze*(1.0-night),disc,coverage*(1.0-night));
}

vec3 dome(vec3 ray, vec3 origin) {
	float y = clamp(ray.y,0.0,1.0);
	float elevation = smoothstep(0.0,0.7,y);
	vec3 sky_color = mix(rim,high,0.37*sqrt(y)+0.63*elevation);
	float sunlight = max(0.0,dot(ray,to_sun));
	if (night<1.0 && sunlight>0.0) {
		sky_color = sun_glow(sky_color,length(ray-to_sun));
	}
	float disc = max(0.0,dot(ray,to_moon));
	if (night>0.001 && ray.y>0.0) {
		vec2 chart = ray.xz * (126.0/(1.0+ray.y));
		vec2 cell = floor(chart);
		float star = sky_hash(cell);
		vec2 offset = vec2(sky_hash(cell+5.0),sky_hash(cell-7.5))*0.56+0.22;
		float distance_star = length(fract(chart)-offset);
		float glint = 1.0-smoothstep(0.0,0.11+0.15*step(0.998,star),distance_star);
		sky_color += night*smoothstep(0.0,0.28,y)*step(0.973,star)*glint*vec3(0.98,0.91,0.8);
		sky_color += night*vec3(0.46,0.53,0.92)*(0.21*pow(disc,11.0)+0.46*pow(disc,92.0));
		if (disc>0.983) {
			vec3 east = normalize(cross(to_moon,vec3(0.0,1.0,0.0)));
			vec2 local = vec2(dot(ray,east),dot(ray,cross(east,to_moon)))/0.139;
			// Crop just inside the painted rim. Texture V points down.
			vec2 uv = (vec2(624.0,623.0) + local * vec2(574.0,-577.0) * 0.986) / 1254.0;
			float mask = 1.0 - smoothstep(0.985,1.005,length(local));
			sky_color = mix(sky_color,texture(moon_face,uv).rgb,mask*night);
		}
	}
	if (ray.y>0.005) {
		// Project into the same periodic map for the dome and the river.
		// Slight shear only affects local rays, even far from the world origin.
		vec2 p = ray.xz/(y+0.13);
		p += 0.023*sin(cloud_time*0.022)*p.yx;
		p += (origin.xz-drift)*0.01172;
		vec2 uv = mat2(vec2(0.137,0.049),vec2(-0.038,0.106))*p+vec2(0.372,0.574);
		vec4 layer = texture(cloud_map,uv);
		float density = dot(layer.rg,vec2(0.87,0.13))-0.622+0.334*cloud_cover+0.074*shower;
		vec2 grad = layer.ba-0.5;
		if (fine_clouds && y>0.14) {
			vec4 billow = texture(cloud_map,uv*3.13-drift*0.00055);
			float detail = smoothstep(0.14,0.26,y);
			density += (billow.r-0.5)*0.24*detail;
			grad += (billow.ba-0.5)*0.42*detail;
		}
		float opacity = mix(smoothstep(-0.07,0.108,density),smoothstep(-0.014,0.055,density),0.72);
		opacity = mix(opacity,1.0,0.87*smoothstep(0.82,1.0,cloud_cover));
		float light = dot(grad,normalize(mix(to_sun.xz,to_moon.xz,night)+vec2(0.001)));
		float edge = clamp(0.91-2.85*density+0.72*light+0.14*y,0.0,1.0);
		vec3 shade = mix(vec3(0.65,0.735,0.875),vec3(1.0,0.992,0.955),edge);
		shade = mix(shade,mix(vec3(0.47,0.34,0.58),vec3(1.0,0.78,0.59),edge),dusk);
		shade = mix(shade,mix(vec3(0.088,0.10,0.209),vec3(0.31,0.38,0.61),edge),night);
		shade += edge*mix(vec3(0.26,0.18,0.11)*pow(sunlight,7.0),vec3(0.22,0.24,0.38)*pow(disc,9.0),night);
		shade *= 1.0-0.18*smoothstep(0.65,1.0,cloud_cover)-0.25*shower;
		sky_color = mix(sky_color,shade,opacity*smoothstep(0.005,0.21,y)*smoothstep(0.0,0.11,cloud_cover));
	}
	// The eight server probes start in the east and turn toward +Z.
	if (y<0.58 && ray.y>-0.095) {
		float sector = mod(atan(ray.z,ray.x)*1.27323954,8.0);
		int i = int(sector);
		int j = (i+1)%8;
		float h1 = i<4 ? horizon_a[i] : horizon_b[i-4];
		float h2 = j<4 ? horizon_a[j] : horizon_b[j-4];
		float rain = mix(h1,h2,smoothstep(0.0,1.0,fract(sector)));
		if (rain>0.005) {
			vec2 bearing = normalize(ray.xz);
			vec2 sheet = (bearing+y*0.11)*58.0-drift*0.026;
			float bands = puff(sheet)+0.25*puff(sheet*3.1);
			float base = 0.21+0.12*puff(bearing*14.0-drift*0.008);
			float veil = (1.0-smoothstep(0.0,base,y))*clamp(0.44+0.56*bands,0.0,1.0);
			float bank = smoothstep(0.04,base,y)*(1.0-smoothstep(base,0.58,y));
			float amount = clamp((veil+bank*0.89)*rain,0.0,1.0);
			vec3 wall = mix(vec3(0.40,0.50,0.63),vec3(0.092,0.12,0.24),night);
			wall *= 1.0-0.31*bank-0.16*smoothstep(0.9,1.75,rain);
			sky_color = mix(sky_color,wall,amount*0.89*smoothstep(-0.095,0.0,ray.y));
		}
	}
	if (after_rain>0.01 && y>0.0) {
		float band = dot(ray,to_sun)+0.74;
		float fade = (1.0-smoothstep(0.01,0.042,abs(band)))*smoothstep(0.0,0.16,y);
		vec3 spectrum = 0.5+0.5*cos(vec3(0.0,2.0,4.0)+110.0*band);
		sky_color += spectrum*after_rain*fade*0.255;
	}
	if (lightning>0.0001) { sky_color += discharge(ray); }
	return sky_color*gain;
}
