shader_type canvas_item;
// Darkness over the field with bright places in it (timed_cards.gd). All lengths are in units of the arena view.
uniform vec4 field = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 spots[4];
uniform float dark = 0.0;

void fragment() {
	vec2 at = field.xy + UV * field.zw;
	float shade = 1.0;
	for (int i = 0; i < 4; i++) {
		if (spots[i].z > 0.0) {
			shade = min(shade, smoothstep(0.45, 1.0, distance(at, spots[i].xy) / spots[i].z));
		}
	}
	COLOR = vec4(0.024, 0.055, 0.078, dark * shade);
}
