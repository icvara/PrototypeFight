extends Node3D
## Slow orb aimed in 3D at the player. Roll through it (i-frames) or step out of its line.

const Factory = preload("res://scripts/sprite_factory.gd")

var dir := Vector3.FORWARD
var speed := 7.0
var damage := 1
var player
var shooter  # the monster that fired it: never hits itself, but hits its friends
var color := Color(0.8, 0.4, 1.0)
var life := 3.5
var shadow: MeshInstance3D


func _ready() -> void:
	add_child(Factory.make_billboard(Factory.creature_texture("orb", color, Color.WHITE, 32), 0.55, 0.55, true))
	shadow = Factory.make_shadow(0.3)
	shadow.top_level = true
	add_child(shadow)


func _physics_process(delta: float) -> void:
	global_position += dir * speed * delta
	life -= delta
	if life <= 0.0 or global_position.y < -0.2:
		queue_free()
		return
	shadow.global_position = Vector3(global_position.x, 0.02, global_position.z)
	if player != null and is_instance_valid(player):
		var pp: Vector3 = player.global_position + Vector3(0, 0.9, 0)
		if global_position.distance_to(pp) < 0.65:
			if player.take_hit(damage, global_position):
				queue_free()
				return
	# Orbs hit any other monster in the way, same species or not (rolling ones are invulnerable).
	for e in get_tree().get_nodes_in_group("enemies"):
		if e == shooter or not e.is_alive() or e.invulnerable:
			continue
		var c: Vector3 = e.global_position + Vector3(0, e.hover + e.height * 0.5, 0)
		var reach: float = e.radius + 0.3
		if absf(global_position.y - c.y) < e.height * 0.5 + 0.3 \
				and Vector2(global_position.x - c.x, global_position.z - c.z).length() < reach:
			var src = shooter if is_instance_valid(shooter) else null
			e.take_hit(damage, 0.5, global_position, src)
			queue_free()
			return
