# Interface reference

!!! note "Interface 1.14, generated"
    Generated from the STL of the `iris` and `ig_interface` packages (`project/types/stl`) by Sen's `sen generate mkdocs` (`tools/gen_docs.sh`): do not edit it here. Iris publishes this version as `IrisControl.interfaceVersion`; see [Interface versions](../interface-changelog.md).


### Type Map

=== "Classes"
    <pre>
      <code>
        ┬
        ├───[iris.BuildingManager](#irisbuildingmanager "The single buildings of the tileset's detailed districts: which one is at a place or on a line of sight, and whether it stands intact, damaged or collapsed. Published by Iris on its publish bus as \"buildings\". The buildings of other tiles have no identity.")
        ├───[iris.ChannelGroup](#irischannelgroup "The computers that show one scene together, each its part of it (the multiChannel configuration). Published by the main one on its publish bus as \"channels\"; a computer that runs alone has none.")
        ├───[iris.DisplayConfiguration](#irisdisplayconfiguration "Where the views go in Iris' window. Published by Iris on its publish bus as \"display\"; the host writes it to change the layout.")
        ├───[iris.EntityExtension](#irisentityextension "Settings of one entity that its RPR object does not carry. Published by the host (or by Iris, see IrisControl.createEntityExtension) as \"\<entity\>\_extension\". Iris tracks them but does not apply them to the rendering yet.")
        ├───[iris.ViewFeedback](#irisviewfeedback "What Iris makes of one of the host's views. Published by Iris on its publish bus as \"\<view\>\_feedback\" for every view it renders, and removed with the view.")
        ├─┬─[iris.BaseView](#irisbaseview "Base View object. Interface from which AttachView, FreeView and GimbalView inherit. Views are the cameras Iris renders: the host publishes them, one object per view, on a bus Iris queries (ig.env by default), and DisplayConfiguration.viewports places them in the window. What Iris makes of each view is published by Iris as its ViewFeedback.")
        │ ├───[iris.GimbalView](#irisgimbalview "View through a pan / tilt gimbal on an entity (the iris\_gimbal module): the camera turns with the configured rates and accelerations, within angle limits, stabilised or not. The host says what to do (function) and may steer it (joystick); Iris moves the gimbal. The mount is at \`position\` on the entity, its axes the entity's.")
        │ ├───[iris.AttachView](#irisattachview "View attached to an entity: it moves and turns with it")
        │ └───[iris.FreeView](#irisfreeview "View at a fixed place on the Earth, attached to no entity")
        ├─┬─[iris.BaseSensor](#irisbasesensor "Base Sensor object. Interface from which ElectroOpticSensor and InfraredSensor inherit. A sensor is what a view sees through: the host publishes a sensor object and names it in a view's sensorObject, and Iris renders that view as the sensor would see it. Several views can share one sensor. A sensor object holds the sensor's settings only: what Iris makes of them is published by Iris in each view's ViewFeedback.")
        │ ├───[iris.ElectroOpticSensor](#iriselectroopticsensor "Simulated electro-optical camera (the iris\_eo module): the image of the views that name it in sensorObject is made as such a camera would make it (lens, sensor, gain control, video). Published by the host.")
        │ └───[iris.InfraredSensor](#irisinfraredsensor "Thermal infrared camera (the iris\_ir module): the views that name it in sensorObject show the scene's thermal image (temperatures from a heat model of the day, radiance in the band through the air, the detector and its processing). Published by the host.")
        ├───[iris.IrisControl](#irisiriscontrol "Iris' control object: what Iris shows, where it takes its objects from, and its configuration. Published by Iris on its publish bus as \"control\".")
        ├───[iris.PlaceNames](#irisplacenames "The names of the tileset: what the place at a point is called, and the names drawn over the picture. Published by Iris on its publish bus as \"places\"")
        ├───[iris.IrisStatus](#irisirisstatus "How Iris runs. Published by Iris on its publish bus as \"status\", updated twice a second while IrisControl.enableStatus is on.")
        ├───[iris.VideoStream](#irisvideostream "Live video of one of Iris' pictures (the godot\_streaming module), published by Iris on its publish bus as \"stream\_\<source\>\": the window (\"window\", what the screen shows, UI included), the free-fly camera (\"free\", its own render without UI) or a view (its name). Each frame carries SEI metadata (JSON: unix time in ns, frame number, camera position and attitude).")
        ├───[iris.WeatherDetails](#irisweatherdetails "What netn.Weather and its kin have no words for. Published by the host on a bus Iris queries (ig.env by default). It holds for the whole scene and is applied together with the netn conditions; with several of these objects the first one counts")
        ├───[iris.WildfireManager](#iriswildfiremanager "Wildfires: fronts that run over what grows there, with the wind (EnvironmentControl's) and up the slopes, and the land they burnt. Shown by day, at night and to infrared cameras. Published by Iris on its publish bus as \"wildfires\".")
        ├───[ig_interface.AirportManager](#ig_interfaceairportmanager "Answers what the host needs to know about airports: to take off and to land, and for initial conditions. Published by the IG as \"airport\_manager\" on its publish bus (Iris: the publishBus of sen\_configuration.yaml). All heights are above the WGS84 ellipsoid, as everywhere in this interface. Where the IG shows terrain below a runway they are the heights of that terrain, so that wheels touch what one sees; elsewhere they come from the published elevations and may be some metres off. The answers are those of the moment: ask again when the terrain may have been loaded since (Runway.measured)")
        ├───[ig_interface.CelestialSphere](#ig_interfacecelestialsphere "Time of the simulation, which places the sun, moon and stars. Published by the host on a bus that Iris queries (ig.env). Iris' clock runs on by itself between two updates, so one a second is enough")
        ├───[ig_interface.CollisionDetectionRequest](#ig_interfacecollisiondetectionrequest "Collision detection for an entity, or for a place on the Earth: its segments and volumes, tested every frame of the IG. Published by the host on a bus the IG queries (Iris: IrisControl.currentQueries). The IG answers it in a CollisionDetectionResponse \"\<request\>\_response\" on RequestManager.requestsResponsesBus. The host may change it at any time; removing it removes its segments, its volumes and the response. Movement between two frames is tested too, so that something fast does not jump over something thin")
        ├───[ig_interface.CollisionDetectionResponse](#ig_interfacecollisiondetectionresponse "Answer to a CollisionDetectionRequest, published by the IG on RequestManager.requestsResponsesBus as \"\<request\>\_response\". Two volumes that touch are reported in both requests, in each one that is enabled")
        ├─┬─[ig_interface.BaseLineOfSightRequest](#ig_interfacebaselineofsightrequest "Persistent line of sight request, published by the host on a bus the IG queries (Iris: IrisControl.currentQueries). The IG answers it in a LineOfSightResponse \"\<request\>\_response\" on RequestManager.requestsResponsesBus, every updatePeriod frames; the host may change the request at any time. Base class: publish a LineOfSightSegmentRequest or a LineOfSightVectorRequest")
        │ ├───[ig_interface.LineOfSightVectorRequest](#ig_interfacelineofsightvectorrequest "Line of sight along a direction from the source")
        │ └───[ig_interface.LineOfSightSegmentRequest](#ig_interfacelineofsightsegmentrequest "Line of sight between two points")
        ├───[ig_interface.LineOfSightResponse](#ig_interfacelineofsightresponse "Answers to a persistent line of sight request, published by the IG on RequestManager.requestsResponsesBus as \"\<request\>\_response\"")
        ├───[ig_interface.HostFrame](#ig_interfacehostframe "Number of the host's frame, published by the host (one object) on a bus the IG queries (Iris: IrisControl.currentQueries). The host counts it up in every frame and commits it together with the entities it moves in that frame. The IG gives it back in its answers to persistent HAT / HOT and line of sight requests (AnswerFrame.hostFrame), so that the host knows for which positions an answer holds")
        ├───[ig_interface.RequestManager](#ig_interfacerequestmanager "Answers the host's terrain queries. Published by the IG as \"request\_manager\" on its publish bus (Iris: the publishBus of sen\_configuration.yaml). One-off queries are its functions; persistent ones are objects the host publishes (PersistentHatHotRequest, LineOfSightSegmentRequest, LineOfSightVectorRequest, CollisionDetectionRequest), answered by response objects the IG publishes on requestsResponsesBus")
        ├───[ig_interface.PersistentHatHotRequest](#ig_interfacepersistenthathotrequest "Persistent HAT / HOT request, published by the host on a bus Iris queries (IrisControl.currentQueries; ig.env by default). The IG answers it in a response object \"\<request\>\_response\" on RequestManager.requestsResponsesBus: a GeodeticHatHotResponse, an EntityHatHotResponse or, for an entity request with model points (its modelPoints, or for an extended request the IG's own), an EntityHatHotExtendedResponse, updated every updatePeriod frames. The host may change the request at any time: the IG answers the new one (and publishes the response again when its class or the model points change). Removing the request removes its response")
        ├───[ig_interface.GeodeticHatHotResponse](#ig_interfacegeodetichathotresponse "Answer to a persistent HAT / HOT request at a point on the Earth, published by the IG on RequestManager.requestsResponsesBus as \"\<request\>\_response\"")
        └─┬─[ig_interface.EntityHatHotResponse](#ig_interfaceentityhathotresponse "Answer to a persistent HAT / HOT request at a point of an entity, published by the IG on RequestManager.requestsResponsesBus as \"\<request\>\_response\"")
          └───[ig_interface.EntityHatHotExtendedResponse](#ig_interfaceentityhathotextendedresponse "Answer to a persistent HAT / HOT request at a point of an entity with model points: also answers each of them. The points are the EntityHatHotRequest's modelPoints; when it gives none, for an extended request, the IG's own (Iris takes them from its configuration by entity class; none if the class has none)")

      </code>
    </pre>

=== "Structures"
    === "ig_interface"
        | | | | |
        | :-- | :-- | :-- | :-- |
        | [AnswerFrame](#ig_interfaceanswerframe "Which moment an answer belongs to")              | [Color](#ig_interfacecolor "Colour of a pixel")                | [AzimAndElev](#ig_interfaceazimandelev "Direction of a surface normal")      | [CartesianPosition](#ig_interfacecartesianposition "Position in the Entity Coordinate System (body axes of an entity, origin at its reference point)")|
        | [GeodeticPosition](#ig_interfacegeodeticposition "Position on the Earth (WGS84)")         | [Orientation](#ig_interfaceorientation "Attitude as yaw, then pitch, then roll (intrinsic Z-Y-X rotations) from the local north-east-down frame")          | [GeodeticSituation](#ig_interfacegeodeticsituation "Position on the Earth and orientation")| [RunwayDirection](#ig_interfacerunwaydirection "One of the two directions of a runway. An aircraft that takes off or lands in this direction begins at its start")|
        | [Runway](#ig_interfacerunway "Runway of an airport")                   | [AirportFrequency](#ig_interfaceairportfrequency "Radio frequency of an airport")     | [Airport](#ig_interfaceairport "Airport with its runways")          | [AirportSummary](#ig_interfaceairportsummary "Airport in a list: what is needed to choose one")|
        | [AirportQuery](#ig_interfaceairportquery "Which airports to look for")             | [AirportStart](#ig_interfaceairportstart "Where an aircraft starts: what a host needs for its initial conditions")         | [CollisionSegment](#ig_interfacecollisionsegment "Line fixed to its owner that collides with surfaces: the terrain and what stands on it, and the models of other entities (CIGI: Collision Detection Segment Definition). A probe out of a hull, a wing tip, a rotor blade, a wheel") | [CollisionSphere](#ig_interfacecollisionsphere "Sphere")|
        | [CollisionCuboid](#ig_interfacecollisioncuboid "Box")          | [CollisionVolume](#ig_interfacecollisionvolume "Space fixed to its owner that collides with the volumes of other owners, never with surfaces (CIGI: Collision Detection Volume Definition)")      | [SegmentCollision](#ig_interfacesegmentcollision "Collision of a segment with a surface: the one nearest to the segment's start (CIGI: Collision Detection Segment Notification)") | [VolumeCollision](#ig_interfacevolumecollision "Collision of a volume with a volume of another owner (CIGI: Collision Detection Volume Notification)")|
        | [LineOfSightEntityPosition](#ig_interfacelineofsightentityposition "Point of an entity")| [MaterialMask](#ig_interfacematerialmask "What a line of sight hits (true) or passes through (false)")         | [LineOfSight](#ig_interfacelineofsight "One point where a line of sight hits something")      | [LineOfSightOptions](#ig_interfacelineofsightoptions "How a one-off line of sight is made: what a persistent request has as properties")|
        | [BodyOffset](#ig_interfacebodyoffset "Point of an entity, from its reference point, in its body axes (x right, y forward, z up)")               | [GeodeticHatHotRequest](#ig_interfacegeodetichathotrequest "HAT / HOT request at a point on the Earth")| [HatHotModelPoint](#ig_interfacehathotmodelpoint "Point of an entity's model, such as a wheel's contact point") | [EntityHatHotRequest](#ig_interfaceentityhathotrequest "HAT / HOT request at a point of an entity")|
        | [HatHotResponseBody](#ig_interfacehathotresponsebody "Answer to a HAT / HOT request, from the terrain loaded in the IG along the local vertical of the point (points far from the cameras may have no terrain loaded, or only coarse tiles)")|


    === "iris"
        | | | | |
        | :-- | :-- | :-- | :-- |
        | [BuildingInfo](#irisbuildinginfo "A building of the tileset")                | [ChangedBuilding](#irischangedbuilding "A building that is not intact")         | [CartesianPosition](#iriscartesianposition "Position in the Entity Coordinate System (body axes of an entity, origin at its reference point)")   | [GeodeticPosition](#irisgeodeticposition "Position on the Earth (WGS84)")|
        | [Orientation](#irisorientation "Attitude as yaw, then pitch, then roll (intrinsic Z-Y-X rotations) from a reference frame")                 | [Situation](#irissituation "Position and orientation in the Entity Coordinate System")               | [ScreenSize](#irisscreensize "Size of a rectangle on the screen")          | [ScreenPosition](#irisscreenposition "Position of a rectangle's top left corner on the screen")|
        | [Viewport](#irisviewport "A rectangle of Iris' window that shows one view")                    | [LightGroupLevel](#irislightgrouplevel "Brightness of a group of lights")         | [LightArea](#irislightarea "A circle on the ground whose city lights (street lamps, lanterns, windows and rooms) have a brightness of their own")           | [ResolutionConfiguration](#irisresolutionconfiguration "Window settings")|
        | [SuperResolutionConfiguration](#irissuperresolutionconfiguration "Upscaling settings")| [ScalabilityConfiguration](#irisscalabilityconfiguration "Quality of each rendering feature")| [GeneralConfiguration](#irisgeneralconfiguration "General settings")| [GlobalConfiguration](#irisglobalconfiguration "Iris' rendering and window settings")|
        | [DeadReckoningConfiguration](#irisdeadreckoningconfiguration "How Iris moves the entities between updates: extrapolation (dead reckoning) and smoothing of the corrections")  | [EntityMapping](#irisentitymapping "DIS entity types shown with one model of Iris")           | [EntityListElement](#irisentitylistelement "An entity Iris shows")   | [ChannelInfo](#irischannelinfo "One of the computers that show a scene together")|
        | [GimbalConfiguration](#irisgimbalconfiguration "The gimbal's mechanics, servo and tracker")         | [GimbalLookAt](#irisgimballookat "Function lookAt: looks at a geodetic point and holds it (geo-lock)")            | [GimbalTrack](#irisgimbaltrack "Function track: follows an entity, waiting for it while it is not there")         | [GimbalLockPoint](#irisgimballockpoint "Function lockPoint: holds the point of the terrain at the centre of the image when the function is given (and again whenever the joystick is released)")|
        | [GimbalAngles](#irisgimbalangles "Function angles: holds pan and tilt relative to the mount")                | [GimbalAzimuthElevation](#irisgimbalazimuthelevation "Function azimuthElevation: holds a direction in space")  | [GimbalRates](#irisgimbalrates "Function rates: slews at pan and tilt rates (clamped to the configuration's); 0, 0 holds the line of sight")         | [GimbalStow](#irisgimbalstow "Function stow: parks at the configuration's stow angles")|
        | [GimbalLookAtGround](#irisgimballookatground "Function lookAtGround: looks at the terrain at a latitude and longitude (its height taken from the terrain loaded there, else the ellipsoid) and holds it")          | [GimbalScan](#irisgimbalscan "Function scan: sector scan; the azimuth sweeps \`width\` around \`centerAzimuth\` at \`rate\`, in \`bars\` bars of elevation \`barSpacing\` apart, centred on \`elevation\`")              | [GimbalRelease](#irisgimbalrelease "Function release: no demand; the gimbal stops driving and the camera points along the mount")       | [GimbalJoystick](#irisgimbaljoystick "Deflection of a joystick's two axes. While it is out of the centre (beyond 0.02) the gimbal slews at the deflection times the configuration's top rates, over whatever the function says; back in the centre, the function applies again (lockPoint then locks the point now at the centre).")|
        | [GimbalStatus](#irisgimbalstatus "Where the gimbal looks (published by Iris in ViewFeedback, ten times a second)")                | [GimbalFeedback](#irisgimbalfeedback "What Iris makes of a GimbalView (published by Iris in ViewFeedback)")          | [Clip](#irisclip "Near and far planes of a view's frustum: what is closer than near or further than far is not drawn")                | [FoV](#irisfov "Field of view as the angle of each edge of the frustum from the view axis (left and bottom negative for a centred view). When right \<= left (or top \<= bottom) the values are read as half-angles of a centred view instead. The image is letterboxed to the frustum's aspect, so the four angles are exact.")|
        | [ViewGlass](#irisviewglass "The glass before a view. Rain wets it by itself, runs down, and is driven off by the airflow of a fast entity")                   | [EoStages](#iriseostages "The EO camera's pipeline stages, each one on or off")                | [EoStatus](#iriseostatus "What an EO camera does now (published by Iris in ViewFeedback, twice a second)")            | [ElectroOpticFeedback](#iriselectroopticfeedback "What Iris makes of an ElectroOpticSensor on one view (published by Iris in ViewFeedback)")|
        | [IrStages](#irisirstages "The IR camera's pipeline stages, each one on or off")                    | [IrStatus](#irisirstatus "What an IR camera does now (published by Iris in ViewFeedback, twice a second)")                | [InfraredFeedback](#irisinfraredfeedback "What Iris makes of an InfraredSensor on one view (published by Iris in ViewFeedback)")    | [PlaceInfo](#irisplaceinfo "What a point of the map is called. A text is empty where the tileset knows none")|
        | [MemoryStatus](#irismemorystatus "Use of one kind of memory")                | [MemoryInfo](#irismemoryinfo "Memory of the machine and of Iris")              | [GPUInfo](#irisgpuinfo "Graphics adapter")             | [CPUInfo](#iriscpuinfo "Processor")|
        | [ThreadTime](#iristhreadtime "Time each thread spent on the last frame")                  | [EngineInfo](#irisengineinfo "Frame timing")              | [EntityInfo](#irisentityinfo "The entities Iris shows and how their updates come")          | [RequestInfo](#irisrequestinfo "The standing requests of the host (heights above terrain, lines of sight) and how Iris keeps up with them")|
        | [VideoStreamStatus](#irisvideostreamstatus "What a stream does now")           | [LensClouds](#irislensclouds "Clouds in the lee of mountains, smooth like lenses. They stand still over the mountains around the camera while the wind (netn.Weather) blows through them")              | [SeaFog](#irisseafog "Fog that lies on the sea and reaches a little over the coast")              | [Wildfire](#iriswildfire "A wildfire, or the land that one burnt")|



=== "Variants"
    === "ig_interface"
        | | | |
        | :-- | :-- | :-- |
        | [CollisionShape](#ig_interfacecollisionshape "Shape of a collision volume")| [RequestPosition](#ig_interfacerequestposition "Point of a line of sight: on the Earth or of an entity")| [HatHotRequest](#ig_interfacehathotrequest "HAT / HOT request at a point on the Earth or of an entity")|


    === "iris"
        | |
        | :-- |
        | [GimbalFunction](#irisgimbalfunction "What the gimbal is told to do. Not set by the host: angles 0, 0 (along the mount's axes)")|



=== "Sequences"
    === "ig_interface"
        | | | | |
        | :-- | :-- | :-- | :-- |
        | [StringList](#ig_interfacestringlist "List of strings")            | [RunwayProfile](#ig_interfacerunwayprofile "Heights along a runway, evenly spaced from the start of its first direction to the start of its second one")      | [RunwayList](#ig_interfacerunwaylist "Runways of an airport")             | [AirportFrequencyList](#ig_interfaceairportfrequencylist "Radio frequencies of an airport")|
        | [AirportSummaryList](#ig_interfaceairportsummarylist "Airports, the nearest first")    | [MaterialList](#ig_interfacemateriallist "List of materials")       | [CollisionSegmentList](#ig_interfacecollisionsegmentlist "Lists of segments and volumes")   | [CollisionVolumeList](#ig_interfacecollisionvolumelist)|
        | [SegmentCollisionList](#ig_interfacesegmentcollisionlist "Collisions going on")  | [VolumeCollisionList](#ig_interfacevolumecollisionlist)| [LineOfSightResponseList](#ig_interfacelineofsightresponselist "Points where a line of sight hits something")| [HatHotModelPointList](#ig_interfacehathotmodelpointlist "Model points of an entity (at most 10)")|
        | [HatHotResponseBodyList](#ig_interfacehathotresponsebodylist "Answers for each model point (at most 10: IG models rarely define more contact points)")|


    === "iris"
        | | | | |
        | :-- | :-- | :-- | :-- |
        | [BuildingStates](#irisbuildingstates "List of building states")| [BuildingList](#irisbuildinglist "List of buildings")    | [ChangedBuildings](#irischangedbuildings "List of buildings that are not intact")| [Viewports](#irisviewports "List of viewports")|
        | [StringList](#irisstringlist "List of strings")    | [LightGroupLevels](#irislightgrouplevels "List of light groups")| [LightAreas](#irislightareas "List of light areas")      | [EntityMappings](#irisentitymappings "List of entity mappings")|
        | [EntityList](#irisentitylist "List of entities")    | [ChannelInfos](#irischannelinfos "Channels, by name")    | [WildfireList](#iriswildfirelist "List of wildfires")    | [Outline](#irisoutline "Corners of an area on the map; their height does not matter")|



=== "Quantities"
    === "ig_interface"
        | | | | |
        | :-- | :-- | :-- | :-- |
        | [Metersf64](#ig_interfacemetersf64 "Quantities: lengths Height, coordinate or offset (metres, any sign)")   | [RangeM](#ig_interfacerangem "Distance along a line of sight (metres, \>= 0)")          | [RollDeg](#ig_interfacerolldeg "Quantities: angles Roll angle (degrees, positive right side down)")           | [PitchDeg](#ig_interfacepitchdeg "Pitch angle (degrees, positive nose up)")|
        | [YawDeg](#ig_interfaceyawdeg "Yaw angle (degrees, positive right)")      | [LatitudeDeg](#ig_interfacelatitudedeg "Latitude (degrees, positive north)")     | [LongitudeDeg](#ig_interfacelongitudedeg "Longitude (degrees, positive east)")      | [AzimuthDeg](#ig_interfaceazimuthdeg "Azimuth of a direction (degrees, positive right / east)")|
        | [ElevationDeg](#ig_interfaceelevationdeg "Elevation of a direction (degrees, positive up)")| [NormalAzimuthDeg](#ig_interfacenormalazimuthdeg "Azimuth of a surface normal from true north (degrees, clockwise)")| [NormalElevationDeg](#ig_interfacenormalelevationdeg "Elevation of a surface normal above the local horizon (degrees; 90: flat ground)")| [RequestUpdatePeriod](#ig_interfacerequestupdateperiod "Quantities: other Period of a persistent request (frames of the IG, \>= 1)")|
        | [Opacity](#ig_interfaceopacity "Opacity (0: transparent .. 1: opaque)")     | [RunwayMeters](#ig_interfacerunwaymeters "Quantities Length along a runway, or its width (metres, \>= 0)")    | [TrueHeadingDeg](#ig_interfacetrueheadingdeg "Heading from true north (degrees, clockwise)")    | [GlideAngleDeg](#ig_interfaceglideangledeg "Angle of an approach above the horizon (degrees)")|


    === "iris"
        | | | | |
        | :-- | :-- | :-- | :-- |
        | [MetersF64](#irismetersf64 "Quantities: lengths Coordinate or offset along an axis (metres, any sign)")       | [DistanceF32](#irisdistancef32 "Distance (metres, \>= 0), single precision")        | [DistanceM](#irisdistancem "Distance (metres, \>= 0)")        | [Millimeters](#irismillimeters "Length of an optical element (millimetres, \>= 0)")|
        | [Kilometers](#iriskilometers "Long distance (kilometres, \>= 0)")      | [Seconds](#irisseconds "Quantities: times and frequencies Duration (seconds, \>= 0)")            | [Milliseconds](#irismilliseconds "Duration (milliseconds, \>= 0)")     | [MillisecondsU64](#irismillisecondsu64 "Duration (whole milliseconds)")|
        | [Hertz](#irishertz "Frequency or rate of events (hertz, \>= 0)")           | [DegreesF64](#irisdegreesf64 "Quantities: angles Angle (degrees, any value)")         | [RollDeg](#irisrolldeg "Roll angle (degrees, positive right side down)")          | [PitchDeg](#irispitchdeg "Pitch angle (degrees, positive nose up)")|
        | [YawDeg](#irisyawdeg "Yaw angle (degrees, positive right)")          | [LatitudeDeg](#irislatitudedeg "Latitude (degrees, positive north)")        | [LongitudeDeg](#irislongitudedeg "Longitude (degrees, positive east)")     | [AzimuthDeg](#irisazimuthdeg "Azimuth from true north (degrees, positive east)")|
        | [ElevationDeg](#iriselevationdeg "Elevation from the local horizon (degrees, positive up)")    | [FrustumAngleDeg](#irisfrustumangledeg "Angle of a frustum edge from the view axis (degrees)")    | [FieldOfViewDeg](#irisfieldofviewdeg "Full angle of a field of view (degrees)")   | [AngleErrorDeg](#irisangleerrordeg "Angle between two directions (degrees)")|
        | [DegreesPerSecond](#irisdegreespersecond "Angular rate (degrees per second, signed)")| [MaxDegreesPerSecond](#irismaxdegreespersecond "Highest angular rate (degrees per second, \>= 0)")| [Celsius](#iriscelsius "Quantities: other Temperature (degrees Celsius)")          | [Fraction](#irisfraction "Ratio from 0 (none) to 1 (all)")|
        | [Percentage](#irispercentage "Percentage (100 = all)")      | [PixelLength](#irispixellength "Quantities: the screen Length on the screen (pixels, \>= 1)")        | [PixelPosition](#irispixelposition "Position on the screen (pixels from the top left corner)")    | [ScreenPercentage](#irisscreenpercentage "Quantities: rendering 3D rendering resolution (percent of the window's; Iris clamps it to 25 .. 200)")|
        | [TimeScale](#iristimescale "Speed of time (1 = real time)")       | [Damping](#irisdamping "Damping coefficient of a smoothing filter (\>= 0; higher settles with less overshoot)")            | [GimbalAngleDeg](#irisgimbalangledeg "Quantities of a gimbal Pan or tilt relative to the mount (degrees)")   | [DegreesPerSecondSquared](#irisdegreespersecondsquared "Angular acceleration (degrees per second squared, \>= 0)")|
        | [Microradians](#irismicroradians "Small angle, RMS of a jitter or a noise (microradians, \>= 0)")    | [JoystickAxis](#irisjoystickaxis "Deflection of a joystick axis (-1 .. 1, 0 centred)")       | [SectorWidthDeg](#irissectorwidthdeg "Width of a scanned sector (degrees)")   | [Decibels](#irisdecibels "Quantities of an EO camera Gain (decibels)")|
        | [EoGainDb](#iriseogaindb "Gain of the camera's amplifier (decibels)")        | [ExposureValue](#irisexposurevalue "Exposure shift (EV: stops, +1 = twice the light)")      | [FNumber](#irisfnumber "Aperture as focal length over pupil diameter (f-number)")          | [Turbulence](#iristurbulence "Quantities of every camera Strength of the air's turbulence (0 none, 1 moderate, 3 strong)")|
        | [IrGain](#irisirgain "Quantities of an IR camera Contrast over the sensor's scene range (1 = all of it, higher stretches a narrower span)")          | [GigaBytes](#irisgigabytes "Quantities of the status Memory size (gigabytes, 2^30 bytes)")          | [KilobitsPerSecond](#iriskilobitspersecond "Quantities of a stream Bitrate (kilobits per second)")| [WildfireId](#iriswildfireid "Number of a wildfire or a burnt area, given by Iris (1, 2, ...)")|
        | [AreaM2](#irisaream2 "Area on the ground (square metres, \>= 0)")          | [SpreadFactor](#irisspreadfactor "How fast a fire spreads, compared with what the land, the slope and the wind give (1 = as fast)")|



=== "Enumerations"
    === "ig_interface"
        | | | | |
        | :-- | :-- | :-- | :-- |
        | [CoordinateSystemType](#ig_interfacecoordinatesystemtype "Coordinate system a position is given in")| [HeightReference](#ig_interfaceheightreference "What the heights of a request are counted from")| [Material](#ig_interfacematerial "Material of a surface. Iris reports what the tileset says each surface is made of (the nearest of these: roof tiles are clay, plaster cement, paving rock), water for its water, and unknown where the tileset does not say")         | [AirportSize](#ig_interfaceairportsize "Size of an airport")|
        | [CollisionReporting](#ig_interfacecollisionreporting "When the IG sends a collision event")  | [CollisionPhase](#ig_interfacecollisionphase "Where a collision stands") | [HatHotRequestType](#ig_interfacehathotrequesttype "What a HAT / HOT request asks for: the fields of its HatHotResponseBody that are set")|


    === "iris"
        | | | | |
        | :-- | :-- | :-- | :-- |
        | [BuildingState](#irisbuildingstate "Condition of a building")       | [ScalabilityValue](#irisscalabilityvalue "Quality level of a rendering feature")| [SuperResolutionValue](#irissuperresolutionvalue "Upscaling method of the 3D image")| [ScreenMode](#irisscreenmode "How Iris' window covers the screen")|
        | [SpatialAlgorithm](#irisspatialalgorithm "Dead reckoning algorithm (DIS / RPR)")    | [ChannelState](#irischannelstate "How far a computer of a scene shown on several is with the others")    | [GimbalMode](#irisgimbalmode "What the gimbal is doing")          | [GimbalTrackState](#irisgimbaltrackstate "How the tracker sees the target (mode track)")|
        | [MirrorMode](#irismirrormode "Mirroring of a view's image")          | [GlassKind](#irisglasskind "What stands before a view")       | [WiperMode](#iriswipermode "Wipers of a windscreen")           | [EoGainMode](#iriseogainmode "Gain control of an EO camera")|
        | [IrGainMode](#irisirgainmode "Gain control of an IR camera")          | [IrPalette](#irisirpalette "Colour palette of the IR image")       | [IrDisplay](#irisirdisplay "What the IR image shows")           | [PlaceKind](#irisplacekind "Kind of a place that has a name")|
        | [MemoryPressureStatus](#irismemorypressurestatus "Memory pressure, from the fraction of memory still free (the estimate may leave out memory the system could reclaim by closing inactive processes or paging out)")| [VideoCodec](#irisvideocodec "Video codec of a stream")      | [VideoQuality](#irisvideoquality "Encoder tuning of a stream")        | [WildfireState](#iriswildfirestate "What there is to see of a wildfire")|



=== "Aliases"
    === "ig_interface"


    === "iris"



## Classes

### iris.BuildingManager

The single buildings of the tileset's detailed districts: which one is at a place or on a line of sight, and whether it stands intact, damaged or collapsed. Published by Iris on its publish bus as \\"buildings\\". The buildings of other tiles have no identity.

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **buildingCount** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [u32](#u32) Buildings with an identity in the tileset (0 until its list has been read) |
| **changedBuildings** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.ChangedBuildings](#irischangedbuildings) Buildings that are not intact |
| **detonationDamage** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [bool](#bool) Explosions (MunitionDetonation events) damage the buildings they reach |

**Methods**


:octicons-triangle-right-16: **getBuilding** :material-truck-check:{ title="Confirmed" } [iris.MaybeBuildingInfo](#irismaybebuildinginfo)

:   The building with this key; not set when there is none

    Returns: [iris.MaybeBuildingInfo](#irismaybebuildinginfo)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | ref | [string](#string) |  |


:octicons-triangle-right-16: **getBuildingAt** :material-truck-check:{ title="Confirmed" } [iris.MaybeBuildingInfo](#irismaybebuildinginfo)

:   The building that covers a point of the map; not set when there is none. The height of the point does not matter

    Returns: [iris.MaybeBuildingInfo](#irismaybebuildinginfo)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | position | [iris.GeodeticPosition](#irisgeodeticposition) |  |


:octicons-triangle-right-16: **getBuildingOnLine** :material-truck-check:{ title="Confirmed" } [iris.MaybeBuildingInfo](#irismaybebuildinginfo)

:   The first thing on the line from source to destination, if it is a building; not set when it is something else, or nothing. Seen on the tiles loaded, as line of sight requests are

    Returns: [iris.MaybeBuildingInfo](#irismaybebuildinginfo)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | source | [iris.GeodeticPosition](#irisgeodeticposition) |  |
    | destination | [iris.GeodeticPosition](#irisgeodeticposition) |  |


:octicons-triangle-right-16: **getBuildingsNear** :material-truck-check:{ title="Confirmed" } [iris.BuildingList](#irisbuildinglist)

:   The buildings within a distance of a point of the map, the nearest first (at most 1000)

    Returns: [iris.BuildingList](#irisbuildinglist)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | position | [iris.GeodeticPosition](#irisgeodeticposition) |  |
    | radius | [iris.DistanceM](#irisdistancem) |  |


:octicons-triangle-right-16: **setBuildingState** :material-truck-check:{ title="Confirmed" } [iris.MaybeError](#irismaybeerror)

:   Shows a building in another state. Fails if there is no such building or it has no such state

    Returns: [iris.MaybeError](#irismaybeerror)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | ref | [string](#string) |  |
    | state | [iris.BuildingState](#irisbuildingstate) |  |


:octicons-triangle-right-16: **resetBuildings** :material-truck-check:{ title="Confirmed" }

:   Makes every building intact again

    Returns: nothing

**Events**

:octicons-triangle-right-16: **buildingChanged** :material-email-fast-outline:{ title="Best Effort" }

:   A building was given another state, by a host or an explosion

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | ref | [string](#string) |  |
    | state | [iris.BuildingState](#irisbuildingstate) |  |
    | previous | [iris.BuildingState](#irisbuildingstate) |  |

### iris.ChannelGroup

The computers that show one scene together, each its part of it (the multiChannel configuration). Published by the main one on its publish bus as \\"channels\\"; a computer that runs alone has none.

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **mainChannel** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Name of the main computer's own channel |
| **channels** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.ChannelInfos](#irischannelinfos) The other computers: those of the configuration, and any other that connected |
| **frameLock** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [bool](#bool) All computers draw a frame at the same moment, at the pace of the slowest; off: each draws the newest situation when it is ready |

### iris.DisplayConfiguration

Where the views go in Iris' window. Published by Iris on its publish bus as \\"display\\"; the host writes it to change the layout.

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **viewports** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.Viewports](#irisviewports) Rectangles of the window and the view each shows. A view in none is not drawn; empty (or none of its cameras exists): Iris' automatic layout |
| **windowSize** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.ScreenSize](#irisscreensize) Size of the window the viewports refer to (pixels); the viewports are scaled to the real window |
| **windowPosition** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.ScreenPosition](#irisscreenposition) Position of the window's top left corner on the desktop (pixels) |

### iris.EntityExtension

Settings of one entity that its RPR object does not carry. Published by the host (or by Iris, see IrisControl.createEntityExtension) as \\"\<entity\>\_extension\\". Iris tracks them but does not apply them to the rendering yet.

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **entity** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Sen name of the entity it extends |
| **geodeticOffset** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.MaybeGeodeticSituation](#ig_interfacemaybegeodeticsituation) Offset of the entity's position (latitude, longitude, height) and orientation (yaw, pitch, roll) from the ones its RPR object gives; not set: none |
| **centerOffset** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.CartesianPosition](#iriscartesianposition) Offset of the model's centre from the entity's reference point, in the entity's coordinate system (x forward, y right, z up; metres) |

### iris.ViewFeedback

What Iris makes of one of the host's views. Published by Iris on its publish bus as \\"\<view\>\_feedback\\" for every view it renders, and removed with the view.

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **view** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Sen name of the view it is about |
| **status** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [string](#string) Why the view does not render, empty when it does (waiting for its entity, no sensor object of that name...) |
| **electroOptic** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MaybeElectroOpticFeedback](#irismaybeelectroopticfeedback) The EO camera's lens and state, twice a second; set while the view sees through an ElectroOpticSensor |
| **infrared** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MaybeInfraredFeedback](#irismaybeinfraredfeedback) The IR camera's state, twice a second; set while the view sees through an InfraredSensor |
| **gimbal** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.MaybeGimbalFeedback](#irismaybegimbalfeedback) The gimbal's profile, configuration and state, ten times a second; set for a GimbalView |

### iris.BaseView

Base View object. Interface from which AttachView, FreeView and GimbalView inherit. Views are the cameras Iris renders: the host publishes them, one object per view, on a bus Iris queries (ig.env by default), and DisplayConfiguration.viewports places them in the window. What Iris makes of each view is published by Iris as its ViewFeedback.

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **fov** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MaybeFoV](#irismaybefov) Field of view; not set: the sensor's, else Iris' default |
| **clip** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MaybeClip](#irismaybeclip) Near and far planes; not set: Iris' own |
| **mirror** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MirrorMode](#irismirrormode) Mirroring of the image |
| **sensorObject** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [string](#string) Sen name of the sensor the view sees through (an ElectroOpticSensor or an InfraredSensor the host publishes); empty: the plain image |
| **glass** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MaybeViewGlass](#irismaybeviewglass) Glass before the view, on which rain falls; not set: a lens. An infrared sensor has none |

### iris.GimbalView

Parent: [iris.BaseView](#irisbaseview)

View through a pan / tilt gimbal on an entity (the iris\_gimbal module): the camera turns with the configured rates and accelerations, within angle limits, stabilised or not. The host says what to do (function) and may steer it (joystick); Iris moves the gimbal. The mount is at \`position\` on the entity, its axes the entity's.

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **entity** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [string](#string) Entity carrying the gimbal (its Sen object name, or its marking); the view waits while it is not there |
| **position** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.CartesianPosition](#iriscartesianposition) Position of the mount in the entity's coordinate system (x forward, y right, z up) |
| **profile** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [string](#string) Profile of the gimbal (one of the feedback's availableProfiles); empty: Iris' default (an airborne turret) |
| **configuration** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.MaybeGimbalConfiguration](#irismaybegimbalconfiguration) Mechanics, servo and tracker over the profile's; not set: the profile's as it is |
| **function** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.GimbalFunction](#irisgimbalfunction) What the gimbal does; changing it starts the new function at once |
| **joystick** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.GimbalJoystick](#irisgimbaljoystick) Joystick steering, over the function while out of the centre |

### iris.AttachView

Parent: [iris.BaseView](#irisbaseview)

View attached to an entity: it moves and turns with it

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **entity** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [string](#string) Entity the view is attached to (its Sen object name, or its marking); the view waits while it is not there |
| **situation** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.Situation](#irissituation) Position (x forward, y right, z up) and orientation (yaw, pitch, roll) of the view in the entity's coordinate system |

### iris.FreeView

Parent: [iris.BaseView](#irisbaseview)

View at a fixed place on the Earth, attached to no entity

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **position** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.GeodeticPosition](#irisgeodeticposition) Where the view is (WGS84) |
| **orientation** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.Orientation](#irisorientation) Where it looks, in the local north-east-down frame (yaw 0: north, pitch 0: level) |

### iris.BaseSensor

Base Sensor object. Interface from which ElectroOpticSensor and InfraredSensor inherit. A sensor is what a view sees through: the host publishes a sensor object and names it in a view's sensorObject, and Iris renders that view as the sensor would see it. Several views can share one sensor. A sensor object holds the sensor's settings only: what Iris makes of them is published by Iris in each view's ViewFeedback.

### iris.ElectroOpticSensor

Parent: [iris.BaseSensor](#irisbasesensor)

Simulated electro-optical camera (the iris\_eo module): the image of the views that name it in sensorObject is made as such a camera would make it (lens, sensor, gain control, video). Published by the host.

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **focalLengthMm** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.Millimeters](#irismillimeters) Zoom as a focal length (millimetres, clamped to the lens' range, see the feedback); 0: zoom from horizontalFovDeg |
| **horizontalFovDeg** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.FieldOfViewDeg](#irisfieldofviewdeg) Zoom as a horizontal field of view (degrees), used while focalLengthMm is 0; both 0: the shortest focal length. Ignored while the view sets its fov |
| **focusDistanceM** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.DistanceM](#irisdistancem) Distance in focus (metres); 0: autofocus |
| **gainMode** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.EoGainMode](#iriseogainmode) Automatic or manual gain and exposure |
| **manualGainDb** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.EoGainDb](#iriseogaindb) Gain of the manual mode (decibels) |
| **exposureTimeS** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.Seconds](#irisseconds) Exposure time of the manual mode (seconds); 0: 2 ms |
| **exposureCompensationEv** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.ExposureValue](#irisexposurevalue) Shift of the automatic exposure (EV, +1 = twice as bright) |
| **visibilityKm** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.Kilometers](#iriskilometers) Meteorological visibility of the air (kilometres); 0: no haze |
| **turbulence** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.Turbulence](#iristurbulence) Strength of the air's turbulence (0 none .. 3 strong) |
| **stages** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MaybeEoStages](#irismaybeeostages) Stages of the image pipeline on / off; not set: all but symbology |
| **profile** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [string](#string) Which camera it is: the name of a profile, such as \\"Turret colour HD\\"; empty: Iris' choice |

### iris.InfraredSensor

Parent: [iris.BaseSensor](#irisbasesensor)

Thermal infrared camera (the iris\_ir module): the views that name it in sensorObject show the scene's thermal image (temperatures from a heat model of the day, radiance in the band through the air, the detector and its processing). Published by the host.

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **gainMode** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.IrGainMode](#irisirgainmode) Automatic or manual gain and level |
| **manualGain** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.IrGain](#irisirgain) Gain of the manual mode (1 = the sensor's whole scene range); 0: 4 |
| **manualLevel** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.Fraction](#irisfraction) Level of the manual mode (0 dark .. 1 bright) |
| **palette** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.IrPalette](#irisirpalette) Colour palette of the image |
| **blackHot** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [bool](#bool) Hot is black (whiteHot palette only) |
| **display** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.IrDisplay](#irisirdisplay) What the image shows: the sensor's image, or a check of the model |
| **temperatureMinC** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.Celsius](#iriscelsius) Display temperature: temperature at the cold end of the colour scale (degrees Celsius); max not above min (both 0): -10 .. 60 |
| **temperatureMaxC** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.Celsius](#iriscelsius) Display temperature: temperature at the hot end of the colour scale (degrees Celsius) |
| **visibilityKm** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.Kilometers](#iriskilometers) Meteorological visibility of the air (kilometres); 0: the scene's |
| **stages** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MaybeIrStages](#irismaybeirstages) Stages of the image pipeline on / off; not set: all but symbology |
| **profile** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [string](#string) Which camera it is: the name of a profile, such as \\"turret\_mwir\_hd\\"; empty: Iris' choice |
| **horizontalFovDeg** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.FieldOfViewDeg](#irisfieldofviewdeg) Zoom as a horizontal field of view (degrees); turrets with a few fields take the nearest. 0: the widest. Ignored while the view sets its fov |
| **turbulence** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.Turbulence](#iristurbulence) Strength of the air's turbulence (0 none .. 3 strong) |

### iris.IrisControl

Iris' control object: what Iris shows, where it takes its objects from, and its configuration. Published by Iris on its publish bus as \\"control\\".

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **availableCameras** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.StringList](#irisstringlist) Sen names of the views Iris renders (what DisplayConfiguration.viewports can show) |
| **availableEntities** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.EntityList](#irisentitylist) Entities Iris shows, and whether an EntityExtension reaches Iris for each |
| **currentQueries** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.StringList](#irisstringlist) Sen queries Iris takes its objects from (entities, views, sensors, extensions) |
| **globalConfiguration** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.GlobalConfiguration](#irisglobalconfiguration) Rendering and window settings, applied when written |
| **deadReckoningConfiguration** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.DeadReckoningConfiguration](#irisdeadreckoningconfiguration) How the entities move between updates, applied when written |
| **entityMappings** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.EntityMappings](#irisentitymappings) DIS entity types to model names (entity\_mappings.yaml) |
| **publishBus** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Bus Iris publishes its own objects on: this one, display, status, the request manager, the views' feedback, the video streams |
| **tileset** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Path or URL of the 3D Tiles tileset (tileset.json) Iris loads |
| **modelsPath** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Folder of the external models (glTF files and their model.yaml descriptors) Iris loads |
| **enableStatus** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [bool](#bool) Publish Iris' status (memory, processor, frame timing) in its IrisStatus object |
| **debugMode** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [bool](#bool) Show Iris' own UI: entity and view labels, the debug panel, the loading screen, hints, the quit dialog. Off: only the viewports and the entities |
| **interfaceVersion** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Version of the Sen interface Iris implements (the iris and ig\_interface packages), \\"major.minor\\". The major changes when a host written for the previous one may break (a type, property, method or event removed, renamed or changed); the minor when something is only added. Hosts check the major. Changes per version: docs/sen/interface-changelog.md |
| **lightGroups** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.StringList](#irisstringlist) Groups of lights in the tiles loaded now: the paths setLightGroup takes |
| **lightGroupLevels** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.LightGroupLevels](#irislightgrouplevels) Brightness of the groups set with setLightGroup |
| **lightAreas** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.LightAreas](#irislightareas) Areas set with setLightArea |

**Methods**


:octicons-triangle-right-16: **addNewQuery** :material-truck-check:{ title="Confirmed" } [iris.MaybeError](#irismaybeerror)

:   Adds a Sen query (\\"SELECT ... FROM \<session\>.\<bus\>\\"); the objects it delivers are routed to the entities, the views, the sensors and the extensions. Fails if the query is not valid or already there

    Returns: [iris.MaybeError](#irismaybeerror)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | query | [string](#string) |  |


:octicons-triangle-right-16: **removeQuery** :material-truck-check:{ title="Confirmed" } [iris.MaybeError](#irismaybeerror)

:   Removes a query added before; the objects no other query delivers go away. Fails if there is no such query

    Returns: [iris.MaybeError](#irismaybeerror)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | query | [string](#string) |  |


:octicons-triangle-right-16: **createEntityExtension** :material-truck-check:{ title="Confirmed" } [iris.MaybeError](#irismaybeerror)

:   Creates and publishes an EntityExtension for an entity, as \\"\<entity\>\_extension\\" on bus. Fails if one is there

    Returns: [iris.MaybeError](#irismaybeerror)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | entity | [string](#string) |  |
    | bus | [string](#string) |  |


:octicons-triangle-right-16: **deleteEntityExtension** :material-truck-check:{ title="Confirmed" } [iris.MaybeError](#irismaybeerror)

:   Removes an EntityExtension made with createEntityExtension. Fails if there is none

    Returns: [iris.MaybeError](#irismaybeerror)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | entity | [string](#string) |  |
    | bus | [string](#string) |  |


:octicons-triangle-right-16: **setLightGroup** :material-truck-check:{ title="Confirmed" } [iris.MaybeError](#irismaybeerror)

:   Switches (0, 1) or dims a group of lights and every group under it, also in tiles that load later: the PAPI of a runway (\\"airport/SVQ/09-27/papi\\"), an airport, the warning lights of tall structures (\\"obstruction\\"), a district. A longer path wins over a shorter one. Fails if the group has no name

    Returns: [iris.MaybeError](#irismaybeerror)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | group | [string](#string) |  |
    | level | [iris.Fraction](#irisfraction) |  |


:octicons-triangle-right-16: **resetLightGroups** :material-truck-check:{ title="Confirmed" } [iris.MaybeError](#irismaybeerror)

:   All groups of lights at full brightness again

    Returns: [iris.MaybeError](#irismaybeerror)


:octicons-triangle-right-16: **setLightArea** :material-truck-check:{ title="Confirmed" } [iris.MaybeError](#irismaybeerror)

:   Switches or dims the city lights (street lamps, lanterns, windows and rooms) in a circle on the ground. Setting an area again changes it; where areas overlap, the one set last counts. Fails if it has no name, or if 16 areas are set already

    Returns: [iris.MaybeError](#irismaybeerror)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | area | [iris.LightArea](#irislightarea) |  |


:octicons-triangle-right-16: **removeLightArea** :material-truck-check:{ title="Confirmed" } [iris.MaybeError](#irismaybeerror)

:   Removes an area set with setLightArea: its lights are as before. Fails if there is none with that name

    Returns: [iris.MaybeError](#irismaybeerror)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | name | [string](#string) |  |

### iris.PlaceNames

The names of the tileset: what the place at a point is called, and the names drawn over the picture. Published by Iris on its publish bus as \\"places\\"

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **available** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [bool](#bool) The tileset brings names (false until they have been read) |
| **attribution** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [string](#string) Who made them; to be shown where the names are |
| **showLabels** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [bool](#bool) Draws the names of streets and places over the free view and the host's views |

**Methods**


:octicons-triangle-right-16: **getPlaceAt** :material-truck-check:{ title="Confirmed" } [iris.MaybePlaceInfo](#irismaybeplaceinfo)

:   What the place at a point of the map is called; not set where the tileset has no names. The height of the point does not matter

    Returns: [iris.MaybePlaceInfo](#irismaybeplaceinfo)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | position | [iris.GeodeticPosition](#irisgeodeticposition) |  |

### iris.IrisStatus

How Iris runs. Published by Iris on its publish bus as \\"status\\", updated twice a second while IrisControl.enableStatus is on.

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **memory** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MemoryInfo](#irismemoryinfo) Memory of the machine and of Iris |
| **gpu** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.GPUInfo](#irisgpuinfo) Graphics adapter |
| **cpu** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.CPUInfo](#iriscpuinfo) Processor and its use |
| **engine** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.EngineInfo](#irisengineinfo) Frame timing |
| **entities** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.EntityInfo](#irisentityinfo) Entities and their updates |
| **requests** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.RequestInfo](#irisrequestinfo) Standing requests of the host |

### iris.VideoStream

Live video of one of Iris' pictures (the godot\_streaming module), published by Iris on its publish bus as \\"stream\_\<source\>\\": the window (\\"window\\", what the screen shows, UI included), the free-fly camera (\\"free\\", its own render without UI) or a view (its name). Each frame carries SEI metadata (JSON: unix time in ns, frame number, camera position and attitude).

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **source** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) The picture: \\"window\\", \\"free\\" or the name of a view |
| **enabled** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [bool](#bool) Streaming on / off. Settings written while it runs restart it (targetBitrateKbps changes in place) |
| **url** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [string](#string) Where it goes: srt://0.0.0.0:9000?mode=listener, udp://239.0.0.1:5000, rtsp://server:8554/path, rtp://host:port, rtmp://..., whip+http://server:8889/path/whip, or a file path (.mkv, .mp4, .ts) |
| **codec** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.VideoCodec](#irisvideocodec) Video codec |
| **quality** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.VideoQuality](#irisvideoquality) Encoder tuning |
| **width** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [u32](#u32) Width of the encoded picture (pixels; 0: the source's) |
| **height** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [u32](#u32) Height of the encoded picture (pixels; 0: the source's) |
| **fps** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [u32](#u32) Frames per second |
| **targetBitrateKbps** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [u32](#u32) Target bitrate (kilobits per second; 0: from the picture size and frame rate) |
| **status** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.VideoStreamStatus](#irisvideostreamstatus) What the stream does now, updated once a second while enabled |

### iris.WeatherDetails

What netn.Weather and its kin have no words for. Published by the host on a bus Iris queries (ig.env by default). It holds for the whole scene and is applied together with the netn conditions; with several of these objects the first one counts

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **snowLine** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MaybeSnowLine](#irismaybesnowline) Height above mean sea level where snow begins (metres): above it precipitation is snow and the snow on the ground (netn.LandSurface.snow) lies, below it is rain. Not set: everywhere the same |
| **ice** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MaybeIce](#irismaybeice) Ice in patches on roads and runways (0 = none, 1 = nearly everywhere). Not set: in frost the water on the ground freezes |
| **lensClouds** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MaybeLensClouds](#irismaybelensclouds) Lens clouds over the mountains |
| **seaFog** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [iris.MaybeSeaFog](#irismaybeseafog) Banks of fog over the sea |

### iris.WildfireManager

Wildfires: fronts that run over what grows there, with the wind (EnvironmentControl's) and up the slopes, and the land they burnt. Shown by day, at night and to infrared cameras. Published by Iris on its publish bus as \\"wildfires\\".

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **wildfires** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [iris.WildfireList](#iriswildfirelist) The fires and burnt areas there are |

**Methods**


:octicons-triangle-right-16: **ignite** :material-truck-check:{ title="Confirmed" } [iris.WildfireId](#iriswildfireid)

:   Lights a fire. The height of the position does not matter. burningFor: it is shown as if it had started so long ago, with the wind of now. size: side of the square of land around it that it can take (400 .. 12000 m); the larger, the coarser its front. Returns its number

    Returns: [iris.WildfireId](#iriswildfireid)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | position | [iris.GeodeticPosition](#irisgeodeticposition) |  |
    | burningFor | [iris.Seconds](#irisseconds) |  |
    | spread | [iris.SpreadFactor](#irisspreadfactor) |  |
    | size | [iris.DistanceM](#irisdistancem) |  |


:octicons-triangle-right-16: **extinguish** :material-truck-check:{ title="Confirmed" } [iris.MaybeError](#irismaybeerror)

:   The front stops and the flames die down. Fails if there is no such fire

    Returns: [iris.MaybeError](#irismaybeerror)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | id | [iris.WildfireId](#iriswildfireid) |  |


:octicons-triangle-right-16: **addBurntArea** :material-truck-check:{ title="Confirmed" } [iris.WildfireId](#iriswildfireid)

:   Shows land that burnt \`hoursAgo\` inside an outline of at least 3 corners (e.g. a burnt area of EFFIS). Returns its number, 0 when the outline is none

    Returns: [iris.WildfireId](#iriswildfireid)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | corners | [iris.Outline](#irisoutline) |  |
    | hoursAgo | [f64](#f64) |  |


:octicons-triangle-right-16: **getBurntArea** :material-truck-check:{ title="Confirmed" } [iris.AreaM2](#irisaream2)

:   Land burnt by now (square metres); 0 when there is no such fire

    Returns: [iris.AreaM2](#irisaream2)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | id | [iris.WildfireId](#iriswildfireid) |  |


:octicons-triangle-right-16: **remove** :material-truck-check:{ title="Confirmed" } [iris.MaybeError](#irismaybeerror)

:   Takes a fire and its burnt land away, as if it had never been there. Fails if there is no such fire

    Returns: [iris.MaybeError](#irismaybeerror)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | id | [iris.WildfireId](#iriswildfireid) |  |


:octicons-triangle-right-16: **clear** :material-truck-check:{ title="Confirmed" }

:   Takes all away

    Returns: nothing

**Events**

:octicons-triangle-right-16: **wildfireChanged** :material-email-fast-outline:{ title="Best Effort" }

:   A fire was lit or put out, or a burnt area was added

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | id | [iris.WildfireId](#iriswildfireid) |  |
    | state | [iris.WildfireState](#iriswildfirestate) |  |

### ig_interface.AirportManager

Answers what the host needs to know about airports: to take off and to land, and for initial conditions. Published by the IG as \\"airport\_manager\\" on its publish bus (Iris: the publishBus of sen\_configuration.yaml). All heights are above the WGS84 ellipsoid, as everywhere in this interface. Where the IG shows terrain below a runway they are the heights of that terrain, so that wheels touch what one sees; elsewhere they come from the published elevations and may be some metres off. The answers are those of the moment: ask again when the terrain may have been loaded since (Runway.measured)

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **currentAirports** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.AirportSummaryList](#ig_interfaceairportsummarylist) Airports within currentRange of a view the IG renders, updated about once a second |
| **currentRange** | :material-pencil:{ title="Writable" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.RunwayMeters](#ig_interfacerunwaymeters) Metres around the views that count for currentAirports |
| **airportCount** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [u32](#u32) Airports in the database |
| **source** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Where the data comes from, and its date |

**Methods**


:octicons-triangle-right-16: **getAirport** :material-truck-check:{ title="Confirmed" } [ig_interface.MaybeAirport](#ig_interfacemaybeairport)

:   An airport by its ICAO, local or IATA code (upper or lower case); not set if there is none

    Returns: [ig_interface.MaybeAirport](#ig_interfacemaybeairport)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | code | [string](#string) |  |


:octicons-triangle-right-16: **findAirports** :material-truck-check:{ title="Confirmed" } [ig_interface.AirportSummaryList](#ig_interfaceairportsummarylist)

:   The airports around a point

    Returns: [ig_interface.AirportSummaryList](#ig_interfaceairportsummarylist)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | query | [ig_interface.AirportQuery](#ig_interfaceairportquery) |  |


:octicons-triangle-right-16: **getTakeOffStart** :material-truck-check:{ title="Confirmed" } [ig_interface.MaybeAirportStart](#ig_interfacemaybeairportstart)

:   Where an aircraft stands before the take-off: on the middle line of a runway, so many metres after its start. runway: a direction such as \\"09\\"; empty: the longest runway

    Returns: [ig_interface.MaybeAirportStart](#ig_interfacemaybeairportstart)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | airport | [string](#string) |  |
    | runway | [string](#string) |  |
    | metersFromStart | [ig_interface.RunwayMeters](#ig_interfacerunwaymeters) |  |


:octicons-triangle-right-16: **getApproachStart** :material-truck-check:{ title="Confirmed" } [ig_interface.MaybeAirportStart](#ig_interfacemaybeairportstart)

:   Where an aircraft is on its final approach: in line with the runway, this far before the place where one may land, on a glide path of this angle (degrees, usually 3) that ends there. The pitch is that of the path, so negative

    Returns: [ig_interface.MaybeAirportStart](#ig_interfacemaybeairportstart)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | airport | [string](#string) |  |
    | runway | [string](#string) |  |
    | distance | [ig_interface.RunwayMeters](#ig_interfacerunwaymeters) |  |
    | glideAngle | [ig_interface.GlideAngleDeg](#ig_interfaceglideangledeg) |  |

### ig_interface.CelestialSphere

Time of the simulation, which places the sun, moon and stars. Published by the host on a bus that Iris queries (ig.env). Iris' clock runs on by itself between two updates, so one a second is enough

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **currentTime** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [sen.TimeStamp](#sentimestamp) Simulation time (UTC) |
| **frozen** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [bool](#bool) The simulation time is stopped |

### ig_interface.CollisionDetectionRequest

Collision detection for an entity, or for a place on the Earth: its segments and volumes, tested every frame of the IG. Published by the host on a bus the IG queries (Iris: IrisControl.currentQueries). The IG answers it in a CollisionDetectionResponse \\"\<request\>\_response\\" on RequestManager.requestsResponsesBus. The host may change it at any time; removing it removes its segments, its volumes and the response. Movement between two frames is tested too, so that something fast does not jump over something thin

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **owner** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.RequestPosition](#ig_interfacerequestposition) What the segments and volumes are fixed to: an entity (its axes, from the point given), whose own model and volumes they never hit, or a place on the Earth with its orientation |
| **enabled** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [bool](#bool) CIGI's Collision Detection Enable. Off: the segments are not tested and nothing is reported; the volumes still count for the requests of others |
| **segments** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.CollisionSegmentList](#ig_interfacecollisionsegmentlist) Lines that collide with surfaces |
| **volumes** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.CollisionVolumeList](#ig_interfacecollisionvolumelist) Spaces that collide with the volumes of other owners |
| **reporting** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.CollisionReporting](#ig_interfacecollisionreporting) When the events are sent |

### ig_interface.CollisionDetectionResponse

Answer to a CollisionDetectionRequest, published by the IG on RequestManager.requestsResponsesBus as \\"\<request\>\_response\\". Two volumes that touch are reported in both requests, in each one that is enabled

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **requestName** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Sen object name of the request |
| **ownerFound** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [bool](#bool) The owner is there; false: no such entity (yet), or it has no position or is not shown, and nothing is tested |
| **segmentCollisions** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.SegmentCollisionList](#ig_interfacesegmentcollisionlist) The segments that touch something now |
| **volumeCollisions** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.VolumeCollisionList](#ig_interfacevolumecollisionlist) The volumes that touch another one now |
**Events**

:octicons-triangle-right-16: **segmentCollision** :material-truck-check:{ title="Confirmed" }

:   A segment touches a surface, or no longer does

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | collision | [ig_interface.SegmentCollision](#ig_interfacesegmentcollision) |  |

:octicons-triangle-right-16: **volumeCollision** :material-truck-check:{ title="Confirmed" }

:   A volume touches another one, or no longer does

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | collision | [ig_interface.VolumeCollision](#ig_interfacevolumecollision) |  |

### ig_interface.BaseLineOfSightRequest

Persistent line of sight request, published by the host on a bus the IG queries (Iris: IrisControl.currentQueries). The IG answers it in a LineOfSightResponse \\"\<request\>\_response\\" on RequestManager.requestsResponsesBus, every updatePeriod frames; the host may change the request at any time. Base class: publish a LineOfSightSegmentRequest or a LineOfSightVectorRequest

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **source** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.RequestPosition](#ig_interfacerequestposition) Where the line of sight starts |
| **updatePeriod** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.RequestUpdatePeriod](#ig_interfacerequestupdateperiod) Period of the answers (frames of the IG) |
| **materialMask** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.MaterialMask](#ig_interfacematerialmask) What the line of sight hits |
| **responseCoordinateSystem** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.CoordinateSystemType](#ig_interfacecoordinatesystemtype) Coordinate system of the points hit in the answers |
| **extended** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [bool](#bool) The answers also carry the colour, opacity, normal and material of the surfaces hit |
| **heightReference** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.HeightReference](#ig_interfaceheightreference) What the heights of the points given on the Earth are counted from (the points hit: always the ellipsoid, with heightMeanSeaLevel beside it) |
| **allSurfaces** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [bool](#bool) Answer every surface along the line, nearest first, not only up to the first that blocks it (at most 100) |
| **minimumOpacity** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.Opacity](#ig_interfaceopacity) Surfaces less opaque than this do not count (0: all count) |

### ig_interface.LineOfSightVectorRequest

Parent: [ig_interface.BaseLineOfSightRequest](#ig_interfacebaselineofsightrequest)

Line of sight along a direction from the source

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **azimuth** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.AzimuthDeg](#ig_interfaceazimuthdeg) Azimuth of the direction (degrees, positive right): from true north for a geodetic source, from the entity's forward axis for an entity source |
| **elevation** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.ElevationDeg](#ig_interfaceelevationdeg) Elevation of the direction (degrees, positive up): from the local horizon for a geodetic source, from the entity's horizontal plane for an entity source |
| **minRange** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.RangeM](#ig_interfacerangem) Distance from the source where hits start to count (metres) |
| **maxRange** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.RangeM](#ig_interfacerangem) Distance from the source where the line of sight ends (metres, \>= minRange) |

### ig_interface.LineOfSightSegmentRequest

Parent: [ig_interface.BaseLineOfSightRequest](#ig_interfacebaselineofsightrequest)

Line of sight between two points

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **destination** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.RequestPosition](#ig_interfacerequestposition) Where the line of sight ends |
| **hitDestinationEntity** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [bool](#bool) The entity the destination belongs to can block the line too |

### ig_interface.LineOfSightResponse

Answers to a persistent line of sight request, published by the IG on RequestManager.requestsResponsesBus as \\"\<request\>\_response\\"

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **requestName** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Sen object name of the request |
| **latestResponse** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.LineOfSightResponseList](#ig_interfacelineofsightresponselist) Latest answer: the points hit |
| **answered** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.AnswerFrame](#ig_interfaceanswerframe) The frame it was made in |
**Events**

:octicons-triangle-right-16: **newResponse** :material-email-fast-outline:{ title="Best Effort" }

:   A new answer: the points hit

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | value | [ig_interface.LineOfSightResponseList](#ig_interfacelineofsightresponselist) |  |

### ig_interface.HostFrame

Number of the host's frame, published by the host (one object) on a bus the IG queries (Iris: IrisControl.currentQueries). The host counts it up in every frame and commits it together with the entities it moves in that frame. The IG gives it back in its answers to persistent HAT / HOT and line of sight requests (AnswerFrame.hostFrame), so that the host knows for which positions an answer holds

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **frame** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [u32](#u32) Number of the host's frame |

### ig_interface.RequestManager

Answers the host's terrain queries. Published by the IG as \\"request\_manager\\" on its publish bus (Iris: the publishBus of sen\_configuration.yaml). One-off queries are its functions; persistent ones are objects the host publishes (PersistentHatHotRequest, LineOfSightSegmentRequest, LineOfSightVectorRequest, CollisionDetectionRequest), answered by response objects the IG publishes on requestsResponsesBus

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **requestsResponsesBus** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Bus where the IG publishes the responses to the persistent requests (\\"\<request\>\_response\\") |

**Methods**


:octicons-triangle-right-16: **requestHatHot** :material-truck-check:{ title="Confirmed" } [ig_interface.HatHotResponseBody](#ig_interfacehathotresponsebody)

:   HAT / HOT at a point on the Earth or of an entity, answered once from the terrain loaded now

    Returns: [ig_interface.HatHotResponseBody](#ig_interfacehathotresponsebody)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | request | [ig_interface.HatHotRequest](#ig_interfacehathotrequest) |  |


:octicons-triangle-right-16: **requestSegmentLineOfSight** :material-truck-check:{ title="Confirmed" } [ig_interface.LineOfSightResponseList](#ig_interfacelineofsightresponselist)

:   Line of sight between two points, answered once

    Returns: [ig_interface.LineOfSightResponseList](#ig_interfacelineofsightresponselist)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | source | [ig_interface.RequestPosition](#ig_interfacerequestposition) |  |
    | destination | [ig_interface.RequestPosition](#ig_interfacerequestposition) |  |
    | materialMask | [ig_interface.MaterialMask](#ig_interfacematerialmask) |  |
    | responseCoordinateSystem | [ig_interface.CoordinateSystemType](#ig_interfacecoordinatesystemtype) |  |


:octicons-triangle-right-16: **requestVectorLineOfSight** :material-truck-check:{ title="Confirmed" } [ig_interface.LineOfSightResponseList](#ig_interfacelineofsightresponselist)

:   Line of sight along a direction from a point, answered once (see LineOfSightVectorRequest for the angles and ranges)

    Returns: [ig_interface.LineOfSightResponseList](#ig_interfacelineofsightresponselist)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | source | [ig_interface.RequestPosition](#ig_interfacerequestposition) |  |
    | azimuth | [ig_interface.AzimuthDeg](#ig_interfaceazimuthdeg) |  |
    | elevation | [ig_interface.ElevationDeg](#ig_interfaceelevationdeg) |  |
    | minRange | [ig_interface.RangeM](#ig_interfacerangem) |  |
    | maxRange | [ig_interface.RangeM](#ig_interfacerangem) |  |
    | materialMask | [ig_interface.MaterialMask](#ig_interfacematerialmask) |  |
    | responseCoordinateSystem | [ig_interface.CoordinateSystemType](#ig_interfacecoordinatesystemtype) |  |


:octicons-triangle-right-16: **requestSegmentLineOfSightWith** :material-truck-check:{ title="Confirmed" } [ig_interface.LineOfSightResponseList](#ig_interfacelineofsightresponselist)

:   The same two with everything a persistent request can ask for

    Returns: [ig_interface.LineOfSightResponseList](#ig_interfacelineofsightresponselist)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | source | [ig_interface.RequestPosition](#ig_interfacerequestposition) |  |
    | destination | [ig_interface.RequestPosition](#ig_interfacerequestposition) |  |
    | options | [ig_interface.LineOfSightOptions](#ig_interfacelineofsightoptions) |  |


:octicons-triangle-right-16: **requestVectorLineOfSightWith** :material-truck-check:{ title="Confirmed" } [ig_interface.LineOfSightResponseList](#ig_interfacelineofsightresponselist)

:

    Returns: [ig_interface.LineOfSightResponseList](#ig_interfacelineofsightresponselist)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | source | [ig_interface.RequestPosition](#ig_interfacerequestposition) |  |
    | azimuth | [ig_interface.AzimuthDeg](#ig_interfaceazimuthdeg) |  |
    | elevation | [ig_interface.ElevationDeg](#ig_interfaceelevationdeg) |  |
    | minRange | [ig_interface.RangeM](#ig_interfacerangem) |  |
    | maxRange | [ig_interface.RangeM](#ig_interfacerangem) |  |
    | options | [ig_interface.LineOfSightOptions](#ig_interfacelineofsightoptions) |  |


:octicons-triangle-right-16: **requestGeoidHeight** :material-truck-check:{ title="Confirmed" } [ig_interface.Metersf64](#ig_interfacemetersf64)

:   How far mean sea level is above the WGS84 ellipsoid at a place (metres; negative: under it). Height above mean sea level = height above the ellipsoid - this

    Returns: [ig_interface.Metersf64](#ig_interfacemetersf64)

    | Argument  | Type | Description |
    | :-------- | :--- | :---------- |
    | lat | [ig_interface.LatitudeDeg](#ig_interfacelatitudedeg) |  |
    | lon | [ig_interface.LongitudeDeg](#ig_interfacelongitudedeg) |  |

### ig_interface.PersistentHatHotRequest

Persistent HAT / HOT request, published by the host on a bus Iris queries (IrisControl.currentQueries; ig.env by default). The IG answers it in a response object \\"\<request\>\_response\\" on RequestManager.requestsResponsesBus: a GeodeticHatHotResponse, an EntityHatHotResponse or, for an entity request with model points (its modelPoints, or for an extended request the IG's own), an EntityHatHotExtendedResponse, updated every updatePeriod frames. The host may change the request at any time: the IG answers the new one (and publishes the response again when its class or the model points change). Removing the request removes its response

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **request** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.HatHotRequest](#ig_interfacehathotrequest) The point and what to answer |
| **updatePeriod** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.RequestUpdatePeriod](#ig_interfacerequestupdateperiod) Period of the answers (frames of the IG) |

### ig_interface.GeodeticHatHotResponse

Answer to a persistent HAT / HOT request at a point on the Earth, published by the IG on RequestManager.requestsResponsesBus as \\"\<request\>\_response\\"

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **requestName** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Sen object name of the PersistentHatHotRequest |
| **request** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.GeodeticHatHotRequest](#ig_interfacegeodetichathotrequest) The request answered |
| **response** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.HatHotResponseBody](#ig_interfacehathotresponsebody) Latest answer |
| **answered** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.AnswerFrame](#ig_interfaceanswerframe) The frame it was made in |

### ig_interface.EntityHatHotResponse

Answer to a persistent HAT / HOT request at a point of an entity, published by the IG on RequestManager.requestsResponsesBus as \\"\<request\>\_response\\"

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **requestName** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [string](#string) Sen object name of the PersistentHatHotRequest |
| **request** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-truck-check:{ title="Confirmed" } [ig_interface.EntityHatHotRequest](#ig_interfaceentityhathotrequest) The request answered |
| **response** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.HatHotResponseBody](#ig_interfacehathotresponsebody) Latest answer |
| **answered** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.AnswerFrame](#ig_interfaceanswerframe) The frame it was made in |

### ig_interface.EntityHatHotExtendedResponse

Parent: [ig_interface.EntityHatHotResponse](#ig_interfaceentityhathotresponse)

Answer to a persistent HAT / HOT request at a point of an entity with model points: also answers each of them. The points are the EntityHatHotRequest's modelPoints; when it gives none, for an extended request, the IG's own (Iris takes them from its configuration by entity class; none if the class has none)

**Properties**

| Name      | Description |
| :-------- | :---------- |
| **contactPointsDef** | :material-pencil-lock:{ title="Read Only" }:material-anvil:{ title="Static" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.HatHotModelPointList](#ig_interfacehathotmodelpointlist) The entity's model points |
| **contactPointsVal** | :material-pencil-lock:{ title="Read Only" }:material-clock-fast:{ title="Dynamic" }:material-email-fast-outline:{ title="Best Effort" } [ig_interface.HatHotResponseBodyList](#ig_interfacehathotresponsebodylist) Latest answer at each model point, in the order of contactPointsDef |



## Data Types

### Structures

### iris.BuildingInfo

A building of the tileset

| Field     | Description |
| :-------- | :---------- |
| **ref** | [string](#string) Key of the building in the tileset, e.g. \\"w118189874\\" (OpenStreetMap way) or \\"r1629989\\" (relation) |
| **district** | [string](#string) Detailed district of the tileset it belongs to |
| **name** | [string](#string) Name; empty when it has none on the map |
| **use** | [string](#string) Use, as in the source data (e.g. \\"1\_residential\\"); empty when not known |
| **position** | [iris.GeodeticPosition](#irisgeodeticposition) Centre of its outline, at the height of the ground (WGS84 ellipsoid) |
| **height** | [iris.DistanceM](#irisdistancem) Height from the ground to the highest roof when intact (metres) |
| **levels** | [u32](#u32) Floors above the ground (0 = not known) |
| **yearBuilt** | [u32](#u32) Year it was built (0 = not known) |
| **state** | [iris.BuildingState](#irisbuildingstate) How it stands now |
| **availableStates** | [iris.BuildingStates](#irisbuildingstates) States it can be shown in; only intact when the tileset has no others |

### iris.ChangedBuilding

A building that is not intact

| Field     | Description |
| :-------- | :---------- |
| **ref** | [string](#string) Key of the building |
| **state** | [iris.BuildingState](#irisbuildingstate) How it stands now |

### iris.CartesianPosition

Position in the Entity Coordinate System (body axes of an entity, origin at its reference point)

| Field     | Description |
| :-------- | :---------- |
| **x** | [iris.MetersF64](#irismetersf64) Forward of the entity's origin (metres) |
| **y** | [iris.MetersF64](#irismetersf64) Right of the entity's origin (metres) |
| **z** | [iris.MetersF64](#irismetersf64) Above the entity's origin (metres) |

### iris.GeodeticPosition

Position on the Earth (WGS84)

| Field     | Description |
| :-------- | :---------- |
| **lat** | [iris.LatitudeDeg](#irislatitudedeg) Latitude (degrees, positive north) |
| **lon** | [iris.LongitudeDeg](#irislongitudedeg) Longitude (degrees, positive east) |
| **alt** | [iris.MetersF64](#irismetersf64) Height above the WGS84 ellipsoid (metres) |

### iris.Orientation

Attitude as yaw, then pitch, then roll (intrinsic Z-Y-X rotations) from a reference frame

| Field     | Description |
| :-------- | :---------- |
| **yaw** | [iris.YawDeg](#irisyawdeg) Turn about the down axis (degrees, positive right) |
| **pitch** | [iris.PitchDeg](#irispitchdeg) Turn about the new right axis (degrees, positive nose up) |
| **roll** | [iris.RollDeg](#irisrolldeg) Turn about the new forward axis (degrees, positive right side down) |

### iris.Situation

Position and orientation in the Entity Coordinate System

| Field     | Description |
| :-------- | :---------- |
| **position** | [iris.CartesianPosition](#iriscartesianposition) Position relative to the entity's origin |
| **orientation** | [iris.Orientation](#irisorientation) Orientation relative to the entity's axes (0, 0, 0: looking forward, level) |

### iris.ScreenSize

Size of a rectangle on the screen

| Field     | Description |
| :-------- | :---------- |
| **width** | [iris.PixelLength](#irispixellength) Width (pixels) |
| **height** | [iris.PixelLength](#irispixellength) Height (pixels) |

### iris.ScreenPosition

Position of a rectangle's top left corner on the screen

| Field     | Description |
| :-------- | :---------- |
| **x** | [iris.PixelPosition](#irispixelposition) From the left edge (pixels) |
| **y** | [iris.PixelPosition](#irispixelposition) From the top edge (pixels) |

### iris.Viewport

A rectangle of Iris' window that shows one view

| Field     | Description |
| :-------- | :---------- |
| **camera** | [string](#string) Sen name of the view shown (one of IrisControl.availableCameras) |
| **position** | [iris.ScreenPosition](#irisscreenposition) Top left corner of the viewport in the window (pixels) |
| **size** | [iris.ScreenSize](#irisscreensize) Size of the viewport (pixels) |

### iris.LightGroupLevel

Brightness of a group of lights

| Field     | Description |
| :-------- | :---------- |
| **group** | [string](#string) Path of the group, or the start of one: \\"airport/SVQ/09-27/papi\\", \\"airport/SVQ\\", \\"obstruction\\", \\"district/madrid\_latina\\", \\"city/street\_lamps\\", \\"city/windows\\" |
| **level** | [iris.Fraction](#irisfraction) Brightness (0 off .. 1 as in the tileset) |

### iris.LightArea

A circle on the ground whose city lights (street lamps, lanterns, windows and rooms) have a brightness of their own

| Field     | Description |
| :-------- | :---------- |
| **name** | [string](#string) Name of the area, chosen by the host |
| **latitude** | [iris.LatitudeDeg](#irislatitudedeg) Latitude of the centre (degrees, positive north) |
| **longitude** | [iris.LongitudeDeg](#irislongitudedeg) Longitude of the centre (degrees, positive east) |
| **radius** | [iris.DistanceM](#irisdistancem) Radius on the ground (metres) |
| **level** | [iris.Fraction](#irisfraction) Brightness (0 off .. 1 as in the tileset) |

### iris.ResolutionConfiguration

Window settings

| Field     | Description |
| :-------- | :---------- |
| **screenMode** | [iris.ScreenMode](#irisscreenmode) How the window covers the screen |
| **resolution** | [iris.ScreenSize](#irisscreensize) Size of the window (pixels; windowed mode only) |

### iris.SuperResolutionConfiguration

Upscaling settings

| Field     | Description |
| :-------- | :---------- |
| **method** | [iris.SuperResolutionValue](#irissuperresolutionvalue) Upscaling method |
| **screenPercentage** | [iris.ScreenPercentage](#irisscreenpercentage) 3D rendering resolution, percent of the window's (100 = native) |
| **optimalScreenPercentage** | [bool](#bool) Use the method's own best resolution instead of screenPercentage |

### iris.ScalabilityConfiguration

Quality of each rendering feature

| Field     | Description |
| :-------- | :---------- |
| **overallQuality** | [iris.ScalabilityValue](#irisscalabilityvalue) Quality of everything at once |
| **viewDistanceQuality** | [iris.ScalabilityValue](#irisscalabilityvalue) Detail of distant terrain |
| **antiAliasingQuality** | [iris.ScalabilityValue](#irisscalabilityvalue) Anti-aliasing |
| **postProcessingQuality** | [iris.ScalabilityValue](#irisscalabilityvalue) Post-processing (ambient occlusion) |
| **shadowQuality** | [iris.ScalabilityValue](#irisscalabilityvalue) Shadows |
| **globalIlluminationQuality** | [iris.ScalabilityValue](#irisscalabilityvalue) Indirect lighting |
| **reflectionQuality** | [iris.ScalabilityValue](#irisscalabilityvalue) Reflections |
| **textureQuality** | [iris.ScalabilityValue](#irisscalabilityvalue) Texture filtering |
| **visualEffectQuality** | [iris.ScalabilityValue](#irisscalabilityvalue) Visual effects |
| **foliageQuality** | [iris.ScalabilityValue](#irisscalabilityvalue) Vegetation |
| **shadingQuality** | [iris.ScalabilityValue](#irisscalabilityvalue) Shading |

### iris.GeneralConfiguration

General settings

| Field     | Description |
| :-------- | :---------- |
| **timeDilation** | [iris.TimeScale](#iristimescale) Speed of Iris' simulation time: effects, animations (1 = real time, 0 = frozen) |
| **maxFPS** | [u16](#u16) Frame rate cap (frames per second; 0 = none) |
| **outputHDR** | [bool](#bool) High dynamic range output to the display |
| **vsync** | [bool](#bool) Vertical synchronisation with the display |

### iris.GlobalConfiguration

Iris' rendering and window settings

| Field     | Description |
| :-------- | :---------- |
| **general** | [iris.GeneralConfiguration](#irisgeneralconfiguration) General settings |
| **scalability** | [iris.ScalabilityConfiguration](#irisscalabilityconfiguration) Quality settings |
| **resolution** | [iris.ResolutionConfiguration](#irisresolutionconfiguration) Window settings |
| **superResolution** | [iris.SuperResolutionConfiguration](#irissuperresolutionconfiguration) Upscaling settings |

### iris.DeadReckoningConfiguration

How Iris moves the entities between updates: extrapolation (dead reckoning) and smoothing of the corrections

| Field     | Description |
| :-------- | :---------- |
| **smoothing** | [bool](#bool) Smooth the corrections of each update instead of jumping to them (removes the noise of the input data) |
| **maxDistance** | [iris.DistanceM](#irisdistancem) Corrections longer than this jump instead of being smoothed (metres) |
| **maxDeltaTimeMilliseconds** | [iris.MillisecondsU64](#irismillisecondsu64) Updates further apart than this jump instead of being smoothed (ms) |
| **smoothingIntervalMilliseconds** | [iris.MillisecondsU64](#irismillisecondsu64) Longest step of the smoothing solution, which keeps it stable (ms) |
| **positionConvergenceTimeMilliseconds** | [iris.MillisecondsU64](#irismillisecondsu64) Time the smoothed position takes to reach the updated one (ms) |
| **positionDamping** | [iris.Damping](#irisdamping) Damping of the smoothed position |
| **orientationConvergenceTimeMilliseconds** | [iris.MillisecondsU64](#irismillisecondsu64) Time the smoothed orientation takes to reach the updated one (ms) |
| **orientationDamping** | [iris.Damping](#irisdamping) Damping of the smoothed orientation |
| **useCommitTimeAsOrigin** | [bool](#bool) Extrapolate from the instant the producer committed the data, not from when Iris read it: an uneven network then does not show. The producer's clock need not be Iris': Iris measures the difference (the fastest update counts as not delayed) |
| **algorithm** | [iris.SpatialAlgorithm](#irisspatialalgorithm) Algorithm for entities whose data carries none (a Situation); RPR entities use their Spatial's. Fields the algorithm does not use stay at zero |
| **maxUpdateAgeMilliseconds** | [iris.MillisecondsU64](#irismillisecondsu64) A moving entity whose producer says nothing about it for this long stays where it was then, and counts in IrisStatus.entities.stale (ms). 0: never, it moves on as its last update says |

### iris.EntityMapping

DIS entity types shown with one model of Iris

| Field     | Description |
| :-------- | :---------- |
| **disCodeList** | [iris.StringList](#irisstringlist) DIS entity types, \\"kind:domain:country:category:subcategory:specific:extra\\"; an entity not listed tries its type with the trailing fields zeroed, so zeros match a whole family |
| **model** | [string](#string) Name of the model: any name, the one of a model in the models folder (its folder or descriptor name, or the descriptor's name:) or of a built-in visual (\\"flare\\"). A name that matches nothing shows the entity's placeholder |

### iris.EntityListElement

An entity Iris shows

| Field     | Description |
| :-------- | :---------- |
| **entity** | [string](#string) Sen name of the entity |
| **usingExtension** | [bool](#bool) An EntityExtension for it reaches Iris |

### iris.ChannelInfo

One of the computers that show a scene together

| Field     | Description |
| :-------- | :---------- |
| **name** | [string](#string) Its name in the configuration (multiChannel) |
| **address** | [string](#string) Its address on the network; empty while absent |
| **state** | [iris.ChannelState](#irischannelstate) How far it is with the others |
| **waited** | [iris.Milliseconds](#irismilliseconds) How long the main computer waited for it, average over the last second (milliseconds): the slowest one sets the pace |
| **timesLate** | [u32](#u32) How often the others went on without it since Iris started |

### ig_interface.AnswerFrame

Which moment an answer belongs to

| Field     | Description |
| :-------- | :---------- |
| **igFrame** | [u32](#u32) Frame of the IG the answer was made in (counts up from the start, wraps around) |
| **hostFrame** | [ig_interface.MaybeFrameNumber](#ig_interfacemaybeframenumber) The host's frame (HostFrame.frame) that the IG had last received by then; not set: the host publishes no HostFrame |
| **time** | [sen.TimeStamp](#sentimestamp) Clock of the IG's computer (UTC) |

### ig_interface.Color

Colour of a pixel

| Field     | Description |
| :-------- | :---------- |
| **red** | [u8](#u8) Red (0 .. 255) |
| **green** | [u8](#u8) Green (0 .. 255) |
| **blue** | [u8](#u8) Blue (0 .. 255) |
| **alpha** | [u8](#u8) Opacity (0: transparent .. 255: opaque) |

### ig_interface.AzimAndElev

Direction of a surface normal

| Field     | Description |
| :-------- | :---------- |
| **azimuth** | [ig_interface.NormalAzimuthDeg](#ig_interfacenormalazimuthdeg) Azimuth from true north (degrees, clockwise, 0 .. 360) |
| **elevation** | [ig_interface.NormalElevationDeg](#ig_interfacenormalelevationdeg) Elevation above the local horizon (degrees; 90: flat ground) |

### ig_interface.CartesianPosition

Position in the Entity Coordinate System (body axes of an entity, origin at its reference point)

| Field     | Description |
| :-------- | :---------- |
| **x** | [ig_interface.Metersf64](#ig_interfacemetersf64) Forward of the entity's origin (metres) |
| **y** | [ig_interface.Metersf64](#ig_interfacemetersf64) Right of the entity's origin (metres) |
| **z** | [ig_interface.Metersf64](#ig_interfacemetersf64) Above the entity's origin (metres) |

### ig_interface.GeodeticPosition

Position on the Earth (WGS84)

| Field     | Description |
| :-------- | :---------- |
| **lat** | [ig_interface.LatitudeDeg](#ig_interfacelatitudedeg) Latitude (degrees, positive north) |
| **lon** | [ig_interface.LongitudeDeg](#ig_interfacelongitudedeg) Longitude (degrees, positive east) |
| **alt** | [ig_interface.Metersf64](#ig_interfacemetersf64) Height above the WGS84 ellipsoid (metres) |

### ig_interface.Orientation

Attitude as yaw, then pitch, then roll (intrinsic Z-Y-X rotations) from the local north-east-down frame

| Field     | Description |
| :-------- | :---------- |
| **yaw** | [ig_interface.YawDeg](#ig_interfaceyawdeg) Turn about the down axis (degrees, positive right; 0: north) |
| **pitch** | [ig_interface.PitchDeg](#ig_interfacepitchdeg) Turn about the new right axis (degrees, positive nose up) |
| **roll** | [ig_interface.RollDeg](#ig_interfacerolldeg) Turn about the new forward axis (degrees, positive right side down) |

### ig_interface.GeodeticSituation

Position on the Earth and orientation

| Field     | Description |
| :-------- | :---------- |
| **position** | [ig_interface.GeodeticPosition](#ig_interfacegeodeticposition) Position (WGS84) |
| **orientation** | [ig_interface.Orientation](#ig_interfaceorientation) Orientation in the local north-east-down frame |

### iris.GimbalConfiguration

The gimbal's mechanics, servo and tracker

| Field     | Description |
| :-------- | :---------- |
| **panContinuous** | [bool](#bool) Pan turns without limits (panMinDeg and panMaxDeg are ignored) |
| **panMinDeg** | [iris.GimbalAngleDeg](#irisgimbalangledeg) Pan limit to the left (degrees, about the mount's up axis, positive right) |
| **panMaxDeg** | [iris.GimbalAngleDeg](#irisgimbalangledeg) Pan limit to the right (degrees) |
| **tiltMinDeg** | [iris.GimbalAngleDeg](#irisgimbalangledeg) Lower tilt limit (degrees, positive up from the mount's forward axis) |
| **tiltMaxDeg** | [iris.GimbalAngleDeg](#irisgimbalangledeg) Upper tilt limit (degrees) |
| **panRateMaxDegS** | [iris.MaxDegreesPerSecond](#irismaxdegreespersecond) Fastest pan slew (degrees per second) |
| **tiltRateMaxDegS** | [iris.MaxDegreesPerSecond](#irismaxdegreespersecond) Fastest tilt slew (degrees per second) |
| **accelerationDegS2** | [iris.DegreesPerSecondSquared](#irisdegreespersecondsquared) Acceleration of both motors (degrees per second squared) |
| **bandwidthHz** | [iris.Hertz](#irishertz) Bandwidth of the position loop (Hz): how hard the servo closes on a demand once near it |
| **stabilized** | [bool](#bool) Inertially stabilised: the line of sight holds in space while the mount moves (else it moves with the mount) |
| **derotate** | [bool](#bool) Image derotation: the horizon stays level (else the image rolls with the gimbal's axes) |
| **jitterUrad** | [iris.Microradians](#irismicroradians) Line-of-sight jitter of a stabilised gimbal (microradians RMS) |
| **vibrationUrad** | [iris.Microradians](#irismicroradians) Line-of-sight jitter of an unstabilised gimbal, from the mount's vibration (microradians RMS) |
| **trackNoiseUrad** | [iris.Microradians](#irismicroradians) Measurement noise of the tracker (microradians RMS) |
| **trackLatencyS** | [iris.Seconds](#irisseconds) Latency of the tracker (seconds) |
| **trackLead** | [bool](#bool) The tracker predicts the target's motion over its latency |
| **coastS** | [iris.Seconds](#irisseconds) Time the tracker follows a lost target's predicted motion before it gives up (seconds) |
| **onTargetDeg** | [iris.AngleErrorDeg](#irisangleerrordeg) Pointing error under which the gimbal is on target (degrees) |
| **stowPanDeg** | [iris.GimbalAngleDeg](#irisgimbalangledeg) Pan of the stow position (degrees, relative to the mount) |
| **stowTiltDeg** | [iris.GimbalAngleDeg](#irisgimbalangledeg) Tilt of the stow position (degrees, relative to the mount) |

### iris.GimbalLookAt

Function lookAt: looks at a geodetic point and holds it (geo-lock)

| Field     | Description |
| :-------- | :---------- |
| **position** | [iris.GeodeticPosition](#irisgeodeticposition) The point looked at (WGS84) |

### iris.GimbalTrack

Function track: follows an entity, waiting for it while it is not there

| Field     | Description |
| :-------- | :---------- |
| **entity** | [string](#string) Entity to follow (its Sen object name, or its marking) |

### iris.GimbalLockPoint

Function lockPoint: holds the point of the terrain at the centre of the image when the function is given (and again whenever the joystick is released)

| Field     | Description |
| :-------- | :---------- |

### iris.GimbalAngles

Function angles: holds pan and tilt relative to the mount

| Field     | Description |
| :-------- | :---------- |
| **pan** | [iris.GimbalAngleDeg](#irisgimbalangledeg) Pan relative to the mount (degrees, positive right) |
| **tilt** | [iris.GimbalAngleDeg](#irisgimbalangledeg) Tilt relative to the mount (degrees, positive up) |

### iris.GimbalAzimuthElevation

Function azimuthElevation: holds a direction in space

| Field     | Description |
| :-------- | :---------- |
| **azimuth** | [iris.AzimuthDeg](#irisazimuthdeg) Azimuth from true north (degrees, positive east) |
| **elevation** | [iris.ElevationDeg](#iriselevationdeg) Elevation from the local horizon (degrees, positive up) |

### iris.GimbalRates

Function rates: slews at pan and tilt rates (clamped to the configuration's); 0, 0 holds the line of sight

| Field     | Description |
| :-------- | :---------- |
| **pan** | [iris.DegreesPerSecond](#irisdegreespersecond) Pan rate (degrees per second, positive right) |
| **tilt** | [iris.DegreesPerSecond](#irisdegreespersecond) Tilt rate (degrees per second, positive up) |

### iris.GimbalStow

Function stow: parks at the configuration's stow angles

| Field     | Description |
| :-------- | :---------- |

### iris.GimbalLookAtGround

Function lookAtGround: looks at the terrain at a latitude and longitude (its height taken from the terrain loaded there, else the ellipsoid) and holds it

| Field     | Description |
| :-------- | :---------- |
| **lat** | [iris.LatitudeDeg](#irislatitudedeg) Latitude of the point (degrees, positive north) |
| **lon** | [iris.LongitudeDeg](#irislongitudedeg) Longitude of the point (degrees, positive east) |

### iris.GimbalScan

Function scan: sector scan; the azimuth sweeps \`width\` around \`centerAzimuth\` at \`rate\`, in \`bars\` bars of elevation \`barSpacing\` apart, centred on \`elevation\`

| Field     | Description |
| :-------- | :---------- |
| **centerAzimuth** | [iris.AzimuthDeg](#irisazimuthdeg) Azimuth of the sector's centre, from true north (degrees, positive east) |
| **width** | [iris.SectorWidthDeg](#irissectorwidthdeg) Width of the sector in azimuth (degrees) |
| **elevation** | [iris.ElevationDeg](#iriselevationdeg) Elevation of the middle bar, from the local horizon (degrees, positive up) |
| **bars** | [u32](#u32) Number of bars of elevation (\>= 1) |
| **barSpacing** | [iris.DegreesF64](#irisdegreesf64) Elevation between two bars (degrees) |
| **rate** | [iris.MaxDegreesPerSecond](#irismaxdegreespersecond) Sweep rate (degrees per second, \> 0; clamped to the configuration's panRateMaxDegS) |

### iris.GimbalRelease

Function release: no demand; the gimbal stops driving and the camera points along the mount

| Field     | Description |
| :-------- | :---------- |

### iris.GimbalJoystick

Deflection of a joystick's two axes. While it is out of the centre (beyond 0.02) the gimbal slews at the deflection times the configuration's top rates, over whatever the function says; back in the centre, the function applies again (lockPoint then locks the point now at the centre).

| Field     | Description |
| :-------- | :---------- |
| **x** | [iris.JoystickAxis](#irisjoystickaxis) Pan axis: -1 full left .. 1 full right |
| **y** | [iris.JoystickAxis](#irisjoystickaxis) Tilt axis: -1 full down .. 1 full up |

### iris.GimbalStatus

Where the gimbal looks (published by Iris in ViewFeedback, ten times a second)

| Field     | Description |
| :-------- | :---------- |
| **mode** | [iris.GimbalMode](#irisgimbalmode) What the gimbal is doing |
| **trackState** | [iris.GimbalTrackState](#irisgimbaltrackstate) How the tracker sees the target (mode track) |
| **panDeg** | [iris.GimbalAngleDeg](#irisgimbalangledeg) Pan relative to the mount (degrees, positive right) |
| **tiltDeg** | [iris.GimbalAngleDeg](#irisgimbalangledeg) Tilt relative to the mount (degrees, positive up) |
| **panRateDegS** | [iris.DegreesPerSecond](#irisdegreespersecond) Pan rate (degrees per second, positive right) |
| **tiltRateDegS** | [iris.DegreesPerSecond](#irisdegreespersecond) Tilt rate (degrees per second, positive up) |
| **azimuthDeg** | [iris.AzimuthDeg](#irisazimuthdeg) Line of sight in the world: azimuth from true north (degrees, positive east) |
| **elevationDeg** | [iris.ElevationDeg](#iriselevationdeg) Line of sight in the world: elevation from the local horizon (degrees, positive up) |
| **errorDeg** | [iris.AngleErrorDeg](#irisangleerrordeg) Angle between the line of sight and where the gimbal is told to look (degrees; 0 when released) |
| **onTarget** | [bool](#bool) errorDeg is within the configuration's onTargetDeg |
| **atLimit** | [bool](#bool) An axis is held at its angle limit |
| **point** | [iris.MaybeGeodeticPosition](#irismaybegeodeticposition) Where the line of sight meets the terrain, or the tracked target; not set when it meets neither |
| **slantRangeM** | [iris.DistanceM](#irisdistancem) Distance from the camera to that point (metres; 0 when there is none) |

### iris.GimbalFeedback

What Iris makes of a GimbalView (published by Iris in ViewFeedback)

| Field     | Description |
| :-------- | :---------- |
| **profile** | [string](#string) Name of the profile the configuration starts from |
| **availableProfiles** | [iris.StringList](#irisstringlist) Names of the profiles the view's profile can name |
| **configuration** | [iris.GimbalConfiguration](#irisgimbalconfiguration) Mechanics, servo and tracker in use (the profile's, with the view's configuration over it) |
| **target** | [string](#string) Entity tracked (function track), as the host named it; empty otherwise |
| **error** | [string](#string) Why the function cannot be done now (no such entity, no terrain on the line of sight...); empty when it is being done |
| **status** | [iris.GimbalStatus](#irisgimbalstatus) Where the gimbal looks |

### iris.Clip

Near and far planes of a view's frustum: what is closer than near or further than far is not drawn

| Field     | Description |
| :-------- | :---------- |
| **near** | [iris.DistanceF32](#irisdistancef32) Distance from the camera to the near plane (metres, \> 0) |
| **far** | [iris.DistanceF32](#irisdistancef32) Distance from the camera to the far plane (metres, \> near) |

### iris.FoV

Field of view as the angle of each edge of the frustum from the view axis (left and bottom negative for a centred view). When right \<= left (or top \<= bottom) the values are read as half-angles of a centred view instead. The image is letterboxed to the frustum's aspect, so the four angles are exact.

| Field     | Description |
| :-------- | :---------- |
| **left** | [iris.FrustumAngleDeg](#irisfrustumangledeg) Angle of the left edge from the view axis (degrees, positive right) |
| **right** | [iris.FrustumAngleDeg](#irisfrustumangledeg) Angle of the right edge from the view axis (degrees, positive right) |
| **top** | [iris.FrustumAngleDeg](#irisfrustumangledeg) Angle of the top edge from the view axis (degrees, positive up) |
| **bottom** | [iris.FrustumAngleDeg](#irisfrustumangledeg) Angle of the bottom edge from the view axis (degrees, positive up) |

### iris.ViewGlass

The glass before a view. Rain wets it by itself, runs down, and is driven off by the airflow of a fast entity

| Field     | Description |
| :-------- | :---------- |
| **kind** | [iris.GlassKind](#irisglasskind) What it is |
| **wipers** | [iris.WiperMode](#iriswipermode) Wipers of a windscreen |
| **ice** | [iris.Fraction](#irisfraction) Ice grown in from the edges (0 = none, 1 = the whole glass) |
| **dirt** | [iris.Fraction](#irisfraction) Dust and specks (0 = clean) |

### iris.EoStages

The EO camera's pipeline stages, each one on or off

| Field     | Description |
| :-------- | :---------- |
| **geometry** | [bool](#bool) Field of view from the focal length (only while the view does not set its fov) |
| **exposure** | [bool](#bool) Exposure from the shutter, the gain and the aperture |
| **haze** | [bool](#bool) Haze from the visibility (the sensor's visibilityKm) |
| **turbulence** | [bool](#bool) Shimmer of the air (the sensor's turbulence) |
| **blur** | [bool](#bool) Diffraction and lens blur |
| **depthOfField** | [bool](#bool) Out of focus blur around the focus distance |
| **distortion** | [bool](#bool) Lens distortion |
| **vignetting** | [bool](#bool) Darker corners |
| **chromaticAberration** | [bool](#bool) Colour fringes |
| **veilingGlare** | [bool](#bool) Stray light over the image |
| **bloom** | [bool](#bool) Glow around bright light |
| **starburst** | [bool](#bool) Diffraction spikes of bright points |
| **ghosts** | [bool](#bool) Lens flare reflections |
| **blooming** | [bool](#bool) Charge spilling from saturated pixels |
| **smear** | [bool](#bool) Vertical smear of bright light |
| **spectral** | [bool](#bool) The sensor's spectral response |
| **bayer** | [bool](#bool) Colour filter mosaic and demosaicing |
| **noise** | [bool](#bool) Shot and read noise |
| **fixedPattern** | [bool](#bool) Fixed-pattern noise |
| **defects** | [bool](#bool) Dead and hot pixels |
| **agc** | [bool](#bool) Automatic gain control |
| **response** | [bool](#bool) Camera response curve |
| **quantization** | [bool](#bool) Digitisation |
| **sharpening** | [bool](#bool) Edge enhancement |
| **compression** | [bool](#bool) Video compression artefacts |
| **interlacing** | [bool](#bool) Interlaced video |
| **symbology** | [bool](#bool) Settings readout drawn over the image |
| **motionBlur** | [bool](#bool) Smear while the shutter is open and the camera turns |
| **analogue** | [bool](#bool) The analogue video line of old cameras (bandwidth, late lines, noise) |

### iris.EoStatus

What an EO camera does now (published by Iris in ViewFeedback, twice a second)

| Field     | Description |
| :-------- | :---------- |
| **gainDb** | [iris.Decibels](#irisdecibels) Gain in use, from the automatic gain control or the manual settings (decibels) |
| **exposureTimeS** | [iris.Seconds](#irisseconds) Exposure time in use (seconds) |
| **fNumber** | [iris.FNumber](#irisfnumber) Aperture in use, auto-iris included (f-number) |
| **horizontalFovDeg** | [iris.FieldOfViewDeg](#irisfieldofviewdeg) Horizontal field of view (degrees) |
| **verticalFovDeg** | [iris.FieldOfViewDeg](#irisfieldofviewdeg) Vertical field of view (degrees) |
| **sunVisibility** | [iris.Fraction](#irisfraction) Part of the sun's disk in the image (0: hidden or out of view, 1: all of it) |
| **meanLevel** | [iris.Fraction](#irisfraction) Mean video level the gain control measures (0: black, 1: white) |
| **focusDistanceM** | [iris.DistanceM](#irisdistancem) Distance in focus (metres) |
| **gpuMs** | [iris.Milliseconds](#irismilliseconds) GPU time of the EO pipeline per frame (milliseconds) |

### iris.ElectroOpticFeedback

What Iris makes of an ElectroOpticSensor on one view (published by Iris in ViewFeedback)

| Field     | Description |
| :-------- | :---------- |
| **focalLengthMinMm** | [iris.Millimeters](#irismillimeters) Shortest focal length of the lens (millimetres) |
| **focalLengthMaxMm** | [iris.Millimeters](#irismillimeters) Longest focal length of the lens (millimetres) |
| **status** | [iris.EoStatus](#iriseostatus) What the camera does now |

### iris.IrStages

The IR camera's pipeline stages, each one on or off

| Field     | Description |
| :-------- | :---------- |
| **atmosphere** | [bool](#bool) Transmission and path radiance of the air |
| **clouds** | [bool](#bool) Clouds in the band |
| **optics** | [bool](#bool) Blur of the optics and the detector |
| **lag** | [bool](#bool) Detector time constant (smear of moving scenes) |
| **noise** | [bool](#bool) Temporal noise (NETD) |
| **fixedPattern** | [bool](#bool) Fixed-pattern noise of the focal plane array |
| **drift** | [bool](#bool) Offset drift between corrections |
| **columnNoise** | [bool](#bool) Column noise of the read-out |
| **defects** | [bool](#bool) Dead pixels |
| **quantization** | [bool](#bool) Digitisation (ADC bits) |
| **agc** | [bool](#bool) Automatic gain control |
| **dde** | [bool](#bool) Digital detail enhancement |
| **symbology** | [bool](#bool) Settings readout drawn over the image |
| **nuc** | [bool](#bool) Shutter non-uniformity corrections (the image freezes for a moment) |
| **frameRate** | [bool](#bool) The sensor's frame rate (frames held between its frames) |
| **exchange** | [bool](#bool) Surfaces that walls, trees and vehicles shelter from the cold sky |
| **turbulence** | [bool](#bool) Shimmer and blur of turbulent air (the sensor's turbulence) |
| **motionBlur** | [bool](#bool) Smear while the detector integrates and the camera turns |
| **localContrast** | [bool](#bool) Every part of the picture has its own grey levels |
| **analogue** | [bool](#bool) The analogue video line of old cameras (bandwidth, late lines, noise, two fields) |
| **compression** | [bool](#bool) The video encoder of the camera's data link |

### iris.IrStatus

What an IR camera does now (published by Iris in ViewFeedback, twice a second)

| Field     | Description |
| :-------- | :---------- |
| **horizontalFovDeg** | [iris.FieldOfViewDeg](#irisfieldofviewdeg) Horizontal field of view (degrees) |
| **verticalFovDeg** | [iris.FieldOfViewDeg](#irisfieldofviewdeg) Vertical field of view (degrees) |
| **spanMinC** | [iris.Celsius](#iriscelsius) Scene temperature at the black end of the gain control's span (degrees Celsius) |
| **spanMaxC** | [iris.Celsius](#iriscelsius) Scene temperature at the white end of the gain control's span (degrees Celsius) |
| **airC** | [iris.Celsius](#iriscelsius) Air temperature of the thermal model (degrees Celsius) |
| **nuc** | [bool](#bool) A non-uniformity correction is under way (the image is frozen) |
| **nucCount** | [u32](#u32) Non-uniformity corrections done since the camera started |
| **gpuMs** | [iris.Milliseconds](#irismilliseconds) GPU time of the IR pipeline per frame (milliseconds) |

### iris.InfraredFeedback

What Iris makes of an InfraredSensor on one view (published by Iris in ViewFeedback)

| Field     | Description |
| :-------- | :---------- |
| **status** | [iris.IrStatus](#irisirstatus) What the camera does now |

### iris.PlaceInfo

What a point of the map is called. A text is empty where the tileset knows none

| Field     | Description |
| :-------- | :---------- |
| **description** | [string](#string) All of it in one line, e.g. \\"Calle de Toledo 82, 28005 Madrid (Imperial, Arganzuela)\\" |
| **place** | [string](#string) Name of the square, park or building that covers the point |
| **placeKind** | [iris.MaybePlaceKind](#irismaybeplacekind) What that place is; not set without a place |
| **street** | [string](#string) Nearest street, at most 100 m away |
| **streetDistance** | [iris.DistanceM](#irisdistancem) Distance from the point to the middle of that street (metres) |
| **houseNumber** | [string](#string) Number of the nearest house in that street, at most 60 m away |
| **postcode** | [string](#string) Postcode of that house, or of the nearest one |
| **neighbourhood** | [string](#string) Neighbourhood, the smallest part of a town |
| **district** | [string](#string) District of the town |
| **town** | [string](#string) Town or village |
| **region** | [string](#string) Region |
| **country** | [string](#string) Country |

### iris.MemoryStatus

Use of one kind of memory

| Field     | Description |
| :-------- | :---------- |
| **available** | [iris.GigaBytes](#irisgigabytes) Free (gigabytes) |
| **used** | [iris.GigaBytes](#irisgigabytes) In use (gigabytes) |
| **peaked** | [iris.GigaBytes](#irisgigabytes) Highest use seen since Iris started (gigabytes) |
| **total** | [iris.GigaBytes](#irisgigabytes) Total (gigabytes, 0 when unknown) |

### iris.MemoryInfo

Memory of the machine and of Iris

| Field     | Description |
| :-------- | :---------- |
| **memoryPressureStatus** | [iris.MemoryPressureStatus](#irismemorypressurestatus) Pressure, from the fraction still free |
| **physicalMemory** | [iris.MemoryStatus](#irismemorystatus) Physical memory of the machine, from the operating system |
| **virtualMemory** | [iris.MemoryStatus](#irismemorystatus) Iris' memory (used, peaked) and what the system can still commit (available) |

### iris.GPUInfo

Graphics adapter

| Field     | Description |
| :-------- | :---------- |
| **brand** | [string](#string) Name of the adapter |
| **rhi** | [string](#string) Rendering driver (e.g. Vulkan, D3D12) |
| **dedicatedVRAM** | [iris.GigaBytes](#irisgigabytes) Video memory of the adapter (gigabytes, 0 when unknown) |
| **allocatedVRAM** | [iris.GigaBytes](#irisgigabytes) Video memory Iris has allocated (gigabytes) |

### iris.CPUInfo

Processor

| Field     | Description |
| :-------- | :---------- |
| **brand** | [string](#string) Name of the processor (empty when unknown) |
| **vendor** | [string](#string) Vendor of the processor (empty when unknown) |
| **modelId** | [u32](#u32) Model number (0 when unknown) |
| **microcodeRevision** | [u32](#u32) Microcode revision (0 when unknown) |
| **physicalCores** | [u32](#u32) Physical cores (0 when unknown) |
| **logicalCores** | [u32](#u32) Logical cores (hardware threads) |
| **usage** | [iris.Percentage](#irispercentage) Part of the last frame the main thread was busy (percent) |
| **usageRelative** | [iris.Percentage](#irispercentage) usage divided by logicalCores (percent) |

### iris.ThreadTime

Time each thread spent on the last frame

| Field     | Description |
| :-------- | :---------- |
| **game** | [iris.Milliseconds](#irismilliseconds) Main thread: scripts, physics, Sen (milliseconds) |
| **render** | [iris.Milliseconds](#irismilliseconds) Rendering, CPU side (milliseconds) |
| **rhi** | [iris.Milliseconds](#irismilliseconds) Render-thread setup of the GPU commands (milliseconds) |
| **gpu** | [iris.Milliseconds](#irismilliseconds) GPU (milliseconds) |

### iris.EngineInfo

Frame timing

| Field     | Description |
| :-------- | :---------- |
| **framesPerSecond** | [u16](#u16) Frames per second |
| **deltaTime** | [iris.Milliseconds](#irismilliseconds) Duration of the last frame (milliseconds) |
| **threadTime** | [iris.ThreadTime](#iristhreadtime) Time of each thread in the last frame |
| **targetFramesPerSecond** | [u16](#u16) Rate Iris holds: maxFPS, or the display's refresh rate with vsync, the lower of the two (0 = none) |
| **lateFrames** | [u64](#u64) Frames since Iris started that took longer than 1.5 target periods (a missed frame); 0 without a target |
| **longestFrameTime** | [iris.Milliseconds](#irismilliseconds) Longest frame since the previous status update (milliseconds) |

### iris.EntityInfo

The entities Iris shows and how their updates come

| Field     | Description |
| :-------- | :---------- |
| **shown** | [u32](#u32) Entities shown |
| **stale** | [u32](#u32) Moving entities whose producer has said nothing for DeadReckoningConfiguration.maxUpdateAgeMilliseconds: they stand still (0 while that is 0) |
| **updates** | [u64](#u64) Updates of position since Iris started |
| **meanUpdateDelay** | [iris.Milliseconds](#irismilliseconds) How much later than the fastest update the updates came, on average: the unevenness of the network and of the producer (milliseconds; 0 without useCommitTimeAsOrigin) |
| **maxUpdateDelay** | [iris.Milliseconds](#irismilliseconds) The most that one came later (milliseconds) |

### iris.RequestInfo

The standing requests of the host (heights above terrain, lines of sight) and how Iris keeps up with them

| Field     | Description |
| :-------- | :---------- |
| **standing** | [u32](#u32) Standing requests answered now |
| **late** | [u32](#u32) Those that were due in the last frame and wait for the next: more work than the time Iris gives them per frame |
| **lateFrames** | [u32](#u32) Frames that the longest waiting one is late now |
| **worstLateFrames** | [u32](#u32) The most that one was late since the previous status update |

### iris.VideoStreamStatus

What a stream does now

| Field     | Description |
| :-------- | :---------- |
| **running** | [bool](#bool) Encoding (false: stopped, or waiting to start) |
| **connected** | [bool](#bool) The other end is there (a listener: a client is connected; a caller: the server; a file: it is open) |
| **encoder** | [string](#string) FFmpeg encoder in use (e.g. h264\_nvenc) |
| **hardware** | [bool](#bool) The encoder runs on the GPU or a media engine |
| **width** | [u32](#u32) Width of the encoded picture (pixels) |
| **height** | [u32](#u32) Height of the encoded picture (pixels) |
| **fpsEncoded** | [iris.Hertz](#irishertz) Frames encoded per second, over the last second |
| **bitrateKbps** | [iris.KilobitsPerSecond](#iriskilobitspersecond) Bitrate over the last second (kilobits per second) |
| **droppedFrames** | [u64](#u64) Frames dropped since the stream started |
| **reconnects** | [u32](#u32) Reconnections since the stream started |
| **encodeMs** | [iris.Milliseconds](#irismilliseconds) Encode time per frame, on the stream's own thread (milliseconds) |
| **error** | [string](#string) The last error; empty if none |

### iris.LensClouds

Clouds in the lee of mountains, smooth like lenses. They stand still over the mountains around the camera while the wind (netn.Weather) blows through them

| Field     | Description |
| :-------- | :---------- |
| **base** | [iris.DistanceM](#irisdistancem) Height of their base above mean sea level (metres) |
| **thickness** | [iris.DistanceM](#irisdistancem) Thickness of the thickest ones (metres) |
| **amount** | [iris.Fraction](#irisfraction) How many there are (0 = none, 1 = over all the larger mountains) |

### iris.SeaFog

Fog that lies on the sea and reaches a little over the coast

| Field     | Description |
| :-------- | :---------- |
| **thickness** | [iris.DistanceM](#irisdistancem) Its height above the water (metres) |
| **amount** | [iris.Fraction](#irisfraction) How much of the sea it covers (0 = none, 1 = all) |

### iris.Wildfire

A wildfire, or the land that one burnt

| Field     | Description |
| :-------- | :---------- |
| **id** | [iris.WildfireId](#iriswildfireid) Its number |
| **state** | [iris.WildfireState](#iriswildfirestate) What there is to see of it |
| **position** | [iris.GeodeticPosition](#irisgeodeticposition) Where it started (burnt area: the middle), at the height of the ground (WGS84 ellipsoid) |
| **burntArea** | [iris.AreaM2](#irisaream2) Land burnt when the state last changed (square metres); getBurntArea() gives it now |

### ig_interface.RunwayDirection

One of the two directions of a runway. An aircraft that takes off or lands in this direction begins at its start

| Field     | Description |
| :-------- | :---------- |
| **name** | [string](#string) What is painted on it, such as \\"09\\" or \\"27R\\" |
| **start** | [ig_interface.GeodeticPosition](#ig_interfacegeodeticposition) Middle of the edge where the runway begins (WGS84; its height as Runway.measured says) |
| **heading** | [ig_interface.TrueHeadingDeg](#ig_interfacetrueheadingdeg) True heading of the runway in this direction (degrees, clockwise) |
| **displaced** | [ig_interface.RunwayMeters](#ig_interfacerunwaymeters) Metres from the start to where one may land (0: right at the start) |

### ig_interface.Runway

Runway of an airport

| Field     | Description |
| :-------- | :---------- |
| **first** | [ig_interface.RunwayDirection](#ig_interfacerunwaydirection) One direction, the one with the lower number |
| **second** | [ig_interface.RunwayDirection](#ig_interfacerunwaydirection) The opposite direction |
| **length** | [ig_interface.RunwayMeters](#ig_interfacerunwaymeters) From one start to the other (metres) |
| **width** | [ig_interface.RunwayMeters](#ig_interfacerunwaymeters) Width (metres; 0: not known) |
| **surface** | [string](#string) Its surface as published, such as \\"ASP\\" (asphalt), \\"CON\\" (concrete) or \\"GRS\\" (grass) |
| **paved** | [bool](#bool) The surface is asphalt or concrete |
| **lighted** | [bool](#bool) It has lights |
| **measured** | [bool](#bool) The heights are those of the terrain the IG shows, or showed there last; else they are the published ones |
| **profile** | [ig_interface.RunwayProfile](#ig_interfacerunwayprofile) Heights above the WGS84 ellipsoid (metres) along it; empty while not measured |

### ig_interface.AirportFrequency

Radio frequency of an airport

| Field     | Description |
| :-------- | :---------- |
| **name** | [string](#string) What it is for, such as \\"TWR\\", \\"GND\\" or \\"ATIS\\" |
| **megahertz** | [f64](#f64) Frequency (MHz) |

### ig_interface.Airport

Airport with its runways

| Field     | Description |
| :-------- | :---------- |
| **code** | [string](#string) ICAO code, such as \\"LEZL\\"; a local code where there is none |
| **iata** | [string](#string) IATA code, such as \\"SVQ\\"; empty if it has none |
| **name** | [string](#string) Name |
| **town** | [string](#string) Town it serves |
| **country** | [string](#string) ISO country code, such as \\"ES\\" |
| **size** | [ig_interface.AirportSize](#ig_interfaceairportsize) Size |
| **position** | [ig_interface.GeodeticPosition](#ig_interfacegeodeticposition) Reference point (WGS84) |
| **runways** | [ig_interface.RunwayList](#ig_interfacerunwaylist) Runways, the longest first |
| **frequencies** | [ig_interface.AirportFrequencyList](#ig_interfaceairportfrequencylist) Radio frequencies |

### ig_interface.AirportSummary

Airport in a list: what is needed to choose one

| Field     | Description |
| :-------- | :---------- |
| **code** | [string](#string) ICAO code, for AirportManager.getAirport |
| **name** | [string](#string) Name |
| **size** | [ig_interface.AirportSize](#ig_interfaceairportsize) Size |
| **position** | [ig_interface.GeodeticPosition](#ig_interfacegeodeticposition) Reference point (WGS84) |
| **longestRunway** | [ig_interface.RunwayMeters](#ig_interfacerunwaymeters) Length of its longest runway (metres) |
| **distance** | [ig_interface.RunwayMeters](#ig_interfacerunwaymeters) Metres from the point asked for (in AirportManager.currentAirports: from the nearest view) |
| **onTerrain** | [bool](#bool) The IG shows terrain below all its runways now, so that they are measured |

### ig_interface.AirportQuery

Which airports to look for

| Field     | Description |
| :-------- | :---------- |
| **center** | [ig_interface.GeodeticPosition](#ig_interfacegeodeticposition) Around this point (WGS84; its height does not matter) |
| **range** | [ig_interface.RunwayMeters](#ig_interfacerunwaymeters) Not farther away than this (metres) |
| **minimumRunway** | [ig_interface.RunwayMeters](#ig_interfacerunwaymeters) With a runway of at least this length (metres; 0: any) |
| **pavedOnly** | [bool](#bool) With such a runway of asphalt or concrete |
| **maximum** | [u16](#u16) At most so many (1 .. 64) |

### ig_interface.AirportStart

Where an aircraft starts: what a host needs for its initial conditions

| Field     | Description |
| :-------- | :---------- |
| **airport** | [string](#string) Code of the airport |
| **runway** | [string](#string) Direction of the runway, such as \\"09\\" |
| **situation** | [ig_interface.GeodeticSituation](#ig_interfacegeodeticsituation) Where, and which way it looks: along the runway, level (roll 0). On the runway the position is on its surface: add the height of the aircraft's reference point above its wheels |
| **runwayLeft** | [ig_interface.RunwayMeters](#ig_interfacerunwaymeters) Metres of runway ahead (for an approach: from where one may land to the end) |
| **measured** | [bool](#bool) The height comes from the terrain the IG shows; else from the published heights |

### ig_interface.CollisionSegment

Line fixed to its owner that collides with surfaces: the terrain and what stands on it, and the models of other entities (CIGI: Collision Detection Segment Definition). A probe out of a hull, a wing tip, a rotor blade, a wheel

| Field     | Description |
| :-------- | :---------- |
| **id** | [u16](#u16) Number of the segment in its request; of two with the same number the last one counts |
| **enabled** | [bool](#bool) Off: not tested |
| **start** | [ig_interface.CartesianPosition](#ig_interfacecartesianposition) One end, in the owner's axes (metres; x forward, y right, z up); distances count from here |
| **end** | [ig_interface.CartesianPosition](#ig_interfacecartesianposition) The other end, in the owner's axes |
| **materialMask** | [ig_interface.MaterialMask](#ig_interfacematerialmask) Kinds of things it collides with |
| **materials** | [ig_interface.MaterialList](#ig_interfacemateriallist) Only surfaces of these materials count; empty: every material |

### ig_interface.CollisionSphere

Sphere

| Field     | Description |
| :-------- | :---------- |
| **radius** | [ig_interface.RangeM](#ig_interfacerangem) Radius (metres) |

### ig_interface.CollisionCuboid

Box

| Field     | Description |
| :-------- | :---------- |
| **depth** | [ig_interface.RangeM](#ig_interfacerangem) Size along its x axis, forward (metres) |
| **width** | [ig_interface.RangeM](#ig_interfacerangem) Size along its y axis, right (metres) |
| **height** | [ig_interface.RangeM](#ig_interfacerangem) Size along its z axis, up (metres) |

### ig_interface.CollisionVolume

Space fixed to its owner that collides with the volumes of other owners, never with surfaces (CIGI: Collision Detection Volume Definition)

| Field     | Description |
| :-------- | :---------- |
| **id** | [u16](#u16) Number of the volume in its request; of two with the same number the last one counts |
| **enabled** | [bool](#bool) Off: not tested, neither as its owner's nor against the volumes of others |
| **centre** | [ig_interface.CartesianPosition](#ig_interfacecartesianposition) Its centre, in the owner's axes (metres; x forward, y right, z up) |
| **orientation** | [ig_interface.Orientation](#ig_interfaceorientation) How it is turned from the owner's axes: yaw (positive right), then pitch (nose up), then roll (right side down) |
| **shape** | [ig_interface.CollisionShape](#ig_interfacecollisionshape) Sphere or box, and its size |

### ig_interface.SegmentCollision

Collision of a segment with a surface: the one nearest to the segment's start (CIGI: Collision Detection Segment Notification)

| Field     | Description |
| :-------- | :---------- |
| **segmentId** | [u16](#u16) The segment |
| **phase** | [ig_interface.CollisionPhase](#ig_interfacecollisionphase) New, still there or over |
| **contactedEntity** | [ig_interface.MaybeEntityName](#ig_interfacemaybeentityname) Entity hit (its Sen object name); not set: the terrain or something on it |
| **material** | [ig_interface.Material](#ig_interfacematerial) Material of the surface hit |
| **distance** | [ig_interface.RangeM](#ig_interfacerangem) Distance from the segment's start to the point hit, along the segment (metres) |
| **position** | [ig_interface.GeodeticPosition](#ig_interfacegeodeticposition) The point hit (WGS84) |
| **normal** | [ig_interface.AzimAndElev](#ig_interfaceazimandelev) Normal of the surface hit |

### ig_interface.VolumeCollision

Collision of a volume with a volume of another owner (CIGI: Collision Detection Volume Notification)

| Field     | Description |
| :-------- | :---------- |
| **volumeId** | [u16](#u16) The volume |
| **phase** | [ig_interface.CollisionPhase](#ig_interfacecollisionphase) New, still there or over |
| **contactedEntity** | [ig_interface.MaybeEntityName](#ig_interfacemaybeentityname) Owner of the other volume (its Sen object name); not set: a place on the Earth |
| **contactedRequest** | [string](#string) Sen object name of the request that defines the other volume |
| **contactedVolumeId** | [u16](#u16) The other volume |

### ig_interface.LineOfSightEntityPosition

Point of an entity

| Field     | Description |
| :-------- | :---------- |
| **name** | [string](#string) Entity (its Sen object name) |
| **offset** | [ig_interface.CartesianPosition](#ig_interfacecartesianposition) The point, from the entity's reference point (metres; x forward, y right, z up) |

### ig_interface.MaterialMask

What a line of sight hits (true) or passes through (false)

| Field     | Description |
| :-------- | :---------- |
| **object** | [bool](#bool) Static objects |
| **building** | [bool](#bool) Buildings |
| **biomeTree** | [bool](#bool) Trees |
| **biomeBush** | [bool](#bool) Bushes |
| **solidGround** | [bool](#bool) Solid ground (terrain) |
| **water** | [bool](#bool) Water surfaces |
| **particle** | [bool](#bool) Particles (smoke, dust...) |
| **dynamicObject** | [bool](#bool) Moving objects (entities) |
| **streamedObject** | [bool](#bool) Objects streamed with the terrain |
| **softGround** | [bool](#bool) Soft ground (mud, snow...) |

### ig_interface.LineOfSight

One point where a line of sight hits something

| Field     | Description |
| :-------- | :---------- |
| **entityCollided** | [ig_interface.MaybeEntityName](#ig_interfacemaybeentityname) Entity hit (its Sen object name); not set: something else, or nothing |
| **visible** | [bool](#bool) Nothing blocks the line of sight (segment: the destination is visible from the source) |
| **intersection** | [ig_interface.MaybeIntersection](#ig_interfacemaybeintersection) Point hit, in the request's responseCoordinateSystem; not set: nothing hit |
| **range** | [ig_interface.MaybeRangeM](#ig_interfacemayberangem) Distance from the source to the point hit (metres); not set: nothing hit |
| **color** | [ig_interface.MaybeColor](#ig_interfacemaybecolor) Colour of the surface hit; set for extended requests |
| **normal** | [ig_interface.MaybeAzimAndElev](#ig_interfacemaybeazimandelev) Normal of the surface hit; set for extended requests |
| **material** | [ig_interface.MaybeMaterial](#ig_interfacemaybematerial) Material of the surface hit; set for extended requests |
| **heightMeanSeaLevel** | [ig_interface.MaybeMetersf64](#ig_interfacemaybemetersf64) Height of the point hit above mean sea level (metres); not set: nothing hit |
| **pointOnEntity** | [ig_interface.MaybeEntityPosition](#ig_interfacemaybeentityposition) Point hit in the axes of the entity hit; not set: no entity hit |
| **opacity** | [ig_interface.MaybeOpacity](#ig_interfacemaybeopacity) Opacity of the surface hit; set for extended requests |

### ig_interface.LineOfSightOptions

How a one-off line of sight is made: what a persistent request has as properties

| Field     | Description |
| :-------- | :---------- |
| **materialMask** | [ig_interface.MaterialMask](#ig_interfacematerialmask) What the line of sight hits |
| **responseCoordinateSystem** | [ig_interface.CoordinateSystemType](#ig_interfacecoordinatesystemtype) Coordinate system of the points hit in the answer |
| **extended** | [bool](#bool) The answer also carries the colour, opacity, normal and material of the surfaces hit |
| **heightReference** | [ig_interface.HeightReference](#ig_interfaceheightreference) What the heights of the points given on the Earth are counted from |
| **allSurfaces** | [bool](#bool) Answer every surface along the line, not only up to the first that blocks it |
| **minimumOpacity** | [ig_interface.Opacity](#ig_interfaceopacity) Surfaces less opaque than this do not count (0: all count) |
| **hitDestinationEntity** | [bool](#bool) The entity the destination belongs to can block the line too |

### ig_interface.BodyOffset

Point of an entity, from its reference point, in its body axes (x right, y forward, z up)

| Field     | Description |
| :-------- | :---------- |
| **x** | [ig_interface.Metersf64](#ig_interfacemetersf64) Right of the entity's reference point (metres) |
| **y** | [ig_interface.Metersf64](#ig_interfacemetersf64) Forward of the entity's reference point (metres) |
| **z** | [ig_interface.Metersf64](#ig_interfacemetersf64) Above the entity's reference point (metres) |

### ig_interface.GeodeticHatHotRequest

HAT / HOT request at a point on the Earth

| Field     | Description |
| :-------- | :---------- |
| **source** | [ig_interface.GeodeticPosition](#ig_interfacegeodeticposition) The point (WGS84); its height matters for the HAT only |
| **type** | [ig_interface.HatHotRequestType](#ig_interfacehathotrequesttype) What to answer |
| **heightReference** | [ig_interface.MaybeHeightReference](#ig_interfacemaybeheightreference) What the point's height is counted from; not set: the ellipsoid |

### ig_interface.HatHotModelPoint

Point of an entity's model, such as a wheel's contact point

| Field     | Description |
| :-------- | :---------- |
| **name** | [string](#string) Name of the point |
| **x** | [ig_interface.Metersf64](#ig_interfacemetersf64) Right of the entity's reference point (metres) |
| **y** | [ig_interface.Metersf64](#ig_interfacemetersf64) Forward of the entity's reference point (metres) |
| **z** | [ig_interface.Metersf64](#ig_interfacemetersf64) Above the entity's reference point (metres) |

### ig_interface.EntityHatHotRequest

HAT / HOT request at a point of an entity

| Field     | Description |
| :-------- | :---------- |
| **entityName** | [string](#string) Entity (its Sen object name, or its marking) |
| **offset** | [ig_interface.BodyOffset](#ig_interfacebodyoffset) The point, from the entity's reference point (metres; x right, y forward, z up) |
| **type** | [ig_interface.HatHotRequestType](#ig_interfacehathotrequesttype) What to answer |
| **modelPoints** | [ig_interface.MaybeHatHotModelPointList](#ig_interfacemaybehathotmodelpointlist) Points of the entity also answered, each with this type (persistent requests only; requestHatHot ignores them); not set: the IG's own for an extended request, else none |

### ig_interface.HatHotResponseBody

Answer to a HAT / HOT request, from the terrain loaded in the IG along the local vertical of the point (points far from the cameras may have no terrain loaded, or only coarse tiles)

| Field     | Description |
| :-------- | :---------- |
| **valid** | [bool](#bool) Terrain was found under the point (and the entity exists); else nothing else is set |
| **hat** | [ig_interface.MaybeMetersf64](#ig_interfacemaybemetersf64) Height of the point above the terrain (metres; negative: under it); set for hat and extended |
| **hot** | [ig_interface.MaybeMetersf64](#ig_interfacemaybemetersf64) Height of the terrain above the WGS84 ellipsoid (metres); set for hot and extended |
| **material** | [ig_interface.MaybeMaterial](#ig_interfacemaybematerial) Material of the terrain; set for extended |
| **normal** | [ig_interface.MaybeAzimAndElev](#ig_interfacemaybeazimandelev) Normal of the terrain; set for extended |
| **hotMeanSeaLevel** | [ig_interface.MaybeMetersf64](#ig_interfacemaybemetersf64) Height of the terrain above mean sea level (metres); set for hot and extended |



### Variants

### iris.GimbalFunction

What the gimbal is told to do. Not set by the host: angles 0, 0 (along the mount's axes)

| Type |
| :--- |
| [iris.GimbalAngles](#irisgimbalangles) Holds pan and tilt relative to the mount |
| [iris.GimbalAzimuthElevation](#irisgimbalazimuthelevation) Holds a direction in space |
| [iris.GimbalLookAt](#irisgimballookat) Looks at a geodetic point |
| [iris.GimbalTrack](#irisgimbaltrack) Follows an entity |
| [iris.GimbalLockPoint](#irisgimballockpoint) Holds the terrain point at the centre of the image |
| [iris.GimbalRates](#irisgimbalrates) Slews at set rates |
| [iris.GimbalStow](#irisgimbalstow) Parks at the stow angles |
| [iris.GimbalLookAtGround](#irisgimballookatground) Looks at the terrain at a latitude and longitude |
| [iris.GimbalScan](#irisgimbalscan) Sector scan |
| [iris.GimbalRelease](#irisgimbalrelease) No demand: points along the mount |

### ig_interface.CollisionShape

Shape of a collision volume

| Type |
| :--- |
| [ig_interface.CollisionSphere](#ig_interfacecollisionsphere) A sphere |
| [ig_interface.CollisionCuboid](#ig_interfacecollisioncuboid) A box |

### ig_interface.RequestPosition

Point of a line of sight: on the Earth or of an entity

| Type |
| :--- |
| [ig_interface.GeodeticSituation](#ig_interfacegeodeticsituation) On the Earth (only the position is used) |
| [ig_interface.LineOfSightEntityPosition](#ig_interfacelineofsightentityposition) Of an entity |

### ig_interface.HatHotRequest

HAT / HOT request at a point on the Earth or of an entity

| Type |
| :--- |
| [ig_interface.GeodeticHatHotRequest](#ig_interfacegeodetichathotrequest) At a point on the Earth |
| [ig_interface.EntityHatHotRequest](#ig_interfaceentityhathotrequest) At a point of an entity |



### Quantities

### iris.MetersF64

Quantities: lengths Coordinate or offset along an axis (metres, any sign)

Representation: f64

Unit:  m

### iris.DistanceF32

Distance (metres, \>= 0), single precision

Representation: f32

Unit:  m



Min value: 0.0

### iris.DistanceM

Distance (metres, \>= 0)

Representation: f64

Unit:  m



Min value: 0.0

### iris.Millimeters

Length of an optical element (millimetres, \>= 0)

Representation: f64

Unit:  mm



Min value: 0.0

### iris.Kilometers

Long distance (kilometres, \>= 0)

Representation: f64

Unit:  km



Min value: 0.0

### iris.Seconds

Quantities: times and frequencies Duration (seconds, \>= 0)

Representation: f64

Unit:  s



Min value: 0.0

### iris.Milliseconds

Duration (milliseconds, \>= 0)

Representation: f64

Unit:  ms



Min value: 0.0

### iris.MillisecondsU64

Duration (whole milliseconds)

Representation: u64

Unit:  ms

### iris.Hertz

Frequency or rate of events (hertz, \>= 0)

Representation: f64

Unit:  hz



Min value: 0.0

### iris.DegreesF64

Quantities: angles Angle (degrees, any value)

Representation: f64

Unit:  deg

### iris.RollDeg

Roll angle (degrees, positive right side down)

Representation: f64

Unit:  deg

Max value: 180.0

Min value: -180.0

### iris.PitchDeg

Pitch angle (degrees, positive nose up)

Representation: f64

Unit:  deg

Max value: 90.0

Min value: -90.0

### iris.YawDeg

Yaw angle (degrees, positive right)

Representation: f64

Unit:  deg

Max value: 180.0

Min value: -180.0

### iris.LatitudeDeg

Latitude (degrees, positive north)

Representation: f64

Unit:  deg

Max value: 90.0

Min value: -90.0

### iris.LongitudeDeg

Longitude (degrees, positive east)

Representation: f64

Unit:  deg

Max value: 180.0

Min value: -180.0

### iris.AzimuthDeg

Azimuth from true north (degrees, positive east)

Representation: f64

Unit:  deg

Max value: 180.0

Min value: -180.0

### iris.ElevationDeg

Elevation from the local horizon (degrees, positive up)

Representation: f64

Unit:  deg

Max value: 90.0

Min value: -90.0

### iris.FrustumAngleDeg

Angle of a frustum edge from the view axis (degrees)

Representation: f64

Unit:  deg

Max value: 90.0

Min value: -90.0

### iris.FieldOfViewDeg

Full angle of a field of view (degrees)

Representation: f64

Unit:  deg

Max value: 180.0

Min value: 0.0

### iris.AngleErrorDeg

Angle between two directions (degrees)

Representation: f64

Unit:  deg

Max value: 180.0

Min value: 0.0

### iris.DegreesPerSecond

Angular rate (degrees per second, signed)

Representation: f64

Unit:  deg_per_s

### iris.MaxDegreesPerSecond

Highest angular rate (degrees per second, \>= 0)

Representation: f64

Unit:  deg_per_s



Min value: 0.0

### iris.Celsius

Quantities: other Temperature (degrees Celsius)

Representation: f64

Unit:  degC



Min value: -273.15

### iris.Fraction

Ratio from 0 (none) to 1 (all)

Representation: f64

Unit:  none

Max value: 1.0

Min value: 0.0

### iris.Percentage

Percentage (100 = all)

Representation: f64

Unit:  none



Min value: 0.0

### iris.PixelLength

Quantities: the screen Length on the screen (pixels, \>= 1)

Representation: u16

Unit:  none

Max value: 65535.0

Min value: 1.0

### iris.PixelPosition

Position on the screen (pixels from the top left corner)

Representation: u16

Unit:  none

### iris.ScreenPercentage

Quantities: rendering 3D rendering resolution (percent of the window's; Iris clamps it to 25 .. 200)

Representation: f64

Unit:  none

Max value: 200.0

Min value: 0.0

### iris.TimeScale

Speed of time (1 = real time)

Representation: f64

Unit:  none



Min value: 0.0

### iris.Damping

Damping coefficient of a smoothing filter (\>= 0; higher settles with less overshoot)

Representation: f32

Unit:  none



Min value: 0.0

### ig_interface.Metersf64

Quantities: lengths Height, coordinate or offset (metres, any sign)

Representation: f64

Unit:  m

### ig_interface.RangeM

Distance along a line of sight (metres, \>= 0)

Representation: f64

Unit:  m



Min value: 0.0

### ig_interface.RollDeg

Quantities: angles Roll angle (degrees, positive right side down)

Representation: f64

Unit:  deg

Max value: 180.0

Min value: -180.0

### ig_interface.PitchDeg

Pitch angle (degrees, positive nose up)

Representation: f64

Unit:  deg

Max value: 90.0

Min value: -90.0

### ig_interface.YawDeg

Yaw angle (degrees, positive right)

Representation: f64

Unit:  deg

Max value: 180.0

Min value: -180.0

### ig_interface.LatitudeDeg

Latitude (degrees, positive north)

Representation: f64

Unit:  deg

Max value: 90.0

Min value: -90.0

### ig_interface.LongitudeDeg

Longitude (degrees, positive east)

Representation: f64

Unit:  deg

Max value: 180.0

Min value: -180.0

### ig_interface.AzimuthDeg

Azimuth of a direction (degrees, positive right / east)

Representation: f64

Unit:  deg

Max value: 180.0

Min value: -180.0

### ig_interface.ElevationDeg

Elevation of a direction (degrees, positive up)

Representation: f64

Unit:  deg

Max value: 90.0

Min value: -90.0

### ig_interface.NormalAzimuthDeg

Azimuth of a surface normal from true north (degrees, clockwise)

Representation: f32

Unit:  deg

Max value: 360.0

Min value: 0.0

### ig_interface.NormalElevationDeg

Elevation of a surface normal above the local horizon (degrees; 90: flat ground)

Representation: f32

Unit:  deg

Max value: 90.0

Min value: -90.0

### ig_interface.RequestUpdatePeriod

Quantities: other Period of a persistent request (frames of the IG, \>= 1)

Representation: u16

Unit:  none

Max value: 65535.0

Min value: 1.0

### ig_interface.Opacity

Opacity (0: transparent .. 1: opaque)

Representation: f32

Unit:  none

Max value: 1.0

Min value: 0.0

### iris.GimbalAngleDeg

Quantities of a gimbal Pan or tilt relative to the mount (degrees)

Representation: f64

Unit:  deg

Max value: 180.0

Min value: -180.0

### iris.DegreesPerSecondSquared

Angular acceleration (degrees per second squared, \>= 0)

Representation: f64

Unit:  none



Min value: 0.0

### iris.Microradians

Small angle, RMS of a jitter or a noise (microradians, \>= 0)

Representation: f64

Unit:  urad



Min value: 0.0

### iris.JoystickAxis

Deflection of a joystick axis (-1 .. 1, 0 centred)

Representation: f64

Unit:  none

Max value: 1.0

Min value: -1.0

### iris.SectorWidthDeg

Width of a scanned sector (degrees)

Representation: f64

Unit:  deg

Max value: 360.0

Min value: 0.0

### iris.Decibels

Quantities of an EO camera Gain (decibels)

Representation: f64

Unit:  none

### iris.EoGainDb

Gain of the camera's amplifier (decibels)

Representation: f64

Unit:  none

Max value: 48.0

Min value: 0.0

### iris.ExposureValue

Exposure shift (EV: stops, +1 = twice the light)

Representation: f64

Unit:  none

Max value: 3.0

Min value: -3.0

### iris.FNumber

Aperture as focal length over pupil diameter (f-number)

Representation: f64

Unit:  none



Min value: 0.0

### iris.Turbulence

Quantities of every camera Strength of the air's turbulence (0 none, 1 moderate, 3 strong)

Representation: f64

Unit:  none

Max value: 3.0

Min value: 0.0

### iris.IrGain

Quantities of an IR camera Contrast over the sensor's scene range (1 = all of it, higher stretches a narrower span)

Representation: f64

Unit:  none



Min value: 0.0

### iris.GigaBytes

Quantities of the status Memory size (gigabytes, 2^30 bytes)

Representation: f64

Unit:  none



Min value: 0.0

### iris.KilobitsPerSecond

Quantities of a stream Bitrate (kilobits per second)

Representation: f64

Unit:  none



Min value: 0.0

### iris.WildfireId

Number of a wildfire or a burnt area, given by Iris (1, 2, ...)

Representation: u32

Unit:  none

### iris.AreaM2

Area on the ground (square metres, \>= 0)

Representation: f64

Unit:  none



Min value: 0.0

### iris.SpreadFactor

How fast a fire spreads, compared with what the land, the slope and the wind give (1 = as fast)

Representation: f64

Unit:  none

Max value: 20.0

Min value: 0.05

### ig_interface.RunwayMeters

Quantities Length along a runway, or its width (metres, \>= 0)

Representation: f64

Unit:  m



Min value: 0.0

### ig_interface.TrueHeadingDeg

Heading from true north (degrees, clockwise)

Representation: f64

Unit:  deg

Max value: 360.0

Min value: 0.0

### ig_interface.GlideAngleDeg

Angle of an approach above the horizon (degrees)

Representation: f64

Unit:  deg

Max value: 20.0

Min value: 0.0



### Enumerations

### iris.BuildingState

Condition of a building

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| intact | 0 As built|
| damaged | 1 Hit: a facade broken open, soot, rubble at its foot|
| collapsed | 2 Only parts of its walls stand, around a heap of rubble|

### iris.ScalabilityValue

Quality level of a rendering feature

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| low | 0 Lowest quality, fastest|
| medium | 1 Medium quality|
| high | 2 High quality|
| epic | 3 Iris' own settings|
| cinematic | 4 Highest quality, slowest|

### iris.SuperResolutionValue

Upscaling method of the 3D image

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| tsr | 0 Temporal super resolution|
| dlss | 1 NVIDIA DLSS|
| fsr | 2 AMD FSR|
| xess | 3 Intel XeSS|

### iris.ScreenMode

How Iris' window covers the screen

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| windowed | 0 A window|
| fullscreen | 1 Exclusive full screen|
| windowedFullscreen | 2 A borderless window covering the screen|

### iris.SpatialAlgorithm

Dead reckoning algorithm (DIS / RPR)

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| drStatic | 0 Static: the entity does not move|
| drFPW | 1 Fixed orientation, constant velocity, world coordinates|
| drRPW | 2 Rotating, constant velocity, world coordinates|
| drRVW | 3 Rotating, varying velocity, world coordinates|
| drFVW | 4 Fixed orientation, varying velocity, world coordinates|
| drFPB | 5 Fixed orientation, constant velocity, body coordinates|
| drRPB | 6 Rotating, constant velocity, body coordinates|
| drRVB | 7 Rotating, varying velocity, body coordinates|
| drFVB | 8 Fixed orientation, varying velocity, body coordinates|

### iris.ChannelState

How far a computer of a scene shown on several is with the others

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| absent | 0 Not connected|
| late | 1 Connected, but behind the others: they do not wait for it until it has caught up (it loads terrain, its window is minimised...)|
| inStep | 2 Draws the same frame as the main computer|

### ig_interface.CoordinateSystemType

Coordinate system a position is given in

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| geodetic | 0 On the Earth (WGS84 latitude, longitude, height)|
| entity | 1 Relative to an entity, in its coordinate system|

### ig_interface.HeightReference

What the heights of a request are counted from

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| ellipsoid | 0 The WGS84 ellipsoid, as everywhere else in the interface|
| meanSeaLevel | 1 Mean sea level (the geoid: EGM2008; in Spain EGM08-REDNAP)|

### ig_interface.Material

Material of a surface. Iris reports what the tileset says each surface is made of (the nearest of these: roof tiles are clay, plaster cement, paving rock), water for its water, and unknown where the tileset does not say

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| unknown | 0 Not known|
| steelStainless | 1 Stainless steel|
| steelPolished | 2 Polished steel|
| steelOxidized | 3 Oxidised steel|
| steel | 4 Steel|
| ironPolished | 5 Polished iron|
| iron | 6 Iron|
| brassPolished | 7 Polished brass|
| brass | 8 Brass|
| copperPolished | 9 Polished copper|
| copper | 10 Copper|
| aluminiumPolished | 11 Polished aluminium|
| aluminiumAnonized | 12 Anodised aluminium|
| aluminium | 13 Aluminium|
| metalPolished | 14 Other polished metal|
| metal | 15 Other metal|
| metalPainted | 16 Painted metal|
| gravel | 17 Gravel|
| sand | 18 Sand|
| sandstone | 19 Sandstone|
| limestone | 20 Limestone|
| rock | 21 Other rock|
| ice | 22 Ice|
| snow | 23 Snow|
| clay | 24 Clay|
| grass | 25 Grass|
| soil | 26 Soil|
| mud | 27 Mud|
| woodBark | 28 Tree bark|
| wood | 29 Wood|
| rubber | 30 Rubber|
| paper | 31 Paper|
| paint | 32 Paint|
| plastic | 33 Plastic|
| marble | 34 Marble|
| glass | 35 Glass|
| acrylic | 36 Acrylic|
| brick | 37 Brick|
| concrete | 38 Concrete|
| asphalt | 39 Asphalt|
| cement | 40 Cement|
| fiberglass | 41 Fibreglass|
| fabric | 42 Fabric|
| skin | 43 Skin|
| hair | 44 Hair|
| water | 45 Water|
| sky | 46 Sky|
| sun | 47 Sun|
| vegetationGeneric | 48 Vegetation|
| cloud | 49 Cloud|
| droplet | 50 Water droplets|
| mist | 51 Mist|
| dustSoil | 52 Soil dust|
| dustSand | 53 Sand dust|
| dustSilt | 54 Silt dust|
| dustGeneric | 55 Other dust|
| smokeWood | 56 Wood smoke|
| smokePetroleum | 57 Petroleum smoke|
| smokeHexachloroethane | 58 Hexachloroethane (HC) smoke screen|
| smokeGeneric | 59 Other smoke|
| phosphorous | 60 Phosphorus smoke|
| chaff | 61 Chaff|
| fire | 62 Fire|

### iris.GimbalMode

What the gimbal is doing

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| off | 0 Released: the camera points along the mount|
| stow | 1 Parked at the stow angles, relative to the mount|
| angles | 2 Pan / tilt held relative to the mount (body-referenced)|
| azimuthElevation | 3 A direction held in space: azimuth from true north, elevation from the local horizon|
| rate | 4 Slewed at pan / tilt rates (rates or joystick); stabilised gimbals hold the line of sight between commands|
| point | 5 Locked on a geodetic point (geo-lock)|
| track | 6 Following an entity|
| scan | 7 Sector scan: azimuth sweeps in bars of elevation|

### iris.GimbalTrackState

How the tracker sees the target (mode track)

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| none | 0 Not tracking|
| acquiring | 1 Slewing to the target, not on it yet|
| tracking | 2 On the target|
| coasting | 3 Target lost (hidden by terrain, gone): following its predicted motion for coastS seconds|
| lost | 4 Target lost for longer than coastS: holding the last direction until it is seen again|
| limits | 5 The target is outside the gimbal's angle limits|

### iris.MirrorMode

Mirroring of a view's image

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| none | 0 Not mirrored|
| horizontal | 1 Flipped left to right|
| vertical | 2 Flipped top to bottom|
| horizontalAndVertical | 3 Flipped both ways (turned half a turn)|

### iris.GlassKind

What stands before a view

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| none | 0 Nothing: no rain reaches the image|
| lens | 1 The front lens of a camera: it turns with the view|
| windscreen | 2 A windscreen fixed to the entity (AttachView, GimbalView), with two wipers: the view turns behind it|

### iris.WiperMode

Wipers of a windscreen

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| automatic | 0 As fast as the rain needs|
| off | 1 At rest|
| intermittent | 2 A sweep every 5 s|
| slow | 3 44 sweeps a minute|
| fast | 4 70 sweeps a minute|

### iris.EoGainMode

Gain control of an EO camera

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| automatic | 0 Shutter, gain and auto-iris follow the image|
| manual | 1 Gain and exposure time are the sensor's manualGainDb and exposureTimeS|

### iris.IrGainMode

Gain control of an IR camera

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| automatic | 0 Gain and level follow the image's histogram|
| manual | 1 Gain and level are the sensor's manualGain and manualLevel|

### iris.IrPalette

Colour palette of the IR image

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| whiteHot | 0 Grey scale, hot is white (hot is black with the sensor's blackHot)|
| ironbow | 1 Black, purple, orange, yellow, white|
| rainbow | 2 Blue to red|
| green | 3 Night-vision green|

### iris.IrDisplay

What the IR image shows

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| sensor | 0 The sensor's image|
| temperature | 1 The temperature of the surfaces, coloured from temperatureMinC to temperatureMaxC (a check of the thermal model)|
| emissivity | 2 The emissivity of the surfaces (a check of the materials)|

### iris.PlaceKind

Kind of a place that has a name

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| landmark | 0 A monument with a model of its own|
| building | 1 A building with a name: a school, a market, a hotel|
| church | 2 A church, chapel, cathedral or monastery|
| square | 3 A square or a roundabout|
| park | 4 A park, a garden or a nature reserve|
| water | 5 A lake, a reservoir or a river|
| cemetery | 6 A cemetery|
| sports | 7 A stadium|
| hospital | 8 The grounds of a hospital|
| school | 9 The grounds of a school or a university|

### iris.MemoryPressureStatus

Memory pressure, from the fraction of memory still free (the estimate may leave out memory the system could reclaim by closing inactive processes or paging out)

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| unknown | 0 Not known|
| nominal | 1 More than 20 % free|
| warning | 2 More than 10 % free|
| critical | 3 10 % free or less|

### iris.VideoCodec

Video codec of a stream

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| automatic | 0 H.264 if an encoder works, else HEVC, AV1, MJPEG|
| h264 | 1 H.264 / AVC|
| hevc | 2 H.265 / HEVC|
| av1 | 3 AV1|
| mjpeg | 4 Motion JPEG|

### iris.VideoQuality

Encoder tuning of a stream

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| fastGood | 0 Low latency, good quality (the default)|
| ultraLowLatency | 1 Lowest latency: constant bitrate, one-frame buffer, intra refresh|
| highQuality | 2 Best picture, for recording or review|
| lowBandwidth | 3 Smallest bitrate, for constrained links|

### iris.WildfireState

What there is to see of a wildfire

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| burning | 0 Its front moves on, with flames and a column of smoke|
| out | 1 Put out, or nothing is left that could burn: embers and some smoke at first, then burnt land|
| burntArea | 2 Land that burnt earlier, given by its outline|

### ig_interface.AirportSize

Size of an airport

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| small | 0 Airfields and small airports|
| medium | 1 Airports with scheduled flights, and military ones|
| large | 2 Main airports|

### ig_interface.CollisionReporting

When the IG sends a collision event

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| everyFrame | 0 Every frame of the IG while it lasts, as CIGI does, and once when it ends|
| beginAndEnd | 1 Once when it begins and once when it ends|

### ig_interface.CollisionPhase

Where a collision stands

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| began | 0 New in this frame|
| ongoing | 1 It was there in the frame before|
| ended | 2 No longer there; the other fields are those of the last frame it was|

### ig_interface.HatHotRequestType

What a HAT / HOT request asks for: the fields of its HatHotResponseBody that are set

Representation: [u8](#u8)

| Enumerator  | Value |
| :---------- | :---- |
| hat | 0 Height above the terrain only|
| hot | 1 Height of the terrain only|
| extended | 2 HAT, HOT, the terrain's material and its normal|



### Sequences

### iris.BuildingStates

|  |  |
| :--- | :---- |
| Element Type | [iris.BuildingState](#irisbuildingstate) |
| Bounded | No |

List of building states

### iris.BuildingList

|  |  |
| :--- | :---- |
| Element Type | [iris.BuildingInfo](#irisbuildinginfo) |
| Bounded | No |

List of buildings

### iris.ChangedBuildings

|  |  |
| :--- | :---- |
| Element Type | [iris.ChangedBuilding](#irischangedbuilding) |
| Bounded | No |

List of buildings that are not intact

### iris.Viewports

|  |  |
| :--- | :---- |
| Element Type | [iris.Viewport](#irisviewport) |
| Bounded | No |

List of viewports

### iris.StringList

|  |  |
| :--- | :---- |
| Element Type | [string](#string) |
| Bounded | No |

List of strings

### iris.LightGroupLevels

|  |  |
| :--- | :---- |
| Element Type | [iris.LightGroupLevel](#irislightgrouplevel) |
| Bounded | No |

List of light groups

### iris.LightAreas

|  |  |
| :--- | :---- |
| Element Type | [iris.LightArea](#irislightarea) |
| Bounded | No |

List of light areas

### iris.EntityMappings

|  |  |
| :--- | :---- |
| Element Type | [iris.EntityMapping](#irisentitymapping) |
| Bounded | No |

List of entity mappings

### iris.EntityList

|  |  |
| :--- | :---- |
| Element Type | [iris.EntityListElement](#irisentitylistelement) |
| Bounded | No |

List of entities

### iris.ChannelInfos

|  |  |
| :--- | :---- |
| Element Type | [iris.ChannelInfo](#irischannelinfo) |
| Bounded | No |

Channels, by name

### ig_interface.StringList

|  |  |
| :--- | :---- |
| Element Type | [string](#string) |
| Bounded | No |

List of strings

### iris.WildfireList

|  |  |
| :--- | :---- |
| Element Type | [iris.Wildfire](#iriswildfire) |
| Bounded | No |

List of wildfires

### iris.Outline

|  |  |
| :--- | :---- |
| Element Type | [iris.GeodeticPosition](#irisgeodeticposition) |
| Bounded | No |

Corners of an area on the map; their height does not matter

### ig_interface.RunwayProfile

|  |  |
| :--- | :---- |
| Element Type | [ig_interface.Metersf64](#ig_interfacemetersf64) |
| Bounded | Yes |
| Max size | 33 |

Heights along a runway, evenly spaced from the start of its first direction to the start of its second one

### ig_interface.RunwayList

|  |  |
| :--- | :---- |
| Element Type | [ig_interface.Runway](#ig_interfacerunway) |
| Bounded | Yes |
| Max size | 12 |

Runways of an airport

### ig_interface.AirportFrequencyList

|  |  |
| :--- | :---- |
| Element Type | [ig_interface.AirportFrequency](#ig_interfaceairportfrequency) |
| Bounded | Yes |
| Max size | 24 |

Radio frequencies of an airport

### ig_interface.AirportSummaryList

|  |  |
| :--- | :---- |
| Element Type | [ig_interface.AirportSummary](#ig_interfaceairportsummary) |
| Bounded | Yes |
| Max size | 64 |

Airports, the nearest first

### ig_interface.MaterialList

|  |  |
| :--- | :---- |
| Element Type | [ig_interface.Material](#ig_interfacematerial) |
| Bounded | No |

List of materials

### ig_interface.CollisionSegmentList

|  |  |
| :--- | :---- |
| Element Type | [ig_interface.CollisionSegment](#ig_interfacecollisionsegment) |
| Bounded | No |

Lists of segments and volumes

### ig_interface.CollisionVolumeList

|  |  |
| :--- | :---- |
| Element Type | [ig_interface.CollisionVolume](#ig_interfacecollisionvolume) |
| Bounded | No |

### ig_interface.SegmentCollisionList

|  |  |
| :--- | :---- |
| Element Type | [ig_interface.SegmentCollision](#ig_interfacesegmentcollision) |
| Bounded | No |

Collisions going on

### ig_interface.VolumeCollisionList

|  |  |
| :--- | :---- |
| Element Type | [ig_interface.VolumeCollision](#ig_interfacevolumecollision) |
| Bounded | No |

### ig_interface.LineOfSightResponseList

|  |  |
| :--- | :---- |
| Element Type | [ig_interface.LineOfSight](#ig_interfacelineofsight) |
| Bounded | No |

Points where a line of sight hits something

### ig_interface.HatHotModelPointList

|  |  |
| :--- | :---- |
| Element Type | [ig_interface.HatHotModelPoint](#ig_interfacehathotmodelpoint) |
| Bounded | Yes |
| Max size | 10 |

Model points of an entity (at most 10)

### ig_interface.HatHotResponseBodyList

|  |  |
| :--- | :---- |
| Element Type | [ig_interface.HatHotResponseBody](#ig_interfacehathotresponsebody) |
| Bounded | Yes |
| Max size | 10 |

Answers for each model point (at most 10: IG models rarely define more contact points)



### Aliases



### Optionals

### iris.MaybeBuildingInfo

Optional for BuildingInfo

Optional Type: [iris.BuildingInfo](#irisbuildinginfo)

### iris.MaybeGeodeticPosition

Optional for GeodeticPosition

Optional Type: [iris.GeodeticPosition](#irisgeodeticposition)

### iris.MaybeError

Result of a function that can fail: not set on success, else why it failed

Optional Type: [string](#string)

### ig_interface.MaybeFrameNumber

Optional for a frame number

Optional Type: [u32](#u32)

### ig_interface.MaybeHeightReference

Optional for HeightReference

Optional Type: [ig_interface.HeightReference](#ig_interfaceheightreference)

### ig_interface.MaybeGeodeticSituation

Optional for GeodeticSituation

Optional Type: [ig_interface.GeodeticSituation](#ig_interfacegeodeticsituation)

### ig_interface.MaybeMetersf64

Optionals Optional for Metersf64

Optional Type: [ig_interface.Metersf64](#ig_interfacemetersf64)

### ig_interface.MaybeRangeM

Optional for RangeM

Optional Type: [ig_interface.RangeM](#ig_interfacerangem)

### ig_interface.MaybeMaterial

Optional for Material

Optional Type: [ig_interface.Material](#ig_interfacematerial)

### ig_interface.MaybeAzimAndElev

Optional for AzimAndElev

Optional Type: [ig_interface.AzimAndElev](#ig_interfaceazimandelev)

### iris.MaybeElectroOpticFeedback

Optional for ElectroOpticFeedback

Optional Type: [iris.ElectroOpticFeedback](#iriselectroopticfeedback)

### iris.MaybeInfraredFeedback

Optional for InfraredFeedback

Optional Type: [iris.InfraredFeedback](#irisinfraredfeedback)

### iris.MaybeGimbalFeedback

Optional for GimbalFeedback

Optional Type: [iris.GimbalFeedback](#irisgimbalfeedback)

### iris.MaybeGimbalConfiguration

If not set, the configuration of the gimbal's profile as it is

Optional Type: [iris.GimbalConfiguration](#irisgimbalconfiguration)

### iris.MaybeClip

If not set, Iris' own planes: the near plane from the camera's height above the terrain, the far plane at the horizon

Optional Type: [iris.Clip](#irisclip)

### iris.MaybeFoV

If not set, the sensor's field of view (the focal length of an ElectroOpticSensor, the optics of an InfraredSensor), else Iris' default vertical field of view

Optional Type: [iris.FoV](#irisfov)

### iris.MaybeViewGlass

If not set, the lens of a camera, as set in Iris

Optional Type: [iris.ViewGlass](#irisviewglass)

### iris.MaybeEoStages

If not set, every stage is on but symbology

Optional Type: [iris.EoStages](#iriseostages)

### iris.MaybeIrStages

If not set, every stage is on but symbology

Optional Type: [iris.IrStages](#irisirstages)

### iris.MaybePlaceKind

Optional for PlaceKind

Optional Type: [iris.PlaceKind](#irisplacekind)

### iris.MaybePlaceInfo

Optional for PlaceInfo

Optional Type: [iris.PlaceInfo](#irisplaceinfo)

### iris.MaybeLensClouds

If not set, none

Optional Type: [iris.LensClouds](#irislensclouds)

### iris.MaybeSeaFog

If not set, none

Optional Type: [iris.SeaFog](#irisseafog)

### iris.MaybeSnowLine

Optional for DistanceM

Optional Type: [iris.DistanceM](#irisdistancem)

### iris.MaybeIce

Optional for Fraction

Optional Type: [iris.Fraction](#irisfraction)

### ig_interface.MaybeAirport

Optional for Airport

Optional Type: [ig_interface.Airport](#ig_interfaceairport)

### ig_interface.MaybeAirportStart

Optional for AirportStart: not set if there is no such airport or runway

Optional Type: [ig_interface.AirportStart](#ig_interfaceairportstart)

### ig_interface.MaybeEntityName

Optional for an entity's Sen object name

Optional Type: [string](#string)

### ig_interface.MaybeOpacity

Optional for Opacity

Optional Type: [ig_interface.Opacity](#ig_interfaceopacity)

### ig_interface.MaybeColor

Optional for Color

Optional Type: [ig_interface.Color](#ig_interfacecolor)

### ig_interface.MaybeIntersection

Optional for RequestPosition

Optional Type: [ig_interface.RequestPosition](#ig_interfacerequestposition)

### ig_interface.MaybeEntityPosition

Optional for LineOfSightEntityPosition

Optional Type: [ig_interface.LineOfSightEntityPosition](#ig_interfacelineofsightentityposition)

### ig_interface.MaybeHatHotModelPointList

Optional for HatHotModelPointList

Optional Type: [ig_interface.HatHotModelPointList](#ig_interfacehathotmodelpointlist)



### Basic Types

#### u8

8-bit unsigned integer.

#### u16

16-bit unsigned integer.

#### i16

16-bit signed integer.

#### u32

32-bit unsigned integer.

#### i32

32-bit signed integer.

#### u64

64-bit unsigned integer.

#### i64

64-bit signed integer.

#### f32

32-bit real number.

#### f64

64-bit real number.

#### bool

Boolean.

#### string

Text string.

#### senDuration

A time duration.

#### senTimestamp

A point in time.
