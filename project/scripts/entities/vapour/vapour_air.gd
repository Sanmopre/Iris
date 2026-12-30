class_name VapourAir
extends RefCounted
## The air an aircraft flies through, and when it makes a cloud. Air that is sucked over a wing, spun in a vortex or stretched near the
## speed of sound expands and cools; where it gets colder than its dew point, its water becomes a cloud, which is gone again as soon
## as the pressure is back. So the vapour depends on the humidity, the height, the weight that the wing carries and the Mach number.

const GRAVITY := 9.80665
const AIR_GAS := 287.05
const SEA_LEVEL_PRESSURE := 101325.0
## The share of a wing's load that sucks at its upper side, less what the air is late in becoming a cloud.
const WING_SUCTION := 0.5
## How many times the squared load over the dynamic pressure the middle of a tip vortex is below the air around it: the tight ones
## of slender wings, and others.
const VORTEX_SLENDER := 1.0
const VORTEX_WIDE := 0.6
## The most that air cools beside a body near the speed of sound (K): from Mach 0.98 to 1.3.
const TRANSONIC_COOLING := 30.0

var temperature := 288.15 ## K
var pressure := SEA_LEVEL_PRESSURE ## Pa
var density := 1.225 ## kg/m3
var sound := 340.3 ## the speed of sound (m/s)
var spread := 7.6 ## how much the air must cool to reach its dew point (K)
var water := 7.7 ## in each cubic metre (g)


## The air at `height` (m above the sea), for the temperature (Celsius) and the relative humidity (0..1) told at the ground.
static func at(height: float, ground_celsius: float, humidity: float) -> VapourAir:
	var air := VapourAir.new()
	var h := clampf(height, -400.0, 25000.0)
	air.temperature = maxf(ground_celsius + 273.15 - 0.0065 * h, 216.65)
	air.pressure = SEA_LEVEL_PRESSURE * pow(1.0 - 0.0065 * minf(h, 11000.0) / 288.15, 5.2559) * exp(-maxf(h - 11000.0, 0.0) / 6342.0)
	air.density = air.pressure / (AIR_GAS * air.temperature)
	air.sound = sqrt(1.4 * AIR_GAS * air.temperature)
	var share := clampf(humidity, 0.02, 0.999)
	var celsius := air.temperature - 273.15
	# Magnus' formula: the dew point, and the pressure of the water vapour
	var g := log(share) + 17.62 * celsius / (243.12 + celsius)
	air.spread = maxf(celsius - 243.12 * g / (17.62 - g), 0.02)
	air.water = share * 611.2 * exp(17.62 * celsius / (243.12 + celsius)) / (461.5 * air.temperature) * 1000.0
	return air


## How much air cools whose pressure falls by `drop` (Pa).
func cooling(drop: float) -> float:
	return temperature * (1.0 - pow(maxf(1.0 - drop / pressure, 0.05), 0.2857))


## How much of a cloud air makes that cools by so many degrees: 0 none, 1 as thick as it gets.
func cloud(cooled: float) -> float:
	return smoothstep(spread, spread * 1.6 + 1.5, cooled)


## How white a cloud is for the water there is: thin in the cold and high up.
func whiteness() -> float:
	return clampf(sqrt(water / 7.0), 0.0, 1.0)


## Cooling over a wing that carries `load` (Pa: weight on each square metre, times the g).
func over_wing(load: float) -> float:
	return cooling(absf(load) * WING_SUCTION)


## Cooling in the middle of the vortices behind its tips at a speed (m/s): slow flight at a high angle makes strong ones too.
func in_vortex(load: float, speed: float, slender: bool) -> float:
	var push := 0.5 * density * speed * speed
	if push < 400.0:
		return 0.0
	return cooling(minf(load * load / push * (VORTEX_SLENDER if slender else VORTEX_WIDE), pressure * 0.6))


## Cooling beside an aircraft near the speed of sound.
static func near_sound(mach: float) -> float:
	return TRANSONIC_COOLING * smoothstep(0.9, 0.975, mach) * (1.0 - smoothstep(1.02, 1.12, mach))
