shader_type canvas_item;
render_mode blend_mix;

uniform vec4 aura_color : hint_color = vec4(1.0, 0.8, 0.2, 0.6);

void fragment() {
	COLOR = vec4(aura_color.rgb, texture(TEXTURE, UV).a * aura_color.a);
}
