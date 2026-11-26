shader_type spatial;
// Tree canopies: lumpy spheres (pushed in and out by noise), darker underneath and inside, sunlit on top.
render_mode diffuse_lambert, specular_disabled;
#include "res://shaders/noise.gdshaderinc"

uniform vec3 leaf_a : source_color = vec3(0.30, 0.36, 0.16);
uniform vec3 leaf_b : source_color = vec3(0.46, 0.45, 0.20);
uniform float lump = 0.22;
varying vec3 wp;
varying float up;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float n = fbm(w * 3.0);
	VERTEX += NORMAL * (n - 0.5) * lump * 2.0;
	wp = w;
	up = NORMAL.y;
}

void fragment() {
	float n = fbm(wp * 9.0);
	vec3 c = mix(leaf_a, leaf_b, smoothstep(0.3, 0.75, fbm(wp * 1.3)));
	c *= 0.6 + 0.6 * n;
	c *= mix(0.55, 1.05, smoothstep(-0.6, 0.7, up));
	ALBEDO = c;
	ROUGHNESS = 1.0;
	BACKLIGHT = c * 0.3;
}
