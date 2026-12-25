shader_type spatial;
render_mode world_vertex_coords, specular_disabled;
// Integer channel selects the motion, fractional channel staggers instances.
// YZW describes the travel in world space, including the change in ground height.
uniform float clock;
uniform float cycle_s;
uniform float break_at;
uniform float reset_at;
uniform float shot_s;
uniform float flash_s;
uniform float burst_s;
uniform float tracer_s;
uniform float smoke_s;
uniform float flak_s;
uniform float stride_s;
uniform float mortar_s;
uniform float mortar_m;
uniform float flare_s;
uniform float sweep_s;
uniform float fall_every;
uniform float ceiling_m;
instance uniform float offset;
varying float hot;
varying flat float card;
varying flat float noise_phase;


void vertex() {
	float t = clock + offset;
	float mode = floor(INSTANCE_CUSTOM.x);
	float f = fract(INSTANCE_CUSTOM.x);
	vec3 v = INSTANCE_CUSTOM.yzw;
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 local_offset = VERTEX - center;
	float p = fract(t / cycle_s);
	float volley = mod(t + f * burst_s, burst_s);
	float scale = 1.;
	hot = 0.;
	card = 0.;
	noise_phase = f;
	// Only the forward face of the unit cube survives for cloud sprites.
	// Reuse the same draw as the opaque scenery, with no alpha sort.
	if (mode == 3. || mode == 5. || mode == 6. || mode == 7. || mode == 9. || mode == 12.) {
		card = mode;
		vec3 facing = normalize(MODEL_MATRIX[2].xyz);
		float keep = step(.95, dot(NORMAL, facing));
		vec2 size = vec2(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz));
		local_offset = mat3(INV_VIEW_MATRIX) * vec3((UV - .5) * vec2(1., -1.) * size * keep, 0.);
		VERTEX = center + local_offset;
		NORMAL = INV_VIEW_MATRIX[2].xyz;
	}
	if (mode == 1. || mode == 2.) {
		float advance = mode == 1. ? smoothstep(0., reset_at, p) : smoothstep(break_at, reset_at, p);
		VERTEX += v * advance;
		VERTEX.y += abs(sin(3.141593 * (t / stride_s + f))) * .11 * (mode == 1. ? 1. : advance);
		scale = smoothstep(0., .04, p) * (1. - smoothstep(reset_at, 1., p));
	} else if (mode == 3.) {
		scale = 1. - smoothstep(0., flash_s, mod(t, shot_s));
		hot = 10.;
	} else if (mode == 4.) {
		scale = p < break_at ? 1. - step(tracer_s, volley) : 0.;
		VERTEX += v * min(volley / tracer_s, 1.);
		hot = 6.;
	} else if (mode == 5.) {
		float age = fract(t / smoke_s + f);
		VERTEX += age * v;
		scale = (1. + 2. * age) * (1. - smoothstep(.65, 1., age));
	} else if (mode == 6.) {
		scale = .85 + .25 * sin(6.283185 * (t / flash_s + f));
		hot = 4.;
	} else if (mode == 7.) {
		float age = fract(t / flak_s + f);
		hot = 8. * (1. - smoothstep(0., flash_s / flak_s, age));
		scale = sin(age * 3.141593);
		VERTEX += v * age;
	} else if (mode == 8.) {
		float age = fract(t / mortar_s + f);
		VERTEX += v * age;
		VERTEX.y += mortar_m * 4. * age * (1. - age);
		hot = 4.;
	} else if (mode == 9.) {
		float age = fract(t / flare_s);
		VERTEX += v * (1. - pow(2. * age - 1., 2.));
		hot = 8.;
	} else if (mode == 10.) {
		VERTEX += v * (p - .5);
		if (mod(floor(t / cycle_s), fall_every) == 0.) {
			VERTEX.y -= ceiling_m * smoothstep(.44, .9, p);
			scale = 1. - smoothstep(.8, .9, p);
		}
	} else if (mode == 11.) {
		VERTEX.x += sin(6.283185 * t / sweep_s) * (VERTEX.y - center.y + v.y * .5) * .6;
		hot = .65;
	} else if (mode == 12.) {
		scale = 1. - smoothstep(0., flash_s, volley);
		scale *= 1. - step(break_at, p);
		hot = 7.;
	}
	VERTEX += (scale - 1.) * local_offset;
}

void fragment() {
	float light = 1.;
	if (card > 0.) {
		vec2 uv = UV * 2. - 1.;
		float angle = atan(uv.y, uv.x + .0001);
		float lobes = sin(angle * 5. + noise_phase * 23.) * .09 + cos(angle * 9.) * .06;
		float radius = length(uv) + lobes;
		if (card == 6.) {
			radius += uv.y * .17;
		}
		float alpha = 1. - smoothstep(.36, .96, radius);
		// Interleaved gradient noise keeps the soft rim in the depth pass.
		float threshold = fract(52.982 * fract(dot(FRAGCOORD.xy, vec2(.06711,.00584))));
		if (alpha <= threshold) { discard; }
		light = mix(.55, 1.3, alpha);
	}
	ALBEDO = COLOR.rgb * light;
	ROUGHNESS = 1.;
	EMISSION = COLOR.rgb * hot * light;
}
