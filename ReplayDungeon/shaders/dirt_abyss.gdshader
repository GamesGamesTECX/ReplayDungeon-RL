shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap;
uniform vec3 abyss_color : source_color = vec3(0.04, 0.035, 0.09);
uniform float top_y = 0.0;
uniform float bottom_y = -1.0;

varying float world_y;

void vertex() {
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	float lit = smoothstep(bottom_y, top_y, world_y);
	ALBEDO = texture(albedo_tex, UV).rgb * lit;
	EMISSION = abyss_color * (1.0 - lit);
}
