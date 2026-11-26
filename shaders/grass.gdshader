shader_type spatial;
// Grass tufts (vertex-coloured blades), swaying a little in the wind, lit as if they were the ground.
render_mode cull_disabled, diffuse_lambert, specular_disabled;
varying vec3 col;

void vertex() {
	col = COLOR.rgb;
	vec3 o = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	VERTEX.x += sin(TIME * 1.6 + o.x * 0.7 + o.z * 0.4) * 0.35 * VERTEX.y * VERTEX.y * 4.0;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	ALBEDO = col;
	ROUGHNESS = 1.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);   // both sides lit like the ground
}
