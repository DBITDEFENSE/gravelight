// The first-person arms' surface (2026-11-12, the owner: the hands read as "plain untextured shapes"). Arms
// (gravelight/weapons/arms.gd) swaps each surface of a survivor's arms GLB for this, keeping its colour, roughness
// and metal, and lays real detail over it in object space (triplanar, the node's scale taken out so a stretched
// sleeve keeps its weave): the ambientCG fabric on sleeves, cuffs and wool or work gloves, the ambientCG leather on
// leather gloves, palms and straps, a fine pore grain on bare skin, a faint grain on brass.
shader_type spatial;
render_mode cull_back;

uniform vec4 base_color : source_color = vec4(1.0);
uniform float roughness = 0.8;
uniform float metallic = 0.0;
// 0 fabric, 1 leather, 2 skin, 3 metal
uniform int kind = 0;
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_orm : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D skin_grain : filter_linear_mipmap, repeat_enable;
// repeats per metre, the detail texture's mean luminance (so the colour stays the character's), its weights
uniform float detail_scale = 9.0;
uniform float detail_mean = 0.5;
uniform float albedo_amount = 0.6;
uniform float normal_strength = 0.6;
uniform float orm_amount = 0.5;
// T-629: what a winter underground does to a pale sleeve. shade scales the cloth's own colour (Arms caps its luminance:
// people.json arms.sleeve_max_luma); grime lays soot and old mud over it, deepest in the folds, darker and duller
uniform float shade = 1.0;
uniform float grime = 0.0;
uniform vec3 grime_color : source_color = vec3(0.16, 0.13, 0.10);

// the gore rework: blood on the hands and sleeves after a kill at arm's length (GoreFx.hands sets it, 0..1; it wears off)
global uniform float gl_hand_blood;

varying vec3 v_p;
varying vec3 v_n;

float blood_hash(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

// value noise in object space (the arms have no shared UV layout)
float blood_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(blood_hash(i), blood_hash(i + vec3(1, 0, 0)), f.x), mix(blood_hash(i + vec3(0, 1, 0)), blood_hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(blood_hash(i + vec3(0, 0, 1)), blood_hash(i + vec3(1, 0, 1)), f.x), mix(blood_hash(i + vec3(0, 1, 1)), blood_hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	vec3 s = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	v_p = VERTEX * s;
	v_n = NORMAL;
}

vec3 unpack_n(vec4 t, float k) {
	vec2 xy = (t.xy * 2.0 - 1.0) * k;
	return vec3(xy, sqrt(clamp(1.0 - dot(xy, xy), 0.0, 1.0)));
}

void fragment() {
	vec3 n = normalize(v_n);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= max(w.x + w.y + w.z, 1e-5);
	float sc = detail_scale;
	vec2 uvx = v_p.zy * sc;
	vec2 uvy = v_p.xz * sc;
	vec2 uvz = v_p.xy * sc;
	vec3 col = base_color.rgb;
	float r = roughness;
	float ao = 1.0;
	if (kind == 2) {
		// Same seamless pore grain as the face. Estimate a small height gradient
		// in view space so it stays attached to the hands through reload poses.
		float grain = texture(skin_grain, uvx).r * w.x + texture(skin_grain, uvy).r * w.y + texture(skin_grain, uvz).r * w.z - 0.85;
		col *= vec3(1.0) + vec3(0.19, 0.30, 0.34) * grain;
		r = clamp(roughness + grain * 0.32, 0.20, 0.90);
		vec3 dx = dFdx(VERTEX);
		vec3 dy = dFdy(VERTEX);
		vec3 u = cross(dy, NORMAL);
		vec3 v = cross(NORMAL, dx);
		float det = dot(dx, u);
		vec3 slope = (dFdx(grain) * u + dFdy(grain) * v) * (0.00028 * sign(det) / max(abs(det), 1e-10));
		NORMAL = normalize(NORMAL - slope);
	} else {
		vec3 alb = texture(detail_albedo, uvx).rgb * w.x + texture(detail_albedo, uvy).rgb * w.y + texture(detail_albedo, uvz).rgb * w.z;
		vec3 orm = texture(detail_orm, uvx).rgb * w.x + texture(detail_orm, uvy).rgb * w.y + texture(detail_orm, uvz).rgb * w.z;
		float lum = dot(alb, vec3(0.333)) / max(detail_mean, 0.05);
		col *= mix(1.0, clamp(lum, 0.3, 1.8), albedo_amount);
		r = mix(roughness, clamp(orm.g, kind == 0 ? 0.70 : 0.40, 1.0), orm_amount);
		ao = mix(1.0, orm.r, orm_amount);
		// Whiteout-blended triplanar normal in object space.
		vec3 tx = unpack_n(texture(detail_normal, uvx), normal_strength);
		vec3 ty = unpack_n(texture(detail_normal, uvy), normal_strength);
		vec3 tz = unpack_n(texture(detail_normal, uvz), normal_strength);
		vec3 nx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
		vec3 ny = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
		vec3 nz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
		vec3 n_obj = normalize(nx.zyx * w.x + ny.xzy * w.y + nz.xyz * w.z);
		NORMAL = normalize(mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * n_obj));
	}
	col *= shade;
	if (grime > 0.0) {
		// broad smears, streaks along the arm, a fine speckle; the folds (the baked COLOR.r) hold the most
		float broad = blood_noise(v_p * 13.0 + 3.1) * 0.65 + blood_noise(v_p * 31.0) * 0.35;
		float streak = blood_noise(v_p * vec3(58.0, 9.0, 58.0) + 7.7);
		float fleck = blood_noise(v_p * 210.0);
		float fold = 1.0 - clamp(COLOR.r, 0.0, 1.0);
		float g = smoothstep(0.34, 0.72, broad + fold * 0.9) * 0.75 + smoothstep(0.55, 0.85, streak) * 0.35;
		g = clamp((g + fold * 0.6) * grime, 0.0, 0.92);
		col = mix(col, min(col, grime_color * (0.55 + 0.6 * fleck)), g);
		col *= 1.0 - 0.35 * grime * smoothstep(0.74, 0.9, fleck);
		r = mix(r, 0.93, g * 0.7);
	}
	// Joint folds, seams and contact shadows are baked into close-up vertices.
	col *= COLOR.rgb;
	ao *= COLOR.r;
	float grazing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	if (kind == 0) {
		col *= 1.0 + 0.23 * grazing * grazing;
	} else if (kind == 1) {
		r = clamp(r - 0.10 * grazing + 0.08 * (1.0 - ao), 0.32, 0.93);
	}
	if (gl_hand_blood > 0.001) {
		float bn = blood_noise(v_p * 34.0) * 0.65 + blood_noise(v_p * 90.0) * 0.35;
		float edge = 1.0 - 0.5 * gl_hand_blood;                  // at most about half the surface
		float bm = smoothstep(edge, edge + 0.1, bn);
		col = mix(col, vec3(0.035, 0.002, 0.003), bm * 0.85);    // dark, not a red glove
		r = mix(r, 0.3, bm);
	}
	ALBEDO = col;
	ROUGHNESS = r;
	METALLIC = metallic;
	AO = ao;
	AO_LIGHT_AFFECT = 0.4;
}
