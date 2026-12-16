shader_type canvas_item;
render_mode unshaded, blend_add;

void fragment() {
	// 公共 ACT 72 的调色板把黑场解码为不透明的 RGB(4,4,4)。
	// 工程适配：扣除黑场并归一化亮度，让熄灭的光圈完全不改变背景。
	COLOR.rgb = max(COLOR.rgb * 255.0 - 4.0, vec3(0.0)) / 251.0;
}
