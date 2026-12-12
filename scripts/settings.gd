extends RefCounted
## Global, runtime-tweakable settings (survive scene reloads because they are static).

static var lock_on_enabled: bool = false
static var mouse_sensitivity: float = 0.0025
static var invert_y: bool = false
static var show_health_orbs: bool = true  # row of HP spheres above the player
static var stamina_enabled: bool = false
static var hitstop_enabled: bool = false  # brief freeze-frame when you land a hit (can read as stutter)
static var fluid_dodge: bool = true  # fast chainable dodges on press; off = classic souls roll on release  # off = unlimited stamina, every action always available

# --- Difficulty knobs (applied on top of species.gd data) ---
static var enemy_hp_mult: float = 1.5        # 2 HP -> 3, 4 -> 6, 10 -> 15
static var enemy_damage_mult: float = 1.5    # rounded up: 1 -> 2, 2 -> 3, 3 -> 5
static var fixed_camera: bool = true         # 2D-style fixed 45-degree view that follows you (off = free orbit camera)
static var camera_auto_follow: bool = true   # camera swings behind you while you move (great for keyboard-only)
static var responsive_controls: bool = true  # snappier player: shorter recovery, move-cancel, less hitstun
static var stealth_enabled: bool = true  # discretion mode: cover and tall grass hide you from unalerted monsters
static var enemy_windup_mult: float = 0.6    # attack telegraph length (menu slider; lower = less time to react)
static var enemy_recover_mult: float = 0.8   # shorter punish windows
static var enemy_speed_mult: float = 1.2     # movement, lunges and projectiles
static var enemy_cooldown_mult: float = 0.7  # attack more often
