shader_type spatial;
// Weathered surfaces for structures and rocks: blotchy colour, rain streaks down walls, dirt splashed up
// from the ground, and scorch when damaged.
render_mode diffuse_lambert;
#include "res://shaders/noise.gdshaderinc"

uniform vec3 base : source_color = vec3(0.6, 0.58, 0.54);
uniform float grime = 0.6;
uniform float damage = 0.0;
uniform float ground_y = 0.0;
uniform float scale = 3.0;
uniform float rough = 0.9;
uniform float metal = 0.0;
uniform float ribs = 0.0;          // corrugated sheet: stripes per unit along x and z
varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float n = fbm(wp * scale);
	vec3 c = base * (0.8 + 0.35 * n);
	float wall = 1.0 - abs(wn.y);
	float streak = vnoise(vec3(wp.x * 18.0, wp.y * 1.2, wp.z * 18.0));
	c *= 1.0 - grime * 0.3 * smoothstep(0.55, 1.0, streak) * wall;
	float hgt = wp.y - ground_y;
	c = mix(c, vec3(0.33, 0.27, 0.19), grime * 0.75 * (1.0 - smoothstep(0.0, 0.3, hgt + (n - 0.5) * 0.15)));
	c = mix(c, vec3(0.08, 0.07, 0.06), damage * smoothstep(0.45, 0.75, fbm(wp * 2.2 + 7.0)));
	if (ribs > 0.0) {
		float r = sin((wp.x + wp.z) * ribs * 6.2832);
		c *= 0.9 + 0.1 * r;
	}
	ALBEDO = c;
	ROUGHNESS = rough;
	METALLIC = metal;
}
