shader_type spatial;

global uniform sampler2D fog_tex : filter_linear, repeat_disable;
uniform vec4 base_color : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform sampler2D albedo_tex : source_color, hint_default_white;
uniform vec2 map_size = vec2(192.0, 192.0);
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = clamp(world_pos.xz / map_size, vec2(0.0), vec2(1.0));
	vec2 fg = texture(fog_tex, uv).rg;
	float active_vis = fg.r;
	float explored = fg.g;
	// Unexplored: 0.12 brightness; Explored shroud: 0.45 brightness; Active vision: 1.0 full
	float shroud_mult = mix(0.12, 0.45, explored);
	float vis_mult = mix(shroud_mult, 1.0, active_vis);
	vec3 tex_col = texture(albedo_tex, UV).rgb * base_color.rgb;
	ALBEDO = tex_col * vis_mult;
}
