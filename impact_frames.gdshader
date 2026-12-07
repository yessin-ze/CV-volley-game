shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform int mode = 0; // 0: Off, 1: Black & White threshold, 2: Inverted B&W
uniform float threshold = 0.52;

void fragment() {
	if (mode == 0) {
		COLOR = vec4(0.0, 0.0, 0.0, 0.0);
	} else {
		vec4 tex = texture(screen_texture, SCREEN_UV);
		float lum = dot(tex.rgb, vec3(0.299, 0.587, 0.114));
		float bw = step(threshold, lum);
		if (mode == 2) {
			bw = 1.0 - bw;
		}
		COLOR = vec4(vec3(bw), 1.0);
	}
}
