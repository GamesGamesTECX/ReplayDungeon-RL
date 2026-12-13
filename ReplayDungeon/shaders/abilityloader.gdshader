shader_type canvas_item;


#define TWO_PI 6.28318530718

uniform vec3 primary_color: source_color = vec3(1.0);
uniform vec3 outline_color: source_color = vec3(0.0);
uniform vec3 unfilled_color: source_color = vec3(0.443);
uniform float value: hint_range(0.0, 1.0, 0.01) = 1.0;

uniform float smooth_ = 0.005;
uniform float width_in = 0.85;
uniform float width_out = 0.95;
uniform float border_width = 0.03;

uniform float lock: hint_range(0.0, 1.0, 0.01) = 0.0;
uniform vec4 lock_shade_color: source_color = vec4(0.05, 0.05, 0.07, 0.78);
uniform vec3 lock_bar_color: source_color = vec3(1.0, 0.682, 0.259);
uniform float lock_bar_width = 0.09;

vec4 radial_progress(vec2 UV_, float VAL, float SMOOTH, float IR, float OR)
{
	vec2 uv = (UV_ * 2.0) - 1.0;
	vec2 origin = vec2(0.0, 0.0);

	float ir = IR;
	float or = OR;
	float d = length(uv);
	float ring = smoothstep(or + SMOOTH, or - SMOOTH, d) - smoothstep(ir + SMOOTH, ir - SMOOTH, d);
	float a = atan(uv.y - origin.y, uv.x - origin.x);
	float theta = (a < 0.0) ? (a + TWO_PI) / TWO_PI : a / TWO_PI;
	float bar = step(theta, VAL);
	float ui = ring * bar;

	vec4 colour = vec4(ui);

	return colour;
}

vec4 over(vec4 top, vec4 bottom)
{
	float alpha = top.a + bottom.a * (1.0 - top.a);
	if (alpha <= 0.0)
		return vec4(0.0);
	vec3 rgb = (top.rgb * top.a + bottom.rgb * bottom.a * (1.0 - top.a)) / alpha;
	return vec4(rgb, alpha);
}

vec4 apply_lock(vec4 base, vec2 UV_)
{
	if (lock <= 0.0)
		return base;
	vec2 uv = (UV_ * 2.0) - 1.0;
	float radius = width_out + border_width;
	float inside = smoothstep(radius + smooth_, radius - smooth_, length(uv));
	float bar_y = mix(-radius, radius, 1.0 - lock);
	float below = smoothstep(bar_y - smooth_, bar_y + smooth_, uv.y);
	vec4 shade = vec4(lock_shade_color.rgb, lock_shade_color.a * inside * below);
	float half_bar = lock_bar_width * 0.5;
	float bar = inside * smoothstep(half_bar + smooth_, half_bar - smooth_, abs(uv.y - bar_y));
	return over(vec4(lock_bar_color, bar), over(shade, base));
}

void fragment()
{
	vec4 primary = vec4(primary_color, 1.0) * radial_progress(UV, value, smooth_, width_in, width_out);
	vec4 outline = vec4(outline_color, 1.0) * radial_progress(UV, 100, smooth_, width_in - border_width, width_out + border_width);

	vec4 unfilled = vec4(unfilled_color, 1.0) * radial_progress(UV, 100, smooth_, width_in, width_out);

	if (primary != vec4(0.0, 0.0, 0.0, 0.0))
		unfilled = vec4(0.0, 0.0, 0.0, 0.0);

	COLOR = apply_lock(primary + (unfilled + outline), UV);
}
