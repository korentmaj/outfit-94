shader_type canvas_item;
// OUTFIT '94 title backdrop: snowy Chicago night, fully procedural (no textures).
// Layers: sodium-lit cloud sky, two skyline layers with lit windows + red aircraft lights,
// an elevated-train trestle with a train crossing, a street lamp, snow bank, three snow layers.
// Put on a full-rect ColorRect. Set `aspect` = width / height of the rect.

uniform float aspect = 1.7777;
uniform float time_scale = 1.0;
uniform float snow_amount : hint_range(0.0, 2.0) = 1.0;
uniform float train_speed = 0.035;
uniform vec3 haze_color : source_color = vec3(0.30, 0.15, 0.10);
uniform vec3 sky_color : source_color = vec3(0.012, 0.016, 0.035);
uniform vec3 window_color : source_color = vec3(1.0, 0.72, 0.38);

float h11(float p) { p = fract(p * 0.1031); p *= p + 33.33; p *= p + p; return fract(p); }
float h21(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { float a = 0.5; float s = 0.0; for (int i = 0; i < 4; i++) { s += a * vnoise(p); p *= 2.03; a *= 0.5; } return s; }

// one skyline layer. returns (mask, window light, red light, 0)
vec4 skyline(vec2 p, float scale, float base, float hmax, float seed, float t) {
	float x = p.x * scale + seed * 13.0;
	float col = floor(x);
	float fx = fract(x);
	float r = h11(col + seed * 7.1);
	float h = base + r * hmax;
	float tall = step(0.86, h11(col * 3.7 + seed));
	h += tall * hmax * 0.85;
	float y = p.y;
	float inset = 0.03 + 0.05 * h11(col + 2.0);
	float body = step(inset, fx) * step(fx, 1.0 - inset * 0.4) * step(y, h);
	// setback crown on tall towers
	float crown = tall * step(h, y) * step(y, h + 0.05) * step(0.28, fx) * step(fx, 0.72);
	float spire = tall * step(abs(fx - 0.5), 0.012) * step(y, h + 0.13);
	float m = max(max(body, crown), spire);
	// windows: grid in building space
	vec2 wp = vec2(fx * (9.0 + floor(r * 5.0)), y * scale * 15.0);
	vec2 wc = floor(wp);
	vec2 wf = fract(wp);
	float lit = step(0.7 - 0.12 * tall, h21(wc + col * 17.0 + seed));
	float flick = 0.75 + 0.25 * step(0.03, h21(wc + floor(t * 2.0) + col));
	float win = body * lit * step(0.25, wf.x) * step(wf.x, 0.72) * step(0.3, wf.y) * step(wf.y, 0.75) * step(y, h - 0.01) * flick;
	win *= 0.55 + 0.45 * h21(wc * 1.3 + col);
	// blinking red aircraft light on spires
	float blink = step(0.5, fract(t * 0.6 + r));
	float red = tall * blink * smoothstep(0.012, 0.0, length(vec2((fx - 0.5) / scale, y - h - 0.13)));
	return vec4(m, win, red, 0.0);
}

float snow_layer(vec2 p, float scale, float spd, float t, float seed, float size) {
	vec2 q = p * scale;
	q.y += t * spd;
	q.x += sin(q.y * 0.35 + seed) * 0.6 + t * 0.15 * spd;
	vec2 c = floor(q);
	vec2 f = fract(q) - 0.5;
	float rnd = h21(c + seed);
	vec2 off = vec2(h21(c + seed + 1.3), h21(c + seed + 7.7)) - 0.5;
	float d = length(f - off * 0.7);
	return smoothstep(size, size * 0.2, d) * step(0.55, rnd);
}

void fragment() {
	float t = TIME * time_scale;
	vec2 p = vec2(UV.x * aspect, 1.0 - UV.y);    // y up, x in [0, aspect]

	// sky: dark top, sodium haze at the horizon, slow clouds
	float hz = exp(-max(p.y - 0.18, 0.0) * 5.5);
	vec3 col = mix(sky_color, haze_color, hz);
	float cl = fbm(vec2(p.x * 1.4 + t * 0.01, p.y * 3.0));
	col += haze_color * 0.35 * cl * smoothstep(0.2, 0.9, p.y);

	// far skyline
	vec4 far = skyline(p, 7.0, 0.24, 0.16, 1.0, t);
	vec3 far_col = mix(sky_color, haze_color, 0.55) * 0.55;
	col = mix(col, far_col, far.x * 0.9);
	col += window_color * far.y * 0.22 * (1.0 - hz * 0.3);
	col += vec3(1.0, 0.1, 0.08) * far.z * 0.9;

	// near skyline
	vec4 near = skyline(p + vec2(0.37, 0.0), 3.6, 0.15, 0.2, 5.0, t);
	vec3 near_col = sky_color * 0.7 + haze_color * 0.08;
	col = mix(col, near_col, near.x);
	col += window_color * near.y * 0.55;
	col += vec3(1.0, 0.1, 0.08) * near.z;

	// atmospheric haze over the city
	col = mix(col, haze_color * 0.6, 0.18 * hz);

	// elevated train trestle ("the L")
	float deck_lo = 0.215; float deck_hi = 0.245;
	float deck = step(deck_lo, p.y) * step(p.y, deck_hi);
	float px = fract(p.x * 2.2);
	float pillar = step(abs(px - 0.5), 0.012) * step(p.y, deck_lo);
	// X bracing between pillars just under the deck
	float bx = fract(p.x * 4.4);
	float by = (deck_lo - p.y) / 0.06;
	float brace = step(0.0, by) * step(by, 1.0) * (step(abs(bx - by), 0.04) + step(abs(1.0 - bx - by), 0.04));
	float rail = step(deck_hi, p.y) * step(p.y, deck_hi + 0.006) * step(0.5, fract(p.x * 60.0));
	// train: 4 cars moving left to right with lit windows
	float tx = p.x - fract(t * train_speed) * (aspect + 1.6) + 0.8;
	float car_i = floor(tx / 0.2);
	float cx = fract(tx / 0.2);
	float on_train = step(0.0, tx) * step(tx, 0.8);
	float car = on_train * step(deck_hi + 0.006, p.y) * step(p.y, deck_hi + 0.055) * step(0.02, cx) * step(cx, 0.98);
	float cwin = car * step(deck_hi + 0.022, p.y) * step(p.y, deck_hi + 0.04) * step(0.35, fract(cx * 7.0)) * step(0.1, cx) * step(cx, 0.9);
	float steel = max(max(deck, pillar), max(min(brace, 1.0), rail));
	col = mix(col, vec3(0.008, 0.009, 0.012), max(steel, car));
	col += window_color * cwin * 0.8;
	// sparks under the train every now and then
	float spark = on_train * step(0.97, h21(vec2(floor(t * 20.0), car_i))) * smoothstep(0.01, 0.0, abs(p.y - deck_hi)) ;
	col += vec3(0.6, 0.75, 1.0) * spark;

	// street lamp (left third) with light cone
	float lx = aspect * 0.18;
	float pole = step(abs(p.x - lx), 0.004) * step(p.y, 0.36);
	float arm = step(lx, p.x) * step(p.x, lx + 0.06) * step(abs(p.y - 0.36), 0.003);
	float head = step(abs(p.x - lx - 0.06), 0.014) * step(abs(p.y - 0.352), 0.007);
	col = mix(col, vec3(0.006), max(max(pole, arm), head));
	vec2 lp = vec2(lx + 0.06, 0.345);
	float cone_w = (lp.y - p.y) * 0.55 + 0.01;
	float cone = step(p.y, lp.y) * smoothstep(cone_w, cone_w * 0.3, abs(p.x - lp.x)) * smoothstep(0.0, 0.25, lp.y - p.y + 0.02);
	float glow = exp(-length((p - lp) * vec2(1.0, 1.3)) * 22.0);
	vec3 lamp = vec3(1.0, 0.62, 0.3);
	col += lamp * glow * 0.9;
	col += lamp * cone * 0.08;

	// snow bank / street
	float ground = 0.085 + 0.012 * sin(p.x * 3.1) + 0.008 * fbm(vec2(p.x * 8.0, 1.0));
	float gmask = smoothstep(ground + 0.002, ground - 0.002, p.y);
	vec3 snow_col = vec3(0.13, 0.14, 0.18) + lamp * 0.25 * exp(-abs(p.x - lp.x) * 4.0);
	snow_col *= 0.8 + 0.2 * fbm(p * vec2(30.0, 60.0));
	col = mix(col, snow_col, gmask);

	// falling snow: far, mid, near (near flakes lit by the lamp cone)
	float s1 = snow_layer(p, 140.0, 4.0, t, 1.0, 0.09);
	float s2 = snow_layer(p, 70.0, 2.6, t, 4.0, 0.1);
	float s3 = snow_layer(p, 22.0, 1.4, t, 9.0, 0.13);
	float sn = (s1 * 0.35 + s2 * 0.6 + s3 * 0.85) * snow_amount;
	col += vec3(0.75, 0.78, 0.85) * sn * (0.45 + 1.2 * cone + 0.4 * hz);

	// gentle vertical vignette so the title reads
	col *= 0.75 + 0.25 * smoothstep(0.0, 0.5, p.y);
	col *= mix(0.5, 1.0, smoothstep(0.05, 0.75, UV.x));   // darker left column behind title + menu
	COLOR = vec4(col, 1.0);
}
