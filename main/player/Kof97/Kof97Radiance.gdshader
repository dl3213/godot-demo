shader_type canvas_item;
render_mode unshaded, blend_add;

// 阳光普照是原画面大小的实底图层。工程适配到横版场地时，在图集边缘淡出。
varying vec2 local_uv;

void vertex() {
	local_uv = (VERTEX + vec2(162.0, 226.0)) / vec2(324.0, 260.0);
}

void fragment() {
	vec2 edge = min(local_uv, vec2(1.0) - local_uv);
	float fade = smoothstep(0.0, 0.23, min(edge.x, edge.y));
	COLOR.rgb = max(COLOR.rgb - vec3(0.44, 0.61, 0.51), vec3(0.0)) * 1.65;
	COLOR.a *= fade;
}
