# Configuration reference

!!! note "Generated"
    Every key of the configuration files, generated from `project/types/stl/iris/config/configuration.stl` (`iris.config.Configuration`: config.yaml and the files it includes) by Sen's `sen generate mkdocs` (`tools/gen_docs.sh`). The same STL gives the schema `Iris --check-config` checks the files against ([Checking a configuration](index.md#checking-a-configuration)).


### Type Map

=== "Classes"
    <pre>
      <code>
        ┬
        └───[iris.VideoStream](#irisvideostream "Live video of one of Iris' pictures (the godot\_streaming module), published by Iris on its publish bus as \"stream\_\<source\>\": the window (\"window\", what the screen shows, UI included), the free-fly camera (\"free\", its own render without UI) or a view (its name). Each frame carries SEI metadata (JSON: unix time in ns, frame number, camera position and attitude).")

      </code>
    </pre>

=== "Structures"
    === "iris"
        | | | | |
        | :-- | :-- | :-- | :-- |
        | [CartesianPosition](#iriscartesianposition "Position in the Entity Coordinate System (body axes of an entity, origin at its reference point)")   | [GeodeticPosition](#irisgeodeticposition "Position on the Earth (WGS84)")       | [Orientation](#irisorientation "Attitude as yaw, then pitch, then roll (intrinsic Z-Y-X rotations) from a reference frame")                 | [Situation](#irissituation "Position and orientation in the Entity Coordinate System")|
        | [ScreenSize](#irisscreensize "Size of a rectangle on the screen")          | [ScreenPosition](#irisscreenposition "Position of a rectangle's top left corner on the screen")         | [Viewport](#irisviewport "A rectangle of Iris' window that shows one view")                    | [LightGroupLevel](#irislightgrouplevel "Brightness of a group of lights")|
        | [LightArea](#irislightarea "A circle on the ground whose city lights (street lamps, lanterns, windows and rooms) have a brightness of their own")           | [ResolutionConfiguration](#irisresolutionconfiguration "Window settings")| [SuperResolutionConfiguration](#irissuperresolutionconfiguration "Upscaling settings")| [ScalabilityConfiguration](#irisscalabilityconfiguration "Quality of each rendering feature")|
        | [GeneralConfiguration](#irisgeneralconfiguration "General settings")| [GlobalConfiguration](#irisglobalconfiguration "Iris' rendering and window settings")    | [DeadReckoningConfiguration](#irisdeadreckoningconfiguration "How Iris moves the entities between updates: extrapolation (dead reckoning) and smoothing of the corrections")  | [EntityMapping](#irisentitymapping "DIS entity types shown with one model of Iris")|
        | [EntityListElement](#irisentitylistelement "An entity Iris shows")   | [VideoStreamStatus](#irisvideostreamstatus "What a stream does now")|


    === "iris.config"
        | | | |
        | :-- | :-- | :-- |
        | [DisplaySettings](#irisconfigdisplaysettings "Window and viewports at start (display\_configuration.yaml); published as iris.DisplayConfiguration (\"display\")")| [StreamSettings](#irisconfigstreamsettings "Live video of one of Iris' pictures at start (the optional godot\_streaming module); published as iris.VideoStream (\"stream\_\<source\>\")")| [Configuration](#irisconfigconfiguration "config.yaml with the files it includes (sen\_configuration.yaml, global\_configuration.yaml, dead\_reckoning\_configuration.yaml, entity\_mappings.yaml, display\_configuration.yaml)")|



=== "Variants"
    === "iris"


    === "iris.config"



=== "Sequences"
    === "iris"
        | | | | |
        | :-- | :-- | :-- | :-- |
        | [Viewports](#irisviewports "List of viewports")     | [StringList](#irisstringlist "List of strings")| [LightGroupLevels](#irislightgrouplevels "List of light groups")| [LightAreas](#irislightareas "List of light areas")|
        | [EntityMappings](#irisentitymappings "List of entity mappings")| [EntityList](#irisentitylist "List of entities")|


    === "iris.config"
        | |
        | :-- |
        | [StreamList](#irisconfigstreamlist "Streams set up at start")|



=== "Quantities"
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
        | [TimeScale](#iristimescale "Speed of time (1 = real time)")       | [Damping](#irisdamping "Damping coefficient of a smoothing filter (\>= 0; higher settles with less overshoot)")            | [KilobitsPerSecond](#iriskilobitspersecond "Quantities of a stream Bitrate (kilobits per second)")|


    === "iris.config"
        | |
        | :-- |
        | [Hours](#irisconfighours "Long duration (hours, \>= 0)")|



=== "Enumerations"
    === "iris"
        | | | | |
        | :-- | :-- | :-- | :-- |
        | [ScalabilityValue](#irisscalabilityvalue "Quality level of a rendering feature")| [SuperResolutionValue](#irissuperresolutionvalue "Upscaling method of the 3D image")| [ScreenMode](#irisscreenmode "How Iris' window covers the screen")| [SpatialAlgorithm](#irisspatialalgorithm "Dead reckoning algorithm (DIS / RPR)")|
        | [VideoCodec](#irisvideocodec "Video codec of a stream")      | [VideoQuality](#irisvideoquality "Encoder tuning of a stream")|


    === "iris.config"



=== "Aliases"
    === "iris"


    === "iris.config"



## Classes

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



## Data Types

### Structures

### iris.config.DisplaySettings

Window and viewports at start (display\_configuration.yaml); published as iris.DisplayConfiguration (\\"display\\")

| Field     | Description |
| :-------- | :---------- |
| **windowSize** | [iris.ScreenSize](#irisscreensize) Size of the window the viewports refer to (pixels); the viewports are scaled to the real window |
| **windowPosition** | [iris.ScreenPosition](#irisscreenposition) Position of the window's top left corner on the desktop (pixels) |
| **viewports** | [iris.Viewports](#irisviewports) Rectangles of the window and the view each shows; empty: Iris' automatic layout |

### iris.config.StreamSettings

Live video of one of Iris' pictures at start (the optional godot\_streaming module); published as iris.VideoStream (\\"stream\_\<source\>\\")

| Field     | Description |
| :-------- | :---------- |
| **source** | [string](#string) The picture: \\"window\\" (the screen, UI included), \\"free\\" (the free-fly camera) or a view's name |
| **enabled** | [bool](#bool) Stream from the start |
| **url** | [string](#string) Where it goes (srt://, udp://, rtsp://, rtp://, rtmp://, whip+http://, or a file); empty: an SRT listener port from 9000 |
| **codec** | [iris.VideoCodec](#irisvideocodec) Video codec |
| **quality** | [iris.VideoQuality](#irisvideoquality) Encoder tuning |
| **width** | [u32](#u32) Width of the encoded picture (pixels; 0: the source's) |
| **height** | [u32](#u32) Height of the encoded picture (pixels; 0: the source's) |
| **fps** | [u32](#u32) Frames per second |
| **targetBitrateKbps** | [u32](#u32) Target bitrate (kilobits per second; 0: from the picture size and frame rate) |

### iris.config.Configuration

config.yaml with the files it includes (sen\_configuration.yaml, global\_configuration.yaml, dead\_reckoning\_configuration.yaml, entity\_mappings.yaml, display\_configuration.yaml)

| Field     | Description |
| :-------- | :---------- |
| **include** | [iris.StringList](#irisstringlist) config.yaml: the files to read, relative to the configuration folder |
| **publishBus** | [string](#string) Bus Iris publishes its own objects on (control, display, status, request manager, responses, EO cameras, streams); default ig.control |
| **tileset** | [string](#string) The 3D Tiles tileset.json Iris loads: absolute, relative to the configuration folder, or a URL; empty: no terrain |
| **tilesetCachePath** | [string](#string) Folder for the tiles of a tileset from the web: absolute, or relative to the configuration folder; empty: Iris' user data folder (tile\_cache) |
| **tilesetCacheMegabytes** | [u32](#u32) Largest size of that folder (megabytes; 0: no tiles are kept on disk); default 10240 |
| **tilesetCacheCheckHours** | [iris.config.Hours](#irisconfighours) Tiles on disk younger than this are used without asking the server (hours; 0: always ask); default 24 |
| **modelsPath** | [string](#string) Folder of the external models (glTF and model.yaml), absolute or relative to the configuration folder; default: models in the configuration folder |
| **currentQueries** | [iris.StringList](#irisstringlist) Sen queries Iris takes its objects from (\\"SELECT ... FROM \<session\>.\<bus\>\\"): entities, views, sensors, requests, extensions |
| **enableStatus** | [bool](#bool) Publish Iris' status (IrisStatus \\"status\\") |
| **debugMode** | [bool](#bool) Iris' own UI on screen (labels, debug panel, loading screen, hints, quit dialog); false: only the viewports |
| **globalConfiguration** | [iris.GlobalConfiguration](#irisglobalconfiguration) Rendering and window settings |
| **deadReckoningConfiguration** | [iris.DeadReckoningConfiguration](#irisdeadreckoningconfiguration) How the entities move between updates |
| **entityMappings** | [iris.EntityMappings](#irisentitymappings) DIS entity types to model names |
| **displayConfiguration** | [iris.config.DisplaySettings](#irisconfigdisplaysettings) Window and viewports |
| **streaming** | [iris.config.StreamList](#irisconfigstreamlist) Live video streams set up at start |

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
| **useCommitTimeAsOrigin** | [bool](#bool) Extrapolate from the instant the producer committed the data, not from when Iris read it. False when the producer's clock is not Iris' |
| **algorithm** | [iris.SpatialAlgorithm](#irisspatialalgorithm) Algorithm for entities whose data carries none (a Situation); RPR entities use their Spatial's. Fields the algorithm does not use stay at zero |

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



### Variants



### Quantities

### iris.config.Hours

Long duration (hours, \>= 0)

Representation: f64

Unit:  none



Min value: 0.0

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

### iris.KilobitsPerSecond

Quantities of a stream Bitrate (kilobits per second)

Representation: f64

Unit:  none



Min value: 0.0



### Enumerations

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



### Sequences

### iris.config.StreamList

|  |  |
| :--- | :---- |
| Element Type | [iris.config.StreamSettings](#irisconfigstreamsettings) |
| Bounded | No |

Streams set up at start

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



### Aliases



### Optionals

### iris.MaybeGeodeticPosition

Optional for GeodeticPosition

Optional Type: [iris.GeodeticPosition](#irisgeodeticposition)

### iris.MaybeError

Result of a function that can fail: not set on success, else why it failed

Optional Type: [string](#string)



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
