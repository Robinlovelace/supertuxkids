mod hud;
mod input_hid;
mod scene;
mod sim;

use bevy::{
    prelude::*,
    render::view::screenshot::{Screenshot, ScreenshotCaptured, save_to_disk},
    window::{PresentMode, WindowResolution},
};
use hud::{FpsTracker, setup_hud, update_hud};
use input_hid::LinuxHidJoystick;
use scene::{CameraRigState, SimulationWorld, setup_scene, sync_scene_visuals};
use sim::{
    FIXED_DT, FIXED_HZ, GovernorLevel, MAX_FRAME_DELTA_SECS, pure_pursuit_control,
};
use std::{
    path::PathBuf,
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
    },
    time::Duration,
};

#[derive(Resource, Default)]
struct ActiveControlInput {
    throttle: f32,
    steer: f32,
}

#[derive(Resource)]
struct SmokeTestConfig {
    enabled: bool,
    duration_secs: f32,
    screenshot_path: PathBuf,
    screenshot_at_secs: f32,
    elapsed_secs: f32,
    warmup_secs: f32,
    screenshot_requested: bool,
    screenshot_saved: Arc<AtomicBool>,
    frame_times_ms: Vec<f32>,
    exited: bool,
}

impl SmokeTestConfig {
    fn from_args() -> Self {
        let mut enabled = false;
        let mut duration_secs = 10.0_f32;
        let mut screenshot_path = PathBuf::from("screenshot.png");

        let args: Vec<String> = std::env::args().collect();
        let mut i = 1;
        while i < args.len() {
            match args[i].as_str() {
                "--smoke-test" => enabled = true,
                "--duration" => {
                    if let Some(val) = args.get(i + 1).and_then(|s| s.parse::<f32>().ok()) {
                        duration_secs = val.max(2.0);
                        i += 1;
                    }
                }
                "--screenshot" => {
                    if let Some(val) = args.get(i + 1) {
                        screenshot_path = PathBuf::from(val);
                        i += 1;
                    }
                }
                _ => {}
            }
            i += 1;
        }

        // Fallback screenshot timestamp if orientation flip hasn't triggered earlier
        let screenshot_at_secs = (duration_secs * 0.90).clamp(3.0, 9.2);

        Self {
            enabled,
            duration_secs,
            screenshot_path,
            screenshot_at_secs,
            elapsed_secs: 0.0,
            warmup_secs: 0.5,
            screenshot_requested: false,
            screenshot_saved: Arc::new(AtomicBool::new(false)),
            frame_times_ms: Vec::with_capacity(4096),
            exited: false,
        }
    }
}

fn main() {
    let smoke = SmokeTestConfig::from_args();
    let present_mode = if smoke.enabled {
        PresentMode::AutoNoVsync
    } else {
        PresentMode::AutoVsync
    };

    let mut app = App::new();
    app.insert_resource(ClearColor(Color::srgb(0.54, 0.79, 0.96)))
        .insert_resource(GlobalAmbientLight {
            color: Color::srgb(0.92, 0.96, 1.0),
            brightness: 540.0,
            affects_lightmapped_meshes: true,
        })
        .insert_resource(Time::<Fixed>::from_hz(FIXED_HZ))
        .insert_resource(SimulationWorld::default())
        .insert_resource(CameraRigState::default())
        .insert_resource(LinuxHidJoystick::default())
        .insert_resource(ActiveControlInput::default())
        .insert_resource(FpsTracker::default())
        .insert_resource(smoke)
        .add_plugins(DefaultPlugins.set(WindowPlugin {
            primary_window: Some(Window {
                title: "SuperKidsKarts - Spike 3 (Rust + Bevy 0.20)".to_string(),
                resolution: WindowResolution::new(1280, 720),
                present_mode,
                ..default()
            }),
            ..default()
        }))
        .add_systems(Startup, (configure_time_clamp, setup_scene, setup_hud))
        .add_systems(
            Update,
            (
                gather_inputs,
                sync_scene_visuals,
                update_hud,
                drive_smoke_test,
            )
                .chain(),
        )
        .add_systems(FixedUpdate, fixed_simulation_step);

    app.run();
}

fn configure_time_clamp(mut vtime: ResMut<Time<Virtual>>) {
    vtime.set_max_delta(Duration::from_secs_f32(MAX_FRAME_DELTA_SECS));
}

fn gather_inputs(
    time: Res<Time<Real>>,
    keys: Res<ButtonInput<KeyCode>>,
    mut hid: ResMut<LinuxHidJoystick>,
    mut sim: ResMut<SimulationWorld>,
    mut cam_rig: ResMut<CameraRigState>,
    mut active_in: ResMut<ActiveControlInput>,
    smoke: Res<SmokeTestConfig>,
) {
    // Poll real Linux /dev/input/js* USB-HID device through 5-stage T12 pipeline
    let hid_in = hid.poll(time.delta_secs(), sim.governor.dual_rate_scale());

    if let Some(aux) = hid_in.aux_governor {
        sim.governor = GovernorLevel::from_aux_axis(aux);
    }

    // Speed governor hotkeys: 1 / 2 / 3 / 4 or G to cycle
    if keys.just_pressed(KeyCode::Digit1) {
        sim.governor = GovernorLevel::Turtle25;
    } else if keys.just_pressed(KeyCode::Digit2) {
        sim.governor = GovernorLevel::Cruiser45;
    } else if keys.just_pressed(KeyCode::Digit3) {
        sim.governor = GovernorLevel::Club70;
    } else if keys.just_pressed(KeyCode::Digit4) {
        sim.governor = GovernorLevel::Turbo100;
    } else if keys.just_pressed(KeyCode::KeyG) {
        sim.governor = sim.governor.next();
    }

    // Camera mode cycle: C or HID button
    if keys.just_pressed(KeyCode::KeyC) || hid_in.camera_just_pressed {
        cam_rig.mode = cam_rig.mode.next();
    }

    // Quick reset: R or HID button
    if keys.just_pressed(KeyCode::KeyR) || hid_in.reset_just_pressed {
        sim.player = sim::KartPhysics::player_start();
        sim.race.reset();
    }

    // Keyboard driving (WASD or Arrow keys)
    let mut kb_throttle = 0.0_f32;
    if keys.pressed(KeyCode::KeyW) || keys.pressed(KeyCode::ArrowUp) {
        kb_throttle += 1.0;
    }
    if keys.pressed(KeyCode::KeyS) || keys.pressed(KeyCode::ArrowDown) {
        kb_throttle -= 1.0;
    }

    let mut kb_steer = 0.0_f32;
    if keys.pressed(KeyCode::KeyD) || keys.pressed(KeyCode::ArrowRight) {
        kb_steer += 1.0;
    }
    if keys.pressed(KeyCode::KeyA) || keys.pressed(KeyCode::ArrowLeft) {
        kb_steer -= 1.0;
    }

    if smoke.enabled && kb_throttle == 0.0 && kb_steer == 0.0 && !hid_in.active_from_hid {
        // Scripted smoke-test RC demonstration driving around the oval
        let (t, s) = pure_pursuit_control(
            &sim.player,
            sim.governor.max_forward_speed() * 0.92,
            -0.85,
            0.09,
        );
        active_in.throttle = t;
        active_in.steer = s;
    } else if hid_in.active_from_hid {
        active_in.throttle = hid_in.throttle;
        active_in.steer = hid_in.steer;
    } else {
        active_in.throttle = kb_throttle;
        active_in.steer = kb_steer;
    }
}

fn fixed_simulation_step(
    active_in: Res<ActiveControlInput>,
    mut sim: ResMut<SimulationWorld>,
) {
    let prev_pos = sim.player.pos;
    let gov = sim.governor;
    sim.player
        .step(active_in.throttle, active_in.steer, gov, FIXED_DT);
    let curr_pos = sim.player.pos;
    sim.race.update(prev_pos, curr_pos, FIXED_DT);

    // Looping AI pace kart on outer lane using the exact same Ackermann physics
    let (ai_t, ai_s) = pure_pursuit_control(&sim.ai, 5.8, 1.25, 0.09);
    sim.ai.step(ai_t, ai_s, GovernorLevel::Cruiser45, FIXED_DT);
}

fn drive_smoke_test(
    mut commands: Commands,
    time: Res<Time<Real>>,
    sim: Res<SimulationWorld>,
    mut smoke: ResMut<SmokeTestConfig>,
    mut exit: MessageWriter<AppExit>,
) {
    if !smoke.enabled || smoke.exited {
        return;
    }

    let dt = time.delta_secs();
    smoke.elapsed_secs += dt;

    // Record steady-state frame times after brief shader/swapchain warmup
    if smoke.elapsed_secs >= smoke.warmup_secs && dt > 0.0 {
        smoke.frame_times_ms.push(dt * 1000.0);
    }

    // Trigger Bevy built-in primary-window screenshot once kart is rounding the West turn
    // heading TOWARD the driver's stand (demonstrating CP progression + TOWARD - FLIP! + active steering)
    let ready_for_shot = !smoke.screenshot_requested
        && (smoke.elapsed_secs >= smoke.screenshot_at_secs
            || (smoke.elapsed_secs >= 3.0
                && sim.race.cleared_count() >= 2
                && sim.orientation == sim::OrientationState::TowardFlip));
    if ready_for_shot {
        smoke.screenshot_requested = true;
        let out_path = smoke.screenshot_path.clone();
        let saved_flag = Arc::clone(&smoke.screenshot_saved);
        commands
            .spawn(Screenshot::primary_window())
            .observe(move |captured: On<ScreenshotCaptured>| {
                let mut saver = save_to_disk(out_path.clone());
                saver(captured);
                saved_flag.store(true, Ordering::SeqCst);
            });
    }

    let steady_elapsed = smoke.elapsed_secs - smoke.warmup_secs;
    if steady_elapsed >= smoke.duration_secs && smoke.screenshot_saved.load(Ordering::SeqCst) {
        smoke.exited = true;

        let mut sorted = smoke.frame_times_ms.clone();
        sorted.sort_by(|a, b| a.total_cmp(b));
        let n = sorted.len().max(1);
        let sum_ms: f32 = sorted.iter().sum();
        let avg_ms = sum_ms / n as f32;
        let avg_fps = 1000.0 / avg_ms.max(1e-4);
        let p50_ms = sorted[n / 2];
        let p95_ms = sorted[((n as f32 * 0.95) as usize).min(n - 1)];
        let p99_ms = sorted[((n as f32 * 0.99) as usize).min(n - 1)];

        println!(
            "SMOKE_TEST_RESULT frames={} steady_secs={:.2} avg_fps={:.2} avg_ms={:.3} p50_ms={:.3} p95_ms={:.3} p99_ms={:.3} lap={} cp={}/4 orientation={:?} screenshot={}",
            n,
            steady_elapsed,
            avg_fps,
            avg_ms,
            p50_ms,
            p95_ms,
            p99_ms,
            sim.race.lap,
            sim.race.cleared_count(),
            sim.orientation,
            smoke.screenshot_path.display()
        );
        exit.write(AppExit::Success);
    }
}
