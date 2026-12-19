extends RefCounted
## v22: smoothness of a camera track, frame by frame (tools/check_cockpit_jitter.gd,
## check_net_coop.gd far). `rec` = [[t, planet (PackedFloat64Array), forward
## (Vector3)], ...] sampled once per rendered frame, t = sum of the frame deltas
## (the clock the engine interpolates with). For every frame the position is
## compared with a quadratic fitted through the 8 frames on each side (the frame
## itself left out): a smooth track, even an accelerating one, has residuals of
## a millimetre or less; a stall or a step shows as a residual of the size of
## the jump. Planet coordinates do not move at a floating-origin shift.


static func stats(rec: Array, spike_mm := 20.0) -> Dictionary:
	var n := rec.size()
	var worst := 0.0
	var sum := 0.0
	var count := 0
	var spikes := 0
	var worst_turn := 0.0
	for k in range(8, n - 8):
		var t0: float = rec[k][0]
		var s := PackedFloat64Array([0, 0, 0, 0, 0])
		var y := [PackedFloat64Array([0, 0, 0]), PackedFloat64Array([0, 0, 0]), PackedFloat64Array([0, 0, 0])]
		for j in range(k - 8, k + 9):
			if j == k:
				continue
			var dt: float = rec[j][0] - t0
			var power := 1.0
			for e in 5:
				s[e] += power
				power *= dt
			for axis in 3:
				var v: float = rec[j][1][axis] - rec[k][1][axis]
				y[axis][0] += v
				y[axis][1] += v * dt
				y[axis][2] += v * dt * dt
		var m := Basis(Vector3(s[0], s[1], s[2]), Vector3(s[1], s[2], s[3]), Vector3(s[2], s[3], s[4]))
		if absf(m.determinant()) < 1e-30:
			continue
		var inverse := m.inverse()
		var off := 0.0
		for axis in 3:
			var c: Vector3 = inverse * Vector3(y[axis][0], y[axis][1], y[axis][2])
			off += c.x * c.x
		var mm := sqrt(off) * 1000.0
		worst = maxf(worst, mm)
		sum += mm * mm
		count += 1
		if mm > spike_mm:
			spikes += 1
		# Turning: the forward vector against the straight blend of its neighbours.
		var span: float = rec[k + 1][0] - rec[k - 1][0]
		if span > 0.0:
			var w: float = (t0 - rec[k - 1][0]) / span
			var mid: Vector3 = (rec[k - 1][2] as Vector3).lerp(rec[k + 1][2], w).normalized()
			worst_turn = maxf(worst_turn, rad_to_deg((mid - (rec[k][2] as Vector3)).length()))
	return {"frames": n, "rms_mm": sqrt(sum / maxf(count, 1)), "worst_mm": worst, "spikes": spikes, "worst_deg": worst_turn}
