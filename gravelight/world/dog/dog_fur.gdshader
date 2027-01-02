shader_type spatial;
// A dog's coat (T-644): shells of his own skin (build_dogs.py), each keeping only the hairs that reach its height.
render_mode cull_back, depth_draw_opaque, specular_schlick_ggx;

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D strands : filter_linear_mipmap, repeat_enable;
uniform float density = 15.0;
uniform vec4 tint : source_color = vec4(1.0);

varying float height;

void vertex() {
	height = UV2.x;
}

void fragment() {
	float hair = texture(strands, UV * density).r;
	if (hair < height * 0.86 + 0.06) {
		discard;
	}
	vec3 c = texture(albedo_map, UV).rgb * tint.rgb;
	ALBEDO = c * mix(0.5, 1.22, height);   // dark at the root, light at the tip
	ROUGHNESS = 0.82;
	SPECULAR = 0.28;
	AO = mix(0.45, 1.0, height);
	AO_LIGHT_AFFECT = 0.4;
	BACKLIGHT = c * 0.25 * height;
}
