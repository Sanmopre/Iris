shader_type canvas_item;
// Image of an ig_interface view on screen, with the sensor modes of SensorView applied as an image effect
// (not a sensor simulation: the visible image is turned into what the sensor shows).
//   0 = visible / EO (unchanged, gain and level still apply)
//   1 = NVG: intensified green image, noise
//   2 = IR (white hot) from the visible luminance
//   3 = SAR: grey image
//   4 = blank

uniform int mode = 0;
uniform float gain = 1.0;   // contrast multiplier
uniform float level = 0.0;  // brightness offset
uniform float noise = 0.0;  // NVG grain
uniform float time = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float lum = dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
	vec3 rgb = c.rgb;
	if (mode == 1) {
		float n = (hash(UV * 997.0 + fract(time) * 31.0) - 0.5) * noise;
		float v = clamp(sqrt(max(lum, 0.0)) * gain + level + n, 0.0, 1.0);
		rgb = vec3(0.35, 1.0, 0.45) * v;
	} else if (mode == 2 || mode == 3) {
		rgb = vec3(clamp(lum * gain + level, 0.0, 1.0));
	} else if (mode == 4) {
		rgb = vec3(0.0);
	} else {
		rgb = clamp(rgb * gain + level, 0.0, 1.0);
	}
	COLOR = vec4(rgb, 1.0);
}
