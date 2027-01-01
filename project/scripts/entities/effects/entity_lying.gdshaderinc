// Snow, water and dust on an aircraft, a ship or an external vehicle: where they lie. The layer that shows them (entity_weather.gdshader)
// and the infrared twin of what they lie on (IRTwinShader, the `lying` of an entity's ir_signature) share it.
// EntityWeatherLooks sets the instance value.

instance uniform vec4 lying : instance_index(8) = vec4(0.0); // wet 0..1, rain now 0..1, dust 0..1, snow (m)
#ifndef GROUND_WEATHER_NOISE
#define GROUND_WEATHER_NOISE
global uniform sampler3D ground_weather_noise : filter_linear, repeat_enable;
#endif

// A place on the entity in metres, which goes with it
vec3 entity_rest(vec3 vertex, mat4 model) {
	return vertex * vec3(length(model[0].xyz), length(model[1].xyz), length(model[2].xyz));
}

// Onto the snow, and `least` metres out of what it lies on
void entity_lift(inout vec3 vertex, vec3 normal, mat4 model, float least) {
	vec3 n = normalize(mat3(model) * normal);
	float top = smoothstep(0.5, 0.85, n.y);
	vertex += inverse(mat3(model)) * mix(n, vec3(0.0, 1.0, 0.0), top) * (least + max(lying.w - 0.006, 0.0) * top);
}

// pixel: size of a pixel there (m)
vec4 entity_fine(vec3 rest, float pixel) {
	return mix(textureLod(ground_weather_noise, rest / 0.9, 0.0), vec4(0.5), smoothstep(0.02, 0.12, pixel));
}

float entity_grain(vec3 rest, vec4 fine) {
	return textureLod(ground_weather_noise, rest / 7.0, 0.0).r * 0.5 + fine.g * 0.5;
}

// n: the normal in the world
float entity_dust(vec3 n, float grain) {
	return clamp(lying.z * (0.25 + 0.5 * smoothstep(-0.2, 0.8, n.y)) * (0.3 + 1.4 * grain), 0.0, 0.8);
}

float entity_wet(vec3 n, float dust) {
	return lying.x * (1.0 - 0.5 * dust) * smoothstep(-0.75, 0.0, n.y);
}

float entity_snow(vec3 n, float grain, vec4 fine) {
	float lies = smoothstep(0.5, 0.82, n.y + (fine.r - 0.5) * 0.25);
	return smoothstep(0.0, 0.25, lying.w * lies / 0.012 - grain * 0.9);
}

// --- For the infrared twin

#define IR_LYING

float ir_lying_lift(inout vec3 vertex, vec3 normal, inout vec3 rest, vec2 uv2, mat4 model) {
	rest = entity_rest(rest, model);
	entity_lift(vertex, normal, model, 0.0);
	return 0.0;
}

// x: film of water, y: dust, z: how much of that is mud, w: snow; 0..1
vec4 ir_lying(vec3 rest, vec3 rest_normal, float up, vec3 n) {
	vec4 fine = entity_fine(rest, length(fwidth(rest)));
	float grain = entity_grain(rest, fine);
	float dust = entity_dust(n, grain);
	return vec4(entity_wet(n, dust), dust, 0.0, entity_snow(n, grain, fine));
}
