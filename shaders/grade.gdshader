shader_type canvas_item;
// The camera look, applied over the battlefield (not the sidebar): a muted, slightly warm "war film" grade,
// haze toward the top of the screen and soft focus at the top and bottom edges so the flat map reads as
// a camera looking down at a slant, a vignette and a little film grain.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float saturation = 0.85;
uniform float contrast = 1.08;
uniform float vignette = 0.35;
uniform float haze = 0.04;
uniform float blur_px = 1.2;
uniform float grain = 0.022;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 c = texture(screen_tex, uv).rgb;
	// soft focus at the top and bottom
	float b = smoothstep(0.55, 1.0, abs(uv.y - 0.52) * 2.0) * blur_px;
	if (b > 0.05) {
		vec2 px = SCREEN_PIXEL_SIZE * b;
		vec3 acc = c;
		acc += texture(screen_tex, uv + vec2(px.x, 0.0)).rgb;
		acc += texture(screen_tex, uv - vec2(px.x, 0.0)).rgb;
		acc += texture(screen_tex, uv + vec2(0.0, px.y)).rgb;
		acc += texture(screen_tex, uv - vec2(0.0, px.y)).rgb;
		acc += texture(screen_tex, uv + px * 0.7).rgb;
		acc += texture(screen_tex, uv - px * 0.7).rgb;
		acc += texture(screen_tex, uv + vec2(px.x, -px.y) * 0.7).rgb;
		acc += texture(screen_tex, uv + vec2(-px.x, px.y) * 0.7).rgb;
		c = acc / 9.0;
	}
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, saturation);
	c = (c - 0.5) * contrast + 0.5;
	// split tone: cool olive shadows, warm dusty highlights
	c += mix(vec3(-0.012, 0.0, 0.015), vec3(0.035, 0.018, -0.025), smoothstep(0.1, 0.8, l));
	// distance haze at the top of the screen
	float hz = pow(1.0 - uv.y, 2.0) * haze;
	c = mix(c, vec3(0.62, 0.62, 0.58), hz);
	// vignette
	vec2 d = uv - 0.5;
	d.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	c *= 1.0 - smoothstep(0.35, 1.05, length(d) / 0.9) * vignette;
	c += (hash(floor(uv / SCREEN_PIXEL_SIZE) + fract(TIME) * 61.0) - 0.5) * grain;
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
