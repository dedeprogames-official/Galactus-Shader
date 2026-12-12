// =====================================================================
//  GALACTUS - weather and sky effects
//  rain ripples, shooting stars, and helpers for storm clouds.
//  every effect here can be turned off in the "Galactus" settings menu.
// =====================================================================

#ifndef GALACTUS_WEATHER_GLSL
#define GALACTUS_WEATHER_GLSL

// thunderstorm strength (0.0 - 1.0). defined in shaders.properties, always 0.0 on optifine.
uniform float galactusThunder;

// small hash functions, based on "hash without sine" by Dave Hoskins.
float galactus_hash12(vec2 p){
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
vec2 galactus_hash22(vec2 p){
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}
vec4 galactus_hash42(vec2 p){
	vec4 p4 = fract(vec4(p.xyxy) * vec4(0.1031, 0.1030, 0.0973, 0.1099));
	p4 += dot(p4, p4.wzxy + 33.33);
	return fract((p4.xxyz + p4.yzzw) * p4.zywx);
}

//////////////////////////////////////////////////////////////////////
// ----- RAIN RIPPLES -----
// returns the slope of the ripples (height change along world x and z),
// to tilt a surface normal with. "amount" is how hard it is raining (0.0 - 1.0).
//////////////////////////////////////////////////////////////////////

vec2 galactusRainRipples(vec2 worldXZ, float time, float amount){
	vec2 slope = vec2(0.0);
	if(amount <= 0.001) return slope;

	const float cellsPerBlock = 1.4;	// how many drops can land per block (per layer)
	const float waveCount = 22.0;		// how many rings one ripple has
	const float waveWidth = 30.0;		// how thin the ring of waves is

	for(int layer = 0; layer < 2; layer++){
		vec2 p = worldXZ * cellsPerBlock + float(layer) * vec2(17.31, 41.73);
		vec2 cell = floor(p);

		for(int x = -1; x <= 1; x++){
		for(int y = -1; y <= 1; y++){
			vec2 id = cell + vec2(x, y) + float(layer) * 101.0;
			vec4 rnd = galactus_hash42(id);

			// only some cells get a drop. more of them when the rain is heavier.
			if(rnd.x > amount * 0.85 + 0.15) continue;

			// where the drop lands inside the cell, and when.
			vec2 center = cell + vec2(x, y) + 0.15 + 0.7 * rnd.yz;
			float life = fract(time * (0.9 + 0.4 * rnd.w) + rnd.w * 7.0);

			vec2 delta = p - center;
			float dist = length(delta);

			// the ring of waves grows outward and fades out over the ripple's life.
			float ring = dist - life * 0.9;
			float fade = (1.0 - life) * (1.0 - life);
			float envelope = exp(-ring * ring * waveWidth) * fade;

			// derivative of sin(ring * waveCount) * envelope, along the distance to the center.
			float dHeight = (waveCount * cos(ring * waveCount) - 2.0 * waveWidth * ring * sin(ring * waveCount)) * envelope;

			slope += (delta / max(dist, 1e-4)) * dHeight;
		}
		}
	}

	return slope * cellsPerBlock * 0.004;
}

//////////////////////////////////////////////////////////////////////
// ----- SHOOTING STARS -----
// draws a few shooting stars that sometimes fly across the sky.
// "viewDir" is the normalized world space direction of the pixel.
//////////////////////////////////////////////////////////////////////

vec3 galactusShootingStars(vec3 viewDir, float time){
	vec3 color = vec3(0.0);

	// every few seconds a "slot" starts, and each slot may hold one shooting star.
	const float slotLength = 4.0;
	const int channels = 2;
	float chance = clamp(float(SHOOTING_STARS_PER_MINUTE) * slotLength / (60.0 * float(channels)), 0.0, 1.0);

	for(int i = 0; i < channels; i++){
		float t = time / slotLength + float(i) * 0.37;
		float slot = floor(t);

		vec4 rnd = galactus_hash42(vec2(slot, float(i) * 17.0 + 3.0));
		if(rnd.x > chance) continue;

		vec4 rnd2 = galactus_hash42(vec2(float(i) * 31.0 + 7.0, slot));

		// when it starts inside the slot, and how long it lasts (in seconds).
		float duration = 0.7 + 0.8 * rnd.y;
		float age = fract(t) * slotLength - rnd.z * (slotLength - duration);
		if(age < 0.0 || age > duration) continue;
		float progress = age / duration;

		// where it starts. somewhere in the upper part of the sky.
		float azimuth = rnd.w * 6.2831853;
		float elevation = 0.45 + 0.7 * rnd2.x;
		vec3 startDir = vec3(cos(elevation) * cos(azimuth), sin(elevation), cos(elevation) * sin(azimuth));

		// it flies mostly downwards, with some random angle.
		vec3 side = normalize(cross(startDir, vec3(0.0, 1.0, 0.0)));
		vec3 down = normalize(cross(side, startDir));
		if(down.y > 0.0) down = -down;
		float angle = (rnd2.y - 0.5) * 1.6;
		vec3 travel = normalize(down * cos(angle) + side * sin(angle));

		float pathLength = 0.25 + 0.25 * rnd2.z;
		float headDist = pathLength * progress;
		float tailDist = max(headDist - 0.12 * min(progress * 3.0, 1.0), 0.0);

		vec3 head = normalize(startDir + travel * headDist);
		vec3 tail = normalize(startDir + travel * tailDist);

		// distance from this pixel to the streak. on a unit sphere this is about the angle.
		vec3 streak = head - tail;
		float along = clamp(dot(viewDir - tail, streak) / max(dot(streak, streak), 1e-8), 0.0, 1.0);
		float dist = length(viewDir - tail - streak * along);

		float width = 0.0015 * (0.5 + 0.5 * along);
		float core = exp(-(dist * dist) / (width * width));
		float glow = exp(-dist / 0.004) * 0.15;

		// brightest at the head, fades in and out over its life.
		float brightness = along * along * sin(progress * 3.1415926) * (0.6 + 0.8 * rnd2.w);

		color += vec3(0.75, 0.88, 1.0) * (core + glow) * brightness;
	}

	return color * 40.0;
}

//////////////////////////////////////////////////////////////////////
// ----- RAINBOW -----
// a rainbow is a ring around the point opposite the sun.
// returns how much rainbow light to add, relative to the sky's brightness.
//////////////////////////////////////////////////////////////////////

// colors of the spectrum. 0.0 = violet, 1.0 = red.
vec3 galactusSpectrum(float t){
	float hue = (1.0 - clamp(t, 0.0, 1.0)) * 0.78;
	vec3 rgb = clamp(abs(mod(hue * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
	return mix(rgb, vec3(0.55), 0.2);
}

vec3 galactusRainbow(vec3 viewDir, vec3 sunDir){
	float angle = degrees(acos(clamp(dot(viewDir, -sunDir), -1.0, 1.0)));

	// primary bow: violet on the inside (40.6 degrees), red on the outside (42.4 degrees).
	float p = (angle - 40.3) / 2.4;
	vec3 primary = galactusSpectrum(p) * smoothstep(0.0, 0.2, p) * (1.0 - smoothstep(0.8, 1.0, p));

	// secondary bow: fainter and wider, with the colors the other way around.
	float s = (angle - 50.0) / 3.6;
	vec3 secondary = galactusSpectrum(1.0 - s) * smoothstep(0.0, 0.2, s) * (1.0 - smoothstep(0.8, 1.0, s)) * 0.3;

	// the sky inside the primary bow is a little brighter.
	float inside = (1.0 - smoothstep(25.0, 40.5, angle)) * smoothstep(0.0, 15.0, angle) * 0.08;

	return primary * 0.9 + secondary + inside;
}

#endif
