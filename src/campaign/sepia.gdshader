shader_type canvas_item;
// A faint sepia wash over the map (drawn under the HUD).
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float amount = 0.22;

void fragment() {
	vec3 c = texture(screen, SCREEN_UV).rgb;
	vec3 sep = vec3(dot(c, vec3(0.393, 0.769, 0.189)), dot(c, vec3(0.349, 0.686, 0.168)), dot(c, vec3(0.272, 0.534, 0.131)));
	COLOR = vec4(mix(c, min(sep, vec3(1.0)), amount), 1.0);
}
