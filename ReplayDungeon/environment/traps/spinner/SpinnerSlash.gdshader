shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform float tail : hint_range(0.0, 1.0) = 1.0;
uniform float fade : hint_range(0.0, 1.0) = 0.0;
uniform float max_alpha : hint_range(0.0, 1.0) = 0.55;
uniform vec4 color : source_color = vec4(1.0);

void fragment() {
	if (UV.x < tail) {
		discard;
	}
	ALBEDO = color.rgb;
	ALPHA = color.a * max_alpha * (UV.x - tail) / max(1.0 - tail, 0.0001) * (1.0 - fade);
}
