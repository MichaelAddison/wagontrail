shader_type spatial;
// Flat-faceted ground. Vertex colour is the soil or grass; steep faces turn to
// rock and high ground to snow. COLOR.a marks the road, which stays dirt.
render_mode cull_disabled, specular_disabled;

uniform vec3 rock : source_color = vec3(0.6, 0.45, 0.35);
uniform float snow_line = 3150.0;

varying float elevation;

void vertex() {
	elevation = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	n *= sign(dot(n, VIEW));
	NORMAL = n;
	float up = abs((INV_VIEW_MATRIX * vec4(n, 0.0)).y);
	float steep = smoothstep(0.08, 0.3, 1.0 - up) * COLOR.a;
	vec3 c = mix(COLOR.rgb, rock, steep);
	ALBEDO = mix(c, vec3(0.86, 0.88, 0.95), smoothstep(-120.0, 120.0, elevation - snow_line) * (1.0 - steep * 0.6));
	ROUGHNESS = 1.0;
}
