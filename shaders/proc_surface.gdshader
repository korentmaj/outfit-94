shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Procedural world-space surfaces so boxes never need UVs.
// pattern: 0 plain/grime, 1 brick, 2 checker cloth, 3 wood panels, 4 asphalt (wet), 5 snow,
//          6 floor tiles, 7 plaster, 8 concrete slabs, 9 brushed steel, 10 parquet, 11 carpet
uniform int pattern = 0;
uniform vec3 color_a : source_color = vec3(0.5);
uniform vec3 color_b : source_color = vec3(0.35);
uniform vec3 color_c : source_color = vec3(0.25);
uniform float scale = 1.0;
uniform float rough_a = 0.8;
uniform float rough_b = 0.6;
uniform float metal = 0.0;
uniform float wetness = 0.0;
uniform float noise_amt = 0.15;
uniform float bump = 0.6;
uniform float grime = 0.35;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.7);
		a *= 0.5;
	}
	return v;
}

// anti-aliased square wave in [0,1]: 1 on the first half of each period
float sqwave(float x) {
	float s = sin(x * 6.2831853);
	float d = max(fwidth(x) * 6.2831853, 0.0001);
	return clamp(0.5 + 0.5 * s / d, 0.0, 1.0);
}

// anti-aliased grid line mask: 0 on lines of width w (in cell units), 1 inside the cell
float gridmask(vec2 f, vec2 cell_uv, float w) {
	vec2 fw = max(fwidth(cell_uv), vec2(0.0001));
	vec2 e = min(f, 1.0 - f);
	vec2 m = smoothstep(vec2(w) - fw, vec2(w) + fw, e);
	return m.x * m.y;
}

void fragment() {
	vec3 n = normalize(wnrm);
	vec3 an = abs(n);
	vec2 uv;
	bool floor_face = false;
	if (an.y > an.x && an.y > an.z) {
		uv = wpos.xz;
		floor_face = true;
	} else if (an.x > an.z) {
		uv = vec2(wpos.z, wpos.y);
	} else {
		uv = vec2(wpos.x, wpos.y);
	}
	uv *= scale;

	vec3 albedo = color_a;
	float rough = rough_a;
	float h = 0.0;
	float ao = 1.0;
	float emission_mul = 1.0;
	float wet_mask = 0.0;
	float big = fbm(uv * 0.35);

	if (pattern == 1) {
		// brick 0.215 x 0.065 + 0.01 mortar
		vec2 b = uv / vec2(0.225, 0.075);
		float row = floor(b.y);
		b.x += mod(row, 2.0) * 0.5;
		vec2 id = floor(b);
		vec2 f = fract(b);
		vec2 fwb = max(fwidth(b) * vec2(0.225, 0.075), vec2(0.0005));
		float mx = smoothstep(0.005 - fwb.x, 0.005 + fwb.x, min(f.x, 1.0 - f.x) * 0.225);
		float my = smoothstep(0.005 - fwb.y, 0.005 + fwb.y, min(f.y, 1.0 - f.y) * 0.075);
		float m = mx * my;
		float t = hash12(id);
		vec3 bc = mix(color_a, color_b, t);
		bc *= 0.88 + 0.24 * vnoise(uv * 8.0 + id);
		albedo = mix(color_c, bc, m);
		rough = mix(0.95, rough_a, m);
		h = m;
		ao = mix(0.6, 1.0, m);
		// fade the pattern to its average before it starts to moire
		float lodf = smoothstep(0.08, 0.35, max(fwidth(b).x, fwidth(b).y));
		vec3 avg = mix(mix(color_a, color_b, 0.5) * 0.95, color_c, 0.2);
		albedo = mix(albedo, avg * (0.85 + 0.3 * big), lodf);
		h *= 1.0 - lodf;
		ao = mix(ao, 0.9, lodf);
	} else if (pattern == 2) {
		float sx = sqwave(uv.x / 0.12);
		float sy = sqwave(uv.y / 0.12);
		float both = sx * sy;
		float one = sx + sy - 2.0 * both;
		albedo = mix(color_a, color_b, both + one * 0.45);
		rough = rough_a;
		h = 0.0;
	} else if (pattern == 3) {
		// vertical wood panels with a chair rail
		float w = 0.18;
		float px = uv.x / w;
		float pid = floor(px);
		float pf = fract(px);
		float fwp = max(fwidth(px), 0.0005);
		float groove = smoothstep(0.03 - fwp, 0.03 + fwp, min(pf, 1.0 - pf));
		float grain = vnoise(vec2(px * 6.0 + pid * 3.1, uv.y * 0.6 + pid)) * 0.7 + vnoise(vec2(px * 14.0, uv.y * 1.2)) * 0.3;
		vec3 wc = mix(color_a, color_b, grain);
		wc *= 0.85 + 0.3 * hash12(vec2(pid, 3.0));
		albedo = mix(color_c, wc, groove);
		float lodw = smoothstep(0.1, 0.4, fwp);
		albedo = mix(albedo, mix(color_a, color_b, 0.5) * 0.85, lodw);
		rough = mix(rough_b, rough_a, grain);
		h = groove * (1.0 - lodw);
		ao = mix(0.55, 1.0, groove);
	} else if (pattern == 4) {
		float speck = vnoise(uv * 60.0) * 0.5 + vnoise(uv * 13.0) * 0.5;
		albedo = mix(color_a, color_b, speck);
		albedo = mix(albedo, color_c, smoothstep(0.6, 0.75, big) * 0.6);
		rough = rough_a;
		float puddle = smoothstep(0.52, 0.62, fbm(uv * 0.22 + 3.0));
		wet_mask = max(wetness, puddle);
		h = 0.0;
	} else if (pattern == 5) {
		float s = fbm(uv * 1.5);
		albedo = mix(color_a, color_b, s * 0.5);
		rough = rough_a;
		h = s * 0.2;
	} else if (pattern == 6) {
		vec2 t = uv / 0.3;
		vec2 id = floor(t);
		vec2 f = fract(t);
		float g = gridmask(f, t, 0.025);
		float k = mod(id.x + id.y, 2.0);
		vec3 tc = mix(color_a, color_b, k) * (0.94 + 0.08 * hash12(id));
		albedo = mix(color_c, tc, g);
		rough = mix(0.9, mix(rough_a, rough_b, k), g);
		h = g * 0.25;
		ao = mix(0.75, 1.0, g);
	} else if (pattern == 7) {
		albedo = mix(color_a, color_b, big);
		rough = rough_a;
		h = 0.0;
	} else if (pattern == 8) {
		vec2 t = uv / vec2(1.5, 1.5);
		vec2 f = fract(t);
		float g = gridmask(f, t, 0.006);
		albedo = mix(color_a, color_b, big) * (0.9 + 0.12 * hash12(floor(t)));
		albedo = mix(color_c, albedo, g);
		rough = rough_a;
		h = g * 0.3;
		wet_mask = wetness * smoothstep(0.45, 0.6, fbm(uv * 0.5));
	} else if (pattern == 9) {
		albedo = color_a * (0.92 + 0.12 * big);
		rough = mix(rough_a, rough_b, fbm(uv * vec2(0.6, 6.0)));
		h = 0.0;
	} else if (pattern == 10) {
		vec2 t = uv / vec2(0.6, 0.09);
		float row = floor(t.y);
		t.x += hash12(vec2(row, 1.0));
		vec2 id = floor(t);
		vec2 f = fract(t);
		float g = gridmask(f, t * vec2(6.0, 1.0), 0.04);
		float grain = vnoise(vec2(uv.x * 10.0, uv.y * 2.0 + row));
		albedo = mix(color_a, color_b, grain) * (0.8 + 0.35 * hash12(id));
		albedo = mix(color_c, albedo, g);
		float lodp = smoothstep(0.12, 0.45, max(fwidth(t).x / 6.0, fwidth(t).y));
		albedo = mix(albedo, mix(color_a, color_b, 0.5) * 0.85, lodp);
		g = mix(g, 1.0, lodp);
		rough = mix(rough_b, rough_a, grain);
		h = g;
	} else if (pattern == 11) {
		float pat = sin(uv.x * 20.0) * sin(uv.y * 20.0);
		float pt = sqwave(uv.x / 0.35 + 0.25) * sqwave(uv.y / 0.35 + 0.25);
		albedo = mix(color_a, color_b, pt * 0.6 + big * 0.3);
		rough = 1.0;
		h = 0.0;
	} else if (pattern == 12) {
		// lit apartment window with venetian blinds and a soft hot spot
		float sl = sqwave(uv.y / 0.07);
		float lamp = 1.0 - smoothstep(0.0, 1.2, length(fract(uv * 0.7) - vec2(0.5, 0.35)));
		float e = mix(0.35, 1.0, sl) * (0.45 + 0.7 * lamp) * (0.8 + 0.4 * hash12(floor(wpos.xz * 0.6 + wpos.y)));
		albedo = color_a * 0.2;
		rough = 0.1;
		emission_mul = e;
		h = 0.0;
	} else if (pattern == 13) {
		// shop window: shelves and goods silhouettes against a lit back
		float shelf = 1.0 - sqwave(uv.y / 0.45 + 0.1) * 0.0;
		vec2 c = vec2(uv.x / 0.09, uv.y / 0.3);
		float goods = step(0.5, hash12(floor(c))) * step(0.35, fract(c.y)) * step(fract(c.y), 0.9);
		float band = smoothstep(0.0, 0.02, abs(fract(c.y) - 0.3) - 0.02);
		float e = (1.0 - goods * 0.6) * band * (0.5 + 0.3 * big);
		albedo = color_a * 0.1;
		rough = 0.1;
		emission_mul = e;
		h = 0.0;
	} else {
		albedo = color_a * (0.88 + 0.2 * big);
		rough = rough_a;
		h = 0.0;
	}

	// grime: noise blotches + dirt near the floor line on walls
	float dirt = big * noise_amt * 2.0;
	if (!floor_face) {
		dirt += grime * (1.0 - smoothstep(0.0, 0.6, wpos.y)) * 0.6;
	}
	albedo *= 1.0 - clamp(dirt, 0.0, 0.6);

	// wet: darker albedo, mirror-ish roughness on up-facing surfaces
	if (wet_mask > 0.0 && floor_face) {
		albedo *= mix(1.0, 0.45, wet_mask);
		rough = mix(rough, 0.04, wet_mask);
		h *= 1.0 - wet_mask;
	}

	// derivative bump (surface gradient, view space)
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	float hx = dFdx(h);
	float hy = dFdy(h);
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (hx * r1 + hy * r2);
	if (abs(det) > 1e-8) {
		NORMAL = normalize(abs(det) * NORMAL - grad * bump);
	}

	ALBEDO = albedo;
	ROUGHNESS = clamp(rough, 0.02, 1.0);
	METALLIC = metal;
	AO = ao;
	AO_LIGHT_AFFECT = 0.5;
	EMISSION = emission_color * emission_energy * emission_mul;
}
