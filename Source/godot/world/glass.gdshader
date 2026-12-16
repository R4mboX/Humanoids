shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_disabled;
uniform sampler2D faces : source_color, filter_nearest, repeat_disable;
varying vec3 surface;
varying vec3 side;

void vertex() {
	// Keep the pattern anchored when a drop is scaled or rotated.
	surface = UV.y > 1.5 ? VERTEX + vec3(0.5) : (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	side = NORMAL;
}

void fragment() {
	vec2 plane = abs(side.y) > 0.5 ? surface.xz : (abs(side.x) > 0.5 ? surface.zy : surface.xy);
	float face = side.y>0.5 ? 0.0 : side.y< -0.5 ? 1.0 : side.z>0.5 ? 2.0 : side.z< -0.5 ? 3.0 : side.x>0.5 ? 4.0 : 5.0;
	vec2 local = fract(plane*vec2(side.x>0.5 || side.z< -0.5 ? -1.0 : 1.0,side.y>0.5 ? 1.0 : -1.0));
	vec4 pane = texture(faces, vec2((face+local.x)/6.0,local.y));
	ALBEDO = pane.rgb;
	ALPHA = pane.a;
}
