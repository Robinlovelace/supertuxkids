import * as THREE from "three";
import {
  CHECKPOINTS,
  getCameraMode,
  KART_SPEC,
  sampleOvalPoint,
  TRACK,
  TRACK_PERIMETER,
  type KartState,
  type SimState,
} from "./sim.ts";

interface KartVisual {
  root: THREE.Group;
  chassis: THREE.Group;
  frontLeftPivot: THREE.Group;
  frontRightPivot: THREE.Group;
  wheels: THREE.Mesh[];
  headlightMat: THREE.MeshStandardMaterial;
  taillightMat: THREE.MeshStandardMaterial;
  headlightGlow: THREE.Mesh;
  leftArcMat?: THREE.MeshBasicMaterial;
  rightArcMat?: THREE.MeshBasicMaterial;
}

interface CheckpointVisual {
  bollardMats: THREE.MeshStandardMaterial[];
}

interface RendererHandle {
  domElement: HTMLCanvasElement;
  label: string;
  render(scene: THREE.Scene, camera: THREE.Camera): void;
  setSize(width: number, height: number): void;
  getBackendInfo(): string;
  dispose(): void;
}

// Coordinate mapping: 2D sim (x, y) -> 3D Three.js (x, altitude, -y)
function simToWorldX(x: number): number {
  return x;
}
function simToWorldZ(y: number): number {
  return -y;
}

export class BackyardScene {
  private container: HTMLElement;
  private renderer!: RendererHandle;
  private scene: THREE.Scene;
  private camera: THREE.PerspectiveCamera;

  private playerVisual!: KartVisual;
  private aiVisual!: KartVisual;
  private checkpointVisuals: CheckpointVisual[] = [];

  private chaseYaw = 0;
  private standLookTarget = new THREE.Vector3(0, 0.4, 0.5);
  private standFov = 45;

  private constructor(container: HTMLElement) {
    this.container = container;
    this.scene = new THREE.Scene();
    this.scene.background = new THREE.Color(0x8ed6ff);
    this.scene.fog = new THREE.Fog(0x9ee0ff, 68, 130);

    const w = Math.max(1, container.clientWidth);
    const h = Math.max(1, container.clientHeight);
    this.camera = new THREE.PerspectiveCamera(35, w / h, 0.2, 220);

    this.setupLighting();
    this.buildEnvironment();
    this.playerVisual = this.buildKart({
      bodyColor: 0xef233c,
      stripeColor: 0xf8fafc,
      helmetColor: 0xfacc15,
      numberText: "1",
      withTurnArcs: true,
    });
    this.aiVisual = this.buildKart({
      bodyColor: 0x06b6d4,
      stripeColor: 0xfef08a,
      helmetColor: 0xf97316,
      numberText: "2",
      withTurnArcs: false,
    });

    this.scene.add(this.playerVisual.root);
    this.scene.add(this.aiVisual.root);
  }

  public static async create(
    container: HTMLElement,
    preferWebGPU = false
  ): Promise<BackyardScene> {
    const instance = new BackyardScene(container);
    instance.renderer = await instance.initRenderer(preferWebGPU);
    container.innerHTML = "";
    container.appendChild(instance.renderer.domElement);
    instance.resize();
    return instance;
  }

  private async initRenderer(preferWebGPU: boolean): Promise<RendererHandle> {
    const w = Math.max(1, this.container.clientWidth);
    const h = Math.max(1, this.container.clientHeight);
    const dpr = Math.min(window.devicePixelRatio || 1, 2);

    // Optional WebGPU upgrade path (e.g. ?renderer=webgpu) with graceful WebGL2 fallback
    if (preferWebGPU && typeof navigator !== "undefined" && "gpu" in navigator) {
      try {
        const webgpuMod = await import("three/webgpu");
        const gpuRenderer = new webgpuMod.WebGPURenderer({ antialias: true });
        gpuRenderer.setPixelRatio(dpr);
        gpuRenderer.setSize(w, h);
        gpuRenderer.shadowMap.enabled = true;
        gpuRenderer.toneMapping = THREE.ACESFilmicToneMapping;
        gpuRenderer.toneMappingExposure = 1.06;
        await gpuRenderer.init();
        return {
          domElement: gpuRenderer.domElement,
          label: "WebGPU",
          render: (s, c) => gpuRenderer.render(s, c),
          setSize: (nw, nh) => gpuRenderer.setSize(nw, nh),
          getBackendInfo: () => "Three.js r188 WebGPURenderer",
          dispose: () => gpuRenderer.dispose(),
        };
      } catch {
        // Fall through cleanly to battle-tested WebGL2
      }
    }

    const glRenderer = new THREE.WebGLRenderer({
      antialias: true,
      powerPreference: "high-performance",
    });
    glRenderer.setPixelRatio(dpr);
    glRenderer.setSize(w, h);
    glRenderer.shadowMap.enabled = true;
    glRenderer.shadowMap.type = THREE.PCFShadowMap;
    glRenderer.toneMapping = THREE.ACESFilmicToneMapping;
    glRenderer.toneMappingExposure = 1.06;
    glRenderer.outputColorSpace = THREE.SRGBColorSpace;

    const gl = glRenderer.getContext();
    let gpuInfo = "WebGL2";
    try {
      const ext = gl.getExtension("WEBGL_debug_renderer_info");
      if (ext) {
        const r = gl.getParameter(ext.UNMASKED_RENDERER_WEBGL);
        if (typeof r === "string" && r.length > 0) gpuInfo = r;
      } else {
        gpuInfo = String(gl.getParameter(gl.RENDERER) || "WebGL2");
      }
    } catch {
      gpuInfo = "WebGL2";
    }

    return {
      domElement: glRenderer.domElement,
      label: "WebGL2",
      render: (s, c) => glRenderer.render(s, c),
      setSize: (nw, nh) => glRenderer.setSize(nw, nh),
      getBackendInfo: () => gpuInfo,
      dispose: () => glRenderer.dispose(),
    };
  }

  public getRendererLabel(): string {
    return this.renderer.label;
  }

  public getBackendInfo(): string {
    return this.renderer.getBackendInfo();
  }

  public resize(): void {
    const w = Math.max(1, this.container.clientWidth);
    const h = Math.max(1, this.container.clientHeight);
    this.camera.aspect = w / h;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(w, h);
  }

  private setupLighting(): void {
    const hemi = new THREE.HemisphereLight(0xe0f4ff, 0x4f8a3e, 0.95);
    this.scene.add(hemi);

    const sun = new THREE.DirectionalLight(0xfff7e6, 1.9);
    sun.position.set(18, 32, 16);
    sun.castShadow = true;
    sun.shadow.mapSize.set(1024, 1024);
    sun.shadow.camera.near = 8;
    sun.shadow.camera.far = 82;
    sun.shadow.camera.left = -26;
    sun.shadow.camera.right = 26;
    sun.shadow.camera.top = 20;
    sun.shadow.camera.bottom = -20;
    sun.shadow.bias = -0.0006;
    this.scene.add(sun);

    const fill = new THREE.DirectionalLight(0xcbe8ff, 0.35);
    fill.position.set(-20, 14, -18);
    this.scene.add(fill);
  }

  private createGrassTexture(): THREE.CanvasTexture {
    const canvas = document.createElement("canvas");
    canvas.width = 256;
    canvas.height = 256;
    const ctx = canvas.getContext("2d")!;

    // Cheerful mowed backyard lawn stripes
    ctx.fillStyle = "#56b847";
    ctx.fillRect(0, 0, 256, 256);
    ctx.fillStyle = "#62c752";
    ctx.fillRect(0, 0, 128, 256);

    // Subtle organic lawn speckles
    for (let i = 0; i < 650; i++) {
      const x = (i * 73) % 256;
      const y = (i * 139) % 256;
      ctx.fillStyle =
        i % 2 === 0 ? "rgba(255,255,255,0.06)" : "rgba(24,80,20,0.07)";
      ctx.fillRect(x, y, 3, 3);
    }

    const tex = new THREE.CanvasTexture(canvas);
    tex.wrapS = THREE.RepeatWrapping;
    tex.wrapT = THREE.RepeatWrapping;
    tex.repeat.set(16, 12);
    tex.colorSpace = THREE.SRGBColorSpace;
    return tex;
  }

  private createAsphaltTexture(): THREE.CanvasTexture {
    const canvas = document.createElement("canvas");
    canvas.width = 256;
    canvas.height = 256;
    const ctx = canvas.getContext("2d")!;

    // Warm suburban slate driveway asphalt
    ctx.fillStyle = "#48505a";
    ctx.fillRect(0, 0, 256, 256);

    for (let i = 0; i < 1400; i++) {
      const x = (i * 97 + 13) % 256;
      const y = (i * 181 + 29) % 256;
      ctx.fillStyle =
        i % 3 === 0 ? "rgba(255,255,255,0.06)" : "rgba(15,23,42,0.09)";
      ctx.fillRect(x, y, 2, 2);
    }

    // Crisp white road edge lines (left/right edges of U)
    ctx.fillStyle = "rgba(248, 250, 252, 0.85)";
    ctx.fillRect(4, 0, 8, 256);
    ctx.fillRect(244, 0, 8, 256);

    // Dashed chalk centreline
    ctx.fillStyle = "rgba(241, 245, 249, 0.42)";
    ctx.fillRect(125, 24, 6, 92);
    ctx.fillRect(125, 152, 6, 92);

    const tex = new THREE.CanvasTexture(canvas);
    tex.wrapS = THREE.ClampToEdgeWrapping;
    tex.wrapT = THREE.RepeatWrapping;
    tex.repeat.set(1, 20);
    tex.colorSpace = THREE.SRGBColorSpace;
    return tex;
  }

  private createCheckeredTexture(): THREE.CanvasTexture {
    const canvas = document.createElement("canvas");
    canvas.width = 128;
    canvas.height = 256;
    const ctx = canvas.getContext("2d")!;
    const sq = 32;
    for (let r = 0; r < 8; r++) {
      for (let c = 0; c < 4; c++) {
        ctx.fillStyle = (r + c) % 2 === 0 ? "#f8fafc" : "#0f172a";
        ctx.fillRect(c * sq, r * sq, sq, sq);
      }
    }
    const tex = new THREE.CanvasTexture(canvas);
    tex.colorSpace = THREE.SRGBColorSpace;
    return tex;
  }

  private createNumberTexture(label: string, bg: string): THREE.CanvasTexture {
    const canvas = document.createElement("canvas");
    canvas.width = 128;
    canvas.height = 128;
    const ctx = canvas.getContext("2d")!;
    ctx.fillStyle = bg;
    ctx.fillRect(0, 0, 128, 128);
    ctx.fillStyle = "#ffffff";
    ctx.beginPath();
    ctx.arc(64, 64, 48, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = "#0f172a";
    ctx.font = "900 72px system-ui, sans-serif";
    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    ctx.fillText(label, 64, 68);
    const tex = new THREE.CanvasTexture(canvas);
    tex.colorSpace = THREE.SRGBColorSpace;
    return tex;
  }

  private createTurnArcTexture(
    side: "left" | "right"
  ): THREE.CanvasTexture {
    const canvas = document.createElement("canvas");
    canvas.width = 256;
    canvas.height = 256;
    const ctx = canvas.getContext("2d")!;
    ctx.clearRect(0, 0, 256, 256);

    const fillColor = side === "left" ? "#0ea5e9" : "#f97316";
    const glowColor = side === "left" ? "#38bdf8" : "#fb923c";

    ctx.save();
    if (side === "right") {
      ctx.translate(256, 0);
      ctx.scale(-1, 1);
    }

    // Curved arrow sweeping from bottom-right toward top-left
    ctx.lineCap = "round";
    ctx.lineJoin = "round";

    // Crisp white outline for sunlight readability on dark asphalt
    ctx.strokeStyle = "#ffffff";
    ctx.lineWidth = 42;
    ctx.beginPath();
    ctx.moveTo(200, 224);
    ctx.quadraticCurveTo(174, 118, 86, 78);
    ctx.stroke();

    // Inner bright colour curve
    ctx.strokeStyle = fillColor;
    ctx.lineWidth = 28;
    ctx.beginPath();
    ctx.moveTo(200, 224);
    ctx.quadraticCurveTo(174, 118, 86, 78);
    ctx.stroke();

    // Arrowhead pointing outward-forward
    ctx.fillStyle = "#ffffff";
    ctx.beginPath();
    ctx.moveTo(30, 56);
    ctx.lineTo(120, 32);
    ctx.lineTo(94, 126);
    ctx.closePath();
    ctx.fill();

    ctx.fillStyle = glowColor;
    ctx.beginPath();
    ctx.moveTo(44, 60);
    ctx.lineTo(108, 44);
    ctx.lineTo(89, 112);
    ctx.closePath();
    ctx.fill();

    ctx.restore();

    const tex = new THREE.CanvasTexture(canvas);
    tex.colorSpace = THREE.SRGBColorSpace;
    return tex;
  }

  private buildEnvironment(): void {
    // 1. Wide sunlit backyard lawn
    const lawnGeo = new THREE.PlaneGeometry(140, 100);
    const lawnMat = new THREE.MeshStandardMaterial({
      map: this.createGrassTexture(),
      roughness: 0.92,
      metalness: 0.0,
    });
    const lawn = new THREE.Mesh(lawnGeo, lawnMat);
    lawn.rotation.x = -Math.PI * 0.5;
    lawn.receiveShadow = true;
    this.scene.add(lawn);

    // 2. Paved oval driveway road ribbon matching exact physics centreline
    const segs = 160;
    const positions: number[] = [];
    const normals: number[] = [];
    const uvs: number[] = [];
    const indices: number[] = [];

    for (let i = 0; i <= segs; i++) {
      const t = i / segs;
      const s = t * TRACK_PERIMETER;
      const inner = sampleOvalPoint(s, -TRACK.roadHalfWidth);
      const outer = sampleOvalPoint(s, TRACK.roadHalfWidth);

      positions.push(
        simToWorldX(inner.x),
        0.02,
        simToWorldZ(inner.y),
        simToWorldX(outer.x),
        0.02,
        simToWorldZ(outer.y)
      );
      normals.push(0, 1, 0, 0, 1, 0);
      uvs.push(0, t, 1, t);

      if (i < segs) {
        const base = i * 2;
        indices.push(base, base + 1, base + 2, base + 1, base + 3, base + 2);
      }
    }

    const roadGeo = new THREE.BufferGeometry();
    roadGeo.setAttribute(
      "position",
      new THREE.Float32BufferAttribute(positions, 3)
    );
    roadGeo.setAttribute("normal", new THREE.Float32BufferAttribute(normals, 3));
    roadGeo.setAttribute("uv", new THREE.Float32BufferAttribute(uvs, 2));
    roadGeo.setIndex(indices);

    const roadMat = new THREE.MeshStandardMaterial({
      map: this.createAsphaltTexture(),
      roughness: 0.84,
      metalness: 0.04,
    });
    const roadMesh = new THREE.Mesh(roadGeo, roadMat);
    roadMesh.receiveShadow = true;
    this.scene.add(roadMesh);

    // 3. Alternating red and white soft foam bumper rails (2 InstancedMesh draw calls)
    const redFoamMat = new THREE.MeshStandardMaterial({
      color: 0xe53935,
      roughness: 0.52,
      metalness: 0.04,
    });
    const whiteFoamMat = new THREE.MeshStandardMaterial({
      color: 0xf8fafc,
      roughness: 0.52,
      metalness: 0.04,
    });

    const tubeRadius = 0.28;
    const unitBumperGeo = new THREE.CylinderGeometry(tubeRadius, tubeRadius, 1.0, 10);
    const redMatrices: THREE.Matrix4[] = [];
    const whiteMatrices: THREE.Matrix4[] = [];
    const upAxis = new THREE.Vector3(0, 1, 0);

    const collectBumperRing = (
      lateralOffset: number,
      segmentCount: number
    ): void => {
      for (let i = 0; i < segmentCount; i++) {
        const s0 = (i / segmentCount) * TRACK_PERIMETER;
        const s1 = ((i + 1) / segmentCount) * TRACK_PERIMETER;
        const p0 = sampleOvalPoint(s0, lateralOffset);
        const p1 = sampleOvalPoint(s1, lateralOffset);

        const a = new THREE.Vector3(
          simToWorldX(p0.x),
          tubeRadius + 0.02,
          simToWorldZ(p0.y)
        );
        const b = new THREE.Vector3(
          simToWorldX(p1.x),
          tubeRadius + 0.02,
          simToWorldZ(p1.y)
        );
        const mid = a.clone().add(b).multiplyScalar(0.5);
        const len = a.distanceTo(b) + 0.08;
        const dir = b.clone().sub(a).normalize();
        const quat = new THREE.Quaternion().setFromUnitVectors(upAxis, dir);
        const mat = new THREE.Matrix4().compose(
          mid,
          quat,
          new THREE.Vector3(1, len, 1)
        );
        if (i % 2 === 0) redMatrices.push(mat);
        else whiteMatrices.push(mat);
      }
    };

    // Visual bumpers sit just outside roadHalfWidth (3.25 + 0.28 = 3.53)
    collectBumperRing(TRACK.roadHalfWidth + 0.28, 72);
    collectBumperRing(-(TRACK.roadHalfWidth + 0.28), 48);

    const buildInstancedBumpers = (
      matrices: THREE.Matrix4[],
      mat: THREE.Material
    ): void => {
      const inst = new THREE.InstancedMesh(unitBumperGeo, mat, matrices.length);
      for (let i = 0; i < matrices.length; i++) {
        inst.setMatrixAt(i, matrices[i]!);
      }
      inst.instanceMatrix.needsUpdate = true;
      inst.castShadow = true;
      inst.receiveShadow = true;
      this.scene.add(inst);
    };

    buildInstancedBumpers(redMatrices, redFoamMat);
    buildInstancedBumpers(whiteMatrices, whiteFoamMat);

    // 4. Painted Start/Finish line + 4 ordered checkpoint gates with glowing bollards
    const startTex = this.createCheckeredTexture();
    const startStrip = new THREE.Mesh(
      new THREE.PlaneGeometry(1.5, TRACK.roadWidth - 0.15),
      new THREE.MeshStandardMaterial({
        map: startTex,
        roughness: 0.72,
      })
    );
    startStrip.rotation.x = -Math.PI * 0.5;
    startStrip.position.set(simToWorldX(0), 0.035, simToWorldZ(-TRACK.arcRadius));
    startStrip.receiveShadow = true;
    this.scene.add(startStrip);

    // Painted chalk checkpoint strips + corner gate bollards for all 4 gates
    const cpLineMat = new THREE.MeshStandardMaterial({
      color: 0xfef08a,
      roughness: 0.7,
    });
    const postBaseGeo = new THREE.CylinderGeometry(0.18, 0.24, 0.95, 12);
    const bulbGeo = new THREE.SphereGeometry(0.28, 12, 12);
    const postDarkMat = new THREE.MeshStandardMaterial({
      color: 0x1e293b,
      roughness: 0.6,
    });

    this.checkpointVisuals = CHECKPOINTS.map((gate) => {
      const isVerticalInSim = gate.axis === "x"; // x = 0 crosses North/South straights
      if (!gate.isStartFinish) {
        const strip = new THREE.Mesh(
          new THREE.PlaneGeometry(
            isVerticalInSim ? 0.55 : TRACK.roadWidth - 0.2,
            isVerticalInSim ? TRACK.roadWidth - 0.2 : 0.55
          ),
          cpLineMat
        );
        strip.rotation.x = -Math.PI * 0.5;
        strip.position.set(
          simToWorldX(gate.centerX),
          0.032,
          simToWorldZ(gate.centerY)
        );
        strip.receiveShadow = true;
        this.scene.add(strip);
      }

      const bollardMats: THREE.MeshStandardMaterial[] = [];
      const offsets = [-TRACK.roadHalfWidth - 0.75, TRACK.roadHalfWidth + 0.75];
      for (const off of offsets) {
        const bx = isVerticalInSim ? gate.centerX : gate.centerX + off;
        const by = isVerticalInSim ? gate.centerY + off : gate.centerY;

        const post = new THREE.Mesh(postBaseGeo, postDarkMat);
        post.position.set(simToWorldX(bx), 0.48, simToWorldZ(by));
        post.castShadow = true;
        this.scene.add(post);

        const bulbMat = new THREE.MeshStandardMaterial({
          color: 0xf8fafc,
          emissive: 0x94a3b8,
          emissiveIntensity: 0.5,
          roughness: 0.25,
        });
        const bulb = new THREE.Mesh(bulbGeo, bulbMat);
        bulb.position.set(simToWorldX(bx), 1.12, simToWorldZ(by));
        bulb.castShadow = true;
        this.scene.add(bulb);
        bollardMats.push(bulbMat);
      }

      return { bollardMats };
    });

    // 5. Timber RC Driver's Stand along the south edge (sim y = -15.4 -> worldZ = +15.4)
    this.buildDriversStand();

    // 6. Cheerful backyard props strictly outside driving sightlines
    this.buildBackyardProps();
  }

  private buildDriversStand(): void {
    const standGroup = new THREE.Group();
    const deckMat = new THREE.MeshStandardMaterial({
      color: 0xb97a45,
      roughness: 0.78,
    });
    const timberDarkMat = new THREE.MeshStandardMaterial({
      color: 0x7c4a21,
      roughness: 0.82,
    });

    // Raised timber platform
    const deck = new THREE.Mesh(new THREE.BoxGeometry(10.5, 0.35, 2.8), deckMat);
    deck.position.set(0, 1.35, 0);
    deck.castShadow = true;
    deck.receiveShadow = true;
    standGroup.add(deck);

    // 6 support legs
    const legGeo = new THREE.BoxGeometry(0.28, 1.35, 0.28);
    for (const lx of [-4.8, 0, 4.8]) {
      for (const lz of [-1.1, 1.1]) {
        const leg = new THREE.Mesh(legGeo, timberDarkMat);
        leg.position.set(lx, 0.675, lz);
        leg.castShadow = true;
        standGroup.add(leg);
      }
    }

    // Front safety railing facing the track (-Z)
    const railPostGeo = new THREE.BoxGeometry(0.18, 1.05, 0.18);
    for (const rx of [-4.9, -2.45, 0, 2.45, 4.9]) {
      const post = new THREE.Mesh(railPostGeo, timberDarkMat);
      post.position.set(rx, 2.02, -1.25);
      post.castShadow = true;
      standGroup.add(post);
    }
    const topRail = new THREE.Mesh(
      new THREE.BoxGeometry(10.1, 0.14, 0.22),
      deckMat
    );
    topRail.position.set(0, 2.52, -1.25);
    topRail.castShadow = true;
    standGroup.add(topRail);

    // Side steps
    for (let i = 0; i < 3; i++) {
      const step = new THREE.Mesh(
        new THREE.BoxGeometry(1.4, 0.22, 0.7),
        deckMat
      );
      step.position.set(5.9 + i * 0.55, 1.05 - i * 0.36, 0);
      step.castShadow = true;
      standGroup.add(step);
    }

    // Two cheerful painted toy-box driver figures holding RC transmitters on the stand
    const addDriver = (xPos: number, shirtHex: number): void => {
      const body = new THREE.Mesh(
        new THREE.CylinderGeometry(0.22, 0.26, 0.72, 10),
        new THREE.MeshStandardMaterial({ color: shirtHex, roughness: 0.6 })
      );
      body.position.set(xPos, 1.88, -0.55);
      body.castShadow = true;
      standGroup.add(body);

      const head = new THREE.Mesh(
        new THREE.SphereGeometry(0.21, 12, 12),
        new THREE.MeshStandardMaterial({ color: 0xfed7aa, roughness: 0.6 })
      );
      head.position.set(xPos, 2.44, -0.55);
      head.castShadow = true;
      standGroup.add(head);

      const radio = new THREE.Mesh(
        new THREE.BoxGeometry(0.28, 0.16, 0.12),
        new THREE.MeshStandardMaterial({ color: 0x1e293b, roughness: 0.4 })
      );
      radio.position.set(xPos, 2.02, -0.92);
      standGroup.add(radio);
    };
    addDriver(-1.6, 0x2563eb);
    addDriver(1.6, 0xdc2626);

    standGroup.position.set(simToWorldX(0), 0, simToWorldZ(-15.5));
    this.scene.add(standGroup);
  }

  private buildBackyardProps(): void {
    // Inner island decorative orange training cones + painted blue practice garage pad
    const coneMat = new THREE.MeshStandardMaterial({
      color: 0xff6b00,
      roughness: 0.45,
    });
    const coneStripeMat = new THREE.MeshStandardMaterial({
      color: 0xf8fafc,
      roughness: 0.45,
    });
    const conePositions: [number, number][] = [
      [-6.5, 2.8],
      [6.5, 2.8],
      [0.0, 2.8],
      [-6.5, -2.8],
      [6.5, -2.8],
    ];
    for (const [cx, cy] of conePositions) {
      const cone = new THREE.Group();
      const base = new THREE.Mesh(new THREE.BoxGeometry(0.68, 0.08, 0.68), coneMat);
      base.position.y = 0.04;
      const body = new THREE.Mesh(new THREE.ConeGeometry(0.28, 0.72, 12), coneMat);
      body.position.y = 0.4;
      body.castShadow = true;
      const band = new THREE.Mesh(
        new THREE.CylinderGeometry(0.13, 0.19, 0.16, 12),
        coneStripeMat
      );
      band.position.y = 0.44;
      cone.add(base, body, band);
      cone.position.set(simToWorldX(cx), 0, simToWorldZ(cy));
      this.scene.add(cone);
    }

    // Inner island painted blue "RC GARAGE" practice bay
    const garageCanvas = document.createElement("canvas");
    garageCanvas.width = 256;
    garageCanvas.height = 128;
    const gCtx = garageCanvas.getContext("2d")!;
    gCtx.fillStyle = "#1d4ed8";
    gCtx.fillRect(0, 0, 256, 128);
    gCtx.strokeStyle = "#f8fafc";
    gCtx.lineWidth = 10;
    gCtx.strokeRect(10, 10, 236, 108);
    gCtx.fillStyle = "#f8fafc";
    gCtx.font = "900 32px system-ui, sans-serif";
    gCtx.textAlign = "center";
    gCtx.textBaseline = "middle";
    gCtx.fillText("RC SCHOOL", 128, 64);
    const garageTex = new THREE.CanvasTexture(garageCanvas);
    garageTex.colorSpace = THREE.SRGBColorSpace;
    const garagePad = new THREE.Mesh(
      new THREE.PlaneGeometry(7.2, 3.4),
      new THREE.MeshStandardMaterial({ map: garageTex, roughness: 0.8 })
    );
    garagePad.rotation.x = -Math.PI * 0.5;
    garagePad.position.set(0, 0.025, 0);
    garagePad.receiveShadow = true;
    this.scene.add(garagePad);

    // Warm wooden backyard perimeter fence behind north, east, west edges
    const fenceMat = new THREE.MeshStandardMaterial({
      color: 0xc28b59,
      roughness: 0.85,
    });
    const addFenceRun = (
      x1: number,
      y1: number,
      x2: number,
      y2: number
    ): void => {
      const a = new THREE.Vector3(simToWorldX(x1), 1.0, simToWorldZ(y1));
      const b = new THREE.Vector3(simToWorldX(x2), 1.0, simToWorldZ(y2));
      const len = a.distanceTo(b);
      const mid = a.clone().add(b).multiplyScalar(0.5);
      const panel = new THREE.Mesh(new THREE.BoxGeometry(len, 2.0, 0.24), fenceMat);
      panel.position.copy(mid);
      panel.rotation.y = -Math.atan2(b.z - a.z, b.x - a.x);
      panel.castShadow = true;
      panel.receiveShadow = true;
      this.scene.add(panel);
    };

    addFenceRun(-25.5, 16.0, 25.5, 16.0); // North fence
    addFenceRun(-25.5, -15.0, -25.5, 16.0); // West fence
    addFenceRun(25.5, -15.0, 25.5, 16.0); // East fence

    // Low-poly stylised trees strictly behind the north fence (zero track occlusion)
    const trunkMat = new THREE.MeshStandardMaterial({
      color: 0x784c2a,
      roughness: 0.9,
    });
    const foliageMat = new THREE.MeshStandardMaterial({
      color: 0x2f9e44,
      roughness: 0.78,
    });
    const treeSpots: [number, number, number][] = [
      [-21, 19.5, 1.1],
      [-11, 20.5, 1.25],
      [2, 20.0, 1.05],
      [14, 20.5, 1.3],
      [23, 19.2, 1.0],
      [-28.5, 7.0, 1.1],
      [28.5, 6.0, 1.15],
    ];
    for (const [tx, ty, sc] of treeSpots) {
      const tree = new THREE.Group();
      const trunk = new THREE.Mesh(
        new THREE.CylinderGeometry(0.32 * sc, 0.44 * sc, 2.2 * sc, 8),
        trunkMat
      );
      trunk.position.y = 1.1 * sc;
      trunk.castShadow = true;
      const crown1 = new THREE.Mesh(
        new THREE.DodecahedronGeometry(1.7 * sc, 1),
        foliageMat
      );
      crown1.position.y = 3.0 * sc;
      crown1.castShadow = true;
      tree.add(trunk, crown1);
      tree.position.set(simToWorldX(tx), 0, simToWorldZ(ty));
      this.scene.add(tree);
    }
  }

  private buildKart(opts: {
    bodyColor: number;
    stripeColor: number;
    helmetColor: number;
    numberText: string;
    withTurnArcs: boolean;
  }): KartVisual {
    const root = new THREE.Group();
    const chassis = new THREE.Group();
    root.add(chassis);

    const bodyMat = new THREE.MeshStandardMaterial({
      color: opts.bodyColor,
      roughness: 0.32,
      metalness: 0.12,
    });
    const stripeMat = new THREE.MeshStandardMaterial({
      color: opts.stripeColor,
      roughness: 0.38,
    });
    const darkMat = new THREE.MeshStandardMaterial({
      color: 0x1e293b,
      roughness: 0.65,
      metalness: 0.2,
    });

    // Local kart axes: +X = nose/forward, +Y = up, -Z = car-left (Blue), +Z = car-right (Orange)
    // Lower floor pan / bumper
    const base = new THREE.Mesh(
      new THREE.BoxGeometry(KART_SPEC.length, 0.22, KART_SPEC.width * 0.88),
      darkMat
    );
    base.position.set(0, 0.26, 0);
    base.castShadow = true;
    chassis.add(base);

    // Main sculpted kart shell
    const hull = new THREE.Mesh(
      new THREE.BoxGeometry(KART_SPEC.length * 0.88, 0.34, KART_SPEC.width * 0.78),
      bodyMat
    );
    hull.position.set(-0.04, 0.48, 0);
    hull.castShadow = true;
    chassis.add(hull);

    // Tapered nose cowl pointing forward (+X)
    const nose = new THREE.Mesh(
      new THREE.BoxGeometry(0.55, 0.24, KART_SPEC.width * 0.56),
      bodyMat
    );
    nose.position.set(0.68, 0.42, 0);
    nose.castShadow = true;
    chassis.add(nose);

    // Crisp racing stripe + number plate on hood
    const stripe = new THREE.Mesh(
      new THREE.BoxGeometry(KART_SPEC.length * 0.86, 0.03, 0.22),
      stripeMat
    );
    stripe.position.set(0.06, 0.66, 0);
    chassis.add(stripe);

    const numPlate = new THREE.Mesh(
      new THREE.PlaneGeometry(0.42, 0.42),
      new THREE.MeshBasicMaterial({
        map: this.createNumberTexture(
          opts.numberText,
          `#${opts.bodyColor.toString(16).padStart(6, "0")}`
        ),
      })
    );
    numPlate.rotation.x = -Math.PI * 0.5;
    numPlate.rotation.z = -Math.PI * 0.5;
    numPlate.position.set(0.42, 0.675, 0);
    chassis.add(numPlate);

    // Rear spoiler wing
    const wing = new THREE.Mesh(
      new THREE.BoxGeometry(0.24, 0.07, KART_SPEC.width * 0.92),
      bodyMat
    );
    wing.position.set(-0.82, 0.82, 0);
    wing.castShadow = true;
    chassis.add(wing);

    for (const sz of [-0.34, 0.34]) {
      const strut = new THREE.Mesh(new THREE.BoxGeometry(0.14, 0.28, 0.06), darkMat);
      strut.position.set(-0.78, 0.68, sz);
      chassis.add(strut);
    }

    // Driver helmet + visor
    const seat = new THREE.Mesh(new THREE.BoxGeometry(0.42, 0.34, 0.48), darkMat);
    seat.position.set(-0.24, 0.72, 0);
    chassis.add(seat);

    const helmet = new THREE.Mesh(
      new THREE.SphereGeometry(0.24, 16, 14),
      new THREE.MeshStandardMaterial({
        color: opts.helmetColor,
        roughness: 0.22,
        metalness: 0.1,
      })
    );
    helmet.position.set(-0.16, 0.96, 0);
    helmet.castShadow = true;
    chassis.add(helmet);

    const visor = new THREE.Mesh(
      new THREE.BoxGeometry(0.14, 0.12, 0.34),
      new THREE.MeshStandardMaterial({
        color: 0x0f172a,
        roughness: 0.15,
        metalness: 0.7,
      })
    );
    visor.position.set(0.03, 0.97, 0);
    chassis.add(visor);

    // Bright emissive white LED headlights at nose (+X)
    const headlightMat = new THREE.MeshStandardMaterial({
      color: 0xffffff,
      emissive: 0xffffff,
      emissiveIntensity: 2.2,
      roughness: 0.1,
    });
    const lampGeo = new THREE.BoxGeometry(0.12, 0.14, 0.22);
    for (const hz of [-0.26, 0.26]) {
      const lamp = new THREE.Mesh(lampGeo, headlightMat);
      lamp.position.set(0.94, 0.44, hz);
      chassis.add(lamp);
    }

    // Subtle ground headlight beam cone ahead of nose (+X)
    const glowCanvas = document.createElement("canvas");
    glowCanvas.width = 128;
    glowCanvas.height = 128;
    const glCtx = glowCanvas.getContext("2d")!;
    const grad = glCtx.createRadialGradient(20, 64, 4, 58, 64, 62);
    grad.addColorStop(0, "rgba(255, 255, 235, 0.72)");
    grad.addColorStop(0.55, "rgba(255, 255, 210, 0.25)");
    grad.addColorStop(1, "rgba(255, 255, 210, 0.0)");
    glCtx.fillStyle = grad;
    glCtx.fillRect(0, 0, 128, 128);
    const glowTex = new THREE.CanvasTexture(glowCanvas);
    const headlightGlow = new THREE.Mesh(
      new THREE.PlaneGeometry(2.3, 1.5),
      new THREE.MeshBasicMaterial({
        map: glowTex,
        transparent: true,
        depthWrite: false,
        opacity: 0.7,
      })
    );
    headlightGlow.rotation.x = -Math.PI * 0.5;
    headlightGlow.position.set(1.85, 0.055, 0);
    root.add(headlightGlow);

    // Bright emissive red tail/brake lights at rear (-X)
    const taillightMat = new THREE.MeshStandardMaterial({
      color: 0xff2222,
      emissive: 0xff1111,
      emissiveIntensity: 1.5,
      roughness: 0.15,
    });
    for (const tz of [-0.32, 0.32]) {
      const tail = new THREE.Mesh(lampGeo, taillightMat);
      tail.position.set(-0.88, 0.45, tz);
      chassis.add(tail);
    }

    // 4 wheels: front wheels mounted on steering knuckle pivots
    const tyreGeo = new THREE.CylinderGeometry(
      KART_SPEC.wheelRadius,
      KART_SPEC.wheelRadius,
      0.22,
      16
    );
    tyreGeo.rotateX(Math.PI * 0.5); // align wheel axle along local Z
    const tyreMat = new THREE.MeshStandardMaterial({
      color: 0x111827,
      roughness: 0.85,
    });
    const rimGeo = new THREE.CylinderGeometry(0.13, 0.13, 0.24, 10);
    rimGeo.rotateX(Math.PI * 0.5);
    const rimMat = new THREE.MeshStandardMaterial({
      color: 0xe2e8f0,
      roughness: 0.3,
      metalness: 0.7,
    });

    const wheels: THREE.Mesh[] = [];
    const makeWheel = (): THREE.Mesh => {
      const tyre = new THREE.Mesh(tyreGeo, tyreMat);
      tyre.castShadow = true;
      const rim = new THREE.Mesh(rimGeo, rimMat);
      tyre.add(rim);
      wheels.push(tyre);
      return tyre;
    };

    const halfL = KART_SPEC.wheelbase * 0.5;
    const trackHalfW = KART_SPEC.width * 0.52;

    const frontLeftPivot = new THREE.Group();
    frontLeftPivot.position.set(halfL, KART_SPEC.wheelRadius, -trackHalfW);
    frontLeftPivot.add(makeWheel());
    root.add(frontLeftPivot);

    const frontRightPivot = new THREE.Group();
    frontRightPivot.position.set(halfL, KART_SPEC.wheelRadius, trackHalfW);
    frontRightPivot.add(makeWheel());
    root.add(frontRightPivot);

    const rearLeft = makeWheel();
    rearLeft.position.set(-halfL, KART_SPEC.wheelRadius, -trackHalfW);
    root.add(rearLeft);

    const rearRight = makeWheel();
    rearRight.position.set(-halfL, KART_SPEC.wheelRadius, trackHalfW);
    root.add(rearRight);

    // Colour-coded car-attached ground L/R turn arrows (Blue = car-left -Z, Orange = car-right +Z)
    let leftArcMat: THREE.MeshBasicMaterial | undefined;
    let rightArcMat: THREE.MeshBasicMaterial | undefined;

    if (opts.withTurnArcs) {
      leftArcMat = new THREE.MeshBasicMaterial({
        map: this.createTurnArcTexture("left"),
        transparent: true,
        depthWrite: false,
        opacity: 0.95,
      });
      const leftArc = new THREE.Mesh(new THREE.PlaneGeometry(1.9, 1.9), leftArcMat);
      leftArc.rotation.x = -Math.PI * 0.5;
      leftArc.rotation.z = -Math.PI * 0.5; // local +X forward maps to texture "up"
      leftArc.position.set(0.88, 0.065, -1.35);
      root.add(leftArc);

      rightArcMat = new THREE.MeshBasicMaterial({
        map: this.createTurnArcTexture("right"),
        transparent: true,
        depthWrite: false,
        opacity: 0.95,
      });
      const rightArc = new THREE.Mesh(
        new THREE.PlaneGeometry(1.9, 1.9),
        rightArcMat
      );
      rightArc.rotation.x = -Math.PI * 0.5;
      rightArc.rotation.z = -Math.PI * 0.5;
      rightArc.position.set(0.88, 0.065, 1.35);
      root.add(rightArc);
    }

    return {
      root,
      chassis,
      frontLeftPivot,
      frontRightPivot,
      wheels,
      headlightMat,
      taillightMat,
      headlightGlow,
      leftArcMat,
      rightArcMat,
    };
  }

  private syncKartVisual(
    vis: KartVisual,
    kart: KartState,
    steerInput: number,
    isToward: boolean
  ): void {
    vis.root.position.set(simToWorldX(kart.x), 0, simToWorldZ(kart.y));
    vis.root.rotation.y = kart.yaw;

    // Subtle expressive chassis lean into corners + pitch on accel/brake
    vis.chassis.rotation.x = kart.bodyRoll;
    vis.chassis.rotation.z = kart.bodyPitch;

    // Turning front wheels & spinning axles
    vis.frontLeftPivot.rotation.y = kart.steerAngle;
    vis.frontRightPivot.rotation.y = kart.steerAngle;
    for (const w of vis.wheels) {
      w.rotation.z = -kart.wheelSpin;
    }

    // Brighten headlights when heading TOWARD driver's stand ("TOWARD - FLIP!")
    vis.headlightMat.emissiveIntensity = isToward ? 3.8 : 2.1;
    const glowMat = vis.headlightGlow.material as THREE.MeshBasicMaterial;
    glowMat.opacity = isToward ? 0.95 : 0.65;

    // Flare tail lights under active braking or reverse
    vis.taillightMat.emissiveIntensity = kart.braking ? 3.8 : 1.4;

    // Highlight active Blue (car-left) or Orange (car-right) turn arrow
    if (vis.leftArcMat && vis.rightArcMat) {
      vis.leftArcMat.opacity = steerInput < -0.05 ? 1.0 : 0.78;
      vis.rightArcMat.opacity = steerInput > 0.05 ? 1.0 : 0.78;
    }
  }

  private syncCheckpoints(state: SimState): void {
    const pulse = 0.75 + 0.35 * Math.sin(state.simTime * 6.0);
    for (let i = 0; i < this.checkpointVisuals.length; i++) {
      const vis = this.checkpointVisuals[i]!;
      const isNext = i === state.laps.nextCheckpoint;
      const isPassed = i < state.laps.checkpointsPassed;

      for (const mat of vis.bollardMats) {
        if (isNext) {
          mat.color.setHex(0xfacc15);
          mat.emissive.setHex(0xf59e0b);
          mat.emissiveIntensity = 1.6 * pulse;
        } else if (isPassed) {
          mat.color.setHex(0x4ade80);
          mat.emissive.setHex(0x22c55e);
          mat.emissiveIntensity = 1.3;
        } else {
          mat.color.setHex(0xf1f5f9);
          mat.emissive.setHex(0x94a3b8);
          mat.emissiveIntensity = 0.35;
        }
      }
    }
  }

  private updateCamera(state: SimState, dt: number): void {
    const mode = getCameraMode(state);
    const px = simToWorldX(state.player.x);
    const pz = simToWorldZ(state.player.y);

    if (mode === "overhead") {
      // Stationary Fixed Overhead (~69 deg pitch, 36 deg FOV) framing 100% of track & timber driver's stand
      if (Math.abs(this.camera.fov - 36) > 0.05) {
        this.camera.fov = 36;
        this.camera.updateProjectionMatrix();
      }
      this.camera.position.set(0, 48.0, 19.2);
      this.camera.lookAt(0, 0, 2.2);
      return;
    }

    if (mode === "stand") {
      // Stationary Elevated Driver's Stand along south edge with gentle bounded pan & zoom
      const ax = simToWorldX(state.ai.x);
      const az = simToWorldZ(state.ai.y);
      const focusX = THREE.MathUtils.clamp(px * 0.75 + ax * 0.25, -7.5, 7.5);
      const focusZ = THREE.MathUtils.clamp(pz * 0.75 + az * 0.25, -5.0, 4.5);

      const alpha = 1.0 - Math.exp(-5.0 * dt);
      this.standLookTarget.x += (focusX - this.standLookTarget.x) * alpha;
      this.standLookTarget.y = 0.5;
      this.standLookTarget.z += (focusZ - this.standLookTarget.z) * alpha;

      const spread = Math.hypot(px - ax, pz - az);
      const targetFov = THREE.MathUtils.clamp(42 + spread * 0.3, 42, 50);
      this.standFov += (targetFov - this.standFov) * alpha;
      if (Math.abs(this.camera.fov - this.standFov) > 0.05) {
        this.camera.fov = this.standFov;
        this.camera.updateProjectionMatrix();
      }

      this.camera.position.set(0, 10.6, 23.0);
      this.camera.lookAt(this.standLookTarget);
      return;
    }

    // Chase Cam: classic behind-the-kart view (4.5 m behind, 2.2 m height, smooth yaw damping)
    if (Math.abs(this.camera.fov - 56) > 0.05) {
      this.camera.fov = 56;
      this.camera.updateProjectionMatrix();
    }
    const yawDiff = Math.atan2(
      Math.sin(state.player.yaw - this.chaseYaw),
      Math.cos(state.player.yaw - this.chaseYaw)
    );
    this.chaseYaw += yawDiff * (1.0 - Math.exp(-7.5 * dt));

    const fwdX = Math.cos(this.chaseYaw);
    const fwdZ = -Math.sin(this.chaseYaw);
    this.camera.position.set(px - fwdX * 4.5, 2.25, pz - fwdZ * 4.5);
    this.camera.lookAt(px + fwdX * 2.0, 0.55, pz + fwdZ * 2.0);
  }

  public render(state: SimState, dt: number): void {
    this.syncKartVisual(
      this.playerVisual,
      state.player,
      state.lastInput.steer,
      state.orientation === "TOWARD"
    );
    this.syncKartVisual(this.aiVisual, state.ai, 0, false);
    this.syncCheckpoints(state);
    this.updateCamera(state, dt);
    this.renderer.render(this.scene, this.camera);
  }

  public dispose(): void {
    this.renderer.dispose();
  }
}
