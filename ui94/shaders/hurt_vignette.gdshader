shader_type canvas_item;
// Film-like health feedback. hurt = recent damage flash (0..1, decays), low = low-health amount (0..1).
// Edges desaturate and darken, a deep-red film burn creeps in from the edges, gentle heartbeat pulse when low.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float hurt : hint_range(0.0, 1.0) = 0.0;
uniform float low : hint_range(0.0, 1.0) = 0.0;

float h21(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }

void fragment() {
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	vec2 q = SCREEN_UV - 0.5;
	q.x *= 1.5;
	float d = length(q);
	float beat = 0.5 + 0.5 * pow(abs(sin(TIME * 2.6)), 8.0);
	float amt = clamp(hurt * 0.9 + low * (0.55 + 0.35 * beat), 0.0, 1.0);
	float edge = smoothstep(0.32, 0.95, d + (h21(floor(SCREEN_UV * 90.0)) - 0.5) * 0.04);
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	vec3 grey = vec3(l);
	c = mix(c, grey, clamp(low * 0.75 + hurt * 0.3, 0.0, 1.0) * (0.35 + 0.65 * edge));
	vec3 burn = vec3(0.32, 0.015, 0.01);
	c = mix(c, burn, edge * amt * 0.85);
	COLOR = vec4(c, 1.0);
}
