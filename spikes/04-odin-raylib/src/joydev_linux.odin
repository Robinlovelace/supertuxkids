#+build linux
package superkidskarts

import "core:fmt"
import "core:sys/posix"

shutdown_linux_joydev :: proc(jd: ^Linux_Joydev) {
	if jd.fd >= 0 {
		posix.close(posix.FD(jd.fd))
		jd.fd = -1
		jd.connected = false
	}
}

poll_linux_joydev :: proc(jd: ^Linux_Joydev, dt: f32) {
	jd.prev_buttons = jd.buttons

	if !jd.connected {
		jd.scan_timer -= dt
		if jd.scan_timer > 0 {
			return
		}
		jd.scan_timer = 1.0
		for idx in 0 ..< 4 {
			path := fmt.ctprintf("/dev/input/js%d", idx)
			fd := posix.open(path, {.NONBLOCK})
			if int(fd) >= 0 {
				jd.fd = int(fd)
				jd.connected = true
				jd.device_index = idx
				jd.axis_count = 0
				jd.axes = {}
				jd.buttons = {}
				break
			}
		}
		if !jd.connected {
			return
		}
	}

	// Drain all queued kernel js_event packets non-blocking
	ev: Js_Event
	for {
		n := posix.read(posix.FD(jd.fd), cast([^]byte)&ev, size_of(Js_Event))
		if n == size_of(Js_Event) {
			base_type := ev.type & ~JS_EVENT_INIT
			if base_type == JS_EVENT_AXIS && int(ev.number) < len(jd.axes) {
				jd.axes[ev.number] = t12_i16_to_raw(ev.value)
				if int(ev.number) + 1 > jd.axis_count {
					jd.axis_count = int(ev.number) + 1
				}
			} else if base_type == JS_EVENT_BUTTON && int(ev.number) < len(jd.buttons) {
				jd.buttons[ev.number] = ev.value != 0
			}
		} else if n < 0 {
			err := posix.errno()
			if err == .EAGAIN || err == .EWOULDBLOCK {
				break
			}
			// Device disconnected; re-enable hotplug scan
			posix.close(posix.FD(jd.fd))
			jd.fd = -1
			jd.connected = false
			jd.scan_timer = 0.5
			break
		} else {
			break
		}
	}
}
