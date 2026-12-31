# Several computers

One scene can be shown by several computers, each running Iris and drawing its part: a wall of screens, a dome, or the windows of a
cockpit. One computer, the main one, leads. The others, called channels, follow it over the network and show the same frame at the
same moment.

![Two pictures side by side: aircraft, smoke, clouds and town go on across the edge](../images/two_computers.jpg)

*Two copies of Iris side by side; the edge between them is in the middle of the smoke.*

Several views on one computer need none of this: see [Host views](views.md) and [Display and views](../configuration/display.md).

## Setting it up

1. Install the same version of Iris on every computer, with the same tileset and models. Each loads the terrain itself.
2. Write the channels in `config/channel_configuration.yaml`, and use the same file everywhere:

    ```yaml
    multiChannel:
      enabled: true
      main: center
      mainAddress: "192.168.1.10"   # of the main computer
      channels:
        - name: center
          fov: { left: -30, right: 30, bottom: -18, top: 18 }
        - name: left
          orientation: { yaw: -60, pitch: 0, roll: 0 }
          fov: { left: -30, right: 30, bottom: -18, top: 18 }
        - name: right
          orientation: { yaw: 60, pitch: 0, roll: 0 }
          fov: { left: -30, right: 30, bottom: -18, top: 18 }
    ```

3. Start each computer with its channel: `Iris -- --channel=left`. The order does not matter.

`orientation` turns a channel from the main view, in degrees. `fov` has the edges of its image, in degrees from its own axis; they need
not be symmetrical. For flat screens around one viewer, take the angles at which the viewer's eye sees the edges of each screen.
A channel without `fov` shows the main view as it is, which suits a second screen for an audience.

| Key | |
|---|---|
| `enabled` | Off in the shipped file. `--channel=<name>` switches it on too |
| `channel` | This computer's channel, instead of `--channel` |
| `mainAddress`, `port` | Where the channels find the main computer (TCP 47810; open it in its firewall). `--main-address=<address>` on the command line |
| `frameLock` | All draw a frame together (on). Off: each draws the newest situation as soon as it can |
| `longestWaitMilliseconds` | So long the others wait for a computer that is late, before they go on without it (250) |

To try it on one computer, start Iris twice with `--channel=center` and `--channel=left`.

## Controlling it

The host and the person at the controls only deal with the main computer: the free camera, the orbit camera, the debug panel and the
Sen object `control` work there. The channels see from the main computer's eye, also when a view of the host is the main view.

Every computer has to reach the host over Sen, because it takes the entities, their models and their state from there. The channels
publish their own Sen objects on a bus of their own (`iris.control_left`), so a host still finds one `iris.control`.

The main computer publishes the state of the group as `channels` (`iris.ChannelGroup`), and the debug panel's **Views** page shows it:
who is there, in step or late, how long the main computer waits for each, and how often each was late. A computer that does not get
the host's entities over Sen (another network, a firewall, other queries) shows the scene without them; the page and its log say so.

## What is in sync

Everything that decides how a frame looks comes from the main computer, for each frame:

- the time: simulated date, waves, clouds, smoke, flames, flashing lights, trees in the wind;
- the position of every entity. Network messages reach computers at different moments, so only the main computer works out where an
  aircraft is now;
- the ground found under people and road vehicles (their lift and slope): each computer probes the ground as its time allows, and
  would set them at slightly different heights for some frames;
- the eye, the host's views and gimbals;
- explosions, damaged buildings, switched lights;
- the weather, the sea and every other setting of the scene, when the host or the debug panel changes it;
- the brightness the image is exposed for, so that a screen towards the sun and one away from it match.

With the frame lock, a computer that has finished its preparations waits for the others, then all draw. The slowest one sets the
frame rate. A computer that takes longer than `longestWaitMilliseconds` is late: the others go on, and it joins them again once it keeps
up. One that was switched off or restarted gets the whole scene when it is back. When the main computer goes away, the
channels show the scene by themselves until it returns.

## Limits

- Iris does not bend the image for curved screens (warping) or fade overlapping projectors into each other (blending). Projectors and
  graphics drivers often can.
- The computers draw together, and each screen shows the image at its own next refresh, up to one refresh later. Moving the
  screens' refresh itself together (genlock) takes graphics cards made for it.
- Terrain tiles may arrive at different moments on each computer. A coarser tile can be seen next to a finer one for a while.
- Effects worked out from the finished image (glow, contact shadows) know only a narrow strip beyond the edge of a screen, and raindrops are not the same
  ones on both sides of it.
- The parts that move on an aircraft (gear, flaps) follow Sen's messages, not the frame.
- The connection is neither encrypted nor protected by a password. Use it in a network you trust.
