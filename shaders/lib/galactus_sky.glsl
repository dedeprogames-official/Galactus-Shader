// =====================================================================
//  GALACTUS - sky: solar eclipses, realistic moon, aurora and cirrus clouds.
//  every effect here can be turned off in the "Galactus" settings menu.
// =====================================================================

#ifndef GALACTUS_SKY_GLSL
#define GALACTUS_SKY_GLSL

// day count and time of day, as floats. defined in shaders.properties (copies of worldDay and worldTime).
uniform float galactusDay;
uniform float galactusTime;
// 1.0 in biomes where it snows. defined in shaders.properties.
uniform float galactusColdBiome;

float galactusSkyHash(float n){
	return fract(sin(n * 12.9898 + 4.1414) * 43758.5453);
}

//////////////////////////////////////////////////////////////////////
// ----- SOLAR ECLIPSES -----
// on some days the moon passes in front of the sun around noon.
// the offsets are angles on the sky, in radians.
//////////////////////////////////////////////////////////////////////

const float galactusSunRadius = 0.022;
const float galactusEclipseMoonRadius = 0.025;

// x = offset along the sun's path, y = offset across it, z = 1.0 if there is an eclipse today.
vec3 galactusEclipseOffset(){
	#ifdef GALACTUS_ECLIPSES
		if(galactusSkyHash(galactusDay) > 1.0 / float(ECLIPSE_FREQUENCY)) return vec3(10.0, 10.0, 0.0);

		// the moon crosses the sun around noon (time 6000), over about three minutes.
		float x = (galactusTime - 6000.0) / 1200.0 * 0.03;
		// how close to the middle it passes. close passes are total eclipses, the others are partial.
		float y = (galactusSkyHash(galactusDay + 31.7) - 0.5) * 0.016;

		return vec3(x, y, 1.0);
	#else
		return vec3(10.0, 10.0, 0.0);
	#endif
}

// how much of the sun the moon covers (0.0 - 1.0).
float galactusEclipseCoverage(){
	vec3 offset = galactusEclipseOffset();
	if(offset.z < 0.5) return 0.0;

	float d = length(offset.xy);
	return clamp(1.0 - (d - (galactusEclipseMoonRadius - galactusSunRadius)) / (2.0 * galactusSunRadius), 0.0, 1.0);
}

// how much sunlight gets through. a total eclipse leaves only a little light from the corona.
float galactusSunVisibility(){
	float coverage = galactusEclipseCoverage();
	return 1.0 - 0.997 * coverage * coverage * (3.0 - 2.0 * coverage);
}

// the directions along and across the sun's path, used to place the moon during an eclipse.
void galactusSunPathBasis(vec3 sunDir, out vec3 along, out vec3 across){
	along = normalize(cross(sunDir, vec3(0.0, 0.0, 1.0)));
	across = normalize(cross(along, sunDir));
}

// hides the sun behind the moon during an eclipse, and adds the glowing corona around it.
// sunLight is the (already dimmed) sunlight color.
vec3 galactusEclipseSun(vec3 sunDisc, vec3 viewDir, vec3 sunDir, vec3 sunLight){
	vec3 offset = galactusEclipseOffset();
	if(offset.z < 0.5) return sunDisc;

	vec3 along, across;
	galactusSunPathBasis(sunDir, along, across);
	vec3 moonDir = normalize(sunDir + along * offset.x + across * offset.y);

	// for small angles, the distance between two directions is about the angle between them.
	float moonDistance = length(viewDir - moonDir);
	float moonMask = 1.0 - smoothstep(galactusEclipseMoonRadius * 0.96, galactusEclipseMoonRadius, moonDistance);
	sunDisc *= 1.0 - moonMask;

	// the corona only shows when the sun is (almost) fully covered.
	float coverage = galactusEclipseCoverage();
	float sunDistance = length(viewDir - sunDir);
	float aboveLimb = max(sunDistance - galactusSunRadius, 0.0);
	float corona = (exp(-aboveLimb / 0.006) + 0.35 * exp(-aboveLimb / 0.03)) * (1.0 - moonMask) * smoothstep(0.9, 1.0, coverage);

	return sunDisc + sunLight / max(galactusSunVisibility(), 0.003) * corona;
}

//////////////////////////////////////////////////////////////////////
// ----- REALISTIC MOON -----
// a lit sphere with dark seas and craters. the lit part follows the moon phase.
//////////////////////////////////////////////////////////////////////

float galactusCraterHeight(vec2 p){
	float height = 0.0;

	for(int scale = 0; scale < 2; scale++){
		float cellsPer = scale == 0 ? 2.2 : 6.0;
		vec2 q = p * cellsPer + float(scale) * 17.0;
		vec2 cell = floor(q);

		for(int x = -1; x <= 1; x++){
		for(int y = -1; y <= 1; y++){
			vec2 id = cell + vec2(x, y);
			float h1 = galactusSkyHash(id.x * 57.0 + id.y * 113.0 + float(scale) * 7.0);
			float chance = scale == 0 ? 0.3 : 0.22;
			if(h1 > chance) continue;

			float h2 = galactusSkyHash(id.x * 31.0 + id.y * 71.0 + 3.0);
			float h3 = galactusSkyHash(id.x * 13.0 + id.y * 97.0 + 11.0);
			vec2 center = id + 0.2 + 0.6 * vec2(h2, h3);
			float radius = 0.12 + 0.33 * pow(h1 / chance, 2.0);

			float r = length(q - center) / radius;
			// a bowl in the middle, with a raised rim around it.
			float bowl = -max(1.0 - r * r, 0.0);
			float rim = exp(-(r - 1.0) * (r - 1.0) * 12.0) * 0.35;
			height += (bowl + rim) * radius / cellsPer;
		}
		}
	}
	return height;
}

vec3 galactusDrawMoon(vec3 viewDir, vec3 moonDir, vec3 color, inout vec3 occludeStars, sampler2D noiseTexture){
	float facing = dot(viewDir, moonDir);
	if(facing <= 0.0) return vec3(0.0);

	float radius = 0.03 * GALACTUS_MOON_SIZE;

	// a flat frame on the sky around the moon.
	vec3 along = normalize(cross(moonDir, vec3(0.0, 0.0, 1.0)));
	vec3 up = cross(along, moonDir);
	vec3 rel = viewDir / facing - moonDir;
	vec2 uv = vec2(dot(rel, along), dot(rel, up)) / radius;
	float r2 = dot(uv, uv);

	// soft glow around the moon.
	float glow = exp(-max(sqrt(r2) - 1.0, 0.0) * 3.0) * 0.015;
	if(r2 >= 1.0) return color * glow;

	occludeStars *= 0.0;

	// dark seas (maria) and craters.
	float maria = smoothstep(0.4, 0.55, texture2D(noiseTexture, uv * 0.045 + vec2(0.37, 0.61)).b);
	vec2 e = vec2(0.01, 0.0);
	float h0 = galactusCraterHeight(uv);
	vec2 slope = vec2(galactusCraterHeight(uv + e.xy) - h0, galactusCraterHeight(uv + e.yx) - h0) / e.x;

	float z = sqrt(1.0 - r2);
	vec3 normal = normalize(vec3(uv, z) - vec3(slope * 0.4, 0.0) * z);

	// light comes from the side for crescent and half moons, and from the front at full moon.
	float phaseAngle = float(moonPhase) * 0.7853982;
	vec3 lightDir = normalize(vec3(sin(phaseAngle), 0.1, cos(phaseAngle)));

	// lunar soil looks flat when lit from the front (lommel-seeliger shading).
	float cosI = max(dot(normal, lightDir), 0.0);
	float cosE = max(normal.z, 0.001);
	float shade = 2.0 * cosI / (cosI + cosE);

	float albedo = mix(1.0, 0.4, maria) * (1.0 + h0 * 0.5);
	float earthshine = 0.012;

	float edge = 1.0 - smoothstep(0.96, 1.0, r2);
	return color * (albedo * (shade + earthshine) * 7.0 * edge + glow);
}

//////////////////////////////////////////////////////////////////////
// ----- AURORA -----
// curtains of green and purple light, high above the clouds.
//////////////////////////////////////////////////////////////////////

// is there an aurora tonight? some nights have one, and with "only in cold places" it needs a snowy biome.
float galactusAuroraAmount(){
	float tonight = galactusSkyHash(galactusDay + 91.3) < float(AURORA_CHANCE) / 100.0 ? 1.0 : 0.0;

	#ifdef AURORA_ONLY_COLD
		tonight *= galactusColdBiome;
	#endif

	return tonight;
}

vec3 galactusAurora(vec3 viewDir, float time, float dither, sampler2D noiseTexture){
	if(viewDir.y < 0.01) return vec3(0.0);

	vec3 color = vec3(0.0);
	const int layers = 20;

	for(int i = 0; i < layers; i++){
		float layer = (float(i) + dither) / float(layers);

		// each layer is a flat sheet a bit higher than the last one. stacked, they make tall curtains.
		vec2 p = viewDir.xz / (viewDir.y + 0.04) * (1.0 + layer * 0.9);

		vec2 drift = vec2(time * 0.004, time * 0.0015);
		float warp = texture2D(noiseTexture, p * 0.03 + drift).b;
		float band = texture2D(noiseTexture, vec2(p.x * 0.012 + warp * 0.12, p.y * 0.09 + warp * 0.5) + drift * 0.5).b;

		// thin bright folds of light.
		band = smoothstep(0.66, 0.82, band) * (1.0 - smoothstep(0.82, 0.95, band) * 0.5);

		// green near the bottom of the curtain, purple and red at the top.
		vec3 tint = mix(vec3(0.15, 1.0, 0.45), vec3(0.65, 0.2, 1.0), smoothstep(0.35, 1.0, layer));
		color += tint * band * exp(-layer * 2.5);
	}

	float horizonFade = smoothstep(0.01, 0.15, viewDir.y);
	return color / float(layers) * horizonFade * 6.0;
}

//////////////////////////////////////////////////////////////////////
// ----- CIRRUS CLOUDS -----
// thin streaky clouds high in the sky.
//////////////////////////////////////////////////////////////////////

float galactusCirrusDensity(vec2 worldXZ, float movement, sampler2D noiseTexture){
	// long streaks, stretched along the wind.
	vec2 p = worldXZ + vec2(movement * 3.0, movement * 0.8);
	float coverage = texture2D(noiseTexture, p / 60000.0).b;
	float streaks = texture2D(noiseTexture, vec2(p.x / 14000.0, p.y / 1400.0)).b;
	float fibers = texture2D(noiseTexture, vec2(p.x / 7000.0, p.y / 260.0)).b;

	float shape = smoothstep(0.45, 0.75, coverage) * smoothstep(0.4, 0.85, streaks * 0.85 + fibers * 0.25);
	return shape * CIRRUS_AMOUNT;
}

#endif
