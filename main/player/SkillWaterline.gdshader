shader_type canvas_item;

// 以特效对象本地坐标裁切，镜头滚动和左右镜像均不改变水面。
uniform vec3 local_y;
varying float depth;

void vertex() {
	depth = dot(vec3(VERTEX, 1.0), local_y);
}

void fragment() {
	COLOR.a *= 1.0 - smoothstep(-5.0, 0.0, depth);
}
