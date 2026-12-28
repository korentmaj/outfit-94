shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Additive HDR sprite for muzzle flashes and sparks. Per-instance atlas cell + energy so one material serves all shots.

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0, 0.85, 0.6, 1.0);
uniform vec2 atlas_cells = vec2(1.0, 1.0);
uniform bool billboard = false;
instance uniform float energy = 4.0;
instance uniform float cell = 0.0;
instance uniform float alpha = 1.0;

void vertex() {
	if (billboard) {
		// keep the node's scale + roll, face the camera
		float sx = length(MODEL_MATRIX[0].xyz);
		float sy = length(MODEL_MATRIX[1].xyz);
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * sx, INV_VIEW_MATRIX[1] * sy, INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
	float c = floor(cell + 0.5);
	vec2 cr = vec2(mod(c, atlas_cells.x), floor(c / atlas_cells.x));
	UV = (UV + cr) / atlas_cells;
}

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = t.rgb * tint.rgb * COLOR.rgb * energy;
	ALPHA = t.a * tint.a * COLOR.a * alpha;
}
