// The sky and its reflection share one dome. Clouds sit on a horizontal
// plane in world space. A moving eye sees parallax without dragging the sky.
uniform sampler2D noise_grid : repeat_enable,filter_linear;
uniform vec3 high : source_color;
uniform vec3 rim : source_color;
uniform float gain = 1.0;
uniform float night = 0.0;
uniform float dusk = 0.0;
uniform float cloud_cover = 0.25;
uniform vec3 to_sun;
uniform vec3 to_moon;
uniform vec2 drift;
uniform vec4 horizon_a;
uniform vec4 horizon_b;
uniform float shower;
uniform float lightning;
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

float cloud_field(vec2 p) {
	return puff(p)*0.63 + puff(p*2.35+6.6)*0.26 + puff(p*5.2)*0.11;
}

vec3 dome(vec3 ray, vec3 origin) {
	float y = clamp(ray.y,0.0,1.0);
	float elevation = smoothstep(0.0,0.7,y);
	vec3 sky_color = mix(rim,high,0.56*sqrt(y)+0.44*elevation);
	float sunlight = max(0.0,dot(ray,to_sun));
	sky_color += (1.0-night)*vec3(1.0,0.73,0.44)*(0.29*pow(sunlight,12.0)+0.4*pow(sunlight,168.0));
	sky_color = mix(sky_color,vec3(1.0,0.95,0.79),(1.0-night)*smoothstep(0.9966,0.9971,sunlight));
	float disc = max(0.0,dot(ray,to_moon));
	if (night>0.001 && ray.y>0.0) {
		vec2 chart = ray.xz * (126.0/(1.0+ray.y));
		vec2 cell = floor(chart);
		float star = sky_hash(cell);
		vec2 offset = vec2(sky_hash(cell+5.0),sky_hash(cell-7.5))*0.56+0.22;
		float distance_star = length(fract(chart)-offset);
		float glint = 1.0-smoothstep(0.0,0.11+0.15*step(0.998,star),distance_star);
		sky_color += night*smoothstep(0.0,0.28,y)*step(0.973,star)*glint*vec3(0.98,0.91,0.8);
		sky_color += night*vec3(0.46,0.53,0.92)*(0.16*pow(disc,11.0)+0.4*pow(disc,92.0));
		if (disc>0.983) {
			vec3 east = normalize(cross(to_moon,vec3(0.0,1.0,0.0)));
			vec2 local = vec2(dot(ray,east),dot(ray,cross(east,to_moon)))/0.139;
			vec2 pixel = floor(local*36.0)/36.0;
			float mark = smoothstep(0.48,0.62,cloud_field(pixel*2.0+11.0));
			vec3 ice = vec3(1.0,0.974,0.873)-vec3(0.095,0.082,0.025)*(mark+length(pixel)*0.75);
			sky_color = mix(sky_color,ice,night*(1.0-smoothstep(0.975,1.01,length(local))));
		}
	}
	if (ray.y>0.025) {
		vec2 slope = ray.xz/y * vec2(0.0065,0.0084);
		vec2 p = (origin.xz-drift)*vec2(0.0065,0.0084)+slope*(133.0-origin.y)+vec2(2.4,8.35);
		float floor_layer = cloud_field(p);
		float tower = cloud_field(p+slope*22.0);
		vec2 summit = p+slope*52.0;
		float crown = puff(summit)*0.71 + puff(summit*3.35+6.6)*0.24 + 0.06;
		float field = max(floor_layer,max(tower-0.033,crown-0.135));
		float cut=mix(0.69,0.25,cloud_cover);
		float opacity=smoothstep(cut-0.021,cut+0.018,field)*smoothstep(0.025,0.19,y);
		opacity *= 1.0-night*(0.6+0.39*smoothstep(0.89,0.991,disc))*(1.0-cloud_cover);
		float edge=clamp(0.52+1.23*(tower-floor_layer)+0.92*(crown-floor_layer)+0.5*(field-cut),0.0,1.0);
		vec3 shade = mix(vec3(0.73,0.82,0.96),vec3(1.0,0.995,0.96),edge);
		shade = mix(shade,mix(vec3(0.54,0.32,0.60),vec3(1.0,0.78,0.59),edge),dusk);
		shade = mix(shade,mix(vec3(0.104,0.112,0.236),vec3(0.31,0.38,0.61),edge),night);
		shade *= 1.0-0.32*smoothstep(0.7,1.0,cloud_cover);
		sky_color = mix(sky_color,shade,opacity);
	}
	// The eight server probes start in the east and turn toward +Z.
	if (y<0.44 && ray.y>0.0) {
		float sector = mod(atan(ray.z,ray.x)*1.27323954,8.0);
		int i = int(sector);
		int j = (i+1)%8;
		float h1 = i<4 ? horizon_a[i] : horizon_b[i-4];
		float h2 = j<4 ? horizon_a[j] : horizon_b[j-4];
		float rain = mix(h1,h2,smoothstep(0.0,1.0,fract(sector)));
		float streaks = puff((ray.xz+ray.y*0.16)*58.0+drift*0.007);
		float veil = (1.0-smoothstep(0.015,0.25+streaks*0.15,y))*min(1.0,rain);
		sky_color = mix(sky_color,mix(vec3(0.35,0.46,0.58),vec3(0.09,0.12,0.24),night),veil*0.74);
	}
	if (shower>0.02 && to_sun.y>0.0 && to_sun.y<0.69) {
		float band = (dot(ray,-to_sun)-0.742)*28.0;
		vec3 spectrum = 0.56+0.44*cos(4.4*band-vec3(0.0,2.1,4.2));
		float opacity = smoothstep(-0.2,0.12,band)*(1.0-smoothstep(0.82,1.23,band));
		sky_color = mix(sky_color,spectrum,opacity*shower*(1.0-cloud_cover*0.81)*0.62);
	}
	if (lightning>0.0 && y<0.61 && dot(ray.xz,strike_dir)>0.7) {
		float zig = (puff(vec2(y*17.0,12.0))-0.5)*0.095+(puff(vec2(y*82.0,3.0))-0.5)*0.024;
		float d = abs(dot(ray.xz,vec2(-strike_dir.y,strike_dir.x))+zig);
		float fork = (1.0-smoothstep(0.001,0.006,d))+0.55*(1.0-smoothstep(0.0,0.07,d));
		sky_color += vec3(0.82,0.9,1.0)*fork*lightning*2.5*(1.0-smoothstep(0.31,0.6,y));
	}
	return sky_color*gain;
}
