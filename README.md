# Zombie X

First-person wave-survival zombie shooter for Android, built with Godot 4.3.

## Get the APK (no installs needed)
1. Create a new GitHub repository and upload **all files in this folder** (keep the folder structure,
   including the hidden `.github` folder).
2. Open the repo's **Actions** tab -> **Build Android APK** -> **Run workflow** (it also runs on every push).
3. When it finishes (about 5-10 minutes), open the run and download the **ZombieX-apk** artifact.
4. Unzip it, copy `ZombieX.apk` to your phone and install it (allow "install unknown apps" if asked).

This is a *debug* APK (signed with a throw-away debug key): fine for playing and sharing with friends.
A Play Store release needs your own keystore - ask and I'll add that to the workflow.

## Controls (Android)
- Left side: drag = move (push all the way = sprint)
- Right side: drag = look
- FIRE (hold to keep firing the rifle) / JUMP / RELOAD / GUN (switch weapon) / LIGHT (flashlight) / II (pause)

Desktop testing in the Godot editor: WASD, mouse, left click, R reload, Q switch gun, F flashlight, Space jump, Esc pause.

## Gameplay
- Waves get bigger and faster. Walkers, then runners (wave 3+), then heavy tanks (wave 5+).
- Headshots do 2-3x damage. Zombies sometimes drop ammo and medkits; clearing a wave refills some ammo and health.
- Shotgun unlocks at 800 points, rifle at 2600 points.

## Tuning
- `scripts/player.gd` -> `WEAPONS` (damage, fire rate, ammo, recoil)
- `scripts/zombie.gd` -> `setup()` (speed, health, damage per type)
- `scripts/main.gd` -> `_start_wave()` (zombies per wave), environment (`_build_environment`) for fog/darkness
- Graphics button on the main menu: LOW / MEDIUM / HIGH (shadows, anti-aliasing, resolution)

## Credits (required by the CC BY 4.0 licenses, also shown in-game)
- Map "Fps Tdm Map" by Riyan - https://sketchfab.com/3d-models/fps-tdm-map-b4f318d2de4749a59b63c66c6a274585
- "Zombie" by Giuseppe (losko) - https://sketchfab.com/3d-models/zombie-c3601a06fc3345d29fe0bbd329fe7541
- "SPAS Shotgun" by TORI106 - https://sketchfab.com/3d-models/spas-shotgun-fea7b12a18d24b8da18d8019f82496b9
