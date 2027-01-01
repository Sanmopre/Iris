@tool
class_name CloudLayer
extends Resource
## A cloud layer of VolumetricClouds (its extra_layers): type, amount, base and top.
##
## Types: cumulus (heaped, the main layer's default look), stratocumulus (flat-based lumps and rolls), stratus
## (a grey sheet; with overcast, a uniform deck), cirrus (a thin ice layer drawn as a sheet at `base`) and cumulonimbus (a
## storm: in a WeatherArea one tower with its anvil in the middle, else storms here and there, more with the amount).
## Altocumulus (the mackerel sky: fields of small puffs in rows), altostratus (a grey veil: the sun as through ground glass),
## lenticular (smooth lenses that stand still in the lee of mountains, more with the amount; in a WeatherArea one in its middle),
## sea fog (lies over the sea from the water up to `top`, its edge reaches over the coast), and two more sheets of ice, drawn at
## `base` like cirrus: cirrocumulus (the finest ripples) and cirrostratus (a white veil with a halo).
## The amount sets the coverage to its usual value; coverage can then be fine-tuned.

enum Type { CUMULUS, STRATOCUMULUS, STRATUS, CIRRUS, CUMULONIMBUS, ALTOCUMULUS, ALTOSTRATUS, LENTICULAR, SEA_FOG, CIRROCUMULUS,
	CIRROSTRATUS }
## FEW 1-2 oktas, SCATTERED 3-4, BROKEN 5-7, OVERCAST 8 (METAR FEW / SCT / BKN / OVC).
enum Amount { FEW, SCATTERED, BROKEN, OVERCAST }

## Coverage of each amount on VolumetricClouds' coverage scale.
const AMOUNT_COVERAGE := [0.6, 0.72, 0.86, 1.0]
## The types that are a thin sheet at their base; one of them is drawn at a time.
const SHEETS := [Type.CIRRUS, Type.CIRROCUMULUS, Type.CIRROSTRATUS]

@export var type := Type.STRATOCUMULUS
## Sets coverage to the amount's usual value.
@export var amount := Amount.BROKEN:
	set(value):
		amount = value
		coverage = coverage_of(value)
## Coverage on VolumetricClouds' scale (0.6 few ... 1 overcast).
@export_range(0.0, 1.0) var coverage := 0.86
## Height of the cloud base and top (m above the ellipsoid). Sheets of ice: drawn at the base.
@export_range(-500.0, 20000.0, 10.0, "suffix:m") var base := 3000.0
@export_range(-500.0, 20000.0, 10.0, "suffix:m") var top := 4000.0
## Multiplier of the type's density (optical thickness).
@export_range(0.0, 4.0) var density := 1.0


static func coverage_of(value: Amount) -> float:
	return AMOUNT_COVERAGE[clampi(value, 0, AMOUNT_COVERAGE.size() - 1)]


static func is_sheet(layer_type: int) -> bool:
	return layer_type in SHEETS


static func make(layer_type: Type, layer_amount: Amount, layer_base: float, layer_top: float) -> CloudLayer:
	var layer := CloudLayer.new()
	layer.type = layer_type
	layer.amount = layer_amount
	layer.base = layer_base
	layer.top = layer_top
	return layer
