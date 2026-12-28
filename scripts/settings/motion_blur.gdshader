shader_type canvas_item;
// Camera motion blur (settings: FILTERS > MOTION BLUR). velocity = screen-space camera motion per frame (UV units),
// set every frame by settings_store.gd. 9 taps centred on the pixel, so the blur is symmetric.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec2 velocity = vec2(0.0);

void fragment() {
	vec2 v = velocity;
	if (length(v) < 0.0008) {
		COLOR = textureLod(screen_tex, SCREEN_UV, 0.0);
	} else {
		vec3 acc = vec3(0.0);
		for (int i = 0; i < 9; i++) {
			float t = float(i) / 8.0 - 0.5;
			acc += textureLod(screen_tex, SCREEN_UV + v * t, 0.0).rgb;
		}
		COLOR = vec4(acc / 9.0, 1.0);
	}
}
