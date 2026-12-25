shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

uniform float u_intensity = 1.0;
uniform float u_overdrive = 0.0;
uniform float u_time_scale = 16.0;
uniform vec3 u_env_tint = vec3(0.55, 0.65, 0.55);
uniform float u_night_mix = 0.0;
instance uniform float u_nozzle_seed = 0.0;

varying float v_axial;
varying float v_role;
varying float v_angle;
varying float v_seed;
varying float v_sim_wave;
varying float v_nz;

// Multi-octave domain-warped 3D procedural combustion field (zero textures, non-repeating irrational frequencies!)
float sim_turb(vec3 p) {
	float w1 = sin(p.x * 2.37 + p.z * 2.91 + sin(p.y * 2.13 - p.z * 1.79));
	float w2 = cos(p.y * 3.41 - p.z * 4.17 + cos(p.x * 2.83 + p.z * 2.11));
	float w3 = sin((p.x - p.y) * 4.63 + p.z * 5.89 + sin(p.x * 1.47 + p.y * 1.93));
	return (w1 * 0.46 + w2 * 0.34 + w3 * 0.20) * 0.5 + 0.5;
}

float sim_fire_field(vec3 p, float t_slow) {
	vec3 warp = vec3(
		sim_turb(p * 0.58 + vec3(t_slow * 0.618, 1.7, -t_slow * 1.13)) - 0.5,
		sim_turb(p * 0.58 + vec3(-2.3, t_slow * 0.732, -t_slow * 0.91)) - 0.5,
		sim_turb(p * 0.48 + vec3(3.1, -1.9, -t_slow * 1.414)) - 0.5
	);
	float f_main = sim_turb(p + warp * 1.45);
	float f_fine = sim_turb(p * 1.87 - warp * 0.95 + vec3(0.0, 0.0, -t_slow * 2.236));
	return clamp(f_main * 0.66 + f_fine * 0.34, 0.0, 1.0);
}

void vertex() {
	float seed = COLOR.r;
	float role = COLOR.g;     // 0.0 = hot inner core, 0.45 = translucent mid plasma, 0.80 = translucent outer veil, 1.0 = trailing embers
	float axial = COLOR.b;    // 0.0 at nozzle mouth -> 1.0 at tail tip
	float ang = UV.x * 6.283185;
	float nz = u_nozzle_seed;
	v_axial = clamp(axial, 0.0, 1.0);
	v_role = role;
	v_angle = ang;
	v_seed = seed;
	v_nz = nz;

	float inten = clamp(u_intensity, 0.0, 1.25);
	// Incommensurate irrational time harmonics so motion evolves continuously without ever looping
	float t1 = TIME * u_time_scale + nz * 7.13;
	float t2 = TIME * (u_time_scale * 0.61803) + nz * 11.41;
	float t3 = TIME * (u_time_scale * 1.41421) - nz * 5.29;
	float t_slow = TIME * 2.17 + nz * 3.19;

	if (role > 0.90) {
		// Clean low-poly ember diamonds streaming straight back along the jet axis
		float spd = 3.10 + seed * 1.10 + fract(nz * 0.37) * 0.35;
		float cyc = fract(TIME * spd + seed * 7.31 + nz * 2.17);
		float pop_in = smoothstep(0.0, 0.14, cyc);
		float shrink = pow(clamp(1.0 - cyc, 0.0, 1.0), 0.72);
		float sc = pop_in * shrink * (0.95 * inten);
		float a0 = seed * 6.283185 + nz * 1.9;
		float rad0 = 0.09 + fract(seed * 3.1) * 0.06;
		vec3 base_c = vec3(cos(a0) * rad0, sin(a0) * rad0, 0.62 + seed * 0.26);
		vec3 lp = VERTEX - base_c;
		float rz = cyc * 4.2 + seed * 9.0 + nz * 3.0;
		float cz = cos(rz); float sz = sin(rz);
		lp.xy = vec2(lp.x * cz - lp.y * sz, lp.x * sz + lp.y * cz);
		float spread_out = 0.12 * cyc;
		vec3 drift = vec3(
			cos(a0) * spread_out,
			sin(a0) * spread_out,
			cyc * (0.68 + 0.18 * fract(seed * 5.3))
		);
		VERTEX = base_c + drift + lp * sc;
		v_sim_wave = 1.0 - cyc;
	} else {
		// Clean, taut, pressurized rocket exhaust: straight thrust axis, crisp Mach compression rings, ZERO crooked bending or squiggles!
		float flow_z1 = axial * 6.2 - t1 * 1.24;
		float flow_z2 = axial * 9.4 - t2 * 1.62;

		vec3 v_field_p = vec3(
			cos(ang) * (1.0 + role * 0.6),
			sin(ang) * (1.0 + role * 0.6),
			axial * 3.6 - t1 * 0.85
		);
		float org_turb = sim_fire_field(v_field_p, t_slow);

		// Symmetric rapid Mach compression shockwaves traveling cleanly rearward along +Z
		float mach_pulse = (
			sin(flow_z1) * 0.055
			+ cos(flow_z2 + nz * 1.7) * 0.032
		) * smoothstep(0.02, 0.35, axial) * (1.0 - axial * 0.35);

		// Subtle breathing radial shimmer (disciplined, never squiggly or bent!)
		float soft_ripple = (org_turb - 0.5) * mix(0.04, 0.12, role) * smoothstep(0.06, 0.55, axial);
		float natural_spread = 1.0 + 0.10 * pow(axial, 1.15) * (0.30 + role * 0.70);

		float rad_mod = natural_spread * (1.0 + mach_pulse + soft_ripple) * (0.82 + 0.18 * inten);
		VERTEX.xy *= rad_mod;

		// Straight axial length pulse (clean pressurized jet thrust, no sideways whip!)
		float len_pulse = 1.0 + (0.065 * sin(t1 * 0.97 + role * 2.1) + 0.040 * cos(t2 * 1.53 - role * 2.7)) * axial;
		VERTEX.z *= len_pulse * (0.74 + 0.26 * inten);
		v_sim_wave = org_turb;
	}
}

void fragment() {
	if (u_intensity < 0.02) {
		discard;
	}

	// Crisp flat-shaded low-poly facet normals directly from triangle screen derivatives
	vec3 cn = cross(dFdy(VERTEX), dFdx(VERTEX));
	vec3 flat_n = length(cn) > 1e-5 ? normalize(cn) : normalize(NORMAL);
	NORMAL = flat_n;
	vec3 view_dir = normalize(-VERTEX);

	// Soft volumetric Fresnel (clearer face-on transparency so environment shows through; luminous angled rims)
	float ndv = abs(dot(flat_n, view_dir));
	float fres = pow(clamp(1.0 - ndv, 0.0, 1.0), 1.30);

	// Domain-warped non-repeating procedural combustion field streaming straight along +Z
	float t_flow = TIME * (u_time_scale * 0.92) + v_nz * 6.31;
	float t_slow = TIME * 1.93 + v_nz * 2.71;
	vec3 flow_coord = vec3(
		cos(v_angle) * (1.25 + v_role * 1.05) + sin(t_slow * 0.43 + v_nz) * 0.32,
		sin(v_angle) * (1.25 + v_role * 1.05) + cos(t_slow * 0.37 - v_nz) * 0.32,
		v_axial * 4.4 - t_flow
	);
	float cell_raw = sim_fire_field(flow_coord, t_slow);
	float cell_step = floor(cell_raw * 4.0) / 3.0;

	// Thermal gradient: tight hot throat -> rich amber-gold -> deep vibrant orange -> smoky crimson tail
	float heat = clamp(
		0.96 - v_axial * 1.02
		+ (1.0 - step(0.20, v_role)) * 0.36
		- step(0.65, v_role) * 0.18
		+ (cell_step - 0.5) * 0.24
		+ (v_sim_wave - 0.5) * 0.12,
		0.0,
		1.0
	);

	// Airy translucent multi-shell alpha (calculated BEFORE final color so transparency directly drives optical color shift!)
	float mouth_in = smoothstep(0.0, 0.04, v_axial);
	float alpha_out = 0.0;
	if (v_role < 0.20) {
		float tip_fade = smoothstep(1.0, 0.16, v_axial + (1.0 - cell_raw) * 0.22);
		alpha_out = (0.44 + 0.22 * ndv) * mouth_in * tip_fade;
	} else if (v_role < 0.65) {
		float erode = smoothstep(v_axial * 0.90 - 0.14, v_axial * 0.90 + 0.24, cell_raw * 0.80 + 0.30);
		float tip_fade = smoothstep(1.0, 0.10, v_axial);
		alpha_out = mix(0.16, 0.42, fres * 0.65 + cell_step * 0.35) * mouth_in * tip_fade * erode;
	} else if (v_role < 0.90) {
		float erode = smoothstep(v_axial * 0.96 - 0.10, v_axial * 0.96 + 0.24, cell_raw * 0.86 + 0.20);
		float tip_fade = smoothstep(1.0, 0.05, v_axial);
		alpha_out = mix(0.10, 0.32, fres * 0.72 + cell_step * 0.28) * mouth_in * tip_fade * erode;
	} else {
		float w_fade = clamp(v_sim_wave, 0.0, 1.0);
		alpha_out = mix(0.16, 0.40, fres * 0.55 + cell_step * 0.45) * w_fade;
	}

	alpha_out *= clamp(u_intensity * 1.08, 0.0, 1.0);
	if (alpha_out < 0.025) {
		discard;
	}

	// Optical thickness: thinner transparent parts shift cooler, deeper, and pick up surrounding terrain & ambient light!
	float thickness = clamp(alpha_out * 1.45, 0.0, 1.0);
	float eff_heat = clamp(heat * mix(0.70, 1.08, thickness), 0.0, 1.0);

	// Rich combustion palette (avoiding flat milky-yellow washout)
	vec3 c_throat = vec3(1.00, 0.90, 0.62);
	vec3 c_amber  = vec3(0.98, 0.56, 0.11);
	vec3 c_orange = vec3(0.88, 0.24, 0.04);
	vec3 c_ember  = vec3(0.46, 0.09, 0.05);

	vec3 fire_col = mix(c_ember, c_orange, smoothstep(0.08, 0.36, eff_heat));
	fire_col = mix(fire_col, c_amber, smoothstep(0.36, 0.70, eff_heat));
	fire_col = mix(fire_col, c_throat, smoothstep(0.74, 0.95, eff_heat));

	if (u_overdrive > 0.5 && eff_heat > 0.54) {
		fire_col = mix(fire_col, vec3(0.62, 0.92, 1.00), smoothstep(0.54, 0.88, eff_heat) * 0.58);
	}

	// Environment color coupling: thinner translucent flame regions subtly absorb local terrain/sky bounce tint!
	float env_absorb = (1.0 - thickness * 0.68) * (1.0 - eff_heat * 0.55) * 0.48;
	vec3 tinted_albedo = mix(fire_col, fire_col * (0.55 + u_env_tint * 0.95) + u_env_tint * 0.28, env_absorb);

	// Split between environment-lit ALBEDO (reacts to sun, shadows, sky ambient, fog) and self-luminous EMISSION (strongest at hot dense core)
	float emit_w = clamp(pow(eff_heat, 1.35) * mix(0.30, 1.05, thickness) * mix(0.78, 1.15, u_night_mix), 0.08, 1.15);

	ALBEDO = clamp(tinted_albedo, 0.0, 1.0);
	EMISSION = fire_col * emit_w * clamp(0.62 + u_intensity * 0.32, 0.45, 1.05);
	ROUGHNESS = 0.85;
	METALLIC = 0.0;
	SPECULAR = 0.05;
	ALPHA = clamp(alpha_out, 0.0, 0.72);
}

void light() {
	// Stylized 3-step low-poly directional lighting + translucent sunlight scatter through thin flame edges!
	float ndl = dot(NORMAL, LIGHT) * 0.5 + 0.5;
	float band = floor(clamp(ndl, 0.0, 0.999) * 3.0) / 2.0;
	// Forward-scattering when sunlight shines from behind/through the translucent flame
	float back_lit = pow(clamp(dot(-LIGHT, VIEW), 0.0, 1.0), 2.0) * 0.45;
	float lit_val = mix(0.45, 1.25, band) * ATTENUATION + back_lit * ATTENUATION;
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * lit_val * 0.82;
}
