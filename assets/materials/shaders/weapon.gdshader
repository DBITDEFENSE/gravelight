// GRAVELIGHT shared weapon shader (UPDATE_05 section 2, T-089). One shader for every downloaded gun so the two
// packs (Sketchfab PBR heroes, OpenGameArt flat-colour palette guns) read as one set: the PBR maps when a surface
// has them, and on top of them, in object space (triplanar, so the 8x8 palette guns get real surface detail):
//   wood     grain bands along the barrel axis, lighter polished high spots, flecks; camo tints the wood only;
//   metal    a cold bluing / parkerizing cast, edge wear (facet edges from the normal's screen derivative plus a
//            scratch mask) rubbing through to bright steel, fine scratches, a roughness mottle;
//   grime    low-frequency dirt that sits in the ambient-occlusion / cavity and on the lower faces;
//   frost    rime on the upward faces on cold maps (uniform `frost`, set per map by WeaponShader);
//   nachtglas the Crucible look (section 2.6): the same mesh darkened to deep violet glass with violet and amber
//            veins glowing through it.
// WeaponShader (gravelight/weapons/weapon_shader.gd) builds one ShaderMaterial per source surface and sets the
// uniforms; nothing here is per weapon except what model_fit.json "shader" asks for.
shader_type spatial;
render_mode cull_back, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform bool service_finish = false;
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform vec4 base_color : source_color = vec4(1.0);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform float has_normal = 0.0;
uniform float normal_depth = 1.0;
// glTF occlusion / roughness / metallic packed as R / G / B (Godot imports the same image into ao, roughness
// and metallic with those channels).
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic;
uniform float has_orm = 0.0;
uniform float metallic_f = 1.0;
uniform float roughness_f = 1.0;
// 1 = a palette gun: flat colours, so the shader decides wood vs metal by colour and adds every bit of detail.
uniform float palette = 0.0;
// -1 = classify wood by colour; otherwise a fixed share of wood for this surface.
uniform float wood_force = -1.0;
// mesh-local -> metres, and the gun's barrel / up axes in mesh-local space (grain runs along the barrel, frost
// and dust settle on the up faces).
uniform float detail_scale = 1.0;
uniform vec3 fwd_axis = vec3(0.0, 0.0, -1.0);
uniform vec3 up_axis = vec3(0.0, 1.0, 0.0);
uniform float wear = 0.5;
uniform float grime = 0.5;
uniform float display_dust = 0.0;
uniform float scratches = 0.5;
uniform float frost = 0.0;
uniform float nachtglas = 0.0;
uniform vec3 bluing = vec3(0.86, 0.9, 1.0);
uniform vec4 camo_tint : source_color = vec4(1.0, 1.0, 1.0, 0.0);
// 1 = the camo is a whitewash (winter; WeaponShader sets it for a tint brighter than white), T-098
uniform float whitewash = 0.0;
uniform float camo_metal = 0.0;
uniform vec4 metal_tint : source_color = vec4(1.0, 1.0, 1.0, 0.0);
uniform float metal_metallic = -1.0;
uniform float metal_roughness = -1.0;
uniform float grain_scale = 1.0;
uniform float seed = 0.0;
uniform float debug = 0.0;

varying vec3 v_pos;
varying vec3 v_nrm;


float hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973) + seed);
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash3(i);
	float n100 = hash3(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash3(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash3(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash3(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash3(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash3(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash3(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y), mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

float fbm(vec3 p) {
	float a = 0.5;
	float s = 0.0;
	for (int k = 0; k < 3; k++) {
		s += a * vnoise(p);
		p = p * 2.03 + vec3(7.1, 3.3, 1.7);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	v_pos = VERTEX * detail_scale;
	v_nrm = NORMAL;
}

void fragment() {
	vec4 alb = texture(albedo_tex, UV) * base_color;
	vec3 col = service_finish ? COLOR.rgb : alb.rgb;
	vec3 orm = has_orm > 0.5 ? texture(orm_tex, UV).rgb : vec3(1.0, roughness_f, metallic_f);
	float ao = has_orm > 0.5 ? orm.r : 1.0;
	float rough = has_orm > 0.5 ? orm.g * roughness_f : roughness_f;
	float metal = has_orm > 0.5 ? orm.b * metallic_f : metallic_f;

	// ---- what is this pixel: wood or metal (palette guns and untagged PBR by colour)
	float mx = max(col.r, max(col.g, col.b));
	float mn = min(col.r, min(col.g, col.b));
	float sat = (mx - mn) / max(mx, 0.001);
	// wood is a warm red-brown (red well above green, green at or above blue); on a PBR surface it is also
	// non-metal by the ORM map, so rust and brass on the steel never take the wood look or the camo
	float warm = smoothstep(1.08, 1.25, col.r / max(col.g, 0.004)) * step(col.b * 0.85, col.g);
	float wood = wood_force >= 0.0 ? wood_force : smoothstep(0.2, 0.36, sat) * warm;
	if (has_orm > 0.5 && wood_force < 0.0) wood *= 1.0 - smoothstep(0.2, 0.5, orm.b);
	if (palette > 0.5) {
		metal = mix(0.82, 0.0, wood);
		rough = mix(0.46, 0.62, wood);
	}

	// ---- a frame along the gun: side / up / forward, in mesh-local metres
	vec3 f = normalize(fwd_axis);
	vec3 u = normalize(up_axis - f * dot(up_axis, f));
	vec3 s = cross(u, f);
	vec3 q = vec3(dot(v_pos, s), dot(v_pos, u), dot(v_pos, f));
	vec3 nl = normalize(v_nrm);
	float up_face = clamp(dot(nl, u), -1.0, 1.0);
	float n_big = fbm(q * 4.0);
	float n_mid = fbm(q * 18.0 + 11.0);
	// Fade microdetail before it becomes a crawling highlight on distant
	// models. Positions are in metres so this also works at low render scale.
	float footprint = max(length(dFdx(q)), length(dFdy(q)));
	float micro = 1.0 - smoothstep(0.0014, 0.0055, footprint);
	float n_fine = mix(0.4375, fbm(q * 90.0 + 5.0), micro);

	// ---- wood: grain bands stretched along the barrel, flecks, polished high spots
	float ring = fbm(vec3(q.x, q.y, q.z * 0.12) * 28.0 * grain_scale + 3.0);
	float grain_phase = ring * 22.0 + q.z * 9.0;
	float bands_visible = 1.0 - smoothstep(0.8, 3.1, fwidth(grain_phase));
	float band = mix(0.36, pow(0.5 + 0.5 * sin(grain_phase), 2.2), bands_visible);
	float fibre = vnoise(q * vec3(510.0, 510.0, 12.0) + ring * 4.0);
	float pore = smoothstep(0.62, 0.91, fibre) * micro;
	vec3 wood_col = col * mix(0.72, 1.14, band) * mix(0.9, 1.08, n_fine);
	wood_col *= mix(1.0, 1.18, smoothstep(0.55, 0.85, n_mid) * 0.5);
	wood_col *= mix(vec3(1.03, 1.0, 0.94), vec3(0.72, 0.64, 0.57), pore);
	float wood_rough = mix(0.64, 0.39, band) + (n_fine - 0.5) * 0.1 + pore * 0.13;
	if (camo_tint.a > 0.0 && whitewash > 0.5) {
		// winter (a tint above 1): a field whitewash, not paint from a tin. Dirty off-white capped well below snow
		// (T-098: it read as a glowing white stock), streaked along the grain, thin and chipped so the wood shows
		// through on the worn patches; the grime pass below dirties it further.
		float thin = smoothstep(0.5, 0.78, n_mid * 0.6 + n_big * 0.4 + (1.0 - band) * 0.12);
		vec3 ws = vec3(0.3, 0.3, 0.28) * mix(0.8, 1.0, band) * mix(0.9, 1.04, n_fine);
		ws = mix(ws, wood_col * 1.15 + vec3(0.04, 0.035, 0.03), thin * 0.75);
		wood_col = mix(wood_col, min(ws, vec3(0.36)), camo_tint.a);
		wood_rough = mix(wood_rough, 0.86, camo_tint.a * (1.0 - thin * 0.6));
	} else if (camo_tint.a > 0.0) {
		// the camo colour carries the grain's light and dark
		float lum = dot(wood_col, vec3(0.3, 0.59, 0.11));
		vec3 tinted = min(camo_tint.rgb * (0.3 + 0.7 * clamp(lum / 0.22, 0.0, 1.4)), vec3(0.92));
		wood_col = mix(wood_col, tinted, camo_tint.a);
	}

	// Diamond checkering in the service grip's local frame. Leave a smooth
	// walnut border and two clear diamonds under the slotted screw heads.
	float relief_cut = 0.0;
	if (service_finish) {
		vec2 panel = vec2(q.z + 0.017845, q.y - 0.020887) + vec2(0.0386, 0.0375);
		panel.x -= 0.365 * panel.y;
		float clear = abs(panel.x) + 0.63 * abs(abs(panel.y) - 0.0325);
		float inset = smoothstep(0.005, 0.006, clear) * (1.0 - smoothstep(0.012, 0.013, abs(panel.x)));
		inset *= 1.0 - smoothstep(0.037, 0.039, abs(panel.y));
		vec2 cuts = vec2(panel.x + panel.y * 0.71, panel.x - panel.y * 0.71) * 355.0;
		float aa = 1.0 - smoothstep(0.18, 0.56, max(fwidth(cuts.x), fwidth(cuts.y)));
		vec2 d = abs(fract(cuts) - 0.5);
		float facets = min(d.x, d.y) * 2.0;
		relief_cut = inset * mix(0.33, facets, aa);
		wood_col *= 1.0 - 0.4 * inset + 0.51 * relief_cut;
		wood_rough += 0.085 * inset;
	}

	// ---- metal: bluing cast, edge wear to bright steel, scratches, roughness mottle
	// 2026-11-12 (the owner's screenshots: the M1911 and the MP40 "missing textures"): the palette guns are flat-shaded
	// low-poly meshes, so fwidth(NORMAL) is high along every triangle edge, not just the real ones; the edge wear lit
	// the whole gun in bright-steel facets and the mottle read as a broken texture. On a palette gun the facet term is
	// a faint hint and the scratches half as strong; the PBR guns (smooth normals) keep the full wear.
	float pal_k = palette > 0.5 ? 0.18 : 1.0;
	float curvature = length(fwidth(NORMAL));
	float edge = clamp(curvature * 2.2, 0.0, 1.0) * pal_k * mix(0.28, 1.0, micro);
	float brush = fbm(vec3(q.x * 160.0, q.y * 160.0, q.z * 9.0) + 17.0);
	float scr = smoothstep(0.66, 0.72, brush) * micro;
	float scr2 = smoothstep(0.7, 0.75, fbm(vec3(q.x * 14.0, q.y * 220.0, q.z * 220.0) + 29.0)) * micro;
	float patch = smoothstep(0.42, 0.72, n_mid * 0.7 + n_big * 0.3);
	float worn = clamp(edge * wear * 1.2 * (0.4 + patch) + (scr + scr2 * 0.5) * scratches * mix(0.3, 0.6, pal_k) + patch * wear * 0.05, 0.0, 1.0);
	vec3 metal_col = col * bluing;
	if (metal_tint.a > 0.0) {
		float lum_m = dot(metal_col, vec3(0.3, 0.59, 0.11));
		metal_col = mix(metal_col, metal_tint.rgb * (0.35 + lum_m * 1.3), metal_tint.a);
	}
	vec3 steel = vec3(0.58, 0.59, 0.61);
	metal_col = mix(metal_col, steel * mix(0.85, 1.05, n_fine), worn);
	float metal_m = has_orm > 0.5 ? metal : max(metal, 0.75);
	if (metal_metallic >= 0.0) metal_m = metal_metallic;
	float metal_rough = rough * mix(0.85, 1.15, n_mid);
	if (metal_roughness >= 0.0) metal_rough = metal_roughness;
	metal_m = mix(metal_m, 0.95, worn);
	metal_rough = mix(metal_rough, 0.28, worn);
	metal_rough += (brush - 0.44) * 0.18 * micro;
	// Broaden highlights along subpixel bevels instead of letting them sparkle.
	metal_rough = sqrt(max(0.0, metal_rough * metal_rough + min(0.07, curvature * curvature * 0.22)));
	if (camo_metal > 0.0) {
		wood_col = mix(wood_col, min(camo_tint.rgb * mix(0.8, 1.05, band), vec3(0.95)), camo_tint.a);
	}

	// ---- blend by material kind
	vec3 base = mix(metal_col, wood_col, wood);
	vec3 dbg7 = base;
	float m_out = mix(metal_m, camo_metal > 0.0 ? camo_metal : 0.0, wood);
	float r_out = mix(metal_rough, camo_metal > 0.0 ? 0.25 : wood_rough, wood);

	// ---- grime: dirt in the cavities and on the under faces, dust on the top faces
	float cav = 1.0 - ao;
	float dirt = grime * clamp(0.55 * (1.0 - n_big) + 0.45 * smoothstep(0.35, 0.8, n_mid) + cav * 0.8 + 0.25 * (-up_face), 0.0, 1.0) * 0.55;
	base = mix(base, base * vec3(0.4, 0.36, 0.3) + vec3(0.02, 0.018, 0.012), dirt);
	r_out = mix(r_out, 0.9, dirt * 0.7);
	m_out *= 1.0 - dirt * 0.5;
	// A rubbed finish catches light on the ridges of the grain. Wear takes polish off
	// high spots first. Reuse the filtered fields above to avoid extra texture reads.
	float polish = micro * ao * (1.0 - dirt) * (1.0 - worn) * smoothstep(0.34, 0.67, n_mid);
	base *= mix(vec3(1.0), mix(vec3(0.93, 1.01, 1.09), vec3(1.07, 1.03, 0.95), wood), polish);
	r_out -= polish * mix(0.056, 0.09 * band, wood);
	// A mounted display gathers dust predominantly on its upper faces. It uses the same
	// opaque draw as the source material, with no extra transparent film.
	float dust = display_dust * smoothstep(-0.22, 0.84, up_face) * (0.20 + 0.35 * n_mid);
	base = mix(base, vec3(0.31, 0.275, 0.21), dust);
	r_out = mix(r_out, 0.88, dust);
	m_out *= 1.0 - dust;
	vec3 dbg8 = base;

	// ---- frost on the up faces (cold maps)
	float rime = frost * smoothstep(0.05, 0.75, up_face) * smoothstep(0.32, 0.7, n_mid * 0.55 + n_fine * 0.45 + n_big * 0.15);
	base = mix(base, vec3(0.84, 0.9, 0.98), rime);
	r_out = mix(r_out, 0.88, rime);
	m_out *= 1.0 - rime;

	// ---- Nachtglas (the Crucible version): dark violet glass, veins of violet and amber light
	// A broad, cool reflected sky strip keeps the silhouette legible
	// in a lantern-lit room, even without a reflection probe. Restrict
	// it to near-camera metal and retain occlusion in the crevices.
	float near_camera = 1.0 - smoothstep(1.2, 3.0, length(VERTEX));
	float grazing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float strip = smoothstep(0.15, 0.85, reflect(-VIEW, NORMAL).y);
	float sky = 0.16 + 0.39 * strip + 0.45 * grazing * grazing;
	float sheen = mix(0.76, 1.2, brush) * (1.0 - dirt * 0.6) * (1.0 - rime);
	vec3 cool = OUTPUT_IS_SRGB ? vec3(0.16, 0.19, 0.23) : vec3(0.022, 0.031, 0.045);
	vec3 emis = cool * near_camera * sky * sheen * ao * m_out * (1.0 - wood);
	if (nachtglas > 0.0) {
		float v1 = 1.0 - abs(2.0 * fbm(q * 38.0 + 41.0) - 1.0);
		float v2 = 1.0 - abs(2.0 * fbm(q * 52.0 + 97.0) - 1.0);
		// Soften subpixel veins in third person. Reserve the bright amber
		// accents for junctions and keep enough of the underlying glass visible.
		float width = clamp(footprint * 31.0, 0.015, 0.18);
		float vein = smoothstep(0.95 - width, 0.99 + width, v1);
		float amber = smoothstep(0.91 - width, 0.99 + width, v2) * smoothstep(0.62, 0.88, v1);
		float halo = smoothstep(0.67, 0.97, v1) * 0.13;
		vec3 glass = base * vec3(0.3, 0.16, 0.45) + vec3(0.035, 0.012, 0.07);
		base = mix(base, glass, nachtglas * 0.85);
		// Violet facets glaze over the quieter glass. Only the near view resolves the bevel.
		float glaze = smoothstep(0.76, 0.96, v1) * (1.0 - vein) * micro;
		base += vec3(0.038, 0.016, 0.07) * glaze * nachtglas;
		r_out = mix(r_out, 0.39 - 0.11 * glaze, nachtglas);
		m_out = mix(m_out, 0.45, nachtglas);
		vec3 glow = mix(vec3(0.36, 0.075, 0.95) * (vein + halo), vec3(1.0, 0.42, 0.07), amber);
		emis = nachtglas * glow * mix(0.68, 1.22, micro);
	}

	bool plain_normal = false;
	if (debug > 9.5 && debug < 11.5) {
		// 10: the final albedo with a flat dielectric; 11: the same without the procedural bump
		m_out = 0.0;
		r_out = 1.0;
		plain_normal = true;
	} else if (debug > 0.5) {
		base = alb.rgb;
		if (debug > 1.5) base = vec3(wood);
		if (debug > 2.5) base = vec3(worn);
		if (debug > 3.5) base = vec3(dirt);
		if (debug > 4.5) base = vec3(rime);
		if (debug > 5.5) base = vec3(edge);
		if (debug > 6.5) base = dbg7;
		if (debug > 7.5) base = dbg8;
		if (debug > 8.5) base = vec3(m_out, r_out, 0.0);
		if (debug > 11.5) base = vec3(n_fine, n_mid, n_big);
		if (debug > 12.5) base = vec3(band, ring, 0.0);
		if (debug > 13.5) base = nl * 0.5 + 0.5;
		if (debug > 14.5) base = vec3(isnan(dot(q, q)) ? 1.0 : 0.0, isnan(dot(nl, nl)) ? 1.0 : 0.0, isnan(wood_col.r) ? 1.0 : 0.0);
		if (debug > 15.5) base = q * 2.0 + 0.5;
		if (debug > 16.5) base = fract(VERTEX * 4.0);
		if (debug > 17.5) base = fract((inverse(MODEL_MATRIX) * (INV_VIEW_MATRIX * vec4(VERTEX, 1.0))).xyz * 4.0);
		m_out = 0.0;
		r_out = 1.0;
		emis = vec3(0.0);
	}
	ALBEDO = base;
	METALLIC = clamp(m_out, 0.0, 1.0);
	ROUGHNESS = clamp(r_out, mix(0.35, 0.25, near_camera), 1.0);
	AO = ao;
	AO_LIGHT_AFFECT = 0.6;
	EMISSION = emis;
	// Reuse the filtered height field. A screen-space surface gradient
	// needs no mesh tangents and avoids three extra fractal noise calls.
	float relief = mix(n_fine * 0.7 + brush * 0.3, band * 0.42 - pore * 0.35, wood);
	float height_m = (relief + wood * relief_cut * 1.65) * micro * (1.0 - rime) * mix(0.00013, 0.00027, palette);
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 du = cross(dy, NORMAL);
	vec3 dv = cross(NORMAL, dx);
	float det = dot(dx, du);
	vec3 grad = (du * dFdx(height_m) + dv * dFdy(height_m)) * sign(det) / max(abs(det), 1e-10);
	if (!plain_normal) {
		NORMAL = normalize(NORMAL - grad / max(1.0, length(grad) * 4.0));
	}
	if (has_normal > 0.5 && !plain_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
}
