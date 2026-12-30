// Zero-dependency WebGL2 3D toy-box renderer driven strictly by Blood WASM state.

const VS_SRC = `#version 300 es
precision highp float;
layout(location = 0) in vec3 aPos;
layout(location = 1) in vec3 aNorm;
layout(location = 2) in vec4 aCol;
layout(location = 3) in float aEmissive;

uniform mat4 uViewProj;
uniform mat4 uModel;

out vec3 vNorm;
out vec4 vCol;
out float vEmissive;
out vec3 vWorldPos;

void main() {
  vec4 wp = uModel * vec4(aPos, 1.0);
  vWorldPos = wp.xyz;
  vNorm = normalize(mat3(uModel) * aNorm);
  vCol = aCol;
  vEmissive = aEmissive;
  gl_Position = uViewProj * wp;
}
`;

const FS_SRC = `#version 300 es
precision highp float;
in vec3 vNorm;
in vec4 vCol;
in float vEmissive;
in vec3 vWorldPos;

out vec4 outColor;

void main() {
  vec3 N = normalize(vNorm);
  vec3 sunDir = normalize(vec3(0.38, -0.45, 0.81));
  float ndl = max(dot(N, sunDir), 0.0);
  // Warm sky/ground hemisphere fill for crisp toy-box readability
  float hemi = 0.5 + 0.5 * N.z;
  vec3 ambient = mix(vec3(0.28, 0.32, 0.36), vec3(0.56, 0.62, 0.70), hemi);
  vec3 sunCol = vec3(1.05, 1.00, 0.90) * ndl * 0.78;
  vec3 lit = vCol.rgb * (ambient + sunCol);
  vec3 finalRgb = mix(lit, vCol.rgb * 1.15, clamp(vEmissive, 0.0, 1.0));
  outColor = vec4(finalRgb, vCol.a);
}
`;

// Minimal mat4 helpers (column-major Float32Array)
function mat4Identity() {
  const m = new Float32Array(16);
  m[0] = m[5] = m[10] = m[15] = 1;
  return m;
}

function mat4Multiply(a, b) {
  const out = new Float32Array(16);
  for (let c = 0; c < 4; c++) {
    for (let r = 0; r < 4; r++) {
      out[c * 4 + r] =
        a[0 * 4 + r] * b[c * 4 + 0] +
        a[1 * 4 + r] * b[c * 4 + 1] +
        a[2 * 4 + r] * b[c * 4 + 2] +
        a[3 * 4 + r] * b[c * 4 + 3];
    }
  }
  return out;
}

function mat4Perspective(fovDeg, aspect, near, far) {
  const f = 1.0 / Math.tan((fovDeg * Math.PI) / 360.0);
  const nf = 1.0 / (near - far);
  const m = new Float32Array(16);
  m[0] = f / aspect;
  m[5] = f;
  m[10] = (far + near) * nf;
  m[11] = -1;
  m[14] = 2 * far * near * nf;
  return m;
}

function mat4LookAt(ex, ey, ez, tx, ty, tz, ux, uy, uz) {
  let zx = ex - tx, zy = ey - ty, zz = ez - tz;
  let zl = Math.hypot(zx, zy, zz) || 1;
  zx /= zl; zy /= zl; zz /= zl;
  let xx = uy * zz - uz * zy;
  let xy = uz * zx - ux * zz;
  let xz = ux * zy - uy * zx;
  let xl = Math.hypot(xx, xy, xz) || 1;
  xx /= xl; xy /= xl; xz /= xl;
  const yx = zy * xz - zz * xy;
  const yy = zz * xx - zx * xz;
  const yz = zx * xy - zy * xx;
  const m = new Float32Array(16);
  m[0] = xx; m[1] = yx; m[2] = zx; m[3] = 0;
  m[4] = xy; m[5] = yy; m[6] = zy; m[7] = 0;
  m[8] = xz; m[9] = yz; m[10] = zz; m[11] = 0;
  m[12] = -(xx * ex + xy * ey + xz * ez);
  m[13] = -(yx * ex + yy * ey + yz * ez);
  m[14] = -(zx * ex + zy * ey + zz * ez);
  m[15] = 1;
  return m;
}

function mat4Transform(x, y, z, yaw, pitch, roll) {
  const cz = Math.cos(yaw), sz = Math.sin(yaw);
  const cy = Math.cos(pitch), sy = Math.sin(pitch);
  const cx = Math.cos(roll), sx = Math.sin(roll);
  // Rz(yaw) * Ry(pitch) * Rx(roll)
  const m = new Float32Array(16);
  m[0] = cz * cy;
  m[1] = sz * cy;
  m[2] = -sy;
  m[3] = 0;
  m[4] = cz * sy * sx - sz * cx;
  m[5] = sz * sy * sx + cz * cx;
  m[6] = cy * sx;
  m[7] = 0;
  m[8] = cz * sy * cx + sz * sx;
  m[9] = sz * sy * cx - cz * sx;
  m[10] = cy * cx;
  m[11] = 0;
  m[12] = x;
  m[13] = y;
  m[14] = z;
  m[15] = 1;
  return m;
}

// Geometry builder: stride = 11 floats (pos3, norm3, col4, emissive1)
class MeshBuilder {
  constructor() {
    this.data = [];
  }
  pushTri(p0, p1, p2, col, emissive = 0, fixedNorm = null) {
    let nx, ny, nz;
    if (fixedNorm) {
      [nx, ny, nz] = fixedNorm;
    } else {
      const ux = p1[0] - p0[0], uy = p1[1] - p0[1], uz = p1[2] - p0[2];
      const vx = p2[0] - p0[0], vy = p2[1] - p0[1], vz = p2[2] - p0[2];
      nx = uy * vz - uz * vy;
      ny = uz * vx - ux * vz;
      nz = ux * vy - uy * vx;
      const len = Math.hypot(nx, ny, nz) || 1;
      nx /= len; ny /= len; nz /= len;
    }
    const r = col[0], g = col[1], b = col[2], a = col.length > 3 ? col[3] : 1.0;
    for (const p of [p0, p1, p2]) {
      this.data.push(p[0], p[1], p[2], nx, ny, nz, r, g, b, a, emissive);
    }
  }
  pushQuad(p0, p1, p2, p3, col, emissive = 0, fixedNorm = null) {
    this.pushTri(p0, p1, p2, col, emissive, fixedNorm);
    this.pushTri(p0, p2, p3, col, emissive, fixedNorm);
  }
  pushBox(cx, cy, cz, sx, sy, sz, col, emissive = 0) {
    const hx = sx * 0.5, hy = sy * 0.5, hz = sz * 0.5;
    const x0 = cx - hx, x1 = cx + hx;
    const y0 = cy - hy, y1 = cy + hy;
    const z0 = cz - hz, z1 = cz + hz;
    // Top (+Z)
    this.pushQuad([x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1], col, emissive, [0, 0, 1]);
    // Bottom (-Z)
    this.pushQuad([x0, y1, z0], [x1, y1, z0], [x1, y0, z0], [x0, y0, z0], col, emissive, [0, 0, -1]);
    // Front (+X)
    this.pushQuad([x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [x1, y0, z1], col, emissive, [1, 0, 0]);
    // Back (-X)
    this.pushQuad([x0, y1, z0], [x0, y0, z0], [x0, y0, z1], [x0, y1, z1], col, emissive, [-1, 0, 0]);
    // Left (+Y)
    this.pushQuad([x1, y1, z0], [x0, y1, z0], [x0, y1, z1], [x1, y1, z1], col, emissive, [0, 1, 0]);
    // Right (-Y)
    this.pushQuad([x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1], col, emissive, [0, -1, 0]);
  }
  pushCylinderZ(cx, cy, z0, z1, rBot, rTop, segs, col, emissive = 0) {
    for (let i = 0; i < segs; i++) {
      const a0 = (i / segs) * Math.PI * 2;
      const a1 = ((i + 1) / segs) * Math.PI * 2;
      const c0 = Math.cos(a0), s0 = Math.sin(a0);
      const c1 = Math.cos(a1), s1 = Math.sin(a1);
      const b0 = [cx + c0 * rBot, cy + s0 * rBot, z0];
      const b1 = [cx + c1 * rBot, cy + s1 * rBot, z0];
      const t0 = [cx + c0 * rTop, cy + s0 * rTop, z1];
      const t1 = [cx + c1 * rTop, cy + s1 * rTop, z1];
      this.pushQuad(b0, b1, t1, t0, col, emissive);
      if (rTop > 0.001) {
        this.pushTri([cx, cy, z1], t0, t1, col, emissive, [0, 0, 1]);
      }
    }
  }
  pushWheelY(cx, cy, cz, radius, width, segs, tireCol, rimCol) {
    const y0 = cy - width * 0.5;
    const y1 = cy + width * 0.5;
    for (let i = 0; i < segs; i++) {
      const a0 = (i / segs) * Math.PI * 2;
      const a1 = ((i + 1) / segs) * Math.PI * 2;
      const c0 = Math.cos(a0), s0 = Math.sin(a0);
      const c1 = Math.cos(a1), s1 = Math.sin(a1);
      // Tread
      this.pushQuad(
        [cx + c0 * radius, y0, cz + s0 * radius],
        [cx + c1 * radius, y0, cz + s1 * radius],
        [cx + c1 * radius, y1, cz + s1 * radius],
        [cx + c0 * radius, y1, cz + s0 * radius],
        tireCol
      );
      // Sidewalls + hubs
      const rr = radius * 0.56;
      this.pushTri([cx, y1, cz], [cx + c0 * rr, y1, cz + s0 * rr], [cx + c1 * rr, y1, cz + s1 * rr], rimCol, 0.15, [0, 1, 0]);
      this.pushQuad(
        [cx + c0 * rr, y1, cz + s0 * rr],
        [cx + c0 * radius, y1, cz + s0 * radius],
        [cx + c1 * radius, y1, cz + s1 * radius],
        [cx + c1 * rr, y1, cz + s1 * rr],
        tireCol, 0, [0, 1, 0]
      );
      this.pushTri([cx, y0, cz], [cx + c1 * rr, y0, cz + s1 * rr], [cx + c0 * rr, y0, cz + s0 * rr], rimCol, 0.15, [0, -1, 0]);
      this.pushQuad(
        [cx + c1 * rr, y0, cz + s1 * rr],
        [cx + c1 * radius, y0, cz + s1 * radius],
        [cx + c0 * radius, y0, cz + s0 * radius],
        [cx + c0 * rr, y0, cz + s0 * rr],
        tireCol, 0, [0, -1, 0]
      );
    }
  }
  pushDiscZ(cx, cy, cz, rx, ry, segs, col, emissive = 0) {
    for (let i = 0; i < segs; i++) {
      const a0 = (i / segs) * Math.PI * 2;
      const a1 = ((i + 1) / segs) * Math.PI * 2;
      this.pushTri(
        [cx, cy, cz],
        [cx + Math.cos(a0) * rx, cy + Math.sin(a0) * ry, cz],
        [cx + Math.cos(a1) * rx, cy + Math.sin(a1) * ry, cz],
        col,
        emissive,
        [0, 0, 1]
      );
    }
  }
  pushCone(cx, cy) {
    // Ground shadow
    this.pushDiscZ(cx, cy, 0.018, 0.48, 0.48, 12, [0.06, 0.10, 0.06, 0.35], 0);
    // Square base
    this.pushBox(cx, cy, 0.04, 0.62, 0.62, 0.08, [0.98, 0.45, 0.09, 1]);
    // Lower orange frustum
    this.pushCylinderZ(cx, cy, 0.08, 0.36, 0.24, 0.17, 10, [0.99, 0.48, 0.10, 1]);
    // Reflective white band
    this.pushCylinderZ(cx, cy, 0.36, 0.56, 0.17, 0.12, 10, [0.98, 0.99, 1.0, 1], 0.25);
    // Tip
    this.pushCylinderZ(cx, cy, 0.56, 0.80, 0.12, 0.04, 10, [0.99, 0.48, 0.10, 1]);
  }
  pushBush(cx, cy, scale) {
    this.pushDiscZ(cx, cy, 0.016, 1.2 * scale, 1.2 * scale, 12, [0.05, 0.12, 0.05, 0.35], 0);
    this.pushCylinderZ(cx, cy, 0.0, 0.9 * scale, 0.95 * scale, 0.72 * scale, 9, [0.22, 0.56, 0.24, 1]);
    this.pushCylinderZ(cx + 0.4 * scale, cy + 0.2 * scale, 0.0, 0.72 * scale, 0.65 * scale, 0.42 * scale, 8, [0.28, 0.65, 0.28, 1]);
    this.pushCylinderZ(cx - 0.35 * scale, cy - 0.25 * scale, 0.0, 0.68 * scale, 0.62 * scale, 0.35 * scale, 8, [0.18, 0.48, 0.20, 1]);
  }
  toFloat32Array() {
    return new Float32Array(this.data);
  }
}

function buildFoamSegment(mb, x0, y0, x1, y1, width, height, col) {
  const dx = x1 - x0, dy = y1 - y0;
  const len = Math.hypot(dx, dy) || 1;
  const nx = -dy / len, ny = dx / len;
  const hw = width * 0.5;
  const z0 = 0.03, z1 = height;
  // Soft shadow strip
  mb.pushQuad(
    [x0 - nx * (hw + 0.16), y0 - ny * (hw + 0.16), 0.015],
    [x1 - nx * (hw + 0.16), y1 - ny * (hw + 0.16), 0.015],
    [x1 + nx * (hw + 0.16), y1 + ny * (hw + 0.16), 0.015],
    [x0 + nx * (hw + 0.16), y0 + ny * (hw + 0.16), 0.015],
    [0.05, 0.08, 0.08, 0.28],
    0,
    [0, 0, 1]
  );
  const a0 = [x0 - nx * hw, y0 - ny * hw, z0];
  const a1 = [x1 - nx * hw, y1 - ny * hw, z0];
  const b0 = [x0 + nx * hw, y0 + ny * hw, z0];
  const b1 = [x1 + nx * hw, y1 + ny * hw, z0];
  const c0 = [x0 - nx * hw, y0 - ny * hw, z1];
  const c1 = [x1 - nx * hw, y1 - ny * hw, z1];
  const d0 = [x0 + nx * hw, y0 + ny * hw, z1];
  const d1 = [x1 + nx * hw, y1 + ny * hw, z1];
  // Top + sides + end caps
  mb.pushQuad(c0, c1, d1, d0, col, 0.06, [0, 0, 1]);
  mb.pushQuad(a0, a1, c1, c0, col);
  mb.pushQuad(b1, b0, d0, d1, col);
  mb.pushQuad(b0, a0, c0, d0, col);
  mb.pushQuad(a1, b1, d1, c1, col);
}

function buildTrackWorld(trackMode, samples) {
  const mb = new MeshBuilder();

  // 1. Sunlit backyard lawn with cheerful mowed grass stripes
  const stripeW = 4.0;
  for (let gx = -56; gx < 56; gx += stripeW) {
    const even = Math.floor((gx + 56) / stripeW) % 2 === 0;
    const col = even ? [0.34, 0.68, 0.28, 1.0] : [0.30, 0.62, 0.25, 1.0];
    mb.pushQuad([gx, -38, 0], [gx + stripeW, -38, 0], [gx + stripeW, 38, 0], [gx, 38, 0], col, 0, [0, 0, 1]);
  }

  // Subtle decorative warm backyard patio edge & timber perimeter fence (far outside sightlines)
  const fenceCol = [0.68, 0.50, 0.34, 1.0];
  const fencePostCol = [0.56, 0.39, 0.25, 1.0];
  mb.pushBox(0, 18.8, 0.85, 56, 0.35, 1.7, fenceCol);
  mb.pushBox(-28.0, 0, 0.85, 0.35, 38, 1.7, fenceCol);
  mb.pushBox(28.0, 0, 0.85, 0.35, 38, 1.7, fenceCol);
  for (let fx = -28; fx <= 28; fx += 4) {
    mb.pushBox(fx, 18.8, 1.0, 0.48, 0.48, 2.0, fencePostCol);
  }

  // 2. Paved asphalt driveway ribbon from Blood's exact track samples
  const count = samples.length / 4;
  const halfW = trackMode === 0 ? 3.25 : 3.0;
  const roadCol = [0.24, 0.27, 0.32, 1.0];
  const grooveCol = [0.28, 0.31, 0.37, 1.0];
  const lineCol = [0.95, 0.96, 0.98, 1.0];

  const pts = [];
  for (let i = 0; i < count; i++) {
    const x = samples[i * 4];
    const y = samples[i * 4 + 1];
    const tx = samples[i * 4 + 2];
    const ty = samples[i * 4 + 3];
    // Left normal (-ty, tx)
    pts.push({ x, y, nx: -ty, ny: tx, tx, ty });
  }

  for (let i = 0; i < count; i++) {
    const a = pts[i];
    const b = pts[(i + 1) % count];
    // Main warm slate road
    const zRoad = trackMode === 1 && i >= count / 2 ? 0.024 : 0.02;
    mb.pushQuad(
      [a.x - a.nx * (halfW + 0.15), a.y - a.ny * (halfW + 0.15), zRoad],
      [b.x - b.nx * (halfW + 0.15), b.y - b.ny * (halfW + 0.15), zRoad],
      [b.x + b.nx * (halfW + 0.15), b.y + b.ny * (halfW + 0.15), zRoad],
      [a.x + a.nx * (halfW + 0.15), a.y + a.ny * (halfW + 0.15), zRoad],
      roadCol,
      0,
      [0, 0, 1]
    );
    // Subtle worn centre racing groove
    const gw = halfW * 0.56;
    mb.pushQuad(
      [a.x - a.nx * gw, a.y - a.ny * gw, zRoad + 0.004],
      [b.x - b.nx * gw, b.y - b.ny * gw, zRoad + 0.004],
      [b.x + b.nx * gw, b.y + b.ny * gw, zRoad + 0.004],
      [a.x + a.nx * gw, a.y + a.ny * gw, zRoad + 0.004],
      grooveCol,
      0,
      [0, 0, 1]
    );
    // Dashed chalk centreline
    if (i % 2 === 0) {
      mb.pushQuad(
        [a.x - a.nx * 0.10, a.y - a.ny * 0.10, zRoad + 0.008],
        [b.x - b.nx * 0.10, b.y - b.ny * 0.10, zRoad + 0.008],
        [b.x + b.nx * 0.10, b.y + b.ny * 0.10, zRoad + 0.008],
        [a.x + a.nx * 0.10, a.y + a.ny * 0.10, zRoad + 0.008],
        [0.92, 0.94, 0.97, 0.55],
        0.05,
        [0, 0, 1]
      );
    }
    // Crisp white outer/inner shoulder paint (skip inside Fig-8 crossover zone)
    const inCross = trackMode === 1 && Math.hypot(a.x, a.y) < 4.5 && Math.hypot(b.x, b.y) < 4.5;
    if (!inCross) {
      for (const side of [-1, 1]) {
        const w0 = (halfW - 0.25) * side;
        const w1 = (halfW - 0.06) * side;
        mb.pushQuad(
          [a.x + a.nx * w0, a.y + a.ny * w0, zRoad + 0.009],
          [b.x + b.nx * w0, b.y + b.ny * w0, zRoad + 0.009],
          [b.x + b.nx * w1, b.y + b.ny * w1, zRoad + 0.009],
          [a.x + a.nx * w1, a.y + a.ny * w1, zRoad + 0.009],
          lineCol,
          0.08,
          [0, 0, 1]
        );
      }
    }
  }

  // 3. Alternating Red & White 3D Soft Foam Bumper Rails!
  const foamRed = [0.91, 0.20, 0.25, 1.0];
  const foamWhite = [0.97, 0.98, 1.0, 1.0];

  if (trackMode === 0) {
    // Oval outer and inner foam rail loops directly hugging +/- 3.25 corridor
    const railOffset = halfW + 0.22;
    for (let i = 0; i < count; i++) {
      const a = pts[i];
      const b = pts[(i + 1) % count];
      const col = Math.floor(i / 2) % 2 === 0 ? foamRed : foamWhite;
      // Outer foam rail (right side of CCW normal -> -nx)
      buildFoamSegment(
        mb,
        a.x - a.nx * railOffset, a.y - a.ny * railOffset,
        b.x - b.nx * railOffset, b.y - b.ny * railOffset,
        0.48, 0.44, col
      );
      // Inner island foam rail (+nx)
      buildFoamSegment(
        mb,
        a.x + a.nx * railOffset, a.y + a.ny * railOffset,
        b.x + b.nx * railOffset, b.y + b.ny * railOffset,
        0.44, 0.40, col
      );
    }

    // Painted Checkered Start/Finish Line at (0, -9.0)
    const sqSize = 0.65;
    for (let row = 0; row < 2; row++) {
      for (let colIdx = 0; colIdx < 10; colIdx++) {
        const x0 = -sqSize + row * sqSize;
        const y0 = -9.0 - 3.25 + colIdx * sqSize;
        const white = (row + colIdx) % 2 === 0;
        mb.pushQuad(
          [x0, y0, 0.036],
          [x0 + sqSize, y0, 0.036],
          [x0 + sqSize, y0 + sqSize, 0.036],
          [x0, y0 + sqSize, 0.036],
          white ? [0.98, 0.99, 1.0, 1] : [0.09, 0.11, 0.15, 1],
          0.12,
          [0, 0, 1]
        );
      }
    }
    // Start/finish mini pylons flanking the south line
    for (const py of [-12.75, -5.25]) {
      mb.pushCylinderZ(0.0, py, 0.0, 1.65, 0.22, 0.22, 10, [0.95, 0.97, 1.0, 1]);
      mb.pushCylinderZ(0.0, py, 1.65, 2.05, 0.26, 0.26, 10, [0.92, 0.22, 0.26, 1], 0.3);
    }

    // Painted driveway garage bay / infield decorative chalk markings & orange cones
    mb.pushCone(-4.8, 0.0);
    mb.pushCone(0.0, 0.0);
    mb.pushCone(4.8, 0.0);
    mb.pushCone(-10.5, 13.8);
    mb.pushCone(10.5, 13.8);
  } else {
    // Figure-8 foam rails: inner islands centred at (+/- 8.5, 0) r=5.3 + outer perimeter where outside union
    const segs = 40;
    for (const cx of [-8.5, 8.5]) {
      for (let i = 0; i < segs; i++) {
        const a0 = (i / segs) * Math.PI * 2;
        const a1 = ((i + 1) / segs) * Math.PI * 2;
        const col = Math.floor(i / 2) % 2 === 0 ? foamRed : foamWhite;
        // Inner island ring (radius = 8.5 - 3.0 - 0.22 = 5.28)
        const ri = 5.28;
        buildFoamSegment(
          mb,
          cx + Math.cos(a0) * ri, Math.sin(a0) * ri,
          cx + Math.cos(a1) * ri, Math.sin(a1) * ri,
          0.44, 0.40, col
        );
        // Outer ring (radius = 8.5 + 3.0 + 0.22 = 11.72), skip segments inside the other circle's road
        const ro = 11.72;
        const mx = cx + Math.cos((a0 + a1) * 0.5) * ro;
        const my = Math.sin((a0 + a1) * 0.5) * ro;
        const otherCx = -cx;
        if (Math.hypot(mx - otherCx, my) > 11.45) {
          buildFoamSegment(
            mb,
            cx + Math.cos(a0) * ro, Math.sin(a0) * ro,
            cx + Math.cos(a1) * ro, Math.sin(a1) * ro,
            0.48, 0.44, col
          );
        }
      }
      mb.pushCone(cx, 0.0);
    }
    // Checkered crossover centre marker
    for (let rx = -2; rx < 2; rx++) {
      for (let ry = -2; ry < 2; ry++) {
        const white = (rx + ry + 10) % 2 === 0;
        mb.pushQuad(
          [rx * 0.7, ry * 0.7, 0.036],
          [(rx + 1) * 0.7, ry * 0.7, 0.036],
          [(rx + 1) * 0.7, (ry + 1) * 0.7, 0.036],
          [rx * 0.7, (ry + 1) * 0.7, 0.036],
          white ? [0.98, 0.99, 1.0, 0.9] : [0.96, 0.72, 0.14, 0.9],
          0.12,
          [0, 0, 1]
        );
      }
    }
  }

  // 4. Timber RC Driver's Stand along south edge at (0, -14.8)
  const woodDeck = [0.76, 0.54, 0.30, 1.0];
  const woodDark = [0.52, 0.35, 0.18, 1.0];
  const railBlue = [0.16, 0.49, 0.85, 1.0];
  mb.pushDiscZ(0, -14.8, 0.015, 4.4, 1.9, 16, [0.06, 0.12, 0.06, 0.32], 0);
  // Support posts
  for (const px of [-3.2, 0.0, 3.2]) {
    for (const py of [-13.8, -15.6]) {
      mb.pushBox(px, py, 0.75, 0.28, 0.28, 1.5, woodDark);
    }
  }
  // Raised deck + front railing
  mb.pushBox(0, -14.7, 1.55, 7.2, 2.3, 0.22, woodDeck);
  mb.pushBox(0, -13.65, 2.35, 7.2, 0.14, 0.14, railBlue);
  for (const rx of [-3.4, -1.7, 0, 1.7, 3.4]) {
    mb.pushBox(rx, -13.65, 1.98, 0.12, 0.12, 0.75, railBlue);
  }
  // Side steps
  mb.pushBox(4.0, -14.7, 0.45, 0.9, 1.8, 0.9, woodDark);
  mb.pushBox(4.7, -14.7, 0.22, 0.7, 1.8, 0.44, woodDeck);
  // Flanking cones beside the stand
  mb.pushCone(-4.6, -14.4);
  mb.pushCone(5.5, -14.4);

  // 5. Perimeter bushes strictly outside sightlines
  const bushes = [
    [-24.5, 14.5, 1.25], [-18.5, 16.2, 1.15], [18.5, 16.2, 1.2], [24.5, 14.5, 1.3],
    [-25.5, -13.5, 1.1], [25.5, -13.5, 1.15], [0.0, 16.6, 1.0],
  ];
  for (const [bx, by, bs] of bushes) {
    mb.pushBush(bx, by, bs);
  }

  return mb.toFloat32Array();
}

function buildKartChassisMesh(primaryCol, accentCol, helmetCol) {
  const mb = new MeshBuilder();
  // Local kart frame: +X = forward (nose), +Y = car left, +Z = up
  // Body footprint: length 1.8 (-0.9 .. +0.9), width 1.15 (-0.575 .. +0.575)
  // 1. Contact shadow beneath chassis
  mb.pushDiscZ(0.0, 0.0, 0.028, 1.08, 0.76, 16, [0.04, 0.06, 0.09, 0.42], 0);

  // 2. Dark floorpan & bumpers
  mb.pushBox(0.0, 0.0, 0.16, 1.66, 0.94, 0.10, [0.14, 0.16, 0.21, 1]);
  mb.pushBox(0.84, 0.0, 0.17, 0.18, 1.04, 0.14, [0.18, 0.20, 0.25, 1]); // front foam bumper
  mb.pushBox(-0.84, 0.0, 0.18, 0.16, 1.02, 0.14, [0.18, 0.20, 0.25, 1]); // rear bumper

  // 3. Main painted nose & sidepods
  mb.pushBox(0.10, 0.0, 0.28, 1.32, 0.74, 0.18, primaryCol);
  mb.pushBox(0.62, 0.0, 0.25, 0.44, 0.56, 0.15, primaryCol); // tapered nose fairing
  mb.pushBox(-0.04, 0.46, 0.24, 0.88, 0.24, 0.16, primaryCol); // left sidepod
  mb.pushBox(-0.04, -0.46, 0.24, 0.88, 0.24, 0.16, primaryCol); // right sidepod

  // Crisp centre racing stripe
  mb.pushBox(0.18, 0.0, 0.375, 1.24, 0.16, 0.02, accentCol, 0.12);

  // 4. Cockpit seat + steering wheel + cheerful driver & helmet
  mb.pushBox(-0.24, 0.0, 0.44, 0.38, 0.52, 0.26, [0.15, 0.17, 0.22, 1]);
  mb.pushBox(0.24, 0.0, 0.46, 0.14, 0.30, 0.14, [0.12, 0.14, 0.18, 1]);
  // Driver torso
  mb.pushBox(-0.14, 0.0, 0.52, 0.28, 0.38, 0.28, accentCol);
  // Helmet + glossy dark visor facing forward (+X)
  mb.pushCylinderZ(-0.10, 0.0, 0.64, 0.94, 0.20, 0.16, 12, helmetCol, 0.1);
  mb.pushBox(0.06, 0.0, 0.78, 0.10, 0.26, 0.12, [0.08, 0.14, 0.24, 1], 0.18);

  // 5. Rear wing / spoiler (makes tail silhouette clearly distinct from nose)
  mb.pushBox(-0.72, 0.32, 0.48, 0.14, 0.06, 0.30, [0.15, 0.17, 0.22, 1]);
  mb.pushBox(-0.72, -0.32, 0.48, 0.14, 0.06, 0.30, [0.15, 0.17, 0.22, 1]);
  mb.pushBox(-0.74, 0.0, 0.64, 0.28, 1.06, 0.06, primaryCol);
  mb.pushBox(-0.74, 0.53, 0.64, 0.32, 0.05, 0.18, accentCol);
  mb.pushBox(-0.74, -0.53, 0.64, 0.32, 0.05, 0.18, accentCol);

  // 6. Rear wheels (fixed axle at x = -0.62, y = +/- 0.58)
  const tireCol = [0.10, 0.11, 0.13, 1];
  const rimCol = [0.85, 0.89, 0.94, 1];
  mb.pushWheelY(-0.62, 0.58, 0.22, 0.22, 0.22, 12, tireCol, rimCol);
  mb.pushWheelY(-0.62, -0.58, 0.22, 0.22, 0.22, 12, tireCol, rimCol);

  // 7. Bright White LED Headlight housings at nose (+X = 0.84)
  mb.pushBox(0.84, 0.26, 0.28, 0.12, 0.18, 0.11, [1.0, 1.0, 0.96, 1], 1.0);
  mb.pushBox(0.84, -0.26, 0.28, 0.12, 0.18, 0.11, [1.0, 1.0, 0.96, 1], 1.0);

  return mb.toFloat32Array();
}

function buildFrontWheelMesh() {
  const mb = new MeshBuilder();
  mb.pushWheelY(0, 0, 0, 0.20, 0.19, 12, [0.10, 0.11, 0.13, 1], [0.90, 0.93, 0.98, 1]);
  return mb.toFloat32Array();
}

function buildTailLightsMesh(bright) {
  const mb = new MeshBuilder();
  const col = bright ? [1.0, 0.18, 0.16, 1.0] : [0.85, 0.10, 0.12, 1.0];
  const em = bright ? 1.0 : 0.72;
  mb.pushBox(-0.86, 0.30, 0.29, 0.10, 0.20, 0.11, col, em);
  mb.pushBox(-0.86, -0.30, 0.29, 0.10, 0.20, 0.11, col, em);
  if (bright) {
    // Red brake glow halo behind kart
    mb.pushDiscZ(-1.18, 0.0, 0.045, 0.45, 0.65, 12, [1.0, 0.16, 0.14, 0.34], 1.0);
  }
  return mb.toFloat32Array();
}

function buildHeadlightBeamsMesh(boosted) {
  const mb = new MeshBuilder();
  const alpha = boosted ? 0.44 : 0.26;
  const len = boosted ? 3.5 : 2.5;
  const spread = boosted ? 1.35 : 0.98;
  const col = boosted ? [1.0, 0.98, 0.80, alpha] : [0.98, 0.99, 1.0, alpha];
  for (const sy of [-0.26, 0.26]) {
    mb.pushQuad(
      [0.88, sy - 0.10, 0.052],
      [0.88 + len, sy - spread * 0.55, 0.052],
      [0.88 + len, sy + spread * 0.55, 0.052],
      [0.88, sy + 0.10, 0.052],
      col,
      1.0,
      [0, 0, 1]
    );
  }
  return mb.toFloat32Array();
}

// Car-attached curved L/R turn arc with crisp arrowhead!
// side = +1 => Blue car-left (+Y); side = -1 => Orange car-right (-Y)
function buildTurnArcMesh(side, activeBoost) {
  const mb = new MeshBuilder();
  const col = side > 0
    ? (activeBoost ? [0.18, 0.72, 1.0, 0.96] : [0.14, 0.56, 1.0, 0.82])
    : (activeBoost ? [1.0, 0.62, 0.10, 0.96] : [1.0, 0.48, 0.08, 0.82]);
  const outlineCol = [1.0, 1.0, 1.0, activeBoost ? 0.85 : 0.45];

  // Arc curves gently from front corner outward & forward around a pivot on the car's side
  const pivotX = 0.25;
  const pivotY = side * 2.30;
  const rInner = 1.14;
  const rOuter = activeBoost ? 1.62 : 1.52;
  const segs = 10;
  const startA = side > 0 ? -Math.PI * 0.45 : Math.PI * 0.45;
  const endA = side > 0 ? -Math.PI * 0.12 : Math.PI * 0.12;
  const z = 0.068;

  for (let i = 0; i < segs; i++) {
    const t0 = i / segs;
    const t1 = (i + 1) / segs;
    const a0 = startA + (endA - startA) * t0;
    const a1 = startA + (endA - startA) * t1;
    const c0 = Math.cos(a0), s0 = Math.sin(a0);
    const c1 = Math.cos(a1), s1 = Math.sin(a1);
    const p0 = [pivotX + c0 * rInner, pivotY + s0 * rInner, z];
    const p1 = [pivotX + c0 * rOuter, pivotY + s0 * rOuter, z];
    const p2 = [pivotX + c1 * rOuter, pivotY + s1 * rOuter, z];
    const p3 = [pivotX + c1 * rInner, pivotY + s1 * rInner, z];
    mb.pushQuad(p0, p1, p2, p3, col, 0.95, [0, 0, 1]);
    // Thin bright edge border
    mb.pushQuad(
      [pivotX + c0 * rOuter, pivotY + s0 * rOuter, z + 0.004],
      [pivotX + c0 * (rOuter + 0.05), pivotY + s0 * (rOuter + 0.05), z + 0.004],
      [pivotX + c1 * (rOuter + 0.05), pivotY + s1 * (rOuter + 0.05), z + 0.004],
      [pivotX + c1 * rOuter, pivotY + s1 * rOuter, z + 0.004],
      outlineCol,
      1.0,
      [0, 0, 1]
    );
  }
  // Bold arrowhead at arc tip (endA)
  const rMid = (rInner + rOuter) * 0.5;
  const ca = Math.cos(endA), sa = Math.sin(endA);
  // Tangent along increasing t
  const signDir = endA > startA ? 1 : -1;
  const tx = -sa * signDir;
  const ty = ca * signDir;
  const tipX = pivotX + ca * rMid + tx * 0.52;
  const tipY = pivotY + sa * rMid + ty * 0.52;
  const wA = [pivotX + ca * (rInner - 0.24), pivotY + sa * (rInner - 0.24), z + 0.002];
  const wB = [pivotX + ca * (rOuter + 0.24), pivotY + sa * (rOuter + 0.24), z + 0.002];
  mb.pushTri(wA, wB, [tipX, tipY, z + 0.002], col, 1.0, [0, 0, 1]);
  return mb.toFloat32Array();
}

function buildCheckpointGateMesh(isOval, cpMask) {
  const mb = new MeshBuilder();
  const gates = isOval
    ? [
        { x: 18.0, y: 0.0, rot: Math.PI * 0.5, bit: 1 },
        { x: 0.0, y: 9.0, rot: 0.0, bit: 2 },
        { x: -18.0, y: 0.0, rot: Math.PI * 0.5, bit: 4 },
      ]
    : [
        { x: 8.5, y: -8.5, rot: 0.0, bit: 1 },
        { x: 8.5, y: 8.5, rot: 0.0, bit: 2 },
        { x: -8.5, y: -8.5, rot: 0.0, bit: 4 },
      ];
  const hw = isOval ? 3.2 : 2.9;
  for (const g of gates) {
    const passed = (cpMask & g.bit) !== 0;
    const stripCol = passed ? [0.16, 0.90, 0.48, 0.65] : [0.98, 0.78, 0.20, 0.52];
    const lampCol = passed ? [0.20, 1.0, 0.55, 1.0] : [1.0, 0.78, 0.16, 1.0];
    const c = Math.cos(g.rot), s = Math.sin(g.rot);
    // Gate line segment across the road
    const p = (lx, ly, z) => [g.x + lx * c - ly * s, g.y + lx * s + ly * c, z];
    mb.pushQuad(p(-0.22, -hw, 0.038), p(0.22, -hw, 0.038), p(0.22, hw, 0.038), p(-0.22, hw, 0.038), stripCol, 0.85, [0, 0, 1]);
    // Flanking checkpoint beacon lamps
    for (const side of [-1, 1]) {
      const [bx, by] = p(0, side * (hw + 0.62), 0);
      mb.pushCylinderZ(bx, by, 0.0, 0.95, 0.15, 0.15, 8, [0.22, 0.26, 0.34, 1]);
      mb.pushCylinderZ(bx, by, 0.95, 1.32, 0.22, 0.22, 8, lampCol, 1.0);
    }
  }
  return mb.toFloat32Array();
}

export class Renderer3D {
  constructor(canvas) {
    this.canvas = canvas;
    const gl = canvas.getContext("webgl2", { antialias: true, alpha: false, powerPreference: "high-performance" });
    if (!gl) {
      throw new Error("WebGL2 context unavailable");
    }
    this.gl = gl;
    this.program = this._createProgram(VS_SRC, FS_SRC);
    this.uViewProj = gl.getUniformLocation(this.program, "uViewProj");
    this.uModel = gl.getUniformLocation(this.program, "uModel");

    this.identity = mat4Identity();
    this.worldMeshes = new Map();
    this.cpMeshCache = { key: "", mesh: null };

    // Prebuild reusable kart & accessory VAOs
    this.playerBody = this._uploadMesh(buildKartChassisMesh([0.94, 0.16, 0.24, 1], [0.98, 0.99, 1.0, 1], [0.98, 0.98, 1.0, 1]));
    this.aiBody = this._uploadMesh(buildKartChassisMesh([1.0, 0.72, 0.06, 1], [0.06, 0.64, 0.72, 1], [0.10, 0.74, 0.80, 1]));
    this.frontWheel = this._uploadMesh(buildFrontWheelMesh());
    this.tailNormal = this._uploadMesh(buildTailLightsMesh(false));
    this.tailBright = this._uploadMesh(buildTailLightsMesh(true));
    this.beamsNormal = this._uploadMesh(buildHeadlightBeamsMesh(false));
    this.beamsBoost = this._uploadMesh(buildHeadlightBeamsMesh(true));
    this.arcLeftNormal = this._uploadMesh(buildTurnArcMesh(+1, false));
    this.arcLeftActive = this._uploadMesh(buildTurnArcMesh(+1, true));
    this.arcRightNormal = this._uploadMesh(buildTurnArcMesh(-1, false));
    this.arcRightActive = this._uploadMesh(buildTurnArcMesh(-1, true));

    this.rendererInfo = this._queryGlInfo();
  }

  _queryGlInfo() {
    const gl = this.gl;
    const dbg = gl.getExtension("WEBGL_debug_renderer_info");
    if (dbg) {
      return {
        vendor: gl.getParameter(dbg.UNMASKED_VENDOR_WEBGL),
        renderer: gl.getParameter(dbg.UNMASKED_RENDERER_WEBGL),
      };
    }
    return {
      vendor: gl.getParameter(gl.VENDOR),
      renderer: gl.getParameter(gl.RENDERER),
    };
  }

  _createProgram(vsSrc, fsSrc) {
    const gl = this.gl;
    const compile = (type, src) => {
      const sh = gl.createShader(type);
      gl.shaderSource(sh, src);
      gl.compileShader(sh);
      if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) {
        throw new Error(gl.getShaderInfoLog(sh));
      }
      return sh;
    };
    const prog = gl.createProgram();
    gl.attachShader(prog, compile(gl.VERTEX_SHADER, vsSrc));
    gl.attachShader(prog, compile(gl.FRAGMENT_SHADER, fsSrc));
    gl.linkProgram(prog);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {
      throw new Error(gl.getProgramInfoLog(prog));
    }
    return prog;
  }

  _uploadMesh(floatData) {
    const gl = this.gl;
    const vao = gl.createVertexArray();
    const vbo = gl.createBuffer();
    gl.bindVertexArray(vao);
    gl.bindBuffer(gl.ARRAY_BUFFER, vbo);
    gl.bufferData(gl.ARRAY_BUFFER, floatData, gl.STATIC_DRAW);
    const stride = 11 * 4;
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 3, gl.FLOAT, false, stride, 0);
    gl.enableVertexAttribArray(1);
    gl.vertexAttribPointer(1, 3, gl.FLOAT, false, stride, 12);
    gl.enableVertexAttribArray(2);
    gl.vertexAttribPointer(2, 4, gl.FLOAT, false, stride, 24);
    gl.enableVertexAttribArray(3);
    gl.vertexAttribPointer(3, 1, gl.FLOAT, false, stride, 40);
    gl.bindVertexArray(null);
    return { vao, vbo, count: floatData.length / 11 };
  }

  _drawMesh(mesh, modelMat) {
    const gl = this.gl;
    gl.uniformMatrix4fv(this.uModel, false, modelMat);
    gl.bindVertexArray(mesh.vao);
    gl.drawArrays(gl.TRIANGLES, 0, mesh.count);
  }

  ensureTrack(trackMode, getSamplesFn) {
    if (!this.worldMeshes.has(trackMode)) {
      const samples = getSamplesFn(trackMode, 96);
      const data = buildTrackWorld(trackMode, samples);
      this.worldMeshes.set(trackMode, this._uploadMesh(data));
    }
  }

  render(snap, getSamplesFn) {
    const gl = this.gl;
    const trackMode = Math.round(snap[41]);
    this.ensureTrack(trackMode, getSamplesFn);

    const w = this.canvas.width;
    const h = this.canvas.height;
    gl.viewport(0, 0, w, h);
    gl.clearColor(0.56, 0.80, 0.96, 1.0); // cheerful sunlit sky blue
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.enable(gl.DEPTH_TEST);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);

    const proj = mat4Perspective(snap[34], w / h, 0.3, 180.0);
    const view = mat4LookAt(snap[28], snap[29], snap[30], snap[31], snap[32], snap[33], 0, 0, 1);
    const vp = mat4Multiply(proj, view);

    gl.useProgram(this.program);
    gl.uniformMatrix4fv(this.uViewProj, false, vp);

    // 1. Static backyard world & track
    this._drawMesh(this.worldMeshes.get(trackMode), this.identity);

    // 2. Dynamic checkpoint gates (re-uploaded only when trackMode or cpMask changes)
    const cpMask = Math.round(snap[46]);
    const cpKey = `${trackMode}:${cpMask}`;
    if (this.cpMeshCache.key !== cpKey) {
      if (this.cpMeshCache.mesh) {
        gl.deleteBuffer(this.cpMeshCache.mesh.vbo);
        gl.deleteVertexArray(this.cpMeshCache.mesh.vao);
      }
      this.cpMeshCache = {
        key: cpKey,
        mesh: this._uploadMesh(buildCheckpointGateMesh(trackMode === 0, cpMask)),
      };
    }
    this._drawMesh(this.cpMeshCache.mesh, this.identity);

    // 3. Draw AI pace kart (#2 Bumble)
    this._drawKart(
      this.aiBody,
      snap[9], snap[10], snap[11], snap[13], snap[14], snap[15], snap[16] > 0.5,
      false, false, 0
    );

    // 4. Draw Player kart (#1 Crimson Red) with Blue/Orange turn arcs & orientation-brightened headlights!
    const towardFlip = Math.round(snap[22]) === 2;
    this._drawKart(
      this.playerBody,
      snap[0], snap[1], snap[2], snap[4], snap[5], snap[6], snap[7] > 0.5,
      true, towardFlip, snap[19]
    );

    gl.bindVertexArray(null);
  }

  _drawKart(bodyMesh, x, y, yaw, steerAngle, roll, pitch, braking, isPlayer, towardFlip, cmdSteer) {
    const gl = this.gl;
    // Chassis transform (roll around forward X, pitch around side Y)
    const bodyMat = mat4Transform(x, y, 0.0, yaw, pitch, roll);
    this._drawMesh(bodyMesh, bodyMat);
    this._drawMesh(braking ? this.tailBright : this.tailNormal, bodyMat);

    // Turning front wheels (local x = +0.58, y = +/- 0.56, z = 0.20)
    // Remember: +steerAngle = car right = clockwise in XY -> rotate wheel by -steerAngle around Z!
    const cy = Math.cos(yaw), sy = Math.sin(yaw);
    for (const wy of [0.56, -0.56]) {
      const wx = x + 0.58 * cy - wy * sy;
      const wyW = y + 0.58 * sy + wy * cy;
      const wMat = mat4Transform(wx, wyW, 0.20, yaw - steerAngle, 0, 0);
      this._drawMesh(this.frontWheel, wMat);
    }

    // Translucent ground overlays (disable depth write so beams & arcs blend cleanly)
    gl.depthMask(false);
    const groundMat = mat4Transform(x, y, 0.0, yaw, 0, 0);
    this._drawMesh(towardFlip ? this.beamsBoost : this.beamsNormal, groundMat);
    if (isPlayer) {
      this._drawMesh(cmdSteer < -0.08 ? this.arcLeftActive : this.arcLeftNormal, groundMat);
      this._drawMesh(cmdSteer > 0.08 ? this.arcRightActive : this.arcRightNormal, groundMat);
    }
    gl.depthMask(true);
  }
}
