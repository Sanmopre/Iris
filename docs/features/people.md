# People

Every `rpr.Lifeform` (and `rpr.Human`) object of the host is shown as a person who moves. The host publishes where the person is and how
it holds itself; Iris does the rest: the steps, the change from one posture to the next, the feet on the ground, what the hands hold.

![People driven over Sen in a square of La Latina, Madrid](../images/people.jpg)

Without a host: debug panel (F3), page **Effects**, section **People**: it publishes one or two of everything below in front of the
camera.

## What the host publishes

| Attribute | What it does |
|---|---|
| `spatial` | Where the person stands (the ground under the feet) and looks. The speed on screen chooses between standing, walking and running, and the length and number of the steps, so the feet do not slide. Sideways and backwards steps too. Publish the velocity, so that the person moves on between updates |
| `entityType` | Which person ([DIS types](#who-is-shown)) |
| `stanceCode` | See below |
| `damageState` | `moderateDamage`: limps; `destroyed`: falls down and stays there |
| `primaryWeaponState` | A rifle: `stowed` on the back, `deployed` in both hands, `firingPosition` at the shoulder (standing, kneeling, prone) |
| `secondaryWeaponState` | A pistol: `deployed` in both hands, low; `firingPosition` aims it |
| `complianceState` | `surrender`: arms up; `detained`: hands behind the back |
| `flashLightsOn` | A torch in the hand, or on the weapon in the hands; it lights the scene |

| `stanceCode` | Shown |
|---|---|
| `uprightStandingStill`, `notApplicable` | Stands, walks or runs by the speed; standing people shift their weight and look around |
| `uprightWalking`, `uprightRunning` | The same, but a speed in between is a fast walk or a slow run |
| `kneeling`, `crouching`, `squatting` | On one knee, bent low, squatting; moving: walks bent low |
| `prone`, `crawling` | Lies, along the slope of the ground; moving: crawls |
| `sitting` | Sits, as on a chair or a bench 0.45 m high; the host's height is that of the ground under the feet |
| `swimming` | Treads water, or swims when it moves. The host's height is that of the surface |
| `jumping` | Takes off and falls, until another stance: then it lands |
| `parachuting` | Hangs under an open parachute, until another stance: then it lands |
| `surrender`, `detained` | As `complianceState` |

## On the ground

People stand on the ground that is drawn, if it is within 1.6 m of the host's height (the host's terrain is seldom exactly that of the
tiles); near the camera each foot finds its own step or slope. Higher up, or without ground there, they stay where the host has them.
`people_follow_ground` of the `BaseEntityManager` (debug panel, page Effects) switches it off.

## Who is shown

`entity_mappings.yaml` maps life forms (DIS kind 3, domain 1) to sets of people. Country 0 in the file stands for every country. A
set shows one of its people, chosen from the object's name: the same one on every computer and in every run.

| DIS category | People |
|---|---|
| 130 civilian | People of the street. The extra field may say more, as in SISO-REF-010: from 100 women, tens for the age: 20 to 50 children |
| 10 to 12, 14 to 16 armed forces, 30 special forces, 90, 100 to 102, 110 | Soldiers (extra 100: a woman) |
| 13 air force | Pilots |
| 50 law enforcement | Police |
| 131 medical, 120 humanitarian | Paramedics, a doctor |
| 132 firefighter | Firefighters |
| 70 agencies, 133 press | People in suits |
| any other `rpr.Lifeform` | People of the street |

Any single person or set can be mapped by name: `man_01` to `man_15`, `woman_01` to `woman_13`, `builder_01`, `cook_01`...
(`project/models`, `sets.yaml`). Animals (`rpr.NonHuman`) have no models.

## In other cameras and on several computers

Skin, clothes and metal are known to the infrared camera: people are warm. With [several computers](multi-channel.md) everybody takes the
same step on every screen.

## Where they come from

The people are Microsoft's Rocketbox avatars (MIT), their movements are Rocketbox's and Quaternius' (CC0): `project/models/CREDITS.md`.
`tools/people` makes the files in `project/models` from them. Known limits: the soldiers wear US uniforms, there are no
animals, and people do not avoid each other or walls: they go where the host says.
