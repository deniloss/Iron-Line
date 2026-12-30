# Godot RTS Camera 3D

A fully-featured configurable 3D RTS Camera for Godot 4 with dragging panning, zooming, zooming to mouse, movement, rotation, orbiting and screen edge panning.

https://github.com/user-attachments/assets/0bdc3203-4c2f-4b59-8399-a620c7450d41

## Controls

- Zoom: mouse wheel
- Drag panning: middle mouse button click and drag
- Orbiting: Alt + right mouse button (Iron Line: right mouse button is the move-order button;
  set `orbit_requires_alt = false` in the camera inspector to restore the original RMB orbit)
- Movement: configurable input actions, recommended "WASD" (in the camera options, change the input actions in the Inspector in the "Input Actions" section)
- Rotation: configurable input actions, recommended "QE" (configurable like above)

The camera runs in `PROCESS_MODE_ALWAYS` and becomes the current camera on `_ready`, so it
keeps working during tactical pause (Iron Line contract).

<img src="rtscamera_options.png" />

## Installation

1. Clone or download the repository
2. Move the `addons/rts_camera_3d` folder to the `addons` folder within your project directory (`res://addons/rts_camera_3d`)
3. Enable the plugin from the `plugins` tab of the Godot editor project settings
