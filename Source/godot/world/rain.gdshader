shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform vec3 light_tint : source_color = vec3(1.0);
varying float flake;
varying float intensity;

void vertex() {
	flake = INSTANCE_CUSTOM.x;
	intensity = INSTANCE_CUSTOM.y;
}

void fragment() {
	vec2 p = UV*2.0-1.0;
	float soft = 1.0-smoothstep(0.12,1.0,dot(p,p));
	float drop = (1.0-smoothstep(0.03,1.0,abs(p.x)))*(1.0-smoothstep(0.35,1.0,abs(p.y)));
	ALBEDO = light_tint*mix(vec3(0.76,0.87,1.0),vec3(0.97,0.99,1.0),flake);
	ALPHA = mix(drop*(0.39+0.16*p.y),soft*0.93,flake)*intensity;
}
