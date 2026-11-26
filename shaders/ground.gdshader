shader_type spatial;
// The battlefield ground: the baked map colours (grass, road, fields, mud, craters) with fine grit on top,
// fading into plain rolling country beyond the map edge.
render_mode diffuse_lambert, specular_disabled;
#include "res://shaders/noise.gdshaderinc"

uniform sampler2D base_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D detail_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec2 map_size = vec2(48.0, 48.0);
uniform vec3 outside_a : source_color = vec3(0.62, 0.56, 0.38);
uniform vec3 outside_b : source_color = vec3(0.45, 0.45, 0.28);
varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = wp.xz / map_size;
	vec3 c = texture(base_tex, clamp(uv, vec2(0.001), vec2(0.999))).rgb;
	float n = fbm(vec3(wp.x * 0.15, 0.0, wp.z * 0.15));
	vec3 outside = mix(outside_a, outside_b, smoothstep(0.35, 0.7, n));
	float e = min(min(wp.x, map_size.x - wp.x), min(wp.z, map_size.y - wp.z));
	c = mix(outside, c, smoothstep(-4.0, 1.0, e));
	vec4 d = texture(detail_tex, wp.xz * 0.45);
	c = mix(c, d.rgb, d.a * 0.9);
	c *= 0.86 + 0.28 * fbm(vec3(wp.x * 1.7, 3.0, wp.z * 1.7));
	ALBEDO = c;
	ROUGHNESS = 1.0;
}
