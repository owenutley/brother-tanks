# Brother Tanks

Endless top-down tank battles, made with [Godot 4](https://godotengine.org/download) (4.7). Built from **Tank Arena**, the game behind the red door in Game1: the same arena, tanks, bouncing bullets and stage generator, as a standalone game with a menu and no end.

## How it plays
- **Menu:** Play (or Space / Enter), your best score and furthest stage, Quit (not on the web).
- **The run:** you roll in from the red doorway in the left wall. Enemy tanks come through the three doors on the other walls. Clear every tank and the next stage starts, with a fresh layout of stone and wooden crates. You have **3 lives**: when you're hit you respawn at the red doorway, blinking and invulnerable for 2 seconds.
- **Enemies:** **Scout** (yellow, slow, 15 pts), **Striker** (teal, faster, bounces its shots once, 25 pts), **Viper** (violet, fastest, 2-shot bursts, hunts for bank shots off the walls, 40 pts). Wooden crates are 2 pts, and clearing a stage gives 50 × its number.
- **Endless:** one more tank each stage, up to 14. From stage 10, every other tank is a Viper; from stage 16 there are no more Scouts.
- **Game over:** Space / R plays again, Esc goes to the menu. Your best score and furthest stage are saved (`user://brother_tanks.cfg`).

**Controls:** WASD / arrows to drive, mouse to aim, left click or Space to shoot (5 shells, reloading one at a time), Esc to pause. On a touchscreen: the left thumb drives and the right thumb aims; lift it to fire (a quick tap fires straight ahead).

## How to run
Open Godot → **Import** → pick this folder's `project.godot` → **Import & Edit** → **F5**.

Smoke test (runs the menu, the game, a late endless stage, pause and game over; fails on any script error):
`godot --headless --path . -s res://tests/smoke_test.gd`

## Project layout
- `scripts/game.gd` – autoload `Game`: the run's score, the saved best, touch detection, and fades between the menu and the game
- `scenes/menu.tscn`, `scripts/menu.gd` – the title menu, with a few tanks roaming the background
- `scenes/tank_game.tscn`, `scripts/tank_game.gd` – the game loop (from Game1's `tank_arena.gd`): arena, player, enemies and their aiming, bullets, stages
- `scripts/tank_hud.gd` – score, lives, stage, shells, banners, pause menu and game over (from Game1's `tank_hud.gd`)
- `scripts/ui/virtual_joystick.gd` – the touch sticks (from Game1)
