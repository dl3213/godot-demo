shader_type canvas_item;
render_mode unshaded;
// 仅供原alpha恒满的整片地板，保持源RGB；不用于黑底特效或NPC透明精灵。
void fragment() {
	// Fragment COLOR already includes sampled texture; multiplying again squares RGB.
	COLOR = vec4(texture(TEXTURE, UV).rgb, 1.0);
}
