//! Direct Linux `/dev/input/js*` USB-HID joystick polling + 5-stage T12 signal conditioning pipeline.
//!
//! Zero external C/udev/gilrs dependencies: uses Linux kernel `struct js_event` ABI
//! (`/usr/include/linux/joystick.h`) over minimal standard libc `open`/`read`/`close`/`ioctl` FFI.

use bevy::prelude::Resource;

pub const JS_EVENT_BUTTON: u8 = 0x01;
pub const JS_EVENT_AXIS: u8 = 0x02;
pub const JS_EVENT_INIT: u8 = 0x80;

/// Exact ABI match to `struct js_event` in `/usr/include/linux/joystick.h`.
#[repr(C)]
#[derive(Debug, Clone, Copy, Default)]
pub struct JsEvent {
    pub time: u32,
    pub value: i16,
    pub event_type: u8,
    pub number: u8,
}

#[derive(Debug, Clone, Copy)]
pub struct AxisCalibration {
    pub min: f32,
    pub center: f32,
    pub max: f32,
    pub invert: bool,
}

impl AxisCalibration {
    pub const fn standard(invert: bool) -> Self {
        Self {
            min: -1.0,
            center: 0.0,
            max: 1.0,
            invert,
        }
    }
}

#[derive(Debug, Clone)]
pub struct T12Config {
    /// Mode 2 T12 AETR default: Ch3 (index 2) or standard gamepad left-Y (index 1)
    pub throttle_axis: usize,
    /// Mode 2 T12 AETR default: Ch1 (index 0) or standard gamepad right-X (index 3)
    pub steer_axis: usize,
    /// Optional 3-position aux switch axis for speed governor (e.g. Ch5 = index 4)
    pub aux_governor_axis: Option<usize>,
    /// Optional button index for instant kart reset
    pub reset_button: usize,
    /// Optional button index for cycling camera mode
    pub camera_button: usize,
    pub throttle_cal: AxisCalibration,
    pub steer_cal: AxisCalibration,
    /// Smooth deadzone (default 6% = 0.06)
    pub deadzone: f32,
    /// Cubic RC expo (default 30% = 0.30)
    pub expo: f32,
    /// Steering dual-rate cap (default 100% = 1.0)
    pub steer_dual_rate: f32,
}

impl Default for T12Config {
    fn default() -> Self {
        Self {
            // Standard Linux USB HID joystick layout (T12 EdgeTX AETR / twin-stick gamepad)
            throttle_axis: 1,
            steer_axis: 0,
            aux_governor_axis: Some(4),
            reset_button: 1,
            camera_button: 3,
            // Linux joystick Y axes report up = -32767, so invert throttle by default
            throttle_cal: AxisCalibration::standard(true),
            steer_cal: AxisCalibration::standard(false),
            deadzone: 0.06,
            expo: 0.30,
            steer_dual_rate: 1.0,
        }
    }
}

/// Deterministic 5-stage T12 RC signal conditioning pipeline:
/// `raw_axis -> calibrate(min, center, max) -> invert -> deadzone_rescale -> expo_curve -> dual_rate_cap`
pub fn condition_axis(
    raw: f32,
    cal: &AxisCalibration,
    deadzone: f32,
    expo: f32,
    dual_rate: f32,
) -> f32 {
    // Stage 1: Asymmetric calibration normalisation [min, center] -> [-1, 0], [center, max] -> [0, +1]
    let norm = if raw >= cal.center {
        let span = (cal.max - cal.center).max(1e-4);
        ((raw - cal.center) / span).clamp(0.0, 1.0)
    } else {
        let span = (cal.center - cal.min).max(1e-4);
        -((cal.center - raw) / span).clamp(0.0, 1.0)
    };

    // Stage 2: Channel inversion
    let inv = if cal.invert { -norm } else { norm };

    // Stage 3: Smooth deadzone rescale
    let dz = deadzone.clamp(0.0, 0.45);
    let dz_out = if inv.abs() <= dz {
        0.0
    } else {
        inv.signum() * ((inv.abs() - dz) / (1.0 - dz))
    };

    // Stage 4: Cubic RC expo curve: (1 - expo)*x + expo*x^3
    let e = expo.clamp(0.0, 0.85);
    let expo_out = (1.0 - e) * dz_out + e * dz_out * dz_out * dz_out;

    // Stage 5: Dual-rate / governor cap
    (expo_out * dual_rate.clamp(0.0, 1.0)).clamp(-1.0, 1.0)
}

#[derive(Debug, Clone, Copy, Default)]
pub struct ConditionedInput {
    pub throttle: f32,
    pub steer: f32,
    pub aux_governor: Option<f32>,
    pub reset_just_pressed: bool,
    pub camera_just_pressed: bool,
    pub active_from_hid: bool,
}

#[derive(Resource)]
pub struct LinuxHidJoystick {
    #[cfg(target_os = "linux")]
    fd: i32,
    pub device_name: Option<String>,
    pub device_path: Option<String>,
    pub axes_raw: [f32; 16],
    pub buttons: [bool; 32],
    prev_buttons: [bool; 32],
    pub axis_count: u8,
    pub button_count: u8,
    pub config: T12Config,
    rescan_cooldown: f32,
}

impl Default for LinuxHidJoystick {
    fn default() -> Self {
        let mut js = Self {
            #[cfg(target_os = "linux")]
            fd: -1,
            device_name: None,
            device_path: None,
            axes_raw: [0.0; 16],
            buttons: [false; 32],
            prev_buttons: [false; 32],
            axis_count: 0,
            button_count: 0,
            config: T12Config::default(),
            rescan_cooldown: 0.0,
        };
        js.try_connect();
        js
    }
}

impl LinuxHidJoystick {
    pub fn is_connected(&self) -> bool {
        self.device_name.is_some()
    }

    pub fn status_label(&self) -> String {
        match &self.device_name {
            Some(name) => {
                let short: String = name.chars().take(18).collect();
                format!("HID: {short}")
            }
            None => "HID: KB (ready)".to_string(),
        }
    }

    /// Decode a raw Linux `JsEvent` packet into internal axis/button state.
    /// Exposed publicly for deterministic virtual-T12 unit testing.
    pub fn apply_js_event(&mut self, ev: JsEvent) {
        let base_type = ev.event_type & !JS_EVENT_INIT;
        let idx = ev.number as usize;
        match base_type {
            JS_EVENT_AXIS => {
                if idx < self.axes_raw.len() {
                    self.axes_raw[idx] = (ev.value as f32 / 32767.0).clamp(-1.0, 1.0);
                    if ev.number + 1 > self.axis_count {
                        self.axis_count = ev.number + 1;
                    }
                }
            }
            JS_EVENT_BUTTON => {
                if idx < self.buttons.len() {
                    self.buttons[idx] = ev.value != 0;
                    if ev.number + 1 > self.button_count {
                        self.button_count = ev.number + 1;
                    }
                }
            }
            _ => {}
        }
    }

    /// Poll connected `/dev/input/js*` device (or attempt hotplug scan every 1.0s)
    /// and return 5-stage conditioned T12 control signals.
    pub fn poll(&mut self, dt: f32, governor_scale: f32) -> ConditionedInput {
        self.prev_buttons = self.buttons;

        #[cfg(target_os = "linux")]
        {
            if self.fd < 0 {
                self.rescan_cooldown -= dt;
                if self.rescan_cooldown <= 0.0 {
                    self.rescan_cooldown = 1.0;
                    self.try_connect();
                }
            } else {
                self.drain_linux_events();
            }
        }
        #[cfg(not(target_os = "linux"))]
        {
            let _ = dt;
        }

        self.sample_conditioned(governor_scale)
    }

    pub fn sample_conditioned(&self, governor_scale: f32) -> ConditionedInput {
        let raw_t = self
            .axes_raw
            .get(self.config.throttle_axis)
            .copied()
            .unwrap_or(0.0);
        let raw_s = self
            .axes_raw
            .get(self.config.steer_axis)
            .copied()
            .unwrap_or(0.0);

        // Stage 1-4 for throttle (governor speed cap lives cleanly in physics + dual_rate readout),
        // plus Stage 5 dual-rate scaling available directly via condition_axis.
        let throttle = condition_axis(
            raw_t,
            &self.config.throttle_cal,
            self.config.deadzone,
            self.config.expo,
            1.0,
        );
        let steer = condition_axis(
            raw_s,
            &self.config.steer_cal,
            self.config.deadzone,
            self.config.expo,
            self.config.steer_dual_rate,
        );
        let _ = governor_scale;

        let aux_governor = self.config.aux_governor_axis.and_then(|idx| {
            if (idx as u8) < self.axis_count {
                Some(self.axes_raw[idx])
            } else {
                None
            }
        });

        let reset_just_pressed = self.button_just_pressed(self.config.reset_button);
        let camera_just_pressed = self.button_just_pressed(self.config.camera_button);
        let active_from_hid = self.is_connected()
            && (throttle.abs() > 0.001 || steer.abs() > 0.001 || reset_just_pressed || camera_just_pressed);

        ConditionedInput {
            throttle,
            steer,
            aux_governor,
            reset_just_pressed,
            camera_just_pressed,
            active_from_hid,
        }
    }

    fn button_just_pressed(&self, idx: usize) -> bool {
        idx < self.buttons.len() && self.buttons[idx] && !self.prev_buttons[idx]
    }

    #[cfg(target_os = "linux")]
    fn try_connect(&mut self) {
        for idx in 0..8 {
            let path = format!("/dev/input/js{idx}\0");
            let fd = unsafe { linux_ffi::open(path.as_ptr().cast(), linux_ffi::O_RDONLY | linux_ffi::O_NONBLOCK) };
            if fd >= 0 {
                let mut axes: u8 = 0;
                let mut buttons: u8 = 0;
                let mut name_buf = [0u8; 128];
                unsafe {
                    linux_ffi::ioctl(fd, linux_ffi::JSIOCGAXES, &mut axes as *mut u8);
                    linux_ffi::ioctl(fd, linux_ffi::JSIOCGBUTTONS, &mut buttons as *mut u8);
                    linux_ffi::ioctl(fd, linux_ffi::JSIOCGNAME_128, name_buf.as_mut_ptr());
                }
                let nul_pos = name_buf.iter().position(|&b| b == 0).unwrap_or(name_buf.len());
                let name = String::from_utf8_lossy(&name_buf[..nul_pos]).trim().to_string();
                let final_name = if name.is_empty() {
                    format!("USB Joystick js{idx}")
                } else {
                    name
                };

                // Auto-detect RadioMaster / Jumper T12 (EdgeTX / OpenTX AETR channel order)
                let lower = final_name.to_lowercase();
                if lower.contains("t12")
                    || lower.contains("radiomaster")
                    || lower.contains("jumper")
                    || lower.contains("edgetx")
                    || lower.contains("opentx")
                {
                    // EdgeTX default AETR: Ch1 (0) = Aileron/Steer, Ch3 (2) = Throttle
                    self.config.steer_axis = 0;
                    self.config.throttle_axis = 2;
                    self.config.throttle_cal.invert = false;
                }

                self.fd = fd;
                self.axis_count = axes;
                self.button_count = buttons;
                self.device_name = Some(final_name);
                self.device_path = Some(format!("/dev/input/js{idx}"));
                return;
            }
        }
    }

    #[cfg(not(target_os = "linux"))]
    fn try_connect(&mut self) {}

    #[cfg(target_os = "linux")]
    fn drain_linux_events(&mut self) {
        let mut ev = JsEvent::default();
        let ev_size = std::mem::size_of::<JsEvent>();
        loop {
            let n = unsafe {
                linux_ffi::read(
                    self.fd,
                    (&mut ev as *mut JsEvent).cast(),
                    ev_size,
                )
            };
            if n == ev_size as isize {
                self.apply_js_event(ev);
            } else if n < 0 {
                let err = std::io::Error::last_os_error();
                if err.kind() == std::io::ErrorKind::WouldBlock {
                    break;
                }
                // Device disconnected: close and allow hotplug rescan
                unsafe {
                    linux_ffi::close(self.fd);
                }
                self.fd = -1;
                self.device_name = None;
                self.device_path = None;
                self.axes_raw = [0.0; 16];
                self.buttons = [false; 32];
                break;
            } else {
                break;
            }
        }
    }
}

#[cfg(target_os = "linux")]
impl Drop for LinuxHidJoystick {
    fn drop(&mut self) {
        if self.fd >= 0 {
            unsafe {
                linux_ffi::close(self.fd);
            }
        }
    }
}

#[cfg(target_os = "linux")]
mod linux_ffi {
    pub const O_RDONLY: i32 = 0;
    pub const O_NONBLOCK: i32 = 0o4000;

    // Linux ioctl numbers from /usr/include/linux/joystick.h:
    // _IOR('j', 0x11, u8) = 0x80016a11
    pub const JSIOCGAXES: u64 = 0x8001_6a11;
    // _IOR('j', 0x12, u8) = 0x80016a12
    pub const JSIOCGBUTTONS: u64 = 0x8001_6a12;
    // _IOC(_IOC_READ, 'j', 0x13, 128) = 0x80806a13
    pub const JSIOCGNAME_128: u64 = 0x8080_6a13;

    unsafe extern "C" {
        pub fn open(path: *const i8, oflag: i32, ...) -> i32;
        pub fn read(fd: i32, buf: *mut core::ffi::c_void, count: usize) -> isize;
        pub fn close(fd: i32) -> i32;
        pub fn ioctl(fd: i32, request: u64, ...) -> i32;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn five_stage_t12_pipeline_deadzone_expo_invert_and_governor() {
        let cal = AxisCalibration {
            min: -0.90,
            center: 0.05,
            max: 0.95,
            invert: false,
        };

        // Stage 1: asymmetric centre maps exactly to 0.0
        assert_eq!(condition_axis(0.05, &cal, 0.06, 0.30, 1.0), 0.0);

        // Stage 3: inside 6% deadzone -> exact 0.0; just outside -> smooth ramp near 0.0
        let inside = condition_axis(0.05 + 0.05 * 0.90, &cal, 0.06, 0.30, 1.0);
        assert_eq!(inside, 0.0, "inside 6% deadzone must output 0.0");

        let just_outside = condition_axis(0.05 + 0.07 * 0.90, &cal, 0.06, 0.30, 1.0);
        assert!(
            just_outside > 0.0 && just_outside < 0.02,
            "just outside deadzone must start smoothly without jump, got {just_outside}"
        );

        // Stage 4: 30% cubic expo softens mid-stick (0.5 -> 0.7*0.5 + 0.3*0.125 = 0.3875) while keeping 1.0 at full lock
        let std_cal = AxisCalibration::standard(false);
        let mid_raw = 0.06 + 0.5 * (1.0 - 0.06); // rescales to exact 0.5 after deadzone
        let mid_expo = condition_axis(mid_raw, &std_cal, 0.06, 0.30, 1.0);
        assert!(
            (mid_expo - 0.3875).abs() < 1e-4,
            "expected 0.3875 at 50% post-deadzone with 30% expo, got {mid_expo}"
        );
        let full_lock = condition_axis(1.0, &std_cal, 0.06, 0.30, 1.0);
        assert!((full_lock - 1.0).abs() < 1e-5);

        // Stage 2 + 5: inversion and 45% governor cap
        let inv_cal = AxisCalibration::standard(true);
        let capped = condition_axis(1.0, &inv_cal, 0.06, 0.30, 0.45);
        assert!((capped - (-0.45)).abs() < 1e-5);
    }

    #[test]
    fn virtual_t12_js_event_decoding_and_conditioning() {
        assert_eq!(std::mem::size_of::<JsEvent>(), 8);

        let mut js = LinuxHidJoystick {
            #[cfg(target_os = "linux")]
            fd: -1,
            device_name: Some("RadioMaster T12 Virtual".to_string()),
            device_path: Some("/dev/input/js_virtual".to_string()),
            axes_raw: [0.0; 16],
            buttons: [false; 32],
            prev_buttons: [false; 32],
            axis_count: 0,
            button_count: 0,
            config: T12Config {
                throttle_axis: 2,
                steer_axis: 0,
                throttle_cal: AxisCalibration::standard(false),
                steer_cal: AxisCalibration::standard(false),
                ..Default::default()
            },
            rescan_cooldown: 1.0,
        };

        // Feed synthetic EdgeTX T12 events: full throttle on Ch3 (axis 2), half-right steer on Ch1 (axis 0)
        js.apply_js_event(JsEvent {
            time: 100,
            value: 32767,
            event_type: JS_EVENT_AXIS,
            number: 2,
        });
        js.apply_js_event(JsEvent {
            time: 100,
            value: 16384,
            event_type: JS_EVENT_AXIS,
            number: 0,
        });
        js.apply_js_event(JsEvent {
            time: 100,
            value: 1,
            event_type: JS_EVENT_BUTTON,
            number: 1,
        });

        let out = js.sample_conditioned(0.45);
        assert!(out.active_from_hid);
        assert!((out.throttle - 1.0).abs() < 1e-4);
        assert!(out.steer > 0.3 && out.steer < 0.45);
        assert!(out.reset_just_pressed);
    }
}
