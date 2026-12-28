# Cronos: The New Dawn – UEVR VR Profile

A full motion-controller VR conversion of Cronos: The New Dawn for UEVR, with visible hands or full IK arms (optionally with your whole body and legs), guns that shoot where you point them, two-handed aiming, body holsters, roomscale turning, a head-mounted or hand-held flashlight, punch melee, trap mines aimed with your hand, gravity boots in first person and an in-game VR tutorial. Special thanks to praydog, jbusfield (for his libs framework, HUD inspiration), Lukasblaster (HUD inspiration) DJ and Keyser-Soze!

![Cronos VR](screenshots/cronosvr.png)

## IMPORTANT!

- **Easiest:** download `CronosVR_Launcher.exe` from the [latest release](https://github.com/letmein-vr/CRONOS_UEVR/releases/latest). It installs the profile and a matching UEVR build, starts the game and injects VR for you (see [Installation](#installation)).
- Manual install: use the `UEVR.zip` from the [latest release](https://github.com/letmein-vr/CRONOS_UEVR/releases/latest) with the profile from the same release. Since 1.8.3 it carries a backend fix that keeps your hands on the controllers while the gravity boots tilt the view; on other UEVR builds the hands drift off the controllers on walls.
- **Interaction prompts on the latest game patch:** the current Cronos patch added a stereoscopic 3D display mode. In VR the game therefore switches its interaction prompts to 3D icons in the world, but ships without the widget they need, so with UEVR alone no prompts appear. Since 1.7 the profile supplies it (`cronos_3d_prompts.lua`), and the prompts float on the objects in 3D.
- **Lazarus DLC:** supported since 1.8.1. The DLC's multi-mode gun has its own grip poses (Hands and IK Arms), the Gladius and Anvil modes reload by hand like the main game's weapons, and Immersive HUD works with the DLC's own HUD.

## Features

### Hands and arms

- **Two hand modes.** Switch in the Cronos VR panel between **Hands** (the Traveler's hands and forearms on the motion controllers) and **IK Arms** (full arms that reach from the shoulders to your controllers). Both have grip poses for each weapon.
- **IK Arms extras.** The gun stays locked in the IK hand with no lag when you move or turn, the right hand's position on each gun can be adjusted per weapon, and the flashlight sits on the IK forearm.
- **Body and legs (optional, IK Arms).** Look down and see the Traveler's own suit: chest, hips and legs under your arms, walking with the game's animations, standing square under you and bending the knees when you crouch for real. Works on the gravity boots and with the Lazarus DLC character. Off by default; switch it on in the panel or on the launcher's Gameplay tab.
- **Roomscale turning.** Turn your body or head in real life and the Traveler turns with you, 1:1, in both hand modes. The game always knows where you are facing, so interaction prompts appear for what you look at. The right stick still turns as usual.

### Weapons and combat

- **Weapon in hand.** The current weapon sits in your right hand and stays solid all the time, also up close, while reloading and after melee. Bullets come out of the barrel of every gun and never hit you, thanks to a small native plugin (CronosAimFix.dll, source in `source/CronosAimFix`).
- **Two-handed aiming.** Bring your left hand to the gun's fore-grip and hold the grab button (left grip by default, or left trigger); the gun then pivots between both hands. Works in both hand modes.
  - The left hand glides smoothly onto the gun and back to your controller (adjustable, or snap).
  - Each weapon has its own grip point, grab and release distance, and left-hand placement.
  - The left-hand grip pose can be captured per weapon from the game's own animation.
  - Optional debug spheres show the grip point and the flashlight toggle zone while tuning.
- **Weapon reticule.** The game's reticle for the current weapon mode is shown in the world along the barrel, exactly where shots go (also while two-handing). It is white, keeps the same apparent size at any distance, and its brightness, size and maximum distance are adjustable.
- **Weapon recoil.** Every shot kicks the gun in your hand (on/off in the panel).
- **Holsters.** Reach to a spot on your body and press the right grip to switch weapons: right hip = slot 1, right shoulder = slot 2, left shoulder = slot 3, left hip = slot 4. A short buzz tells you your hand is on a holster. The d-pad still selects slots too.
- **Manual reload.** Reloading is done by hand, for every weapon mode. Press reload (or run dry): the old magazine drops out, a new one waits at your left hip. Take it with the left grip and push it into the gun; a glowing dot shows where it goes (on/off in the panel).
  - Handgun and Auto Gun: cartridge. Smart Gun and Heavy Rifle: the slide magazine, pushed back onto the gun from the front. Spread Gun and Double Barrel: shell by shell into the loading window under the gun (pull the trigger to stop early). Annihilator: the bolt, laid in at the back.
  - Each mode learns how it reloads from the game's own reload animation (the magazine, the grip and finger pose, the insert stroke, the parts that open), so the left hand holds it the way the game does. The learned data ships with the profile; a mode it has not seen yet reloads normally once and then learns it.
  - The ammo is taken from your reserve as in the game.
- **Punch melee.** Punch forward with the right controller to trigger the punch attack. The punch speed needed is adjustable.
- **Trap mines from the hand.** Hold the left grip to bring up a trap mine, point the right controller where you want it and release; the arc and the throw follow the controller.

### Flashlight

- **Head-mounted (default).** The light sits on your head and shines where you look. Bring your left controller to your head and press the left grip to switch it on or off.
- **On the left arm.** The flashlight follows your left hand (offset tunable per weapon). Put your right hand to it and press the right grip to switch it on or off.

### Cutscenes and traversal

- **Gravity boots in first person.** Wall walking, switching walls and gravity jumps stay in first person with your hands and gun: the view tilts with the surface you stand on, over edges and through jumps. Hold the left trigger and point the gun at a pad (the reticule turns green on a pad you can reach), then press A to jump. Shooting, holsters and manual reload all work on the walls. The old third person view is one checkbox away (Roomscale section).
- **Cinematic handling.** Cutscenes, vents, squeezing through gaps and ladders hand the camera to the game and give it back afterwards. On entry the view is recentred to where you are facing, and on exit it picks up from where you look, so there is no snap even after a lot of physical turning.

### Camera and comfort

- **First-person 6DOF** with the eye placed on the Traveler's head.
- **Head-locked UI.** The HUD follows your view.
- **3D interaction prompts.** Pick-up and use prompts float on the objects themselves, in 3D (on the latest game patch).
- **Immersive HUD (optional).** Health on your left hand, ammo on the gun, the rest of the HUD in view. Off by default; switch it on in the panel.
- **Spatial audio from the headset.** Sound is heard from your head position.

### VR tutorial

- **In-game tutorial.** Picture pages that explain the VR controls. It opens at every start until you close it (B, or the eye gesture below while the first page shows), finish it, or press Y (don't show at startup); a fresh install or launcher update shows it again. Bring your left controller up to your eyes and pull the left trigger to open it again at any time; the game pauses while it is open. A = start / next, X = back, B = close, Y = don't show at startup.

## Controls

| Action | Input |
|---|---|
| Move | Left stick |
| Turn | Right stick, or turn in real life |
| Fire | Right trigger |
| Two-hand a gun | Left hand to the gun's fore-grip, hold left grip (or left trigger, see the panel) |
| Punch | Punch forward with the right controller |
| Trap mine | Hold left grip, aim with the right controller, release to throw |
| Gravity jump | On the gravity boots: hold left trigger, point the gun at a pad (reticule turns green), press A |
| Manual reload | Reload as usual, take the magazine / shell / bolt from your left hip with the left grip, push it into the gun |
| Switch weapon (holsters) | Right grip at the right hip (1), right shoulder (2), left shoulder (3) or left hip (4) |
| Flashlight on / off | Head-mounted: left controller to your head, left grip. On the arm: right hand to the left-arm flashlight, right grip |
| VR tutorial | Left controller to your eyes, pull the left trigger |
| HUD interaction prompts | Right stick up / down |

The D-pad is mapped to the left controller (HMD + left stick); you can change this in UEVR's input settings.

![Cronos VR controls](screenshots/cronosvrcontrols.png)

## Installation

### With the Cronos VR Launcher (recommended)

1. Download `CronosVR_Launcher.exe` from the [latest release](https://github.com/letmein-vr/CRONOS_UEVR/releases/latest) and run it. Nothing else is needed: it carries the profile and a tested UEVR build.
2. Pick your options. The **VR** tab has the headset runtime (OpenXR / OpenVR), resolution scale and turning; the **Gameplay** tab has the main Cronos VR panel options (hand mode, body and legs, two-handed aiming, recoil, HUD, holsters, flashlight, reticule, tutorial).
3. Press **LAUNCH**. The launcher installs or updates the profile, saves your options, starts the game through Steam and injects UEVR once the game window is up (after a short countdown; **Inject now** skips it).

Good to know:
- An existing profile is backed up to `%APPDATA%\UnrealVRMod\Backups` before an update, and your panel settings are carried over. The VR tutorial pops up again after an update, so you see what's new; close it once and it stays closed.
- The launcher checks GitHub for newer profile releases and offers them with one click.
- If the game is already running without VR, the button becomes **INJECT VR**.
- Advanced tab: inject delay, closing the launcher after injecting, automatic profile updates, starting the game exe directly instead of Steam.
- Everything can still be changed in game from the UEVR menu (Cronos VR panel).

### Manual

1. Install the latest UEVR nightly (see above).
2. Import the release profile in UEVR (or copy the files into `%APPDATA%\UnrealVRMod\Cronos-Win64-Shipping`, including the `plugins` folder).
3. Start the game and inject UEVR.

## Tuning

Everything is adjustable in the UEVR overlay, without editing files. All settings are in one **Cronos VR** panel:

- **Hands** – Hands or IK Arms.
- **Body and Legs** – on/off (needs IK Arms), forward / back and up / down position, square stance while standing, and hips that stay put when you only turn your head.
- **Two-Handed Aiming** – on/off, left-hand glide time, grab button, hiding the grab button from the game, snapping the left hand to the grip.
- **Weapon Recoil** – on/off.
- **Immersive HUD** – on/off.
- **Holsters** – on/off (zone positions and size under Dev Config).
- **Roomscale** – roomscale turning, body follows head 1:1, head pitch driving the game's view, gravity boots in first person (off = third person body) and aiming gravity jumps with the gun (off = head).
- **Flashlight Spotlight** – head-mounted or on the left arm, spotlight position and rotation, saved per weapon.
- **VR Tutorial** – show it now, the eye gesture on/off, pausing on/off, and showing it again at the next start.
- **Weapon Reticule** – on/off, brightness, max distance, constant apparent size, size.
- **Melee** – the punch speed needed to trigger a punch.
- **Manual Reload** – on/off, racking on/off and the well dot on/off (hip pouch position, grab and insert distances, glide times, finger pose, dot size / colour, haptics and per-weapon hold / seat offsets under Dev Config; re-learning a weapon mode under Manual Reload - Analysis).
- **Dev Config** – per-weapon grip points and grab radii, right- and left-hand offsets for both hand modes, left-hand pose capture, debug spheres, the IK flashlight position, the flashlight toggle zone and gun on controller. Weapon values are saved per weapon.

Weapon and flashlight attachment offsets are in the separate **Attachments Config** panel.

## Under the hood

Built on jbusfield's shared uevrlib Lua framework (with its `uevr_utils.dll` and `tarray_helper.dll` plugins). Game-specific logic lives in a few scripts on top of the framework:

- `hands.lua` – Hands / IK Arms modes, weapon and flashlight attachment, cutscene handling, the punch gesture and the weapon reticule. The gun hangs off a component the Traveler owns, so the game still treats it as the player's gun (reloads, not hitting yourself) while it renders like part of your hand (no close-camera dither). In Hands mode that component rides the right controller; in IK Arms mode it rides the IK arm. The muzzle point is moved onto each gun's own barrel socket, and the reticule is traced from it along the barrel.
- `two_handed_integration.lua` – two-handed aiming, per-weapon profiles, the flashlight toggle and the IK weapon lock. The lock places the gun where the IK hand holds it, at the moment the arm is solved, so gun and arms never drift apart.
- `roomscale_turn.lua` – Cronos looks through its own view component rather than the controller rotation, so this script feeds your head direction into it, turns the body with you, keeps the image from turning twice, recentres on cutscene entry and aims trap mines with the right controller. On the gravity boots it works in the frame of the surface you stand on (`cronos/surface_frame.lua`): the view tilts with the capsule, the game's view is set absolutely in that frame, the wall-switch camera cut stays first person, and gravity jumps are aimed at the spot the gun barrel points at.
- `ik_body.lua` – body and legs in IK Arms mode. The game's own animated Traveler stays hidden and only supplies the leg animation; a posed copy of the mesh is put upright under the IK arms every tick, with two-bone leg IK so the feet stay where the animation has them. Head, helmet and forearms are left out.
- `holsters.lua` – the body holster zones (boxes around the head, facing where you look) that turn a right grip press into the matching d-pad weapon slot.
- `vr_tutorial.lua` – the VR tutorial (jbusfield's tutorial lib from his Atomic Heart profile), pages in `data/tutorial/`.
- `cronos_3d_prompts.lua` – the latest game patch builds world-space interaction prompts whenever stereo rendering is on (always under UEVR) but leaves `CronosUISettings.InteractionIconWidget3DClass` empty; this fills it with the game's own `SHInteractionIconWidget3D_BP` at startup, only while it is empty.
- `reload_analyzer.lua` + `cronos/reload_learn.lua` – manual reload, step 1: records the first native reload of each weapon mode (keyed by mode + mesh, e.g. `GravityGun|SK_HandGun_01`: the Multi-Mode Gun is one mesh whose asset changes per mode) and learns the magazine bone, grip, finger pose, seat, insert stroke and opening parts into `data/cronos_manual_reload_auto.json`. Modes with no carried part in their reload (shells, the Annihilator's bolt) use the gun's own round bone.
- `manual_reload.lua` – manual reload, step 2: stops the game's reload animation, shows the magazine as an isolated copy of the gun's mesh (falling, at the hip, in the hand), drives the gun's own bones for the insert, and fills the magazine with the game's own `ReloadAddAmmo` (from the reserve).
- `hmd_audio.lua` – audio listener on the headset.
- `zz_cronos_vr_panel.lua` – builds the single Cronos VR panel from the other scripts' settings.

The native plugin (CronosAimFix.dll) hooks the game's weapon trace calls: shots start at the barrel and follow it, and the player is added to the trace's ignore list. Its source is in `source/CronosAimFix`.

## Credits

- **praydog** – for creating [UEVR](https://github.com/praydog/UEVR) and making these mods possible.
- **jbusfield** – for the [uevrlib](https://github.com/jbusfield/uevrlib) helper libs framework.
- **DJ** – for creating the weapon trace for this game, and the visible crosshair code.
- **Keyser-Soze** – for finding some of the original meshes to hook, and for all the testing help.
