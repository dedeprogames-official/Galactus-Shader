// =====================================================================
//  GALACTUS - camera effects: heat distortion and lens flare.
//  used by the final pass. every effect here can be turned off in the "Galactus" settings menu.
// =====================================================================

#ifdef GALACTUS_HEAT_DISTORTION
	uniform float galactusHeat; // hot biomes in the day (0.0 - 1.0). defined in shaders.properties.

	// how far to move the screen position to make hot air shimmer.
	vec2 galactusHeatDistortion(vec2 uv, float depth){
		#ifdef NETHER_SHADER
			float heat = 0.6;
		#elif defined END_SHADER
			float heat = 0.0;
		#else
			float heat = galactusHeat;
		#endif

		if(heat <= 0.001) return vec2(0.0);

		vec3 viewPos = toScreenSpace(vec3(uv, depth));
		float dist = length(viewPos);
		vec3 worldDir = mat3(gbufferModelViewInverse) * (viewPos / max(dist, 1e-4));

		// hot air sits above the ground, so it shows most far away and close to the horizon.
		float amount = smoothstep(6.0, 48.0, dist) * exp(-abs(worldDir.y) * 5.0);

		// small waves that rise upward over time.
		float t = frameTimeCounter;
		vec2 p = uv * vec2(aspectRatio, 1.0);
		vec2 wobble = vec2(
			sin(p.y * 160.0 - t * 5.0 + sin(p.x * 55.0 + t * 1.3) * 2.0),
			sin(p.x * 120.0 + p.y * 40.0 - t * 4.0)
		);
		wobble += 0.5 * vec2(
			sin(p.y * 310.0 - t * 7.0 + p.x * 20.0),
			sin(p.x * 260.0 - p.y * 90.0 - t * 6.0)
		);

		return wobble * amount * heat * 0.0012 * HEAT_DISTORTION_STRENGTH;
	}
#endif

#ifdef GALACTUS_LENS_FLARE
	uniform vec3 sunPosition;
	uniform float rainStrength;
	// isEyeInWater comes from gameplay_effects.glsl, included earlier by the final pass.

	float galactusLuma(vec3 c){
		return dot(c, vec3(0.21, 0.72, 0.07));
	}

	// a soft disc. 1.0 inside, fading out at its edge.
	float galactusFlareDisc(vec2 uv, vec2 center, float radius, float softness){
		float d = length((uv - center) * vec2(aspectRatio, 1.0));
		return 1.0 - smoothstep(radius * (1.0 - softness), radius, d);
	}

	// lens flare from the sun. colortex7 is the finished image, used to see if the sun is visible.
	vec3 galactusLensFlare(vec2 uv){
		#if defined NETHER_SHADER || defined END_SHADER
			return vec3(0.0);
		#else
			if(isEyeInWater != 0) return vec3(0.0);

			// the sun must be above the horizon and in front of the camera.
			vec3 sunWorldDir = mat3(gbufferModelViewInverse) * normalize(sunPosition);
			if(sunWorldDir.y <= 0.0 || sunPosition.z >= 0.0) return vec3(0.0);

			vec4 sunClip = gbufferProjection * vec4(sunPosition, 1.0);
			vec2 sunUV = (sunClip.xy / sunClip.w) * 0.5 + 0.5;
			if(any(lessThan(sunUV, vec2(0.0))) || any(greaterThan(sunUV, vec2(1.0)))) return vec3(0.0);

			// is the sun hidden behind blocks or clouds? look at a few spots around it.
			float visible = 0.0;
			vec3 sunColor = vec3(0.0);
			for(int i = 0; i < 5; i++){
				vec2 offset = vec2(0.0);
				if(i == 1) offset = vec2(0.006, 0.0);
				if(i == 2) offset = vec2(-0.006, 0.0);
				if(i == 3) offset = vec2(0.0, 0.006);
				if(i == 4) offset = vec2(0.0, -0.006);

				vec2 sampleUV = clamp(sunUV + offset * vec2(1.0 / aspectRatio, 1.0), 0.0, 1.0);
				float skyDepth = texture2D(depthtex0, sampleUV * RENDER_SCALE).r >= 1.0 ? 1.0 : 0.0;
				vec3 sampleColor = texture2D(colortex7, sampleUV).rgb;

				// clouds in front of the sun make the spot darker.
				visible += skyDepth * smoothstep(0.55, 0.9, galactusLuma(sampleColor));
				sunColor += sampleColor;
			}
			visible /= 5.0;

			// fade out near the edges of the screen, in the rain, and when the sun is low.
			vec2 edge = min(sunUV, 1.0 - sunUV);
			visible *= smoothstep(0.0, 0.08, min(edge.x, edge.y));
			visible *= (1.0 - rainStrength) * smoothstep(0.0, 0.1, sunWorldDir.y);

			if(visible <= 0.001) return vec3(0.0);

			// tint everything with the color of the sun as it looks right now.
			sunColor /= 5.0;
			vec3 tint = clamp(sunColor / max(galactusLuma(sunColor), 0.001), 0.0, 2.0);

			vec2 toCenter = vec2(0.5) - sunUV;
			vec3 flare = vec3(0.0);

			// ghosts: reflections inside the lens, on a line from the sun through the middle of the screen.
			flare += vec3(0.35, 0.55, 1.0) * galactusFlareDisc(uv, sunUV + toCenter * 0.55, 0.035, 0.6) * 0.05;
			flare += vec3(1.0, 0.75, 0.4) * galactusFlareDisc(uv, sunUV + toCenter * 0.95, 0.06, 0.4) * 0.035;
			flare += vec3(0.5, 1.0, 0.6) * galactusFlareDisc(uv, sunUV + toCenter * 1.3, 0.02, 0.7) * 0.06;
			flare += vec3(0.75, 0.5, 1.0) * galactusFlareDisc(uv, sunUV + toCenter * 1.65, 0.09, 0.3) * 0.025;
			flare += vec3(1.0, 0.9, 0.6) * galactusFlareDisc(uv, sunUV + toCenter * 2.15, 0.14, 0.5) * 0.02;

			// a faint ring around the sun.
			float sunDistance = length((uv - sunUV) * vec2(aspectRatio, 1.0));
			float ring = abs(sunDistance - 0.3);
			flare += vec3(0.6, 0.8, 1.0) * exp(-ring * ring * 3000.0) * 0.02;

			// a thin horizontal streak through the sun.
			vec2 fromSun = (uv - sunUV) * vec2(aspectRatio, 1.0);
			flare += vec3(0.6, 0.8, 1.0) * exp(-abs(fromSun.y) * 400.0) * exp(-abs(fromSun.x) * 3.0) * 0.08;

			return flare * tint * visible * LENS_FLARE_STRENGTH;
		#endif
	}
#endif
