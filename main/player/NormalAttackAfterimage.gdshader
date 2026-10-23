shader_type canvas_item;
render_mode unshaded;

uniform float tone = 1.0;
uniform float opacity = 1.0;

void fragment() {
	vec4 pose = texture(TEXTURE, UV);
	// 已知原生双颜色参数的白色轮廓映射；不宣称原D3D混合公式已复现。
	COLOR = vec4(vec3(tone), pose.a * opacity);
}
