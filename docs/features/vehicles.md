# Cars, vans, lorries and buses

Iris comes with 37 road vehicles: everyday cars, vans, lorries, city buses, a taxi, two police cars, an ambulance and a refuse truck. A host moves
them with `rpr.GroundVehicle` objects on `ig.result`. It publishes where the vehicle is and which lamps are on; Iris does the rest.

The models are free (MPL-2.0 and CC BY 4.0). Their authors are named in
[`project/models/CREDITS.md`](https://github.com/Sanmopre/Iris/blob/main/project/models/CREDITS.md). Whoever shows or passes on Iris with them must
keep these credits.

## What Iris does by itself

| Part | How |
|---|---|
| Wheels | Turn with the distance driven, forwards and backwards, and steer into the curve that is driven. The steering wheel turns with them |
| Ground | Every wheel is put on the ground that is drawn, if the host's height is not more than about 2.5 m off. The car follows kerbs and slopes |
| Body | Dives when braking, squats when accelerating, leans in curves, and settles on its springs |
| Brake lamps | Also light up when the vehicle slows down |
| Reversing lamps | On while it goes backwards |
| Braking to a stop | A braking vehicle stops between two updates of the host, instead of rolling backwards |
| Colour and number plate | Chosen from the object's name: the same on every computer and in every run |

So the smallest useful host publishes `entityType` and `spatial`, with velocity and acceleration in it for smooth movement between updates.

## What the host switches

| Attribute of `rpr.GroundVehicle` | What it does |
|---|---|
| `headLightsOn` | Dipped beam, with tail, position and plate lamps |
| `spotLightsOn` | Main beam |
| `tailLightsOn` | Tail and position lamps alone |
| `runningLightsOn` | Daytime running lamps |
| `brakeLightsOn` | Brake lamps |
| `formationLightsOn` | Fog lamps |
| `interiorLightsOn` | Light in the cabin (also on while a door is open) |
| `antiCollisionLightsOn` | Blue lights of police cars and the ambulance |
| `hatchState` | Open: the driver's door |
| `rampDeployed` | The boot or the rear doors |
| `damageState` | `moderateDamage`: scorched. `destroyed`: burnt out, on flat tyres |
| `marking` | The number plate, if it is one ("1234 BCD") |

RPR has no attribute for indicators and single doors. They are parts in `articulatedParametersArray`, with the metric `Position`:

| Part (`articulatedPartsType`) | Value |
|---|---|
| `OtherFixedPositionParts` (3552) | Indicators: -1 left, 1 right, 2 both (hazard lights), 0 off |
| `OtherExtendableParts` (2144) | Open doors, added up: 1 front left, 2 front right, 4 rear left, 8 rear right, 16 boot, 32 bonnet |

## Which vehicle is shown

The DIS type (`entityType`) decides, through `entity_mappings.yaml`. The numbers are those of SISO-REF-010, country 0:

| DIS type | Vehicles |
|---|---|
| `1:1:0:81:0:0:0` | Any car, in the mix of an ordinary street |
| `1:1:0:81:20:0:0`, `...:30`, `...:40`, `...:50`, `...:60`, `...:70`, `...:90`, `...:110` | Coupé, small car, saloon, hatchback, estate, minivan, sports car, SUV |
| `1:1:0:82:0:0:0`, `1:1:0:82:18:0:0` | Bus, articulated bus |
| `1:1:0:83:0:0:0` | Lorry, vans and light lorries by subcategory |
| `1:1:0:84:1:0:0` | Ambulance |
| `1:1:0:85:0:0:0` | Tractor of an articulated lorry (without the trailer) |
| `1:1:0:93:1:0:0`, `...:2`, `...:5` | Ambulance, police car, taxi |

Where a type stands for several models, the object's name picks one. `project/models/sets.yaml` names these groups.

To choose the exact model, use the *specific* field of a car with subcategory 0:

| DIS type | Vehicle | Model |
|---|---|---|
| `1:1:0:81:0:1:0` | Toyota Corolla | `toyota_corolla_2014` |
| `1:1:0:81:0:2:0` | Generic Sedan | `generic_sedan_1994` |
| `1:1:0:81:0:3:0` | Generic Sport Sedan | `generic_sedan_1999` |
| `1:1:0:81:0:4:0` | Generic American Sport Sedan | `generic_sedan_2003` |
| `1:1:0:81:0:5:0` | Tesla Model 3 | `tesla_model3_2017` |
| `1:1:0:81:0:6:0` | Generic Shooting Brake | `generic_hatchback_2007` |
| `1:1:0:81:0:7:0` | Generic Hatchback | `generic_hatchback_2011` |
| `1:1:0:81:0:8:0` | Generic Compact Car | `generic_compact_2007` |
| `1:1:0:81:0:9:0` | Mini Countryman | `mini_countryman_2017` |
| `1:1:0:81:0:10:0` | Volvo EX30 | `volvo_ex30_2024` |
| `1:1:0:81:0:11:0` | Hyundai Ioniq 5 | `hyundai_ioniq_5_2022` |
| `1:1:0:81:0:12:0` | Volvo V60 Polestar | `volvo_v60_polestar_2013` |
| `1:1:0:81:0:13:0` | Hyundai Tucson | `hyundai_tucson_2015` |
| `1:1:0:81:0:14:0` | Dacia Duster | `dacia_duster_2010` |
| `1:1:0:81:0:15:0` | Audi Q7 | `audi_q7_2015` |
| `1:1:0:81:0:16:0` | BMW X4 | `bmw_x4_2014` |
| `1:1:0:81:0:17:0` | Mercedes-Benz G-Class | `mercedes_g_class_2008` |
| `1:1:0:81:0:18:0` | Generic Off-Road SUV | `generic_suv_1965` |
| `1:1:0:81:0:19:0` | Mitsubishi Delica | `mitsubishi_delica_1986` |
| `1:1:0:81:0:20:0` | Honda Prelude | `honda_prelude_1983` |
| `1:1:0:81:0:21:0` | Audi TT Roadster | `audi_tt_2014_roadster` |
| `1:1:0:81:0:22:0` | Nissan 350Z | `nissan_350z_2003` |
| `1:1:0:81:0:23:0` | Mercedes SL65 AMG Black Series | `mercedes_sl65amg_2008_black` |
| `1:1:0:81:0:24:0` | Fiat Ducato | `fiat_ducato_2014` |
| `1:1:0:81:0:25:0` | Mercedes-Benz Sprinter | `mercedes_sprinter_2006` |
| `1:1:0:81:0:26:0` | Iveco Daily | `iveco_daily_2019` |
| `1:1:0:81:0:27:0` | Iveco Daily | `iveco_daily_1982` |
| `1:1:0:81:0:28:0` | Mazda Titan | `mazda_titan_1992` |
| `1:1:0:81:0:29:0` | Lorry with a box body | `truck_box` |
| `1:1:0:81:0:30:0` | Shacman X6000 | `shacman_x6000_2019` |
| `1:1:0:81:0:31:0` | Refuse truck | `garbage_truck` |
| `1:1:0:81:0:32:0` | City bus, 12 m | `bus_city` |
| `1:1:0:81:0:33:0` | Articulated city bus, 18 m | `bus_articulated` |
| `1:1:0:81:0:34:0` | Taxi of Madrid | `taxi_madrid` |
| `1:1:0:81:0:35:0` | Police car | `police_national` |
| `1:1:0:81:0:36:0` | Local police car | `police_local` |
| `1:1:0:81:0:37:0` | Ambulance | `ambulance` |

A model of the same name in your own models folder (`modelsPath`) goes before the one that comes with Iris, and you can map any type to
a model of your own as before ([3D models](models.md)).

## Night and infrared

Headlamps shine on the road with the sharp upper edge of a dipped beam. Real light sources are expensive, so only the vehicles nearest to the
camera get them; lamps of the others glow without lighting the road. In the infrared camera, paint, glass and tyres have their own
material, and snow, water, dust and mud lie on them as by day.

## Rain, dust, mud and snow

| What | How it gets there, and goes |
|---|---|
| Water | Rain puts drops on paint and glass that run down the sides, and darkens tyres and trim. Spray from a wet road wets a car that drives. It dries, faster on the way |
| Dust | A veil that is thickest on top, at the rear and on the windows, but not where the wipers went. Dry tracks and fields raise it, rain washes it off |
| Mud | Along the sills, behind the wheels and at the rear. Wet tracks and fields throw it up quickly, wet roads slowly |
| Snow | Lies on roofs, bonnets and boots and is blown off on the way |

Under a roof or a bridge a vehicle stays dry. Every vehicle starts a little dirty, chosen from its name. Aircraft and ships of any model get
water, dust and snow too.

## Settings

In `BaseEntityManager`, group *Vehicles*. On several computers they follow the main one.

| Setting | Default | Meaning |
|---|---|---|
| `vehicles_follow_ground` | on | Wheels stand on the ground that is drawn. Off: exactly the host's height |
| `vehicle_body_movement` | 1.0 | Strength of diving and leaning; 0 is none |
| `vehicle_brake_lamps` | on | Brake lamps when slowing down. Off: only `brakeLightsOn` |
| `weather_on_entities` (group *Weather on entities*) | on | Rain, dust, mud and snow on vehicles, aircraft and ships |
| `dirt` (the same group) | 1.0 | How dirty they are; 0 is just washed |
| `vehicle_light_sources` | 16 | How many vehicles light the road |
| `vehicle_light_shadows` | 3 | How many of those cast shadows |

## Adding a vehicle

`tools/vehicles/build_vehicles.py` makes the files in `project/models` from the original models. `tools/vehicles/vehicles.json` lists them:
file, lamps, doors, colours, credit and licence. Only add models whose licence lets anybody pass them on, and add them to `CREDITS.md`.

## Limits

- There is no motorcycle and no semi-trailer yet.
- Nobody sits in the cars.
