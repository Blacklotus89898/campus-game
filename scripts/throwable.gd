class_name Throwable
extends RefCounted
## Smoke and flash: the flight, and what they do. Pure; the host decides the flight once and sends it to everyone.

const SPEED := 20.0
const GRAVITY := 18.0
const STEP := 0.05
const FUSE := 1.5 # seconds in the air/on the ground before it goes off
const BOUNCE := 0.35
const SMOKE_RADIUS := 5.5
const SMOKE_TIME := 14.0
const FLASH_RANGE := 30.0
const FLASH_TIME := 3.0 # full blindness, looking straight at it up close

# The flight: points every STEP seconds until the fuse ends; it bounces off whatever it hits.
static func flight(from: Vector3, dir: Vector3, space: PhysicsDirectSpaceState3D, exclude: Array[RID] = []) -> Array[Vector3]:
	var points: Array[Vector3] = [from]
	var pos := from
	var vel := dir.normalized() * SPEED
	var t := 0.0
	while t < FUSE:
		vel.y -= GRAVITY * STEP
		var next := pos + vel * STEP
		var query := PhysicsRayQueryParameters3D.create(pos, next)
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			var normal: Vector3 = hit.normal
			vel = vel.bounce(normal) * BOUNCE
			next = hit.position + normal * 0.05
			if vel.length() < 1.0:
				vel = Vector3.ZERO
		pos = next
		points.append(pos)
		t += STEP
	return points

# How long someone at `eye`, looking along `look`, is blinded by a flash at `at`. 0 if out of sight.
static func blind_time(eye: Vector3, look: Vector3, at: Vector3, in_sight: bool) -> float:
	var d := eye.distance_to(at)
	if not in_sight or d > FLASH_RANGE:
		return 0.0
	var facing := look.normalized().dot((at - eye).normalized()) if d > 0.01 else 1.0
	var k := 1.0 if facing > 0.5 else (0.45 if facing > -0.2 else 0.15)
	return FLASH_TIME * k * (1.0 - d / FLASH_RANGE * 0.6)

# True if the line from a to b goes through a smoke cloud ([centre, ...] entries).
static func smoked(a: Vector3, b: Vector3, clouds: Array) -> bool:
	for c in clouds:
		var centre: Vector3 = c[0]
		var ab := b - a
		var k := clampf((centre - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		if (a + ab * k).distance_to(centre) < SMOKE_RADIUS:
			return true
	return false
