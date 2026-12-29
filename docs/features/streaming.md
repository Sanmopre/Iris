# Video streaming

Iris can send its images over the network as **live video**, or record them to files, while it keeps running at full
speed. Each picture Iris draws can be a stream of its own:

| Source | Name | What is streamed | Extra GPU work |
|---|---|---|---|
| The window | `window` | What the screen shows, UI included (debug panel, labels, insets) | None: the window's image is reused |
| The free camera | `free` | The free camera's view without any UI, rendered again for the stream at the stream's size and frame rate. The camera's effects (EO camera, infrared) are included | One more render of the scene, only at the stream's frame rate |
| A host view | the view's name | That view's image (its viewport), sensor effects included | None: the view's image is reused |

Streams go out as **H.264, HEVC, AV1 or MJPEG**, over **SRT, UDP (multicast), RTP, RTSP, RTMP or WebRTC (WHIP)**, or
into **.mkv, .mp4 or .ts** files. Every frame carries **metadata**: the time, the frame number and the camera's
position and attitude.

Streaming is an optional module: the [godot_streaming](https://github.com/Sanmopre/godot_streaming) GDExtension (a
submodule of Iris, built on FFmpeg's libraries). Releases include it. Without it, Iris ignores the `streaming`
configuration and has no streaming objects or panel page.

## Quick start

Add this to `config/sen_configuration.yaml` and start Iris:

```yaml
streaming:
  - source: free
    url: "srt://0.0.0.0:9000?mode=listener"
    width: 1280
    height: 720
    fps: 30
    enabled: true
```

Then, on any machine that can reach Iris:

```bash
ffplay -fflags nobuffer -flags low_delay -framedrop "srt://<iris-host>:9000"
```

VLC (*Media → Open Network Stream*, `srt://<iris-host>:9000`) and OBS (*Media Source*, input `srt://<iris-host>:9000`)
work too.

## How it works

```mermaid
flowchart LR
    src["Source"] -->|"GPU: RGBA → YUV,<br/>scale, async readback"| ring["Frame ring"]
    ring --> enc["Encoder thread"]
    enc --> mux["Network / file thread"]
```

1. **Capture on the GPU.** When a stream's frame is due, a compute shader converts the source's pixels to YUV 4:2:0
   (the format encoders take) and scales them to the stream's size, on the GPU. The result (1.5 bytes per pixel) is
   read back **asynchronously**: Iris never waits for it.
2. **Encode on its own thread**, on the GPU's hardware encoder when there is one: NVENC (NVIDIA), Quick Sync (Intel),
   AMF (AMD), VAAPI (Linux), Media Foundation (Windows); otherwise software encoders (OpenH264, SVT-AV1, libaom).
   At start, each candidate encoder is opened with a test frame, and only the ones that work on this machine are
   used.
3. **Send or write on another thread**, with reconnection: a listener waits for the next client after a disconnect,
   a caller reconnects with backoff, and every (re)connection starts with a keyframe.

**The simulation never waits for the network.** If the encoder or the network falls behind, *stream* frames are
dropped (the oldest first, then until the next keyframe), never Iris' frames. Dropped frames are counted in the
status.

**Frame rate.** Each stream has its own rate, independent of Iris' frame rate, up to it: a 15 fps stream of a 60 fps
Iris sends every fourth frame. The free camera's stream renders the scene again only at its own rate.

## Configuration

`streaming` in `sen_configuration.yaml` is a list, one entry per source:

```yaml
streaming:
  # The free camera, 720p30, to any SRT client
  - source: free
    url: "srt://0.0.0.0:9000?mode=listener"
    codec: h264
    width: 1280
    height: 720
    fps: 30
    enabled: true
  # A host view, to a multicast group on the LAN, low latency
  - source: camera_1
    url: "udp://239.0.0.1:5000"
    quality: ultraLowLatency
    fps: 60
    enabled: true
  # The whole screen, recorded to a file
  - source: window
    url: "D:/recordings/session.mkv"
    quality: highQuality
    enabled: true
```

| Key | Default | Meaning |
|---|---|---|
| `source` | required | `window`, `free`, or a host view's name. A view stream starts when the view appears and stops when it goes away |
| `enabled` | `false` | Start it at load |
| `url` | `srt://0.0.0.0:<port>?mode=listener` | Where it goes ([below](#destinations)). Default: an SRT listener per source, ports from 9000 up in the order sources are set up |
| `codec` | `automatic` | `automatic` (H.264 if an encoder works, else HEVC, AV1, MJPEG), `h264`, `hevc`, `av1`, `mjpeg` |
| `quality` | `fastGood` | Encoder tuning ([below](#quality-modes)) |
| `width`, `height` | 0 | The picture size; 0 = the source's size. Rounded down to even |
| `fps` | 30 | Frames per second |
| `targetBitrateKbps` | 0 | Target bitrate; 0 = from the size and frame rate (about 0.07 bits per pixel: 1080p60 H.264 ≈ 8.7 Mbit/s, 720p30 ≈ 1.9 Mbit/s; HEVC and AV1 less) |

YAML strings are converted (`"1280"`, `"true"`), and codec and quality names are not case-sensitive.

## Destinations

| URL | Container | Use it for |
|---|---|---|
| `srt://0.0.0.0:9000?mode=listener` | MPEG-TS | **The default.** Iris waits for a client; the client connects to `srt://<iris>:9000`. Retransmission over lossy links; encryption with `&passphrase=...` |
| `srt://receiver:9000?mode=caller&latency=50000` | MPEG-TS | Iris connects to a receiver that listens (SRT gateway, another IG, a recorder). Reconnects by itself |
| `udp://239.0.0.1:5000` | MPEG-TS | Multicast to any number of receivers on a LAN. No loss recovery: prefer `ultraLowLatency` (intra refresh) |
| `rtp://receiver:5004` | RTP | Receivers that take plain RTP. They need the stream's SDP description, which Iris does not hand out yet: prefer SRT or UDP |
| `rtsp://server:8554/iris/free` | RTSP (publish) | Publishing to an RTSP server such as [MediaMTX](https://github.com/bluenviron/mediamtx), which then serves any number of viewers over RTSP, WebRTC (browsers) and HLS |
| `rtmp://server/app/key` | FLV | Streaming platforms and nginx-rtmp |
| `whip+http://server:8889/iris/free/whip` | WebRTC (WHIP) | Sub-second latency in a web browser, through MediaMTX or any WHIP endpoint |
| `D:/rec/a.mkv`, `/data/a.ts`, `rec.mp4` | from the extension | Recording. `.mkv` and `.ts` survive a crash; `.mp4` needs a clean stop |

!!! tip "Many viewers, or browsers"
    One Iris stream can feed many viewers through a media server. With MediaMTX on the same machine, publish with
    `url: "rtsp://127.0.0.1:8554/iris/free"` and watch with `ffplay rtsp://<server>:8554/iris/free`, or open
    `http://<server>:8889/iris/free` in a browser (WebRTC). The godot_streaming repository has a ready
    [MediaMTX configuration](https://github.com/Sanmopre/godot_streaming/blob/main/docs/mediamtx.yml).

!!! note "AV1"
    Few receivers read AV1 in MPEG-TS (SRT, UDP). Use RTSP, WHIP or `.mkv` for AV1.

## Quality modes

| `quality` | Tuning | Use it for |
|---|---|---|
| `fastGood` | Low-latency encoder tuning, VBR, no B-frames, a keyframe every 2 s (viewers join fast) | The default |
| `ultraLowLatency` | CBR with a one-frame buffer, intra refresh instead of keyframes, slices | Interactive use, lossy multicast, the lowest glass-to-glass latency |
| `highQuality` | Slower presets, B-frames allowed, 1.6× the automatic bitrate | Recordings and review |
| `lowBandwidth` | 0.45× the automatic bitrate, CBR | Constrained links |

The presets are adjusted per encoder family (NVENC, Quick Sync, AMF, VAAPI, Media Foundation, software encoders).

## Sen control

A host controls every stream through one `iris.VideoStream` object per source, on the publish bus (`iris.control` by
default): **`stream_window`**, **`stream_free`**, and **`stream_<view>`** for every host view. Objects for views
appear and go away with the views.

| Member | Meaning |
|---|---|
| `source` [static] | `window`, `free` or the view's name |
| `enabled` [writable] | Streaming on / off |
| `url` [writable] | Destination, as in the configuration |
| `codec` [writable] | `automatic`, `h264`, `hevc`, `av1`, `mjpeg` |
| `quality` [writable] | `fastGood`, `ultraLowLatency`, `highQuality`, `lowBandwidth` |
| `width`, `height`, `fps` [writable] | Picture size (0 = the source's) and frame rate |
| `targetBitrateKbps` [writable] | Target bitrate (0 = automatic). **Changed in place** on a running stream |
| `status` | Once a second: `running`, `connected`, `encoder`, `hardware`, `width`, `height`, `fpsEncoded`, `bitrateKbps`, `droppedFrames`, `reconnects`, `encodeMs`, `error` |

Writing any setting other than the bitrate to a running stream restarts it with the new settings (receivers see a
short gap and a new keyframe). The objects always show what Iris uses: the configuration's values, the host's
writes, or the defaults (for example the URL Iris picked).

A typical host sequence:

1. Read `IrisControl.availableCameras` for the view names.
2. Write `stream_camera_1.url = "udp://239.0.0.1:5000"`, `fps = 30`, then `enabled = true`.
3. Watch `stream_camera_1.status`: `running`, then `connected`, and the encoder in use.
4. Lower `targetBitrateKbps` when the link is congested; write `enabled = false` when done.

The types are in `project/types/stl/iris/streaming.stl`.

## Debug panel

The **Streaming** page of the [debug panel](debug-panel.md) (++f3++) shows:

- the encoders that work on this machine (hardware ones marked) and whether capture runs on the GPU;
- for the window and the free camera: their state (connected or waiting, size, encoder, frame rate, bitrate, encode
  time, dropped frames, URL) with **Start**, **Stop** and **Keyframe** buttons;
- every view's stream state.

## Per-frame metadata

Each frame carries a JSON document in the video itself, as an H.264 / HEVC SEI message (*user data unregistered*,
UUID `godot_streaming1`):

```json
{"t": 1765737600123456789, "frame": 1234, "source": "free",
 "latitude": 37.252, "longitude": -6.934, "height": 380.0,
 "heading": 310.0, "pitch": -20.0, "fov": 75.0}
```

| Field | Meaning |
|---|---|
| `t` | Capture time, Unix epoch in nanoseconds (the system clock) |
| `frame` | Capture number of the stream (consecutive: gaps mean dropped frames) |
| `source` | The stream's source |
| `latitude`, `longitude`, `height`, `heading`, `pitch`, `roll` | The camera's geodetic position (degrees, metres above the ellipsoid) and attitude (degrees), when the camera has them |
| `fov` | The camera's vertical field of view (degrees) |

A receiver can pair every frame with where the camera was, for geo-referencing, tracking or analysis. The NVENC,
x264 and x265 encoders write it (`status.encoder` says which is in use; Iris' FFmpeg has no x264/x265, so in practice NVENC);
Media Foundation, OpenH264, the AV1 encoders and MJPEG do not, and their frames go without it.
Position, attitude and time are those of the moment the picture was drawn. The attitude is the true one, also for a
camera attached to an entity.

## KLV metadata (MISB ST 0601)

Streams in MPEG-TS (`srt://`, `udp://`, `tcp://` and `.ts` files) carry a second stream next to the video: a KLV packet for
every frame, the UAS Datalink Local Set of MISB ST 0601. It is what real drones send, so ground stations, mapping tools and
players for drone video can read it. There is nothing to switch on, and it works with every encoder. Other containers
(`.mkv`, `.mp4`, RTSP, RTP, RTMP, WHIP) go without it.

| Tags | Content |
|---|---|
| 2 | When the picture was drawn: Unix time in microseconds, from the computer's clock (not the simulated time of day) |
| 5, 6, 7 | Heading, pitch and roll of the platform: the entity the camera is on. Tags 90 and 91 instead of 6 and 7 beyond 20° of pitch or 50° of roll |
| 10, 59, 11 | The platform's model (`f16`), its name, and the sensor: `EO` or `IR` |
| 12 | `Geodetic WGS84` |
| 13, 14, 75 | The camera's latitude, longitude and height |
| 16, 17 | Horizontal and vertical field of view |
| 18, 19, 20 | Where the camera points, from the platform's axes |
| 21, 22 | Distance to the ground in the middle of the picture, and how wide the picture is there |
| 23, 24, 78 | That point: latitude, longitude and height |
| 82 to 89 | The four corners of the picture on the ground, from the upper left one clockwise |
| 65, 1 | Version of the standard (19) and checksum |

- **Heights are above the WGS84 ellipsoid**, as everywhere in Iris. The tags for heights above mean sea level (15 and 25) are left out,
  because Iris has no geoid model. A tool that reads only those shows no height.
- **The ground** (tags 21 to 24, 78 and 82 to 89) comes from the loaded terrain. Without terrain in the middle of the picture
  these tags are missing, and the corners are too when one of them looks past the ground.
- **A camera on no entity**, such as the free camera, has a level platform that faces north, so tags 18 to 20 are its true angles.
- **The packets** are the asynchronous kind of MISB ST 1402 (stream type 0x06, registration `KLVA`). Each one has the time stamp of its
  frame, and comes just before it. The stream id is 0xFC, as FFmpeg writes it, not the standard's 0xBD.

To take the packets out of a stream or recording:

```bash
ffmpeg -i flight.ts -map 0:d -c copy -f data flight.klv
gst-launch-1.0 filesrc location=flight.ts ! tsdemux ! meta/x-klv ! filesink location=flight.klv
```

In Python, `klvdata` (`pip install klvdata`) reads them:

```python
import klvdata
for packet in klvdata.StreamParser(open("flight.klv", "rb")):
    print(packet.MetadataList())
```

## Performance

Measured on an RTX 2080 Ti:

| | |
|---|---|
| Iris' cost per captured 720p frame (GPU conversion and readback copy) | 0.2-1.3 ms |
| NVENC H.264 encode time per 720p frame (on the stream's own thread) | about 2-7 ms |
| Readback bandwidth (1080p60, YUV 4:2:0) | about 190 MB/s |

The free camera's stream costs one more render of the scene at its frame rate and size: lower `width`, `height`
and `fps` to make it cheaper. Window and view streams add no render.

A new free-camera stream makes Iris load tiles and compile shaders for the new viewport: Iris' frame rate dips for
about a second when it starts.

## Troubleshooting

| Symptom | Check |
|---|---|
| Nothing connects to an SRT listener | The firewall: SRT is UDP, port 9000 and up by default. `status.connected` turns true when a client connects |
| `status.error`: an encoder or option error | `status.encoder` and the log. With `codec: automatic` Iris always finds a working encoder (MJPEG at worst) |
| Choppy video with a hardware encoder on a GeForce | NVENC sessions are limited on consumer cards: Iris uses at most 8 and moves further streams to the next encoder (a warning in the log) |
| Viewers wait seconds before the picture | They wait for a keyframe: `fastGood` sends one every 2 s; `ultraLowLatency` uses intra refresh |
| High latency in ffplay | Use `-fflags nobuffer -flags low_delay -framedrop`; for SRT, lower `latency` in the caller URL |
| `droppedFrames` grows | The network or the encoder is too slow for the bitrate or size: lower them, or pick a hardware encoder |

## Licences

The module links FFmpeg dynamically, using an LGPL-2.1 build with no GPL or non-free parts (no x264/x265). The
release's `licenses/` folder has FFmpeg's licence, its version and the notices of the libraries inside it.
