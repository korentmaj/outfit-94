shader_type canvas_item;
// Newsprint sheet: off-white paper, fibres, uneven ink-darkening, yellowed edges, one horizontal fold.
uniform vec3 paper : source_color = vec3(0.86, 0.83, 0.74);
uniform float fold_y = 0.5;
uniform float aspect = 0.75;

float h21(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
float vn(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y); }

void fragment() {
	vec2 p = UV * vec2(aspect, 1.0);
	vec3 c = paper;
	c *= 0.95 + 0.05 * vn(p * 6.0);
	c *= 0.97 + 0.03 * vn(p * vec2(400.0, 40.0));        // fibres
	c -= 0.035 * h21(floor(UV / TEXTURE_PIXEL_SIZE * 0.5));  // tooth
	vec2 e = min(UV, 1.0 - UV);
	float edge = 1.0 - smoothstep(0.0, 0.06, min(e.x, e.y));
	c = mix(c, c * vec3(0.9, 0.82, 0.62), edge * 0.6);
	float fd = UV.y - fold_y;
	c *= 1.0 - 0.10 * exp(-abs(fd) * 220.0);
	c *= 1.0 + 0.04 * smoothstep(0.0, 0.01, fd) * exp(-fd * 30.0);
	COLOR = vec4(c, 1.0);
}
