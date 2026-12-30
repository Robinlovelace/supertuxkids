#+build !linux
package superkidskarts

shutdown_linux_joydev :: proc(jd: ^Linux_Joydev) {}
poll_linux_joydev :: proc(jd: ^Linux_Joydev, dt: f32) {}
