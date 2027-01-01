#import "style.typ": sen-table, facts, declared, kw, lit, summary, chip, section, prose, index-of, hierarchy, packages, enum-columns, mono, COL-NAME, COL-TYPE, COL-FLAGS

= Model overview

#prose("268 types in 2 packages. 32 classes in 24 independent hierarchies.")

*Packages*

#packages(9,
  ([*Package*], [*Types*], [*Object classes*], [*Fixed records*], [*Enumerations*], [*Variant records*], [*Arrays*], [*Quantities*], [*Optionals*]),
  ([#h(0pt)#"ig_interface"], [97], [14], [29], [7], [3], [13], [16], [15]),
  ([#h(0pt)#"iris"], [171], [18], [56], [20], [1], [12], [46], [18]),
)

*Class hierarchy across all packages*

#hierarchy(
  ("", link(<t-ig_interface-AirportManager>)[#"ig_interface.​Airport​Manager"], <t-ig_interface-AirportManager>),
  ("", link(<t-ig_interface-BaseLineOfSightRequest>)[#"ig_interface.​Base​Line​Of​Sight​Request"], <t-ig_interface-BaseLineOfSightRequest>),
  ("├── ", link(<t-ig_interface-LineOfSightSegmentRequest>)[#"ig_interface.​Line​Of​Sight​Segment​Request"], <t-ig_interface-LineOfSightSegmentRequest>),
  ("└── ", link(<t-ig_interface-LineOfSightVectorRequest>)[#"ig_interface.​Line​Of​Sight​Vector​Request"], <t-ig_interface-LineOfSightVectorRequest>),
  ("", link(<t-ig_interface-CelestialSphere>)[#"ig_interface.​Celestial​Sphere"], <t-ig_interface-CelestialSphere>),
  ("", link(<t-ig_interface-CollisionDetectionRequest>)[#"ig_interface.​Collision​Detection​Request"], <t-ig_interface-CollisionDetectionRequest>),
  ("", link(<t-ig_interface-CollisionDetectionResponse>)[#"ig_interface.​Collision​Detection​Response"], <t-ig_interface-CollisionDetectionResponse>),
  ("", link(<t-ig_interface-EntityHatHotResponse>)[#"ig_interface.​Entity​Hat​Hot​Response"], <t-ig_interface-EntityHatHotResponse>),
  ("└── ", link(<t-ig_interface-EntityHatHotExtendedResponse>)[#"ig_interface.​Entity​Hat​Hot​Extended​Response"], <t-ig_interface-EntityHatHotExtendedResponse>),
  ("", link(<t-ig_interface-GeodeticHatHotResponse>)[#"ig_interface.​Geodetic​Hat​Hot​Response"], <t-ig_interface-GeodeticHatHotResponse>),
  ("", link(<t-ig_interface-HostFrame>)[#"ig_interface.​Host​Frame"], <t-ig_interface-HostFrame>),
  ("", link(<t-ig_interface-LineOfSightResponse>)[#"ig_interface.​Line​Of​Sight​Response"], <t-ig_interface-LineOfSightResponse>),
  ("", link(<t-ig_interface-PersistentHatHotRequest>)[#"ig_interface.​Persistent​Hat​Hot​Request"], <t-ig_interface-PersistentHatHotRequest>),
  ("", link(<t-ig_interface-RequestManager>)[#"ig_interface.​Request​Manager"], <t-ig_interface-RequestManager>),
  ("", link(<t-iris-BaseSensor>)[#"iris.​Base​Sensor"], <t-iris-BaseSensor>),
  ("├── ", link(<t-iris-ElectroOpticSensor>)[#"iris.​Electro​Optic​Sensor"], <t-iris-ElectroOpticSensor>),
  ("└── ", link(<t-iris-InfraredSensor>)[#"iris.​Infrared​Sensor"], <t-iris-InfraredSensor>),
  ("", link(<t-iris-BaseView>)[#"iris.​Base​View"], <t-iris-BaseView>),
  ("├── ", link(<t-iris-AttachView>)[#"iris.​Attach​View"], <t-iris-AttachView>),
  ("├── ", link(<t-iris-FreeView>)[#"iris.​Free​View"], <t-iris-FreeView>),
  ("└── ", link(<t-iris-GimbalView>)[#"iris.​Gimbal​View"], <t-iris-GimbalView>),
  ("", link(<t-iris-BuildingManager>)[#"iris.​Building​Manager"], <t-iris-BuildingManager>),
  ("", link(<t-iris-ChannelGroup>)[#"iris.​Channel​Group"], <t-iris-ChannelGroup>),
  ("", link(<t-iris-DisplayConfiguration>)[#"iris.​Display​Configuration"], <t-iris-DisplayConfiguration>),
  ("", link(<t-iris-EntityExtension>)[#"iris.​Entity​Extension"], <t-iris-EntityExtension>),
  ("", link(<t-iris-IrisControl>)[#"iris.​Iris​Control"], <t-iris-IrisControl>),
  ("", link(<t-iris-IrisStatus>)[#"iris.​Iris​Status"], <t-iris-IrisStatus>),
  ("", link(<t-iris-PlaceNames>)[#"iris.​Place​Names"], <t-iris-PlaceNames>),
  ("", link(<t-iris-VideoStream>)[#"iris.​Video​Stream"], <t-iris-VideoStream>),
  ("", link(<t-iris-ViewFeedback>)[#"iris.​View​Feedback"], <t-iris-ViewFeedback>),
  ("", link(<t-iris-WeatherDetails>)[#"iris.​Weather​Details"], <t-iris-WeatherDetails>),
  ("", link(<t-iris-WildfireManager>)[#"iris.​Wildfire​Manager"], <t-iris-WildfireManager>),
)

= Reading the tables

#prose[Every property carries three flags, in this order.]

#sen-table(
  columns: (COL-FLAGS, 1fr),
  table.header([*Flag*], [*Meaning*]),
  [#mono[RO]], [Read-only: the value is published by whoever owns it and cannot be set from outside.],
  [#mono[RW]], [Read-write: the value can be set as well as read.],
  [#mono[D]], [Dynamic: the value changes over the life of an instance.],
  [#mono[S]], [Static: the value is fixed once an instance exists.],
  [#mono[C]], [Confirmed: delivery is acknowledged, and the update is retried until it arrives.],
  [#mono[BE]], [Best effort: the update is sent once and may be lost.],
)

= #"ig_interface"

#prose[97 types.]

#section("Object classes", "classes")

#summary(
  (link(<t-ig_interface-AirportManager>)[#"Airport​Manager"], "Answers what the host needs to know about airports: to take off and to land, and for initial conditions. Published by the IG as \"airport_manager\" on its publish bus (Iris: the publishBus of sen_configuration.yaml). All heights are above the WGS84 ellipsoid, as everywhere in this interface. Where the IG shows terrain below a runway they are the heights of that terrain, so that wheels touch what one sees; elsewhere they come from the published elevations and may be some metres off. The answers are those of the moment: ask again when the terrain may have been loaded since (Runway.measured)", <t-ig_interface-AirportManager>),
  (link(<t-ig_interface-BaseLineOfSightRequest>)[#"Base​Line​Of​Sight​Request"], "Persistent line of sight request, published by the host on a bus the IG queries (Iris: IrisControl.currentQueries). The IG answers it in a LineOfSightResponse \"<request>_response\" on RequestManager.requestsResponsesBus, every updatePeriod frames; the host may change the request at any time. Base class: publish a LineOfSightSegmentRequest or a LineOfSightVectorRequest", <t-ig_interface-BaseLineOfSightRequest>),
  (link(<t-ig_interface-CelestialSphere>)[#"Celestial​Sphere"], "Time of the simulation, which places the sun, moon and stars. Published by the host on a bus that Iris queries (ig.env). Iris' clock runs on by itself between two updates, so one a second is enough", <t-ig_interface-CelestialSphere>),
  (link(<t-ig_interface-CollisionDetectionRequest>)[#"Collision​Detection​Request"], "Collision detection for an entity, or for a place on the Earth: its segments and volumes, tested every frame of the IG. Published by the host on a bus the IG queries (Iris: IrisControl.currentQueries). The IG answers it in a CollisionDetectionResponse \"<request>_response\" on RequestManager.requestsResponsesBus. The host may change it at any time; removing it removes its segments, its volumes and the response. Movement between two frames is tested too, so that something fast does not jump over something thin", <t-ig_interface-CollisionDetectionRequest>),
  (link(<t-ig_interface-CollisionDetectionResponse>)[#"Collision​Detection​Response"], "Answer to a CollisionDetectionRequest, published by the IG on RequestManager.requestsResponsesBus as \"<request>_response\". Two volumes that touch are reported in both requests, in each one that is enabled", <t-ig_interface-CollisionDetectionResponse>),
  (link(<t-ig_interface-EntityHatHotExtendedResponse>)[#"Entity​Hat​Hot​Extended​Response"], "Answer to a persistent HAT / HOT request at a point of an entity with model points: also answers each of them. The points are the EntityHatHotRequest's modelPoints; when it gives none, for an extended request, the IG's own (Iris takes them from its configuration by entity class; none if the class has none)", <t-ig_interface-EntityHatHotExtendedResponse>),
  (link(<t-ig_interface-EntityHatHotResponse>)[#"Entity​Hat​Hot​Response"], "Answer to a persistent HAT / HOT request at a point of an entity, published by the IG on RequestManager.requestsResponsesBus as \"<request>_response\"", <t-ig_interface-EntityHatHotResponse>),
  (link(<t-ig_interface-GeodeticHatHotResponse>)[#"Geodetic​Hat​Hot​Response"], "Answer to a persistent HAT / HOT request at a point on the Earth, published by the IG on RequestManager.requestsResponsesBus as \"<request>_response\"", <t-ig_interface-GeodeticHatHotResponse>),
  (link(<t-ig_interface-HostFrame>)[#"Host​Frame"], "Number of the host's frame, published by the host (one object) on a bus the IG queries (Iris: IrisControl.currentQueries). The host counts it up in every frame and commits it together with the entities it moves in that frame. The IG gives it back in its answers to persistent HAT / HOT and line of sight requests (AnswerFrame.hostFrame), so that the host knows for which positions an answer holds", <t-ig_interface-HostFrame>),
  (link(<t-ig_interface-LineOfSightResponse>)[#"Line​Of​Sight​Response"], "Answers to a persistent line of sight request, published by the IG on RequestManager.requestsResponsesBus as \"<request>_response\"", <t-ig_interface-LineOfSightResponse>),
  (link(<t-ig_interface-LineOfSightSegmentRequest>)[#"Line​Of​Sight​Segment​Request"], "Line of sight between two points", <t-ig_interface-LineOfSightSegmentRequest>),
  (link(<t-ig_interface-LineOfSightVectorRequest>)[#"Line​Of​Sight​Vector​Request"], "Line of sight along a direction from the source", <t-ig_interface-LineOfSightVectorRequest>),
  (link(<t-ig_interface-PersistentHatHotRequest>)[#"Persistent​Hat​Hot​Request"], "Persistent HAT / HOT request, published by the host on a bus Iris queries (IrisControl.currentQueries; ig.env by default). The IG answers it in a response object \"<request>_response\" on RequestManager.requestsResponsesBus: a GeodeticHatHotResponse, an EntityHatHotResponse or, for an entity request with model points (its modelPoints, or for an extended request the IG's own), an EntityHatHotExtendedResponse, updated every updatePeriod frames. The host may change the request at any time: the IG answers the new one (and publishes the response again when its class or the model points change). Removing the request removes its response", <t-ig_interface-PersistentHatHotRequest>),
  (link(<t-ig_interface-RequestManager>)[#"Request​Manager"], "Answers the host's terrain queries. Published by the IG as \"request_manager\" on its publish bus (Iris: the publishBus of sen_configuration.yaml). One-off queries are its functions; persistent ones are objects the host publishes (PersistentHatHotRequest, LineOfSightSegmentRequest, LineOfSightVectorRequest, CollisionDetectionRequest), answered by response objects the IG publishes on requestsResponsesBus", <t-ig_interface-RequestManager>),
)

==== #"AirportManager" #chip("classes", "class") <t-ig_interface-AirportManager>
#prose("Answers what the host needs to know about airports: to take off and to land, and for initial conditions. Published by the IG as \"airport_manager\" on its publish bus (Iris: the publishBus of sen_configuration.yaml). All heights are above the WGS84 ellipsoid, as everywhere in this interface. Where the IG shows terrain below a runway they are the heights of that terrain, so that wheels touch what one sees; elsewhere they come from the published elevations and may be some metres off. The answers are those of the moment: ask again when the terrain may have been loaded since (Runway.measured)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("current​Airports")], link(<t-ig_interface-AirportSummaryList>)[#"Airport​Summary​List"], [RO D BE], "Airports within currentRange of a view the IG renders, updated about once a second",
  [#mono("current​Range")], link(<t-ig_interface-RunwayMeters>)[#"Runway​Meters"], [RW D BE], "Metres around the views that count for currentAirports",
  [#mono("airport​Count")], link(<t-u32>)[#"u32"], [RO S BE], "Airports in the database",
  [#mono("source")], link(<t-string>)[#"string"], [RO S BE], "Where the data comes from, and its date",
)
#sen-table(
  columns: (COL-NAME, 1.24444fr, 1fr),
  table.header([*Method*], [*Signature*], [*Description*]),
  [#mono("get​Airport")], [#mono[(#"code": #link(<t-string>)[#"string"]) \u{2192} #link(<t-ig_interface-Airport>)[#"Airport"]]], "An airport by its ICAO, local or IATA code (upper or lower case); not set if there is none",
  [#mono("find​Airports")], [#mono[(#"query": #link(<t-ig_interface-AirportQuery>)[#"Airport​Query"]) \u{2192} #link(<t-ig_interface-AirportSummaryList>)[#"Airport​Summary​List"]]], "The airports around a point",
  [#mono("get​Take​Off​Start")], [#mono[(#"airport": #link(<t-string>)[#"string"], #"runway": #link(<t-string>)[#"string"], #"meters​From​Start": #link(<t-ig_interface-RunwayMeters>)[#"Runway​Meters"]) \u{2192} #link(<t-ig_interface-AirportStart>)[#"Airport​Start"]]], "Where an aircraft stands before the take-off: on the middle line of a runway, so many metres after its start. runway: a direction such as \"09\"; empty: the longest runway",
  [#mono("get​Approach​Start")], [#mono[(#"airport": #link(<t-string>)[#"string"], #"runway": #link(<t-string>)[#"string"], #"distance": #link(<t-ig_interface-RunwayMeters>)[#"Runway​Meters"], #"glide​Angle": #link(<t-ig_interface-GlideAngleDeg>)[#"Glide​Angle​Deg"]) \u{2192} #link(<t-ig_interface-AirportStart>)[#"Airport​Start"]]], "Where an aircraft is on its final approach: in line with the runway, this far before the place where one may land, on a glide path of this angle (degrees, usually 3) that ends there. The pitch is that of the path, so negative",
)

==== #"BaseLineOfSightRequest" #chip("classes", "class") <t-ig_interface-BaseLineOfSightRequest>
#prose("Persistent line of sight request, published by the host on a bus the IG queries (Iris: IrisControl.currentQueries). The IG answers it in a LineOfSightResponse \"<request>_response\" on RequestManager.requestsResponsesBus, every updatePeriod frames; the host may change the request at any time. Base class: publish a LineOfSightSegmentRequest or a LineOfSightVectorRequest")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("source")], link(<t-ig_interface-RequestPosition>)[#"Request​Position"], [RO D C], "Where the line of sight starts",
  [#mono("update​Period")], link(<t-ig_interface-RequestUpdatePeriod>)[#"Request​Update​Period"], [RO D BE], "Period of the answers (frames of the IG)",
  [#mono("material​Mask")], link(<t-ig_interface-MaterialMask>)[#"Material​Mask"], [RO D BE], "What the line of sight hits",
  [#mono("response​Coordinate​System")], link(<t-ig_interface-CoordinateSystemType>)[#"Coordinate​System​Type"], [RO D BE], "Coordinate system of the points hit in the answers",
  [#mono("extended")], link(<t-bool>)[#"bool"], [RO D BE], "The answers also carry the colour, opacity, normal and material of the surfaces hit",
  [#mono("height​Reference")], link(<t-ig_interface-HeightReference>)[#"Height​Reference"], [RO D BE], "What the heights of the points given on the Earth are counted from (the points hit: always the ellipsoid, with heightMeanSeaLevel beside it)",
  [#mono("all​Surfaces")], link(<t-bool>)[#"bool"], [RO D BE], "Answer every surface along the line, nearest first, not only up to the first that blocks it (at most 100)",
  [#mono("minimum​Opacity")], link(<t-ig_interface-Opacity>)[#"Opacity"], [RO D BE], "Surfaces less opaque than this do not count (0: all count)",
)

==== #"CelestialSphere" #chip("classes", "class") <t-ig_interface-CelestialSphere>
#prose("Time of the simulation, which places the sun, moon and stars. Published by the host on a bus that Iris queries (ig.env). Iris' clock runs on by itself between two updates, so one a second is enough")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("current​Time")], link(<t-sen-TimeStamp>)[#"sen.​Time​Stamp"], [RO D BE], "Simulation time (UTC)",
  [#mono("frozen")], link(<t-bool>)[#"bool"], [RO D BE], "The simulation time is stopped",
)

==== #"CollisionDetectionRequest" #chip("classes", "class") <t-ig_interface-CollisionDetectionRequest>
#prose("Collision detection for an entity, or for a place on the Earth: its segments and volumes, tested every frame of the IG. Published by the host on a bus the IG queries (Iris: IrisControl.currentQueries). The IG answers it in a CollisionDetectionResponse \"<request>_response\" on RequestManager.requestsResponsesBus. The host may change it at any time; removing it removes its segments, its volumes and the response. Movement between two frames is tested too, so that something fast does not jump over something thin")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("owner")], link(<t-ig_interface-RequestPosition>)[#"Request​Position"], [RO D C], "What the segments and volumes are fixed to: an entity (its axes, from the point given), whose own model and volumes they never hit, or a place on the Earth with its orientation",
  [#mono("enabled")], link(<t-bool>)[#"bool"], [RO D C], "CIGI's Collision Detection Enable. Off: the segments are not tested and nothing is reported; the volumes still count for the requests of others",
  [#mono("segments")], link(<t-ig_interface-CollisionSegmentList>)[#"Collision​Segment​List"], [RO D C], "Lines that collide with surfaces",
  [#mono("volumes")], link(<t-ig_interface-CollisionVolumeList>)[#"Collision​Volume​List"], [RO D C], "Spaces that collide with the volumes of other owners",
  [#mono("reporting")], link(<t-ig_interface-CollisionReporting>)[#"Collision​Reporting"], [RO D C], "When the events are sent",
)

==== #"CollisionDetectionResponse" #chip("classes", "class") <t-ig_interface-CollisionDetectionResponse>
#prose("Answer to a CollisionDetectionRequest, published by the IG on RequestManager.requestsResponsesBus as \"<request>_response\". Two volumes that touch are reported in both requests, in each one that is enabled")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("request​Name")], link(<t-string>)[#"string"], [RO S BE], "Sen object name of the request",
  [#mono("owner​Found")], link(<t-bool>)[#"bool"], [RO D C], "The owner is there; false: no such entity (yet), or it has no position or is not shown, and nothing is tested",
  [#mono("segment​Collisions")], link(<t-ig_interface-SegmentCollisionList>)[#"Segment​Collision​List"], [RO D C], "The segments that touch something now",
  [#mono("volume​Collisions")], link(<t-ig_interface-VolumeCollisionList>)[#"Volume​Collision​List"], [RO D C], "The volumes that touch another one now",
)
#sen-table(
  columns: (COL-NAME, 1fr, 1fr),
  table.header([*Event*], [*Payload*], [*Description*]),
  [#mono("segment​Collision")], [#mono[(#"collision": #link(<t-ig_interface-SegmentCollision>)[#"Segment​Collision"])]], "A segment touches a surface, or no longer does",
  [#mono("volume​Collision")], [#mono[(#"collision": #link(<t-ig_interface-VolumeCollision>)[#"Volume​Collision"])]], "A volume touches another one, or no longer does",
)

==== #"EntityHatHotExtendedResponse" #chip("classes", "class") <t-ig_interface-EntityHatHotExtendedResponse>
#prose("Answer to a persistent HAT / HOT request at a point of an entity with model points: also answers each of them. The points are the EntityHatHotRequest's modelPoints; when it gives none, for an extended request, the IG's own (Iris takes them from its configuration by entity class; none if the class has none)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("contact​Points​Def")], link(<t-ig_interface-HatHotModelPointList>)[#"Hat​Hot​Model​Point​List"], [RO S BE], "The entity's model points",
  [#mono("contact​Points​Val")], link(<t-ig_interface-HatHotResponseBodyList>)[#"Hat​Hot​Response​Body​List"], [RO D BE], "Latest answer at each model point, in the order of contactPointsDef",
)

==== #"EntityHatHotResponse" #chip("classes", "class") <t-ig_interface-EntityHatHotResponse>
#prose("Answer to a persistent HAT / HOT request at a point of an entity, published by the IG on RequestManager.requestsResponsesBus as \"<request>_response\"")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("request​Name")], link(<t-string>)[#"string"], [RO S BE], "Sen object name of the PersistentHatHotRequest",
  [#mono("request")], link(<t-ig_interface-EntityHatHotRequest>)[#"Entity​Hat​Hot​Request"], [RO D C], "The request answered",
  [#mono("response")], link(<t-ig_interface-HatHotResponseBody>)[#"Hat​Hot​Response​Body"], [RO D BE], "Latest answer",
  [#mono("answered")], link(<t-ig_interface-AnswerFrame>)[#"Answer​Frame"], [RO D BE], "The frame it was made in",
)

==== #"GeodeticHatHotResponse" #chip("classes", "class") <t-ig_interface-GeodeticHatHotResponse>
#prose("Answer to a persistent HAT / HOT request at a point on the Earth, published by the IG on RequestManager.requestsResponsesBus as \"<request>_response\"")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("request​Name")], link(<t-string>)[#"string"], [RO S BE], "Sen object name of the PersistentHatHotRequest",
  [#mono("request")], link(<t-ig_interface-GeodeticHatHotRequest>)[#"Geodetic​Hat​Hot​Request"], [RO D C], "The request answered",
  [#mono("response")], link(<t-ig_interface-HatHotResponseBody>)[#"Hat​Hot​Response​Body"], [RO D BE], "Latest answer",
  [#mono("answered")], link(<t-ig_interface-AnswerFrame>)[#"Answer​Frame"], [RO D BE], "The frame it was made in",
)

==== #"HostFrame" #chip("classes", "class") <t-ig_interface-HostFrame>
#prose("Number of the host's frame, published by the host (one object) on a bus the IG queries (Iris: IrisControl.currentQueries). The host counts it up in every frame and commits it together with the entities it moves in that frame. The IG gives it back in its answers to persistent HAT / HOT and line of sight requests (AnswerFrame.hostFrame), so that the host knows for which positions an answer holds")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("frame")], link(<t-u32>)[#"u32"], [RO D BE], "Number of the host's frame",
)

==== #"LineOfSightResponse" #chip("classes", "class") <t-ig_interface-LineOfSightResponse>
#prose("Answers to a persistent line of sight request, published by the IG on RequestManager.requestsResponsesBus as \"<request>_response\"")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("request​Name")], link(<t-string>)[#"string"], [RO S BE], "Sen object name of the request",
  [#mono("latest​Response")], link(<t-ig_interface-LineOfSightResponseList>)[#"Line​Of​Sight​Response​List"], [RO D C], "Latest answer: the points hit",
  [#mono("answered")], link(<t-ig_interface-AnswerFrame>)[#"Answer​Frame"], [RO D C], "The frame it was made in",
)
#sen-table(
  columns: (COL-NAME, 1fr, 1fr),
  table.header([*Event*], [*Payload*], [*Description*]),
  [#mono("new​Response")], [#mono[(#"value": #link(<t-ig_interface-LineOfSightResponseList>)[#"Line​Of​Sight​Response​List"])]], "A new answer: the points hit",
)

==== #"LineOfSightSegmentRequest" #chip("classes", "class") <t-ig_interface-LineOfSightSegmentRequest>
#prose("Line of sight between two points")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("destination")], link(<t-ig_interface-RequestPosition>)[#"Request​Position"], [RO D C], "Where the line of sight ends",
  [#mono("hit​Destination​Entity")], link(<t-bool>)[#"bool"], [RO D BE], "The entity the destination belongs to can block the line too",
)

==== #"LineOfSightVectorRequest" #chip("classes", "class") <t-ig_interface-LineOfSightVectorRequest>
#prose("Line of sight along a direction from the source")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("azimuth")], link(<t-ig_interface-AzimuthDeg>)[#"Azimuth​Deg"], [RO D BE], "Azimuth of the direction (degrees, positive right): from true north for a geodetic source, from the entity's forward axis for an entity source",
  [#mono("elevation")], link(<t-ig_interface-ElevationDeg>)[#"Elevation​Deg"], [RO D BE], "Elevation of the direction (degrees, positive up): from the local horizon for a geodetic source, from the entity's horizontal plane for an entity source",
  [#mono("min​Range")], link(<t-ig_interface-RangeM>)[#"Range​M"], [RO D BE], "Distance from the source where hits start to count (metres)",
  [#mono("max​Range")], link(<t-ig_interface-RangeM>)[#"Range​M"], [RO D BE], "Distance from the source where the line of sight ends (metres, >= minRange)",
)

==== #"PersistentHatHotRequest" #chip("classes", "class") <t-ig_interface-PersistentHatHotRequest>
#prose("Persistent HAT / HOT request, published by the host on a bus Iris queries (IrisControl.currentQueries; ig.env by default). The IG answers it in a response object \"<request>_response\" on RequestManager.requestsResponsesBus: a GeodeticHatHotResponse, an EntityHatHotResponse or, for an entity request with model points (its modelPoints, or for an extended request the IG's own), an EntityHatHotExtendedResponse, updated every updatePeriod frames. The host may change the request at any time: the IG answers the new one (and publishes the response again when its class or the model points change). Removing the request removes its response")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("request")], link(<t-ig_interface-HatHotRequest>)[#"Hat​Hot​Request"], [RO D C], "The point and what to answer",
  [#mono("update​Period")], link(<t-ig_interface-RequestUpdatePeriod>)[#"Request​Update​Period"], [RO D BE], "Period of the answers (frames of the IG)",
)

==== #"RequestManager" #chip("classes", "class") <t-ig_interface-RequestManager>
#prose("Answers the host's terrain queries. Published by the IG as \"request_manager\" on its publish bus (Iris: the publishBus of sen_configuration.yaml). One-off queries are its functions; persistent ones are objects the host publishes (PersistentHatHotRequest, LineOfSightSegmentRequest, LineOfSightVectorRequest, CollisionDetectionRequest), answered by response objects the IG publishes on requestsResponsesBus")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("requests​Responses​Bus")], link(<t-string>)[#"string"], [RO S BE], "Bus where the IG publishes the responses to the persistent requests (\"<request>_response\")",
)
#sen-table(
  columns: (COL-NAME, 1.4fr, 1fr),
  table.header([*Method*], [*Signature*], [*Description*]),
  [#mono("request​Hat​Hot")], [#mono[(#"request": #link(<t-ig_interface-HatHotRequest>)[#"Hat​Hot​Request"]) \u{2192} #link(<t-ig_interface-HatHotResponseBody>)[#"Hat​Hot​Response​Body"]]], "HAT / HOT at a point on the Earth or of an entity, answered once from the terrain loaded now",
  [#mono("request​Segment​Line​Of​Sight")], [#mono[(#"source": #link(<t-ig_interface-RequestPosition>)[#"Request​Position"], #"destination": #link(<t-ig_interface-RequestPosition>)[#"Request​Position"], #"material​Mask": #link(<t-ig_interface-MaterialMask>)[#"Material​Mask"], #"response​Coordinate​System": #link(<t-ig_interface-CoordinateSystemType>)[#"Coordinate​System​Type"]) \u{2192} #link(<t-ig_interface-LineOfSightResponseList>)[#"Line​Of​Sight​Response​List"]]], "Line of sight between two points, answered once",
  [#mono("request​Vector​Line​Of​Sight")], [#mono[(#"source": #link(<t-ig_interface-RequestPosition>)[#"Request​Position"], #"azimuth": #link(<t-ig_interface-AzimuthDeg>)[#"Azimuth​Deg"], #"elevation": #link(<t-ig_interface-ElevationDeg>)[#"Elevation​Deg"], #"min​Range": #link(<t-ig_interface-RangeM>)[#"Range​M"], #"max​Range": #link(<t-ig_interface-RangeM>)[#"Range​M"], #"material​Mask": #link(<t-ig_interface-MaterialMask>)[#"Material​Mask"], #"response​Coordinate​System": #link(<t-ig_interface-CoordinateSystemType>)[#"Coordinate​System​Type"]) \u{2192} #link(<t-ig_interface-LineOfSightResponseList>)[#"Line​Of​Sight​Response​List"]]], "Line of sight along a direction from a point, answered once (see LineOfSightVectorRequest for the angles and ranges)",
  [#mono("request​Segment​Line​Of​Sight​With")], [#mono[(#"source": #link(<t-ig_interface-RequestPosition>)[#"Request​Position"], #"destination": #link(<t-ig_interface-RequestPosition>)[#"Request​Position"], #"options": #link(<t-ig_interface-LineOfSightOptions>)[#"Line​Of​Sight​Options"]) \u{2192} #link(<t-ig_interface-LineOfSightResponseList>)[#"Line​Of​Sight​Response​List"]]], "The same two with everything a persistent request can ask for",
  [#mono("request​Vector​Line​Of​Sight​With")], [#mono[(#"source": #link(<t-ig_interface-RequestPosition>)[#"Request​Position"], #"azimuth": #link(<t-ig_interface-AzimuthDeg>)[#"Azimuth​Deg"], #"elevation": #link(<t-ig_interface-ElevationDeg>)[#"Elevation​Deg"], #"min​Range": #link(<t-ig_interface-RangeM>)[#"Range​M"], #"max​Range": #link(<t-ig_interface-RangeM>)[#"Range​M"], #"options": #link(<t-ig_interface-LineOfSightOptions>)[#"Line​Of​Sight​Options"]) \u{2192} #link(<t-ig_interface-LineOfSightResponseList>)[#"Line​Of​Sight​Response​List"]]], "",
  [#mono("request​Geoid​Height")], [#mono[(#"lat": #link(<t-ig_interface-LatitudeDeg>)[#"Latitude​Deg"], #"lon": #link(<t-ig_interface-LongitudeDeg>)[#"Longitude​Deg"]) \u{2192} #link(<t-ig_interface-Metersf64>)[#"Metersf64"]]], "How far mean sea level is above the WGS84 ellipsoid at a place (metres; negative: under it). Height above mean sea level = height above the ellipsoid - this",
)

#section("Fixed records", "structures")

#summary(
  (link(<t-ig_interface-Airport>)[#"Airport"], "Airport with its runways", <t-ig_interface-Airport>),
  (link(<t-ig_interface-AirportFrequency>)[#"Airport​Frequency"], "Radio frequency of an airport", <t-ig_interface-AirportFrequency>),
  (link(<t-ig_interface-AirportQuery>)[#"Airport​Query"], "Which airports to look for", <t-ig_interface-AirportQuery>),
  (link(<t-ig_interface-AirportStart>)[#"Airport​Start"], "Where an aircraft starts: what a host needs for its initial conditions", <t-ig_interface-AirportStart>),
  (link(<t-ig_interface-AirportSummary>)[#"Airport​Summary"], "Airport in a list: what is needed to choose one", <t-ig_interface-AirportSummary>),
  (link(<t-ig_interface-AnswerFrame>)[#"Answer​Frame"], "Which moment an answer belongs to", <t-ig_interface-AnswerFrame>),
  (link(<t-ig_interface-AzimAndElev>)[#"Azim​And​Elev"], "Direction of a surface normal", <t-ig_interface-AzimAndElev>),
  (link(<t-ig_interface-BodyOffset>)[#"Body​Offset"], "Point of an entity, from its reference point, in its body axes (x right, y forward, z up)", <t-ig_interface-BodyOffset>),
  (link(<t-ig_interface-CartesianPosition>)[#"Cartesian​Position"], "Position in the Entity Coordinate System (body axes of an entity, origin at its reference point)", <t-ig_interface-CartesianPosition>),
  (link(<t-ig_interface-CollisionCuboid>)[#"Collision​Cuboid"], "Box", <t-ig_interface-CollisionCuboid>),
  (link(<t-ig_interface-CollisionSegment>)[#"Collision​Segment"], "Line fixed to its owner that collides with surfaces: the terrain and what stands on it, and the models of other entities (CIGI: Collision Detection Segment Definition). A probe out of a hull, a wing tip, a rotor blade, a wheel", <t-ig_interface-CollisionSegment>),
  (link(<t-ig_interface-CollisionSphere>)[#"Collision​Sphere"], "Sphere", <t-ig_interface-CollisionSphere>),
  (link(<t-ig_interface-CollisionVolume>)[#"Collision​Volume"], "Space fixed to its owner that collides with the volumes of other owners, never with surfaces (CIGI: Collision Detection Volume Definition)", <t-ig_interface-CollisionVolume>),
  (link(<t-ig_interface-Color>)[#"Color"], "Colour of a pixel", <t-ig_interface-Color>),
  (link(<t-ig_interface-EntityHatHotRequest>)[#"Entity​Hat​Hot​Request"], "HAT / HOT request at a point of an entity", <t-ig_interface-EntityHatHotRequest>),
  (link(<t-ig_interface-GeodeticHatHotRequest>)[#"Geodetic​Hat​Hot​Request"], "HAT / HOT request at a point on the Earth", <t-ig_interface-GeodeticHatHotRequest>),
  (link(<t-ig_interface-GeodeticPosition>)[#"Geodetic​Position"], "Position on the Earth (WGS84)", <t-ig_interface-GeodeticPosition>),
  (link(<t-ig_interface-GeodeticSituation>)[#"Geodetic​Situation"], "Position on the Earth and orientation", <t-ig_interface-GeodeticSituation>),
  (link(<t-ig_interface-HatHotModelPoint>)[#"Hat​Hot​Model​Point"], "Point of an entity's model, such as a wheel's contact point", <t-ig_interface-HatHotModelPoint>),
  (link(<t-ig_interface-HatHotResponseBody>)[#"Hat​Hot​Response​Body"], "Answer to a HAT / HOT request, from the terrain loaded in the IG along the local vertical of the point (points far from the cameras may have no terrain loaded, or only coarse tiles)", <t-ig_interface-HatHotResponseBody>),
  (link(<t-ig_interface-LineOfSight>)[#"Line​Of​Sight"], "One point where a line of sight hits something", <t-ig_interface-LineOfSight>),
  (link(<t-ig_interface-LineOfSightEntityPosition>)[#"Line​Of​Sight​Entity​Position"], "Point of an entity", <t-ig_interface-LineOfSightEntityPosition>),
  (link(<t-ig_interface-LineOfSightOptions>)[#"Line​Of​Sight​Options"], "How a one-off line of sight is made: what a persistent request has as properties", <t-ig_interface-LineOfSightOptions>),
  (link(<t-ig_interface-MaterialMask>)[#"Material​Mask"], "What a line of sight hits (true) or passes through (false)", <t-ig_interface-MaterialMask>),
  (link(<t-ig_interface-Orientation>)[#"Orientation"], "Attitude as yaw, then pitch, then roll (intrinsic Z-Y-X rotations) from the local north-east-down frame", <t-ig_interface-Orientation>),
  (link(<t-ig_interface-Runway>)[#"Runway"], "Runway of an airport", <t-ig_interface-Runway>),
  (link(<t-ig_interface-RunwayDirection>)[#"Runway​Direction"], "One of the two directions of a runway. An aircraft that takes off or lands in this direction begins at its start", <t-ig_interface-RunwayDirection>),
  (link(<t-ig_interface-SegmentCollision>)[#"Segment​Collision"], "Collision of a segment with a surface: the one nearest to the segment's start (CIGI: Collision Detection Segment Notification)", <t-ig_interface-SegmentCollision>),
  (link(<t-ig_interface-VolumeCollision>)[#"Volume​Collision"], "Collision of a volume with a volume of another owner (CIGI: Collision Detection Volume Notification)", <t-ig_interface-VolumeCollision>),
)

==== #"Airport" #chip("structures", "structure") <t-ig_interface-Airport>
#prose("Airport with its runways")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("code")], link(<t-string>)[#"string"], "ICAO code, such as \"LEZL\"; a local code where there is none",
  [#mono("iata")], link(<t-string>)[#"string"], "IATA code, such as \"SVQ\"; empty if it has none",
  [#mono("name")], link(<t-string>)[#"string"], "Name",
  [#mono("town")], link(<t-string>)[#"string"], "Town it serves",
  [#mono("country")], link(<t-string>)[#"string"], "ISO country code, such as \"ES\"",
  [#mono("size")], link(<t-ig_interface-AirportSize>)[#"Airport​Size"], "Size",
  [#mono("position")], link(<t-ig_interface-GeodeticPosition>)[#"Geodetic​Position"], "Reference point (WGS84)",
  [#mono("runways")], link(<t-ig_interface-RunwayList>)[#"Runway​List"], "Runways, the longest first",
  [#mono("frequencies")], link(<t-ig_interface-AirportFrequencyList>)[#"Airport​Frequency​List"], "Radio frequencies",
)
#facts[Named by #link(<t-ig_interface-AirportManager>)[#"Airport​Manager"].]

==== #"AirportFrequency" #chip("structures", "structure") <t-ig_interface-AirportFrequency>
#prose("Radio frequency of an airport")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("name")], link(<t-string>)[#"string"], "What it is for, such as \"TWR\", \"GND\" or \"ATIS\"",
  [#mono("megahertz")], link(<t-f64>)[#"f64"], "Frequency (MHz)",
)
#facts[Named by #link(<t-ig_interface-AirportFrequencyList>)[#"Airport​Frequency​List"].]

==== #"AirportQuery" #chip("structures", "structure") <t-ig_interface-AirportQuery>
#prose("Which airports to look for")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("center")], link(<t-ig_interface-GeodeticPosition>)[#"Geodetic​Position"], "Around this point (WGS84; its height does not matter)",
  [#mono("range")], link(<t-ig_interface-RunwayMeters>)[#"Runway​Meters"], "Not farther away than this (metres)",
  [#mono("minimum​Runway")], link(<t-ig_interface-RunwayMeters>)[#"Runway​Meters"], "With a runway of at least this length (metres; 0: any)",
  [#mono("paved​Only")], link(<t-bool>)[#"bool"], "With such a runway of asphalt or concrete",
  [#mono("maximum")], link(<t-u16>)[#"u16"], "At most so many (1 .. 64)",
)
#facts[Named by #link(<t-ig_interface-AirportManager>)[#"Airport​Manager"].]

==== #"AirportStart" #chip("structures", "structure") <t-ig_interface-AirportStart>
#prose("Where an aircraft starts: what a host needs for its initial conditions")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("airport")], link(<t-string>)[#"string"], "Code of the airport",
  [#mono("runway")], link(<t-string>)[#"string"], "Direction of the runway, such as \"09\"",
  [#mono("situation")], link(<t-ig_interface-GeodeticSituation>)[#"Geodetic​Situation"], "Where, and which way it looks: along the runway, level (roll 0). On the runway the position is on its surface: add the height of the aircraft's reference point above its wheels",
  [#mono("runway​Left")], link(<t-ig_interface-RunwayMeters>)[#"Runway​Meters"], "Metres of runway ahead (for an approach: from where one may land to the end)",
  [#mono("measured")], link(<t-bool>)[#"bool"], "The height comes from the terrain the IG shows; else from the published heights",
)
#facts[Named by #link(<t-ig_interface-AirportManager>)[#"Airport​Manager"].]

==== #"AirportSummary" #chip("structures", "structure") <t-ig_interface-AirportSummary>
#prose("Airport in a list: what is needed to choose one")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("code")], link(<t-string>)[#"string"], "ICAO code, for AirportManager.getAirport",
  [#mono("name")], link(<t-string>)[#"string"], "Name",
  [#mono("size")], link(<t-ig_interface-AirportSize>)[#"Airport​Size"], "Size",
  [#mono("position")], link(<t-ig_interface-GeodeticPosition>)[#"Geodetic​Position"], "Reference point (WGS84)",
  [#mono("longest​Runway")], link(<t-ig_interface-RunwayMeters>)[#"Runway​Meters"], "Length of its longest runway (metres)",
  [#mono("distance")], link(<t-ig_interface-RunwayMeters>)[#"Runway​Meters"], "Metres from the point asked for (in AirportManager.currentAirports: from the nearest view)",
  [#mono("on​Terrain")], link(<t-bool>)[#"bool"], "The IG shows terrain below all its runways now, so that they are measured",
)
#facts[Named by #link(<t-ig_interface-AirportSummaryList>)[#"Airport​Summary​List"].]

==== #"AnswerFrame" #chip("structures", "structure") <t-ig_interface-AnswerFrame>
#prose("Which moment an answer belongs to")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("ig​Frame")], link(<t-u32>)[#"u32"], "Frame of the IG the answer was made in (counts up from the start, wraps around)",
  [#mono("host​Frame")], link(<t-u32>)[#"u32"], "The host's frame (HostFrame.frame) that the IG had last received by then; not set: the host publishes no HostFrame",
  [#mono("time")], link(<t-sen-TimeStamp>)[#"sen.​Time​Stamp"], "Clock of the IG's computer (UTC)",
)
#facts[Named by #link(<t-ig_interface-EntityHatHotResponse>)[#"Entity​Hat​Hot​Response"], #link(<t-ig_interface-GeodeticHatHotResponse>)[#"Geodetic​Hat​Hot​Response"], #link(<t-ig_interface-LineOfSightResponse>)[#"Line​Of​Sight​Response"].]

==== #"AzimAndElev" #chip("structures", "structure") <t-ig_interface-AzimAndElev>
#prose("Direction of a surface normal")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("azimuth")], link(<t-ig_interface-NormalAzimuthDeg>)[#"Normal​Azimuth​Deg"], "Azimuth from true north (degrees, clockwise, 0 .. 360)",
  [#mono("elevation")], link(<t-ig_interface-NormalElevationDeg>)[#"Normal​Elevation​Deg"], "Elevation above the local horizon (degrees; 90: flat ground)",
)
#facts[Named by #link(<t-ig_interface-HatHotResponseBody>)[#"Hat​Hot​Response​Body"], #link(<t-ig_interface-LineOfSight>)[#"Line​Of​Sight"], #link(<t-ig_interface-SegmentCollision>)[#"Segment​Collision"].]

==== #"BodyOffset" #chip("structures", "structure") <t-ig_interface-BodyOffset>
#prose("Point of an entity, from its reference point, in its body axes (x right, y forward, z up)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("x")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Right of the entity's reference point (metres)",
  [#mono("y")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Forward of the entity's reference point (metres)",
  [#mono("z")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Above the entity's reference point (metres)",
)
#facts[Named by #link(<t-ig_interface-EntityHatHotRequest>)[#"Entity​Hat​Hot​Request"].]

==== #"CartesianPosition" #chip("structures", "structure") <t-ig_interface-CartesianPosition>
#prose("Position in the Entity Coordinate System (body axes of an entity, origin at its reference point)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("x")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Forward of the entity's origin (metres)",
  [#mono("y")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Right of the entity's origin (metres)",
  [#mono("z")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Above the entity's origin (metres)",
)
#facts[Named by #link(<t-ig_interface-CollisionSegment>)[#"Collision​Segment"], #link(<t-ig_interface-CollisionVolume>)[#"Collision​Volume"], #link(<t-ig_interface-LineOfSightEntityPosition>)[#"Line​Of​Sight​Entity​Position"].]

==== #"CollisionCuboid" #chip("structures", "structure") <t-ig_interface-CollisionCuboid>
#prose("Box")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("depth")], link(<t-ig_interface-RangeM>)[#"Range​M"], "Size along its x axis, forward (metres)",
  [#mono("width")], link(<t-ig_interface-RangeM>)[#"Range​M"], "Size along its y axis, right (metres)",
  [#mono("height")], link(<t-ig_interface-RangeM>)[#"Range​M"], "Size along its z axis, up (metres)",
)
#facts[Named by #link(<t-ig_interface-CollisionShape>)[#"Collision​Shape"].]

==== #"CollisionSegment" #chip("structures", "structure") <t-ig_interface-CollisionSegment>
#prose("Line fixed to its owner that collides with surfaces: the terrain and what stands on it, and the models of other entities (CIGI: Collision Detection Segment Definition). A probe out of a hull, a wing tip, a rotor blade, a wheel")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("id")], link(<t-u16>)[#"u16"], "Number of the segment in its request; of two with the same number the last one counts",
  [#mono("enabled")], link(<t-bool>)[#"bool"], "Off: not tested",
  [#mono("start")], link(<t-ig_interface-CartesianPosition>)[#"Cartesian​Position"], "One end, in the owner's axes (metres; x forward, y right, z up); distances count from here",
  [#mono("end")], link(<t-ig_interface-CartesianPosition>)[#"Cartesian​Position"], "The other end, in the owner's axes",
  [#mono("material​Mask")], link(<t-ig_interface-MaterialMask>)[#"Material​Mask"], "Kinds of things it collides with",
  [#mono("materials")], link(<t-ig_interface-MaterialList>)[#"Material​List"], "Only surfaces of these materials count; empty: every material",
)
#facts[Named by #link(<t-ig_interface-CollisionSegmentList>)[#"Collision​Segment​List"].]

==== #"CollisionSphere" #chip("structures", "structure") <t-ig_interface-CollisionSphere>
#prose("Sphere")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("radius")], link(<t-ig_interface-RangeM>)[#"Range​M"], "Radius (metres)",
)
#facts[Named by #link(<t-ig_interface-CollisionShape>)[#"Collision​Shape"].]

==== #"CollisionVolume" #chip("structures", "structure") <t-ig_interface-CollisionVolume>
#prose("Space fixed to its owner that collides with the volumes of other owners, never with surfaces (CIGI: Collision Detection Volume Definition)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("id")], link(<t-u16>)[#"u16"], "Number of the volume in its request; of two with the same number the last one counts",
  [#mono("enabled")], link(<t-bool>)[#"bool"], "Off: not tested, neither as its owner's nor against the volumes of others",
  [#mono("centre")], link(<t-ig_interface-CartesianPosition>)[#"Cartesian​Position"], "Its centre, in the owner's axes (metres; x forward, y right, z up)",
  [#mono("orientation")], link(<t-ig_interface-Orientation>)[#"Orientation"], "How it is turned from the owner's axes: yaw (positive right), then pitch (nose up), then roll (right side down)",
  [#mono("shape")], link(<t-ig_interface-CollisionShape>)[#"Collision​Shape"], "Sphere or box, and its size",
)
#facts[Named by #link(<t-ig_interface-CollisionVolumeList>)[#"Collision​Volume​List"].]

==== #"Color" #chip("structures", "structure") <t-ig_interface-Color>
#prose("Colour of a pixel")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("red")], link(<t-u8>)[#"u8"], "Red (0 .. 255)",
  [#mono("green")], link(<t-u8>)[#"u8"], "Green (0 .. 255)",
  [#mono("blue")], link(<t-u8>)[#"u8"], "Blue (0 .. 255)",
  [#mono("alpha")], link(<t-u8>)[#"u8"], "Opacity (0: transparent .. 255: opaque)",
)
#facts[Named by #link(<t-ig_interface-LineOfSight>)[#"Line​Of​Sight"].]

==== #"EntityHatHotRequest" #chip("structures", "structure") <t-ig_interface-EntityHatHotRequest>
#prose("HAT / HOT request at a point of an entity")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("entity​Name")], link(<t-string>)[#"string"], "Entity (its Sen object name, or its marking)",
  [#mono("offset")], link(<t-ig_interface-BodyOffset>)[#"Body​Offset"], "The point, from the entity's reference point (metres; x right, y forward, z up)",
  [#mono("type")], link(<t-ig_interface-HatHotRequestType>)[#"Hat​Hot​Request​Type"], "What to answer",
  [#mono("model​Points")], link(<t-ig_interface-HatHotModelPointList>)[#"Hat​Hot​Model​Point​List"], "Points of the entity also answered, each with this type (persistent requests only; requestHatHot ignores them); not set: the IG's own for an extended request, else none",
)
#facts[Named by #link(<t-ig_interface-EntityHatHotResponse>)[#"Entity​Hat​Hot​Response"], #link(<t-ig_interface-HatHotRequest>)[#"Hat​Hot​Request"].]

==== #"GeodeticHatHotRequest" #chip("structures", "structure") <t-ig_interface-GeodeticHatHotRequest>
#prose("HAT / HOT request at a point on the Earth")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("source")], link(<t-ig_interface-GeodeticPosition>)[#"Geodetic​Position"], "The point (WGS84); its height matters for the HAT only",
  [#mono("type")], link(<t-ig_interface-HatHotRequestType>)[#"Hat​Hot​Request​Type"], "What to answer",
  [#mono("height​Reference")], link(<t-ig_interface-HeightReference>)[#"Height​Reference"], "What the point's height is counted from; not set: the ellipsoid",
)
#facts[Named by #link(<t-ig_interface-GeodeticHatHotResponse>)[#"Geodetic​Hat​Hot​Response"], #link(<t-ig_interface-HatHotRequest>)[#"Hat​Hot​Request"].]

==== #"GeodeticPosition" #chip("structures", "structure") <t-ig_interface-GeodeticPosition>
#prose("Position on the Earth (WGS84)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("lat")], link(<t-ig_interface-LatitudeDeg>)[#"Latitude​Deg"], "Latitude (degrees, positive north)",
  [#mono("lon")], link(<t-ig_interface-LongitudeDeg>)[#"Longitude​Deg"], "Longitude (degrees, positive east)",
  [#mono("alt")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Height above the WGS84 ellipsoid (metres)",
)
#facts[Named by #link(<t-ig_interface-Airport>)[#"Airport"], #link(<t-ig_interface-AirportQuery>)[#"Airport​Query"], #link(<t-ig_interface-AirportSummary>)[#"Airport​Summary"], #link(<t-ig_interface-GeodeticHatHotRequest>)[#"Geodetic​Hat​Hot​Request"], #link(<t-ig_interface-GeodeticSituation>)[#"Geodetic​Situation"], #link(<t-ig_interface-RunwayDirection>)[#"Runway​Direction"], #link(<t-ig_interface-SegmentCollision>)[#"Segment​Collision"].]

==== #"GeodeticSituation" #chip("structures", "structure") <t-ig_interface-GeodeticSituation>
#prose("Position on the Earth and orientation")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("position")], link(<t-ig_interface-GeodeticPosition>)[#"Geodetic​Position"], "Position (WGS84)",
  [#mono("orientation")], link(<t-ig_interface-Orientation>)[#"Orientation"], "Orientation in the local north-east-down frame",
)
#facts[Named by #link(<t-ig_interface-AirportStart>)[#"Airport​Start"], #link(<t-ig_interface-RequestPosition>)[#"Request​Position"], #link(<t-iris-EntityExtension>)[#"iris.​Entity​Extension"].]

==== #"HatHotModelPoint" #chip("structures", "structure") <t-ig_interface-HatHotModelPoint>
#prose("Point of an entity's model, such as a wheel's contact point")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("name")], link(<t-string>)[#"string"], "Name of the point",
  [#mono("x")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Right of the entity's reference point (metres)",
  [#mono("y")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Forward of the entity's reference point (metres)",
  [#mono("z")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Above the entity's reference point (metres)",
)
#facts[Named by #link(<t-ig_interface-HatHotModelPointList>)[#"Hat​Hot​Model​Point​List"].]

==== #"HatHotResponseBody" #chip("structures", "structure") <t-ig_interface-HatHotResponseBody>
#prose("Answer to a HAT / HOT request, from the terrain loaded in the IG along the local vertical of the point (points far from the cameras may have no terrain loaded, or only coarse tiles)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("valid")], link(<t-bool>)[#"bool"], "Terrain was found under the point (and the entity exists); else nothing else is set",
  [#mono("hat")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Height of the point above the terrain (metres; negative: under it); set for hat and extended",
  [#mono("hot")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Height of the terrain above the WGS84 ellipsoid (metres); set for hot and extended",
  [#mono("material")], link(<t-ig_interface-Material>)[#"Material"], "Material of the terrain; set for extended",
  [#mono("normal")], link(<t-ig_interface-AzimAndElev>)[#"Azim​And​Elev"], "Normal of the terrain; set for extended",
  [#mono("hot​Mean​Sea​Level")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Height of the terrain above mean sea level (metres); set for hot and extended",
)
#facts[Named by #link(<t-ig_interface-EntityHatHotResponse>)[#"Entity​Hat​Hot​Response"], #link(<t-ig_interface-GeodeticHatHotResponse>)[#"Geodetic​Hat​Hot​Response"], #link(<t-ig_interface-HatHotResponseBodyList>)[#"Hat​Hot​Response​Body​List"], #link(<t-ig_interface-RequestManager>)[#"Request​Manager"].]

==== #"LineOfSight" #chip("structures", "structure") <t-ig_interface-LineOfSight>
#prose("One point where a line of sight hits something")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("entity​Collided")], link(<t-string>)[#"string"], "Entity hit (its Sen object name); not set: something else, or nothing",
  [#mono("visible")], link(<t-bool>)[#"bool"], "Nothing blocks the line of sight (segment: the destination is visible from the source)",
  [#mono("intersection")], link(<t-ig_interface-RequestPosition>)[#"Request​Position"], "Point hit, in the request's responseCoordinateSystem; not set: nothing hit",
  [#mono("range")], link(<t-ig_interface-RangeM>)[#"Range​M"], "Distance from the source to the point hit (metres); not set: nothing hit",
  [#mono("color")], link(<t-ig_interface-Color>)[#"Color"], "Colour of the surface hit; set for extended requests",
  [#mono("normal")], link(<t-ig_interface-AzimAndElev>)[#"Azim​And​Elev"], "Normal of the surface hit; set for extended requests",
  [#mono("material")], link(<t-ig_interface-Material>)[#"Material"], "Material of the surface hit; set for extended requests",
  [#mono("height​Mean​Sea​Level")], link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Height of the point hit above mean sea level (metres); not set: nothing hit",
  [#mono("point​On​Entity")], link(<t-ig_interface-LineOfSightEntityPosition>)[#"Line​Of​Sight​Entity​Position"], "Point hit in the axes of the entity hit; not set: no entity hit",
  [#mono("opacity")], link(<t-ig_interface-Opacity>)[#"Opacity"], "Opacity of the surface hit; set for extended requests",
)
#facts[Named by #link(<t-ig_interface-LineOfSightResponseList>)[#"Line​Of​Sight​Response​List"].]

==== #"LineOfSightEntityPosition" #chip("structures", "structure") <t-ig_interface-LineOfSightEntityPosition>
#prose("Point of an entity")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("name")], link(<t-string>)[#"string"], "Entity (its Sen object name)",
  [#mono("offset")], link(<t-ig_interface-CartesianPosition>)[#"Cartesian​Position"], "The point, from the entity's reference point (metres; x forward, y right, z up)",
)
#facts[Named by #link(<t-ig_interface-LineOfSight>)[#"Line​Of​Sight"], #link(<t-ig_interface-RequestPosition>)[#"Request​Position"].]

==== #"LineOfSightOptions" #chip("structures", "structure") <t-ig_interface-LineOfSightOptions>
#prose("How a one-off line of sight is made: what a persistent request has as properties")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("material​Mask")], link(<t-ig_interface-MaterialMask>)[#"Material​Mask"], "What the line of sight hits",
  [#mono("response​Coordinate​System")], link(<t-ig_interface-CoordinateSystemType>)[#"Coordinate​System​Type"], "Coordinate system of the points hit in the answer",
  [#mono("extended")], link(<t-bool>)[#"bool"], "The answer also carries the colour, opacity, normal and material of the surfaces hit",
  [#mono("height​Reference")], link(<t-ig_interface-HeightReference>)[#"Height​Reference"], "What the heights of the points given on the Earth are counted from",
  [#mono("all​Surfaces")], link(<t-bool>)[#"bool"], "Answer every surface along the line, not only up to the first that blocks it",
  [#mono("minimum​Opacity")], link(<t-ig_interface-Opacity>)[#"Opacity"], "Surfaces less opaque than this do not count (0: all count)",
  [#mono("hit​Destination​Entity")], link(<t-bool>)[#"bool"], "The entity the destination belongs to can block the line too",
)
#facts[Named by #link(<t-ig_interface-RequestManager>)[#"Request​Manager"].]

==== #"MaterialMask" #chip("structures", "structure") <t-ig_interface-MaterialMask>
#prose("What a line of sight hits (true) or passes through (false)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("object")], link(<t-bool>)[#"bool"], "Static objects",
  [#mono("building")], link(<t-bool>)[#"bool"], "Buildings",
  [#mono("biome​Tree")], link(<t-bool>)[#"bool"], "Trees",
  [#mono("biome​Bush")], link(<t-bool>)[#"bool"], "Bushes",
  [#mono("solid​Ground")], link(<t-bool>)[#"bool"], "Solid ground (terrain)",
  [#mono("water")], link(<t-bool>)[#"bool"], "Water surfaces",
  [#mono("particle")], link(<t-bool>)[#"bool"], "Particles (smoke, dust...)",
  [#mono("dynamic​Object")], link(<t-bool>)[#"bool"], "Moving objects (entities)",
  [#mono("streamed​Object")], link(<t-bool>)[#"bool"], "Objects streamed with the terrain",
  [#mono("soft​Ground")], link(<t-bool>)[#"bool"], "Soft ground (mud, snow...)",
)
#facts[Named by #link(<t-ig_interface-BaseLineOfSightRequest>)[#"Base​Line​Of​Sight​Request"], #link(<t-ig_interface-CollisionSegment>)[#"Collision​Segment"], #link(<t-ig_interface-LineOfSightOptions>)[#"Line​Of​Sight​Options"], #link(<t-ig_interface-RequestManager>)[#"Request​Manager"].]

==== #"Orientation" #chip("structures", "structure") <t-ig_interface-Orientation>
#prose("Attitude as yaw, then pitch, then roll (intrinsic Z-Y-X rotations) from the local north-east-down frame")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("yaw")], link(<t-ig_interface-YawDeg>)[#"Yaw​Deg"], "Turn about the down axis (degrees, positive right; 0: north)",
  [#mono("pitch")], link(<t-ig_interface-PitchDeg>)[#"Pitch​Deg"], "Turn about the new right axis (degrees, positive nose up)",
  [#mono("roll")], link(<t-ig_interface-RollDeg>)[#"Roll​Deg"], "Turn about the new forward axis (degrees, positive right side down)",
)
#facts[Named by #link(<t-ig_interface-CollisionVolume>)[#"Collision​Volume"], #link(<t-ig_interface-GeodeticSituation>)[#"Geodetic​Situation"].]

==== #"Runway" #chip("structures", "structure") <t-ig_interface-Runway>
#prose("Runway of an airport")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("first")], link(<t-ig_interface-RunwayDirection>)[#"Runway​Direction"], "One direction, the one with the lower number",
  [#mono("second")], link(<t-ig_interface-RunwayDirection>)[#"Runway​Direction"], "The opposite direction",
  [#mono("length")], link(<t-ig_interface-RunwayMeters>)[#"Runway​Meters"], "From one start to the other (metres)",
  [#mono("width")], link(<t-ig_interface-RunwayMeters>)[#"Runway​Meters"], "Width (metres; 0: not known)",
  [#mono("surface")], link(<t-string>)[#"string"], "Its surface as published, such as \"ASP\" (asphalt), \"CON\" (concrete) or \"GRS\" (grass)",
  [#mono("paved")], link(<t-bool>)[#"bool"], "The surface is asphalt or concrete",
  [#mono("lighted")], link(<t-bool>)[#"bool"], "It has lights",
  [#mono("measured")], link(<t-bool>)[#"bool"], "The heights are those of the terrain the IG shows, or showed there last; else they are the published ones",
  [#mono("profile")], link(<t-ig_interface-RunwayProfile>)[#"Runway​Profile"], "Heights above the WGS84 ellipsoid (metres) along it; empty while not measured",
)
#facts[Named by #link(<t-ig_interface-RunwayList>)[#"Runway​List"].]

==== #"RunwayDirection" #chip("structures", "structure") <t-ig_interface-RunwayDirection>
#prose("One of the two directions of a runway. An aircraft that takes off or lands in this direction begins at its start")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("name")], link(<t-string>)[#"string"], "What is painted on it, such as \"09\" or \"27R\"",
  [#mono("start")], link(<t-ig_interface-GeodeticPosition>)[#"Geodetic​Position"], "Middle of the edge where the runway begins (WGS84; its height as Runway.measured says)",
  [#mono("heading")], link(<t-ig_interface-TrueHeadingDeg>)[#"True​Heading​Deg"], "True heading of the runway in this direction (degrees, clockwise)",
  [#mono("displaced")], link(<t-ig_interface-RunwayMeters>)[#"Runway​Meters"], "Metres from the start to where one may land (0: right at the start)",
)
#facts[Named by #link(<t-ig_interface-Runway>)[#"Runway"].]

==== #"SegmentCollision" #chip("structures", "structure") <t-ig_interface-SegmentCollision>
#prose("Collision of a segment with a surface: the one nearest to the segment's start (CIGI: Collision Detection Segment Notification)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("segment​Id")], link(<t-u16>)[#"u16"], "The segment",
  [#mono("phase")], link(<t-ig_interface-CollisionPhase>)[#"Collision​Phase"], "New, still there or over",
  [#mono("contacted​Entity")], link(<t-string>)[#"string"], "Entity hit (its Sen object name); not set: the terrain or something on it",
  [#mono("material")], link(<t-ig_interface-Material>)[#"Material"], "Material of the surface hit",
  [#mono("distance")], link(<t-ig_interface-RangeM>)[#"Range​M"], "Distance from the segment's start to the point hit, along the segment (metres)",
  [#mono("position")], link(<t-ig_interface-GeodeticPosition>)[#"Geodetic​Position"], "The point hit (WGS84)",
  [#mono("normal")], link(<t-ig_interface-AzimAndElev>)[#"Azim​And​Elev"], "Normal of the surface hit",
)
#facts[Named by #link(<t-ig_interface-CollisionDetectionResponse>)[#"Collision​Detection​Response"], #link(<t-ig_interface-SegmentCollisionList>)[#"Segment​Collision​List"].]

==== #"VolumeCollision" #chip("structures", "structure") <t-ig_interface-VolumeCollision>
#prose("Collision of a volume with a volume of another owner (CIGI: Collision Detection Volume Notification)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("volume​Id")], link(<t-u16>)[#"u16"], "The volume",
  [#mono("phase")], link(<t-ig_interface-CollisionPhase>)[#"Collision​Phase"], "New, still there or over",
  [#mono("contacted​Entity")], link(<t-string>)[#"string"], "Owner of the other volume (its Sen object name); not set: a place on the Earth",
  [#mono("contacted​Request")], link(<t-string>)[#"string"], "Sen object name of the request that defines the other volume",
  [#mono("contacted​Volume​Id")], link(<t-u16>)[#"u16"], "The other volume",
)
#facts[Named by #link(<t-ig_interface-CollisionDetectionResponse>)[#"Collision​Detection​Response"], #link(<t-ig_interface-VolumeCollisionList>)[#"Volume​Collision​List"].]

#section("Enumerations", "enumerations")

#summary(
  (link(<t-ig_interface-AirportSize>)[#"Airport​Size"], "Size of an airport", <t-ig_interface-AirportSize>),
  (link(<t-ig_interface-CollisionPhase>)[#"Collision​Phase"], "Where a collision stands", <t-ig_interface-CollisionPhase>),
  (link(<t-ig_interface-CollisionReporting>)[#"Collision​Reporting"], "When the IG sends a collision event", <t-ig_interface-CollisionReporting>),
  (link(<t-ig_interface-CoordinateSystemType>)[#"Coordinate​System​Type"], "Coordinate system a position is given in", <t-ig_interface-CoordinateSystemType>),
  (link(<t-ig_interface-HatHotRequestType>)[#"Hat​Hot​Request​Type"], "What a HAT / HOT request asks for: the fields of its HatHotResponseBody that are set", <t-ig_interface-HatHotRequestType>),
  (link(<t-ig_interface-HeightReference>)[#"Height​Reference"], "What the heights of a request are counted from", <t-ig_interface-HeightReference>),
  (link(<t-ig_interface-Material>)[#"Material"], "Material of a surface. Iris reports what the tileset says each surface is made of (the nearest of these: roof tiles are clay, plaster cement, paving rock), water for its water, and unknown where the tileset does not say", <t-ig_interface-Material>),
)

==== #"AirportSize" #chip("enumerations", "enumeration") <t-ig_interface-AirportSize>
#prose("Size of an airport")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("small", [0]),
  ("medium", [1]),
  ("large", [2]),
)
#facts[Named by #link(<t-ig_interface-Airport>)[#"Airport"], #link(<t-ig_interface-AirportSummary>)[#"Airport​Summary"].]

==== #"CollisionPhase" #chip("enumerations", "enumeration") <t-ig_interface-CollisionPhase>
#prose("Where a collision stands")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("began", [0]),
  ("ongoing", [1]),
  ("ended", [2]),
)
#facts[Named by #link(<t-ig_interface-SegmentCollision>)[#"Segment​Collision"], #link(<t-ig_interface-VolumeCollision>)[#"Volume​Collision"].]

==== #"CollisionReporting" #chip("enumerations", "enumeration") <t-ig_interface-CollisionReporting>
#prose("When the IG sends a collision event")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("every​Frame", [0]),
  ("begin​And​End", [1]),
)
#facts[Named by #link(<t-ig_interface-CollisionDetectionRequest>)[#"Collision​Detection​Request"].]

==== #"CoordinateSystemType" #chip("enumerations", "enumeration") <t-ig_interface-CoordinateSystemType>
#prose("Coordinate system a position is given in")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("geodetic", [0]),
  ("entity", [1]),
)
#facts[Named by #link(<t-ig_interface-BaseLineOfSightRequest>)[#"Base​Line​Of​Sight​Request"], #link(<t-ig_interface-LineOfSightOptions>)[#"Line​Of​Sight​Options"], #link(<t-ig_interface-RequestManager>)[#"Request​Manager"].]

==== #"HatHotRequestType" #chip("enumerations", "enumeration") <t-ig_interface-HatHotRequestType>
#prose("What a HAT / HOT request asks for: the fields of its HatHotResponseBody that are set")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("hat", [0]),
  ("hot", [1]),
  ("extended", [2]),
)
#facts[Named by #link(<t-ig_interface-EntityHatHotRequest>)[#"Entity​Hat​Hot​Request"], #link(<t-ig_interface-GeodeticHatHotRequest>)[#"Geodetic​Hat​Hot​Request"].]

==== #"HeightReference" #chip("enumerations", "enumeration") <t-ig_interface-HeightReference>
#prose("What the heights of a request are counted from")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("ellipsoid", [0]),
  ("mean​Sea​Level", [1]),
)
#facts[Named by #link(<t-ig_interface-BaseLineOfSightRequest>)[#"Base​Line​Of​Sight​Request"], #link(<t-ig_interface-GeodeticHatHotRequest>)[#"Geodetic​Hat​Hot​Request"], #link(<t-ig_interface-LineOfSightOptions>)[#"Line​Of​Sight​Options"].]

==== #"Material" #chip("enumerations", "enumeration") <t-ig_interface-Material>
#prose("Material of a surface. Iris reports what the tileset says each surface is made of (the nearest of these: roof tiles are clay, plaster cement, paving rock), water for its water, and unknown where the tileset does not say")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("unknown", [0]),
  ("steel​Stainless", [1]),
  ("steel​Polished", [2]),
  ("steel​Oxidized", [3]),
  ("steel", [4]),
  ("iron​Polished", [5]),
  ("iron", [6]),
  ("brass​Polished", [7]),
  ("brass", [8]),
  ("copper​Polished", [9]),
  ("copper", [10]),
  ("aluminium​Polished", [11]),
  ("aluminium​Anonized", [12]),
  ("aluminium", [13]),
  ("metal​Polished", [14]),
  ("metal", [15]),
  ("metal​Painted", [16]),
  ("gravel", [17]),
  ("sand", [18]),
  ("sandstone", [19]),
  ("limestone", [20]),
  ("rock", [21]),
  ("ice", [22]),
  ("snow", [23]),
  ("clay", [24]),
  ("grass", [25]),
  ("soil", [26]),
  ("mud", [27]),
  ("wood​Bark", [28]),
  ("wood", [29]),
  ("rubber", [30]),
  ("paper", [31]),
  ("paint", [32]),
  ("plastic", [33]),
  ("marble", [34]),
  ("glass", [35]),
  ("acrylic", [36]),
  ("brick", [37]),
  ("concrete", [38]),
  ("asphalt", [39]),
  ("cement", [40]),
  ("fiberglass", [41]),
  ("fabric", [42]),
  ("skin", [43]),
  ("hair", [44]),
  ("water", [45]),
  ("sky", [46]),
  ("sun", [47]),
  ("vegetation​Generic", [48]),
  ("cloud", [49]),
  ("droplet", [50]),
  ("mist", [51]),
  ("dust​Soil", [52]),
  ("dust​Sand", [53]),
  ("dust​Silt", [54]),
  ("dust​Generic", [55]),
  ("smoke​Wood", [56]),
  ("smoke​Petroleum", [57]),
  ("smoke​Hexachloroethane", [58]),
  ("smoke​Generic", [59]),
  ("phosphorous", [60]),
  ("chaff", [61]),
  ("fire", [62]),
)
#facts[Named by #link(<t-ig_interface-HatHotResponseBody>)[#"Hat​Hot​Response​Body"], #link(<t-ig_interface-LineOfSight>)[#"Line​Of​Sight"], #link(<t-ig_interface-MaterialList>)[#"Material​List"], #link(<t-ig_interface-SegmentCollision>)[#"Segment​Collision"].]

#section("Variant records", "variants")

#summary(
  (link(<t-ig_interface-CollisionShape>)[#"Collision​Shape"], "Shape of a collision volume", <t-ig_interface-CollisionShape>),
  (link(<t-ig_interface-HatHotRequest>)[#"Hat​Hot​Request"], "HAT / HOT request at a point on the Earth or of an entity", <t-ig_interface-HatHotRequest>),
  (link(<t-ig_interface-RequestPosition>)[#"Request​Position"], "Point of a line of sight: on the Earth or of an entity", <t-ig_interface-RequestPosition>),
)

==== #"CollisionShape" #chip("variants", "variant") <t-ig_interface-CollisionShape>
#prose("Shape of a collision volume")
#sen-table(
  columns: (COL-NAME, 1fr),
  table.header([*Type*], [*Description*]),
  link(<t-ig_interface-CollisionSphere>)[#"Collision​Sphere"], "A sphere",
  link(<t-ig_interface-CollisionCuboid>)[#"Collision​Cuboid"], "A box",
)
#facts[Named by #link(<t-ig_interface-CollisionVolume>)[#"Collision​Volume"].]

==== #"HatHotRequest" #chip("variants", "variant") <t-ig_interface-HatHotRequest>
#prose("HAT / HOT request at a point on the Earth or of an entity")
#sen-table(
  columns: (COL-NAME, 1fr),
  table.header([*Type*], [*Description*]),
  link(<t-ig_interface-GeodeticHatHotRequest>)[#"Geodetic​Hat​Hot​Request"], "At a point on the Earth",
  link(<t-ig_interface-EntityHatHotRequest>)[#"Entity​Hat​Hot​Request"], "At a point of an entity",
)
#facts[Named by #link(<t-ig_interface-PersistentHatHotRequest>)[#"Persistent​Hat​Hot​Request"], #link(<t-ig_interface-RequestManager>)[#"Request​Manager"].]

==== #"RequestPosition" #chip("variants", "variant") <t-ig_interface-RequestPosition>
#prose("Point of a line of sight: on the Earth or of an entity")
#sen-table(
  columns: (COL-NAME, 1fr),
  table.header([*Type*], [*Description*]),
  link(<t-ig_interface-GeodeticSituation>)[#"Geodetic​Situation"], "On the Earth (only the position is used)",
  link(<t-ig_interface-LineOfSightEntityPosition>)[#"Line​Of​Sight​Entity​Position"], "Of an entity",
)
#facts[Named by #link(<t-ig_interface-BaseLineOfSightRequest>)[#"Base​Line​Of​Sight​Request"], #link(<t-ig_interface-CollisionDetectionRequest>)[#"Collision​Detection​Request"], #link(<t-ig_interface-LineOfSight>)[#"Line​Of​Sight"], #link(<t-ig_interface-LineOfSightSegmentRequest>)[#"Line​Of​Sight​Segment​Request"], #link(<t-ig_interface-RequestManager>)[#"Request​Manager"].]

#section("Arrays", "sequences")

#summary(
  (link(<t-ig_interface-AirportFrequencyList>)[#"Airport​Frequency​List"], "Radio frequencies of an airport", <t-ig_interface-AirportFrequencyList>),
  (link(<t-ig_interface-AirportSummaryList>)[#"Airport​Summary​List"], "Airports, the nearest first", <t-ig_interface-AirportSummaryList>),
  (link(<t-ig_interface-CollisionSegmentList>)[#"Collision​Segment​List"], "Lists of segments and volumes", <t-ig_interface-CollisionSegmentList>),
  (link(<t-ig_interface-CollisionVolumeList>)[#"Collision​Volume​List"], "", <t-ig_interface-CollisionVolumeList>),
  (link(<t-ig_interface-HatHotModelPointList>)[#"Hat​Hot​Model​Point​List"], "Model points of an entity (at most 10)", <t-ig_interface-HatHotModelPointList>),
  (link(<t-ig_interface-HatHotResponseBodyList>)[#"Hat​Hot​Response​Body​List"], "Answers for each model point (at most 10: IG models rarely define more contact points)", <t-ig_interface-HatHotResponseBodyList>),
  (link(<t-ig_interface-LineOfSightResponseList>)[#"Line​Of​Sight​Response​List"], "Points where a line of sight hits something", <t-ig_interface-LineOfSightResponseList>),
  (link(<t-ig_interface-MaterialList>)[#"Material​List"], "List of materials", <t-ig_interface-MaterialList>),
  (link(<t-ig_interface-RunwayList>)[#"Runway​List"], "Runways of an airport", <t-ig_interface-RunwayList>),
  (link(<t-ig_interface-RunwayProfile>)[#"Runway​Profile"], "Heights along a runway, evenly spaced from the start of its first direction to the start of its second one", <t-ig_interface-RunwayProfile>),
  (link(<t-ig_interface-SegmentCollisionList>)[#"Segment​Collision​List"], "Collisions going on", <t-ig_interface-SegmentCollisionList>),
  (link(<t-ig_interface-StringList>)[#"String​List"], "List of strings", <t-ig_interface-StringList>),
  (link(<t-ig_interface-VolumeCollisionList>)[#"Volume​Collision​List"], "", <t-ig_interface-VolumeCollisionList>),
)

==== #"AirportFrequencyList" #chip("sequences", "sequence") <t-ig_interface-AirportFrequencyList>
#prose("Radio frequencies of an airport")
#declared[#kw[sequence]\<#link(<t-ig_interface-AirportFrequency>)[#"Airport​Frequency"], #lit[24]\> #"Airport​Frequency​List"#";"]
#facts[Named by #link(<t-ig_interface-Airport>)[#"Airport"].]

==== #"AirportSummaryList" #chip("sequences", "sequence") <t-ig_interface-AirportSummaryList>
#prose("Airports, the nearest first")
#declared[#kw[sequence]\<#link(<t-ig_interface-AirportSummary>)[#"Airport​Summary"], #lit[64]\> #"Airport​Summary​List"#";"]
#facts[Named by #link(<t-ig_interface-AirportManager>)[#"Airport​Manager"].]

==== #"CollisionSegmentList" #chip("sequences", "sequence") <t-ig_interface-CollisionSegmentList>
#prose("Lists of segments and volumes")
#declared[#kw[sequence]\<#link(<t-ig_interface-CollisionSegment>)[#"Collision​Segment"]\> #"Collision​Segment​List"#";"]
#facts[Named by #link(<t-ig_interface-CollisionDetectionRequest>)[#"Collision​Detection​Request"].]

==== #"CollisionVolumeList" #chip("sequences", "sequence") <t-ig_interface-CollisionVolumeList>
#declared[#kw[sequence]\<#link(<t-ig_interface-CollisionVolume>)[#"Collision​Volume"]\> #"Collision​Volume​List"#";"]
#facts[Named by #link(<t-ig_interface-CollisionDetectionRequest>)[#"Collision​Detection​Request"].]

==== #"HatHotModelPointList" #chip("sequences", "sequence") <t-ig_interface-HatHotModelPointList>
#prose("Model points of an entity (at most 10)")
#declared[#kw[sequence]\<#link(<t-ig_interface-HatHotModelPoint>)[#"Hat​Hot​Model​Point"], #lit[10]\> #"Hat​Hot​Model​Point​List"#";"]
#facts[Named by #link(<t-ig_interface-EntityHatHotExtendedResponse>)[#"Entity​Hat​Hot​Extended​Response"], #link(<t-ig_interface-EntityHatHotRequest>)[#"Entity​Hat​Hot​Request"].]

==== #"HatHotResponseBodyList" #chip("sequences", "sequence") <t-ig_interface-HatHotResponseBodyList>
#prose("Answers for each model point (at most 10: IG models rarely define more contact points)")
#declared[#kw[sequence]\<#link(<t-ig_interface-HatHotResponseBody>)[#"Hat​Hot​Response​Body"], #lit[10]\> #"Hat​Hot​Response​Body​List"#";"]
#facts[Named by #link(<t-ig_interface-EntityHatHotExtendedResponse>)[#"Entity​Hat​Hot​Extended​Response"].]

==== #"LineOfSightResponseList" #chip("sequences", "sequence") <t-ig_interface-LineOfSightResponseList>
#prose("Points where a line of sight hits something")
#declared[#kw[sequence]\<#link(<t-ig_interface-LineOfSight>)[#"Line​Of​Sight"]\> #"Line​Of​Sight​Response​List"#";"]
#facts[Named by #link(<t-ig_interface-LineOfSightResponse>)[#"Line​Of​Sight​Response"], #link(<t-ig_interface-RequestManager>)[#"Request​Manager"].]

==== #"MaterialList" #chip("sequences", "sequence") <t-ig_interface-MaterialList>
#prose("List of materials")
#declared[#kw[sequence]\<#link(<t-ig_interface-Material>)[#"Material"]\> #"Material​List"#";"]
#facts[Named by #link(<t-ig_interface-CollisionSegment>)[#"Collision​Segment"].]

==== #"RunwayList" #chip("sequences", "sequence") <t-ig_interface-RunwayList>
#prose("Runways of an airport")
#declared[#kw[sequence]\<#link(<t-ig_interface-Runway>)[#"Runway"], #lit[12]\> #"Runway​List"#";"]
#facts[Named by #link(<t-ig_interface-Airport>)[#"Airport"].]

==== #"RunwayProfile" #chip("sequences", "sequence") <t-ig_interface-RunwayProfile>
#prose("Heights along a runway, evenly spaced from the start of its first direction to the start of its second one")
#declared[#kw[sequence]\<#link(<t-ig_interface-Metersf64>)[#"Metersf64"], #lit[33]\> #"Runway​Profile"#";"]
#facts[Named by #link(<t-ig_interface-Runway>)[#"Runway"].]

==== #"SegmentCollisionList" #chip("sequences", "sequence") <t-ig_interface-SegmentCollisionList>
#prose("Collisions going on")
#declared[#kw[sequence]\<#link(<t-ig_interface-SegmentCollision>)[#"Segment​Collision"]\> #"Segment​Collision​List"#";"]
#facts[Named by #link(<t-ig_interface-CollisionDetectionResponse>)[#"Collision​Detection​Response"].]

==== #"StringList" #chip("sequences", "sequence") <t-ig_interface-StringList>
#prose("List of strings")
#declared[#kw[sequence]\<#link(<t-string>)[#"string"]\> #"String​List"#";"]

==== #"VolumeCollisionList" #chip("sequences", "sequence") <t-ig_interface-VolumeCollisionList>
#declared[#kw[sequence]\<#link(<t-ig_interface-VolumeCollision>)[#"Volume​Collision"]\> #"Volume​Collision​List"#";"]
#facts[Named by #link(<t-ig_interface-CollisionDetectionResponse>)[#"Collision​Detection​Response"].]

#section("Quantities", "quantities")

#summary(
  (link(<t-ig_interface-AzimuthDeg>)[#"Azimuth​Deg"], "Azimuth of a direction (degrees, positive right / east)", <t-ig_interface-AzimuthDeg>),
  (link(<t-ig_interface-ElevationDeg>)[#"Elevation​Deg"], "Elevation of a direction (degrees, positive up)", <t-ig_interface-ElevationDeg>),
  (link(<t-ig_interface-GlideAngleDeg>)[#"Glide​Angle​Deg"], "Angle of an approach above the horizon (degrees)", <t-ig_interface-GlideAngleDeg>),
  (link(<t-ig_interface-LatitudeDeg>)[#"Latitude​Deg"], "Latitude (degrees, positive north)", <t-ig_interface-LatitudeDeg>),
  (link(<t-ig_interface-LongitudeDeg>)[#"Longitude​Deg"], "Longitude (degrees, positive east)", <t-ig_interface-LongitudeDeg>),
  (link(<t-ig_interface-Metersf64>)[#"Metersf64"], "Quantities: lengths Height, coordinate or offset (metres, any sign)", <t-ig_interface-Metersf64>),
  (link(<t-ig_interface-NormalAzimuthDeg>)[#"Normal​Azimuth​Deg"], "Azimuth of a surface normal from true north (degrees, clockwise)", <t-ig_interface-NormalAzimuthDeg>),
  (link(<t-ig_interface-NormalElevationDeg>)[#"Normal​Elevation​Deg"], "Elevation of a surface normal above the local horizon (degrees; 90: flat ground)", <t-ig_interface-NormalElevationDeg>),
  (link(<t-ig_interface-Opacity>)[#"Opacity"], "Opacity (0: transparent .. 1: opaque)", <t-ig_interface-Opacity>),
  (link(<t-ig_interface-PitchDeg>)[#"Pitch​Deg"], "Pitch angle (degrees, positive nose up)", <t-ig_interface-PitchDeg>),
  (link(<t-ig_interface-RangeM>)[#"Range​M"], "Distance along a line of sight (metres, >= 0)", <t-ig_interface-RangeM>),
  (link(<t-ig_interface-RequestUpdatePeriod>)[#"Request​Update​Period"], "Quantities: other Period of a persistent request (frames of the IG, >= 1)", <t-ig_interface-RequestUpdatePeriod>),
  (link(<t-ig_interface-RollDeg>)[#"Roll​Deg"], "Quantities: angles Roll angle (degrees, positive right side down)", <t-ig_interface-RollDeg>),
  (link(<t-ig_interface-RunwayMeters>)[#"Runway​Meters"], "Quantities Length along a runway, or its width (metres, >= 0)", <t-ig_interface-RunwayMeters>),
  (link(<t-ig_interface-TrueHeadingDeg>)[#"True​Heading​Deg"], "Heading from true north (degrees, clockwise)", <t-ig_interface-TrueHeadingDeg>),
  (link(<t-ig_interface-YawDeg>)[#"Yaw​Deg"], "Yaw angle (degrees, positive right)", <t-ig_interface-YawDeg>),
)

==== #"AzimuthDeg" #chip("quantities", "quantity") <t-ig_interface-AzimuthDeg>
#prose("Azimuth of a direction (degrees, positive right / east)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Azimuth​Deg"#";"#text(fill: luma(140), "// min -180, max 180")]
#facts[Named by #link(<t-ig_interface-LineOfSightVectorRequest>)[#"Line​Of​Sight​Vector​Request"], #link(<t-ig_interface-RequestManager>)[#"Request​Manager"].]

==== #"ElevationDeg" #chip("quantities", "quantity") <t-ig_interface-ElevationDeg>
#prose("Elevation of a direction (degrees, positive up)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Elevation​Deg"#";"#text(fill: luma(140), "// min -90, max 90")]
#facts[Named by #link(<t-ig_interface-LineOfSightVectorRequest>)[#"Line​Of​Sight​Vector​Request"], #link(<t-ig_interface-RequestManager>)[#"Request​Manager"].]

==== #"GlideAngleDeg" #chip("quantities", "quantity") <t-ig_interface-GlideAngleDeg>
#prose("Angle of an approach above the horizon (degrees)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Glide​Angle​Deg"#";"#text(fill: luma(140), "// min 0, max 20")]
#facts[Named by #link(<t-ig_interface-AirportManager>)[#"Airport​Manager"].]

==== #"LatitudeDeg" #chip("quantities", "quantity") <t-ig_interface-LatitudeDeg>
#prose("Latitude (degrees, positive north)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Latitude​Deg"#";"#text(fill: luma(140), "// min -90, max 90")]
#facts[Named by #link(<t-ig_interface-GeodeticPosition>)[#"Geodetic​Position"], #link(<t-ig_interface-RequestManager>)[#"Request​Manager"].]

==== #"LongitudeDeg" #chip("quantities", "quantity") <t-ig_interface-LongitudeDeg>
#prose("Longitude (degrees, positive east)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Longitude​Deg"#";"#text(fill: luma(140), "// min -180, max 180")]
#facts[Named by #link(<t-ig_interface-GeodeticPosition>)[#"Geodetic​Position"], #link(<t-ig_interface-RequestManager>)[#"Request​Manager"].]

==== #"Metersf64" #chip("quantities", "quantity") <t-ig_interface-Metersf64>
#prose("Quantities: lengths Height, coordinate or offset (metres, any sign)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"m"$)\> #"Metersf64"#";"]
#facts[Named by #link(<t-ig_interface-BodyOffset>)[#"Body​Offset"], #link(<t-ig_interface-CartesianPosition>)[#"Cartesian​Position"], #link(<t-ig_interface-GeodeticPosition>)[#"Geodetic​Position"], #link(<t-ig_interface-HatHotModelPoint>)[#"Hat​Hot​Model​Point"], #link(<t-ig_interface-HatHotResponseBody>)[#"Hat​Hot​Response​Body"], #link(<t-ig_interface-LineOfSight>)[#"Line​Of​Sight"], #link(<t-ig_interface-RequestManager>)[#"Request​Manager"], #link(<t-ig_interface-RunwayProfile>)[#"Runway​Profile"].]

==== #"NormalAzimuthDeg" #chip("quantities", "quantity") <t-ig_interface-NormalAzimuthDeg>
#prose("Azimuth of a surface normal from true north (degrees, clockwise)")
#declared[#kw[quantity]\<#link(<t-f32>)[#"f32"], #lit($"°"$)\> #"Normal​Azimuth​Deg"#";"#text(fill: luma(140), "// min 0, max 360")]
#facts[Named by #link(<t-ig_interface-AzimAndElev>)[#"Azim​And​Elev"].]

==== #"NormalElevationDeg" #chip("quantities", "quantity") <t-ig_interface-NormalElevationDeg>
#prose("Elevation of a surface normal above the local horizon (degrees; 90: flat ground)")
#declared[#kw[quantity]\<#link(<t-f32>)[#"f32"], #lit($"°"$)\> #"Normal​Elevation​Deg"#";"#text(fill: luma(140), "// min -90, max 90")]
#facts[Named by #link(<t-ig_interface-AzimAndElev>)[#"Azim​And​Elev"].]

==== #"Opacity" #chip("quantities", "quantity") <t-ig_interface-Opacity>
#prose("Opacity (0: transparent .. 1: opaque)")
#declared[#kw[quantity]\<#link(<t-f32>)[#"f32"]\> #"Opacity"#";"#text(fill: luma(140), "// min 0, max 1")]
#facts[Named by #link(<t-ig_interface-BaseLineOfSightRequest>)[#"Base​Line​Of​Sight​Request"], #link(<t-ig_interface-LineOfSight>)[#"Line​Of​Sight"], #link(<t-ig_interface-LineOfSightOptions>)[#"Line​Of​Sight​Options"].]

==== #"PitchDeg" #chip("quantities", "quantity") <t-ig_interface-PitchDeg>
#prose("Pitch angle (degrees, positive nose up)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Pitch​Deg"#";"#text(fill: luma(140), "// min -90, max 90")]
#facts[Named by #link(<t-ig_interface-Orientation>)[#"Orientation"].]

==== #"RangeM" #chip("quantities", "quantity") <t-ig_interface-RangeM>
#prose("Distance along a line of sight (metres, >= 0)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"m"$)\> #"Range​M"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-ig_interface-CollisionCuboid>)[#"Collision​Cuboid"], #link(<t-ig_interface-CollisionSphere>)[#"Collision​Sphere"], #link(<t-ig_interface-LineOfSight>)[#"Line​Of​Sight"], #link(<t-ig_interface-LineOfSightVectorRequest>)[#"Line​Of​Sight​Vector​Request"], #link(<t-ig_interface-RequestManager>)[#"Request​Manager"], #link(<t-ig_interface-SegmentCollision>)[#"Segment​Collision"].]

==== #"RequestUpdatePeriod" #chip("quantities", "quantity") <t-ig_interface-RequestUpdatePeriod>
#prose("Quantities: other Period of a persistent request (frames of the IG, >= 1)")
#declared[#kw[quantity]\<#link(<t-u16>)[#"u16"]\> #"Request​Update​Period"#";"#text(fill: luma(140), "// min 1, max 65535")]
#facts[Named by #link(<t-ig_interface-BaseLineOfSightRequest>)[#"Base​Line​Of​Sight​Request"], #link(<t-ig_interface-PersistentHatHotRequest>)[#"Persistent​Hat​Hot​Request"].]

==== #"RollDeg" #chip("quantities", "quantity") <t-ig_interface-RollDeg>
#prose("Quantities: angles Roll angle (degrees, positive right side down)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Roll​Deg"#";"#text(fill: luma(140), "// min -180, max 180")]
#facts[Named by #link(<t-ig_interface-Orientation>)[#"Orientation"].]

==== #"RunwayMeters" #chip("quantities", "quantity") <t-ig_interface-RunwayMeters>
#prose("Quantities Length along a runway, or its width (metres, >= 0)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"m"$)\> #"Runway​Meters"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-ig_interface-AirportManager>)[#"Airport​Manager"], #link(<t-ig_interface-AirportQuery>)[#"Airport​Query"], #link(<t-ig_interface-AirportStart>)[#"Airport​Start"], #link(<t-ig_interface-AirportSummary>)[#"Airport​Summary"], #link(<t-ig_interface-Runway>)[#"Runway"], #link(<t-ig_interface-RunwayDirection>)[#"Runway​Direction"].]

==== #"TrueHeadingDeg" #chip("quantities", "quantity") <t-ig_interface-TrueHeadingDeg>
#prose("Heading from true north (degrees, clockwise)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"True​Heading​Deg"#";"#text(fill: luma(140), "// min 0, max 360")]
#facts[Named by #link(<t-ig_interface-RunwayDirection>)[#"Runway​Direction"].]

==== #"YawDeg" #chip("quantities", "quantity") <t-ig_interface-YawDeg>
#prose("Yaw angle (degrees, positive right)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Yaw​Deg"#";"#text(fill: luma(140), "// min -180, max 180")]
#facts[Named by #link(<t-ig_interface-Orientation>)[#"Orientation"].]

#section("Optionals", "optionals")

#summary(
  (link(<t-ig_interface-MaybeAirport>)[#"Maybe​Airport"], "Optional for Airport", <t-ig_interface-MaybeAirport>),
  (link(<t-ig_interface-MaybeAirportStart>)[#"Maybe​Airport​Start"], "Optional for AirportStart: not set if there is no such airport or runway", <t-ig_interface-MaybeAirportStart>),
  (link(<t-ig_interface-MaybeAzimAndElev>)[#"Maybe​Azim​And​Elev"], "Optional for AzimAndElev", <t-ig_interface-MaybeAzimAndElev>),
  (link(<t-ig_interface-MaybeColor>)[#"Maybe​Color"], "Optional for Color", <t-ig_interface-MaybeColor>),
  (link(<t-ig_interface-MaybeEntityName>)[#"Maybe​Entity​Name"], "Optional for an entity's Sen object name", <t-ig_interface-MaybeEntityName>),
  (link(<t-ig_interface-MaybeEntityPosition>)[#"Maybe​Entity​Position"], "Optional for LineOfSightEntityPosition", <t-ig_interface-MaybeEntityPosition>),
  (link(<t-ig_interface-MaybeFrameNumber>)[#"Maybe​Frame​Number"], "Optional for a frame number", <t-ig_interface-MaybeFrameNumber>),
  (link(<t-ig_interface-MaybeGeodeticSituation>)[#"Maybe​Geodetic​Situation"], "Optional for GeodeticSituation", <t-ig_interface-MaybeGeodeticSituation>),
  (link(<t-ig_interface-MaybeHatHotModelPointList>)[#"Maybe​Hat​Hot​Model​Point​List"], "Optional for HatHotModelPointList", <t-ig_interface-MaybeHatHotModelPointList>),
  (link(<t-ig_interface-MaybeHeightReference>)[#"Maybe​Height​Reference"], "Optional for HeightReference", <t-ig_interface-MaybeHeightReference>),
  (link(<t-ig_interface-MaybeIntersection>)[#"Maybe​Intersection"], "Optional for RequestPosition", <t-ig_interface-MaybeIntersection>),
  (link(<t-ig_interface-MaybeMaterial>)[#"Maybe​Material"], "Optional for Material", <t-ig_interface-MaybeMaterial>),
  (link(<t-ig_interface-MaybeMetersf64>)[#"Maybe​Metersf64"], "Optionals Optional for Metersf64", <t-ig_interface-MaybeMetersf64>),
  (link(<t-ig_interface-MaybeOpacity>)[#"Maybe​Opacity"], "Optional for Opacity", <t-ig_interface-MaybeOpacity>),
  (link(<t-ig_interface-MaybeRangeM>)[#"Maybe​Range​M"], "Optional for RangeM", <t-ig_interface-MaybeRangeM>),
)

==== #"MaybeAirport" #chip("optionals", "optional") <t-ig_interface-MaybeAirport>
#prose("Optional for Airport")
#declared[#kw[optional]\<#link(<t-ig_interface-Airport>)[#"Airport"]\> #"Maybe​Airport"#";"]

==== #"MaybeAirportStart" #chip("optionals", "optional") <t-ig_interface-MaybeAirportStart>
#prose("Optional for AirportStart: not set if there is no such airport or runway")
#declared[#kw[optional]\<#link(<t-ig_interface-AirportStart>)[#"Airport​Start"]\> #"Maybe​Airport​Start"#";"]

==== #"MaybeAzimAndElev" #chip("optionals", "optional") <t-ig_interface-MaybeAzimAndElev>
#prose("Optional for AzimAndElev")
#declared[#kw[optional]\<#link(<t-ig_interface-AzimAndElev>)[#"Azim​And​Elev"]\> #"Maybe​Azim​And​Elev"#";"]

==== #"MaybeColor" #chip("optionals", "optional") <t-ig_interface-MaybeColor>
#prose("Optional for Color")
#declared[#kw[optional]\<#link(<t-ig_interface-Color>)[#"Color"]\> #"Maybe​Color"#";"]

==== #"MaybeEntityName" #chip("optionals", "optional") <t-ig_interface-MaybeEntityName>
#prose("Optional for an entity's Sen object name")
#declared[#kw[optional]\<#link(<t-string>)[#"string"]\> #"Maybe​Entity​Name"#";"]

==== #"MaybeEntityPosition" #chip("optionals", "optional") <t-ig_interface-MaybeEntityPosition>
#prose("Optional for LineOfSightEntityPosition")
#declared[#kw[optional]\<#link(<t-ig_interface-LineOfSightEntityPosition>)[#"Line​Of​Sight​Entity​Position"]\> #"Maybe​Entity​Position"#";"]

==== #"MaybeFrameNumber" #chip("optionals", "optional") <t-ig_interface-MaybeFrameNumber>
#prose("Optional for a frame number")
#declared[#kw[optional]\<#link(<t-u32>)[#"u32"]\> #"Maybe​Frame​Number"#";"]

==== #"MaybeGeodeticSituation" #chip("optionals", "optional") <t-ig_interface-MaybeGeodeticSituation>
#prose("Optional for GeodeticSituation")
#declared[#kw[optional]\<#link(<t-ig_interface-GeodeticSituation>)[#"Geodetic​Situation"]\> #"Maybe​Geodetic​Situation"#";"]

==== #"MaybeHatHotModelPointList" #chip("optionals", "optional") <t-ig_interface-MaybeHatHotModelPointList>
#prose("Optional for HatHotModelPointList")
#declared[#kw[optional]\<#link(<t-ig_interface-HatHotModelPointList>)[#"Hat​Hot​Model​Point​List"]\> #"Maybe​Hat​Hot​Model​Point​List"#";"]

==== #"MaybeHeightReference" #chip("optionals", "optional") <t-ig_interface-MaybeHeightReference>
#prose("Optional for HeightReference")
#declared[#kw[optional]\<#link(<t-ig_interface-HeightReference>)[#"Height​Reference"]\> #"Maybe​Height​Reference"#";"]

==== #"MaybeIntersection" #chip("optionals", "optional") <t-ig_interface-MaybeIntersection>
#prose("Optional for RequestPosition")
#declared[#kw[optional]\<#link(<t-ig_interface-RequestPosition>)[#"Request​Position"]\> #"Maybe​Intersection"#";"]

==== #"MaybeMaterial" #chip("optionals", "optional") <t-ig_interface-MaybeMaterial>
#prose("Optional for Material")
#declared[#kw[optional]\<#link(<t-ig_interface-Material>)[#"Material"]\> #"Maybe​Material"#";"]

==== #"MaybeMetersf64" #chip("optionals", "optional") <t-ig_interface-MaybeMetersf64>
#prose("Optionals Optional for Metersf64")
#declared[#kw[optional]\<#link(<t-ig_interface-Metersf64>)[#"Metersf64"]\> #"Maybe​Metersf64"#";"]

==== #"MaybeOpacity" #chip("optionals", "optional") <t-ig_interface-MaybeOpacity>
#prose("Optional for Opacity")
#declared[#kw[optional]\<#link(<t-ig_interface-Opacity>)[#"Opacity"]\> #"Maybe​Opacity"#";"]

==== #"MaybeRangeM" #chip("optionals", "optional") <t-ig_interface-MaybeRangeM>
#prose("Optional for RangeM")
#declared[#kw[optional]\<#link(<t-ig_interface-RangeM>)[#"Range​M"]\> #"Maybe​Range​M"#";"]

= #"iris"

#prose[171 types.]

#section("Object classes", "classes")

#summary(
  (link(<t-iris-AttachView>)[#"Attach​View"], "View attached to an entity: it moves and turns with it", <t-iris-AttachView>),
  (link(<t-iris-BaseSensor>)[#"Base​Sensor"], "Base Sensor object. Interface from which ElectroOpticSensor and InfraredSensor inherit. A sensor is what a view sees through: the host publishes a sensor object and names it in a view's sensorObject, and Iris renders that view as the sensor would see it. Several views can share one sensor. A sensor object holds the sensor's settings only: what Iris makes of them is published by Iris in each view's ViewFeedback.", <t-iris-BaseSensor>),
  (link(<t-iris-BaseView>)[#"Base​View"], "Base View object. Interface from which AttachView, FreeView and GimbalView inherit. Views are the cameras Iris renders: the host publishes them, one object per view, on a bus Iris queries (ig.env by default), and DisplayConfiguration.viewports places them in the window. What Iris makes of each view is published by Iris as its ViewFeedback.", <t-iris-BaseView>),
  (link(<t-iris-BuildingManager>)[#"Building​Manager"], "The single buildings of the tileset's detailed districts: which one is at a place or on a line of sight, and whether it stands intact, damaged or collapsed. Published by Iris on its publish bus as \"buildings\". The buildings of other tiles have no identity.", <t-iris-BuildingManager>),
  (link(<t-iris-ChannelGroup>)[#"Channel​Group"], "The computers that show one scene together, each its part of it (the multiChannel configuration). Published by the main one on its publish bus as \"channels\"; a computer that runs alone has none.", <t-iris-ChannelGroup>),
  (link(<t-iris-DisplayConfiguration>)[#"Display​Configuration"], "Where the views go in Iris' window. Published by Iris on its publish bus as \"display\"; the host writes it to change the layout.", <t-iris-DisplayConfiguration>),
  (link(<t-iris-ElectroOpticSensor>)[#"Electro​Optic​Sensor"], "Simulated electro-optical camera (the iris_eo module): the image of the views that name it in sensorObject is made as such a camera would make it (lens, sensor, gain control, video). Published by the host.", <t-iris-ElectroOpticSensor>),
  (link(<t-iris-EntityExtension>)[#"Entity​Extension"], "Settings of one entity that its RPR object does not carry. Published by the host (or by Iris, see IrisControl.createEntityExtension) as \"<entity>_extension\". Iris tracks them but does not apply them to the rendering yet.", <t-iris-EntityExtension>),
  (link(<t-iris-FreeView>)[#"Free​View"], "View at a fixed place on the Earth, attached to no entity", <t-iris-FreeView>),
  (link(<t-iris-GimbalView>)[#"Gimbal​View"], "View through a pan / tilt gimbal on an entity (the iris_gimbal module): the camera turns with the configured rates and accelerations, within angle limits, stabilised or not. The host says what to do (function) and may steer it (joystick); Iris moves the gimbal. The mount is at `position` on the entity, its axes the entity's.", <t-iris-GimbalView>),
  (link(<t-iris-InfraredSensor>)[#"Infrared​Sensor"], "Thermal infrared camera (the iris_ir module): the views that name it in sensorObject show the scene's thermal image (temperatures from a heat model of the day, radiance in the band through the air, the detector and its processing). Published by the host.", <t-iris-InfraredSensor>),
  (link(<t-iris-IrisControl>)[#"Iris​Control"], "Iris' control object: what Iris shows, where it takes its objects from, and its configuration. Published by Iris on its publish bus as \"control\".", <t-iris-IrisControl>),
  (link(<t-iris-IrisStatus>)[#"Iris​Status"], "How Iris runs. Published by Iris on its publish bus as \"status\", updated twice a second while IrisControl.enableStatus is on.", <t-iris-IrisStatus>),
  (link(<t-iris-PlaceNames>)[#"Place​Names"], "The names of the tileset: what the place at a point is called, and the names drawn over the picture. Published by Iris on its publish bus as \"places\"", <t-iris-PlaceNames>),
  (link(<t-iris-VideoStream>)[#"Video​Stream"], "Live video of one of Iris' pictures (the godot_streaming module), published by Iris on its publish bus as \"stream_<source>\": the window (\"window\", what the screen shows, UI included), the free-fly camera (\"free\", its own render without UI) or a view (its name). Each frame carries SEI metadata (JSON: unix time in ns, frame number, camera position and attitude).", <t-iris-VideoStream>),
  (link(<t-iris-ViewFeedback>)[#"View​Feedback"], "What Iris makes of one of the host's views. Published by Iris on its publish bus as \"<view>_feedback\" for every view it renders, and removed with the view.", <t-iris-ViewFeedback>),
  (link(<t-iris-WeatherDetails>)[#"Weather​Details"], "What netn.Weather and its kin have no words for. Published by the host on a bus Iris queries (ig.env by default). It holds for the whole scene and is applied together with the netn conditions; with several of these objects the first one counts", <t-iris-WeatherDetails>),
  (link(<t-iris-WildfireManager>)[#"Wildfire​Manager"], "Wildfires: fronts that run over what grows there, with the wind (EnvironmentControl's) and up the slopes, and the land they burnt. Shown by day, at night and to infrared cameras. Published by Iris on its publish bus as \"wildfires\".", <t-iris-WildfireManager>),
)

==== #"AttachView" #chip("classes", "class") <t-iris-AttachView>
#prose("View attached to an entity: it moves and turns with it")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("entity")], link(<t-string>)[#"string"], [RO D C], "Entity the view is attached to (its Sen object name, or its marking); the view waits while it is not there",
  [#mono("situation")], link(<t-iris-Situation>)[#"Situation"], [RO D BE], "Position (x forward, y right, z up) and orientation (yaw, pitch, roll) of the view in the entity's coordinate system",
)

==== #"BaseSensor" #chip("classes", "class") <t-iris-BaseSensor>
#prose("Base Sensor object. Interface from which ElectroOpticSensor and InfraredSensor inherit. A sensor is what a view sees through: the host publishes a sensor object and names it in a view's sensorObject, and Iris renders that view as the sensor would see it. Several views can share one sensor. A sensor object holds the sensor's settings only: what Iris makes of them is published by Iris in each view's ViewFeedback.")

==== #"BaseView" #chip("classes", "class") <t-iris-BaseView>
#prose("Base View object. Interface from which AttachView, FreeView and GimbalView inherit. Views are the cameras Iris renders: the host publishes them, one object per view, on a bus Iris queries (ig.env by default), and DisplayConfiguration.viewports places them in the window. What Iris makes of each view is published by Iris as its ViewFeedback.")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("fov")], link(<t-iris-FoV>)[#"Fo​V"], [RO D BE], "Field of view; not set: the sensor's, else Iris' default",
  [#mono("clip")], link(<t-iris-Clip>)[#"Clip"], [RO D BE], "Near and far planes; not set: Iris' own",
  [#mono("mirror")], link(<t-iris-MirrorMode>)[#"Mirror​Mode"], [RO D BE], "Mirroring of the image",
  [#mono("sensor​Object")], link(<t-string>)[#"string"], [RO D C], "Sen name of the sensor the view sees through (an ElectroOpticSensor or an InfraredSensor the host publishes); empty: the plain image",
  [#mono("glass")], link(<t-iris-ViewGlass>)[#"View​Glass"], [RO D BE], "Glass before the view, on which rain falls; not set: a lens. An infrared sensor has none",
)

==== #"BuildingManager" #chip("classes", "class") <t-iris-BuildingManager>
#prose("The single buildings of the tileset's detailed districts: which one is at a place or on a line of sight, and whether it stands intact, damaged or collapsed. Published by Iris on its publish bus as \"buildings\". The buildings of other tiles have no identity.")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("building​Count")], link(<t-u32>)[#"u32"], [RO D C], "Buildings with an identity in the tileset (0 until its list has been read)",
  [#mono("changed​Buildings")], link(<t-iris-ChangedBuildings>)[#"Changed​Buildings"], [RO D C], "Buildings that are not intact",
  [#mono("detonation​Damage")], link(<t-bool>)[#"bool"], [RW D BE], "Explosions (MunitionDetonation events) damage the buildings they reach",
)
#sen-table(
  columns: (COL-NAME, 0.766667fr, 1fr),
  table.header([*Method*], [*Signature*], [*Description*]),
  [#mono("get​Building")], [#mono[(#"ref": #link(<t-string>)[#"string"]) \u{2192} #link(<t-iris-BuildingInfo>)[#"Building​Info"]]], "The building with this key; not set when there is none",
  [#mono("get​Building​At")], [#mono[(#"position": #link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"]) \u{2192} #link(<t-iris-BuildingInfo>)[#"Building​Info"]]], "The building that covers a point of the map; not set when there is none. The height of the point does not matter",
  [#mono("get​Building​On​Line")], [#mono[(#"source": #link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"], #"destination": #link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"]) \u{2192} #link(<t-iris-BuildingInfo>)[#"Building​Info"]]], "The first thing on the line from source to destination, if it is a building; not set when it is something else, or nothing. Seen on the tiles loaded, as line of sight requests are",
  [#mono("get​Buildings​Near")], [#mono[(#"position": #link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"], #"radius": #link(<t-iris-DistanceM>)[#"Distance​M"]) \u{2192} #link(<t-iris-BuildingList>)[#"Building​List"]]], "The buildings within a distance of a point of the map, the nearest first (at most 1000)",
  [#mono("set​Building​State")], [#mono[(#"ref": #link(<t-string>)[#"string"], #"state": #link(<t-iris-BuildingState>)[#"Building​State"]) \u{2192} #link(<t-string>)[#"string"]]], "Shows a building in another state. Fails if there is no such building or it has no such state",
  [#mono("reset​Buildings")], [#mono[()]], "Makes every building intact again",
)
#sen-table(
  columns: (COL-NAME, 1fr, 1fr),
  table.header([*Event*], [*Payload*], [*Description*]),
  [#mono("building​Changed")], [#mono[(#"ref": #link(<t-string>)[#"string"], #"state": #link(<t-iris-BuildingState>)[#"Building​State"], #"previous": #link(<t-iris-BuildingState>)[#"Building​State"])]], "A building was given another state, by a host or an explosion",
)

==== #"ChannelGroup" #chip("classes", "class") <t-iris-ChannelGroup>
#prose("The computers that show one scene together, each its part of it (the multiChannel configuration). Published by the main one on its publish bus as \"channels\"; a computer that runs alone has none.")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("main​Channel")], link(<t-string>)[#"string"], [RO S BE], "Name of the main computer's own channel",
  [#mono("channels")], link(<t-iris-ChannelInfos>)[#"Channel​Infos"], [RO D C], "The other computers: those of the configuration, and any other that connected",
  [#mono("frame​Lock")], link(<t-bool>)[#"bool"], [RW D BE], "All computers draw a frame at the same moment, at the pace of the slowest; off: each draws the newest situation when it is ready",
)

==== #"DisplayConfiguration" #chip("classes", "class") <t-iris-DisplayConfiguration>
#prose("Where the views go in Iris' window. Published by Iris on its publish bus as \"display\"; the host writes it to change the layout.")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("viewports")], link(<t-iris-Viewports>)[#"Viewports"], [RW D C], "Rectangles of the window and the view each shows. A view in none is not drawn; empty (or none of its cameras exists): Iris' automatic layout",
  [#mono("window​Size")], link(<t-iris-ScreenSize>)[#"Screen​Size"], [RW D BE], "Size of the window the viewports refer to (pixels); the viewports are scaled to the real window",
  [#mono("window​Position")], link(<t-iris-ScreenPosition>)[#"Screen​Position"], [RW D BE], "Position of the window's top left corner on the desktop (pixels)",
)

==== #"ElectroOpticSensor" #chip("classes", "class") <t-iris-ElectroOpticSensor>
#prose("Simulated electro-optical camera (the iris_eo module): the image of the views that name it in sensorObject is made as such a camera would make it (lens, sensor, gain control, video). Published by the host.")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("focal​Length​Mm")], link(<t-iris-Millimeters>)[#"Millimeters"], [RO D BE], "Zoom as a focal length (millimetres, clamped to the lens' range, see the feedback); 0: zoom from horizontalFovDeg",
  [#mono("horizontal​Fov​Deg")], link(<t-iris-FieldOfViewDeg>)[#"Field​Of​View​Deg"], [RO D BE], "Zoom as a horizontal field of view (degrees), used while focalLengthMm is 0; both 0: the shortest focal length. Ignored while the view sets its fov",
  [#mono("focus​Distance​M")], link(<t-iris-DistanceM>)[#"Distance​M"], [RO D BE], "Distance in focus (metres); 0: autofocus",
  [#mono("gain​Mode")], link(<t-iris-EoGainMode>)[#"Eo​Gain​Mode"], [RO D BE], "Automatic or manual gain and exposure",
  [#mono("manual​Gain​Db")], link(<t-iris-EoGainDb>)[#"Eo​Gain​Db"], [RO D BE], "Gain of the manual mode (decibels)",
  [#mono("exposure​Time​S")], link(<t-iris-Seconds>)[#"Seconds"], [RO D BE], "Exposure time of the manual mode (seconds); 0: 2 ms",
  [#mono("exposure​Compensation​Ev")], link(<t-iris-ExposureValue>)[#"Exposure​Value"], [RO D BE], "Shift of the automatic exposure (EV, +1 = twice as bright)",
  [#mono("visibility​Km")], link(<t-iris-Kilometers>)[#"Kilometers"], [RO D BE], "Meteorological visibility of the air (kilometres); 0: no haze",
  [#mono("turbulence")], link(<t-iris-Turbulence>)[#"Turbulence"], [RO D BE], "Strength of the air's turbulence (0 none .. 3 strong)",
  [#mono("stages")], link(<t-iris-EoStages>)[#"Eo​Stages"], [RO D BE], "Stages of the image pipeline on / off; not set: all but symbology",
  [#mono("profile")], link(<t-string>)[#"string"], [RO D C], "Which camera it is: the name of a profile, such as \"Turret colour HD\"; empty: Iris' choice",
)

==== #"EntityExtension" #chip("classes", "class") <t-iris-EntityExtension>
#prose("Settings of one entity that its RPR object does not carry. Published by the host (or by Iris, see IrisControl.createEntityExtension) as \"<entity>_extension\". Iris tracks them but does not apply them to the rendering yet.")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("entity")], link(<t-string>)[#"string"], [RO S BE], "Sen name of the entity it extends",
  [#mono("geodetic​Offset")], link(<t-ig_interface-GeodeticSituation>)[#"ig_interface.​Geodetic​Situation"], [RW D BE], "Offset of the entity's position (latitude, longitude, height) and orientation (yaw, pitch, roll) from the ones its RPR object gives; not set: none",
  [#mono("center​Offset")], link(<t-iris-CartesianPosition>)[#"Cartesian​Position"], [RW D BE], "Offset of the model's centre from the entity's reference point, in the entity's coordinate system (x forward, y right, z up; metres)",
)

==== #"FreeView" #chip("classes", "class") <t-iris-FreeView>
#prose("View at a fixed place on the Earth, attached to no entity")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("position")], link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"], [RO D BE], "Where the view is (WGS84)",
  [#mono("orientation")], link(<t-iris-Orientation>)[#"Orientation"], [RO D BE], "Where it looks, in the local north-east-down frame (yaw 0: north, pitch 0: level)",
)

==== #"GimbalView" #chip("classes", "class") <t-iris-GimbalView>
#prose("View through a pan / tilt gimbal on an entity (the iris_gimbal module): the camera turns with the configured rates and accelerations, within angle limits, stabilised or not. The host says what to do (function) and may steer it (joystick); Iris moves the gimbal. The mount is at `position` on the entity, its axes the entity's.")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("entity")], link(<t-string>)[#"string"], [RO D C], "Entity carrying the gimbal (its Sen object name, or its marking); the view waits while it is not there",
  [#mono("position")], link(<t-iris-CartesianPosition>)[#"Cartesian​Position"], [RO D BE], "Position of the mount in the entity's coordinate system (x forward, y right, z up)",
  [#mono("profile")], link(<t-string>)[#"string"], [RO D C], "Profile of the gimbal (one of the feedback's availableProfiles); empty: Iris' default (an airborne turret)",
  [#mono("configuration")], link(<t-iris-GimbalConfiguration>)[#"Gimbal​Configuration"], [RO D C], "Mechanics, servo and tracker over the profile's; not set: the profile's as it is",
  [#mono("function")], link(<t-iris-GimbalFunction>)[#"Gimbal​Function"], [RO D C], "What the gimbal does; changing it starts the new function at once",
  [#mono("joystick")], link(<t-iris-GimbalJoystick>)[#"Gimbal​Joystick"], [RO D BE], "Joystick steering, over the function while out of the centre",
)

==== #"InfraredSensor" #chip("classes", "class") <t-iris-InfraredSensor>
#prose("Thermal infrared camera (the iris_ir module): the views that name it in sensorObject show the scene's thermal image (temperatures from a heat model of the day, radiance in the band through the air, the detector and its processing). Published by the host.")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("gain​Mode")], link(<t-iris-IrGainMode>)[#"Ir​Gain​Mode"], [RO D BE], "Automatic or manual gain and level",
  [#mono("manual​Gain")], link(<t-iris-IrGain>)[#"Ir​Gain"], [RO D BE], "Gain of the manual mode (1 = the sensor's whole scene range); 0: 4",
  [#mono("manual​Level")], link(<t-iris-Fraction>)[#"Fraction"], [RO D BE], "Level of the manual mode (0 dark .. 1 bright)",
  [#mono("palette")], link(<t-iris-IrPalette>)[#"Ir​Palette"], [RO D BE], "Colour palette of the image",
  [#mono("black​Hot")], link(<t-bool>)[#"bool"], [RO D BE], "Hot is black (whiteHot palette only)",
  [#mono("display")], link(<t-iris-IrDisplay>)[#"Ir​Display"], [RO D BE], "What the image shows: the sensor's image, or a check of the model",
  [#mono("temperature​Min​C")], link(<t-iris-Celsius>)[#"Celsius"], [RO D BE], "Display temperature: temperature at the cold end of the colour scale (degrees Celsius); max not above min (both 0): -10 .. 60",
  [#mono("temperature​Max​C")], link(<t-iris-Celsius>)[#"Celsius"], [RO D BE], "Display temperature: temperature at the hot end of the colour scale (degrees Celsius)",
  [#mono("visibility​Km")], link(<t-iris-Kilometers>)[#"Kilometers"], [RO D BE], "Meteorological visibility of the air (kilometres); 0: the scene's",
  [#mono("stages")], link(<t-iris-IrStages>)[#"Ir​Stages"], [RO D BE], "Stages of the image pipeline on / off; not set: all but symbology",
  [#mono("profile")], link(<t-string>)[#"string"], [RO D C], "Which camera it is: the name of a profile, such as \"turret_mwir_hd\"; empty: Iris' choice",
  [#mono("horizontal​Fov​Deg")], link(<t-iris-FieldOfViewDeg>)[#"Field​Of​View​Deg"], [RO D BE], "Zoom as a horizontal field of view (degrees); turrets with a few fields take the nearest. 0: the widest. Ignored while the view sets its fov",
  [#mono("turbulence")], link(<t-iris-Turbulence>)[#"Turbulence"], [RO D BE], "Strength of the air's turbulence (0 none .. 3 strong)",
)

==== #"IrisControl" #chip("classes", "class") <t-iris-IrisControl>
#prose("Iris' control object: what Iris shows, where it takes its objects from, and its configuration. Published by Iris on its publish bus as \"control\".")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("available​Cameras")], link(<t-iris-StringList>)[#"String​List"], [RO D C], "Sen names of the views Iris renders (what DisplayConfiguration.viewports can show)",
  [#mono("available​Entities")], link(<t-iris-EntityList>)[#"Entity​List"], [RO D C], "Entities Iris shows, and whether an EntityExtension reaches Iris for each",
  [#mono("current​Queries")], link(<t-iris-StringList>)[#"String​List"], [RO D C], "Sen queries Iris takes its objects from (entities, views, sensors, extensions)",
  [#mono("global​Configuration")], link(<t-iris-GlobalConfiguration>)[#"Global​Configuration"], [RW D BE], "Rendering and window settings, applied when written",
  [#mono("dead​Reckoning​Configuration")], link(<t-iris-DeadReckoningConfiguration>)[#"Dead​Reckoning​Configuration"], [RW D BE], "How the entities move between updates, applied when written",
  [#mono("entity​Mappings")], link(<t-iris-EntityMappings>)[#"Entity​Mappings"], [RO D C], "DIS entity types to model names (entity_mappings.yaml)",
  [#mono("publish​Bus")], link(<t-string>)[#"string"], [RO S BE], "Bus Iris publishes its own objects on: this one, display, status, the request manager, the views' feedback, the video streams",
  [#mono("tileset")], link(<t-string>)[#"string"], [RO S BE], "Path or URL of the 3D Tiles tileset (tileset.json) Iris loads",
  [#mono("models​Path")], link(<t-string>)[#"string"], [RO S BE], "Folder of the external models (glTF files and their model.yaml descriptors) Iris loads",
  [#mono("enable​Status")], link(<t-bool>)[#"bool"], [RW D BE], "Publish Iris' status (memory, processor, frame timing) in its IrisStatus object",
  [#mono("debug​Mode")], link(<t-bool>)[#"bool"], [RW D BE], "Show Iris' own UI: entity and view labels, the debug panel, the loading screen, hints, the quit dialog. Off: only the viewports and the entities",
  [#mono("interface​Version")], link(<t-string>)[#"string"], [RO S BE], "Version of the Sen interface Iris implements (the iris and ig_interface packages), \"major.minor\". The major changes when a host written for the previous one may break (a type, property, method or event removed, renamed or changed); the minor when something is only added. Hosts check the major. Changes per version: docs/sen/interface-changelog.md",
  [#mono("light​Groups")], link(<t-iris-StringList>)[#"String​List"], [RO D C], "Groups of lights in the tiles loaded now: the paths setLightGroup takes",
  [#mono("light​Group​Levels")], link(<t-iris-LightGroupLevels>)[#"Light​Group​Levels"], [RO D C], "Brightness of the groups set with setLightGroup",
  [#mono("light​Areas")], link(<t-iris-LightAreas>)[#"Light​Areas"], [RO D C], "Areas set with setLightArea",
)
#sen-table(
  columns: (COL-NAME, 0.55fr, 1fr),
  table.header([*Method*], [*Signature*], [*Description*]),
  [#mono("add​New​Query")], [#mono[(#"query": #link(<t-string>)[#"string"]) \u{2192} #link(<t-string>)[#"string"]]], "Adds a Sen query (\"SELECT ... FROM <session>.<bus>\"); the objects it delivers are routed to the entities, the views, the sensors and the extensions. Fails if the query is not valid or already there",
  [#mono("remove​Query")], [#mono[(#"query": #link(<t-string>)[#"string"]) \u{2192} #link(<t-string>)[#"string"]]], "Removes a query added before; the objects no other query delivers go away. Fails if there is no such query",
  [#mono("create​Entity​Extension")], [#mono[(#"entity": #link(<t-string>)[#"string"], #"bus": #link(<t-string>)[#"string"]) \u{2192} #link(<t-string>)[#"string"]]], "Creates and publishes an EntityExtension for an entity, as \"<entity>_extension\" on bus. Fails if one is there",
  [#mono("delete​Entity​Extension")], [#mono[(#"entity": #link(<t-string>)[#"string"], #"bus": #link(<t-string>)[#"string"]) \u{2192} #link(<t-string>)[#"string"]]], "Removes an EntityExtension made with createEntityExtension. Fails if there is none",
  [#mono("set​Light​Group")], [#mono[(#"group": #link(<t-string>)[#"string"], #"level": #link(<t-iris-Fraction>)[#"Fraction"]) \u{2192} #link(<t-string>)[#"string"]]], "Switches (0, 1) or dims a group of lights and every group under it, also in tiles that load later: the PAPI of a runway (\"airport/SVQ/09-27/papi\"), an airport, the warning lights of tall structures (\"obstruction\"), a district. A longer path wins over a shorter one. Fails if the group has no name",
  [#mono("reset​Light​Groups")], [#mono[() \u{2192} #link(<t-string>)[#"string"]]], "All groups of lights at full brightness again",
  [#mono("set​Light​Area")], [#mono[(#"area": #link(<t-iris-LightArea>)[#"Light​Area"]) \u{2192} #link(<t-string>)[#"string"]]], "Switches or dims the city lights (street lamps, lanterns, windows and rooms) in a circle on the ground. Setting an area again changes it; where areas overlap, the one set last counts. Fails if it has no name, or if 16 areas are set already",
  [#mono("remove​Light​Area")], [#mono[(#"name": #link(<t-string>)[#"string"]) \u{2192} #link(<t-string>)[#"string"]]], "Removes an area set with setLightArea: its lights are as before. Fails if there is none with that name",
)

==== #"IrisStatus" #chip("classes", "class") <t-iris-IrisStatus>
#prose("How Iris runs. Published by Iris on its publish bus as \"status\", updated twice a second while IrisControl.enableStatus is on.")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("memory")], link(<t-iris-MemoryInfo>)[#"Memory​Info"], [RO D BE], "Memory of the machine and of Iris",
  [#mono("gpu")], link(<t-iris-GPUInfo>)[#"GPUInfo"], [RO D C], "Graphics adapter",
  [#mono("cpu")], link(<t-iris-CPUInfo>)[#"CPUInfo"], [RO D C], "Processor and its use",
  [#mono("engine")], link(<t-iris-EngineInfo>)[#"Engine​Info"], [RO D BE], "Frame timing",
  [#mono("entities")], link(<t-iris-EntityInfo>)[#"Entity​Info"], [RO D BE], "Entities and their updates",
  [#mono("requests")], link(<t-iris-RequestInfo>)[#"Request​Info"], [RO D BE], "Standing requests of the host",
)

==== #"PlaceNames" #chip("classes", "class") <t-iris-PlaceNames>
#prose("The names of the tileset: what the place at a point is called, and the names drawn over the picture. Published by Iris on its publish bus as \"places\"")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("available")], link(<t-bool>)[#"bool"], [RO D C], "The tileset brings names (false until they have been read)",
  [#mono("attribution")], link(<t-string>)[#"string"], [RO D C], "Who made them; to be shown where the names are",
  [#mono("show​Labels")], link(<t-bool>)[#"bool"], [RW D BE], "Draws the names of streets and places over the free view and the host's views",
)
#sen-table(
  columns: (COL-NAME, 0.55fr, 1fr),
  table.header([*Method*], [*Signature*], [*Description*]),
  [#mono("get​Place​At")], [#mono[(#"position": #link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"]) \u{2192} #link(<t-iris-PlaceInfo>)[#"Place​Info"]]], "What the place at a point of the map is called; not set where the tileset has no names. The height of the point does not matter",
)

==== #"VideoStream" #chip("classes", "class") <t-iris-VideoStream>
#prose("Live video of one of Iris' pictures (the godot_streaming module), published by Iris on its publish bus as \"stream_<source>\": the window (\"window\", what the screen shows, UI included), the free-fly camera (\"free\", its own render without UI) or a view (its name). Each frame carries SEI metadata (JSON: unix time in ns, frame number, camera position and attitude).")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("source")], link(<t-string>)[#"string"], [RO S BE], "The picture: \"window\", \"free\" or the name of a view",
  [#mono("enabled")], link(<t-bool>)[#"bool"], [RW D BE], "Streaming on / off. Settings written while it runs restart it (targetBitrateKbps changes in place)",
  [#mono("url")], link(<t-string>)[#"string"], [RW D C], "Where it goes: srt://0.0.0.0:9000?mode=listener, udp://239.0.0.1:5000, rtsp://server:8554/path, rtp://host:port, rtmp://..., whip+http://server:8889/path/whip, or a file path (.mkv, .mp4, .ts)",
  [#mono("codec")], link(<t-iris-VideoCodec>)[#"Video​Codec"], [RW D BE], "Video codec",
  [#mono("quality")], link(<t-iris-VideoQuality>)[#"Video​Quality"], [RW D BE], "Encoder tuning",
  [#mono("width")], link(<t-u32>)[#"u32"], [RW D BE], "Width of the encoded picture (pixels; 0: the source's)",
  [#mono("height")], link(<t-u32>)[#"u32"], [RW D BE], "Height of the encoded picture (pixels; 0: the source's)",
  [#mono("fps")], link(<t-u32>)[#"u32"], [RW D BE], "Frames per second",
  [#mono("target​Bitrate​Kbps")], link(<t-u32>)[#"u32"], [RW D BE], "Target bitrate (kilobits per second; 0: from the picture size and frame rate)",
  [#mono("status")], link(<t-iris-VideoStreamStatus>)[#"Video​Stream​Status"], [RO D C], "What the stream does now, updated once a second while enabled",
)

==== #"ViewFeedback" #chip("classes", "class") <t-iris-ViewFeedback>
#prose("What Iris makes of one of the host's views. Published by Iris on its publish bus as \"<view>_feedback\" for every view it renders, and removed with the view.")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("view")], link(<t-string>)[#"string"], [RO S BE], "Sen name of the view it is about",
  [#mono("status")], link(<t-string>)[#"string"], [RO D C], "Why the view does not render, empty when it does (waiting for its entity, no sensor object of that name...)",
  [#mono("electro​Optic")], link(<t-iris-ElectroOpticFeedback>)[#"Electro​Optic​Feedback"], [RO D BE], "The EO camera's lens and state, twice a second; set while the view sees through an ElectroOpticSensor",
  [#mono("infrared")], link(<t-iris-InfraredFeedback>)[#"Infrared​Feedback"], [RO D BE], "The IR camera's state, twice a second; set while the view sees through an InfraredSensor",
  [#mono("gimbal")], link(<t-iris-GimbalFeedback>)[#"Gimbal​Feedback"], [RO D C], "The gimbal's profile, configuration and state, ten times a second; set for a GimbalView",
)

==== #"WeatherDetails" #chip("classes", "class") <t-iris-WeatherDetails>
#prose("What netn.Weather and its kin have no words for. Published by the host on a bus Iris queries (ig.env by default). It holds for the whole scene and is applied together with the netn conditions; with several of these objects the first one counts")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("snow​Line")], link(<t-iris-DistanceM>)[#"Distance​M"], [RO D BE], "Height above mean sea level where snow begins (metres): above it precipitation is snow and the snow on the ground (netn.LandSurface.snow) lies, below it is rain. Not set: everywhere the same",
  [#mono("ice")], link(<t-iris-Fraction>)[#"Fraction"], [RO D BE], "Ice in patches on roads and runways (0 = none, 1 = nearly everywhere). Not set: in frost the water on the ground freezes",
  [#mono("lens​Clouds")], link(<t-iris-LensClouds>)[#"Lens​Clouds"], [RO D BE], "Lens clouds over the mountains",
  [#mono("sea​Fog")], link(<t-iris-SeaFog>)[#"Sea​Fog"], [RO D BE], "Banks of fog over the sea",
)

==== #"WildfireManager" #chip("classes", "class") <t-iris-WildfireManager>
#prose("Wildfires: fronts that run over what grows there, with the wind (EnvironmentControl's) and up the slopes, and the land they burnt. Shown by day, at night and to infrared cameras. Published by Iris on its publish bus as \"wildfires\".")
#sen-table(
  columns: (COL-NAME, COL-TYPE, COL-FLAGS, 1fr),
  table.header([*Name*], [*Type*], [*Flags*], [*Description*]),
  [#mono("wildfires")], link(<t-iris-WildfireList>)[#"Wildfire​List"], [RO D C], "The fires and burnt areas there are",
)
#sen-table(
  columns: (COL-NAME, 1.22222fr, 1fr),
  table.header([*Method*], [*Signature*], [*Description*]),
  [#mono("ignite")], [#mono[(#"position": #link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"], #"burning​For": #link(<t-iris-Seconds>)[#"Seconds"], #"spread": #link(<t-iris-SpreadFactor>)[#"Spread​Factor"], #"size": #link(<t-iris-DistanceM>)[#"Distance​M"]) \u{2192} #link(<t-iris-WildfireId>)[#"Wildfire​Id"]]], "Lights a fire. The height of the position does not matter. burningFor: it is shown as if it had started so long ago, with the wind of now. size: side of the square of land around it that it can take (400 .. 12000 m); the larger, the coarser its front. Returns its number",
  [#mono("extinguish")], [#mono[(#"id": #link(<t-iris-WildfireId>)[#"Wildfire​Id"]) \u{2192} #link(<t-string>)[#"string"]]], "The front stops and the flames die down. Fails if there is no such fire",
  [#mono("add​Burnt​Area")], [#mono[(#"corners": #link(<t-iris-Outline>)[#"Outline"], #"hours​Ago": #link(<t-f64>)[#"f64"]) \u{2192} #link(<t-iris-WildfireId>)[#"Wildfire​Id"]]], "Shows land that burnt `hoursAgo` inside an outline of at least 3 corners (e.g. a burnt area of EFFIS). Returns its number, 0 when the outline is none",
  [#mono("get​Burnt​Area")], [#mono[(#"id": #link(<t-iris-WildfireId>)[#"Wildfire​Id"]) \u{2192} #link(<t-iris-AreaM2>)[#"Area​M2"]]], "Land burnt by now (square metres); 0 when there is no such fire",
  [#mono("remove")], [#mono[(#"id": #link(<t-iris-WildfireId>)[#"Wildfire​Id"]) \u{2192} #link(<t-string>)[#"string"]]], "Takes a fire and its burnt land away, as if it had never been there. Fails if there is no such fire",
  [#mono("clear")], [#mono[()]], "Takes all away",
)
#sen-table(
  columns: (COL-NAME, 1fr, 1fr),
  table.header([*Event*], [*Payload*], [*Description*]),
  [#mono("wildfire​Changed")], [#mono[(#"id": #link(<t-iris-WildfireId>)[#"Wildfire​Id"], #"state": #link(<t-iris-WildfireState>)[#"Wildfire​State"])]], "A fire was lit or put out, or a burnt area was added",
)

#section("Fixed records", "structures")

#summary(
  (link(<t-iris-BuildingInfo>)[#"Building​Info"], "A building of the tileset", <t-iris-BuildingInfo>),
  (link(<t-iris-CPUInfo>)[#"CPUInfo"], "Processor", <t-iris-CPUInfo>),
  (link(<t-iris-CartesianPosition>)[#"Cartesian​Position"], "Position in the Entity Coordinate System (body axes of an entity, origin at its reference point)", <t-iris-CartesianPosition>),
  (link(<t-iris-ChangedBuilding>)[#"Changed​Building"], "A building that is not intact", <t-iris-ChangedBuilding>),
  (link(<t-iris-ChannelInfo>)[#"Channel​Info"], "One of the computers that show a scene together", <t-iris-ChannelInfo>),
  (link(<t-iris-Clip>)[#"Clip"], "Near and far planes of a view's frustum: what is closer than near or further than far is not drawn", <t-iris-Clip>),
  (link(<t-iris-DeadReckoningConfiguration>)[#"Dead​Reckoning​Configuration"], "How Iris moves the entities between updates: extrapolation (dead reckoning) and smoothing of the corrections", <t-iris-DeadReckoningConfiguration>),
  (link(<t-iris-ElectroOpticFeedback>)[#"Electro​Optic​Feedback"], "What Iris makes of an ElectroOpticSensor on one view (published by Iris in ViewFeedback)", <t-iris-ElectroOpticFeedback>),
  (link(<t-iris-EngineInfo>)[#"Engine​Info"], "Frame timing", <t-iris-EngineInfo>),
  (link(<t-iris-EntityInfo>)[#"Entity​Info"], "The entities Iris shows and how their updates come", <t-iris-EntityInfo>),
  (link(<t-iris-EntityListElement>)[#"Entity​List​Element"], "An entity Iris shows", <t-iris-EntityListElement>),
  (link(<t-iris-EntityMapping>)[#"Entity​Mapping"], "DIS entity types shown with one model of Iris", <t-iris-EntityMapping>),
  (link(<t-iris-EoStages>)[#"Eo​Stages"], "The EO camera's pipeline stages, each one on or off", <t-iris-EoStages>),
  (link(<t-iris-EoStatus>)[#"Eo​Status"], "What an EO camera does now (published by Iris in ViewFeedback, twice a second)", <t-iris-EoStatus>),
  (link(<t-iris-FoV>)[#"Fo​V"], "Field of view as the angle of each edge of the frustum from the view axis (left and bottom negative for a centred view). When right <= left (or top <= bottom) the values are read as half-angles of a centred view instead. The image is letterboxed to the frustum's aspect, so the four angles are exact.", <t-iris-FoV>),
  (link(<t-iris-GPUInfo>)[#"GPUInfo"], "Graphics adapter", <t-iris-GPUInfo>),
  (link(<t-iris-GeneralConfiguration>)[#"General​Configuration"], "General settings", <t-iris-GeneralConfiguration>),
  (link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"], "Position on the Earth (WGS84)", <t-iris-GeodeticPosition>),
  (link(<t-iris-GimbalAngles>)[#"Gimbal​Angles"], "Function angles: holds pan and tilt relative to the mount", <t-iris-GimbalAngles>),
  (link(<t-iris-GimbalAzimuthElevation>)[#"Gimbal​Azimuth​Elevation"], "Function azimuthElevation: holds a direction in space", <t-iris-GimbalAzimuthElevation>),
  (link(<t-iris-GimbalConfiguration>)[#"Gimbal​Configuration"], "The gimbal's mechanics, servo and tracker", <t-iris-GimbalConfiguration>),
  (link(<t-iris-GimbalFeedback>)[#"Gimbal​Feedback"], "What Iris makes of a GimbalView (published by Iris in ViewFeedback)", <t-iris-GimbalFeedback>),
  (link(<t-iris-GimbalJoystick>)[#"Gimbal​Joystick"], "Deflection of a joystick's two axes. While it is out of the centre (beyond 0.02) the gimbal slews at the deflection times the configuration's top rates, over whatever the function says; back in the centre, the function applies again (lockPoint then locks the point now at the centre).", <t-iris-GimbalJoystick>),
  (link(<t-iris-GimbalLockPoint>)[#"Gimbal​Lock​Point"], "Function lockPoint: holds the point of the terrain at the centre of the image when the function is given (and again whenever the joystick is released)", <t-iris-GimbalLockPoint>),
  (link(<t-iris-GimbalLookAt>)[#"Gimbal​Look​At"], "Function lookAt: looks at a geodetic point and holds it (geo-lock)", <t-iris-GimbalLookAt>),
  (link(<t-iris-GimbalLookAtGround>)[#"Gimbal​Look​At​Ground"], "Function lookAtGround: looks at the terrain at a latitude and longitude (its height taken from the terrain loaded there, else the ellipsoid) and holds it", <t-iris-GimbalLookAtGround>),
  (link(<t-iris-GimbalRates>)[#"Gimbal​Rates"], "Function rates: slews at pan and tilt rates (clamped to the configuration's); 0, 0 holds the line of sight", <t-iris-GimbalRates>),
  (link(<t-iris-GimbalRelease>)[#"Gimbal​Release"], "Function release: no demand; the gimbal stops driving and the camera points along the mount", <t-iris-GimbalRelease>),
  (link(<t-iris-GimbalScan>)[#"Gimbal​Scan"], "Function scan: sector scan; the azimuth sweeps `width` around `centerAzimuth` at `rate`, in `bars` bars of elevation `barSpacing` apart, centred on `elevation`", <t-iris-GimbalScan>),
  (link(<t-iris-GimbalStatus>)[#"Gimbal​Status"], "Where the gimbal looks (published by Iris in ViewFeedback, ten times a second)", <t-iris-GimbalStatus>),
  (link(<t-iris-GimbalStow>)[#"Gimbal​Stow"], "Function stow: parks at the configuration's stow angles", <t-iris-GimbalStow>),
  (link(<t-iris-GimbalTrack>)[#"Gimbal​Track"], "Function track: follows an entity, waiting for it while it is not there", <t-iris-GimbalTrack>),
  (link(<t-iris-GlobalConfiguration>)[#"Global​Configuration"], "Iris' rendering and window settings", <t-iris-GlobalConfiguration>),
  (link(<t-iris-InfraredFeedback>)[#"Infrared​Feedback"], "What Iris makes of an InfraredSensor on one view (published by Iris in ViewFeedback)", <t-iris-InfraredFeedback>),
  (link(<t-iris-IrStages>)[#"Ir​Stages"], "The IR camera's pipeline stages, each one on or off", <t-iris-IrStages>),
  (link(<t-iris-IrStatus>)[#"Ir​Status"], "What an IR camera does now (published by Iris in ViewFeedback, twice a second)", <t-iris-IrStatus>),
  (link(<t-iris-LensClouds>)[#"Lens​Clouds"], "Clouds in the lee of mountains, smooth like lenses. They stand still over the mountains around the camera while the wind (netn.Weather) blows through them", <t-iris-LensClouds>),
  (link(<t-iris-LightArea>)[#"Light​Area"], "A circle on the ground whose city lights (street lamps, lanterns, windows and rooms) have a brightness of their own", <t-iris-LightArea>),
  (link(<t-iris-LightGroupLevel>)[#"Light​Group​Level"], "Brightness of a group of lights", <t-iris-LightGroupLevel>),
  (link(<t-iris-MemoryInfo>)[#"Memory​Info"], "Memory of the machine and of Iris", <t-iris-MemoryInfo>),
  (link(<t-iris-MemoryStatus>)[#"Memory​Status"], "Use of one kind of memory", <t-iris-MemoryStatus>),
  (link(<t-iris-Orientation>)[#"Orientation"], "Attitude as yaw, then pitch, then roll (intrinsic Z-Y-X rotations) from a reference frame", <t-iris-Orientation>),
  (link(<t-iris-PlaceInfo>)[#"Place​Info"], "What a point of the map is called. A text is empty where the tileset knows none", <t-iris-PlaceInfo>),
  (link(<t-iris-RequestInfo>)[#"Request​Info"], "The standing requests of the host (heights above terrain, lines of sight) and how Iris keeps up with them", <t-iris-RequestInfo>),
  (link(<t-iris-ResolutionConfiguration>)[#"Resolution​Configuration"], "Window settings", <t-iris-ResolutionConfiguration>),
  (link(<t-iris-ScalabilityConfiguration>)[#"Scalability​Configuration"], "Quality of each rendering feature", <t-iris-ScalabilityConfiguration>),
  (link(<t-iris-ScreenPosition>)[#"Screen​Position"], "Position of a rectangle's top left corner on the screen", <t-iris-ScreenPosition>),
  (link(<t-iris-ScreenSize>)[#"Screen​Size"], "Size of a rectangle on the screen", <t-iris-ScreenSize>),
  (link(<t-iris-SeaFog>)[#"Sea​Fog"], "Fog that lies on the sea and reaches a little over the coast", <t-iris-SeaFog>),
  (link(<t-iris-Situation>)[#"Situation"], "Position and orientation in the Entity Coordinate System", <t-iris-Situation>),
  (link(<t-iris-SuperResolutionConfiguration>)[#"Super​Resolution​Configuration"], "Upscaling settings", <t-iris-SuperResolutionConfiguration>),
  (link(<t-iris-ThreadTime>)[#"Thread​Time"], "Time each thread spent on the last frame", <t-iris-ThreadTime>),
  (link(<t-iris-VideoStreamStatus>)[#"Video​Stream​Status"], "What a stream does now", <t-iris-VideoStreamStatus>),
  (link(<t-iris-ViewGlass>)[#"View​Glass"], "The glass before a view. Rain wets it by itself, runs down, and is driven off by the airflow of a fast entity", <t-iris-ViewGlass>),
  (link(<t-iris-Viewport>)[#"Viewport"], "A rectangle of Iris' window that shows one view", <t-iris-Viewport>),
  (link(<t-iris-Wildfire>)[#"Wildfire"], "A wildfire, or the land that one burnt", <t-iris-Wildfire>),
)

==== #"BuildingInfo" #chip("structures", "structure") <t-iris-BuildingInfo>
#prose("A building of the tileset")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("ref")], link(<t-string>)[#"string"], "Key of the building in the tileset, e.g. \"w118189874\" (OpenStreetMap way) or \"r1629989\" (relation)",
  [#mono("district")], link(<t-string>)[#"string"], "Detailed district of the tileset it belongs to",
  [#mono("name")], link(<t-string>)[#"string"], "Name; empty when it has none on the map",
  [#mono("use")], link(<t-string>)[#"string"], "Use, as in the source data (e.g. \"1_residential\"); empty when not known",
  [#mono("position")], link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"], "Centre of its outline, at the height of the ground (WGS84 ellipsoid)",
  [#mono("height")], link(<t-iris-DistanceM>)[#"Distance​M"], "Height from the ground to the highest roof when intact (metres)",
  [#mono("levels")], link(<t-u32>)[#"u32"], "Floors above the ground (0 = not known)",
  [#mono("year​Built")], link(<t-u32>)[#"u32"], "Year it was built (0 = not known)",
  [#mono("state")], link(<t-iris-BuildingState>)[#"Building​State"], "How it stands now",
  [#mono("available​States")], link(<t-iris-BuildingStates>)[#"Building​States"], "States it can be shown in; only intact when the tileset has no others",
)
#facts[Named by #link(<t-iris-BuildingList>)[#"Building​List"], #link(<t-iris-BuildingManager>)[#"Building​Manager"].]

==== #"CPUInfo" #chip("structures", "structure") <t-iris-CPUInfo>
#prose("Processor")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("brand")], link(<t-string>)[#"string"], "Name of the processor (empty when unknown)",
  [#mono("vendor")], link(<t-string>)[#"string"], "Vendor of the processor (empty when unknown)",
  [#mono("model​Id")], link(<t-u32>)[#"u32"], "Model number (0 when unknown)",
  [#mono("microcode​Revision")], link(<t-u32>)[#"u32"], "Microcode revision (0 when unknown)",
  [#mono("physical​Cores")], link(<t-u32>)[#"u32"], "Physical cores (0 when unknown)",
  [#mono("logical​Cores")], link(<t-u32>)[#"u32"], "Logical cores (hardware threads)",
  [#mono("usage")], link(<t-iris-Percentage>)[#"Percentage"], "Part of the last frame the main thread was busy (percent)",
  [#mono("usage​Relative")], link(<t-iris-Percentage>)[#"Percentage"], "usage divided by logicalCores (percent)",
)
#facts[Named by #link(<t-iris-IrisStatus>)[#"Iris​Status"].]

==== #"CartesianPosition" #chip("structures", "structure") <t-iris-CartesianPosition>
#prose("Position in the Entity Coordinate System (body axes of an entity, origin at its reference point)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("x")], link(<t-iris-MetersF64>)[#"Meters​F64"], "Forward of the entity's origin (metres)",
  [#mono("y")], link(<t-iris-MetersF64>)[#"Meters​F64"], "Right of the entity's origin (metres)",
  [#mono("z")], link(<t-iris-MetersF64>)[#"Meters​F64"], "Above the entity's origin (metres)",
)
#facts[Named by #link(<t-iris-EntityExtension>)[#"Entity​Extension"], #link(<t-iris-GimbalView>)[#"Gimbal​View"], #link(<t-iris-Situation>)[#"Situation"].]

==== #"ChangedBuilding" #chip("structures", "structure") <t-iris-ChangedBuilding>
#prose("A building that is not intact")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("ref")], link(<t-string>)[#"string"], "Key of the building",
  [#mono("state")], link(<t-iris-BuildingState>)[#"Building​State"], "How it stands now",
)
#facts[Named by #link(<t-iris-ChangedBuildings>)[#"Changed​Buildings"].]

==== #"ChannelInfo" #chip("structures", "structure") <t-iris-ChannelInfo>
#prose("One of the computers that show a scene together")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("name")], link(<t-string>)[#"string"], "Its name in the configuration (multiChannel)",
  [#mono("address")], link(<t-string>)[#"string"], "Its address on the network; empty while absent",
  [#mono("state")], link(<t-iris-ChannelState>)[#"Channel​State"], "How far it is with the others",
  [#mono("waited")], link(<t-iris-Milliseconds>)[#"Milliseconds"], "How long the main computer waited for it, average over the last second (milliseconds): the slowest one sets the pace",
  [#mono("times​Late")], link(<t-u32>)[#"u32"], "How often the others went on without it since Iris started",
)
#facts[Named by #link(<t-iris-ChannelInfos>)[#"Channel​Infos"].]

==== #"Clip" #chip("structures", "structure") <t-iris-Clip>
#prose("Near and far planes of a view's frustum: what is closer than near or further than far is not drawn")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("near")], link(<t-iris-DistanceF32>)[#"Distance​F32"], "Distance from the camera to the near plane (metres, > 0)",
  [#mono("far")], link(<t-iris-DistanceF32>)[#"Distance​F32"], "Distance from the camera to the far plane (metres, > near)",
)
#facts[Named by #link(<t-iris-BaseView>)[#"Base​View"].]

==== #"DeadReckoningConfiguration" #chip("structures", "structure") <t-iris-DeadReckoningConfiguration>
#prose("How Iris moves the entities between updates: extrapolation (dead reckoning) and smoothing of the corrections")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("smoothing")], link(<t-bool>)[#"bool"], "Smooth the corrections of each update instead of jumping to them (removes the noise of the input data)",
  [#mono("max​Distance")], link(<t-iris-DistanceM>)[#"Distance​M"], "Corrections longer than this jump instead of being smoothed (metres)",
  [#mono("max​Delta​Time​Milliseconds")], link(<t-iris-MillisecondsU64>)[#"Milliseconds​U64"], "Updates further apart than this jump instead of being smoothed (ms)",
  [#mono("smoothing​Interval​Milliseconds")], link(<t-iris-MillisecondsU64>)[#"Milliseconds​U64"], "Longest step of the smoothing solution, which keeps it stable (ms)",
  [#mono("position​Convergence​Time​Milliseconds")], link(<t-iris-MillisecondsU64>)[#"Milliseconds​U64"], "Time the smoothed position takes to reach the updated one (ms)",
  [#mono("position​Damping")], link(<t-iris-Damping>)[#"Damping"], "Damping of the smoothed position",
  [#mono("orientation​Convergence​Time​Milliseconds")], link(<t-iris-MillisecondsU64>)[#"Milliseconds​U64"], "Time the smoothed orientation takes to reach the updated one (ms)",
  [#mono("orientation​Damping")], link(<t-iris-Damping>)[#"Damping"], "Damping of the smoothed orientation",
  [#mono("use​Commit​Time​As​Origin")], link(<t-bool>)[#"bool"], "Extrapolate from the instant the producer committed the data, not from when Iris read it: an uneven network then does not show. The producer's clock need not be Iris': Iris measures the difference (the fastest update counts as not delayed)",
  [#mono("algorithm")], link(<t-iris-SpatialAlgorithm>)[#"Spatial​Algorithm"], "Algorithm for entities whose data carries none (a Situation); RPR entities use their Spatial's. Fields the algorithm does not use stay at zero",
  [#mono("max​Update​Age​Milliseconds")], link(<t-iris-MillisecondsU64>)[#"Milliseconds​U64"], "A moving entity whose producer says nothing about it for this long stays where it was then, and counts in IrisStatus.entities.stale (ms). 0: never, it moves on as its last update says",
)
#facts[Named by #link(<t-iris-IrisControl>)[#"Iris​Control"].]

==== #"ElectroOpticFeedback" #chip("structures", "structure") <t-iris-ElectroOpticFeedback>
#prose("What Iris makes of an ElectroOpticSensor on one view (published by Iris in ViewFeedback)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("focal​Length​Min​Mm")], link(<t-iris-Millimeters>)[#"Millimeters"], "Shortest focal length of the lens (millimetres)",
  [#mono("focal​Length​Max​Mm")], link(<t-iris-Millimeters>)[#"Millimeters"], "Longest focal length of the lens (millimetres)",
  [#mono("status")], link(<t-iris-EoStatus>)[#"Eo​Status"], "What the camera does now",
)
#facts[Named by #link(<t-iris-ViewFeedback>)[#"View​Feedback"].]

==== #"EngineInfo" #chip("structures", "structure") <t-iris-EngineInfo>
#prose("Frame timing")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("frames​Per​Second")], link(<t-u16>)[#"u16"], "Frames per second",
  [#mono("delta​Time")], link(<t-iris-Milliseconds>)[#"Milliseconds"], "Duration of the last frame (milliseconds)",
  [#mono("thread​Time")], link(<t-iris-ThreadTime>)[#"Thread​Time"], "Time of each thread in the last frame",
  [#mono("target​Frames​Per​Second")], link(<t-u16>)[#"u16"], "Rate Iris holds: maxFPS, or the display's refresh rate with vsync, the lower of the two (0 = none)",
  [#mono("late​Frames")], link(<t-u64>)[#"u64"], "Frames since Iris started that took longer than 1.5 target periods (a missed frame); 0 without a target",
  [#mono("longest​Frame​Time")], link(<t-iris-Milliseconds>)[#"Milliseconds"], "Longest frame since the previous status update (milliseconds)",
)
#facts[Named by #link(<t-iris-IrisStatus>)[#"Iris​Status"].]

==== #"EntityInfo" #chip("structures", "structure") <t-iris-EntityInfo>
#prose("The entities Iris shows and how their updates come")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("shown")], link(<t-u32>)[#"u32"], "Entities shown",
  [#mono("stale")], link(<t-u32>)[#"u32"], "Moving entities whose producer has said nothing for DeadReckoningConfiguration.maxUpdateAgeMilliseconds: they stand still (0 while that is 0)",
  [#mono("updates")], link(<t-u64>)[#"u64"], "Updates of position since Iris started",
  [#mono("mean​Update​Delay")], link(<t-iris-Milliseconds>)[#"Milliseconds"], "How much later than the fastest update the updates came, on average: the unevenness of the network and of the producer (milliseconds; 0 without useCommitTimeAsOrigin)",
  [#mono("max​Update​Delay")], link(<t-iris-Milliseconds>)[#"Milliseconds"], "The most that one came later (milliseconds)",
)
#facts[Named by #link(<t-iris-IrisStatus>)[#"Iris​Status"].]

==== #"EntityListElement" #chip("structures", "structure") <t-iris-EntityListElement>
#prose("An entity Iris shows")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("entity")], link(<t-string>)[#"string"], "Sen name of the entity",
  [#mono("using​Extension")], link(<t-bool>)[#"bool"], "An EntityExtension for it reaches Iris",
)
#facts[Named by #link(<t-iris-EntityList>)[#"Entity​List"].]

==== #"EntityMapping" #chip("structures", "structure") <t-iris-EntityMapping>
#prose("DIS entity types shown with one model of Iris")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("dis​Code​List")], link(<t-iris-StringList>)[#"String​List"], "DIS entity types, \"kind:domain:country:category:subcategory:specific:extra\"; an entity not listed tries its type with the trailing fields zeroed, so zeros match a whole family",
  [#mono("model")], link(<t-string>)[#"string"], "Name of the model: any name, the one of a model in the models folder (its folder or descriptor name, or the descriptor's name:) or of a built-in visual (\"flare\"). A name that matches nothing shows the entity's placeholder",
)
#facts[Named by #link(<t-iris-EntityMappings>)[#"Entity​Mappings"].]

==== #"EoStages" #chip("structures", "structure") <t-iris-EoStages>
#prose("The EO camera's pipeline stages, each one on or off")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("geometry")], link(<t-bool>)[#"bool"], "Field of view from the focal length (only while the view does not set its fov)",
  [#mono("exposure")], link(<t-bool>)[#"bool"], "Exposure from the shutter, the gain and the aperture",
  [#mono("haze")], link(<t-bool>)[#"bool"], "Haze from the visibility (the sensor's visibilityKm)",
  [#mono("turbulence")], link(<t-bool>)[#"bool"], "Shimmer of the air (the sensor's turbulence)",
  [#mono("blur")], link(<t-bool>)[#"bool"], "Diffraction and lens blur",
  [#mono("depth​Of​Field")], link(<t-bool>)[#"bool"], "Out of focus blur around the focus distance",
  [#mono("distortion")], link(<t-bool>)[#"bool"], "Lens distortion",
  [#mono("vignetting")], link(<t-bool>)[#"bool"], "Darker corners",
  [#mono("chromatic​Aberration")], link(<t-bool>)[#"bool"], "Colour fringes",
  [#mono("veiling​Glare")], link(<t-bool>)[#"bool"], "Stray light over the image",
  [#mono("bloom")], link(<t-bool>)[#"bool"], "Glow around bright light",
  [#mono("starburst")], link(<t-bool>)[#"bool"], "Diffraction spikes of bright points",
  [#mono("ghosts")], link(<t-bool>)[#"bool"], "Lens flare reflections",
  [#mono("blooming")], link(<t-bool>)[#"bool"], "Charge spilling from saturated pixels",
  [#mono("smear")], link(<t-bool>)[#"bool"], "Vertical smear of bright light",
  [#mono("spectral")], link(<t-bool>)[#"bool"], "The sensor's spectral response",
  [#mono("bayer")], link(<t-bool>)[#"bool"], "Colour filter mosaic and demosaicing",
  [#mono("noise")], link(<t-bool>)[#"bool"], "Shot and read noise",
  [#mono("fixed​Pattern")], link(<t-bool>)[#"bool"], "Fixed-pattern noise",
  [#mono("defects")], link(<t-bool>)[#"bool"], "Dead and hot pixels",
  [#mono("agc")], link(<t-bool>)[#"bool"], "Automatic gain control",
  [#mono("response")], link(<t-bool>)[#"bool"], "Camera response curve",
  [#mono("quantization")], link(<t-bool>)[#"bool"], "Digitisation",
  [#mono("sharpening")], link(<t-bool>)[#"bool"], "Edge enhancement",
  [#mono("compression")], link(<t-bool>)[#"bool"], "Video compression artefacts",
  [#mono("interlacing")], link(<t-bool>)[#"bool"], "Interlaced video",
  [#mono("symbology")], link(<t-bool>)[#"bool"], "Settings readout drawn over the image",
  [#mono("motion​Blur")], link(<t-bool>)[#"bool"], "Smear while the shutter is open and the camera turns",
  [#mono("analogue")], link(<t-bool>)[#"bool"], "The analogue video line of old cameras (bandwidth, late lines, noise)",
)
#facts[Named by #link(<t-iris-ElectroOpticSensor>)[#"Electro​Optic​Sensor"].]

==== #"EoStatus" #chip("structures", "structure") <t-iris-EoStatus>
#prose("What an EO camera does now (published by Iris in ViewFeedback, twice a second)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("gain​Db")], link(<t-iris-Decibels>)[#"Decibels"], "Gain in use, from the automatic gain control or the manual settings (decibels)",
  [#mono("exposure​Time​S")], link(<t-iris-Seconds>)[#"Seconds"], "Exposure time in use (seconds)",
  [#mono("f​Number")], link(<t-iris-FNumber>)[#"FNumber"], "Aperture in use, auto-iris included (f-number)",
  [#mono("horizontal​Fov​Deg")], link(<t-iris-FieldOfViewDeg>)[#"Field​Of​View​Deg"], "Horizontal field of view (degrees)",
  [#mono("vertical​Fov​Deg")], link(<t-iris-FieldOfViewDeg>)[#"Field​Of​View​Deg"], "Vertical field of view (degrees)",
  [#mono("sun​Visibility")], link(<t-iris-Fraction>)[#"Fraction"], "Part of the sun's disk in the image (0: hidden or out of view, 1: all of it)",
  [#mono("mean​Level")], link(<t-iris-Fraction>)[#"Fraction"], "Mean video level the gain control measures (0: black, 1: white)",
  [#mono("focus​Distance​M")], link(<t-iris-DistanceM>)[#"Distance​M"], "Distance in focus (metres)",
  [#mono("gpu​Ms")], link(<t-iris-Milliseconds>)[#"Milliseconds"], "GPU time of the EO pipeline per frame (milliseconds)",
)
#facts[Named by #link(<t-iris-ElectroOpticFeedback>)[#"Electro​Optic​Feedback"].]

==== #"FoV" #chip("structures", "structure") <t-iris-FoV>
#prose("Field of view as the angle of each edge of the frustum from the view axis (left and bottom negative for a centred view). When right <= left (or top <= bottom) the values are read as half-angles of a centred view instead. The image is letterboxed to the frustum's aspect, so the four angles are exact.")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("left")], link(<t-iris-FrustumAngleDeg>)[#"Frustum​Angle​Deg"], "Angle of the left edge from the view axis (degrees, positive right)",
  [#mono("right")], link(<t-iris-FrustumAngleDeg>)[#"Frustum​Angle​Deg"], "Angle of the right edge from the view axis (degrees, positive right)",
  [#mono("top")], link(<t-iris-FrustumAngleDeg>)[#"Frustum​Angle​Deg"], "Angle of the top edge from the view axis (degrees, positive up)",
  [#mono("bottom")], link(<t-iris-FrustumAngleDeg>)[#"Frustum​Angle​Deg"], "Angle of the bottom edge from the view axis (degrees, positive up)",
)
#facts[Named by #link(<t-iris-BaseView>)[#"Base​View"].]

==== #"GPUInfo" #chip("structures", "structure") <t-iris-GPUInfo>
#prose("Graphics adapter")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("brand")], link(<t-string>)[#"string"], "Name of the adapter",
  [#mono("rhi")], link(<t-string>)[#"string"], "Rendering driver (e.g. Vulkan, D3D12)",
  [#mono("dedicated​VRAM")], link(<t-iris-GigaBytes>)[#"Giga​Bytes"], "Video memory of the adapter (gigabytes, 0 when unknown)",
  [#mono("allocated​VRAM")], link(<t-iris-GigaBytes>)[#"Giga​Bytes"], "Video memory Iris has allocated (gigabytes)",
)
#facts[Named by #link(<t-iris-IrisStatus>)[#"Iris​Status"].]

==== #"GeneralConfiguration" #chip("structures", "structure") <t-iris-GeneralConfiguration>
#prose("General settings")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("time​Dilation")], link(<t-iris-TimeScale>)[#"Time​Scale"], "Speed of Iris' simulation time: effects, animations (1 = real time, 0 = frozen)",
  [#mono("max​FPS")], link(<t-u16>)[#"u16"], "Frame rate cap (frames per second; 0 = none)",
  [#mono("output​HDR")], link(<t-bool>)[#"bool"], "High dynamic range output to the display",
  [#mono("vsync")], link(<t-bool>)[#"bool"], "Vertical synchronisation with the display",
)
#facts[Named by #link(<t-iris-GlobalConfiguration>)[#"Global​Configuration"].]

==== #"GeodeticPosition" #chip("structures", "structure") <t-iris-GeodeticPosition>
#prose("Position on the Earth (WGS84)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("lat")], link(<t-iris-LatitudeDeg>)[#"Latitude​Deg"], "Latitude (degrees, positive north)",
  [#mono("lon")], link(<t-iris-LongitudeDeg>)[#"Longitude​Deg"], "Longitude (degrees, positive east)",
  [#mono("alt")], link(<t-iris-MetersF64>)[#"Meters​F64"], "Height above the WGS84 ellipsoid (metres)",
)
#facts[Named by #link(<t-iris-BuildingInfo>)[#"Building​Info"], #link(<t-iris-BuildingManager>)[#"Building​Manager"], #link(<t-iris-FreeView>)[#"Free​View"], #link(<t-iris-GimbalLookAt>)[#"Gimbal​Look​At"], #link(<t-iris-GimbalStatus>)[#"Gimbal​Status"], #link(<t-iris-Outline>)[#"Outline"], #link(<t-iris-PlaceNames>)[#"Place​Names"], #link(<t-iris-Wildfire>)[#"Wildfire"], #link(<t-iris-WildfireManager>)[#"Wildfire​Manager"].]

==== #"GimbalAngles" #chip("structures", "structure") <t-iris-GimbalAngles>
#prose("Function angles: holds pan and tilt relative to the mount")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("pan")], link(<t-iris-GimbalAngleDeg>)[#"Gimbal​Angle​Deg"], "Pan relative to the mount (degrees, positive right)",
  [#mono("tilt")], link(<t-iris-GimbalAngleDeg>)[#"Gimbal​Angle​Deg"], "Tilt relative to the mount (degrees, positive up)",
)
#facts[Named by #link(<t-iris-GimbalFunction>)[#"Gimbal​Function"].]

==== #"GimbalAzimuthElevation" #chip("structures", "structure") <t-iris-GimbalAzimuthElevation>
#prose("Function azimuthElevation: holds a direction in space")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("azimuth")], link(<t-iris-AzimuthDeg>)[#"Azimuth​Deg"], "Azimuth from true north (degrees, positive east)",
  [#mono("elevation")], link(<t-iris-ElevationDeg>)[#"Elevation​Deg"], "Elevation from the local horizon (degrees, positive up)",
)
#facts[Named by #link(<t-iris-GimbalFunction>)[#"Gimbal​Function"].]

==== #"GimbalConfiguration" #chip("structures", "structure") <t-iris-GimbalConfiguration>
#prose("The gimbal's mechanics, servo and tracker")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("pan​Continuous")], link(<t-bool>)[#"bool"], "Pan turns without limits (panMinDeg and panMaxDeg are ignored)",
  [#mono("pan​Min​Deg")], link(<t-iris-GimbalAngleDeg>)[#"Gimbal​Angle​Deg"], "Pan limit to the left (degrees, about the mount's up axis, positive right)",
  [#mono("pan​Max​Deg")], link(<t-iris-GimbalAngleDeg>)[#"Gimbal​Angle​Deg"], "Pan limit to the right (degrees)",
  [#mono("tilt​Min​Deg")], link(<t-iris-GimbalAngleDeg>)[#"Gimbal​Angle​Deg"], "Lower tilt limit (degrees, positive up from the mount's forward axis)",
  [#mono("tilt​Max​Deg")], link(<t-iris-GimbalAngleDeg>)[#"Gimbal​Angle​Deg"], "Upper tilt limit (degrees)",
  [#mono("pan​Rate​Max​Deg​S")], link(<t-iris-MaxDegreesPerSecond>)[#"Max​Degrees​Per​Second"], "Fastest pan slew (degrees per second)",
  [#mono("tilt​Rate​Max​Deg​S")], link(<t-iris-MaxDegreesPerSecond>)[#"Max​Degrees​Per​Second"], "Fastest tilt slew (degrees per second)",
  [#mono("acceleration​Deg​S2")], link(<t-iris-DegreesPerSecondSquared>)[#"Degrees​Per​Second​Squared"], "Acceleration of both motors (degrees per second squared)",
  [#mono("bandwidth​Hz")], link(<t-iris-Hertz>)[#"Hertz"], "Bandwidth of the position loop (Hz): how hard the servo closes on a demand once near it",
  [#mono("stabilized")], link(<t-bool>)[#"bool"], "Inertially stabilised: the line of sight holds in space while the mount moves (else it moves with the mount)",
  [#mono("derotate")], link(<t-bool>)[#"bool"], "Image derotation: the horizon stays level (else the image rolls with the gimbal's axes)",
  [#mono("jitter​Urad")], link(<t-iris-Microradians>)[#"Microradians"], "Line-of-sight jitter of a stabilised gimbal (microradians RMS)",
  [#mono("vibration​Urad")], link(<t-iris-Microradians>)[#"Microradians"], "Line-of-sight jitter of an unstabilised gimbal, from the mount's vibration (microradians RMS)",
  [#mono("track​Noise​Urad")], link(<t-iris-Microradians>)[#"Microradians"], "Measurement noise of the tracker (microradians RMS)",
  [#mono("track​Latency​S")], link(<t-iris-Seconds>)[#"Seconds"], "Latency of the tracker (seconds)",
  [#mono("track​Lead")], link(<t-bool>)[#"bool"], "The tracker predicts the target's motion over its latency",
  [#mono("coast​S")], link(<t-iris-Seconds>)[#"Seconds"], "Time the tracker follows a lost target's predicted motion before it gives up (seconds)",
  [#mono("on​Target​Deg")], link(<t-iris-AngleErrorDeg>)[#"Angle​Error​Deg"], "Pointing error under which the gimbal is on target (degrees)",
  [#mono("stow​Pan​Deg")], link(<t-iris-GimbalAngleDeg>)[#"Gimbal​Angle​Deg"], "Pan of the stow position (degrees, relative to the mount)",
  [#mono("stow​Tilt​Deg")], link(<t-iris-GimbalAngleDeg>)[#"Gimbal​Angle​Deg"], "Tilt of the stow position (degrees, relative to the mount)",
)
#facts[Named by #link(<t-iris-GimbalFeedback>)[#"Gimbal​Feedback"], #link(<t-iris-GimbalView>)[#"Gimbal​View"].]

==== #"GimbalFeedback" #chip("structures", "structure") <t-iris-GimbalFeedback>
#prose("What Iris makes of a GimbalView (published by Iris in ViewFeedback)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("profile")], link(<t-string>)[#"string"], "Name of the profile the configuration starts from",
  [#mono("available​Profiles")], link(<t-iris-StringList>)[#"String​List"], "Names of the profiles the view's profile can name",
  [#mono("configuration")], link(<t-iris-GimbalConfiguration>)[#"Gimbal​Configuration"], "Mechanics, servo and tracker in use (the profile's, with the view's configuration over it)",
  [#mono("target")], link(<t-string>)[#"string"], "Entity tracked (function track), as the host named it; empty otherwise",
  [#mono("error")], link(<t-string>)[#"string"], "Why the function cannot be done now (no such entity, no terrain on the line of sight...); empty when it is being done",
  [#mono("status")], link(<t-iris-GimbalStatus>)[#"Gimbal​Status"], "Where the gimbal looks",
)
#facts[Named by #link(<t-iris-ViewFeedback>)[#"View​Feedback"].]

==== #"GimbalJoystick" #chip("structures", "structure") <t-iris-GimbalJoystick>
#prose("Deflection of a joystick's two axes. While it is out of the centre (beyond 0.02) the gimbal slews at the deflection times the configuration's top rates, over whatever the function says; back in the centre, the function applies again (lockPoint then locks the point now at the centre).")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("x")], link(<t-iris-JoystickAxis>)[#"Joystick​Axis"], "Pan axis: -1 full left .. 1 full right",
  [#mono("y")], link(<t-iris-JoystickAxis>)[#"Joystick​Axis"], "Tilt axis: -1 full down .. 1 full up",
)
#facts[Named by #link(<t-iris-GimbalView>)[#"Gimbal​View"].]

==== #"GimbalLockPoint" #chip("structures", "structure") <t-iris-GimbalLockPoint>
#prose("Function lockPoint: holds the point of the terrain at the centre of the image when the function is given (and again whenever the joystick is released)")
#facts[Named by #link(<t-iris-GimbalFunction>)[#"Gimbal​Function"].]

==== #"GimbalLookAt" #chip("structures", "structure") <t-iris-GimbalLookAt>
#prose("Function lookAt: looks at a geodetic point and holds it (geo-lock)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("position")], link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"], "The point looked at (WGS84)",
)
#facts[Named by #link(<t-iris-GimbalFunction>)[#"Gimbal​Function"].]

==== #"GimbalLookAtGround" #chip("structures", "structure") <t-iris-GimbalLookAtGround>
#prose("Function lookAtGround: looks at the terrain at a latitude and longitude (its height taken from the terrain loaded there, else the ellipsoid) and holds it")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("lat")], link(<t-iris-LatitudeDeg>)[#"Latitude​Deg"], "Latitude of the point (degrees, positive north)",
  [#mono("lon")], link(<t-iris-LongitudeDeg>)[#"Longitude​Deg"], "Longitude of the point (degrees, positive east)",
)
#facts[Named by #link(<t-iris-GimbalFunction>)[#"Gimbal​Function"].]

==== #"GimbalRates" #chip("structures", "structure") <t-iris-GimbalRates>
#prose("Function rates: slews at pan and tilt rates (clamped to the configuration's); 0, 0 holds the line of sight")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("pan")], link(<t-iris-DegreesPerSecond>)[#"Degrees​Per​Second"], "Pan rate (degrees per second, positive right)",
  [#mono("tilt")], link(<t-iris-DegreesPerSecond>)[#"Degrees​Per​Second"], "Tilt rate (degrees per second, positive up)",
)
#facts[Named by #link(<t-iris-GimbalFunction>)[#"Gimbal​Function"].]

==== #"GimbalRelease" #chip("structures", "structure") <t-iris-GimbalRelease>
#prose("Function release: no demand; the gimbal stops driving and the camera points along the mount")
#facts[Named by #link(<t-iris-GimbalFunction>)[#"Gimbal​Function"].]

==== #"GimbalScan" #chip("structures", "structure") <t-iris-GimbalScan>
#prose("Function scan: sector scan; the azimuth sweeps `width` around `centerAzimuth` at `rate`, in `bars` bars of elevation `barSpacing` apart, centred on `elevation`")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("center​Azimuth")], link(<t-iris-AzimuthDeg>)[#"Azimuth​Deg"], "Azimuth of the sector's centre, from true north (degrees, positive east)",
  [#mono("width")], link(<t-iris-SectorWidthDeg>)[#"Sector​Width​Deg"], "Width of the sector in azimuth (degrees)",
  [#mono("elevation")], link(<t-iris-ElevationDeg>)[#"Elevation​Deg"], "Elevation of the middle bar, from the local horizon (degrees, positive up)",
  [#mono("bars")], link(<t-u32>)[#"u32"], "Number of bars of elevation (>= 1)",
  [#mono("bar​Spacing")], link(<t-iris-DegreesF64>)[#"Degrees​F64"], "Elevation between two bars (degrees)",
  [#mono("rate")], link(<t-iris-MaxDegreesPerSecond>)[#"Max​Degrees​Per​Second"], "Sweep rate (degrees per second, > 0; clamped to the configuration's panRateMaxDegS)",
)
#facts[Named by #link(<t-iris-GimbalFunction>)[#"Gimbal​Function"].]

==== #"GimbalStatus" #chip("structures", "structure") <t-iris-GimbalStatus>
#prose("Where the gimbal looks (published by Iris in ViewFeedback, ten times a second)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("mode")], link(<t-iris-GimbalMode>)[#"Gimbal​Mode"], "What the gimbal is doing",
  [#mono("track​State")], link(<t-iris-GimbalTrackState>)[#"Gimbal​Track​State"], "How the tracker sees the target (mode track)",
  [#mono("pan​Deg")], link(<t-iris-GimbalAngleDeg>)[#"Gimbal​Angle​Deg"], "Pan relative to the mount (degrees, positive right)",
  [#mono("tilt​Deg")], link(<t-iris-GimbalAngleDeg>)[#"Gimbal​Angle​Deg"], "Tilt relative to the mount (degrees, positive up)",
  [#mono("pan​Rate​Deg​S")], link(<t-iris-DegreesPerSecond>)[#"Degrees​Per​Second"], "Pan rate (degrees per second, positive right)",
  [#mono("tilt​Rate​Deg​S")], link(<t-iris-DegreesPerSecond>)[#"Degrees​Per​Second"], "Tilt rate (degrees per second, positive up)",
  [#mono("azimuth​Deg")], link(<t-iris-AzimuthDeg>)[#"Azimuth​Deg"], "Line of sight in the world: azimuth from true north (degrees, positive east)",
  [#mono("elevation​Deg")], link(<t-iris-ElevationDeg>)[#"Elevation​Deg"], "Line of sight in the world: elevation from the local horizon (degrees, positive up)",
  [#mono("error​Deg")], link(<t-iris-AngleErrorDeg>)[#"Angle​Error​Deg"], "Angle between the line of sight and where the gimbal is told to look (degrees; 0 when released)",
  [#mono("on​Target")], link(<t-bool>)[#"bool"], "errorDeg is within the configuration's onTargetDeg",
  [#mono("at​Limit")], link(<t-bool>)[#"bool"], "An axis is held at its angle limit",
  [#mono("point")], link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"], "Where the line of sight meets the terrain, or the tracked target; not set when it meets neither",
  [#mono("slant​Range​M")], link(<t-iris-DistanceM>)[#"Distance​M"], "Distance from the camera to that point (metres; 0 when there is none)",
)
#facts[Named by #link(<t-iris-GimbalFeedback>)[#"Gimbal​Feedback"].]

==== #"GimbalStow" #chip("structures", "structure") <t-iris-GimbalStow>
#prose("Function stow: parks at the configuration's stow angles")
#facts[Named by #link(<t-iris-GimbalFunction>)[#"Gimbal​Function"].]

==== #"GimbalTrack" #chip("structures", "structure") <t-iris-GimbalTrack>
#prose("Function track: follows an entity, waiting for it while it is not there")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("entity")], link(<t-string>)[#"string"], "Entity to follow (its Sen object name, or its marking)",
)
#facts[Named by #link(<t-iris-GimbalFunction>)[#"Gimbal​Function"].]

==== #"GlobalConfiguration" #chip("structures", "structure") <t-iris-GlobalConfiguration>
#prose("Iris' rendering and window settings")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("general")], link(<t-iris-GeneralConfiguration>)[#"General​Configuration"], "General settings",
  [#mono("scalability")], link(<t-iris-ScalabilityConfiguration>)[#"Scalability​Configuration"], "Quality settings",
  [#mono("resolution")], link(<t-iris-ResolutionConfiguration>)[#"Resolution​Configuration"], "Window settings",
  [#mono("super​Resolution")], link(<t-iris-SuperResolutionConfiguration>)[#"Super​Resolution​Configuration"], "Upscaling settings",
)
#facts[Named by #link(<t-iris-IrisControl>)[#"Iris​Control"].]

==== #"InfraredFeedback" #chip("structures", "structure") <t-iris-InfraredFeedback>
#prose("What Iris makes of an InfraredSensor on one view (published by Iris in ViewFeedback)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("status")], link(<t-iris-IrStatus>)[#"Ir​Status"], "What the camera does now",
)
#facts[Named by #link(<t-iris-ViewFeedback>)[#"View​Feedback"].]

==== #"IrStages" #chip("structures", "structure") <t-iris-IrStages>
#prose("The IR camera's pipeline stages, each one on or off")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("atmosphere")], link(<t-bool>)[#"bool"], "Transmission and path radiance of the air",
  [#mono("clouds")], link(<t-bool>)[#"bool"], "Clouds in the band",
  [#mono("optics")], link(<t-bool>)[#"bool"], "Blur of the optics and the detector",
  [#mono("lag")], link(<t-bool>)[#"bool"], "Detector time constant (smear of moving scenes)",
  [#mono("noise")], link(<t-bool>)[#"bool"], "Temporal noise (NETD)",
  [#mono("fixed​Pattern")], link(<t-bool>)[#"bool"], "Fixed-pattern noise of the focal plane array",
  [#mono("drift")], link(<t-bool>)[#"bool"], "Offset drift between corrections",
  [#mono("column​Noise")], link(<t-bool>)[#"bool"], "Column noise of the read-out",
  [#mono("defects")], link(<t-bool>)[#"bool"], "Dead pixels",
  [#mono("quantization")], link(<t-bool>)[#"bool"], "Digitisation (ADC bits)",
  [#mono("agc")], link(<t-bool>)[#"bool"], "Automatic gain control",
  [#mono("dde")], link(<t-bool>)[#"bool"], "Digital detail enhancement",
  [#mono("symbology")], link(<t-bool>)[#"bool"], "Settings readout drawn over the image",
  [#mono("nuc")], link(<t-bool>)[#"bool"], "Shutter non-uniformity corrections (the image freezes for a moment)",
  [#mono("frame​Rate")], link(<t-bool>)[#"bool"], "The sensor's frame rate (frames held between its frames)",
  [#mono("exchange")], link(<t-bool>)[#"bool"], "Surfaces that walls, trees and vehicles shelter from the cold sky",
  [#mono("turbulence")], link(<t-bool>)[#"bool"], "Shimmer and blur of turbulent air (the sensor's turbulence)",
  [#mono("motion​Blur")], link(<t-bool>)[#"bool"], "Smear while the detector integrates and the camera turns",
  [#mono("local​Contrast")], link(<t-bool>)[#"bool"], "Every part of the picture has its own grey levels",
  [#mono("analogue")], link(<t-bool>)[#"bool"], "The analogue video line of old cameras (bandwidth, late lines, noise, two fields)",
  [#mono("compression")], link(<t-bool>)[#"bool"], "The video encoder of the camera's data link",
)
#facts[Named by #link(<t-iris-InfraredSensor>)[#"Infrared​Sensor"].]

==== #"IrStatus" #chip("structures", "structure") <t-iris-IrStatus>
#prose("What an IR camera does now (published by Iris in ViewFeedback, twice a second)")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("horizontal​Fov​Deg")], link(<t-iris-FieldOfViewDeg>)[#"Field​Of​View​Deg"], "Horizontal field of view (degrees)",
  [#mono("vertical​Fov​Deg")], link(<t-iris-FieldOfViewDeg>)[#"Field​Of​View​Deg"], "Vertical field of view (degrees)",
  [#mono("span​Min​C")], link(<t-iris-Celsius>)[#"Celsius"], "Scene temperature at the black end of the gain control's span (degrees Celsius)",
  [#mono("span​Max​C")], link(<t-iris-Celsius>)[#"Celsius"], "Scene temperature at the white end of the gain control's span (degrees Celsius)",
  [#mono("air​C")], link(<t-iris-Celsius>)[#"Celsius"], "Air temperature of the thermal model (degrees Celsius)",
  [#mono("nuc")], link(<t-bool>)[#"bool"], "A non-uniformity correction is under way (the image is frozen)",
  [#mono("nuc​Count")], link(<t-u32>)[#"u32"], "Non-uniformity corrections done since the camera started",
  [#mono("gpu​Ms")], link(<t-iris-Milliseconds>)[#"Milliseconds"], "GPU time of the IR pipeline per frame (milliseconds)",
)
#facts[Named by #link(<t-iris-InfraredFeedback>)[#"Infrared​Feedback"].]

==== #"LensClouds" #chip("structures", "structure") <t-iris-LensClouds>
#prose("Clouds in the lee of mountains, smooth like lenses. They stand still over the mountains around the camera while the wind (netn.Weather) blows through them")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("base")], link(<t-iris-DistanceM>)[#"Distance​M"], "Height of their base above mean sea level (metres)",
  [#mono("thickness")], link(<t-iris-DistanceM>)[#"Distance​M"], "Thickness of the thickest ones (metres)",
  [#mono("amount")], link(<t-iris-Fraction>)[#"Fraction"], "How many there are (0 = none, 1 = over all the larger mountains)",
)
#facts[Named by #link(<t-iris-WeatherDetails>)[#"Weather​Details"].]

==== #"LightArea" #chip("structures", "structure") <t-iris-LightArea>
#prose("A circle on the ground whose city lights (street lamps, lanterns, windows and rooms) have a brightness of their own")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("name")], link(<t-string>)[#"string"], "Name of the area, chosen by the host",
  [#mono("latitude")], link(<t-iris-LatitudeDeg>)[#"Latitude​Deg"], "Latitude of the centre (degrees, positive north)",
  [#mono("longitude")], link(<t-iris-LongitudeDeg>)[#"Longitude​Deg"], "Longitude of the centre (degrees, positive east)",
  [#mono("radius")], link(<t-iris-DistanceM>)[#"Distance​M"], "Radius on the ground (metres)",
  [#mono("level")], link(<t-iris-Fraction>)[#"Fraction"], "Brightness (0 off .. 1 as in the tileset)",
)
#facts[Named by #link(<t-iris-IrisControl>)[#"Iris​Control"], #link(<t-iris-LightAreas>)[#"Light​Areas"].]

==== #"LightGroupLevel" #chip("structures", "structure") <t-iris-LightGroupLevel>
#prose("Brightness of a group of lights")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("group")], link(<t-string>)[#"string"], "Path of the group, or the start of one: \"airport/SVQ/09-27/papi\", \"airport/SVQ\", \"obstruction\", \"district/madrid_latina\", \"city/street_lamps\", \"city/windows\"",
  [#mono("level")], link(<t-iris-Fraction>)[#"Fraction"], "Brightness (0 off .. 1 as in the tileset)",
)
#facts[Named by #link(<t-iris-LightGroupLevels>)[#"Light​Group​Levels"].]

==== #"MemoryInfo" #chip("structures", "structure") <t-iris-MemoryInfo>
#prose("Memory of the machine and of Iris")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("memory​Pressure​Status")], link(<t-iris-MemoryPressureStatus>)[#"Memory​Pressure​Status"], "Pressure, from the fraction still free",
  [#mono("physical​Memory")], link(<t-iris-MemoryStatus>)[#"Memory​Status"], "Physical memory of the machine, from the operating system",
  [#mono("virtual​Memory")], link(<t-iris-MemoryStatus>)[#"Memory​Status"], "Iris' memory (used, peaked) and what the system can still commit (available)",
)
#facts[Named by #link(<t-iris-IrisStatus>)[#"Iris​Status"].]

==== #"MemoryStatus" #chip("structures", "structure") <t-iris-MemoryStatus>
#prose("Use of one kind of memory")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("available")], link(<t-iris-GigaBytes>)[#"Giga​Bytes"], "Free (gigabytes)",
  [#mono("used")], link(<t-iris-GigaBytes>)[#"Giga​Bytes"], "In use (gigabytes)",
  [#mono("peaked")], link(<t-iris-GigaBytes>)[#"Giga​Bytes"], "Highest use seen since Iris started (gigabytes)",
  [#mono("total")], link(<t-iris-GigaBytes>)[#"Giga​Bytes"], "Total (gigabytes, 0 when unknown)",
)
#facts[Named by #link(<t-iris-MemoryInfo>)[#"Memory​Info"].]

==== #"Orientation" #chip("structures", "structure") <t-iris-Orientation>
#prose("Attitude as yaw, then pitch, then roll (intrinsic Z-Y-X rotations) from a reference frame")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("yaw")], link(<t-iris-YawDeg>)[#"Yaw​Deg"], "Turn about the down axis (degrees, positive right)",
  [#mono("pitch")], link(<t-iris-PitchDeg>)[#"Pitch​Deg"], "Turn about the new right axis (degrees, positive nose up)",
  [#mono("roll")], link(<t-iris-RollDeg>)[#"Roll​Deg"], "Turn about the new forward axis (degrees, positive right side down)",
)
#facts[Named by #link(<t-iris-FreeView>)[#"Free​View"], #link(<t-iris-Situation>)[#"Situation"].]

==== #"PlaceInfo" #chip("structures", "structure") <t-iris-PlaceInfo>
#prose("What a point of the map is called. A text is empty where the tileset knows none")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("description")], link(<t-string>)[#"string"], "All of it in one line, e.g. \"Calle de Toledo 82, 28005 Madrid (Imperial, Arganzuela)\"",
  [#mono("place")], link(<t-string>)[#"string"], "Name of the square, park or building that covers the point",
  [#mono("place​Kind")], link(<t-iris-PlaceKind>)[#"Place​Kind"], "What that place is; not set without a place",
  [#mono("street")], link(<t-string>)[#"string"], "Nearest street, at most 100 m away",
  [#mono("street​Distance")], link(<t-iris-DistanceM>)[#"Distance​M"], "Distance from the point to the middle of that street (metres)",
  [#mono("house​Number")], link(<t-string>)[#"string"], "Number of the nearest house in that street, at most 60 m away",
  [#mono("postcode")], link(<t-string>)[#"string"], "Postcode of that house, or of the nearest one",
  [#mono("neighbourhood")], link(<t-string>)[#"string"], "Neighbourhood, the smallest part of a town",
  [#mono("district")], link(<t-string>)[#"string"], "District of the town",
  [#mono("town")], link(<t-string>)[#"string"], "Town or village",
  [#mono("region")], link(<t-string>)[#"string"], "Region",
  [#mono("country")], link(<t-string>)[#"string"], "Country",
)
#facts[Named by #link(<t-iris-PlaceNames>)[#"Place​Names"].]

==== #"RequestInfo" #chip("structures", "structure") <t-iris-RequestInfo>
#prose("The standing requests of the host (heights above terrain, lines of sight) and how Iris keeps up with them")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("standing")], link(<t-u32>)[#"u32"], "Standing requests answered now",
  [#mono("late")], link(<t-u32>)[#"u32"], "Those that were due in the last frame and wait for the next: more work than the time Iris gives them per frame",
  [#mono("late​Frames")], link(<t-u32>)[#"u32"], "Frames that the longest waiting one is late now",
  [#mono("worst​Late​Frames")], link(<t-u32>)[#"u32"], "The most that one was late since the previous status update",
)
#facts[Named by #link(<t-iris-IrisStatus>)[#"Iris​Status"].]

==== #"ResolutionConfiguration" #chip("structures", "structure") <t-iris-ResolutionConfiguration>
#prose("Window settings")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("screen​Mode")], link(<t-iris-ScreenMode>)[#"Screen​Mode"], "How the window covers the screen",
  [#mono("resolution")], link(<t-iris-ScreenSize>)[#"Screen​Size"], "Size of the window (pixels; windowed mode only)",
)
#facts[Named by #link(<t-iris-GlobalConfiguration>)[#"Global​Configuration"].]

==== #"ScalabilityConfiguration" #chip("structures", "structure") <t-iris-ScalabilityConfiguration>
#prose("Quality of each rendering feature")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("overall​Quality")], link(<t-iris-ScalabilityValue>)[#"Scalability​Value"], "Quality of everything at once",
  [#mono("view​Distance​Quality")], link(<t-iris-ScalabilityValue>)[#"Scalability​Value"], "Detail of distant terrain",
  [#mono("anti​Aliasing​Quality")], link(<t-iris-ScalabilityValue>)[#"Scalability​Value"], "Anti-aliasing",
  [#mono("post​Processing​Quality")], link(<t-iris-ScalabilityValue>)[#"Scalability​Value"], "Post-processing (ambient occlusion)",
  [#mono("shadow​Quality")], link(<t-iris-ScalabilityValue>)[#"Scalability​Value"], "Shadows",
  [#mono("global​Illumination​Quality")], link(<t-iris-ScalabilityValue>)[#"Scalability​Value"], "Indirect lighting",
  [#mono("reflection​Quality")], link(<t-iris-ScalabilityValue>)[#"Scalability​Value"], "Reflections",
  [#mono("texture​Quality")], link(<t-iris-ScalabilityValue>)[#"Scalability​Value"], "Texture filtering",
  [#mono("visual​Effect​Quality")], link(<t-iris-ScalabilityValue>)[#"Scalability​Value"], "Visual effects",
  [#mono("foliage​Quality")], link(<t-iris-ScalabilityValue>)[#"Scalability​Value"], "Vegetation",
  [#mono("shading​Quality")], link(<t-iris-ScalabilityValue>)[#"Scalability​Value"], "Shading",
)
#facts[Named by #link(<t-iris-GlobalConfiguration>)[#"Global​Configuration"].]

==== #"ScreenPosition" #chip("structures", "structure") <t-iris-ScreenPosition>
#prose("Position of a rectangle's top left corner on the screen")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("x")], link(<t-iris-PixelPosition>)[#"Pixel​Position"], "From the left edge (pixels)",
  [#mono("y")], link(<t-iris-PixelPosition>)[#"Pixel​Position"], "From the top edge (pixels)",
)
#facts[Named by #link(<t-iris-DisplayConfiguration>)[#"Display​Configuration"], #link(<t-iris-Viewport>)[#"Viewport"].]

==== #"ScreenSize" #chip("structures", "structure") <t-iris-ScreenSize>
#prose("Size of a rectangle on the screen")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("width")], link(<t-iris-PixelLength>)[#"Pixel​Length"], "Width (pixels)",
  [#mono("height")], link(<t-iris-PixelLength>)[#"Pixel​Length"], "Height (pixels)",
)
#facts[Named by #link(<t-iris-DisplayConfiguration>)[#"Display​Configuration"], #link(<t-iris-ResolutionConfiguration>)[#"Resolution​Configuration"], #link(<t-iris-Viewport>)[#"Viewport"].]

==== #"SeaFog" #chip("structures", "structure") <t-iris-SeaFog>
#prose("Fog that lies on the sea and reaches a little over the coast")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("thickness")], link(<t-iris-DistanceM>)[#"Distance​M"], "Its height above the water (metres)",
  [#mono("amount")], link(<t-iris-Fraction>)[#"Fraction"], "How much of the sea it covers (0 = none, 1 = all)",
)
#facts[Named by #link(<t-iris-WeatherDetails>)[#"Weather​Details"].]

==== #"Situation" #chip("structures", "structure") <t-iris-Situation>
#prose("Position and orientation in the Entity Coordinate System")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("position")], link(<t-iris-CartesianPosition>)[#"Cartesian​Position"], "Position relative to the entity's origin",
  [#mono("orientation")], link(<t-iris-Orientation>)[#"Orientation"], "Orientation relative to the entity's axes (0, 0, 0: looking forward, level)",
)
#facts[Named by #link(<t-iris-AttachView>)[#"Attach​View"].]

==== #"SuperResolutionConfiguration" #chip("structures", "structure") <t-iris-SuperResolutionConfiguration>
#prose("Upscaling settings")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("method")], link(<t-iris-SuperResolutionValue>)[#"Super​Resolution​Value"], "Upscaling method",
  [#mono("screen​Percentage")], link(<t-iris-ScreenPercentage>)[#"Screen​Percentage"], "3D rendering resolution, percent of the window's (100 = native)",
  [#mono("optimal​Screen​Percentage")], link(<t-bool>)[#"bool"], "Use the method's own best resolution instead of screenPercentage",
)
#facts[Named by #link(<t-iris-GlobalConfiguration>)[#"Global​Configuration"].]

==== #"ThreadTime" #chip("structures", "structure") <t-iris-ThreadTime>
#prose("Time each thread spent on the last frame")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("game")], link(<t-iris-Milliseconds>)[#"Milliseconds"], "Main thread: scripts, physics, Sen (milliseconds)",
  [#mono("render")], link(<t-iris-Milliseconds>)[#"Milliseconds"], "Rendering, CPU side (milliseconds)",
  [#mono("rhi")], link(<t-iris-Milliseconds>)[#"Milliseconds"], "Render-thread setup of the GPU commands (milliseconds)",
  [#mono("gpu")], link(<t-iris-Milliseconds>)[#"Milliseconds"], "GPU (milliseconds)",
)
#facts[Named by #link(<t-iris-EngineInfo>)[#"Engine​Info"].]

==== #"VideoStreamStatus" #chip("structures", "structure") <t-iris-VideoStreamStatus>
#prose("What a stream does now")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("running")], link(<t-bool>)[#"bool"], "Encoding (false: stopped, or waiting to start)",
  [#mono("connected")], link(<t-bool>)[#"bool"], "The other end is there (a listener: a client is connected; a caller: the server; a file: it is open)",
  [#mono("encoder")], link(<t-string>)[#"string"], "FFmpeg encoder in use (e.g. h264_nvenc)",
  [#mono("hardware")], link(<t-bool>)[#"bool"], "The encoder runs on the GPU or a media engine",
  [#mono("width")], link(<t-u32>)[#"u32"], "Width of the encoded picture (pixels)",
  [#mono("height")], link(<t-u32>)[#"u32"], "Height of the encoded picture (pixels)",
  [#mono("fps​Encoded")], link(<t-iris-Hertz>)[#"Hertz"], "Frames encoded per second, over the last second",
  [#mono("bitrate​Kbps")], link(<t-iris-KilobitsPerSecond>)[#"Kilobits​Per​Second"], "Bitrate over the last second (kilobits per second)",
  [#mono("dropped​Frames")], link(<t-u64>)[#"u64"], "Frames dropped since the stream started",
  [#mono("reconnects")], link(<t-u32>)[#"u32"], "Reconnections since the stream started",
  [#mono("encode​Ms")], link(<t-iris-Milliseconds>)[#"Milliseconds"], "Encode time per frame, on the stream's own thread (milliseconds)",
  [#mono("error")], link(<t-string>)[#"string"], "The last error; empty if none",
)
#facts[Named by #link(<t-iris-VideoStream>)[#"Video​Stream"].]

==== #"ViewGlass" #chip("structures", "structure") <t-iris-ViewGlass>
#prose("The glass before a view. Rain wets it by itself, runs down, and is driven off by the airflow of a fast entity")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("kind")], link(<t-iris-GlassKind>)[#"Glass​Kind"], "What it is",
  [#mono("wipers")], link(<t-iris-WiperMode>)[#"Wiper​Mode"], "Wipers of a windscreen",
  [#mono("ice")], link(<t-iris-Fraction>)[#"Fraction"], "Ice grown in from the edges (0 = none, 1 = the whole glass)",
  [#mono("dirt")], link(<t-iris-Fraction>)[#"Fraction"], "Dust and specks (0 = clean)",
)
#facts[Named by #link(<t-iris-BaseView>)[#"Base​View"].]

==== #"Viewport" #chip("structures", "structure") <t-iris-Viewport>
#prose("A rectangle of Iris' window that shows one view")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("camera")], link(<t-string>)[#"string"], "Sen name of the view shown (one of IrisControl.availableCameras)",
  [#mono("position")], link(<t-iris-ScreenPosition>)[#"Screen​Position"], "Top left corner of the viewport in the window (pixels)",
  [#mono("size")], link(<t-iris-ScreenSize>)[#"Screen​Size"], "Size of the viewport (pixels)",
)
#facts[Named by #link(<t-iris-Viewports>)[#"Viewports"].]

==== #"Wildfire" #chip("structures", "structure") <t-iris-Wildfire>
#prose("A wildfire, or the land that one burnt")
#sen-table(
  columns: (COL-NAME, COL-TYPE, 1fr),
  table.header([*Name*], [*Type*], [*Description*]),
  [#mono("id")], link(<t-iris-WildfireId>)[#"Wildfire​Id"], "Its number",
  [#mono("state")], link(<t-iris-WildfireState>)[#"Wildfire​State"], "What there is to see of it",
  [#mono("position")], link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"], "Where it started (burnt area: the middle), at the height of the ground (WGS84 ellipsoid)",
  [#mono("burnt​Area")], link(<t-iris-AreaM2>)[#"Area​M2"], "Land burnt when the state last changed (square metres); getBurntArea() gives it now",
)
#facts[Named by #link(<t-iris-WildfireList>)[#"Wildfire​List"].]

#section("Enumerations", "enumerations")

#summary(
  (link(<t-iris-BuildingState>)[#"Building​State"], "Condition of a building", <t-iris-BuildingState>),
  (link(<t-iris-ChannelState>)[#"Channel​State"], "How far a computer of a scene shown on several is with the others", <t-iris-ChannelState>),
  (link(<t-iris-EoGainMode>)[#"Eo​Gain​Mode"], "Gain control of an EO camera", <t-iris-EoGainMode>),
  (link(<t-iris-GimbalMode>)[#"Gimbal​Mode"], "What the gimbal is doing", <t-iris-GimbalMode>),
  (link(<t-iris-GimbalTrackState>)[#"Gimbal​Track​State"], "How the tracker sees the target (mode track)", <t-iris-GimbalTrackState>),
  (link(<t-iris-GlassKind>)[#"Glass​Kind"], "What stands before a view", <t-iris-GlassKind>),
  (link(<t-iris-IrDisplay>)[#"Ir​Display"], "What the IR image shows", <t-iris-IrDisplay>),
  (link(<t-iris-IrGainMode>)[#"Ir​Gain​Mode"], "Gain control of an IR camera", <t-iris-IrGainMode>),
  (link(<t-iris-IrPalette>)[#"Ir​Palette"], "Colour palette of the IR image", <t-iris-IrPalette>),
  (link(<t-iris-MemoryPressureStatus>)[#"Memory​Pressure​Status"], "Memory pressure, from the fraction of memory still free (the estimate may leave out memory the system could reclaim by closing inactive processes or paging out)", <t-iris-MemoryPressureStatus>),
  (link(<t-iris-MirrorMode>)[#"Mirror​Mode"], "Mirroring of a view's image", <t-iris-MirrorMode>),
  (link(<t-iris-PlaceKind>)[#"Place​Kind"], "Kind of a place that has a name", <t-iris-PlaceKind>),
  (link(<t-iris-ScalabilityValue>)[#"Scalability​Value"], "Quality level of a rendering feature", <t-iris-ScalabilityValue>),
  (link(<t-iris-ScreenMode>)[#"Screen​Mode"], "How Iris' window covers the screen", <t-iris-ScreenMode>),
  (link(<t-iris-SpatialAlgorithm>)[#"Spatial​Algorithm"], "Dead reckoning algorithm (DIS / RPR)", <t-iris-SpatialAlgorithm>),
  (link(<t-iris-SuperResolutionValue>)[#"Super​Resolution​Value"], "Upscaling method of the 3D image", <t-iris-SuperResolutionValue>),
  (link(<t-iris-VideoCodec>)[#"Video​Codec"], "Video codec of a stream", <t-iris-VideoCodec>),
  (link(<t-iris-VideoQuality>)[#"Video​Quality"], "Encoder tuning of a stream", <t-iris-VideoQuality>),
  (link(<t-iris-WildfireState>)[#"Wildfire​State"], "What there is to see of a wildfire", <t-iris-WildfireState>),
  (link(<t-iris-WiperMode>)[#"Wiper​Mode"], "Wipers of a windscreen", <t-iris-WiperMode>),
)

==== #"BuildingState" #chip("enumerations", "enumeration") <t-iris-BuildingState>
#prose("Condition of a building")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("intact", [0]),
  ("damaged", [1]),
  ("collapsed", [2]),
)
#facts[Named by #link(<t-iris-BuildingInfo>)[#"Building​Info"], #link(<t-iris-BuildingManager>)[#"Building​Manager"], #link(<t-iris-BuildingStates>)[#"Building​States"], #link(<t-iris-ChangedBuilding>)[#"Changed​Building"].]

==== #"ChannelState" #chip("enumerations", "enumeration") <t-iris-ChannelState>
#prose("How far a computer of a scene shown on several is with the others")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("absent", [0]),
  ("late", [1]),
  ("in​Step", [2]),
)
#facts[Named by #link(<t-iris-ChannelInfo>)[#"Channel​Info"].]

==== #"EoGainMode" #chip("enumerations", "enumeration") <t-iris-EoGainMode>
#prose("Gain control of an EO camera")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("automatic", [0]),
  ("manual", [1]),
)
#facts[Named by #link(<t-iris-ElectroOpticSensor>)[#"Electro​Optic​Sensor"].]

==== #"GimbalMode" #chip("enumerations", "enumeration") <t-iris-GimbalMode>
#prose("What the gimbal is doing")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("off", [0]),
  ("stow", [1]),
  ("angles", [2]),
  ("azimuth​Elevation", [3]),
  ("rate", [4]),
  ("point", [5]),
  ("track", [6]),
  ("scan", [7]),
)
#facts[Named by #link(<t-iris-GimbalStatus>)[#"Gimbal​Status"].]

==== #"GimbalTrackState" #chip("enumerations", "enumeration") <t-iris-GimbalTrackState>
#prose("How the tracker sees the target (mode track)")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("none", [0]),
  ("acquiring", [1]),
  ("tracking", [2]),
  ("coasting", [3]),
  ("lost", [4]),
  ("limits", [5]),
)
#facts[Named by #link(<t-iris-GimbalStatus>)[#"Gimbal​Status"].]

==== #"GlassKind" #chip("enumerations", "enumeration") <t-iris-GlassKind>
#prose("What stands before a view")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("none", [0]),
  ("lens", [1]),
  ("windscreen", [2]),
)
#facts[Named by #link(<t-iris-ViewGlass>)[#"View​Glass"].]

==== #"IrDisplay" #chip("enumerations", "enumeration") <t-iris-IrDisplay>
#prose("What the IR image shows")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("sensor", [0]),
  ("temperature", [1]),
  ("emissivity", [2]),
)
#facts[Named by #link(<t-iris-InfraredSensor>)[#"Infrared​Sensor"].]

==== #"IrGainMode" #chip("enumerations", "enumeration") <t-iris-IrGainMode>
#prose("Gain control of an IR camera")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("automatic", [0]),
  ("manual", [1]),
)
#facts[Named by #link(<t-iris-InfraredSensor>)[#"Infrared​Sensor"].]

==== #"IrPalette" #chip("enumerations", "enumeration") <t-iris-IrPalette>
#prose("Colour palette of the IR image")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("white​Hot", [0]),
  ("ironbow", [1]),
  ("rainbow", [2]),
  ("green", [3]),
)
#facts[Named by #link(<t-iris-InfraredSensor>)[#"Infrared​Sensor"].]

==== #"MemoryPressureStatus" #chip("enumerations", "enumeration") <t-iris-MemoryPressureStatus>
#prose("Memory pressure, from the fraction of memory still free (the estimate may leave out memory the system could reclaim by closing inactive processes or paging out)")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("unknown", [0]),
  ("nominal", [1]),
  ("warning", [2]),
  ("critical", [3]),
)
#facts[Named by #link(<t-iris-MemoryInfo>)[#"Memory​Info"].]

==== #"MirrorMode" #chip("enumerations", "enumeration") <t-iris-MirrorMode>
#prose("Mirroring of a view's image")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("none", [0]),
  ("horizontal", [1]),
  ("vertical", [2]),
  ("horizontal​And​Vertical", [3]),
)
#facts[Named by #link(<t-iris-BaseView>)[#"Base​View"].]

==== #"PlaceKind" #chip("enumerations", "enumeration") <t-iris-PlaceKind>
#prose("Kind of a place that has a name")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("landmark", [0]),
  ("building", [1]),
  ("church", [2]),
  ("square", [3]),
  ("park", [4]),
  ("water", [5]),
  ("cemetery", [6]),
  ("sports", [7]),
  ("hospital", [8]),
  ("school", [9]),
)
#facts[Named by #link(<t-iris-PlaceInfo>)[#"Place​Info"].]

==== #"ScalabilityValue" #chip("enumerations", "enumeration") <t-iris-ScalabilityValue>
#prose("Quality level of a rendering feature")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("low", [0]),
  ("medium", [1]),
  ("high", [2]),
  ("epic", [3]),
  ("cinematic", [4]),
)
#facts[Named by #link(<t-iris-ScalabilityConfiguration>)[#"Scalability​Configuration"].]

==== #"ScreenMode" #chip("enumerations", "enumeration") <t-iris-ScreenMode>
#prose("How Iris' window covers the screen")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("windowed", [0]),
  ("fullscreen", [1]),
  ("windowed​Fullscreen", [2]),
)
#facts[Named by #link(<t-iris-ResolutionConfiguration>)[#"Resolution​Configuration"].]

==== #"SpatialAlgorithm" #chip("enumerations", "enumeration") <t-iris-SpatialAlgorithm>
#prose("Dead reckoning algorithm (DIS / RPR)")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("dr​Static", [0]),
  ("dr​FPW", [1]),
  ("dr​RPW", [2]),
  ("dr​RVW", [3]),
  ("dr​FVW", [4]),
  ("dr​FPB", [5]),
  ("dr​RPB", [6]),
  ("dr​RVB", [7]),
  ("dr​FVB", [8]),
)
#facts[Named by #link(<t-iris-DeadReckoningConfiguration>)[#"Dead​Reckoning​Configuration"].]

==== #"SuperResolutionValue" #chip("enumerations", "enumeration") <t-iris-SuperResolutionValue>
#prose("Upscaling method of the 3D image")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("tsr", [0]),
  ("dlss", [1]),
  ("fsr", [2]),
  ("xess", [3]),
)
#facts[Named by #link(<t-iris-SuperResolutionConfiguration>)[#"Super​Resolution​Configuration"].]

==== #"VideoCodec" #chip("enumerations", "enumeration") <t-iris-VideoCodec>
#prose("Video codec of a stream")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("automatic", [0]),
  ("h264", [1]),
  ("hevc", [2]),
  ("av1", [3]),
  ("mjpeg", [4]),
)
#facts[Named by #link(<t-iris-VideoStream>)[#"Video​Stream"].]

==== #"VideoQuality" #chip("enumerations", "enumeration") <t-iris-VideoQuality>
#prose("Encoder tuning of a stream")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("fast​Good", [0]),
  ("ultra​Low​Latency", [1]),
  ("high​Quality", [2]),
  ("low​Bandwidth", [3]),
)
#facts[Named by #link(<t-iris-VideoStream>)[#"Video​Stream"].]

==== #"WildfireState" #chip("enumerations", "enumeration") <t-iris-WildfireState>
#prose("What there is to see of a wildfire")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("burning", [0]),
  ("out", [1]),
  ("burnt​Area", [2]),
)
#facts[Named by #link(<t-iris-Wildfire>)[#"Wildfire"], #link(<t-iris-WildfireManager>)[#"Wildfire​Manager"].]

==== #"WiperMode" #chip("enumerations", "enumeration") <t-iris-WiperMode>
#prose("Wipers of a windscreen")
#facts[Held as #mono("u8").]
#enum-columns(3,
  ("automatic", [0]),
  ("off", [1]),
  ("intermittent", [2]),
  ("slow", [3]),
  ("fast", [4]),
)
#facts[Named by #link(<t-iris-ViewGlass>)[#"View​Glass"].]

#section("Variant records", "variants")

#summary(
  (link(<t-iris-GimbalFunction>)[#"Gimbal​Function"], "What the gimbal is told to do. Not set by the host: angles 0, 0 (along the mount's axes)", <t-iris-GimbalFunction>),
)

==== #"GimbalFunction" #chip("variants", "variant") <t-iris-GimbalFunction>
#prose("What the gimbal is told to do. Not set by the host: angles 0, 0 (along the mount's axes)")
#sen-table(
  columns: (COL-NAME, 1fr),
  table.header([*Type*], [*Description*]),
  link(<t-iris-GimbalAngles>)[#"Gimbal​Angles"], "Holds pan and tilt relative to the mount",
  link(<t-iris-GimbalAzimuthElevation>)[#"Gimbal​Azimuth​Elevation"], "Holds a direction in space",
  link(<t-iris-GimbalLookAt>)[#"Gimbal​Look​At"], "Looks at a geodetic point",
  link(<t-iris-GimbalTrack>)[#"Gimbal​Track"], "Follows an entity",
  link(<t-iris-GimbalLockPoint>)[#"Gimbal​Lock​Point"], "Holds the terrain point at the centre of the image",
  link(<t-iris-GimbalRates>)[#"Gimbal​Rates"], "Slews at set rates",
  link(<t-iris-GimbalStow>)[#"Gimbal​Stow"], "Parks at the stow angles",
  link(<t-iris-GimbalLookAtGround>)[#"Gimbal​Look​At​Ground"], "Looks at the terrain at a latitude and longitude",
  link(<t-iris-GimbalScan>)[#"Gimbal​Scan"], "Sector scan",
  link(<t-iris-GimbalRelease>)[#"Gimbal​Release"], "No demand: points along the mount",
)
#facts[Named by #link(<t-iris-GimbalView>)[#"Gimbal​View"].]

#section("Arrays", "sequences")

#summary(
  (link(<t-iris-BuildingList>)[#"Building​List"], "List of buildings", <t-iris-BuildingList>),
  (link(<t-iris-BuildingStates>)[#"Building​States"], "List of building states", <t-iris-BuildingStates>),
  (link(<t-iris-ChangedBuildings>)[#"Changed​Buildings"], "List of buildings that are not intact", <t-iris-ChangedBuildings>),
  (link(<t-iris-ChannelInfos>)[#"Channel​Infos"], "Channels, by name", <t-iris-ChannelInfos>),
  (link(<t-iris-EntityList>)[#"Entity​List"], "List of entities", <t-iris-EntityList>),
  (link(<t-iris-EntityMappings>)[#"Entity​Mappings"], "List of entity mappings", <t-iris-EntityMappings>),
  (link(<t-iris-LightAreas>)[#"Light​Areas"], "List of light areas", <t-iris-LightAreas>),
  (link(<t-iris-LightGroupLevels>)[#"Light​Group​Levels"], "List of light groups", <t-iris-LightGroupLevels>),
  (link(<t-iris-Outline>)[#"Outline"], "Corners of an area on the map; their height does not matter", <t-iris-Outline>),
  (link(<t-iris-StringList>)[#"String​List"], "List of strings", <t-iris-StringList>),
  (link(<t-iris-Viewports>)[#"Viewports"], "List of viewports", <t-iris-Viewports>),
  (link(<t-iris-WildfireList>)[#"Wildfire​List"], "List of wildfires", <t-iris-WildfireList>),
)

==== #"BuildingList" #chip("sequences", "sequence") <t-iris-BuildingList>
#prose("List of buildings")
#declared[#kw[sequence]\<#link(<t-iris-BuildingInfo>)[#"Building​Info"]\> #"Building​List"#";"]
#facts[Named by #link(<t-iris-BuildingManager>)[#"Building​Manager"].]

==== #"BuildingStates" #chip("sequences", "sequence") <t-iris-BuildingStates>
#prose("List of building states")
#declared[#kw[sequence]\<#link(<t-iris-BuildingState>)[#"Building​State"]\> #"Building​States"#";"]
#facts[Named by #link(<t-iris-BuildingInfo>)[#"Building​Info"].]

==== #"ChangedBuildings" #chip("sequences", "sequence") <t-iris-ChangedBuildings>
#prose("List of buildings that are not intact")
#declared[#kw[sequence]\<#link(<t-iris-ChangedBuilding>)[#"Changed​Building"]\> #"Changed​Buildings"#";"]
#facts[Named by #link(<t-iris-BuildingManager>)[#"Building​Manager"].]

==== #"ChannelInfos" #chip("sequences", "sequence") <t-iris-ChannelInfos>
#prose("Channels, by name")
#declared[#kw[sequence]\<#link(<t-iris-ChannelInfo>)[#"Channel​Info"]\> #"Channel​Infos"#";"]
#facts[Named by #link(<t-iris-ChannelGroup>)[#"Channel​Group"].]

==== #"EntityList" #chip("sequences", "sequence") <t-iris-EntityList>
#prose("List of entities")
#declared[#kw[sequence]\<#link(<t-iris-EntityListElement>)[#"Entity​List​Element"]\> #"Entity​List"#";"]
#facts[Named by #link(<t-iris-IrisControl>)[#"Iris​Control"].]

==== #"EntityMappings" #chip("sequences", "sequence") <t-iris-EntityMappings>
#prose("List of entity mappings")
#declared[#kw[sequence]\<#link(<t-iris-EntityMapping>)[#"Entity​Mapping"]\> #"Entity​Mappings"#";"]
#facts[Named by #link(<t-iris-IrisControl>)[#"Iris​Control"].]

==== #"LightAreas" #chip("sequences", "sequence") <t-iris-LightAreas>
#prose("List of light areas")
#declared[#kw[sequence]\<#link(<t-iris-LightArea>)[#"Light​Area"]\> #"Light​Areas"#";"]
#facts[Named by #link(<t-iris-IrisControl>)[#"Iris​Control"].]

==== #"LightGroupLevels" #chip("sequences", "sequence") <t-iris-LightGroupLevels>
#prose("List of light groups")
#declared[#kw[sequence]\<#link(<t-iris-LightGroupLevel>)[#"Light​Group​Level"]\> #"Light​Group​Levels"#";"]
#facts[Named by #link(<t-iris-IrisControl>)[#"Iris​Control"].]

==== #"Outline" #chip("sequences", "sequence") <t-iris-Outline>
#prose("Corners of an area on the map; their height does not matter")
#declared[#kw[sequence]\<#link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"]\> #"Outline"#";"]
#facts[Named by #link(<t-iris-WildfireManager>)[#"Wildfire​Manager"].]

==== #"StringList" #chip("sequences", "sequence") <t-iris-StringList>
#prose("List of strings")
#declared[#kw[sequence]\<#link(<t-string>)[#"string"]\> #"String​List"#";"]
#facts[Named by #link(<t-iris-EntityMapping>)[#"Entity​Mapping"], #link(<t-iris-GimbalFeedback>)[#"Gimbal​Feedback"], #link(<t-iris-IrisControl>)[#"Iris​Control"].]

==== #"Viewports" #chip("sequences", "sequence") <t-iris-Viewports>
#prose("List of viewports")
#declared[#kw[sequence]\<#link(<t-iris-Viewport>)[#"Viewport"]\> #"Viewports"#";"]
#facts[Named by #link(<t-iris-DisplayConfiguration>)[#"Display​Configuration"].]

==== #"WildfireList" #chip("sequences", "sequence") <t-iris-WildfireList>
#prose("List of wildfires")
#declared[#kw[sequence]\<#link(<t-iris-Wildfire>)[#"Wildfire"]\> #"Wildfire​List"#";"]
#facts[Named by #link(<t-iris-WildfireManager>)[#"Wildfire​Manager"].]

#section("Quantities", "quantities")

#summary(
  (link(<t-iris-AngleErrorDeg>)[#"Angle​Error​Deg"], "Angle between two directions (degrees)", <t-iris-AngleErrorDeg>),
  (link(<t-iris-AreaM2>)[#"Area​M2"], "Area on the ground (square metres, >= 0)", <t-iris-AreaM2>),
  (link(<t-iris-AzimuthDeg>)[#"Azimuth​Deg"], "Azimuth from true north (degrees, positive east)", <t-iris-AzimuthDeg>),
  (link(<t-iris-Celsius>)[#"Celsius"], "Quantities: other Temperature (degrees Celsius)", <t-iris-Celsius>),
  (link(<t-iris-Damping>)[#"Damping"], "Damping coefficient of a smoothing filter (>= 0; higher settles with less overshoot)", <t-iris-Damping>),
  (link(<t-iris-Decibels>)[#"Decibels"], "Quantities of an EO camera Gain (decibels)", <t-iris-Decibels>),
  (link(<t-iris-DegreesF64>)[#"Degrees​F64"], "Quantities: angles Angle (degrees, any value)", <t-iris-DegreesF64>),
  (link(<t-iris-DegreesPerSecond>)[#"Degrees​Per​Second"], "Angular rate (degrees per second, signed)", <t-iris-DegreesPerSecond>),
  (link(<t-iris-DegreesPerSecondSquared>)[#"Degrees​Per​Second​Squared"], "Angular acceleration (degrees per second squared, >= 0)", <t-iris-DegreesPerSecondSquared>),
  (link(<t-iris-DistanceF32>)[#"Distance​F32"], "Distance (metres, >= 0), single precision", <t-iris-DistanceF32>),
  (link(<t-iris-DistanceM>)[#"Distance​M"], "Distance (metres, >= 0)", <t-iris-DistanceM>),
  (link(<t-iris-ElevationDeg>)[#"Elevation​Deg"], "Elevation from the local horizon (degrees, positive up)", <t-iris-ElevationDeg>),
  (link(<t-iris-EoGainDb>)[#"Eo​Gain​Db"], "Gain of the camera's amplifier (decibels)", <t-iris-EoGainDb>),
  (link(<t-iris-ExposureValue>)[#"Exposure​Value"], "Exposure shift (EV: stops, +1 = twice the light)", <t-iris-ExposureValue>),
  (link(<t-iris-FNumber>)[#"FNumber"], "Aperture as focal length over pupil diameter (f-number)", <t-iris-FNumber>),
  (link(<t-iris-FieldOfViewDeg>)[#"Field​Of​View​Deg"], "Full angle of a field of view (degrees)", <t-iris-FieldOfViewDeg>),
  (link(<t-iris-Fraction>)[#"Fraction"], "Ratio from 0 (none) to 1 (all)", <t-iris-Fraction>),
  (link(<t-iris-FrustumAngleDeg>)[#"Frustum​Angle​Deg"], "Angle of a frustum edge from the view axis (degrees)", <t-iris-FrustumAngleDeg>),
  (link(<t-iris-GigaBytes>)[#"Giga​Bytes"], "Quantities of the status Memory size (gigabytes, 2^30 bytes)", <t-iris-GigaBytes>),
  (link(<t-iris-GimbalAngleDeg>)[#"Gimbal​Angle​Deg"], "Quantities of a gimbal Pan or tilt relative to the mount (degrees)", <t-iris-GimbalAngleDeg>),
  (link(<t-iris-Hertz>)[#"Hertz"], "Frequency or rate of events (hertz, >= 0)", <t-iris-Hertz>),
  (link(<t-iris-IrGain>)[#"Ir​Gain"], "Quantities of an IR camera Contrast over the sensor's scene range (1 = all of it, higher stretches a narrower span)", <t-iris-IrGain>),
  (link(<t-iris-JoystickAxis>)[#"Joystick​Axis"], "Deflection of a joystick axis (-1 .. 1, 0 centred)", <t-iris-JoystickAxis>),
  (link(<t-iris-KilobitsPerSecond>)[#"Kilobits​Per​Second"], "Quantities of a stream Bitrate (kilobits per second)", <t-iris-KilobitsPerSecond>),
  (link(<t-iris-Kilometers>)[#"Kilometers"], "Long distance (kilometres, >= 0)", <t-iris-Kilometers>),
  (link(<t-iris-LatitudeDeg>)[#"Latitude​Deg"], "Latitude (degrees, positive north)", <t-iris-LatitudeDeg>),
  (link(<t-iris-LongitudeDeg>)[#"Longitude​Deg"], "Longitude (degrees, positive east)", <t-iris-LongitudeDeg>),
  (link(<t-iris-MaxDegreesPerSecond>)[#"Max​Degrees​Per​Second"], "Highest angular rate (degrees per second, >= 0)", <t-iris-MaxDegreesPerSecond>),
  (link(<t-iris-MetersF64>)[#"Meters​F64"], "Quantities: lengths Coordinate or offset along an axis (metres, any sign)", <t-iris-MetersF64>),
  (link(<t-iris-Microradians>)[#"Microradians"], "Small angle, RMS of a jitter or a noise (microradians, >= 0)", <t-iris-Microradians>),
  (link(<t-iris-Millimeters>)[#"Millimeters"], "Length of an optical element (millimetres, >= 0)", <t-iris-Millimeters>),
  (link(<t-iris-Milliseconds>)[#"Milliseconds"], "Duration (milliseconds, >= 0)", <t-iris-Milliseconds>),
  (link(<t-iris-MillisecondsU64>)[#"Milliseconds​U64"], "Duration (whole milliseconds)", <t-iris-MillisecondsU64>),
  (link(<t-iris-Percentage>)[#"Percentage"], "Percentage (100 = all)", <t-iris-Percentage>),
  (link(<t-iris-PitchDeg>)[#"Pitch​Deg"], "Pitch angle (degrees, positive nose up)", <t-iris-PitchDeg>),
  (link(<t-iris-PixelLength>)[#"Pixel​Length"], "Quantities: the screen Length on the screen (pixels, >= 1)", <t-iris-PixelLength>),
  (link(<t-iris-PixelPosition>)[#"Pixel​Position"], "Position on the screen (pixels from the top left corner)", <t-iris-PixelPosition>),
  (link(<t-iris-RollDeg>)[#"Roll​Deg"], "Roll angle (degrees, positive right side down)", <t-iris-RollDeg>),
  (link(<t-iris-ScreenPercentage>)[#"Screen​Percentage"], "Quantities: rendering 3D rendering resolution (percent of the window's; Iris clamps it to 25 .. 200)", <t-iris-ScreenPercentage>),
  (link(<t-iris-Seconds>)[#"Seconds"], "Quantities: times and frequencies Duration (seconds, >= 0)", <t-iris-Seconds>),
  (link(<t-iris-SectorWidthDeg>)[#"Sector​Width​Deg"], "Width of a scanned sector (degrees)", <t-iris-SectorWidthDeg>),
  (link(<t-iris-SpreadFactor>)[#"Spread​Factor"], "How fast a fire spreads, compared with what the land, the slope and the wind give (1 = as fast)", <t-iris-SpreadFactor>),
  (link(<t-iris-TimeScale>)[#"Time​Scale"], "Speed of time (1 = real time)", <t-iris-TimeScale>),
  (link(<t-iris-Turbulence>)[#"Turbulence"], "Quantities of every camera Strength of the air's turbulence (0 none, 1 moderate, 3 strong)", <t-iris-Turbulence>),
  (link(<t-iris-WildfireId>)[#"Wildfire​Id"], "Number of a wildfire or a burnt area, given by Iris (1, 2, ...)", <t-iris-WildfireId>),
  (link(<t-iris-YawDeg>)[#"Yaw​Deg"], "Yaw angle (degrees, positive right)", <t-iris-YawDeg>),
)

==== #"AngleErrorDeg" #chip("quantities", "quantity") <t-iris-AngleErrorDeg>
#prose("Angle between two directions (degrees)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Angle​Error​Deg"#";"#text(fill: luma(140), "// min 0, max 180")]
#facts[Named by #link(<t-iris-GimbalConfiguration>)[#"Gimbal​Configuration"], #link(<t-iris-GimbalStatus>)[#"Gimbal​Status"].]

==== #"AreaM2" #chip("quantities", "quantity") <t-iris-AreaM2>
#prose("Area on the ground (square metres, >= 0)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Area​M2"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-Wildfire>)[#"Wildfire"], #link(<t-iris-WildfireManager>)[#"Wildfire​Manager"].]

==== #"AzimuthDeg" #chip("quantities", "quantity") <t-iris-AzimuthDeg>
#prose("Azimuth from true north (degrees, positive east)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Azimuth​Deg"#";"#text(fill: luma(140), "// min -180, max 180")]
#facts[Named by #link(<t-iris-GimbalAzimuthElevation>)[#"Gimbal​Azimuth​Elevation"], #link(<t-iris-GimbalScan>)[#"Gimbal​Scan"], #link(<t-iris-GimbalStatus>)[#"Gimbal​Status"].]

==== #"Celsius" #chip("quantities", "quantity") <t-iris-Celsius>
#prose("Quantities: other Temperature (degrees Celsius)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°C"$)\> #"Celsius"#";"#text(fill: luma(140), "// min -273.15")]
#facts[Named by #link(<t-iris-InfraredSensor>)[#"Infrared​Sensor"], #link(<t-iris-IrStatus>)[#"Ir​Status"].]

==== #"Damping" #chip("quantities", "quantity") <t-iris-Damping>
#prose("Damping coefficient of a smoothing filter (>= 0; higher settles with less overshoot)")
#declared[#kw[quantity]\<#link(<t-f32>)[#"f32"]\> #"Damping"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-DeadReckoningConfiguration>)[#"Dead​Reckoning​Configuration"].]

==== #"Decibels" #chip("quantities", "quantity") <t-iris-Decibels>
#prose("Quantities of an EO camera Gain (decibels)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Decibels"#";"]
#facts[Named by #link(<t-iris-EoStatus>)[#"Eo​Status"].]

==== #"DegreesF64" #chip("quantities", "quantity") <t-iris-DegreesF64>
#prose("Quantities: angles Angle (degrees, any value)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Degrees​F64"#";"]
#facts[Named by #link(<t-iris-GimbalScan>)[#"Gimbal​Scan"].]

==== #"DegreesPerSecond" #chip("quantities", "quantity") <t-iris-DegreesPerSecond>
#prose("Angular rate (degrees per second, signed)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"\/"s"$)\> #"Degrees​Per​Second"#";"]
#facts[Named by #link(<t-iris-GimbalRates>)[#"Gimbal​Rates"], #link(<t-iris-GimbalStatus>)[#"Gimbal​Status"].]

==== #"DegreesPerSecondSquared" #chip("quantities", "quantity") <t-iris-DegreesPerSecondSquared>
#prose("Angular acceleration (degrees per second squared, >= 0)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Degrees​Per​Second​Squared"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-GimbalConfiguration>)[#"Gimbal​Configuration"].]

==== #"DistanceF32" #chip("quantities", "quantity") <t-iris-DistanceF32>
#prose("Distance (metres, >= 0), single precision")
#declared[#kw[quantity]\<#link(<t-f32>)[#"f32"], #lit($"m"$)\> #"Distance​F32"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-Clip>)[#"Clip"].]

==== #"DistanceM" #chip("quantities", "quantity") <t-iris-DistanceM>
#prose("Distance (metres, >= 0)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"m"$)\> #"Distance​M"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-BuildingInfo>)[#"Building​Info"], #link(<t-iris-BuildingManager>)[#"Building​Manager"], #link(<t-iris-DeadReckoningConfiguration>)[#"Dead​Reckoning​Configuration"], #link(<t-iris-ElectroOpticSensor>)[#"Electro​Optic​Sensor"], #link(<t-iris-EoStatus>)[#"Eo​Status"], #link(<t-iris-GimbalStatus>)[#"Gimbal​Status"], #link(<t-iris-LensClouds>)[#"Lens​Clouds"], #link(<t-iris-LightArea>)[#"Light​Area"], #link(<t-iris-PlaceInfo>)[#"Place​Info"], #link(<t-iris-SeaFog>)[#"Sea​Fog"], #link(<t-iris-WeatherDetails>)[#"Weather​Details"], #link(<t-iris-WildfireManager>)[#"Wildfire​Manager"].]

==== #"ElevationDeg" #chip("quantities", "quantity") <t-iris-ElevationDeg>
#prose("Elevation from the local horizon (degrees, positive up)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Elevation​Deg"#";"#text(fill: luma(140), "// min -90, max 90")]
#facts[Named by #link(<t-iris-GimbalAzimuthElevation>)[#"Gimbal​Azimuth​Elevation"], #link(<t-iris-GimbalScan>)[#"Gimbal​Scan"], #link(<t-iris-GimbalStatus>)[#"Gimbal​Status"].]

==== #"EoGainDb" #chip("quantities", "quantity") <t-iris-EoGainDb>
#prose("Gain of the camera's amplifier (decibels)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Eo​Gain​Db"#";"#text(fill: luma(140), "// min 0, max 48")]
#facts[Named by #link(<t-iris-ElectroOpticSensor>)[#"Electro​Optic​Sensor"].]

==== #"ExposureValue" #chip("quantities", "quantity") <t-iris-ExposureValue>
#prose("Exposure shift (EV: stops, +1 = twice the light)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Exposure​Value"#";"#text(fill: luma(140), "// min -3, max 3")]
#facts[Named by #link(<t-iris-ElectroOpticSensor>)[#"Electro​Optic​Sensor"].]

==== #"FNumber" #chip("quantities", "quantity") <t-iris-FNumber>
#prose("Aperture as focal length over pupil diameter (f-number)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"FNumber"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-EoStatus>)[#"Eo​Status"].]

==== #"FieldOfViewDeg" #chip("quantities", "quantity") <t-iris-FieldOfViewDeg>
#prose("Full angle of a field of view (degrees)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Field​Of​View​Deg"#";"#text(fill: luma(140), "// min 0, max 180")]
#facts[Named by #link(<t-iris-ElectroOpticSensor>)[#"Electro​Optic​Sensor"], #link(<t-iris-EoStatus>)[#"Eo​Status"], #link(<t-iris-InfraredSensor>)[#"Infrared​Sensor"], #link(<t-iris-IrStatus>)[#"Ir​Status"].]

==== #"Fraction" #chip("quantities", "quantity") <t-iris-Fraction>
#prose("Ratio from 0 (none) to 1 (all)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Fraction"#";"#text(fill: luma(140), "// min 0, max 1")]
#facts[Named by #link(<t-iris-EoStatus>)[#"Eo​Status"], #link(<t-iris-InfraredSensor>)[#"Infrared​Sensor"], #link(<t-iris-IrisControl>)[#"Iris​Control"], #link(<t-iris-LensClouds>)[#"Lens​Clouds"], #link(<t-iris-LightArea>)[#"Light​Area"], #link(<t-iris-LightGroupLevel>)[#"Light​Group​Level"], #link(<t-iris-SeaFog>)[#"Sea​Fog"], #link(<t-iris-ViewGlass>)[#"View​Glass"], #link(<t-iris-WeatherDetails>)[#"Weather​Details"].]

==== #"FrustumAngleDeg" #chip("quantities", "quantity") <t-iris-FrustumAngleDeg>
#prose("Angle of a frustum edge from the view axis (degrees)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Frustum​Angle​Deg"#";"#text(fill: luma(140), "// min -90, max 90")]
#facts[Named by #link(<t-iris-FoV>)[#"Fo​V"].]

==== #"GigaBytes" #chip("quantities", "quantity") <t-iris-GigaBytes>
#prose("Quantities of the status Memory size (gigabytes, 2^30 bytes)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Giga​Bytes"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-GPUInfo>)[#"GPUInfo"], #link(<t-iris-MemoryStatus>)[#"Memory​Status"].]

==== #"GimbalAngleDeg" #chip("quantities", "quantity") <t-iris-GimbalAngleDeg>
#prose("Quantities of a gimbal Pan or tilt relative to the mount (degrees)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Gimbal​Angle​Deg"#";"#text(fill: luma(140), "// min -180, max 180")]
#facts[Named by #link(<t-iris-GimbalAngles>)[#"Gimbal​Angles"], #link(<t-iris-GimbalConfiguration>)[#"Gimbal​Configuration"], #link(<t-iris-GimbalStatus>)[#"Gimbal​Status"].]

==== #"Hertz" #chip("quantities", "quantity") <t-iris-Hertz>
#prose("Frequency or rate of events (hertz, >= 0)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"hz"$)\> #"Hertz"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-GimbalConfiguration>)[#"Gimbal​Configuration"], #link(<t-iris-VideoStreamStatus>)[#"Video​Stream​Status"].]

==== #"IrGain" #chip("quantities", "quantity") <t-iris-IrGain>
#prose("Quantities of an IR camera Contrast over the sensor's scene range (1 = all of it, higher stretches a narrower span)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Ir​Gain"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-InfraredSensor>)[#"Infrared​Sensor"].]

==== #"JoystickAxis" #chip("quantities", "quantity") <t-iris-JoystickAxis>
#prose("Deflection of a joystick axis (-1 .. 1, 0 centred)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Joystick​Axis"#";"#text(fill: luma(140), "// min -1, max 1")]
#facts[Named by #link(<t-iris-GimbalJoystick>)[#"Gimbal​Joystick"].]

==== #"KilobitsPerSecond" #chip("quantities", "quantity") <t-iris-KilobitsPerSecond>
#prose("Quantities of a stream Bitrate (kilobits per second)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Kilobits​Per​Second"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-VideoStreamStatus>)[#"Video​Stream​Status"].]

==== #"Kilometers" #chip("quantities", "quantity") <t-iris-Kilometers>
#prose("Long distance (kilometres, >= 0)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"km"$)\> #"Kilometers"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-ElectroOpticSensor>)[#"Electro​Optic​Sensor"], #link(<t-iris-InfraredSensor>)[#"Infrared​Sensor"].]

==== #"LatitudeDeg" #chip("quantities", "quantity") <t-iris-LatitudeDeg>
#prose("Latitude (degrees, positive north)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Latitude​Deg"#";"#text(fill: luma(140), "// min -90, max 90")]
#facts[Named by #link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"], #link(<t-iris-GimbalLookAtGround>)[#"Gimbal​Look​At​Ground"], #link(<t-iris-LightArea>)[#"Light​Area"].]

==== #"LongitudeDeg" #chip("quantities", "quantity") <t-iris-LongitudeDeg>
#prose("Longitude (degrees, positive east)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Longitude​Deg"#";"#text(fill: luma(140), "// min -180, max 180")]
#facts[Named by #link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"], #link(<t-iris-GimbalLookAtGround>)[#"Gimbal​Look​At​Ground"], #link(<t-iris-LightArea>)[#"Light​Area"].]

==== #"MaxDegreesPerSecond" #chip("quantities", "quantity") <t-iris-MaxDegreesPerSecond>
#prose("Highest angular rate (degrees per second, >= 0)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"\/"s"$)\> #"Max​Degrees​Per​Second"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-GimbalConfiguration>)[#"Gimbal​Configuration"], #link(<t-iris-GimbalScan>)[#"Gimbal​Scan"].]

==== #"MetersF64" #chip("quantities", "quantity") <t-iris-MetersF64>
#prose("Quantities: lengths Coordinate or offset along an axis (metres, any sign)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"m"$)\> #"Meters​F64"#";"]
#facts[Named by #link(<t-iris-CartesianPosition>)[#"Cartesian​Position"], #link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"].]

==== #"Microradians" #chip("quantities", "quantity") <t-iris-Microradians>
#prose("Small angle, RMS of a jitter or a noise (microradians, >= 0)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"urad"$)\> #"Microradians"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-GimbalConfiguration>)[#"Gimbal​Configuration"].]

==== #"Millimeters" #chip("quantities", "quantity") <t-iris-Millimeters>
#prose("Length of an optical element (millimetres, >= 0)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"mm"$)\> #"Millimeters"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-ElectroOpticFeedback>)[#"Electro​Optic​Feedback"], #link(<t-iris-ElectroOpticSensor>)[#"Electro​Optic​Sensor"].]

==== #"Milliseconds" #chip("quantities", "quantity") <t-iris-Milliseconds>
#prose("Duration (milliseconds, >= 0)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"ms"$)\> #"Milliseconds"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-ChannelInfo>)[#"Channel​Info"], #link(<t-iris-EngineInfo>)[#"Engine​Info"], #link(<t-iris-EntityInfo>)[#"Entity​Info"], #link(<t-iris-EoStatus>)[#"Eo​Status"], #link(<t-iris-IrStatus>)[#"Ir​Status"], #link(<t-iris-ThreadTime>)[#"Thread​Time"], #link(<t-iris-VideoStreamStatus>)[#"Video​Stream​Status"].]

==== #"MillisecondsU64" #chip("quantities", "quantity") <t-iris-MillisecondsU64>
#prose("Duration (whole milliseconds)")
#declared[#kw[quantity]\<#link(<t-u64>)[#"u64"], #lit($"ms"$)\> #"Milliseconds​U64"#";"]
#facts[Named by #link(<t-iris-DeadReckoningConfiguration>)[#"Dead​Reckoning​Configuration"].]

==== #"Percentage" #chip("quantities", "quantity") <t-iris-Percentage>
#prose("Percentage (100 = all)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Percentage"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-CPUInfo>)[#"CPUInfo"].]

==== #"PitchDeg" #chip("quantities", "quantity") <t-iris-PitchDeg>
#prose("Pitch angle (degrees, positive nose up)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Pitch​Deg"#";"#text(fill: luma(140), "// min -90, max 90")]
#facts[Named by #link(<t-iris-Orientation>)[#"Orientation"].]

==== #"PixelLength" #chip("quantities", "quantity") <t-iris-PixelLength>
#prose("Quantities: the screen Length on the screen (pixels, >= 1)")
#declared[#kw[quantity]\<#link(<t-u16>)[#"u16"]\> #"Pixel​Length"#";"#text(fill: luma(140), "// min 1, max 65535")]
#facts[Named by #link(<t-iris-ScreenSize>)[#"Screen​Size"].]

==== #"PixelPosition" #chip("quantities", "quantity") <t-iris-PixelPosition>
#prose("Position on the screen (pixels from the top left corner)")
#declared[#kw[quantity]\<#link(<t-u16>)[#"u16"]\> #"Pixel​Position"#";"]
#facts[Named by #link(<t-iris-ScreenPosition>)[#"Screen​Position"].]

==== #"RollDeg" #chip("quantities", "quantity") <t-iris-RollDeg>
#prose("Roll angle (degrees, positive right side down)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Roll​Deg"#";"#text(fill: luma(140), "// min -180, max 180")]
#facts[Named by #link(<t-iris-Orientation>)[#"Orientation"].]

==== #"ScreenPercentage" #chip("quantities", "quantity") <t-iris-ScreenPercentage>
#prose("Quantities: rendering 3D rendering resolution (percent of the window's; Iris clamps it to 25 .. 200)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Screen​Percentage"#";"#text(fill: luma(140), "// min 0, max 200")]
#facts[Named by #link(<t-iris-SuperResolutionConfiguration>)[#"Super​Resolution​Configuration"].]

==== #"Seconds" #chip("quantities", "quantity") <t-iris-Seconds>
#prose("Quantities: times and frequencies Duration (seconds, >= 0)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"s"$)\> #"Seconds"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-ElectroOpticSensor>)[#"Electro​Optic​Sensor"], #link(<t-iris-EoStatus>)[#"Eo​Status"], #link(<t-iris-GimbalConfiguration>)[#"Gimbal​Configuration"], #link(<t-iris-WildfireManager>)[#"Wildfire​Manager"].]

==== #"SectorWidthDeg" #chip("quantities", "quantity") <t-iris-SectorWidthDeg>
#prose("Width of a scanned sector (degrees)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Sector​Width​Deg"#";"#text(fill: luma(140), "// min 0, max 360")]
#facts[Named by #link(<t-iris-GimbalScan>)[#"Gimbal​Scan"].]

==== #"SpreadFactor" #chip("quantities", "quantity") <t-iris-SpreadFactor>
#prose("How fast a fire spreads, compared with what the land, the slope and the wind give (1 = as fast)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Spread​Factor"#";"#text(fill: luma(140), "// min 0.05, max 20")]
#facts[Named by #link(<t-iris-WildfireManager>)[#"Wildfire​Manager"].]

==== #"TimeScale" #chip("quantities", "quantity") <t-iris-TimeScale>
#prose("Speed of time (1 = real time)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Time​Scale"#";"#text(fill: luma(140), "// min 0")]
#facts[Named by #link(<t-iris-GeneralConfiguration>)[#"General​Configuration"].]

==== #"Turbulence" #chip("quantities", "quantity") <t-iris-Turbulence>
#prose("Quantities of every camera Strength of the air's turbulence (0 none, 1 moderate, 3 strong)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"]\> #"Turbulence"#";"#text(fill: luma(140), "// min 0, max 3")]
#facts[Named by #link(<t-iris-ElectroOpticSensor>)[#"Electro​Optic​Sensor"], #link(<t-iris-InfraredSensor>)[#"Infrared​Sensor"].]

==== #"WildfireId" #chip("quantities", "quantity") <t-iris-WildfireId>
#prose("Number of a wildfire or a burnt area, given by Iris (1, 2, ...)")
#declared[#kw[quantity]\<#link(<t-u32>)[#"u32"]\> #"Wildfire​Id"#";"]
#facts[Named by #link(<t-iris-Wildfire>)[#"Wildfire"], #link(<t-iris-WildfireManager>)[#"Wildfire​Manager"].]

==== #"YawDeg" #chip("quantities", "quantity") <t-iris-YawDeg>
#prose("Yaw angle (degrees, positive right)")
#declared[#kw[quantity]\<#link(<t-f64>)[#"f64"], #lit($"°"$)\> #"Yaw​Deg"#";"#text(fill: luma(140), "// min -180, max 180")]
#facts[Named by #link(<t-iris-Orientation>)[#"Orientation"].]

#section("Optionals", "optionals")

#summary(
  (link(<t-iris-MaybeBuildingInfo>)[#"Maybe​Building​Info"], "Optional for BuildingInfo", <t-iris-MaybeBuildingInfo>),
  (link(<t-iris-MaybeClip>)[#"Maybe​Clip"], "If not set, Iris' own planes: the near plane from the camera's height above the terrain, the far plane at the horizon", <t-iris-MaybeClip>),
  (link(<t-iris-MaybeElectroOpticFeedback>)[#"Maybe​Electro​Optic​Feedback"], "Optional for ElectroOpticFeedback", <t-iris-MaybeElectroOpticFeedback>),
  (link(<t-iris-MaybeEoStages>)[#"Maybe​Eo​Stages"], "If not set, every stage is on but symbology", <t-iris-MaybeEoStages>),
  (link(<t-iris-MaybeError>)[#"Maybe​Error"], "Result of a function that can fail: not set on success, else why it failed", <t-iris-MaybeError>),
  (link(<t-iris-MaybeFoV>)[#"Maybe​Fo​V"], "If not set, the sensor's field of view (the focal length of an ElectroOpticSensor, the optics of an InfraredSensor), else Iris' default vertical field of view", <t-iris-MaybeFoV>),
  (link(<t-iris-MaybeGeodeticPosition>)[#"Maybe​Geodetic​Position"], "Optional for GeodeticPosition", <t-iris-MaybeGeodeticPosition>),
  (link(<t-iris-MaybeGimbalConfiguration>)[#"Maybe​Gimbal​Configuration"], "If not set, the configuration of the gimbal's profile as it is", <t-iris-MaybeGimbalConfiguration>),
  (link(<t-iris-MaybeGimbalFeedback>)[#"Maybe​Gimbal​Feedback"], "Optional for GimbalFeedback", <t-iris-MaybeGimbalFeedback>),
  (link(<t-iris-MaybeIce>)[#"Maybe​Ice"], "Optional for Fraction", <t-iris-MaybeIce>),
  (link(<t-iris-MaybeInfraredFeedback>)[#"Maybe​Infrared​Feedback"], "Optional for InfraredFeedback", <t-iris-MaybeInfraredFeedback>),
  (link(<t-iris-MaybeIrStages>)[#"Maybe​Ir​Stages"], "If not set, every stage is on but symbology", <t-iris-MaybeIrStages>),
  (link(<t-iris-MaybeLensClouds>)[#"Maybe​Lens​Clouds"], "If not set, none", <t-iris-MaybeLensClouds>),
  (link(<t-iris-MaybePlaceInfo>)[#"Maybe​Place​Info"], "Optional for PlaceInfo", <t-iris-MaybePlaceInfo>),
  (link(<t-iris-MaybePlaceKind>)[#"Maybe​Place​Kind"], "Optional for PlaceKind", <t-iris-MaybePlaceKind>),
  (link(<t-iris-MaybeSeaFog>)[#"Maybe​Sea​Fog"], "If not set, none", <t-iris-MaybeSeaFog>),
  (link(<t-iris-MaybeSnowLine>)[#"Maybe​Snow​Line"], "Optional for DistanceM", <t-iris-MaybeSnowLine>),
  (link(<t-iris-MaybeViewGlass>)[#"Maybe​View​Glass"], "If not set, the lens of a camera, as set in Iris", <t-iris-MaybeViewGlass>),
)

==== #"MaybeBuildingInfo" #chip("optionals", "optional") <t-iris-MaybeBuildingInfo>
#prose("Optional for BuildingInfo")
#declared[#kw[optional]\<#link(<t-iris-BuildingInfo>)[#"Building​Info"]\> #"Maybe​Building​Info"#";"]

==== #"MaybeClip" #chip("optionals", "optional") <t-iris-MaybeClip>
#prose("If not set, Iris' own planes: the near plane from the camera's height above the terrain, the far plane at the horizon")
#declared[#kw[optional]\<#link(<t-iris-Clip>)[#"Clip"]\> #"Maybe​Clip"#";"]

==== #"MaybeElectroOpticFeedback" #chip("optionals", "optional") <t-iris-MaybeElectroOpticFeedback>
#prose("Optional for ElectroOpticFeedback")
#declared[#kw[optional]\<#link(<t-iris-ElectroOpticFeedback>)[#"Electro​Optic​Feedback"]\> #"Maybe​Electro​Optic​Feedback"#";"]

==== #"MaybeEoStages" #chip("optionals", "optional") <t-iris-MaybeEoStages>
#prose("If not set, every stage is on but symbology")
#declared[#kw[optional]\<#link(<t-iris-EoStages>)[#"Eo​Stages"]\> #"Maybe​Eo​Stages"#";"]

==== #"MaybeError" #chip("optionals", "optional") <t-iris-MaybeError>
#prose("Result of a function that can fail: not set on success, else why it failed")
#declared[#kw[optional]\<#link(<t-string>)[#"string"]\> #"Maybe​Error"#";"]

==== #"MaybeFoV" #chip("optionals", "optional") <t-iris-MaybeFoV>
#prose("If not set, the sensor's field of view (the focal length of an ElectroOpticSensor, the optics of an InfraredSensor), else Iris' default vertical field of view")
#declared[#kw[optional]\<#link(<t-iris-FoV>)[#"Fo​V"]\> #"Maybe​Fo​V"#";"]

==== #"MaybeGeodeticPosition" #chip("optionals", "optional") <t-iris-MaybeGeodeticPosition>
#prose("Optional for GeodeticPosition")
#declared[#kw[optional]\<#link(<t-iris-GeodeticPosition>)[#"Geodetic​Position"]\> #"Maybe​Geodetic​Position"#";"]

==== #"MaybeGimbalConfiguration" #chip("optionals", "optional") <t-iris-MaybeGimbalConfiguration>
#prose("If not set, the configuration of the gimbal's profile as it is")
#declared[#kw[optional]\<#link(<t-iris-GimbalConfiguration>)[#"Gimbal​Configuration"]\> #"Maybe​Gimbal​Configuration"#";"]

==== #"MaybeGimbalFeedback" #chip("optionals", "optional") <t-iris-MaybeGimbalFeedback>
#prose("Optional for GimbalFeedback")
#declared[#kw[optional]\<#link(<t-iris-GimbalFeedback>)[#"Gimbal​Feedback"]\> #"Maybe​Gimbal​Feedback"#";"]

==== #"MaybeIce" #chip("optionals", "optional") <t-iris-MaybeIce>
#prose("Optional for Fraction")
#declared[#kw[optional]\<#link(<t-iris-Fraction>)[#"Fraction"]\> #"Maybe​Ice"#";"]

==== #"MaybeInfraredFeedback" #chip("optionals", "optional") <t-iris-MaybeInfraredFeedback>
#prose("Optional for InfraredFeedback")
#declared[#kw[optional]\<#link(<t-iris-InfraredFeedback>)[#"Infrared​Feedback"]\> #"Maybe​Infrared​Feedback"#";"]

==== #"MaybeIrStages" #chip("optionals", "optional") <t-iris-MaybeIrStages>
#prose("If not set, every stage is on but symbology")
#declared[#kw[optional]\<#link(<t-iris-IrStages>)[#"Ir​Stages"]\> #"Maybe​Ir​Stages"#";"]

==== #"MaybeLensClouds" #chip("optionals", "optional") <t-iris-MaybeLensClouds>
#prose("If not set, none")
#declared[#kw[optional]\<#link(<t-iris-LensClouds>)[#"Lens​Clouds"]\> #"Maybe​Lens​Clouds"#";"]

==== #"MaybePlaceInfo" #chip("optionals", "optional") <t-iris-MaybePlaceInfo>
#prose("Optional for PlaceInfo")
#declared[#kw[optional]\<#link(<t-iris-PlaceInfo>)[#"Place​Info"]\> #"Maybe​Place​Info"#";"]

==== #"MaybePlaceKind" #chip("optionals", "optional") <t-iris-MaybePlaceKind>
#prose("Optional for PlaceKind")
#declared[#kw[optional]\<#link(<t-iris-PlaceKind>)[#"Place​Kind"]\> #"Maybe​Place​Kind"#";"]

==== #"MaybeSeaFog" #chip("optionals", "optional") <t-iris-MaybeSeaFog>
#prose("If not set, none")
#declared[#kw[optional]\<#link(<t-iris-SeaFog>)[#"Sea​Fog"]\> #"Maybe​Sea​Fog"#";"]

==== #"MaybeSnowLine" #chip("optionals", "optional") <t-iris-MaybeSnowLine>
#prose("Optional for DistanceM")
#declared[#kw[optional]\<#link(<t-iris-DistanceM>)[#"Distance​M"]\> #"Maybe​Snow​Line"#";"]

==== #"MaybeViewGlass" #chip("optionals", "optional") <t-iris-MaybeViewGlass>
#prose("If not set, the lens of a camera, as set in Iris")
#declared[#kw[optional]\<#link(<t-iris-ViewGlass>)[#"View​Glass"]\> #"Maybe​View​Glass"#";"]

= Built-in types

#prose[The types the language provides. Every one is written the same way on the wire wherever it appears.]

#sen-table(
  columns: (COL-NAME, 1fr),
  table.header([*Type*], [*Meaning*]),
  [#mono("bool") <t-bool>], "classic boolean",
  [#mono("f32") <t-f32>], "32 bit floating point number",
  [#mono("f64") <t-f64>], "64 bit floating point number",
  [#mono("sen.TimeStamp") <t-sen-TimeStamp>], "a point in time",
  [#mono("string") <t-string>], "unbounded string",
  [#mono("u16") <t-u16>], "16 bit unsigned integer",
  [#mono("u32") <t-u32>], "32 bit unsigned integer",
  [#mono("u64") <t-u64>], "64 bit unsigned integer",
  [#mono("u8") <t-u8>], "8 bit unsigned integer",
)

= Index

#index-of(
  (link(<t-ig_interface-Airport>)[#"ig_interface.​Airport"], <t-ig_interface-Airport>),
  (link(<t-ig_interface-AirportFrequency>)[#"ig_interface.​Airport​Frequency"], <t-ig_interface-AirportFrequency>),
  (link(<t-ig_interface-AirportFrequencyList>)[#"ig_interface.​Airport​Frequency​List"], <t-ig_interface-AirportFrequencyList>),
  (link(<t-ig_interface-AirportManager>)[#"ig_interface.​Airport​Manager"], <t-ig_interface-AirportManager>),
  (link(<t-ig_interface-AirportQuery>)[#"ig_interface.​Airport​Query"], <t-ig_interface-AirportQuery>),
  (link(<t-ig_interface-AirportSize>)[#"ig_interface.​Airport​Size"], <t-ig_interface-AirportSize>),
  (link(<t-ig_interface-AirportStart>)[#"ig_interface.​Airport​Start"], <t-ig_interface-AirportStart>),
  (link(<t-ig_interface-AirportSummary>)[#"ig_interface.​Airport​Summary"], <t-ig_interface-AirportSummary>),
  (link(<t-ig_interface-AirportSummaryList>)[#"ig_interface.​Airport​Summary​List"], <t-ig_interface-AirportSummaryList>),
  (link(<t-ig_interface-AnswerFrame>)[#"ig_interface.​Answer​Frame"], <t-ig_interface-AnswerFrame>),
  (link(<t-ig_interface-AzimAndElev>)[#"ig_interface.​Azim​And​Elev"], <t-ig_interface-AzimAndElev>),
  (link(<t-ig_interface-AzimuthDeg>)[#"ig_interface.​Azimuth​Deg"], <t-ig_interface-AzimuthDeg>),
  (link(<t-ig_interface-BaseLineOfSightRequest>)[#"ig_interface.​Base​Line​Of​Sight​Request"], <t-ig_interface-BaseLineOfSightRequest>),
  (link(<t-ig_interface-BodyOffset>)[#"ig_interface.​Body​Offset"], <t-ig_interface-BodyOffset>),
  (link(<t-ig_interface-CartesianPosition>)[#"ig_interface.​Cartesian​Position"], <t-ig_interface-CartesianPosition>),
  (link(<t-ig_interface-CelestialSphere>)[#"ig_interface.​Celestial​Sphere"], <t-ig_interface-CelestialSphere>),
  (link(<t-ig_interface-CollisionCuboid>)[#"ig_interface.​Collision​Cuboid"], <t-ig_interface-CollisionCuboid>),
  (link(<t-ig_interface-CollisionDetectionRequest>)[#"ig_interface.​Collision​Detection​Request"], <t-ig_interface-CollisionDetectionRequest>),
  (link(<t-ig_interface-CollisionDetectionResponse>)[#"ig_interface.​Collision​Detection​Response"], <t-ig_interface-CollisionDetectionResponse>),
  (link(<t-ig_interface-CollisionPhase>)[#"ig_interface.​Collision​Phase"], <t-ig_interface-CollisionPhase>),
  (link(<t-ig_interface-CollisionReporting>)[#"ig_interface.​Collision​Reporting"], <t-ig_interface-CollisionReporting>),
  (link(<t-ig_interface-CollisionSegment>)[#"ig_interface.​Collision​Segment"], <t-ig_interface-CollisionSegment>),
  (link(<t-ig_interface-CollisionSegmentList>)[#"ig_interface.​Collision​Segment​List"], <t-ig_interface-CollisionSegmentList>),
  (link(<t-ig_interface-CollisionShape>)[#"ig_interface.​Collision​Shape"], <t-ig_interface-CollisionShape>),
  (link(<t-ig_interface-CollisionSphere>)[#"ig_interface.​Collision​Sphere"], <t-ig_interface-CollisionSphere>),
  (link(<t-ig_interface-CollisionVolume>)[#"ig_interface.​Collision​Volume"], <t-ig_interface-CollisionVolume>),
  (link(<t-ig_interface-CollisionVolumeList>)[#"ig_interface.​Collision​Volume​List"], <t-ig_interface-CollisionVolumeList>),
  (link(<t-ig_interface-Color>)[#"ig_interface.​Color"], <t-ig_interface-Color>),
  (link(<t-ig_interface-CoordinateSystemType>)[#"ig_interface.​Coordinate​System​Type"], <t-ig_interface-CoordinateSystemType>),
  (link(<t-ig_interface-ElevationDeg>)[#"ig_interface.​Elevation​Deg"], <t-ig_interface-ElevationDeg>),
  (link(<t-ig_interface-EntityHatHotExtendedResponse>)[#"ig_interface.​Entity​Hat​Hot​Extended​Response"], <t-ig_interface-EntityHatHotExtendedResponse>),
  (link(<t-ig_interface-EntityHatHotRequest>)[#"ig_interface.​Entity​Hat​Hot​Request"], <t-ig_interface-EntityHatHotRequest>),
  (link(<t-ig_interface-EntityHatHotResponse>)[#"ig_interface.​Entity​Hat​Hot​Response"], <t-ig_interface-EntityHatHotResponse>),
  (link(<t-ig_interface-GeodeticHatHotRequest>)[#"ig_interface.​Geodetic​Hat​Hot​Request"], <t-ig_interface-GeodeticHatHotRequest>),
  (link(<t-ig_interface-GeodeticHatHotResponse>)[#"ig_interface.​Geodetic​Hat​Hot​Response"], <t-ig_interface-GeodeticHatHotResponse>),
  (link(<t-ig_interface-GeodeticPosition>)[#"ig_interface.​Geodetic​Position"], <t-ig_interface-GeodeticPosition>),
  (link(<t-ig_interface-GeodeticSituation>)[#"ig_interface.​Geodetic​Situation"], <t-ig_interface-GeodeticSituation>),
  (link(<t-ig_interface-GlideAngleDeg>)[#"ig_interface.​Glide​Angle​Deg"], <t-ig_interface-GlideAngleDeg>),
  (link(<t-ig_interface-HatHotModelPoint>)[#"ig_interface.​Hat​Hot​Model​Point"], <t-ig_interface-HatHotModelPoint>),
  (link(<t-ig_interface-HatHotModelPointList>)[#"ig_interface.​Hat​Hot​Model​Point​List"], <t-ig_interface-HatHotModelPointList>),
  (link(<t-ig_interface-HatHotRequest>)[#"ig_interface.​Hat​Hot​Request"], <t-ig_interface-HatHotRequest>),
  (link(<t-ig_interface-HatHotRequestType>)[#"ig_interface.​Hat​Hot​Request​Type"], <t-ig_interface-HatHotRequestType>),
  (link(<t-ig_interface-HatHotResponseBody>)[#"ig_interface.​Hat​Hot​Response​Body"], <t-ig_interface-HatHotResponseBody>),
  (link(<t-ig_interface-HatHotResponseBodyList>)[#"ig_interface.​Hat​Hot​Response​Body​List"], <t-ig_interface-HatHotResponseBodyList>),
  (link(<t-ig_interface-HeightReference>)[#"ig_interface.​Height​Reference"], <t-ig_interface-HeightReference>),
  (link(<t-ig_interface-HostFrame>)[#"ig_interface.​Host​Frame"], <t-ig_interface-HostFrame>),
  (link(<t-ig_interface-LatitudeDeg>)[#"ig_interface.​Latitude​Deg"], <t-ig_interface-LatitudeDeg>),
  (link(<t-ig_interface-LineOfSight>)[#"ig_interface.​Line​Of​Sight"], <t-ig_interface-LineOfSight>),
  (link(<t-ig_interface-LineOfSightEntityPosition>)[#"ig_interface.​Line​Of​Sight​Entity​Position"], <t-ig_interface-LineOfSightEntityPosition>),
  (link(<t-ig_interface-LineOfSightOptions>)[#"ig_interface.​Line​Of​Sight​Options"], <t-ig_interface-LineOfSightOptions>),
  (link(<t-ig_interface-LineOfSightResponse>)[#"ig_interface.​Line​Of​Sight​Response"], <t-ig_interface-LineOfSightResponse>),
  (link(<t-ig_interface-LineOfSightResponseList>)[#"ig_interface.​Line​Of​Sight​Response​List"], <t-ig_interface-LineOfSightResponseList>),
  (link(<t-ig_interface-LineOfSightSegmentRequest>)[#"ig_interface.​Line​Of​Sight​Segment​Request"], <t-ig_interface-LineOfSightSegmentRequest>),
  (link(<t-ig_interface-LineOfSightVectorRequest>)[#"ig_interface.​Line​Of​Sight​Vector​Request"], <t-ig_interface-LineOfSightVectorRequest>),
  (link(<t-ig_interface-LongitudeDeg>)[#"ig_interface.​Longitude​Deg"], <t-ig_interface-LongitudeDeg>),
  (link(<t-ig_interface-Material>)[#"ig_interface.​Material"], <t-ig_interface-Material>),
  (link(<t-ig_interface-MaterialList>)[#"ig_interface.​Material​List"], <t-ig_interface-MaterialList>),
  (link(<t-ig_interface-MaterialMask>)[#"ig_interface.​Material​Mask"], <t-ig_interface-MaterialMask>),
  (link(<t-ig_interface-MaybeAirport>)[#"ig_interface.​Maybe​Airport"], <t-ig_interface-MaybeAirport>),
  (link(<t-ig_interface-MaybeAirportStart>)[#"ig_interface.​Maybe​Airport​Start"], <t-ig_interface-MaybeAirportStart>),
  (link(<t-ig_interface-MaybeAzimAndElev>)[#"ig_interface.​Maybe​Azim​And​Elev"], <t-ig_interface-MaybeAzimAndElev>),
  (link(<t-ig_interface-MaybeColor>)[#"ig_interface.​Maybe​Color"], <t-ig_interface-MaybeColor>),
  (link(<t-ig_interface-MaybeEntityName>)[#"ig_interface.​Maybe​Entity​Name"], <t-ig_interface-MaybeEntityName>),
  (link(<t-ig_interface-MaybeEntityPosition>)[#"ig_interface.​Maybe​Entity​Position"], <t-ig_interface-MaybeEntityPosition>),
  (link(<t-ig_interface-MaybeFrameNumber>)[#"ig_interface.​Maybe​Frame​Number"], <t-ig_interface-MaybeFrameNumber>),
  (link(<t-ig_interface-MaybeGeodeticSituation>)[#"ig_interface.​Maybe​Geodetic​Situation"], <t-ig_interface-MaybeGeodeticSituation>),
  (link(<t-ig_interface-MaybeHatHotModelPointList>)[#"ig_interface.​Maybe​Hat​Hot​Model​Point​List"], <t-ig_interface-MaybeHatHotModelPointList>),
  (link(<t-ig_interface-MaybeHeightReference>)[#"ig_interface.​Maybe​Height​Reference"], <t-ig_interface-MaybeHeightReference>),
  (link(<t-ig_interface-MaybeIntersection>)[#"ig_interface.​Maybe​Intersection"], <t-ig_interface-MaybeIntersection>),
  (link(<t-ig_interface-MaybeMaterial>)[#"ig_interface.​Maybe​Material"], <t-ig_interface-MaybeMaterial>),
  (link(<t-ig_interface-MaybeMetersf64>)[#"ig_interface.​Maybe​Metersf64"], <t-ig_interface-MaybeMetersf64>),
  (link(<t-ig_interface-MaybeOpacity>)[#"ig_interface.​Maybe​Opacity"], <t-ig_interface-MaybeOpacity>),
  (link(<t-ig_interface-MaybeRangeM>)[#"ig_interface.​Maybe​Range​M"], <t-ig_interface-MaybeRangeM>),
  (link(<t-ig_interface-Metersf64>)[#"ig_interface.​Metersf64"], <t-ig_interface-Metersf64>),
  (link(<t-ig_interface-NormalAzimuthDeg>)[#"ig_interface.​Normal​Azimuth​Deg"], <t-ig_interface-NormalAzimuthDeg>),
  (link(<t-ig_interface-NormalElevationDeg>)[#"ig_interface.​Normal​Elevation​Deg"], <t-ig_interface-NormalElevationDeg>),
  (link(<t-ig_interface-Opacity>)[#"ig_interface.​Opacity"], <t-ig_interface-Opacity>),
  (link(<t-ig_interface-Orientation>)[#"ig_interface.​Orientation"], <t-ig_interface-Orientation>),
  (link(<t-ig_interface-PersistentHatHotRequest>)[#"ig_interface.​Persistent​Hat​Hot​Request"], <t-ig_interface-PersistentHatHotRequest>),
  (link(<t-ig_interface-PitchDeg>)[#"ig_interface.​Pitch​Deg"], <t-ig_interface-PitchDeg>),
  (link(<t-ig_interface-RangeM>)[#"ig_interface.​Range​M"], <t-ig_interface-RangeM>),
  (link(<t-ig_interface-RequestManager>)[#"ig_interface.​Request​Manager"], <t-ig_interface-RequestManager>),
  (link(<t-ig_interface-RequestPosition>)[#"ig_interface.​Request​Position"], <t-ig_interface-RequestPosition>),
  (link(<t-ig_interface-RequestUpdatePeriod>)[#"ig_interface.​Request​Update​Period"], <t-ig_interface-RequestUpdatePeriod>),
  (link(<t-ig_interface-RollDeg>)[#"ig_interface.​Roll​Deg"], <t-ig_interface-RollDeg>),
  (link(<t-ig_interface-Runway>)[#"ig_interface.​Runway"], <t-ig_interface-Runway>),
  (link(<t-ig_interface-RunwayDirection>)[#"ig_interface.​Runway​Direction"], <t-ig_interface-RunwayDirection>),
  (link(<t-ig_interface-RunwayList>)[#"ig_interface.​Runway​List"], <t-ig_interface-RunwayList>),
  (link(<t-ig_interface-RunwayMeters>)[#"ig_interface.​Runway​Meters"], <t-ig_interface-RunwayMeters>),
  (link(<t-ig_interface-RunwayProfile>)[#"ig_interface.​Runway​Profile"], <t-ig_interface-RunwayProfile>),
  (link(<t-ig_interface-SegmentCollision>)[#"ig_interface.​Segment​Collision"], <t-ig_interface-SegmentCollision>),
  (link(<t-ig_interface-SegmentCollisionList>)[#"ig_interface.​Segment​Collision​List"], <t-ig_interface-SegmentCollisionList>),
  (link(<t-ig_interface-StringList>)[#"ig_interface.​String​List"], <t-ig_interface-StringList>),
  (link(<t-ig_interface-TrueHeadingDeg>)[#"ig_interface.​True​Heading​Deg"], <t-ig_interface-TrueHeadingDeg>),
  (link(<t-ig_interface-VolumeCollision>)[#"ig_interface.​Volume​Collision"], <t-ig_interface-VolumeCollision>),
  (link(<t-ig_interface-VolumeCollisionList>)[#"ig_interface.​Volume​Collision​List"], <t-ig_interface-VolumeCollisionList>),
  (link(<t-ig_interface-YawDeg>)[#"ig_interface.​Yaw​Deg"], <t-ig_interface-YawDeg>),
  (link(<t-iris-AngleErrorDeg>)[#"iris.​Angle​Error​Deg"], <t-iris-AngleErrorDeg>),
  (link(<t-iris-AreaM2>)[#"iris.​Area​M2"], <t-iris-AreaM2>),
  (link(<t-iris-AttachView>)[#"iris.​Attach​View"], <t-iris-AttachView>),
  (link(<t-iris-AzimuthDeg>)[#"iris.​Azimuth​Deg"], <t-iris-AzimuthDeg>),
  (link(<t-iris-BaseSensor>)[#"iris.​Base​Sensor"], <t-iris-BaseSensor>),
  (link(<t-iris-BaseView>)[#"iris.​Base​View"], <t-iris-BaseView>),
  (link(<t-iris-BuildingInfo>)[#"iris.​Building​Info"], <t-iris-BuildingInfo>),
  (link(<t-iris-BuildingList>)[#"iris.​Building​List"], <t-iris-BuildingList>),
  (link(<t-iris-BuildingManager>)[#"iris.​Building​Manager"], <t-iris-BuildingManager>),
  (link(<t-iris-BuildingState>)[#"iris.​Building​State"], <t-iris-BuildingState>),
  (link(<t-iris-BuildingStates>)[#"iris.​Building​States"], <t-iris-BuildingStates>),
  (link(<t-iris-CPUInfo>)[#"iris.​CPUInfo"], <t-iris-CPUInfo>),
  (link(<t-iris-CartesianPosition>)[#"iris.​Cartesian​Position"], <t-iris-CartesianPosition>),
  (link(<t-iris-Celsius>)[#"iris.​Celsius"], <t-iris-Celsius>),
  (link(<t-iris-ChangedBuilding>)[#"iris.​Changed​Building"], <t-iris-ChangedBuilding>),
  (link(<t-iris-ChangedBuildings>)[#"iris.​Changed​Buildings"], <t-iris-ChangedBuildings>),
  (link(<t-iris-ChannelGroup>)[#"iris.​Channel​Group"], <t-iris-ChannelGroup>),
  (link(<t-iris-ChannelInfo>)[#"iris.​Channel​Info"], <t-iris-ChannelInfo>),
  (link(<t-iris-ChannelInfos>)[#"iris.​Channel​Infos"], <t-iris-ChannelInfos>),
  (link(<t-iris-ChannelState>)[#"iris.​Channel​State"], <t-iris-ChannelState>),
  (link(<t-iris-Clip>)[#"iris.​Clip"], <t-iris-Clip>),
  (link(<t-iris-Damping>)[#"iris.​Damping"], <t-iris-Damping>),
  (link(<t-iris-DeadReckoningConfiguration>)[#"iris.​Dead​Reckoning​Configuration"], <t-iris-DeadReckoningConfiguration>),
  (link(<t-iris-Decibels>)[#"iris.​Decibels"], <t-iris-Decibels>),
  (link(<t-iris-DegreesF64>)[#"iris.​Degrees​F64"], <t-iris-DegreesF64>),
  (link(<t-iris-DegreesPerSecond>)[#"iris.​Degrees​Per​Second"], <t-iris-DegreesPerSecond>),
  (link(<t-iris-DegreesPerSecondSquared>)[#"iris.​Degrees​Per​Second​Squared"], <t-iris-DegreesPerSecondSquared>),
  (link(<t-iris-DisplayConfiguration>)[#"iris.​Display​Configuration"], <t-iris-DisplayConfiguration>),
  (link(<t-iris-DistanceF32>)[#"iris.​Distance​F32"], <t-iris-DistanceF32>),
  (link(<t-iris-DistanceM>)[#"iris.​Distance​M"], <t-iris-DistanceM>),
  (link(<t-iris-ElectroOpticFeedback>)[#"iris.​Electro​Optic​Feedback"], <t-iris-ElectroOpticFeedback>),
  (link(<t-iris-ElectroOpticSensor>)[#"iris.​Electro​Optic​Sensor"], <t-iris-ElectroOpticSensor>),
  (link(<t-iris-ElevationDeg>)[#"iris.​Elevation​Deg"], <t-iris-ElevationDeg>),
  (link(<t-iris-EngineInfo>)[#"iris.​Engine​Info"], <t-iris-EngineInfo>),
  (link(<t-iris-EntityExtension>)[#"iris.​Entity​Extension"], <t-iris-EntityExtension>),
  (link(<t-iris-EntityInfo>)[#"iris.​Entity​Info"], <t-iris-EntityInfo>),
  (link(<t-iris-EntityList>)[#"iris.​Entity​List"], <t-iris-EntityList>),
  (link(<t-iris-EntityListElement>)[#"iris.​Entity​List​Element"], <t-iris-EntityListElement>),
  (link(<t-iris-EntityMapping>)[#"iris.​Entity​Mapping"], <t-iris-EntityMapping>),
  (link(<t-iris-EntityMappings>)[#"iris.​Entity​Mappings"], <t-iris-EntityMappings>),
  (link(<t-iris-EoGainDb>)[#"iris.​Eo​Gain​Db"], <t-iris-EoGainDb>),
  (link(<t-iris-EoGainMode>)[#"iris.​Eo​Gain​Mode"], <t-iris-EoGainMode>),
  (link(<t-iris-EoStages>)[#"iris.​Eo​Stages"], <t-iris-EoStages>),
  (link(<t-iris-EoStatus>)[#"iris.​Eo​Status"], <t-iris-EoStatus>),
  (link(<t-iris-ExposureValue>)[#"iris.​Exposure​Value"], <t-iris-ExposureValue>),
  (link(<t-iris-FNumber>)[#"iris.​FNumber"], <t-iris-FNumber>),
  (link(<t-iris-FieldOfViewDeg>)[#"iris.​Field​Of​View​Deg"], <t-iris-FieldOfViewDeg>),
  (link(<t-iris-FoV>)[#"iris.​Fo​V"], <t-iris-FoV>),
  (link(<t-iris-Fraction>)[#"iris.​Fraction"], <t-iris-Fraction>),
  (link(<t-iris-FreeView>)[#"iris.​Free​View"], <t-iris-FreeView>),
  (link(<t-iris-FrustumAngleDeg>)[#"iris.​Frustum​Angle​Deg"], <t-iris-FrustumAngleDeg>),
  (link(<t-iris-GPUInfo>)[#"iris.​GPUInfo"], <t-iris-GPUInfo>),
  (link(<t-iris-GeneralConfiguration>)[#"iris.​General​Configuration"], <t-iris-GeneralConfiguration>),
  (link(<t-iris-GeodeticPosition>)[#"iris.​Geodetic​Position"], <t-iris-GeodeticPosition>),
  (link(<t-iris-GigaBytes>)[#"iris.​Giga​Bytes"], <t-iris-GigaBytes>),
  (link(<t-iris-GimbalAngleDeg>)[#"iris.​Gimbal​Angle​Deg"], <t-iris-GimbalAngleDeg>),
  (link(<t-iris-GimbalAngles>)[#"iris.​Gimbal​Angles"], <t-iris-GimbalAngles>),
  (link(<t-iris-GimbalAzimuthElevation>)[#"iris.​Gimbal​Azimuth​Elevation"], <t-iris-GimbalAzimuthElevation>),
  (link(<t-iris-GimbalConfiguration>)[#"iris.​Gimbal​Configuration"], <t-iris-GimbalConfiguration>),
  (link(<t-iris-GimbalFeedback>)[#"iris.​Gimbal​Feedback"], <t-iris-GimbalFeedback>),
  (link(<t-iris-GimbalFunction>)[#"iris.​Gimbal​Function"], <t-iris-GimbalFunction>),
  (link(<t-iris-GimbalJoystick>)[#"iris.​Gimbal​Joystick"], <t-iris-GimbalJoystick>),
  (link(<t-iris-GimbalLockPoint>)[#"iris.​Gimbal​Lock​Point"], <t-iris-GimbalLockPoint>),
  (link(<t-iris-GimbalLookAt>)[#"iris.​Gimbal​Look​At"], <t-iris-GimbalLookAt>),
  (link(<t-iris-GimbalLookAtGround>)[#"iris.​Gimbal​Look​At​Ground"], <t-iris-GimbalLookAtGround>),
  (link(<t-iris-GimbalMode>)[#"iris.​Gimbal​Mode"], <t-iris-GimbalMode>),
  (link(<t-iris-GimbalRates>)[#"iris.​Gimbal​Rates"], <t-iris-GimbalRates>),
  (link(<t-iris-GimbalRelease>)[#"iris.​Gimbal​Release"], <t-iris-GimbalRelease>),
  (link(<t-iris-GimbalScan>)[#"iris.​Gimbal​Scan"], <t-iris-GimbalScan>),
  (link(<t-iris-GimbalStatus>)[#"iris.​Gimbal​Status"], <t-iris-GimbalStatus>),
  (link(<t-iris-GimbalStow>)[#"iris.​Gimbal​Stow"], <t-iris-GimbalStow>),
  (link(<t-iris-GimbalTrack>)[#"iris.​Gimbal​Track"], <t-iris-GimbalTrack>),
  (link(<t-iris-GimbalTrackState>)[#"iris.​Gimbal​Track​State"], <t-iris-GimbalTrackState>),
  (link(<t-iris-GimbalView>)[#"iris.​Gimbal​View"], <t-iris-GimbalView>),
  (link(<t-iris-GlassKind>)[#"iris.​Glass​Kind"], <t-iris-GlassKind>),
  (link(<t-iris-GlobalConfiguration>)[#"iris.​Global​Configuration"], <t-iris-GlobalConfiguration>),
  (link(<t-iris-Hertz>)[#"iris.​Hertz"], <t-iris-Hertz>),
  (link(<t-iris-InfraredFeedback>)[#"iris.​Infrared​Feedback"], <t-iris-InfraredFeedback>),
  (link(<t-iris-InfraredSensor>)[#"iris.​Infrared​Sensor"], <t-iris-InfraredSensor>),
  (link(<t-iris-IrDisplay>)[#"iris.​Ir​Display"], <t-iris-IrDisplay>),
  (link(<t-iris-IrGain>)[#"iris.​Ir​Gain"], <t-iris-IrGain>),
  (link(<t-iris-IrGainMode>)[#"iris.​Ir​Gain​Mode"], <t-iris-IrGainMode>),
  (link(<t-iris-IrPalette>)[#"iris.​Ir​Palette"], <t-iris-IrPalette>),
  (link(<t-iris-IrStages>)[#"iris.​Ir​Stages"], <t-iris-IrStages>),
  (link(<t-iris-IrStatus>)[#"iris.​Ir​Status"], <t-iris-IrStatus>),
  (link(<t-iris-IrisControl>)[#"iris.​Iris​Control"], <t-iris-IrisControl>),
  (link(<t-iris-IrisStatus>)[#"iris.​Iris​Status"], <t-iris-IrisStatus>),
  (link(<t-iris-JoystickAxis>)[#"iris.​Joystick​Axis"], <t-iris-JoystickAxis>),
  (link(<t-iris-KilobitsPerSecond>)[#"iris.​Kilobits​Per​Second"], <t-iris-KilobitsPerSecond>),
  (link(<t-iris-Kilometers>)[#"iris.​Kilometers"], <t-iris-Kilometers>),
  (link(<t-iris-LatitudeDeg>)[#"iris.​Latitude​Deg"], <t-iris-LatitudeDeg>),
  (link(<t-iris-LensClouds>)[#"iris.​Lens​Clouds"], <t-iris-LensClouds>),
  (link(<t-iris-LightArea>)[#"iris.​Light​Area"], <t-iris-LightArea>),
  (link(<t-iris-LightAreas>)[#"iris.​Light​Areas"], <t-iris-LightAreas>),
  (link(<t-iris-LightGroupLevel>)[#"iris.​Light​Group​Level"], <t-iris-LightGroupLevel>),
  (link(<t-iris-LightGroupLevels>)[#"iris.​Light​Group​Levels"], <t-iris-LightGroupLevels>),
  (link(<t-iris-LongitudeDeg>)[#"iris.​Longitude​Deg"], <t-iris-LongitudeDeg>),
  (link(<t-iris-MaxDegreesPerSecond>)[#"iris.​Max​Degrees​Per​Second"], <t-iris-MaxDegreesPerSecond>),
  (link(<t-iris-MaybeBuildingInfo>)[#"iris.​Maybe​Building​Info"], <t-iris-MaybeBuildingInfo>),
  (link(<t-iris-MaybeClip>)[#"iris.​Maybe​Clip"], <t-iris-MaybeClip>),
  (link(<t-iris-MaybeElectroOpticFeedback>)[#"iris.​Maybe​Electro​Optic​Feedback"], <t-iris-MaybeElectroOpticFeedback>),
  (link(<t-iris-MaybeEoStages>)[#"iris.​Maybe​Eo​Stages"], <t-iris-MaybeEoStages>),
  (link(<t-iris-MaybeError>)[#"iris.​Maybe​Error"], <t-iris-MaybeError>),
  (link(<t-iris-MaybeFoV>)[#"iris.​Maybe​Fo​V"], <t-iris-MaybeFoV>),
  (link(<t-iris-MaybeGeodeticPosition>)[#"iris.​Maybe​Geodetic​Position"], <t-iris-MaybeGeodeticPosition>),
  (link(<t-iris-MaybeGimbalConfiguration>)[#"iris.​Maybe​Gimbal​Configuration"], <t-iris-MaybeGimbalConfiguration>),
  (link(<t-iris-MaybeGimbalFeedback>)[#"iris.​Maybe​Gimbal​Feedback"], <t-iris-MaybeGimbalFeedback>),
  (link(<t-iris-MaybeIce>)[#"iris.​Maybe​Ice"], <t-iris-MaybeIce>),
  (link(<t-iris-MaybeInfraredFeedback>)[#"iris.​Maybe​Infrared​Feedback"], <t-iris-MaybeInfraredFeedback>),
  (link(<t-iris-MaybeIrStages>)[#"iris.​Maybe​Ir​Stages"], <t-iris-MaybeIrStages>),
  (link(<t-iris-MaybeLensClouds>)[#"iris.​Maybe​Lens​Clouds"], <t-iris-MaybeLensClouds>),
  (link(<t-iris-MaybePlaceInfo>)[#"iris.​Maybe​Place​Info"], <t-iris-MaybePlaceInfo>),
  (link(<t-iris-MaybePlaceKind>)[#"iris.​Maybe​Place​Kind"], <t-iris-MaybePlaceKind>),
  (link(<t-iris-MaybeSeaFog>)[#"iris.​Maybe​Sea​Fog"], <t-iris-MaybeSeaFog>),
  (link(<t-iris-MaybeSnowLine>)[#"iris.​Maybe​Snow​Line"], <t-iris-MaybeSnowLine>),
  (link(<t-iris-MaybeViewGlass>)[#"iris.​Maybe​View​Glass"], <t-iris-MaybeViewGlass>),
  (link(<t-iris-MemoryInfo>)[#"iris.​Memory​Info"], <t-iris-MemoryInfo>),
  (link(<t-iris-MemoryPressureStatus>)[#"iris.​Memory​Pressure​Status"], <t-iris-MemoryPressureStatus>),
  (link(<t-iris-MemoryStatus>)[#"iris.​Memory​Status"], <t-iris-MemoryStatus>),
  (link(<t-iris-MetersF64>)[#"iris.​Meters​F64"], <t-iris-MetersF64>),
  (link(<t-iris-Microradians>)[#"iris.​Microradians"], <t-iris-Microradians>),
  (link(<t-iris-Millimeters>)[#"iris.​Millimeters"], <t-iris-Millimeters>),
  (link(<t-iris-Milliseconds>)[#"iris.​Milliseconds"], <t-iris-Milliseconds>),
  (link(<t-iris-MillisecondsU64>)[#"iris.​Milliseconds​U64"], <t-iris-MillisecondsU64>),
  (link(<t-iris-MirrorMode>)[#"iris.​Mirror​Mode"], <t-iris-MirrorMode>),
  (link(<t-iris-Orientation>)[#"iris.​Orientation"], <t-iris-Orientation>),
  (link(<t-iris-Outline>)[#"iris.​Outline"], <t-iris-Outline>),
  (link(<t-iris-Percentage>)[#"iris.​Percentage"], <t-iris-Percentage>),
  (link(<t-iris-PitchDeg>)[#"iris.​Pitch​Deg"], <t-iris-PitchDeg>),
  (link(<t-iris-PixelLength>)[#"iris.​Pixel​Length"], <t-iris-PixelLength>),
  (link(<t-iris-PixelPosition>)[#"iris.​Pixel​Position"], <t-iris-PixelPosition>),
  (link(<t-iris-PlaceInfo>)[#"iris.​Place​Info"], <t-iris-PlaceInfo>),
  (link(<t-iris-PlaceKind>)[#"iris.​Place​Kind"], <t-iris-PlaceKind>),
  (link(<t-iris-PlaceNames>)[#"iris.​Place​Names"], <t-iris-PlaceNames>),
  (link(<t-iris-RequestInfo>)[#"iris.​Request​Info"], <t-iris-RequestInfo>),
  (link(<t-iris-ResolutionConfiguration>)[#"iris.​Resolution​Configuration"], <t-iris-ResolutionConfiguration>),
  (link(<t-iris-RollDeg>)[#"iris.​Roll​Deg"], <t-iris-RollDeg>),
  (link(<t-iris-ScalabilityConfiguration>)[#"iris.​Scalability​Configuration"], <t-iris-ScalabilityConfiguration>),
  (link(<t-iris-ScalabilityValue>)[#"iris.​Scalability​Value"], <t-iris-ScalabilityValue>),
  (link(<t-iris-ScreenMode>)[#"iris.​Screen​Mode"], <t-iris-ScreenMode>),
  (link(<t-iris-ScreenPercentage>)[#"iris.​Screen​Percentage"], <t-iris-ScreenPercentage>),
  (link(<t-iris-ScreenPosition>)[#"iris.​Screen​Position"], <t-iris-ScreenPosition>),
  (link(<t-iris-ScreenSize>)[#"iris.​Screen​Size"], <t-iris-ScreenSize>),
  (link(<t-iris-SeaFog>)[#"iris.​Sea​Fog"], <t-iris-SeaFog>),
  (link(<t-iris-Seconds>)[#"iris.​Seconds"], <t-iris-Seconds>),
  (link(<t-iris-SectorWidthDeg>)[#"iris.​Sector​Width​Deg"], <t-iris-SectorWidthDeg>),
  (link(<t-iris-Situation>)[#"iris.​Situation"], <t-iris-Situation>),
  (link(<t-iris-SpatialAlgorithm>)[#"iris.​Spatial​Algorithm"], <t-iris-SpatialAlgorithm>),
  (link(<t-iris-SpreadFactor>)[#"iris.​Spread​Factor"], <t-iris-SpreadFactor>),
  (link(<t-iris-StringList>)[#"iris.​String​List"], <t-iris-StringList>),
  (link(<t-iris-SuperResolutionConfiguration>)[#"iris.​Super​Resolution​Configuration"], <t-iris-SuperResolutionConfiguration>),
  (link(<t-iris-SuperResolutionValue>)[#"iris.​Super​Resolution​Value"], <t-iris-SuperResolutionValue>),
  (link(<t-iris-ThreadTime>)[#"iris.​Thread​Time"], <t-iris-ThreadTime>),
  (link(<t-iris-TimeScale>)[#"iris.​Time​Scale"], <t-iris-TimeScale>),
  (link(<t-iris-Turbulence>)[#"iris.​Turbulence"], <t-iris-Turbulence>),
  (link(<t-iris-VideoCodec>)[#"iris.​Video​Codec"], <t-iris-VideoCodec>),
  (link(<t-iris-VideoQuality>)[#"iris.​Video​Quality"], <t-iris-VideoQuality>),
  (link(<t-iris-VideoStream>)[#"iris.​Video​Stream"], <t-iris-VideoStream>),
  (link(<t-iris-VideoStreamStatus>)[#"iris.​Video​Stream​Status"], <t-iris-VideoStreamStatus>),
  (link(<t-iris-ViewFeedback>)[#"iris.​View​Feedback"], <t-iris-ViewFeedback>),
  (link(<t-iris-ViewGlass>)[#"iris.​View​Glass"], <t-iris-ViewGlass>),
  (link(<t-iris-Viewport>)[#"iris.​Viewport"], <t-iris-Viewport>),
  (link(<t-iris-Viewports>)[#"iris.​Viewports"], <t-iris-Viewports>),
  (link(<t-iris-WeatherDetails>)[#"iris.​Weather​Details"], <t-iris-WeatherDetails>),
  (link(<t-iris-Wildfire>)[#"iris.​Wildfire"], <t-iris-Wildfire>),
  (link(<t-iris-WildfireId>)[#"iris.​Wildfire​Id"], <t-iris-WildfireId>),
  (link(<t-iris-WildfireList>)[#"iris.​Wildfire​List"], <t-iris-WildfireList>),
  (link(<t-iris-WildfireManager>)[#"iris.​Wildfire​Manager"], <t-iris-WildfireManager>),
  (link(<t-iris-WildfireState>)[#"iris.​Wildfire​State"], <t-iris-WildfireState>),
  (link(<t-iris-WiperMode>)[#"iris.​Wiper​Mode"], <t-iris-WiperMode>),
  (link(<t-iris-YawDeg>)[#"iris.​Yaw​Deg"], <t-iris-YawDeg>),
)
