class_name OtterState
## One otter at one moment, as sent between players. The layout is described in
## the server project's PROTOCOL.md and must match its src/protocol.rs.

const SIZE := 45

## Sea time in seconds.
var time: float = 0.0
## Where on Earth, in degrees. Not a Vector2, which is only 32-bit.
var lat: float = 0.0
var lon: float = 0.0
## How fast it gets on there, in metres swum (world x, z).
var velocity: Vector2
var yaw: float = 0.0
## 0..1, see OtterModel.animate().
var effort: float = 0.0
var roll: float = 0.0
## The dive it is on, see Foraging.describe(). 0 = not diving or eating.
var dive: int = 0
var dive_search: int = 0
## Seconds since the dive began.
var dive_time: float = 0.0
## What its player is pressing, as (turn right, forward).
var steer: Vector2
## Holding paws: it came over and lies beside its partner, on the right or left.
var beside: bool = false
var on_right: bool = false
## Kelp, see KelpWrap.describe(): 0 none, 1 diving for it or wrapped, 2
## unwinding. Its time goes where the dive's does, as one never comes with the other.
var kelp: int = 0
var kelp_time: float = 0.0


func write(to: StreamPeerBuffer) -> void:
	for value: float in [time, lat, lon]:
		to.put_double(value)
	for value: float in [yaw, velocity.x, velocity.y]:
		to.put_float(value)
	to.put_u8(roundi(clampf(effort, 0.0, 1.0) * 255.0))
	to.put_u8(roundi(clampf(roll, 0.0, 1.0) * 255.0))
	to.put_u8(dive)
	to.put_u8(dive_search)
	to.put_u16(mini(roundi((dive_time if dive != 0 else kelp_time) * 100.0), 65535))
	to.put_8(roundi(clampf(steer.x, -1.0, 1.0) * 100.0))
	to.put_8(roundi(clampf(steer.y, -1.0, 1.0) * 100.0))
	to.put_u8(int(beside) | int(on_right) << 1 | (kelp & 3) << 2)


static func read(from: StreamPeerBuffer) -> OtterState:
	var state := OtterState.new()
	state.time = from.get_double()
	state.lat = from.get_double()
	state.lon = from.get_double()
	state.yaw = from.get_float()
	state.velocity = Vector2(from.get_float(), from.get_float())
	state.effort = from.get_u8() / 255.0
	state.roll = from.get_u8() / 255.0
	state.dive = from.get_u8()
	state.dive_search = from.get_u8()
	state.dive_time = from.get_u16() / 100.0
	state.kelp_time = state.dive_time
	state.steer = Vector2(from.get_8(), from.get_8()) / 100.0
	var paws := from.get_u8()
	state.beside = paws & 1 != 0
	state.on_right = paws & 2 != 0
	state.kelp = paws >> 2 & 3
	return state
