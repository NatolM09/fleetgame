class_name XZMath
extends RefCounted

## Strictly 2D simulation math on the XZ plane (Y = 0).
## All positions, velocities, ranges, and distance checks ignore Y.

const PLANE_Y := 0.0
const XZ_PLANE := Plane(Vector3.UP, PLANE_Y)


static func clamp_to_xz(v: Vector3) -> Vector3:
	return Vector3(v.x, PLANE_Y, v.z)


static func clamp_velocity_xz(vel: Vector3) -> Vector3:
	return Vector3(vel.x, 0.0, vel.z)


static func to_xz(x: float, z: float) -> Vector3:
	return Vector3(x, PLANE_Y, z)


static func delta_xz(ax: float, az: float, bx: float, bz: float) -> Vector2:
	return Vector2(bx - ax, bz - az)


static func distance_sq(ax: float, az: float, bx: float, bz: float) -> float:
	var dx := bx - ax
	var dz := bz - az
	return dx * dx + dz * dz


static func distance(ax: float, az: float, bx: float, bz: float) -> float:
	return sqrt(distance_sq(ax, az, bx, bz))


static func distance_sq_vec3(a: Vector3, b: Vector3) -> float:
	return distance_sq(a.x, a.z, b.x, b.z)


static func distance_vec3(a: Vector3, b: Vector3) -> float:
	return sqrt(distance_sq_vec3(a, b))


static func in_range(ax: float, az: float, bx: float, bz: float, range_dist: float) -> bool:
	return distance_sq(ax, az, bx, bz) <= range_dist * range_dist


static func in_range_vec3(a: Vector3, b: Vector3, range_dist: float) -> bool:
	return distance_sq_vec3(a, b) <= range_dist * range_dist


static func direction_xz(ax: float, az: float, bx: float, bz: float) -> Vector2:
	var d := delta_xz(ax, az, bx, bz)
	var len_sq := d.length_squared()
	if len_sq <= 0.000001:
		return Vector2.ZERO
	return d / sqrt(len_sq)


static func yaw_towards(dx: float, dz: float) -> float:
	# Local -Z forward rotated around +Y by yaw maps to (-sin(yaw), -cos(yaw)).
	return atan2(-dx, -dz)


static func forward_xz(yaw: float) -> Vector2:
	return Vector2(-sin(yaw), -cos(yaw))


static func ray_to_xz_plane(ray_origin: Vector3, ray_dir: Vector3) -> Variant:
	var hit: Variant = XZ_PLANE.intersects_ray(ray_origin, ray_dir)
	if hit == null:
		return null
	return clamp_to_xz(hit as Vector3)


static func point_in_convex_quad_xz(px: float, pz: float, quad: PackedVector2Array) -> bool:
	# Strictly 2D point-in-convex-quad check on (x, z), winding-independent.
	if quad.size() != 4:
		return false
	var has_pos := false
	var has_neg := false
	for i in range(4):
		var a := quad[i]
		var b := quad[(i + 1) % 4]
		var cross := (b.x - a.x) * (pz - a.y) - (b.y - a.y) * (px - a.x)
		if cross > 0.00001:
			has_pos = true
		elif cross < -0.00001:
			has_neg = true
		if has_pos and has_neg:
			return false
	return true

