//! Procedural 3D Backyard Driveway Oval track, expressive karts, orientation cues, and 3-mode camera.

use crate::sim::{
    ARC_RADIUS, CHECKPOINT_GATES, CameraMode, HALF_ROAD_WIDTH, HALF_STRAIGHT, KART_LENGTH,
    KART_WIDTH, KartPhysics, OrientationState, ROAD_WIDTH, RaceProgress, WHEELBASE,
    classify_orientation, oval_point_and_tangent,
};
use bevy::{
    asset::RenderAssetUsages,
    mesh::{Indices, PrimitiveTopology},
    prelude::*,
};
use std::f32::consts::{FRAC_PI_2, PI};

/// Convert 2D track coordinates `(x, y)` to Bevy 3D `(X, height, -Y)`.
#[inline]
pub fn track_to_world(p: Vec2, height: f32) -> Vec3 {
    Vec3::new(p.x, height, -p.y)
}

#[derive(Component)]
pub struct PlayerKart;

#[derive(Component)]
pub struct AiPaceKart;

#[derive(Component)]
pub struct KartVisualRoot {
    pub is_player: bool,
}

#[derive(Component)]
pub struct KartChassisVisual {
    pub is_player: bool,
}

#[derive(Component)]
pub struct FrontWheelSteeringPivot {
    pub is_player: bool,
}

#[derive(Component)]
pub struct HeadlightMaterialMarker;

#[derive(Component)]
pub struct TailLightMaterialMarker;

#[derive(Component)]
pub struct TurnArrowMarker;

#[derive(Component)]
pub struct CheckpointBeacon {
    pub cp_index: usize,
}

#[derive(Component)]
pub struct MainCamera;

#[derive(Resource)]
pub struct DynamicVisualMaterials {
    pub player_headlight: Handle<StandardMaterial>,
    pub player_taillight: Handle<StandardMaterial>,
    pub left_blue_arrow: Handle<StandardMaterial>,
    pub right_orange_arrow: Handle<StandardMaterial>,
    pub cp_idle_mat: Handle<StandardMaterial>,
    pub cp_cleared_mat: Handle<StandardMaterial>,
    pub cp_next_mat: Handle<StandardMaterial>,
}

#[derive(Resource)]
pub struct CameraRigState {
    pub mode: CameraMode,
    pub chase_yaw: f32,
    pub driver_look_target: Vec3,
}

impl Default for CameraRigState {
    fn default() -> Self {
        Self {
            mode: CameraMode::FixedOverhead,
            chase_yaw: 0.0,
            driver_look_target: Vec3::new(0.0, 0.4, 0.0),
        }
    }
}

/// Build a flat stadium-annulus mesh lying in the XZ plane at `y = 0`.
fn build_stadium_ring_mesh(
    inner_offset: f32,
    outer_offset: f32,
    segments: usize,
) -> Mesh {
    let mut positions = Vec::with_capacity((segments + 1) * 2);
    let mut normals = Vec::with_capacity((segments + 1) * 2);
    let mut uvs = Vec::with_capacity((segments + 1) * 2);
    let mut indices = Vec::with_capacity(segments * 6);

    for i in 0..=segments {
        let u = i as f32 / segments as f32;
        let (p_in, _) = oval_point_and_tangent(u, inner_offset);
        let (p_out, _) = oval_point_and_tangent(u, outer_offset);
        let w_in = track_to_world(p_in, 0.0);
        let w_out = track_to_world(p_out, 0.0);

        positions.push([w_in.x, 0.0, w_in.z]);
        positions.push([w_out.x, 0.0, w_out.z]);
        normals.push([0.0, 1.0, 0.0]);
        normals.push([0.0, 1.0, 0.0]);
        uvs.push([u * 12.0, 0.0]);
        uvs.push([u * 12.0, 1.0]);

        if i < segments {
            let base = (i * 2) as u32;
            // Winding counter-clockwise when viewed from +Y so top faces point +Y
            indices.extend_from_slice(&[base, base + 1, base + 2, base + 1, base + 3, base + 2]);
        }
    }

    let mut mesh = Mesh::new(
        PrimitiveTopology::TriangleList,
        RenderAssetUsages::default(),
    );
    mesh.insert_attribute(Mesh::ATTRIBUTE_POSITION, positions);
    mesh.insert_attribute(Mesh::ATTRIBUTE_NORMAL, normals);
    mesh.insert_attribute(Mesh::ATTRIBUTE_UV_0, uvs);
    mesh.insert_indices(Indices::U32(indices));
    mesh
}

/// Build a crisp curved 3D ground turn arrow on the kart's left (`side = -1.0`) or right (`side = +1.0`).
/// Local kart frame: `-Z` = forward, `+X` = car right, `-X` = car left.
fn build_turn_arrow_mesh(side: f32) -> Mesh {
    let mut positions: Vec<[f32; 3]> = Vec::new();
    let mut normals: Vec<[f32; 3]> = Vec::new();
    let mut uvs: Vec<[f32; 2]> = Vec::new();
    let mut indices: Vec<u32> = Vec::new();

    // Curved ribbon sweeping outward and forward from beside the front wheel
    let steps = 8usize;
    let inner_r = 0.86;
    let outer_r = 1.28;
    for i in 0..=steps {
        let t = i as f32 / steps as f32;
        // Angle sweeps from rear-side toward front-outward turn arc
        let ang = -0.30 + t * 1.15;
        let cx = side * (0.28 + inner_r * ang.cos());
        let cz = -0.20 - inner_r * ang.sin() * 1.05;
        let ox = side * (0.28 + outer_r * ang.cos());
        let oz = -0.20 - outer_r * ang.sin() * 1.05;

        positions.push([cx, 0.0, cz]);
        positions.push([ox, 0.0, oz]);
        normals.push([0.0, 1.0, 0.0]);
        normals.push([0.0, 1.0, 0.0]);
        uvs.push([0.0, t]);
        uvs.push([1.0, t]);

        if i < steps {
            let b = (i * 2) as u32;
            if side > 0.0 {
                indices.extend_from_slice(&[b, b + 1, b + 2, b + 1, b + 3, b + 2]);
            } else {
                indices.extend_from_slice(&[b, b + 2, b + 1, b + 1, b + 2, b + 3]);
            }
        }
    }

    // Bold arrowhead pointing outward-sideways into the turn (car-left or car-right)
    let tip_base = positions.len() as u32;
    let tip_angle = 0.85_f32;
    let mid_r = 1.07;
    let base_x = side * (0.28 + mid_r * tip_angle.cos());
    let base_z = -0.20 - mid_r * tip_angle.sin() * 1.05;
    // Direction pointing out into the turn
    let dir_x = side * 0.80;
    let dir_z = -0.60;
    let perp_x = -dir_z * side;
    let perp_z = dir_x * side;

    let p_tip = [base_x + dir_x * 0.62, 0.0, base_z + dir_z * 0.62];
    let p_l = [
        base_x - dir_x * 0.16 + perp_x * 0.42,
        0.0,
        base_z - dir_z * 0.16 + perp_z * 0.42,
    ];
    let p_r = [
        base_x - dir_x * 0.16 - perp_x * 0.42,
        0.0,
        base_z - dir_z * 0.16 - perp_z * 0.42,
    ];

    positions.extend_from_slice(&[p_tip, p_l, p_r]);
    normals.extend_from_slice(&[[0.0, 1.0, 0.0]; 3]);
    uvs.extend_from_slice(&[[0.5, 1.0], [0.0, 0.0], [1.0, 0.0]]);
    // Add double-sided triangle winding so arrow is always crisp from any angle
    indices.extend_from_slice(&[
        tip_base,
        tip_base + 1,
        tip_base + 2,
        tip_base,
        tip_base + 2,
        tip_base + 1,
    ]);

    let mut mesh = Mesh::new(
        PrimitiveTopology::TriangleList,
        RenderAssetUsages::default(),
    );
    mesh.insert_attribute(Mesh::ATTRIBUTE_POSITION, positions);
    mesh.insert_attribute(Mesh::ATTRIBUTE_NORMAL, normals);
    mesh.insert_attribute(Mesh::ATTRIBUTE_UV_0, uvs);
    mesh.insert_indices(Indices::U32(indices));
    mesh
}

pub fn setup_scene(
    mut commands: Commands,
    mut meshes: ResMut<Assets<Mesh>>,
    mut materials: ResMut<Assets<StandardMaterial>>,
) {
    // Sunny outdoor directional sun light + shadows
    commands.spawn((
        DirectionalLight {
            color: Color::srgb(1.0, 0.97, 0.90),
            illuminance: 18_500.0,
            shadow_maps_enabled: true,
            ..default()
        },
        Transform::from_xyz(-18.0, 34.0, 20.0).looking_at(Vec3::ZERO, Vec3::Y),
    ));

    // Main 3D camera (starts immediately in Fixed Overhead framing the full track + driver's stand cleanly)
    commands.spawn((
        Camera3d::default(),
        Projection::Perspective(PerspectiveProjection {
            fov: 35.0_f32.to_radians(),
            near: 0.2,
            far: 200.0,
            ..default()
        }),
        Transform::from_xyz(0.0, 51.5, 22.8).looking_at(Vec3::new(0.0, 0.0, 2.3), Vec3::Y),
        MainCamera,
    ));

    // Materials
    let grass_base_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.24, 0.62, 0.24),
        perceptual_roughness: 0.92,
        ..default()
    });
    let grass_stripe_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.29, 0.68, 0.28),
        perceptual_roughness: 0.92,
        ..default()
    });
    let asphalt_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.18, 0.20, 0.23),
        perceptual_roughness: 0.84,
        ..default()
    });
    let paint_white_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.95, 0.96, 0.97),
        perceptual_roughness: 0.65,
        ..default()
    });
    let paint_black_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.08, 0.09, 0.11),
        perceptual_roughness: 0.75,
        ..default()
    });
    let foam_red_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.90, 0.18, 0.16),
        perceptual_roughness: 0.50,
        ..default()
    });
    let foam_white_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.96, 0.96, 0.98),
        perceptual_roughness: 0.48,
        ..default()
    });
    let wood_deck_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.58, 0.37, 0.20),
        perceptual_roughness: 0.82,
        ..default()
    });
    let wood_post_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.42, 0.26, 0.14),
        perceptual_roughness: 0.85,
        ..default()
    });
    let cp_stripe_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.20, 0.78, 0.95),
        emissive: LinearRgba::rgb(0.08, 0.32, 0.45),
        perceptual_roughness: 0.45,
        ..default()
    });
    let cp_idle_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.45, 0.52, 0.62),
        perceptual_roughness: 0.4,
        ..default()
    });
    let cp_next_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(1.0, 0.85, 0.15),
        emissive: LinearRgba::rgb(3.5, 2.8, 0.3),
        perceptual_roughness: 0.3,
        ..default()
    });
    let cp_cleared_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.15, 0.95, 0.42),
        emissive: LinearRgba::rgb(0.4, 3.8, 1.2),
        perceptual_roughness: 0.3,
        ..default()
    });
    let cone_orange_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(1.0, 0.45, 0.08),
        perceptual_roughness: 0.42,
        ..default()
    });
    let tree_foliage_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.16, 0.50, 0.22),
        perceptual_roughness: 0.88,
        ..default()
    });
    let tree_trunk_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.40, 0.25, 0.14),
        perceptual_roughness: 0.90,
        ..default()
    });

    // 1. Sunny Backyard Grass Lawn + mowed stripes
    commands.spawn((
        Mesh3d(meshes.add(Plane3d::default().mesh().size(96.0, 68.0))),
        MeshMaterial3d(grass_base_mat),
        Transform::from_xyz(0.0, 0.0, 0.0),
    ));
    let stripe_mesh = meshes.add(Cuboid::new(3.2, 0.008, 66.0));
    for i in -12..=12 {
        if i % 2 == 0 {
            commands.spawn((
                Mesh3d(stripe_mesh.clone()),
                MeshMaterial3d(grass_stripe_mat.clone()),
                Transform::from_xyz(i as f32 * 3.2, 0.004, 0.0),
            ));
        }
    }

    // 2. Dark Slate Asphalt Oval Surface + Painted Edge Lines
    let asphalt_mesh = meshes.add(build_stadium_ring_mesh(-HALF_ROAD_WIDTH, HALF_ROAD_WIDTH, 112));
    commands.spawn((
        Mesh3d(asphalt_mesh),
        MeshMaterial3d(asphalt_mat),
        Transform::from_xyz(0.0, 0.022, 0.0),
    ));

    let inner_line_mesh = meshes.add(build_stadium_ring_mesh(
        -HALF_ROAD_WIDTH + 0.12,
        -HALF_ROAD_WIDTH + 0.28,
        112,
    ));
    let outer_line_mesh = meshes.add(build_stadium_ring_mesh(
        HALF_ROAD_WIDTH - 0.28,
        HALF_ROAD_WIDTH - 0.12,
        112,
    ));
    commands.spawn((
        Mesh3d(inner_line_mesh),
        MeshMaterial3d(paint_white_mat.clone()),
        Transform::from_xyz(0.0, 0.032, 0.0),
    ));
    commands.spawn((
        Mesh3d(outer_line_mesh),
        MeshMaterial3d(paint_white_mat.clone()),
        Transform::from_xyz(0.0, 0.032, 0.0),
    ));

    // Subtle dashed centreline around the oval
    let dash_mesh = meshes.add(Cuboid::new(1.15, 0.012, 0.14));
    let dash_count = 36usize;
    for i in 0..dash_count {
        let u = i as f32 / dash_count as f32;
        let (pt, tang) = oval_point_and_tangent(u, 0.0);
        let angle = tang.y.atan2(tang.x);
        commands.spawn((
            Mesh3d(dash_mesh.clone()),
            MeshMaterial3d(paint_white_mat.clone()),
            Transform::from_translation(track_to_world(pt, 0.033))
                .with_rotation(Quat::from_rotation_y(angle)),
        ));
    }

    // 3. Red & White Soft Foam Bumper Rails (outer & inner stadium loops)
    let outer_seg_count = 68usize;
    let outer_seg_mesh = meshes.add(Cuboid::new(1.62, 0.44, 0.44));
    for i in 0..outer_seg_count {
        let u = (i as f32 + 0.5) / outer_seg_count as f32;
        let (pt, tang) = oval_point_and_tangent(u, HALF_ROAD_WIDTH + 0.24);
        let angle = tang.y.atan2(tang.x);
        let mat = if i % 2 == 0 {
            foam_red_mat.clone()
        } else {
            foam_white_mat.clone()
        };
        commands.spawn((
            Mesh3d(outer_seg_mesh.clone()),
            MeshMaterial3d(mat),
            Transform::from_translation(track_to_world(pt, 0.23))
                .with_rotation(Quat::from_rotation_y(angle)),
        ));
    }

    let inner_seg_count = 44usize;
    let inner_seg_mesh = meshes.add(Cuboid::new(1.58, 0.44, 0.44));
    for i in 0..inner_seg_count {
        let u = (i as f32 + 0.5) / inner_seg_count as f32;
        let (pt, tang) = oval_point_and_tangent(u, -(HALF_ROAD_WIDTH + 0.24));
        let angle = tang.y.atan2(tang.x);
        let mat = if i % 2 == 0 {
            foam_white_mat.clone()
        } else {
            foam_red_mat.clone()
        };
        commands.spawn((
            Mesh3d(inner_seg_mesh.clone()),
            MeshMaterial3d(mat),
            Transform::from_translation(track_to_world(pt, 0.23))
                .with_rotation(Quat::from_rotation_y(angle)),
        ));
    }

    // 4. Checkered Start/Finish Line at (0, -9.0) + Festive Gantry Arch
    let tile_mesh = meshes.add(Cuboid::new(0.55, 0.016, 0.65));
    for col in 0..2 {
        for row in 0..10 {
            let x = (col as f32 - 0.5) * 0.55;
            let y_2d = -ARC_RADIUS - HALF_ROAD_WIDTH + 0.325 + row as f32 * 0.65;
            let mat = if (col + row) % 2 == 0 {
                paint_white_mat.clone()
            } else {
                paint_black_mat.clone()
            };
            commands.spawn((
                Mesh3d(tile_mesh.clone()),
                MeshMaterial3d(mat),
                Transform::from_translation(track_to_world(Vec2::new(x, y_2d), 0.036)),
            ));
        }
    }

    // Start/Finish gantry posts & overhead crossbar
    let gantry_post_mesh = meshes.add(Cylinder::new(0.18, 3.0));
    let gantry_bar_mesh = meshes.add(Cuboid::new(0.36, 0.52, ROAD_WIDTH + 1.4));
    for side in [-1.0_f32, 1.0_f32] {
        let post_pos = Vec2::new(0.0, -ARC_RADIUS + side * (HALF_ROAD_WIDTH + 0.65));
        commands.spawn((
            Mesh3d(gantry_post_mesh.clone()),
            MeshMaterial3d(foam_red_mat.clone()),
            Transform::from_translation(track_to_world(post_pos, 1.5)),
        ));
    }
    commands.spawn((
        Mesh3d(gantry_bar_mesh),
        MeshMaterial3d(foam_white_mat.clone()),
        Transform::from_translation(track_to_world(Vec2::new(0.0, -ARC_RADIUS), 2.95)),
    ));

    // 5. Four Ordered Anti-Cheat Checkpoint Gates (painted strips + glowing status beacons)
    let pylon_mesh = meshes.add(Cylinder::new(0.16, 1.2));
    let beacon_mesh = meshes.add(Sphere::new(0.28));
    let cp_strip_mesh = meshes.add(Cuboid::new(0.36, 0.015, ROAD_WIDTH - 0.5));
    for (idx, gate) in CHECKPOINT_GATES.iter().enumerate() {
        let gate_angle = gate.forward.y.atan2(gate.forward.x);
        if !gate.is_lap_line {
            commands.spawn((
                Mesh3d(cp_strip_mesh.clone()),
                MeshMaterial3d(cp_stripe_mat.clone()),
                Transform::from_translation(track_to_world(gate.center, 0.035))
                    .with_rotation(Quat::from_rotation_y(gate_angle)),
            ));
        }

        // Pair of side checkpoint pylons + status beacons
        let side_dir = (gate.b - gate.a).normalize();
        for sign in [-1.0_f32, 1.0_f32] {
            let p_2d = gate.center + side_dir * (sign * (HALF_ROAD_WIDTH + 0.72));
            commands.spawn((
                Mesh3d(pylon_mesh.clone()),
                MeshMaterial3d(paint_black_mat.clone()),
                Transform::from_translation(track_to_world(p_2d, 0.60)),
            ));
            let init_mat = if idx == 0 {
                cp_next_mat.clone()
            } else {
                cp_idle_mat.clone()
            };
            commands.spawn((
                Mesh3d(beacon_mesh.clone()),
                MeshMaterial3d(init_mat),
                Transform::from_translation(track_to_world(p_2d, 1.38)),
                CheckpointBeacon { cp_index: idx },
            ));
        }
    }

    // 6. Timber RC Driver's Stand along the South Edge (y_2d = -15.4 -> z = +15.4)
    let stand_z = ARC_RADIUS + HALF_ROAD_WIDTH + 3.2; // +15.45
    commands.spawn((
        Mesh3d(meshes.add(Cuboid::new(10.0, 0.35, 2.8))),
        MeshMaterial3d(wood_deck_mat.clone()),
        Transform::from_xyz(0.0, 1.25, stand_z),
    ));
    let leg_mesh = meshes.add(Cuboid::new(0.26, 1.25, 0.26));
    for lx in [-4.5, -1.5, 1.5, 4.5] {
        for lz in [-1.1, 1.1] {
            commands.spawn((
                Mesh3d(leg_mesh.clone()),
                MeshMaterial3d(wood_post_mat.clone()),
                Transform::from_xyz(lx, 0.625, stand_z + lz),
            ));
        }
    }
    // Front safety railing facing the track
    commands.spawn((
        Mesh3d(meshes.add(Cuboid::new(10.0, 0.14, 0.14))),
        MeshMaterial3d(wood_post_mat.clone()),
        Transform::from_xyz(0.0, 2.15, stand_z - 1.25),
    ));
    let rail_post_mesh = meshes.add(Cuboid::new(0.14, 0.90, 0.14));
    for rx in [-4.8, -2.4, 0.0, 2.4, 4.8] {
        commands.spawn((
            Mesh3d(rail_post_mesh.clone()),
            MeshMaterial3d(wood_post_mat.clone()),
            Transform::from_xyz(rx, 1.75, stand_z - 1.25),
        ));
    }
    // Side steps + cheerful training cones beside the stand
    for step in 0..3 {
        commands.spawn((
            Mesh3d(meshes.add(Cuboid::new(1.1, 0.28, 1.4))),
            MeshMaterial3d(wood_deck_mat.clone()),
            Transform::from_xyz(5.55 + step as f32 * 0.45, 0.95 - step as f32 * 0.34, stand_z),
        ));
    }
    let cone_mesh = meshes.add(Cone::new(0.32, 0.72));
    for cx in [-10.5, -7.2, 7.2, 10.5] {
        commands.spawn((
            Mesh3d(cone_mesh.clone()),
            MeshMaterial3d(cone_orange_mat.clone()),
            Transform::from_xyz(cx, 0.36, stand_z - 0.6),
        ));
    }

    // 7. Perimeter Backyard Trees (strictly north & far corners so sightlines stay 100% open)
    let trunk_mesh = meshes.add(Cylinder::new(0.34, 1.8));
    let crown_mesh = meshes.add(Sphere::new(1.85));
    let tree_spots = [
        (-24.5, 14.5),
        (-16.0, 16.8),
        (-5.5, 17.4),
        (6.5, 17.2),
        (17.5, 16.5),
        (25.0, 13.8),
        (-25.5, -13.0),
        (25.5, -13.0),
    ];
    for (tx, ty_2d) in tree_spots {
        let base = track_to_world(Vec2::new(tx, ty_2d), 0.0);
        commands.spawn((
            Mesh3d(trunk_mesh.clone()),
            MeshMaterial3d(tree_trunk_mat.clone()),
            Transform::from_translation(base + Vec3::Y * 0.9),
        ));
        commands.spawn((
            Mesh3d(crown_mesh.clone()),
            MeshMaterial3d(tree_foliage_mat.clone()),
            Transform::from_translation(base + Vec3::Y * 2.85),
        ));
    }

    // Centre infield sign/feature: cute backyard flowerbed / grass island accents
    let center_cone_spots = [(-HALF_STRAIGHT + 1.5, 0.0), (HALF_STRAIGHT - 1.5, 0.0)];
    for (cx, cy) in center_cone_spots {
        commands.spawn((
            Mesh3d(cone_mesh.clone()),
            MeshMaterial3d(cone_orange_mat.clone()),
            Transform::from_translation(track_to_world(Vec2::new(cx, cy), 0.36)),
        ));
    }

    // 8. Dynamic materials for player headlights, tail lights, and Blue/Orange 3D turn arrows
    let player_headlight = materials.add(StandardMaterial {
        base_color: Color::srgb(1.0, 1.0, 0.95),
        emissive: LinearRgba::rgb(12.0, 12.0, 10.5),
        ..default()
    });
    let player_taillight = materials.add(StandardMaterial {
        base_color: Color::srgb(1.0, 0.12, 0.12),
        emissive: LinearRgba::rgb(5.5, 0.35, 0.25),
        ..default()
    });
    let left_blue_arrow = materials.add(StandardMaterial {
        base_color: Color::srgba(0.14, 0.56, 1.0, 0.94),
        emissive: LinearRgba::rgb(0.45, 2.2, 5.0),
        alpha_mode: AlphaMode::Blend,
        unlit: true,
        ..default()
    });
    let right_orange_arrow = materials.add(StandardMaterial {
        base_color: Color::srgba(1.0, 0.53, 0.08, 0.94),
        emissive: LinearRgba::rgb(5.0, 2.1, 0.25),
        alpha_mode: AlphaMode::Blend,
        unlit: true,
        ..default()
    });

    // Spawn Player Kart (Cherry Red + White Stripe + Blue/Orange Turn Arrows)
    spawn_kart_visual(
        &mut commands,
        &mut meshes,
        &mut materials,
        true,
        Color::srgb(0.92, 0.16, 0.16),
        Color::srgb(0.98, 0.98, 0.99),
        Color::srgb(0.16, 0.62, 0.98),
        player_headlight.clone(),
        player_taillight.clone(),
        Some((left_blue_arrow.clone(), right_orange_arrow.clone())),
    );

    // Spawn Looping AI Pace Kart ("Pip" — Sunny Yellow + Teal Stripe)
    let ai_headlight = materials.add(StandardMaterial {
        base_color: Color::srgb(1.0, 1.0, 0.95),
        emissive: LinearRgba::rgb(9.0, 9.0, 8.0),
        ..default()
    });
    let ai_taillight = materials.add(StandardMaterial {
        base_color: Color::srgb(1.0, 0.15, 0.15),
        emissive: LinearRgba::rgb(4.5, 0.3, 0.2),
        ..default()
    });
    spawn_kart_visual(
        &mut commands,
        &mut meshes,
        &mut materials,
        false,
        Color::srgb(0.98, 0.78, 0.10),
        Color::srgb(0.10, 0.66, 0.72),
        Color::srgb(0.95, 0.32, 0.12),
        ai_headlight,
        ai_taillight,
        None,
    );

    commands.insert_resource(DynamicVisualMaterials {
        player_headlight,
        player_taillight,
        left_blue_arrow,
        right_orange_arrow,
        cp_idle_mat,
        cp_cleared_mat,
        cp_next_mat,
    });
}

#[allow(clippy::too_many_arguments)]
fn spawn_kart_visual(
    commands: &mut Commands,
    meshes: &mut ResMut<Assets<Mesh>>,
    materials: &mut ResMut<Assets<StandardMaterial>>,
    is_player: bool,
    body_color: Color,
    accent_color: Color,
    helmet_color: Color,
    headlight_mat: Handle<StandardMaterial>,
    taillight_mat: Handle<StandardMaterial>,
    turn_arrows: Option<(Handle<StandardMaterial>, Handle<StandardMaterial>)>,
) {
    let body_mat = materials.add(StandardMaterial {
        base_color: body_color,
        perceptual_roughness: 0.32,
        metallic: 0.15,
        ..default()
    });
    let accent_mat = materials.add(StandardMaterial {
        base_color: accent_color,
        perceptual_roughness: 0.38,
        ..default()
    });
    let dark_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.11, 0.12, 0.14),
        perceptual_roughness: 0.75,
        ..default()
    });
    let hub_mat = materials.add(StandardMaterial {
        base_color: Color::srgb(0.84, 0.86, 0.90),
        metallic: 0.65,
        perceptual_roughness: 0.25,
        ..default()
    });
    let helmet_mat = materials.add(StandardMaterial {
        base_color: helmet_color,
        perceptual_roughness: 0.24,
        ..default()
    });
    let beam_mat = materials.add(StandardMaterial {
        base_color: Color::srgba(1.0, 0.98, 0.78, 0.26),
        alpha_mode: AlphaMode::Blend,
        unlit: true,
        ..default()
    });

    let tyre_mesh = meshes.add(Cylinder::new(0.24, 0.22));
    let hub_mesh = meshes.add(Cylinder::new(0.13, 0.24));
    let half_l = KART_LENGTH * 0.5;
    let half_w = KART_WIDTH * 0.5;
    let half_wb = WHEELBASE * 0.5;

    let mut root_cmd = commands.spawn((
        Transform::default(),
        Visibility::default(),
        KartVisualRoot { is_player },
    ));
    if is_player {
        root_cmd.insert(PlayerKart);
    } else {
        root_cmd.insert(AiPaceKart);
    }

    root_cmd.with_children(|root| {
        // Expressive chassis group (rolls into turns, pitches on accel/brake)
        root.spawn((
            Transform::default(),
            Visibility::default(),
            KartChassisVisual { is_player },
        ))
        .with_children(|chassis| {
            // Lower protective RC bumper floor
            chassis.spawn((
                Mesh3d(meshes.add(Cuboid::new(KART_WIDTH * 0.92, 0.16, KART_LENGTH * 0.96))),
                MeshMaterial3d(dark_mat.clone()),
                Transform::from_xyz(0.0, 0.22, 0.0),
            ));
            // Main kart body shell
            chassis.spawn((
                Mesh3d(meshes.add(Cuboid::new(KART_WIDTH * 0.84, 0.34, KART_LENGTH * 0.80))),
                MeshMaterial3d(body_mat.clone()),
                Transform::from_xyz(0.0, 0.44, 0.04),
            ));
            // Tapered nose cone (-Z is forward!)
            chassis.spawn((
                Mesh3d(meshes.add(Cuboid::new(KART_WIDTH * 0.62, 0.26, 0.44))),
                MeshMaterial3d(body_mat.clone()),
                Transform::from_xyz(0.0, 0.38, -half_l + 0.22),
            ));
            // Bold centre racing stripe
            chassis.spawn((
                Mesh3d(meshes.add(Cuboid::new(0.24, 0.04, KART_LENGTH * 0.88))),
                MeshMaterial3d(accent_mat.clone()),
                Transform::from_xyz(0.0, 0.615, -0.02),
            ));
            // Rear spoiler wing + struts (+Z is rear)
            for sx in [-0.32, 0.32] {
                chassis.spawn((
                    Mesh3d(meshes.add(Cuboid::new(0.08, 0.28, 0.10))),
                    MeshMaterial3d(dark_mat.clone()),
                    Transform::from_xyz(sx, 0.72, half_l - 0.14),
                ));
            }
            chassis.spawn((
                Mesh3d(meshes.add(Cuboid::new(KART_WIDTH * 0.96, 0.08, 0.28))),
                MeshMaterial3d(accent_mat.clone()),
                Transform::from_xyz(0.0, 0.87, half_l - 0.12),
            ));
            // Driver cockpit seat + cheerful helmet + dark visor
            chassis.spawn((
                Mesh3d(meshes.add(Cuboid::new(0.48, 0.28, 0.48))),
                MeshMaterial3d(dark_mat.clone()),
                Transform::from_xyz(0.0, 0.66, 0.18),
            ));
            chassis.spawn((
                Mesh3d(meshes.add(Sphere::new(0.26))),
                MeshMaterial3d(helmet_mat),
                Transform::from_xyz(0.0, 0.92, 0.12),
            ));
            chassis.spawn((
                Mesh3d(meshes.add(Cuboid::new(0.32, 0.12, 0.18))),
                MeshMaterial3d(dark_mat.clone()),
                Transform::from_xyz(0.0, 0.93, -0.06),
            ));

            // Bright Emissive White LED Headlights (front = -Z)
            let hl_mesh = meshes.add(Sphere::new(0.14));
            for hx in [-0.28, 0.28] {
                let mut e = chassis.spawn((
                    Mesh3d(hl_mesh.clone()),
                    MeshMaterial3d(headlight_mat.clone()),
                    Transform::from_xyz(hx, 0.43, -half_l + 0.01),
                ));
                if is_player {
                    e.insert(HeadlightMaterialMarker);
                }
            }

            // Soft forward headlight beam decal on asphalt ahead of the nose
            chassis.spawn((
                Mesh3d(meshes.add(Cuboid::new(1.02, 0.014, 1.65))),
                MeshMaterial3d(beam_mat),
                Transform::from_xyz(0.0, 0.068, -half_l - 0.78),
            ));

            // Bright Emissive Red Tail / Brake Lights (rear = +Z)
            let tl_mesh = meshes.add(Cuboid::new(0.28, 0.14, 0.10));
            for tx in [-0.30, 0.30] {
                let mut e = chassis.spawn((
                    Mesh3d(tl_mesh.clone()),
                    MeshMaterial3d(taillight_mat.clone()),
                    Transform::from_xyz(tx, 0.48, half_l - 0.02),
                ));
                if is_player {
                    e.insert(TailLightMaterialMarker);
                }
            }
        });

        // 2 Front Steerable Wheels (Ackermann pivot at z = -half_wb)
        for sx in [-half_w, half_w] {
            root.spawn((
                Transform::from_xyz(sx, 0.24, -half_wb),
                Visibility::default(),
                FrontWheelSteeringPivot { is_player },
            ))
            .with_children(|pivot| {
                pivot.spawn((
                    Mesh3d(tyre_mesh.clone()),
                    MeshMaterial3d(dark_mat.clone()),
                    Transform::from_rotation(Quat::from_rotation_z(FRAC_PI_2)),
                ));
                pivot.spawn((
                    Mesh3d(hub_mesh.clone()),
                    MeshMaterial3d(hub_mat.clone()),
                    Transform::from_rotation(Quat::from_rotation_z(FRAC_PI_2)),
                ));
            });
        }

        // 2 Rear Driven Wheels (at z = +half_wb)
        for sx in [-(half_w + 0.03), half_w + 0.03] {
            root.spawn((
                Mesh3d(tyre_mesh.clone()),
                MeshMaterial3d(dark_mat.clone()),
                Transform::from_xyz(sx, 0.24, half_wb)
                    .with_rotation(Quat::from_rotation_z(FRAC_PI_2)),
            ));
            root.spawn((
                Mesh3d(hub_mesh.clone()),
                MeshMaterial3d(hub_mat.clone()),
                Transform::from_xyz(sx, 0.24, half_wb)
                    .with_rotation(Quat::from_rotation_z(FRAC_PI_2)),
            ));
        }

        // Car-attached 3D Ground Turn Arrows: Blue = Car Left (-X), Orange = Car Right (+X)
        if let Some((blue_mat, orange_mat)) = turn_arrows {
            root.spawn((
                Mesh3d(meshes.add(build_turn_arrow_mesh(-1.0))),
                MeshMaterial3d(blue_mat),
                Transform::from_xyz(0.0, 0.085, 0.0),
                TurnArrowMarker,
            ));
            root.spawn((
                Mesh3d(meshes.add(build_turn_arrow_mesh(1.0))),
                MeshMaterial3d(orange_mat),
                Transform::from_xyz(0.0, 0.085, 0.0),
                TurnArrowMarker,
            ));
        }
    });
}

#[derive(Resource)]
pub struct SimulationWorld {
    pub player: KartPhysics,
    pub ai: KartPhysics,
    pub race: RaceProgress,
    pub governor: crate::sim::GovernorLevel,
    pub orientation: OrientationState,
}

impl Default for SimulationWorld {
    fn default() -> Self {
        Self {
            player: KartPhysics::player_start(),
            ai: KartPhysics::ai_start(),
            race: RaceProgress::default(),
            governor: crate::sim::GovernorLevel::default(),
            orientation: OrientationState::Sideways,
        }
    }
}

/// Sync 3D transforms, wheel steering angles, chassis lean/pitch, headlight/brake glow,
/// Blue/Orange arrow emphasis, checkpoint beacons, and active camera mode.
#[allow(clippy::too_many_arguments)]
pub fn sync_scene_visuals(
    time: Res<Time>,
    mut sim: ResMut<SimulationWorld>,
    mut cam_rig: ResMut<CameraRigState>,
    dyn_mats: Res<DynamicVisualMaterials>,
    mut materials: ResMut<Assets<StandardMaterial>>,
    mut root_q: Query<(&KartVisualRoot, &mut Transform), Without<MainCamera>>,
    mut chassis_q: Query<
        (&KartChassisVisual, &mut Transform),
        (Without<KartVisualRoot>, Without<MainCamera>),
    >,
    mut wheel_q: Query<
        (&FrontWheelSteeringPivot, &mut Transform),
        (
            Without<KartVisualRoot>,
            Without<KartChassisVisual>,
            Without<MainCamera>,
        ),
    >,
    mut beacon_q: Query<(&CheckpointBeacon, &mut MeshMaterial3d<StandardMaterial>)>,
    mut cam_q: Query<(&mut Transform, &mut Projection), With<MainCamera>>,
) {
    let dt = time.delta_secs().min(0.05);

    // 1. Kart roots (position + heading yaw)
    for (root, mut tf) in &mut root_q {
        let k = if root.is_player { &sim.player } else { &sim.ai };
        tf.translation = track_to_world(k.pos, 0.0);
        // Local -Z maps to 2D forward (cos(yaw), sin(yaw)) via rotation_y(yaw - PI/2)
        tf.rotation = Quat::from_rotation_y(k.yaw - FRAC_PI_2);
    }

    // 2. Chassis expressive roll + pitch
    for (chassis, mut tf) in &mut chassis_q {
        let k = if chassis.is_player {
            &sim.player
        } else {
            &sim.ai
        };
        tf.rotation = Quat::from_rotation_z(k.roll_rad) * Quat::from_rotation_x(k.pitch_rad);
    }

    // 3. Turning front wheels (+steer_angle = right = rotation_y(-delta))
    for (wheel, mut tf) in &mut wheel_q {
        let k = if wheel.is_player { &sim.player } else { &sim.ai };
        tf.rotation = Quat::from_rotation_y(-k.steer_angle);
    }

    // 4. Camera mode controller + orientation classification
    let player_world = track_to_world(sim.player.pos, 0.4);
    let ai_world = track_to_world(sim.ai.pos, 0.4);
    let cam_fwd_2d = match cam_rig.mode {
        CameraMode::FixedOverhead => Vec2::new(0.0, 1.0),
        CameraMode::ElevatedDriverStand => Vec2::new(0.0, 1.0),
        CameraMode::ChaseCam => sim.player.forward_2d(),
    };
    sim.orientation = classify_orientation(sim.player.forward_2d(), cam_fwd_2d);

    if let Ok((mut cam_tf, mut proj)) = cam_q.single_mut() {
        match cam_rig.mode {
            CameraMode::FixedOverhead => {
                // Stationary high-angle viewpoint (~70 deg downward, 35 deg FOV) framing 100% of track
                *cam_tf = Transform::from_xyz(0.0, 51.5, 22.8)
                    .looking_at(Vec3::new(0.0, 0.0, 2.3), Vec3::Y);
                if let Projection::Perspective(ref mut p) = *proj {
                    p.fov = 35.0_f32.to_radians();
                }
            }
            CameraMode::ElevatedDriverStand => {
                // Stationary rostrum camera on the south driver's stand, gently panning within track bounds
                let cam_pos = Vec3::new(0.0, 10.8, 22.8);
                let focus_mix = player_world * 0.72 + ai_world * 0.28;
                let desired_target = Vec3::new(
                    (focus_mix.x * 0.46).clamp(-7.5, 7.5),
                    0.4,
                    (focus_mix.z * 0.36).clamp(-4.5, 4.5),
                );
                cam_rig.driver_look_target = cam_rig
                    .driver_look_target
                    .lerp(desired_target, (4.5 * dt).min(1.0));
                *cam_tf = Transform::from_translation(cam_pos)
                    .looking_at(cam_rig.driver_look_target, Vec3::Y);
                if let Projection::Perspective(ref mut p) = *proj {
                    p.fov = 45.0_f32.to_radians();
                }
            }
            CameraMode::ChaseCam => {
                // Smooth behind-the-kart comparison camera
                let mut diff = sim.player.yaw - cam_rig.chase_yaw;
                while diff > PI {
                    diff -= 2.0 * PI;
                }
                while diff < -PI {
                    diff += 2.0 * PI;
                }
                cam_rig.chase_yaw += diff * (7.0 * dt).min(1.0);
                let back_2d = -Vec2::new(cam_rig.chase_yaw.cos(), cam_rig.chase_yaw.sin());
                let cam_pos = track_to_world(sim.player.pos + back_2d * 4.8, 2.35);
                let look_at = track_to_world(sim.player.pos - back_2d * 1.6, 0.65);
                *cam_tf = Transform::from_translation(cam_pos).looking_at(look_at, Vec3::Y);
                if let Projection::Perspective(ref mut p) = *proj {
                    p.fov = 52.0_f32.to_radians();
                }
            }
        }
    }

    // 5. Dynamic headlight boost when heading TOWARD, brake light glow, and active turn-arrow boost
    if let Some(mut hl) = materials.get_mut(&dyn_mats.player_headlight) {
        hl.emissive = if sim.orientation == OrientationState::TowardFlip {
            LinearRgba::rgb(24.0, 24.0, 21.0)
        } else {
            LinearRgba::rgb(12.0, 12.0, 10.5)
        };
    }
    if let Some(mut tl) = materials.get_mut(&dyn_mats.player_taillight) {
        tl.emissive = if sim.player.braking || sim.player.speed < -0.15 {
            LinearRgba::rgb(20.0, 1.0, 0.6)
        } else {
            LinearRgba::rgb(5.5, 0.35, 0.25)
        };
    }
    if let Some(mut blue) = materials.get_mut(&dyn_mats.left_blue_arrow) {
        let boost = 1.0 + (-sim.player.last_steer).max(0.0) * 1.6;
        blue.emissive = LinearRgba::rgb(0.45 * boost, 2.2 * boost, 5.2 * boost);
    }
    if let Some(mut orange) = materials.get_mut(&dyn_mats.right_orange_arrow) {
        let boost = 1.0 + sim.player.last_steer.max(0.0) * 1.6;
        orange.emissive = LinearRgba::rgb(5.2 * boost, 2.1 * boost, 0.25 * boost);
    }

    // 6. Checkpoint beacon colours (Next = bright yellow, Cleared = emerald green, Pending = slate)
    for (beacon, mut mat_handle) in &mut beacon_q {
        if sim.race.cp_cleared[beacon.cp_index] {
            mat_handle.0 = dyn_mats.cp_cleared_mat.clone();
        } else if beacon.cp_index == sim.race.next_cp {
            mat_handle.0 = dyn_mats.cp_next_mat.clone();
        } else {
            mat_handle.0 = dyn_mats.cp_idle_mat.clone();
        }
    }
}
