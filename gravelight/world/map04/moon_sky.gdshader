// The Moon's sky (U09 s5, T-149): black, with hard unblinking stars (no air to twinkle through), a faint band of the
// galaxy, and the Sun as a hard white disc with a small glare where the first directional light (the "Moon" node,
// which on Mondlicht is the Sun) comes from. Procedural, so it costs no texture and reads the same on the web.
shader_type sky;

uniform float star_density : hint_range(0.0, 1.0) = 0.03;
uniform float star_scale = 220.0;
uniform float star_gain = 3.4;
uniform vec3 band_axis = vec3(0.35, 0.25, 0.9);
uniform vec4 band_color : source_color = vec4(0.52, 0.5, 0.62, 1.0);
uniform float band_gain = 0.13;
uniform float sun_size = 0.99972;      // cos of the disc's angular radius
uniform float sun_gain = 14.0;
uniform float glare_gain = 0.18;

// (integer mixing: the fract trick repeated itself along the axes and drew blocks in the galaxy)
vec3 hash33(vec3 p) {
	uvec3 q = uvec3(ivec3(floor(p)) + ivec3(4096));
	q = q * 1664525u + 1013904223u;
	q.x += q.y * q.z;
	q.y += q.z * q.x;
	q.z += q.x * q.y;
	q ^= q >> 16u;
	q.x += q.y * q.z;
	q.y += q.z * q.x;
	q.z += q.x * q.y;
	return vec3(q & uvec3(0xffffu)) / 65535.0;
}

float stars(vec3 dir, float scale, float density) {
	vec3 p = dir * scale;
	vec3 cell = floor(p);
	vec3 f = fract(p);
	vec3 h = hash33(cell);
	if (h.x > density) {
		return 0.0;
	}
	vec3 c = 0.25 + h * 0.5;
	float d = length(f - c);
	float size = 0.09 + h.y * h.y * 0.16;
	return smoothstep(size, 0.0, d) * (0.35 + h.z * 0.65);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash33(i).x, hash33(i + vec3(1, 0, 0)).x, f.x), mix(hash33(i + vec3(0, 1, 0)).x, hash33(i + vec3(1, 1, 0)).x, f.x), f.y);
	float b = mix(mix(hash33(i + vec3(0, 0, 1)).x, hash33(i + vec3(1, 0, 1)).x, f.x), mix(hash33(i + vec3(0, 1, 1)).x, hash33(i + vec3(1, 1, 1)).x, f.x), f.y);
	return mix(a, b, f.z);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col = vec3(0.0);
	if (!AT_CUBEMAP_PASS) {
		// (T-617) the galaxy: a glowing band with dust lanes in it, and far more stars along it
		float off = dot(d, normalize(band_axis));
		float band = exp(-off * off * 26.0);
		float cloud = vnoise(d * 5.0) * 0.55 + vnoise(d * 13.0) * 0.3 + vnoise(d * 31.0) * 0.15;
		float lane = 0.25 + 0.75 * smoothstep(0.3, 0.74, vnoise(d * 8.0 + 4.0) * 0.6 + vnoise(d * 21.0) * 0.4 + abs(off) * 1.6);
		col += band_color.rgb * band * (0.25 + cloud) * lane * band_gain;
		float s = stars(d, star_scale, star_density) + stars(d, star_scale * 2.3, star_density * (1.3 + 5.0 * band)) * 0.5;
		s += stars(d, 90.0, 0.012) * 2.2;
		vec3 tintc = mix(vec3(0.72, 0.82, 1.0), vec3(1.0, 0.86, 0.7), hash33(floor(d * star_scale)).y);
		col += tintc * s * star_gain;
	}
	if (LIGHT0_ENABLED) {
		float c = dot(d, LIGHT0_DIRECTION);
		col += LIGHT0_COLOR * smoothstep(sun_size - 0.00015, sun_size, c) * sun_gain;
		col += LIGHT0_COLOR * (pow(max(c, 0.0), 900.0) * glare_gain + pow(max(c, 0.0), 60.0) * 0.02);
	}
	COLOR = col;
}
