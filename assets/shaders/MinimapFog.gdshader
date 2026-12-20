shader_type canvas_item;

uniform sampler2D fog_tex : filter_linear, repeat_disable;

void fragment() {
	vec2 fg = texture(fog_tex, UV).rg;
	float active_vis = fg.r;
	float explored = fg.g;
	float shroud_mult = mix(0.12, 0.45, explored);
	float vis_mult = mix(shroud_mult, 1.0, active_vis);
	float darkness = 1.0 - vis_mult;
	COLOR = vec4(0.02, 0.02, 0.03, darkness);
}
