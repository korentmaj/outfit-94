shader_type canvas_item;
render_mode unshaded;

// OUTFIT '94 post stack, one full-screen pass. Order: tracking wobble -> VHS chroma (YIQ, low chroma bandwidth)
// -> 3D LUT grade -> damage / low-health -> scanlines + head-switch noise -> film grain -> vignette.
// quality: 0 = low (LUT, grain, vignette, damage: 2 taps), 1 = medium (+ YIQ chroma bleed, scanlines: 5 taps),
// 2 = high (+ tracking wobble, head-switch noise, edge aberration: 7 taps).

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D lut_tex : filter_linear, repeat_disable;  // 32^3 strip, 1024x32 (x = b*32 + r, y = g)
uniform int quality : hint_range(0, 2) = 2;

uniform float lut_amount : hint_range(0.0, 1.0) = 1.0;
uniform float exposure : hint_range(0.5, 2.0) = 1.0;

uniform float grain_amount : hint_range(0.0, 0.3) = 0.05;
uniform float grain_size : hint_range(1.0, 3.0) = 1.4;
uniform float grain_color : hint_range(0.0, 1.0) = 0.25;

uniform float vhs_amount : hint_range(0.0, 1.0) = 1.0;
uniform float scanline_amount : hint_range(0.0, 0.5) = 0.06;
uniform float chroma_bleed : hint_range(0.0, 8.0) = 3.0;     // chroma blur width in 480-line pixels
uniform float chroma_shift : hint_range(0.0, 4.0) = 1.2;     // chroma delay to the right
uniform float tracking : hint_range(0.0, 1.0) = 0.0;         // wobble amount, driven by damage
uniform float head_switch : hint_range(0.0, 1.0) = 0.6;      // noisy band at the bottom edge
uniform float aberration : hint_range(0.0, 0.01) = 0.0012;

uniform float vignette_amount : hint_range(0.0, 1.5) = 0.55;
uniform float vignette_softness : hint_range(0.05, 1.0) = 0.55;

uniform float damage : hint_range(0.0, 1.0) = 0.0;           // spikes to 1 on hit, decays in FxPost
uniform float low_health : hint_range(0.0, 1.0) = 0.0;       // 0 healthy .. 1 near death
uniform vec3 damage_color : source_color = vec3(0.55, 0.03, 0.02);
uniform float fade : hint_range(0.0, 1.0) = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 rgb2yiq(vec3 c) {
	return vec3(dot(c, vec3(0.299, 0.587, 0.114)), dot(c, vec3(0.596, -0.274, -0.322)), dot(c, vec3(0.211, -0.523, 0.312)));
}

vec3 yiq2rgb(vec3 y) {
	return vec3(y.x + 0.956 * y.y + 0.621 * y.z, y.x - 0.272 * y.y - 0.647 * y.z, y.x - 1.106 * y.y + 1.703 * y.z);
}

vec3 lut(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	float b = c.b * 31.0;
	float b0 = floor(b);
	float b1 = min(b0 + 1.0, 31.0);
	vec2 uv = vec2((c.r * 31.0 + 0.5) / 1024.0, (c.g * 31.0 + 0.5) / 32.0);
	vec3 a = texture(lut_tex, uv + vec2(b0 / 32.0, 0.0)).rgb;
	vec3 d = texture(lut_tex, uv + vec2(b1 / 32.0, 0.0)).rgb;
	return mix(a, d, b - b0);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float t = TIME;
	float px = 1.0 / 640.0;  // VHS horizontal resolution ~ 640 effective luma columns
	float frame = floor(t * 30.0);

	// tracking wobble: slow sine shear + a band of torn lines that rolls up the screen; only on high
	if (quality >= 2) {
		float trk = tracking * vhs_amount;
		if (trk > 0.001) {
			float wob = sin(uv.y * 9.0 + t * 7.0) * sin(uv.y * 23.0 - t * 3.1);
			float band_y = fract(-t * 0.6);
			float band = smoothstep(0.06, 0.0, abs(uv.y - band_y));
			float tear = (hash12(vec2(floor(uv.y * 240.0), frame)) - 0.5);
			uv.x += (wob * 0.004 + band * tear * 0.03) * trk;
		}
		// head-switching noise: bottom ~2.5 % of the frame shifts and smears, like real tape
		float hs = smoothstep(0.975, 1.0, uv.y) * head_switch * vhs_amount;
		uv.x += hs * (0.02 + 0.02 * hash12(vec2(floor(uv.y * 300.0), frame)));
	}

	vec3 col;
	if (quality >= 1) {
		// luma sharp, chroma low-pass + delayed: the signature VHS colour smear
		vec3 c0 = textureLod(screen_tex, uv, 0.0).rgb;
		float w = chroma_bleed * px * vhs_amount;
		float sh = chroma_shift * px * vhs_amount;
		vec3 ca = textureLod(screen_tex, uv + vec2(-sh - w, 0.0), 0.0).rgb;
		vec3 cb = textureLod(screen_tex, uv + vec2(-sh, 0.0), 0.0).rgb;
		vec3 cc = textureLod(screen_tex, uv + vec2(-sh + w, 0.0), 0.0).rgb;
		vec3 y0 = rgb2yiq(c0);
		vec3 yb = rgb2yiq((ca + cb * 2.0 + cc) * 0.25);
		vec3 yiq = vec3(y0.x, mix(y0.yz, yb.yz, vhs_amount));
		// edge aberration on high, red/blue pulled apart toward the corners (+ hit spike)
		if (quality >= 2) {
			vec2 d = uv - 0.5;
			vec2 off = d * dot(d, d) * (aberration * 8.0 + damage * 0.02);
			float r = textureLod(screen_tex, uv + off, 0.0).r;
			vec3 rgb = yiq2rgb(yiq);
			rgb.r = mix(rgb.r, r, 0.6);
			col = rgb;
		} else {
			col = yiq2rgb(yiq);
		}
	} else {
		col = textureLod(screen_tex, uv, 0.0).rgb;
	}

	col *= exposure;
	col = mix(col, lut(col), lut_amount);

	// damage + low health: desaturate, red edge pulse, heartbeat (double beat ~70 bpm)
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	vec2 cc2 = uv - 0.5;
	float edge = smoothstep(0.25, 0.85, length(cc2 * vec2(1.25, 1.0)));
	float beat_t = fract(t * 1.15);
	float beat = exp(-pow((beat_t - 0.05) * 18.0, 2.0)) + 0.6 * exp(-pow((beat_t - 0.22) * 18.0, 2.0));
	col = mix(col, vec3(luma), clamp(low_health * 0.7 + damage * 0.3, 0.0, 0.85));
	float red = damage * (0.35 + 0.65 * edge) + low_health * edge * (0.35 + 0.45 * beat);
	col = mix(col, damage_color * (0.4 + luma), clamp(red, 0.0, 0.85));
	col *= 1.0 - low_health * 0.15 * beat * edge;

	if (quality >= 1) {
		// scanlines on the 480-line grid, brighter pixels bloom over them a little
		float sl = 0.5 + 0.5 * sin(SCREEN_UV.y * 480.0 * 3.14159265);
		col *= 1.0 - scanline_amount * vhs_amount * sl * (1.0 - 0.5 * luma);
	}
	if (quality >= 2) {
		float hsn = smoothstep(0.975, 1.0, SCREEN_UV.y) * head_switch * vhs_amount;
		col = mix(col, vec3(hash12(SCREEN_UV * vec2(500.0, 200.0) + frame)), hsn * 0.35);
	}

	// film grain: per-frame, luma-weighted (strongest in the mids), slightly coloured
	vec2 gp = floor(FRAGCOORD.xy / grain_size);
	float gn = hash12(gp + fract(t * 13.37) * 311.0) - 0.5;
	vec3 gc = vec3(hash12(gp + 17.0 + frame), hash12(gp + 43.0 + frame), hash12(gp + 71.0 + frame)) - 0.5;
	vec3 grain = mix(vec3(gn), gc, grain_color);
	float gmask = 4.0 * luma * (1.0 - luma) * 0.75 + 0.25;
	col += grain * grain_amount * gmask;

	// vignette
	float v = smoothstep(0.85, 0.85 - vignette_softness, length(cc2 * vec2(1.15, 1.0)) * 1.25);
	col *= mix(1.0 - vignette_amount, 1.0, v);

	col = mix(col, vec3(0.0), fade);
	COLOR = vec4(max(col, vec3(0.0)), 1.0);
}
