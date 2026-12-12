# Monster Fight Prototype (Godot 4.7)

Souls-like third-person combat against a roster of short-lived "pocket monsters".
All art is procedural Y-axis billboard quads, so the project runs with no assets.

Open the folder in Godot and press **F5**.

## Controls
| Action | Keyboard only | Mouse | Gamepad |
|---|---|---|---|
| Move | WASD | | Left stick |
| Turn camera (fixed view: 45° steps) | Q / E, or the left/right arrows | | Flick right stick |
| Free camera only | U / O or the arrows (up/down tilt) | Mouse | Right stick |
| Light attack (3-hit combo; air slash while jumping) | J | LMB | RB |
| Heavy attack | K | RMB | RT |
| Dodge roll (i-frames) / backstep (chainable with fluid dodge) | tap Shift or L | | tap B |
| Sprint | hold Shift / L (or Ctrl) | | hold B (or L3) |
| Jump | Space | | A |
| Drink flask (+3 HP) | F | | X |
| Lock-on (enable in menu) / recenter camera | I or Tab | MMB | R3 |
| Menu (navigate with arrows, Enter to select) | Esc | | Start |
| Restart | R | | Back |

**Camera style** (menu): the default is a **fixed 45° camera**. It looks down from a set angle about 14 m away and just follows you, like a 2D action game. Press **Q / E** (or the left/right arrows, or flick the right stick) to turn the view 45° at a time. W is always up on screen. Lock-on still aims your attacks at the target without turning the view. Untick it for the free orbit camera described below.

The game is fully playable on keyboard alone. Your left hand moves, jumps, rolls and heals, with Q / E to turn the view. Your right hand rests on J K L for attacks and dodge. In the free camera, the camera also swings behind you as you move ("Camera swings behind you" in the menu, on by default), and U / O turn it by hand. The camera waits 0.8 s after you last turned it by hand, and it won't spin around when you run toward it.

## Reading monsters
- While a monster winds up, **a ground marker fills in**. The hit lands when the marker is full. The sprite also glows with the attack's colour.
- After attacking, a monster turns **grey**. That's its recovery, and the moment to punish it.
- Bristleboars stun themselves if their charge hits a rock.
- The Gloomhorn always follows its swipe with a second swipe and then a slam, and its leap is followed by a slam. Below half HP it gets faster.
- Uncommon and rare kills give you back one flask.
- **Jumping** clears slam shockwaves and low lunges. A Pebblit bite is easy to jump; a boar charge needs tight timing. Swipes still hit you in the air.

## Area & difficulty
- The area starts with 10 random packs plus one guaranteed Gloomhorn, one Shadowcat and two Sporemoth swarms. Sporemoths now come in swarms of 3–5 and are the second most common species.
- **Roaming:** each pack wanders up to 7 m around a shared centre. Each time a member picks a new spot, there's a 30% chance the whole pack moves on 8–16 m. Packs drift across the whole map, so the same spot can be quiet one minute and busy the next. "Home" for losing interest is wherever the pack currently is. **Monsters respawn:** every 12 s, if the population has dropped, a new pack appears at least 28 m from you. The HUD shows how many monsters are around and how many you've killed.
- **Monsters hunt each other.** Each one targets the closest of you or another species. It notices other species at 60% of its aggro range, and it slightly prefers you. A monster hit by another species fights back, and its pack joins in. Only kills you make count for the dex and flasks.
- **Discretion mode** (on by default, menu checkbox): monsters that haven't spotted you can't notice you when you're behind cover or in tall grass.
  - **Cover:** monsters see you only in a clear line of sight from their eyes; rocks, trees and walls block it.
  - **Tall grass:** the dark patches with grass tufts hide you completely, unless you attack from inside them or you're on a rock or mid-jump above the grass.
  - **Too close:** within 2 m a monster always notices you.
  - **Once spotted:** a monster keeps following you into grass or behind rocks, and gives up only by the rules below.
  - **HUD:** shows **HIDDEN** (green) when you're concealed in grass and **SPOTTED** (red) while any monster is after you.
- **Losing interest:** a monster gives up and walks home if any of these happen:
  - Its target gets farther than 1.8× its aggro range.
  - It strays more than 30 m from home.
  - 10 s pass without it landing or taking a hit.

  It then ignores that target for 6 s, so you can break off a fight by running away.
- **Responsive controls are on by default** (menu checkbox; off = the classic, heavier souls-like timing):

  | | Responsive | Classic |
  |---|---|---|
  | Attack recovery | 30% shorter | Full length |
  | Leaving a swing early | Pushing the stick cancels the second half of the recovery | Only into a combo hit, a roll or a flask |
  | Heavy attack windup | 0.30 s | 0.40 s |
  | Aiming a swing | You can steer it with the stick during the windup | Locked once started |
  | Hitstun | 0.25 s | 0.4 s |
  | Flask | 0.7 s, heals at 0.4 s, slow walk | 1.0 s, heals at 0.55 s, crawl |

- **Fluid dodge is on by default.** The roll starts as soon as you press the button (hold it to sprint afterwards), is shorter and faster, and you can steer it. From 0.2 s in, you can cancel it into another roll, an attack or a jump. Turn "Fluid dodge" off in the menu for the classic roll that fires when you release the button.
- **Shadowcat** (uncommon, at least one per run): a dark rival swordcat that uses your exact numbers. It walks at 4.6, sprints at 7.4 when far away, and turns as fast as you. Its 3-hit combo and heavy have your attack frames, it has a jumping slash, and it uses the fluid dodge. The global difficulty multipliers don't apply to it, except for HP. When you start a swing near it, it has a 75% chance to roll away (with i-frames) and counter at once. It can chain dodges after 0.2 s, and it can cancel its recovery into a dodge after 35%, like you. It can't roll in the middle of its own attack, so the gap right after its combo is your opening.
- **Friendly fire:** every monster attack also hurts other monsters: swipes, slams, dashes and orbs. Allies are monsters of the same species, and the AI tries not to hit them in four ways:
  - It won't start an attack whose zone covers an ally. It picks another attack, or circles around you to find a clear line.
  - It cancels a windup if an ally steps into the zone during the first 70%.
  - It stops a combo early rather than hit a friend with the next swing.
  - It moves out of an ally's telegraph. Shadowcats roll out of it.

  Mistakes still happen, mostly a friend running into a dash at the last moment, and you can use that: pull a pack into a Gloomhorn slam.
- **Pebblits hop:** if you stand on a rock, they jump up after you, and their bite becomes a leaping bite. Jumping over a bite on flat ground still works.
- **Hit-stop is off by default.** That's the brief freeze when you land a hit, and in busy fights it can feel like frame drops. Turn it on in the menu if you like the extra impact.
- **Stamina is off by default**, so every action is always available. Turn it back on in the Esc menu ("Use stamina").
- You have 8 HP and 2 flasks. Rolls cost more stamina, and their i-frames are shorter than before.
- **Attack warning length:** a menu slider sets how long monsters telegraph before an attack lands. It runs from x0.3 to x1.5 of each attack's base windup, and the default is x0.6 (it was x0.8). Changes apply immediately. Shadowcat ignores it and keeps its player-speed swings.
- The other global difficulty multipliers (enemy HP, damage, recovery, speed, cooldown) are in `scripts/settings.gd`.

## Files
- `scripts/species.gd` holds every monster's data (HP, speed, attacks, timings, combos). Change this file to tune or add species.
- `scripts/player.gd`: player state machine, attack table, stamina and i-frames.
- `scripts/enemy.gd`: monster AI, telegraphs, poise and stagger.
- `scripts/camera_rig.gd`: orbit camera and lock-on.
- `scripts/game.gd`: arena and pack spawner. `scripts/hud.gd`: UI and pause menu.
- `scripts/sprite_factory.gd`: procedural pixel sprites. To use real art, replace `creature_texture()` with your own textures.
