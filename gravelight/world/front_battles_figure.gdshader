shader_type spatial;
render_mode world_vertex_coords, specular_disabled;
// The people of a far battle (FrontBattleFigures): one MultiMesh for each pose, every pose holding every figure.
// INSTANCE_CUSTOM is the cards' own (front_battles.gdshader): the integer part of x is the motion, its fraction
// staggers the figure, yzw is the travel in world space. A figure is drawn in the pose its stride has reached and
// folded to nothing in the others.
// Vertex colour alpha 1 takes the cast's colour atlas, 0 the vertex colour alone (the rifle).
uniform float clock;
uniform float cycle_s;
uniform float break_at;
uniform float reset_at;
uniform float stride_s;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
instance uniform float offset;
// 0..3: the quarter of the stride this mesh is; 9: the firing stance, shown while the line holds; below 0: always.
instance uniform float frame = -1.0;


void vertex() {
	float t = clock + offset;
	float mode = floor(INSTANCE_CUSTOM.x);
	float f = fract(INSTANCE_CUSTOM.x);
	vec3 v = INSTANCE_CUSTOM.yzw;
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 local_offset = VERTEX - center;
	float p = fract(t / cycle_s);
	float scale = 1.;
	float moving = 1.;
	if (mode == 1. || mode == 2.) {
		float advance = mode == 1. ? smoothstep(0., reset_at, p) : smoothstep(break_at, reset_at, p);
		moving = mode == 1. ? 1. : step(.0005, advance);
		VERTEX += v * advance;
		scale = smoothstep(0., .04, p) * (1. - smoothstep(reset_at, 1., p));
	}
	if (frame >= 0.) {
		float now = floor(fract(t / (stride_s * 2.) + f * 7.31) * 4.);
		scale *= frame > 8.5 ? 1. - moving : moving * (1. - step(.5, abs(now - frame)));
	}
	VERTEX += (scale - 1.) * local_offset;
}


void fragment() {
	vec3 cloth = texture(albedo_tex, UV).rgb;
	ALBEDO = mix(COLOR.rgb, cloth * COLOR.rgb, COLOR.a);
	ROUGHNESS = 1.;
}
