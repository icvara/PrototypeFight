extends RefCounted
## Monster roster. Everything about a species lives here, so tuning = editing data.
##
## Attack kinds:
##   melee      - instant arc check in front at the start of the active phase
##   lunge      - dashes forward during the active phase, hits on contact
##   slam       - circular AoE around itself at the start of the active phase
##   projectile - fires slow orbs at the start of the active phase
## Common fields: range (min,max distance to pick it), windup / active / recover (seconds),
##   damage, weight (pick chance), tell (telegraph colour), track (fraction of the windup
##   during which it keeps turning toward you), next (forced follow-up = learnable combo),
##   combo_only (only used as a follow-up).
## Species flag "jumper": hops up onto rocks to reach a player standing above it,
##   and its lunges become leaping bites when the player is higher.

static func all() -> Dictionary:
	return {
		"pebblit": {
			"name": "Pebblit", "rarity": "common", "weight": 50, "group": Vector2i(3, 5),
			"hp": 2, "poise": 0.0, "speed": 3.4, "size": Vector2(0.9, 0.9),
			"shape": "blob", "color": Color(0.85, 0.55, 0.3), "eye": Color.WHITE,
			"aggro": 10.0, "cooldown": Vector2(0.9, 1.8), "jumper": true,
			"attacks": {
				"bite": {"kind": "lunge", "range": Vector2(1.0, 4.0), "windup": 0.55, "active": 0.25, "recover": 0.7,
					"damage": 1, "speed": 10.0, "width": 0.8, "weight": 1.0, "tell": Color(1.0, 0.45, 0.2)},
			},
		},
		"sporemoth": {
			"name": "Sporemoth", "rarity": "common", "weight": 38, "group": Vector2i(3, 5),
			"hp": 2, "poise": 0.0, "speed": 2.8, "size": Vector2(1.1, 1.0), "hover": 0.8, "keep_range": 7.0,
			"shape": "moth", "color": Color(0.55, 0.75, 0.45), "eye": Color(1.0, 0.4, 0.8),
			"aggro": 12.0, "cooldown": Vector2(1.2, 2.2),
			"attacks": {
				"spore": {"kind": "projectile", "range": Vector2(3.0, 13.0), "windup": 0.75, "active": 0.1, "recover": 0.9,
					"damage": 1, "proj_speed": 7.5, "count": 1, "spread": 0.0, "weight": 3.0, "tell": Color(0.8, 0.4, 1.0)},
				"volley": {"kind": "projectile", "range": Vector2(4.0, 13.0), "windup": 1.1, "active": 0.1, "recover": 1.2,
					"damage": 1, "proj_speed": 6.0, "count": 3, "spread": 22.0, "weight": 1.0, "tell": Color(1.0, 0.3, 1.0)},
				"dust": {"kind": "slam", "range": Vector2(0.0, 2.6), "windup": 0.6, "active": 0.15, "recover": 0.8,
					"damage": 1, "radius": 2.4, "weight": 4.0, "tell": Color(1.0, 1.0, 0.4)},
			},
		},
		"bristleboar": {
			"name": "Bristleboar", "rarity": "uncommon", "weight": 15, "group": Vector2i(1, 2),
			"hp": 4, "poise": 2.0, "speed": 3.0, "size": Vector2(1.6, 1.2),
			"shape": "boar", "color": Color(0.5, 0.38, 0.32), "eye": Color(1.0, 0.85, 0.3),
			"aggro": 13.0, "cooldown": Vector2(1.0, 2.0),
			"attacks": {
				"charge": {"kind": "lunge", "range": Vector2(4.0, 14.0), "windup": 1.0, "active": 0.75, "recover": 1.5,
					"damage": 3, "speed": 15.0, "width": 1.2, "track": 0.75, "bonk": true, "weight": 2.0, "tell": Color(1.0, 0.5, 0.1)},
				"gore": {"kind": "melee", "range": Vector2(0.0, 2.4), "windup": 0.45, "active": 0.15, "recover": 0.7,
					"damage": 2, "reach": 2.3, "arc": 100.0, "step": 3.0, "weight": 2.0, "tell": Color(1.0, 0.2, 0.2)},
			},
		},
		# A rival swordcat with the player's moveset: 3-hit combo, heavy, jumping slash,
		# and it rolls out of your swings (i-frames) and counter-attacks.
		"shadowcat": {
			"name": "Shadowcat", "rarity": "uncommon", "weight": 8, "group": Vector2i(1, 1),
			# "player_like": uses the player's own numbers (walk/run speed, attack frames, fluid
			# dodge) and ignores the global difficulty multipliers in settings.gd (except HP).
			"player_like": true,
			"hp": 6, "poise": 3.0, "speed": 4.6, "run_speed": 7.4, "size": Vector2(1.3, 1.7),
			"shape": "cat", "color": Color(0.2, 0.2, 0.27), "eye": Color(1.0, 0.25, 0.2),
			"aggro": 14.0, "cooldown": Vector2(0.15, 0.45), "jumper": true,
			"dodger": true, "dodge_chance": 0.75, "dodge_cooldown": 0.25, "counter": true,
			"attacks": {
				# same frames as the player's light1/light2/light3 and heavy
				"slash1": {"kind": "melee", "range": Vector2(0.0, 2.6), "windup": 0.11, "active": 0.10, "recover": 0.30,
					"damage": 1, "reach": 2.3, "arc": 110.0, "step": 3.0, "weight": 3.0, "next": "slash2", "tell": Color(1.0, 0.2, 0.2)},
				"slash2": {"kind": "melee", "combo_only": true, "windup": 0.11, "active": 0.10, "recover": 0.30,
					"damage": 1, "reach": 2.3, "arc": 110.0, "step": 3.0, "next": "slash3", "tell": Color(1.0, 0.2, 0.2)},
				"slash3": {"kind": "melee", "combo_only": true, "windup": 0.18, "active": 0.12, "recover": 0.45,
					"damage": 2, "reach": 2.6, "arc": 60.0, "step": 6.0, "tell": Color(1.0, 0.35, 0.1)},
				"heavy": {"kind": "melee", "range": Vector2(0.0, 2.8), "windup": 0.40, "active": 0.14, "recover": 0.50,
					"damage": 3, "reach": 2.8, "arc": 160.0, "step": 4.0, "weight": 1.0, "tell": Color(1.0, 0.6, 0.1)},
				# jump + air slash, like the player's jump attack
				"leap_slash": {"kind": "lunge", "range": Vector2(4.0, 9.0), "windup": 0.15, "active": 0.4, "recover": 0.3,
					"damage": 2, "speed": 10.0, "width": 1.2, "leap": true, "weight": 2.0, "tell": Color(1.0, 0.8, 0.2)},
			},
		},
		"gloomhorn": {
			"name": "Gloomhorn", "rarity": "rare", "weight": 5, "group": Vector2i(1, 1),
			"hp": 10, "poise": 5.0, "speed": 3.2, "size": Vector2(2.4, 2.4),
			"shape": "horn", "color": Color(0.32, 0.26, 0.52), "eye": Color(1.0, 0.9, 0.2),
			"aggro": 15.0, "cooldown": Vector2(0.6, 1.2),
			"attacks": {
				"swipe": {"kind": "melee", "range": Vector2(0.0, 3.2), "windup": 0.6, "active": 0.15, "recover": 0.35,
					"damage": 2, "reach": 3.2, "arc": 150.0, "step": 2.5, "weight": 3.0, "next": "swipe2", "tell": Color(1.0, 0.2, 0.2)},
				"swipe2": {"kind": "melee", "combo_only": true, "windup": 0.35, "active": 0.15, "recover": 0.3,
					"damage": 2, "reach": 3.2, "arc": 150.0, "step": 3.0, "next": "slam", "tell": Color(1.0, 0.2, 0.2)},
				"slam": {"kind": "slam", "range": Vector2(0.0, 3.5), "windup": 1.1, "active": 0.2, "recover": 1.3,
					"damage": 3, "radius": 4.2, "weight": 1.0, "tell": Color(1.0, 0.9, 0.2)},
				"leap": {"kind": "lunge", "range": Vector2(5.0, 13.0), "windup": 0.8, "active": 0.45, "recover": 0.2,
					"damage": 2, "speed": 18.0, "width": 2.0, "track": 0.9, "weight": 2.0, "next": "slam", "tell": Color(1.0, 0.5, 0.1)},
			},
		},
	}
