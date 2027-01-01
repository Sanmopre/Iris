# Names of places

New tilesets of the [tileset generator](https://github.com/Sanmopre/spain_tileset_generator) bring the names of their area: towns,
districts and neighbourhoods, streets with their house numbers and postcodes, squares, parks and buildings. Iris says what any point is
called, and can write the names over the picture. Older tilesets have no names.

![Names over Madrid](../images/place_names.jpg)

## From a host

Iris publishes `places` (`iris.PlaceNames`) on the publish bus:

| Member | Use |
|---|---|
| `getPlaceAt(position)` | What the place at a point of the map is called (`PlaceInfo`); not set where the tileset has no names. The height does not matter |
| `showLabels` | Write the names over the free view and the host's views. Off by default |
| `available` | The tileset has names |
| `attribution` | Who made them. Show it where you show the names |

`getPlaceAt` at a door near the Puerta de Toledo answers, for example:

| Field | |
|---|---|
| `description` | `Calle de Toledo 82, 28005 Madrid (Imperial, Arganzuela)` |
| `place`, `placeKind` | The square, park or building that covers the point, the smallest one; empty elsewhere |
| `street`, `streetDistance` | The nearest street, at most 100 m away. Inside a building: the street of the nearest door |
| `houseNumber`, `postcode` | Of the nearest door of that street, at most 60 m away |
| `neighbourhood`, `district`, `town`, `region`, `country` | The areas around the point |

It works for the whole tileset, loaded or not, and takes a few milliseconds.

## Over the picture

Switch the names on with `showLabels`, or with `show_labels` on the debug panel's **Names** page. Near the ground there are streets,
squares and buildings; from some hundred metres up the neighbourhoods, then the districts and the towns. Names do not overlap, a building
hides those behind it, and streets are written along their course when one looks down. With [several computers](multi-channel.md) all channels
show them. The **Names** page also tells what the place in the centre of the view is called.

## Where the names come from

House numbers are those of the official address registers (OpenAddresses, CC BY 4.0), areas and places come from OpenStreetMap, both by way of
Overture Maps. The files lie in `names/` beside the tiles; `contract/names.md` of the generator describes them.
