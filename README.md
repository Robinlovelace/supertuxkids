# SuperKidsKarts

SuperKidsKarts is a kid-friendly radio-control (RC) controller trainer and multiplayer kart game inspired by SuperTuxKart.

## Core Goals

Real RC driving uses a stationary viewpoint from a driver's stand rather than a behind-the-kart chase camera. When a car drives toward the driver, steering right moves the car left on screen. SuperKidsKarts is built around teaching that mental model safely and playfully before moving into fun races.

Key features:

- Stationary driver-stand camera modes (fixed overhead and gentle pan/zoom, plus an optional chase camera for comparison)
- USB-HID RC transmitter support targeting RadioMaster and Jumper T12 controllers (configurable channel mapping, deadzones, expo, speed caps, calibration), alongside standard gamepads, keyboard, and Android touch twin-stick controls
- Progressive interactive tutorial mode with live on-screen stick visualisers, car-relative turning aids, soft track walls, and gentle kid-friendly speeds
- Local shared-screen multiplayer (2 to 4 players on a single stationary camera without split-screen confusion) and network multiplayer with playful power-ups
- Multi-engine evaluation spikes to pick the cleanest, fastest-iterating stack for Linux, Windows, macOS, and Android

## Repository Layout

- `docs/` - architecture notes, SuperTuxKart audit, game design, engine evaluation, and local environment audit (`docs/ENVIRONMENT.md`)
- `spikes/` - parallel playable engine prototypes built against a shared benchmark contract
- `game/` - production SuperKidsKarts implementation once the winning stack is chosen
- `tests/` - automated input, simulation, and headless visual regression tests
- `packaging/` - release scripts, desktop metadata, udev rules, and platform packaging configs
- `.github/workflows/` - continuous integration and cross-platform release workflows
