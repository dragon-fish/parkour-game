shader_type particles;

// One LOD of one of the original's sprite emitters (tools/me_level/
// me_particles.gd fills every uniform from the extract). Not a
// ParticleProcessMaterial: that takes a starting velocity as a direction and a
// spread, and the original's is a box -- every component drawn on its own
// between its own min and max -- which no direction and spread reproduce.
//
// Every value is in the EMITTER's space and turned into the simulation's on
// the way out: EMISSION_TRANSFORM is the node's transform for a world-space
// system and identity for a local one, so a velocity multiplied by it is
// right in both. Acceleration is NOT turned: [ME:INFERRED UDK
// ParticleModuleAccelerationOverLifetime] the original adds it in whatever
// space the emitter simulates in.
//
// CUSTOM carries x: sprite rotation (radians), y: age over lifetime (0..1),
// z: sub-image index (the SubUV curve's value), w: this particle's lifetime
// (seconds). The sprite shader reads x and z. An age below 0 is a particle
// still waiting for its moment (see `timeline`): it stands still, sized 0.
//
// USERDATA1.xyz is the velocity before the curve over life: the original keeps
// both, and its acceleration adds to this one.

// The shortest lifetime over the longest.
uniform float lifetime_min_ratio = 1.0;
// The longest lifetime, seconds, and the node's particle count: neither is what
// the node says once it has a timeline, whose cycle outlasts any particle.
uniform float life_max = 1.0;
uniform int amount = 1;
uniform vec3 location_min = vec3(0.0);
uniform vec3 location_max = vec3(0.0);
uniform vec3 velocity_min = vec3(0.0);
// Away from the emitter, through the point the particle starts at.
uniform vec2 velocity_radial = vec2(0.0);
uniform vec3 velocity_max = vec3(0.0);
// Sprite width in metres: the original's square sprites take Size.X alone.
uniform float size_min = 1.0;
uniform float size_max = 1.0;
// A rectangle's or a velocity-aligned sprite's own height.
uniform bool has_height = false;
uniform float height_min = 1.0;
uniform float height_max = 1.0;
uniform sampler2D height_curve : hint_default_white, repeat_disable, filter_linear;
// The LocationPrimitive modules: 0 none, 1 a cylinder about
// `primitive_axis`, 2 a sphere,
// added to the box above. The velocity they give is the offset times a scale.
uniform int primitive = 0;
uniform int primitive_axis = 1;
uniform float primitive_radius = 0.0;
uniform float primitive_height = 0.0;
uniform bool primitive_surface = false;
uniform vec2 primitive_velocity = vec2(0.0);
// Turns over life, radians a second.
uniform float rotation_rate_min = 0.0;
uniform float rotation_rate_max = 0.0;
uniform sampler2D rotation_rate_curve : hint_default_white, repeat_disable, filter_linear;
uniform float rotation_min = 0.0;
uniform float rotation_max = 0.0;
// HDR: the original's colours go above 1 (VentSmoke_01_Big is 1.357).
uniform vec3 color_scale = vec3(1.0);
uniform float alpha_scale = 1.0;
uniform bool clamp_alpha = true;
// Every value over a particle's life is scale * curve(age). A curve is sampled
// from the original's own keys; a constant leaves its curve unset (white) and
// lives in the scale alone, and an absent module is a scale of its neutral.
uniform sampler2D size_curve : hint_default_white, repeat_disable, filter_linear;
uniform sampler2D color_curve : hint_default_white, repeat_disable, filter_linear;
uniform sampler2D alpha_curve : hint_default_white, repeat_disable, filter_linear;
uniform vec3 accel_scale = vec3(0.0);
uniform sampler2D accel_curve : hint_default_white, repeat_disable, filter_linear;
// A PhysX LOD's fluid (me_particles.gd): an acceleration in the WORLD, which
// is the simulation's space because such a LOD is never local, and a velocity
// damping per second. [ME:INFERRED PhysX 2.8 NxFluidDesc.damping] taken as a
// decay rate.
uniform vec3 world_accel = vec3(0.0);
uniform float damping = 0.0;
// The fastest a fluid particle moves, metres a second (its motion limit per
// step at the original's frame rate); 0 is no limit.
uniform float max_speed = 0.0;
uniform float sub_image_scale = 0.0;
uniform sampler2D sub_image_curve : hint_default_white, repeat_disable, filter_linear;
// More than 0: one image of so many, drawn once for the particle's life.
uniform int random_images = 0;
// An acceleration drawn once per particle and constant over its life.
uniform vec3 steady_accel_min = vec3(0.0);
uniform vec3 steady_accel_max = vec3(0.0);
// VelocityOverLifetime: what the base velocity is multiplied by, on the axes
// the emitter simulates in, not the emitter's own [ME:CONFIRMED MirrorsEdge.exe
// 0xD6F78B, ParticleModuleVelocityOverLifetime's update without Absolute]. DO
// NOT turn it with the emitter: a jet lying on its side comes out short, and
// that is how short the original's is.
uniform bool has_velocity_curve = false;
uniform sampler2D velocity_curve : hint_default_white, repeat_disable, filter_linear;
uniform vec3 velocity_scale = vec3(1.0);

// Bursts, delays, a rate that changes and an emitter that ends: x is how long
// after this slot starts its particle is born, y which burst it is of. The
// node starts its slots, this holds each back until its time.
uniform bool timeline = false;
uniform sampler2D births : filter_nearest, repeat_disable;
// LocationEmitter: 1 the particle starts where the one particle of another
// emitter is at that moment (its path over emitter time, xyz and the speed it
// hands on), 2 somewhere in another emitter's box, one place a burst.
uniform int source = 0;
uniform sampler2D source_path : repeat_disable, filter_linear;
uniform sampler2D source_velocity : repeat_disable, filter_linear;
uniform float source_seconds = 1.0;
uniform float source_inherit = 0.0;
uniform vec3 source_min = vec3(0.0);
uniform vec3 source_max = vec3(0.0);

float rand_from_seed(inout uint seed) {
	int k;
	int s = int(seed);
	if (s == 0) {
		s = 305420679;
	}
	k = s / 127773;
	s = 16807 * (s - k * 127773) - 2836 * k;
	if (s < 0) {
		s += 2147483647;
	}
	seed = uint(s);
	return float(seed % uint(65536)) / 65535.0;
}

uint hash(uint x) {
	x = ((x >> uint(16)) ^ x) * uint(73244475);
	x = ((x >> uint(16)) ^ x) * uint(73244475);
	x = (x >> uint(16)) ^ x;
	return x;
}

// The particle's own random draws, the same in start() and in every
// process(): a particle's starting size is needed each frame and there is no
// slot left in CUSTOM to keep it.
struct Draws {
	float life;
	vec3 location;
	vec3 velocity;
	float rotation;
	float size;
	float rotation_rate;
	float image;
	vec3 accel;
	vec3 primitive;
};

Draws draws(uint number, uint random_seed) {
	uint seed = hash(number + uint(1) + random_seed);
	Draws d;
	d.life = rand_from_seed(seed);
	d.location = vec3(rand_from_seed(seed), rand_from_seed(seed), rand_from_seed(seed));
	d.velocity = vec3(rand_from_seed(seed), rand_from_seed(seed), rand_from_seed(seed));
	d.rotation = rand_from_seed(seed);
	d.size = rand_from_seed(seed);
	d.rotation_rate = rand_from_seed(seed);
	d.image = rand_from_seed(seed);
	d.accel = vec3(rand_from_seed(seed), rand_from_seed(seed), rand_from_seed(seed));
	d.primitive = vec3(rand_from_seed(seed), rand_from_seed(seed), rand_from_seed(seed));
	return d;
}

vec2 birth_of(uint index) {
	return timeline ? texelFetch(births, ivec2(int(index), 0), 0).xy : vec2(0.0);
}

vec3 primitive_offset(vec3 draw) {
	float angle = draw.x * TAU;
	if (primitive == 1) {
		float radius = primitive_radius * (primitive_surface ? 1.0 : sqrt(draw.y));
		vec3 offset = vec3(0.0);
		offset[(primitive_axis + 1) % 3] = cos(angle) * radius;
		offset[primitive_axis] = (draw.z - 0.5) * primitive_height;
		offset[(primitive_axis + 2) % 3] = sin(angle) * radius;
		return offset;
	}
	if (primitive == 2) {
		float radius = primitive_radius * (primitive_surface ? 1.0 : pow(draw.y, 1.0 / 3.0));
		float height = draw.z * 2.0 - 1.0;
		float across = sqrt(max(1.0 - height * height, 0.0));
		return vec3(cos(angle) * across, height, sin(angle) * across) * radius;
	}
	return vec3(0.0);
}

vec3 place_of(Draws d, vec2 birth, uint cycle, uint random_seed) {
	vec3 place = mix(location_min, location_max, d.location) + primitive_offset(d.primitive);
	if (source == 1) {
		place = texture(source_path, vec2(birth.x / source_seconds, 0.0)).xyz;
	} else if (source == 2) {
		uint seed = hash(uint(birth.y) + cycle * uint(977) + random_seed + uint(7));
		place = mix(source_min, source_max,
				vec3(rand_from_seed(seed), rand_from_seed(seed), rand_from_seed(seed)));
	}
	return place;
}

vec3 speed_of(Draws d, vec2 birth, vec3 place) {
	vec3 speed = mix(velocity_min, velocity_max, d.velocity)
			+ primitive_offset(d.primitive) * mix(primitive_velocity.x, primitive_velocity.y, d.image);
	if (length(place) > 0.0001) {
		speed += normalize(place) * mix(velocity_radial.x, velocity_radial.y, d.image);
	}
	if (source == 1) {
		speed += texture(source_velocity, vec2(birth.x / source_seconds, 0.0)).xyz * source_inherit;
	}
	return speed;
}

// Width along X, height along Y, and in Z the way it moves, which is what a
// velocity-aligned sprite lies along (me_particle_billboard.gdshaderinc).
void set_size(inout mat4 xform, Draws d, float age, float scale, vec3 along) {
	float width = max(mix(size_min, size_max, d.size) * texture(size_curve, vec2(age, 0.0)).r * scale, 0.0001);
	float height = width;
	if (has_height) {
		height = max(mix(height_min, height_max, d.size) * texture(height_curve, vec2(age, 0.0)).r * scale, 0.0001);
	}
	xform[0].xyz = vec3(width, 0.0, 0.0);
	xform[1].xyz = vec3(0.0, height, 0.0);
	xform[2].xyz = length(along) > 0.0001 ? normalize(along) : vec3(0.0, 1.0, 0.0);
}

float image_of(Draws d, float age) {
	return random_images > 0 ? min(floor(d.image * float(random_images)), float(random_images - 1))
			: sub_image_scale * texture(sub_image_curve, vec2(age, 0.0)).r;
}

void start() {
	Draws d = draws(NUMBER, RANDOM_SEED);
	vec2 birth = birth_of(INDEX);
	float life = max(life_max * mix(lifetime_min_ratio, 1.0, d.life), 0.001);
	vec3 place = place_of(d, birth, NUMBER / max(uint(amount), uint(1)), RANDOM_SEED);
	USERDATA1 = vec4(mat3(EMISSION_TRANSFORM) * speed_of(d, birth, place), 0.0);
	if (RESTART_CUSTOM) {
		CUSTOM = vec4(mix(rotation_min, rotation_max, d.rotation), -birth.x / life, image_of(d, 0.0), life);
	}
	if (RESTART_POSITION) {
		TRANSFORM = mat4(1.0);
		TRANSFORM[3].xyz = (EMISSION_TRANSFORM * vec4(place, 1.0)).xyz;
	}
	bool waiting = birth.x > 0.0;
	if (RESTART_VELOCITY) {
		VELOCITY = waiting ? vec3(0.0) : USERDATA1.xyz;
	}
	if (RESTART_COLOR) {
		COLOR = vec4(color_scale * texture(color_curve, vec2(0.0)).rgb,
				waiting ? 0.0 : alpha_scale * texture(alpha_curve, vec2(0.0)).r);
	}
	set_size(TRANSFORM, d, 0.0, waiting ? 0.0 : length(EMISSION_TRANSFORM[0].xyz), USERDATA1.xyz);
}

void process() {
	Draws d = draws(NUMBER, RANDOM_SEED);
	CUSTOM.y += DELTA / max(CUSTOM.w, 0.001);
	if (CUSTOM.y >= 1.0) {
		ACTIVE = false;
	}
	if (CUSTOM.y < 0.0) {
		VELOCITY = vec3(0.0);
		COLOR.a = 0.0;
	} else {
		float age = clamp(CUSTOM.y, 0.0, 1.0);
		vec2 t = vec2(age, 0.0);
		vec3 base = USERDATA1.xyz;
		base += (accel_scale * texture(accel_curve, t).rgb + world_accel
				+ mix(steady_accel_min, steady_accel_max, d.accel)) * DELTA;
		base *= exp(-damping * DELTA);
		if (max_speed > 0.0 && length(base) > max_speed) {
			base = normalize(base) * max_speed;
		}
		USERDATA1.xyz = base;
		VELOCITY = has_velocity_curve ? base * velocity_scale * texture(velocity_curve, t).rgb : base;
		CUSTOM.x += mix(rotation_rate_min, rotation_rate_max, d.rotation_rate) * texture(rotation_rate_curve, t).r * DELTA;
		CUSTOM.z = image_of(d, age);
		float alpha = alpha_scale * texture(alpha_curve, t).r;
		COLOR = vec4(color_scale * texture(color_curve, t).rgb, clamp_alpha ? clamp(alpha, 0.0, 1.0) : alpha);
		set_size(TRANSFORM, d, age, length(EMISSION_TRANSFORM[0].xyz), VELOCITY);
	}
}
