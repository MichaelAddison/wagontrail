shader_type sky;
// A painted sky: broad flat gradients, a big soft sun and banded clouds.

uniform vec3 top : source_color = vec3(0.2, 0.4, 0.7);
uniform vec3 middle : source_color = vec3(0.6, 0.6, 0.7);
uniform vec3 horizon : source_color = vec3(0.95, 0.75, 0.55);
uniform vec3 sun_color : source_color = vec3(1.0, 0.8, 0.5);
uniform vec3 sun_dir = vec3(0.0, 0.3, -1.0);
uniform float stars = 0.0;
uniform float cover = 0.35;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	return noise(p) * 0.55 + noise(p * 2.1 + 7.0) * 0.28 + noise(p * 4.3 + 3.0) * 0.17;
}

void sky() {
	float h = max(EYEDIR.y, 0.0);
	vec3 c = mix(horizon, middle, smoothstep(0.0, 0.22, h));
	c = mix(c, top, smoothstep(0.12, 0.7, h));
	float s = max(dot(EYEDIR, normalize(sun_dir)), 0.0);
	float day = smoothstep(-0.12, 0.05, sun_dir.y);
	c += sun_color * (pow(s, 6.0) * 0.16 + pow(s, 48.0) * 0.3) * day;
	c = mix(c, sun_color * 1.7, smoothstep(0.9988, 0.9992, s) * day);
	if (EYEDIR.y > 0.015) {
		vec2 uv = EYEDIR.xz / (EYEDIR.y + 0.14);
		vec2 cell = floor(EYEDIR.xz / (EYEDIR.y + 0.4) * 160.0);
		c += step(0.9965, hash(cell)) * stars * smoothstep(0.05, 0.4, h) * 0.9;
		float n = fbm(uv * vec2(0.55, 1.5) + vec2(TIME * 0.004, 0.0));
		// Two hard-edged layers read as cut paper rather than vapour.
		float edge = 1.0 - cover;
		float back = smoothstep(edge, edge + 0.03, n) * smoothstep(0.015, 0.1, h);
		float front = smoothstep(edge + 0.1, edge + 0.13, n) * smoothstep(0.015, 0.1, h);
		vec3 lit = mix(horizon, sun_color, 0.35 + 0.4 * s * day);
		c = mix(c, mix(c, lit, 0.45), back);
		c = mix(c, mix(middle, lit, 0.75), front * 0.7);
	}
	COLOR = c;
}
