# Airports

Iris knows the airports of the world with their runways, and tells them to any program on Sen: where a runway begins,
which way it goes and how high it is. A flight simulator needs that to put an aircraft on a runway, to take off, to fly an approach
and to land where Iris shows the runway.

The object is `airport_manager` (`ig_interface.AirportManager`), on the publish bus (`iris.control`).

| Member | What it answers |
|---|---|
| `getAirport(code)` | An airport by its ICAO, IATA or local code: name, position, runways and radio frequencies. Not set if there is none |
| `findAirports(query)` | The airports around a point, the nearest first: within a range, with a runway of at least some length, with asphalt or concrete |
| `getTakeOffStart(airport, runway, metersFromStart)` | The position and attitude of an aircraft that stands on a runway, ready to go |
| `getApproachStart(airport, runway, distance, glideAngle)` | The position and attitude on the final approach, so far before the place where one may land |
| `currentAirports` | The airports around what Iris shows now, updated once a second; `onTerrain` says that their runways are on terrain already loaded |
| `currentRange` [writable] | How far from the views that counts (metres; 100 km at the start) |
| `airportCount`, `source` [static] | How many airports there are, and where the data comes from |

The types are in the [interface reference](../sen/reference/interface.md).

## Heights

All heights are above the WGS84 ellipsoid, like every height of Iris. Where Iris shows terrain below the whole runway, it measures it there:
`measured` is true, also after the views have moved on, and `profile` has the heights along the runway, evenly spaced, about every 100 m. Wheels then
touch what one sees. Elsewhere they come from the published elevations, and may be some metres off.

Each answer is of the moment. Terrain is loaded where the views are, coarse at first, so ask again when the aircraft
comes closer.

## An example

A host that starts an aircraft on runway 27 of Seville, 60 m after its beginning:

```cpp
manager->getTakeOffStartAsync("LEZL", "27", 60.0, {queue, [this](const auto& answer) {
  if (answer.isError() || !answer.getValue().has_value()) return;  // no such airport or runway
  const auto& start = *answer.getValue();
  const auto& at = start.situation.position;                      // on the surface of the runway
  aircraft.place(at.lat, at.lon, at.alt + heightOfTheReferencePointAboveTheWheels, start.situation.orientation.yaw);
}});
```

[TALOS](https://github.com/Sanmopre/sen-jsbsim) uses it to take off and to land.

## The data

13,231 airports with 16,897 runways, from [OurAirports](https://ourairports.com/data/), which is in the public domain. Iris
ships it in `project/assets/airports`; `python tools/airports/pack_airports.py` makes it again from today's data. Airports without a published
position of both ends of a runway are left out. In Spain the published ends lie within some metres of the ones in the
aerial photographs of the terrain.

**Your own airports**: put a file `airports.json` in the configuration folder. Its airports are added, and replace those with the
same code. Heights are above the ellipsoid, in metres; a runway begins with its two names and the position of each end:

```json
{"source": "my airfields", "airports": [{
  "code": "MYAF", "name": "My airfield", "country": "ES", "size": 0, "at": [37.2520, -6.9340, 50.0],
  "runways": [["09", "27", 37.2520, -6.9424, 50.0, 37.2520, -6.9256, 50.0, 30.0, 0, 0, "ASP", 1, 0]],
  "radio": [["TWR", 118.1]]
}]}
```

After the two ends (latitude, longitude, height each) come the width, the displaced thresholds of both directions, the surface, and 1 or 0 for paved and lighted.
