# Brother Tanks

Top-down tank battles for phones (played sideways) and PCs, made with [Godot 4](https://godotengine.org/download) (4.7). Built from **Tank Arena**, the game behind the red door in Game1: the same arena, tanks, bouncing bullets and stage generator, as a standalone game with a campaign, an endless mode, and LAN co-op for two brothers.

## How it plays
- **Menu:** Campaign, Endless (or Space / Enter), LAN Co-op, Quit (not on the web).
- **The arena:** 19 × 13 cells, wide to fit a phone held sideways, in the middle of the screen with the stats and your thumbs on either side. You roll in from the red doorway in the left wall. Enemy tanks come through the three doors on the other walls. Shells bounce twice; **ricochets hurt you too** (and your brother).
- **Tiles:** stone (shells bounce), wooden crates (one shell breaks them, 2 pts), **water** (tanks can't cross it, shells fly over), **explosive barrels** (shoot one and everything within about 2½ cells is caught: crates, tanks, you, and other barrels, which chain).
- **Enemies:** **Scout** (yellow, slow, 15 pts), **Striker** (teal, faster, bounces its shots once, 25 pts), **Viper** (violet, fastest, 2-shot bursts, hunts for bank shots, 40 pts), **Brute** (steel, slow, takes 3 hits, 60 pts), and the **Warlord** (campaign boss: 16 hits, fires fans of 3 shells, calls for backup at ⅔ and ⅓ health, 500 pts).
- **Campaign:** 10 hand-made levels: Boot Camp, Crate Alley, The Moat, Powder Keg, Bank Vault, Iron Wall, Crossroads, Ambush, The Gauntlet, The Warlord. Beat one to unlock the next (saved). 3 lives per level; lose them and you retry the level. Clearing a level gives 100 × its number.
- **Endless:** a tank more every other stage, up to 7. From stage 7 every fourth tank is a Brute; from stage 10, every other tank is a Viper; from stage 16 there are no more Scouts. Some layouts have barrels. 3 lives; clearing a stage gives 50 × its number.
- **Upgrades (endless):** after every stage, pick 1 of 3 cards (tap it, or press 1 / 2 / 3). They last the whole run:
  - **Rubber Shells** +1 bounce (up to 3) · **Piercing Rounds** shells punch through a tank (up to 2) · **Shield** blocks a hit, recharges each stage (up to 2) · **Quick Loader** reload 25% faster (up to 3) · **Bigger Magazine** +2 shells (up to 2) · **Nitro Treads** drive 15% faster (up to 2) · **Hot Shells** shells fly 20% faster (up to 2) · **Twin Barrels** two shells per shot · **Big Bang** barrels blow up 40% bigger (shared, up to 2) · **Spare Tank** +1 life (shared). Best score and furthest stage are saved (`user://brother_tanks.cfg`, which also keeps campaign progress).

## LAN co-op
Two computers on the same Wi-Fi or network:
1. Both open **LAN CO-OP**. One clicks **HOST A GAME** (that's the red brother).
2. The other sees the host under *Games on your network* and clicks **JOIN** (blue brother). If it doesn't show up, type the IP the host's screen shows and press **JOIN**.
3. The host picks **Play Endless Together** or a campaign level (any level the host has unlocked).

Co-op rules: the brothers share **5 team lives**, and there are two brother moves:
- **Supercharge:** fire through your brother. Your shell doesn't hurt him; it comes out the other side big and gold, 25% faster, hits for 2, and punches through two tanks. (Your *own* ricochets still hurt you.)
- **Revive:** when a brother goes down he leaves a smoking wreck. Park next to it for 1.5 seconds and he's back, right there, for free. Nobody gets to him within 8 seconds and it costs a team life (he rolls in at the door); with no lives left the wreck just waits for you. Both down with nothing left is game over. Downed brothers come back at the next endless stage anyway.
- Each brother picks his own upgrade between endless stages; the next stage starts when both have picked. Co-op endless sends 2 extra tanks a stage. Esc opens the menu without pausing (the other brother's still playing). The host's Space / Esc picks what's next after a round; the joining brother waits for the host. If the brother leaves, the host carries on alone; if the host leaves, the brother goes back to the menu.

**Windows firewall:** the first time you host (or join), Windows asks whether to let Godot / Brother Tanks use the network. Allow it on both computers, for **both Private and Public** networks if your Wi-Fi is set to Public (Settings → Network → Wi-Fi shows which), or the brothers won't find each other. Ports: game **24680 UDP**, discovery **24681 UDP**.

**Finding games:** the LAN screen asks "anyone hosting?" once a second, as a broadcast and also directly to every address on its /24 subnet (broadcasts alone often get lost on PCs with several network adapters, and on Wi-Fi). The host answers directly. A guest Wi-Fi with *client isolation* blocks every device from seeing the others: use the main network.

How it works: the host runs the whole game. The joining brother sends only their controls (60 times a second) and draws the world the host sends back (60 snapshots a second, packed into 16-bit numbers so each fits in one packet). Score, the map changing, banners and end-of-round messages go separately, on a reliable channel. All the network code is in `scripts/net.gd`; the host and client halves of the game are at the bottom of `scripts/tank_game.gd`.

**Controls:** WASD / arrows to drive, mouse to aim, left click or Space to shoot (5 shells, reloading one at a time), Esc to pause. On a touchscreen: the left thumb drives and the right thumb aims; lift it to fire (a quick tap fires straight ahead). The **II** button in the top right pauses.

## How to run
Open Godot → **Import** → pick this folder's `project.godot` → **Import & Edit** → **F5**.

Smoke test (the menu's screens; endless: stage 1, a late stage, pause, game over; upgrades, supercharged shells, shields and revives; then every campaign level, barrels and the Warlord included; fails on any script error):
`godot --headless --path . -s res://tests/smoke_test.gd`

LAN test (two copies of the game on one PC playing together, upgrade picks and wrecks included; run each line in its own terminal, host first):
`godot --headless --path . -s res://tests/net_test.gd -- host`
`godot --headless --path . -s res://tests/net_test.gd -- client`

To try LAN co-op on one PC: in the editor, **Debug → Customize Run Instances → Enable Multiple Instances**, set 2, then F5. Host in one window, join `127.0.0.1` in the other.

## Project layout
- `scripts/game.gd` – autoload `Game`: the mode being played, the run's score, the saved best and campaign progress, touch detection, and fades between the menu and the game
- `scripts/net.gd` – autoload `Net`: hosting, joining, finding games on the LAN, and every network message
- `scripts/campaign.gd` – the 10 campaign levels as 19 × 13 text maps (legend at the top of the file: edit them or add more)
- `scenes/menu.tscn`, `scripts/menu.gd` – the title menu (main, campaign level select, LAN lobby), with a few tanks roaming the background
- `scenes/tank_game.tscn`, `scripts/tank_game.gd` – the game loop (from Game1's `tank_arena.gd`): arena, players, enemies and their aiming, bullets, barrels, stages and levels, and the LAN host/client sync
- `scripts/tank_hud.gd` – score, lives, stage, shells, upgrades, banners, the upgrade cards, pause menu, and the game over / level clear / level failed panel (from Game1's `tank_hud.gd`)
- `scripts/ui/virtual_joystick.gd` – the touch sticks (from Game1)
