# Controllers

Any controller macOS knows (Xbox, PlayStation, Switch Pro, MFi) works as soon as it is connected, also one turned on
after the game started. The controller used last is the one read, 250 times a second, while the game is the active
app.

The games read a DirectInput gamepad and come with a default joypad layout made for the PS2's buttons; the controller
is presented to them in that order. The launcher's **Controls** row picks the layout: **Classic** plays like the PS2
versions, **Modern** like the Definitive Edition's Modern scheme.

## Classic (PS2)


| Controller | PS2 button | Main uses (all three games) |
|---|---|---|
| Left stick | left stick | move, steer |
| Right stick | right stick | camera and look |
| A | Cross (X) | sprint; accelerate |
| B | Circle | fire, attack |
| X | Square | jump; brake and reverse |
| Y | Triangle | enter and leave vehicles |
| LB | L1 | (game-specific: action, look, horn) |
| RB | R1 | target; handbrake |
| LT / RT | L2 / R2 | weapon switch; look left and right |
| View | Select | camera mode |
| Left stick click | L3 | (game-specific: crouch, horn) |
| Right stick click | R3 | look behind |
| D-pad | D-pad | menus, radio stations, mission and conversation choices |
| Menu | Start | the pause menu |

## Modern (Definitive Edition)

Laid out as the Definitive Edition's Modern scheme (its Xbox control tables). The games themselves only know the PS2
pad, so each button is given the PS2 button its action is on, by where the player is: on foot, in a vehicle, on a
bicycle or in an aircraft (San Andreas), read from the game (the player's in-vehicle flag and vehicle class). Menus keep
the PS2's layout.

The sticks work as in third-person games today: the left stick (or W A S D) moves the player as on the PS2, turning him
to run the way it points, seen from the camera, and the right stick (or the mouse) turns the camera round him without
turning him (up looks up). The triggers are the accelerator and the brake, as far as they are pressed.

- **Right stick: the camera.** It drives each game's own mouse camera, a free orbit camera that also aims freely: on
  foot in all three, and in San Andreas' vehicles (not aircraft, where the mouse would fly). San Andreas' own *Steer
  with Mouse* setting is held off under Modern, since the stick reaches the game as the mouse and would steer.
- **GTA III's and Vice City's car camera.** The PC games have no free camera in vehicles. With Modern, the right stick
  sideways swings the camera round the car, and once it's let go the camera drifts back behind as the car moves (their
  car camera is a "string" that is pulled along behind the car); down looks behind.
- **The mouse (Modern).** On foot it is each game's own free mouse camera. In GTA III's and Vice City's vehicles it now
  looks round the car as in today's games: sideways swings the camera round, up and down raise and lower it, and the
  camera stays where the mouse leaves it until the mouse has been still for a moment and the car is moving, then eases
  back behind. San Andreas has its own mouse camera in vehicles (*Steer with Mouse* is held off under Modern).
- **Look Speed and Invert Look** (launcher rows, kept for each game): the camera's speed (Slowest, Slower, Slow, Normal,
  High, Very High, Highest: `GTA_STICK_LOOK` 350, 500, 650, 900, 1400, 2000, 2800 counts a second; the games' own mouse
  sensitivity also applies) and up
  and down the other way round (`GTA_STICK_INVERT=1`). Invert also applies to Classic, where GTA III's and Vice City's
  own stick look has up looking down.
- **Left stick and W A S D: moving.** With their mouse camera on foot, GTA III's and Vice City's PC controls keep the
  player facing where the camera looks and make him strafe and walk backwards, as a shooter does; San Andreas already
  moved as on the PS2. Under Modern all three move as on the PS2: push left and he turns and runs left, pull back and he
  turns round and runs toward the camera. The PC behaviour comes back while aiming (LT, or the mouse's fire or aim
  button held): he faces where the camera looks and strafes, so the right stick or the mouse aims (San Andreas' one-handed
  guns, the pistols and the SMGs, keep the game's own run-and-aim: the arm aims while CJ runs). Firing with RT or B
  without aiming shoots the way he faces, as on the PS2; the mouse's fire button counts as aiming, so with the mouse the
  shots go where the camera looks, as in the PC games. With a melee weapon in hand (fists, a bat, a knife...) LT and the
  mouse's buttons never turn him to the camera: he keeps running the way the stick points and LT locks on as on the PS2. (gta3_mode.c `gate`: the tests behind the camera turning the
  player, the strafing walk and the strafing control answer no under Modern while not aiming.)
- **The camera follows.** It stays where the right stick or the mouse leaves it; once neither has turned it for two
  seconds while the player runs, it eases round behind him, slowly (at most about 35 degrees a second, so running
  sideways makes a wide arc), not while aiming or firing, not when he runs toward the camera, and never up or down.
- **The triggers: the accelerator and the brake.** In cars, motorbikes, boats and aircraft RT and LT work as far as
  they are pressed: a light touch creeps, all the way is full. The games read the PS2's pressure-sensitive Cross and
  Square as 0 to 255 (the gas and brake pedals are that over 255) but the PC games only ever got 255 from a button;
  under Modern their accelerator and brake answer the trigger's travel. A (nitrous) or the keyboard's W/S or arrow keys
  held still give full. Analog triggers: Xbox and PlayStation controllers; a controller whose triggers are buttons
  (Switch Pro) gives full or nothing, as before. Bicycles keep the PS2's tap-to-pedal on A.

| Controller | On foot | Cars, motorbikes, boats | Bicycles (San Andreas) | Aircraft (San Andreas) |
|---|---|---|---|---|
| RT | attack | accelerate (as far as pressed) | — | ascend, thrust (as far as pressed) |
| LT | aim, target (faces the camera) | brake, reverse (as far as pressed) | — | descend (as far as pressed) |
| RB | phone, swap weapons, reset camera | handbrake | handbrake | rudder right |
| LB | next weapon | fire | bunny hop (hold: higher) | rudder left |
| A | run (hold), sprint (tap) | nitrous | pedal (hold), pedal faster (tap) | main weapon |
| B | attack | look right | fire | other weapon |
| X | jump, climb | look left | brake | — |
| Y | enter a vehicle | leave | leave | leave |
| Left stick click | crouch | horn, siren | bell | landing gear |
| Right stick click | look behind | look behind | look behind | look behind |
| D-pad up | (as the PS2) | sub-missions | (as the PS2) | sub-missions |
| D-pad right | (as the PS2) | radio station | (as the PS2) | radio |

As in the Definitive Edition, a bicycle is pedalled with A: holding it pedals, tapping it pedals faster, as the
originals' tap-to-go-faster works (the trigger would make that a hold). The Definitive Edition's weapon and radio wheels
have no counterpart in these games: LB steps to the next weapon, the D-pad changes station.

## Notes

(The exact actions differ a little between the three games, as on the PS2; each game's Controller Setup shows and
changes its joypad layout.) Under Classic the triggers are buttons, as on the PS2's L2 and R2. Menu is the Escape key,
as the PC versions can't put the pause menu on a pad button.

Vice City's car camera leans into turns by the steering times the speed. With a keyboard, which turns the wheel a little
at a time, the lean stays slight; a stick is at full lock at once, so the camera banked hard in every turn. The lean is
kept off (`GTA_CAR_ROLL=1` brings it back).

Rumble: the PC games never ask DirectInput for force feedback (those calls are logged once if one ever does), so the
controllers don't rumble.

The display stays on while a game is in front: a controller gives macOS no keyboard or mouse activity, so with a pad
alone the display could otherwise go dark mid-game. It sleeps as usual while another app is in front.

How it works: the host reads the controller with Apple's GameController framework (`recomp/host/main.m`) and the
runtime's DirectInput 8 (`recomp/runtime/win32/dinput8.c`) reports it as a gamepad that is always attached; its axes
are −32768..32767 until the game sets a range. The games ask DirectInput about each axis (GetObjectInfo) and then set
it to −2000..2000, which their stick code assumes (× 0.0005, then a 0.3 dead zone); before GetObjectInfo answered, the
sticks came in 16 times too strong, so the slightest push up or down while steering counted as a full one.
`W32_NO_PAD=1` hides it.
