shader_type canvas_item;

// 单位层材质：默认绘制不变。调制色 r >= 8 视为"实色剪影"标记：只取贴图 alpha，
// 颜色取调制色夹到 0..1（Color(12,12,12) = 纯白剪影，Color(12,0.8,0.3) = 金色剪影）。
// 乘法调制无法把纯黄 / 纯红像素提成白色（缺失的通道乘多少都是 0），所以进化剪影走这里。
varying flat float silhouette;
varying flat vec3 tint;

void vertex() {
	silhouette = COLOR.r >= 8.0 ? 1.0 : 0.0;
	tint = clamp(COLOR.rgb, vec3(0.0), vec3(1.0));
}

void fragment() {
	if (silhouette > 0.5) {
		COLOR.rgb = tint;
	}
}
