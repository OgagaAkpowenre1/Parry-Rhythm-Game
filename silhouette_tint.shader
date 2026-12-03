shader_type canvas_item;

// Paints the whole sprite one flat colour, keeping its shape (alpha).
// "tint" alpha controls how visible the ghost is.
uniform vec4 tint : hint_color = vec4(1.0, 1.0, 1.0, 1.0);

void fragment() {
	float a = texture(TEXTURE, UV).a;
	COLOR = vec4(tint.rgb, a * tint.a);
}