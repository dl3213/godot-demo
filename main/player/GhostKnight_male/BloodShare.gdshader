shader_type canvas_item;

// ap_sacrifice 的红色线性减淡。工程映射到当前装备层，保留透明度和受击调色。
uniform float strength = 0.0;

void fragment() {
	COLOR.r = min(1.0, COLOR.r * (1.0 + strength * 155.0 / 255.0));
}
