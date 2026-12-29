// Map 0's night sky (T-052): a dome that follows the camera, drawn inside the far plane. A heavy snow-cloud deck
// with breaks, the moon smeared behind it, a few stars in the gaps, the burning town's glow under the clouds on
// one horizon, and the distant war lighting the cloud base: artillery flashes (`flashes`, xyz = direction,
// w = intensity, with `flash_cols` rgb + w = spread) and searchlight spots where the beams hit the deck (`beams`).
// MapAmbience writes those arrays every frame; Landscape keeps the base colours in step with the environment.
//
// The cold front is drawn once on the existing dome. It samples a seamless, mipmapped
// density field rather than evaluating gradient noise at every pixel. Two wind speeds,
// erosion and short self-shadow probes give the low banks depth. The high ice veil
// crosses the breaks independently. The dome does not contribute to ambient light.
shader_type spatial;
// DayCycle (T-259): 0 = the authored night, 1 = full day (the stars and the town's glow fade with it).
global uniform float gl_daylight;
render_mode unshaded, fog_disabled, cull_front, shadows_disabled;

uniform sampler2D winter_deck : repeat_enable, filter_linear_mipmap;
uniform vec3 zenith : source_color = vec3(0.004, 0.006, 0.013);
uniform vec3 horizon : source_color = vec3(0.05, 0.062, 0.1);
uniform vec3 cloud_tint : source_color = vec3(0.07, 0.08, 0.115);
uniform vec3 moon_dir = vec3(0.36, 0.64, 0.68);
uniform vec3 moon_color : source_color = vec3(0.55, 0.62, 0.85);
uniform vec3 town_dir = vec3(0.88, 0.0, -0.47);
uniform vec3 town_color : source_color = vec3(1.0, 0.36, 0.1);
uniform float town_strength = 0.35;
uniform float cloud_cover = 0.62;
uniform float cloud_scale = 0.55;
uniform vec2 wind = vec2(0.004, 0.0015);
uniform float exposure = 1.0;
uniform float moon_size = 0.021;       // the disc's angular radius, radians (1.2 degrees: a film moon, 2.3x the real one)
uniform float moon_gain = 1.9;
uniform float star_gain = 1.0;
uniform float deck_light = 0.05;       // the moon on the whole deck from above (what makes the overcast read at all)
uniform float high_veil = 0.4;         // the thin high layer in the breaks (0 = none)
uniform float sun_k = 0.0;           // DayCycle (T-259): 1 = the disc is the sun (full, no maria)
uniform float ground_haze = 0.0;     // T-334: 1 = under the horizon is haze_color (FlightView, in flight only)
uniform vec3 haze_color : source_color = vec3(0.07, 0.09, 0.15);
uniform vec4 flashes[8];
uniform vec4 flash_cols[8];
uniform vec4 beams[4];


vec3 hash33(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yxz + 19.19);
	return fract((p.xxy + p.yxx) * p.zyx);
}
// R is the mass of the bank, G breaks up the leading edge, B carries small curls.
// Read all three together. The tighter octaves fade into their mips at grazing angles.
float bank(vec2 uv) {
	vec3 t = texture(winter_deck, uv).rgb;
	return t.r + (t.g - 0.5) * 0.37 + (t.b - 0.5) * 0.15;
}

// One grid of stars: a candidate per cell, most cells empty; x = brightness, y = a 0..1 colour pick.
vec2 star_grid(vec3 dir, float scale, float density) {
	vec3 p = dir * scale;
	vec3 cell = floor(p);
	vec3 h = hash33(cell);
	if (h.x > density) {
		return vec2(0.0);
	}
	vec3 c = 0.3 + hash33(cell + 7.0) * 0.4;
	float d = length(fract(p) - c);
	float mag = h.x / density;                       // 0..1, uniform among the stars that exist
	float size = 0.12 + (1.0 - mag) * (1.0 - mag) * 0.18;   // a few big ones, many small (the disc stays inside its cell)
	float tw = 0.82 + 0.18 * sin(TIME * (1.2 + h.y * 2.6) + h.z * 60.0);
	return vec2((1.0 - smoothstep(size * 0.3, size, d)) * (0.25 + (1.0 - mag) * (1.0 - mag) * 0.9) * tw, h.z);
}

void fragment() {
	// Reconstruct one ray per pixel. This stays continuous across dome triangles,
	// including near the pole, regardless of the tessellation of the sphere.
	vec4 ray = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, 1.0, 1.0);
	vec3 dir = normalize(mat3(INV_VIEW_MATRIX) * ray.xyz);
	float up = max(dir.y, 0.0);
	float horiz = pow(1.0 - up, 4.0);
	vec3 col = mix(zenith, horizon, horiz);
	vec3 mdir = normalize(moon_dir);
	float md = max(dot(dir, mdir), 0.0);
	// A flattened vault softens the planar stretch at the horizon.
	float altitude = sqrt(up * up + 0.030);
	vec2 plane = dir.xz * (cloud_scale / altitude);
	vec2 drift = TIME * wind;
	vec2 uv = plane * 0.54 + drift * 0.27;
	vec3 flow = texture(winter_deck, uv * 0.68 + vec2(0.42, 0.07) - 0.085 * drift).rgb;
	uv += (flow.rg - 0.5) * vec2(0.076, 0.052);
	vec3 lace = texture(winter_deck, uv * 2.83 + 0.23 * drift + vec2(0.19, 0.74)).rgb;
	float detail = dot(lace - 0.5, vec3(0.16, 0.11, 0.06));
	float base = bank(uv);
	float shade = clamp(0.55 * base + 0.45 * flow.g, 0.0, 1.0);
	float cover = clamp(cloud_cover, 0.0, 1.6);   // T-600: past 1 the breaks close (a storm's sky)
	float threshold = 0.84 - cover * 0.68;
	float horizon_bank = 1.0 - smoothstep(0.01, 0.39, up);
	float density = base + detail - threshold + 0.075 * horizon_bank;
	float depth = smoothstep(-0.115, 0.24, density);
	float c = smoothstep(-0.079, 0.135, density) * smoothstep(0.0, 0.19, cover);
	float band = horizon_bank * 0.78;
	c = mix(c, 1.0, band);
	// Sample toward the light, not across the screen. The lit edge follows the
	// same direction as the disc during the whole day cycle.
	vec2 toward = (mdir.xz - dir.xz * mdir.y) * 0.049;
	float near_mass = bank(uv + toward * 0.36);
	float far_mass = bank(uv + toward);
	float facing = clamp(0.50 + 3.7 * (base - near_mass) + 1.7 * (base - far_mass), 0.0, 1.0);
	float through = 1.0 - smoothstep(-0.09, 0.24, near_mass * 0.64 + far_mass * 0.36 - threshold);
	float edge = smoothstep(-0.11, 0.055, density) * (1.0 - smoothstep(0.055, 0.19, density));
	float scatter = pow(md, 7.0);
	float high_light = 0.38 + 0.66 * facing + 0.46 * through;
	vec3 lit = cloud_tint * (0.46 + 0.29 * shade + 0.31 * facing + 0.24 * through);
	lit += moon_color * (deck_light + 0.074 * scatter) * high_light * (1.0 - 0.50 * depth);
	lit += moon_color * edge * (0.012 + 0.23 * pow(md, 20.0)) * (0.15 + 0.85 * through) * (1.0 - band);
	// Separate low ragged wisps. Their shadows also cross open breaks.
	vec2 scud_uv = mat2(vec2(0.76, -0.65), vec2(0.65, 0.76)) * plane * vec2(0.53, 0.99);
	float scud = smoothstep(0.59, 0.87, bank(scud_uv + 0.66 * drift + 0.4)) * min(cover, 1.0);
	c = mix(c, 1.0, scud * 0.84);
	lit *= 1.0 - 0.41 * scud;
	vec2 th = normalize(town_dir.xz + vec2(0.0001));
	vec2 dh = normalize(dir.xz + vec2(0.0001));
	float tb = max(dot(dh, th), 0.0);
	float glow = 0.85 + 0.15 * sin(TIME * 1.7 + mix(0.5, shade, smoothstep(0.0, 0.17, up)) * 6.0);
	vec3 town = town_color * town_strength * pow(tb, 26.0) * exp(-up * 7.0) * glow;
	vec3 war = vec3(0.0);
	for (int i = 0; i < 8; i++) {
		if (flashes[i].w > 0.001) {
			float k = max(dot(dir, normalize(flashes[i].xyz)), 0.0);
			war += flash_cols[i].rgb * flashes[i].w * pow(k, max(flash_cols[i].w, 1.0)) * (1.0 - smoothstep(0.0, 0.6, up));
		}
	}
	float spots = 0.0;
	for (int j = 0; j < 4; j++) {
		if (beams[j].w > 0.001) {
			float k = max(dot(dir, normalize(beams[j].xyz)), 0.0);
			spots += beams[j].w * (pow(k, 2200.0) * 1.4 + pow(k, 260.0) * 0.25);
		}
	}
	// the breaks: a thin high veil (its own drift), then the stars and the moon behind everything
	float veil = 0.0;
	if (high_veil > 0.001) {
		vec2 hp = dir.xz / (up + 0.22) * cloud_scale * 2.1 - TIME * wind * 0.6 + vec2(31.0, 17.0);
		veil = smoothstep(0.42, 0.85, bank(vec2(hp.x * 0.24, hp.y * 0.91))) * high_veil * smoothstep(0.03, 0.25, up);
		col = mix(col, cloud_tint * 0.55 + moon_color * (0.012 + 0.09 * pow(md, 10.0)), veil);
	}
	float gap = (1.0 - c) * (1.0 - c);
	float sky_clear = gap * (1.0 - veil * 0.8) * smoothstep(0.06, 0.3, up);
	if (sky_clear > 0.01) {
		vec2 s1 = star_grid(dir, 120.0, 0.03);     // a 5 px cell at 720p: discs of 0.6 to 1.6 px
		vec2 s2 = star_grid(dir, 260.0, 0.012);    // the faint field
		vec3 warm = vec3(1.0, 0.86, 0.72);
		vec3 cold = vec3(0.72, 0.8, 1.0);
		col += (mix(cold, warm, s1.y * s1.y) * s1.x + mix(cold, warm, s2.y * s2.y) * s2.x * 0.6) * 0.9 * star_gain * sky_clear * (1.0 - gl_daylight) * (1.0 - gl_daylight);
	}
	// the moon: a disc with maria where the sky is open, a corona that spreads where cloud covers it
	float ang = acos(clamp(dot(dir, mdir), -1.0, 1.0));
	vec3 mt = normalize(cross(mdir, abs(mdir.y) < 0.9999 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0)));
	vec3 mb = cross(mt, mdir);
	vec2 q = vec2(dot(dir, mt), dot(dir, mb)) / max(moon_size, 0.0001);
	float disc = (1.0 - smoothstep(0.9, 1.0, length(q))) * step(0.0, dot(dir, mdir));
	float lit_side = smoothstep(-0.08, 0.08, q.x * 0.9 + 0.62 * sqrt(max(0.0, 1.0 - q.y * q.y)));   // waning gibbous
	float maria = 0.66 + 0.34 * smoothstep(0.33, 0.67, bank(q * 0.24 + 0.63));
	float limb = 0.75 + 0.25 * sqrt(max(0.0, 1.0 - dot(q, q)));
	lit_side = mix(lit_side, 1.0, sun_k);
	maria = mix(maria, 1.0, sun_k);
	float open = (1.0 - c * 0.93) * (1.0 - veil * 0.5);
	col += moon_color * (0.019 * pow(md, 9.0) + 0.018 * pow(md, 65.0)) * (1.0 - gl_daylight);
	col = mix(col, lit, c * 0.93);
	col += moon_color * disc * lit_side * maria * limb * moon_gain * open;
	float corona = exp(-ang * ang / (moon_size * moon_size * 9.0)) * 0.55 + exp(-ang / (moon_size * 7.0)) * 0.1;
	col += moon_color * corona * (0.18 + 0.5 * c * (1.0 - c * 0.6) + 0.35 * veil) * (1.0 - disc * open);
	// At eye level the observer looks through haze. Fade the small-scale
	// density before the ray reaches the bottom of the projected plane.
	float horizon_detail = smoothstep(0.0, 0.22, up);
	col = mix(horizon, col, horizon_detail);
	col += town * mix(0.86, (0.27 + 1.08 * c) * (0.72 + 0.48 * shade - 0.31 * scud), horizon_detail) * (1.0 - 0.9 * gl_daylight);
	col += war * (0.35 + 0.9 * c);
	col += vec3(0.75, 0.78, 0.85) * spots * (0.25 + 0.75 * c);
	// T-334: from the air (FlightView) the dome under the horizon is the flight fog's haze, not the cloud deck's
	// band smeared below it: past the far country the land fades into exactly this colour
	col = mix(horizon, col, smoothstep(-0.11, 0.04, dir.y));
	col = mix(col, haze_color, ground_haze * (1.0 - smoothstep(-0.06, 0.05, dir.y)));
	col += (fract(52.982 * fract(dot(FRAGCOORD.xy, vec2(0.06711, 0.00584)))) - 0.5) * 0.0009;   // half a display bit: no banding in the near-black
	// The Compatibility renderer applies contrast in display space. Convert
	// our linear winter colors before that step to retain the low cloud detail.
	vec3 radiance = max(col, vec3(0.0)) * exposure;
	if (OUTPUT_IS_SRGB) {
		vec3 encoded = max(1.055 * pow(radiance, vec3(1.0 / 2.4)) - 0.055, vec3(0.0));
		radiance = mix(12.92 * radiance, encoded, step(vec3(0.0031308), radiance));
	}
	ALBEDO = radiance;
}
