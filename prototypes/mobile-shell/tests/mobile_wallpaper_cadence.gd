# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Simulated frame deltas and actual ShaderMaterial uniform readback.
## This does not measure render submissions, phone power or visual smoothness.
const Wallpaper = preload("res://scripts/dynamic_wallpaper.gd")
const INTERVAL := 1.0 / 15.0
const EPS := 0.00001
var checks: Array = []
var failures := 0
var observations: Array = []

func _initialize() -> void:
    run.call_deferred()

func check(name: String, passed: bool) -> void:
    checks.append({"name": name, "passed": passed})
    if not passed: failures += 1

func uniform_time(wallpaper: Variant) -> float:
    var value: Variant = wallpaper.material.get_shader_parameter("uTime")
    return float(value) if value is float or value is int else 0.0

func near(a: float, b: float) -> bool:
    return is_finite(a) and is_finite(b) and absf(a - b) <= EPS

func test_rate(hz: int) -> void:
    var wallpaper := Wallpaper.new()
    check("master_loaded_%d" % hz, wallpaper.loaded)
    var last := uniform_time(wallpaper)
    var samples := 0
    var continuous := true
    var bounded_lag := true
    for frame in range(hz * 4):
        wallpaper.advance(1.0 / hz, true, false, INTERVAL)
        var current := uniform_time(wallpaper)
        if current != last: samples += 1
        last = current
        continuous = continuous and near(wallpaper.time, float(frame + 1) / hz * Wallpaper.SPEED)
        bounded_lag = bounded_lag and current <= wallpaper.time + EPS and wallpaper.time - current <= INTERVAL * Wallpaper.SPEED + EPS
    check("continuous_clock_%d" % hz, continuous)
    check("fifteen_uniform_updates_per_second_%d" % hz, absi(samples - 60) <= 1)
    check("sampled_uniform_follows_clock_%d" % hz, bounded_lag and near(last, wallpaper.time))
    observations.append({"input_hz": hz, "duration_seconds": 4, "uniform_changes": samples,
        "clock_seconds": wallpaper.time, "last_uniform_seconds": last})
    # An active frame must immediately flush a partial idle interval.
    wallpaper.advance(1.0 / hz, true, false, INTERVAL)
    var before := wallpaper.time
    var active_samples := 0
    last = uniform_time(wallpaper)
    for frame in range(10):
        wallpaper.advance(1.0 / hz, true, false)
        var current := uniform_time(wallpaper)
        if current != last and near(current, wallpaper.time): active_samples += 1
        last = current
    check("active_resumes_every_frame_%d" % hz, active_samples == 10 and near(wallpaper.time, before + 10.0 / hz * Wallpaper.SPEED))

func test_suspension(foreground: bool, reduce_motion: bool, label: String) -> void:
    var wallpaper := Wallpaper.new()
    wallpaper.advance(.05, true, false, INTERVAL)
    var before := wallpaper.time
    var previous_uniform := uniform_time(wallpaper)
    for frame in range(90): wallpaper.advance(1.0, foreground, reduce_motion, INTERVAL)
    check(label + "_holds_clock_and_uniform", near(wallpaper.time, before) and uniform_time(wallpaper) == previous_uniform)
    wallpaper.advance(.01, true, false, INTERVAL)
    check(label + "_resumes_without_old_partial_interval", near(wallpaper.time, before + .01 * Wallpaper.SPEED) and uniform_time(wallpaper) == previous_uniform)
    wallpaper.advance(.06, true, false, INTERVAL)
    check(label + "_resumes_current_time_without_catchup", near(wallpaper.time, before + .07 * Wallpaper.SPEED) and near(uniform_time(wallpaper), wallpaper.time))

func test_delta_boundaries() -> void:
    var wallpaper := Wallpaper.new()
    wallpaper.advance(.02, true, false)
    var before := wallpaper.time
    var previous_uniform := uniform_time(wallpaper)
    for delta in [0.0, -1.0, NAN, INF]: wallpaper.advance(delta, true, false, INTERVAL)
    check("invalid_delta_is_inert", wallpaper.time == before and uniform_time(wallpaper) == previous_uniform)
    wallpaper.advance(10.0, true, false, INTERVAL)
    check("long_frame_keeps_existing_clock_clamp", near(wallpaper.time, before + .1 * Wallpaper.SPEED) and near(uniform_time(wallpaper), wallpaper.time))
    for interval in [NAN, INF, -1.0, 0.0]:
        previous_uniform = uniform_time(wallpaper)
        wallpaper.advance(.01, true, false, interval)
        check("invalid_or_zero_interval_uses_active_sampling_%d" % checks.size(), uniform_time(wallpaper) != previous_uniform and near(uniform_time(wallpaper), wallpaper.time))

func run() -> void:
    for hz in [30, 60, 120, 240]: test_rate(hz)
    test_suspension(false, false, "background")
    test_suspension(true, true, "reduced_motion")
    test_delta_boundaries()
    print("MOBILE_WALLPAPER_CADENCE " + JSON.stringify({"suite": "mobile_wallpaper_cadence",
        "passed": failures == 0, "checks": checks, "failures": failures, "observations": observations,
        "uniform_readback": true, "physical_device_acceptance": false, "power_measured": false}))
    quit(0 if failures == 0 else 1)
