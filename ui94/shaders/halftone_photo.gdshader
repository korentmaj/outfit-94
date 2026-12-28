shader_type canvas_item;
// Fake newspaper photo: a procedural night street scene (restaurant front with awning, a big sedan, snow,
// a street lamp) printed as a 45-degree halftone. No real place or brand.
uniform vec3 ink : source_color = vec3(0.1, 0.09, 0.085);
uniform vec3 paper : source_color = vec3(0.86, 0.83, 0.74);
uniform float dots = 90.0;
uniform float aspect = 1.5;

float box(vec2 p, vec2 a, vec2 b) { return step(a.x, p.x) * step(p.x, b.x) * step(a.y, p.y) * step(p.y, b.y); }
float rbox(vec2 p, vec2 c, vec2 h, float r) { vec2 q = abs(p - c) - h + r; return 1.0 - smoothstep(-0.004, 0.004, length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r); }

float scene(vec2 p) {          // returns brightness 0..1, p: x 0..aspect, y 0..1 (up)
	float b = 0.18 + 0.1 * p.y;                                      // night sky / wall
	b = mix(b, 0.08, box(p, vec2(0.0, 0.2), vec2(aspect, 0.95)));   // building facade
	b = mix(b, 0.85, box(p, vec2(0.12, 0.34), vec2(0.42, 0.62)));   // lit window 1
	b = mix(b, 0.8, box(p, vec2(1.02, 0.34), vec2(1.34, 0.62)));    // lit window 2
	b = mix(b, 0.55, box(p, vec2(0.56, 0.24), vec2(0.86, 0.66)));   // door glass
	float aw = box(p, vec2(0.05, 0.66), vec2(1.42, 0.76));           // awning with stripes
	b = mix(b, mix(0.15, 0.45, step(0.5, fract(p.x * 12.0))), aw);
	b = mix(b, 0.92, box(p, vec2(0.0, 0.0), vec2(aspect, 0.2)) * (0.7 + 0.3 * p.y * 5.0)); // snowy street
	// sedan
	float body = rbox(p, vec2(0.78, 0.2), vec2(0.6, 0.075), 0.03);
	float cabin = rbox(p, vec2(0.74, 0.31), vec2(0.32, 0.06), 0.03);
	b = mix(b, 0.05, max(body, cabin));
	b = mix(b, 0.35, rbox(p, vec2(0.74, 0.31), vec2(0.28, 0.04), 0.01));   // windows
	b = mix(b, 0.02, rbox(p, vec2(0.45, 0.12), vec2(0.07, 0.07), 0.07));   // wheels
	b = mix(b, 0.02, rbox(p, vec2(1.12, 0.12), vec2(0.07, 0.07), 0.07));
	b = mix(b, 1.0, rbox(p, vec2(1.36, 0.21), vec2(0.025, 0.015), 0.01));  // headlight
	b += 0.5 * exp(-length(p - vec2(1.4, 0.21)) * 8.0) * step(1.38, p.x);
	b = mix(b, 0.9, exp(-length(p - vec2(1.47, 0.86)) * 14.0));           // lamp
	return clamp(b, 0.0, 1.0);
}

void fragment() {
	vec2 p = vec2(UV.x * aspect, 1.0 - UV.y);
	float b = scene(p);
	mat2 rot = mat2(vec2(0.7071, 0.7071), vec2(-0.7071, 0.7071));
	vec2 g = rot * (UV * vec2(aspect, 1.0)) * dots;
	vec2 f = fract(g) - 0.5;
	float r = sqrt(1.0 - b) * 0.62;
	float d = length(f);
	float inkm = 1.0 - smoothstep(r - 0.08, r + 0.08, d);
	COLOR = vec4(mix(paper, ink, inkm), 1.0);
}
