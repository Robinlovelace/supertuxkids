package superkidskarts

import "core:c"
import "core:math"
import rl "vendor:raylib"
import "vendor:raylib/rlgl"

// Clean GLSL 330 sunlit toy-box directional + hemisphere ambient shader
SUN_VS :: `#version 330
in vec3 vertexPosition;
in vec2 vertexTexCoord;
in vec3 vertexNormal;
in vec4 vertexColor;

uniform mat4 mvp;
uniform mat4 matModel;
uniform mat4 matNormal;

out vec3 fragNormal;
out vec3 fragWorldPos;
out vec4 fragColor;

void main() {
    vec4 wp = matModel * vec4(vertexPosition, 1.0);
    fragWorldPos = wp.xyz;
    fragNormal = normalize(vec3(matNormal * vec4(vertexNormal, 0.0)));
    fragColor = vertexColor;
    gl_Position = mvp * vec4(vertexPosition, 1.0);
}
`

SUN_FS :: `#version 330
in vec3 fragNormal;
in vec3 fragWorldPos;
in vec4 fragColor;

uniform vec4 colDiffuse;
uniform vec3 sunDir;
uniform vec3 viewPos;

out vec4 finalColor;

void main() {
    vec3 N = normalize(fragNormal);
    vec3 L = normalize(sunDir);
    vec3 V = normalize(viewPos - fragWorldPos);
    vec3 H = normalize(L + V);

    float ndl = max(dot(N, L), 0.0);
    // Warm sunlit diffuse + cool sky / warm grass hemisphere fill
    float hemi = N.y * 0.5 + 0.5;
    vec3 ambient = mix(vec3(0.32, 0.36, 0.38), vec3(0.54, 0.60, 0.68), hemi);
    vec3 diffuse = vec3(0.76, 0.74, 0.68) * ndl;
    float spec = pow(max(dot(N, H), 0.0), 28.0) * 0.16 * step(0.05, ndl);

    vec4 base = colDiffuse * fragColor;
    vec3 lit = base.rgb * (ambient + diffuse) + vec3(spec);
    finalColor = vec4(lit, base.a);
}
`

Bumper_Block :: struct {
	pos_2d:  [2]f32,
	yaw_rad: f32,
	length:  f32,
	is_red:  bool,
}

Scene_Renderer :: struct {
	shader:        rl.Shader,
	sun_dir_loc:   c.int,
	view_pos_loc:  c.int,
	mat_lit:       rl.Material,

	cube_mesh:     rl.Mesh,
	cyl_mesh:      rl.Mesh,
	sphere_mesh:   rl.Mesh,
	cone_mesh:     rl.Mesh,
	asphalt_mesh:  rl.Mesh,
	outer_line:    rl.Mesh,
	inner_line:    rl.Mesh,

	bumpers:       [dynamic]Bumper_Block,
	camera:        rl.Camera3D,
	chase_yaw:     f32,
	stand_target:  rl.Vector3,
}

// Convert 2D sim coordinate (x East, y North) to Raylib 3D (x East, y Up, -y North).
to_world3 :: proc(p: [2]f32, height: f32 = 0.0) -> rl.Vector3 {
	return {p.x, height, -p.y}
}

// Build a smooth flat annular oval ribbon mesh (used for asphalt road & painted border lines).
build_oval_ribbon_mesh :: proc(r_inner, r_outer, y_height: f32, segs: int) -> rl.Mesh {
	vert_count := (segs + 1) * 2
	tri_count := segs * 2

	verts := cast([^]f32)rl.MemAlloc(c.uint(vert_count * 3 * size_of(f32)))
	norms := cast([^]f32)rl.MemAlloc(c.uint(vert_count * 3 * size_of(f32)))
	uvs   := cast([^]f32)rl.MemAlloc(c.uint(vert_count * 2 * size_of(f32)))
	idxs  := cast([^]u16)rl.MemAlloc(c.uint(tri_count * 3 * size_of(u16)))

	total_len := oval_total_length()
	for i in 0 ..= segs {
		t := f32(i) / f32(segs)
		s := t * total_len
		p_in, _ := oval_point_at_arc(s, r_inner - TRACK_RADIUS)
		p_out, _ := oval_point_at_arc(s, r_outer - TRACK_RADIUS)

		v0 := i * 2
		v1 := v0 + 1

		// Inner vertex
		verts[v0 * 3 + 0] = p_in.x
		verts[v0 * 3 + 1] = y_height
		verts[v0 * 3 + 2] = -p_in.y
		norms[v0 * 3 + 0] = 0.0
		norms[v0 * 3 + 1] = 1.0
		norms[v0 * 3 + 2] = 0.0
		uvs[v0 * 2 + 0] = t * 16.0
		uvs[v0 * 2 + 1] = 0.0

		// Outer vertex
		verts[v1 * 3 + 0] = p_out.x
		verts[v1 * 3 + 1] = y_height
		verts[v1 * 3 + 2] = -p_out.y
		norms[v1 * 3 + 0] = 0.0
		norms[v1 * 3 + 1] = 1.0
		norms[v1 * 3 + 2] = 0.0
		uvs[v1 * 2 + 0] = t * 16.0
		uvs[v1 * 2 + 1] = 1.0
	}

	for i in 0 ..< segs {
		v0 := u16(i * 2)
		v1 := v0 + 1
		v2 := v0 + 2
		v3 := v0 + 3
		base := i * 6
		// Up-facing (+Y) CCW winding in Raylib right-handed 3D
		idxs[base + 0] = v0
		idxs[base + 1] = v1
		idxs[base + 2] = v2
		idxs[base + 3] = v1
		idxs[base + 4] = v3
		idxs[base + 5] = v2
	}

	mesh := rl.Mesh{
		vertexCount   = c.int(vert_count),
		triangleCount = c.int(tri_count),
		vertices      = verts,
		normals       = norms,
		texcoords     = uvs,
		indices       = idxs,
	}
	rl.UploadMesh(&mesh, false)
	return mesh
}

init_renderer :: proc(w: ^World) -> Scene_Renderer {
	r: Scene_Renderer

	r.shader = rl.LoadShaderFromMemory(SUN_VS, SUN_FS)
	r.sun_dir_loc = rl.GetShaderLocation(r.shader, "sunDir")
	r.view_pos_loc = rl.GetShaderLocation(r.shader, "viewPos")

	sun_dir := [3]f32{0.42, 0.86, 0.28}
	rl.SetShaderValue(r.shader, r.sun_dir_loc, &sun_dir, .VEC3)

	r.mat_lit = rl.LoadMaterialDefault()
	r.mat_lit.shader = r.shader

	r.cube_mesh = rl.GenMeshCube(1.0, 1.0, 1.0)
	r.cyl_mesh = rl.GenMeshCylinder(0.5, 1.0, 16)
	r.sphere_mesh = rl.GenMeshSphere(0.5, 12, 16)
	r.cone_mesh = rl.GenMeshCone(0.5, 1.0, 14)

	r.asphalt_mesh = build_oval_ribbon_mesh(TRACK_INNER_RADIUS, TRACK_OUTER_RADIUS, 0.02, 112)
	r.outer_line = build_oval_ribbon_mesh(TRACK_OUTER_RADIUS - 0.16, TRACK_OUTER_RADIUS - 0.02, 0.028, 112)
	r.inner_line = build_oval_ribbon_mesh(TRACK_INNER_RADIUS + 0.02, TRACK_INNER_RADIUS + 0.16, 0.028, 112)

	// Precompute uniform alternating red/white foam bumper rail blocks around outer & inner oval edges
	build_bumper_ring :: proc(out: ^[dynamic]Bumper_Block, lane_offset: f32, target_block_len: f32) {
		r := TRACK_RADIUS + lane_offset
		ring_len := 4.0 * TRACK_HALF_STRAIGHT + 2.0 * math.PI * r
		count := int(math.round(ring_len / target_block_len))
		if (count & 1) == 1 {
			count += 1 // Even count ensures clean red/white alternation around seam
		}
		step := ring_len / f32(count)
		half_arc := math.PI * r

		sample_ring :: proc(s_in, r, half_arc, ring_len: f32) -> (pos, tan: [2]f32) {
			s := math.mod(s_in, ring_len)
			if s < 0 { s += ring_len }
			if s < TRACK_HALF_STRAIGHT {
				return {s, -r}, {1.0, 0.0}
			}
			s -= TRACK_HALF_STRAIGHT
			if s < half_arc {
				ang := -0.5 * math.PI + (s / r)
				return {TRACK_HALF_STRAIGHT + r * math.cos(ang), r * math.sin(ang)}, {-math.sin(ang), math.cos(ang)}
			}
			s -= half_arc
			if s < 2.0 * TRACK_HALF_STRAIGHT {
				return {TRACK_HALF_STRAIGHT - s, r}, {-1.0, 0.0}
			}
			s -= 2.0 * TRACK_HALF_STRAIGHT
			if s < half_arc {
				ang := 0.5 * math.PI + (s / r)
				return {-TRACK_HALF_STRAIGHT + r * math.cos(ang), r * math.sin(ang)}, {-math.sin(ang), math.cos(ang)}
			}
			s -= half_arc
			return {-TRACK_HALF_STRAIGHT + s, -r}, {1.0, 0.0}
		}

		for i in 0 ..< count {
			s := (f32(i) + 0.5) * step
			pos, tan := sample_ring(s, r, half_arc, ring_len)
			yaw := math.atan2(tan.y, tan.x)
			append(out, Bumper_Block{pos_2d = pos, yaw_rad = yaw, length = step * 0.94, is_red = (i % 2) == 0})
		}
	}
	build_bumper_ring(&r.bumpers, +(TRACK_HALF_WIDTH + 0.28), 1.65)
	build_bumper_ring(&r.bumpers, -(TRACK_HALF_WIDTH + 0.28), 1.50)

	r.chase_yaw = w.player.heading
	r.stand_target = {0.0, 0.0, 0.0}
	r.camera = rl.Camera3D{
		position   = {0.0, 47.0, 22.0},
		target     = {0.0, 0.0, 2.35},
		up         = {0.0, 1.0, 0.0},
		fovy       = 39.5,
		projection = .PERSPECTIVE,
	}
	return r
}

unload_renderer :: proc(r: ^Scene_Renderer) {
	delete(r.bumpers)
	rl.UnloadMesh(r.cube_mesh)
	rl.UnloadMesh(r.cyl_mesh)
	rl.UnloadMesh(r.sphere_mesh)
	rl.UnloadMesh(r.cone_mesh)
	rl.UnloadMesh(r.asphalt_mesh)
	rl.UnloadMesh(r.outer_line)
	rl.UnloadMesh(r.inner_line)
	// Detach custom shader before unloading default material so shader is freed cleanly once
	r.mat_lit.shader = rl.Shader{}
	rl.UnloadMaterial(r.mat_lit)
	rl.UnloadShader(r.shader)
}

draw_lit_mesh :: proc(r: ^Scene_Renderer, mesh: rl.Mesh, xf: rl.Matrix, color: rl.Color) {
	r.mat_lit.maps[rl.MaterialMapIndex.ALBEDO].color = color
	rl.DrawMesh(mesh, r.mat_lit, xf)
}

draw_lit_box :: proc(r: ^Scene_Renderer, pos: rl.Vector3, size: rl.Vector3, yaw: f32, color: rl.Color) {
	xf := rl.MatrixTranslate(pos.x, pos.y, pos.z) * rl.MatrixRotateY(yaw) * rl.MatrixScale(size.x, size.y, size.z)
	draw_lit_mesh(r, r.cube_mesh, xf, color)
}

draw_lit_cyl :: proc(r: ^Scene_Renderer, pos: rl.Vector3, radius, height: f32, color: rl.Color) {
	// GenMeshCylinder base sits at y = 0..height -> centre vertically by translating y - height*0.5
	xf := rl.MatrixTranslate(pos.x, pos.y - 0.5 * height, pos.z) * rl.MatrixScale(radius * 2.0, height, radius * 2.0)
	draw_lit_mesh(r, r.cyl_mesh, xf, color)
}

update_camera :: proc(r: ^Scene_Renderer, w: ^World, dt: f32) {
	switch w.camera_mode {
	case .Fixed_Overhead:
		// Stationary high-angle (~67 deg pitch, 39.5 deg FOV) south-edge viewpoint framing 100% of track & driver's stand
		r.camera.position = {0.0, 47.0, 22.0}
		r.camera.target = {0.0, 0.0, 2.35}
		r.camera.up = {0.0, 1.0, 0.0}
		r.camera.fovy = 39.5
		w.cam_fwd_2d = {0.0, 1.0} // Stationary north-facing reference

	case .Drivers_Stand:
		// Stationary elevated rostrum beside south straight; gently pans look-at target without ever orbiting behind kart
		stand_pos := rl.Vector3{0.0, 10.5, 16.8}
		mid_x := 0.72 * w.player.pos.x + 0.28 * w.ai_kart.pos.x
		mid_y := 0.72 * w.player.pos.y + 0.28 * w.ai_kart.pos.y
		desired := rl.Vector3{
			math.clamp(mid_x * 0.55, -7.5, 7.5),
			0.3,
			math.clamp(-mid_y * 0.55, -4.5, 4.5),
		}
		blend := min(1.0, 4.0 * dt)
		r.stand_target.x += (desired.x - r.stand_target.x) * blend
		r.stand_target.y += (desired.y - r.stand_target.y) * blend
		r.stand_target.z += (desired.z - r.stand_target.z) * blend

		r.camera.position = stand_pos
		r.camera.target = r.stand_target
		r.camera.up = {0.0, 1.0, 0.0}
		r.camera.fovy = 46.0
		// Horizontal camera look vector in 2D sim coordinates (+X East, +Y = -Z North)
		dx := r.stand_target.x - stand_pos.x
		dy := -(r.stand_target.z - stand_pos.z)
		w.cam_fwd_2d = vec2_norm({dx, dy})

	case .Chase:
		// Smooth behind-the-kart compare-and-verify camera
		dh := wrap_angle(w.player.heading - r.chase_yaw)
		r.chase_yaw = wrap_angle(r.chase_yaw + dh * min(1.0, 6.5 * dt))
		fwd := kart_forward_2d(r.chase_yaw)
		cam_pos_2d := w.player.pos - fwd * 4.8
		look_2d := w.player.pos + fwd * 3.0
		r.camera.position = to_world3(cam_pos_2d, 2.35)
		r.camera.target = to_world3(look_2d, 0.55)
		r.camera.up = {0.0, 1.0, 0.0}
		r.camera.fovy = 52.0
		w.cam_fwd_2d = vec2_norm(fwd)
	}

	view_pos := [3]f32{r.camera.position.x, r.camera.position.y, r.camera.position.z}
	rl.SetShaderValue(r.shader, r.view_pos_loc, &view_pos, .VEC3)
	w.orient_state, w.orient_dot = classify_orientation(w.player.heading, w.cam_fwd_2d)
}

draw_ground_and_track :: proc(r: ^Scene_Renderer, w: ^World) {
	// 1. Bright sunlit backyard grass base + alternating mown grass stripes
	draw_lit_box(r, {0.0, -0.15, 0.0}, {100.0, 0.30, 80.0}, 0.0, {96, 178, 72, 255})
	for i in -12 ..= 12 {
		if (i & 1) == 0 {
			draw_lit_box(r, {f32(i) * 3.2, -0.005, 0.0}, {1.6, 0.012, 68.0}, 0.0, {110, 192, 82, 255})
		}
	}

	// Subtle suburban concrete patio / driveway apron behind the south driver's stand
	draw_lit_box(r, {0.0, 0.006, 16.5}, {22.0, 0.02, 5.2}, 0.0, {188, 184, 174, 255})

	// Painted blue side garage training bay (north-west lawn decorative landmark from Lesson 5)
	draw_lit_box(r, {-15.8, 0.012, -13.9}, {4.4, 0.02, 3.0}, 0.0, {76, 82, 92, 255})
	draw_lit_box(r, {-15.8, 0.026, -15.35}, {4.4, 0.02, 0.14}, 0.0, {66, 165, 245, 255})
	draw_lit_box(r, {-17.95, 0.026, -13.9}, {0.14, 0.02, 3.0}, 0.0, {66, 165, 245, 255})
	draw_lit_box(r, {-13.65, 0.026, -13.9}, {0.14, 0.02, 3.0}, 0.0, {66, 165, 245, 255})

	// 2. Crisp asphalt oval road & painted white road edges
	ident := rl.Matrix(1)
	draw_lit_mesh(r, r.asphalt_mesh, ident, {56, 61, 70, 255})
	draw_lit_mesh(r, r.outer_line, ident, {236, 240, 246, 255})
	draw_lit_mesh(r, r.inner_line, ident, {236, 240, 246, 255})

	// Dashed yellow centreline around the oval
	total := oval_total_length()
	dash_count := 44
	for i in 0 ..< dash_count {
		s := (f32(i) + 0.5) * (total / f32(dash_count))
		pos, tan := oval_point_at_arc(s, 0.0)
		yaw := math.atan2(tan.y, tan.x)
		draw_lit_box(r, to_world3(pos, 0.03), {1.15, 0.012, 0.14}, yaw, {246, 206, 74, 255})
	}

	// 3. Painted black-and-white checkered Start/Finish line at (0, -9.0)
	squares := 10
	sq_w := TRACK_ROAD_WIDTH / f32(squares)
	for col in 0 ..< 2 {
		for row in 0 ..< squares {
			cx := -0.35 + f32(col) * 0.70
			cy := -TRACK_RADIUS - TRACK_HALF_WIDTH + (f32(row) + 0.5) * sq_w
			is_white := ((col + row) % 2) == 0
			col_c := rl.Color{248, 250, 252, 255} if is_white else rl.Color{28, 32, 38, 255}
			draw_lit_box(r, to_world3({cx, cy}, 0.034), {0.70, 0.014, sq_w}, 0.0, col_c)
		}
	}

	// Start/Finish slim red-white side pylons (low enough never to block overhead view)
	draw_lit_cyl(r, to_world3({0.0, -TRACK_OUTER_RADIUS - 0.55}, 0.95), 0.18, 1.9, {230, 56, 56, 255})
	draw_lit_cyl(r, to_world3({0.0, -TRACK_INNER_RADIUS + 0.55}, 0.95), 0.18, 1.9, {230, 56, 56, 255})
	draw_lit_box(r, to_world3({0.0, -TRACK_RADIUS}, 1.95), {0.26, 0.24, TRACK_ROAD_WIDTH + 1.3}, 0.0, {245, 248, 252, 255})

	// 4. 4 Ordered Anti-Cheat Checkpoint Gates (East, North, West, Start/Finish)
	pulse := 0.5 + 0.5 * math.sin(w.sim_time * 6.0)
	for gate, idx in CHECKPOINTS {
		is_next := idx == w.player.next_cp
		passed := idx < w.player.next_cp
		gate_col: rl.Color
		if is_next {
			gate_col = {255, u8(195 + 50 * pulse), 40, 255}
		} else if passed {
			gate_col = {68, 214, 126, 255}
		} else {
			gate_col = {82, 188, 248, 255}
		}

		// Painted ground strip (except Start/Finish which already has checkers)
		if !gate.is_lap_line {
			seg := gate.p1 - gate.p0
			seg_len := vec2_len(seg) - 0.5
			yaw := math.atan2(seg.y, seg.x)
			draw_lit_box(r, to_world3(gate.center, 0.033), {seg_len, 0.015, 0.34}, yaw, gate_col)
		}

		// Glowing corner beacons flanking the gate
		beacon_h: f32 = 1.25 if is_next else 0.78
		beacon_r: f32 = 0.24 if is_next else 0.17
		p_a := gate.p0 + (gate.p0 - gate.center) * 0.08
		p_b := gate.p1 + (gate.p1 - gate.center) * 0.08
		draw_lit_cyl(r, to_world3(p_a, beacon_h * 0.5), beacon_r, beacon_h, gate_col)
		draw_lit_cyl(r, to_world3(p_b, beacon_h * 0.5), beacon_r, beacon_h, gate_col)
		if is_next {
			s_xf_a := rl.MatrixTranslate(p_a.x, beacon_h + 0.22, -p_a.y) * rl.MatrixScale(0.46, 0.46, 0.46)
			s_xf_b := rl.MatrixTranslate(p_b.x, beacon_h + 0.22, -p_b.y) * rl.MatrixScale(0.46, 0.46, 0.46)
			draw_lit_mesh(r, r.sphere_mesh, s_xf_a, {255, 232, 96, 255})
			draw_lit_mesh(r, r.sphere_mesh, s_xf_b, {255, 232, 96, 255})
		}
	}

	// 5. Alternating Red & White Foam Bumper Rails
	for b in r.bumpers {
		col := rl.Color{228, 52, 52, 255} if b.is_red else rl.Color{245, 248, 252, 255}
		draw_lit_box(r, to_world3(b.pos_2d, 0.26), {b.length, 0.48, 0.46}, b.yaw_rad, col)
	}

	// 6. Timber RC Driver's Stand Deck along south edge (z = +14.4 -> sim y = -14.4)
	stand_z: f32 = 14.4
	wood_deck := rl.Color{178, 124, 72, 255}
	wood_dark := rl.Color{132, 88, 48, 255}
	rail_col  := rl.Color{235, 212, 178, 255}
	// Raised platform deck
	draw_lit_box(r, {0.0, 1.35, stand_z}, {7.8, 0.22, 2.4}, 0.0, wood_deck)
	// Four support posts
	for sx in ([2]f32{-3.5, 3.5}) {
		for sz in ([2]f32{stand_z - 0.95, stand_z + 0.95}) {
			draw_lit_box(r, {sx, 1.15, sz}, {0.24, 2.30, 0.24}, 0.0, wood_dark)
		}
	}
	// Safety front/side railings
	draw_lit_box(r, {0.0, 2.25, stand_z - 0.95}, {7.4, 0.14, 0.14}, 0.0, rail_col)
	draw_lit_box(r, {-3.5, 2.25, stand_z}, {0.14, 0.14, 2.0}, 0.0, rail_col)
	draw_lit_box(r, {3.5, 2.25, stand_z}, {0.14, 0.14, 2.0}, 0.0, rail_col)
	// Steps on the east side
	for step in 0 ..< 4 {
		draw_lit_box(r, {4.15 + f32(step) * 0.42, 1.10 - f32(step) * 0.30, stand_z}, {0.42, 0.18, 1.25}, 0.0, wood_deck)
	}
	// Little driver standing on deck holding a T12 transmitter looking North (-Z)
	draw_lit_cyl(r, {0.0, 2.02, stand_z - 0.15}, 0.26, 1.05, {48, 126, 224, 255}) // Jacket
	head_xf := rl.MatrixTranslate(0.0, 2.74, stand_z - 0.15) * rl.MatrixScale(0.46, 0.46, 0.46)
	draw_lit_mesh(r, r.sphere_mesh, head_xf, {244, 206, 172, 255})
	draw_lit_box(r, {0.0, 2.15, stand_z - 0.56}, {0.42, 0.22, 0.18}, 0.0, {36, 40, 48, 255}) // T12 Radio

	// 7. Decorative Soft Orange Training Cones in the inner grass island & perimeter
	cone_spots := [][2]f32{
		{-7.5, 0.0}, {0.0, 0.0}, {7.5, 0.0},
		{-4.2, 2.4}, {4.2, -2.4}, {-4.2, -2.4}, {4.2, 2.4},
	}
	for cp in cone_spots {
		draw_lit_box(r, to_world3(cp, 0.04), {0.68, 0.08, 0.68}, 0.0, {242, 114, 28, 255})
		c_xf := rl.MatrixTranslate(cp.x, 0.08, -cp.y) * rl.MatrixScale(0.56, 0.85, 0.56)
		draw_lit_mesh(r, r.cone_mesh, c_xf, {252, 122, 28, 255})
		ring_xf := rl.MatrixTranslate(cp.x, 0.44, -cp.y) * rl.MatrixScale(0.36, 0.16, 0.36)
		draw_lit_mesh(r, r.cyl_mesh, ring_xf, {248, 250, 252, 255})
	}

	// 8. Neat Backyard Timber Fence framing the yard (strictly outside camera sightlines)
	fence_col := rl.Color{166, 124, 80, 255}
	draw_lit_box(r, {0.0, 0.65, -16.8}, {48.0, 1.30, 0.22}, 0.0, fence_col)
	draw_lit_box(r, {-24.0, 0.65, 0.2}, {0.22, 1.30, 34.2}, 0.0, fence_col)
	draw_lit_box(r, {24.0, 0.65, 0.2}, {0.22, 1.30, 34.2}, 0.0, fence_col)
}

// Draw car-attached colour-coded ground turn arcs & arrowheads: Blue = car-LEFT, Orange = car-RIGHT.
draw_car_turn_arcs :: proc(k: ^Kart, orient: Orientation_State) {
	y := f32(0.085)
	fwd := kart_forward_2d(k.heading)
	right := kart_right_2d(k.heading)

	// Highlight active steer side so child sees direct gimbal <-> ground arc link
	left_boost := math.clamp(-k.steer_input, 0.0, 1.0)
	right_boost := math.clamp(k.steer_input, 0.0, 1.0)
	flip_boost: f32 = 1.0 if orient == .Toward_Flip else 0.90

	blue_col := rl.Color{
		u8(36 + 44 * left_boost),
		u8(156 + 76 * left_boost),
		255,
		u8((215 + 40 * left_boost) * flip_boost),
	}
	orange_col := rl.Color{
		255,
		u8(136 + 52 * right_boost),
		u8(20 + 34 * right_boost),
		u8((215 + 40 * right_boost) * flip_boost),
	}

	draw_side_arc :: proc(center: [2]f32, fwd, right: [2]f32, side: f32, y: f32, col: rl.Color, boost: f32) {
		segs := 10
		width := f32(0.28 + 0.10 * boost)

		eval_arc :: proc(center, fwd, right: [2]f32, side, t: f32) -> (pt, perp: [2]f32) {
			ang := t * 1.05
			local_f := 0.20 + 1.55 * math.sin(ang + 0.24)
			local_s := side * (0.92 + 1.28 * (1.0 - math.cos(ang + 0.18)))
			pt = center + fwd * local_f + right * local_s

			df := 1.55 * math.cos(ang + 0.24)
			ds := side * 1.28 * math.sin(ang + 0.18)
			tan := vec2_norm(fwd * df + right * ds)
			perp = {-tan.y, tan.x}
			return
		}

		// Flush batch before toggling backface culling so triangles render cleanly from above
		rlgl.DrawRenderBatchActive()
		rlgl.DisableBackfaceCulling()
		rlgl.Begin(rlgl.TRIANGLES)

		for i in 0 ..< segs {
			t0 := f32(i) / f32(segs)
			t1 := f32(i + 1) / f32(segs)
			p0, n0 := eval_arc(center, fwd, right, side, t0)
			p1, n1 := eval_arc(center, fwd, right, side, t1)

			a := p0 - n0 * width
			b := p0 + n0 * width
			c_pt := p1 - n1 * width
			d := p1 + n1 * width

			rlgl.Color4ub(col.r, col.g, col.b, col.a)
			rlgl.Vertex3f(a.x, y, -a.y)
			rlgl.Color4ub(col.r, col.g, col.b, col.a)
			rlgl.Vertex3f(b.x, y, -b.y)
			rlgl.Color4ub(col.r, col.g, col.b, col.a)
			rlgl.Vertex3f(d.x, y, -d.y)

			rlgl.Color4ub(col.r, col.g, col.b, col.a)
			rlgl.Vertex3f(a.x, y, -a.y)
			rlgl.Color4ub(col.r, col.g, col.b, col.a)
			rlgl.Vertex3f(d.x, y, -d.y)
			rlgl.Color4ub(col.r, col.g, col.b, col.a)
			rlgl.Vertex3f(c_pt.x, y, -c_pt.y)
		}

		// Crisp arrowhead chevron at the tip of the arc
		tip_base, tip_perp := eval_arc(center, fwd, right, side, 1.0)
		prev_pt, _ := eval_arc(center, fwd, right, side, 0.85)
		tip_dir := vec2_norm(tip_base - prev_pt)
		head_w := width * 2.10
		head_len := f32(0.72 + 0.16 * boost)
		v_tip := tip_base + tip_dir * head_len
		v_l := tip_base - tip_perp * head_w
		v_r := tip_base + tip_perp * head_w

		rlgl.Color4ub(col.r, col.g, col.b, col.a)
		rlgl.Vertex3f(v_l.x, y + 0.004, -v_l.y)
		rlgl.Color4ub(col.r, col.g, col.b, col.a)
		rlgl.Vertex3f(v_r.x, y + 0.004, -v_r.y)
		rlgl.Color4ub(col.r, col.g, col.b, col.a)
		rlgl.Vertex3f(v_tip.x, y + 0.004, -v_tip.y)

		rlgl.End()
		rlgl.DrawRenderBatchActive()
		rlgl.EnableBackfaceCulling()
	}

	draw_side_arc(k.pos, fwd, right, -1.0, y, blue_col, left_boost)
	draw_side_arc(k.pos, fwd, right, +1.0, y, orange_col, right_boost)
}

// Draw translucent white ground headlight beams so nose direction pops from overhead.
draw_headlight_beams :: proc(k: ^Kart, orient: Orientation_State) {
	fwd := kart_forward_2d(k.heading)
	right := kart_right_2d(k.heading)
	y := f32(0.072)
	beam_len: f32 = 4.2 if orient == .Toward_Flip else 2.8
	beam_alpha: u8 = 165 if orient == .Toward_Flip else 110

	rlgl.DrawRenderBatchActive()
	rlgl.DisableBackfaceCulling()
	rlgl.Begin(rlgl.TRIANGLES)
	for side in ([2]f32{-0.33, 0.33}) {
		origin := k.pos + fwd * 0.92 + right * side
		far_l := origin + fwd * beam_len + right * (-0.62)
		far_r := origin + fwd * beam_len + right * (+0.62)

		rlgl.Color4ub(255, 254, 224, beam_alpha)
		rlgl.Vertex3f(origin.x, y, -origin.y)
		rlgl.Color4ub(255, 252, 200, 18)
		rlgl.Vertex3f(far_l.x, y, -far_l.y)
		rlgl.Color4ub(255, 252, 200, 18)
		rlgl.Vertex3f(far_r.x, y, -far_r.y)
	}
	rlgl.End()
	rlgl.DrawRenderBatchActive()
	rlgl.EnableBackfaceCulling()
}

draw_kart :: proc(
	r: ^Scene_Renderer,
	k: ^Kart,
	body_col, accent_col, helmet_col: rl.Color,
	is_player: bool,
	orient: Orientation_State,
) {
	// Ground contact shadow
	yaw3d := -k.heading
	shadow_xf := rl.MatrixTranslate(k.pos.x, 0.036, -k.pos.y) *
		rl.MatrixRotateY(yaw3d) *
		rl.MatrixScale(KART_WIDTH * 1.18, 0.012, KART_LENGTH * 1.12)
	r.mat_lit.maps[rl.MaterialMapIndex.ALBEDO].color = {18, 22, 28, 130}
	rl.DrawMesh(r.cyl_mesh, r.mat_lit, shadow_xf)

	// Car-relative ground turn arcs & headlight projection beams
	if is_player {
		draw_car_turn_arcs(k, orient)
	}
	draw_headlight_beams(k, orient if is_player else .Away)

	// Base kart transform (position + heading yaw)
	base_xf := rl.MatrixTranslate(k.pos.x, 0.0, -k.pos.y) * rl.MatrixRotateY(yaw3d)

	// Suspension-tilted chassis transform (roll around local +Z, pitch around local +X)
	chassis_xf := base_xf *
		rl.MatrixTranslate(0.0, 0.24, 0.0) *
		rl.MatrixRotateZ(k.body_roll) *
		rl.MatrixRotateX(k.body_pitch)

	// Main lower floor pan & side pods
	draw_lit_mesh(r, r.cube_mesh, chassis_xf * rl.MatrixTranslate(0.0, 0.08, 0.0) * rl.MatrixScale(1.06, 0.22, 1.56), body_col)
	// Racing stripe along spine
	draw_lit_mesh(r, r.cube_mesh, chassis_xf * rl.MatrixTranslate(0.0, 0.21, -0.06) * rl.MatrixScale(0.32, 0.06, 1.48), accent_col)
	// Tapered nose cone (points toward -Z local = forward!)
	draw_lit_mesh(r, r.cube_mesh, chassis_xf * rl.MatrixTranslate(0.0, 0.07, -0.84) * rl.MatrixScale(0.76, 0.18, 0.36), body_col)
	// Front bumper bar
	draw_lit_mesh(r, r.cube_mesh, chassis_xf * rl.MatrixTranslate(0.0, 0.03, -0.96) * rl.MatrixScale(0.96, 0.10, 0.12), {42, 46, 54, 255})

	// Cockpit tub + seat + driver torso & helmet
	draw_lit_mesh(r, r.cube_mesh, chassis_xf * rl.MatrixTranslate(0.0, 0.22, 0.08) * rl.MatrixScale(0.56, 0.18, 0.66), {38, 42, 50, 255})
	draw_lit_mesh(r, r.sphere_mesh, chassis_xf * rl.MatrixTranslate(0.0, 0.56, 0.06) * rl.MatrixScale(0.46, 0.44, 0.48), helmet_col)
	// Helmet visor facing forward (-Z)
	draw_lit_mesh(r, r.cube_mesh, chassis_xf * rl.MatrixTranslate(0.0, 0.57, -0.14) * rl.MatrixScale(0.34, 0.14, 0.14), {24, 34, 48, 255})

	// Rear spoiler wing + struts
	draw_lit_mesh(r, r.cube_mesh, chassis_xf * rl.MatrixTranslate(-0.34, 0.32, 0.72) * rl.MatrixScale(0.08, 0.34, 0.14), {42, 46, 54, 255})
	draw_lit_mesh(r, r.cube_mesh, chassis_xf * rl.MatrixTranslate(+0.34, 0.32, 0.72) * rl.MatrixScale(0.08, 0.34, 0.14), {42, 46, 54, 255})
	draw_lit_mesh(r, r.cube_mesh, chassis_xf * rl.MatrixTranslate(0.0, 0.50, 0.76) * rl.MatrixRotateX(0.18) * rl.MatrixScale(1.12, 0.08, 0.34), accent_col)

	// Bright glowing white LED headlights (unlit emission spheres for crisp pop)
	hl_size: f32 = 0.21 if (is_player && orient == .Toward_Flip) else 0.16
	hl_col := rl.Color{255, 255, 245, 255}
	for sx in ([2]f32{-0.31, 0.31}) {
		hl_xf := chassis_xf * rl.MatrixTranslate(sx, 0.15, -0.94)
		p_world := rl.Vector3{hl_xf[0, 3], hl_xf[1, 3], hl_xf[2, 3]}
		rl.DrawSphere(p_world, hl_size * 0.65, hl_col)
	}

	// Glowing red tail / brake lights (flare bright when braking or reversing)
	tl_col := rl.Color{255, 42, 32, 255} if k.braking else rl.Color{218, 28, 28, 255}
	tl_rad: f32 = 0.14 if k.braking else 0.10
	for sx in ([2]f32{-0.36, 0.36}) {
		tl_xf := chassis_xf * rl.MatrixTranslate(sx, 0.17, 0.80)
		p_world := rl.Vector3{tl_xf[0, 3], tl_xf[1, 3], tl_xf[2, 3]}
		rl.DrawSphere(p_world, tl_rad, tl_col)
	}

	// 4 Wheels (front pair visibly pivots with Ackermann steer angle `delta`)
	Wheel_Def :: struct {
		x, z:     f32,
		is_front: bool,
	}
	wheels := [4]Wheel_Def{
		{-0.60, -0.70, true},
		{+0.60, -0.70, true},
		{-0.62, +0.70, false},
		{+0.62, +0.70, false},
	}
	for wh in wheels {
		steer_rot := -k.steer_angle if wh.is_front else f32(0.0)
		w_rad: f32 = 0.22 if wh.is_front else 0.25
		w_thick: f32 = 0.20 if wh.is_front else 0.24

		// Orient cylinder axis along local X (rotate +Z 90 deg) and centre on axle
		w_xf := base_xf *
			rl.MatrixTranslate(wh.x, w_rad, wh.z) *
			rl.MatrixRotateY(steer_rot) *
			rl.MatrixRotateX(k.wheel_spin) *
			rl.MatrixRotateZ(0.5 * math.PI) *
			rl.MatrixTranslate(0.0, -0.5 * w_thick, 0.0) *
			rl.MatrixScale(w_rad * 2.0, w_thick, w_rad * 2.0)
		draw_lit_mesh(r, r.cyl_mesh, w_xf, {32, 35, 40, 255})

		// Bright alloy rim hubcap
		hub_xf := base_xf *
			rl.MatrixTranslate(wh.x, w_rad, wh.z) *
			rl.MatrixRotateY(steer_rot) *
			rl.MatrixRotateZ(0.5 * math.PI) *
			rl.MatrixTranslate(0.0, -0.5 * (w_thick + 0.03), 0.0) *
			rl.MatrixScale(w_rad * 1.05, w_thick + 0.03, w_rad * 1.05)
		draw_lit_mesh(r, r.cyl_mesh, hub_xf, {218, 224, 232, 255})
	}
}

render_scene_3d :: proc(r: ^Scene_Renderer, w: ^World) {
	rl.BeginMode3D(r.camera)
	draw_ground_and_track(r, w)

	// Player Kart #1: bright cherry-red & white racing stripe, sunlit yellow helmet
	draw_kart(
		r,
		&w.player,
		{232, 46, 54, 255},
		{248, 250, 252, 255},
		{252, 214, 52, 255},
		true,
		w.orient_state,
	)

	// AI Pace Kart #2: cheerful cyan-teal & lime accent, crisp white helmet
	draw_kart(
		r,
		&w.ai_kart,
		{26, 178, 198, 255},
		{168, 236, 62, 255},
		{244, 248, 252, 255},
		false,
		.Away,
	)
	rl.EndMode3D()
}
