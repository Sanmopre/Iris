# Publishing Sen objects from GDScript: plan (implemented)

Status: **done** in sen-gdscript (`submodules/sen_gdscript`): publishing from GDScript with runtime-loaded types
(`0662bb6`), tests (`a4c1df0`), objects filled from YAML files (`9ff0d7b`), bundled types of other generated folders
(`78c51ec`), Linux (`67652f0`). Iris uses it for the `RequestManager` and the HAT/HOT responses. The user
documentation is sen-gdscript's README ("Publishing objects from GDScript", "How it works"); this file is kept as the
design record. Where the implementation differs from the plan below, the README is right (e.g. `SenLocalObject` API
names, `sen/publish/extra_type_dirs`, the generator's `sen_sources/` bundle). Out of scope and still open: the
producer's commit time on the consumer side (section 8), see `planning.md`.

Original target: Sen 0.7.2, Godot 4.7.2, Windows x64 (Linux was added later).

## 1. Goal

Today sen-gdscript can only **consume**: open queries, read properties, receive events, call methods and set
properties on objects that other processes own. Iris also needs to **own** objects (IG status, terrain-query
responders, and later entities it creates itself). GDScript must be able to do what a C++ user does with a class
generated from STL:

| C++ user (generated code)                                   | GDScript (this plan)                                                    |
|-------------------------------------------------------------|-------------------------------------------------------------------------|
| `class MyImpl: public my::MyClassBase<>` + `SEN_EXPORT_CLASS` | a GDScript class extending a generated `…Base`, or the untyped `SenLocalObject` |
| constructor with static properties                          | `Sen.publish(bus, object, {static props})`                              |
| `setNextX(v)`; value visible after commit                   | `obj.x = v` (or `set_next("x", v)`); committed once per frame           |
| `getX()` / `getNextX()`                                     | `obj.x` / `get_next("x")`                                               |
| implement `fooImpl(args)` (sync) or deferred with a promise | override `_foo(args)` and return a value, or reply later through a `SenMethodRequest` |
| checked property: `bool acceptX(v)`                         | override `_accept_x(v) -> bool`                                         |
| `myEvent(args, Emit::onCommit / Emit::now)`                 | `obj.emit_my_event(args)` / `emit_event("myEvent", args, now)`          |
| remote writes a RW property → setter runs                  | the property changes and `property_set_remotely(name, value)` is emitted |
| `bus->add(obj)` / `bus->remove(obj)`                        | `Sen.publish(...)` / `obj.unpublish()`                                  |
| `registered()` / `unregistered()` / `update()`              | signals `published` / `unpublished`; `_process` stays the place for per-frame work |

**Constraint: no C++ recompilation for new types.** Adding or changing an STL or FOM class must not need a
compiler. The workflow stays as it is now: point the generator at the STL/FOM files, click **Generate**, write
GDScript. The extension is built once.

## 2. What Sen offers (findings)

I read the Sen sources (`C:\Users\molin\OneDrive\Desktop\GodotSen\sen`, three days newer than 0.7.2). Every
header used below is byte-identical to the 0.7.2 release headers (`native_object.h`, `object.h`,
`detail/event_buffer.h`, `detail/native_object_impl.h`, `detail/native_object_proxy.h`, `detail/property_flags.h`,
`detail/gen.h`, `io/util.h`, `meta/class_type.h`, `meta/type_registry.h`, `lang/stl_resolver.h`).

### 2.1 How a local object works

Every object owned by a process is a `sen::NativeObject` (`libs/core/include/sen/core/obj/native_object.h`). The
code generator (`libs/gen/src/cpp/templates/class_decl.j2`) writes a subclass per STL class that implements a
small set of **pure virtual, Var- or stream-level hooks**:

| Hook                                                   | What the generated code does                                                       |
|--------------------------------------------------------|------------------------------------------------------------------------------------|
| `senImplGetPropertyImpl(id) -> Var`                    | current value of a property                                                         |
| `senImplSetNextPropertyUntyped(id, Var)` / `senImplGetNextPropertyUntyped(id)` | write / read the *next* buffer (double-buffered, `impl::PropertyFlags`) |
| `senImplCommitImpl(time)`                              | next → current for dirty properties; dispatch property-change callbacks             |
| `senImplWriteChangedPropertiesToStream(confirmed, uni, multi)` | serialise changed properties, routed by transport mode                    |
| `senImplWriteAll/Static/DynamicPropertiesToStream(out)` | full state for new subscribers                                                    |
| `senImplStreamCall(methodId, in, fwd)`                 | a call from another **process**: decode args, run, write the return value via `fwd` |
| `senImplVariantCall(methodId, args, fwd)`              | a call from the **same process** (through a local proxy), with `Var` args          |
| `senImplGetFieldValueGetter(propId, fields)`           | lets `WHERE` clauses in queries read property fields                               |
| `senImplComputeMaxReliableSerializedPropertySizeImpl()` | buffer sizing                                                                     |
| `senImplRemoveTypedConnection`, `invokeAllPropertyCallbacks`, `getClass` | bookkeeping                                                      |

Events go through `impl::EventBuffer<T...>`, but what actually reaches the network and the listeners is untyped:
a `SerializableEvent{eventId, time, serializeFunc, producerId, transportMode, size}` pushed to
`getOutputEventQueue()`, plus `senImplEventEmitted(eventId, argsGetter, info)` for in-process listeners. Both are
reachable from a subclass.

Everything else is already generic and exported from `core.dll`, which exports all symbols. I checked this with
`dumpbin /exports`:

* `sen::impl::writeToStream(const Var&, OutputStream&, const Type&)`, `readFromStream(Var&, InputStream&, const Type&)`,
  `getSerializedSize(const Var&, const Type*)`, `adaptVariant(...)`: Var serialisation driven by runtime type
  information;
* all `NativeObject` members (`commit`, `addWorkToQueue`, `getOutputEventQueue`, `senImplEventEmitted`,
  `createWriterLock`, …) and `ClassType` (`getProperties/getMethods/getEvents`, `searchMethodById`,
  `setLocalProxyMaker`, `createLocalProxy`, …).

### 2.2 Two precedents inside Sen itself

1. **`GenericRemoteObject`** (`libs/kernel/src/bus/generic_remote_object.*`) is the consumer side of the same
   idea. The kernel already uses it when a remote object's class has no compiled package. It is implemented only
   with `ClassType` and `readFromStream` / `writeToStream`. This is why sen-gdscript can read any type today.
2. **The replayer** (`components/replayer/src/replayed_object.*`, `replayed_object_proxy.*`) **publishes native
   objects whose classes are not compiled**. The classes come from a recording. `ReplayedObject: NativeObject`
   implements every hook above from `ClassType` plus byte buffers. It emits events by pushing to
   `getOutputEventQueue()` and calling `senImplEventEmitted`, and it registers a hand-written local proxy with
   `ClassType::setLocalProxyMaker`. Iris already depends on it: `replay_a400.bat` uses the replayer, and Iris
   receives those uncompiled RPR classes.

So **a NativeObject driven only by runtime type information is a supported pattern in Sen 0.7.2.** The replayer
covers properties and events. Methods are the only part it does not implement (it answers getters only), and the
generated deferred-method path shows how to do them (§2.4).

### 2.3 Types without compiled packages

A published object needs a `ClassType`. sen-gdscript already builds them at edit time: `SenCodegen` calls
`sen::lang::parseFomDocuments(...)` (HLA FOM + mapping XML) and `sen::lang::readTypesFile(...)` (STL) to produce a
`TypeSetContext`, and generates GDScript from it. The same calls can run **at runtime** inside the bridge component.
The resulting types are then added to the kernel registry (`CustomTypeRegistry::add`, thread-safe), so queries
(`Interest::make`) and the bus can use them. Remote participants learn unknown types on demand: the bus answers
`TypesInfoRequest` with `makeCustomTypeSpec(type)` (`bus.cpp`, `remote_participant.cpp`). Nothing else needs to be
installed on the other side.

The Python component (`components/py`) is not an alternative. `sen.api.make()` instantiates a class through its
**compiled** instance maker (`CustomTypeRegistry::makeInstance`), so the methods are still implemented in C++.

### 2.4 Method calls can be answered later

Inbound calls reach `senImplStreamCall(methodId, in, fwd)` on the owning component's thread. The forwarder `fwd` is
self-contained: it captures the response address and ticket and holds the participant by `shared_ptr`
(`RemoteParticipant`, around line 905). Generated **deferred** methods already call it later, from the component's
queue, once a `std::future` is ready (`NativeObject::senImplAsyncDeferredCall` / `tryToGetResult`). So a call can be
parked, handed to GDScript on the main thread, and answered one or more frames later. A failure is reported by
throwing from inside the `StreamCall`: `std::logic_error` and `std::exception` become error responses to the
caller. The in-process path (`senImplVariantCall`) behaves the same way with `VariantCall`.

## 3. Options considered

| Option | Verdict |
|---|---|
| **A. Generate C++ from STL and build a Sen package per type** (Sen's normal workflow) | Rejected: needs a compiler and the matching MSVC 14.44 toolset for every type change. Can stay as an escape hatch for performance-critical classes later. |
| **B. Sen's Python component** | Rejected: objects still need compiled implementations; it also adds a second scripting runtime. |
| **C. Host-owned objects, Iris writes them with `set_property`** | Workaround only: no events or methods implemented by Iris, extra round trips, and the host must know Iris's needs. |
| **D. One generic `ScriptedObject: NativeObject` in the extension, driven by `ClassType`, with GDScript implementing the behaviour** | **Chosen.** Same pattern as the replayer and `GenericRemoteObject`. Built once; any STL/FOM class works without recompiling. |

## 4. Design

```
 GDScript (main thread)                         Bridge component (Sen thread)            Bus / other processes
 ───────────────────────                         ──────────────────────────────           ─────────────────────
 SenLocalObject / generated …Base
   obj.x = v ───────── frame batch ───────────►  ScriptedObject.setNext(x)  ─ commit ──►  property update
   emit_event("e", a) ─ CmdEmitEvent ─────────►  output event queue + local listeners ─►  event
   _foo(args) ◄──────── NtfMethodCall ◄─────────  senImplStreamCall / VariantCall ◄─────  remote call
   req.reply(r) ─────── CmdMethodReply ───────►  stored fwd(write r)  ────────────────►  response
   property_set_remotely ◄ NtfRemoteSet ◄──────  setter id in StreamCall ◄─────────────  remote set_property
```

### 4.1 C++ (sen-gdscript, built once)

**`src/runtime/scripted_object.{h,cpp}`: `class ScriptedObject final: public sen::NativeObject`** (uses
`SEN_IMPL_GEN_NATIVE_MEMBERS`, like `ReplayedObject`)

* Built from `ConstTypeHandle<ClassType>`, a name, and a `VarMap` of initial and static values. Fails clearly if
  the class is abstract or an interface, or if a mandatory static property or constructor argument is missing.
* State: for each property (`getProperties(includeParents)`), a `std::array<Var, 2>` plus `impl::PropertyFlags`.
  Static properties use a single `Var`. A `dirty_` flag.
* `senImplSetNextPropertyUntyped`: `adaptVariant` to the property type, then `flags.setValue`, under the writer
  lock.
* `senImplCommitImpl`: `advanceCurrent()`. For each property that changed in the last cycle, call
  `senImplEventEmitted(propId, {}, info)` (this is what `dispatchIfChanged` does) and note it for the local proxy.
* `senImplWriteChangedPropertiesToStream`: for each changed dynamic property, write `id`, `size`, `writeToStream(var)`
  to `uni`, `multi` or `confirmed` according to `Property::getTransportMode()`. This mirrors
  `impl::writePropertyIfChanged`.
* `senImplWriteAll/Static/DynamicPropertiesToStream`, `ComputeMaxReliable…`: loops over the properties with
  `getSerializedSize` / `writeToStream`.
* `senImplGetFieldValueGetter`: port the replayer's `FieldGetterVisitor` (Apache-2.0, keep the notice).
* `senImplStreamCall(methodId, in, fwd)`:
  * a property **getter** id: answer immediately with the current value;
  * a **setter** id of a writable property: decode the value. If the property is `checked` (STL `[checked]`,
    mapping `checked="true"`), park the call and ask GDScript (`_accept_x`). Otherwise apply it with `setNext`,
    answer at once, and notify GDScript (`NtfRemoteSet`);
  * a **method** (not `local`): decode the arguments with `readFromStream` into a `VarList`, store `fwd` in
    `pending_[callId]`, and push `NtfMethodCall{objectKey, method, args, callId}`. When GDScript answers, the bridge
    runs the stored `fwd` with a `StreamCall` that writes the result with `writeToStream` (method return type), or
    throws `std::runtime_error(message)`.
* `senImplVariantCall`: the same, with `Var` arguments and a `VariantCall`.
* Events: `emitEvent(eventId, VarList args, Emit mode)`. Adapt each argument to its type, then do what
  `EventBuffer::dispatch` does: push a `SerializableEvent` (serialise with `writeToStream`, size from
  `getSerializedSize`, `getLastCommitTime()`, `getId()`, `Event::getTransportMode()`) and call
  `senImplEventEmitted`. `onCommit` (the default) defers this with `addWorkToQueue`, as the replayer does.
  `now` runs it at once.
* Unpublishing or destroying the object answers every parked call with "object no longer exists".

**`src/runtime/scripted_object_proxy.{h,cpp}`: `ScriptedObjectProxy: impl::NativeObjectProxy`.** This is the local
proxy that other components in the same kernel see, and it is also used when Iris queries its own bus.
`drainInputsImpl` detects changed properties with per-property commit counters (the replayer uses timestamps) and
emits them. `senImplGetPropertyImpl` reads the owner under its reader lock. It is installed with
`ClassType::setLocalProxyMaker` for every class published from GDScript.

**Runtime types (`src/runtime/type_loader.{h,cpp}`).** In `BridgeComponent::load`, parse the same inputs as the
generator (`sen/codegen/fom_dirs`, `fom_mappings`, the STL files and includes) with the existing `parseFomDocuments`
/ `readTypesFile` calls. Add each class and its dependent types to `api.getTypes()`. A type already present, for
example from an imported compiled package, is kept as it is.

**Bridge messages (`messages.h`).**

| Commands (Godot → Sen)                                                    | Notifications (Sen → Godot)                         |
|---------------------------------------------------------------------------|-----------------------------------------------------|
| `CmdPublish{localKey, bus, className, name, VarMap props}`                | `NtfPublished{localKey, objectId}` / `NtfPublishFailed{localKey, error}` |
| `CmdUnpublish{localKey}`                                                  | `NtfUnpublished{localKey}`                          |
| `CmdSetNext{localKey, vector<pair<propId, Var>>}` (one per object per frame) | `NtfRemoteSet{localKey, property, value}`        |
| `CmdEmitEvent{localKey, eventId, VarList, now}`                           | `NtfMethodCall{localKey, callId, method, VarList}`  |
| `CmdMethodReply{callId, ok, Var result, error}`                           | `NtfCheckProperty{localKey, callId, property, value}` |

`localKey` is assigned on the Godot side, so a `SenLocalObject` is usable before the kernel has given it an
`ObjectId`. Commands queued before `NtfPublished` simply apply in order.

**Threading.** Every `ScriptedObject` access stays on the bridge thread, which is the rule the extension already
follows, so no new locks are needed between Godot and Sen. Property writes are **batched per Godot frame**: the
`Sen` autoload flushes one `CmdSetNext` per dirty object at the end of the frame. All values set in one frame
therefore land in the same Sen commit, so an object is never half-updated. Latency is at most one bridge cycle
(`sen/config/frequency`).

### 4.2 GDScript API (addon `godot_sen`)

**Untyped core: `SenLocalObject` (RefCounted, C++ class).**

```gdscript
var status := SenLocalObject.create("iris.IgStatus", "iris_status")      # class must be a known type
status.set_next("mode", 1)                                               # or status.set("mode", 1) via _set
status.implement("reset", func(req: SenMethodRequest): _reset(); req.reply(null))
Sen.publish("ig.control", status, {"version": "1.0"})                    # static props / ctor args
status.published.connect(func(): print("id ", status.id))
status.emit_event("frameDone", [frame])                                   # Emit::onCommit
status.emit_event("alarm", ["overheat"], true)                            # Emit::now
status.property_set_remotely.connect(func(p, v): print(p, " := ", v))
status.unpublish()
```

* `SenMethodRequest`: `method`, `args`, `reply(value)`, `fail(message)`, `defer()`. If the handler returns without
  calling `reply` or `defer`, its return value becomes the reply. This lets a plain function answer at once and
  a coroutine answer after `await` (it calls `defer()` first, then `reply()` later).
* Unimplemented methods fail with "method not implemented in GDScript", as a missing C++ override would fail to
  compile.
* `SenLocalObject` also exposes `get_class_lineage()`, `describe()`, `id`, `name`, `is_published()`, so it looks
  like the existing `SenObject`.

**Typed layer: generated (no hand-written C++).** For every non-interface class the generator also writes a base
class next to the existing proxy:

```gdscript
# generated in sen_types/iris/iris.gd
class IgStatusBase extends SenLocalObjectBase:            # SenLocalObjectBase wraps a SenLocalObject
	const SEN_CLASS := "iris.IgStatus"
	var mode: int:                                       # typed setter → set_next("mode", …)
		get: return _get_prop("mode")
		set(v): _set_next("mode", v)
	func emit_frame_done(frame: int, now := false) -> void: _emit("frameDone", [frame], now)
	func _reset() -> Variant: return _not_implemented("reset")   # override in your subclass
	func _accept_mode(value: int) -> bool: return true         # only for checked properties
```

```gdscript
# user code (Iris)
class_name IrisTerrainQuery extends SenIris.TerrainQueryBase
func _height_of_terrain(lat: float, lon: float) -> Variant:
	return {"height": _hot(lat, lon), "valid": true}       # struct as Dictionary, or a SenStruct
```

```gdscript
Sen.publish("ig.control", IrisTerrainQuery.new("terrain"))
```

The base routes `NtfMethodCall` to `_<snake_method>(…typed args)`, converting struct arguments to the generated
`SenStruct` classes. The registry gets `SenFomTypeRegistry.base_class("rpr.Aircraft")`. Iris can then publish RPR
entities with the same generated types it already uses to read them.

### 4.3 Configuration and export

* A new setting, `sen/publish/runtime_types` (default on), loads the `sen/codegen/*` inputs at kernel start.
  Publishing therefore needs no setup beyond what generating already needs.
* Exported builds cannot read absolute paths on the developer's PC, and `res://` lives in the `.pck`. The
  generator will copy its inputs (STL, FOM XML, mapping XML) into `<out_dir>/.sen_sources/` and record them in a
  `sources.cfg`. At startup the extension reads them through Godot's `FileAccess` into `user://sen_sources/` and
  parses from there, because the Sen parsers take filesystem paths. This also removes the machine-specific paths
  from `project.godot` that the roadmap flags.

## 5. Things to prove first (spikes, before writing the real code)

1. **Type identity with compiled peers.** Publish `calculators.Calculator`, parsed at runtime from
   `test-env/packages/calculators`, and call it from a Sen process that imports the **compiled** calculators package.
   Check that `ClassType` hashes match. If they don't, the peer treats it as a foreign type (it would still work,
   through `GenericRemoteObject`), but `SELECT calculators.Calculator` might not match. Do the same for one FOM class
   (`rpr.Aircraft`) against the replayer's types from the A400 recording, since that is what Iris will publish.
2. **Deferred answer over ether.** Answer a call two seconds later and check that the caller gets the result and
   that its call timeout behaves.
3. **Local proxy.** In one kernel, publish from the bridge and subscribe from the same bridge (`SELECT * FROM` the
   own bus). Property changes, events and calls must all arrive, through `ScriptedObjectProxy`.
4. **Load.** 200 objects × 3 changed properties at 60 Hz: bridge-thread time with Var-based serialisation.

Spike 1 is the only one that could change the design: it decides whether runtime-parsed FOM types are acceptable
or whether types must come from what the bus already knows.

## 6. Work plan

| Step | Content | Size |
|---|---|---|
| 0 | Spikes 1–4 (throw-away code in a branch) | 3–4 d |
| 1 | `type_loader`: runtime STL/FOM parsing into the kernel registry, `sen/publish/runtime_types`, sources copied by the generator for exports | 2 d |
| 2 | `ScriptedObject` properties: buffers, commit, stream writes, full-state writes, field getter, local proxy; `CmdPublish/Unpublish/SetNext`; `SenLocalObject` with properties only | 4–5 d |
| 3 | Events: `CmdEmitEvent`, `onCommit` / `now`, transport modes | 1–2 d |
| 4 | Methods: getter/setter ids, parked calls, `NtfMethodCall` / `CmdMethodReply`, `SenMethodRequest`, checked properties, failures and timeouts, cleanup on unpublish | 3–4 d |
| 5 | Generator: `…Base` classes, typed setters, `emit_*`, `_method` virtuals, struct conversion, registry `base_class()`; `check_scripts.gd` compile check | 3 d |
| 6 | Tests, docs, release: live tests below, README "Publishing objects", `plugin.cfg` version bump, `package.sh` release | 2–3 d |

About 3–4 weeks. Steps 2–4 can be merged one at a time; each is usable on its own.

### Tests (added to `tools/`, same style as `test_live.sh`)

* `test_publish_live.sh`: Godot publishes `shapes`/`calculators` objects from GDScript. A Sen process (the `py`
  component from the release, or a small C++ consumer in `test-env`) checks property values after commit, receives
  `onCommit` and `now` events in order, calls methods (sync, deferred, failing, unimplemented), sets RW properties
  (accepted and rejected by a checked validator), and sees the object disappear on `unpublish()`.
* Same-process round trip (spike 3) as a headless Godot test.
* Generator: the generated `…Base` scripts compile for the RPR/NETN FOMs (`gen_fom.sh` + `check_scripts.gd`).
* Iris: an `IgStatus` publisher in `project/tests`, visible from `cli_run` with the `term` component.

## 7. Risks

| Risk | Mitigation |
|---|---|
| Uses `sen::impl` / `detail` headers, which are internal API | The same surface is used by Sen's own replayer and kernel. Pin Sen 0.7.2, diff these headers on every Sen upgrade (the list in §2), and keep the live tests in the upgrade checklist. |
| Hash mismatch between runtime-parsed and compiled types | Spike 1. Fallback: publish with the type the bus already knows, from imported packages, the types received from peers, or the exact same FOM + mapping files as the peers. |
| Var-based serialisation is slower than generated code | Fine at IG scale (tens to hundreds of objects). Measure in spike 4. A class that is too hot can still be compiled the normal Sen way (option A) and live alongside. |
| GDScript handlers that never reply | `SenMethodRequest` warns after a configurable time and fails the call. Calls are also failed on unpublish or shutdown. |
| Main-thread hitches delay replies and commits | Commits run on the bridge thread from the last flushed batch, so the published state stays consistent. Only freshness suffers, which is visible in IG status timing. |
| Exported builds and type sources | `.sen_sources` copied by the generator and loaded via `FileAccess` (§4.3). Tested with an exported build in step 6. |

## 8. Out of scope here

* Implementing *C++* classes from GDScript-loaded packages (option A).
* Ownership transfer and HLA-style attribute ownership.
* Publishing the producer's commit time to consumers. That is a separate sen-gdscript change on the consumer
  side, needed for dead reckoning (roadmap Phase 0).
