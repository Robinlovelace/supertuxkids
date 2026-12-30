class_name PowerupSystem
extends RefCounted

## Kid-friendly power-up system:
##   - Gift-star pickup pads with 4.0 s respawn
##   - Rank-weighted item rolls matching docs/GAME_DESIGN.md
##   - Turbo Star (+35% speed, 2.5 s)
##   - Bubble Shield (6.0 s, blocks Confetti Slow & gently bounces rivals)
##   - Confetti Slow (drops 8.0 s party confetti patch slowing karts to 65% for 2.0 s)
##   - Friendly Magnet (3.0 s, +15% catch-up tug toward racer ahead & star attraction)
##   - Boost chevron pads (+25% speed, 1.0 s)
##
## 100% pure RefCounted GDScript with deterministic seeded RNG.


class ItemPadState:
	extends RefCounted
	var pad_id: int = 0
	var home_pos: Vector2 = Vector2.ZERO
	var pos: Vector2 = Vector2.ZERO
	var active: bool = true
	var respawn_timer: float = 0.0

	func reset() -> void:
		pos = home_pos
		active = true
		respawn_timer = 0.0


class ConfettiPatchState:
	extends RefCounted
	var patch_id: int = 0
	var owner_kart_id: int = -1
	var pos: Vector2 = Vector2.ZERO
	var radius: float = SimConstants.CONFETTI_PATCH_RADIUS
	var remaining_time: float = SimConstants.CONFETTI_PATCH_DURATION
	var grace_timer: float = SimConstants.CONFETTI_PATCH_GRACE


class GoldCoinState:
	extends RefCounted
	var coin_id: int = 0
	var home_pos: Vector2 = Vector2.ZERO
	var pos: Vector2 = Vector2.ZERO
	var active: bool = true
	var respawn_timer: float = 0.0

	func reset() -> void:
		pos = home_pos
		active = true
		respawn_timer = 0.0


var enabled: bool = true
var boost_pads_enabled: bool = true
var coins_enabled: bool = true
var allowed_powerups: Array[SimConstants.PowerupType] = []
var item_pads: Array[ItemPadState] = []
var gold_coins: Array[GoldCoinState] = []
var confetti_patches: Array[ConfettiPatchState] = []
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _next_patch_id: int = 1
var _seed_value: int = 421337


func _init() -> void:
	rng.seed = _seed_value


func set_seed(seed_val: int) -> void:
	_seed_value = seed_val
	rng.seed = _seed_value


func set_allowed_powerups(types: Array[SimConstants.PowerupType]) -> void:
	allowed_powerups = types.duplicate()


func setup_from_track(track: TrackData) -> void:
	allowed_powerups.clear()
	item_pads.clear()
	gold_coins.clear()
	confetti_patches.clear()
	_next_patch_id = 1
	rng.seed = _seed_value
	if track == null:
		return
	for pad: TrackData.PadDef in track.get_item_pads():
		var st := ItemPadState.new()
		st.pad_id = pad.id
		st.home_pos = pad.pos
		st.pos = pad.pos
		st.active = true
		st.respawn_timer = 0.0
		item_pads.append(st)

	# Place plenty of shiny spinning Gold Coins along the track for Big Wheels upgrades!
	var n_coins: int = SimConstants.COIN_COUNT_PER_TRACK
	var lat_wave: float = minf(track.road_half_width * 0.42, 1.35)
	for i: int in range(n_coins):
		var prog: float = fposmod(0.06 + (float(i) / float(n_coins)) * 0.90, 1.0)
		var samp: TrackData.SplineSample = track.sample_at_progress(prog)
		var lat_off: float = sin(float(i) * 1.15) * lat_wave
		var cpos: Vector2 = samp.pos + samp.normal_left * lat_off
		var coin := GoldCoinState.new()
		coin.coin_id = i
		coin.home_pos = cpos
		coin.pos = cpos
		coin.active = true
		coin.respawn_timer = 0.0
		gold_coins.append(coin)


func reset() -> void:
	confetti_patches.clear()
	_next_patch_id = 1
	rng.seed = _seed_value
	for pad: ItemPadState in item_pads:
		pad.reset()
	for coin: GoldCoinState in gold_coins:
		coin.reset()


## Authoritative rank-weighted item probability table from docs/GAME_DESIGN.md:
##   1st place:  Bubble Shield 60%, Confetti Slow 30%, Turbo Star 10%
##   Middle:     Turbo Star 35%, Bubble Shield 30%, Confetti Slow 20%, Friendly Magnet 15%
##   Last place: Turbo Star 55%, Friendly Magnet 30%, Bubble Shield 15%
static func get_rank_weights(rank: int, total_karts: int) -> Dictionary:
	if total_karts <= 1:
		return {
			SimConstants.PowerupType.TURBO_STAR: 0.35,
			SimConstants.PowerupType.BUBBLE_SHIELD: 0.30,
			SimConstants.PowerupType.CONFETTI_SLOW: 0.20,
			SimConstants.PowerupType.FRIENDLY_MAGNET: 0.15,
		}
	if rank <= 1:
		return {
			SimConstants.PowerupType.BUBBLE_SHIELD: 0.60,
			SimConstants.PowerupType.CONFETTI_SLOW: 0.30,
			SimConstants.PowerupType.TURBO_STAR: 0.10,
		}
	if rank >= total_karts:
		return {
			SimConstants.PowerupType.TURBO_STAR: 0.55,
			SimConstants.PowerupType.FRIENDLY_MAGNET: 0.30,
			SimConstants.PowerupType.BUBBLE_SHIELD: 0.15,
		}
	return {
		SimConstants.PowerupType.TURBO_STAR: 0.35,
		SimConstants.PowerupType.BUBBLE_SHIELD: 0.30,
		SimConstants.PowerupType.CONFETTI_SLOW: 0.20,
		SimConstants.PowerupType.FRIENDLY_MAGNET: 0.15,
	}


func roll_powerup_for_rank(rank: int, total_karts: int) -> SimConstants.PowerupType:
	var weights: Dictionary = get_rank_weights(rank, total_karts)
	var filtered_keys: Array[SimConstants.PowerupType] = []
	var filtered_weights: Array[float] = []
	var weight_sum: float = 0.0

	var all_types: Array[SimConstants.PowerupType] = [
		SimConstants.PowerupType.TURBO_STAR,
		SimConstants.PowerupType.BUBBLE_SHIELD,
		SimConstants.PowerupType.CONFETTI_SLOW,
		SimConstants.PowerupType.FRIENDLY_MAGNET,
	]
	for ptype: SimConstants.PowerupType in all_types:
		if not allowed_powerups.is_empty() and not allowed_powerups.has(ptype):
			continue
		var w: float = float(weights.get(ptype, 0.0))
		if w > 0.0:
			filtered_keys.append(ptype)
			filtered_weights.append(w)
			weight_sum += w

	# Fallback if allowed_powerups excluded every weighted item for this rank
	if filtered_keys.is_empty():
		if not allowed_powerups.is_empty():
			return allowed_powerups[rng.randi_range(0, allowed_powerups.size() - 1)]
		return SimConstants.PowerupType.TURBO_STAR

	var roll: float = rng.randf() * weight_sum
	var accum: float = 0.0
	for i: int in range(filtered_keys.size()):
		accum += filtered_weights[i]
		if roll <= accum or i == filtered_keys.size() - 1:
			return filtered_keys[i]
	return filtered_keys[0]


func activate_powerup(
	kart: KartPhysics.KartState,
	all_karts: Array[KartPhysics.KartState],
	sim_tick: int,
	events: Array[Dictionary]
) -> bool:
	if kart.held_powerup == SimConstants.PowerupType.NONE:
		return false

	var used: SimConstants.PowerupType = kart.held_powerup
	kart.held_powerup = SimConstants.PowerupType.NONE

	match used:
		SimConstants.PowerupType.TURBO_STAR:
			kart.turbo_timer = SimConstants.TURBO_DURATION
			events.append({
				"tick": sim_tick,
				"kind": "turbo_whoosh",
				"kart_id": kart.kart_id,
				"pos": kart.pos,
				"vfx": "turbo_activate",
				"extra": {"powerup": int(used)},
			})
		SimConstants.PowerupType.BUBBLE_SHIELD:
			kart.bubble_timer = SimConstants.BUBBLE_DURATION
			kart.confetti_slow_timer = 0.0
			events.append({
				"tick": sim_tick,
				"kind": "bubble_pop",
				"kart_id": kart.kart_id,
				"pos": kart.pos,
				"vfx": "bubble_activate",
				"extra": {"powerup": int(used)},
			})
		SimConstants.PowerupType.CONFETTI_SLOW:
			var patch := ConfettiPatchState.new()
			patch.patch_id = _next_patch_id
			_next_patch_id += 1
			patch.owner_kart_id = kart.kart_id
			patch.pos = kart.pos - kart.forward_2d() * 1.9
			patch.radius = SimConstants.CONFETTI_PATCH_RADIUS
			patch.remaining_time = SimConstants.CONFETTI_PATCH_DURATION
			patch.grace_timer = SimConstants.CONFETTI_PATCH_GRACE
			confetti_patches.append(patch)
			events.append({
				"tick": sim_tick,
				"kind": "confetti_pop",
				"kart_id": kart.kart_id,
				"pos": patch.pos,
				"vfx": "confetti_drop",
				"extra": {"powerup": int(used), "patch_id": patch.patch_id},
			})
		SimConstants.PowerupType.FRIENDLY_MAGNET:
			kart.magnet_timer = SimConstants.MAGNET_DURATION
			kart.magnet_target_id = _find_racer_ahead(kart, all_karts)
			events.append({
				"tick": sim_tick,
				"kind": "magnet_hum",
				"kart_id": kart.kart_id,
				"pos": kart.pos,
				"vfx": "magnet_arc",
				"extra": {"powerup": int(used), "target_kart_id": kart.magnet_target_id},
			})
	return true


func step(
	karts: Array[KartPhysics.KartState],
	track: TrackData,
	dt: float,
	sim_tick: int,
	events: Array[Dictionary]
) -> void:
	# 1. Tick active timers on all karts
	for kart: KartPhysics.KartState in karts:
		if kart.turbo_timer > 0.0:
			kart.turbo_timer = maxf(0.0, kart.turbo_timer - dt)
		if kart.bubble_timer > 0.0:
			kart.bubble_timer = maxf(0.0, kart.bubble_timer - dt)
		if kart.confetti_slow_timer > 0.0:
			kart.confetti_slow_timer = maxf(0.0, kart.confetti_slow_timer - dt)
		if kart.boost_pad_timer > 0.0:
			kart.boost_pad_timer = maxf(0.0, kart.boost_pad_timer - dt)
		if kart.magnet_timer > 0.0:
			kart.magnet_timer = maxf(0.0, kart.magnet_timer - dt)
			if kart.magnet_timer <= 0.0:
				kart.magnet_target_id = -1
			else:
				kart.magnet_target_id = _find_racer_ahead(kart, karts)

	# 2. Update gift-star item pad respawns and gentle magnet star attraction
	for pad: ItemPadState in item_pads:
		if not pad.active:
			pad.respawn_timer -= dt
			if pad.respawn_timer <= 0.0:
				pad.reset()
		else:
			# Pull active star slightly toward any nearby kart using Friendly Magnet
			var pulled: bool = false
			for kart: KartPhysics.KartState in karts:
				if kart.magnet_timer > 0.0 and kart.held_powerup == SimConstants.PowerupType.NONE:
					var d: float = pad.pos.distance_to(kart.pos)
					if d <= SimConstants.MAGNET_PULL_RADIUS and d > 0.05:
						var pull_dir: Vector2 = (kart.pos - pad.pos) / d
						pad.pos += pull_dir * minf(SimConstants.MAGNET_STAR_PULL_SPEED * dt, d)
						pulled = true
						break
			if not pulled and pad.pos.distance_squared_to(pad.home_pos) > 0.0001:
				pad.pos = pad.pos.move_toward(pad.home_pos, 4.0 * dt)

	# 3. Gift-star pickups (when powerups enabled)
	if enabled:
		var total_karts: int = karts.size()
		for kart: KartPhysics.KartState in karts:
			if kart.held_powerup != SimConstants.PowerupType.NONE:
				continue
			for pad: ItemPadState in item_pads:
				if not pad.active:
					continue
				if kart.pos.distance_to(pad.pos) <= SimConstants.ITEM_PICKUP_RADIUS:
					kart.held_powerup = roll_powerup_for_rank(kart.rank, total_karts)
					pad.active = false
					pad.respawn_timer = SimConstants.ITEM_PAD_RESPAWN_TIME
					pad.pos = pad.home_pos
					events.append({
						"tick": sim_tick,
						"kind": "star_collect",
						"kart_id": kart.kart_id,
						"pos": pad.home_pos,
						"vfx": "star_pickup",
						"extra": {"powerup": int(kart.held_powerup), "pad_id": pad.pad_id},
					})
					break

	# 3b. Gold Coin pickups -> progressive wheel growth & Big Wheels / Mega Wheels upgrades!
	# Only human/remote players collect gold coins so AI rivals never steal Kit's coins.
	if coins_enabled and not gold_coins.is_empty():
		for coin: GoldCoinState in gold_coins:
			if not coin.active:
				coin.respawn_timer -= dt
				if coin.respawn_timer <= 0.0:
					coin.reset()
				continue
			# Gentle magnet pull toward nearby human karts
			var coin_pulled: bool = false
			for kart: KartPhysics.KartState in karts:
				if SimConstants.is_player_controlled(kart.control_type) and kart.magnet_timer > 0.0:
					var cd: float = coin.pos.distance_to(kart.pos)
					if cd <= SimConstants.MAGNET_PULL_RADIUS and cd > 0.05:
						coin.pos += ((kart.pos - coin.pos) / cd) * minf(SimConstants.MAGNET_STAR_PULL_SPEED * dt, cd)
						coin_pulled = true
						break
			if not coin_pulled and coin.pos.distance_squared_to(coin.home_pos) > 0.0001:
				coin.pos = coin.pos.move_toward(coin.home_pos, 4.0 * dt)

		for kart: KartPhysics.KartState in karts:
			if not SimConstants.is_player_controlled(kart.control_type):
				continue
			for coin: GoldCoinState in gold_coins:
				if not coin.active:
					continue
				if kart.pos.distance_to(coin.pos) <= SimConstants.COIN_PICKUP_RADIUS:
					var prev_tier: int = kart.get_big_wheels_tier()
					kart.coins += 1
					kart.recompute_wheel_scale()
					var new_tier: int = kart.get_big_wheels_tier()
					coin.active = false
					coin.respawn_timer = SimConstants.COIN_RESPAWN_TIME
					coin.pos = coin.home_pos
					events.append({
						"tick": sim_tick,
						"kind": "star_collect",
						"kart_id": kart.kart_id,
						"pos": coin.home_pos,
						"vfx": "coin_pickup",
						"extra": {"coin_id": coin.coin_id, "coins": kart.coins, "wheel_scale": kart.wheel_scale},
					})
					if new_tier > prev_tier:
						events.append({
							"tick": sim_tick,
							"kind": "lesson_complete" if new_tier >= 2 else "lap_fanfare",
							"kart_id": kart.kart_id,
							"pos": kart.pos,
							"vfx": "big_wheels_unlock",
							"extra": {"tier": new_tier, "coins": kart.coins, "wheel_scale": kart.wheel_scale},
						})
					break

	# 4. Boost chevron pads (+25% speed for 1.0 s)
	if boost_pads_enabled and track != null:
		var boost_pads: Array[TrackData.PadDef] = track.get_boost_pads()
		for kart: KartPhysics.KartState in karts:
			for bpad: TrackData.PadDef in boost_pads:
				if kart.pos.distance_to(bpad.pos) <= bpad.radius:
					var fresh_boost: bool = kart.boost_pad_timer < 0.70
					kart.boost_pad_timer = SimConstants.BOOST_PAD_DURATION
					if fresh_boost:
						events.append({
							"tick": sim_tick,
							"kind": "turbo_whoosh",
							"kart_id": kart.kart_id,
							"pos": bpad.pos,
							"vfx": "boost_pad",
							"extra": {"pad_id": bpad.id},
						})
					break

	# 5. Confetti Slow patches (8.0 s lifetime, slows to 65% for 2.0 s, blocked by Bubble Shield)
	var kept_patches: Array[ConfettiPatchState] = []
	for patch: ConfettiPatchState in confetti_patches:
		patch.remaining_time -= dt
		if patch.grace_timer > 0.0:
			patch.grace_timer = maxf(0.0, patch.grace_timer - dt)
		if patch.remaining_time <= 0.0:
			continue

		var consumed: bool = false
		for kart: KartPhysics.KartState in karts:
			if kart.kart_id == patch.owner_kart_id and patch.grace_timer > 0.0:
				continue
			if kart.pos.distance_to(patch.pos) <= patch.radius:
				if kart.has_bubble_shield():
					events.append({
						"tick": sim_tick,
						"kind": "bubble_pop",
						"kart_id": kart.kart_id,
						"pos": patch.pos,
						"vfx": "bubble_block",
						"extra": {"patch_id": patch.patch_id},
					})
				else:
					kart.confetti_slow_timer = SimConstants.CONFETTI_SLOW_DURATION
					events.append({
						"tick": sim_tick,
						"kind": "confetti_pop",
						"kart_id": kart.kart_id,
						"pos": patch.pos,
						"vfx": "confetti_shower",
						"extra": {"patch_id": patch.patch_id},
					})
				consumed = true
				break

		if not consumed:
			kept_patches.append(patch)

	confetti_patches = kept_patches


static func _find_racer_ahead(
	kart: KartPhysics.KartState,
	all_karts: Array[KartPhysics.KartState]
) -> int:
	var best_id: int = -1
	var best_gap: float = INF
	for other: KartPhysics.KartState in all_karts:
		if other.kart_id == kart.kart_id:
			continue
		var gap: float = other.total_race_progress - kart.total_race_progress
		if gap > 0.0 and gap < best_gap:
			best_gap = gap
			best_id = other.kart_id
	return best_id
