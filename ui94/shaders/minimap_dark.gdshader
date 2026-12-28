shader_type canvas_item;
// OUTFIT '94 minimap look for a top-down orthographic render texture (TextureRect.texture = SubViewport texture).
// Luminance -> dark two-tone palette, Sobel edges drawn in warm ink, faint 2 m grid, round or square mask.
// The frame, ticks, arrow and dots are drawn by minimap94.gd on top.

uniform bool round_mask = true;
uniform vec3 floor_color : source_color = vec3(0.035, 0.04, 0.05);
uniform vec3 wall_color : source_color = vec3(0.2, 0.2, 0.21);
uniform vec3 edge_color : source_color = vec3(0.93, 0.9, 0.82);
uniform float edge_strength = 0.9;
uniform float grid_cells = 20.0;      // map size in meters / grid step
uniform float opacity = 0.86;

float lum(sampler2D t, vec2 uv) { return dot(texture(t, uv).rgb, vec3(0.3, 0.59, 0.11)); }

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	float l = lum(TEXTURE, UV);
	float gx = lum(TEXTURE, UV + vec2(px.x, 0.0)) - lum(TEXTURE, UV - vec2(px.x, 0.0));
	float gy = lum(TEXTURE, UV + vec2(0.0, px.y)) - lum(TEXTURE, UV - vec2(0.0, px.y));
	float edge = clamp(length(vec2(gx, gy)) * 4.0, 0.0, 1.0);
	vec3 c = mix(floor_color, wall_color, smoothstep(0.15, 0.75, l));
	c = mix(c, edge_color, edge * edge_strength * 0.75);
	vec2 g = abs(fract(UV * grid_cells) - 0.5);
	float grid = step(0.47, max(g.x, g.y));
	c += vec3(0.04) * grid;
	vec2 p = UV - 0.5;
	float mask;
	if (round_mask) {
		float d = length(p);
		mask = 1.0 - smoothstep(0.49, 0.5, d);
		c *= 1.0 - 0.5 * smoothstep(0.3, 0.5, d);
	} else {
		mask = 1.0;
		c *= 1.0 - 0.4 * smoothstep(0.35, 0.5, max(abs(p.x), abs(p.y)));
	}
	COLOR = vec4(c, mask * opacity);
}
