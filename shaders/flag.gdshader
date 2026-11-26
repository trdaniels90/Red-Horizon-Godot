shader_type spatial;
// A cloth flag waving from its pole (the pole is at UV x = 0): team colour with a pale roundel.
render_mode cull_disabled, diffuse_lambert, specular_disabled;
uniform vec3 team : source_color = vec3(0.3, 0.4, 0.7);
uniform float phase = 0.0;

void vertex() {
	float u = UV.x;
	VERTEX.z += sin(TIME * 5.0 + phase - u * 5.0) * 0.06 * u;
	VERTEX.y += sin(TIME * 3.0 + phase - u * 3.0) * 0.015 * u;
}

void fragment() {
	vec3 c = team;
	float d = length((UV - vec2(0.45, 0.5)) * vec2(1.6, 1.0));
	c = mix(vec3(0.85, 0.83, 0.75), c, smoothstep(0.2, 0.23, d));
	c *= 0.85 + 0.15 * sin(UV.x * 18.0 + TIME * 5.0 + phase);
	ALBEDO = c;
	ROUGHNESS = 1.0;
}
