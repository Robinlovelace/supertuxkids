//! Crisp Bevy UI RC Trainer HUD:
//! - Top telemetry strip: Lap, CP x/4, Lap Time, Orientation Badge (AWAY / SIDEWAYS / TOWARD - FLIP!),
//!   Speed u/s, Speed Governor, Camera Mode, Live FPS / frame-time, HID status.
//! - Bottom dual-stick T12 gimbal visualiser: Left Throttle well + Right Blue/Orange Steering well.

use crate::{
    input_hid::LinuxHidJoystick,
    scene::{CameraRigState, SimulationWorld},
    sim::OrientationState,
};
use bevy::prelude::*;
use std::collections::VecDeque;

const GIMBAL_BOX_PX: f32 = 132.0;
const GIMBAL_DOT_PX: f32 = 18.0;
const GIMBAL_TRAVEL_PX: f32 = 46.0;

#[derive(Resource)]
pub struct FpsTracker {
    samples_ms: VecDeque<f32>,
    pub smooth_fps: f32,
    pub smooth_ms: f32,
}

impl Default for FpsTracker {
    fn default() -> Self {
        Self {
            samples_ms: VecDeque::with_capacity(64),
            smooth_fps: 60.0,
            smooth_ms: 16.67,
        }
    }
}

impl FpsTracker {
    pub fn record(&mut self, dt_secs: f32) {
        let ms = (dt_secs * 1000.0).clamp(0.1, 250.0);
        if self.samples_ms.len() >= 45 {
            self.samples_ms.pop_front();
        }
        self.samples_ms.push_back(ms);
        let avg_ms = self.samples_ms.iter().sum::<f32>() / self.samples_ms.len() as f32;
        self.smooth_ms = avg_ms;
        self.smooth_fps = 1000.0 / avg_ms.max(0.1);
    }
}

#[derive(Component)]
pub struct LapStatsText;

#[derive(Component)]
pub struct OrientationBadgeBg;

#[derive(Component)]
pub struct OrientationBadgeText;

#[derive(Component)]
pub struct TelemetryText;

#[derive(Component)]
pub struct ThrottleDot;

#[derive(Component)]
pub struct SteerDot;

#[derive(Component)]
pub struct ThrottleValueText;

#[derive(Component)]
pub struct SteerValueText;

pub fn setup_hud(mut commands: Commands) {
    let panel_bg = Color::srgba(0.06, 0.09, 0.16, 0.86);
    let panel_border = Color::srgba(0.32, 0.44, 0.62, 0.72);
    let text_primary = Color::srgb(0.96, 0.98, 1.0);
    let text_muted = Color::srgb(0.75, 0.82, 0.92);

    // Root fullscreen transparent overlay
    commands
        .spawn(Node {
            width: Val::Percent(100.0),
            height: Val::Percent(100.0),
            flex_direction: FlexDirection::Column,
            justify_content: JustifyContent::SpaceBetween,
            padding: UiRect::all(Val::Px(12.0)),
            ..default()
        })
        .with_children(|root| {
            // ================= TOP TELEMETRY BAR =================
            root.spawn((
                Node {
                    width: Val::Percent(100.0),
                    min_height: Val::Px(50.0),
                    flex_direction: FlexDirection::Row,
                    align_items: AlignItems::Center,
                    justify_content: JustifyContent::SpaceBetween,
                    padding: UiRect::axes(Val::Px(16.0), Val::Px(8.0)),
                    border: UiRect::all(Val::Px(1.5)),
                    border_radius: BorderRadius::px(10.0, 10.0, 10.0, 10.0),
                    ..default()
                },
                BackgroundColor(panel_bg),
                BorderColor::all(panel_border),
            ))
            .with_children(|bar| {
                // Left: Lap / Checkpoint / Lap Timer
                bar.spawn((
                    Text::new("LAP 1  |  CP 0/4  |  00.00s"),
                    TextFont {
                        font_size: FontSize::Px(16.0),
                        ..default()
                    },
                    TextColor(text_primary),
                    LapStatsText,
                ));

                // Centre: High-contrast Orientation Status Badge
                bar.spawn((
                    Node {
                        padding: UiRect::axes(Val::Px(18.0), Val::Px(5.0)),
                        border: UiRect::all(Val::Px(2.0)),
                        border_radius: BorderRadius::MAX,
                        align_items: AlignItems::Center,
                        justify_content: JustifyContent::Center,
                        ..default()
                    },
                    BackgroundColor(Color::srgb(0.84, 0.58, 0.08)),
                    BorderColor::all(Color::srgb(1.0, 0.94, 0.72)),
                    OrientationBadgeBg,
                ))
                .with_children(|badge| {
                    badge.spawn((
                        Text::new("SIDEWAYS"),
                        TextFont {
                            font_size: FontSize::Px(16.0),
                            ..default()
                        },
                        TextColor(Color::WHITE),
                        OrientationBadgeText,
                    ));
                });

                // Right: Speed / Governor / Camera / FPS / HID
                bar.spawn((
                    Text::new("0.0 u/s | 45% CRUISER | FIXED OVERHEAD | 60 FPS (16.7ms) | HID: KB"),
                    TextFont {
                        font_size: FontSize::Px(14.5),
                        ..default()
                    },
                    TextColor(text_primary),
                    TelemetryText,
                ));
            });

            // ================= BOTTOM ROW: T12 DUAL GIMBALS + CONTROLS HINT =================
            root.spawn(Node {
                width: Val::Percent(100.0),
                flex_direction: FlexDirection::Row,
                align_items: AlignItems::FlexEnd,
                justify_content: JustifyContent::SpaceBetween,
                ..default()
            })
            .with_children(|bottom| {
                // Bottom-Left: Left Gimbal (Throttle / Brake)
                bottom
                    .spawn((
                        Node {
                            flex_direction: FlexDirection::Column,
                            align_items: AlignItems::Center,
                            row_gap: Val::Px(4.0),
                            padding: UiRect::all(Val::Px(8.0)),
                            border: UiRect::all(Val::Px(1.5)),
                            border_radius: BorderRadius::px(12.0, 12.0, 12.0, 12.0),
                            ..default()
                        },
                        BackgroundColor(panel_bg),
                        BorderColor::all(panel_border),
                    ))
                    .with_children(|card| {
                        card.spawn((
                            Text::new("THROTTLE (L)  0%"),
                            TextFont {
                                font_size: FontSize::Px(12.5),
                                ..default()
                            },
                            TextColor(text_primary),
                            ThrottleValueText,
                        ));

                        // Gimbal well
                        card.spawn((
                            Node {
                                width: Val::Px(GIMBAL_BOX_PX),
                                height: Val::Px(GIMBAL_BOX_PX),
                                position_type: PositionType::Relative,
                                border: UiRect::all(Val::Px(2.0)),
                                border_radius: BorderRadius::px(10.0, 10.0, 10.0, 10.0),
                                overflow: Overflow::clip(),
                                ..default()
                            },
                            BackgroundColor(Color::srgba(0.08, 0.11, 0.17, 0.95)),
                            BorderColor::all(Color::srgba(0.45, 0.58, 0.76, 0.85)),
                        ))
                        .with_children(|well| {
                            // Upper green FWD zone
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    left: Val::Px(0.0),
                                    top: Val::Px(0.0),
                                    width: Val::Percent(100.0),
                                    height: Val::Percent(50.0),
                                    ..default()
                                },
                                BackgroundColor(Color::srgba(0.12, 0.68, 0.34, 0.24)),
                            ));
                            // Lower amber BRK/REV zone
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    left: Val::Px(0.0),
                                    bottom: Val::Px(0.0),
                                    width: Val::Percent(100.0),
                                    height: Val::Percent(50.0),
                                    ..default()
                                },
                                BackgroundColor(Color::srgba(0.95, 0.58, 0.10, 0.34)),
                            ));
                            // Centre horizontal neutral bar
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    left: Val::Px(10.0),
                                    right: Val::Px(10.0),
                                    top: Val::Px(GIMBAL_BOX_PX * 0.5 - 1.0),
                                    height: Val::Px(2.0),
                                    ..default()
                                },
                                BackgroundColor(Color::srgba(0.85, 0.90, 1.0, 0.45)),
                            ));
                            // Vertical travel track
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    left: Val::Px(GIMBAL_BOX_PX * 0.5 - 2.0),
                                    top: Val::Px(14.0),
                                    bottom: Val::Px(14.0),
                                    width: Val::Px(4.0),
                                    border_radius: BorderRadius::MAX,
                                    ..default()
                                },
                                BackgroundColor(Color::srgba(0.90, 0.95, 1.0, 0.25)),
                            ));
                            // FWD / REV micro-labels
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    left: Val::Px(6.0),
                                    top: Val::Px(4.0),
                                    ..default()
                                },
                                Text::new("FWD"),
                                TextFont {
                                    font_size: FontSize::Px(10.5),
                                    ..default()
                                },
                                TextColor(Color::srgb(0.55, 0.96, 0.68)),
                            ));
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    left: Val::Px(6.0),
                                    bottom: Val::Px(4.0),
                                    ..default()
                                },
                                Text::new("REV"),
                                TextFont {
                                    font_size: FontSize::Px(10.5),
                                    ..default()
                                },
                                TextColor(Color::srgb(1.0, 0.76, 0.40)),
                            ));
                            // Live Throttle Stick Dot
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    left: Val::Px((GIMBAL_BOX_PX - GIMBAL_DOT_PX) * 0.5),
                                    top: Val::Px((GIMBAL_BOX_PX - GIMBAL_DOT_PX) * 0.5),
                                    width: Val::Px(GIMBAL_DOT_PX),
                                    height: Val::Px(GIMBAL_DOT_PX),
                                    border: UiRect::all(Val::Px(2.5)),
                                    border_radius: BorderRadius::MAX,
                                    ..default()
                                },
                                BackgroundColor(Color::srgb(0.30, 0.96, 1.0)),
                                BorderColor::all(Color::WHITE),
                                ThrottleDot,
                            ));
                        });
                    });

                // Bottom-Centre: Compact Controls Legend
                bottom
                    .spawn((
                        Node {
                            padding: UiRect::axes(Val::Px(14.0), Val::Px(7.0)),
                            border: UiRect::all(Val::Px(1.0)),
                            border_radius: BorderRadius::px(8.0, 8.0, 8.0, 8.0),
                            ..default()
                        },
                        BackgroundColor(Color::srgba(0.06, 0.09, 0.16, 0.76)),
                        BorderColor::all(Color::srgba(0.35, 0.45, 0.62, 0.55)),
                    ))
                    .with_children(|pill| {
                        pill.spawn((
                            Text::new(
                                "WASD / Arrows: Drive   |   1-4 / G: Speed Cap   |   C: Camera   |   R: Reset   |   BLUE = Car Left, ORANGE = Car Right",
                            ),
                            TextFont {
                                font_size: FontSize::Px(12.5),
                                ..default()
                            },
                            TextColor(text_muted),
                        ));
                    });

                // Bottom-Right: Right Gimbal (Steering with Blue Left / Orange Right tint)
                bottom
                    .spawn((
                        Node {
                            flex_direction: FlexDirection::Column,
                            align_items: AlignItems::Center,
                            row_gap: Val::Px(4.0),
                            padding: UiRect::all(Val::Px(8.0)),
                            border: UiRect::all(Val::Px(1.5)),
                            border_radius: BorderRadius::px(12.0, 12.0, 12.0, 12.0),
                            ..default()
                        },
                        BackgroundColor(panel_bg),
                        BorderColor::all(panel_border),
                    ))
                    .with_children(|card| {
                        card.spawn((
                            Text::new("STEER (R)  0%"),
                            TextFont {
                                font_size: FontSize::Px(12.5),
                                ..default()
                            },
                            TextColor(text_primary),
                            SteerValueText,
                        ));

                        card.spawn((
                            Node {
                                width: Val::Px(GIMBAL_BOX_PX),
                                height: Val::Px(GIMBAL_BOX_PX),
                                position_type: PositionType::Relative,
                                border: UiRect::all(Val::Px(2.0)),
                                border_radius: BorderRadius::px(10.0, 10.0, 10.0, 10.0),
                                overflow: Overflow::clip(),
                                ..default()
                            },
                            BackgroundColor(Color::srgba(0.08, 0.11, 0.17, 0.95)),
                            BorderColor::all(Color::srgba(0.45, 0.58, 0.76, 0.85)),
                        ))
                        .with_children(|well| {
                            // Left half: BLUE car-left zone
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    left: Val::Px(0.0),
                                    top: Val::Px(0.0),
                                    width: Val::Percent(50.0),
                                    height: Val::Percent(100.0),
                                    ..default()
                                },
                                BackgroundColor(Color::srgba(0.10, 0.54, 1.0, 0.62)),
                            ));
                            // Right half: ORANGE car-right zone
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    right: Val::Px(0.0),
                                    top: Val::Px(0.0),
                                    width: Val::Percent(50.0),
                                    height: Val::Percent(100.0),
                                    ..default()
                                },
                                BackgroundColor(Color::srgba(1.0, 0.50, 0.04, 0.64)),
                            ));
                            // Centre vertical neutral notch
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    left: Val::Px(GIMBAL_BOX_PX * 0.5 - 1.0),
                                    top: Val::Px(10.0),
                                    bottom: Val::Px(10.0),
                                    width: Val::Px(2.0),
                                    ..default()
                                },
                                BackgroundColor(Color::srgba(0.85, 0.90, 1.0, 0.45)),
                            ));
                            // Horizontal travel track
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    left: Val::Px(14.0),
                                    right: Val::Px(14.0),
                                    top: Val::Px(GIMBAL_BOX_PX * 0.5 - 2.0),
                                    height: Val::Px(4.0),
                                    border_radius: BorderRadius::MAX,
                                    ..default()
                                },
                                BackgroundColor(Color::srgba(0.90, 0.95, 1.0, 0.25)),
                            ));
                            // L (Blue) / R (Orange) corner tags
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    left: Val::Px(7.0),
                                    top: Val::Px(5.0),
                                    ..default()
                                },
                                Text::new("L"),
                                TextFont {
                                    font_size: FontSize::Px(12.5),
                                    ..default()
                                },
                                TextColor(Color::srgb(0.48, 0.78, 1.0)),
                            ));
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    right: Val::Px(7.0),
                                    top: Val::Px(5.0),
                                    ..default()
                                },
                                Text::new("R"),
                                TextFont {
                                    font_size: FontSize::Px(12.5),
                                    ..default()
                                },
                                TextColor(Color::srgb(1.0, 0.72, 0.35)),
                            ));
                            // Live Steering Stick Dot
                            well.spawn((
                                Node {
                                    position_type: PositionType::Absolute,
                                    left: Val::Px((GIMBAL_BOX_PX - GIMBAL_DOT_PX) * 0.5),
                                    top: Val::Px((GIMBAL_BOX_PX - GIMBAL_DOT_PX) * 0.5),
                                    width: Val::Px(GIMBAL_DOT_PX),
                                    height: Val::Px(GIMBAL_DOT_PX),
                                    border: UiRect::all(Val::Px(2.5)),
                                    border_radius: BorderRadius::MAX,
                                    ..default()
                                },
                                BackgroundColor(Color::srgb(0.30, 0.96, 1.0)),
                                BorderColor::all(Color::WHITE),
                                SteerDot,
                            ));
                        });
                    });
            });
        });
}

#[allow(clippy::too_many_arguments, clippy::type_complexity)]
pub fn update_hud(
    time: Res<Time<Real>>,
    mut fps: ResMut<FpsTracker>,
    sim: Res<SimulationWorld>,
    cam_rig: Res<CameraRigState>,
    hid: Res<LinuxHidJoystick>,
    mut lap_q: Query<
        &mut Text,
        (
            With<LapStatsText>,
            Without<OrientationBadgeText>,
            Without<TelemetryText>,
            Without<ThrottleValueText>,
            Without<SteerValueText>,
        ),
    >,
    mut badge_bg_q: Query<(&mut BackgroundColor, &mut BorderColor), With<OrientationBadgeBg>>,
    mut badge_text_q: Query<
        &mut Text,
        (
            With<OrientationBadgeText>,
            Without<LapStatsText>,
            Without<TelemetryText>,
            Without<ThrottleValueText>,
            Without<SteerValueText>,
        ),
    >,
    mut telem_q: Query<
        &mut Text,
        (
            With<TelemetryText>,
            Without<LapStatsText>,
            Without<OrientationBadgeText>,
            Without<ThrottleValueText>,
            Without<SteerValueText>,
        ),
    >,
    mut t_label_q: Query<
        &mut Text,
        (
            With<ThrottleValueText>,
            Without<LapStatsText>,
            Without<OrientationBadgeText>,
            Without<TelemetryText>,
            Without<SteerValueText>,
        ),
    >,
    mut s_label_q: Query<
        &mut Text,
        (
            With<SteerValueText>,
            Without<LapStatsText>,
            Without<OrientationBadgeText>,
            Without<TelemetryText>,
            Without<ThrottleValueText>,
        ),
    >,
    mut throttle_dot_q: Query<&mut Node, (With<ThrottleDot>, Without<SteerDot>)>,
    mut steer_dot_q: Query<&mut Node, (With<SteerDot>, Without<ThrottleDot>)>,
) {
    fps.record(time.delta_secs());

    if let Ok(mut text) = lap_q.single_mut() {
        let best = match sim.race.best_lap_time {
            Some(b) => format!("  |  BEST {b:05.2}s"),
            None => String::new(),
        };
        text.0 = format!(
            "LAP {}  |  CP {}/4  |  {:05.2}s{}",
            sim.race.lap,
            sim.race.cleared_count(),
            sim.race.lap_time,
            best
        );
    }

    if let Ok((mut bg, mut border)) = badge_bg_q.single_mut() {
        let (fill, edge) = match sim.orientation {
            OrientationState::Away => (
                Color::srgb(0.10, 0.64, 0.34),
                Color::srgb(0.62, 1.0, 0.78),
            ),
            OrientationState::Sideways => (
                Color::srgb(0.84, 0.56, 0.08),
                Color::srgb(1.0, 0.92, 0.65),
            ),
            OrientationState::TowardFlip => (
                Color::srgb(0.88, 0.18, 0.18),
                Color::srgb(1.0, 0.80, 0.78),
            ),
        };
        bg.0 = fill;
        *border = BorderColor::all(edge);
    }

    if let Ok(mut text) = badge_text_q.single_mut() {
        text.0 = sim.orientation.label().to_string();
    }

    if let Ok(mut text) = telem_q.single_mut() {
        text.0 = format!(
            "{:4.1} u/s  |  {}  |  {}  |  {:3.0} FPS ({:4.1}ms)  |  {}",
            sim.player.speed.abs(),
            sim.governor.label(),
            cam_rig.mode.label(),
            fps.smooth_fps,
            fps.smooth_ms,
            hid.status_label(),
        );
    }

    // Update left gimbal (throttle vertical dot)
    let center = (GIMBAL_BOX_PX - GIMBAL_DOT_PX) * 0.5;
    if let Ok(mut node) = throttle_dot_q.single_mut() {
        // Positive throttle moves dot UP (smaller `top`)
        node.top = Val::Px(center - sim.player.last_throttle * GIMBAL_TRAVEL_PX);
    }
    if let Ok(mut text) = t_label_q.single_mut() {
        text.0 = format!("THROTTLE (L)  {:+.0}%", sim.player.last_throttle * 100.0);
    }

    // Update right gimbal (steering horizontal dot)
    if let Ok(mut node) = steer_dot_q.single_mut() {
        // Positive steer = RIGHT (Orange -> larger `left`)
        node.left = Val::Px(center + sim.player.last_steer * GIMBAL_TRAVEL_PX);
    }
    if let Ok(mut text) = s_label_q.single_mut() {
        let dir = if sim.player.last_steer > 0.05 {
            "R"
        } else if sim.player.last_steer < -0.05 {
            "L"
        } else {
            "C"
        };
        text.0 = format!("STEER (R)  {dir} {:+.0}%", sim.player.last_steer * 100.0);
    }
}
