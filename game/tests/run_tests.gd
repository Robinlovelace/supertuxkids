extends SceneTree

## Unified master test runner for SuperKidsKarts.
## Runs all 4 automated headless test suites in isolated Godot sub-processes:
##   1. res://tests/test_sim.gd          (Pure simulation engine)
##   2. res://tests/test_input.gd        (T12 USB-HID input, CalibrationWizard, SoundSynth)
##   3. res://tests/test_lessons_net.gd  (6 RC Driving School lessons & LAN multiplayer)
##   4. res://tests/test_integration.gd  (Full AppMain integration & orphan/leak check)
##
## Usage:
##   $GODOT_BIN --headless --path game --script res://tests/run_tests.gd

const SUITES: Array[Dictionary] = [
	{"name": "Simulation Engine", "script": "res://tests/test_sim.gd"},
	{"name": "Input & Procedural Audio", "script": "res://tests/test_input.gd"},
	{"name": "Lessons & LAN Multiplayer", "script": "res://tests/test_lessons_net.gd"},
	{"name": "Full AppMain Integration", "script": "res://tests/test_integration.gd"},
]


func _init() -> void:
	var overall_start_usec: int = Time.get_ticks_usec()
	var godot_bin: String = OS.get_executable_path()
	var project_dir: String = ProjectSettings.globalize_path("res://")

	print("====================================================================")
	print("  SuperKidsKarts Unified Automated Test Suite (4 Suites)")
	print("====================================================================")

	var total_passed: int = 0
	var total_failed: int = 0
	var suites_failed: int = 0
	var summary_rows: Array[String] = []

	for suite: Dictionary in SUITES:
		var s_name: String = String(suite["name"])
		var s_script: String = String(suite["script"])
		print("\n>>> Running [%s] (%s)..." % [s_name, s_script])

		var t0: int = Time.get_ticks_usec()
		var output: Array = []
		var args := PackedStringArray([
			"--headless",
			"--path",
			project_dir,
			"--script",
			s_script,
		])
		var exit_code: int = OS.execute(godot_bin, args, output, true)
		var dur_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0

		var combined: String = ""
		for chunk: Variant in output:
			combined += String(chunk)

		var parsed: Vector2i = _parse_summary_counts(combined)
		var p_cnt: int = parsed.x
		var f_cnt: int = parsed.y
		var suite_ok: bool = (exit_code == 0 and f_cnt == 0 and p_cnt > 0)

		if not suite_ok:
			suites_failed += 1
			# Print full suite output on failure for rapid debugging
			print(combined)
		else:
			print("  OK: %d passed, %d failed (%.0f ms)" % [p_cnt, f_cnt, dur_ms])

		total_passed += p_cnt
		total_failed += f_cnt
		if not suite_ok and f_cnt == 0:
			total_failed += 1

		var status_tag: String = "PASS" if suite_ok else "FAIL (exit=%d)" % exit_code
		summary_rows.append("  %-28s : %3d passed, %2d failed  [%s] (%.0f ms)" % [
			s_name, p_cnt, f_cnt, status_tag, dur_ms
		])

	var total_ms: float = float(Time.get_ticks_usec() - overall_start_usec) / 1000.0
	print("\n====================================================================")
	print("  Unified Test Summary")
	print("--------------------------------------------------------------------")
	for row: String in summary_rows:
		print(row)
	print("--------------------------------------------------------------------")
	print("  TOTAL: %d passed, %d failed across %d suites (%.0f ms)" % [
		total_passed, total_failed, SUITES.size(), total_ms
	])
	print("====================================================================")

	quit(0 if (suites_failed == 0 and total_failed == 0) else 1)


static func _parse_summary_counts(text: String) -> Vector2i:
	var re := RegEx.new()
	re.compile("Summary:\\s*(\\d+)\\s*passed,\\s*(\\d+)\\s*failed")
	var matches: Array[RegExMatch] = re.search_all(text)
	if matches.is_empty():
		return Vector2i(0, 0)
	var last_m: RegExMatch = matches[matches.size() - 1]
	return Vector2i(int(last_m.get_string(1)), int(last_m.get_string(2)))
