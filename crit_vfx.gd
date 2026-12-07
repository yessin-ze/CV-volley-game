extends RefCounted
class_name CritVFX

static var _cached_dot_tex: ImageTexture = null

static func get_spark_texture() -> ImageTexture:
	if _cached_dot_tex != null:
		return _cached_dot_tex
	var size: int = 8
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(3.5, 3.5)
	for y in range(size):
		for x in range(size):
			var dist: float = Vector2(x, y).distance_to(center) / 3.5
			var alpha: float = clampf(1.0 - dist * dist, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_cached_dot_tex = ImageTexture.create_from_image(img)
	return _cached_dot_tex

static func create_crit_trail() -> CPUParticles2D:
	var trail := CPUParticles2D.new()
	trail.name = "CritTrail"
	trail.texture = get_spark_texture()
	trail.emitting = false
	trail.local_coords = false
	trail.amount = 36
	trail.lifetime = 0.32
	trail.explosiveness = 0.0
	trail.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	trail.emission_sphere_radius = 4.0
	trail.direction = Vector2(-1.0, 0.0)
	trail.spread = 35.0
	trail.gravity = Vector2.ZERO
	trail.initial_velocity_min = 10.0
	trail.initial_velocity_max = 45.0
	trail.scale_amount_min = 0.7
	trail.scale_amount_max = 1.6

	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.95, 0.45, 1.0))
	grad.add_point(0.45, Color(1.0, 0.45, 0.1, 0.9))
	grad.set_color(grad.get_point_count() - 1, Color(0.9, 0.15, 0.05, 0.0))
	trail.color_ramp = grad
	return trail

static func spawn_radial_burst(
	parent: Node,
	world_pos: Vector2,
	color_start: Color,
	color_end: Color,
	amount: int = 28,
	speed_min: float = 120.0,
	speed_max: float = 340.0,
	speed_scale_val: float = 1.0
) -> void:
	if not parent or not is_instance_valid(parent):
		return
	var p := CPUParticles2D.new()
	p.z_index = 30
	p.texture = get_spark_texture()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 0.35
	p.speed_scale = speed_scale_val
	p.spread = 180.0
	p.gravity = Vector2(0.0, 180.0)
	p.initial_velocity_min = speed_min
	p.initial_velocity_max = speed_max
	p.scale_amount_min = 1.2
	p.scale_amount_max = 2.6

	var grad := Gradient.new()
	grad.set_color(0, color_start)
	grad.set_color(1, color_end)
	p.color_ramp = grad

	parent.add_child(p)
	p.global_position = world_pos
	p.emitting = true

	var tree := parent.get_tree()
	if tree:
		tree.create_timer(0.6, false, false, true).timeout.connect(func():
			if is_instance_valid(p):
				p.queue_free()
		)

static func spawn_shockwave_ring(
	parent: Node,
	world_pos: Vector2,
	ring_color: Color,
	max_radius: float = 95.0,
	duration: float = 0.28
) -> void:
	if not parent or not is_instance_valid(parent):
		return
	var ring := Line2D.new()
	ring.z_index = 29
	ring.closed = true
	ring.width = 4.5
	ring.default_color = ring_color
	var segments: int = 24
	var pts := PackedVector2Array()
	for i in range(segments):
		var angle: float = (TAU * float(i)) / float(segments)
		pts.append(Vector2(cos(angle), sin(angle)) * 10.0)
	ring.points = pts
	parent.add_child(ring)
	ring.global_position = world_pos

	var scale_target: float = max_radius / 10.0
	var tw := ring.create_tween().set_parallel(true)
	tw.set_ignore_time_scale(true)
	tw.tween_property(ring, "scale", Vector2(scale_target, scale_target), duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(ring, "width", 0.5, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(ring, "modulate:a", 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.finished.connect(func():
		if is_instance_valid(ring):
			ring.queue_free()
	)
