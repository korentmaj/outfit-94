shader_type canvas_item;
render_mode unshaded;

// OUTFIT '94 film pass, one full-screen pass over the graded frame (tonemap + LUT + bloom + lens dirt are in the
// Environment, see scripts/fx/look.gd). Order: optional VHS (off by default) -> edge chromatic aberration ->
// 35 mm grain (24 fps, mid-tone weighted, a little chroma) -> soft optical vignette -> fade.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float grain_amount : hint_range(0.0, 0.3) = 0.05;
uniform float grain_size : hint_range(1.0, 3.0) = 1.35;
uniform float grain_chroma : hint_range(0.0, 1.0) = 0.3;
uniform float vignette_amount : hint_range(0.0, 1.5) = 0.42;
uniform float vignette_softness : hint_range(0.05, 1.0) = 0.7;
uniform float aberration : hint_range(0.0, 0.01) = 0.0014;
// VHS extras: all 0 unless the player turns "VHS effect" on in FILTERS
uniform float scanline_amount : hint_range(0.0, 0.5) = 0.0;
uniform float scanline_count = 540.0;
uniform float jitter_amount : hint_range(0.0, 0.02) = 0.0;
uniform float jitter_chance : hint_range(0.0, 1.0) = 0.0;
uniform float band_amount : hint_range(0.0, 0.5) = 0.0;
uniform float band_speed = 0.03;
uniform float bleed_amount : hint_range(0.0, 0.01) = 0.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform float fade : hint_range(0.0, 1.0) = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float t = TIME;
	float tick = floor(t * 12.0);
	float band = 0.0;
	if (jitter_chance > 0.0 || band_amount > 0.0) {
		float line = floor(uv.y * 180.0);
		if (hash12(vec2(line, tick)) < jitter_chance * 0.1) {
			uv.x += (hash12(vec2(tick, line + 7.0)) - 0.5) * jitter_amount * 2.0;
		}
		band = smoothstep(0.035, 0.0, abs(uv.y - fract(t * band_speed)));
		uv.x += band * (hash12(vec2(floor(uv.y * 400.0), tick)) - 0.5) * 0.004;
	}

	// lens chromatic aberration: zero in the middle, grows with radius^2 toward the corners
	vec2 cc = uv - 0.5;
	vec3 col;
	if (aberration > 0.0 || bleed_amount > 0.0) {
		vec2 off = cc * aberration * dot(cc, cc) * 8.0;
		col.r = textureLod(screen_tex, uv + off + vec2(bleed_amount, 0.0), 0.0).r;
		col.g = textureLod(screen_tex, uv, 0.0).g;
		col.b = textureLod(screen_tex, uv - off - vec2(bleed_amount * 0.5, 0.0), 0.0).b;
	} else {
		col = textureLod(screen_tex, uv, 0.0).rgb;
	}
	if (bleed_amount > 0.0) {
		vec3 smear = textureLod(screen_tex, uv - vec2(bleed_amount * 2.0, 0.0), 0.0).rgb;
		float l0 = dot(col, vec3(0.299, 0.587, 0.114));
		float ls = dot(smear, vec3(0.299, 0.587, 0.114));
		col = l0 + mix(col - l0, smear - ls, 0.35);
	}
	if (scanline_amount > 0.0) {
		col *= 1.0 - scanline_amount * (0.5 - 0.5 * sin(uv.y * scanline_count * 3.14159));
	}
	if (band_amount > 0.0) {
		col += band * band_amount * (hash12(uv * vec2(900.0, 300.0) + t) - 0.3);
	}

	// film grain: new pattern 24 times a second, strongest in the mid tones (like real stock), slight colour
	float l = dot(col, vec3(0.2126, 0.7152, 0.0722));
	vec2 gp = floor(FRAGCOORD.xy / grain_size);
	float frame = floor(t * 24.0);
	float g = hash12(gp + frame * 37.1) + hash12(gp * 1.7 + frame * 11.3) - 1.0;
	vec3 gc = vec3(hash12(gp + frame * 5.3), hash12(gp + frame * 7.9), hash12(gp + frame * 2.1)) - 0.5;
	float w = 4.0 * l * (1.0 - l) * 0.75 + 0.25;
	col += (vec3(g) + gc * grain_chroma) * grain_amount * w;

	// optical vignette (aspect-aware, soft)
	float r = length(cc * vec2(1.0, 0.75)) * 1.6;
	float v = smoothstep(1.0, 1.0 - vignette_softness, r);
	col *= mix(1.0 - vignette_amount, 1.0, v);

	col *= tint;
	col = mix(col, vec3(0.0), fade);
	COLOR = vec4(max(col, vec3(0.0)), 1.0);
}
