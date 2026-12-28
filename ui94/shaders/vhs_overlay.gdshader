shader_type canvas_item;
// OUTFIT '94 VHS overlay: chroma bleed, scanlines, grain, a slow tracking band, vignette, optional dim/desat.
// Put on a full-rect ColorRect as the LAST child of a menu/screen. Cheap: 3 taps.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float strength : hint_range(0.0, 1.0) = 1.0;
uniform float chroma_px = 2.0;
uniform float scanline : hint_range(0.0, 1.0) = 0.22;
uniform float grain : hint_range(0.0, 0.3) = 0.07;
uniform float vignette : hint_range(0.0, 1.0) = 0.55;
uniform float tracking : hint_range(0.0, 1.0) = 1.0;
uniform float dim : hint_range(0.0, 1.0) = 0.0;
uniform float desat : hint_range(0.0, 1.0) = 0.0;
uniform vec3 tint : source_color = vec3(1.0, 0.98, 0.95);

float h21(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 px = SCREEN_PIXEL_SIZE;
	float t = TIME;
	float line = floor(uv.y / px.y);
	// tracking band rolling up the picture
	float band_y = 1.0 - fract(t * 0.045);
	float band = smoothstep(0.05, 0.0, abs(uv.y - band_y)) * tracking * strength;
	float jit = (h21(vec2(floor(line * 0.5), floor(t * 24.0))) - 0.5) * 8.0 * px.x * band;
	float wob = sin(uv.y * 180.0 + t * 2.0) * 0.35 * px.x * strength;
	uv.x += jit + wob;
	vec2 off = vec2(chroma_px * px.x * strength, 0.0);
	vec3 c;
	c.r = texture(screen_tex, uv + off).r;
	c.g = texture(screen_tex, uv).g;
	c.b = texture(screen_tex, uv - off * 1.5).b;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, vec3(l), desat);
	c *= 1.0 - dim;
	c *= tint;
	// scanlines (every other line)
	float sl = mod(line, 2.0);
	c *= 1.0 - scanline * strength * sl;
	// band noise
	c += band * 0.18 * (h21(vec2(uv.x * 400.0, line + floor(t * 30.0))) - 0.35);
	// grain
	c += (h21(vec2(floor(uv.x / px.x), line) + fract(t * 17.0) * 113.0) - 0.5) * grain * strength;
	// vignette
	vec2 q = SCREEN_UV - 0.5;
	q.x *= 0.85;
	c *= 1.0 - vignette * strength * smoothstep(0.15, 0.6, length(q));
	COLOR = vec4(max(c, vec3(0.0)), 1.0);
}
